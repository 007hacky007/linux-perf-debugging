#!/bin/sh
# settle-db keeps its settlement ledger in /srv/settle/ledger.dat (2 GB) and updates 4 KB pages of it in place with
# O_DIRECT writes, about 400 per second from 4 writer threads, plus about 200 reads per second. /srv/settle is an
# LVM volume (vg_settle/data; on this test host the volume group sits on a loop device backed by a file on sda).
# The maintenance runbook took a snapshot of the volume before the upgrade (pre-upgrade-0611) and nobody removed
# it. While a (non-thin) snapshot exists, the first write to every 4 KB chunk of the origin is copy-on-write: the
# old chunk is read and copied to the snapshot's COW area, and the exception is committed to the snapshot's
# metadata with a flush/FUA write before the origin write may proceed. The ledger's writes land on fresh chunks
# almost every time, so each write waits for a copy and a flush: write p50 about 60 ms instead of about 0.05 ms.
# Reads of the origin are not affected. settle-api and recon-report are decoys.
set -e
command -v lvcreate >/dev/null || { echo "setup: lvm2 is not installed" >&2; exit 1; }
mkdir -p /var/lib/settle-pv /srv/settle /opt/settle-db /opt/settle-api /opt/recon-report
truncate -s 8G /var/lib/settle-pv/pv0.img
L=$(losetup -f --show /var/lib/settle-pv/pv0.img)
pvcreate -q "$L" >/dev/null
vgcreate -q vg_settle "$L" >/dev/null
lvcreate -q -y -L 4G -n data vg_settle >/dev/null
mkfs.ext4 -q -L settle /dev/vg_settle/data
mount /dev/vg_settle/data /srv/settle
dd if=/dev/zero of=/srv/settle/ledger.dat bs=4M count=512 oflag=direct status=none
# upgrade runbook SETTLE-2207, step 2: snapshot the ledger volume before upgrading (step 9: remove it)
lvcreate -q -y -s -L 3G -n pre-upgrade-0611 --addtag runbook-SETTLE-2207 vg_settle/data >/dev/null
cat > /opt/settle-db/settle.py <<'PY'
import mmap, os, random, threading, time
PATH, SIZE, PAGE = "/srv/settle/ledger.dat", 2 << 30, 4096
WRITERS, WRITE_RATE, READ_RATE = 4, 400.0, 200.0
lock = threading.Lock()
st = {"w": [], "r": []}
def writer(seed):
    rnd = random.Random(seed)
    fd = os.open(PATH, os.O_RDWR | os.O_DIRECT)
    buf = mmap.mmap(-1, PAGE)
    nxt = time.monotonic()
    while True:
        nxt += rnd.expovariate(WRITE_RATE / WRITERS)
        d = nxt - time.monotonic()
        if d > 0:
            time.sleep(d)
        buf[0:16] = os.urandom(16)
        off = rnd.randrange(SIZE // PAGE) * PAGE
        s = time.monotonic()
        os.pwrite(fd, buf, off)
        e = time.monotonic() - s
        with lock:
            st["w"].append(e)
def reader():
    rnd = random.Random(99)
    fd = os.open(PATH, os.O_RDONLY | os.O_DIRECT)
    buf = mmap.mmap(-1, PAGE)
    nxt = time.monotonic()
    while True:
        nxt += rnd.expovariate(READ_RATE)
        d = nxt - time.monotonic()
        if d > 0:
            time.sleep(d)
        s = time.monotonic()
        os.preadv(fd, [buf], rnd.randrange(SIZE // PAGE) * PAGE)
        e = time.monotonic() - s
        with lock:
            st["r"].append(e)
print(f"settle-db: ledger {PATH} open, {WRITERS} writer threads", flush=True)
for i in range(WRITERS):
    threading.Thread(target=writer, args=(i,), daemon=True).start()
threading.Thread(target=reader, daemon=True).start()
def pct(v):
    v.sort()
    n = len(v)
    return f"p50 {v[n // 2] * 1000:.2f} ms, p99 {v[int(n * 0.99)] * 1000:.2f} ms" if n else "none"
while True:
    t0 = time.monotonic()
    time.sleep(10)
    with lock:
        w, r = st["w"], st["r"]
        st["w"], st["r"] = [], []
    el = time.monotonic() - t0
    print(f"settle-db: last {el:.0f} s: {len(w) / el:.0f} writes/s (need {WRITE_RATE:.0f}/s), write {pct(w)}; "
          f"{len(r) / el:.0f} reads/s, read {pct(r)}", flush=True)
PY
cat > /opt/settle-api/api.py <<'PY'
import random, time
rnd = random.Random(5)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(rnd.uniform(0.01, 0.1))
    n += 1
    if time.monotonic() - t0 >= 60:
        print(f"settle-api: {n} settlement requests accepted in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
cat > /opt/recon-report/report.py <<'PY'
import os, time
while True:
    time.sleep(45)
    t = time.monotonic()
    n = 0
    with open("/srv/settle/ledger.dat", "rb") as f:
        for _ in range(64):
            n += len(f.read(1 << 20))
    print(f"recon-report: reconciled {n >> 20} MB of ledger in {time.monotonic() - t:.2f} s", flush=True)
PY
ln -sf /usr/bin/python3 /usr/local/bin/settle-db
ln -sf /usr/bin/python3 /usr/local/bin/settle-api
ln -sf /usr/bin/python3 /usr/local/bin/recon-report
systemd-run --quiet --unit=settle-api /usr/local/bin/settle-api /opt/settle-api/api.py
systemd-run --quiet --unit=settle-db /usr/local/bin/settle-db /opt/settle-db/settle.py
systemd-run --quiet --unit=recon-report /usr/local/bin/recon-report /opt/recon-report/report.py
