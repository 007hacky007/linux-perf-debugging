#!/bin/sh
# rates-api is a single-threaded socketserver.TCPServer, so it listens with the default request_queue_size of 5.
# rates-gateway opens bursts of 2-9 parallel connections per page; when a burst outruns the accept queue the kernel
# drops the SYN (ListenOverflows / ListenDrops) and the client retries after the 1 s SYN timeout. The server itself
# answers in about 3 ms and the host is idle.
set -e
mkdir -p /opt/rates-api /opt/rates-gateway
cat > /opt/rates-api/server.py <<'PY'
import socketserver, time
stats = {"n": 0, "busy": 0.0, "max": 0.0, "t0": time.monotonic()}
def price(pair):
    h = 0
    for i in range(12000):
        h = (h * 31 + i + len(pair)) & 0xFFFFFFFF
    return 1.0 + (h % 10000) / 100000
class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        s = time.monotonic()
        pair = self.rfile.readline().strip().decode() or "EURUSD"
        self.wfile.write(f"{pair} {price(pair):.5f}\n".encode())
        d = time.monotonic() - s
        stats["n"] += 1
        stats["busy"] += d
        stats["max"] = max(stats["max"], d)
        if time.monotonic() - stats["t0"] >= 10 and stats["n"]:
            print(f"rates-api: {stats['n']} requests in 10 s, service time avg {stats['busy'] / stats['n'] * 1000:.1f} ms,"
                  f" max {stats['max'] * 1000:.1f} ms", flush=True)
            stats.update(n=0, busy=0.0, max=0.0, t0=time.monotonic())
socketserver.TCPServer.allow_reuse_address = True
with socketserver.TCPServer(("127.0.0.1", 9300), Handler) as srv:
    srv.serve_forever()
PY
cat > /opt/rates-gateway/gateway.py <<'PY'
import random, socket, threading, time
PAIRS = ["EURUSD", "USDJPY", "GBPUSD", "USDCHF", "AUDUSD", "USDCAD", "NZDUSD", "EURGBP", "EURJPY"]
lat, lock = [], threading.Lock()
def fetch(pair):
    s = time.monotonic()
    try:
        with socket.create_connection(("127.0.0.1", 9300), timeout=10) as c:
            c.sendall(f"{pair}\n".encode())
            while c.recv(256):
                pass
    except OSError:
        pass
    with lock:
        lat.append(time.monotonic() - s)
random.seed(9)
t0 = time.monotonic()
while True:
    time.sleep(random.expovariate(8.0))
    for pair in random.sample(PAIRS, random.randint(2, 9)):
        threading.Thread(target=fetch, args=(pair,), daemon=True).start()
    if time.monotonic() - t0 >= 10:
        with lock:
            done, lat[:] = sorted(lat), []
        if done:
            n = len(done)
            print(f"rates-gateway: {n / (time.monotonic() - t0):.0f} calls/s to rates-api, p50 {done[n // 2] * 1000:.0f} ms, "
                  f"p95 {done[int(n * 0.95)] * 1000:.0f} ms, p99 {done[int(n * 0.99)] * 1000:.0f} ms, "
                  f"max {done[-1] * 1000:.0f} ms", flush=True)
        t0 = time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/rates-api
ln -sf /usr/bin/python3 /usr/local/bin/rates-gateway
systemd-run --quiet --unit=rates-api /usr/local/bin/rates-api /opt/rates-api/server.py
sleep 1
systemd-run --quiet --unit=rates-gateway /usr/local/bin/rates-gateway /opt/rates-gateway/gateway.py
