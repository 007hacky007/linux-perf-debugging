#!/bin/sh
# report-api renders reports with 8 worker threads, about 40 per second; for each report it allocates one buffer
# sized for the largest section (64-512 MB, of which it fills only 2-8 MB) and frees it when the report is out.
# A sysctl file from an incident review switched the host to strict memory accounting (vm.overcommit_memory = 2,
# overcommit_ratio 50): the kernel now refuses any allocation that would take the committed address space
# (Committed_AS) past CommitLimit (half of RAM plus swap, about 7.8 GB here), whatever is actually in use.
# catalog-indexer reserves its whole index arena at start (several GB, one private writable mapping) and touches
# only about 200 MB of it, so it holds most of the commit budget while using little memory. report-api's buffer
# allocations fail with ENOMEM whenever a few large reports are in flight at once; it retries after 250 ms, up to
# 5 times, then fails the report. free shows over 12 GB available and nothing is OOM-killed.
# mail-digest is a decoy.
set -e
HEADROOM_MB=600   # commit left free for everything else after catalog-indexer's arena (phase 2: calibrate)
mkdir -p /opt/report-api /opt/catalog-indexer /opt/mail-digest
echo "$(cat /proc/sys/vm/overcommit_memory) $(cat /proc/sys/vm/overcommit_ratio) $(cat /proc/sys/vm/overcommit_kbytes)" \
  > /opt/report-api/.overcommit
cat > /opt/report-api/main.c <<'C'
#define _GNU_SOURCE
#include <errno.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#define WORKERS 8
#define RATE 40.0
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static double lat[100000];
static int nlat, nretry, nfail;
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static int cmp(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }
static double expo(unsigned *seed, double rate) { return -__builtin_log((rand_r(seed) + 1.0) / (RAND_MAX + 2.0)) / rate; }
__attribute__((noinline)) static unsigned long render(unsigned char *buf, size_t used, unsigned *seed) {
    unsigned long h = 1469598103934665603UL;
    for (size_t i = 0; i < used; i += 64) {
        buf[i] = (unsigned char)rand_r(seed);
        h = (h ^ buf[i]) * 1099511628211UL;
    }
    return h;
}
static void *worker(void *arg) {
    unsigned seed = (unsigned)(long)arg * 2654435761u + 7;
    double next = now();
    unsigned long sink = 0;
    for (;;) {
        next += expo(&seed, RATE / WORKERS);
        double d = next - now();
        if (d > 0) { struct timespec ts = { (time_t)d, (long)((d - (time_t)d) * 1e9) }; nanosleep(&ts, NULL); }
        /* one buffer sized for the largest section of the report */
        size_t size = (size_t)(64 + rand_r(&seed) % 449) << 20;
        unsigned char *buf = NULL;
        int failed = 0;
        for (int attempt = 0;; attempt++) {
            buf = malloc(size);
            if (buf) break;
            pthread_mutex_lock(&mu);
            nretry++;
            pthread_mutex_unlock(&mu);
            if (attempt == 4) { failed = 1; break; }
            usleep(250000);
        }
        if (!failed) {
            size_t used = (size_t)(2 + rand_r(&seed) % 7) << 20;
            sink += render(buf, used, &seed);
            usleep(8000); /* send the report */
            free(buf);
        }
        double l = now() - next;
        pthread_mutex_lock(&mu);
        if (failed) nfail++;
        else if (nlat < 100000) lat[nlat++] = l;
        pthread_mutex_unlock(&mu);
    }
    return (void *)sink;
}
int main(void) {
    printf("report-api: %d render workers started\n", WORKERS);
    fflush(stdout);
    pthread_t th;
    for (long i = 0; i < WORKERS; i++) pthread_create(&th, NULL, worker, (void *)i);
    static double l[100000];
    for (;;) {
        double t0 = now();
        sleep(10);
        pthread_mutex_lock(&mu);
        int n = nlat, r = nretry, f = nfail;
        memcpy(l, lat, n * sizeof lat[0]);
        nlat = nretry = nfail = 0;
        pthread_mutex_unlock(&mu);
        if (n) {
            qsort(l, n, sizeof l[0], cmp);
            printf("report-api: %.1f reports/s, p50 %.0f ms, p99 %.0f ms, max %.0f ms\n",
                   n / (now() - t0), l[n / 2] * 1e3, l[(int)(n * 0.99)] * 1e3, l[n - 1] * 1e3);
        }
        if (r)
            printf("report-api: WARNING %d report buffer allocations failed (%s) and were retried, %d reports failed\n",
                   r, strerror(ENOMEM), f);
        fflush(stdout);
    }
}
C
cat > /opt/catalog-indexer/main.c <<'C'
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
int main(void) {
    unsigned long mb = 4096;
    char line[256];
    FILE *f = fopen("/etc/catalog-indexer.conf", "r");
    if (f) {
        while (fgets(line, sizeof line, f)) sscanf(line, " arena_mb = %lu", &mb);
        fclose(f);
    }
    size_t size = mb << 20;
    unsigned char *arena = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (arena == MAP_FAILED) { perror("catalog-indexer: cannot reserve the index arena"); return 1; }
    printf("catalog-indexer: %lu MB index arena reserved\n", mb);
    fflush(stdout);
    size_t used = 0, items = 0;
    unsigned seed = 11;
    for (unsigned long tick = 1;; tick++) {
        if (used < (192UL << 20)) {
            memset(arena + used, 0x5a, 1UL << 20);
            used += 1UL << 20;
            items += 2600;
        } else {
            for (int i = 0; i < 64; i++) arena[((size_t)rand_r(&seed) % (used >> 12)) << 12] ^= 1;
            items += 40;
        }
        usleep(100000);
        if (tick % 600 == 0) {
            printf("catalog-indexer: %zu items in the index\n", items);
            fflush(stdout);
        }
    }
}
C
cat > /opt/mail-digest/digest.py <<'PY'
import random, time
rnd = random.Random(3)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(0.5)
    n += rnd.randint(0, 3)
    if time.monotonic() - t0 >= 300:
        print(f"mail-digest: {n} digests queued in the last 5 minutes", flush=True)
        n, t0 = 0, time.monotonic()
PY
gcc -O2 -g -fno-omit-frame-pointer -pthread -o /opt/report-api/report-api /opt/report-api/main.c -lm
gcc -O2 -g -o /opt/catalog-indexer/catalog-indexer /opt/catalog-indexer/main.c
rm -f /opt/report-api/main.c /opt/catalog-indexer/main.c
ln -sf /usr/bin/python3 /usr/local/bin/mail-digest
cat > /etc/sysctl.d/60-strict-overcommit.conf <<'EOF2'
# strict memory accounting: refuse allocations up front instead of letting the OOM killer pick a victim
# (INC-2207 follow-up, after the OOM killer took down the payments database)
vm.overcommit_memory = 2
vm.overcommit_ratio = 50
EOF2
echo 50 > /proc/sys/vm/overcommit_ratio
# measured before report-api starts (its buffers come and go); 100 MB for its threads and libraries
limit=$(awk '/^CommitLimit:/ { print int($2 / 1024) }' /proc/meminfo)
committed=$(awk '/^Committed_AS:/ { print int($2 / 1024) }' /proc/meminfo)
arena=$(( (limit - committed - 100 - HEADROOM_MB) / 256 * 256 ))
if [ "$arena" -lt 1024 ]; then
    echo "setup: CommitLimit ${limit} MB, Committed_AS ${committed} MB: no room for the arena" >&2
    exit 1
fi
cat > /etc/catalog-indexer.conf <<EOF2
# catalog-indexer
# the index arena is reserved in one piece at start so it never fragments or runs out mid-build (CAT-412)
arena_mb = $arena
refresh_interval_s = 300
EOF2
systemd-run --quiet --unit=report-api /opt/report-api/report-api
sleep 1
systemd-run --quiet --unit=catalog-indexer /opt/catalog-indexer/catalog-indexer
sleep 2
systemd-run --quiet --unit=mail-digest /usr/local/bin/mail-digest /opt/mail-digest/digest.py
echo 2 > /proc/sys/vm/overcommit_memory
echo "setup: CommitLimit ${limit} MB, Committed_AS before the arena ${committed} MB, arena ${arena} MB"
