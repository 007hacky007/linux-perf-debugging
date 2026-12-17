#!/bin/sh
# The order-export container pushes each order to erp-api (another container on the user-defined network erp-net)
# over a new TCP connection: send the order, read the answer, close. Closing first leaves each connection in
# TIME_WAIT on order-export's side for 60 s, holding its local port for that destination. The redeployed container
# was started with --sysctl net.ipv4.ip_local_port_range="40000 40499" (copied from a compose file that kept
# ephemeral ports clear of a firewall range): 500 ports in the container's own network namespace, where the host's
# range (32768-60999) does not apply. 500 ports / 60 s allow about 8 new connections per second to erp-api;
# order-export needs about 30 per second plus its backlog, so most connect() calls fail with EADDRNOTAVAIL
# ("Address not available" under musl) and its workers retry after 200 ms. tcp_tw_reuse (2: loopback only) does
# not apply to the bridge network. stock-feed and edi-poller are decoys.
set -e
command -v docker >/dev/null || { echo "setup: docker is not installed" >&2; exit 1; }
docker image inspect python:3.12-alpine >/dev/null 2>&1 || { echo "setup: image python:3.12-alpine is missing" >&2; exit 1; }
mkdir -p /opt/order-export /opt/erp-api /opt/stock-feed /opt/edi-poller
cat > /opt/erp-api/api.py <<'PY'
import socket, socketserver, threading, time
lock = threading.Lock()
st = {"n": 0, "t": 0.0}
class H(socketserver.StreamRequestHandler):
    def handle(self):
        line = self.rfile.readline()
        if not line:
            return
        t0 = time.monotonic()
        order = line.decode().strip().split(",")[0]
        out = f"OK {order} accepted\n".encode()
        with lock:
            st["n"] += 1
            st["t"] += time.monotonic() - t0
        self.wfile.write(out)
        self.wfile.flush()
        self.rfile.read()  # the client closes when it has the answer
class S(socketserver.ThreadingTCPServer):
    daemon_threads = True
    allow_reuse_address = True
    request_queue_size = 512
def report():
    while True:
        time.sleep(60)
        with lock:
            n, t = st["n"], st["t"]
            st["n"], st["t"] = 0, 0.0
        if n:
            print(f"erp-api: {n} orders accepted in the last minute, average handling time {t / n * 1000:.2f} ms",
                  flush=True)
threading.Thread(target=report, daemon=True).start()
print("erp-api: listening on port 7300", flush=True)
S(("0.0.0.0", 7300), H).serve_forever()
PY
cat > /opt/order-export/export.py <<'PY'
import queue, random, socket, threading, time
WORKERS, RATE, BACKLOG = 4, 30.0, 1500
while True:
    try:
        ERP = (socket.gethostbyname("erp-api"), 7300)
        break
    except OSError:
        time.sleep(1)
q = queue.Queue()
for i in range(BACKLOG):
    q.put(f"SO-{700000 + i}")
lock = threading.Lock()
st = {"ok": 0, "err": 0, "last": ""}
def push(order):
    while True:
        s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        try:
            s.settimeout(10)
            s.connect(ERP)
            s.sendall(f"{order},EUR,{random.randint(1, 900)}.00\n".encode())
            f = s.makefile("rb")
            f.readline()
            f.close()
            return
        except OSError as e:
            with lock:
                st["err"] += 1
                st["last"] = str(e)
            time.sleep(0.2)
        finally:
            s.close()
def worker():
    while True:
        order = q.get()
        push(order)
        with lock:
            st["ok"] += 1
for _ in range(WORKERS):
    threading.Thread(target=worker, daemon=True).start()
print(f"order-export: {WORKERS} workers, pushing orders to erp-api {ERP[0]}:{ERP[1]}, {q.qsize()} pending", flush=True)
rnd = random.Random(4)
n = 800000
t0 = nxt = time.monotonic()
while True:
    nxt += rnd.expovariate(RATE)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    q.put(f"SO-{n}")
    n += 1
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        with lock:
            ok, err, last = st["ok"], st["err"], st["last"]
            st["ok"], st["err"], st["last"] = 0, 0, ""
        msg = f"order-export: last {el:.0f} s: {ok} orders pushed ({ok / el:.1f}/s), backlog {q.qsize()}"
        if err:
            msg += f"; {err} connections to erp-api failed and were retried (last error: {last})"
        print(msg, flush=True)
        t0 = time.monotonic()
PY
cat > /opt/stock-feed/feed.py <<'PY'
import random, time
rnd = random.Random(3)
stock = {}
while True:
    for _ in range(500):
        stock[rnd.randrange(20000)] = rnd.randint(0, 300)
    time.sleep(1)
    if rnd.random() < 0.02:
        print(f"stock-feed: {len(stock)} stock levels tracked", flush=True)
PY
cat > /opt/edi-poller/poller.py <<'PY'
import random, time
rnd = random.Random(10)
while True:
    time.sleep(20)
    print(f"edi-poller: {rnd.randint(0, 6)} EDI messages fetched from the partner mailbox", flush=True)
PY
ln -sf /usr/bin/python3 /usr/local/bin/edi-poller
docker network create erp-net >/dev/null
docker run -d --name erp-api --network erp-net --restart unless-stopped -v /opt/erp-api:/app:ro \
  python:3.12-alpine python -u /app/api.py >/dev/null
docker run -d --name stock-feed --network erp-net --restart unless-stopped -v /opt/stock-feed:/app:ro \
  python:3.12-alpine python -u /app/feed.py >/dev/null
systemd-run --quiet --unit=edi-poller /usr/local/bin/edi-poller /opt/edi-poller/poller.py
sleep 1
docker run -d --name order-export --network erp-net --restart unless-stopped \
  --sysctl net.ipv4.ip_local_port_range="40000 40499" -v /opt/order-export:/app:ro \
  python:3.12-alpine python -u /app/export.py >/dev/null
