#!/bin/sh
# clickstream-export turns about 80,000 click events per second into CSV lines (about 90 bytes each) appended to
# /srv/clickstream/clickstream.csv, which a collector tails. It writes each event field by field (fputs and fputc,
# 16 calls per event) through a stdio stream whose buffer size comes from /etc/clickstream-export.conf. A change
# (CHG-2231) set write_buffer_bytes = 0, so the stream is unbuffered (setvbuf _IONBF) and every fputs/fputc is its
# own write() system call: about 16 writes of 1-24 bytes per event, about 1.3 million system calls per second needed.
# clickstream-export now keeps one CPU busy, mostly in the kernel (syscall entry, vfs_write, ext4 buffered write),
# writes only part of the input and its backlog grows. It never calls fsync; the disk is barely touched by it.
# orders-db is a strong but irrelevant lead: a small database on the same disk that commits with fdatasync about
# 50 times a second, so iostat shows steady writes and cache flushes and orders-db sits in D state on fdatasync.
set -e
mkdir -p /opt/clickstream-export /opt/orders-db /opt/session-gc /srv/clickstream /srv/orders-db
cat > /etc/clickstream-export.conf <<'EOF2'
# clickstream-export
[output]
dir = /srv/clickstream
rotate_mb = 128
keep_files = 4
# CHG-2231: write every record through at once (the collector tails this file)
write_buffer_bytes = 0
EOF2
cat > /opt/clickstream-export/main.c <<'C'
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#define RATE 80000.0
static char outdir[256] = "/srv/clickstream";
static long rotate_mb = 128, keep_files = 4, bufsize = 65536;
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static void load_config(const char *path) {
    FILE *c = fopen(path, "r");
    char line[512], key[64], val[256];
    if (!c) return;
    while (fgets(line, sizeof line, c)) {
        if (line[0] == '#' || line[0] == '[') continue;
        if (sscanf(line, " %63[^ =] = %255s", key, val) != 2) continue;
        if (!strcmp(key, "dir")) snprintf(outdir, sizeof outdir, "%s", val);
        else if (!strcmp(key, "rotate_mb")) rotate_mb = atol(val);
        else if (!strcmp(key, "keep_files")) keep_files = atol(val);
        else if (!strcmp(key, "write_buffer_bytes")) bufsize = atol(val);
    }
    fclose(c);
}
static FILE *open_output(void) {
    char p[300];
    snprintf(p, sizeof p, "%s/clickstream.csv", outdir);
    FILE *f = fopen(p, "a");
    if (!f) { perror(p); exit(1); }
    if (bufsize > 0) setvbuf(f, NULL, _IOFBF, (size_t)bufsize);
    else setvbuf(f, NULL, _IONBF, 0);
    return f;
}
static FILE *rotate(FILE *f, long seq) {
    char a[300], b[300];
    fclose(f);
    snprintf(a, sizeof a, "%s/clickstream.csv", outdir);
    snprintf(b, sizeof b, "%s/clickstream-%06ld.csv", outdir, seq);
    rename(a, b);
    if (seq >= keep_files) {
        snprintf(b, sizeof b, "%s/clickstream-%06ld.csv", outdir, seq - keep_files);
        unlink(b);
    }
    return open_output();
}
static const char *pages[] = { "/", "/search", "/product/view", "/cart", "/checkout", "/account", "/help/returns",
                               "/category/garden", "/category/kitchen", "/deals/today" };
static const char *refs[] = { "direct", "google", "newsletter", "partner-feed", "app", "social" };
static const char *agents[] = { "chrome-desktop", "safari-ios", "firefox-desktop", "android-app", "ios-app" };
static const char *countries[] = { "CZ", "DE", "AT", "PL", "SK", "HU", "NL", "FR" };
__attribute__((noinline)) static size_t write_event(FILE *f, unsigned *seed) {
    char ts[40], sess[24], user[16], ms[16];
    struct timespec t;
    clock_gettime(CLOCK_REALTIME, &t);
    struct tm tm;
    gmtime_r(&t.tv_sec, &tm);
    size_t n = strftime(ts, sizeof ts, "%Y-%m-%dT%H:%M:%S", &tm);
    snprintf(ts + n, sizeof ts - n, ".%03ldZ", t.tv_nsec / 1000000);
    snprintf(sess, sizeof sess, "%08x%08x", rand_r(seed), rand_r(seed));
    snprintf(user, sizeof user, "u%07d", rand_r(seed) % 5000000);
    snprintf(ms, sizeof ms, "%d", 20 + rand_r(seed) % 900);
    const char *fields[8] = { ts, sess, user, pages[rand_r(seed) % 10], refs[rand_r(seed) % 6],
                              agents[rand_r(seed) % 5], ms, countries[rand_r(seed) % 8] };
    size_t len = 0;
    for (int i = 0; i < 8; i++) {
        fputs(fields[i], f);
        fputc(i == 7 ? '\n' : ',', f);
        len += strlen(fields[i]) + 1;
    }
    return len;
}
int main(void) {
    load_config("/etc/clickstream-export.conf");
    FILE *f = open_output();
    printf("clickstream-export: writing %s/clickstream.csv (rotate at %ld MB, keep %ld), input about %.0f events/s\n",
           outdir, rotate_mb, keep_files, RATE);
    fflush(stdout);
    unsigned seed = 77;
    unsigned long written = 0, win = 0;
    long seq = 0;
    size_t bytes = 0;
    double start = now(), last = start;
    for (;;) {
        double t = now();
        unsigned long arrived = (unsigned long)((t - start) * RATE);
        if (written >= arrived) {
            usleep(1000);
        } else {
            unsigned long todo = arrived - written;
            if (todo > 2000) todo = 2000;
            for (unsigned long i = 0; i < todo; i++) bytes += write_event(f, &seed);
            written += todo;
            win += todo;
            if (bytes >= (size_t)rotate_mb << 20) {
                f = rotate(f, seq++);
                bytes = 0;
            }
        }
        if (t - last >= 10) {
            printf("clickstream-export: %.0f events/s written, %.0f/s arriving, backlog %lu events\n",
                   win / (t - last), RATE, arrived - (written < arrived ? written : arrived));
            fflush(stdout);
            win = 0;
            last = t;
        }
    }
}
C
gcc -O2 -g -fno-omit-frame-pointer -o /opt/clickstream-export/clickstream-export /opt/clickstream-export/main.c
rm -f /opt/clickstream-export/main.c
dd if=/dev/zero of=/srv/orders-db/wal.dat bs=1M count=64 status=none
cat > /opt/orders-db/db.py <<'PY'
import os, random, time
# orders-db: commits each order batch to its write-ahead log with fdatasync
fd = os.open("/srv/orders-db/wal.dat", os.O_RDWR)
SIZE = os.fstat(fd).st_size
REC = 8192
rnd = random.Random(4)
off, n, spent, t0 = 0, 0, 0.0, time.monotonic()
print("orders-db: ready, write-ahead log /srv/orders-db/wal.dat", flush=True)
while True:
    os.pwrite(fd, os.urandom(REC), off)
    s = time.monotonic()
    os.fdatasync(fd)
    spent += time.monotonic() - s
    n += 1
    off = (off + REC) % SIZE
    time.sleep(rnd.uniform(0.004, 0.012))
    if time.monotonic() - t0 >= 60:
        print(f"orders-db: {n} commits in the last minute, avg flush {spent / n * 1000:.1f} ms", flush=True)
        n, spent, t0 = 0, 0.0, time.monotonic()
PY
cat > /opt/session-gc/gc.py <<'PY'
import random, time
rnd = random.Random(8)
while True:
    time.sleep(60)
    print(f"session-gc: expired {rnd.randint(200, 900)} sessions", flush=True)
PY
ln -sf /usr/bin/python3 /usr/local/bin/orders-db
ln -sf /usr/bin/python3 /usr/local/bin/session-gc
systemd-run --quiet --unit=orders-db /usr/local/bin/orders-db /opt/orders-db/db.py
systemd-run --quiet --unit=clickstream-export /opt/clickstream-export/clickstream-export
systemd-run --quiet --unit=session-gc /usr/local/bin/session-gc /opt/session-gc/gc.py
