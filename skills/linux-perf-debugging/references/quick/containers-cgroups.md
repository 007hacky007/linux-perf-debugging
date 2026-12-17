# Containers and cgroups: quick card
Condensed from `references/environments/containers-cgroups.md`. Open a section of the full file only when this card is not enough.

## When it applies
- A workload in a container, pod or systemd cgroup is slow, stalls, swaps, is OOM-killed or is throttled while the host looks idle.
- Tools run inside a container give numbers that do not match the workload.
- You must attribute host load to one tenant, profile one container from the host, or prove or rule out a noisy neighbor.

## First checks, in order
Know your position (host or container). Rule out host and app first: 60-second triage on the host and a CPU flame graph. Then apply USE to every cgroup control.
1. `grep cgroup /proc/mounts`, `cat /proc/PID/cgroup`, `grep NSpid /proc/PID/status` (group 2, negligible): v1 or v2, cgroup path, host PID then inner PID.
2. `cat /sys/fs/cgroup/CGROUP/cpu.stat` and `stat -c %i /sys/fs/cgroup/CGROUP`, `sleep 5`, both again (group 1): throttle deltas.
3. `cat /sys/fs/cgroup/CGROUP/cpu.max /sys/fs/cgroup/CGROUP/cpu.weight`, `cat /sys/fs/cgroup/CGROUP/cpuset.cpus.effective`, and the same for every PARENT (group 1).
4. `cat /sys/fs/cgroup/CGROUP/cpu.pressure /sys/fs/cgroup/CGROUP/memory.pressure /sys/fs/cgroup/CGROUP/io.pressure` (group 1).
5. In `/sys/fs/cgroup/CGROUP/`: `memory.current`, `memory.max`, `memory.high`, `memory.events`, `journalctl -k -g oom --since "1 hour ago"` (group 1).
6. In the same dir: `io.max`, `io.stat`, `io.pressure`, `pids.current`, `pids.max` (group 1).
7. `grep ctxt_switches /proc/PID/status`, `pidstat -w 1 5`, `mpstat -P ALL 1 5` (group 1): the throttling decision tree.
8. `runqlat --pidnss -m 10 1` (group 2): traces every wakeup, one 10 s interval.
9. From the host (group 2): `perf record -o $D/perf.data -F 99 -g -e cpu-clock --cgroup=CGROUP -a -- sleep 10` inside a private `D=$(mktemp -d)` dir, run as one command ending in `rm -r "$D"`. Cross-check with `-p PID`.
10. All controls low, no throttling, no errors: go to off-CPU, latency and lock analysis (`methods/off-cpu`, `resources/scheduler-and-locks`).

## How to read them
- Inside a container, `uptime`, `top` header, `mpstat`, `vmstat`, `free`, `/proc/meminfo` and `iostat` show the host. `ps`, `pidstat`, `sar -n DEV,TCP` are container-scoped. Label each number host-wide or container-scoped.
- One `cgroup2` mount means v2. Do not use v1 names (`cpuacct.*`, `throttled_time`) on v2 hosts. Take the cgroup path from the host.
- Counters are cumulative: read twice. Inode changed between reads: container restarted, discard.
- CPUs used = `usage_usec` delta / 1,000,000 / seconds; compare with quota / period from `cpu.max`.
- `nr_throttled/nr_periods` is how often the quota was hit, not CPU time lost. Throttled time / `nr_throttled` is the average stall per event.
- Usage exactly at the cap proves nothing. Low average CPU with many throttled periods: bursts hit the quota.
- Weights bind only under host contention and have no counter. `runqlat --pidnss`: idle host stays in low microseconds; share contention shows a mode near 8-65 ms.
- v2: `memory.max` without reclaimable memory ends in OOM kill; `memory.high` throttles. v1 `limit_in_bytes` includes page cache.
- Errors: OOM kills, failed allocations, fork failures, "too many open files".
- Throttling latency is invisible in device metrics.

## Symptom -> next check
- Container slow, host CPUs not saturated -> `cpu.stat` twice; rising throttle counters mean the quota binds.
- No throttling -> nonvoluntary switches rising? No: profile the app or off-CPU. Yes, host idle: cpuset CPUs at 100%, else affinity or interrupts. Host busy: neighbors idle means it saturates the host; busy means share-limited.
- Leaf `cpu.stat` clean, threads wait -> parent `cpu.max`, `cpuset.cpus.effective`.
- One container slow, others fine -> `runqlat --pidnss -m`; a high mode means it waits for CPU.
- High load in `uptime`, nothing busy in `pidstat` -> neighbors; host view, `systemd-cgtop -b -n 3`.
- `free` shows gigabytes, processes killed -> `memory.max`, `memory.events`, kernel log.
- Disk slow, device latency normal -> `io.max`, `io.stat`, `timeout -s INT 10 bpftrace blkthrot.bt`.
- `iostat` traffic, `pidstat -d` none -> host `io.stat` per cgroup; neighbor I/O.
- Utilization down, performance worse, no code change -> neighbor activity, share math; lost burst headroom is policy.
- Fork failures, many sleeping processes -> `pids.current` against `pids.max`.

## What proves it
- Measure your own FS latency and CPU profile before blaming neighbors you cannot see.
- CPU competition: combine `runqlat --pidnss`, pidnss.bt switch counts and `cpu.stat` throttle counters.
- Judge usage against limits at every level, not only against hardware.
- Do not trust a host with no neighbors: a 3x "container win" came from an underloaded host.
- Read the live value; a config file proves nothing. To prove a cap binds, raise it and watch usage (group 3, save `cpu.max` first): `echo "max 100000" > /sys/fs/cgroup/CGROUP/cpu.max`, rollback `echo "OLDQUOTA OLDPERIOD" > /sys/fs/cgroup/CGROUP/cpu.max`.
- Trace from the host; never leave runqlat or pidnss running.

## Go deeper
- Step 1: Map the container to its cgroup, PIDs and namespaces - namespaces, nsenter, PID mapping.
- Step 2: USE on every cgroup control - per-control table, v1 files.
- CPU: caps, shares and cpusets - decision tree, share math, pinning.
- Memory limits - memcg reclaim, swap, heap sizing.
- Disk I/O limits and overlayfs - io.max, overlay latency.
- Network controls - tc qdiscs, netns capture.
- Profiling and tracing one container from the host - privileges, perf, bpftrace keys.
- Noisy neighbors and shared-kernel contention - shared locks, bursts.
- In-container tools: what they really measure - full table.
- Changing limits and verifying controls - group 3 changes with rollbacks.
- Traps - common misreadings.
