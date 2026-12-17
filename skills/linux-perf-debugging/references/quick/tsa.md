# TSA method: quick card

Condensed from `references/methods/tsa.md`. Open a section of the full file only when this card is not enough.

## When it applies
- One application, process or thread is slow and you need to know where its wall-clock time goes.
- Latency is high but CPU looks fine, a dashboard blames "time in component X", a thread looks stuck, or load is high while CPU is low.
- A USE sweep found nothing and the question is now about one workload, not one resource.

## Steps, in order
1. Choose the threads: worker pool, event loop, kernel thread, or the whole process if single-threaded. Make sure it is the slow workload, not a competitor.
2. Get the per-thread on-CPU versus off-CPU split (`pidstat -t -u`, `top -H`).
3. Read per-thread run-queue time from `schedstat` twice and subtract. Fields: on-CPU ns, run-queue ns, timeslices.
4. Check memory: swapping, free memory, limits. Runnable or Anonymous Paging above about 10% -> fix that first; both skew every other state.
5. Confirm delay accounting is on before trusting `pidstat -d` iodelay or swap-in numbers. When off, tools print zeros, not errors.
6. Attribute the remaining off-CPU time with off-CPU stacks: disk, network, sleep, lock or idle. Rank states largest first, skip Idle.
7. Bound the gain: removing time X of total T gives at most T/(T-X). Measure again after every fix.

States (start with about six; keep uninterruptible I/O waits separate): User, Kernel (Executing), Runnable, Swapping (Anonymous Paging), Disk I/O, Net I/O, Sleeping, Lock, Idle.

## Commands
Group 1, counters first:
- `pidstat -t -u -p PID 1 5` - per-thread %usr, %system, %wait.
- `pidstat -d -p PID 1 5` - iodelay (needs delay accounting). `pidstat -w -p PID 1 5` - high involuntary switches suggest CPU contention.
- `cat /proc/PID/task/TID/schedstat` (twice) - Executing and Runnable only.
- `ps -eLo pid,tid,stat,wchan:32,comm`, `cat /proc/PID/stack` - R/S/D state and where threads are parked.
- `vmstat 1 5`, `cat /proc/pressure/cpu` (also memory, io) - host clues: `r`, si/so, stall share.
- `cat /sys/fs/cgroup/CGROUP/cpu.stat`, `cpu.max`, `taskset -cp PID` - CPU limits and pinning.
- `cat /proc/sys/kernel/task_delayacct`, `cat /proc/sys/kernel/sched_schedstats` - record current values first.
Group 3, enables missing accounting: `sysctl -w kernel.task_delayacct=1`, `sysctl -w kernel.sched_schedstats=1`. Rollback: write back the recorded values, usually `sysctl -w kernel.task_delayacct=0` and `sysctl -w kernel.sched_schedstats=0`.
Group 2, one PID, short runs (scheduler tracing can be costly on busy hosts; run `offcputime -h` before `--state`):
- `offcputime -p PID 10` - off-CPU stacks, user and kernel.
- `offcputime --state 2 -p PID 10` - only uninterruptible waits: disk, NFS, some locks.
- `offcputime -M 900000 -p PID 10` - drops waits over 900 ms (probably idle).
- `offcputime -df -p PID 10 > $D/out.stacks` - folded stacks for a flame graph, inside a private `D=$(mktemp -d)` dir, run as one command ending in `rm -r "$D"`.
- `runqlat 10 1`, `timeout 10 runqslower` - Runnable detail; BPF summaries cost less than `perf sched`.
- `timeout 10 perf trace -s -p PID`, `timeout 10 syscount -L -p PID` - Kernel share: syscall counts and latency. Avoid `strace -c` in production.
- `wakeuptime -p PID 10`, `timeout 10 klockstat` - Lock: who wakes the thread, kernel locks. `offwaketime` costs more than `offcputime`.

## Reading the results -> next step
- Executing dominates -> CPU flame graph with user and kernel frames. Large kernel share -> syscall rate (`syscount`). Possibly not useful work -> IPC from `perf stat`.
- Threads about 50% Runnable, host CPU moderate -> cgroup `cpu.stat` throttling or cloud cap; raise the limit or cut demand.
- Runnable with all CPUs saturated -> the thread is a victim; profile the largest consumers.
- Anonymous Paging above about 10% -> fix the config, restart, measure again before anything else.
- High iodelay -> check si/so first; with no swapping it is all block I/O (`resources/disk-and-fs`).
- Sleeping dominates -> off-CPU stacks, syscall latency, USE on that resource; check for mmap page-ins.
- Lock time -> futex paths in off-CPU stacks plus waker stacks; find the holder and why it held the lock.
- Stacks show accept, epoll or a condition wait between requests -> Idle; exclude it and check the real client load.
- High load, low CPU -> list D-state tasks, `offcputime --state 2`.
- Traps: "time in component" includes run-queue delay from others. Runnable and Paging show only in kernel stacks. Off-CPU stacks without waker context are often inconclusive. A zero may mean accounting is off.

## Done when
- The largest non-idle state is named with seconds, percent, source and its bound T/(T-X), as in the worksheet.
- Idle is separated from real waiting, and you measured again after each fix.
- Hand off: Executing -> `resources/cpu`, `techniques/flame-graphs`; off-CPU states -> `methods/off-cpu`; Runnable or a waited-on resource -> `methods/use` on it.

## Go deeper
- Check first: the five-minute TSA pass - schedstat example, `time` zero step.
- State model - nine states, six-state names, cheap clues.
- Procedure - order and why it pays off.
- Bounding the speedup - worked bounds.
- Going deeper on Linux: three ways to measure - clues, accounting, tracing commands.
- Per-state follow-up - question and tools per state.
- Separating Idle from real waiting - cutting idle noise.
- Diagnostic patterns - symptom, check, conclusion.
- Overhead rules - before scheduler or lock tracing.
- Traps - misreadings.
- Prepare a runbook in advance - TSA worksheet.
