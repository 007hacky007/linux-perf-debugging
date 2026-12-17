#!/bin/sh
# invoice-archive serves invoice documents from /srv/invoices/archive.dat: about 40 requests/s, each two random
# 64 KB direct reads. Its unit was created from the "batch" template and runs with IOSchedulingClass=idle. The
# media-backup job reads its media library with direct 1 MB reads around the clock (best-effort class, the default).
# sda's scheduler (mq-deadline, set by the host's storage baseline udev rule) dispatches idle-class requests only
# while no higher-class request is queued, and backs off only after a request has waited prio_aging_expire (10 s);
# so invoice-archive's reads wait for the short moments when no media-backup read is queued. Its median goes from
# about 1 ms to about 50-120 ms and its p99 to 0.25-0.5 s. In the default class the same reads share the disk and
# take about 1 ms.
set -e
mkdir -p /srv/invoices /srv/media /opt/invoice-archive /opt/media-backup
sched=$(sed -n 's/.*\[\(.*\)\].*/\1/p' /sys/block/sda/queue/scheduler)
echo "$sched" > /opt/media-backup/.sch
cat > /etc/udev/rules.d/60-io-scheduler.rules <<'EOF2'
# storage baseline (STO-118): mq-deadline on SCSI disks
ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/scheduler}="mq-deadline"
EOF2
echo mq-deadline > /sys/block/sda/queue/scheduler
dd if=/dev/urandom of=/srv/invoices/archive.dat bs=4M count=256 status=none
dd if=/dev/urandom of=/srv/media/library.dat bs=4M count=512 status=none
sync
cat > /opt/invoice-archive/archive.py <<'PY'
import mmap, os, queue, random, threading, time
PATH = "/srv/invoices/archive.dat"
BLK = 65536
fd = os.open(PATH, os.O_RDONLY | os.O_DIRECT)
NBLK = os.fstat(fd).st_size // BLK
q = queue.Queue()
lock = threading.Lock()
lat = []
def worker(n):
    rnd = random.Random(n)
    buf = mmap.mmap(-1, BLK)
    while True:
        arrived = q.get()
        for _ in range(2):
            os.preadv(fd, [buf], rnd.randrange(NBLK) * BLK)
        with lock:
            lat.append(time.monotonic() - arrived)
for i in range(32):
    threading.Thread(target=worker, args=(i,), daemon=True).start()
print(f"invoice-archive: serving {NBLK} documents from {PATH}, 32 workers", flush=True)
rnd = random.Random(12)
t0 = nxt = time.monotonic()
while True:
    nxt += rnd.expovariate(40.0)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    q.put(nxt)
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        with lock:
            l = sorted(lat)
            lat.clear()
        if l:
            n = len(l)
            print(f"invoice-archive: {n / el:.0f} requests/s, p50 {l[n // 2] * 1000:.1f} ms, "
                  f"p99 {l[int(n * 0.99)] * 1000:.0f} ms, max {l[-1] * 1000:.0f} ms, {q.qsize()} waiting", flush=True)
        t0 = time.monotonic()
PY
cat > /opt/media-backup/backup.py <<'PY'
import hashlib, mmap, os, threading, time
PATH = "/srv/media/library.dat"
BS = 1 << 20
CHUNK = 2048  # MB read per chunk before it is handed to the uploader
PAUSE = 0.15  # upload of a chunk to the offsite store
fd = os.open(PATH, os.O_RDONLY | os.O_DIRECT)
size = os.fstat(fd).st_size
lock = threading.Lock()
done = [0]
def reader(n):
    buf = mmap.mmap(-1, BS)
    off = n * BS
    while True:
        for _ in range(CHUNK):
            os.preadv(fd, [buf], off)
            off = (off + 2 * BS) % size
        hashlib.md5(buf[:4096]).digest()
        with lock:
            done[0] += CHUNK
        time.sleep(PAUSE)
for i in range(2):
    threading.Thread(target=reader, args=(i,), daemon=True).start()
print(f"media-backup: continuous backup of {PATH} ({size >> 20} MB) to the offsite store", flush=True)
t0 = time.monotonic()
while True:
    time.sleep(60)
    with lock:
        mb, done[0] = done[0], 0
    print(f"media-backup: {mb} MB backed up in the last minute ({mb / (time.monotonic() - t0):.0f} MB/s)", flush=True)
    t0 = time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/invoice-archive
ln -sf /usr/bin/python3 /usr/local/bin/media-backup
systemd-run --quiet --unit=media-backup /usr/local/bin/media-backup /opt/media-backup/backup.py
systemd-run --quiet --unit=invoice-archive -p IOSchedulingClass=idle -p Nice=5 \
  /usr/local/bin/invoice-archive /opt/invoice-archive/archive.py
