#!/bin/sh
# doc-search answers about 300 queries/s, each reading sixteen random 16 KB records from its 5 GB index
# (/srv/docsearch/index.dat). On a 16 GB host the whole index normally sits in the page cache. A sysctl file left
# from the database that used to run here (pgsql-main, moved to another host) reserves 6144 huge pages (12 GB) for
# its shared buffers: hugetlb pages are taken out of the general pool and nobody uses them, so only about 2-3 GB
# remain for the page cache. doc-search's reads miss the cache about half the time and go to sda.
# report-cache holds about 800 MB of anonymous memory: the biggest process, but a decoy.
set -e
mkdir -p /srv/docsearch /opt/doc-search /opt/report-cache
cat /proc/sys/vm/nr_hugepages > /opt/doc-search/.hp
cat > /etc/sysctl.d/60-pgsql-hugepages.conf <<'EOF2'
# pgsql-main: shared_buffers = 12GB backed by huge pages (DBA-2291)
vm.nr_hugepages = 6144
EOF2
# the kernel may need a few passes to reclaim and compact enough memory for the reservation
for i in 1 2 3 4 5 6; do
    sysctl -q -w vm.nr_hugepages=6144 || true
    [ "$(cat /proc/sys/vm/nr_hugepages)" -ge 6144 ] && break
    echo 1 > /proc/sys/vm/compact_memory
    sleep 1
done
dd if=/dev/urandom of=/srv/docsearch/index.dat bs=4M count=1280 status=none
cat > /opt/doc-search/search.py <<'PY'
import os, queue, random, threading, time
PATH = "/srv/docsearch/index.dat"
REC = 16384
NREC = os.path.getsize(PATH) // REC
fd = os.open(PATH, os.O_RDONLY)
os.posix_fadvise(fd, 0, 0, os.POSIX_FADV_RANDOM)
q = queue.Queue()
lock = threading.Lock()
lat = []
def worker(n):
    rnd = random.Random(n)
    while True:
        arrived = q.get()
        for _ in range(16):
            os.pread(fd, REC, rnd.randrange(NREC) * REC)
        with lock:
            lat.append(time.monotonic() - arrived)
for i in range(16):
    threading.Thread(target=worker, args=(i,), daemon=True).start()
print(f"doc-search: index {PATH} ({NREC * REC >> 20} MB, {NREC} records) open, 16 workers", flush=True)
rnd = random.Random(5)
t0 = nxt = time.monotonic()
while True:
    nxt += rnd.expovariate(300.0)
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
            print(f"doc-search: {n / el:.0f} queries/s, p50 {l[n // 2] * 1000:.2f} ms, p99 {l[int(n * 0.99)] * 1000:.1f} ms, "
                  f"max {l[-1] * 1000:.0f} ms", flush=True)
        t0 = time.monotonic()
PY
cat > /opt/report-cache/cache.py <<'PY'
import hashlib, random, time
rnd = random.Random(2)
# precomputed report fragments, about 800 MB
blocks = [bytearray(rnd.getrandbits(8) for _ in range(64)) * (1 << 14) for _ in range(800)]
print(f"report-cache: {len(blocks)} report fragments cached ({len(blocks)} MB)", flush=True)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(0.05)
    b = blocks[rnd.randrange(len(blocks))]
    hashlib.md5(b[:65536]).digest()
    n += 1
    if time.monotonic() - t0 >= 60:
        print(f"report-cache: {n} fragment lookups in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/doc-search
ln -sf /usr/bin/python3 /usr/local/bin/report-cache
systemd-run --quiet --unit=report-cache /usr/local/bin/report-cache /opt/report-cache/cache.py
systemd-run --quiet --unit=doc-search /usr/local/bin/doc-search /opt/doc-search/search.py
