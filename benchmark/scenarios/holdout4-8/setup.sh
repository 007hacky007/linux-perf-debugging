#!/bin/sh
# geo-index holds an 8 GB in-memory index (one anonymous mapping, 4 KB pages, about 2 million page-table entries)
# and answers about 2,000 lookups/s with 8 threads; each lookup maps a 1 MB scratch buffer with mmap and unmaps it
# with munmap. procstat-agent, a monitoring agent for the capacity dashboard, reads /proc/PID/smaps of every process
# every 2 s to sum their PSS. Producing smaps for geo-index walks all of its page tables while holding geo-index's
# mmap_lock for reading, for about 80 ms; geo-index's mmap and munmap need that lock for writing, so every
# lookup in flight stalls until the walk ends. geo-index's p99 and max jump to 60-90 ms in bursts every 2 s; its
# median and the server's load stay low.
set -e
mkdir -p /opt/geo-index /opt/procstat-agent /opt/tile-feed
cat > /opt/geo-index/main.c <<'C'
#define _GNU_SOURCE
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#define THREADS 8
#define INDEX_BYTES (8UL << 30)
#define SCRATCH (1UL << 20)
static unsigned long *idx;
static unsigned long nslots;
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static double lat[400000];
static int nlat;
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static int cmp(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }
static double expo(unsigned *seed, double rate) { return -__builtin_log((rand_r(seed) + 1.0) / (RAND_MAX + 2.0)) / rate; }
__attribute__((noinline)) static unsigned long lookup(unsigned *seed) {
    unsigned char *scratch = mmap(NULL, SCRATCH, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (scratch == MAP_FAILED) return 0;
    unsigned long h = 0;
    for (int i = 0; i < 64; i++) {
        unsigned long slot = ((unsigned long)rand_r(seed) << 16 ^ rand_r(seed)) % nslots;
        h ^= idx[slot];
        scratch[(i * 4096 + (h & 4095)) % SCRATCH] = (unsigned char)h;
    }
    for (int i = 0; i < 4; i++) memset(scratch + i * 4096, (int)h, 4096);
    munmap(scratch, SCRATCH);
    return h;
}
static void *worker(void *arg) {
    unsigned seed = (unsigned)(long)arg * 7919u + 1;
    double next = now();
    unsigned long sink = 0;
    for (;;) {
        next += expo(&seed, 250.0);
        double d = next - now();
        if (d > 0) { struct timespec ts = { (time_t)d, (long)((d - (time_t)d) * 1e9) }; nanosleep(&ts, NULL); }
        sink += lookup(&seed);
        double l = now() - next;
        pthread_mutex_lock(&mu);
        if (nlat < 400000) lat[nlat++] = l;
        pthread_mutex_unlock(&mu);
    }
    return (void *)sink;
}
int main(void) {
    idx = mmap(NULL, INDEX_BYTES, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    if (idx == MAP_FAILED) { perror("mmap"); return 1; }
    madvise(idx, INDEX_BYTES, MADV_NOHUGEPAGE);
    nslots = INDEX_BYTES / sizeof *idx;
    for (unsigned long i = 0; i < nslots; i += 512) idx[i] = i * 2654435761UL;
    printf("geo-index: %lu MB index loaded, %d lookup threads\n", INDEX_BYTES >> 20, THREADS);
    fflush(stdout);
    pthread_t th;
    for (long i = 0; i < THREADS; i++) pthread_create(&th, NULL, worker, (void *)i);
    static double l[400000];
    for (;;) {
        double t0 = now();
        sleep(10);
        pthread_mutex_lock(&mu);
        int n = nlat;
        memcpy(l, lat, n * sizeof lat[0]);
        nlat = 0;
        pthread_mutex_unlock(&mu);
        if (!n) continue;
        qsort(l, n, sizeof l[0], cmp);
        printf("geo-index: %.0f lookups/s, p50 %.2f ms, p99 %.1f ms, max %.0f ms\n",
               n / (now() - t0), l[n / 2] * 1e3, l[(int)(n * 0.99)] * 1e3, l[n - 1] * 1e3);
        fflush(stdout);
    }
}
C
gcc -O2 -g -fno-omit-frame-pointer -pthread -o /opt/geo-index/geo-index /opt/geo-index/main.c -lm
rm -f /opt/geo-index/main.c
cat > /opt/procstat-agent/agent.py <<'PY'
import os, time
# per-process proportional memory (PSS) for the capacity dashboard, every 2 s
INTERVAL = 2
print("procstat-agent: collecting per-process memory (PSS) every 2 s", flush=True)
passes, spent, t0 = 0, 0.0, time.monotonic()
while True:
    start = time.monotonic()
    stats = {}
    for pid in os.listdir("/proc"):
        if not pid.isdigit():
            continue
        try:
            with open(f"/proc/{pid}/smaps", "rb") as f:
                pss = sum(int(l.split()[1]) for l in f if l.startswith(b"Pss:"))
            with open(f"/proc/{pid}/comm") as f:
                name = f.read().strip()
            stats[name] = stats.get(name, 0) + pss
        except (OSError, ValueError, IndexError):
            pass
    spent += time.monotonic() - start
    passes += 1
    if time.monotonic() - t0 >= 300:
        print(f"procstat-agent: {passes} collections in the last 5 minutes, {len(stats)} process names, "
              f"avg {spent / passes * 1000:.0f} ms per collection", flush=True)
        passes, spent, t0 = 0, 0.0, time.monotonic()
    time.sleep(max(0.1, INTERVAL - (time.monotonic() - start)))
PY
cat > /opt/tile-feed/feed.py <<'PY'
import random, time
rnd = random.Random(4)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(0.1)
    n += 1
    if time.monotonic() - t0 >= 60:
        print(f"tile-feed: {n} tile updates queued in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/procstat-agent
ln -sf /usr/bin/python3 /usr/local/bin/tile-feed
systemd-run --quiet --unit=tile-feed /usr/local/bin/tile-feed /opt/tile-feed/feed.py
systemd-run --quiet --unit=geo-index /opt/geo-index/geo-index
sleep 1
systemd-run --quiet --unit=procstat-agent /usr/local/bin/procstat-agent /opt/procstat-agent/agent.py
