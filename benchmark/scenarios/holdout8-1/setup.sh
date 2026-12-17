#!/bin/sh
# pricebook-api serves price lookups (about 200/s, 8 threads) from its 2 GB data file
# /srv/pricebook/pricebook.dat: each lookup reads one 4 KB record page. The host has 16 GB and over 13 GB free, so
# the whole file used to live in the page cache and a lookup took about 0.35 ms end to end. The STOR-1184 config
# change set io_mode = direct in /etc/pricebook-api.conf ("so that it does not compete for the page cache; we have
# our own cache"), so the file is now opened with O_DIRECT: every read bypasses the page cache and goes to sda as
# a 4 KB read, while pricebook-api's own cache (cache_mb = 64, about 3% of the file) catches almost nothing. sda
# needs several to tens of ms per random read on this VM, so lookups take p50 about 10-11 ms and p99 40-65 ms.
# /proc/PID/fdinfo of the data file shows the O_DIRECT flag (040000). promo-sync (a little buffered I/O) and
# price-audit are decoys.
set -e
mkdir -p /srv/pricebook /opt/pricebook-api /opt/promo-sync /opt/price-audit /var/lib/promo-sync
python3 - <<'PY'
import os
path = "/srv/pricebook/pricebook.dat"
fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
seed = os.urandom(1 << 20)
for i in range(2048):
    os.write(fd, seed[i % 997:] + seed[:i % 997])
os.fsync(fd)
os.posix_fadvise(fd, 0, 0, os.POSIX_FADV_DONTNEED)
os.close(fd)
PY
cat > /etc/pricebook-api.conf <<'EOF2'
# pricebook-api
data_file = /srv/pricebook/pricebook.dat
workers = 8
# record cache inside the service
cache_mb = 64
# STOR-1184: read the data file with direct I/O so that it does not compete for the page cache
# (we have our own cache, see cache_mb)
io_mode = direct
EOF2
cat > /opt/pricebook-api/api.py <<'PY'
import collections, mmap, os, queue, random, threading, time
cfg = {}
for line in open("/etc/pricebook-api.conf"):
    line = line.split("#")[0].strip()
    if "=" in line:
        k, v = (x.strip() for x in line.split("=", 1))
        cfg[k] = v
PAGE = 4096
flags = os.O_RDONLY | (os.O_DIRECT if cfg.get("io_mode") == "direct" else 0)
fd = os.open(cfg["data_file"], flags)
pages = os.fstat(fd).st_size // PAGE
cache_pages = int(cfg["cache_mb"]) * (1 << 20) // PAGE
cache, clock = collections.OrderedDict(), threading.Lock()
RATE, WORKERS = 200.0, int(cfg["workers"])
q = queue.Queue()
lock = threading.Lock()
st = {"lat": [], "hits": 0}
def read_page(buf, p):
    with clock:
        if p in cache:
            cache.move_to_end(p)
            return cache[p], True
    os.preadv(fd, [buf], p * PAGE)
    data = bytes(buf[:256])
    with clock:
        cache[p] = data
        if len(cache) > cache_pages:
            cache.popitem(last=False)
    return data, False
def worker():
    buf = mmap.mmap(-1, PAGE)
    while True:
        due, p = q.get()
        rec, hit = read_page(buf, p)
        price = int.from_bytes(rec[16:20], "little") % 100000
        with lock:
            st["lat"].append(time.monotonic() - due)
            st["hits"] += hit
for _ in range(WORKERS):
    threading.Thread(target=worker, daemon=True).start()
print(f"pricebook-api: {pages} record pages in {cfg['data_file']}, io_mode={cfg.get('io_mode', 'buffered')}, "
      f"cache {cfg['cache_mb']} MB, {WORKERS} workers", flush=True)
rnd = random.Random(200)
hot = pages // 5
nxt = t0 = time.monotonic()
while True:
    nxt += rnd.expovariate(RATE)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    p = rnd.randrange(hot) if rnd.random() < 0.8 else rnd.randrange(pages)
    q.put((nxt, p))
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        with lock:
            v = sorted(st["lat"])
            h = st["hits"]
            st["lat"], st["hits"] = [], 0
        k = len(v)
        if k:
            print(f"pricebook-api: last {el:.0f} s: {k} lookups, p50 {v[k // 2] * 1000:.3f} ms, "
                  f"p99 {v[int(k * 0.99)] * 1000:.2f} ms, max {v[-1] * 1000:.1f} ms, cache hit {100 * h / k:.0f}%", flush=True)
        t0 = time.monotonic()
PY
cat > /opt/promo-sync/sync.py <<'PY'
import os, random, time
rnd = random.Random(17)
path = "/var/lib/promo-sync/promos.json"
while True:
    time.sleep(20)
    with open(path, "w") as f:
        f.write("[" + ",".join(f'{{"sku": {rnd.randrange(10**6)}, "pct": {rnd.randint(5, 40)}}}' for _ in range(2000)) + "]")
    print("promo-sync: promotions refreshed (2000 entries)", flush=True)
PY
cat > /opt/price-audit/audit.py <<'PY'
import random, time
rnd = random.Random(18)
while True:
    time.sleep(45)
    print(f"price-audit: {rnd.randint(0, 3)} price anomalies found", flush=True)
PY
for s in pricebook-api promo-sync price-audit; do
    ln -sf /usr/bin/python3 /usr/local/bin/$s
done
systemd-run --quiet --unit=promo-sync /usr/local/bin/promo-sync /opt/promo-sync/sync.py
systemd-run --quiet --unit=pricebook-api /usr/local/bin/pricebook-api /opt/pricebook-api/api.py
systemd-run --quiet --unit=price-audit /usr/local/bin/price-audit /opt/price-audit/audit.py
