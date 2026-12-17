# CPU: quick card
Condensed from `references/resources/cpu.md`. Open a section of the full file only when this card is not enough.

## When it applies
- CPUs look busy, load is high, or one CPU is pegged while others idle.
- A host or container is slow and you cannot tell whether CPU is the cause, or busy CPU has no process to blame.
- A faster instance did not help, or CPU cost per request changed after a deploy, kernel or instance change.

## First checks, in order
Get a number for the problem first (latency, runtime, throughput). High CPU alone is not a fault.
1. `cat /sys/devices/system/cpu/online` and `dmesg -T` (group 1): every CPU online, no errors or thermal throttling.
2. `uptime` (group 1): trend only, 1-minute against 15-minute.
3. `vmstat 1 5` (group 1): us+sy, `r` against CPU count, `st`. Skip the first line.
4. `mpstat -P ALL 1 5` (group 1): single hot CPU, imbalance, %irq or %soft on one CPU.
5. `pidstat 1 5` and `pidstat -t 1 5` (group 1): who uses CPU, user against system time.
6. `cat /proc/pressure/cpu` (group 1), then `runqlen -C 10 1` and `runqlat -m 10 1` (group 2): saturation.
7. CPU profile and flame graph (group 2): `profile -adf -F 99 10 > $D/out.folded` inside a private `D=$(mktemp -d)` dir, run as one command ending in `rm -r "$D"`. Look for wide plateaus; drop idle stacks.
8. `perf stat -e cycles,ref-cycles,instructions -a -- sleep 10` (group 2) and `timeout 15 turbostat --interval 5` (group 2): IPC and real clock.
9. Numbers do not add up: `timeout 10 execsnoop -t`, `hardirqs 10 1`, `softirqs 10 1` (group 2).
10. All clean: go to off-CPU, latency or lock analysis (`methods/off-cpu`, `resources/scheduler-and-locks`).

## How to read them
- Busy is us+sy; `wa` is idle time, `st` is steal. Compare `r` with the CPU count, not with zero.
- top/pidstat %CPU is summed across CPUs: 417 means about four busy CPUs. `ps` %CPU is lifetime average, not current.
- %iowait is a weak disk signal. Steady %steal means the fix is outside the guest.
- Load average counts D-state tasks too: trend only, no universal threshold.
- Run queue latency is the primary saturation metric. Healthy: mode in low microseconds, nearly all under 1 ms. A second mode in tens of ms: saturation, pinning, cgroup contention or scheduler problem. Tail into seconds: suspect a scheduler bug.
- cpudist mode at 4 to 15 ms: oversubscription. Slices in microseconds with millions of switches/s: switching overhead.
- PSI `some` on 2 CPUs: 3 busy threads read about 50, 4 or more about 100.
- IPC below about 0.2: stall-bound, a faster clock only adds stall cycles. 0.2 to 0.8: typical, stall-heavy. Above about 1: instruction-bound, profile and remove work. Calibrate locally; ignore CPI on CPUs below about 5% busy.
- `<not supported>` means hidden, not zero. Real clock is turbostat `Bzy_MHz`, not `cpu MHz`.
- 2-way SMT: sibling contention starts above roughly 50% busy.
- runqlat, runqslower, cpudist cost scales with switch rate (can exceed 10%): check vmstat `cs`, keep to about 10 s, filter by PID. Do not use strace (over 100x slowdown).

## Symptom -> next check
- CPUs busy, top shows no culprit -> `execsnoop`, `hardirqs`/`softirqs`, system-wide profile.
- Latency high, CPU utilization low -> steal, `cpu.stat` throttling, `runqlat`.
- One CPU hot, others idle -> its %irq/%soft, then `pidstat -t 1` for the hot thread. More CPUs will not help.
- High load, low CPU -> D-state tasks: vmstat `b`, `ps` state D, PSI io, `offcputime --state 2`.
- High %sys -> `syscount -d 10`, `syscount -P -d 10`; if syscalls do not explain it, profile kernel stacks.
- Faster CPUs did not help -> IPC, interconnect stalls, locks, false sharing.
- 100% CPU, no app frames in profile -> runtime internals; use a system profiler.
- Container slow -> read `cpu.stat` twice; rising `throttled_usec` means `cpu.max` binds.
- Throughput rises on fewer CPUs (`taskset`) -> lock contention; fix the lock, not the pinning.
- Broken stacks, `[unknown]`, hex frames -> see "Is the profile trustworthy?".

## What proves it
- Do not stop at "CPU bound": name the limit (clock, thread pool, cores, memory stalls or throttling).
- Blame a component from cumulative counters and a profile, not from a plausible theory.
- Profiles must have whole stacks, fresh JIT maps, idle removed; instruction-level claims need precise events.
- Compare equal hosts: same CPU model, LLC, clock rate, neighbor load. Record MHz for every benchmark.
- Changes are group 3, only after measuring: record current values first, and give the rollback (e.g. `sysctl -w kernel.numa_balancing=0`, rollback `sysctl -w kernel.numa_balancing=1`).

## Go deeper
- Utilization: what the counters really say - misread %CPU, per-CPU imbalance, user/sys ratios.
- Saturation: run queue latency first - runqlat tables, perf sched, PSI, load averages.
- Errors - offlined CPUs, machine checks, thermal throttling.
- Why the CPUs are busy: profiling - profile commands and flame graph reading.
- Hidden consumers: when per-process CPU does not add up - short-lived processes, interrupts, high %sys.
- Is "busy" CPU doing work? IPC, stalls and clock rate - IPC table, stall breakdown, clock traps.
- Kernel and platform costs on compute work - mitigations, clocksource, NUMA, THP.
- VMs and containers (CPU view only) - steal, no PMU, throttling decision.
- Time-varying CPU: slice before summarizing - bursts and heat maps.
- Experiments and changes (only after measuring) - group 3 tunables with rollbacks.
