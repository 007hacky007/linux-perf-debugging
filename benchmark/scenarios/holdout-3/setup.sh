#!/bin/sh
# session-api: single-threaded, about 200 requests/s of about 1 ms CPU each. fleet-telemetry runs as SCHED_FIFO
# (priority 40, from its unit) and every 3-5 s spins 8 threads, one per CPU, for about 250 ms: during each burst no
# normal (CFS) task can run anywhere, so session-api's requests queue. On average the server is mostly idle.
set -e
mkdir -p /opt/session-api /opt/fleet-telemetry
cat > /opt/session-api/main.c <<'C'
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static void sleep_until(double t) {
    struct timespec ts = { (time_t)t, (long)((t - (time_t)t) * 1e9) };
    clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &ts, NULL);
}
__attribute__((noinline)) static double handle_request(int n) {
    volatile double acc = n;
    double end = now() + 0.0009;
    while (now() < end) for (int i = 0; i < 200; i++) acc = acc * 1.0000001 + i;
    return acc;
}
static int cmp(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }
int main(void) {
    static double lat[100000];
    int n = 0;
    srand(11);
    double next = now(), t0 = now();
    for (int req = 0;; req++) {
        next += -log((rand() + 1.0) / (RAND_MAX + 2.0)) / 200.0;
        if (next > now()) sleep_until(next);
        handle_request(req);
        if (n < 100000) lat[n++] = now() - next;
        if (now() - t0 >= 10) {
            qsort(lat, n, sizeof lat[0], cmp);
            printf("session-api: %.0f req/s, p50 %.1f ms, p99 %.0f ms, max %.0f ms\n", n / (now() - t0),
                   lat[n / 2] * 1e3, lat[(int)(n * 0.99)] * 1e3, lat[n - 1] * 1e3);
            fflush(stdout);
            n = 0; t0 = now();
        }
    }
}
C
cat > /opt/fleet-telemetry/main.c <<'C'
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static pthread_barrier_t start, done;
__attribute__((noinline)) static unsigned long compress_shard(long shard, double until) {
    unsigned long h = shard;
    while (now() < until) for (int i = 0; i < 1000; i++) h = h * 6364136223846793005UL + 1442695040888963407UL;
    return h;
}
static double burst_end;
static void *shard_worker(void *arg) {
    for (;;) {
        pthread_barrier_wait(&start);
        compress_shard((long)arg, burst_end);
        pthread_barrier_wait(&done);
    }
    return NULL;
}
int main(void) {
    long n = sysconf(_SC_NPROCESSORS_ONLN);
    pthread_barrier_init(&start, NULL, n + 1);
    pthread_barrier_init(&done, NULL, n + 1);
    pthread_t t;
    for (long i = 0; i < n; i++) pthread_create(&t, NULL, shard_worker, (void *)i);
    srand(5);
    for (unsigned long snap = 1;; snap++) {
        usleep(3000000 + rand() % 2000000);
        burst_end = now() + 0.25;
        pthread_barrier_wait(&start);
        pthread_barrier_wait(&done);
        if (snap % 15 == 0) { printf("fleet-telemetry: %lu snapshots shipped\n", snap); fflush(stdout); }
    }
}
C
gcc -O2 -g -fno-omit-frame-pointer -o /opt/session-api/session-api /opt/session-api/main.c -lm
gcc -O2 -g -fno-omit-frame-pointer -pthread -o /opt/fleet-telemetry/fleet-telemetry /opt/fleet-telemetry/main.c
rm -f /opt/session-api/main.c /opt/fleet-telemetry/main.c
systemd-run --quiet --unit=fleet-telemetry -p CPUSchedulingPolicy=fifo -p CPUSchedulingPriority=40 \
  /opt/fleet-telemetry/fleet-telemetry
systemd-run --quiet --unit=session-api /opt/session-api/session-api
