#!/bin/sh
# catalog-sync refreshes prices by asking price-cache (127.0.0.1:6390) for each SKU over one persistent TCP
# connection, one request at a time. The geoblock-sync job loaded a country blocklist into nftables as one rule per
# CIDR (about 5,500 rules, table inet geoblock, input hook) instead of a set, and with no early accept for loopback or
# established traffic. nftables evaluates the rules one by one for every packet that enters the host, loopback
# included, so every request and every reply pays a few hundred microseconds of CPU in softirq (nft_do_chain).
# catalog-sync's lookups slow down several times although both processes show little CPU of their own.
set -e
mkdir -p /opt/price-cache /opt/catalog-sync /var/lib/geoblock
python3 - <<'PY'
import random
rnd = random.Random(31)
seen = set()
with open("/var/lib/geoblock/blocklist.txt", "w") as f:
    f.write("# country blocklist (source: geo feed, 2026-12-07)\n")
    while len(seen) < 5500:
        a = rnd.choice([n for n in range(1, 224) if n not in (10, 127, 169, 172, 192)])
        net = f"{a}.{rnd.randrange(256)}.{rnd.randrange(0, 256, 4)}.0/{rnd.choice([22, 23, 24, 24, 24])}"
        if net not in seen:
            seen.add(net)
            f.write(net + "\n")
PY
cat > /usr/local/sbin/geoblock-sync <<'EOF2'
#!/bin/sh
# geoblock-sync: block inbound traffic from the countries on the geo feed (SEC-1180)
LIST=/var/lib/geoblock/blocklist.txt
OUT=/var/lib/geoblock/geoblock.nft
{
    echo "table inet geoblock {"
    echo "  chain input {"
    echo "    type filter hook input priority filter; policy accept;"
    grep -v '^#' "$LIST" | while read -r net; do echo "    ip saddr $net drop"; done
    echo "  }"
    echo "}"
} > "$OUT"
nft list table inet geoblock >/dev/null 2>&1 && nft delete table inet geoblock
nft -f "$OUT"
echo "geoblock-sync: loaded $(grep -vc '^#' "$LIST") blocked networks into table inet geoblock"
EOF2
chmod +x /usr/local/sbin/geoblock-sync
cat > /opt/price-cache/cache.py <<'PY'
import random, socket, threading, time
rnd = random.Random(4)
PRICES = {f"SKU{i:06d}": f"{rnd.uniform(1, 500):.2f}" for i in range(200000)}
lock = threading.Lock()
st = {"n": 0, "t": 0.0}
def serve(c):
    c.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    f = c.makefile("rb")
    for line in f:
        t = time.monotonic()
        price = PRICES.get(line.split()[1].decode(), "-") if line.startswith(b"GET ") else "ERR"
        d = time.monotonic() - t
        c.sendall(f"VAL {price}\n".encode())
        with lock:
            st["n"] += 1
            st["t"] += d
def report():
    while True:
        time.sleep(10)
        with lock:
            n, t = st["n"], st["t"]
            st.update(n=0, t=0.0)
        if n:
            print(f"price-cache: {n / 10:.0f} lookups/s served, avg handling time {t / n * 1e6:.1f} us", flush=True)
threading.Thread(target=report, daemon=True).start()
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 6390))
s.listen(64)
print(f"price-cache: {len(PRICES)} prices loaded, listening on 127.0.0.1:6390", flush=True)
while True:
    c, _ = s.accept()
    threading.Thread(target=serve, args=(c,), daemon=True).start()
PY
cat > /opt/catalog-sync/sync.py <<'PY'
import random, socket, time
rnd = random.Random(8)
while True:
    try:
        s = socket.create_connection(("127.0.0.1", 6390))
        break
    except OSError:
        time.sleep(1)
s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
f = s.makefile("rb")
print("catalog-sync: refreshing catalogue prices from price-cache at 127.0.0.1:6390", flush=True)
n, rt, t0 = 0, 0.0, time.monotonic()
while True:
    sku = f"SKU{rnd.randrange(200000):06d}"
    t = time.monotonic()
    s.sendall(f"GET {sku}\n".encode())
    f.readline()
    rt += time.monotonic() - t
    n += 1
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        print(f"catalog-sync: {n / el:.0f} lookups/s, avg lookup {rt / n * 1000:.3f} ms, "
              f"a full refresh of 200000 SKUs takes {200000 / (n / el) / 60:.1f} min", flush=True)
        n, rt, t0 = 0, 0.0, time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/price-cache
ln -sf /usr/bin/python3 /usr/local/bin/catalog-sync
systemd-run --quiet --unit=geoblock-sync --wait /usr/local/sbin/geoblock-sync >/dev/null
systemd-run --quiet --unit=price-cache /usr/local/bin/price-cache /opt/price-cache/cache.py
sleep 1
systemd-run --quiet --unit=catalog-sync /usr/local/bin/catalog-sync /opt/catalog-sync/sync.py
