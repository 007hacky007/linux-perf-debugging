# USE method: quick card

Condensed from `references/methods/use.md`. Open a section of the full file only when this card is not enough.

## When it applies
- You need a fast, complete health check of a host, container or service and have no clear lead yet, usually right after 60-second triage.
- Someone asks "is it the hardware or a limit?", or you must rule resources in or out before profiling.
- A metric looks wrong (100% disk busy, high load, low free memory), or a container is slow on an idle host.

## Steps, in order
1. List resources from a functional block diagram: CPUs, memory, NICs, storage devices, controllers, interconnects. Add software resources (locks, thread pools, task limits, FDs) and imposed limits (cgroups, instance caps). Exclude caches.
2. Read logs for errors first (`dmesg`, server logs). In containers or cloud, check imposed limits before physical ones.
3. For each resource check errors, then saturation (any non-zero counts), then utilization. Examine each CPU and each device separately.
4. For every cell record the tool and statistic. Unmeasurable -> "unknown"; meaningless -> "n/a". Never drop a cell.
5. Flag high utilization, any saturation, any errors. Investigate a bad resource (drill-down, latency, off-CPU), then resume the pass: the first problem may not be the main one.
6. Report the pass as a table (resource, U, S, E, verdict) so gaps stay visible.

## Commands
First pass (the source labels this block group 2; `sudo dmesg -T` needs root, the rest are bounded counter reads):
- `sudo dmesg -T` - errors: machine checks, OOM, I/O.
- `mpstat -P ALL 1 5` - per-CPU utilization: 100 minus (%iowait + %steal + %idle).
- `vmstat 1 5`, `sar -q 1 5` - CPU saturation: `r` or runq-sz clearly above CPU count; memory `si`/`so`.
- `cat /proc/pressure/cpu`, `.../memory`, `.../io` - PSI `some` and `full`; compare short and long averages.
- `cat /sys/devices/system/cpu/online` - CPU errors: missing CPUs.
- `free -m`, `sar -B 1 5` - memory: `available`; `pgscank`/`pgscand` scanning.
- `iostat -xz 1 5`, `df -h`, `df -i` - disk busy, aqu-sz, await; capacity and inodes.
- `sar -n DEV,EDEV 1 5`, `nstat -saz` - NIC bytes against link speed, errors, retransmits.
Group 1:
- `cat /sys/fs/cgroup/CGROUP/cpu.stat` (read twice) - rising `throttled_usec` -> quota-limited. Also `memory.events`, `*.pressure`, `pids.current` against `pids.max`.
- `cat /sys/block/DEV/device/ioerr_cnt`, `cat /proc/sys/fs/file-nr`, `cat /proc/PID/limits` - disk errors, FD limits.
Group 2, each bounded:
- `runqlat 10 1` - run queue latency, the best CPU saturation metric. Hooks every wakeup; keep to 10 s.
- `runqlen -O 10 1` - run queue occupancy, 99 Hz sampling, negligible cost.
- `biolatency -Q -D 10 1` - per-disk latency histogram in kernel; prefer it to `biosnoop`.
- `timeout -s INT 10 tcpretrans` - retransmits.
- `perf stat -e cycles,instructions -a -- sleep 10` - IPC for interconnects; expect missing events in VMs.
Group 3, enables per-task scheduler statistics (off by default since 4.6): `sysctl -w kernel.sched_schedstats=1`, rollback `sysctl -w kernel.sched_schedstats=0`.

## Reading the results -> next step
- Non-zero error counter -> quick win; check whether it still increases while performance is bad.
- Any non-zero saturation -> quantify the wait in ms against request time.
- 100% utilization -> check saturation; a non-zero queue confirms a bottleneck -> `methods/drill-down`.
- High load, low CPU -> D-state tasks: `ps -eo state,pid,comm`, vmstat `b`, PSI io.
- High scheduler latency, low utilization -> cgroup quota or hypervisor: %steal, `cpu.stat` throttling.
- High %util, low await on NVMe or RAID -> parallel device, probably not saturated. `%util` is never a saturation metric.
- Sustained `pgscank` or any `pgscand` -> memory saturation; `drsnoop` for the stalled processes.
- Peak 80% at 1 to 5 min averages but users see latency -> resample at 1 s, check runqlat or PSI.
- One stripe disk at 100%, peers idle, no errors -> sloth disk; check per-disk latency maximums.
- Saturated resource found -> magnitude match is not an explanation; find why demand rose (`methods/workload-characterization`).
- Traps: load average is trend only; iowait is idle time; averages hide one hot CPU or device; distrust single-score detectors.

## Done when
- Every resource has U, S, E and a verdict, with unknowns listed as known unknowns.
- The evidence supports one of two fixes: reduce or change the applied load, or tune or upgrade the resource.
- A clean pass rules out resource bottlenecks. Hand off to workload characterization, latency or off-CPU analysis; for threads, `methods/tsa`.

## Go deeper
- Where USE sits in an investigation - order with triage, TSA, RED.
- First pass: what to check first - the first-pass cell table.
- Full procedure - block diagram, cells, report table.
- Linux checklist by resource - CPU, memory, storage, network, buses, software resources, cgroups.
- Interpreting results - observation to meaning table.
- Patterns and next steps - common patterns and confirmations.
- Traps - misleading metrics.
- Beyond triage - benchmarks, headroom, monitoring audit.
