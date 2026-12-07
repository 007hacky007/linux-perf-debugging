#!/bin/sh
# quote-api: about 60 requests/s on 8 worker threads. Each request does about 1 ms of work in the server and then
# runs the fx-validate helper, a Python script, as a new process (fork + exec + interpreter start-up, about 50 ms
# of CPU and wall time). The helpers live for a few tens of ms each, so per-process tools (top, pidstat, ps) show
# quote-api itself using little CPU while the host is about half busy with short-lived processes.
set -e
mkdir -p /opt/quote-api/bin
cat > /opt/quote-api/bin/fx-validate <<'PY'
#!/usr/bin/python3
# fx-validate: checks a quote against the rate band and the restricted-pairs list; exit 0 if valid
import decimal, email.utils, hashlib, json, sys, urllib.parse
q = json.loads(sys.argv[1])
rate = decimal.Decimal(q["rate"])
band = {"EURUSD": (decimal.Decimal("0.9"), decimal.Decimal("1.6")), "GBPUSD": (decimal.Decimal("1.0"), decimal.Decimal("1.6"))}
lo, hi = band.get(q["pair"], (decimal.Decimal("0"), decimal.Decimal("1000000")))
restricted = {hashlib.sha256(p.encode()).hexdigest() for p in ("USDIRR", "USDKPW", "USDSYP")}
ok = lo <= rate <= hi and hashlib.sha256(q["pair"].encode()).hexdigest() not in restricted
sys.exit(0 if ok else 3)
PY
chmod 755 /opt/quote-api/bin/fx-validate
cat > /opt/quote-api/server.py <<'PY'
import json, queue, random, subprocess, threading, time
WORKERS = 8
RATE = 60.0
PAIRS = ["EURUSD", "USDJPY", "GBPUSD", "AUDUSD", "USDCHF"]
q = queue.Queue()
lock = threading.Lock()
lat, rejected = [], 0
def price(pair, n):
    h = 0
    for i in range(6000):
        h = (h * 131 + i + n) & 0xFFFFFFFF
    return 1.0 + (h % 5000) / 10000
def worker():
    global rejected
    while True:
        arrived, n = q.get()
        pair = PAIRS[n % len(PAIRS)]
        quote = {"pair": pair, "rate": f"{price(pair, n):.5f}", "id": n}
        rc = subprocess.run(["/opt/quote-api/bin/fx-validate", json.dumps(quote)]).returncode
        with lock:
            lat.append(time.monotonic() - arrived)
            if rc:
                rejected += 1
for _ in range(WORKERS):
    threading.Thread(target=worker, daemon=True).start()
random.seed(2)
nxt = t0 = time.monotonic()
n = 0
while True:
    nxt += random.expovariate(RATE)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    n += 1
    q.put((nxt, n))
    if time.monotonic() - t0 >= 10:
        with lock:
            done, lat[:] = sorted(lat), []
            rej, rejected = rejected, 0
        if done:
            k = len(done)
            print(f"quote-api: {k / (time.monotonic() - t0):.0f} req/s, p50 {done[k // 2] * 1000:.0f} ms, "
                  f"p99 {done[int(k * 0.99)] * 1000:.0f} ms, {rej} quotes rejected", flush=True)
        t0 = time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/quote-api
systemd-run --quiet --unit=quote-api /usr/local/bin/quote-api /opt/quote-api/server.py
