#!/bin/sh
# report-publisher rewrites one of 40 partner report files under /srv/exports/partners about 10 times a second,
# in place (open with O_WRONLY|O_TRUNC, write about 20 KB, close). share-sync mirrors that directory to the DR
# share: it reads each file and then takes a read lease on it (fcntl F_SETLEASE F_RDLCK) to be told when the file
# changes. When report-publisher opens a leased file for writing, the kernel starts a lease break and blocks the
# open (__break_lease) until the lease holder gives the lease up (or fs.lease-break-time, 45 s, runs out).
# share-sync ignores the break signal (SIGIO) and handles breaks only in its sweep, once a second, where it
# releases the broken leases, re-mirrors the files and takes new leases. So almost every publish waits for the
# next sweep: report-publisher manages about one report per second, each write taking up to a second. CPU, disk
# and memory are idle; there are no flocks or POSIX locks involved.
set -e
[ "$(cat /proc/sys/fs/leases-enable)" = 1 ] || { echo "setup: fs.leases-enable is not 1" >&2; exit 1; }
mkdir -p /opt/report-publisher /opt/share-sync /opt/metrics-push /srv/exports/partners /var/lib/share-sync/mirror
python3 - <<'PY'
import random
rnd = random.Random(5)
for i in range(40):
    rows = ["partner,sku,qty,amount"] + [f"P{i:03d},{rnd.randrange(10**6):06d},{rnd.randint(1, 90)},"
                                         f"{rnd.uniform(1, 900):.2f}" for _ in range(800)]
    with open(f"/srv/exports/partners/partner-{i:03d}.csv", "w") as f:
        f.write("\n".join(rows) + "\n")
PY
cat > /opt/share-sync/sync.py <<'PY'
import fcntl, os, signal, time
# Mirrors /srv/exports/partners to the DR share. A read lease on each mirrored file tells us when it changes;
# lease breaks are collected and handled in the sweep, so a burst of changes costs one copy.
F_SETLEASE, F_GETLEASE = 1024, 1025
SRC, DST = "/srv/exports/partners", "/var/lib/share-sync/mirror"
SWEEP = 1.0
signal.signal(signal.SIGIO, lambda signum, frame: None)
held = {}
copied, t0 = 0, time.monotonic()
print(f"share-sync: mirroring {SRC} to the DR share, sweep every {SWEEP:.0f} s", flush=True)
while True:
    start = time.monotonic()
    changing = set()  # copied on the next sweep, once the writer is done
    for name, fd in list(held.items()):
        try:
            if fcntl.fcntl(fd, F_GETLEASE) != fcntl.F_RDLCK:  # being broken: the file is changing
                fcntl.fcntl(fd, F_SETLEASE, fcntl.F_UNLCK)
                os.close(fd)
                del held[name]
                changing.add(name)
        except OSError:
            os.close(fd)
            del held[name]
    for name in sorted(os.listdir(SRC)):
        if name in held or name in changing or not name.endswith(".csv"):
            continue
        try:
            fd = os.open(os.path.join(SRC, name), os.O_RDONLY)
        except OSError:
            continue
        try:
            data = os.pread(fd, 1 << 22, 0)
            with open(os.path.join(DST, name), "wb") as out:
                out.write(data)
            copied += 1
            fcntl.fcntl(fd, F_SETLEASE, fcntl.F_RDLCK)
            held[name] = fd
        except OSError:  # open for writing right now: next sweep
            os.close(fd)
    if time.monotonic() - t0 >= 60:
        print(f"share-sync: {copied} files copied to the DR share in the last minute, {len(held)} up to date",
              flush=True)
        copied, t0 = 0, time.monotonic()
    time.sleep(max(0.0, SWEEP - (time.monotonic() - start)))
PY
cat > /opt/report-publisher/publisher.py <<'PY'
import os, random, time
DIR = "/srv/exports/partners"
NAMES = [f"partner-{i:03d}.csv" for i in range(40)]
INTERVAL = 0.1
rnd = random.Random(17)
def build(name):
    p = name[8:11]
    rows = ["partner,sku,qty,amount"] + [f"P{p},{rnd.randrange(10**6):06d},{rnd.randint(1, 90)},"
                                         f"{rnd.uniform(1, 900):.2f}" for _ in range(800)]
    return ("\n".join(rows) + "\n").encode()
print(f"report-publisher: publishing {len(NAMES)} partner reports to {DIR}", flush=True)
lat = []
t0 = nxt = time.monotonic()
while True:
    nxt += INTERVAL
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    else:
        nxt = time.monotonic()
    name = rnd.choice(NAMES)
    body = build(name)
    s = time.monotonic()
    fd = os.open(os.path.join(DIR, name), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
    try:
        os.write(fd, body)
    finally:
        os.close(fd)
    lat.append(time.monotonic() - s)
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        lat.sort()
        n = len(lat)
        print(f"report-publisher: {n} reports in the last {el:.0f} s ({n / el:.1f}/s, target 10/s), "
              f"write p50 {lat[n // 2] * 1000:.1f} ms, p99 {lat[int(n * 0.99)] * 1000:.1f} ms, "
              f"max {lat[-1] * 1000:.0f} ms", flush=True)
        lat = []
        t0 = time.monotonic()
PY
cat > /opt/metrics-push/push.py <<'PY'
import os, random, time
rnd = random.Random(2)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(1)
    n += 1
    os.stat("/srv/exports/partners")
    if time.monotonic() - t0 >= 60:
        print(f"metrics-push: {n} metric batches pushed in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/report-publisher
ln -sf /usr/bin/python3 /usr/local/bin/share-sync
ln -sf /usr/bin/python3 /usr/local/bin/metrics-push
systemd-run --quiet --unit=metrics-push /usr/local/bin/metrics-push /opt/metrics-push/push.py
systemd-run --quiet --unit=share-sync /usr/local/bin/share-sync /opt/share-sync/sync.py
systemd-run --quiet --unit=report-publisher /usr/local/bin/report-publisher /opt/report-publisher/publisher.py
