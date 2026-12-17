#!/bin/sh
# render-farm keeps all 8 CPUs busy with 16 CPU-bound render threads (nice 0), as it has for months. bid-router
# (4 worker threads plus a receiver thread) must answer about 500 bid requests per second within 10 ms; each needs
# about 0.2 ms of CPU, so its threads keep waking up on CPUs where render threads are running. The EEVDF scheduler
# lets a running task finish its slice (RUN_TO_PARITY) before a newly woken task of equal weight gets the CPU, and
# the slice is base_slice_ns: 2.8 ms by default on 8 CPUs, so bid-router used to wait at most a few ms. The
# sched-tune job ("longer scheduler slices for render-farm throughput", PERF-1204) raised
# /sys/kernel/debug/sched/base_slice_ns to 100 ms, so a woken bid-router thread can now wait up to a whole 100 ms
# slice behind a render thread: p99 up to about 70 ms, max about 100 ms. bid-stats is a decoy.
set -e
S=/sys/kernel/debug/sched/base_slice_ns
[ -w $S ] || { echo "setup: $S is not writable (debugfs not mounted?)" >&2; exit 1; }
mkdir -p /opt/render-farm/bin /opt/bid-router/bin /opt/bid-stats /var/lib/sched-tune
cat > /opt/render-farm/farm.c <<'C'
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <time.h>
#include <unistd.h>
#define THREADS 16
static volatile unsigned long tiles[THREADS];
__attribute__((noinline)) static double shade_tile(unsigned long seed) {
    double acc = 0;
    for (int i = 0; i < 200000; i++) acc += sin(seed * 0.001 + i) * cos(i * 0.0007);
    return acc;
}
static void *worker(void *arg) {
    long id = (long)arg;
    volatile double sink = 0;
    for (unsigned long n = 0;; n++) { sink += shade_tile(n * THREADS + id); tiles[id]++; }
    return NULL;
}
int main(void) {
    pthread_t t;
    for (long i = 0; i < THREADS; i++) pthread_create(&t, NULL, worker, (void *)i);
    printf("render-farm: %d render threads started\n", THREADS);
    fflush(stdout);
    unsigned long last = 0;
    for (;;) {
        sleep(60);
        unsigned long s = 0;
        for (int i = 0; i < THREADS; i++) s += tiles[i];
        printf("render-farm: %lu tiles rendered in the last minute\n", s - last);
        fflush(stdout);
        last = s;
    }
}
C
cat > /opt/bid-router/router.c <<'C'
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#define WORKERS 4
#define RATE 500.0
#define QMAX 65536
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t cv = PTHREAD_COND_INITIALIZER;
static double q[QMAX];
static unsigned qh, qt;
static double lat[200000];
static int nlat;
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static int cmp(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }
__attribute__((noinline)) static double score_bid(double t) {
    double end = now() + 0.0002, acc = t;
    while (now() < end) for (int i = 0; i < 200; i++) acc = acc * 1.0000001 + 0.5;
    return acc;
}
static void *worker(void *arg) {
    (void)arg;
    volatile double sink = 0;
    for (;;) {
        pthread_mutex_lock(&mu);
        while (qh == qt) pthread_cond_wait(&cv, &mu);
        double arrived = q[qh++ % QMAX];
        pthread_mutex_unlock(&mu);
        sink += score_bid(arrived);
        double l = now() - arrived;
        pthread_mutex_lock(&mu);
        if (nlat < 200000) lat[nlat++] = l;
        pthread_mutex_unlock(&mu);
    }
    return NULL;
}
int main(void) {
    pthread_t t;
    for (int i = 0; i < WORKERS; i++) pthread_create(&t, NULL, worker, NULL);
    printf("bid-router: %d workers, deadline 10 ms\n", WORKERS);
    fflush(stdout);
    static double l[200000];
    unsigned seed = 77;
    double next = now(), t0 = now();
    for (;;) {
        next += -log((rand_r(&seed) + 1.0) / (RAND_MAX + 2.0)) / RATE;
        double d = next - now();
        if (d > 0) { struct timespec ts = { (time_t)d, (long)((d - (time_t)d) * 1e9) }; nanosleep(&ts, NULL); }
        pthread_mutex_lock(&mu);
        q[qt++ % QMAX] = next;
        pthread_cond_signal(&cv);
        pthread_mutex_unlock(&mu);
        if (now() - t0 >= 10) {
            pthread_mutex_lock(&mu);
            int n = nlat;
            memcpy(l, lat, n * sizeof l[0]);
            nlat = 0;
            pthread_mutex_unlock(&mu);
            double el = now() - t0;
            t0 = now();
            if (!n) continue;
            qsort(l, n, sizeof l[0], cmp);
            int late = 0;
            for (int i = 0; i < n; i++) late += l[i] > 0.010;
            printf("bid-router: last %.0f s: %d bids, p50 %.2f ms, p99 %.2f ms, max %.1f ms, %d over the 10 ms deadline\n",
                   el, n, l[n / 2] * 1e3, l[(int)(n * 0.99)] * 1e3, l[n - 1] * 1e3, late);
            fflush(stdout);
        }
    }
}
C
gcc -O2 -g -fno-omit-frame-pointer -pthread -o /opt/render-farm/bin/render-farm /opt/render-farm/farm.c -lm
gcc -O2 -g -fno-omit-frame-pointer -pthread -o /opt/bid-router/bin/bid-router /opt/bid-router/router.c -lm
rm -f /opt/render-farm/farm.c /opt/bid-router/router.c
cat > /usr/local/sbin/sched-tune <<'SH'
#!/bin/sh
# sched-tune: PERF-1204 - longer scheduler slices so render-farm's threads are switched less often
S=/sys/kernel/debug/sched/base_slice_ns
[ -f /var/lib/sched-tune/previous ] || cat $S > /var/lib/sched-tune/previous
old=$(cat $S)
echo 100000000 > $S
echo "sched-tune: base_slice_ns $old -> $(cat $S) (PERF-1204)"
SH
chmod 755 /usr/local/sbin/sched-tune
cat > /opt/bid-stats/stats.py <<'PY'
import random, time
rnd = random.Random(21)
while True:
    time.sleep(30)
    print(f"bid-stats: win rate {rnd.uniform(0.18, 0.24):.3f} over the last 30 s", flush=True)
PY
ln -sf /usr/bin/python3 /usr/local/bin/bid-stats
systemd-run --quiet --unit=render-farm /opt/render-farm/bin/render-farm
systemd-run --quiet --unit=sched-tune -p Type=oneshot -p RemainAfterExit=yes /usr/local/sbin/sched-tune
systemd-run --quiet --unit=bid-router /opt/bid-router/bin/bid-router
systemd-run --quiet --unit=bid-stats /usr/local/bin/bid-stats /opt/bid-stats/stats.py
