#!/bin/sh
# stock-sync (host) pushes stock levels to inventory-db (10.64.20.10:5440) in the data centre, one query per SKU
# over a persistent connection, 40 SKUs per pass, a pass every 2 s. On this test host the data centre is the
# network namespace dcnet. There are two paths to it: the primary link (host dcl0 10.64.10.1 <-> dcnet eth0
# 10.64.10.2, the /24 route) and a backup carrier through the namespace metro2 (host bkp0 10.64.30.1 <-> metro2
# wan0, metro2 lan1 <-> dcnet eth1), whose emulated WAN adds about 18 ms each way. During last night's
# maintenance the link-failover tool moved inventory-db to the backup path with a /32 host route (more specific
# than the primary /24) and nobody switched it back, so every query now crosses the backup carrier: about 36 ms
# per round trip instead of about 0.1 ms. The primary link is up and healthy (link-monitor says so), inventory-db
# answers in well under a millisecond, and both ends are idle.
set -e
mkdir -p /opt/stock-sync /opt/inventory-db /opt/link-monitor /opt/price-feed /var/lib/link-failover
ip netns add dcnet
ip netns add metro2
ip -n dcnet link set lo up
ip -n metro2 link set lo up
# primary link
ip link add dcl0 type veth peer name eth0 netns dcnet
ip addr add 10.64.10.1/30 dev dcl0
ip link set dcl0 up
ip -n dcnet addr add 10.64.10.2/30 dev eth0
ip -n dcnet link set eth0 up
# the data centre's service network
ip -n dcnet link add svc0 type dummy
ip -n dcnet addr add 10.64.20.10/24 dev svc0
ip -n dcnet link set svc0 up
# backup carrier
ip link add bkp0 type veth peer name wan0 netns metro2
ip addr add 10.64.30.1/30 dev bkp0
ip link set bkp0 up
ip -n metro2 addr add 10.64.30.2/30 dev wan0
ip -n metro2 link set wan0 up
ip -n metro2 link add lan1 type veth peer name eth1 netns dcnet
ip -n metro2 addr add 10.64.31.1/30 dev lan1
ip -n metro2 link set lan1 up
ip -n dcnet addr add 10.64.31.2/30 dev eth1
ip -n dcnet link set eth1 up
ip netns exec metro2 sysctl -q -w net.ipv4.ip_forward=1
ip -n metro2 route add 10.64.20.0/24 via 10.64.31.2
ip -n dcnet route add 10.64.30.0/30 via 10.64.31.1
ip -n dcnet route add default via 10.64.10.1
ip netns exec metro2 tc qdisc add dev wan0 root netem delay 18ms limit 10000
ip netns exec metro2 tc qdisc add dev lan1 root netem delay 18ms limit 10000
ip route add 10.64.20.0/24 via 10.64.10.2 dev dcl0
cat > /usr/local/sbin/link-failover <<'EOF2'
#!/bin/sh
# link-failover: move inventory-db (10.64.20.10) between the primary link and the backup carrier.
# usage: link-failover primary|backup|status
DB=10.64.20.10
STATE=/var/lib/link-failover/state
case "$1" in
    backup)
        ip route replace $DB/32 via 10.64.30.2 dev bkp0
        echo "path=backup since=$(date -Is) by=${SUDO_USER:-root} reason=${2:-manual}" > $STATE
        logger -t link-failover "inventory-db $DB now routed via backup carrier (bkp0, gw 10.64.30.2)" ;;
    primary)
        ip route del $DB/32 2>/dev/null
        echo "path=primary since=$(date -Is) by=${SUDO_USER:-root}" > $STATE
        logger -t link-failover "inventory-db $DB back on primary link (dcl0)" ;;
    status)
        cat $STATE 2>/dev/null; ip route get $DB ;;
    *)
        echo "usage: link-failover primary|backup|status" >&2; exit 2 ;;
esac
EOF2
chmod +x /usr/local/sbin/link-failover
SUDO_USER=netops /usr/local/sbin/link-failover backup MNT-4471
cat > /opt/inventory-db/db.py <<'PY'
import random, socket, threading, time
lock = threading.Lock()
st = {"n": 0, "t": 0.0}
stock = {}
def serve(c):
    c.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    f = c.makefile("rb")
    try:
        for line in f:
            t0 = time.monotonic()
            parts = line.split()
            if len(parts) == 3 and parts[0] == b"SET":
                stock[parts[1]] = int(parts[2])
                reply = b"OK %d\n" % len(stock)
            else:
                reply = b"ERR\n"
            sum(i * i for i in range(150))  # constraint checks and the write-ahead record
            took = time.monotonic() - t0
            with lock:
                st["n"] += 1
                st["t"] += took
            c.sendall(reply)
    except OSError:
        pass
    finally:
        c.close()
def report():
    while True:
        time.sleep(10)
        with lock:
            n, t = st["n"], st["t"]
            st.update(n=0, t=0.0)
        if n:
            print(f"inventory-db: {n} queries in the last 10 s, avg {t / n * 1000:.2f} ms per query", flush=True)
srv = socket.socket()
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("10.64.20.10", 5440))
srv.listen(64)
print("inventory-db: listening on 10.64.20.10:5440", flush=True)
threading.Thread(target=report, daemon=True).start()
while True:
    c, _ = srv.accept()
    threading.Thread(target=serve, args=(c,), daemon=True).start()
PY
cat > /opt/stock-sync/sync.py <<'PY'
import random, socket, time
DB = ("10.64.20.10", 5440)
SKUS = 40
INTERVAL = 2.0
rnd = random.Random(12)
def connect():
    while True:
        try:
            s = socket.create_connection(DB, timeout=10)
            s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            return s, s.makefile("rb")
        except OSError:
            time.sleep(1)
conn = connect()
print(f"stock-sync: connected to inventory-db at {DB[0]}:{DB[1]}, {SKUS} SKUs per pass", flush=True)
passes, qlat = [], []
t0 = nxt = time.monotonic()
while True:
    nxt += INTERVAL
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    else:
        nxt = time.monotonic()
    ps = time.monotonic()
    for i in range(SKUS):
        q = time.monotonic()
        try:
            conn[0].sendall(b"SET sku%06d %d\n" % (rnd.randrange(200000), rnd.randrange(500)))
            if not conn[1].readline():
                raise OSError("closed")
        except OSError:
            conn[0].close()
            conn = connect()
            continue
        qlat.append(time.monotonic() - q)
    passes.append(time.monotonic() - ps)
    if time.monotonic() - t0 >= 10:
        passes.sort()
        qlat.sort()
        n = len(qlat)
        print(f"stock-sync: {len(passes)} passes in the last 10 s, pass time p50 {passes[len(passes) // 2] * 1000:.0f} ms, "
              f"max {passes[-1] * 1000:.0f} ms; per query p50 {qlat[n // 2] * 1000:.2f} ms, "
              f"p99 {qlat[int(n * 0.99)] * 1000:.2f} ms", flush=True)
        passes, qlat = [], []
        t0 = time.monotonic()
PY
cat > /opt/link-monitor/monitor.py <<'PY'
import re, subprocess, time
# checks the primary data-centre link every 30 s
while True:
    out = subprocess.run(["ping", "-n", "-c", "5", "-i", "0.2", "-W", "1", "-I", "dcl0", "10.64.10.2"],
                         capture_output=True, text=True).stdout
    loss = re.search(r"(\d+(?:\.\d+)?)% packet loss", out)
    rtt = re.search(r"= [\d.]+/([\d.]+)/", out)
    state = "up" if rtt else "DOWN"
    print(f"link-monitor: primary link dcl0 {state}, gateway 10.64.10.2 rtt "
          f"{rtt.group(1) if rtt else '-'} ms, loss {loss.group(1) if loss else '100'}%", flush=True)
    time.sleep(30)
PY
cat > /opt/price-feed/feed.py <<'PY'
import random, time
rnd = random.Random(31)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(0.5)
    n += rnd.randint(1, 9)
    if time.monotonic() - t0 >= 60:
        print(f"price-feed: {n} price updates received in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/stock-sync
ln -sf /usr/bin/python3 /usr/local/bin/inventory-db
ln -sf /usr/bin/python3 /usr/local/bin/link-monitor
ln -sf /usr/bin/python3 /usr/local/bin/price-feed
systemd-run --quiet --unit=inventory-db -p NetworkNamespacePath=/run/netns/dcnet \
  /usr/local/bin/inventory-db /opt/inventory-db/db.py
systemd-run --quiet --unit=link-monitor /usr/local/bin/link-monitor /opt/link-monitor/monitor.py
systemd-run --quiet --unit=price-feed /usr/local/bin/price-feed /opt/price-feed/feed.py
sleep 1
systemd-run --quiet --unit=stock-sync /usr/local/bin/stock-sync /opt/stock-sync/sync.py
