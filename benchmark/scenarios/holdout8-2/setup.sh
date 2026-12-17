#!/bin/sh
# loyalty-api keeps a pool of 16 persistent connections to points-db (127.0.0.1:5480) and hands them out last in,
# first out, so the steady shop traffic (about 25 requests/s) only ever uses the top two or three, while the deeper
# ones are needed only when a partner batch (200 requests at once, every 40-50 s) arrives. The host firewall
# hardening (SEC-2207) set net.netfilter.nf_conntrack_tcp_timeout_established = 30 (default 432000) and
# nf_conntrack_tcp_loose = 0 (default 1), and the input chain of table inet host-guard drops ct state invalid.
# A pooled connection that has been idle for more than 30 s loses its conntrack entry; its next packet is not a
# SYN, loose = 0 forbids picking the flow up again, so conntrack marks it invalid and the firewall drops it (and
# every retransmission). The request waits for loyalty-api's 2 s read timeout, then it reconnects (a new SYN makes
# a new entry) and retries. So in every batch about a dozen requests take just over 2 s and the rest queue behind
# them, while points-db never sees the lost queries. ssh is accepted before the invalid rule. reward-mailer and
# shop-sessions are decoys.
set -e
nft delete table inet host-guard 2>/dev/null || true
mkdir -p /opt/loyalty-api /opt/points-db /opt/reward-mailer /opt/shop-sessions /var/lib/host-guard
if [ ! -f /var/lib/host-guard/sysctl.saved ]; then
    sysctl -n net.netfilter.nf_conntrack_tcp_timeout_established > /var/lib/host-guard/est.saved
    sysctl -n net.netfilter.nf_conntrack_tcp_loose > /var/lib/host-guard/loose.saved
    touch /var/lib/host-guard/sysctl.saved
fi
cat > /etc/sysctl.d/62-conntrack-hardening.conf <<'EOF2'
# SEC-2207 host firewall hardening (after the conntrack table filled up during the November SYN flood):
# expire idle flows quickly and never adopt connections that were not seen from their SYN.
net.netfilter.nf_conntrack_tcp_timeout_established = 30
net.netfilter.nf_conntrack_tcp_loose = 0
EOF2
sysctl -q -w net.netfilter.nf_conntrack_tcp_timeout_established=30
sysctl -q -w net.netfilter.nf_conntrack_tcp_loose=0
nft -f - <<'EOF2'
table inet host-guard {
    comment "SEC-2207 host firewall"
    chain input {
        type filter hook input priority filter; policy accept;
        tcp dport 22 accept comment "management access"
        ct state invalid counter drop comment "drop packets of unknown or expired flows"
        ct state established,related accept
        iifname "lo" accept
        icmp type echo-request limit rate 10/second accept
        tcp flags syn limit rate over 2000/second counter drop comment "SYN flood guard"
    }
}
EOF2
cat > /opt/points-db/db.py <<'PY'
import socketserver, threading, time
lock = threading.Lock()
st = {"n": 0, "t": 0.0}
class H(socketserver.StreamRequestHandler):
    def handle(self):
        for line in self.rfile:
            t0 = time.monotonic()
            uid = line.strip()[-6:]
            time.sleep(0.001)
            out = b"POINTS " + uid + b" " + str(int(uid or b"0") * 7 % 5000).encode() + b"\n"
            with lock:
                st["n"] += 1
                st["t"] += time.monotonic() - t0
            self.wfile.write(out)
            self.wfile.flush()
class S(socketserver.ThreadingTCPServer):
    daemon_threads = True
    allow_reuse_address = True
    request_queue_size = 128
def report():
    while True:
        time.sleep(30)
        with lock:
            n, t = st["n"], st["t"]
            st["n"], st["t"] = 0, 0.0
        if n:
            print(f"points-db: {n} queries in the last 30 s, average {t / n * 1000:.2f} ms, slowest under 5 ms", flush=True)
threading.Thread(target=report, daemon=True).start()
print("points-db: listening on 127.0.0.1:5480", flush=True)
S(("127.0.0.1", 5480), H).serve_forever()
PY
cat > /opt/loyalty-api/api.py <<'PY'
import queue, random, socket, threading, time
DB, POOL, WORKERS, TIMEOUT = ("127.0.0.1", 5480), 16, 32, 2.0
class Conn:
    def __init__(self):
        self.s = socket.create_connection(DB, timeout=TIMEOUT)
        self.f = self.s.makefile("rb")
    def query(self, uid):
        self.s.sendall(f"GET points u{uid:06d}\n".encode())
        line = self.f.readline()
        if not line:
            raise OSError("connection closed")
        return line
    def close(self):
        try:
            self.s.close()
        except OSError:
            pass
pool, cv = [Conn() for _ in range(POOL)], threading.Condition()
lock = threading.Lock()
st = {"lat": [], "reconnects": 0}
def checkout():
    with cv:
        while not pool:
            cv.wait()
        return pool.pop()          # last in, first out
def checkin(c):
    with cv:
        pool.append(c)
        cv.notify()
def handle(uid):
    c = checkout()
    try:
        try:
            c.query(uid)
        except OSError as e:
            with lock:
                st["reconnects"] += 1
            print(f"loyalty-api: WARNING points-db query failed on a pooled connection ({e}), reconnecting", flush=True)
            c.close()
            c = Conn()
            c.query(uid)
    finally:
        checkin(c)
q = queue.Queue()
def worker():
    while True:
        due, uid = q.get()
        try:
            handle(uid)
        except OSError:
            continue
        with lock:
            st["lat"].append(time.monotonic() - due)
for _ in range(WORKERS):
    threading.Thread(target=worker, daemon=True).start()
def batches():
    rnd = random.Random(99)
    time.sleep(33)
    while True:
        now = time.monotonic()
        for _ in range(200):
            q.put((now, rnd.randrange(1000000)))
        time.sleep(rnd.uniform(40, 50))
threading.Thread(target=batches, daemon=True).start()
print(f"loyalty-api: {WORKERS} workers, {POOL} pooled connections to points-db at {DB[0]}:{DB[1]}", flush=True)
rnd = random.Random(25)
nxt = t0 = time.monotonic()
while True:
    nxt += rnd.expovariate(25.0)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    q.put((nxt, rnd.randrange(1000000)))
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        with lock:
            v = sorted(st["lat"])
            r = st["reconnects"]
            st["lat"], st["reconnects"] = [], 0
        k = len(v)
        if k:
            slow = sum(1 for x in v if x > 1.0)
            print(f"loyalty-api: last {el:.0f} s: {k} requests, p50 {v[k // 2] * 1000:.1f} ms, "
                  f"p99 {v[int(k * 0.99)] * 1000:.0f} ms, max {v[-1] * 1000:.0f} ms, {slow} over 1 s, "
                  f"{r} reconnects", flush=True)
        t0 = time.monotonic()
PY
cat > /opt/reward-mailer/mailer.py <<'PY'
import random, time
rnd = random.Random(11)
while True:
    time.sleep(20)
    print(f"reward-mailer: {rnd.randint(0, 12)} reward emails queued", flush=True)
PY
cat > /opt/shop-sessions/sessions.py <<'PY'
import random, time
rnd = random.Random(12)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(rnd.uniform(0.02, 0.1))
    n += 1
    if time.monotonic() - t0 >= 60:
        print(f"shop-sessions: {n} sessions refreshed in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
for s in loyalty-api points-db reward-mailer shop-sessions; do
    ln -sf /usr/bin/python3 /usr/local/bin/$s
done
systemd-run --quiet --unit=points-db /usr/local/bin/points-db /opt/points-db/db.py
systemd-run --quiet --unit=reward-mailer /usr/local/bin/reward-mailer /opt/reward-mailer/mailer.py
sleep 1
systemd-run --quiet --unit=loyalty-api /usr/local/bin/loyalty-api /opt/loyalty-api/api.py
systemd-run --quiet --unit=shop-sessions /usr/local/bin/shop-sessions /opt/shop-sessions/sessions.py
