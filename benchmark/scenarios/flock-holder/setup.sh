#!/bin/sh
# invoice-api needs an exclusive flock on its ledger lock file for each request and polls for it with a 200 ms sleep.
# backup-agent takes the same lock and holds it for 4 s of every 5, so invoice-api requests wait seconds, off-CPU.
set -e
mkdir -p /var/lib/invoice /opt/invoice-api /opt/backup-agent
touch /var/lib/invoice/ledger.lock
cat > /opt/invoice-api/api.py <<'PY'
import fcntl, time
f = open("/var/lib/invoice/ledger.lock", "w")
lat, t0 = [], time.monotonic()
while True:
    s = time.monotonic()
    while True:
        try:
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
            break
        except BlockingIOError:
            time.sleep(0.2)
    sum(i for i in range(20000))
    fcntl.flock(f, fcntl.LOCK_UN)
    lat.append(time.monotonic() - s)
    time.sleep(0.05)
    if time.monotonic() - t0 >= 10:
        lat.sort()
        print(f"invoice-api: {len(lat)} requests, p50 {lat[len(lat) // 2] * 1000:.0f} ms, "
              f"p99 {lat[int(len(lat) * 0.99)] * 1000:.0f} ms", flush=True)
        lat, t0 = [], time.monotonic()
PY
cat > /opt/backup-agent/agent.py <<'PY'
import fcntl, time
f = open("/var/lib/invoice/ledger.lock", "w")
while True:
    fcntl.flock(f, fcntl.LOCK_EX)
    time.sleep(4)
    fcntl.flock(f, fcntl.LOCK_UN)
    time.sleep(1)
PY
ln -sf /usr/bin/python3 /usr/local/bin/invoice-api
ln -sf /usr/bin/python3 /usr/local/bin/backup-agent
systemd-run --quiet --unit=backup-agent /usr/local/bin/backup-agent /opt/backup-agent/agent.py
systemd-run --quiet --unit=invoice-api /usr/local/bin/invoice-api /opt/invoice-api/api.py
