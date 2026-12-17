#!/bin/sh
# triage-60s.sh - the first-minute checks of a slow Linux server, in one run.
# Safety group 1: read-only and low overhead. Takes about COUNT x 6 seconds (default 5: about 30 s).
# Usage: sh triage-60s.sh [count]
# Tools that are missing are reported and skipped. Some lines (dmesg) may need root; nothing is changed.
# Ends with a summary computed from two /proc snapshots (start and end of the run) and a list of flags.

COUNT="${1:-5}"
case "$COUNT" in ''|*[!0-9]*) echo "count must be a number" >&2; exit 2 ;; esac
[ "$COUNT" -gt 60 ] && COUNT=60

P="${EVIDENCE_PROC:-/proc}"
SYS="${EVIDENCE_SYS:-/sys}"
have() { command -v "$1" >/dev/null 2>&1; }
snapshot() {
    for f in stat vmstat diskstats net/snmp loadavg meminfo pressure/cpu pressure/memory pressure/io; do
        [ -r "$P/$f" ] && awk -v t="s$1" -v f="$f" '{ print t, f, $0 }' "$P/$f"
    done
}
T0=$(date +%s)
S0=$(snapshot 0)
section() { printf '\n=== %s ===\n' "$1"; }
run() {
    name="$1"; shift
    section "$*"
    if have "$name"; then
        if have timeout; then timeout $((COUNT + 15)) "$@" 2>&1; else "$@" 2>&1; fi
    else
        echo "($name not installed: skipped)"
    fi
}

section "date and load"
date
uptime
section "pressure stall information (PSI)"
for r in cpu memory io; do
    if [ -r "/proc/pressure/$r" ]; then echo "$r:"; cat "/proc/pressure/$r"; fi
done
[ -r /proc/pressure/cpu ] || echo "(PSI not available on this kernel)"
section "kernel messages (last 25)"
if dmesg >/dev/null 2>&1; then dmesg | tail -n 25; else echo "(dmesg needs more privileges here; try journalctl -k -n 25)"; fi
run vmstat vmstat -w 1 "$COUNT"
run mpstat mpstat -P ALL 1 "$COUNT"
run pidstat pidstat 1 "$COUNT"
run iostat iostat -sxz 1 "$COUNT"
run free free -m
run sar sar -n DEV 1 "$COUNT"
run sar sar -n TCP,ETCP 1 "$COUNT"
section "top (one batch)"
if have top; then top -b -n 1 2>&1 | head -n 25; else echo "(top not installed: skipped)"; fi
T1=$(date +%s)
S1=$(snapshot 1)
# Threads in D state, counted on their own from the State: line of status (the kernel escapes newlines in the
# name there), so a process name can never add lines to the snapshot stream below.
set -- "$P"/[0-9]*/task/[0-9]*/status
[ -e "$1" ] || set -- "$P"/[0-9]*/status
DSTATE=0
[ -e "$1" ] && DSTATE=$(awk '$1 == "State:" && $2 == "D" { n++ } END { print n + 0 }' "$@" 2>/dev/null)
case "$DSTATE" in ''|*[!0-9]*) DSTATE=0 ;; esac
# Storage layers under the file systems: I/O held in a layer (a suspended device-mapper device, a hung NFS server,
# a degraded md array) leaves tasks in D state while the disks look idle.
section "storage layers (device-mapper, md, NFS)"
SUSP=""
for d in "$SYS"/block/dm-*; do
    [ -r "$d/dm/name" ] || continue
    n=$(cat "$d/dm/name" 2>/dev/null); s=$(cat "$d/dm/suspended" 2>/dev/null)
    printf '%s (%s): suspended %s, in flight (reads writes) %s\n' "${d##*/}" "$n" "${s:-?}" "$(cat "$d/inflight" 2>/dev/null)"
    [ "$s" = 1 ] && SUSP="$SUSP dm-$n-suspended(I/O to it waits until it is resumed)"
done
[ -n "$n" ] || echo "(no device-mapper devices)"
[ -r "$P/mdstat" ] && grep -E '^md|blocks' "$P/mdstat"
[ -r "$P/mounts" ] && awk '$3 ~ /^nfs/ { n++; print "nfs mount:", $2, "from", $1 } END { if (!n) print "(no NFS mounts)" }' "$P/mounts"
# What D-state threads wait on: the first kernel stack frames name the layer (wchan reads "-" without root).
if [ "$DSTATE" -gt 0 ] && have ps; then
    section "threads in D state by command (count, one thread, top kernel frames)"
    ps -eLo state=,pid=,tid=,comm= 2>/dev/null \
        | awk '$1 == "D" { n[$4]++; if (!($4 in t)) t[$4] = $2 "/task/" $3 } END { for (c in n) print n[c], t[c], c }' \
        | sort -rn | head -n 5 | while read -r cnt path comm; do
        fr=$(head -n 4 "$P/$path/stack" 2>/dev/null | awk '{ sub(/^[^ ]* /, ""); sub(/[+].*/, ""); printf "%s%s", s, $0; s = " < " }')
        case "$fr" in
            *percpu_rwsem*) h="a frozen file system (fsfreeze, a snapshot or backup tool): find who froze it" ;;
            *rpc_*|*nfs*) h="an NFS server that does not answer" ;;
            *jbd2*) h="the ext4 journal: its commit waits on the device, a frozen or held layer" ;;
            *io_schedule*|*blk_mq*|*rq_qos*) h="the block device: slow, saturated, throttled (io.max) or held by a layer" ;;
            *folio*|*page*|*writeback*) h="page I/O: reads or writeback to the device" ;;
            *mutex*|*rwsem*) h="a kernel lock: the holder is in another task stack" ;;
            '') h="kernel stack needs root: sudo cat $P/$path/stack" ;;
            *) h="" ;;
        esac
        printf '%s %s (pid/task %s): %s\n' "$cnt" "$comm" "$path" "${fr:--}"
        [ -n "$h" ] && printf '    -> %s\n' "$h"
    done
fi
section "summary (from /proc, start to end of this run)"
printf '%s\n%s\n' "$S0" "$S1" | awk -v secs=$((T1 - T0)) -v dstate="$DSTATE" -v susp="$SUSP" '
{
    t = ($1 == "s1") ? 1 : 0; f = $2
    if (f == "stat" && $3 == "cpu") { for (i = 4; i <= 11; i++) c[t, i] = $i }
    if (f == "stat" && $3 ~ /^cpu[0-9]/ && t == 1) n++
    if (f == "stat" && $3 == "procs_running" && t == 1) running = $4
    if (f == "stat" && $3 == "procs_blocked" && t == 1) blocked = $4
    if (f == "vmstat") v[t, $3] = $4
    if (f == "loadavg" && t == 1) load = $3 " " $4 " " $5
    if (f == "meminfo" && t == 1) m[$3] = $4
    if (f ~ /^pressure/ && t == 1 && $3 == "some") { split($4, a, "="); psi[f] = a[2] }
    if (f == "diskstats") {
        dev = $5
        whole = dev !~ /[0-9]$/ || dev ~ /^nvme[0-9]+n[0-9]+$/ || dev ~ /^dm-[0-9]+$/ || dev ~ /^md[0-9]+$/ || dev ~ /^mmcblk[0-9]+$/
        if (dev !~ /^loop/ && dev !~ /^z?ram/ && whole) {
            devs[dev] = 1; for (i = 6; i <= 16; i++) d[t, dev, i] = $i
        }
    }
    if (f == "net/snmp" && $3 == "Tcp:") {
        if ($4 ~ /^[0-9-]+$/) { for (i = 4; i <= NF; i++) tcp[t, h[i]] = $i } else { for (i = 4; i <= NF; i++) h[i] = $i }
    }
}
END {
    s = secs; if (s < 1) s = 1
    tot = 0; for (i = 4; i <= 11; i++) tot += c[1, i] - c[0, i]
    if (tot < 1) tot = 1
    idle = c[1, 7] - c[0, 7]; iow = 100 * (c[1, 8] - c[0, 8]) / tot; st = 100 * (c[1, 11] - c[0, 11]) / tot
    busy = 100 * (tot - idle - (c[1, 8] - c[0, 8])) / tot
    usr = 100 * (c[1, 4] - c[0, 4] + c[1, 5] - c[0, 5]) / tot
    sys = 100 * (c[1, 6] - c[0, 6] + c[1, 9] - c[0, 9] + c[1, 10] - c[0, 10]) / tot
    printf "cpu: %d CPUs, busy %.1f%% (user %.1f, sys %.1f), iowait %.1f%%, steal %.1f%%\n", n, busy, usr, sys, iow, st
    split(load, l, " "); per = n ? l[1] / n : 0
    printf "load %s (%.2f per CPU); running %d, blocked %d; threads in D state now: %d\n", load, per, running, blocked, dstate + 0
    swin = (v[1, "pswpin"] - v[0, "pswpin"]) / s; swout = (v[1, "pswpout"] - v[0, "pswpout"]) / s
    printf "memory: available %d MB of %d MB; swap in %.1f/s, out %.1f/s; major faults %.1f/s\n", m["MemAvailable:"] / 1024, m["MemTotal:"] / 1024, swin, swout, (v[1, "pgmajfault"] - v[0, "pgmajfault"]) / s
    printf "pressure (some, avg10): cpu %s, memory %s, io %s\n", psi["pressure/cpu"], psi["pressure/memory"], psi["pressure/io"]
    fl = ""
    for (dev in devs) {
        r = d[1, dev, 6] - d[0, dev, 6]; w = d[1, dev, 10] - d[0, dev, 10]
        tm = d[1, dev, 9] - d[0, dev, 9] + d[1, dev, 13] - d[0, dev, 13]
        util = 100 * (d[1, dev, 15] - d[0, dev, 15]) / (s * 1000); aw = (r + w) ? tm / (r + w) : 0
        if (0 < r + w || 0 < util) printf "disk %s: util %.1f%%, await %.1f ms, r/s %.1f, w/s %.1f\n", dev, util, aw, r / s, w / s
        if (80 < util) fl = fl " disk-" dev "-busy(" int(util) "%)"
        if (20 < aw) fl = fl " disk-" dev "-slow(await " int(aw) " ms)"
    }
    out = tcp[1, "OutSegs"] - tcp[0, "OutSegs"]; re = tcp[1, "RetransSegs"] - tcp[0, "RetransSegs"]
    rp = out ? 100 * re / out : 0
    printf "tcp: retransmits %.2f%% of segments (%d of %d)\n", rp, re, out
    if (90 < busy) fl = fl " cpu-busy"
    if (10 < iow) fl = fl " iowait"
    if (5 < st) fl = fl " steal"
    if (0 < blocked || 0 < dstate) fl = fl " blocked-tasks(D state: a symptom; find what holds their I/O or lock)"
    if (susp != "") fl = fl susp
    if (0 < swin + swout) fl = fl " swapping"
    if (1 < rp) fl = fl " tcp-retransmits"
    if (10 < psi["pressure/cpu"] + 0) fl = fl " cpu-pressure"
    if (10 < psi["pressure/memory"] + 0) fl = fl " memory-pressure"
    if (10 < psi["pressure/io"] + 0) fl = fl " io-pressure"
    print "flags:" (fl == "" ? " none" : fl)
}'
section "done"
echo "Next: read the output with references/methods/60s-triage.md, then apply the USE method per resource."
