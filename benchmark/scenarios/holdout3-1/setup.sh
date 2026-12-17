#!/bin/sh
# fraud-gateway scores every card transaction by calling risk-scorer over 8 persistent TCP connections to
# 127.0.0.1:7400. Each call sends the request header and the JSON body with two separate send() calls and then waits
# for the answer. The sockets keep Nagle's algorithm on (no TCP_NODELAY), so the small body is held back until the
# header is acknowledged; risk-scorer has nothing to send until it has the body, so it delays that ACK (delayed ACK,
# about 40 ms). Every call takes about 41 ms although risk-scorer scores a request in about 0.3 ms. The CPUs are idle.
set -e
mkdir -p /opt/fraud-gateway /opt/risk-scorer
cat > /opt/risk-scorer/scorer.py <<'PY'
import json, socketserver, threading, time
lock = threading.Lock()
stats = {"n": 0, "t": 0.0}
def score(txn):
    s = 0.0
    for i in range(1500):
        s += (txn["amount"] * (i % 7) + txn["merchant"] % (i + 3)) / (i + 1)
    return min(99, int(s) % 100)
class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        while True:
            line = self.rfile.readline()
            if not line:
                return
            length = 0
            while line not in (b"\r\n", b"\n", b""):
                if line.lower().startswith(b"content-length:"):
                    length = int(line.split(b":")[1])
                line = self.rfile.readline()
            body = self.rfile.read(length)
            t = time.monotonic()
            risk = score(json.loads(body))
            out = json.dumps({"risk": risk, "decision": "approve" if risk < 90 else "review"}).encode()
            d = time.monotonic() - t
            self.wfile.write(b"RSP/1.1 200 OK\r\nContent-Length: %d\r\n\r\n%s" % (len(out), out))
            with lock:
                stats["n"] += 1
                stats["t"] += d
class Server(socketserver.ThreadingTCPServer):
    daemon_threads = True
    allow_reuse_address = True
def report():
    while True:
        time.sleep(10)
        with lock:
            n, t = stats["n"], stats["t"]
            stats.update(n=0, t=0.0)
        if n:
            print(f"risk-scorer: scored {n} requests in 10 s, avg scoring time {t / n * 1000:.2f} ms", flush=True)
threading.Thread(target=report, daemon=True).start()
print("risk-scorer: listening on 127.0.0.1:7400", flush=True)
Server(("127.0.0.1", 7400), Handler).serve_forever()
PY
cat > /opt/fraud-gateway/gateway.py <<'PY'
import json, queue, random, socket, threading, time
SCORER = ("127.0.0.1", 7400)
CONNECTIONS = 8
q = queue.Queue()
lock = threading.Lock()
lat = []
def worker(n):
    rnd = random.Random(n)
    while True:
        try:
            s = socket.create_connection(SCORER)
            break
        except OSError:
            time.sleep(1)
    f = s.makefile("rb")
    while True:
        q.get()
        txn = {"card": "4%015d" % rnd.randrange(10**15), "amount": round(rnd.uniform(1, 900), 2),
               "merchant": rnd.randrange(1, 10**6), "country": rnd.choice(["CZ", "DE", "AT", "PL", "SK"])}
        body = json.dumps(txn).encode()
        t = time.monotonic()
        s.sendall(b"SCORE /v2/txn RSP/1.1\r\nHost: risk-scorer\r\nContent-Type: application/json\r\n"
                  b"Content-Length: %d\r\n\r\n" % len(body))
        s.sendall(body)
        length = 0
        line = f.readline()
        while line not in (b"\r\n", b"\n", b""):
            if line.lower().startswith(b"content-length:"):
                length = int(line.split(b":")[1])
            line = f.readline()
        f.read(length)
        d = time.monotonic() - t
        with lock:
            lat.append(d)
for i in range(CONNECTIONS):
    threading.Thread(target=worker, args=(i,), daemon=True).start()
print(f"fraud-gateway: {CONNECTIONS} connections to risk-scorer at {SCORER[0]}:{SCORER[1]}", flush=True)
rnd = random.Random(11)
t0 = nxt = time.monotonic()
while True:
    nxt += rnd.expovariate(60.0)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    q.put(1)
    if time.monotonic() - t0 >= 10:
        with lock:
            l = sorted(lat)
            lat.clear()
        if l:
            n = len(l)
            print(f"fraud-gateway: {n / (time.monotonic() - t0):.0f} txn/s, risk-scorer call p50 {l[n // 2] * 1000:.1f} ms, "
                  f"p99 {l[int(n * 0.99)] * 1000:.1f} ms, max {l[-1] * 1000:.1f} ms", flush=True)
        t0 = time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/risk-scorer
ln -sf /usr/bin/python3 /usr/local/bin/fraud-gateway
systemd-run --quiet --unit=risk-scorer /usr/local/bin/risk-scorer /opt/risk-scorer/scorer.py
sleep 1
systemd-run --quiet --unit=fraud-gateway /usr/local/bin/fraud-gateway /opt/fraud-gateway/gateway.py
