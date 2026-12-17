#!/bin/sh
# sso-gateway verifies about 25 logins per second with 8 worker threads; each login hashes the password with
# PBKDF2-HMAC-SHA256 at the work factor from /etc/sso-gateway.conf. A password-policy change (SEC-1187) meant to
# raise the factor from 60,000 to 120,000 iterations, but the value written is 1,200,000: every verification now
# costs about a second of CPU in libcrypto's SHA-256 (hashlib.pbkdf2_hmac releases the GIL, so the 8 workers use
# all 8 CPUs). Capacity falls to about 8 logins per second; the rest wait in the queue and fail after 5 s.
# session-janitor and mfa-notifier are decoys.
set -e
mkdir -p /opt/sso-gateway /opt/session-janitor /opt/mfa-notifier
cat > /etc/sso-gateway.conf <<'EOF2'
# sso-gateway
workers = 8
request_timeout_s = 5

# password hashing: PBKDF2-HMAC-SHA256
# SEC-1187 (password policy v3): raise the work factor from 60,000 to 120,000 iterations
pbkdf2_iterations = 1200000
salt_bytes = 16
EOF2
cat > /opt/sso-gateway/gateway.py <<'PY'
import hashlib, hmac, os, queue, random, threading, time
cfg = {}
with open("/etc/sso-gateway.conf") as f:
    for line in f:
        line = line.split("#", 1)[0].strip()
        if "=" in line:
            k, v = line.split("=", 1)
            cfg[k.strip()] = v.strip()
WORKERS = int(cfg.get("workers", 8))
TIMEOUT = float(cfg.get("request_timeout_s", 5))
ITER = int(cfg.get("pbkdf2_iterations", 60000))
SALT = int(cfg.get("salt_bytes", 16))
RATE = 25.0
rnd = random.Random(7)
users = {f"user{i:05d}": (os.urandom(SALT), os.urandom(32)) for i in range(20000)}
names = list(users)
q = queue.Queue()
lock = threading.Lock()
st = {"ok": [], "timeout": 0}
def worker():
    while True:
        t_arr, user, pw = q.get()
        if time.monotonic() - t_arr > TIMEOUT:
            with lock:
                st["timeout"] += 1
            continue
        salt, stored = users[user]
        dk = hashlib.pbkdf2_hmac("sha256", pw, salt, ITER)
        hmac.compare_digest(dk, stored)
        with lock:
            st["ok"].append(time.monotonic() - t_arr)
for _ in range(WORKERS):
    threading.Thread(target=worker, daemon=True).start()
print(f"sso-gateway: {WORKERS} workers ready, {len(users)} accounts loaded", flush=True)
t0 = nxt = time.monotonic()
while True:
    nxt += rnd.expovariate(RATE)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    u = rnd.choice(names)
    q.put((nxt, u, (u + "-pw").encode()))
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        with lock:
            ok, to = sorted(st["ok"]), st["timeout"]
            st["ok"], st["timeout"] = [], 0
        n = len(ok)
        if n:
            print(f"sso-gateway: last {el:.0f} s: {n} logins ok, {to} failed after {TIMEOUT:.0f} s in the queue; "
                  f"ok p50 {ok[n // 2] * 1000:.0f} ms, p99 {ok[int(n * 0.99)] * 1000:.0f} ms; queue {q.qsize()}",
                  flush=True)
        else:
            print(f"sso-gateway: last {el:.0f} s: 0 logins ok, {to} failed after {TIMEOUT:.0f} s in the queue; "
                  f"queue {q.qsize()}", flush=True)
        t0 = time.monotonic()
PY
cat > /opt/session-janitor/janitor.py <<'PY'
import random, time
rnd = random.Random(4)
while True:
    time.sleep(30)
    print(f"session-janitor: {rnd.randint(200, 900)} expired sessions removed", flush=True)
PY
cat > /opt/mfa-notifier/notifier.py <<'PY'
import random, time
rnd = random.Random(9)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(rnd.uniform(0.05, 0.4))
    n += 1
    if time.monotonic() - t0 >= 60:
        print(f"mfa-notifier: {n} one-time codes sent in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/sso-gateway
ln -sf /usr/bin/python3 /usr/local/bin/session-janitor
ln -sf /usr/bin/python3 /usr/local/bin/mfa-notifier
systemd-run --quiet --unit=session-janitor /usr/local/bin/session-janitor /opt/session-janitor/janitor.py
systemd-run --quiet --unit=sso-gateway /usr/local/bin/sso-gateway /opt/sso-gateway/gateway.py
systemd-run --quiet --unit=mfa-notifier /usr/local/bin/mfa-notifier /opt/mfa-notifier/notifier.py
