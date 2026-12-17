#!/bin/sh
# fleet-poller polls 1,536 plant gateways (fd10:80::1:0 - fd10:80::6:ff, port 9100, all on the directly attached
# IPv6 network fd10:80::/64 behind plnt0; here gateway-sim answers for all of them in the netns plantnet) every
# 5 s, a new TCP connection each time. Every gateway needs a neighbour (NDP) entry on plnt0, but the kernel's IPv6
# neighbour table holds at most net.ipv6.neigh.default.gc_thresh3 = 1024 entries (the default; thresh1 128,
# thresh2 512). Entries that are in use stay REACHABLE (each poll confirms them, and an entry with a running timer
# is never dropped by the forced GC), so the first ~1,020 gateways keep their entries and for the other ~510 no
# entry can ever be created: neigh_create fails, the SYN is dropped ("neighbour: ndisc_cache: neighbor table
# overflow!" in dmesg, table_fulls in ip -s ntable), and every poll of those gateways times out after 2.5 s,
# cycle after cycle. The gateways are fine (they answer from inside plantnet). IPv6 keeps the full table away from
# the host's IPv4 management traffic (a separate table). telemetry-db and plant-alerts are decoys.
set -e
ip netns del plantnet 2>/dev/null || true
ip link del plnt0 2>/dev/null || true
mkdir -p /opt/fleet-poller /opt/gateway-sim /opt/telemetry-db /opt/plant-alerts
ip netns add plantnet
ip link add plnt0 type veth peer name gw0 netns plantnet
ip addr add fd10:80::1/64 dev plnt0 nodad
ip link set plnt0 up
ip -n plantnet link set lo up
ip -n plantnet link set gw0 up
python3 - <<'PY' | ip -n plantnet -batch -
for i in range(1536):
    print(f"addr add fd10:80::{1 + i // 256:x}:{i % 256:x}/64 dev gw0 nodad")
PY
cat > /opt/gateway-sim/sim.py <<'PY'
import asyncio, random
# stands in for the plant gateways' metrics endpoint: every address fd10:80::1:0 - fd10:80::6:ff answers on port 9100
BODY = "".join(f"gw_sensor_value{{ch=\"{c}\"}} {random.Random(c).uniform(0, 100):.3f}\n" for c in range(6)).encode()
async def handle(r, w):
    try:
        await r.readline()
        w.write(BODY)
        await w.drain()
    finally:
        w.close()
async def main():
    srv = await asyncio.start_server(handle, "::", 9100, backlog=1024)
    print("gateway-sim: answering for 1536 gateways on port 9100", flush=True)
    async with srv:
        await srv.serve_forever()
asyncio.run(main())
PY
cat > /opt/fleet-poller/poller.py <<'PY'
import asyncio, time
N = 1536
TARGETS = [f"fd10:80::{1 + i // 256:x}:{i % 256:x}" for i in range(N)]
CYCLE, TIMEOUT, CONCURRENCY = 5.0, 2.5, 512
st = {"lat": [], "fail": 0, "down": set()}
async def poll(ip, due, sem):
    async with sem:
        try:
            async with asyncio.timeout(TIMEOUT):
                r, w = await asyncio.open_connection(ip, 9100)
                w.write(b"GET /metrics\n")
                await w.drain()
                await r.read()
                w.close()
        except (OSError, TimeoutError):
            st["fail"] += 1
            st["down"].add(ip)
            return
        st["lat"].append(time.monotonic() - due)
def sample(ips):
    if not ips:
        return ""
    keyed = sorted(ips, key=lambda a: tuple(int(x, 16) for x in a.split("::")[1].split(":")))
    return ", e.g. " + ", ".join(keyed[:: max(1, len(keyed) // 3)][:3])
async def main():
    print(f"fleet-poller: polling {N} gateways every {CYCLE:.0f} s (timeout {TIMEOUT} s)", flush=True)
    sem = asyncio.Semaphore(CONCURRENCY)
    step = CYCLE / N
    loop = asyncio.get_running_loop()
    nxt = t0 = time.monotonic()
    i = 0
    tasks = set()
    while True:
        nxt += step
        d = nxt - time.monotonic()
        if d > 0:
            await asyncio.sleep(d)
        t = loop.create_task(poll(TARGETS[i % N], nxt, sem))
        tasks.add(t)
        t.add_done_callback(tasks.discard)
        i += 1
        if time.monotonic() - t0 >= 10:
            el = time.monotonic() - t0
            v = sorted(st["lat"])
            f, dset = st["fail"], st["down"]
            down = len(dset)
            st["lat"], st["fail"], st["down"] = [], 0, set()
            k = len(v)
            if k:
                print(f"fleet-poller: last {el:.0f} s: {k} polls ok, p50 {v[k // 2] * 1000:.1f} ms, "
                      f"p99 {v[int(k * 0.99)] * 1000:.0f} ms, max {v[-1] * 1000:.0f} ms; {f} polls timed out "
                      f"({down} gateways unreachable{sample(dset)})", flush=True)
            else:
                print(f"fleet-poller: last {el:.0f} s: no polls ok; {f} polls timed out ({down} gateways unreachable)", flush=True)
            t0 = time.monotonic()
asyncio.run(main())
PY
cat > /opt/telemetry-db/db.py <<'PY'
import random, time
rnd = random.Random(7)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(0.05)
    n += rnd.randint(300, 500)
    if time.monotonic() - t0 >= 60:
        print(f"telemetry-db: {n} samples written in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
cat > /opt/plant-alerts/alerts.py <<'PY'
import random, time
rnd = random.Random(9)
while True:
    time.sleep(30)
    print(f"plant-alerts: rules evaluated, {rnd.randint(0, 2)} alerts open", flush=True)
PY
for s in fleet-poller gateway-sim telemetry-db plant-alerts; do
    ln -sf /usr/bin/python3 /usr/local/bin/$s
done
systemd-run --quiet --unit=gateway-sim ip netns exec plantnet /usr/local/bin/gateway-sim /opt/gateway-sim/sim.py
systemd-run --quiet --unit=telemetry-db /usr/local/bin/telemetry-db /opt/telemetry-db/db.py
sleep 1
systemd-run --quiet --unit=fleet-poller /usr/local/bin/fleet-poller /opt/fleet-poller/poller.py
systemd-run --quiet --unit=plant-alerts /usr/local/bin/plant-alerts /opt/plant-alerts/alerts.py
