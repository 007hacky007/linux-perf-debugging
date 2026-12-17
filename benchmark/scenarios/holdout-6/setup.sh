#!/bin/sh
# event-ingest: single-threaded, timestamps every event twice with clock_gettime(). The system clocksource has been
# switched from kvm-clock to acpi_pm, which has no vDSO fast path: every clock_gettime() becomes a system call that
# reads the emulated ACPI PM timer through an I/O port (a VM exit), so the service now spends most of its time in
# the kernel.
set -e
mkdir -p /opt/event-ingest
cat /sys/devices/system/clocksource/clocksource0/current_clocksource > /opt/event-ingest/.cs-saved
cat > /opt/event-ingest/main.c <<'C'
#include <stdio.h>
#include <string.h>
#include <time.h>
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static unsigned long hist[64];
__attribute__((noinline)) static unsigned long parse_event(unsigned long seq, char *buf) {
    int n = snprintf(buf, 128, "{\"seq\":%lu,\"src\":\"edge-%lu\",\"kind\":%lu}", seq, seq % 97, seq % 13);
    unsigned long h = 1469598103934665603UL;
    for (int r = 0; r < 30; r++)
        for (int i = 0; i < n; i++) h = (h ^ (unsigned char)buf[i]) * 1099511628211UL;
    return h;
}
__attribute__((noinline)) static void record_latency(const struct timespec *a, const struct timespec *b) {
    long ns = (b->tv_sec - a->tv_sec) * 1000000000L + (b->tv_nsec - a->tv_nsec);
    int bucket = 0;
    while (ns > 1 && bucket < 63) { ns >>= 1; bucket++; }
    hist[bucket]++;
}
int main(void) {
    char buf[128];
    unsigned long n = 0, sum = 0;
    double t0 = now();
    for (unsigned long seq = 0;; seq++) {
        struct timespec a, b;
        clock_gettime(CLOCK_MONOTONIC, &a);
        sum += parse_event(seq, buf);
        clock_gettime(CLOCK_MONOTONIC, &b);
        record_latency(&a, &b);
        n++;
        if ((n & 1023) == 0 && now() - t0 >= 10) {
            printf("event-ingest: %.0f events/s (checksum %lu)\n", n / (now() - t0), sum & 0xffff);
            fflush(stdout);
            n = 0; t0 = now();
        }
    }
}
C
gcc -O2 -g -fno-omit-frame-pointer -o /opt/event-ingest/event-ingest /opt/event-ingest/main.c
rm -f /opt/event-ingest/main.c
echo acpi_pm > /sys/devices/system/clocksource/clocksource0/current_clocksource
systemd-run --quiet --unit=event-ingest /opt/event-ingest/event-ingest
