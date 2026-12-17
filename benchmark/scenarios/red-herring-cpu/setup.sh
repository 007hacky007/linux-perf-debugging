#!/bin/sh
# checkout-api: bursty, about 0.25 CPU on average, in a unit with a 30% CPU quota, so its bursts are throttled.
# video-transcode: 6 CPU hogs at nice 19 on CPUs 2-7, apart from checkout-api's CPUs 0-1: busy, but not in the way.
set -e
mkdir -p /opt/checkout-api
cat > /opt/checkout-api/server.py <<'PY'
import random, time
random.seed(7)
lat, nxt, t0 = [], time.monotonic(), time.monotonic()
def work():
    x = 0
    for i in range(110000):
        x += i * i
    return x
while True:
    nxt += random.expovariate(25.0)
    now = time.monotonic()
    if nxt > now:
        time.sleep(nxt - now)
    work()
    lat.append(time.monotonic() - nxt)
    if time.monotonic() - t0 >= 10:
        lat.sort()
        print(f"checkout-api: {len(lat) / (time.monotonic() - t0):.0f} req/s, p50 {lat[len(lat) // 2] * 1000:.0f} ms, "
              f"p99 {lat[int(len(lat) * 0.99)] * 1000:.0f} ms", flush=True)
        lat, t0 = [], time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/checkout-api
systemd-run --quiet --unit=checkout-api -p CPUQuota=30% -p AllowedCPUs=0-1 /usr/local/bin/checkout-api /opt/checkout-api/server.py
systemd-run --quiet --unit=video-transcode -p CPUWeight=1 -p Nice=19 -p AllowedCPUs=2-7 stress-ng --cpu 6 --timeout 0 --quiet
