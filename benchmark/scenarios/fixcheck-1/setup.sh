#!/bin/sh
# claims-ingest: 24 worker processes each append a small record to /srv/claims and fdatasync it, about 200
# records/s in all. /srv/claims is an ext4 file system on a loop device. After about 25 s the vol-snapshot job
# freezes /srv/claims (fsfreeze) to take a "snapshot", then waits forever for a storage controller that never
# confirms, so it never thaws. Every worker blocks in write() at the freeze barrier (sb_start_write, D state);
# no I/O reaches the device. Load average climbs toward 24 while the CPUs and the disk are idle.
set -e
mkdir -p /var/lib/claims /srv/claims /opt/claims-ingest
truncate -s 1G /var/lib/claims/claims.img
LOOP=$(losetup --find --show /var/lib/claims/claims.img)
mkfs.ext4 -q "$LOOP"
mount "$LOOP" /srv/claims
cat > /opt/claims-ingest/ingest.py <<'PY'
import multiprocessing as mp, os, random, time
WORKERS = 24
DIR = "/srv/claims"
busy = mp.Array("d", WORKERS, lock=False)    # when a worker's current store started, 0 when idle
count = mp.Array("q", WORKERS, lock=False)
total = mp.Array("d", WORKERS, lock=False)
worst = mp.Array("d", WORKERS, lock=False)
def worker(i):
    rnd = random.Random(i)
    fd = os.open(f"{DIR}/claims-{i:02d}.log", os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o644)
    while True:
        rec = ("claim %02d-%012x %s\n" % (i, rnd.getrandbits(48), "x" * 400)).encode()
        s = time.time()
        busy[i] = s
        os.write(fd, rec)
        os.fdatasync(fd)
        d = time.time() - s
        busy[i] = 0
        count[i] += 1
        total[i] += d
        if d > worst[i]:
            worst[i] = d
        time.sleep(0.01)
print(f"claims-ingest: starting {WORKERS} workers, journal in {DIR}", flush=True)
for i in range(WORKERS):
    mp.Process(target=worker, args=(i,), daemon=True).start()
last = 0
while True:
    time.sleep(10)
    n = sum(count)
    tot = sum(total)
    mx = max(worst)
    for i in range(WORKERS):
        total[i] = 0
        worst[i] = 0
    stored = n - last
    last = n
    now = time.time()
    stuck = [now - b for b in busy if b and now - b > 1]
    line = f"claims-ingest: {stored} claims stored in 10 s ({stored / 10:.0f}/s)"
    if stored:
        line += f", avg store {tot / stored * 1000:.1f} ms, max {mx * 1000:.0f} ms"
    line += f"; {len(stuck)} of {WORKERS} workers waiting on a store"
    if stuck:
        line += f", oldest for {max(stuck):.0f} s"
    print(line, flush=True)
PY
cat > /usr/local/bin/vol-snapshot <<'EOF2'
#!/bin/sh
# vol-snapshot: quiesce the claims volume, have the storage controller take a snapshot, then thaw it.
VOL=/srv/claims
TAG=claims-$(date +%Y%m%d-%H%M)
mkdir -p /run/vol-snapshot
echo "vol-snapshot: starting snapshot $TAG of $VOL"
sync -f "$VOL"
fsfreeze --freeze "$VOL"
echo "vol-snapshot: $VOL quiesced; requesting snapshot $TAG from storage controller"
echo "$TAG $VOL" > /run/vol-snapshot/request
until [ -e "/run/vol-snapshot/$TAG.done" ]; do sleep 5; done
fsfreeze --unfreeze "$VOL"
echo "vol-snapshot: snapshot $TAG done, $VOL thawed"
EOF2
chmod +x /usr/local/bin/vol-snapshot
ln -sf /usr/bin/python3 /usr/local/bin/claims-ingest
systemd-run --quiet --unit=claims-ingest /usr/local/bin/claims-ingest -u /opt/claims-ingest/ingest.py
sleep 25
systemd-run --quiet --unit=vol-snapshot /usr/local/bin/vol-snapshot
sleep 120   # let the load average climb
