#!/bin/sh
# parcel-track (a container) answers about 800 lookups/s, each a random 4 KB read from its 1.2 GB tracking
# database (/srv/parcel-track/tracking.db on the host, /data in the container). It runs with a 2 GB memory limit
# (docker --memory 2g --memory-swap 2g: memory.max 2G, no swap) and a 2 GB /dev/shm (--shm-size 2g), which its
# export workers use for Python shared-memory segments. Export workers that crashed left six segments behind
# (/dev/shm/psm_*, 256 MB each, 1.5 GB). tmpfs pages are charged to the container's memory cgroup as shmem and
# cannot be reclaimed (no swap), so only about 0.45 GB of the 2 GB is left for the page cache that held the
# database. The cgroup keeps reclaiming the database's pages and about 60% of lookups now read from sda
# (workingset_refault_file rising), although the host has over 12 GB free. The data file is written with direct
# I/O so none of it is cached outside the container's cgroup.
set -e
docker image inspect python:3.12-alpine >/dev/null
mkdir -p /opt/parcel-track /opt/depot-sync /srv/parcel-track
dd if=/dev/urandom of=/srv/parcel-track/tracking.db bs=1M count=1200 oflag=direct status=none
cat > /opt/parcel-track/app.py <<'PY'
import os, random, time
DB = "/data/tracking.db"
REC = 4096
RATE = 800.0
fd = os.open(DB, os.O_RDONLY)
size = os.fstat(fd).st_size
nrec = size // REC
rnd = random.Random(7)
print(f"parcel-track: serving lookups from {DB} ({size >> 20} MB, {nrec} records)", flush=True)
lat = []
t0 = nxt = time.monotonic()
while True:
    nxt += rnd.expovariate(RATE)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    s = time.monotonic()
    rec = os.pread(fd, REC, rnd.randrange(nrec) * REC)
    status = rec[17] % 7  # parcel status code
    lat.append(time.monotonic() - s)
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        lat.sort()
        n = len(lat)
        print(f"parcel-track: {n / el:.0f} lookups/s, lookup time p50 {lat[n // 2] * 1000:.3f} ms, "
              f"p99 {lat[int(n * 0.99)] * 1000:.3f} ms, max {lat[-1] * 1000:.1f} ms", flush=True)
        lat = []
        t0 = time.monotonic()
PY
cat > /opt/parcel-track/export.py <<'PY'
# nightly carrier export (docker exec parcel-track python3 /app/export.py): the workers build their parts in
# shared memory and the parent writes them out and releases them
import sys
from multiprocessing import Pool, shared_memory
PART = 256 << 20
def build(n):
    shm = shared_memory.SharedMemory(create=True, size=PART)
    shm.buf[:16] = b"carrier-export.."
    name = shm.name
    shm.close()
    return name
def main():
    with Pool(6) as p:
        names = p.map(build, range(6))
    for name in names:
        shm = shared_memory.SharedMemory(name=name)
        sys.stdout.buffer.write(bytes(shm.buf[:16]))
        shm.close()
        shm.unlink()
if __name__ == "__main__":
    main()
PY
cat > /opt/depot-sync/sync.py <<'PY'
import random, time
rnd = random.Random(3)
while True:
    time.sleep(30)
    print(f"depot-sync: {rnd.randint(3, 25)} depot schedules refreshed", flush=True)
PY
docker rm -f parcel-track depot-sync >/dev/null 2>&1 || true
docker run -d --quiet --name depot-sync --restart=always --memory 256m \
  -v /opt/depot-sync:/app:ro python:3.12-alpine python3 -u /app/sync.py >/dev/null
docker run -d --quiet --name parcel-track --restart=always --memory 2g --memory-swap 2g --shm-size 2g \
  -v /srv/parcel-track:/data:ro -v /opt/parcel-track:/app:ro python:3.12-alpine python3 -u /app/app.py >/dev/null
for i in $(seq 1 30); do
    docker logs parcel-track 2>&1 | grep -q "serving lookups" && break
    sleep 1
done
# the database was always cached: read it once inside the container (charged to its cgroup)
docker exec parcel-track sh -c 'cat /data/tracking.db > /dev/null'
# segments left behind by export workers that crashed
docker exec parcel-track sh -c 'for s in 3f9a1c2e 8b04d7a1 c2e95f30 51d7ab09 e60c4b72 9a13f8d5; do
    dd if=/dev/zero of=/dev/shm/psm_$s bs=1M count=256 2>/dev/null; done'
