#!/bin/sh
# pos-hub (host) calls store-backend at the store, 10.88.0.2:8080, through the VPN gateway. On this test host the
# gateway and the store are network namespaces: host --(posv0 / wan0)--> vpngw --(lan0 / eth0)--> store. The
# gateway's tunnel side (wan0) has an MTU of 1400; every other link is 1500, so both TCP ends negotiate an MSS of
# 1460. The gateway's firewall drops every ICMP message it would send except echo replies (a pentest finding), so
# its "fragmentation needed" errors never reach store-backend: a path-MTU black hole. Requests and small responses
# (under about 1.3 KB) pass; any response segment larger than 1400 bytes is dropped at the gateway, retransmitted
# at the same size and dropped again, so those calls hang until pos-hub's 10 s timeout. pos-hub sees a share of its
# calls time out while the rest take a few ms; store-backend logs sub-millisecond handling and clients going away.
set -e
mkdir -p /opt/pos-hub /opt/store-backend
ip netns add vpngw
ip netns add store
ip link add posv0 type veth peer name wan0 netns vpngw
ip addr add 10.88.1.1/30 dev posv0
ip link set posv0 up
ip -n vpngw link set lo up
ip -n vpngw addr add 10.88.1.2/30 dev wan0
ip -n vpngw link set wan0 mtu 1400
ip -n vpngw link set wan0 up
ip -n vpngw link add lan0 type veth peer name eth0 netns store
ip -n vpngw addr add 10.88.0.1/24 dev lan0
ip -n vpngw link set lan0 up
ip -n store link set lo up
ip -n store addr add 10.88.0.2/24 dev eth0
ip -n store link set eth0 up
ip -n store route add default via 10.88.0.1
ip route add 10.88.0.0/24 via 10.88.1.2 dev posv0
ip netns exec vpngw sysctl -q -w net.ipv4.ip_forward=1
ip netns exec vpngw nft -f - <<'EOF2'
table inet gw-filter {
    chain output {
        type filter hook output priority filter; policy accept;
        # no ICMP from the gateway except echo replies (pentest finding PT-2291)
        icmp type != echo-reply counter drop
    }
}
EOF2
cat > /opt/store-backend/backend.py <<'PY'
import json, random, socket, threading, time
lock = threading.Lock()
st = {"n": 0, "t": 0.0, "gone": 0}
rnd = random.Random(9)
def build(path):
    if path.startswith("/receipts"):
        n = rnd.randint(150, 900)
        rows = [{"receipt": f"R{rnd.getrandbits(40):010x}", "total": round(rnd.uniform(1, 400), 2),
                 "items": rnd.randint(1, 30), "till": rnd.randint(1, 12)} for _ in range(n)]
    elif path.startswith("/stock"):
        n = rnd.randint(15, 60)
        rows = [{"sku": rnd.randint(100000, 999999), "qty": rnd.randint(0, 80)} for _ in range(n)]
    else:
        n = rnd.randint(2, 8)
        rows = [{"sku": rnd.randint(100000, 999999), "price": round(rnd.uniform(0.5, 90), 2)} for _ in range(n)]
    return json.dumps({"rows": rows}).encode()
def handle(c):
    c.settimeout(20)
    try:
        f = c.makefile("rb")
        req = f.readline().decode(errors="replace").split()
        while True:
            h = f.readline()
            if not h or h in (b"\r\n", b"\n"):
                break
        t0 = time.monotonic()
        body = build(req[1] if len(req) > 1 else "/")
        took = time.monotonic() - t0
        head = (f"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {len(body)}\r\n"
                f"Connection: close\r\n\r\n").encode()
        with lock:
            st["n"] += 1
            st["t"] += took
        c.sendall(head + body)
    except OSError:
        with lock:
            st["gone"] += 1
    finally:
        c.close()
def report():
    while True:
        time.sleep(10)
        with lock:
            n, t, g = st["n"], st["t"], st["gone"]
            st.update(n=0, t=0.0, gone=0)
        if n:
            print(f"store-backend: {n} requests in the last 10 s, average handling time {t / n * 1000:.2f} ms, "
                  f"{g} responses not completed (client went away)", flush=True)
srv = socket.socket()
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("0.0.0.0", 8080))
srv.listen(256)
print("store-backend: listening on 8080", flush=True)
threading.Thread(target=report, daemon=True).start()
while True:
    c, _ = srv.accept()
    threading.Thread(target=handle, args=(c,), daemon=True).start()
PY
cat > /opt/pos-hub/hub.py <<'PY'
import random, socket, threading, time
HOST, PORT, TIMEOUT = "10.88.0.2", 8080, 10.0
CALLS = [("/prices?sku=", 75), ("/stock?store=", 10), ("/receipts?since=", 15)]
lock = threading.Lock()
st = {"ok": [], "timeout": 0, "error": 0}
def call(path):
    start = time.monotonic()
    s = socket.create_connection((HOST, PORT), timeout=TIMEOUT)
    try:
        s.sendall(f"GET {path} HTTP/1.1\r\nHost: store-backend\r\nConnection: close\r\n\r\n".encode())
        data = b""
        while True:
            left = TIMEOUT - (time.monotonic() - start)
            if left <= 0:
                raise socket.timeout()
            s.settimeout(left)
            b = s.recv(65536)
            if not b:
                break
            data += b
        head, _, body = data.partition(b"\r\n\r\n")
        for line in head.split(b"\r\n"):
            if line.lower().startswith(b"content-length:") and int(line.split(b":")[1]) != len(body):
                raise OSError("short response")
    finally:
        s.close()
    return time.monotonic() - start
def worker(n):
    rnd = random.Random(n)
    paths = [p for p, w in CALLS for _ in range(w)]
    while True:
        time.sleep(rnd.expovariate(1 / 0.25))
        path = rnd.choice(paths) + str(rnd.randint(1, 99999))
        try:
            took = call(path)
            with lock:
                st["ok"].append(took)
        except socket.timeout:
            with lock:
                st["timeout"] += 1
        except OSError:
            with lock:
                st["error"] += 1
for i in range(24):
    threading.Thread(target=worker, args=(i,), daemon=True).start()
print(f"pos-hub: 24 till sessions, store-backend at {HOST}:{PORT}", flush=True)
while True:
    time.sleep(10)
    with lock:
        ok = sorted(st["ok"])
        to, err = st["timeout"], st["error"]
        st.update(ok=[], timeout=0, error=0)
    n = len(ok)
    line = f"pos-hub: {n + to + err} calls to store-backend in the last 10 s: {n} ok"
    if n:
        line += f" (p50 {ok[n // 2] * 1000:.1f} ms, p99 {ok[int(n * 0.99)] * 1000:.1f} ms)"
    line += f", {to} timed out after {TIMEOUT:.0f} s, {err} failed"
    print(line, flush=True)
PY
ln -sf /usr/bin/python3 /usr/local/bin/pos-hub
ln -sf /usr/bin/python3 /usr/local/bin/store-backend
systemd-run --quiet --unit=store-backend -p NetworkNamespacePath=/run/netns/store \
  /usr/local/bin/store-backend /opt/store-backend/backend.py
sleep 1
systemd-run --quiet --unit=pos-hub /usr/local/bin/pos-hub /opt/pos-hub/hub.py
