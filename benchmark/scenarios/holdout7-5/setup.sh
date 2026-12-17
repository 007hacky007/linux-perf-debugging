#!/bin/sh
# md-feed publishes about 120,000 market-data messages per second to msg-bridge over a UNIX datagram socket (in
# batches, with sendmmsg); msg-bridge forwards each one to pricer with one recv() and one send() per message, so it
# makes about 240,000 system calls per second. A compliance change (SEC-2290) installed an audit rule set that
# records everything contractor accounts do: one rule per contractor account, 520 of them, each
# "-a always,exit -F arch=b64 -S all -F auid=N". Syscall exit rules are evaluated one after another on every
# system call of every audited task (all tasks once auditing is enabled), and with -S all every rule must be
# checked in full, so each system call now costs about 10 microseconds more in the kernel (__audit_syscall_exit ->
# audit_filter_syscall -> audit_filter_rules), although no rule ever matches here and nothing is logged.
# msg-bridge falls from about 35% of one CPU to 100% (mostly system time) and forwards only about 40,000
# messages/s; md-feed drops the rest. risk-report is a decoy.
set -e
command -v auditctl >/dev/null && [ -x /sbin/auditd ] || { echo "setup: auditd is not installed (apt install auditd)" >&2; exit 1; }
mkdir -p /opt/msg-bridge/bin /opt/md-feed/bin /opt/pricer/bin /opt/risk-report /run/msg-bridge /run/pricer
cat > /opt/msg-bridge/bridge.c <<'C'
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static int unix_sock(const char *path, int do_bind) {
    struct sockaddr_un a = { .sun_family = AF_UNIX };
    strncpy(a.sun_path, path, sizeof a.sun_path - 1);
    int s = socket(AF_UNIX, SOCK_DGRAM, 0);
    if (do_bind) { unlink(path); if (bind(s, (struct sockaddr *)&a, sizeof a)) { perror("bind"); return -1; } }
    else while (connect(s, (struct sockaddr *)&a, sizeof a)) sleep(1);
    return s;
}
int main(void) {
    int out = unix_sock("/run/pricer/in.sock", 0);
    int in = unix_sock("/run/msg-bridge/in.sock", 1);
    if (in < 0) return 1;
    printf("msg-bridge: forwarding /run/msg-bridge/in.sock -> /run/pricer/in.sock\n");
    fflush(stdout);
    char buf[2048];
    unsigned long n = 0;
    double t0 = now();
    for (;;) {
        ssize_t r = recv(in, buf, sizeof buf, 0);
        if (r <= 0) continue;
        send(out, buf, r, 0);
        if ((++n & 4095) == 0) {
            double el = now() - t0;
            if (el >= 10) {
                printf("msg-bridge: forwarded %lu messages in the last %.0f s (%.0f/s)\n", n, el, n / el);
                fflush(stdout);
                n = 0;
                t0 = now();
            }
        }
    }
}
C
cat > /opt/md-feed/feed.c <<'C'
#define _GNU_SOURCE
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>
#define PER_TICK 120 /* every millisecond: 120,000 messages per second */
int main(void) {
    struct sockaddr_un a = { .sun_family = AF_UNIX };
    strcpy(a.sun_path, "/run/msg-bridge/in.sock");
    int s = socket(AF_UNIX, SOCK_DGRAM, 0);
    while (connect(s, (struct sockaddr *)&a, sizeof a)) sleep(1);
    static char msg[PER_TICK][200];
    struct mmsghdr mm[PER_TICK];
    struct iovec iov[PER_TICK];
    memset(mm, 0, sizeof mm);
    for (int i = 0; i < PER_TICK; i++) {
        memset(msg[i], 'q', sizeof msg[i]);
        iov[i].iov_base = msg[i];
        iov[i].iov_len = sizeof msg[i];
        mm[i].msg_hdr.msg_iov = &iov[i];
        mm[i].msg_hdr.msg_iovlen = 1;
    }
    printf("md-feed: publishing %d messages per second to msg-bridge\n", PER_TICK * 1000);
    fflush(stdout);
    struct timespec next;
    clock_gettime(CLOCK_MONOTONIC, &next);
    unsigned long sent = 0, dropped = 0, seq = 0;
    int ticks = 0;
    for (;;) {
        next.tv_nsec += 1000000;
        if (next.tv_nsec >= 1000000000) { next.tv_nsec -= 1000000000; next.tv_sec++; }
        clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &next, NULL);
        for (int i = 0; i < PER_TICK; i++) snprintf(msg[i], 24, "Q%020lu", seq++);
        int done = 0;
        while (done < PER_TICK) {
            int r = sendmmsg(s, mm + done, PER_TICK - done, MSG_DONTWAIT);
            if (r <= 0) break;
            done += r;
        }
        sent += done;
        dropped += PER_TICK - done;
        if (++ticks == 10000) {
            printf("md-feed: last 10 s: %lu messages delivered to msg-bridge, %lu dropped (msg-bridge's input queue full)\n",
                   sent, dropped);
            fflush(stdout);
            sent = dropped = 0;
            ticks = 0;
        }
    }
}
C
cat > /opt/pricer/pricer.c <<'C'
#define _GNU_SOURCE
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>
#define B 256
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
int main(void) {
    struct sockaddr_un a = { .sun_family = AF_UNIX };
    strcpy(a.sun_path, "/run/pricer/in.sock");
    unlink(a.sun_path);
    int s = socket(AF_UNIX, SOCK_DGRAM, 0);
    int sz = 4 << 20;
    setsockopt(s, SOL_SOCKET, SO_RCVBUF, &sz, sizeof sz);
    if (bind(s, (struct sockaddr *)&a, sizeof a)) { perror("bind"); return 1; }
    static char buf[B][2048];
    struct mmsghdr mm[B];
    struct iovec iov[B];
    memset(mm, 0, sizeof mm);
    for (int i = 0; i < B; i++) {
        iov[i].iov_base = buf[i];
        iov[i].iov_len = sizeof buf[i];
        mm[i].msg_hdr.msg_iov = &iov[i];
        mm[i].msg_hdr.msg_iovlen = 1;
    }
    printf("pricer: ready\n");
    fflush(stdout);
    unsigned long n = 0, h = 0;
    double t0 = now();
    for (;;) {
        int r = recvmmsg(s, mm, B, MSG_WAITFORONE, NULL);
        for (int i = 0; i < r; i++) h = h * 31 + buf[i][20];
        if (r > 0) n += r;
        if (now() - t0 >= 60) {
            printf("pricer: %lu quotes repriced in the last minute (%lx)\n", n, h & 0xff);
            fflush(stdout);
            n = 0;
            t0 = now();
        }
    }
}
C
gcc -O2 -g -o /opt/msg-bridge/bin/msg-bridge /opt/msg-bridge/bridge.c
gcc -O2 -g -o /opt/md-feed/bin/md-feed /opt/md-feed/feed.c
gcc -O2 -g -o /opt/pricer/bin/pricer /opt/pricer/pricer.c
rm -f /opt/msg-bridge/bridge.c /opt/md-feed/feed.c /opt/pricer/pricer.c
cat > /opt/risk-report/report.py <<'PY'
import random, time
rnd = random.Random(6)
while True:
    time.sleep(30)
    print(f"risk-report: exposure report refreshed ({rnd.randint(1100, 1300)} positions)", flush=True)
PY
ln -sf /usr/bin/python3 /usr/local/bin/risk-report
# SEC-2290: the contractor activity rules, generated from the HR contractor list
{
    echo "## SEC-2290: record all activity of contractor accounts (generated from the HR contractor list,"
    echo "## one rule per account; regenerate with contractor-audit-sync, do not edit)"
    i=41001
    while [ $i -le 41520 ]; do
        echo "-a always,exit -F arch=b64 -S all -F auid=$i -F key=contractor-$i"
        i=$((i + 1))
    done
} > /etc/audit/rules.d/60-contractor-activity.rules
rm -f /var/log/audit/audit.log*
systemctl start auditd
for i in 1 2 3 4 5 6 7 8 9 10; do
    [ "$(auditctl -l 2>/dev/null | grep -c contractor-)" -ge 520 ] && break
    sleep 1
done
systemd-run --quiet --unit=pricer /opt/pricer/bin/pricer
sleep 0.5
systemd-run --quiet --unit=msg-bridge /opt/msg-bridge/bin/msg-bridge
systemd-run --quiet --unit=risk-report /usr/local/bin/risk-report /opt/risk-report/report.py
sleep 0.5
systemd-run --quiet --unit=md-feed /opt/md-feed/bin/md-feed
echo "setup: $(auditctl -l | grep -c contractor-) contractor audit rules loaded"
