#!/bin/sh
# beacon-ingest collects metrics from six services on this host over UDP (127.0.0.1:8125, statsd-style lines, about
# 25 metrics per datagram). Each service flushes its metrics once a second in a burst of about 60 datagrams sent
# back to back, much faster than beacon-ingest (single-threaded Python) parses them, so each burst briefly queues
# in beacon-ingest's socket receive buffer. A sysctl file ("socket memory" change for the edge proxies) set
# net.core.rmem_default to 16384, and beacon-ingest does not set SO_RCVBUF, so its socket gets a 16 KB receive
# buffer: room for only about 7 of these datagrams (each costs about 2.3 KB of buffer). The rest of every burst is
# dropped by the kernel (UdpRcvbufErrors / UdpInErrors, the socket's drop counter); with the default 212992 bytes a
# whole burst fits and nothing is lost. beacon-ingest uses about 1-2% of a CPU; the host is idle.
set -e
mkdir -p /opt/beacon-ingest /opt/app-metrics
echo "$(cat /proc/sys/net/core/rmem_default)" > /opt/beacon-ingest/.rmem
cat > /etc/sysctl.d/70-socket-buffers.conf <<'EOF2'
# smaller default socket receive buffers: the edge proxies hold ~40k idle connections (OPS-3318)
net.core.rmem_default = 16384
EOF2
echo 16384 > /proc/sys/net/core/rmem_default
cat > /opt/beacon-ingest/ingest.py <<'PY'
import socket, threading, time
lock = threading.Lock()
counts = {}
stats = {"metrics": 0, "datagrams": 0, "bad": 0}
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", 8125))
print("beacon-ingest: listening on udp 127.0.0.1:8125", flush=True)
def report():
    while True:
        time.sleep(10)
        with lock:
            m, d, b, src = stats["metrics"], stats["datagrams"], stats["bad"], len({k.split(".")[0] for k in counts})
            stats.update(metrics=0, datagrams=0, bad=0)
        print(f"beacon-ingest: {m / 10:.0f} metrics/s in {d / 10:.0f} datagrams/s from {src} sources, "
              f"{b} malformed lines", flush=True)
threading.Thread(target=report, daemon=True).start()
while True:
    data = s.recv(65535)
    n = bad = 0
    for line in data.split(b"\n"):
        try:
            name, rest = line.split(b":", 1)
            value, kind = rest.split(b"|", 1)
            key = name.decode()
            v = float(value)
            agg = counts.setdefault(key, [0, 0.0, kind])
            agg[0] += 1
            agg[1] += v
            n += 1
        except ValueError:
            bad += 1
    with lock:
        stats["metrics"] += n
        stats["datagrams"] += 1
        stats["bad"] += bad
PY
cat > /opt/app-metrics/emit.py <<'PY'
import random, socket, sys, time
name = sys.argv[1]
rnd = random.Random(name)
BURST, PER = 60, 25
keys = [f"{name}.{k}" for k in ("http.requests", "http.errors", "http.latency_ms", "db.queries", "db.latency_ms",
                                "cache.hits", "cache.misses", "queue.depth", "gc.pause_ms", "threads.busy")]
keys += [f"{name}.endpoint.{i}.latency_ms" for i in range(40)]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
time.sleep(rnd.random())
sent = dgrams = 0
t0 = nxt = time.monotonic()
print(f"{name}: sending metrics to beacon-ingest at 127.0.0.1:8125 every 1 s", flush=True)
while True:
    batch = []
    for _ in range(BURST):
        lines = [f"{rnd.choice(keys)}:{rnd.randint(1, 900)}|{rnd.choice('cgm')}" for _ in range(PER)]
        batch.append("\n".join(lines).encode())
    for payload in batch:
        s.sendto(payload, ("127.0.0.1", 8125))
    sent += BURST * PER
    dgrams += BURST
    if time.monotonic() - t0 >= 20:
        el = time.monotonic() - t0
        print(f"{name}: {sent} metrics in {dgrams} datagrams sent to beacon-ingest in the last {el:.0f} s "
              f"({sent / el:.0f}/s)", flush=True)
        sent = dgrams = 0
        t0 = time.monotonic()
    nxt += 1.0
    time.sleep(max(0.0, nxt - time.monotonic()))
PY
ln -sf /usr/bin/python3 /usr/local/bin/beacon-ingest
for app in cart-svc search-svc auth-svc media-svc promo-svc review-svc; do
    ln -sf /usr/bin/python3 /usr/local/bin/$app
done
systemd-run --quiet --unit=beacon-ingest /usr/local/bin/beacon-ingest /opt/beacon-ingest/ingest.py
sleep 1
for app in cart-svc search-svc auth-svc media-svc promo-svc review-svc; do
    systemd-run --quiet --unit=$app /usr/local/bin/$app /opt/app-metrics/emit.py $app
done
