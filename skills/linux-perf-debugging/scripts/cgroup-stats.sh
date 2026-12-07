#!/bin/sh
# cgroup-stats.sh - CPU throttling, memory limits, OOM kills and pressure of one cgroup (v1 or v2).
# Safety group 1: reads files under /sys/fs/cgroup only, finishes at once.
# Usage: sh cgroup-stats.sh               the cgroup of this shell (inside a container: the container)
#        sh cgroup-stats.sh -p PID         the cgroup of a process
#        sh cgroup-stats.sh -d /sys/fs/cgroup/some/path
#        sh cgroup-stats.sh -t             list cgroups that were CPU-throttled or OOM-killed (v2)

ROOT=/sys/fs/cgroup
show() { [ -r "$1" ] && { printf '%s:\n' "${1##*/}"; sed 's/^/    /' "$1"; }; }

if [ "${1:-}" = "-t" ]; then
    if [ ! -f "$ROOT/cgroup.controllers" ]; then echo "-t needs cgroup v2"; exit 2; fi
    echo "cgroups with CPU throttling or OOM kills (cgroup, nr_throttled, throttled_usec, oom_kill):"
    find "$ROOT" -maxdepth 8 -name cpu.stat 2>/dev/null | while read -r f; do
        d="${f%/cpu.stat}"
        thr="$(awk '$1=="nr_throttled" {print $2}' "$f" 2>/dev/null)"
        usec="$(awk '$1=="throttled_usec" {print $2}' "$f" 2>/dev/null)"
        oom="$(awk '$1=="oom_kill" {print $2}' "$d/memory.events" 2>/dev/null)"
        if [ "${thr:-0}" -gt 0 ] || [ "${oom:-0}" -gt 0 ]; then
            echo "${d#$ROOT} ${thr:-0} ${usec:-0} ${oom:-0}"
        fi
    done
    exit 0
fi

pid=self
dir=""
case "${1:-}" in
    -p) pid="${2:?usage: -p PID}" ;;
    -d) dir="${2:?usage: -d DIR}" ;;
    "") ;;
    *) echo "usage: $0 [-p PID | -d DIR | -t]" >&2; exit 2 ;;
esac

if [ -f "$ROOT/cgroup.controllers" ]; then
    [ -z "$dir" ] && dir="$ROOT$(sed -n 's/^0:://p' "/proc/$pid/cgroup" 2>/dev/null)"
    echo "=== cgroup v2: $dir ==="
    [ -d "$dir" ] || { echo "not found (inside a container the host path differs; try -d /sys/fs/cgroup)"; exit 1; }
    for f in cpu.max cpu.weight cpu.stat cpu.pressure memory.max memory.high memory.current memory.peak \
             memory.swap.max memory.swap.current memory.events memory.pressure io.max io.pressure pids.max pids.current; do
        show "$dir/$f"
    done
    if [ -r "$dir/memory.stat" ]; then
        echo "memory.stat (selected):"
        grep -E '^(anon|file|kernel|sock|shmem|file_dirty|file_writeback|pgmajfault|workingset_refault_file|oom_kill) ' "$dir/memory.stat" | sed 's/^/    /'
    fi
    echo "Throttling: nr_throttled and throttled_usec rising means the cpu.max quota is too small for the bursts."
else
    echo "=== cgroup v1 ==="
    for ctl in cpu,cpuacct cpu memory; do
        rel="$(awk -F: -v c="$ctl" '$2==c {print $3}' "/proc/$pid/cgroup" 2>/dev/null | head -n 1)"
        d="${dir:-$ROOT/$ctl$rel}"
        [ -d "$d" ] || continue
        echo "--- $ctl: $d"
        for f in cpu.cfs_quota_us cpu.cfs_period_us cpu.shares cpu.stat memory.limit_in_bytes \
                 memory.usage_in_bytes memory.max_usage_in_bytes memory.failcnt memory.oom_control; do
            show "$d/$f"
        done
    done
fi
