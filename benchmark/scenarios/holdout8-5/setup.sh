#!/bin/sh
# The presence-api container answers presence lookups (about 150 per second, each about 1.5 ms of CPU). The new
# deploy tooling started it with --cgroup-parent=batch.slice (label deploy.tier=best-effort), and batch.slice is
# a slice for best-effort work with CPUWeight=idle: its cgroup has cpu.idle = 1, so the whole subtree is scheduled
# like SCHED_IDLE against everything else (a group weight of 3 against 1024 for a normal sibling) while the tasks
# themselves still show as normal (TS, nice 0) and the container's own cpu.weight still reads 100.
# video-transcode (Nice=19, in system.slice as always) transcodes video segments with 8 threads in bursts of about
# 1.2-1.8 s every 2 s. nice only orders tasks inside one cgroup; across cgroups the group weights decide, and in a
# normal slice the container would get all the CPU it needs (a few ms p99). Against the idle-class slice it gets
# almost nothing while a burst runs, so requests wait for the burst to end: p50 0.6-0.8 s, p99 1.4-1.7 s
# (1.6 ms and 6-8 ms in system.slice).
# cdn-purge is a decoy.
set -e
docker rm -f presence-api >/dev/null 2>&1 || true
mkdir -p /opt/presence-api /opt/video-transcode /opt/cdn-purge
cat > /etc/systemd/system/batch.slice <<'EOF2'
[Unit]
Description=Best-effort workloads (deploy-tool v2, tier=best-effort)

[Slice]
CPUWeight=idle
EOF2
systemctl daemon-reload
systemctl start batch.slice
cat > /opt/presence-api/server.py <<'PY'
import queue, random, threading, time
RATE, WORKERS = 150.0, 4
users = {f"u{i:06d}": (i * 7919) % 1000 for i in range(20000)}
q = queue.Queue()
lock = threading.Lock()
lat = []
def lookup(uid):
    # resolve a user's presence across their devices and contacts (about 1.5 ms of CPU)
    s = 0
    for k in range(4500):
        s = (s * 31 + users[uid] + k) & 0xFFFFFFFF
    return s
def worker():
    while True:
        due, uid = q.get()
        lookup(uid)
        with lock:
            lat.append(time.monotonic() - due)
for _ in range(WORKERS):
    threading.Thread(target=worker, daemon=True).start()
print(f"presence-api: serving presence lookups with {WORKERS} workers", flush=True)
rnd = random.Random(150)
keys = list(users)
nxt = t0 = time.monotonic()
while True:
    nxt += rnd.expovariate(RATE)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    q.put((nxt, rnd.choice(keys)))
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        with lock:
            v = sorted(lat)
            lat.clear()
        k = len(v)
        if k:
            print(f"presence-api: last {el:.0f} s: {k} lookups, p50 {v[k // 2] * 1000:.1f} ms, "
                  f"p99 {v[int(k * 0.99)] * 1000:.0f} ms, max {v[-1] * 1000:.0f} ms, backlog {q.qsize()}", flush=True)
        t0 = time.monotonic()
PY
cat > /opt/video-transcode/transcode.c <<'EOF2'
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>
#define THREADS 8
static pthread_barrier_t start_b, end_b;
static volatile double seg_len;
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static void *enc(void *arg)
{
    unsigned x = (unsigned)(long)arg * 2654435761u + 1;
    volatile unsigned sink;
    for (;;) {
        pthread_barrier_wait(&start_b);
        double end = now() + seg_len;
        while (now() < end)
            for (int i = 0; i < 20000; i++) { x ^= x << 13; x ^= x >> 17; x ^= x << 5; }
        sink = x;
        pthread_barrier_wait(&end_b);
    }
    return NULL;
}
int main(void)
{
    pthread_t t[THREADS];
    pthread_barrier_init(&start_b, NULL, THREADS + 1);
    pthread_barrier_init(&end_b, NULL, THREADS + 1);
    for (long i = 0; i < THREADS; i++) pthread_create(&t[i], NULL, enc, (void *)i);
    srand(42);
    printf("video-transcode: %d encoder threads, segments from the upload queue\n", THREADS);
    fflush(stdout);
    long n = 0;
    double t0 = now(), work = 0;
    for (;;) {
        seg_len = 1.2 + (rand() % 600) / 1000.0;
        double s = now();
        pthread_barrier_wait(&start_b);
        pthread_barrier_wait(&end_b);
        work += now() - s;
        n++;
        usleep(200000 + rand() % 400000);  /* fetch the next segment */
        if (now() - t0 >= 60) {
            printf("video-transcode: %ld segments transcoded in the last minute, %.1f s each on average\n", n, work / n);
            fflush(stdout);
            n = 0; work = 0; t0 = now();
        }
    }
}
EOF2
gcc -O2 -pthread -o /opt/video-transcode/video-transcode /opt/video-transcode/transcode.c
rm -f /opt/video-transcode/transcode.c
cat > /opt/cdn-purge/purge.py <<'PY'
import random, time
rnd = random.Random(8)
while True:
    time.sleep(30)
    print(f"cdn-purge: {rnd.randint(0, 40)} stale objects purged", flush=True)
PY
ln -sf /usr/bin/python3 /usr/local/bin/cdn-purge
systemd-run --quiet --unit=video-transcode -p Nice=19 /opt/video-transcode/video-transcode
docker run -d --name presence-api --cgroup-parent=batch.slice --label deploy.tier=best-effort \
  -v /opt/presence-api:/app:ro python:3.12-alpine python -u /app/server.py >/dev/null
systemd-run --quiet --unit=cdn-purge /usr/local/bin/cdn-purge /opt/cdn-purge/purge.py
