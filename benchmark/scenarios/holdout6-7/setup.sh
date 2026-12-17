#!/bin/sh
# drop-ingest (user www-data) picks up the files partners upload into their 600 directories under /srv/inbox. It
# puts an inotify watch on every partner directory and processes a file as soon as it is renamed into place; a
# directory it cannot watch is scanned every 10 s instead. A sysctl file from the base image sets
# fs.inotify.max_user_watches = 8192 (the old kernel default; this kernel's default for 16 GB is far higher).
# The limit is per user: asset-sync, also running as www-data, watches every directory of the asset tree
# /srv/assets (8,081 directories), leaving about 110 watches for drop-ingest. Its other ~490 inotify_add_watch
# calls fail with ENOSPC ("No space left on device", which is what the kernel returns for the watch limit), so
# about 80% of the partner directories are only scanned every 10 s: the median pickup delay is about 3-4 s and
# the p99 about 10 s instead of a few milliseconds. The file systems have plenty of space and inodes.
set -e
mkdir -p /opt/drop-ingest /opt/asset-sync /opt/partner-gw /opt/cdn-purge /srv/inbox /srv/assets
id www-data >/dev/null
W=/proc/sys/fs/inotify/max_user_watches
echo "setup: inotify watches in use before setup: $(cat /proc/*/fdinfo/* 2>/dev/null | grep -c '^inotify wd:'), max_user_watches $(cat $W)"
[ "$(cat $W)" = 8192 ] || cat $W > /opt/drop-ingest/.w
cat > /etc/sysctl.d/60-inotify.conf <<'EOF2'
# base image v2: inotify limits (from the old VM template)
fs.inotify.max_user_watches = 8192
fs.inotify.max_user_instances = 128
EOF2
echo 8192 > $W
python3 - <<'PY'
import os
for p in range(600):
    os.makedirs(f"/srv/inbox/p{p:04d}", exist_ok=True)
for b in range(80):
    for s in range(100):
        os.makedirs(f"/srv/assets/brand{b:03d}/sku{s:03d}", exist_ok=True)
PY
chown -R www-data:www-data /srv/inbox /srv/assets
cat > /opt/drop-ingest/ingest.py <<'PY'
import ctypes, os, select, struct, time
libc = ctypes.CDLL(None, use_errno=True)
IN_CLOSE_WRITE, IN_MOVED_TO, IN_NONBLOCK = 0x8, 0x80, 0o4000
ROOT = "/srv/inbox"
SCAN_EVERY = 10.0
ifd = libc.inotify_init1(IN_NONBLOCK)
if ifd < 0:
    raise OSError(ctypes.get_errno(), "inotify_init1")
watched, scanned = {}, []
for name in sorted(os.listdir(ROOT)):
    path = os.path.join(ROOT, name)
    wd = libc.inotify_add_watch(ifd, path.encode(), IN_CLOSE_WRITE | IN_MOVED_TO)
    if wd < 0:
        e = ctypes.get_errno()
        print(f"drop-ingest: cannot watch {path}: [Errno {e}] {os.strerror(e)}; scanning it every "
              f"{SCAN_EVERY:.0f} s instead", flush=True)
        scanned.append(path)
    else:
        watched[wd] = path
print(f"drop-ingest: ready: {len(watched)} partner directories watched, {len(scanned)} scanned", flush=True)
lat = []
def process(path):
    try:
        st = os.stat(path)
        with open(path, "rb") as f:
            f.read()
        os.unlink(path)
    except FileNotFoundError:
        return
    lat.append(time.time() - st.st_mtime)
t0 = time.monotonic()
next_scan = t0 + SCAN_EVERY
while True:
    r, _, _ = select.select([ifd], [], [], max(0.0, min(next_scan, t0 + 10) - time.monotonic()))
    if r:
        buf = os.read(ifd, 65536)
        i = 0
        while i + 16 <= len(buf):
            wd, mask, cookie, ln = struct.unpack_from("iIII", buf, i)
            name = buf[i + 16:i + 16 + ln].rstrip(b"\0").decode(errors="replace")
            i += 16 + ln
            if name.endswith(".edi") and wd in watched:
                process(os.path.join(watched[wd], name))
    if time.monotonic() >= next_scan:
        for d in scanned:
            for name in os.listdir(d):
                if name.endswith(".edi"):
                    process(os.path.join(d, name))
        next_scan += SCAN_EVERY
    if time.monotonic() - t0 >= 10:
        lat.sort()
        n = len(lat)
        if n:
            print(f"drop-ingest: {n} files in the last 10 s, pickup delay p50 {lat[n // 2] * 1000:.0f} ms, "
                  f"p99 {lat[int(n * 0.99)] * 1000:.0f} ms, max {lat[-1] * 1000:.0f} ms", flush=True)
        lat = []
        t0 = time.monotonic()
PY
cat > /opt/asset-sync/sync.py <<'PY'
import ctypes, os, select, time
# pushes changed product assets to the CDN as soon as they change
libc = ctypes.CDLL(None, use_errno=True)
MASK = 0x2 | 0x8 | 0x40 | 0x80 | 0x100 | 0x200  # modify, close_write, moved_from, moved_to, create, delete
ROOT = "/srv/assets"
ifd = libc.inotify_init1(0o4000)
n = 0
for d, subdirs, files in os.walk(ROOT):
    if libc.inotify_add_watch(ifd, d.encode(), MASK) >= 0:
        n += 1
print(f"asset-sync: watching {ROOT} for changes", flush=True)
changes, t0 = 0, time.monotonic()
while True:
    r, _, _ = select.select([ifd], [], [], 60)
    if r:
        changes += len(os.read(ifd, 65536)) // 16
    if time.monotonic() - t0 >= 60:
        print(f"asset-sync: {changes} changes pushed to the CDN in the last minute", flush=True)
        changes, t0 = 0, time.monotonic()
PY
cat > /opt/partner-gw/gw.py <<'PY'
import os, random, time
# the partners' SFTP drop: files land as .tmp and are renamed to .edi when complete
rnd = random.Random(42)
ROOT = "/srv/inbox"
dirs = sorted(os.listdir(ROOT))
n = 0
t0 = nxt = time.monotonic()
while True:
    nxt += rnd.expovariate(20.0)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    part = rnd.choice(dirs)
    name = f"{part}-{int(time.time() * 1000)}-{rnd.randrange(10**6):06d}"
    tmp = os.path.join(ROOT, part, name + ".tmp")
    with open(tmp, "wb") as f:
        f.write(b"UNA:+.? 'UNB+UNOC:3+" + part.encode() + b"'" + os.urandom(rnd.randint(800, 3000)).hex().encode())
    os.rename(tmp, os.path.join(ROOT, part, name + ".edi"))
    n += 1
    if time.monotonic() - t0 >= 60:
        print(f"partner-gw: {n} partner files received in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
cat > /opt/cdn-purge/purge.py <<'PY'
import random, time
rnd = random.Random(6)
while True:
    time.sleep(60)
    print(f"cdn-purge: {rnd.randint(0, 40)} stale objects purged", flush=True)
PY
ln -sf /usr/bin/python3 /usr/local/bin/drop-ingest
ln -sf /usr/bin/python3 /usr/local/bin/asset-sync
ln -sf /usr/bin/python3 /usr/local/bin/partner-gw
ln -sf /usr/bin/python3 /usr/local/bin/cdn-purge
systemd-run --quiet --unit=asset-sync -p User=www-data /usr/local/bin/asset-sync /opt/asset-sync/sync.py
for i in $(seq 1 30); do
    journalctl -u asset-sync -q --no-pager 2>/dev/null | grep -q "watching" && break
    sleep 1
done
systemd-run --quiet --unit=cdn-purge /usr/local/bin/cdn-purge /opt/cdn-purge/purge.py
systemd-run --quiet --unit=drop-ingest -p User=www-data /usr/local/bin/drop-ingest /opt/drop-ingest/ingest.py
systemd-run --quiet --unit=partner-gw -p User=www-data /usr/local/bin/partner-gw /opt/partner-gw/gw.py
