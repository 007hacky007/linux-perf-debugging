#!/bin/sh
# preview-render renders link previews at about 400/s on 4 worker threads. Each render takes a 1 MB buffer from a
# pool of 2048 buffers (2 GB), used in FIFO order, draws the preview into it (every page written), checksums it and
# zeroes it again before returning it to the tail of the pool, so an idle buffer is all zeros and is reused about
# every 5 s. A "memory density" platform profile turned KSM on host-wide with aggressive scanning
# (pages_to_scan 5000, sleep_millisecs 10), and preview-render's unit opts its memory in to KSM (MemoryKSM=yes,
# prctl PR_SET_MEMORY_MERGE). ksmd merges the idle zeroed buffers into shared read-only KSM pages within a second
# or two; the next render that writes such a buffer takes a copy-on-write fault on every one of its 256 pages
# (do_wp_page / wp_page_copy, page copy and TLB flush), then the buffer is zeroed and merged again. Renders
# become several times slower, all in kernel page-fault handling; ksmd uses a large part of one CPU. The host is
# otherwise idle and has plenty of free memory.
set -e
K=/sys/kernel/mm/ksm
[ -w $K/run ] || { echo "setup: KSM is not available in this kernel" >&2; exit 1; }
mkdir -p /opt/preview-render /opt/thumb-queue /opt/font-sync
cat > /opt/preview-render/main.c <<'C'
#define _GNU_SOURCE
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#define WORKERS 4
#define BUF_BYTES (1UL << 20)
#define NBUF 2048
#define RATE 400.0
static unsigned char *pool;
static int ring[NBUF];
static unsigned long head, tail;
static pthread_mutex_t ring_mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static double lat[100000];
static int nlat;
static volatile uint64_t sink;
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static int cmp(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }
static double expo(unsigned *seed, double rate) { return -__builtin_log((rand_r(seed) + 1.0) / (RAND_MAX + 2.0)) / rate; }
static int take_buffer(void) {
    pthread_mutex_lock(&ring_mu);
    int b = ring[head++ % NBUF];
    pthread_mutex_unlock(&ring_mu);
    return b;
}
static void return_buffer(int b) {
    pthread_mutex_lock(&ring_mu);
    ring[tail++ % NBUF] = b;
    pthread_mutex_unlock(&ring_mu);
}
__attribute__((noinline)) static uint64_t render_preview(uint32_t *px, unsigned seed) {
    uint32_t x = seed * 2654435761u + 1;
    for (size_t i = 0; i < BUF_BYTES / 4; i++) {
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        px[i] = x & 0x00ffffffu;
    }
    uint64_t h = 1469598103934665603ULL;
    for (size_t i = 0; i < BUF_BYTES / 4; i += 16) h = (h ^ px[i]) * 1099511628211ULL;
    return h;
}
__attribute__((noinline)) static void scrub_buffer(unsigned char *b) { memset(b, 0, BUF_BYTES); }
static void *worker(void *arg) {
    unsigned seed = (unsigned)(long)arg * 7919u + 11;
    double next = now();
    for (;;) {
        next += expo(&seed, RATE / WORKERS);
        double d = next - now();
        if (d > 0) { struct timespec ts = { (time_t)d, (long)((d - (time_t)d) * 1e9) }; nanosleep(&ts, NULL); }
        int b = take_buffer();
        unsigned char *buf = pool + (size_t)b * BUF_BYTES;
        sink += render_preview((uint32_t *)buf, rand_r(&seed));
        scrub_buffer(buf);
        return_buffer(b);
        double l = now() - next;
        pthread_mutex_lock(&mu);
        if (nlat < 100000) lat[nlat++] = l;
        pthread_mutex_unlock(&mu);
    }
    return NULL;
}
int main(void) {
    pool = mmap(NULL, NBUF * BUF_BYTES, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (pool == MAP_FAILED) { perror("mmap"); return 1; }
    memset(pool, 0, NBUF * BUF_BYTES);
    for (int i = 0; i < NBUF; i++) ring[i] = i;
    head = 0;
    tail = NBUF;
    printf("preview-render: %d workers, %d render buffers (%lu MB)\n", WORKERS, NBUF, (NBUF * BUF_BYTES) >> 20);
    fflush(stdout);
    pthread_t th;
    for (long i = 0; i < WORKERS; i++) pthread_create(&th, NULL, worker, (void *)i);
    static double l[100000];
    for (;;) {
        double t0 = now();
        sleep(10);
        pthread_mutex_lock(&mu);
        int n = nlat;
        memcpy(l, lat, n * sizeof lat[0]);
        nlat = 0;
        pthread_mutex_unlock(&mu);
        if (!n) continue;
        qsort(l, n, sizeof l[0], cmp);
        printf("preview-render: %.0f renders/s, p50 %.2f ms, p99 %.2f ms, max %.1f ms\n",
               n / (now() - t0), l[n / 2] * 1e3, l[(int)(n * 0.99)] * 1e3, l[n - 1] * 1e3);
        fflush(stdout);
    }
}
C
gcc -O2 -g -fno-omit-frame-pointer -pthread -o /opt/preview-render/preview-render /opt/preview-render/main.c -lm
rm -f /opt/preview-render/main.c
cat > /usr/local/sbin/memory-density <<'EOF2'
#!/bin/sh
# memory-density: platform memory profile "dense" (PLAT-1182): share identical pages between the services that
# opt in (MemoryKSM=yes), so more of them fit on each host.
K=/sys/kernel/mm/ksm
mkdir -p /var/lib/memory-density
[ -f /var/lib/memory-density/previous ] || \
    echo "run=$(cat $K/run) pages_to_scan=$(cat $K/pages_to_scan) sleep_millisecs=$(cat $K/sleep_millisecs)" \
    "smart_scan=$(cat $K/smart_scan 2>/dev/null)" > /var/lib/memory-density/previous
echo 5000 > $K/pages_to_scan
echo 10 > $K/sleep_millisecs
[ -w $K/smart_scan ] && echo 0 > $K/smart_scan
echo 1 > $K/run
echo "memory-density: profile dense applied: KSM run=1 pages_to_scan=5000 sleep_millisecs=10 smart_scan=0"
EOF2
chmod +x /usr/local/sbin/memory-density
cat > /opt/thumb-queue/queue.py <<'PY'
import random, time
rnd = random.Random(21)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(0.05)
    n += rnd.randint(0, 3)
    if time.monotonic() - t0 >= 60:
        print(f"thumb-queue: {n} thumbnail jobs queued in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
cat > /opt/font-sync/sync.py <<'PY'
import hashlib, os, time
blob = os.urandom(1 << 20)
while True:
    time.sleep(30)
    d = hashlib.sha256(blob).hexdigest()[:12]
    print(f"font-sync: font bundle unchanged ({d})", flush=True)
PY
ln -sf /usr/bin/python3 /usr/local/bin/thumb-queue
ln -sf /usr/bin/python3 /usr/local/bin/font-sync
systemd-run --quiet --unit=thumb-queue /usr/local/bin/thumb-queue /opt/thumb-queue/queue.py
systemd-run --quiet --unit=memory-density -p Type=oneshot -p RemainAfterExit=yes /usr/local/sbin/memory-density
systemd-run --quiet --unit=preview-render -p MemoryKSM=yes /opt/preview-render/preview-render
systemd-run --quiet --unit=font-sync /usr/local/bin/font-sync /opt/font-sync/sync.py
[ "$(systemctl show preview-render -p MemoryKSM --value)" = yes ] || {
    echo "setup: MemoryKSM=yes did not apply to preview-render" >&2; exit 1; }
[ "$(cat $K/run)" = 1 ] || { echo "setup: KSM is not running" >&2; exit 1; }
true
