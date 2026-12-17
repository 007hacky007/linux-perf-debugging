#!/bin/sh
# payout-worker (a container, image payout-worker:2.3) works through a backlog of payouts with 4 worker threads; for
# each payout it resolves ledger-api.corp.internal, connects to it, posts the payout and reads the answer. The
# "corporate network" is the network namespace corp (veth corp0, 10.53.0.0/24): ledger-api on 10.53.0.10:8080 and the
# DNS server corp-dns on 10.53.0.53. The container was started with --dns 10.53.0.52 --dns 10.53.0.53: the first
# server is the old resolver, which no longer answers (its address now drops DNS traffic). glibc's resolver asks the
# first server, waits its 5 s timeout, then asks the second, so every payout takes just over 5 s.
set -e
mkdir -p /opt/payout-worker/rootfs/usr/local/bin /opt/payout-worker/rootfs/etc /opt/ledger-api /opt/corp-dns

# the corporate network
ip netns add corp
ip link add corp0 type veth peer name eth0 netns corp
ip addr add 10.53.0.1/24 dev corp0
ip link set corp0 up
ip -n corp addr add 10.53.0.10/24 dev eth0
ip -n corp addr add 10.53.0.52/24 dev eth0
ip -n corp addr add 10.53.0.53/24 dev eth0
ip -n corp link set lo up
ip -n corp link set eth0 up
ip -n corp route add default via 10.53.0.1
ip netns exec corp nft -f - <<'NFT'
table ip oldresolver {
    chain input {
        type filter hook input priority 0; policy accept;
        ip daddr 10.53.0.52 udp dport 53 drop
        ip daddr 10.53.0.52 tcp dport 53 drop
    }
}
NFT

cat > /opt/corp-dns/dns.py <<'PY'
import socket, struct
ZONE = {"ledger-api.corp.internal.": "10.53.0.10"}
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("10.53.0.53", 53))
print("corp-dns: serving corp.internal on 10.53.0.53:53", flush=True)
while True:
    data, addr = s.recvfrom(1500)
    if len(data) < 17:
        continue
    tid, flags = struct.unpack(">HH", data[:4])
    i, labels = 12, []
    while i < len(data) and data[i]:
        labels.append(data[i + 1:i + 1 + data[i]].decode(errors="replace"))
        i += data[i] + 1
    qtype, = struct.unpack(">H", data[i + 1:i + 3])
    question = data[12:i + 5]
    name = ".".join(labels).lower() + "."
    ip = ZONE.get(name)
    answer, an, rcode = b"", 0, 0
    if ip is None:
        rcode = 3
    elif qtype == 1:
        answer, an = b"\xc0\x0c" + struct.pack(">HHIH", 1, 1, 60, 4) + socket.inet_aton(ip), 1
    s.sendto(struct.pack(">HHHHHH", tid, 0x8580 | (flags & 0x0100) | rcode, 1, an, 0, 0) + question + answer, addr)
PY
cat > /opt/ledger-api/api.py <<'PY'
import json, socketserver, time
class H(socketserver.StreamRequestHandler):
    def handle(self):
        line = self.rfile.readline()
        length = 0
        while line not in (b"\r\n", b"\n", b""):
            if line.lower().startswith(b"content-length:"):
                length = int(line.split(b":")[1])
            line = self.rfile.readline()
        body = self.rfile.read(length)
        time.sleep(0.002)
        out = json.dumps({"status": "booked", "ref": hash(body) & 0xffffffff}).encode()
        self.wfile.write(b"HTTP/1.1 200 OK\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % (len(out), out))
class S(socketserver.ThreadingTCPServer):
    daemon_threads = True
    allow_reuse_address = True
print("ledger-api: listening on 10.53.0.10:8080", flush=True)
S(("10.53.0.10", 8080), H).serve_forever()
PY
ln -sf /usr/bin/python3 /usr/local/bin/corp-dns
ln -sf /usr/bin/python3 /usr/local/bin/ledger-api
systemd-run --quiet --unit=corp-dns -p NetworkNamespacePath=/run/netns/corp /usr/local/bin/corp-dns /opt/corp-dns/dns.py
systemd-run --quiet --unit=ledger-api -p NetworkNamespacePath=/run/netns/corp /usr/local/bin/ledger-api /opt/ledger-api/api.py

# the payout-worker image: one C binary on glibc
cat > /opt/payout-worker/worker.c <<'C'
#include <netdb.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>
#define WORKERS 4
static const char *host;
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static double lat[100000];
static int nlat, nfail;
static long backlog = 250000;
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static int cmp(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }
static int post_payout(unsigned id) {
    struct addrinfo hints = { .ai_family = AF_UNSPEC, .ai_socktype = SOCK_STREAM }, *res;
    if (getaddrinfo(host, "8080", &hints, &res)) return -1;
    int s = socket(res->ai_family, res->ai_socktype, 0), ok = -1;
    if (s >= 0 && connect(s, res->ai_addr, res->ai_addrlen) == 0) {
        char body[128], req[512], resp[512];
        int bl = snprintf(body, sizeof body, "{\"payout\": %u, \"amount\": %u.%02u, \"currency\": \"EUR\"}", id, id % 5000, id % 100);
        int rl = snprintf(req, sizeof req, "POST /v1/payouts HTTP/1.1\r\nHost: %s\r\nContent-Length: %d\r\n\r\n%s", host, bl, body);
        if (write(s, req, rl) == rl && read(s, resp, sizeof resp) > 0) ok = 0;
    }
    if (s >= 0) close(s);
    freeaddrinfo(res);
    return ok;
}
static void *worker(void *arg) {
    unsigned id = (unsigned)(long)arg * 1000003u;
    for (;;) {
        double t = now();
        usleep(20000); /* build the payout: account checks, limits */
        int r = post_payout(++id);
        double d = now() - t;
        pthread_mutex_lock(&mu);
        if (r) nfail++;
        else { if (nlat < 100000) lat[nlat++] = d; backlog--; }
        pthread_mutex_unlock(&mu);
        if (r) sleep(1);
    }
    return NULL;
}
int main(void) {
    host = getenv("LEDGER_HOST") ? getenv("LEDGER_HOST") : "ledger-api";
    printf("payout-worker 2.3: %d workers, ledger at %s:8080, %ld payouts queued\n", WORKERS, host, backlog);
    fflush(stdout);
    pthread_t th;
    for (long i = 0; i < WORKERS; i++) pthread_create(&th, NULL, worker, (void *)i);
    for (;;) {
        double t0 = now();
        sleep(30);
        pthread_mutex_lock(&mu);
        int n = nlat, f = nfail;
        static double l[100000];
        memcpy(l, lat, n * sizeof lat[0]);
        nlat = nfail = 0;
        long b = backlog;
        pthread_mutex_unlock(&mu);
        double el = now() - t0;
        if (n) {
            qsort(l, n, sizeof l[0], cmp);
            printf("payout-worker: %.1f payouts/s, payout time p50 %.3f s, p99 %.3f s, %d failed, %ld still queued\n",
                   n / el, l[n / 2], l[(int)(n * 0.99)], f, b);
        } else
            printf("payout-worker: 0 payouts/s, %d failed, %ld still queued\n", f, b);
        fflush(stdout);
    }
}
C
gcc -O2 -g -w -pthread -o /opt/payout-worker/rootfs/usr/local/bin/payout-worker /opt/payout-worker/worker.c
rm -f /opt/payout-worker/worker.c
for lib in $(ldd /opt/payout-worker/rootfs/usr/local/bin/payout-worker | grep -o '/[^ ]*'); do
    mkdir -p "/opt/payout-worker/rootfs$(dirname "$lib")"
    cp -L "$lib" "/opt/payout-worker/rootfs$lib"
done
printf 'hosts: files dns\n' > /opt/payout-worker/rootfs/etc/nsswitch.conf
printf 'root:x:0:0:root:/:/usr/local/bin/payout-worker\n' > /opt/payout-worker/rootfs/etc/passwd
docker rm -f payout-worker >/dev/null 2>&1 || true
tar -C /opt/payout-worker/rootfs -c . | docker import -c 'ENTRYPOINT ["/usr/local/bin/payout-worker"]' - payout-worker:2.3 >/dev/null
rm -rf /opt/payout-worker
docker run -d --quiet --name payout-worker --restart=always --dns 10.53.0.52 --dns 10.53.0.53 \
  --dns-search corp.internal -e LEDGER_HOST=ledger-api.corp.internal payout-worker:2.3 >/dev/null
