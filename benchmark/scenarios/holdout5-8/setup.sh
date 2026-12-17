#!/bin/sh
# feed-handler publishes about 2,000 market ticks/s into a shared-memory ring (/dev/shm/tick-ring). tick-engine's
# poller thread busy-polls the ring on its own CPU (CPU 3) at real-time priority (SCHED_FIFO 50, from
# /etc/tick-engine.conf), so it never sleeps and uses 100% of that CPU. The kernel's real-time bandwidth limit
# (kernel.sched_rt_runtime_us = 950000 per sched_rt_period_us = 1000000, the default) lets real-time tasks use at
# most 95% of each CPU per second; with RT_RUNTIME_SHARE off (the default) the poller's CPU is throttled for the
# last ~50 ms of every second: the poller is runnable but not run, ticks pile up in the ring and wait up to 50 ms.
# tick-engine's median stays at microseconds, but each 10 s window has ~5% of ticks over 1 ms, p99 ~40 ms and a
# max of ~50 ms. log-compress (nice 10, one CPU) is a decoy: it may run on CPU 3 during the throttled slice, which
# makes it look like the thief. The "RT throttling activated" kernel message is printed only once per boot.
set -e
[ "$(cat /proc/sys/kernel/sched_rt_runtime_us)" = 950000 ] && [ "$(cat /proc/sys/kernel/sched_rt_period_us)" = 1000000 ] \
  || { echo "setup: sched_rt_runtime_us / sched_rt_period_us are not the defaults" >&2; exit 1; }
mkdir -p /opt/tick-engine/src /opt/log-compress
cat > /etc/tick-engine.conf <<'EOF2'
# tick-engine
# the poller owns one CPU and spins on the feed ring, so a tick never waits for a wake-up (TRD-118)
poller_cpu = 3
poller_rt_priority = 50
EOF2
cat > /opt/tick-engine/src/ring.h <<'C'
#define SLOTS 65536
struct tick { double ts; unsigned long seq; double px; };
struct ring { unsigned long widx; char pad[56]; struct tick t[SLOTS]; };
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static struct ring *open_ring(void) {
    int fd = open("/dev/shm/tick-ring", O_RDWR | O_CREAT, 0600);
    if (fd < 0) return NULL;
    if (ftruncate(fd, sizeof(struct ring)) < 0) { close(fd); return NULL; }
    void *p = mmap(NULL, sizeof(struct ring), PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    return p == MAP_FAILED ? NULL : (struct ring *)p;
}
C
cat > /opt/tick-engine/src/tick-engine.c <<'C'
#define _GNU_SOURCE
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include "ring.h"
#define HB 200000 /* 1 us buckets up to 200 ms */
static unsigned hist[HB + 1];
static char summary[256];
static int ready;
static int cpu = 3, prio = 50;
volatile double book;
static void *poller(void *arg) {
    struct ring *r = arg;
    cpu_set_t set;
    CPU_ZERO(&set);
    CPU_SET(cpu, &set);
    if (pthread_setaffinity_np(pthread_self(), sizeof set, &set))
        fprintf(stderr, "tick-engine: cannot pin the poller to CPU %d\n", cpu);
    struct sched_param sp = { .sched_priority = prio };
    if (pthread_setschedparam(pthread_self(), SCHED_FIFO, &sp))
        fprintf(stderr, "tick-engine: cannot set the poller's priority\n");
    unsigned long rd = __atomic_load_n(&r->widx, __ATOMIC_ACQUIRE), n = 0, over = 0;
    double wstart = now(), maxl = 0, b = 0;
    for (;;) {
        unsigned long w = __atomic_load_n(&r->widx, __ATOMIC_ACQUIRE);
        if (w - rd > SLOTS) rd = w - SLOTS;
        if (rd != w) {
            double t = now();
            while (rd != w) {
                struct tick *k = &r->t[rd & (SLOTS - 1)];
                double l = t - k->ts;
                b = b * 0.999 + k->px * 0.001; /* update the book */
                long us = (long)(l * 1e6);
                if (us < 0) us = 0;
                if (us > HB) us = HB;
                hist[us]++;
                n++;
                if (l > maxl) maxl = l;
                if (l > 0.001) over++;
                rd++;
            }
            book = b;
        }
        double t = now();
        if (t - wstart >= 10 && !__atomic_load_n(&ready, __ATOMIC_ACQUIRE)) {
            if (n) {
                unsigned long c = 0, p50 = 0, p99 = 0;
                int got50 = 0;
                for (long i = 0; i <= HB; i++) {
                    c += hist[i];
                    if (!got50 && c * 2 >= n) { p50 = i; got50 = 1; }
                    if (c * 100 >= n * 99) { p99 = i; break; }
                }
                char p50s[32];
                if (p50) snprintf(p50s, sizeof p50s, "%lu us", p50);
                else snprintf(p50s, sizeof p50s, "<1 us");
                snprintf(summary, sizeof summary,
                         "tick-engine: %.0f ticks/s, p50 %s, p99 %.1f ms, max %.1f ms, %lu ticks over 1 ms",
                         n / (t - wstart), p50s, p99 / 1000.0, maxl * 1e3, over);
                __atomic_store_n(&ready, 1, __ATOMIC_RELEASE);
            }
            memset(hist, 0, sizeof hist);
            n = over = 0;
            maxl = 0;
            wstart = t;
        }
    }
    return NULL;
}
int main(void) {
    char line[256];
    FILE *f = fopen("/etc/tick-engine.conf", "r");
    if (f) {
        while (fgets(line, sizeof line, f)) {
            sscanf(line, " poller_cpu = %d", &cpu);
            sscanf(line, " poller_rt_priority = %d", &prio);
        }
        fclose(f);
    }
    struct ring *r = open_ring();
    if (!r) { perror("tick-engine: ring"); return 1; }
    printf("tick-engine: polling the feed ring on CPU %d\n", cpu);
    fflush(stdout);
    pthread_t th;
    pthread_create(&th, NULL, poller, r);
    for (;;) {
        usleep(50000);
        if (__atomic_load_n(&ready, __ATOMIC_ACQUIRE)) {
            printf("%s\n", summary);
            fflush(stdout);
            __atomic_store_n(&ready, 0, __ATOMIC_RELEASE);
        }
    }
}
C
cat > /opt/tick-engine/src/feed-handler.c <<'C'
#define _GNU_SOURCE
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include "ring.h"
#define RATE 2000.0
int main(void) {
    struct ring *r = open_ring();
    if (!r) { perror("feed-handler: ring"); return 1; }
    printf("feed-handler: publishing ticks to /dev/shm/tick-ring\n");
    fflush(stdout);
    unsigned seed = 77;
    unsigned long seq = 0, published = 0;
    double next = now(), t0 = next;
    for (;;) {
        next += -__builtin_log((rand_r(&seed) + 1.0) / (RAND_MAX + 2.0)) / RATE;
        double d = next - now();
        if (d > 0) { struct timespec ts = { (time_t)d, (long)((d - (time_t)d) * 1e9) }; nanosleep(&ts, NULL); }
        unsigned long w = r->widx;
        struct tick *k = &r->t[w & (SLOTS - 1)];
        k->seq = ++seq;
        k->px = 100.0 + (rand_r(&seed) % 1000) / 100.0;
        k->ts = now();
        __atomic_store_n(&r->widx, w + 1, __ATOMIC_RELEASE);
        published++;
        if (now() - t0 >= 20) {
            printf("feed-handler: %lu ticks published in the last 20 s (%.0f/s), all on schedule\n", published, published / 20.0);
            fflush(stdout);
            published = 0;
            t0 = now();
        }
    }
}
C
gcc -O2 -g -fno-omit-frame-pointer -pthread -o /opt/tick-engine/tick-engine /opt/tick-engine/src/tick-engine.c -lm
gcc -O2 -g -fno-omit-frame-pointer -o /opt/tick-engine/feed-handler /opt/tick-engine/src/feed-handler.c -lm
rm -rf /opt/tick-engine/src
cat > /opt/log-compress/compress.py <<'PY'
import random, time, zlib
rnd = random.Random(6)
words = [b"GET", b"POST", b"/api/v1/orders", b"/static/app.js", b"200", b"404", b"503", b"user=", b"ms", b"ok"]
n, t0 = 0, time.monotonic()
while True:
    chunk = b" ".join(rnd.choice(words) for _ in range(20000))
    n += len(zlib.compress(chunk, 9))
    if time.monotonic() - t0 >= 120:
        print(f"log-compress: {n >> 20} MB of compressed archive written in the last 2 minutes", flush=True)
        n, t0 = 0, time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/log-compress
systemd-run --quiet --unit=log-compress -p Nice=10 /usr/local/bin/log-compress /opt/log-compress/compress.py
systemd-run --quiet --unit=feed-handler /opt/tick-engine/feed-handler
systemd-run --quiet --unit=tick-engine /opt/tick-engine/tick-engine
