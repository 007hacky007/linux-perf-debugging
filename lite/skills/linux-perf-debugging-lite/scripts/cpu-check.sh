#!/bin/sh
# cpu-check.sh - who uses the CPUs, who waits for one, and whether a quota, pinning, interrupts or steal is behind it.
# Safety group 1: read-only (/proc, cgroup files), about SECONDS + 1 s (default 5 s).
# Usage: sh cpu-check.sh [seconds]      (2 to 30)
# Two readings SECONDS apart of /proc/stat (per CPU), every thread's stat and schedstat (CPU time and time spent
# waiting for a CPU), cgroup cpu.max and cpu.stat (throttling), CPU affinity, PSI; the run queue once a second;
# scheduler tunables (debugfs /sys/kernel/debug/sched as root, kernel.sched_*) against their defaults.
# 100% CPU = one full CPU. Ends with === verdict ===: SUSPECT, CONFIRM, EXCLUDED, NEXT.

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
SECS="${1:-5}"
case "$SECS" in ''|*[!0-9]*) echo "seconds must be a number" >&2; exit 2 ;; esac
[ "$SECS" -lt 2 ] && SECS=2
[ "$SECS" -gt 30 ] && SECS=30
P="${EVIDENCE_PROC:-/proc}"
CGR="${EVIDENCE_CGROUP:-/sys/fs/cgroup}"
SYS="${EVIDENCE_SYS:-/sys}"
HZ=$(getconf CLK_TCK 2>/dev/null)
case "$HZ" in ''|*[!0-9]*) HZ=100 ;; esac
section() { printf '\n=== %s ===\n' "$1"; }
verdict() {
    printf '\n%s === verdict ===\n' "$TOK"
    printf '%s\n' "$1" | awk -F '\t' -v none="$2" -v tok="$TOK" '
function phn(c,   w, n, i, r) { n = split("CGROUP DEVICE MOUNTPOINT ADDRESS COMM UNIT VALUE FILEPATH", w, " "); r = ""
    for (i = 1; i <= n; i++) if (("." c ".") ~ ("[^A-Za-z_]" w[i] "[^A-Za-z_]")) r = r (r == "" ? "" : ", ") w[i]
    return (r == "" ? c : c " (" r ": its name has unusual characters: read it yourself before using it)") }
function txt(a, b,   i, s) { s = $a; for (i = a + 1; i <= b; i++) s = s " " $i; return s }
$1 == "S" { n++; printf "%s SUSPECT %d: %s\n%s CONFIRM %d: %s\n", tok, n, phn(NF  < 3 ? $2 : txt(2, NF - 1)), tok, n, (NF  < 3 ? "-" : phn($NF)) }
$1 == "X" { x = x tok " EXCLUDED: " phn(txt(2, NF)) "\n" }
$1 == "N" { nx = nx tok " NEXT: " phn(txt(2, NF)) "\n" }
$1 == "U" { x = x tok " NOT CHECKED: " phn(txt(2, NF)) "\n" }
$1 == "Z" { none = txt(2, NF) }
END { if (!n) print tok " No suspect: " none; printf "%s%s", x, nx }'
}
cgcat() {
    f="$1"; set --
    for d in "$CGR"/*/ "$CGR"/*/*/ "$CGR"/*/*/*/ "$CGR"/*/*/*/*/; do [ -r "$d$f" ] && set -- "$@" "$d$f"; done
    [ $# -gt 0 ] && grep -H '' "$@" 2>/dev/null
}
# Every thread: "T pid tid utime stime comm" and "W pid tid run_ns wait_ns switches" (times it was put on a CPU).
tasks() {
    grep -H '' "$P"/[0-9]*/task/[0-9]*/stat 2>/dev/null | awk -v p="$P/" '
index($0, p) == 1 {
    s = substr($0, length(p) + 1)
    if (!match(s, /^[0-9]+\/task\/[0-9]+\/stat:/)) next
    split(substr(s, 1, RLENGTH), id, "/"); line = substr(s, RLENGTH + 1)
    i = length(line); while (0 < i && substr(line, i, 1) != ")") i--
    if (i == 0 || split(substr(line, i + 2), f, " ") < 20) next
    c = substr(line, index(line, "(") + 1, i - index(line, "(") - 1); gsub(/ /, "_", c)
    print "T", id[1], id[3], f[12], f[13], f[38] + 0, f[39] + 0, c
}'
    grep -H '' "$P"/[0-9]*/task/[0-9]*/schedstat 2>/dev/null | awk -v p="$P/" '
index($0, p) == 1 { s = substr($0, length(p) + 1); if (!match(s, /^[0-9]+\/task\/[0-9]+\/schedstat:/)) next
    split(substr(s, 1, RLENGTH), id, "/"); split(substr(s, RLENGTH + 1), f, " "); print "W", id[1], id[3], f[1], f[2], f[3] + 0 }'
}
snap() {
    [ -r "$P/stat" ] && awk '$1 ~ /^cpu/ { print "C", $0 } $1 == "ctxt" { print "X", $2 } $1 == "processes" { print "F", $2 }' "$P/stat"
    tasks
    cgcat cpu.stat | awk '{ print "G", $0 }'
}
# The run queue once a second while the interval passes (procs_running counts this reader too).
RQ=""
S0=$(snap)
i=0
while [ "$i" -lt "$SECS" ]; do
    sleep 1
    RQ="$RQ $(awk '$1 == "procs_running" { print $2 }' "$P/stat" 2>/dev/null)"
    i=$((i + 1))
done
S1=$(snap)
extra() {
    printf 'RQ%s\n' "$RQ"
    [ -r "$P/loadavg" ] && awk '{ print "L", $1, $2, $3 }' "$P/loadavg"
    [ -r "$P/pressure/cpu" ] && awk '$1 == "some" { split($2, a, "="); print "Q", a[2] }' "$P/pressure/cpu"
    cgcat cpu.max | awk '{ print "M", $0 }'
    [ -r "$P/sys/kernel/sched_rt_runtime_us" ] && [ -r "$P/sys/kernel/sched_rt_period_us" ] && echo "R $(cat "$P/sys/kernel/sched_rt_runtime_us") $(cat "$P/sys/kernel/sched_rt_period_us")"
    # scheduler tunables: debugfs (5.13+, root only), else the older kernel.sched_* files; "K -" = debugfs unreadable
    SD="$SYS/kernel/debug/sched"
    if [ -r "$SD/base_slice_ns" ] || [ -r "$SD/latency_ns" ] || [ -r "$SD/min_granularity_ns" ]; then
        for f in base_slice_ns min_granularity_ns latency_ns wakeup_granularity_ns migration_cost_ns nr_migrate tunable_scaling; do
            [ -r "$SD/$f" ] && echo "K $f $(cat "$SD/$f" 2>/dev/null) d"
        done
    elif [ -r "$P/sys/kernel/sched_latency_ns" ] || [ -r "$P/sys/kernel/sched_min_granularity_ns" ]; then
        for f in min_granularity_ns latency_ns wakeup_granularity_ns migration_cost_ns nr_migrate tunable_scaling; do
            [ -r "$P/sys/kernel/sched_$f" ] && echo "K $f $(cat "$P/sys/kernel/sched_$f" 2>/dev/null) p"
        done
    elif [ -e "$SYS/kernel/debug" ] && ! [ -r "$SYS/kernel/debug" ]; then echo "K -"
    fi
    for f in sched_cfs_bandwidth_slice_us sched_child_runs_first sched_rr_timeslice_ms sched_util_clamp_min sched_util_clamp_max; do
        [ -r "$P/sys/kernel/$f" ] && echo "J $f $(cat "$P/sys/kernel/$f" 2>/dev/null)"
    done
    grep -H '^Cpus_allowed_list:' "$P"/[0-9]*/status 2>/dev/null | awk -v p="$P/" 'index($0, p) == 1 { s = substr($0, length(p) + 1); split(s, a, "/"); print "A", a[1], $2 }'
    grep -H '^0::' "$P"/[0-9]*/cgroup 2>/dev/null | awk -v p="$P/" 'index($0, p) == 1 { s = substr($0, length(p) + 1); split(s, a, "/"); i = index(s, ":0::"); print "U", a[1], substr(s, i + 4) }'
}
report() {
    { printf '%s\n' "$S0" | sed 's/^/0 /'; printf '%s\n' "$S1" | sed 's/^/1 /'; extra; } | awk -v secs="$SECS" -v hz="$HZ" -v cgr="$CGR/" \
        -v c_prof="sudo perf record -F 99 -a -g -o - -- sleep 8 | sudo perf report -i - -n --stdio --sort comm,symbol | head -n 50" \
        -v c_irq="cat /proc/softirqs; head -n 1 /proc/interrupts; sort -k 2 -n -r /proc/interrupts | head -n 15" \
        -v c_cs="sudo timeout 5 strace -c -f -p PID 2>&1 | tail -n 25" -v c_rq="sudo runqlat-bpfcc -m 8 1" -v c_sys="sudo syscount-bpfcc -P -d 8" -v c_exec="sudo timeout 8 execsnoop-bpfcc" \
        -v c_steal="mpstat -P ALL 1 5 | grep Average" \
        -v c_tun="sudo grep -rIl -e sched_ -e base_slice -e debug/sched /etc/sysctl.conf /etc/sysctl.d /usr/lib/sysctl.d /run/sysctl.d /etc/systemd/system /usr/lib/systemd/system /etc/tmpfiles.d /etc/rc.local /usr/local/bin /usr/local/sbin 2>/dev/null | head -n 20; journalctl -b --no-pager | grep -i -e base_slice -e granularity -e sched_ | tail -n 10" \
        -v c_thread="sudo perf record -F 99 -g -t TID -o - -- sleep 8 2>/dev/null | sudo perf report -i - -n --stdio | head -n 40" \
        -v c_rt="chrt -p TID; ps -L -o tid,cls,rtprio,psr,pcpu,comm -p PID; cat /proc/sys/kernel/sched_rt_runtime_us /proc/sys/kernel/sched_rt_period_us" -v c_pin="taskset -cp PID; grep Cpus_allowed_list /proc/PID/task/*/status | sort | uniq -c" -v qt="'" -v okre='^[A-Za-z0-9._@:/+=-]+$' '
function okv(v) { return v != "" && v ~ okre && v !~ /^-/ && !index("/" v "/", "/../") }
function qv(v, ph) { return okv(v) ? qt v qt : ph }
function pnum(v) { return (v ~ /^[0-9]+$/) ? v : "PID" }
function sname(v, ph) { return okv(v) ? v : ph }
function rel(path,   r) { r = path; if (index(r, cgr) == 1) r = substr(r, length(cgr)); return r }
function pidname(p,   u) { u = ucg[p]; sub(/.*[\/]/, "", u); return sname(pn[p], "COMM") " (PID " pnum(p) (u == "" ? "" : ", " sname(u, "UNIT")) ")" }
function sub_all(text, word, val,   t) { t = text; gsub(word, val, t); return t }
function f0(x) { return sprintf("%.0f", x) }
function gname(g) { return (gn[g] == 1) ? pidname(gp[g]) : "cgroup " sname(g, "CGROUP") " (" gn[g] " processes)" }
function cls(po, pr) { return po == 1 ? "SCHED_FIFO " pr : po == 2 ? "SCHED_RR " pr : po == 3 ? "SCHED_BATCH" : po == 5 ? "SCHED_IDLE" : po == 6 ? "SCHED_DEADLINE" : "SCHED_OTHER" }
($1 == "0" || $1 == "1") && $2 == "C" { t = $1; c = $3; if (c != "cpu" && t == "1") { ncpu++; cl[ncpu] = c }
    for (i = 4; i <= 11; i++) cs[t, c, i] = $i; next }
($1 == "0" || $1 == "1") && $2 == "X" { ctx[$1] = $3; next }
($1 == "0" || $1 == "1") && $2 == "F" { fk[$1] = $3; next }
($1 == "0" || $1 == "1") && $2 == "T" { t = $1; k = $3 " " $4; ut[t, k] = $5 + $6; sy[t, k] = $6; if (t == "1") { tp[k] = $3; tn[k] = $9; rtp[k] = $7; pol[k] = $8; if ($3 == $4) pn[$3] = $9 } next }
($1 == "0" || $1 == "1") && $2 == "W" { k = $3 " " $4; run[$1, k] = $5; wt[$1, k] = $6; swc[$1, k] = $7; next }
($1 == "0" || $1 == "1") && $2 == "G" { line = substr($0, 5); i = index(line, "/cpu.stat:"); if (!i) next
    g = rel(substr(line, 1, i - 1)); split(substr(line, i + 10), a, " "); gs[$1, g, a[1]] = a[2]; next }
$1 == "RQ" { for (i = 2; i <= NF; i++) { rqs += $i; nrq++ }; next }
$1 == "L" { load = $2 " " $3 " " $4; next }
$1 == "Q" { psi = $2; next }
$1 == "M" { line = substr($0, 3); i = index(line, "/cpu.max:"); if (!i) next; g = rel(substr(line, 1, i - 1)); split(substr(line, i + 9), a, " ")
    if (a[1] != "max") { quota[g] = a[1]; period[g] = a[2] } next }
$1 == "A" { allowed[$2] = $3; next }
$1 == "R" { rtrun = $2; rtper = $3; next }
$1 == "U" { ucg[$2] = $3; next }
$1 == "K" { if ($2 == "-") kun = 1; else if ($3 ~ /^[0-9]+$/) { kv[$2] = $3; kw[$2] = $4 } next }
$1 == "J" { if ($3 ~ /^-?[0-9]+$/) jv[$2] = $3; next }
function ncpus(list,   n, parts, i, r) { n = 0; split(list, parts, ","); for (i = 1; i in parts; i++) { if (split(parts[i], r, "-") == 2) n += r[2] - r[1] + 1; else n++ } return n }
function oncpu(list, c,   parts, i, r) { split(list, parts, ","); for (i = 1; i in parts; i++) { if (split(parts[i], r, "-") == 2) { if (r[1] + 0 <= c + 0 && c + 0 <= r[2] + 0) return 1 } else if (parts[i] + 0 == c + 0) return 1 } return 0 }
END {
    # whole host from the cpu line: user nice sys idle iowait irq softirq steal
    tot = 0; for (i = 4; i <= 11; i++) tot += cs[1, "cpu", i] - cs[0, "cpu", i]; if (tot  < 1) tot = 1
    usr = 100 * (cs[1, "cpu", 4] - cs[0, "cpu", 4] + cs[1, "cpu", 5] - cs[0, "cpu", 5]) / tot
    sys = 100 * (cs[1, "cpu", 6] - cs[0, "cpu", 6]) / tot; irq = 100 * (cs[1, "cpu", 9] - cs[0, "cpu", 9]) / tot
    sirq = 100 * (cs[1, "cpu", 10] - cs[0, "cpu", 10]) / tot; st = 100 * (cs[1, "cpu", 11] - cs[0, "cpu", 11]) / tot
    iow = 100 * (cs[1, "cpu", 8] - cs[0, "cpu", 8]) / tot; idle = 100 * (cs[1, "cpu", 7] - cs[0, "cpu", 7]) / tot
    busy = 100 - idle - iow; if (busy < 0) busy = 0
    rq = nrq ? rqs / nrq - 1 : 0; if (rq < 0) rq = 0
    fps = (fk[1] - fk[0]) / secs
    print "=== CPUs over " secs " s (100% = all CPUs) ==="
    printf "%d CPUs: busy %.1f%% (user %.1f, sys %.1f, irq %.1f, softirq %.1f), iowait %.1f%%, steal %.1f%%\n", ncpu, busy, usr, sys, irq, sirq, iow, st
    printf "runnable threads (procs_running, average of %d readings, this reader left out) %.1f on %d CPUs; load %s; PSI cpu some avg10 %s\n", nrq, rq, ncpu, (load == "" ? "-" : load), (psi == "" ? "-" : psi)
    printf "context switches %.0f/s; new processes %.1f/s\n", (ctx[1] - ctx[0]) / secs, fps
    hot = ""; hb = 0; printf "busiest CPUs:"
    for (j = 1; j <= ncpu; j++) { c = cl[j]; tt = 0; for (i = 4; i <= 11; i++) tt += cs[1, c, i] - cs[0, c, i]; if (tt  < 1) tt = 1
        cb[c] = 100 * (tt - (cs[1, c, 7] - cs[0, c, 7]) - (cs[1, c, 8] - cs[0, c, 8])) / tt; ci[c] = 100 * (cs[1, c, 9] - cs[0, c, 9] + cs[1, c, 10] - cs[0, c, 10]) / tt
        if (mi + 0 < ci[c]) mi = ci[c] }
    for (n = 0; n < 4; n++) { b = ""; for (j = 1; j <= ncpu; j++) { c = cl[j]; if (!(c in done) && (b == "" || cb[b] + 0 < cb[c] + 0)) b = c }
        if (b == "") break; done[b] = 1; printf "%s %s %.0f%% (irq+softirq %.0f%%)", (n ? "," : ""), b, cb[b], ci[b]; if (!n) { hot = b; hb = cb[b] } }
    print ""
    # per process (sum of its threads) and per thread
    for (k in tp) { d = (ut[1, k] - ut[0, k]) / hz / secs * 100; if (!((0, k) in ut)) d = 0
        w = ((0, k) in wt) ? (wt[1, k] - wt[0, k]) / 1000000 / secs : 0; r = ((0, k) in run) ? (run[1, k] - run[0, k]) / 1000000 / secs : 0
        s = ((0, k) in swc) ? (swc[1, k] - swc[0, k]) / secs : 0; if (s < 0) s = 0
        p = tp[k]; pc[p] += d; pw[p] += w; pr[p] += r; psw[p] += s; psy[p] += (sy[1, k] - sy[0, k]) / hz / secs * 100; nth[p]++; tc[k] = d; tw[k] = w }
    for (p in pc) sumc += pc[p]
    # services: every process of one cgroup added up (a worker pool or prefork server shows as many small processes)
    for (p in pc) { g = (p in ucg && ucg[p] != "") ? ucg[p] : "pid:" p; gn[g]++; gp[g] = p; gc[g] += pc[p]; gsy[g] += psy[p]; gsw[g] += psw[p]; gw[g] += pw[p]
        if (!(g in gm) || psw[gm[g]] + 0 < psw[p] + 0) gm[g] = p }
    print "\n=== processes by CPU (100% = one CPU; wait = time runnable but not running) ==="
    for (n = 0; n < 6; n++) { b = ""; for (p in pc) if (!(p in shown) && (b == "" || pc[b] + 0 < pc[p] + 0)) b = p
        if (b == "" || pc[b] + 0 < 0.5) break; shown[b] = 1; if (!n) top = b
        printf "%s %s %.0f%% (sys %.0f%%), threads %d, waits %.0f ms/s for a CPU, switches %.0f/s, cpus %s, cgroup %s\n", b, pn[b], pc[b], psy[b], nth[b], pw[b], psw[b], (b in allowed ? allowed[b] : "?"), (b in ucg ? ucg[b] : "?") }
    if (top == "") print "no process used measurable CPU"
    ns = 0; for (g in gn) if (2 <= gn[g] && 1 <= gc[g]) ns++
    if (ns) { print "\n=== services by CPU (all processes of one cgroup added up; compare with the single processes above) ==="
        for (n = 0; n < 4; n++) { b = ""; for (g in gn) if (2 <= gn[g] && !(g in gshown) && (b == "" || gc[b] + 0 < gc[g] + 0)) b = g
            if (b == "" || gc[b] + 0 < 1) break; gshown[b] = 1
            printf "%s: %d processes, %.0f%% (sys %.0f%%), switches %.0f/s, waits %.0f ms/s for a CPU in all\n", b, gn[b], gc[b], gsy[b], gsw[b], gw[b] } }
    bw = ""; for (p in pw) if (bw == "" || pw[bw] + 0 < pw[p] + 0) bw = p
    if (bw != "" && !(bw in shown) && 50 <= pw[bw]) printf "longest CPU wait: %s %s waits %.0f ms/s, runs %.0f ms/s\n", bw, pn[bw], pw[bw], pr[bw]
    if (top != "") {
        print "\n=== threads of the busiest process, " pn[top] " (" top ") ==="
        for (n = 0; n < 6; n++) { b = ""; for (k in tc) if (tp[k] == top && !(k in tshown) && (b == "" || tc[b] + 0 < tc[k] + 0)) b = k
            if (b == "") break; tshown[b] = 1; split(b, id, " "); if (!n) { ht = id[2]; htc = tc[b]; htn = tn[b] }
            printf "%s %s %.0f%%, waits %.0f ms/s, class %s\n", id[2], tn[b], tc[b], tw[b], cls(pol[b], rtp[b]) }
    }
    print "\n=== CPU quotas (cgroups with cpu.max) ==="
    nq = 0
    for (g in quota) { nq++; dp = gs[1, g, "nr_periods"] - gs[0, g, "nr_periods"]; dt = gs[1, g, "nr_throttled"] - gs[0, g, "nr_throttled"]
        du = (gs[1, g, "throttled_usec"] - gs[0, g, "throttled_usec"]) / 1000 / secs; used = (gs[1, g, "usage_usec"] - gs[0, g, "usage_usec"]) / 1000000 / secs
        lim = quota[g] / period[g]
        if ((0 < dt || lim * 0.5 <= used) && shq  < 8 || nq  <= 3) { shq++; printf "%s: cpu.max %s %s = %.2f CPUs; used %.2f CPUs; throttled in %d of %d periods, %.0f ms/s\n", g, quota[g], period[g], lim, used, dt, dp, du }
        if (5 <= dp && 0.1 <= dt / dp) { nthr++; thrg[g] = 1; TQ[g] = dt / dp; TU[g] = du; TL[g] = lim; TUS[g] = used; TT[g] = dt; TP[g] = dp
            if (worst == "" || TU[worst] + 0 < du) worst = g } }
    if (worst != "") { g = worst; lim = TL[g]; used = TUS[g]; dt = TT[g]; dp = TP[g]; du = TU[g]
        who = ""; for (p in ucg) if ((ucg[p] == g || index(ucg[p], g "/") == 1) && (p in pc) && 1 <= pc[p] && length(who)  < 120) who = who " " sname(pn[p], "COMM") " (" pnum(p) ", " f0(pc[p]) "%)"
        more = ""; k = 0; for (h in thrg) if (h != g) { k++; if (k  <= 3) more = more (k == 1 ? "" : ", ") sname(h, "CGROUP") }
        mo = k ? " " k " more cgroups are throttled too (" more (3 < k ? ", ..." : "") ")." : ""
    printf "#V S\tcgroup %s is CPU-throttled: cpu.max %s %s allows %.2f CPUs, it used %.2f, and was throttled in %d of %d periods (%.0f%%), %.0f ms of stall per second.%s Wrong if the slow process is not in this cgroup or nr_throttled stops rising while it is slow.\tcat %s/cpu.max %s/cpu.stat; sleep 5; cat %s/cpu.stat\n", sname(g, "CGROUP"), sname(quota[g], "VALUE"), sname(period[g], "VALUE"), lim, used, dt, dp, 100 * dt / dp, du, (who == "" ? "" : " Its processes:" who ".") mo, qv(cgr substr(g, 2), "CGROUP"), qv(cgr substr(g, 2), "CGROUP"), qv(cgr substr(g, 2), "CGROUP")
    }
    if (!nq) print "no cgroup sets cpu.max"
    else if (shq  < nq) printf "(%d more cgroups with cpu.max not shown)\n", nq - shq
    # verdict
    names = ""; gtop = ""; for (n = 0; n < 3; n++) { b = ""; for (g in gc) if (!(g in named) && (b == "" || gc[b] + 0 < gc[g] + 0)) b = g
        if (b == "" || gc[b] + 0 < 1) break; named[b] = 1; if (!n) gtop = b; names = names (n ? ", " : "") gname(b) " " f0(gc[b]) "%" }
    share = (sumc  < 1 || gtop == "") ? 0 : 100 * gc[gtop] / sumc
    sat = (90 <= busy)
    # a real-time thread that hardly sleeps: RT throttling parks it, and it starves normal tasks on its CPU
    rk = ""; for (k in tc) if ((pol[k] == 1 || pol[k] == 2) && 80 <= tc[k] && (rk == "" || tc[rk] + 0 < tc[k] + 0)) rk = k
    if (rk != "") { split(rk, id, " "); rkt = id[2]; rtl = (rtrun != "" && 0 < rtrun + 0 && rtrun + 0 < rtper + 0) ? sprintf(" RT throttling (kernel.sched_rt_runtime_us %d of sched_rt_period_us %d) stops every real-time task on a CPU for %.0f ms in each %.0f ms period once they use their share, so this thread stalls %.0f ms every period however idle the other CPUs are.", rtrun, rtper, (rtper - rtrun) / 1000, rtper / 1000, (rtper - rtrun) / 1000) : " RT throttling is off (sched_rt_runtime_us -1), so nothing stops it."
        printf "#V S\ta real-time thread runs flat out: thread %s (%s) of %s is %s and uses %.0f%% of one CPU, waiting %.0f ms/s for a CPU.%s A real-time thread that never sleeps also starves normal threads on its CPU (kworkers, ksoftirqd, timers). Check the class per thread: chrt -p on the process ID shows only its main thread. Wrong if chrt -p on this thread ID shows SCHED_OTHER.\t%s\n", pnum(id[2]), sname(tn[rk], "COMM"), pidname(tp[rk]), cls(pol[rk], rtp[rk]), tc[rk], tw[rk], rtl, sub_all(sub_all(c_rt, "TID", pnum(id[2])), "PID", pnum(tp[rk])) }
    # scheduler tunables against their defaults (the scalable ones times 1 + log2 of the CPUs, at most 8, by default)
    sc = ("tunable_scaling" in kv) ? kv["tunable_scaling"] + 0 : 1; m8 = (ncpu < 8) ? ncpu : 8; if (m8 < 1) m8 = 1
    fac = (sc == 0) ? 1 : (sc == 2) ? m8 : 1 + int(log(m8) / log(2) + 0.000001)
    kd["base_slice_ns"] = 750000 * fac; kd["min_granularity_ns"] = 750000 * fac; kd["latency_ns"] = 6000000 * fac
    kd["wakeup_granularity_ns"] = 1000000 * fac; kd["migration_cost_ns"] = 500000; kd["nr_migrate"] = 32
    jd["sched_cfs_bandwidth_slice_us"] = 5000; jd["sched_child_runs_first"] = 0; jd["sched_rr_timeslice_ms"] = 100
    jd["sched_util_clamp_min"] = 1024; jd["sched_util_clamp_max"] = 1024
    print "\n=== scheduler tunables (usual default in brackets; kernels differ a little, so only 2 times off or more counts) ==="
    nk = split("base_slice_ns min_granularity_ns latency_ns wakeup_granularity_ns migration_cost_ns nr_migrate", kn, " ")
    offs = ""; ktxt = ""; kfirst = ""
    for (i = 1; i <= nk; i++) { k = kn[i]; if (!(k in kv)) continue; v = kv[k] + 0; d = kd[k]
        nm = (kw[k] == "p") ? "kernel.sched_" k : k; o = (v != d && (d == 0 || 2 * d <= v || 2 * v <= d))
        ktxt = ktxt (ktxt == "" ? "" : ", ") nm " " v " [" d "]" (o ? " CHANGED" : "")
        if (o) { offs = offs (offs == "" ? "" : "; ") nm " " v " (default " d (v && d ? ", " (d <= v ? sprintf("%.0f times", v / d) : sprintf("1/%.0f", d / v)) : "") ")"
            if (kfirst == "") kfirst = (kw[k] == "p") ? "/proc/sys/kernel/sched_" k : "/sys/kernel/debug/sched/" k } }
    nj = split("sched_cfs_bandwidth_slice_us sched_child_runs_first sched_rr_timeslice_ms sched_util_clamp_min sched_util_clamp_max", jn, " ")
    for (i = 1; i <= nj; i++) { k = jn[i]; if (!(k in jv)) continue; v = jv[k] + 0; d = jd[k]; o = (v != d && (d == 0 || 2 * d <= v || 2 * v <= d))
        ktxt = ktxt (ktxt == "" ? "" : ", ") "kernel." k " " v " [" d "]" (o ? " CHANGED" : "")
        if (o) { offs = offs (offs == "" ? "" : "; ") "kernel." k " " v " (default " d ")"; if (kfirst == "") kfirst = "/proc/sys/kernel/" k } }
    if (ktxt != "") print ktxt (("tunable_scaling" in kv) ? " (tunable_scaling " sc ", " ncpu " CPUs)" : "")
    if (kun) print "debugfs /sys/kernel/debug/sched is readable only by root: run this script with sudo to see the base slice and granularity"
    else if (ktxt == "") print "none readable"
    cont = (sat || (bw != "" && 50 <= pw[bw]))
    if (offs != "" && cont) printf "#V S\tscheduler tunables changed from their defaults: %s. On contended CPUs they decide how long a runnable task waits: a longer slice or granularity lets CPU-bound tasks run longer before a waiting task gets the CPU, so latency-sensitive tasks wait longer (a shorter one costs more switches); a busy CPU consumer then only competes with the slow task and is not the cause. Find what set it (a sysctl file, a unit file, a boot script) and restore the default. Wrong if the values are back at their defaults while the waits stay.\tsudo cat %s; %s\n", offs, kfirst, c_tun
    else if (offs != "") printf "#V N\tscheduler tunables differ from their defaults (%s): they matter only when the CPUs are contended; if the slow task waits for a CPU at its slow moments, find what set them: %s\n", offs, c_tun
    else if (kun && cont) print "#V N\trun scripts/cpu-check.sh again as root (run_skill_script, sudo: true): the scheduler tunables in /sys/kernel/debug/sched (base slice, granularity) need root, and on contended CPUs they decide how long a waiting task waits"
    else if (kun) print "#V U\tscheduler tunables - /sys/kernel/debug/sched needs root (run this script with sudo)"
    else if (ktxt != "") print "#V X\tscheduler tunables - at their defaults"
    if (sat) printf "#V S\tthe CPUs are saturated: busy %.0f%% of %d CPUs, %.1f runnable threads; %s (top: %s). The consumer is the lead, not the CPUs. Wrong if the slow work is not waiting for a CPU (its wait ms/s above stays low).\t%s\n", busy, ncpu, rq, (25 <= share ? gname(gtop) " takes " f0(share) "% of the used CPU" : "no process or service takes more than " f0(share) "% of the used CPU"), names, c_prof
    if (5 <= st) printf "#V S\tsteal %.1f%%: the hypervisor runs other guests on these CPUs, so this VM gets less CPU than it shows. The fix is outside the guest. Wrong if steal drops to 0 while the problem stays.\t%s\n", st, c_steal
    else printf "#V X\tsteal - %.1f%% of CPU time\n", st
    if (hot != "" && 2 <= ncpu && 90 <= hb && busy  < 60 && 30 <= ci[hot]) printf "#V S\tinterrupts on one CPU: %s is %.0f%% busy, %.0f%% of it irq and softirq, while all CPUs average %.0f%%. Interrupts (a NIC or disk queue) are not spread. Wrong if the irq counts in /proc/interrupts are spread evenly.\t%s\n", sname(hot, "VALUE"), hb, ci[hot], busy, c_irq
    else printf "#V X\tinterrupts - irq+softirq at most %.0f%% on any CPU\n", mi
    if (ht != "" && ht != rkt && 90 <= htc && !(ucg[top] in thrg)) printf "#V S\tone thread does the work: thread %s (%s) of %s uses %.0f%% of one CPU, the process %.0f%% with %d threads. Work serialized on one thread; more CPUs will not help. Wrong if the process is a single-threaded batch job that is meant to run flat out.\t%s\n", pnum(ht), sname(htn, "COMM"), pidname(top), htc, pc[top], nth[top], sub_all(c_thread, "TID", pnum(ht))
    ctxs = (ctx[1] - ctx[0]) / secs; gs1 = ""; gs2 = ""
    for (g in gsw) if (gs1 == "" || gsw[gs1] + 0 < gsw[g] + 0) gs1 = g
    for (g in gsw) if (g != gs1 && (gs2 == "" || gsw[gs2] + 0 < gsw[g] + 0)) gs2 = g
    if (5000 * ncpu <= ctxs && gs1 != "" && 0 < gsw[gs1]) printf "#V S\tcontext switches: %.0f/s, %.0f per CPU. The most come from %s: %.0f/s, about %.0f per process per second while each process uses %.1f%% of one CPU%s. Every switch is a sleep and a wake-up, so many switches with little CPU each mean tasks are woken for almost no work: many workers woken for one event, lock handoffs between threads, or polling with short sleeps. Find what they wait on and how many of their calls fail or return nothing, and add up the CPU and switches of the whole service before blaming any single process. Wrong if the switches per request served are few.\t%s\n", ctxs, ctxs / ncpu, gname(gs1), gsw[gs1], gsw[gs1] / gn[gs1], gc[gs1] / gn[gs1], (gs2 != "" && 0 < gsw[gs2] ? "; next " gname(gs2) " with " f0(gsw[gs2]) "/s" : ""), sub_all(c_cs, "PID", pnum(gm[gs1]))
    if (!sat && bw != "" && 100 <= pw[bw] && pr[bw] * 0.25 <= pw[bw] && !(ucg[bw] in thrg)) {
        nal = ncpus(allowed[bw]); pb = 0; for (j = 1; j <= ncpu; j++) if (oncpu(allowed[bw], substr(cl[j], 4))) { pb += cb[cl[j]]; npb++ }
        if (allowed[bw] != "" && nal  < ncpu && npb && 90 <= pb / npb) printf "#V S\tCPU pinning: %s (PID %s) may run only on CPUs %s (%d of %d); those are %.0f%% busy while all CPUs average %.0f%%, and it waits %.0f ms/s for a CPU. Wrong if taskset shows all CPUs.\t%s\n", sname(pn[bw], "COMM"), pnum(bw), sname(allowed[bw], "VALUE"), nal, ncpu, pb / npb, busy, pw[bw], sub_all(c_pin, "PID", pnum(bw))
        else printf "#V S\twaiting for a CPU: %s waits %.0f ms/s while it runs %.0f ms/s (schedstat), with %.1f runnable threads on %d CPUs. Something competes for its CPUs (other busy processes, CPU weights or a parent quota); the biggest CPU users, by service: %s. Wrong if the run-queue latency stays under 1 ms.\t%s\n", pidname(bw), pw[bw], pr[bw], rq, ncpu, names, c_rq
    }
    if (50 <= busy && 30 <= sys + irq + sirq) printf "#V S\tkernel time: %.0f%% of CPU time is in the kernel (sys %.0f, irq %.0f, softirq %.0f): many syscalls, page faults or interrupts. Wrong if the syscall rates are low.\t%s\n", sys + irq + sirq, sys, irq, sirq, c_sys
    if (10 <= fps && 20 <= busy && sumc  < busy * ncpu * 0.5) printf "#V S\tshort-lived processes: %.0f new processes/s while the processes seen explain only %.0f%% of %.0f%% CPU in use. They start and exit between samples. Wrong if execsnoop shows few.\t%s\n", fps, sumc, busy * ncpu, c_exec
    else printf "#V X\tshort-lived processes - %.1f new processes/s\n", fps
    if (!sat && busy  < 70 && rq  < ncpu) printf "#V X\tCPU saturation - busy %.0f%% of %d CPUs, %.1f runnable threads\n", busy, ncpu, rq
    if (!nq) print "#V X\tCPU quota - no cgroup sets cpu.max"
    else if (!nthr) printf "#V X\tCPU quota - none of %d cgroups with cpu.max was throttled in more than 10%% of periods\n", nq
    if (20 <= iow) printf "#V N\tscripts/disk-check.sh (iowait %.0f%%: CPUs idle while tasks wait for I/O)\n", iow
}'
}
OUT=$(report)
case "$OUT" in *"#V "*) ;; *) echo "cpu-check: the analysis failed (see the error above); nothing is concluded"; exit 1 ;; esac
printf '%s\n' "$OUT" | grep -v '^#V '
verdict "$(printf '%s\n' "$OUT" | sed -n 's/^#V //p')" "no CPU check passed its threshold over $SECS s: CPU is not the limit. For one slow process run scripts/proc-check.sh PID."
}
{ (main "$@"); echo "$TOK EXIT $?"; } | inert
