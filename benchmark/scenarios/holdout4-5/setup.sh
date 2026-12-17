#!/bin/sh
# upload-gw spools each upload from its 12 edge collectors (1-8 MB, about 15/s) in /srv/spool/incoming, forwards it and deletes it; when a write
# fails it removes the partial file and retries after 1 s. /srv/spool is a 2 GB file system. spool-audit keeps its
# audit log /srv/spool/audit/audit.log open and appends to it; last night's rotation (logrotate, compress, no
# copytruncate and no signal to reopen) renamed and compressed the 1.9 GB log and deleted it, but spool-audit still
# holds the deleted file open and keeps writing to it. Its blocks stay allocated: df shows /srv/spool almost full
# while du finds only a few MB. upload-gw's writes fail with ENOSPC whenever the uploads in flight do not fit in the
# few MB that are left, and every failure costs that upload at least a second.
set -e
mkdir -p /var/lib/spool /srv/spool /opt/upload-gw /opt/spool-audit
truncate -s 2G /var/lib/spool/spool.img
LOOP=$(losetup --find --show /var/lib/spool/spool.img)
mkfs.ext4 -q -m 0 -L spool "$LOOP"
mount "$LOOP" /srv/spool
mkdir -p /srv/spool/incoming /srv/spool/audit
avail=$(df --output=avail -B1M /srv/spool | tail -n 1 | tr -d ' ')
dd if=/dev/zero of=/srv/spool/audit/audit.log bs=1M count=$((avail - 22)) status=none
cat > /etc/logrotate.d/spool-audit <<'EOF2'
/srv/spool/audit/audit.log {
    daily
    rotate 7
    compress
    missingok
    notifempty
}
EOF2
cat > /opt/spool-audit/audit.py <<'PY'
import os, random, time
rnd = random.Random(1)
fd = os.open("/srv/spool/audit/audit.log", os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o640)
print("spool-audit: writing the spool audit trail to /srv/spool/audit/audit.log", flush=True)
n, err, t0 = 0, 0, time.monotonic()
while True:
    time.sleep(0.2)
    try:
        os.write(fd, (f"{time.time():.3f} spool event={rnd.choice(['create', 'rename', 'unlink'])} "
                      f"obj={rnd.getrandbits(64):016x} uid=998\n").encode())
        n += 1
    except OSError:
        err += 1
    if time.monotonic() - t0 >= 600:
        print(f"spool-audit: {n} events recorded in the last 10 minutes", flush=True)
        n, err, t0 = 0, 0, time.monotonic()
PY
cat > /opt/upload-gw/gw.py <<'PY'
import os, random, threading, time
SPOOL = "/srv/spool/incoming"
CHUNK = b"\x5a" * (1 << 20)
EDGES = 12
lock = threading.Lock()
st = {"lat": [], "retries": 0, "err": ""}
def store(path, size):
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o640)
    try:
        for _ in range(size):
            os.write(fd, CHUNK)
    finally:
        os.close(fd)
def session(n):
    # one edge collector: it sends an upload, waits for the answer, then collects the next batch
    rnd = random.Random(n)
    seq = 0
    while True:
        time.sleep(rnd.expovariate(1 / 0.6))
        start = time.monotonic()
        seq += 1
        size = rnd.randint(1, 8)
        path = f"{SPOOL}/edge{n:02d}-{seq:08d}.part"
        while True:
            try:
                store(path, size)
                break
            except OSError as e:
                try:
                    os.unlink(path)
                except OSError:
                    pass
                with lock:
                    st["retries"] += 1
                    st["err"] = str(e)
                time.sleep(1)
        os.rename(path, path[:-5] + ".ready")
        time.sleep(0.15)  # forward to the object store
        os.unlink(path[:-5] + ".ready")
        with lock:
            st["lat"].append(time.monotonic() - start)
for i in range(EDGES):
    threading.Thread(target=session, args=(i,), daemon=True).start()
print(f"upload-gw: accepting uploads from {EDGES} edge collectors, spool {SPOOL}", flush=True)
t0 = time.monotonic()
while True:
    time.sleep(10)
    el = time.monotonic() - t0
    t0 = time.monotonic()
    with lock:
        l = sorted(st["lat"])
        r, err = st["retries"], st["err"]
        st.update(lat=[], retries=0)
    if l:
        n = len(l)
        print(f"upload-gw: {n / el:.1f} uploads/s, p50 {l[n // 2] * 1000:.0f} ms, p99 {l[int(n * 0.99)] * 1000:.0f} ms, "
              f"max {l[-1] * 1000:.0f} ms", flush=True)
    if r:
        print(f"upload-gw: WARNING {r} spool writes failed and were retried (last error: {err})", flush=True)
PY
ln -sf /usr/bin/python3 /usr/local/bin/spool-audit
ln -sf /usr/bin/python3 /usr/local/bin/upload-gw
systemd-run --quiet --unit=spool-audit /usr/local/bin/spool-audit /opt/spool-audit/audit.py
sleep 2
# last night's rotation: rename, compress the rest, delete; spool-audit is not told to reopen its log
mv /srv/spool/audit/audit.log /srv/spool/audit/audit.log.1
head -c 4000000 /srv/spool/audit/audit.log.1 | gzip -c > /srv/spool/audit/audit.log.1.gz
rm -f /srv/spool/audit/audit.log.1
systemd-run --quiet --unit=upload-gw /usr/local/bin/upload-gw /opt/upload-gw/gw.py
