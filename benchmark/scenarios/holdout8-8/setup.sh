#!/bin/sh
# ingest-front is a prefork server: the master opens one listening socket (127.0.0.1:8300) and forks 256 workers
# (/etc/ingest-front.conf: workers = 256, raised from 8 "for the peak"). Every worker adds the shared listening
# socket to its own epoll set, level-triggered and without EPOLLEXCLUSIVE, and accepts non-blocking. So every new
# connection wakes all 256 workers (a thundering herd): one wins the accept(), the other 255 get EAGAIN and go back
# to epoll_wait. At about 1,200 connections/s that is about 300,000 futile wake-ups per second, which keeps the
# CPUs busy (mostly system time: wake-ups, context switches, epoll and accept) and makes the useful work wait in
# the run queue. edge-collector (the clients) and the TIME_WAIT sockets of the short connections are red herrings;
# metrics-relay is a decoy.
set -e
mkdir -p /opt/ingest-front /opt/edge-collector /opt/metrics-relay
cat > /etc/ingest-front.conf <<'EOF2'
# ingest-front
listen = 127.0.0.1:8300
backlog = 1024
# OPS-3381: raised from 8 so that the morning peak does not queue
workers = 256
EOF2
cat > /opt/ingest-front/front.py <<'PY'
import hashlib, os, select, socket, time
cfg = {}
for line in open("/etc/ingest-front.conf"):
    line = line.split("#")[0].strip()
    if "=" in line:
        k, v = (x.strip() for x in line.split("=", 1))
        cfg[k] = v
host, port = cfg["listen"].rsplit(":", 1)
WORKERS = int(cfg["workers"])
ls = socket.socket()
ls.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
ls.bind((host, int(port)))
ls.listen(int(cfg["backlog"]))
ls.setblocking(False)
def serve():
    ep = select.epoll()
    ep.register(ls.fileno(), select.EPOLLIN)
    conns = {}
    while True:
        for fd, ev in ep.poll():
            if fd == ls.fileno():
                try:
                    c, _ = ls.accept()
                except BlockingIOError:
                    continue
                c.setblocking(False)
                conns[c.fileno()] = c
                ep.register(c.fileno(), select.EPOLLIN)
                continue
            c = conns.pop(fd)
            ep.unregister(fd)
            try:
                data = c.recv(4096)
                h = data
                for _ in range(150):
                    h = hashlib.sha256(h).digest()
                c.setblocking(True)
                c.sendall(b"ACK " + h.hex()[:16].encode() + b"\n")
            except OSError:
                pass
            c.close()
print(f"ingest-front: listening on {host}:{port}, starting {WORKERS} workers", flush=True)
for i in range(WORKERS):
    if os.fork() == 0:
        serve()
        os._exit(0)
while True:
    os.wait()
PY
cat > /opt/edge-collector/collector.py <<'PY'
import queue, random, socket, threading, time
RATE, THREADS = 1200.0, 48
q = queue.Queue()
lock = threading.Lock()
lat, errs = [], [0]
def worker():
    while True:
        due, n = q.get()
        try:
            with socket.create_connection(("127.0.0.1", 8300), timeout=5) as s:
                s.sendall(f"batch={n} sensor-readings=64\n".encode())
                s.recv(256)
        except OSError:
            with lock:
                errs[0] += 1
            continue
        with lock:
            lat.append(time.monotonic() - due)
for _ in range(THREADS):
    threading.Thread(target=worker, daemon=True).start()
print(f"edge-collector: sending batches to ingest-front at about {RATE:.0f} per second", flush=True)
rnd = random.Random(1200)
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
            v = sorted(lat)
            lat.clear()
            e, errs[0] = errs[0], 0
        k = len(v)
        if k:
            print(f"edge-collector: last {el:.0f} s: {k} batches accepted by ingest-front, p50 {v[k // 2] * 1000:.1f} ms, "
                  f"p99 {v[int(k * 0.99)] * 1000:.1f} ms, max {v[-1] * 1000:.0f} ms, {e} errors", flush=True)
        t0 = time.monotonic()
PY
cat > /opt/metrics-relay/relay.py <<'PY'
import random, time
rnd = random.Random(21)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(0.5)
    n += rnd.randint(20, 40)
    if time.monotonic() - t0 >= 60:
        print(f"metrics-relay: {n} metrics relayed in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
for s in ingest-front edge-collector metrics-relay; do
    ln -sf /usr/bin/python3 /usr/local/bin/$s
done
systemd-run --quiet --unit=metrics-relay /usr/local/bin/metrics-relay /opt/metrics-relay/relay.py
systemd-run --quiet --unit=ingest-front /usr/local/bin/ingest-front /opt/ingest-front/front.py
sleep 2
systemd-run --quiet --unit=edge-collector /usr/local/bin/edge-collector /opt/edge-collector/collector.py
