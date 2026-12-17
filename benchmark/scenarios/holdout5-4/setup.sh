#!/bin/sh
# label-print takes about 6 print jobs/s and runs the zpl-render helper (fork + exec, about 3 ms of work) for each
# on 4 dispatcher threads. Before exec, the child closes every inherited descriptor the classic way: close(fd) for
# fd = 3 .. sysconf(_SC_OPEN_MAX) - 1. Its unit now runs with LimitNOFILE=524288 (soft and hard), so each child
# makes about half a million close() calls that all fail with EBADF before it can exec: about 0.28 s of CPU per job
# on this VM (most of it charged as user time: the system-call entry and exit paths). Job latency goes from about
# 6 ms to about 290 ms and the host spends about 2 CPUs in short-lived label-print children. With the default soft
# limit of 1024 the loop is a thousand calls.
set -e
mkdir -p /opt/label-print/bin /opt/label-print/src /opt/badge-sync
cat > /opt/label-print/src/label-print.c <<'C'
#define _GNU_SOURCE
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#define DISPATCHERS 4
#define RATE 6.0
#define QLEN 4096
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t cv = PTHREAD_COND_INITIALIZER;
static double jobs[QLEN];
static unsigned long qh, qt, seq;
static double lat[100000];
static int nlat, nerr;
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static int cmp(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }
static void close_inherited(void) {
    /* a print job must not inherit the dispatcher's sockets or spool files */
    long max = sysconf(_SC_OPEN_MAX);
    for (long fd = 3; fd < max; fd++) close((int)fd);
}
static void *dispatcher(void *arg) {
    (void)arg;
    for (;;) {
        pthread_mutex_lock(&mu);
        while (qh == qt) pthread_cond_wait(&cv, &mu);
        double arrived = jobs[qh++ % QLEN];
        unsigned long id = ++seq;
        pthread_mutex_unlock(&mu);
        char job[32];
        snprintf(job, sizeof job, "%lu", id);
        int ok = 0;
        pid_t pid = fork();
        if (pid == 0) {
            close_inherited();
            execl("/opt/label-print/bin/zpl-render", "zpl-render", job, (char *)NULL);
            _exit(127);
        }
        if (pid > 0) {
            int status = 0;
            if (waitpid(pid, &status, 0) == pid && WIFEXITED(status) && WEXITSTATUS(status) == 0) ok = 1;
        }
        double l = now() - arrived;
        pthread_mutex_lock(&mu);
        if (!ok) nerr++;
        if (nlat < 100000) lat[nlat++] = l;
        pthread_mutex_unlock(&mu);
    }
    return NULL;
}
static void *intake(void *arg) {
    (void)arg;
    unsigned seed = 12345;
    double next = now();
    for (;;) {
        next += -__builtin_log((rand_r(&seed) + 1.0) / (RAND_MAX + 2.0)) / RATE;
        double d = next - now();
        if (d > 0) { struct timespec ts = { (time_t)d, (long)((d - (time_t)d) * 1e9) }; nanosleep(&ts, NULL); }
        pthread_mutex_lock(&mu);
        if (qt - qh < QLEN) jobs[qt++ % QLEN] = next;
        pthread_cond_signal(&cv);
        pthread_mutex_unlock(&mu);
    }
    return NULL;
}
int main(void) {
    printf("label-print: %d dispatchers, renderer /opt/label-print/bin/zpl-render\n", DISPATCHERS);
    fflush(stdout);
    pthread_t th;
    for (int i = 0; i < DISPATCHERS; i++) pthread_create(&th, NULL, dispatcher, NULL);
    pthread_create(&th, NULL, intake, NULL);
    static double l[100000];
    for (;;) {
        double t0 = now();
        sleep(10);
        pthread_mutex_lock(&mu);
        int n = nlat, e = nerr;
        unsigned long backlog = qt - qh;
        memcpy(l, lat, n * sizeof lat[0]);
        nlat = nerr = 0;
        pthread_mutex_unlock(&mu);
        if (!n) continue;
        qsort(l, n, sizeof l[0], cmp);
        printf("label-print: %.1f jobs/s, p50 %.0f ms, p99 %.0f ms, max %.0f ms, %lu waiting, %d failed\n",
               n / (now() - t0), l[n / 2] * 1e3, l[(int)(n * 0.99)] * 1e3, l[n - 1] * 1e3, backlog, e);
        fflush(stdout);
    }
}
C
cat > /opt/label-print/src/zpl-render.c <<'C'
#include <stdlib.h>
int main(int argc, char **argv) {
    unsigned long h = argc > 1 ? strtoul(argv[1], NULL, 10) : 1;
    for (int i = 0; i < 3000000; i++) h = h * 6364136223846793005UL + 1442695040888963407UL;
    return h == 42;
}
C
gcc -O2 -g -fno-omit-frame-pointer -pthread -o /opt/label-print/bin/label-print /opt/label-print/src/label-print.c -lm
gcc -O2 -o /opt/label-print/bin/zpl-render /opt/label-print/src/zpl-render.c
rm -rf /opt/label-print/src
cat > /opt/badge-sync/sync.py <<'PY'
import random, time
rnd = random.Random(2)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(1)
    n += rnd.randint(0, 4)
    if time.monotonic() - t0 >= 120:
        print(f"badge-sync: {n} badge records synced in the last 2 minutes", flush=True)
        n, t0 = 0, time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/badge-sync
systemd-run --quiet --unit=badge-sync /usr/local/bin/badge-sync /opt/badge-sync/sync.py
systemd-run --quiet --unit=label-print -p LimitNOFILE=524288:524288 /opt/label-print/bin/label-print
