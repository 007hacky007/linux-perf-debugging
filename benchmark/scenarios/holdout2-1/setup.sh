#!/bin/sh
# statement-gen: a container whose 16 worker threads run every job in a child process (a short Python render step,
# about 0.15 s waiting and a little CPU). The container was started with --pids-limit 20: the main process and its
# 16 threads leave room for only 3 children, so most spawns fail with EAGAIN (cgroup pids.max) and the workers retry
# after a second.
set -e
mkdir -p /opt/statement-gen
cat > /opt/statement-gen/worker.py <<'PY'
import random, subprocess, sys, threading, time
WORKERS = 16
lock = threading.Lock()
stats = {"lat": [], "fail": 0, "err": ""}
go = threading.Event()
def worker(n):
    rnd = random.Random(n)
    go.wait()
    while True:
        acct = rnd.randint(100000, 999999)
        s = time.monotonic()
        while True:
            try:
                subprocess.run([sys.executable, "/app/render.py", str(acct)], check=True,
                               stdout=subprocess.DEVNULL)
                break
            except OSError as e:
                with lock:
                    stats["fail"] += 1
                    stats["err"] = str(e)
                time.sleep(1)
            except subprocess.CalledProcessError as e:
                with lock:
                    stats["fail"] += 1
                    stats["err"] = f"render exited with {e.returncode}"
                time.sleep(1)
        with lock:
            stats["lat"].append(time.monotonic() - s)
print(f"statement-gen: starting {WORKERS} workers", flush=True)
for i in range(WORKERS):
    threading.Thread(target=worker, args=(i,), daemon=True).start()
go.set()
t0 = time.monotonic()
while True:
    time.sleep(10)
    with lock:
        lat, fail, err = sorted(stats["lat"]), stats["fail"], stats["err"]
        stats.update(lat=[], fail=0)
    el = time.monotonic() - t0
    t0 = time.monotonic()
    if lat:
        n = len(lat)
        print(f"statement-gen: {n / el:.1f} statements/s, job time p50 {lat[n // 2]:.2f} s, "
              f"p99 {lat[int(n * 0.99)]:.2f} s", flush=True)
    else:
        print("statement-gen: 0 statements/s", flush=True)
    if fail:
        print(f"statement-gen: WARNING {fail} render attempts failed and were retried (last: {err})", flush=True)
PY
cat > /opt/statement-gen/render.py <<'PY'
import hashlib, sys, time
acct = sys.argv[1]
time.sleep(0.15)  # ledger lookup
h = hashlib.sha256(acct.encode())
for i in range(20000):
    h.update(b"%d" % i)
sys.stdout.write(f"statement {acct} {h.hexdigest()}\n")
PY
docker rm -f statement-gen >/dev/null 2>&1 || true
docker run -d --quiet --name statement-gen --pids-limit 20 --restart=always -v /opt/statement-gen:/app:ro \
  python:3.12-alpine python3 -u /app/worker.py >/dev/null
