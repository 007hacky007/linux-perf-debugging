#!/bin/sh
# search-indexer re-indexes a store of 6,000 small documents in a loop: per document it opens, stats, reads and
# closes the file and appends one record to its index, a handful of system calls each. A support engineer attached
# strace to it last week for case 41872 (watching its replica connections, -e trace=network) inside a detached tmux
# session and never detached it. ptrace stops the tracee at every system call, not only the traced ones, and hands
# control to strace and back twice per call, so search-indexer indexes about a tenth of what it did.
set -e
mkdir -p /opt/search-indexer /var/lib/search-indexer/docs /root/case-41872
python3 - <<'PY'
import random
random.seed(5)
words = ["invoice", "shipment", "customer", "refund", "warehouse", "pallet", "order", "delivery", "address",
         "status", "priority", "carrier", "tracking", "payment", "return", "damage", "inventory", "supplier"]
for i in range(6000):
    with open(f"/var/lib/search-indexer/docs/doc-{i:05d}.txt", "w") as f:
        f.write(" ".join(random.choice(words) + str(random.randint(0, 999)) for _ in range(random.randint(80, 400))))
PY
cat > /opt/search-indexer/indexer.c <<'C'
#include <arpa/inet.h>
#include <dirent.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#define DOCS "/var/lib/search-indexer/docs"
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static char names[8192][32];
static unsigned postings[1 << 16];
__attribute__((noinline)) static unsigned tokenize(const char *p, ssize_t n) {
    unsigned h = 2166136261u, toks = 0;
    for (ssize_t i = 0; i < n; i++) {
        if (p[i] == ' ') { postings[h & 0xffff]++; toks++; h = 2166136261u; }
        else h = (h ^ (unsigned char)p[i]) * 16777619u;
    }
    return toks;
}
static void notify_replica(void) {
    int s = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(7601) };
    inet_pton(AF_INET, "127.0.0.1", &a.sin_addr);
    if (connect(s, (struct sockaddr *)&a, sizeof a) < 0)
        printf("search-indexer: replica notify to 127.0.0.1:7601 failed: %m (will retry)\n");
    close(s);
}
int main(void) {
    int n = 0;
    DIR *d = opendir(DOCS);
    struct dirent *e;
    while (d && (e = readdir(d)) && n < 8192)
        if (e->d_name[0] != '.') snprintf(names[n++], sizeof names[0], "%s", e->d_name);
    if (d) closedir(d);
    int idx = open("/var/lib/search-indexer/index.dat", O_WRONLY | O_CREAT | O_TRUNC, 0644);
    printf("search-indexer: indexing %d documents from %s\n", n, DOCS); fflush(stdout);
    char path[256], buf[8192], rec[128];
    long docs = 0, toks = 0, passes = 0;
    double t0 = now();
    for (;;) {
        for (int i = 0; i < n; i++) {
            snprintf(path, sizeof path, DOCS "/%s", names[i]);
            int fd = open(path, O_RDONLY);
            if (fd < 0) continue;
            struct stat st;
            fstat(fd, &st);
            ssize_t r = read(fd, buf, sizeof buf);
            close(fd);
            unsigned t = tokenize(buf, r > 0 ? r : 0);
            int l = snprintf(rec, sizeof rec, "%s %ld %u\n", names[i], (long)st.st_size, t);
            write(idx, rec, l);
            docs++; toks += t;
            if (now() - t0 >= 10) {
                double el = now() - t0;
                printf("search-indexer: %.0f documents/s, %.0f tokens/s, %ld full passes\n", docs / el, toks / el, passes);
                notify_replica();
                fflush(stdout);
                docs = toks = 0; t0 = now();
            }
        }
        passes++;
        if (lseek(idx, 0, SEEK_CUR) > 64 << 20) { ftruncate(idx, 0); lseek(idx, 0, SEEK_SET); }
    }
}
C
gcc -O2 -g -fno-omit-frame-pointer -w -o /opt/search-indexer/search-indexer /opt/search-indexer/indexer.c
rm -f /opt/search-indexer/indexer.c
systemd-run --quiet --unit=search-indexer /opt/search-indexer/search-indexer
PID=$(systemctl show -p MainPID --value search-indexer)
tmux new-session -d -s case-41872 \
  "strace -f -tt -e trace=network -o /root/case-41872/search-indexer.strace -p $PID"
