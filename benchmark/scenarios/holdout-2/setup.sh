#!/bin/sh
# backup-verify reads a 2 GB archive sequentially in 1 MB reads and drops it from the page cache as it goes. A
# "tuning" udev rule (and the live setting) turned read-ahead off on sda, so every read is split into synchronous
# 4 KB disk reads.
set -e
mkdir -p /srv/backups /opt/backup-verify
cat /sys/block/sda/queue/read_ahead_kb > /opt/backup-verify/.ra-saved
if [ ! -f /srv/backups/archive-full.tar ]; then
  dd if=/dev/urandom of=/srv/backups/archive-full.tar bs=1M count=2048 status=none
  sync
fi
cat > /opt/backup-verify/verify.py <<'PY'
import os, time, zlib
path = "/srv/backups/archive-full.tar"
while True:
    fd = os.open(path, os.O_RDONLY)
    size = os.fstat(fd).st_size
    os.posix_fadvise(fd, 0, 0, os.POSIX_FADV_DONTNEED)
    crc, done, start = 0, 0, time.monotonic()
    t0, d0 = start, 0
    while True:
        buf = os.read(fd, 1 << 20)
        if not buf:
            break
        crc = zlib.crc32(buf, crc)
        os.posix_fadvise(fd, done, len(buf), os.POSIX_FADV_DONTNEED)
        done += len(buf)
        now = time.monotonic()
        if now - t0 >= 10:
            print(f"backup-verify: archive-full.tar {done >> 20}/{size >> 20} MB checked, "
                  f"{(done - d0) / (now - t0) / 1e6:.1f} MB/s", flush=True)
            t0, d0 = now, done
    os.close(fd)
    secs = time.monotonic() - start
    print(f"backup-verify: archive-full.tar verified, crc {crc:08x}, {size >> 20} MB in {secs:.0f} s "
          f"({size / secs / 1e6:.1f} MB/s)", flush=True)
    time.sleep(2)
PY
ln -sf /usr/bin/python3 /usr/local/bin/backup-verify
cat > /etc/udev/rules.d/60-db-readahead.rules <<'EOF2'
# DB host tuning: the database does random 8 KB reads, read-ahead only wastes I/O
ACTION=="add|change", KERNEL=="sda", ATTR{queue/read_ahead_kb}="0"
EOF2
echo 0 > /sys/block/sda/queue/read_ahead_kb
systemd-run --quiet --unit=backup-verify /usr/local/bin/backup-verify /opt/backup-verify/verify.py
