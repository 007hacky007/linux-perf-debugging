#!/bin/sh
# doc-render: single-threaded, renders pages with a few 100-500 KB scratch buffers per page. Its environment file sets
# glibc malloc tunables (fixed mmap threshold 64 KB, trim threshold 0), so every buffer is a fresh mmap that is
# page-faulted in and munmapped again: most of its CPU goes to the kernel.
set -e
mkdir -p /opt/doc-render
cat > /opt/doc-render/main.c <<'C'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static const size_t glyph_sizes[4] = {192 << 10, 320 << 10, 128 << 10, 448 << 10};
__attribute__((noinline)) static unsigned long layout_text(unsigned char *g, size_t n, int page) {
    unsigned long h = page;
    for (size_t i = 0; i < n; i += 64) { g[i] = (unsigned char)(h >> 3); h = h * 31 + g[i] + i; }
    return h;
}
__attribute__((noinline)) static unsigned long rasterize(unsigned char *canvas, size_t cn, const unsigned char *g, size_t gn) {
    unsigned long h = 0;
    for (size_t i = 0; i < cn; i += 64) { canvas[i] ^= g[i % gn]; h += canvas[i] * (i | 1); }
    return h;
}
__attribute__((noinline)) static unsigned long render_page(int page) {
    size_t gn = glyph_sizes[page & 3], cn = 256 << 10;
    unsigned char *glyphs = malloc(gn);
    unsigned char *canvas = malloc(cn);
    unsigned char *out = malloc(96 << 10);
    if (!glyphs || !canvas || !out) abort();
    memset(canvas, 0xff, cn);
    unsigned long h = layout_text(glyphs, gn, page);
    h += rasterize(canvas, cn, glyphs, gn);
    memcpy(out, canvas, 96 << 10);
    h += out[page % (96 << 10)];
    free(out); free(canvas); free(glyphs);
    return h;
}
static unsigned long load_fonts(void) {
    size_t n = 6 << 20;
    unsigned char *f = malloc(n);
    if (!f) abort();
    for (size_t i = 0; i < n; i += 4096) f[i] = (unsigned char)i;
    unsigned long h = 0;
    for (size_t i = 0; i < n; i += 4096) h += f[i];
    free(f);
    return h;
}
int main(void) {
    unsigned long fonts = load_fonts();
    printf("doc-render: font cache checked (%lu)\n", fonts & 0xff);
    fflush(stdout);
    double t0 = now();
    unsigned long n = 0, sum = 0;
    for (int page = 0;; page++) {
        sum += render_page(page);
        n++;
        if ((n & 127) == 0 && now() - t0 >= 10) {
            printf("doc-render: %.0f pages/s (checksum %lu)\n", n / (now() - t0), sum & 0xffff);
            fflush(stdout);
            n = 0; t0 = now();
        }
    }
}
C
gcc -O2 -g -fno-omit-frame-pointer -o /opt/doc-render/doc-render /opt/doc-render/main.c
rm -f /opt/doc-render/main.c
cat > /etc/default/doc-render <<'EOF2'
# doc-render runtime settings
DOC_RENDER_QUEUE=/var/spool/doc-render
DOC_RENDER_DPI=150
# keep RSS low on shared hosts (memory review, ticket OPS-2291)
MALLOC_MMAP_THRESHOLD_=65536
MALLOC_TRIM_THRESHOLD_=0
MALLOC_TOP_PAD_=0
EOF2
systemd-run --quiet --unit=doc-render -p EnvironmentFile=/etc/default/doc-render /opt/doc-render/doc-render
