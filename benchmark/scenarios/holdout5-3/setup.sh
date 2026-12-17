#!/bin/sh
# profile-store answers lookups for 16 client connections (16 threads, closed loop); each lookup is two dependent
# random 4 KB O_DIRECT reads (index page, then record page) from its 4 GB data file /srv/profile-store/profiles.db.
# A udev rule copied from the old base image ("NCQ off for the old array controller") and the live setting put
# sda's SCSI device queue depth at 1 (/sys/block/sda/device/queue_depth): the disk is sent one command at a time,
# so the 16 threads' reads queue in the block layer (served unfairly: some wait seconds). iostat shows sda
# with an aqu-sz of about 15 and a r_await many times the device's own service time, which looks like a
# slow, saturated disk, but the device completes each read in a fraction of a millisecond; with the default depth
# the same SSD serves many reads in parallel and profile-store's throughput is several times higher.
set -e
mkdir -p /srv/profile-store /opt/profile-store
QD=/sys/block/sda/device/queue_depth
[ -w "$QD" ] || { echo "setup: $QD is not writable" >&2; exit 1; }
cat "$QD" > /opt/profile-store/.qd
dd if=/dev/urandom of=/srv/profile-store/profiles.db bs=4M count=1024 status=none
sync
cat > /opt/profile-store/main.c <<'C'
#define _GNU_SOURCE
#include <fcntl.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#define THREADS 16
#define BLK 4096
#define CAP 4000000
static int fd;
static unsigned long nblk;
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static double *lat;
static int nlat;
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static int cmp(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }
static unsigned long pick(unsigned *seed) { return (((unsigned long)rand_r(seed) << 16) ^ (unsigned long)rand_r(seed)) % nblk; }
__attribute__((noinline)) static unsigned lookup(unsigned char *buf, unsigned *seed) {
    if (pread(fd, buf, BLK, (off_t)(pick(seed) * BLK)) != BLK) return 0;  /* index page */
    unsigned key = buf[17] | buf[18] << 8;
    if (pread(fd, buf, BLK, (off_t)(pick(seed) * BLK)) != BLK) return 0;  /* record page */
    return key ^ buf[key % BLK];
}
static void *worker(void *arg) {
    unsigned seed = (unsigned)(long)arg * 7919u + 3;
    unsigned char *buf;
    if (posix_memalign((void **)&buf, BLK, BLK)) return NULL;
    unsigned long sink = 0;
    double l[64];
    int k = 0;
    for (;;) {
        double t = now();
        sink += lookup(buf, &seed);
        l[k++] = now() - t;
        if (k == 64) {
            pthread_mutex_lock(&mu);
            if (nlat + 64 <= CAP) { memcpy(lat + nlat, l, sizeof l); nlat += 64; }
            pthread_mutex_unlock(&mu);
            k = 0;
        }
    }
    return (void *)sink;
}
int main(void) {
    fd = open("/srv/profile-store/profiles.db", O_RDONLY | O_DIRECT);
    if (fd < 0) { perror("profile-store: open"); return 1; }
    struct stat st;
    fstat(fd, &st);
    nblk = st.st_size / BLK;
    lat = malloc(CAP * sizeof *lat);
    double *l = malloc(CAP * sizeof *l);
    printf("profile-store: %lu MB of profiles, serving %d client connections\n", (unsigned long)(st.st_size >> 20), THREADS);
    fflush(stdout);
    pthread_t th;
    for (long i = 0; i < THREADS; i++) pthread_create(&th, NULL, worker, (void *)i);
    for (;;) {
        double t0 = now();
        sleep(10);
        pthread_mutex_lock(&mu);
        int n = nlat;
        memcpy(l, lat, n * sizeof *l);
        nlat = 0;
        pthread_mutex_unlock(&mu);
        if (!n) continue;
        qsort(l, n, sizeof *l, cmp);
        printf("profile-store: %.0f lookups/s, p50 %.2f ms, p99 %.2f ms, max %.1f ms\n",
               n / (now() - t0), l[n / 2] * 1e3, l[(int)(n * 0.99)] * 1e3, l[n - 1] * 1e3);
        fflush(stdout);
    }
}
C
gcc -O2 -g -fno-omit-frame-pointer -pthread -o /opt/profile-store/profile-store /opt/profile-store/main.c
rm -f /opt/profile-store/main.c
cat > /etc/udev/rules.d/61-array-queue-depth.rules <<'EOF2'
# old array controller: NCQ off, otherwise commands time out under load (vendor KB 4471, base image v2)
ACTION=="add|change", SUBSYSTEM=="scsi", ATTR{type}=="0", ATTR{queue_depth}="1"
EOF2
echo 1 > "$QD"
[ "$(cat "$QD")" = 1 ] || { echo "setup: queue_depth did not change" >&2; exit 1; }
systemd-run --quiet --unit=profile-store /opt/profile-store/profile-store
