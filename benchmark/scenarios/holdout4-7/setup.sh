#!/bin/sh
# tile-render runs 8 CPU-bound worker processes, one per vCPU of this 8-vCPU VM. A one-shot "power saving" job,
# cpu-park, has taken CPUs 4-7 offline (/sys/devices/system/cpu/cpuN/online = 0): the kernel now runs on 4 CPUs, the
# 8 workers share them and tile-render renders about half as many tiles per second. All online CPUs are 100% busy and
# the load average is about 8, so the server looks like it simply needs more CPU.
set -e
mkdir -p /opt/tile-render /opt/geo-cache
cat > /usr/local/sbin/cpu-park <<'EOF2'
#!/bin/sh
# cpu-park: park idle vCPUs to cut the hypervisor's CPU-ready time (INFRA-881, energy profile "eco")
for c in 4 5 6 7; do
    [ -w /sys/devices/system/cpu/cpu$c/online ] && echo 0 > /sys/devices/system/cpu/cpu$c/online
done
echo "cpu-park: profile eco applied, CPUs 4-7 parked, $(nproc) CPUs online"
EOF2
chmod +x /usr/local/sbin/cpu-park
cat > /opt/tile-render/render.py <<'PY'
import multiprocessing as mp, time
WORKERS = 8
def render_tile(z, x, y):
    acc = 0
    for i in range(60000):
        acc = (acc * 1103515245 + i * z + x ^ y) & 0x7FFFFFFF
    return acc
def worker(i, count):
    t = 0
    while True:
        render_tile(14, i, t)
        t += 1
        with count.get_lock():
            count.value += 1
if __name__ == "__main__":
    count = mp.Value("q", 0)
    for i in range(WORKERS):
        mp.Process(target=worker, args=(i, count), daemon=True).start()
    print(f"tile-render: {WORKERS} render workers started", flush=True)
    last, t0 = 0, time.monotonic()
    while True:
        time.sleep(10)
        n = count.value
        el = time.monotonic() - t0
        print(f"tile-render: {(n - last) / el:.0f} tiles/s ({WORKERS} workers)", flush=True)
        last, t0 = n, time.monotonic()
PY
cat > /opt/geo-cache/cache.py <<'PY'
import random, time
rnd = random.Random(1)
tiles = {}
n, t0 = 0, time.monotonic()
while True:
    time.sleep(0.02)
    tiles[rnd.randrange(200000)] = rnd.getrandbits(64)
    n += 1
    if time.monotonic() - t0 >= 60:
        print(f"geo-cache: {len(tiles)} tiles indexed, {n} updates in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/tile-render
ln -sf /usr/bin/python3 /usr/local/bin/geo-cache
systemd-run --quiet --unit=cpu-park /usr/local/sbin/cpu-park
sleep 1
systemd-run --quiet --unit=geo-cache /usr/local/bin/geo-cache /opt/geo-cache/cache.py
systemd-run --quiet --unit=tile-render /usr/local/bin/tile-render /opt/tile-render/render.py
