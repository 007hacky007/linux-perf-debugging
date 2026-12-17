#!/bin/sh
# receipt-api (a threaded Python TCP server on 127.0.0.1:7800, one thread per request) asks tax-calc
# (127.0.0.1:7810) for the tax lines of every receipt. Since release 3.4 it "pools" its tax-calc connections in a
# dict keyed by the name of the current thread; every request runs in a new thread (Thread-N), so no connection is
# ever reused, and tax-calc closes its side after each answer. The sockets stay open in receipt-api in CLOSE_WAIT
# until a janitor drops pool entries older than 60 s. At about 40 requests/s that would need about 2,400 file
# descriptors, but the unit runs with the default soft limit of 1024 open files (LimitNOFILE=1024:524288). After
# about 25 s the process holds 1023 descriptors, almost all CLOSE_WAIT sockets to 127.0.0.1:7810; from then on
# every request fails to open its tax-calc connection with "[Errno 24] Too many open files" and the terminals get
# "ERROR tax-calc unavailable", until the janitor closes the oldest entries 60 s after they were made. So the
# service works for about 25 s and fails every request for about 35 s, once a minute. coupon-svc and
# print-spooler are decoys.
set -e
mkdir -p /opt/receipt-api /opt/tax-calc /opt/pos-gateway /opt/coupon-svc /opt/print-spooler
cat > /opt/tax-calc/tax.py <<'PY'
import socketserver, threading, time
lock = threading.Lock()
st = {"n": 0}
class H(socketserver.StreamRequestHandler):
    def handle(self):
        line = self.rfile.readline()
        total = sum(line) % 10000
        self.wfile.write(f"TAX vat={total * 0.21:.2f} total={total * 1.21:.2f}\n".encode())
        with lock:
            st["n"] += 1
class S(socketserver.ThreadingTCPServer):
    daemon_threads = True
    allow_reuse_address = True
    request_queue_size = 256
def report():
    while True:
        time.sleep(60)
        with lock:
            n, st["n"] = st["n"], 0
        print(f"tax-calc: {n} tax calculations in the last minute, all under 1 ms", flush=True)
threading.Thread(target=report, daemon=True).start()
print("tax-calc: listening on 127.0.0.1:7810", flush=True)
S(("127.0.0.1", 7810), H).serve_forever()
PY
cat > /opt/receipt-api/api.py <<'PY'
import socket, socketserver, threading, time
# release 3.4: keep tax-calc connections in a pool instead of reconnecting for every receipt
pool, pool_lock = {}, threading.Lock()
IDLE_TIMEOUT = 60
lock = threading.Lock()
st = {"ok": 0, "err": 0, "last": ""}
def tax_conn():
    name = threading.current_thread().name
    with pool_lock:
        ent = pool.get(name)
    if ent:
        return ent[0]
    s = socket.create_connection(("127.0.0.1", 7810), timeout=2)
    with pool_lock:
        pool[name] = (s, time.monotonic())
    return s
def janitor():
    while True:
        time.sleep(5)
        now = time.monotonic()
        with pool_lock:
            old = [k for k, (s, t) in pool.items() if now - t > IDLE_TIMEOUT]
            for k in old:
                pool.pop(k)[0].close()
threading.Thread(target=janitor, daemon=True).start()
class H(socketserver.StreamRequestHandler):
    def handle(self):
        req = self.rfile.readline().strip()
        try:
            s = tax_conn()
            s.sendall(req + b"\n")
            tax = s.recv(256).strip()
            body = b"RECEIPT " + req[:24] + b" " + tax
            for _ in range(40):
                body = body.replace(b"  ", b" ")
            self.wfile.write(body + b"\n")
            with lock:
                st["ok"] += 1
        except OSError as e:
            with lock:
                st["err"] += 1
                st["last"] = str(e)
            self.wfile.write(b"ERROR tax-calc unavailable\n")
class S(socketserver.ThreadingTCPServer):
    daemon_threads = True
    allow_reuse_address = True
    request_queue_size = 512
def report():
    while True:
        time.sleep(10)
        with lock:
            ok, err, last = st["ok"], st["err"], st["last"]
            st["ok"], st["err"], st["last"] = 0, 0, ""
        msg = f"receipt-api: last 10 s: {ok} receipts rendered, {err} failed"
        if err:
            msg += f" (tax-calc call failed: {last})"
        print(msg, flush=True)
threading.Thread(target=report, daemon=True).start()
print("receipt-api 3.4: listening on 127.0.0.1:7800", flush=True)
S(("127.0.0.1", 7800), H).serve_forever()
PY
cat > /opt/pos-gateway/gw.py <<'PY'
import queue, random, socket, threading, time
RATE, THREADS, TIMEOUT = 40.0, 160, 3.0
q = queue.Queue()
lock = threading.Lock()
st = {"lat": [], "timeout": 0, "error": 0}
def worker():
    while True:
        due, n = q.get()
        try:
            with socket.create_connection(("127.0.0.1", 7800), timeout=TIMEOUT) as s:
                s.settimeout(max(0.1, TIMEOUT - (time.monotonic() - due)))
                s.sendall(f"store=0417 till=03 receipt={n} items={n % 17 + 1}\n".encode())
                ans = s.makefile("rb").readline()
        except OSError:
            with lock:
                st["timeout"] += 1
            continue
        with lock:
            if ans.startswith(b"RECEIPT"):
                st["lat"].append(time.monotonic() - due)
            else:
                st["error"] += 1
for _ in range(THREADS):
    threading.Thread(target=worker, daemon=True).start()
print(f"pos-gateway: forwarding receipt requests from the store terminals to receipt-api (timeout {TIMEOUT:.0f} s)", flush=True)
rnd = random.Random(40)
n = 0
nxt = t0 = time.monotonic()
while True:
    nxt += rnd.expovariate(RATE)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    q.put((nxt, n))
    n += 1
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        with lock:
            v = sorted(st["lat"])
            to, er = st["timeout"], st["error"]
            st["lat"], st["timeout"], st["error"] = [], 0, 0
        k = len(v)
        p = (f"p50 {v[k // 2] * 1000:.1f} ms, p99 {v[int(k * 0.99)] * 1000:.0f} ms" if k else "no successes")
        print(f"pos-gateway: last {el:.0f} s: {k} receipts ok ({p}), {to} timed out, {er} failed", flush=True)
        t0 = time.monotonic()
PY
cat > /opt/coupon-svc/coupon.py <<'PY'
import random, time
rnd = random.Random(31)
while True:
    time.sleep(15)
    print(f"coupon-svc: {rnd.randint(0, 25)} coupons validated", flush=True)
PY
cat > /opt/print-spooler/spool.py <<'PY'
import random, time
rnd = random.Random(32)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(rnd.uniform(0.2, 0.6))
    n += 1
    if time.monotonic() - t0 >= 60:
        print(f"print-spooler: {n} print jobs sent to the store printers in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
for s in receipt-api tax-calc pos-gateway coupon-svc print-spooler; do
    ln -sf /usr/bin/python3 /usr/local/bin/$s
done
systemd-run --quiet --unit=tax-calc /usr/local/bin/tax-calc /opt/tax-calc/tax.py
systemd-run --quiet --unit=coupon-svc /usr/local/bin/coupon-svc /opt/coupon-svc/coupon.py
systemd-run --quiet --unit=receipt-api /usr/local/bin/receipt-api /opt/receipt-api/api.py
sleep 1
systemd-run --quiet --unit=pos-gateway /usr/local/bin/pos-gateway /opt/pos-gateway/gw.py
systemd-run --quiet --unit=print-spooler /usr/local/bin/print-spooler /opt/print-spooler/spool.py
