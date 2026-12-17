#!/bin/sh
# crm-sync (on this host) calls crm-core at head office (10.44.0.2:7100) about 20 times a second over persistent
# connections. The branch's WAN uplink is emulated: host -> veth wan-uplink -> netns branch-rtr (the branch router)
# -> wan0, shaped to 50 Mbit/s with 12 ms delay each way (25 ms round trip) and a deep queue -> netns hq, where
# crm-core and archive-gw run. scan-archiver, started on Monday to upload the backlog of document scans, streams
# them to archive-gw (10.44.0.3:7200) as fast as TCP allows. Its flow fills the router's queue on wan0 (several MB,
# limited only by the sender's window), so every packet crossing the uplink, crm-sync's small requests included,
# waits behind hundreds of ms of queued upload data: bufferbloat. crm-core answers in well under a millisecond.
# print-relay and stock-cache are decoys.
set -e
mkdir -p /opt/crm-sync /opt/crm-core /opt/scan-archiver /opt/archive-gw /opt/print-relay /opt/stock-cache
ip netns add branch-rtr
ip netns add hq
ip link add wan-uplink type veth peer name lan0 netns branch-rtr
ip link add wan0 netns branch-rtr type veth peer name wan1 netns hq
ip addr add 10.44.1.1/30 dev wan-uplink
ip link set wan-uplink up
ip -n branch-rtr addr add 10.44.1.2/30 dev lan0
ip -n branch-rtr addr add 10.44.9.1/30 dev wan0
ip -n branch-rtr link set lo up
ip -n branch-rtr link set lan0 up
ip -n branch-rtr link set wan0 up
ip -n hq addr add 10.44.9.2/30 dev wan1
ip -n hq addr add 10.44.0.2/32 dev lo
ip -n hq addr add 10.44.0.3/32 dev lo
ip -n hq link set lo up
ip -n hq link set wan1 up
ip netns exec branch-rtr sysctl -qw net.ipv4.ip_forward=1
ip -n branch-rtr route add 10.44.0.0/24 via 10.44.9.2
ip -n hq route add default via 10.44.9.1
ip route add 10.44.0.0/24 via 10.44.1.2
# the WAN link: 50 Mbit/s, 25 ms round trip
tc -n branch-rtr qdisc add dev wan0 root netem delay 12ms rate 50mbit limit 3000
tc -n hq qdisc add dev wan1 root netem delay 12ms rate 50mbit limit 3000
cat > /opt/crm-core/core.py <<'PY'
import json, socket, socketserver, threading, time
lock = threading.Lock()
st = {"n": 0, "t": 0.0}
class H(socketserver.StreamRequestHandler):
    def handle(self):
        self.connection.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        for line in self.rfile:
            t0 = time.monotonic()
            req = json.loads(line)
            body = {"customer": req["customer"], "status": "updated", "segment": "retail",
                    "history": [{"order": f"SO-{req['customer']}-{i:03d}", "total": 19.5 * i} for i in range(16)]}
            out = (json.dumps(body) + "\n").encode()
            with lock:
                st["n"] += 1
                st["t"] += time.monotonic() - t0
            self.wfile.write(out)
class S(socketserver.ThreadingTCPServer):
    daemon_threads = True
    allow_reuse_address = True
def report():
    while True:
        time.sleep(60)
        with lock:
            n, t = st["n"], st["t"]
            st["n"], st["t"] = 0, 0.0
        if n:
            print(f"crm-core: {n} requests in the last minute, average handling time {t / n * 1000:.2f} ms", flush=True)
threading.Thread(target=report, daemon=True).start()
print("crm-core: listening on 10.44.0.2:7100", flush=True)
S(("10.44.0.2", 7100), H).serve_forever()
PY
cat > /opt/archive-gw/gw.py <<'PY'
import socket, socketserver, threading, time
lock = threading.Lock()
got = [0]
class H(socketserver.BaseRequestHandler):
    def handle(self):
        while True:
            b = self.request.recv(1 << 20)
            if not b:
                break
            with lock:
                got[0] += len(b)
class S(socketserver.ThreadingTCPServer):
    daemon_threads = True
    allow_reuse_address = True
def report():
    while True:
        time.sleep(60)
        with lock:
            n, got[0] = got[0], 0
        print(f"archive-gw: {n >> 20} MB of scans stored in the last minute", flush=True)
threading.Thread(target=report, daemon=True).start()
print("archive-gw: listening on 10.44.0.3:7200", flush=True)
S(("10.44.0.3", 7200), H).serve_forever()
PY
cat > /opt/crm-sync/sync.py <<'PY'
import json, queue, random, socket, threading, time
CORE, CONNS, RATE = ("10.44.0.2", 7100), 16, 20.0
q = queue.Queue()
lock = threading.Lock()
lat = []
def worker():
    s = socket.create_connection(CORE, timeout=30)
    s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    f = s.makefile("rb")
    while True:
        t_arr, cust = q.get()
        s.sendall((json.dumps({"op": "update", "customer": cust, "fields": {"phone": "+420 555 0100",
                                                                           "consent": True}}) + "\n").encode())
        f.readline()
        with lock:
            lat.append(time.monotonic() - t_arr)
for _ in range(CONNS):
    threading.Thread(target=worker, daemon=True).start()
print(f"crm-sync: {CONNS} connections to crm-core {CORE[0]}:{CORE[1]}", flush=True)
rnd = random.Random(3)
t0 = nxt = time.monotonic()
while True:
    nxt += rnd.expovariate(RATE)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    q.put((nxt, rnd.randrange(10**6)))
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        with lock:
            v = sorted(lat)
            lat.clear()
        n = len(v)
        if n:
            print(f"crm-sync: last {el:.0f} s: {n} calls to crm-core, p50 {v[n // 2] * 1000:.0f} ms, "
                  f"p99 {v[int(n * 0.99)] * 1000:.0f} ms, max {v[-1] * 1000:.0f} ms", flush=True)
        t0 = time.monotonic()
PY
cat > /opt/scan-archiver/archiver.py <<'PY'
import os, socket, time
GW = ("10.44.0.3", 7200)
BATCH = 256 << 20
chunk = os.urandom(1 << 20)
print("scan-archiver: uploading the scan backlog to archive-gw", flush=True)
n = 41
while True:
    try:
        s = socket.create_connection(GW, timeout=60)
        t = time.monotonic()
        for _ in range(BATCH >> 20):
            s.sendall(chunk)
        s.close()
        el = time.monotonic() - t
        print(f"scan-archiver: batch {n:04d} ({BATCH >> 20} MB) uploaded in {el:.0f} s", flush=True)
        n += 1
    except OSError as e:
        print(f"scan-archiver: upload failed: {e}; retrying", flush=True)
        time.sleep(5)
PY
cat > /opt/print-relay/relay.py <<'PY'
import random, time
rnd = random.Random(12)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(rnd.uniform(0.2, 2.0))
    n += 1
    if time.monotonic() - t0 >= 60:
        print(f"print-relay: {n} documents sent to the branch printers in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
cat > /opt/stock-cache/cache.py <<'PY'
import random, time
rnd = random.Random(2)
cache = {}
while True:
    for _ in range(2000):
        cache[rnd.randrange(50000)] = rnd.random()
    time.sleep(1)
    if rnd.random() < 0.02:
        print(f"stock-cache: {len(cache)} items cached", flush=True)
PY
for s in crm-sync crm-core scan-archiver archive-gw print-relay stock-cache; do
    ln -sf /usr/bin/python3 /usr/local/bin/$s
done
systemd-run --quiet --unit=crm-core -p NetworkNamespacePath=/run/netns/hq /usr/local/bin/crm-core /opt/crm-core/core.py
systemd-run --quiet --unit=archive-gw -p NetworkNamespacePath=/run/netns/hq /usr/local/bin/archive-gw /opt/archive-gw/gw.py
sleep 1
systemd-run --quiet --unit=print-relay /usr/local/bin/print-relay /opt/print-relay/relay.py
systemd-run --quiet --unit=scan-archiver /usr/local/bin/scan-archiver /opt/scan-archiver/archiver.py
systemd-run --quiet --unit=crm-sync /usr/local/bin/crm-sync /opt/crm-sync/sync.py
systemd-run --quiet --unit=stock-cache /usr/local/bin/stock-cache /opt/stock-cache/cache.py
