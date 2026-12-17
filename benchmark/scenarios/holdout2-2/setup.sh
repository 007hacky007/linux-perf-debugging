#!/bin/sh
# kv-cache: a single-threaded in-memory store with a 10 GB heap (4 KB pages) that serves about 2000 requests/s.
# Every 5 s it forks a child to write a snapshot (512 MB, fsynced) to /var/lib/kv-cache. fork() of a 10 GB process
# copies about 20 MB of page tables while the parent is stuck in the system call, so every request that arrives
# during the fork waits; then the parent takes copy-on-write faults. The snapshot's disk writes are a side show:
# the child does them, not the server loop.
set -e
mkdir -p /opt/kv-cache /var/lib/kv-cache
cat > /opt/kv-cache/main.c <<'C'
#include <fcntl.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#define HEAP (10UL << 30)
#define DUMP (512UL << 20)
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static void sleep_until(double t) {
    struct timespec ts = { (time_t)t, (long)((t - (time_t)t) * 1e9) };
    clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &ts, NULL);
}
static int cmp(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }
static char *heap;
static unsigned long rng = 88172645463325252UL;
static unsigned long xr(void) { rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17; return rng; }
__attribute__((noinline)) static unsigned long handle_request(void) {
    unsigned long h = 0;
    for (int i = 0; i < 8; i++) {
        char *item = heap + (xr() % (HEAP / 64)) * 64;
        h += (unsigned char)item[0];
        if (i < 2) memset(item, (int)h, 64);  /* SET */
    }
    return h;
}
static void save_snapshot(void) {
    int fd = open("/var/lib/kv-cache/dump.kvs.tmp", O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (fd < 0) _exit(1);
    for (unsigned long off = 0; off < DUMP; off += 1 << 20)
        if (write(fd, heap + off * 16 % HEAP, 1 << 20) < 0) _exit(1);
    fsync(fd);
    close(fd);
    rename("/var/lib/kv-cache/dump.kvs.tmp", "/var/lib/kv-cache/dump.kvs");
    _exit(0);
}
int main(void) {
    heap = malloc(HEAP);
    if (!heap) { perror("malloc"); return 1; }
    printf("kv-cache: loading dataset (%lu MB)\n", HEAP >> 20); fflush(stdout);
    for (unsigned long i = 0; i < HEAP; i += 4096) heap[i] = (char)i;
    printf("kv-cache: ready, %lu keys\n", HEAP / 64); fflush(stdout);
    static double lat[100000];
    int n = 0;
    pid_t child = 0;
    double next = now(), t0 = now(), last_save = now();
    for (;;) {
        next += -log((xr() % 1000000 + 1) / 1000001.0) / 2000.0;
        if (next > now()) sleep_until(next);
        handle_request();
        if (n < 100000) lat[n++] = now() - next;
        if (child && waitpid(child, NULL, WNOHANG) == child) {
            printf("kv-cache: background save terminated with success\n"); fflush(stdout);
            child = 0;
        }
        if (!child && now() - last_save >= 5) {
            last_save = now();
            child = fork();
            if (child == 0) save_snapshot();
            printf("kv-cache: background saving started by pid %d\n", child); fflush(stdout);
        }
        if (now() - t0 >= 10) {
            qsort(lat, n, sizeof lat[0], cmp);
            printf("kv-cache: %.0f req/s, p50 %.2f ms, p99 %.1f ms, p99.9 %.0f ms, max %.0f ms\n", n / (now() - t0),
                   lat[n / 2] * 1e3, lat[(int)(n * 0.99)] * 1e3, lat[(int)(n * 0.999)] * 1e3, lat[n - 1] * 1e3);
            fflush(stdout);
            n = 0; t0 = now();
        }
    }
}
C
gcc -O2 -g -fno-omit-frame-pointer -o /opt/kv-cache/kv-cache /opt/kv-cache/main.c -lm
rm -f /opt/kv-cache/main.c
systemd-run --quiet --unit=kv-cache /opt/kv-cache/kv-cache
