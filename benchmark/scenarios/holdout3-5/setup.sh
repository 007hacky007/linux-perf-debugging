#!/bin/sh
# asset-cdn serves about 150 requests/s, each one opening and reading one of 2,000 cached files (64-512 KB) in
# /srv/assets/store with 8 worker threads. The security agent secscan-agent has an fanotify permission mark
# (FAN_OPEN_PERM on the store directory's children): every open() of a file there blocks in the kernel until the agent
# has read and "scanned" the whole file and answered FAN_ALLOW. The agent is single-threaded and takes about 5 ms per
# file, so asset-cdn's opens queue behind it: its latency goes from well under a millisecond to tens of ms.
set -e
mkdir -p /srv/assets/store /opt/asset-cdn /opt/secscan-agent
python3 - <<'PY'
import os, random
rnd = random.Random(2)
for i in range(2000):
    with open(f"/srv/assets/store/asset-{i:04d}.bin", "wb") as f:
        f.write(os.urandom(rnd.choice([64, 128, 256, 256, 384, 512]) * 1024))
PY
cat > /opt/secscan-agent/agent.c <<'C'
#define _GNU_SOURCE
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/fanotify.h>
#include <time.h>
#include <unistd.h>
static unsigned char sig[1 << 16];
static unsigned long scanned, matched;
/* match the content against the signature table, one rolling hash per signature family */
__attribute__((noinline)) static int scan_buffer(const unsigned char *p, ssize_t n) {
    int hits = 0;
    for (int fam = 0; fam < 8; fam++) {
        unsigned h = 2166136261u + fam;
        for (ssize_t i = 0; i < n; i++) {
            h = (h ^ p[i]) * 16777619u;
            hits += sig[(h >> 8) & 0xffff] == 0xa5 && sig[h & 0xffff] == 0x5a;
        }
    }
    return hits;
}
static void scan_fd(int fd) {
    static unsigned char buf[65536];
    ssize_t r;
    off_t off = 0;
    while ((r = pread(fd, buf, sizeof buf, off)) > 0) {
        matched += scan_buffer(buf, r) > 1000000;
        off += r;
    }
    scanned++;
}
int main(int argc, char **argv) {
    srand(42);
    for (unsigned i = 0; i < sizeof sig; i++) sig[i] = rand() & 0xff;
    int fan = fanotify_init(FAN_CLASS_CONTENT | FAN_CLOEXEC, O_RDONLY | O_LARGEFILE);
    if (fan < 0) { perror("fanotify_init"); return 1; }
    for (int i = 1; i < argc; i++)
        if (fanotify_mark(fan, FAN_MARK_ADD, FAN_OPEN_PERM | FAN_EVENT_ON_CHILD, AT_FDCWD, argv[i]) < 0) {
            perror("fanotify_mark"); return 1;
        }
    printf("secscan-agent: on-access protection enabled (policy web-content, %d watch(es))\n", argc - 1);
    fflush(stdout);
    char ev[8192];
    time_t last = time(NULL);
    for (;;) {
        ssize_t len = read(fan, ev, sizeof ev);
        if (len <= 0) continue;
        struct fanotify_event_metadata *m = (void *)ev;
        for (; FAN_EVENT_OK(m, len); m = FAN_EVENT_NEXT(m, len)) {
            if (m->fd < 0) continue;
            if (m->mask & FAN_OPEN_PERM) {
                scan_fd(m->fd);
                struct fanotify_response resp = { .fd = m->fd, .response = FAN_ALLOW };
                write(fan, &resp, sizeof resp);
            }
            close(m->fd);
        }
        if (time(NULL) - last >= 60) {
            printf("secscan-agent: %lu files scanned, %lu threats found\n", scanned, matched);
            fflush(stdout);
            scanned = 0; last = time(NULL);
        }
    }
}
C
gcc -O2 -g -w -o /opt/secscan-agent/secscan-agent /opt/secscan-agent/agent.c
rm -f /opt/secscan-agent/agent.c
cat > /opt/asset-cdn/cdn.py <<'PY'
import os, queue, random, threading, time
STORE = "/srv/assets/store"
FILES = sorted(os.listdir(STORE))
q = queue.Queue()
lock = threading.Lock()
lat, sent = [], [0]
def worker(n):
    rnd = random.Random(n)
    while True:
        arrived = q.get()
        with open(f"{STORE}/{rnd.choice(FILES)}", "rb") as f:
            body = f.read()
        d = time.monotonic() - arrived
        with lock:
            lat.append(d)
            sent[0] += len(body)
for i in range(8):
    threading.Thread(target=worker, args=(i,), daemon=True).start()
print(f"asset-cdn: serving {len(FILES)} assets from {STORE} with 8 workers", flush=True)
rnd = random.Random(9)
t0 = nxt = time.monotonic()
while True:
    nxt += rnd.expovariate(150.0)
    d = nxt - time.monotonic()
    if d > 0:
        time.sleep(d)
    q.put(nxt)
    if time.monotonic() - t0 >= 10:
        el = time.monotonic() - t0
        with lock:
            l = sorted(lat)
            lat.clear()
            mb = sent[0] / 1e6
            sent[0] = 0
        if l:
            n = len(l)
            print(f"asset-cdn: {n / el:.0f} req/s, {mb / el:.0f} MB/s, p50 {l[n // 2] * 1000:.1f} ms, "
                  f"p99 {l[int(n * 0.99)] * 1000:.1f} ms, max {l[-1] * 1000:.0f} ms", flush=True)
        t0 = time.monotonic()
PY
ln -sf /usr/bin/python3 /usr/local/bin/asset-cdn
systemd-run --quiet --unit=secscan-agent /opt/secscan-agent/secscan-agent /srv/assets/store
sleep 1
systemd-run --quiet --unit=asset-cdn /usr/local/bin/asset-cdn /opt/asset-cdn/cdn.py
