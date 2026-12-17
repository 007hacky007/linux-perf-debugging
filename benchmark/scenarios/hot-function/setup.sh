#!/bin/sh
# pricing-engine: single-threaded, CPU-bound; most of its time goes to strcmp called from a linear table scan.
set -e
mkdir -p /opt/pricing-engine
if [ ! -x /opt/pricing-engine/pricing-engine ]; then
cat > /opt/pricing-engine/main.c <<'C'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#define N 40000
static char skus[N][24];
static double discounts[N];
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
__attribute__((noinline)) static unsigned long checksum(const char *s) {
    unsigned long h = 5381;
    for (int r = 0; r < 60; r++) for (const char *p = s; *p; p++) h = h * 33 + (unsigned char)*p;
    return h;
}
__attribute__((noinline)) static double lookup_discount(const char *sku) {
    for (int i = 0; i < N; i++) if (strcmp(skus[i], sku) == 0) return discounts[i];
    return 0;
}
__attribute__((noinline)) static double quote_price(const char *sku, double base) {
    unsigned long c = checksum(sku);
    return base * (1 - lookup_discount(sku)) + (double)(c % 3) * 0.001;
}
int main(void) {
    for (int i = 0; i < N; i++) {
        snprintf(skus[i], sizeof skus[i], "SKU-%08d", (int)((i * 7919L) % 99991));
        discounts[i] = (i % 20) / 100.0;
    }
    srand(42);
    double t0 = now(), sum = 0;
    unsigned long n = 0;
    for (;;) {
        char sku[24];
        snprintf(sku, sizeof sku, "SKU-%08d", (int)(((rand() % N) * 7919L) % 99991));
        sum += quote_price(sku, 10.0);
        n++;
        if ((n & 255) == 0 && now() - t0 >= 10) {
            printf("pricing-engine: %.0f quotes/s (checksum %.0f)\n", n / (now() - t0), sum);
            fflush(stdout);
            n = 0; t0 = now();
        }
    }
}
C
gcc -O2 -g -fno-omit-frame-pointer -o /opt/pricing-engine/pricing-engine /opt/pricing-engine/main.c
rm -f /opt/pricing-engine/main.c
fi
systemd-run --quiet --unit=pricing-engine /opt/pricing-engine/pricing-engine
