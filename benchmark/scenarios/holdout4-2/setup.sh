#!/bin/sh
# shop-frontend handles about 80 requests/s and opens a new TCP connection to price-svc (127.0.0.1:8081) for each
# one. The host firewall (table inet host-firewall, stateful) makes the kernel track every connection, and the server
# was rebuilt from a base image whose sysctl file caps the conntrack table at 8192 entries (net.netfilter.
# nf_conntrack_max), a value from a small-VM template. Every closed connection stays in the table in TIME_WAIT for
# 120 s, so about 9,000-10,000 entries are needed: the table is full, and the kernel drops the SYN of a new
# connection whenever no entry is free ("nf_conntrack: table full, dropping packet"). The client retransmits the SYN
# after 1 s and again after 3 s. Every entry lives 120 s, so the table empties and refills in the same rhythm: about
# every 2 minutes, for 20-30 s, no entry is free and requests take 1-3 s or fail; in between they take about 3 ms.
set -e
# entries left from an earlier run of this setup would distort the build-up
i=0
while [ "$(cat /proc/sys/net/netfilter/nf_conntrack_count 2>/dev/null || echo 0)" -gt 1000 ] && [ $i -lt 75 ]; do
    sleep 2; i=$((i + 1))
done
mkdir -p /opt/shop-frontend /opt/price-svc /opt/stock-sync
nft -f - <<'NFT'
table inet host-firewall {
    chain input {
        type filter hook input priority filter; policy accept;
        ct state established,related accept
        iif "lo" accept
        tcp dport 22 accept
        meta l4proto icmp accept
        meta l4proto ipv6-icmp accept
        counter
    }
}
NFT
cat /proc/sys/net/netfilter/nf_conntrack_max > /opt/shop-frontend/.ctm
cat > /etc/sysctl.d/70-conntrack.conf <<'EOF2'
# base image v3: conntrack sizing (from the 2 GB VM template)
net.netfilter.nf_conntrack_max = 8192
EOF2
sysctl -q -w net.netfilter.nf_conntrack_max=8192
cat > /opt/price-svc/price.py <<'PY'
import random, socketserver, threading, time
rnd = random.Random(1)
PRICES = {f"SKU{i:05d}": round(rnd.uniform(1, 900), 2) for i in range(50000)}
lock = threading.Lock()
served = [0]
class H(socketserver.StreamRequestHandler):
    def handle(self):
        line = self.rfile.readline().split()
        price = PRICES.get(line[1].decode(), 0) if len(line) == 2 else 0
        self.wfile.write(f"PRICE {price}\n".encode())
        self.wfile.flush()
        self.rfile.read()  # the client closes first
        with lock:
            served[0] += 1
class S(socketserver.ThreadingTCPServer):
    daemon_threads = True
    allow_reuse_address = True
    request_queue_size = 512
def report():
    while True:
        time.sleep(60)
        with lock:
            n, served[0] = served[0], 0
        print(f"price-svc: {n / 60:.0f} price lookups/s served, avg handling 0.2 ms", flush=True)
threading.Thread(target=report, daemon=True).start()
print("price-svc: listening on 127.0.0.1:8081", flush=True)
S(("127.0.0.1", 8081), H).serve_forever()
PY
cat > /opt/shop-frontend/frontend.py <<'PY'
import queue, random, socket, threading, time
q = queue.Queue()
lock = threading.Lock()
st = {"lat": [], "fail": 0}
def handle(rnd):
    s = socket.create_connection(("127.0.0.1", 8081), timeout=5)
    try:
        s.sendall(f"GET SKU{rnd.randrange(50000):05d}\n".encode())
        s.recv(256)
    finally:
        s.close()
def worker(n):
    rnd = random.Random(n)
    while True:
        arrived = q.get()
        try:
            handle(rnd)
            time.sleep(0.002)  # render the page
            with lock:
                st["lat"].append(time.monotonic() - arrived)
        except OSError:
            with lock:
                st["fail"] += 1
for i in range(256):
    threading.Thread(target=worker, args=(i,), daemon=True).start()
print("shop-frontend: 256 workers, prices from price-svc at 127.0.0.1:8081", flush=True)
rnd = random.Random(11)
t0 = nxt = time.monotonic()
while True:
    nxt += rnd.expovariate(80.0)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    q.put(nxt)
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        with lock:
            l = sorted(st["lat"])
            fail = st["fail"]
            st.update(lat=[], fail=0)
        if l:
            n = len(l)
            slow = sum(1 for x in l if x > 0.5)
            print(f"shop-frontend: {n / el:.0f} requests/s, p50 {l[n // 2] * 1000:.1f} ms, p90 {l[int(n * 0.9)] * 1000:.0f} ms, "
                  f"p99 {l[int(n * 0.99)] * 1000:.0f} ms, {slow} slower than 500 ms, {fail} failed (price-svc timeout)",
                  flush=True)
        t0 = time.monotonic()
PY
cat > /opt/stock-sync/sync.py <<'PY'
import os, random, time
rnd = random.Random(3)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(0.5)
    n += 1
    if time.monotonic() - t0 >= 60:
        print(f"stock-sync: {n * 40} stock levels refreshed in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/price-svc
ln -sf /usr/bin/python3 /usr/local/bin/shop-frontend
ln -sf /usr/bin/python3 /usr/local/bin/stock-sync
systemd-run --quiet --unit=price-svc /usr/local/bin/price-svc /opt/price-svc/price.py
systemd-run --quiet --unit=stock-sync /usr/local/bin/stock-sync /opt/stock-sync/sync.py
sleep 1
systemd-run --quiet --unit=shop-frontend /usr/local/bin/shop-frontend /opt/shop-frontend/frontend.py
sleep 120   # the table fills over about 110 s (8192 entries at about 80 new connections/s)
