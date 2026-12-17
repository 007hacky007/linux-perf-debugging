#!/bin/sh
# login-api (a host service, 16 workers with persistent connections) validates every login against session-store, a
# container published on 127.0.0.1:6400. The volume-backup job takes a "consistent" archive of the session-store
# volume every 30 s: it runs `docker pause session-store` (cgroup freezer: every process in the container stops),
# tars and compresses the volume (about 3 s), then `docker unpause`. Every login-api request that reaches
# session-store while it is frozen waits until the unpause, so login-api's p99 is about 3 s while its median stays at
# a few ms; between archives everything is fast and the server is idle.
set -e
mkdir -p /srv/session-store /var/backups/session-store /opt/login-api /opt/session-store /opt/volume-backup
python3 - <<'PY'
import base64, os
with open("/srv/session-store/sessions.db", "w") as f:
    for i in range(200000):
        f.write(f"sess:{i:08x} user={i * 7919 % 1000003} {base64.b64encode(os.urandom(180)).decode()}\n")
PY
cat > /opt/session-store/store.py <<'PY'
import socket, threading
sessions = {}
with open("/data/sessions.db") as f:
    for line in f:
        k, _, v = line.partition(" ")
        sessions[k] = v
print(f"session-store: {len(sessions)} sessions loaded, listening on 6400", flush=True)
def serve(c):
    f = c.makefile("rb")
    for line in f:
        v = sessions.get(line.strip().decode(), "NONE\n")
        c.sendall(v.encode() if isinstance(v, str) else v)
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("0.0.0.0", 6400))
s.listen(128)
while True:
    c, _ = s.accept()
    c.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    threading.Thread(target=serve, args=(c,), daemon=True).start()
PY
cat > /opt/login-api/api.py <<'PY'
import hashlib, queue, random, socket, threading, time
q = queue.Queue()
lock = threading.Lock()
lat = []
def worker(n):
    rnd = random.Random(n)
    while True:
        try:
            s = socket.create_connection(("127.0.0.1", 6400), timeout=30)
            break
        except OSError:
            time.sleep(1)
    s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    f = s.makefile("rb")
    while True:
        arrived = q.get()
        s.sendall(f"sess:{rnd.randrange(200000):08x}\n".encode())
        f.readline()
        hashlib.pbkdf2_hmac("sha256", b"pw", b"salt", 200)  # check the credentials
        with lock:
            lat.append(time.monotonic() - arrived)
for i in range(16):
    threading.Thread(target=worker, args=(i,), daemon=True).start()
print("login-api: 16 workers, sessions from session-store at 127.0.0.1:6400", flush=True)
rnd = random.Random(4)
t0 = nxt = time.monotonic()
while True:
    nxt += rnd.expovariate(120.0)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    q.put(nxt)
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        with lock:
            l = sorted(lat)
            lat.clear()
        if l:
            n = len(l)
            slow = sum(1 for x in l if x > 1)
            print(f"login-api: {n / el:.0f} logins/s, p50 {l[n // 2] * 1000:.1f} ms, p99 {l[int(n * 0.99)] * 1000:.0f} ms, "
                  f"max {l[-1] * 1000:.0f} ms, {slow} over 1 s", flush=True)
        t0 = time.monotonic()
PY
cat > /opt/volume-backup/volume-backup <<'EOF2'
#!/bin/sh
# volume-backup: consistent archive of the session-store volume every 30 s (RPO 1 min, OPS-4410)
# the container is paused while the volume is archived so the archive never holds a half-written file
SRC=/srv/session-store
DST=/var/backups/session-store
while true; do
    sleep 30
    t0=$(date +%s.%N)
    docker pause session-store >/dev/null
    tar -czf "$DST/session-store-$(date +%Y%m%d-%H%M%S).tar.gz" -C "$SRC" . 2>/dev/null
    docker unpause session-store >/dev/null
    t1=$(date +%s.%N)
    ls -1t "$DST"/session-store-*.tar.gz | tail -n +4 | xargs -r rm -f
    echo "volume-backup: session-store volume archived ($(du -sm "$SRC" | cut -f1) MB) in $(echo "$t0 $t1" | awk '{printf "%.1f", $2 - $1}') s"
done
EOF2
chmod +x /opt/volume-backup/volume-backup
docker rm -f session-store >/dev/null 2>&1 || true
docker run -d --quiet --name session-store --restart=always -p 127.0.0.1:6400:6400 \
  -v /srv/session-store:/data -v /opt/session-store:/app:ro python:3.12-alpine python3 -u /app/store.py >/dev/null
for i in $(seq 1 30); do
    docker logs session-store 2>&1 | grep -q listening && break
    sleep 1
done
ln -sf /usr/bin/python3 /usr/local/bin/login-api
systemd-run --quiet --unit=volume-backup /opt/volume-backup/volume-backup
systemd-run --quiet --unit=login-api /usr/local/bin/login-api /opt/login-api/api.py
