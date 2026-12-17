#!/bin/sh
# tariff-api is a prefork service: 8 worker processes, each with its own listening socket on 127.0.0.1:8740 bound
# with SO_REUSEPORT, so the kernel spreads new connections over the 8 sockets by a hash of the connection's
# addresses and ports. billing-run calls it about 80 times a second, a new connection per call, 2 s timeout.
# Shortly after start billing-run sends one malformed tariff code (48 digits and a slash); tariff-api validates
# codes with the regex ^([A-Z0-9]+-?)*$, which backtracks exponentially on it, so the worker that got that request
# spins at 100% of one CPU for ever and never calls accept() again. The kernel keeps hashing about one new
# connection in eight to that worker's socket: they wait in its accept queue (full after a few seconds: Recv-Q 129
# on that socket, TcpExtListenOverflows rising, later SYNs dropped) until billing-run gives up after 2 s.
# archive-verify is a strong but irrelevant lead: it reads a 2 GB archive with 8 threads of random direct I/O, so
# sda reads about 4 GB/s (17,000 reads/s, %util about 65%); tariff-api and billing-run never touch the disk.
set -e
mkdir -p /opt/tariff-api /opt/billing-run /opt/archive-verify /srv/archive
dd if=/dev/urandom of=/srv/archive/ledger-2025-q4.tar bs=1M count=2048 oflag=direct status=none
cat > /opt/tariff-api/api.py <<'PY'
import os, re, socket, sys, time
# tariff codes: groups of capitals and digits, optionally joined by dashes (DE-48-EXP)
CODE = re.compile(r"^([A-Z0-9]+-?)*$")
ZONES = {"Z1": 1.0, "Z2": 1.35, "Z3": 1.8, "Z4": 2.6}
WORKERS = 8
def price(code, grams, zone):
    base = sum(ord(ch) for ch in code) % 97 / 10 + 2.9
    p = base
    for step in range(1, 1 + min(grams, 30000) // 250):
        p += 0.11 * ZONES.get(zone, 3.0) / (1 + step * 0.01)
    return p
def worker(n):
    s = socket.socket()
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1)
    s.bind(("127.0.0.1", 8740))
    s.listen(128)
    while True:
        c, _ = s.accept()
        try:
            c.settimeout(5)
            req = c.recv(512).decode(errors="replace").split()
            if len(req) == 4 and req[0] == "QUOTE" and CODE.match(req[1]) and req[2].isdigit():
                c.sendall(b"OK %.2f\n" % price(req[1], int(req[2]), req[3]))
            else:
                c.sendall(b"ERR bad request\n")
        except OSError:
            pass
        finally:
            c.close()
pids = []
for i in range(WORKERS):
    pid = os.fork()
    if pid == 0:
        try:
            worker(i)
        finally:
            os._exit(1)
    pids.append(pid)
print(f"tariff-api: {WORKERS} workers listening on 127.0.0.1:8740 (pids {' '.join(map(str, pids))})", flush=True)
while True:
    pid, status = os.wait()
    print(f"tariff-api: worker {pid} exited with status {status}", flush=True)
PY
cat > /opt/billing-run/run.py <<'PY'
import queue, random, socket, threading, time
TARGET = ("127.0.0.1", 8740)
RATE = 80.0
TIMEOUT = 2.0
rnd = random.Random(23)
CODES = [f"{c}-{n:02d}-{s}" for c in ("DE", "CZ", "PL", "AT", "SK", "HU") for n in range(1, 41)
         for s in ("STD", "EXP")]
BAD = "PL" + "0" * 46 + "/"  # a partner's malformed code, sent once
lock = threading.Lock()
st = {"ok": [], "timeout": 0, "error": 0}
jobs = queue.Queue()
def call(code):
    t = time.monotonic()
    try:
        with socket.create_connection(TARGET, timeout=TIMEOUT) as s:
            s.settimeout(max(0.01, TIMEOUT - (time.monotonic() - t)))
            s.sendall(f"QUOTE {code} {rnd.randint(100, 30000)} Z{rnd.randint(1, 4)}\n".encode())
            reply = s.recv(64)
        with lock:
            if reply.startswith(b"OK"):
                st["ok"].append(time.monotonic() - t)
            else:
                st["error"] += 1
    except socket.timeout:
        with lock:
            st["timeout"] += 1
    except OSError:
        with lock:
            st["error"] += 1
def worker():
    while True:
        call(jobs.get())
for _ in range(48):
    threading.Thread(target=worker, daemon=True).start()
print(f"billing-run: calling tariff-api at {TARGET[0]}:{TARGET[1]}, about {RATE:.0f} calls/s", flush=True)
n = 0
t0 = nxt = time.monotonic()
while True:
    nxt += rnd.expovariate(RATE)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    n += 1
    jobs.put(BAD if n == 50 else rnd.choice(CODES))
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        with lock:
            ok = sorted(st["ok"])
            to, err = st["timeout"], st["error"]
            st.update(ok=[], timeout=0, error=0)
        total = len(ok) + to + err
        if total:
            line = (f"billing-run: {total} calls in the last {el:.0f} s, {to} timed out ({to * 100 / total:.1f}%), "
                    f"{err} errors")
            if ok:
                line += (f", ok calls p50 {ok[len(ok) // 2] * 1000:.1f} ms, p99 {ok[int(len(ok) * 0.99)] * 1000:.1f} ms")
            print(line, flush=True)
        t0 = time.monotonic()
PY
cat > /opt/archive-verify/verify.py <<'PY'
import mmap, os, random, threading, time
# re-reads last quarter's ledger archive block by block and checks it against its manifest
PATH = "/srv/archive/ledger-2025-q4.tar"
CHUNK = 256 * 1024
THREADS = 8
fd = os.open(PATH, os.O_RDONLY | os.O_DIRECT)
size = os.fstat(fd).st_size
chunks = size // CHUNK
lock = threading.Lock()
done = [0]
def reader(n):
    rnd = random.Random(n)
    buf = mmap.mmap(-1, CHUNK)
    while True:
        os.preadv(fd, [buf], rnd.randrange(chunks) * CHUNK)
        with lock:
            done[0] += 1
print(f"archive-verify: verifying {PATH} ({size >> 20} MB) with {THREADS} readers", flush=True)
for i in range(THREADS):
    threading.Thread(target=reader, args=(i,), daemon=True).start()
t0 = time.monotonic()
while True:
    time.sleep(60)
    with lock:
        n, done[0] = done[0], 0
    el = time.monotonic() - t0
    print(f"archive-verify: {n} chunks verified in the last minute ({n * CHUNK / el / 1e6:.0f} MB/s)", flush=True)
    t0 = time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/tariff-api
ln -sf /usr/bin/python3 /usr/local/bin/billing-run
ln -sf /usr/bin/python3 /usr/local/bin/archive-verify
systemd-run --quiet --unit=archive-verify /usr/local/bin/archive-verify /opt/archive-verify/verify.py
systemd-run --quiet --unit=tariff-api /usr/local/bin/tariff-api /opt/tariff-api/api.py
sleep 2
systemd-run --quiet --unit=billing-run /usr/local/bin/billing-run /opt/billing-run/run.py
