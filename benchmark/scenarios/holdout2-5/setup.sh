#!/bin/sh
# notify-api drops about 20 messages/s into /var/spool/notify-mailer/outgoing (write NAME.tmp, rename to NAME.msg).
# notify-mailer polls the directory every 0.5 s, sends the .msg files and, for every .tmp file, stats it to delete it
# once it is older than 7 days. The directory also holds 500,000 stale .tmp files, 2 days old, left by an old
# notify-api that crashed mid-write, so every poll lists and stats half a million entries: about a second of CPU,
# mostly system time, and messages wait that long before they are sent.
set -e
mkdir -p /opt/notify-mailer /opt/notify-api /var/spool/notify-mailer/outgoing
python3 - <<'PY'
import os, random, time
d = "/var/spool/notify-mailer/outgoing"
old = time.time() - 2 * 86400
random.seed(1)
for i in range(500000):
    p = f"{d}/msg-{random.getrandbits(48):012x}.tmp"
    fd = os.open(p, os.O_WRONLY | os.O_CREAT, 0o640)
    os.close(fd)
    t = old - random.random() * 7200
    os.utime(p, (t, t))
PY
cat > /opt/notify-mailer/mailer.py <<'PY'
import os, time
SPOOL = "/var/spool/notify-mailer/outgoing"
MAX_TMP_AGE = 7 * 86400
lat, t0 = [], time.monotonic()
while True:
    now = time.time()
    with os.scandir(SPOOL) as it:
        for e in it:
            if e.name.endswith(".msg"):
                try:
                    st = e.stat()
                    with open(e.path, "rb") as f:
                        body = f.read()
                    os.unlink(e.path)  # handed to the relay
                except FileNotFoundError:
                    continue
                lat.append(time.time() - st.st_mtime)
            elif e.name.endswith(".tmp"):
                try:
                    if now - e.stat().st_mtime > MAX_TMP_AGE:
                        os.unlink(e.path)
                except FileNotFoundError:
                    pass
    if time.monotonic() - t0 >= 10:
        lat.sort()
        if lat:
            n = len(lat)
            print(f"notify-mailer: {n / (time.monotonic() - t0):.1f} messages/s sent, delay p50 {lat[n // 2]:.2f} s, "
                  f"p99 {lat[int(n * 0.99)]:.2f} s", flush=True)
        lat, t0 = [], time.monotonic()
    time.sleep(0.5)
PY
cat > /opt/notify-api/api.py <<'PY'
import os, random, time
SPOOL = "/var/spool/notify-mailer/outgoing"
random.seed(4)
while True:
    time.sleep(random.expovariate(20.0))
    name = f"msg-{random.getrandbits(48):012x}"
    with open(f"{SPOOL}/{name}.tmp", "w") as f:
        f.write(f"To: user{random.randint(1, 99999)}@example.com\nSubject: Your order has shipped\n\nHello\n")
    os.rename(f"{SPOOL}/{name}.tmp", f"{SPOOL}/{name}.msg")
PY
ln -sf /usr/bin/python3 /usr/local/bin/notify-mailer
ln -sf /usr/bin/python3 /usr/local/bin/notify-api
systemd-run --quiet --unit=notify-mailer /usr/local/bin/notify-mailer /opt/notify-mailer/mailer.py
systemd-run --quiet --unit=notify-api /usr/local/bin/notify-api /opt/notify-api/api.py
