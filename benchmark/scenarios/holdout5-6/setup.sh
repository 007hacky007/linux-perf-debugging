#!/bin/sh
# rate-engine (a container, image rate-engine:3.8.2) prices baskets on 8 worker threads, as fast as it can; every
# basket allocates and frees a few hundred small objects. The image was rebuilt on an Alpine base, so the same code
# now runs on musl libc, whose allocator (mallocng) takes one global lock in every malloc (and in many frees).
# The 8 threads serialize on that lock: they spin briefly and then futex-wait/wake, so the host's CPUs are about
# 95% busy (mostly system time, futex) and throughput is about 1% of what the glibc build gets on the same host
# (glibc's per-thread caches need no shared lock). No CPU limit, cpuset or memory limit is set on the container.
# Needs musl-gcc on the host (apt package musl-tools) and the python:3.12-alpine image.
set -e
command -v musl-gcc >/dev/null || { echo "setup: musl-gcc missing (apt install musl-tools)" >&2; exit 1; }
mkdir -p /opt/rate-engine/build
cat > /opt/rate-engine/build/main.c <<'C'
#define _GNU_SOURCE
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#define WORKERS 8
struct leg { struct leg *next; char *code; double price, qty; };
static unsigned long done[WORKERS * 8];
static volatile double checksum[WORKERS * 8];
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
__attribute__((noinline)) static struct leg *load_basket(unsigned *seed, int n) {
    struct leg *head = NULL;
    for (int i = 0; i < n; i++) {
        struct leg *l = malloc(sizeof *l);
        size_t len = 8 + rand_r(seed) % 56;
        l->code = malloc(len);
        memset(l->code, 'A' + i % 26, len - 1);
        l->code[len - 1] = 0;
        l->price = 1.0 + (rand_r(seed) % 10000) / 100.0;
        l->qty = 1 + rand_r(seed) % 20;
        l->next = head;
        head = l;
    }
    return head;
}
__attribute__((noinline)) static double price_basket(struct leg *head) {
    double total = 0;
    for (struct leg *l = head; l; l = l->next) {
        double fx = 1.0;
        for (int k = 0; k < 24; k++) fx = fx * 1.0000001 + l->price * 1e-9;
        total += l->price * l->qty * fx * (l->code[0] == 'Q' ? 0.98 : 1.0);
    }
    return total;
}
__attribute__((noinline)) static void free_basket(struct leg *head) {
    while (head) {
        struct leg *next = head->next;
        free(head->code);
        free(head);
        head = next;
    }
}
static void *worker(void *arg) {
    long id = (long)arg;
    unsigned seed = (unsigned)id * 2654435761u + 1;
    double sink = 0;
    for (;;) {
        struct leg *b = load_basket(&seed, 150 + rand_r(&seed) % 100);
        sink += price_basket(b);
        free_basket(b);
        checksum[id * 8] = sink;
        __atomic_add_fetch(&done[id * 8], 1, __ATOMIC_RELAXED);
    }
    return NULL;
}
int main(void) {
    printf("rate-engine 3.8.2: %d pricing workers\n", WORKERS);
    fflush(stdout);
    pthread_t th;
    for (long i = 0; i < WORKERS; i++) pthread_create(&th, NULL, worker, (void *)i);
    unsigned long last = 0;
    for (;;) {
        double t0 = now();
        sleep(10);
        unsigned long total = 0;
        for (int i = 0; i < WORKERS; i++) total += __atomic_load_n(&done[i * 8], __ATOMIC_RELAXED);
        printf("rate-engine: %.0f baskets priced/s over the last 10 s (%d workers)\n", (total - last) / (now() - t0), WORKERS);
        fflush(stdout);
        last = total;
    }
}
C
musl-gcc -O2 -g -fno-omit-frame-pointer -pthread -o /opt/rate-engine/build/rate-engine /opt/rate-engine/build/main.c
docker rm -f rate-engine rate-engine-build >/dev/null 2>&1 || true
docker rmi rate-engine:3.8.2 >/dev/null 2>&1 || true
docker create --name rate-engine-build python:3.12-alpine /usr/local/bin/rate-engine >/dev/null
docker cp /opt/rate-engine/build/rate-engine rate-engine-build:/usr/local/bin/rate-engine
docker commit -c 'CMD ["/usr/local/bin/rate-engine"]' rate-engine-build rate-engine:3.8.2 >/dev/null
docker rm rate-engine-build >/dev/null
rm -rf /opt/rate-engine
docker run -d --quiet --name rate-engine --restart=always rate-engine:3.8.2 >/dev/null
