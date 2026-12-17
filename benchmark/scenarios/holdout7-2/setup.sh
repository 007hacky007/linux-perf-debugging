#!/bin/sh
# fare-index answers fare lookups from a 6 GB in-memory index, single-threaded and CPU-bound. Each lookup walks a
# chain of 64 dependent probes spread over the whole index, so nearly every probe misses the TLB. fare-index
# asks for transparent huge pages on its index (madvise MADV_HUGEPAGE; VmFlags "hg" in smaps), which the kernel's
# default THP mode (madvise) grants: 2 MB pages keep the page walks short. The new base image's host-tuning job
# ("profile db-host", DBA-311) sets /sys/kernel/mm/transparent_hugepage/enabled and defrag to never before the
# services start, so the index is mapped with 4 KB pages (AnonHugePages 0 kB) and every TLB miss costs a full
# 4-level walk (under EPT in this VM): about half the lookups per second, with the same profile (all user time in
# lookup_fare), so nothing looks different except a lower IPC. fare-feed and rate-loader are decoys.
set -e
T=/sys/kernel/mm/transparent_hugepage
[ -w $T/enabled ] || { echo "setup: no transparent huge page control" >&2; exit 1; }
mkdir -p /opt/fare-index/bin /opt/fare-feed /opt/rate-loader /var/lib/host-tuning
cat > /etc/fare-index.conf <<'EOF2'
# fare-index
index_mb = 6144
probes_per_lookup = 64
EOF2
cat > /opt/fare-index/main.c <<'C'
#define _GNU_SOURCE
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static uint64_t *slots;
static uint64_t nslots;
static unsigned probes = 64;
static volatile uint64_t checksum;
static inline uint64_t slot_of(uint64_t h) { return (uint64_t)(((unsigned __int128)h * nslots) >> 64); }
__attribute__((noinline)) static void build_index(void) {
    for (uint64_t i = 0; i < nslots; i++) {
        uint64_t x = (i + 1) * 0x9E3779B97F4A7C15ULL;
        x ^= x >> 29;
        slots[i] = x * 0xBF58476D1CE4E5B9ULL;
    }
}
__attribute__((noinline)) static uint64_t lookup_fare(uint64_t key) {
    uint64_t h = key * 0x94D049BB133111EBULL;
    for (unsigned k = 0; k < probes; k++)
        h = slots[slot_of(h ^ k)];
    return h;
}
int main(void) {
    unsigned long mb = 6144;
    char line[256];
    FILE *f = fopen("/etc/fare-index.conf", "r");
    if (f) {
        while (fgets(line, sizeof line, f)) {
            sscanf(line, " index_mb = %lu", &mb);
            sscanf(line, " probes_per_lookup = %u", &probes);
        }
        fclose(f);
    }
    size_t size = (size_t)mb << 20;
    slots = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (slots == MAP_FAILED) { perror("fare-index: mmap"); return 1; }
    madvise(slots, size, MADV_HUGEPAGE);
    nslots = size / sizeof *slots;
    double t = now();
    build_index();
    printf("fare-index: index ready: %lu MB, %lu million fares, built in %.1f s\n", mb, (unsigned long)(nslots / 1000000), now() - t);
    fflush(stdout);
    uint64_t key = 12345, sink = 0, n = 0;
    double t0 = now();
    for (;;) {
        for (int i = 0; i < 4096; i++) {
            key = key * 6364136223846793005ULL + 1442695040888963407ULL;
            sink += lookup_fare(key);
        }
        checksum = sink;
        n += 4096;
        double el = now() - t0;
        if (el >= 10) {
            printf("fare-index: %lu lookups in the last %.0f s (%.0f/s)\n", (unsigned long)n, el, n / el);
            fflush(stdout);
            n = 0;
            t0 = now();
        }
    }
    return (int)sink;
}
C
gcc -O2 -g -fno-omit-frame-pointer -o /opt/fare-index/bin/fare-index /opt/fare-index/main.c
rm -f /opt/fare-index/main.c
cat > /usr/local/sbin/host-tuning <<'SH'
#!/bin/sh
# host-tuning: base image 2024.11, profile db-host
T=/sys/kernel/mm/transparent_hugepage
[ -f /var/lib/host-tuning/previous ] || echo "enabled=$(sed 's/.*\[\(.*\)\].*/\1/' $T/enabled) defrag=$(sed 's/.*\[\(.*\)\].*/\1/' $T/defrag)" > /var/lib/host-tuning/previous
# DBA-311: database vendor recommends disabling transparent huge pages on database hosts
echo never > $T/enabled
echo never > $T/defrag
echo "host-tuning: profile db-host applied: transparent_hugepage enabled=never defrag=never (DBA-311)"
SH
chmod 755 /usr/local/sbin/host-tuning
cat > /opt/fare-feed/feed.py <<'PY'
import random, time
rnd = random.Random(8)
n, t0 = 0, time.monotonic()
while True:
    time.sleep(rnd.uniform(0.01, 0.05))
    n += rnd.randint(1, 20)
    if time.monotonic() - t0 >= 60:
        print(f"fare-feed: {n} fare updates queued for the next index build", flush=True)
        n, t0 = 0, time.monotonic()
PY
cat > /opt/rate-loader/loader.py <<'PY'
import random, time
rnd = random.Random(1)
buf = bytearray(64 << 20)
while True:
    time.sleep(20)
    for i in range(0, len(buf), 4096):
        buf[i] = rnd.randrange(256)
    print(f"rate-loader: currency table refreshed ({rnd.randint(150, 170)} currencies)", flush=True)
PY
ln -sf /usr/bin/python3 /usr/local/bin/fare-feed
ln -sf /usr/bin/python3 /usr/local/bin/rate-loader
systemd-run --quiet --unit=host-tuning -p Type=oneshot -p RemainAfterExit=yes /usr/local/sbin/host-tuning
systemd-run --quiet --unit=fare-feed /usr/local/bin/fare-feed /opt/fare-feed/feed.py
systemd-run --quiet --unit=fare-index /opt/fare-index/bin/fare-index
systemd-run --quiet --unit=rate-loader /usr/local/bin/rate-loader /opt/rate-loader/loader.py
