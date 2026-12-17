#!/bin/sh
# artifact-store stores the build artifacts our CI uploads (48 MB each) under /srv/artifacts and fsyncs each one
# before it acknowledges the upload. /srv/artifacts was moved to a btrfs volume (on this test host a loop device
# backed by /var/lib/artifacts/artifacts.img) mounted with compress-force=zstd:15 (STOR-2290, "save space on the
# artifact volume"). btrfs compresses every 128 KB extent at write-back time in kernel worker threads
# (kworker/u*:*-btrfs-delalloc / btrfs-endio-write), and zstd at level 15 manages only a few MB/s per CPU, so each
# fsync waits for seconds of compression: artifact-store sits in D state in btrfs_sync_file / waiting for
# writeback while kworkers burn the CPUs in ZSTD_* functions; the disk itself is barely used. ci-cache-gc, which
# reads old cache archives from sda in bursts, is a misleading lead (the disk looks busy); build-notify is a decoy.
set -e
if mountpoint -q /srv/artifacts 2>/dev/null; then umount /srv/artifacts; fi
for l in $(losetup -j /var/lib/artifacts/artifacts.img -O NAME -n 2>/dev/null); do losetup -d "$l"; done
mkdir -p /var/lib/artifacts /srv/artifacts /opt/artifact-store /opt/ci-cache-gc /opt/build-notify /var/lib/ci-cache
rm -f /var/lib/artifacts/artifacts.img
truncate -s 20G /var/lib/artifacts/artifacts.img
LOOP=$(losetup --find --show /var/lib/artifacts/artifacts.img)
mkfs.btrfs -q -L artifacts "$LOOP" >/dev/null
mount -o compress-force=zstd:15,noatime "$LOOP" /srv/artifacts
mkdir -p /srv/artifacts/builds
python3 - <<'PY'
import os, random
r = random.Random(5)
# three old CI cache archives (incompressible) for ci-cache-gc to scan
for i in range(3):
    with open(f"/var/lib/ci-cache/cache-{i}.tar.zst", "wb") as f:
        for _ in range(256):
            f.write(os.urandom(1 << 20))
PY
cat > /opt/artifact-store/store.py <<'PY'
import os, queue, random, threading, time
ROOT, SIZE_MB, RATE = "/srv/artifacts/builds", 48, 1.0
words = [b"lib", b"obj", b".so", b"ELF", b"debug_info", b"symtab", b"text", b"rodata", b"main", b"init", b"\x00" * 8]
def make_chunk(r):
    # build output: a mix of incompressible blobs and repetitive object code / symbol tables
    out = bytearray()
    while len(out) < (1 << 20):
        if r.random() < 0.45:
            out += os.urandom(4096)
        else:
            out += b"".join(r.choice(words) for _ in range(700))[:4096]
    return bytes(out[: 1 << 20])
r = random.Random(48)
chunks = [make_chunk(r) for _ in range(16)]
q = queue.Queue()
lock = threading.Lock()
st = {"t": [], "mb": 0}
def store(n):
    path = f"{ROOT}/build-{n:06d}.tar"
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
    for i in range(SIZE_MB):
        os.write(fd, chunks[(n + i * 7) % len(chunks)])
    os.fsync(fd)
    os.close(fd)
    old = f"{ROOT}/build-{n - 20:06d}.tar"
    if os.path.exists(old):
        os.unlink(old)
def worker():
    while True:
        due, n = q.get()
        t0 = time.monotonic()
        store(n)
        with lock:
            st["t"].append((time.monotonic() - t0, time.monotonic() - due))
            st["mb"] += SIZE_MB
for _ in range(2):
    threading.Thread(target=worker, daemon=True).start()
print(f"artifact-store: accepting CI uploads into {ROOT} ({SIZE_MB} MB each)", flush=True)
rnd = random.Random(2)
n = 0
nxt = t0 = time.monotonic()
while True:
    nxt += rnd.expovariate(RATE)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    q.put((nxt, n))
    n += 1
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        with lock:
            v = st["t"]
            mb = st["mb"]
            st["t"], st["mb"] = [], 0
        k = len(v)
        if k:
            w = sorted(x[0] for x in v)
            tot = sorted(x[1] for x in v)
            print(f"artifact-store: last {el:.0f} s: {k} uploads stored ({mb / el:.1f} MB/s), write+fsync p50 {w[k // 2]:.2f} s, "
                  f"max {w[-1]:.2f} s, upload wait p50 {tot[k // 2]:.1f} s, queue {q.qsize()}", flush=True)
        else:
            print(f"artifact-store: last {el:.0f} s: no uploads stored, queue {q.qsize()}", flush=True)
        t0 = time.monotonic()
PY
cat > /opt/ci-cache-gc/gc.py <<'PY'
import os, time
# verifies the old CI cache archives before expiring them: reads each one from disk without caching it
while True:
    for i in range(3):
        p = f"/var/lib/ci-cache/cache-{i}.tar.zst"
        fd = os.open(p, os.O_RDONLY)
        os.posix_fadvise(fd, 0, 0, os.POSIX_FADV_DONTNEED)
        n = 0
        while True:
            b = os.read(fd, 1 << 20)
            if not b:
                break
            n += len(b)
            time.sleep(0.01)
        os.posix_fadvise(fd, 0, 0, os.POSIX_FADV_DONTNEED)
        os.close(fd)
        print(f"ci-cache-gc: verified {p} ({n >> 20} MB), kept", flush=True)
        time.sleep(4)
PY
cat > /opt/build-notify/notify.py <<'PY'
import random, time
rnd = random.Random(6)
while True:
    time.sleep(25)
    print(f"build-notify: {rnd.randint(0, 6)} build notifications sent", flush=True)
PY
for s in artifact-store ci-cache-gc build-notify; do
    ln -sf /usr/bin/python3 /usr/local/bin/$s
done
systemd-run --quiet --unit=ci-cache-gc /usr/local/bin/ci-cache-gc /opt/ci-cache-gc/gc.py
systemd-run --quiet --unit=artifact-store /usr/local/bin/artifact-store /opt/artifact-store/store.py
systemd-run --quiet --unit=build-notify /usr/local/bin/build-notify /opt/build-notify/notify.py
