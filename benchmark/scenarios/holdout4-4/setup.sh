#!/bin/sh
# pricing-web asks quote-engine (127.0.0.1:7070, one connection per attempt) for a quote for each of its about 50
# requests/s. Its config gives each attempt a 60 ms timeout and retries a timed-out attempt 3 times at once. quote-
# engine is single-threaded, about 8 ms of CPU per quote (capacity about 120/s), and works through its accept queue
# in order, also for clients that have already given up. A short burst at start (about 150 requests/s for 20 s, the
# "09:00 peak") pushes quote-engine's queue past 60 ms; then every attempt times out, every request becomes 4
# attempts (about 200/s, more than quote-engine can do), the queue never drains and quote-engine spends all its CPU on
# answers nobody waits for. Without the retries the same server recovers within seconds of the burst.
set -e
mkdir -p /opt/quote-engine /opt/pricing-web /opt/fx-feed
cat > /etc/pricing-web.conf <<'EOF2'
# pricing-web
[upstream]
address = 127.0.0.1:7070
# a quote must be on the page within 250 ms (SLO-17): give each attempt 60 ms, retry up to 3 times
timeout_ms = 60
retries = 3
[server]
workers = 64
EOF2
cat > /opt/quote-engine/engine.py <<'PY'
import socket, time
def quote(sku):
    h = hash(sku)
    x = 0
    for i in range(33000):  # price model
        x = (x * 31 + i ^ h) & 0xFFFFFFFF
    return x % 100000 / 100
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 7070))
s.listen(4096)
print("quote-engine: listening on 127.0.0.1:7070", flush=True)
n, busy, t0 = 0, 0.0, time.monotonic()
while True:
    c, _ = s.accept()
    try:
        c.settimeout(1)
        req = c.recv(256)
        t = time.monotonic()
        if req.startswith(b"QUOTE "):
            c.sendall(f"OK {quote(req[6:].strip())}\n".encode())
        busy += time.monotonic() - t
        n += 1
    except OSError:
        pass
    finally:
        c.close()
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        print(f"quote-engine: {n / el:.0f} quotes/s computed, avg {busy / max(n, 1) * 1000:.1f} ms per quote, "
              f"busy {busy / el * 100:.0f}%", flush=True)
        n, busy, t0 = 0, 0.0, time.monotonic()
PY
cat > /opt/pricing-web/web.py <<'PY'
import configparser, queue, random, socket, threading, time
cfg = configparser.ConfigParser()
cfg.read("/etc/pricing-web.conf")
host, port = cfg["upstream"]["address"].rsplit(":", 1)
timeout = cfg["upstream"].getint("timeout_ms") / 1000
retries = cfg["upstream"].getint("retries")
workers = cfg["server"].getint("workers")
q = queue.Queue()
lock = threading.Lock()
st = {"lat": [], "fail": 0}
def attempt(sku):
    s = socket.socket()
    s.settimeout(timeout)
    try:
        s.connect((host, int(port)))
        s.sendall(f"QUOTE {sku}\n".encode())
        return s.recv(256)
    finally:
        s.close()
def worker(n):
    rnd = random.Random(n)
    while True:
        arrived = q.get()
        sku = f"SKU{rnd.randrange(100000):05d}"
        for _ in range(1 + retries):
            try:
                if attempt(sku):
                    with lock:
                        st["lat"].append(time.monotonic() - arrived)
                    break
            except OSError:
                pass
        else:
            with lock:
                st["fail"] += 1
for i in range(workers):
    threading.Thread(target=worker, args=(i,), daemon=True).start()
print(f"pricing-web: {workers} workers, quotes from {host}:{port} (timeout {timeout * 1000:.0f} ms, {retries} retries)",
      flush=True)
rnd = random.Random(6)
start = t0 = nxt = time.monotonic()
asked = 0
while True:
    rate = 150.0 if time.monotonic() - start < 20 else 50.0
    nxt += rnd.expovariate(rate)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    q.put(nxt)
    asked += 1
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        with lock:
            l = sorted(st["lat"])
            fail = st["fail"]
            st.update(lat=[], fail=0)
        line = f"pricing-web: {asked / el:.0f} quote requests/s, {len(l) / el:.1f}/s quoted, {fail / el:.1f}/s failed (upstream timeout)"
        if l:
            line += f", quote time p50 {l[len(l) // 2] * 1000:.0f} ms, p99 {l[int(len(l) * 0.99)] * 1000:.0f} ms"
        print(line, flush=True)
        asked, t0 = 0, time.monotonic()
PY
cat > /opt/fx-feed/feed.py <<'PY'
import random, time
rnd = random.Random(9)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(1)
    n += 1
    if time.monotonic() - t0 >= 60:
        print(f"fx-feed: {n * 12} rates updated in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/quote-engine
ln -sf /usr/bin/python3 /usr/local/bin/pricing-web
ln -sf /usr/bin/python3 /usr/local/bin/fx-feed
systemd-run --quiet --unit=fx-feed /usr/local/bin/fx-feed /opt/fx-feed/feed.py
systemd-run --quiet --unit=quote-engine /usr/local/bin/quote-engine /opt/quote-engine/engine.py
sleep 1
systemd-run --quiet --unit=pricing-web /usr/local/bin/pricing-web /opt/pricing-web/web.py
