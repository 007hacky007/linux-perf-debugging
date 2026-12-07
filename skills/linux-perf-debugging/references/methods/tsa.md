# Thread State Analysis (TSA)

## When to load this file
Load this file when one application, process or thread is slow and you need to know where its wall-clock time goes. Typical triggers include these. Request latency is high but CPU looks fine. A dashboard blames "time in the database" or "time in Ruby". A thread appears stuck or asleep. Load average is high while CPU is low. Or a USE sweep found nothing, and the question is now about one workload rather than one resource. ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html))

## What TSA is and where it fits
- TSA divides each thread's wall-clock time into a few OS states that do not overlap. You then investigate the largest states first. It is the thread-oriented counterpart of the resource-oriented USE method (see methods/use). ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([Brendan Gregg: Overview](https://www.brendangregg.com/overview.html))
- Systems Performance 2e names TSA as the author's first method for every issue. (Systems Performance 2e, ch. 5 Applications, 5.4.5)
- The coarsest split is on-CPU versus off-CPU, which `top` already shows. Follow it with CPU profiling or off-CPU analysis. (Systems Performance 2e, ch. 5 Applications, 5.4.5)
- The OS defines the states, not the application. TSA therefore works for any application, and the skill carries over between language stacks. ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=2364s), 00:39:24) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=1621s), 00:27:01) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=1619s), 00:26:59)
- Begin with questions: where do the threads block, and for how long? Then choose or write tools that answer them. Do not let the available tools set the questions. ([BPF Tools](https://www.brendangregg.com/Slides/IOVisor2017_bpftools.pdf)) ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=1536s), 00:25:36) ([The New Systems Performance](https://www.youtube.com/watch?v=P3SGzykDE4Q&t=870s), 00:14:30)
- Legacy (Solaris): Solaris offered a single per-thread microstate view (`prstat -mL`), which does not exist on current Linux. Linux never got an equivalent, so the breakdown has to be assembled from several sources, described below. ([Solaris Performance: Introduction](https://www.brendangregg.com/Slides/Sun2007_Solaris_Performance_Intro.pdf)) ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=2794s), 00:46:34) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=2392s), 00:39:52)
- The post states that these methodologies can be applied to any operating system. ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html))

## Check first: the five-minute TSA pass
1. **Choose the threads to study.** A "thread" here means any schedulable entity: a thread, task or process, in user space or in the kernel. ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
2. **Get the per-thread on-CPU versus off-CPU split.** Use `pidstat -t -u` or `top -H`. `pidstat -t -u` shows %usr and %system, plus %wait on newer sysstat versions. (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
3. **Read per-thread run-queue time** from `/proc/PID/task/TID/schedstat`. Read it twice and subtract the first read from the second. ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2204s), 00:36:44)
4. **Check memory.** Look at host swapping (`vmstat` si/so), free memory and memory limits. If Runnable or Anonymous Paging is above roughly 10% of thread time, deal with that first. ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) (Systems Performance 2e, ch. 5 Applications, 5.4.5)
5. **Confirm delay accounting is on** before you rely on `pidstat -d` iodelay or swap-in numbers. When it is off, the tools print zeros, not errors. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) (Systems Performance 2e, ch. 5 Applications, 5.4.5)
6. **Attribute the rest of the off-CPU time.** Use off-CPU stacks to assign it to disk, network, sleep, lock or idle. Then dig into the largest state that is not idle. (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([The TSA Method](https://www.brendangregg.com/tsamethod.html))

```sh
# group 1
pidstat -t -u -p PID 1 5
pidstat -d -p PID 1 5
pidstat -w -p PID 1 5
top -H -p PID -b -n 1
cat /proc/PID/task/TID/schedstat
cat /proc/PID/task/*/schedstat
cat /proc/PID/sched
cat /proc/PID/stat
cat /proc/PID/task/*/stat
cat /proc/PID/stack
ps -eLo pid,tid,stat,wchan:32,comm
vmstat 1 5
mpstat -P ALL 1 5
free -m
sar -B 1 5
sar -n DEV 1 5
cat /proc/pressure/cpu
cat /proc/pressure/memory
cat /proc/pressure/io
cat /sys/fs/cgroup/CGROUP/cpu.stat
cat /sys/fs/cgroup/CGROUP/cpu.max
cat /sys/fs/cgroup/CGROUP/memory.current
cat /sys/fs/cgroup/CGROUP/memory.max
taskset -cp PID
cat /proc/sys/kernel/task_delayacct
cat /proc/sys/kernel/sched_schedstats
```

**Reading schedstat.** The file has three fields: time on CPU in ns, time waiting on the run queue in ns, and the number of timeslices. The file exists only when the kernel is built with CONFIG_SCHED_INFO. ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E))

```text
$ cat /proc/PID/task/TID/schedstat      # read 1
48211930144 9120443871 183022
$ cat /proc/PID/task/TID/schedstat      # read 2, 10 s later
53190112009 13980551220 201447
delta on-CPU    = 4.98 s of 10 s  -> ~50% Executing
delta run-queue = 4.86 s of 10 s  -> ~49% Runnable  -> fix Runnable first
```

The schedstat delta covers only Executing and Runnable. It says nothing about the off-CPU states or about end-to-end request latency, so step 6 is still needed. Make sure the PID you read is the slow workload, not a competing process on the same host. ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill), skills/linux-performance-investigation/references/workflow.md)

**Optional zero step for a command you can rerun (lab check pending).** Run it under `time` or `/usr/bin/time`. Real time minus (user + sys) approximates the time spent off-CPU, which tells you which half of the state table to open first. In the community example, tar took 50.8 s real with 1.0 s user and 11.6 s sys, so about 38 s was blocked. This arithmetic holds only for single-threaded work, because with several threads user + sys can exceed real. ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill), references/tsa-linux.md)

```sh
# group 2
# Runs COMMAND once; time itself adds negligible overhead. Bounded at 600 s.
timeout 600 /usr/bin/time -v COMMAND
```

## State model
This file leads with the nine-state model from Systems Performance 2e. The third column gives the matching name in the older six-state model on Gregg's TSA page. The six-state model is enough for a first pass. (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2045s), 00:34:05)

| SP2e state | What it covers | Six-state name | Cheap clue (often host-wide) | Direct measurement |
|---|---|---|---|---|
| User | Running on a CPU in user mode | Executing | `pidstat` %usr | /proc/PID/stat, getrusage (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |
| Kernel | Running on a CPU in kernel mode | Executing | `pidstat` %system | /proc/PID/stat, getrusage (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |
| Runnable | Ready to run, waiting in the queue for a CPU | Runnable | `vmstat` r | /proc/PID/schedstat; `perf sched` and runqlat give more detail but cost more (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |
| Swapping | Ready, but stalled while anonymous memory is paged back in | Anonymous Paging | `vmstat` si/so | Delay accounting or tracing (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |
| Disk I/O | Waiting on block I/O, including data and text page faults | Sleeping | `pidstat -d` iodelay | iodelay (includes swap delay), iotop, biotop (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |
| Net I/O | Waiting on the network, excluding listen and accept | Sleeping | `sar -n DEV` | tcptop or the application's own instrumentation (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |
| Sleeping | Sleeps the thread chose to take | Sleeping | None | Trace syscalls:sys_enter_nanosleep (naptime.bt) (Systems Performance 2e, ch. 5 Applications, 5.4.5) |
| Lock | Blocked on a synchronization primitive that another thread holds | Lock | `perf top` (spin locks) | klockstat; pmlock.bt and pmheld.bt for pthread mutexes; mlock.bt and mheld.bt for kernel mutexes (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) |
| Idle | Waiting for new work, including listen and accept | Idle | None | Trace the application's own wait-for-work code paths (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) |

Notes on the model:
- Start with about six states and subdivide as the investigation goes on. Very fine breakdowns, such as waits per device, are hard to handle as a starting point. ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
- Subdivide only when needed. Executing can be split into User and System, or into stall cycles and productive cycles using PMCs. Sleeping can be split into Storage, Network and Other. ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
- Always keep uninterruptible (I/O) waits as a separate state. If they are merged into general sleep, disk waits disappear from view. ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html))
- The book maps Runnable, Sleep and Disk to the Linux codes R (TASK_RUNNING), S (TASK_INTERRUPTIBLE) and D (TASK_UNINTERRUPTIBLE). Linux has more states, such as stopped by a debugger, that the model leaves out. (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:07:10)
- The S state mixes locks, network waits and idle waits. To separate them, read the kernel stack at the point where the thread blocked. (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:07:23)
- Legacy (BSD): the 2017 BSD model does not apply to current Linux as is; its states map to Linux as follows. Suspended is the T state (SIGSTOP or ptrace). Interrupt wait is hardirq and softirq time plus the irq/N-name threads. Yield is a count of sched_yield calls. (not from Gregg's material: a note on later Linux changes, still to be confirmed) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=1758s), 00:29:18)
- Legacy (BSD): the BSD Swapped state does not apply to current Linux, which never swaps out a whole process. On Linux, look at swap-in delay, `vmstat` si/so and memory PSI instead. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=1718s), 00:28:38)

## Procedure
1. **Choose the target threads.** Candidates are worker pool threads, an event loop, a kernel thread, or the whole process if it has one thread. ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
2. **Measure every thread's time in each state over one shared interval.** Use counters first. Use tracing only for states the counters cannot separate. ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html)) (Systems Performance 2e, ch. 5 Applications, 5.4.5)
3. **Remove Runnable or Anonymous Paging first** when either is above about 10%. Both skew every other state. ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
4. **Rank the states from largest to smallest.** Skip Idle and use the per-state follow-up table below. ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2045s), 00:34:05)
5. **Bound the gain before you spend effort.** Estimate the most you can win by fixing each state (see the next section). (Systems Performance 2e, ch. 1 Introduction, 1.6) ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:02:11)
6. **Measure again after every fix.** Removing one state changes the shape of the whole breakdown. ([The TSA Method](https://www.brendangregg.com/tsamethod.html))

Why this order pays off:
- The latency states are Runnable, Paging, Sleeping and Lock. They often give the largest and easiest wins, because in principle each can be driven close to zero. ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
- Reducing any state other than Idle improves request latency and capacity at the same time. (Systems Performance 2e, ch. 5 Applications, 5.4.5)

## Bounding the speedup
- If a state takes time X out of a total T, eliminating it gives at most a T/(T-X) speedup. Use this bound to decide which state is worth chasing. (Systems Performance 2e, ch. 1 Introduction, 1.6)
- Example: a thread that spends 80% of its time waiting on a lock can get no more than 5x faster. ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:02:11)
- Example: a thread that is 90% Runnable has a ceiling near 10x, because the bound is roughly 1 / (1 - fraction). ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=2289s), 00:38:09)

## Going deeper on Linux: three ways to measure
Systems Performance 2e describes three approaches it uses on Linux: clue-based, off-CPU analysis, and direct measurement. (Systems Performance 2e, ch. 5 Applications, 5.4.5)

### 1. Clue-based (cheap)
- Start from the "Cheap clue" column of the state table. (Systems Performance 2e, ch. 5 Applications, 5.4.5)
- A host-wide clue only hints at a state. Use deeper tools to confirm that the application you care about is the one affected. (Systems Performance 2e, ch. 5 Applications, 5.4.5)
- `pidstat -w` separates voluntary from involuntary context switches. A high involuntary count suggests CPU contention. ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=2376s), 00:39:36) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=2375s), 00:39:35) ([Solaris Performance: Introduction](https://www.brendangregg.com/Slides/Sun2007_Solaris_Performance_Intro.pdf))
- PSI (/proc/pressure/*) gives the share of stalled time for the whole host or for a cgroup. On kernel 6.8, /proc/pressure holds only cpu, io and memory, nothing under /proc/self reports pressure, and a cgroup has a cpu.pressure file. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) The claim that PSI starts at kernel 4.20 was not checked. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Rough fallback: sample the R/S/D letter from /proc/PID/task/*/stat several times, or watch `top -H`. ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
- Read `vmstat` r against the CPU count: a run queue that stays above the number of CPUs points to host-wide CPU saturation (lab check pending). (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill), references/tsa-linux.md)
- Extra host-wide context for Swapping: `sar -W` for swap pages in and out, the pgscank and pgscand reclaim scan rates in `sar -B`, and OOM-kill lines in the kernel log (lab check pending). These are clues only; the per-task measurement stays swap-in delay from delay accounting. (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill), references/tsa-linux.md)

```sh
# group 1
# Extra host-wide clues (lab check pending); dmesg may need root where dmesg_restrict is set
sar -W 1 5
dmesg -T | grep -i -e oom -e killed
iostat -xz 1 5
ss -tip
```

### 2. Enable missing accounting (changes the system)
- On kernel 6.8, delay accounting is off by default (`kernel.task_delayacct` is 0), and the `kernel.task_delayacct` sysctl turns it on when set to 1. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) The 5.14 start version and the `delayacct` boot option were not tested. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- While it is off, pidstat iodelay shows 0 and iotop still prints its SWAPIN and IO columns, with no warning from either. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) The getdelays behaviour was not observed. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Some /proc/PID/sched fields are filled only after `kernel.sched_schedstats=1` is set. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Record the current values first with the group 1 commands `cat /proc/sys/kernel/task_delayacct` and `cat /proc/sys/kernel/sched_schedstats`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

```sh
# group 3
sysctl -w kernel.task_delayacct=1
sysctl -w kernel.sched_schedstats=1
# Rollback: write back the values you recorded beforehand, usually:
#   sysctl -w kernel.task_delayacct=0
#   sysctl -w kernel.sched_schedstats=0
```

Once enabled, delay accounting reports per-task delays for CPU, block I/O, swap-in, memory reclaim and thrashing. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

### 3. Off-CPU analysis and direct tracing (adds overhead)
- Off-CPU analysis covers every state except User and Kernel, Idle included. For the full method see methods/off-cpu, and for rendering see techniques/flame-graphs. (Systems Performance 2e, ch. 5 Applications, 5.4.5)
- The application does not choose to wait in Runnable or Paging. Those waits show up only in kernel stacks (preemption, the swap-in fault path), never in user stacks. ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
- Scheduler tracing can be costly on busy hosts, which may handle over 100k scheduler events per second. Keep runs short and limited to one PID, and measure the cost in a lab first. ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html)) (Systems Performance 2e, ch. 5 Applications, 5.4.2)
- Run `offcputime -h` before you use `--state`, because the option can vary between BCC versions. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Kernel 5.14 renamed task_struct->state to __state. Older BCC and bpftrace scripts that read thread state broke, so use current versions. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- `cpudist -O` gives a histogram of off-CPU durations for one PID, a quick view of how long the thread stays blocked before you read stacks (lab check pending). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill), references/tsa-linux.md)
- Follow each off-CPU stack to the resource it waits on: `io_schedule` frames lead to storage (`iostat -xz`, biotop), socket frames lead to the network (`ss`, tcplife, tcptop), and page-in frames lead to memory (lab check pending). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill), references/tsa-linux.md) (Systems Performance 2e, ch. 5 Applications, 5.4.5)
- In `perf sched timehist` output, the scheduling-delay column is per-event run-queue time and the wait-time column is time off-CPU before the wakeup (lab check pending). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill), references/tsa-linux.md)

Tool names and packaging differ by distro (see techniques/bcc-tools).

```sh
# group 2
# Off-CPU stacks (user and kernel by default), 30 s, one PID. Measure the cost first on busy hosts.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
offcputime -p PID 10
# Only TASK_UNINTERRUPTIBLE (state 2) waits: disk, NFS, some locks. Run -h first.
offcputime --state 2 -p PID 10
# Drop waits longer than 900 ms (probably idle)
offcputime -M 900000 -p PID 10
# Folded output for an off-CPU flame graph
offcputime -df -p PID 10 > $D/out.stacks
flamegraph.pl --color=io --countname=us < $D/out.stacks > $D/offcpu.svg
# Off-CPU duration histogram (lab check pending); traces scheduler events like offcputime, 10 s
cpudist -O -p PID 10 1
# TCP session lifespans for the PID (lab check pending); traces TCP state changes, 30 s
timeout 10 tcplife -p PID
rm -r "$D"  # copy the .svg out first if you want to keep it
```

```sh
# group 2
# Runnable detail. BPF summaries cost less than perf sched, which writes every event to a file.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
runqlat 10 1
runqlen 10 1
timeout 10 runqslower
perf sched record -o $D/perf.data -- sleep 5
perf sched timehist -i $D/perf.data
perf sched latency -i $D/perf.data
rm -r "$D"
```

```sh
# group 2
# Executing: 99 Hz CPU profile for 10 s, then IPC over 10 s
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -F 99 -g -p PID -- sleep 10
perf stat -e cycles,instructions -p PID -- sleep 10
# Kernel share: syscall counts and latency over 10 s
timeout 10 perf trace -s -p PID
timeout 10 syscount -L -p PID
rm -r "$D"
```

```sh
# group 2
# Lock and wakeup analysis. offwaketime costs more than offcputime because it also traces wakeups.
# pmlock and pmheld use uprobes and get expensive at high lock rates.
wakeuptime -p PID 10
offwaketime -f 10
timeout 10 klockstat
timeout 10 pmlock.bt PID
timeout 10 pmheld.bt PID
timeout 10 naptime.bt
```

```sh
# group 2
# Per-task delay accounting (needs kernel.task_delayacct=1), plus the interrupt and yield states
getdelays -d -p PID
hardirqs 10 1
softirqs 10 1
timeout 10 bpftrace -e 'tracepoint:syscalls:sys_enter_sched_yield { @[comm] = count(); }'
```

Sometimes the application appears completely asleep, with no I/O or events. Then find where its threads are parked with /proc/PID/stack (group 1), pstack or gdb. Debuggers stop the target while they run, so take care in production. (Systems Performance 2e, ch. 5 Applications, 5.4.5)

```sh
# group 2
# Pauses the target briefly while it collects stacks; avoid on latency-critical production processes
pstack PID
```

## Per-state follow-up
| Largest state | Question to answer | Next tools | Typical cause, remedy and pointers |
|---|---|---|---|
| Executing (User and Kernel) | Which code paths use the CPU, in user or kernel mode? | `pidstat -t -u`, then a CPU flame graph that includes user and kernel frames | Hot code; see techniques/flame-graphs and resources/cpu ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) (Systems Performance 2e, ch. 5 Applications, 5.4.5) |
| Executing, large Kernel share | Is the syscall rate driving it? | `syscount`, `perf trace -s` | Cut the syscall frequency or fix the hot kernel path ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2267s), 00:37:47) |
| Executing that may not be useful work | Is the thread spinning on locks or stalled on memory? | IPC from `perf stat` (PMCs); spin locks are visible in CPU profiles | See techniques/pmcs and resources/scheduler-and-locks ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) (Systems Performance 2e, ch. 5 Applications, 5.4.5) |
| Runnable | Is the CPU saturated, capped or pinned? | USE on CPUs, `mpstat`, cgroup `cpu.stat` and `cpu.max`, cloud caps, `taskset`; also read `cpu.max` in parent cgroups, which can cap a child (lab check pending) | Add CPUs, remove competing load, or fix the pinning ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=1842s), 00:30:42) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=1842s), 00:30:42) ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill), skills/linux-performance-investigation/SKILL.md) |
| Anonymous Paging / Swapping | Is memory short or limited? | `free`, `vmstat` si/so, `sar -B`, `memory.max`, memory PSI | Heap or cache larger than RAM, or settings carried over to a smaller instance; change the config, restart, measure again ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2279s), 00:37:59) |
| Sleeping / I/O (generic) | Which syscalls take the time, and which resource do they wait on? | Syscall latency and off-CPU stacks, then USE on that resource | I/O through mmap mappings makes no syscall, so look for page-ins in the stacks ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) (Systems Performance 2e, ch. 5 Applications, 5.4.5) |
| Disk I/O | Which files, I/O sizes and I/O types? | `pidstat -d`, iotop, biotop | See resources/disk-and-fs (Systems Performance 2e, ch. 5 Applications, 5.4.5) |
| Net I/O | Which remote hosts, protocols and throughput? | tcptop, `sar -n DEV` | See resources/network (Systems Performance 2e, ch. 5 Applications, 5.4.5) |
| Sleeping (voluntary) | Which code path sleeps, and for how long? | naptime.bt, user stacks from off-CPU analysis | Remove the sleeps or make them shorter (Systems Performance 2e, ch. 5 Applications, 5.4.5) |
| Lock | Which lock, who holds it, and why for so long? | Off-CPU stacks, `offwaketime`, klockstat, pmlock/pmheld | The holder may itself wait on another lock; heavy lock time can mean the thread pool is too large ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=1585s), 00:26:25) |
| Idle | Is the expected client load actually applied? | The client load applied | Check the client load before you treat Idle time as a problem ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |

## Separating Idle from real waiting
- The kernel cannot distinguish Idle from Sleeping or Lock. Waiting for a connection, a socket read, a condition variable or a timer all look like blocked time. ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2229s), 00:37:09)
- Read the off-CPU stacks and sort the waits into two groups: waits during a request, and waits for the next request. Doing this needs some knowledge of the application. ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
- A large part of Net I/O and Lock time is really idle. Examples are keep-alive socket reads and condition-variable waits for the next job. (Systems Performance 2e, ch. 5 Applications, 5.4.5)
- Idle is often the biggest state. Skip it and move on to the next ones. ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
- Three ways to cut idle noise from off-CPU data: zoom into the request handler (for MySQL, `do_command`), drop very long waits with `offcputime -M 900000`, or keep only TASK_UNINTERRUPTIBLE. (Systems Performance 2e, ch. 5 Applications, 5.4.2)
- When you rank consumers, leave out the idle thread and kernel daemons that sit in uninterruptible sleep or interrupt wait. ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html))

## Diagnostic patterns
| Symptom | Check | Conclusion |
|---|---|---|
| Threads about 50% Runnable while host CPU looks moderate | cgroup `cpu.stat` (nr_throttled versus nr_periods, throttled_usec), cloud cap | A CPU limit is throttling the app; raise the limit or cut demand (see environments/containers-cgroups) ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |
| High Runnable, possibly with threads bound to processors | CPU utilization and saturation, and any processor binding | CPU saturation or the binding may cause the run-queue wait; check both first ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |
| High Runnable with all CPUs saturated | Host-wide CPU consumers | The waiting thread is a victim; profile the largest consumers ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |
| Anonymous Paging above about 10% | si/so, available memory, memory limits | Fix the config, restart and measure again before anything else ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |
| Dashboard shows a large "time in component X" (database, Ruby, PHP) | Run TSA on the threads of X | Runnable time in X may really be another application or tenant stealing CPU; Anonymous Paging is often X's own misconfiguration ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2312s), 00:38:32) |
| Executing dominates | CPU flame graph | A large kernel share points to the syscall rate or kernel paths; wide spin or lock frames are contention that looks like CPU work ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |
| Sleeping dominates | Off-CPU stacks, syscall latency, USE on disk or network | Find the slow resource, and also check for mmap page-ins ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |
| Stacks show accept, epoll or a condition wait in an event loop | Is the thread between requests? | This is Idle; exclude it and check the real client load ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |
| Significant Lock time | futex or mutex paths in off-CPU stacks, waker stacks | Find the holder and the reason it kept the lock ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) (Systems Performance 2e, ch. 5 Applications, 5.4.5) |
| Mostly CPU, with some run-queue and some uninterruptible time (the `cksum` example) | Profile on-CPU first | Check saturation if run-queue time matters, and disk latency if uninterruptible time grows ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html)) |
| High load average but low CPU | List D-state tasks; `offcputime --state 2` | Usually disk, NFS or lock waits; idle kernel threads in D state can raise load without doing work ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html)) ([Brendan Gregg: Overview](https://www.brendangregg.com/overview.html)) |
| High `pidstat -d` iodelay | `vmstat` si/so | With no swapping, all of it is block I/O; characterize files, sizes and types (Systems Performance 2e, ch. 5 Applications, 5.4.5) |

**Tool sanity check.** Run `sleep 0.5` under your state tool. It should report about 500 ms of interruptible sleep. If it does not, the tool is putting time in the wrong states. ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html))

## Overhead rules
- Counter sources such as /proc schedstat, pidstat and vmstat are cheap, so always begin with them. (Systems Performance 2e, ch. 5 Applications, 5.4.5)
- Keep scheduler tracing brief and limited to one process. Prefer schedstat counters or BPF in-kernel summaries to recording every event. ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html)) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=2341s), 00:39:01)
- `perf sched` writes each scheduler event to a file, and the file grows fast. Limit captures to a few seconds. ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=1133s), 00:18:53)
- The older perf approach of dumping every scheduler event (over 1M events/s) was never workable in production. BPF in-kernel aggregation, available from 2016, made this kind of tracing practical. ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:20:26)
- `offwaketime` costs more than `offcputime`, because it traces wakeups in addition to blocking events. ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/))
- Tracing pthread locks with uprobes (pmlock, pmheld) is expensive when lock rates are high. CPU profiling costs almost nothing and still catches heavy spin contention. (Systems Performance 2e, ch. 5 Applications, 5.5.7)
- Avoid `strace -c` on production processes for syscall breakdowns; it is ptrace based and slows the target heavily, so prefer `perf trace -s` or `syscount` (lab check pending). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill), references/tsa-linux.md)

## Traps
- "Time in component" metrics measure elapsed time, so they include run-queue delay caused by other workloads. Check the thread states before you blame the component. ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2369s), 00:39:29)
- Counting Idle as latency points the investigation the wrong way. ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) (Systems Performance 2e, ch. 5 Applications, 5.4.5)
- Raw Linux R/S/D letters do not answer the question on their own. Classify the waits by stack. ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:07:10)
- Searching user stacks for Runnable or Paging time finds nothing, because those waits appear only in kernel stacks. ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
- Merging uninterruptible sleep into general sleep hides disk I/O waits. ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html))
- Two habits distort the breakdown: starting with too many states, and studying other states while large Runnable or Paging time is still present. ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
- Legacy (BSD): the FreeBSD state list in the 2017 post includes a Swapped state, which does not apply to current Linux, and USL was added after the talk. ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html))
- Ranking by total time without first removing idle threads and background daemons points at the wrong target. ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html))
- Off-CPU stacks without waker context are often inconclusive, for example for pipes, condition variables and mutexes. Follow up with wakeuptime or offwaketime. ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:10:04) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=2527s), 00:42:07)
- Delay accounting and some schedstat fields may be switched off. Confirm they are enabled before you believe a zero. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- `pidstat -d` iodelay counts clock ticks spent on block I/O plus swap delay. Rule out swapping before you attribute it to disk. (Systems Performance 2e, ch. 5 Applications, 5.4.5)
- Measure Swapping with swap-in delay from delay accounting or with tracing, and use `vmstat` si/so as the host clue. Per-process minor-fault counts are not a swap measure. (Systems Performance 2e, ch. 5 Applications, 5.4.5)

## Prepare a runbook in advance
For a team, write down three things for your OS: the state set, the tool that measures each state, and the tools that drill into each state. Publish the result as a short runbook. ([The TSA Method](https://www.brendangregg.com/tsamethod.html))

```text
TSA worksheet  host=HOST  pid=PID  tid=TID  interval=10s
state        seconds  pct   source                     next step
User                        pidstat %usr               CPU flame graph
Kernel                      pidstat %system            syscount / perf trace -s
Runnable                    schedstat field 2 delta    USE CPU, cpu.stat, taskset
Swapping                    delayacct swapin, si/so    memory limits, config
Disk I/O                    pidstat -d iodelay         biotop, USE disk
Net I/O                     off-CPU stacks             tcptop
Sleeping                    naptime.bt                 code path of sleeps
Lock                        off-CPU futex stacks       offwaketime, klockstat
Idle                        off-CPU accept/epoll/cv    check client load (skip)
largest non-idle: ____  bound: T/(T-X) = ____x
```

## Conflicts and changes
- **Where TSA sits among the methods.** SP2e (2020) calls TSA the author's first method for every issue, but the same chapter's ordered list places it after CPU profiling, off-CPU analysis, syscall analysis and USE. A 2013 talk puts it after the USE sweep, and a 2016 talk makes it the first breakdown for any application slowdown. No source explicitly corrects another. This file follows the book's 5.4.5 framing: run TSA early, alongside USE, when one application or thread is slow. (Systems Performance 2e, ch. 5 Applications, 5.4.5) (Systems Performance 2e, ch. 5 Applications, 5.4) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2045s), 00:34:05) ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:02:11)
- **State model.** Legacy (BSD): the 2017 BSD variant does not apply to current Linux; it uses a different set, eight states in the talk's tool and nine in the blog. The TSA page (last updated 02-Feb-2014) and a 2013 talk use six states, and SP2e (2020) uses nine. This file leads with the book's nine states, maps them to the six-state names, and keeps the TSA page's advice to start coarse. ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2112s), 00:35:12) (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html)) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=1758s), 00:29:18)
- **BSD state set, 2017 talk versus 2017 blog.** Legacy (BSD): this state set does not apply to current Linux. After the talk, Gregg added a separate uninterruptible-sleep column so that disk waits no longer hid inside general sleep. The newer blog version wins, and this file keeps I/O waits as their own state, on Linux the D state. ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=1758s), 00:29:18) ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html))
- **Delay accounting default.** SP2e (2020) relies on delay-accounting sources such as `pidstat -d` iodelay. This file keeps the book's sources and adds the enable step with a rollback. (Systems Performance 2e, ch. 5 Applications, 5.4.5) In the lab, iodelay was 0 with accounting off and 86 with it on, and the sysctl enable and rollback both worked. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) The 5.14 start version was not checked. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Thread-state field rename.** The book's BCC and bpftrace tooling is older than kernel 5.14. That kernel renamed task_struct->state to __state, which broke older scripts that read thread state (source undated). This file says to use current tool versions. (Systems Performance 2e, ch. 5 Applications, 5.4.5) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **offcputime state filter.** SP2e (2020) filters to TASK_UNINTERRUPTIBLE. Following the tool-usage rule, this file shows `--state 2` and says to run `-h` first. (Systems Performance 2e, ch. 5 Applications, 5.4.2)
- **Per-thread run-queue clue.** SP2e (2020) gives `vmstat` r as the host-wide Runnable clue and schedstat as the direct source. (Systems Performance 2e, ch. 5 Applications, 5.4.5) Newer sysstat also shows a per-thread %wait column, taken from schedstats, in `pidstat -t -u`. This file uses both and prefers per-thread data when it is available. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **perf sched cost.** A 2016 talk says the old perf workflow of dumping every scheduler event was never workable in production, while SP2e (2020) still lists `perf sched` as a detailed but costlier Runnable source. This file keeps `perf sched` for brief captures and tries schedstat and BPF summaries first. ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:20:26) (Systems Performance 2e, ch. 5 Applications, 5.4.5)
