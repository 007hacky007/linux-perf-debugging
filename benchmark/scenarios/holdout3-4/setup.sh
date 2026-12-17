#!/bin/sh
# sensor-collector receives about 200 sensor readings/s and appends each one to /srv/telemetry/readings.log with a
# plain write() (no fsync: losing the last seconds on a crash is acceptable). /srv/telemetry is an ext4 file system
# on a loop device (image on sda), mounted with the `sync` option, so every write() is synchronous: the data and the
# metadata are written and the disk cache flushed before write() returns. Each write takes tens of ms instead of
# microseconds, the collector's single writer stores only a fraction of the readings and drops the rest.
set -e
mkdir -p /var/lib/telemetry /srv/telemetry /opt/sensor-collector
truncate -s 2G /var/lib/telemetry/telemetry.img
LOOP=$(losetup --find --show --direct-io=on /var/lib/telemetry/telemetry.img)
mkfs.ext4 -q -L telemetry "$LOOP"
mount -o sync "$LOOP" /srv/telemetry
cat > /opt/sensor-collector/collector.py <<'PY'
import os, queue, random, threading, time
LOG = "/srv/telemetry/readings.log"
q = queue.Queue(maxsize=2000)
lock = threading.Lock()
st = {"in": 0, "drop": 0, "out": 0, "w": []}
def writer():
    fd = os.open(LOG, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o644)
    while True:
        line = q.get()
        t = time.monotonic()
        os.write(fd, line)
        d = time.monotonic() - t
        with lock:
            st["out"] += 1
            st["w"].append(d)
        if os.fstat(fd).st_size > 200 << 20:
            os.ftruncate(fd, 0)
threading.Thread(target=writer, daemon=True).start()
print(f"sensor-collector: storing readings in {LOG}", flush=True)
rnd = random.Random(3)
t0 = nxt = time.monotonic()
while True:
    nxt += rnd.expovariate(200.0)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    line = (f"{time.time():.3f} sensor={rnd.randrange(1, 4000):04d} temp={rnd.gauss(21, 4):.2f} "
            f"hum={rnd.uniform(20, 80):.1f} vib={rnd.expovariate(3):.3f}\n").encode()
    with lock:
        st["in"] += 1
    try:
        q.put_nowait(line)
    except queue.Full:
        with lock:
            st["drop"] += 1
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        with lock:
            w = sorted(st["w"])
            n_in, n_out, n_drop = st["in"], st["out"], st["drop"]
            st.update({"in": 0, "drop": 0, "out": 0, "w": []})
        line = (f"sensor-collector: {n_in / el:.0f} readings/s received, {n_out / el:.0f}/s stored, "
                f"{n_drop} dropped (queue full), queue {q.qsize()}")
        if w:
            line += f", write p50 {w[len(w) // 2] * 1000:.1f} ms, p99 {w[int(len(w) * 0.99)] * 1000:.1f} ms"
        print(line, flush=True)
        t0 = time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/sensor-collector
systemd-run --quiet --unit=sensor-collector /usr/local/bin/sensor-collector /opt/sensor-collector/collector.py
