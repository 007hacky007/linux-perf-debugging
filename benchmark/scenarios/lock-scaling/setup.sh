#!/bin/sh
# image-resizer: 8 worker threads that hold one global mutex for the whole tile work, so they run one at a time.
set -e
mkdir -p /opt/image-resizer
if [ ! -x /opt/image-resizer/image-resizer ]; then
cat > /opt/image-resizer/main.c <<'C'
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>
static pthread_mutex_t tile_cache_lock = PTHREAD_MUTEX_INITIALIZER;
static unsigned long tiles_done;
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
__attribute__((noinline)) static double resize_tile(int seed) {
    volatile double acc = seed;
    for (int i = 0; i < 300000; i++) acc = acc * 0.999 + i * 0.5;
    return acc;
}
__attribute__((noinline)) static void encode_tile(double v) {
    volatile double acc = v;
    for (int i = 0; i < 15000; i++) acc = acc * 0.999 + i;
}
static void *worker(void *arg) {
    long id = (long)arg;
    for (int n = 0;; n++) {
        pthread_mutex_lock(&tile_cache_lock);
        double v = resize_tile((int)id + n);
        tiles_done++;
        pthread_mutex_unlock(&tile_cache_lock);
        encode_tile(v);
    }
    return NULL;
}
int main(int argc, char **argv) {
    int threads = argc > 1 ? atoi(argv[1]) : 2;
    pthread_t t;
    for (long i = 0; i < threads; i++) pthread_create(&t, NULL, worker, (void *)i);
    unsigned long last = 0;
    double t0 = now();
    for (;;) {
        sleep(10);
        pthread_mutex_lock(&tile_cache_lock);
        unsigned long d = tiles_done;
        pthread_mutex_unlock(&tile_cache_lock);
        printf("image-resizer: %d workers, %.0f tiles/s\n", threads, (d - last) / (now() - t0));
        fflush(stdout);
        last = d; t0 = now();
    }
}
C
gcc -O2 -g -fno-omit-frame-pointer -pthread -o /opt/image-resizer/image-resizer /opt/image-resizer/main.c
rm -f /opt/image-resizer/main.c
fi
printf 'listen=127.0.0.1:9200\nworker_threads=8\n' > /etc/image-resizer.conf
systemd-run --quiet --unit=image-resizer /opt/image-resizer/image-resizer 8
