# Scheduler and locks: quick card
Condensed from `references/resources/scheduler-and-locks.md`. Open a section of the full file only when this card is not enough.

## When it applies
- Threads runnable but not running, or latency CPU profiles do not explain; high load, `r` above CPU count, odd switch or migration rates.
- A container or VM slow while the host has idle CPU; some CPUs hot while others idle.
- Throughput falls as threads or CPUs are added; suspected futex, mutex, spin or kernel-lock contention, or a global lock.

## First checks, in order
Counters first; BPF only afterwards, to drill down.
1. `vmstat 1 5`, `sar -q 1 5` (group 1): `r` and runq-sz against CPU count, not zero. Skip the first line. `b` > 0 means D tasks.
2. `uptime` (group 1): 1-min against 15-min, a brief glance.
3. `mpstat -P ALL 1 5` (group 1): one hot CPU (%usr/%sys or %irq/%soft); `%steal` in a guest.
4. `pidstat -w 1 5`, `sar -w 1 5` (group 1): `nvcswch/s` involuntary, `cswch/s` voluntary; compare with this host's baseline.
5. `cat /proc/pressure/cpu`, `cat /proc/PID/task/TID/schedstat` twice (group 1): PSI `some`; schedstat field 2 growing = waiting for a CPU.
6. `cat /sys/fs/cgroup/CGROUP/cpu.stat`, `cat /sys/fs/cgroup/CGROUP/cpu.max` (group 1): `nr_throttled`, `throttled_usec` rising = quota adds latency.
7. `perf stat -e context-switches,cpu-migrations -a -- sleep 5` (group 2, counting, low): event rate before tracing.
8. `runqlen 10 1` (group 2, 99 Hz, negligible), then `runqlat -m 10 1` (group 2, measurable above 100k switches/s).
In a container, mpstat and `/proc/stat` tools show the host: use the cgroup files.

## How to read them
- Thread time = on-CPU, runnable (scheduler delay), blocked. Only scheduler delay is CPU contention. Runnable over about 10% of thread time: remove it first.
- Bound the gain with 1/(1 - fraction): 80% blocked on a lock -> up to 5x.
- runqlat mode in single- or double-digit us with a thin tail = healthy. Second mode in 16-65 ms = saturation, pinning, share contention or scheduler problem. Tail into seconds with CPU headroom = scheduler problem.
- Never average the histogram; compare with an idle baseline of the same host. 1 s data can miss stalls of hundreds of ms.
- cpudist slices of a few us with high switch rates = switch overhead. Mode at 4-15 ms = full quanta; confirm oversubscription with runqlat.
- runqlen excludes the running task: 1 already means a waiter.
- Throttled time over `nr_throttled` = mean stall per throttle. Usage at the cap is not proof.
- Cost: under ~10k events/s negligible, ~100k-1M measurable. runqlat, runqslower, cpudist, offcputime can exceed 10% on very busy hosts.
- Off-CPU towers: `do_futex` = user lock waits, preemption = run-queue latency, nanosleep = sleeps, pipe or socket reads = another party. Idle pool threads dominate totals.
- Kernel spin: `%sys` with `native_queued_spin_lock_slowpath` under `_raw_spin_lock*`, or `osq_lock`. Parent frames name the lock.

## Symptom -> next check
- CPU-bound app on mostly idle host -> quota or cpuset: `cpu.stat` deltas, `runqlat --pidnss -m 10 1`.
- High load, low CPU -> D-state waits or short-lived processes: `offcputime -K --state 2 -f 10`, execsnoop.
- One CPU hot in %usr/%sys -> `perf record -o $D/perf.data -C N -F 99 -g -- sleep 10` (private `D=$(mktemp -d)`). In %irq/%soft -> `/proc/interrupts`, `/proc/softirqs`, IRQ affinity.
- Throttling and involuntary switches both flat -> not CPU-limited: app or off-CPU. Involuntary switches rising, host idle -> interrupts or similar preempt.
- No idle CPU, busy neighbors -> share contention: ms mode in `runqlat --pidnss`.
- Futex-heavy off-CPU -> rule out idle pool waits, then `funccount -d 1 'c:pthread_mutex_*lock'`, `timeout -s INT 10 pmlock.bt PID`, `timeout -s INT 10 pmheld.bt PID`.
- D stacks with `rwsem_down_read_failed`, `mutex_lock`, `down()` -> kernel lock: `klockstat -p PID -s 5 -d 10`.
- FS latency high, disks idle -> FS lock waits (`xfs_buf_lock`, inode rwsem, jbd2).
- Negative scaling -> pin to fewer CPUs as an experiment: `taskset -cp 0 PID` (group 3, rollback `taskset -cp ORIGLIST PID`). Fix the lock, do not ship the pinning.

## What proves it
- Separate scheduler delay from blocked time: on busy hosts off-CPU totals include run-queue latency.
- Futex counts or `__schedule` frames are not proof: split voluntary from involuntary, then time the waits. The kernel cannot tell Idle from Lock.
- Each hot lock: find the holder and why it holds long. Held about 90-100% of each interval = serialization. Express lock wait as a share of transaction time.
- A blocked stack shows where, not what released it: add waker stacks (`offwaketime -f -p PID 10`).
- `perf sched replay` is not evidence.
- Group 3 on a canary, measured before and after, each with rollback: `sysctl -w kernel.sched_schedstats=1` (rollback: set back to 0), `renice -n 19 -p PID` (rollback `renice -n ORIGNICE -p PID`).

## Go deeper
- 1. Check first: cheap counters - signal table.
- 2. Frame the time by thread state - TSA states.
- 3. Budget overhead before tracing - cost table.
- 4. Quantify CPU saturation: run-queue latency - histogram shapes.
- 5. Quotas, shares and steal - reverse diagnosis.
- 6. Imbalance, affinity, migrations, cross calls - hot CPUs, IPIs.
- 7. perf sched: every event, analyzed offline - per-event detail.
- 8. Why threads leave the CPU: switch stacks, off-CPU, wakeups - wakers.
- 9. Lock analysis - kernel, pthread, global locks.
- 10. Kernel latency sources: IRQs and preemption off - ftrace.
- 11. Tuning and experiments - group 3 with rollback.
- 12. Diagnostic patterns - symptom table.
- 13. Traps - misreadings.
