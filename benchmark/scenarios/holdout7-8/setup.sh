#!/bin/sh
# webhook-relay forwards about 60 partner webhooks per second to orders-hub (orders-hub.internal:7600, a name in
# /etc/hosts pointing at 127.0.0.1) and opens a new connection for each, so it resolves the name with getaddrinfo()
# every time. hosts: files dns, and no name cache runs. The security team's hosts-blocklist job (SEC-2231) merged
# a 160,000-line ad/malware blocklist into /etc/hosts (about 5 MB). glibc's files backend reads and parses the
# whole file on every lookup (it collects every address of a name, so it never stops early), about 20 ms of CPU
# per lookup: webhook-relay now needs more than a CPU and each webhook takes about 20-30 ms instead of about 1 ms.
# strace shows openat /etc/hosts and about 1,200 read() calls per webhook. partner-auth and dlq-replayer are decoys.
set -e
mkdir -p /opt/webhook-relay /opt/orders-hub /opt/partner-auth /opt/dlq-replayer /var/lib/hosts-blocklist
sed -i '/^# BEGIN sec-blocklist/,/^# END sec-blocklist/d; /^# BEGIN internal service names (config-mgmt)/,/^# END internal service names (config-mgmt)/d' /etc/hosts
cat >> /etc/hosts <<'EOF2'
# BEGIN internal service names (config-mgmt)
127.0.0.1 orders-hub.internal
127.0.0.1 partner-auth.internal
# END internal service names (config-mgmt)
EOF2
python3 - <<'PY'
import random
r = random.Random(2231)
a = ["ads", "track", "pixel", "metrics", "stat", "beacon", "click", "promo", "tag", "adserv", "telemetry", "banner",
     "popup", "affil", "count", "log", "cdn", "srv", "imp", "rtb"]
b = ["media", "net", "data", "cloud", "web", "zone", "hub", "link", "flow", "point", "sys", "grid"]
tld = ["com", "net", "io", "biz", "info", "co", "xyz", "top", "online", "site"]
seen = set()
with open("/var/lib/hosts-blocklist/blocklist.txt", "w") as f:
    f.write("# aggregated ad, tracking and malware domains (vendor feed 2024-11)\n")
    while len(seen) < 160000:
        d = f"{r.choice(a)}{r.randrange(1, 9999)}.{r.choice(b)}{r.choice(a)}-{r.choice(b)}.{r.choice(tld)}"
        if d not in seen:
            seen.add(d)
            f.write(f"0.0.0.0 {d}\n")
PY
cat > /usr/local/sbin/hosts-blocklist <<'SH'
#!/bin/sh
# hosts-blocklist: SEC-2231 - block ad, tracking and malware domains on all servers via /etc/hosts
# (run daily by config management; the feed is fetched to /var/lib/hosts-blocklist/blocklist.txt)
set -e
F=/var/lib/hosts-blocklist/blocklist.txt
sed -i '/^# BEGIN sec-blocklist/,/^# END sec-blocklist/d' /etc/hosts
{
    echo "# BEGIN sec-blocklist: managed by hosts-blocklist (SEC-2231), do not edit"
    grep -v '^#' "$F"
    echo "# END sec-blocklist"
} >> /etc/hosts
echo "hosts-blocklist: $(grep -vc '^#' "$F") blocked domains merged into /etc/hosts (SEC-2231)"
SH
chmod 755 /usr/local/sbin/hosts-blocklist
cat > /opt/orders-hub/hub.py <<'PY'
import socketserver, threading, time
lock = threading.Lock()
st = {"n": 0, "t": 0.0}
class H(socketserver.StreamRequestHandler):
    def handle(self):
        line = self.rfile.readline()
        t0 = time.monotonic()
        out = b"ACCEPTED " + line[:40].strip() + b"\n"
        with lock:
            st["n"] += 1
            st["t"] += time.monotonic() - t0
        self.wfile.write(out)
class S(socketserver.ThreadingTCPServer):
    daemon_threads = True
    allow_reuse_address = True
    request_queue_size = 256
def report():
    while True:
        time.sleep(60)
        with lock:
            n, t = st["n"], st["t"]
            st["n"], st["t"] = 0, 0.0
        if n:
            print(f"orders-hub: {n} order events accepted in the last minute, average {t / n * 1000:.3f} ms", flush=True)
threading.Thread(target=report, daemon=True).start()
print("orders-hub: listening on 127.0.0.1:7600", flush=True)
S(("127.0.0.1", 7600), H).serve_forever()
PY
cat > /opt/webhook-relay/relay.py <<'PY'
import queue, random, socket, threading, time
HUB, WORKERS, RATE = ("orders-hub.internal", 7600), 8, 60.0
q = queue.Queue()
lock = threading.Lock()
lat, errs = [], [0]
def worker():
    while True:
        t_arr, event = q.get()
        try:
            with socket.create_connection(HUB, timeout=5) as s:
                s.sendall(f"{event} payload={'x' * 200}\n".encode())
                s.makefile("rb").readline()
        except OSError:
            with lock:
                errs[0] += 1
            continue
        with lock:
            lat.append(time.monotonic() - t_arr)
for _ in range(WORKERS):
    threading.Thread(target=worker, daemon=True).start()
print(f"webhook-relay: {WORKERS} workers forwarding webhooks to {HUB[0]}:{HUB[1]}", flush=True)
rnd = random.Random(60)
n = 0
t0 = nxt = time.monotonic()
while True:
    nxt += rnd.expovariate(RATE)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    q.put((nxt, f"evt-{n:08d}"))
    n += 1
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        with lock:
            v = sorted(lat)
            lat.clear()
            e, errs[0] = errs[0], 0
        k = len(v)
        if k:
            print(f"webhook-relay: last {el:.0f} s: {k} webhooks forwarded, p50 {v[k // 2] * 1000:.1f} ms, "
                  f"p99 {v[int(k * 0.99)] * 1000:.1f} ms, max {v[-1] * 1000:.0f} ms, {e} errors, "
                  f"queue {q.qsize()}", flush=True)
        t0 = time.monotonic()
PY
cat > /opt/partner-auth/auth.py <<'PY'
import random, time
rnd = random.Random(14)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(rnd.uniform(0.05, 0.3))
    n += 1
    if time.monotonic() - t0 >= 60:
        print(f"partner-auth: {n} partner tokens validated in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
cat > /opt/dlq-replayer/replay.py <<'PY'
import random, time
rnd = random.Random(15)
while True:
    time.sleep(45)
    print(f"dlq-replayer: dead-letter queue checked, {rnd.randint(0, 3)} events replayed", flush=True)
PY
for s in webhook-relay orders-hub partner-auth dlq-replayer; do
    ln -sf /usr/bin/python3 /usr/local/bin/$s
done
systemd-run --quiet --unit=hosts-blocklist -p Type=oneshot -p RemainAfterExit=yes /usr/local/sbin/hosts-blocklist
systemd-run --quiet --unit=orders-hub /usr/local/bin/orders-hub /opt/orders-hub/hub.py
systemd-run --quiet --unit=partner-auth /usr/local/bin/partner-auth /opt/partner-auth/auth.py
sleep 1
systemd-run --quiet --unit=webhook-relay /usr/local/bin/webhook-relay /opt/webhook-relay/relay.py
systemd-run --quiet --unit=dlq-replayer /usr/local/bin/dlq-replayer /opt/dlq-replayer/replay.py
