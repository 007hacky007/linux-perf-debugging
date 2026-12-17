#!/bin/sh
# edge-gateway serves 16 client connections (each sends a request, waits for the answer, thinks about 100 ms) and
# writes one access-log line per request, synchronously, into the named pipe /run/edge-gateway/access.fifo. access-logd
# reads that pipe line by line and appends each line to /var/log/edge-gateway/access.log, and its config makes it
# fdatasync after every line ("never lose an access record"). A flush on this disk takes tens of ms, so access-logd
# drains only a few dozen lines per second; the pipe stays full and every edge-gateway request blocks in write() on
# it until access-logd has made room. CPU and memory are idle; the gateway's latency goes from about 1 ms to 0.3-0.6 s.
set -e
mkdir -p /opt/edge-gateway /opt/access-logd /run/edge-gateway /var/log/edge-gateway
[ -p /run/edge-gateway/access.fifo ] || mkfifo -m 0640 /run/edge-gateway/access.fifo
cat > /etc/access-logd.conf <<'EOF2'
# access-logd: ships edge-gateway's access log from its pipe to disk
input = /run/edge-gateway/access.fifo
output = /var/log/edge-gateway/access.log
# flush policy: every_line | interval (seconds) -- every_line since the audit finding AUD-212
fsync = every_line
EOF2
cat > /opt/access-logd/logd.py <<'PY'
import os, time
cfg = {}
for line in open("/etc/access-logd.conf"):
    line = line.split("#")[0].strip()
    if "=" in line:
        k, v = line.split("=", 1)
        cfg[k.strip()] = v.strip()
out = os.open(cfg["output"], os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o640)
every_line = cfg.get("fsync") == "every_line"
interval = 1.0 if every_line else float(cfg.get("fsync", "1"))
print(f"access-logd: {cfg['input']} -> {cfg['output']}, fsync {cfg.get('fsync')}", flush=True)
fifo = open(os.open(cfg["input"], os.O_RDWR), "rb")
n, t0, last_sync = 0, time.monotonic(), time.monotonic()
for rec in fifo:
    os.write(out, rec)
    if every_line or time.monotonic() - last_sync >= interval:
        os.fdatasync(out)
        last_sync = time.monotonic()
    n += 1
    if time.monotonic() - t0 >= 60:
        print(f"access-logd: {n} lines written in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
        if os.fstat(out).st_size > 100 << 20:
            os.ftruncate(out, 0)
PY
cat > /opt/edge-gateway/gateway.py <<'PY'
import hashlib, os, random, threading, time
CLIENTS = 16
log = os.open("/run/edge-gateway/access.fifo", os.O_WRONLY)
lock = threading.Lock()
lat = []
PATHS = ["/api/v1/cart", "/api/v1/product/%d", "/api/v1/search?q=%d", "/static/app.%d.js", "/api/v1/user/%d/orders"]
def client(n):
    rnd = random.Random(n)
    ip = f"10.{rnd.randrange(256)}.{rnd.randrange(256)}.{rnd.randrange(1, 255)}"
    while True:
        time.sleep(rnd.expovariate(10.0))
        t = time.monotonic()
        path = rnd.choice(PATHS).replace("%d", str(rnd.randrange(100000)))
        body = hashlib.sha256(path.encode() * 200).hexdigest()  # route, auth and proxy the request
        d = time.monotonic() - t
        os.write(log, (f'{ip} - - [{time.strftime("%d/%b/%Y:%H:%M:%S +0000", time.gmtime())}] "GET {path} HTTP/1.1" '
                       f'200 {len(body) * 37} {d * 1000:.3f} "-" "Mozilla/5.0 (X11; Linux x86_64)"\n').encode())
        d = time.monotonic() - t
        with lock:
            lat.append(d)
for i in range(CLIENTS):
    threading.Thread(target=client, args=(i,), daemon=True).start()
print(f"edge-gateway: serving {CLIENTS} client connections", flush=True)
t0 = time.monotonic()
while True:
    time.sleep(10)
    with lock:
        l = sorted(lat)
        lat.clear()
    el = time.monotonic() - t0
    t0 = time.monotonic()
    if l:
        n = len(l)
        print(f"edge-gateway: {n / el:.0f} req/s, p50 {l[n // 2] * 1000:.1f} ms, p99 {l[int(n * 0.99)] * 1000:.1f} ms, "
              f"max {l[-1] * 1000:.0f} ms", flush=True)
    else:
        print("edge-gateway: 0 req/s", flush=True)
PY
ln -sf /usr/bin/python3 /usr/local/bin/access-logd
ln -sf /usr/bin/python3 /usr/local/bin/edge-gateway
systemd-run --quiet --unit=access-logd /usr/local/bin/access-logd /opt/access-logd/logd.py
sleep 1
systemd-run --quiet --unit=edge-gateway /usr/local/bin/edge-gateway /opt/edge-gateway/gateway.py
