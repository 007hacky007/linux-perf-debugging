#!/bin/sh
# route-optimizer is a vendor's CPU-bound route solver (4 worker threads, each improving delivery tours with
# 2-opt). The 4.2 package that was installed is the ARM64 (aarch64) build, not the x86-64 one. It still runs,
# because qemu-user-static is installed on this host (for multi-arch container builds) and registered a
# binfmt_misc handler for aarch64 ELF files: the kernel starts it under /usr/libexec/qemu-binfmt/aarch64-binfmt-P
# (qemu-aarch64-static), which translates every ARM instruction (TCG). The workers still keep 4 CPUs busy, but
# throughput is about 1/150 of the native build's. ps -ef shows the interpreter in the command line,
# /proc/PID/exe points at qemu-aarch64-static, file shows an aarch64 binary, and a profile shows qemu and JIT code.
# Needs the apt packages qemu-user-static and gcc-aarch64-linux-gnu.
set -e
command -v aarch64-linux-gnu-gcc >/dev/null || {
    echo "setup: aarch64-linux-gnu-gcc missing (apt install gcc-aarch64-linux-gnu)" >&2; exit 1; }
grep -qs '^enabled' /proc/sys/fs/binfmt_misc/qemu-aarch64 || {
    echo "setup: no qemu-aarch64 binfmt_misc handler (apt install qemu-user-static)" >&2; exit 1; }
mkdir -p /opt/route-optimizer/bin /opt/route-optimizer/build /opt/fleet-api /opt/geo-cache
cat > /opt/route-optimizer/build/main.c <<'C'
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#define WORKERS 4
#define STOPS 60
static unsigned long solved[WORKERS * 8];
static double gain[WORKERS * 8];
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static double dist(const double *x, const double *y, int a, int b) {
    double dx = x[a] - x[b], dy = y[a] - y[b];
    return sqrt(dx * dx + dy * dy);
}
static double tour_length(const double *x, const double *y, const int *t) {
    double l = 0;
    for (int i = 0; i < STOPS; i++) l += dist(x, y, t[i], t[(i + 1) % STOPS]);
    return l;
}
static double two_opt(const double *x, const double *y, int *t) {
    int improved = 1;
    double before = tour_length(x, y, t);
    while (improved) {
        improved = 0;
        for (int i = 1; i < STOPS - 1; i++)
            for (int j = i + 1; j < STOPS; j++) {
                int a = t[i - 1], b = t[i], c = t[j], d = t[(j + 1) % STOPS];
                double delta = dist(x, y, a, c) + dist(x, y, b, d) - dist(x, y, a, b) - dist(x, y, c, d);
                if (delta < -1e-9) {
                    for (int l = i, r = j; l < r; l++, r--) { int tmp = t[l]; t[l] = t[r]; t[r] = tmp; }
                    improved = 1;
                }
            }
    }
    return 1 - tour_length(x, y, t) / before;
}
static void *worker(void *arg) {
    long id = (long)arg;
    unsigned seed = (unsigned)id * 2654435761u + 7;
    double x[STOPS], y[STOPS];
    int t[STOPS];
    for (;;) {
        for (int i = 0; i < STOPS; i++) {
            x[i] = rand_r(&seed) % 100000 / 10.0;
            y[i] = rand_r(&seed) % 100000 / 10.0;
            t[i] = i;
        }
        double g = two_opt(x, y, t);
        gain[id * 8] += g;
        __atomic_add_fetch(&solved[id * 8], 1, __ATOMIC_RELAXED);
    }
    return NULL;
}
int main(void) {
    printf("route-optimizer 4.2.0: %d solver threads, %d stops per route\n", WORKERS, STOPS);
    fflush(stdout);
    pthread_t th;
    for (long i = 0; i < WORKERS; i++) pthread_create(&th, NULL, worker, (void *)i);
    unsigned long last = 0;
    double lastgain = 0;
    for (;;) {
        double t0 = now();
        sleep(10);
        unsigned long total = 0;
        double g = 0;
        for (int i = 0; i < WORKERS; i++) {
            total += __atomic_load_n(&solved[i * 8], __ATOMIC_RELAXED);
            g += gain[i * 8];
        }
        unsigned long n = total - last;
        printf("route-optimizer: %.0f routes/s, average tour improvement %.1f%%\n", n / (now() - t0),
               n ? (g - lastgain) / n * 100 : 0.0);
        fflush(stdout);
        last = total;
        lastgain = g;
    }
}
C
aarch64-linux-gnu-gcc -O2 -static -pthread -o /opt/route-optimizer/bin/route-optimizer \
  /opt/route-optimizer/build/main.c -lm
aarch64-linux-gnu-strip /opt/route-optimizer/bin/route-optimizer
rm -rf /opt/route-optimizer/build
cat > /opt/route-optimizer/RELEASE <<'EOF2'
route-optimizer 4.2.0
released 2026-11-27
changes: licence server failover; new depot import format; no solver changes
EOF2
cat > /opt/fleet-api/api.py <<'PY'
import random, time
rnd = random.Random(14)
while True:
    time.sleep(30)
    print(f"fleet-api: {rnd.randint(40, 120)} vehicle positions updated", flush=True)
PY
cat > /opt/geo-cache/cache.py <<'PY'
import random, time
rnd = random.Random(15)
cache = {i: (rnd.random(), rnd.random()) for i in range(200000)}
while True:
    time.sleep(60)
    print(f"geo-cache: {len(cache)} geocodes cached, hit rate {rnd.uniform(96, 99):.1f}%", flush=True)
PY
ln -sf /usr/bin/python3 /usr/local/bin/fleet-api
ln -sf /usr/bin/python3 /usr/local/bin/geo-cache
systemd-run --quiet --unit=geo-cache /usr/local/bin/geo-cache /opt/geo-cache/cache.py
systemd-run --quiet --unit=route-optimizer /opt/route-optimizer/bin/route-optimizer
systemd-run --quiet --unit=fleet-api /usr/local/bin/fleet-api /opt/fleet-api/api.py
