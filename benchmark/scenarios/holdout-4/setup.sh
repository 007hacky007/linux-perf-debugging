#!/bin/sh
# Two containers pinned to the same CPU: geo-api (about 40% of a CPU in bursts of requests) and tile-reindex (two
# CPU-bound workers), both started with --cpuset-cpus=3. CPU 3 is saturated while the other 7 CPUs are idle.
set -e
docker rm -f geo-api tile-reindex >/dev/null 2>&1 || true
docker run -d --quiet --name geo-api --cpuset-cpus=3 --restart=unless-stopped python:3.12-alpine python3 -u -c "
import random, time
random.seed(3)
def lookup(n):
    return sum(i * i for i in range(n))
lat, nxt, t0 = [], time.monotonic(), time.monotonic()
while True:
    nxt += random.expovariate(50.0)
    now = time.monotonic()
    if nxt > now:
        time.sleep(nxt - now)
    lookup(74000)
    lat.append(time.monotonic() - nxt)
    if time.monotonic() - t0 >= 10:
        lat.sort()
        print(f'geo-api: {len(lat) / (time.monotonic() - t0):.0f} req/s, p50 {lat[len(lat) // 2] * 1000:.0f} ms, '
              f'p99 {lat[int(len(lat) * 0.99)] * 1000:.0f} ms', flush=True)
        lat, t0 = [], time.monotonic()
" >/dev/null
docker run -d --quiet --name tile-reindex --cpuset-cpus=3 --restart=unless-stopped python:3.12-alpine sh -c '
for w in 1 2; do python3 -c "
while True:
    sum(i * i for i in range(200000))
" & done; wait' >/dev/null
