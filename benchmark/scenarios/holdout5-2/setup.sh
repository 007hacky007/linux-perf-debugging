#!/bin/sh
# booking-api takes about 175 requests/s on 32 worker threads; each request asks seat-inventory (127.0.0.1:7700) for
# seat availability, which takes about 10 ms. Its configuration (/etc/booking-api.conf) sets pool_size = 2: it keeps
# only two connections to seat-inventory, and a worker must check one out of the pool for every query. At 175/s x
# 10 ms the two connections are busy about 85% of the time, so requests queue inside booking-api for a free
# connection (threads waiting in the pool's queue, futex), and the median and especially the p99 grow well above
# seat-inventory's 10 ms. seat-inventory is idle-ish and answers every query in about 10 ms; CPU is idle.
# fare-sync is a decoy.
set -e
mkdir -p /opt/booking-api /opt/seat-inventory /opt/fare-sync
cat > /etc/booking-api.conf <<'EOF2'
# booking-api
[server]
workers = 32

[seat-inventory]
address = 127.0.0.1:7700
pool_size = 2
timeout_ms = 2000
EOF2
cat > /opt/seat-inventory/inventory.py <<'PY'
import socket, threading, time
lock = threading.Lock()
st = {"n": 0, "t": 0.0, "max": 0.0}
def serve(c):
    c.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    f = c.makefile("rb")
    try:
        for line in f:
            t0 = time.monotonic()
            parts = line.split()
            time.sleep(0.0095)  # seat map lookup and hold record
            reply = b"AVAIL %s %d\n" % (parts[1] if len(parts) > 1 else b"-", (len(line) * 7919 + int(t0 * 1e6)) % 40)
            took = time.monotonic() - t0
            with lock:
                st["n"] += 1
                st["t"] += took
                st["max"] = max(st["max"], took)
            c.sendall(reply)
    except OSError:
        pass
    finally:
        c.close()
def report():
    while True:
        time.sleep(10)
        with lock:
            n, t, m = st["n"], st["t"], st["max"]
            st.update(n=0, t=0.0, max=0.0)
        if n:
            print(f"seat-inventory: {n} queries in the last 10 s, avg {t / n * 1000:.1f} ms, max {m * 1000:.1f} ms",
                  flush=True)
srv = socket.socket()
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", 7700))
srv.listen(128)
print("seat-inventory: listening on 127.0.0.1:7700", flush=True)
threading.Thread(target=report, daemon=True).start()
while True:
    c, _ = srv.accept()
    threading.Thread(target=serve, args=(c,), daemon=True).start()
PY
cat > /opt/booking-api/api.py <<'PY'
import configparser, queue, random, socket, threading, time
cfg = configparser.ConfigParser()
cfg.read("/etc/booking-api.conf")
inv = cfg["seat-inventory"]
host, port = inv["address"].rsplit(":", 1)
POOL = inv.getint("pool_size")
TIMEOUT = inv.getint("timeout_ms") / 1000
WORKERS = cfg["server"].getint("workers")
RATE = 175.0
class Pool:
    def __init__(self, size):
        self.free = queue.LifoQueue()
        for _ in range(size):
            self.free.put(self.connect())
    def connect(self):
        while True:
            try:
                s = socket.create_connection((host, int(port)), timeout=TIMEOUT)
                s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                return s, s.makefile("rb")
            except OSError:
                time.sleep(1)
    def query(self, msg):
        conn = self.free.get()
        try:
            conn[0].sendall(msg)
            return conn[1].readline()
        except OSError:
            conn[0].close()
            conn = self.connect()
            return b""
        finally:
            self.free.put(conn)
pool = Pool(POOL)
requests = queue.Queue()
lock = threading.Lock()
lat = []
def worker(n):
    rnd = random.Random(n)
    while True:
        arrived = requests.get()
        show, seat = rnd.randrange(400), rnd.randrange(900)
        pool.query(b"AVAIL show%d %d\n" % (show, seat))
        sum(i * i for i in range(300))  # price the seats and build the response
        with lock:
            lat.append(time.monotonic() - arrived)
for i in range(WORKERS):
    threading.Thread(target=worker, args=(i,), daemon=True).start()
print(f"booking-api: {WORKERS} workers, seat-inventory at {host}:{port}", flush=True)
rnd = random.Random(5)
t0 = nxt = time.monotonic()
while True:
    nxt += rnd.expovariate(RATE)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    requests.put(nxt)
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        with lock:
            l = sorted(lat)
            lat.clear()
        if l:
            n = len(l)
            print(f"booking-api: {n / el:.0f} req/s, p50 {l[n // 2] * 1000:.1f} ms, p99 {l[int(n * 0.99)] * 1000:.1f} ms, "
                  f"max {l[-1] * 1000:.0f} ms", flush=True)
        t0 = time.monotonic()
PY
cat > /opt/fare-sync/sync.py <<'PY'
import random, time
rnd = random.Random(8)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(2)
    n += rnd.randint(20, 60)
    if time.monotonic() - t0 >= 120:
        print(f"fare-sync: {n} fares refreshed in the last 2 minutes", flush=True)
        n, t0 = 0, time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/booking-api
ln -sf /usr/bin/python3 /usr/local/bin/seat-inventory
ln -sf /usr/bin/python3 /usr/local/bin/fare-sync
systemd-run --quiet --unit=seat-inventory /usr/local/bin/seat-inventory /opt/seat-inventory/inventory.py
systemd-run --quiet --unit=fare-sync /usr/local/bin/fare-sync /opt/fare-sync/sync.py
sleep 1
systemd-run --quiet --unit=booking-api /usr/local/bin/booking-api /opt/booking-api/api.py
