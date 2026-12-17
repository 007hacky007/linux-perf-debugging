#!/bin/sh
# triage-60s.sh - the first-minute checks of a slow Linux server, in one run.
# Safety group 1: read-only and low overhead. Takes about COUNT x 6 seconds (default 5: about 30 s).
# Usage: sh triage-60s.sh [count]
# Tools that are missing are reported and skipped. Some lines (dmesg) may need root; nothing is changed.
# Ends with a summary computed from two /proc snapshots (start and end of the run) and a list of flags.

# Output guard: names read from the system (cgroups, devices, files, processes) are data, and some users can choose
# them. Every byte outside printable ASCII (and tab) becomes "?", and a line that holds a verdict word (SUSPECT,
# CONFIRM, NEXT ...) anywhere is marked "[data]" unless this script printed it as a verdict line: those carry a
# per-run token at the start, removed here.
TOK=$(cat /proc/sys/kernel/random/uuid 2>/dev/null)
[ -n "$TOK" ] || TOK="t$$x$(date +%s 2>/dev/null)"
inert() {
    LC_ALL=C awk -v tok="$TOK" '
function forged(l) { return index(l, "SUSPECT") || index(l, "CONFIRM") || index(l, "EXCLUDED") || index(l, "NEXT") || index(l, "NOT CHECKED") || index(l, "No suspect") || index(l, "=== verdict") || index(l, "#V") || index(l, tok) }
{ l = $0; gsub(/[^\t -~]/, "?", l) }
index(l, tok " ") == 1 { l = substr(l, length(tok) + 2); if (l ~ /^EXIT [0-9]+$/) { code = substr(l, 6) + 0; next } print l; next }
{ if (forged(l)) l = "[data] " l; print l }
END { exit code }'
}
main() {
COUNT="${1:-5}"
case "$COUNT" in ''|*[!0-9]*) echo "count must be a number" >&2; exit 2 ;; esac
[ "$COUNT" -gt 60 ] && COUNT=60

P="${EVIDENCE_PROC:-/proc}"
SYS="${EVIDENCE_SYS:-/sys}"
have() { command -v "$1" >/dev/null 2>&1; }
CGR="${EVIDENCE_CGROUP:-/sys/fs/cgroup}"
# A value read from the system goes into a SUSPECT line only when it is plain (letters, digits and ._@:/+=-, no
# leading dash, no .. component); otherwise a placeholder word stands in for it. PIDs must be numbers.
okv() { case "$1" in ''|-*|*[!A-Za-z0-9._@:/+=-]*) return 1 ;; esac; case "/$1/" in */../*) return 1 ;; esac; return 0; }
sv() { if okv "$1"; then printf '%s' "$1"; else printf '%s' "$2"; fi; }
isnum() { case "$1" in ''|*[!0-9.]*) return 1 ;; esac; return 0; }
ispid() { case "$1" in ''|*[!0-9]*) return 1 ;; esac; return 0; }
HZ=$(getconf CLK_TCK 2>/dev/null); ispid "$HZ" || HZ=100
# Limits held inside one process or cgroup, which the host counters do not show: CPU ticks of every thread
# (PID TID ticks), the memory of every cgroup that has a memory.max, and the listen-queue overflow counter.
threads() {
    set -- "$P"/[0-9]*/task/[0-9]*/stat
    [ -e "$1" ] || return 0
    LC_ALL=C awk '{ n = split(FILENAME, a, "/"); i = length($0); while (0 < i && substr($0, i, 1) != ")") i--
        split(substr($0, i + 2), f, " "); print a[n - 3], a[n - 1], f[12] + f[13] }' "$@" 2>/dev/null
}
cgmem() {
    find "$CGR" -maxdepth 4 -name memory.max 2>/dev/null | while IFS= read -r f; do
        d=${f%/memory.max}; m=$(cat "$f" 2>/dev/null); ispid "$m" || continue
        c=$(cat "$d/memory.current" 2>/dev/null); ispid "$c" || c=0
        e=$(awk '$1 == "max" { print $2 + 0 }' "$d/memory.events" 2>/dev/null); ispid "$e" || e=0
        st=$(awk '$1 == "anon" { a = $2 } $1 == "file" { f = $2 } $1 == "shmem" { s = $2 } END { print a + 0, f + 0, s + 0 }' "$d/memory.stat" 2>/dev/null)
        pid=$(head -n 1 "$d/cgroup.procs" 2>/dev/null); ispid "$pid" || pid=-
        n=${d#"$CGR"}; printf '%s %s %s %s %s %s\n' "$m" "$c" "$e" "${st:-0 0 0}" "$pid" "$(sv "${n:-/}" CGROUP)"
    done
}
lov() { awk '$1 == "TcpExt:" { if (h) { for (i = 2; i <= NF; i++) if (k[i] == "ListenOverflows") print $i + 0; exit } for (i = 2; i <= NF; i++) k[i] = $i; h = 1 }' "$P/net/netstat" 2>/dev/null; }
snapshot() {
    for f in stat vmstat diskstats net/snmp loadavg meminfo pressure/cpu pressure/memory pressure/io; do
        [ -r "$P/$f" ] && awk -v t="s$1" -v f="$f" '{ print t, f, $0 }' "$P/$f"
    done
}
T0=$(date +%s)
S0=$(snapshot 0)
THR0=$(threads); CGM0=$(cgmem); LO0=$(lov)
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
KMSG=""
if dmesg >/dev/null 2>&1; then KMSG=$(dmesg | tail -n 25); printf '%s\n' "$KMSG"; else echo "(dmesg needs more privileges here; try journalctl -k -n 25)"; fi
run vmstat vmstat -w 1 "$COUNT"
run mpstat mpstat -P ALL 1 "$COUNT"
PIDSTAT=$(run pidstat pidstat 1 "$COUNT")
printf '%s\n' "$PIDSTAT"
# the busiest process and the one that waits longest for a CPU, from pidstat's averages
TOPP=$(printf '%s\n' "$PIDSTAT" | awk '
$1 == "Average:" && $0 ~ /%CPU/ { for (i = 2; i <= NF; i++) { if ($i == "%CPU") c = i; if ($i == "%wait") w = i; if ($i == "PID") p = i; if ($i == "Command") m = i }; next }
$1 == "Average:" && c && m && $p ~ /^[0-9]+$/ {
    cm = $m; for (i = m + 1; i <= NF; i++) cm = cm " " $i
    if (bc == "" || bc + 0 < $c + 0) { bc = $c; bp = $p; bm = cm }
    if (w && (bw == "" || bw + 0 < $w + 0)) { bw = $w; wp = $p; wm = cm }
}
END { if (bc != "") { print "C", bc + 0; print "P", bp; print "W", bw + 0; print "Q", (wp == "" ? "-" : wp); print "M", bm; print "N", wm } }')
run iostat iostat -sxz 1 "$COUNT"
run free free -m
run sar sar -n DEV 1 "$COUNT"
run sar sar -n TCP,ETCP 1 "$COUNT"
section "top (one batch)"
if have top; then top -b -n 1 2>&1 | head -n 25; else echo "(top not installed: skipped)"; fi
T1=$(date +%s)
S1=$(snapshot 1)
THR1=$(threads); CGM1=$(cgmem); LO1=$(lov)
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
    [ "$s" = 1 ] && SUSP="$SUSP dm-$(sv "$n" DEVICE)-suspended(I/O to it waits until it is resumed)"
done
[ -n "$n" ] || echo "(no device-mapper devices)"
[ -r "$P/mdstat" ] && grep -E '^md|blocks' "$P/mdstat"
[ -r "$P/mounts" ] && awk '$3 ~ /^nfs/ { n++; print "nfs mount:", $2, "from", $1 } END { if (!n) print "(no NFS mounts)" }' "$P/mounts"
# What D-state threads wait on: the first kernel stack frames name the layer (wchan reads "-" without root).
if [ "$DSTATE" -gt 0 ] && have ps; then
    section "threads in D state by command (count, one thread, top kernel frames)"
    dthreads() {
    ps -eLo state=,pid=,tid=,comm= 2>/dev/null \
        | awk '$1 == "D" && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ { c = $4; for (i = 5; i <= NF; i++) c = c " " $i; n[c]++; if (!(c in t)) t[c] = $2 "/task/" $3 } END { for (c in n) print n[c], t[c], c }' \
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
    }
    DOUT=$(dthreads)
    printf '%s\n' "$DOUT"
fi
section "limits inside one process or cgroup (threads, cgroup memory, accept queues, inotify)"
SECS=$((T1 - T0)); [ "$SECS" -ge 1 ] || SECS=1
# the busiest threads: PID TID %-of-one-CPU threads-of-the-process
TT=$({ printf '%s\n' "$THR0" | sed 's/^/0 /'; printf '%s\n' "$THR1" | sed 's/^/1 /'; } | awk -v secs="$SECS" -v hz="$HZ" '
$1 == 0 && NF == 4 { a[$2, $3] = $4; next }
$1 == 1 && NF == 4 { nt[$2]++; if (!(($2, $3) in a)) next; d = 100 * ($4 - a[$2, $3]) / hz / secs
    if (!($2 in best) || best[$2] + 0 < d) { best[$2] = d; bt[$2] = $3 } }
END { for (p in best) if (50 <= best[p]) printf "%s %s %.0f %d\n", p, bt[p], best[p], nt[p] }' | sort -k3 -rn | head -n 3)
if [ -n "$TT" ]; then
    printf '%s\n' "$TT" | while read -r p t c k; do printf 'thread %s of %s (PID %s, %s threads): %s%% of one CPU\n' "$t" "$(sv "$(cat "$P/$p/comm" 2>/dev/null)" COMM)" "$p" "$k" "$c"; done
else
    echo "no thread above 50% of one CPU"
fi
# cgroups at 90% or more of their memory.max: max current events-delta anon file shmem pid name
CGL=$({ printf '%s\n' "$CGM0" | sed 's/^/0 /'; printf '%s\n' "$CGM1" | sed 's/^/1 /'; } | awk '
$1 == 0 && NF == 9 { e0[$9] = $4; next }
$1 == 1 && NF == 9 && 0 < $2 && 90 * $2 <= 100 * $3 { print $2, $3, $4 - (($9 in e0) ? e0[$9] : $4), $5, $6, $7, $8, $9 }')
if [ -n "$CGL" ]; then
    printf '%s\n' "$CGL" | while read -r m c de an fi sh pid name; do
        printf 'cgroup %s: memory.current %d MB of memory.max %d MB (%d%%); anon %d MB, page cache %d MB, of which shmem/tmpfs %d MB; memory.events max +%s in %s s; a process in it: %s\n' "$name" $((c / 1048576)) $((m / 1048576)) $((100 * c / m)) $((an / 1048576)) $((fi / 1048576)) $((sh / 1048576)) "$de" "$SECS" "$pid"
    done
else
    echo "no cgroup at 90% or more of its memory.max"
fi
# listening sockets whose accept queue is full: PID queued backlog address
AQ=""
if have ss; then
    AQ=$(ss -Hltnp 2>/dev/null | awk '$2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ { n++; p[n] = "-"; if (match($0, /pid=[0-9]+/)) p[n] = substr($0, RSTART + 4, RLENGTH - 4); q[n] = $2 + 0; b[n] = $3 + 0; a[n] = $4; na[$4]++; if (q[n] == 0) ea[$4]++ }
        END { for (i = 1; i <= n; i++) if (0 < b[i] && b[i] <= q[i]) print p[i], q[i], b[i], a[i], na[a[i]] - 1, ea[a[i]] + 0 }' | head -n 5)
fi
ispid "$LO0" || LO0=0; ispid "$LO1" || LO1=0; LOVD=$((LO1 - LO0))
if [ -n "$AQ" ]; then
    printf '%s\n' "$AQ" | while read -r p q b addr no ne; do printf 'accept queue full: %s waits %s of backlog %s, owner PID %s, %s other sockets on the same address (%s of them empty); ListenOverflows +%s in %s s\n' "$(sv "$addr" ADDRESS)" "$q" "$b" "$p" "$no" "$ne" "$LOVD" "$SECS"; done
else
    echo "no listening socket with a full accept queue (ListenOverflows +$LOVD in $SECS s)"
fi
# inotify watches by user: uid watches instances top-pid its-watches
MW=$(cat "$P/sys/fs/inotify/max_user_watches" 2>/dev/null); MI=$(cat "$P/sys/fs/inotify/max_user_instances" 2>/dev/null)
inorows() {
    find "$P"/[0-9]*/fd -lname 'anon_inode:inotify' 2>/dev/null | while IFS= read -r f; do
        p=${f#"$P"/}; p=${p%%/*}; ispid "$p" || continue
        w=$(grep -c '^inotify' "$P/$p/fdinfo/${f##*/}" 2>/dev/null)
        u=$(awk '$1 == "Uid:" { print $2 }' "$P/$p/status" 2>/dev/null)
        ispid "$u" && printf '%s %s %s\n' "$u" "$p" "${w:-0}"
    done | awk '{ w[$1] += $3; n[$1]++; pw[$1, $2] += $3; if (tw[$1] + 0 < pw[$1, $2]) { tw[$1] = pw[$1, $2]; tp[$1] = $2 } }
        END { for (u in w) print u, w[u], n[u], tp[u], tw[u] }' | sort -k2 -rn | head -n 3
}
INO=$(inorows)
if [ -n "$INO" ]; then
    printf '%s\n' "$INO" | while read -r u w k p pw; do printf 'inotify: user %s holds %s watches of max_user_watches %s, %s instances of max_user_instances %s; most in %s (PID %s): %s\n' "$u" "$w" "${MW:-?}" "$k" "${MI:-?}" "$(sv "$(cat "$P/$p/comm" 2>/dev/null)" COMM)" "$p" "$pw"; done
else
    echo "no inotify instances seen (or not readable without root)"
fi
section "summary (from /proc, start to end of this run)"
SUM=$(printf '%s\n%s\n' "$S0" "$S1" | awk -v secs=$((T1 - T0)) -v dstate="$DSTATE" -v susp="$SUSP" '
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
    if (1 < rp && (10 <= re || 1000 <= out)) fl = fl " tcp-retransmits"
    if (10 < psi["pressure/cpu"] + 0) fl = fl " cpu-pressure"
    if (10 < psi["pressure/memory"] + 0) fl = fl " memory-pressure"
    if (10 < psi["pressure/io"] + 0) fl = fl " io-pressure"
    print "flags:" (fl == "" ? " none" : fl)
}')
printf '%s\n' "$SUM"
FLAGS=$(printf '%s\n' "$SUM" | grep '^flags:')
# What the numbers above point at, worked out here so that nothing depends on noticing one line in a long output.
# SUSPECT lines are leads to prove, not conclusions.
section "suspects and next step"
n=0
# A value read from the system goes into a SUSPECT line only when it is plain (letters, digits and ._@:/+=-, no
# leading dash, no .. component); otherwise a placeholder word stands in for it. PIDs must be numbers.
field() { printf '%s\n' "$TOPP" | awk -v k="$1" '$1 == k { print substr($0, length(k) + 2); exit }'; }
say() { n=$((n + 1)); printf '%s SUSPECT %d: %s\n' "$TOK" "$n" "$(printf '%s' "$1" | tr -d '\n')"; }
# Causes inside one process or cgroup come first: the host-wide signs below (D state, a busy disk, a full queue)
# are often their result. CPID is the process the NEXT line hands to proc-check.
CPID=""; CBOOK=""; SATP=" "
if [ -n "$CGL" ]; then
    IFS0=$IFS; IFS='
'
    for ln in $CGL; do
        IFS=$IFS0
        set -f; set -- $ln; set +f; m=${1:-}; c=${2:-}; de=${3:-}; an=${4:-}; fi=${5:-}; sh=${6:-}; pid=${7:-}; name=${8:-}
        pc=$((100 * c / m)); mb=$((m / 1048576)); cname=$(sv "$name" CGROUP)
        if [ $((c / 2)) -le "$sh" ]; then
            say "cgroup $cname is at its memory limit ($pc% of memory.max $mb MB) and most of it is shared memory, not process memory: shmem/tmpfs $((sh / 1048576)) MB, anon $((an / 1048576)) MB. Files in /dev/shm or another tmpfs inside it count against the limit and stay until someone deletes them; the kernel then evicts the page cache of its service, which re-reads from disk, so disk reads, I/O wait and D state there are the result. Look inside it (its own /dev/shm, not the host one): name the files and what left them."
        elif [ "$de" -gt 0 ]; then
            say "cgroup $cname is at its memory limit: $pc% of memory.max $mb MB, memory.events max +$de in $SECS s; it holds anon $((an / 1048576)) MB, page cache $((fi / 1048576)) MB, of which shmem/tmpfs $((sh / 1048576)) MB. The kernel reclaims inside it, so its processes stall and re-read evicted files: disk reads and D state there are the result. Name what fills it."
        else
            continue
        fi
        ispid "$pid" && [ -z "$CPID" ] && CPID=$pid && CBOOK="playbooks/cgroup-limits.md"
    done
    IFS=$IFS0
fi
if [ -n "$INO" ] && ispid "$MW"; then
    IFS0=$IFS; IFS='
'
    for ln in $INO; do
        IFS=$IFS0
        set -f; set -- $ln; set +f; u=${1:-}; w=${2:-}; k=${3:-}; p=${4:-}; pw=${5:-}
        ispid "$w" && [ $((10 * w)) -ge $((9 * MW)) ] || { ispid "$MI" && ispid "$k" && [ "$k" -ge "$MI" ]; } || continue
        say "user $u holds $w inotify watches of fs.inotify.max_user_watches $MW ($k instances of max_user_instances ${MI:-?}); $(sv "$(cat "$P/$p/comm" 2>/dev/null)" COMM) (PID $p) holds $pw of them. At the limit inotify_add_watch fails with ENOSPC (No space left on device) for every process of that user although the disk has room, and inotify_init fails at max_user_instances: a watcher misses events or falls back to polling. Name the holder and why it watches so much; fix it, or raise the limit."
        [ -z "$CPID" ] && INOP=$p
    done
    IFS=$IFS0
fi
if [ -n "$TT" ]; then
    IFS0=$IFS; IFS='
'
    for ln in $TT; do
        IFS=$IFS0
        set -f; set -- $ln; set +f; p=${1:-}; t=${2:-}; c=${3:-}; k=${4:-}
        [ "$c" -ge 90 ] || continue
        cm=$(sv "$(cat "$P/$p/comm" 2>/dev/null)" COMM)
        q=$(printf '%s\n' "$AQ" | awk -v p="$p" '$1 == p { print $2, $3, $4, $5, $6; exit }')
        if [ -n "$q" ]; then
            set -- $q
            rp=""; [ "${4:-0}" -gt 0 ] && rp=" $4 other sockets listen on the same address (SO_REUSEPORT), $5 of them with an empty queue: the kernel hashes a share of new connections to each socket whether or not its process accepts, so the share of this one waits here while the others are served."
            say "one thread of $cm (PID $p) is saturated: thread $t runs $c% of one CPU ($k threads in the process), and its accept queue on $(sv "$3" ADDRESS) is full ($1 of backlog $2, ListenOverflows +$LOVD in $SECS s).$rp A bigger backlog would only make the queue longer. Two causes fit: the thread is stuck on or slowed by its own work (profile it; strace -p on it for 5 s without accept() calls means it is stuck), or more connections arrive than its clients have requests because they time out and retry (compare new connections/s with their request rate, timeout and retry settings)."
        else
            say "one thread of $cm (PID $p) is saturated: thread $t runs $c% of one CPU ($k threads in the process). Work serialized on one thread caps the service at one CPU, and whatever waits for that thread (its clients, queues, locks) piles up as a result. Profile the thread to see what it spends the CPU on."
        fi
        SATP="$SATP$p "
        [ -z "$CPID" ] && CPID=$p && CBOOK="playbooks/threads-and-locks.md"
    done
    IFS=$IFS0
fi
if [ -n "$AQ" ]; then
    IFS0=$IFS; IFS='
'
    for ln in $AQ; do
        IFS=$IFS0
        set -f; set -- $ln; set +f; p=${1:-}; q=${2:-}; b=${3:-}; addr=${4:-}; no=${5:-}; ne=${6:-}
        case "$SATP" in *" $p "*) continue ;; esac
        rp=""; [ "${no:-0}" -gt 0 ] && rp=" $no other sockets listen on the same address (SO_REUSEPORT), $ne of them with an empty queue: a process that stops accepting strands its share of new connections here."
        say "the accept queue on $(sv "$addr" ADDRESS) is full: $q waiting of backlog $b, ListenOverflows +$LOVD in $SECS s; its owner (PID $p) accepts slower than connections arrive.$rp Find what slows its accept loop, or whether its clients time out and retry, before raising the backlog."
        ispid "$p" && [ -z "$CPID" ] && CPID=$p && CBOOK="playbooks/threads-and-locks.md"
    done
    IFS=$IFS0
fi
if [ "${DSTATE:-0}" -gt 0 ] && [ -n "${DOUT:-}" ]; then
    dcnt=$(printf '%s\n' "$DOUT" | awk 'NR == 1 { print $1 }')
    dcomm=$(printf '%s\n' "$DOUT" | awk -v mk=" (pid/task " 'NR == 1 { s = $0; sub(/^[^ ]* /, "", s); i = index(s, mk); if (i) s = substr(s, 1, i - 1); print s }')
    isnum "$dcnt" || dcnt="some"
    hint=$(printf '%s\n' "$DOUT" | sed -n '2s/^ *-> //p')
    case "$hint" in "kernel stack needs root"*) hint="a layer that needs root to read (kernel stack)" ;; esac
    say "$dcnt thread(s) of $(sv "$dcomm" COMM) wait in the kernel${hint:+ on $hint}. They are victims: name the process that froze, suspended, saturates or holds that layer."
fi
[ -n "$SUSP" ] && say "device-mapper:$SUSP. Find who suspended it (dmsetup, lvm, snapshot or backup jobs started near the onset)."
if [ -n "$TOPP" ]; then
    tc=$(field C); tp=$(field P); tw=$(field W); wp=$(field Q)
    tm=$(sv "$(field M)" COMM); wm=$(sv "$(field N)" COMM)
    case "$SATP" in *" $tp "*) ;; *) isnum "$tc" && ispid "$tp" && [ "${tc%.*}" -ge 50 ] && say "$tm (PID $tp) uses $tc% CPU (100% = one full CPU): profile it or count its threads." ;; esac
    if isnum "$tw" && ispid "$wp" && [ "${tw%.*}" -ge 10 ]; then
        cg=$(sed -n 's/^0:://p' "$P/$wp/cgroup" 2>/dev/null)
        cmax=$(cat "${EVIDENCE_CGROUP:-/sys/fs/cgroup}$cg/cpu.max" 2>/dev/null)
        thr=$(awk '$1 == "nr_throttled" { t = $2 } $1 == "nr_periods" { p = $2 } END { if (p) printf "%d of %d periods throttled", t, p }' "${EVIDENCE_CGROUP:-/sys/fs/cgroup}$cg/cpu.stat" 2>/dev/null)
        cgs=$(sv "$cg" CGROUP)
        case "$cmax" in
            ''|max|max\ *) say "$wm (PID $wp) waits $tw% of the time for a CPU: a long run queue (no CPU quota on its cgroup ${cg:+$cgs})." ;;
            *[!0-9\ ]*) say "$wm (PID $wp) waits $tw% of the time for a CPU, and its cgroup $cgs has a CPU quota (cpu.max unreadable here)${thr:+, $thr}."; QUOTA=1 ;;
            *) say "$wm (PID $wp) waits $tw% of the time for a CPU, and its cgroup $cgs has a CPU quota: cpu.max $cmax (quota and period in us)${thr:+, $thr}."; QUOTA=1 ;;
        esac
    fi
fi
case "$FLAGS" in *disk-*) say "a busy or slow disk: name the process or cgroup that issues the I/O (disk-check.sh) before blaming the disk." ;; esac
case "$FLAGS" in *swapping*|*memory-pressure*) say "memory pressure: find the process or cgroup that grows or hits its limit (mem-check.sh)." ;; esac
case "$FLAGS" in *tcp-retransmits*) say "TCP retransmits: find the interface or peer that drops (nstat, ip -s link, ss -ti retrans)." ;; esac
# a kernel message that names its cause: a full connection-tracking table drops the first packet of new connections
CT=""
# (only lines of the last 10 minutes count, when the log carries timestamps)
CTN=$(printf '%s\n' "$KMSG" | grep -F 'nf_conntrack: table full' | awk -v up="$(awk '{ print int($1) }' "$P/uptime" 2>/dev/null)" '{ t = ""; if (match($0, /^\[ *[0-9]+[.][0-9]+\]/)) { t = substr($0, RSTART, RLENGTH); gsub(/[^0-9.]/, "", t) } if (t == "" || up + 0 < 1 || up - t <= 600) n++ } END { print n + 0 }')
case "$CTN" in ''|0|*[!0-9]*) ;; *) CT=1; say "the kernel log says nf_conntrack: table full, dropping packet: no free connection-tracking entry, so the first packet of a new connection is dropped and connects stall for 1 s or 3 s. Compare nf_conntrack_count with nf_conntrack_max (tcp-latency-check.sh prints both) and find what opens that many connections." ;; esac
[ "$n" -eq 0 ] && say "none from the host counters: the limit is inside one process, socket or cgroup, or it comes and goes."
# NEXT names the one collector to run (it prints its own SUSPECT, CONFIRM and EXCLUDED lines) and its playbook.
case "$FLAGS" in
    *blocked-tasks*|*suspended*) next="scripts/blocked-check.sh"; book="playbooks/blocked-io.md" ;;
    *disk-*|*io-pressure*|*iowait*) next="scripts/disk-check.sh"; book="playbooks/disk.md" ;;
    *swapping*|*memory-pressure*) next="scripts/mem-check.sh"; book="playbooks/memory.md" ;;
    *cpu-busy*|*steal*) next="scripts/cpu-check.sh"; book="playbooks/cpu.md" ;;
    *cpu-pressure*) next="scripts/cpu-check.sh"; book="playbooks/run-queue.md" ;;
    *tcp-retransmits*) next="scripts/tcp-latency-check.sh"; book="playbooks/network.md" ;;
    *) next="" ;;
esac
case "$FLAGS" in *cpu-busy*) ;; *) [ -n "${QUOTA:-}" ] && next="scripts/cpu-check.sh" && book="playbooks/cgroup-limits.md" ;; esac
[ -z "$next" ] && [ -n "$CT" ] && next="scripts/tcp-latency-check.sh" && book="playbooks/network.md"
if [ -n "$CPID" ]; then
    echo "$TOK NEXT: the first SUSPECT that names a process points at PID $CPID: run scripts/proc-check.sh $CPID (run_skill_script, sudo: true), then its CONFIRM lines; playbook: $CBOOK. Check every other SUSPECT above too: prove or exclude each with a number."
elif [ -n "${INOP:-}" ]; then
    echo "$TOK NEXT: confirm the inotify holder: sudo grep -c ^inotify /proc/$INOP/fdinfo/* (the counts add up to its watches); cat /proc/sys/fs/inotify/max_user_watches; then search the slow service's log for ENOSPC or No space left on device. Check every other SUSPECT above too: prove or exclude each with a number."
elif [ -n "$next" ]; then
    echo "$TOK NEXT: run $next (run_skill_script), then its CONFIRM lines; playbook: $book"
else
    echo "$TOK NEXT: no host-wide flag. Match the task and run that one collector:"
    echo "      each request or call over TCP is slow (small messages) -> scripts/tcp-latency-check.sh [ss filter];"
    echo "      one bulk TCP transfer is slow -> scripts/tcp-check.sh [ss filter];"
    echo "      one process or service is slow (it may sit in a limited cgroup) -> scripts/proc-check.sh PID;"
    echo "      it comes and goes -> scripts/intermittent-check.sh 60"
fi
}
{ (main "$@"); echo "$TOK EXIT $?"; } | inert
