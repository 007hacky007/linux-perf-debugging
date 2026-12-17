#!/bin/sh
# metrics-agg: 8 threads, each increments its own counter, but the 8 counters share one 64-byte cache line.
set -e
mkdir -p /opt/metrics-agg
if [ ! -x /opt/metrics-agg/metrics-agg ]; then
cat > /opt/metrics-agg/main.c <<'C'
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>
struct shard { unsigned long events; };
static struct shard shards[8];
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
__attribute__((noinline)) static void count_events(struct shard *s, int n) {
    for (int i = 0; i < n; i++) __atomic_fetch_add(&s->events, 1, __ATOMIC_RELAXED);
}
static void *worker(void *arg) {
    struct shard *s = &shards[(long)arg];
    for (;;) count_events(s, 1000000);
    return NULL;
}
int main(int argc, char **argv) {
    int threads = argc > 1 ? atoi(argv[1]) : 8;
    if (threads > 8) threads = 8;
    pthread_t t;
    for (long i = 0; i < threads; i++) pthread_create(&t, NULL, worker, (void *)i);
    unsigned long last = 0;
    double t0 = now();
    for (;;) {
        sleep(10);
        unsigned long total = 0;
        for (int i = 0; i < threads; i++) total += __atomic_load_n(&shards[i].events, __ATOMIC_RELAXED);
        printf("metrics-agg: %d threads, %.1f M events/s\n", threads, (total - last) / (now() - t0) / 1e6);
        fflush(stdout);
        last = total; t0 = now();
    }
}
C
gcc -O2 -g -fno-omit-frame-pointer -pthread -o /opt/metrics-agg/metrics-agg /opt/metrics-agg/main.c
rm -f /opt/metrics-agg/main.c
fi
printf 'threads=8\n# vendor benchmark: 1 thread = 150 M events/s\n' > /etc/metrics-agg.conf
systemd-run --quiet --unit=metrics-agg /opt/metrics-agg/metrics-agg 8
