#!/bin/sh
# ledger-writer appends and fdatasyncs a small record every 20 ms; every 30 s report-export runs 12 s of direct
# 64 KB random writes at queue depth 256, and ledger-writer's syncs wait behind that queue. Between bursts all is quiet.
set -e
mkdir -p /srv/ledger /srv/export /opt/ledger-writer
cat > /opt/ledger-writer/writer.py <<'PY'
import os, time
fd = os.open("/srv/ledger/journal.dat", os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o644)
lat, worst, t0 = [], 0.0, time.monotonic()
while True:
    s = time.monotonic()
    os.write(fd, b"x" * 512)
    os.fdatasync(fd)
    d = time.monotonic() - s
    lat.append(d)
    time.sleep(0.02)
    if time.monotonic() - t0 >= 10:
        lat.sort()
        print(f"ledger-writer: {len(lat)} commits, p50 {lat[len(lat) // 2] * 1000:.1f} ms, "
              f"max {lat[-1] * 1000:.0f} ms", flush=True)
        lat, t0 = [], time.monotonic()
        if os.fstat(fd).st_size > 50_000_000:
            os.ftruncate(fd, 0)
PY
ln -sf /usr/bin/python3 /usr/local/bin/ledger-writer
ln -sf "$(command -v fio)" /usr/local/bin/report-export-io
cat > /usr/local/bin/report-export <<'EOF2'
#!/bin/sh
while true; do
    report-export-io --name=export --filename=/srv/export/report.bin --size=2G --rw=randwrite --bs=64k \
        --direct=1 --ioengine=libaio --iodepth=64 --numjobs=4 --time_based --runtime=12 --group_reporting \
        --output=/dev/null
    sleep 30
done
EOF2
chmod +x /usr/local/bin/report-export
systemd-run --quiet --unit=ledger-writer /usr/local/bin/ledger-writer /opt/ledger-writer/writer.py
systemd-run --quiet --unit=report-export /usr/local/bin/report-export
