#!/bin/sh
# collect-evidence.sh - a bounded evidence bundle of a Linux host, to keep or to compare before and after a change.
# Safety group 1: reads /proc, /sys and the output of 1-second sampling tools, and prints the bundle; writes no files.
#   Runs SECONDS (default 10, at most 60). Never reads process environments or command lines, Kubernetes Secrets
#   or ConfigMaps, or packet contents.
# Usage: sh collect-evidence.sh [-d SECONDS] [-p PID] [-c CGROUP_DIR] [-k NAMESPACE [-l SELECTOR | -n POD]] > FILE
#   -p PID      add one process: CPU, context switches, run-queue wait, I/O, and its cgroup
#   -c DIR      add one cgroup (default with -p: the process's cgroup)
#   -k NS       add read-only Kubernetes state of a namespace (pods, usage, restarts, limits, events); needs kubectl
#   --metrics FILE   recompute the metrics of a saved bundle from its two snapshots, collecting nothing
# Save the output where only you can read it (it holds process names and kernel messages), for example:
#   umask 077; sh collect-evidence.sh -d 30 -p 1234 > ~/evidence-before.txt
# Then: sh compare-evidence.sh ~/evidence-before.txt ~/evidence-after.txt
# The bundle is text in sections that start with '===': the sampling tools' output, two snapshots of the counters
# (start and end of the window), host and process facts, a manifest of what is missing and why, and the metrics
# (rates over the window) that compare-evidence.sh reads.

P="${EVIDENCE_PROC:-/proc}"            # overridable for tests only
CG="${EVIDENCE_CGROUP:-/sys/fs/cgroup}"
D=10 PID="" CGD="" NS="" SEL="" POD="" ONLY=""

usage() { sed -n '2,16p' "$0"; exit 2; }
have() { command -v "$1" >/dev/null 2>&1; }
safe() { sed 's/^===/ ===/'; }   # no content line can start a section: process names and logs are not trusted
name() { cat "$P/$PID/comm" 2>/dev/null | tr -cd '[:print:]'; }

while [ $# -gt 0 ]; do
    case "$1" in
        -d) D="${2:?}"; shift ;;
        -p) PID="${2:?}"; shift ;;
        -c) CGD="${2:?}"; shift ;;
        -k) NS="${2:?}"; shift ;;
        -l) SEL="${2:?}"; shift ;;
        -n) POD="${2:?}"; shift ;;
        --metrics) ONLY="${2:?}"; shift ;;
        -h|--help) usage ;;
        *) echo "unknown option: $1" >&2; usage ;;
    esac
    shift
done

# ---- metrics: rates over the window from the two snapshots S0 and S1 ---------------------------------------------

sect() { printf '%s\n' "$1" | awk -v n="$2" '/^=== / { on = ($2 == n); next } on'; }
pair() { sect "$S0" "$1"; echo "%%%"; sect "$S1" "$1"; }

kv() {  # kv FILE PREFIX MODE KEY... (MODE rate: per second; delta: change; last: value at the end)
    f="$1" pre="$2" mode="$3"; shift 3
    pair "$f" | awk -v el="$EL" -v pre="$pre" -v mode="$mode" -v keys="$*" '
        BEGIN { n = split(keys, k, " ") }
        /^%%%$/ { two = 1; next }
        { key = $1; sub(/:$/, "", key) }
        !two { a[key] = $2; next }
        { b[key] = $2 }
        END { for (i = 1; i <= n; i++) if ((k[i] in a) && (k[i] in b)) {
                  if (mode == "rate") printf "%s.%s_per_s %.2f\n", pre, k[i], (b[k[i]] - a[k[i]]) / el
                  else if (mode == "delta") printf "%s.%s %d\n", pre, k[i], b[k[i]] - a[k[i]]
                  else printf "%s.%s %s\n", pre, k[i], b[k[i]] } }'
}

pressure() {  # pressure FILE PREFIX: share of the window with tasks stalled (some, full)
    pair "$1" | awk -v el="$EL" -v pre="$2" '
        /^%%%$/ { two = 1; next }
        { for (i = 2; i <= NF; i++) if ($i ~ /^total=/) t = substr($i, 7) }
        !two { a[$1] = t; next }
        ($1 in a) { printf "%s.%s_stall_pct %.2f\n", pre, $1, (t - a[$1]) / (el * 10000) }'
}

metrics() {
    echo "window.seconds $EL"
    pair stat | awk -v el="$EL" '
        /^%%%$/ { two = 1; next }
        !two { if ($1 == "cpu") for (i = 2; i <= 9; i++) a[i] = $i; if ($1 == "ctxt") c0 = $2; next }
        $1 == "cpu" { for (i = 2; i <= 9; i++) { d[i] = $i - a[i]; t += d[i] } }
        $1 == "ctxt" { c1 = $2 }
        $1 == "procs_running" { pr = $2 }
        $1 == "procs_blocked" { pb = $2 }
        END {
            if (0 < t) {
                printf "cpu.busy_pct %.1f\n", 100 * (t - d[5] - d[6]) / t
                printf "cpu.user_pct %.1f\n", 100 * (d[2] + d[3]) / t
                printf "cpu.sys_pct %.1f\n", 100 * (d[4] + d[7] + d[8]) / t
                printf "cpu.iowait_pct %.1f\n", 100 * d[6] / t
                printf "cpu.steal_pct %.1f\n", 100 * d[9] / t
                printf "cpu.context_switches_per_s %.0f\n", (c1 - c0) / el
                printf "cpu.procs_running %d\ncpu.procs_blocked %d\n", pr, pb
            }
        }'
    sect "$S1" loadavg | awk '{ printf "load.avg1 %s\nload.avg5 %s\n", $1, $2 }'
    sect "$S1" meminfo | awk '
        { v[$1] = $2 }
        END {
            if (!("MemTotal:" in v)) exit
            printf "mem.available_mb %.0f\n", v["MemAvailable:"] / 1024
            printf "mem.available_pct %.1f\n", 100 * v["MemAvailable:"] / v["MemTotal:"]
            printf "mem.dirty_mb %.0f\n", v["Dirty:"] / 1024
            printf "swap.used_mb %.0f\n", (v["SwapTotal:"] - v["SwapFree:"]) / 1024
        }'
    kv vmstat vm rate pswpin pswpout pgmajfault pgscan_direct pgscan_kswapd
    kv vmstat vm delta oom_kill
    pair diskstats | awk -v el="$EL" '
        /^%%%$/ { two = 1; next }
        $3 ~ /^loop/ || $3 ~ /^z?ram/ || $3 ~ /^sr[0-9]/ || $3 ~ /^fd[0-9]/ { next }
        $3 ~ /^x?[svh]d[a-z]+[0-9]+$/ || $3 ~ /^nvme.*p[0-9]+$/ || $3 ~ /^mmcblk.*p[0-9]+$/ { next }
        !two { r[$3] = $4; rs[$3] = $6; rt[$3] = $7; w[$3] = $8; ws[$3] = $10; wt[$3] = $11; io[$3] = $13; next }
        ($3 in r) {
            dr = $4 - r[$3]; dw = $8 - w[$3]
            if (dr + dw == 0) next
            printf "disk.%s.reads_per_s %.1f\n", $3, dr / el
            printf "disk.%s.writes_per_s %.1f\n", $3, dw / el
            printf "disk.%s.read_mb_per_s %.2f\n", $3, ($6 - rs[$3]) * 512 / 1048576 / el
            printf "disk.%s.write_mb_per_s %.2f\n", $3, ($10 - ws[$3]) * 512 / 1048576 / el
            printf "disk.%s.await_ms %.2f\n", $3, ($7 - rt[$3] + $11 - wt[$3]) / (dr + dw)
            printf "disk.%s.util_pct %.1f\n", $3, ($13 - io[$3]) / (el * 10)
        }'
    pair net_dev | awk -v el="$EL" '
        /^%%%$/ { two = 1; next }
        { sub(/:/, " ") }
        $1 ~ /^Inter-/ || $1 == "face" || $1 == "lo" { next }
        !two { rb[$1] = $2; rd[$1] = $5; tb[$1] = $10; td[$1] = $13; next }
        ($1 in rb) {
            printf "net.%s.rx_kb_per_s %.1f\n", $1, ($2 - rb[$1]) / 1024 / el
            printf "net.%s.tx_kb_per_s %.1f\n", $1, ($10 - tb[$1]) / 1024 / el
            printf "net.%s.drops_per_s %.2f\n", $1, ($5 - rd[$1] + $13 - td[$1]) / el
        }'
    { pair net_snmp; echo "%%%%"; pair net_netstat; } | awk -v el="$EL" '
        /^%%%$/ { for (x in v) if (!(x in a)) a[x] = v[x]; seen = ""; next }
        /^%%%%$/ { seen = ""; next }
        { p = $1; if (index(seen, "[" p "]")) { for (i = 2; i <= NF; i++) v[p name[p, i]] = $i }
          else { seen = seen "[" p "]"; for (i = 2; i <= NF; i++) name[p, i] = $i } }
        END {
            if (("Tcp:OutSegs" in v) && ("Tcp:OutSegs" in a)) {
                out = v["Tcp:OutSegs"] - a["Tcp:OutSegs"]; re = v["Tcp:RetransSegs"] - a["Tcp:RetransSegs"]
                pct = 0; if (0 < out) pct = 100 * re / out
                printf "tcp.retransmits_per_s %.2f\n", re / el
                printf "tcp.retransmit_pct %.2f\n", pct
                printf "tcp.active_opens_per_s %.2f\n", (v["Tcp:ActiveOpens"] - a["Tcp:ActiveOpens"]) / el
                printf "tcp.passive_opens_per_s %.2f\n", (v["Tcp:PassiveOpens"] - a["Tcp:PassiveOpens"]) / el
                printf "tcp.established %d\n", v["Tcp:CurrEstab"]
                printf "udp.receive_buffer_errors_per_s %.2f\n", (v["Udp:RcvbufErrors"] - a["Udp:RcvbufErrors"]) / el
            }
            if ("TcpExt:ListenDrops" in a)
                printf "tcp.listen_drops_per_s %.2f\n", (v["TcpExt:ListenDrops"] - a["TcpExt:ListenDrops"]) / el
        }'
    for r in cpu memory io; do pressure "psi_$r" "psi.$r"; done
    pair pid_stat | awk -v el="$EL" -v hz="$HZ" '
        /^%%%$/ { two = 1; next }
        !/\) [A-Za-z] / { next }
        { sub(/^.*\) /, "") }
        !two { t0 = $12 + $13; seen = 1; next }
        seen { printf "proc.cpu_pct %.1f\nproc.threads %d\n", ($12 + $13 - t0) / hz / el * 100, $18 }'
    kv pid_status proc rate voluntary_ctxt_switches nonvoluntary_ctxt_switches
    kv pid_status proc last VmRSS
    kv pid_io proc rate read_bytes write_bytes
    pair pid_schedstat | awk -v el="$EL" '
        /^%%%$/ { two = 1; next }
        !two { r = $1; w = $2; seen = 1; next }
        seen { printf "proc.on_cpu_ms_per_s %.1f\nproc.runqueue_wait_ms_per_s %.1f\n", ($1 - r) / 1e6 / el, ($2 - w) / 1e6 / el }'
    pair cg_cpu.stat | awk -v el="$EL" '
        /^%%%$/ { two = 1; next }
        !two { a[$1] = $2; next }
        { b[$1] = $2 }
        END {
            if (!("nr_periods" in b) || !("nr_periods" in a)) exit
            p = b["nr_periods"] - a["nr_periods"]; th = b["nr_throttled"] - a["nr_throttled"]
            pct = 0; if (0 < p) pct = 100 * th / p
            if ("usage_usec" in b) printf "cgroup.cpu_pct %.1f\n", (b["usage_usec"] - a["usage_usec"]) / (el * 10000)
            printf "cgroup.throttled_periods_pct %.1f\n", pct
            if ("throttled_usec" in b) printf "cgroup.throttled_ms_per_s %.1f\n", (b["throttled_usec"] - a["throttled_usec"]) / 1000 / el
            else if ("throttled_time" in b) printf "cgroup.throttled_ms_per_s %.1f\n", (b["throttled_time"] - a["throttled_time"]) / 1e6 / el
        }'
    for f in memory.current memory.max; do
        sect "$S1" "cg_$f" | awk -v f="$f" '{ v = $1; if (v ~ /^[0-9]+$/) v = sprintf("%.0f", v / 1048576); printf "cgroup.%s_mb %s\n", f, v }'
    done
    kv cg_memory.events cgroup.memory_events delta high max oom_kill
    for r in cpu memory io; do pressure "cg_$r.pressure" "cgroup.psi.$r"; done
}

if [ -n "$ONLY" ]; then
    [ -r "$ONLY" ] || { echo "cannot read $ONLY" >&2; exit 1; }
    head -n 1 "$ONLY" | grep -q '^=== bundle' || { echo "$ONLY is not an evidence bundle" >&2; exit 1; }
    S0="$(awk '/^=== / { on = ($2 == "snap0"); if (on) print "=== " $3; next } on' "$ONLY")"
    S1="$(awk '/^=== / { on = ($2 == "snap1"); if (on) print "=== " $3; next } on' "$ONLY")"
    EL="$(sed -n 's/^elapsed_s=//p' "$ONLY")" HZ="$(sed -n 's/^clk_tck=//p' "$ONLY")"
    metrics
    exit 0
fi

# ---- collection -------------------------------------------------------------------------------------------------

case "$D" in ''|*[!0-9]*) echo "-d needs a number of seconds" >&2; exit 2 ;; esac
[ "$D" -lt 1 ] && D=1
[ "$D" -gt 60 ] && D=60
case "$PID" in *[!0-9]*) echo "-p needs a PID" >&2; exit 2 ;; esac
if [ -n "$PID" ] && [ ! -d "$P/$PID" ]; then echo "no process $PID" >&2; exit 1; fi

host="$(cat "$P/sys/kernel/hostname" 2>/dev/null || uname -n)"
kernel="$(cat "$P/sys/kernel/osrelease" 2>/dev/null || uname -r)"
HZ="$(getconf CLK_TCK 2>/dev/null || echo 100)"
MISSING="" COLLECTED=""
got() { COLLECTED="$COLLECTED
collected: $1"; }
miss() { MISSING="$MISSING
missing: $1: $2"; }

if [ -z "$CGD" ] && [ -n "$PID" ]; then
    if [ -f "$CG/cgroup.controllers" ]; then
        CGD="$CG$(sed -n 's/^0:://p' "$P/$PID/cgroup" 2>/dev/null)"
    else
        CGD="$CG/cpu,cpuacct$(awk -F: '$2 ~ /cpu/ { print $3; exit }' "$P/$PID/cgroup" 2>/dev/null)"
    fi
fi
if [ -n "$CGD" ] && [ ! -d "$CGD" ]; then miss cgroup "$CGD not found (inside a container the host path differs)"; CGD=""; fi

snapshot() {  # every counter file the metrics read, each after a '=== NAME' line
    for pair in stat:stat meminfo:meminfo vmstat:vmstat diskstats:diskstats loadavg:loadavg net_dev:net/dev \
                net_snmp:net/snmp net_netstat:net/netstat psi_cpu:pressure/cpu psi_memory:pressure/memory \
                psi_io:pressure/io; do
        [ -r "$P/${pair#*:}" ] && { echo "=== ${pair%%:*}"; cat "$P/${pair#*:}" 2>/dev/null | safe; }
    done
    if [ -n "$PID" ]; then
        for f in stat status io schedstat; do
            [ -r "$P/$PID/$f" ] && { echo "=== pid_$f"; cat "$P/$PID/$f" 2>/dev/null | safe; }
        done
    fi
    if [ -n "$CGD" ]; then
        for f in cpu.stat cpu.max memory.current memory.max memory.events cpu.pressure memory.pressure io.pressure; do
            [ -r "$CGD/$f" ] && { echo "=== cg_$f"; cat "$CGD/$f" 2>/dev/null | safe; }
        done
    fi
    return 0
}

sampler() {  # sampler TOOL ARGS...: runs for the window in the background, each line tagged with the tool's name
    # (flushed line by line, so the samplers' lines cannot interleave in the shared pipe)
    if have "$1"; then
        timeout $((D + 10)) "$@" 2>&1 | safe | awk -v t="$1" '{ print t ": " $0; fflush() }' &
    fi
}
for t in vmstat mpstat iostat pidstat sar; do
    if have "$t"; then got "$t (1-second samples)"; else miss "$t" "not installed (package sysstat or procps)"; fi
done

echo "=== bundle linux-perf-debugging evidence, format 2"
S0="$(snapshot)"
t0="$(date +%s)"
{
    sampler vmstat -w 1 "$D"
    sampler mpstat -P ALL 1 "$D"
    sampler iostat -xz 1 "$D"
    if [ -n "$PID" ]; then sampler pidstat -u -d -w -p "$PID" 1 "$D"; else sampler pidstat -u -d -w 1 "$D"; fi
    sampler sar -n DEV,TCP,ETCP 1 "$D"
    sleep "$D"
    wait
} | awk '
    { i = index($0, ": "); if (i == 0) next; tag = substr($0, 1, i - 1)
      if (!(tag in buf)) order[++n] = tag
      buf[tag] = buf[tag] substr($0, i + 2) "\n" }
    END { for (k = 1; k <= n; k++) printf "=== tool %s\n%s", order[k], buf[order[k]] }'
S1="$(snapshot)"
t1="$(date +%s)"
EL=$((t1 - t0)); [ "$EL" -lt 1 ] && EL=1

printf '%s\n' "$S0" | sed 's/^=== /=== snap0 /'
printf '%s\n' "$S1" | sed 's/^=== /=== snap1 /'
for f in stat meminfo vmstat diskstats net_dev net_snmp psi_cpu; do
    if printf '%s\n' "$S1" | grep -q "^=== $f\$"; then got "snapshot $f"; else miss "snapshot $f" "not readable on this kernel or host"; fi
done
if [ -n "$PID" ] && ! printf '%s\n' "$S1" | grep -q '^=== pid_io$'; then miss "process I/O" "/proc/$PID/io needs the process owner or root"; fi

echo "=== host"
{
    uname -a
    uptime 2>/dev/null
    echo "top CPU consumers (command names only):"
    ps -eo pid,ppid,comm,pcpu,pmem,stat --sort=-pcpu 2>/dev/null | head -n 25
    echo "kernel messages (last 30):"
    if dmesg >/dev/null 2>&1; then dmesg | tail -n 30
    elif have journalctl; then journalctl -k -n 30 --no-pager 2>&1
    else echo "(dmesg needs more privileges here)"; fi
} | safe
got "host (uname, uptime, top processes by command name, kernel messages)"

if [ -n "$PID" ]; then
    echo "=== process"
    {
        echo "comm: $(name)"
        echo "exe: $(readlink "$P/$PID/exe" 2>/dev/null)"
        grep -E '^(State|Threads|VmRSS|VmSwap|Cpus_allowed_list|voluntary|nonvoluntary)' "$P/$PID/status" 2>/dev/null
        grep -E 'open files|processes|locked memory' "$P/$PID/limits" 2>/dev/null
    } | safe
    got "process (name, state, threads, memory, limits; no command line or environment)"
fi

if [ -n "$NS" ]; then
    if have kubectl; then
        echo "=== kubernetes"
        pick="--selector=$SEL"   # empty: every pod in the namespace
        [ -n "$POD" ] && pick="--field-selector=metadata.name=$POD"
        jp='{range .items[*]}{.metadata.name} qos={.status.qosClass} node={.spec.nodeName}{"\n"}{range .spec.containers[*]}  {.name} requests={.resources.requests} limits={.resources.limits}{"\n"}{end}{range .status.containerStatuses[*]}  {.name} restarts={.restartCount} last={.lastState.terminated.reason} exit={.lastState.terminated.exitCode} at={.lastState.terminated.finishedAt}{"\n"}{end}{end}'
        {
        echo "pods:"
        timeout 20 kubectl get pods -n "$NS" --request-timeout=15s -o wide "$pick" 2>&1
        echo "usage (needs metrics-server):"
        timeout 20 kubectl top pods -n "$NS" --request-timeout=15s --containers "$pick" 2>&1
        echo "requests, limits, restarts, last termination:"
        timeout 20 kubectl get pods -n "$NS" --request-timeout=15s "$pick" -o "jsonpath=$jp" 2>&1
        echo "events (last 40):"
        timeout 20 kubectl get events -n "$NS" --request-timeout=15s --sort-by=.lastTimestamp 2>&1 | tail -n 40
        } | safe
        node="$(timeout 20 kubectl get pods -n "$NS" --request-timeout=15s "$pick" -o 'jsonpath={.items[0].spec.nodeName}' 2>/dev/null)"
        if [ -n "$node" ]; then
            echo "=== kubernetes-node"
            timeout 20 kubectl describe node "$node" --request-timeout=15s 2>&1 | safe
            got "kubernetes-node (describe node $node)"
        fi
        got "kubernetes (namespace $NS; get, top and events only)"
    else
        miss kubernetes "kubectl not installed or not on PATH"
    fi
fi

cgv=v1; [ -f "$CG/cgroup.controllers" ] && cgv=v2
echo "=== manifest"
echo "host=$host"
echo "kernel=$kernel"
echo "cpus=$(printf '%s\n' "$S1" | grep -c '^cpu[0-9]')"
echo "virtualization=$(systemd-detect-virt 2>/dev/null || echo unknown)"
echo "cgroup_version=$cgv"
echo "started=$(date -u -d "@$t0" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo "$t0")"
echo "duration_s=$D"
echo "elapsed_s=$EL"
echo "clk_tck=$HZ"
echo "pid=$PID"
[ -n "$PID" ] && echo "pid_comm=$(name)"
echo "cgroup=$CGD"
echo "kubernetes_namespace=$NS"
printf '%s\n' "$COLLECTED$MISSING" | sed '/^$/d'
echo "=== metrics"
metrics
echo "=== end"
