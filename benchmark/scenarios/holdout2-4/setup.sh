#!/bin/sh
# order-intake sends about 200 jobs/s (Poisson) as datagrams to dispatch-worker's UNIX socket. dispatch-worker drains
# the socket without blocking and, when it is empty, sleeps poll_interval_ms = 1 ms. Its unit sets
# TimerSlackNSec=50ms (a "power saving" setting), so the kernel may fire each 1 ms sleep up to 50 ms late, and it does:
# every poll sleep lasts about 50 ms, and jobs wait in the socket for up to 50 ms. The CPUs are idle.
set -e
mkdir -p /opt/dispatch-worker /opt/order-intake /run/dispatch-worker
cat > /etc/dispatch-worker.conf <<'EOF2'
# dispatch-worker
socket = /run/dispatch-worker/jobs.sock
poll_interval_ms = 1
EOF2
cat > /opt/dispatch-worker/main.c <<'C'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static int cmp(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }
__attribute__((noinline)) static unsigned long dispatch_job(const char *job) {
    unsigned long h = 5381;
    for (int r = 0; r < 200; r++)
        for (const char *p = job; *p; p++) h = h * 33 + (unsigned char)*p;
    return h;
}
int main(void) {
    char path[108] = "/run/dispatch-worker/jobs.sock", line[256];
    long poll_ms = 1;
    FILE *f = fopen("/etc/dispatch-worker.conf", "r");
    if (f) {
        while (fgets(line, sizeof line, f)) {
            sscanf(line, "socket = %107s", path);
            sscanf(line, "poll_interval_ms = %ld", &poll_ms);
        }
        fclose(f);
    }
    int fd = socket(AF_UNIX, SOCK_DGRAM | SOCK_NONBLOCK, 0);
    struct sockaddr_un a = { .sun_family = AF_UNIX };
    strncpy(a.sun_path, path, sizeof a.sun_path - 1);
    unlink(path);
    if (bind(fd, (struct sockaddr *)&a, sizeof a)) { perror("bind"); return 1; }
    int rb = 4 << 20;
    setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &rb, sizeof rb);
    printf("dispatch-worker: listening on %s, poll interval %ld ms\n", path, poll_ms); fflush(stdout);
    struct timespec nap = { poll_ms / 1000, (poll_ms % 1000) * 1000000L };
    static double lat[100000];
    int n = 0;
    double t0 = now();
    char buf[512];
    for (;;) {
        ssize_t r;
        while ((r = recv(fd, buf, sizeof buf - 1, 0)) > 0) {
            buf[r] = 0;
            double sent = strtod(buf, NULL);
            dispatch_job(buf);
            if (n < 100000) lat[n++] = now() - sent;
        }
        nanosleep(&nap, NULL);
        if (now() - t0 >= 10) {
            if (n) {
                qsort(lat, n, sizeof lat[0], cmp);
                printf("dispatch-worker: %.0f jobs/s, queue wait p50 %.1f ms, p99 %.1f ms, max %.1f ms\n",
                       n / (now() - t0), lat[n / 2] * 1e3, lat[(int)(n * 0.99)] * 1e3, lat[n - 1] * 1e3);
                fflush(stdout);
            }
            n = 0; t0 = now();
        }
    }
}
C
cat > /opt/order-intake/intake.py <<'PY'
import random, socket, time
s = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
random.seed(3)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(random.expovariate(200.0))
    order = random.randint(10**7, 10**8)
    try:
        s.sendto(f"{time.monotonic():.6f} order={order} sku={random.randint(1, 50000)} qty={random.randint(1, 9)}".encode(),
                 "/run/dispatch-worker/jobs.sock")
        n += 1
    except OSError:
        time.sleep(0.5)
    if time.monotonic() - t0 >= 60:
        print(f"order-intake: {n} orders queued for dispatch in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
gcc -O2 -g -fno-omit-frame-pointer -o /opt/dispatch-worker/dispatch-worker /opt/dispatch-worker/main.c
rm -f /opt/dispatch-worker/main.c
ln -sf /usr/bin/python3 /usr/local/bin/order-intake
systemd-run --quiet --unit=dispatch-worker -p TimerSlackNSec=50ms /opt/dispatch-worker/dispatch-worker
sleep 1
systemd-run --quiet --unit=order-intake /usr/local/bin/order-intake /opt/order-intake/intake.py
