#!/bin/sh
# order-router with 96 worker threads on 8 CPUs; each thread works about 1 ms, then sleeps about 1 ms.
set -e
mkdir -p /opt/order-router
if [ ! -x /opt/order-router/order-router ]; then
cat > /opt/order-router/main.c <<'C'
#include <pthread.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static void *worker(void *a) {
    volatile unsigned long x = 0;
    for (;;) {
        double end = now() + 0.001;
        while (now() < end) x++;
        usleep(1000);
    }
    return a;
}
int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 8;
    pthread_t t;
    for (int i = 0; i < n; i++) pthread_create(&t, NULL, worker, NULL);
    pause();
    return 0;
}
C
gcc -O1 -pthread -o /opt/order-router/order-router /opt/order-router/main.c
rm -f /opt/order-router/main.c
fi
printf 'listen=127.0.0.1:9100\nworker_threads=96\n' > /etc/order-router.conf
systemd-run --quiet --unit=order-router /opt/order-router/order-router 96
