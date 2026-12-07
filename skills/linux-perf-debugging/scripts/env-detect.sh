#!/bin/sh
# env-detect.sh - what kind of machine is this, and which tools can the investigation use?
# Safety group 1: read-only, negligible overhead, finishes in about a second, needs no root.
# Usage: sh env-detect.sh

say() { printf '%-22s %s\n' "$1" "$2"; }
have() { command -v "$1" >/dev/null 2>&1; }
readf() { [ -r "$1" ] && head -n 3 "$1" 2>/dev/null | cut -c1-200 | tr '\n' ' '; }

echo "=== system ==="
say "hostname" "$(uname -n)"
say "kernel" "$(uname -r) $(uname -m)"
if [ -r /etc/os-release ]; then
    say "distribution" "$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release | head -n 1 | tr -d '"')"
fi
say "cpus" "$(grep -c '^processor' /proc/cpuinfo 2>/dev/null)"
say "memory" "$(awk '/^MemTotal/ {printf "%.1f GiB", $2/1048576}' /proc/meminfo 2>/dev/null)"
say "uptime" "$(cut -d' ' -f1 /proc/uptime 2>/dev/null) s"
say "running as" "uid $(id -u)"

echo
echo "=== virtualization ==="
virt=""
if have systemd-detect-virt; then
    virt="$(systemd-detect-virt --vm 2>/dev/null)"
fi
if [ -z "$virt" ] || [ "$virt" = "none" ]; then
    if grep -q '^flags.* hypervisor' /proc/cpuinfo 2>/dev/null; then virt="vm (hypervisor flag)"; else virt="none (bare metal or hidden)"; fi
fi
say "vm" "$virt"
say "dmi product" "$(readf /sys/class/dmi/id/product_name)"
say "dmi vendor" "$(readf /sys/class/dmi/id/sys_vendor)"
steal="$(awk '/^cpu / {print $9}' /proc/stat 2>/dev/null)"
say "steal ticks (total)" "${steal:-unknown} (rising between runs means a busy host)"

echo
echo "=== containers and kubernetes ==="
ctr="no"
[ -f /.dockerenv ] && ctr="yes (docker)"
[ -f /run/.containerenv ] && ctr="yes (podman)"
if [ "$ctr" = "no" ] && have systemd-detect-virt; then
    c="$(systemd-detect-virt --container 2>/dev/null)"
    [ -n "$c" ] && [ "$c" != "none" ] && ctr="yes ($c)"
fi
say "inside a container" "$ctr"
if [ -n "${KUBERNETES_SERVICE_HOST:-}" ] || [ -d /var/run/secrets/kubernetes.io ]; then
    say "kubernetes pod" "yes"
else
    say "kubernetes pod" "no"
fi
if [ -f /sys/fs/cgroup/cgroup.controllers ]; then
    say "cgroup version" "v2 (controllers: $(readf /sys/fs/cgroup/cgroup.controllers))"
else
    say "cgroup version" "v1"
fi
say "own cgroup" "$(tail -n 1 /proc/self/cgroup 2>/dev/null)"
if have kubectl; then say "kubectl" "present"; fi
if have crictl; then say "crictl" "present (this may be a kubernetes node)"; fi

echo
echo "=== tracing and profiling ==="
if [ -r /sys/kernel/btf/vmlinux ]; then say "BTF" "yes (/sys/kernel/btf/vmlinux)"; else say "BTF" "no: BPF tools that need BTF will fail"; fi
say "perf_event_paranoid" "$(readf /proc/sys/kernel/perf_event_paranoid)"
say "unprivileged_bpf" "$(readf /proc/sys/kernel/unprivileged_bpf_disabled) (0 = allowed)"
say "kptr_restrict" "$(readf /proc/sys/kernel/kptr_restrict)"
say "lockdown" "$(readf /sys/kernel/security/lockdown)"
if [ -d /sys/kernel/tracing ] || [ -d /sys/kernel/debug/tracing ]; then say "ftrace" "present"; else say "ftrace" "not visible"; fi
if grep -qw arch_perfmon /proc/cpuinfo 2>/dev/null || ls -d /sys/bus/event_source/devices/armv8* >/dev/null 2>&1; then
    say "PMCs" "architectural perfmon flag present"
else
    say "PMCs" "no perfmon flag: hardware counters are probably not available (common in VMs)"
fi

echo
echo "=== tools ==="
found=""
missing=""
for t in uptime vmstat mpstat iostat pidstat sar free top ss nstat ip ethtool dmesg perf bpftrace trace-cmd strace tcpdump turbostat numastat slabtop; do
    if have "$t"; then found="$found $t"; else missing="$missing $t"; fi
done
say "found" "$found"
say "missing" "${missing:- none}"
bcc=""
if [ -d /usr/share/bcc/tools ]; then bcc="/usr/share/bcc/tools"; fi
if have execsnoop-bpfcc; then bcc="${bcc:+$bcc, }*-bpfcc commands (Ubuntu and Debian naming)"; fi
if have execsnoop && [ -z "$bcc" ]; then bcc="execsnoop in PATH"; fi
say "bcc tools" "${bcc:-not found}"
if [ -d /usr/share/bpftrace/tools ]; then say "bpftrace tools" "/usr/share/bpftrace/tools"; fi
if ! have mpstat || ! have iostat || ! have pidstat; then
    echo "note: sysstat is missing; installing it is a group 3 change, ask first"
fi
