#!/bin/sh
# parts-lookup answers about 400 lookups/s from a 2 GB catalogue file; each lookup reads sixteen 16 KB records, almost
# all of them among the 32,768 popular parts (about 512 MB). Normally the whole file sits in the page cache and lookups
# take well under a millisecond. The memory-tuner timer (added "so free memory stays high and the monitoring stops
# alerting") runs `sync; echo 3 > /proc/sys/vm/drop_caches` every 60 s, so the page cache is emptied and parts-lookup
# reads its records from disk again until the cache refills: p99 jumps for 20-30 s after every run.
set -e
mkdir -p /srv/parts /opt/parts-lookup
python3 - <<'PY'
import os
with open("/srv/parts/catalog.dat", "wb") as f:
    for i in range(2048):
        f.write(os.urandom(1 << 20))
PY
cat > /opt/parts-lookup/lookup.py <<'PY'
import os, queue, random, threading, time
PATH = "/srv/parts/catalog.dat"
REC = 16384
NREC = os.path.getsize(PATH) // REC
WORKERS = 8
HOT = 32768  # the popular parts, about 512 MB
fd = os.open(PATH, os.O_RDONLY)
os.posix_fadvise(fd, 0, 0, os.POSIX_FADV_RANDOM)
q = queue.Queue()
lock = threading.Lock()
lat = []
perm = list(range(NREC))
random.Random(1).shuffle(perm)
def worker(n):
    rnd = random.Random(n)
    while True:
        arrived = q.get()
        for _ in range(16):
            r = rnd.randrange(HOT) if rnd.random() < 0.9999 else rnd.randrange(NREC)  # popular parts first
            os.pread(fd, REC, perm[r] * REC)
        d = time.monotonic() - arrived
        with lock:
            lat.append(d)
for i in range(WORKERS):
    threading.Thread(target=worker, args=(i,), daemon=True).start()
print(f"parts-lookup: serving {NREC} part records from {PATH}", flush=True)
rnd = random.Random(7)
t0 = nxt = time.monotonic()
while True:
    nxt += rnd.expovariate(400.0)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    q.put(nxt)
    if time.monotonic() - t0 >= 10:
        with lock:
            l = sorted(lat)
            lat.clear()
        if l:
            n = len(l)
            slow = sum(1 for x in l if x > 0.005)
            print(f"parts-lookup: {n / (time.monotonic() - t0):.0f} lookups/s, p50 {l[n // 2] * 1000:.2f} ms, "
                  f"p99 {l[int(n * 0.99)] * 1000:.1f} ms, max {l[-1] * 1000:.0f} ms, {slow} over the 5 ms client timeout",
                  flush=True)
        t0 = time.monotonic()
PY
cat > /usr/local/sbin/memory-tuner <<'EOF2'
#!/bin/sh
# memory-tuner: release cached memory so free memory stays above the alert threshold (OPS-3317)
before=$(awk '/MemFree/ {print int($2/1024)}' /proc/meminfo)
sync
echo 3 > /proc/sys/vm/drop_caches
after=$(awk '/MemFree/ {print int($2/1024)}' /proc/meminfo)
echo "memory-tuner: free memory ${before} MB -> ${after} MB"
EOF2
chmod +x /usr/local/sbin/memory-tuner
ln -sf /usr/bin/python3 /usr/local/bin/parts-lookup
systemd-run --quiet --unit=parts-lookup /usr/local/bin/parts-lookup /opt/parts-lookup/lookup.py
systemd-run --quiet --unit=memory-tuner --on-active=20 --on-unit-active=60 /usr/local/sbin/memory-tuner
