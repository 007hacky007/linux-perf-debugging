# Off-CPU analysis

## When to load this file
Read this file when a process, request or command is slow while CPUs sit mostly idle, when wall-clock time is much larger than CPU time, or when a CPU flame graph looks normal but latency is still bad. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([DTracing vim Latency](https://www.brendangregg.com/blog/2006-11-04/dtracing-vim-latency.html))

It also applies when load average is high with low CPU utilization, when FlameScope shows white gaps where every CPU went idle at once, or when thread state analysis says sleep, I/O or lock time dominates. (BPF Performance Tools, ch. 14 Kernel, 14.4.2) ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2506s), 00:41:46) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=1538s), 00:25:38)

It also covers the case where you know where a thread blocks but need to learn what it waited for and who woke it. ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html))

## Where off-CPU analysis fits
- Off-CPU analysis measures the time threads spend switched out, not running, and attributes it to the user and kernel stack at the block. That time covers I/O, locks, timers and sleeps, paging, run-queue waits after preemption, and page faults with no syscall involved; device interrupts also take a thread off-CPU. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html)) (BPF Performance Tools, ch. 6 CPUs, 6.3.9) (Systems Performance 2e, appendix D Solutions to Selected Exercises)
- It is the other half of CPU profiling. Running stacks plus blocked stacks explain all thread time, and Gregg says the pair resolves most issues. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=4591s), 01:16:31) ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=1454s), 00:24:14) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1389s), 00:23:09)
- As a named method: profile per-thread blocked time with stacks, coalesce identical stacks, then study them from the largest total down. The Stack Profile Method collects on-CPU and off-CPU stacks together and reads them bottom-up. ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([USENIX LISA 2012: Performance Analysis Methodology](https://www.brendangregg.com/blog/2012-12-13/usenix-lisa-2012-performance-analysis-methodology.html))
- Order: take the CPU profile first and stop if it explains the problem, since off-CPU tracing costs more than sampling. For applications the sequence is CPU profiling, off-CPU analysis, syscall analysis, then USE, TSA and lock analysis. The website's default sequence is problem statement, workload characterization, USE, CPU profile, then off-CPU analysis. ([Hot/Cold Flame Graphs](https://www.brendangregg.com/FlameGraphs/hotcoldflamegraphs.html)) (Systems Performance 2e, ch. 5 Applications, 5.4) (BPF Performance Tools, ch. 13 Applications, 13.1.4) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
- In Fast by Friday, off-CPU flame graphs sit on Wednesday next to CPU flame graphs, and they assume stack walking was already working before the week began. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1379s), 00:22:59) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1441s), 00:24:01) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=730s), 00:12:10)
- In thread state analysis, off-CPU analysis covers all states except User and Kernel: Runnable, Swapping, Disk, Net, Sleeping, Lock and Idle. Linux task states (R, S, D) cannot separate these, so infer the real state from the blocking stack (see methods/tsa). (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:07:10) ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
- Off-CPU stacks also narrow what to trace next: out of thousands of candidate functions, stacks taken during slow requests point at the few worth timing. ([Breaking Down MySQL/Percona Query Latency with DTrace 5](https://www.youtube.com/watch?v=SftdlDkSP7o&t=768s), 00:12:48)

## Step 1: Confirm the time is off-CPU (cheap checks)
Before starting any tracer, settle whether the time is spent running or waiting. Busy CPUs call for a CPU flame graph; otherwise continue here. This one split avoids guessing disk, then network, then locks in turn. ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=2004s), 00:33:24)

```sh
# group 2
vmstat 1 5
pidstat -u -w -p PID 1 5
ps -L -o tid,stat,wchan:32,comm -p PID
cat /proc/PID/schedstat
sudo cat /proc/PID/task/TID/stack
cat /proc/pressure/cpu
cat /proc/pressure/io
```

```sh
# group 2
# Runs the workload once. No tracing overhead; CMD does its normal work.
time CMD
```

| Check | What it means | Next step |
|---|---|---|
| `time`: real much larger than user+sys | The difference approximates time spent blocked | Capture off-CPU stacks (Step 3) (Systems Performance 2e, ch. 6 CPUs, 6.6.8) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) |
| `vmstat` mostly idle, task low in `pidstat -u` | The task waits rather than computes | Capture off-CPU stacks ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html)) ([USENIX LISA 2012: Performance Analysis Methodology](https://www.brendangregg.com/blog/2012-12-13/usenix-lisa-2012-performance-analysis-methodology.html)) |
| `vmstat` `b` high, high load with low CPU | D-state tasks are counted in Linux load | `offcputime --state 2` (see "D state and load averages") ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) (BPF Performance Tools, ch. 14 Kernel, 14.4.2) |
| High `nvcswch/s` in `pidstat -w`, or high `vmstat` `r` | Involuntary switches signal CPU contention, not blocking | Check run-queue latency first (see resources/scheduler-and-locks) (Systems Performance 2e, appendix D Solutions to Selected Exercises) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=2375s), 00:39:35) |
| High `cswch/s` in `pidstat -w` | Voluntary switches from I/O, locks or yields | Capture off-CPU stacks (Systems Performance 2e, appendix D Solutions to Selected Exercises) |
| `/proc/PID/schedstat` field 2 rising between reads | Field 2 is run-queue wait in ns, field 1 is on-CPU ns | Diff two reads; a big field 2 delta means CPU saturation ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E)) |
| `wchan` or `/proc/.../stack` names a wait function | Kernel hint only, missing the application context | Capture user plus kernel stacks ([FreeBSD Off-CPU Flame Graphs](https://www.brendangregg.com/blog/2015-03-12/freebsd-offcpu-flame-graphs.html)) (Systems Performance 2e, ch. 5 Applications, 5.4.5) |
| CPU flame graph shows over about 1% in `ext4`/`xfs`/`blk`/`tcp`/`utex`/`alloc` frames | CPU on those paths is a lower bound; blocked time there is probably far larger | Size it with `offcputime` (Systems Performance 2e, ch. 5 Applications, 5.4.1) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=2691s), 00:44:51) |

- Reference points: vim startup ran about 14 s elapsed on roughly 26 ms of CPU, and one slow MySQL query took 283 ms with about 0 ms on-CPU. ([DTracing vim Latency](https://www.brendangregg.com/blog/2006-11-04/dtracing-vim-latency.html)) ([MySQL Query Latency with the DTrace pid Provider](https://www.brendangregg.com/blog/2011-03-14/mysql-query-latency-dtrace.html))
- For each request, off-CPU time is request time minus CPU time. CPU close to the total means code or query work; CPU near zero means I/O, locks or network. Gregg kept this first split under 5 minutes. ([Breaking Down MySQL/Percona Query Latency With DTrace](https://www.brendangregg.com/Slides/Percona_DTrace.pdf)) ([MySQL Query Latency with the DTrace pid Provider](https://www.brendangregg.com/blog/2011-03-14/mysql-query-latency-dtrace.html))
- Legacy (DTrace): per-operation CPU time came from vtimestamp, which current Linux does not have. ([Breaking Down MySQL/Percona Query Latency With DTrace](https://www.brendangregg.com/Slides/Percona_DTrace.pdf)) On Linux, bpftrace with BTF can read `curtask->se.sum_exec_runtime`, and field 1 of `/proc/PID/task/TID/schedstat` gives the same kind of number. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Whether both update only at ticks and switches, making short intervals rough, was not tested. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Legacy (BSD): on FreeBSD, the KSTACK column of `procstat -ka` shows a kernel stack running from the leaf frame back to its origin. ([FreeBSD Off-CPU Flame Graphs](https://www.brendangregg.com/blog/2015-03-12/freebsd-offcpu-flame-graphs.html)) On Linux, `/proc/PID/task/TID/stack` is the corresponding listing, and it also puts the leaf frame first. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- PSI files in `/proc/pressure` (kernel 4.20 onward) give system or cgroup stall time, useful as a coarse cross-check. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- For an intermittent pause, classify it as on-CPU or off-CPU first; if off-CPU, trace switch-out and switch-in to separate I/O, lock and run-queue waits. ([part 1 (part 2)](https://www.youtube.com/watch?v=mwL_WXeH2IU&t=1713s), 00:28:33)
- Trap: a JVM thread marked RUNNABLE is not necessarily on a CPU. One profiler showed epollWait as hot while mpstat reported 100% idle, and methods such as socketRead0 also block while staying RUNNABLE; confirm kernel state (R or S) first. ([Java CPU Sampling Using hprof](https://www.brendangregg.com/blog/2014-06-09/java-cpu-sampling-using-hprof.html)) ([Java Performance Analysis on Linux with Flame Graphs](https://www.brendangregg.com/Slides/JavaOne2016_JavaFlameGraphs.pdf))
- Runtimes that schedule their own user-level threads hide those waits from the kernel scheduler, so trace the runtime's scheduler instead. ([part 1 (part 2)](https://www.youtube.com/watch?v=mwL_WXeH2IU&t=1793s), 00:29:53)

## Step 2: Make stacks walkable
Repair stack walking before any capture, or user frames turn into `[unknown]` or hex and towers break off at libc. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html))

- libc matters most because almost every blocking path goes through pthread, futex and read/write wrappers; without libc frame pointers the graph fills with orphaned libc frames. ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=1660s), 00:27:40) (BPF Performance Tools, ch. 6 CPUs, 6.3.9)
- Fedora, Ubuntu 24.04 and Arch now compile with frame pointers by default at usually under 1% cost, but the app or runtime may still drop them, so check every layer. ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html))
- Remedies: build your own code with `-fno-omit-frame-pointer`, trace the app functions that call into libc, or switch stack walker. (BPF Performance Tools, ch. 13 Applications, 13.2.9) (Systems Performance 2e, ch. 5 Applications, 5.6.2)
- Java: start with `-XX:+PreserveFramePointer` (JDK 8u60+), regenerate the perf map (for example `jmaps`) just before `offcputime -fp PID`, and render with `--color=java --bgcolor=blue --countname=us`. (BPF Performance Tools, ch. 12 Languages, 12.3.8) ([Java Mixed-Mode Flame Graphs at Netflix, JavaOne 2015](https://www.brendangregg.com/blog/2015-11-06/java-mixed-mode-flame-graphs.html))
- User frames that show only hex addresses come from a stripped binary; install symbols. ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=2249s), 00:37:29) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=2252s), 00:37:32)

```sh
# group 2
# Read-only, but disassembly costs CPU; the libc path differs by distro.
objdump -d /lib/x86_64-linux-gnu/libc.so.6 | head -n 400
```
- Functions that keep frame pointers open with `push %rbp; mov %rsp,%rbp`; if most lack that prologue, libc was compiled without them. ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html))

```sh
# group 3
# Raise the stack depth limit only when stacks stop at a fixed depth (old default 127 or 128).
sysctl kernel.perf_event_max_stack
sysctl -w kernel.perf_event_max_stack=1024
# rollback: restore the value printed by the first command, for example:
sysctl -w kernel.perf_event_max_stack=127
```
- A Netflix microservice had stacks over 1000 frames deep (over 3000 without inlining) against an old limit of 128, but a deeper limit makes every walk costlier, so raise it only when truncation is visible. ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) ([BPF observability tools update](https://www.youtube.com/watch?v=R3g9BdbfwnE&t=618s), 00:10:18)

## Step 3: Estimate cost, then capture off-CPU stacks
### Estimate the cost first
- Cost tracks the context-switch rate (`vmstat` `cs`). Multiply events per second by cost per event: 1M switches/s over 10 CPUs at about 1 us each is roughly 10% CPU. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) (BPF Performance Tools, ch. 6 CPUs, 6.3.3) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=3089s), 00:51:29)
- Under roughly 100k events/s counts as low frequency on current hardware, and many production hosts sit at 20-50k cs/s. (Systems Performance 2e, ch. 15 BPF, 15.2.5) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
- Expect real cost: `offcputime` can pass 10% on busy systems, and a measured MySQL host (8 CPUs, about 102k cs/s) lost about 6% throughput, 13% for the first second. (BPF Performance Tools, ch. 6 CPUs, 6.3.9) (Systems Performance 2e, ch. 5 Applications, 5.4.2) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
- Deep stacks (100+ frames rather than 20-40) make each walk dearer, and the tracer can end up tracing its own activity, so keep runs short and filtered. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
- Rollout: begin with a very short trace (about 0.1 s), then lengthen it while watching system CPU, request rate and latency, with extra care where `cs` is high. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
- Cut cost by filtering to one PID (`-p`) or thread (`-t TID`), limiting runs to about 10-30 s, and keeping aggregation in the kernel. (Systems Performance 2e, ch. 5 Applications, 5.4.2) ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html)) ([BPF observability tools update](https://www.youtube.com/watch?v=R3g9BdbfwnE&t=1535s), 00:25:35)
- To measure the tool's own impact, compare throughput or latency with it running and stopped. ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=2560s), 00:42:40)

### How the tracer works
1. On switch-out, save a timestamp for the departing thread. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:07:23)
2. On switch-in, compute the blocked interval and grab user and kernel stacks; this is valid because a sleeping thread's stack stays the same. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([Breaking Down MySQL/Percona Query Latency with DTrace 5](https://www.youtube.com/watch?v=SftdlDkSP7o&t=822s), 00:13:42)
3. Add the interval to a kernel map keyed by pid, comm and stacks, so only the summary crosses to user space. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([eBPF: Fueling New Flame Graphs & more • Brendan Gregg • YOW! 2022](https://www.youtube.com/watch?v=HKQR7wVapgk&t=1349s), 00:22:29)
- The scheduler probe sees every block, including ones nobody would think to instrument; hooking suspect app functions misses sites, and tracing all functions distorts the workload. Capture needs no application knowledge, but reading the stacks takes knowledge of both the application and the kernel. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))

### Capture
Packages: Debian and Ubuntu name the BCC tools with a `-bpfcc` suffix (for example `offcputime-bpfcc`). (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Some distros ship libbpf-tools (CO-RE) binaries instead of the Python tools, so check what is installed. (not from Gregg's material: a note on later Linux changes, still to be confirmed) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=482s), 00:08:02)

```sh
# group 2
# Overhead follows the context-switch rate: a few percent typical, over 10% possible on busy hosts.
# Short kernel-stack run first, then user+kernel folded output.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
offcputime -K -p PID 1
offcputime -K -p PID 10
offcputime -df -p PID 10 > $D/out.stacks
flamegraph.pl --color=io --title="Off-CPU Time Flame Graph" --countname=us < $D/out.stacks > $D/offcpu.svg
rm -r "$D"  # copy the .svg out first if you want to keep it
```

| Option | Meaning |
|---|---|
| `-p PID` / `-t TID` | One process / one thread ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) |
| `-u` / `-k` | User threads only / kernel threads only in current bcc; older versions differ, check `--help` (BPF Performance Tools, ch. 6 CPUs, 6.3.9) |
| `-U` / `-K` | Keep user stacks only / kernel stacks only ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) (BPF Performance Tools, ch. 6 CPUs, 6.3.9) |
| `-f` | Folded output, one stack per line ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) (BPF Performance Tools, ch. 6 CPUs, 6.3.9) |
| `-d` | Adds a `-` frame between kernel and user parts ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html)) |
| `-m US` / `-M US` | Minimum / maximum block time in microseconds; minimum defaults to 1 us (Systems Performance 2e, ch. 5 Applications, 5.5.3) |
| `--state N` | Previous task state filter: 0 running (preempted), 1 interruptible, 2 uninterruptible ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) (BPF Performance Tools, ch. 14 Kernel, 14.4.2) |
| trailing number | Duration in seconds ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) |

- Text mode prints each stack with process name, PID and summed blocked microseconds, largest last; real hosts can emit 200k+ lines, so render a flame graph rather than reading text. (BPF Performance Tools, ch. 14 Kernel, 14.4.2) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) (Systems Performance 2e, ch. 5 Applications, 5.5.3)
- Give off-CPU graphs their own look (`--color=io`, or `--bgcolors=blue`) so nobody confuses them with CPU graphs. (BPF Performance Tools, ch. 6 CPUs, 6.3.9) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=1862s), 00:31:02) ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html))
- When the problem reproduces, launch the workload under the tracer; attaching to an already blocked process loses the stack that started the block. ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html))
- Event tracing cannot see a thread that stays asleep for the entire window; add periodic stack sampling if you suspect one. ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=2210s), 00:36:50)

Rough shape of one folded line from `-df`, frames shortened, with the trailing count in microseconds: ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html))
```text
mysqld;start_thread;...;do_command;...;fsync;-;entry_SYSCALL_64;...;jbd2_log_wait_commit;schedule 2873410
```

## Step 4: Remove idle waits and preemption
Threads waiting for work dominate off-CPU profiles and tuning them gains nothing, so isolate waits that happen inside requests. (BPF Performance Tools, ch. 6 CPUs, 6.3.9) (Systems Performance 2e, ch. 5 Applications, 5.4.2) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))

```sh
# group 2
# Same overhead class as offcputime above; keep runs short and filtered.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
offcputime -df -p PID --state 2 10 > $D/dstate.stacks
offcputime -df -M 900000 -p PID 10 > $D/noidle.stacks
offcputime -p PID -m 10000 10
grep APPFUNC $D/out.stacks | flamegraph.pl --color=io --countname=us > $D/request.svg
rm -r "$D"  # copy the .svg out first if you want to keep it
```

Filters, roughly best first:
1. Grep folded output for the request entry function, or zoom into its tower: `do_command` for MySQL, the game tick function (found via the CPU graph) in the Minecraft demo. You must know the name. (Systems Performance 2e, ch. 5 Applications, 5.4.2) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=1947s), 00:32:27)
2. `--state 2` keeps uninterruptible blocking during real work; it catches much of what matters but drops interruptible lock and network waits. (BPF Performance Tools, ch. 14 Kernel, 14.4.2) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
3. Discard very long waits with `-M`; `-M 900000` removes waits of 900 ms or more, which are mostly idle loops. (Systems Performance 2e, ch. 5 Applications, 5.5.3)
4. Apply a threshold: trace only slow requests, as one talk did with queries slower than 10 ms. ([Breaking Down MySQL/Percona Query Latency with DTrace 5](https://www.youtube.com/watch?v=SftdlDkSP7o&t=788s), 00:13:08) Or keep only waits above a minimum with `-m`; if many tiny sleeps exist they show as scheduler CPU in the CPU profile, so drop the threshold then. (Systems Performance 2e, ch. 5 Applications, 5.4.2)
5. Gate capture on a per-request flag set by a uprobe, so `sched_switch` only records inside requests; most precise, needs a custom script (see techniques/bpftrace). ([Breaking Down MySQL/Percona Query Latency with DTrace 5](https://www.youtube.com/watch?v=SftdlDkSP7o&t=788s), 00:13:08) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))

Expected idle waits to discount:
- Pool threads in poll, epoll, select, condvar, futex or `io_getevents`, plus accept or listen loops and keep-alive reads. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([Linux eBPF Off-CPU Flame Graph](https://www.brendangregg.com/blog/2016-01-20/ebpf-offcpu-flame-graph.html))
- Parents in `wait4`/`do_wait`, terminal input in `n_tty_read`, and timer loops such as `nanosleep` in master threads. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) (BPF Performance Tools, ch. 13 Applications, 13.2.5)
- In one MySQL off-CPU flame graph, many threads were simply waiting for work, polling. ([Efficient CPU flame graphs and Off-CPU flame graphs](https://www.youtube.com/watch?v=PIJL2BGjL-4&t=3727s), 01:02:07)
- JVM WatcherThread or "VM Periodic Tas", about as wide as the full trace. (BPF Performance Tools, ch. 13 Applications, 13.2.5) (BPF Performance Tools, ch. 12 Languages, 12.3.8)
- On an idle server, a graph of only condvar or park waits above thread start routines is just a picture of the thread layout. ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=935s), 00:15:35)
- The kernel cannot separate Idle from Sleeping or Lock, so labeling a wait takes knowledge of the application. ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2229s), 00:37:09)

Preemption: `--state 0` stacks show the CPU being taken away, not a block. Thin, random paths with no reason to sleep (often through `exit_to_usermode_loop`) indicate saturation; exclude them with `--state 1` or `--state 2`, or treat them as a saturation signal and check `runqlat` and `pidstat -w`. (BPF Performance Tools, ch. 14 Kernel, 14.4.2) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=1048s), 00:17:28) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=2361s), 00:39:21)

## Step 5: Read the stacks
### What the graph shows
- Width is summed blocked time (microseconds from `offcputime`), not samples, and order is alphabetical. Sanity check: a thread in `sleep 1` shows about 1000 ms. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([Linux perf_events Off-CPU Time Flame Graph](https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html)) ([Linux eBPF Off-CPU Flame Graph](https://www.brendangregg.com/blog/2016-01-20/ebpf-offcpu-flame-graph.html))
- Totals add up across threads and can dwarf wall time (hundreds of seconds in a 30 s capture), so never treat a total as user-visible latency. ([Linux eBPF Off-CPU Flame Graph](https://www.brendangregg.com/blog/2016-01-20/ebpf-offcpu-flame-graph.html)) (BPF Performance Tools, ch. 13 Applications, 13.2.5) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=1937s), 00:32:17)
- A tower roughly as wide as the trace is usually one idle thread; one wider than the trace is a pool sharing that path. ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html)) ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=963s), 00:16:03)
- One stack's total can merge many separate blocks, and totals from captures at different times cannot be compared. (BPF Performance Tools, ch. 12 Languages, 12.3.8) ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html))
- Durations from scheduler tracing include run-queue wait after wakeup; on a busy box check `runqlat` before charging the full width to the shown wait. ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html)) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
- Read bottom-up: entry point, request type, then wait primitive. Tackle the widest non-idle tower on the request path first. ([Breaking Down MySQL/Percona Query Latency with DTrace 5](https://www.youtube.com/watch?v=SftdlDkSP7o&t=851s), 00:14:11) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=2795s), 00:46:35) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
- In multi-threaded daemons, pick the wait whose length matches the client's stall rather than the biggest number. ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html))
- The dominant state's share caps the gain: a thread blocked on a lock 80% of the time can become at most about 5x faster. ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:02:11)

### Blocking-stack patterns
| Stack contains | Likely meaning | Next |
|---|---|---|
| `io_schedule` under `vfs_read`/`generic_file_read_iter` | Synchronous storage reads | `biolatency`, `iostat`; see resources/disk-and-fs ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html)) |
| `fsync` -> `ext4_sync_file`/`file_write_and_wait_range` -> `jbd2_log_wait_commit` | Commits limited by journaling and storage | Review storage, FS options, app flush or durability settings (BPF Performance Tools, ch. 13 Applications, 13.2.5) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([Efficient CPU flame graphs and Off-CPU flame graphs](https://www.youtube.com/watch?v=PIJL2BGjL-4&t=3743s), 01:02:23) |
| `xfs_buf_submit_wait`/`wait_for_completion` under stat or lookup | Metadata fetched from disk | Check disk latency and caching ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) |
| `io_schedule` under `vfs_unlink`/`ext4_unlink` from app code | Synchronous deletes | Trace `sys_enter_unlink` with paths (BPF Performance Tools, ch. 12 Languages, 12.3.8) |
| Lock waits under FS functions, no disk I/O | FS lock contention, invisible to `iostat` | See resources/disk-and-fs ([File System Latency: part 2](https://www.brendangregg.com/blog/2011-05-13/file-system-latency-part-2.html)) |
| `do_swap_page`, or a fault under an FS read | Waiting on swap-in or page-in | Memory pressure; see resources/memory ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=664s), 00:11:04) ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=1448s), 00:24:08) |
| `sk_wait_data` / `sk_stream_wait_memory` | Waiting for network data / socket memory | See resources/network (BPF Performance Tools, ch. 6 CPUs, 6.3.9) |
| `sys_futex`/`do_futex`, `mutex_lock`, `down`, Java monitor frames | Lock contention, or an idle pool; check the request path | Find the holder via the waker (Step 6) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:09:03) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=2377s), 00:39:37) |
| `nanosleep`/`clock_nanosleep` in a request or connect path | Deliberate sleep or retry/backoff loop | Trace both sleep tracepoints and find the caller (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) ([DTracing vim Latency](https://www.brendangregg.com/blog/2006-11-04/dtracing-vim-latency.html)) |
| `getaddrinfo`/`gethostbyname`, stall a round number of seconds | DNS timeout and retry | Check NSS order, `/etc/hosts` for the address family, DNS reachability ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html)) |
| pipe read, socket read, poll/select/epoll, condvar | Waiting on another thread or process | Waker analysis (Step 6) (BPF Performance Tools, ch. 14 Kernel, 14.4.3) ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:10:04) |
| futex under `SafepointSynchronize::block` | JVM threads held at a safepoint | Investigate safepoint causes in the JVM (BPF Performance Tools, ch. 12 Languages, 12.3.8) |
| `srv_conc_enter_innodb` -> OS event wait -> condvar | InnoDB concurrency limiter, when a limit is configured | Review `innodb_thread_concurrency` (default now 0, unlimited) (not from Gregg's material: a note on later Linux changes, still to be confirmed) |
| `row_mysql_handle_errors` -> thread suspend | InnoDB row lock waits | Query `performance_schema.data_lock_waits` or `sys.innodb_lock_waits` (not from Gregg's material: a note on later Linux changes, still to be confirmed) |
| mmap, munmap or fault paths waiting on a lock | Address-space lock contention, for example another daemon holding the lock while scanning memory pages ([Subsecond Offset Heat Maps](https://www.brendangregg.com/HeatMaps/subsecondoffset.html)) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=810s), 00:13:30) | Find the lock holder; on Linux the lock is `mmap_lock` (`klockstat`, mmap_lock tracepoints) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| detached towers ending at libc write/futex, or `[unknown]` | Missing frame pointers or JIT symbols (about 15% misplaced in one case) | Return to Step 2 ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) |

- Off-CPU stacks prove causality: a busy disk only matters if app threads block on it synchronously in requests. Async I/O and writeback do not count, though they can slow later sync reads. (Systems Performance 2e, ch. 1 Introduction, 1.11.1) ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html)) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=1116s), 00:18:36)
- An I/O throttle can show up as on-CPU kernel time, spinning inside the throttle, rather than as off-CPU waiting, so check the CPU flame graph as well; the Linux counterpart to look at is a cgroup `io.max` limit (see environments/containers-cgroups). (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- A perf context-switch flame graph, weighted by event count, reveals a server's blocking style, such as epoll in RxNetty versus poll and futex in Tomcat; its widths are not time. ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY)) ([Java Mixed-Mode Flame Graphs](https://www.youtube.com/watch?v=BHA65BqlqSk&t=2957s), 00:49:17)

## Step 6: Find the waker (wakeup and off-wake analysis)
An off-CPU stack identifies the thread that suffered, not the one responsible. Estimates of how often the blocked stack alone is enough vary (see Conflicts and changes), so plan on waker stacks for futex, condvar, pipe, socket and poll waits. ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html)) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=2518s), 00:41:58) (BPF Performance Tools, ch. 14 Kernel, 14.4.2)

```sh
# group 2
# Costs more than offcputime because wakeups are traced too; always filter with -p and keep it short.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
wakeuptime -f -p PID 10 > $D/out.wakeup
flamegraph.pl --color=wakeup --countname=us < $D/out.wakeup > $D/wakeup.svg
offwaketime -f -p PID 10 > $D/out.offwake
flamegraph.pl --color=chain --countname=us < $D/out.offwake > $D/offwake.svg
offcputime -df -p WAKERPID 10 > $D/waker.stacks
rm -r "$D"  # copy the .svg out first if you want to keep it
```

1. Run `offcputime` on the target, preferably with `--state 2`. (BPF Performance Tools, ch. 14 Kernel, 14.4.2)
2. If the stack ends in a generic wait, run `wakeuptime` or `offwaketime` on that PID. (BPF Performance Tools, ch. 14 Kernel, 14.4.3) ([BPF Tools](https://www.brendangregg.com/Slides/IOVisor2017_bpftools.pdf))
3. If the waker itself was blocked, profile it with `offcputime` and continue. Do not pass `-u`, so kworkers and other kernel threads stay in view and chains do not look truncated. (BPF Performance Tools, ch. 14 Kernel, 14.4.3) ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html))
4. Stop at the real producer; every chain ultimately ends at a hardware interrupt or a timer. ([Who is waking the waker? (Linux chain graph prototype)](https://www.brendangregg.com/blog/2016-02-05/ebpf-chaingraph-prototype.html)) ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=2697s), 00:44:57)

Reading the output:
- `wakeuptime`: waker task at the bottom, woken target on top, waker stack between them. Widths span block to wakeup and leave out run-queue time after the wakeup. ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html)) ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html))
- `offwaketime`: blocked stack at the base reading upward, a `--` divider, then the waker stack reversed with the waker name at the top. (BPF Performance Tools, ch. 14 Kernel, 14.4.4) ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html))
- A waker in the block I/O completion path confirms a genuine disk wait. ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:12:21)
- A `swapper/N` waker with hrtimer frames (event channel on Xen) is a timer interrupt: a timeout, or a timer that triggered other work. ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html))
- A task that seems to wake many unrelated threads through `handle_irq` was most likely just running when the interrupt landed. ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html))
- Blocked time equal to a fixed interval suggests a periodic producer; sshd's select waits once traced back to `vmstat 1` printing in another shell. ([Who is waking the waker? (Linux chain graph prototype)](https://www.brendangregg.com/blog/2016-02-05/ebpf-chaingraph-prototype.html)) ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=1274s), 00:21:14)
- For a lock waiter, the question shifts to why the holder was slow; use `offwaketime` or lock hold-time tools (see resources/scheduler-and-locks). (Systems Performance 2e, ch. 5 Applications, 5.4.2) (Systems Performance 2e, ch. 5 Applications, 5.4.5)
- Multi-level chain graphs never shipped: costly, prone to loops on local wakeups, averages rather than outliers. Custom versions pair `sched_wakeup` and `sched_switch` keyed by pid; delete map entries or enlarge the map, since a full 10240-entry hash drops data silently. ([Who is waking the waker? (Linux chain graph prototype)](https://www.brendangregg.com/blog/2016-02-05/ebpf-chaingraph-prototype.html)) ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html)) ([bpftrace (DTrace 2.0) for Linux 2018](https://www.brendangregg.com/blog/2018-10-08/dtrace-for-linux-2018.html))

## Step 7: Confirm the cause and re-measure
- Trace the arguments of the suspicious call, such as the host name given to getaddrinfo or the paths given to unlink, then inspect the related configuration. ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html)) (BPF Performance Tools, ch. 12 Languages, 12.3.8)
- After the fix, re-run the same tool with the same scope to quantify the gain; vim went from about 14 s to about 42 ms. ([DTracing vim Latency](https://www.brendangregg.com/blog/2006-11-04/dtracing-vim-latency.html))

## D state and load averages
- Linux load counts TASK_UNINTERRUPTIBLE tasks, so an `offcputime --state 2` flame graph explains that load. Each tower adds about its ms divided by the interval ms: 926 ms over 60 s adds roughly 0.015. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0))
- D state is not just disk I/O; around 400 kernel paths used it in 4.12. Look for `rwsem_down_read_failed`, `mutex_lock` or `down()`. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html))

```sh
# group 2
# System-wide; overhead follows the whole host's switch rate, so keep it short.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
offcputime -uK --state 2 10
offcputime -K --state 2 -f 10 > $D/dstate.stacks
awk '{ print $1, $2 / 1000 }' $D/dstate.stacks | flamegraph.pl --color=io --countname=ms > $D/dstate.svg
rm -r "$D"  # copy the .svg out first if you want to keep it
```

## Duration distributions and syscall entry points
```sh
# group 2
# Scheduler and syscall tracing; overhead follows event rate. All runs are bounded.
cpudist -O -p PID 10 1
runqlat -p PID 10 1
timeout -s INT 10 runqslower 10000
syscount -L -p PID -d 10
timeout -s INT 10 perf trace -s -p PID
timeout -s INT 10 perf trace --duration 50 -p PID
```
- `cpudist -O` histograms off-CPU durations, run-queue delay included; match its modes to expected device latency (64-511 us matched flash on one host). Without stacks it says little about cause. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([Breaking Down MySQL/Percona Query Latency With DTrace](https://www.brendangregg.com/Slides/Percona_DTrace.pdf))
- `runqlat` and `runqslower` (threshold in microseconds) measure the run-queue share of off-CPU time; reach for them when latency rises with concurrency. ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=2004s), 00:33:24) ([part 1 (part 2)](https://www.youtube.com/watch?v=mwL_WXeH2IU&t=1765s), 00:29:25)
- A syscall with long elapsed time but little CPU is waiting, so handle it as off-CPU. Huge futex totals usually mean idle workers; a smaller request-path call like fsync with seconds of total is often the target. ([DTrace Tools](https://www.brendangregg.com/dtrace.html)) (BPF Performance Tools, ch. 13 Applications, 13.2.7)
- When one syscall dominates, resolve its fd via `/proc/PID/fd`, `ss -tunap` or `lsof`, then follow the wait into the peer process. ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html))
- `strace -c` without `-w` shows system CPU time and hides sleep-heavy latency; strace is expensive, so keep it to test runs (`strace -f -c -w CMD`). ([DTracing vim Latency](https://www.brendangregg.com/blog/2006-11-04/dtracing-vim-latency.html)) ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html))
- The book tool `offcpuhist.bt PID` builds a per-stack histogram of off-CPU durations, exposing bimodal waits, at roughly `offcputime` cost. (BPF Performance Tools, ch. 13 Applications, 13.2.6)

```sh
# group 2
# sched_switch fires very often; these one-liners stop after 5 s.
bpftrace -e 'tracepoint:sched:sched_switch { @[kstack, ustack, comm] = count(); } interval:s:5 { exit(); }'
timeout -s INT 5 stackcount -p PID t:sched:sched_switch
# Launch a reproducible command under the tracer and print stacks for waits over 1 s:
bpftrace -c 'CMD' -e 'tracepoint:sched:sched_switch /pid == cpid/ { @ts[tid] = nsecs; } kprobe:finish_task_switch* /@ts[tid]/ { $ms = (nsecs - @ts[tid]) / 1000000; if ($ms > 1000) { printf("waited %d ms\n", $ms); print(ustack(64)); } delete(@ts[tid]); }'
```
- Counting `sched_switch` stacks shows which paths lead to blocking, not how long they block; a high count does not imply long latency. (Systems Performance 2e, appendix C bpftrace One-Liners) (BPF Performance Tools, appendix A bpftrace One-Liners) ([Linux eBPF Tracing Tools](https://www.brendangregg.com/ebpf.html))
- The launcher uses a wildcard on `finish_task_switch` because the symbol may carry a suffix like `.isra.0`; its durations include run-queue wait. ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html)) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

## Without BPF stack aggregation
See environments/no-bpf-fallback for the full treatment. Options specific to this method:
- The `perf record --off-cpu` option has existed since Linux 5.19, but the Ubuntu 24.04 perf is built without BPF skeletons, so the option does nothing there and only ordinary samples are recorded. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- `perf sched timehist` divides time into wait time (blocked), sch delay (runnable) and run time; `sleep 1` shows about 1000 ms wait. It logs every event, so files grow fast (125 MB in 10 s once). ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html)) (BPF Performance Tools, ch. 14 Kernel, 14.3.2) (Systems Performance 2e, ch. 6 CPUs, 6.6.13)
- Recording `sched_switch` in perf yields count-weighted stacks without durations; dumping every event cost 9-12% throughput and 224 MB in 10 s on the measured MySQL host, and `perf script` then needed about one CPU for 35 s, against about 6 s of symbolization for the BPF summary. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
- Legacy (SystemTap): older material builds off-CPU graphs with SystemTap, which this file does not use; on 4.9+ kernels use BCC or bpftrace instead. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

```sh
# group 2
# perf writes every event to disk, megabytes per second on busy hosts; keep to 1-10 s.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf stat -e sched:sched_switch -a -I 1000 -- sleep 5
perf record --off-cpu -p PID -o $D/offcpu.data -- sleep 10
# Kernel 6.8, Ubuntu 24.04 perf lacks BPF skeletons: --off-cpu is ignored and plain samples result. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
perf sched record -o $D/sched.data -- sleep 1
perf sched timehist -i $D/sched.data
perf record -e sched:sched_switch -a -g -o $D/perf.data -- sleep 1
perf report -i $D/perf.data -n --stdio
rm -r "$D"
```

- Durations on older perf (2015 method): turn on schedstats, record `sched_stat_sleep`, `sched_switch` and `sched_process_exit` with `-g`, then `perf inject -s`. Requires `CONFIG_SCHEDSTATS`. ([Linux perf_events Off-CPU Time Flame Graph](https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html))
```sh
# group 3
# Runtime schedstats default to off since 4.5 and cost a little while enabled.
sysctl kernel.sched_schedstats
sysctl -w kernel.sched_schedstats=1
# rollback after the capture below:
sysctl -w kernel.sched_schedstats=0
```
```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -e sched:sched_stat_sleep -e sched:sched_switch -e sched:sched_process_exit -g -p PID -o $D/perf.data.raw -- sleep 1
perf inject -v -s -i $D/perf.data.raw -o $D/perf.data
perf script -F comm,pid,tid,cpu,time,period,event,ip,sym,dso,trace -i $D/perf.data > $D/out.stacks
rm -r "$D"
```
- The period field is nanoseconds; convert to ms while folding and render with `--countname=ms`. ([Linux perf_events Off-CPU Time Flame Graph](https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html))
- Sampling sleeping kernel stacks from `/proc` (about 1 Hz for about 10 s, root first, comm prefixed) needs no tracer, but cost grows with thread count and only kernel stacks result; gdb or eu-stack add user frames but pause the target. ([FreeBSD Off-CPU Flame Graphs](https://www.brendangregg.com/blog/2015-03-12/freebsd-offcpu-flame-graphs.html)) ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=2221s), 00:37:01) (Systems Performance 2e, ch. 5 Applications, 5.4.2)
- Delay accounting gives per-task CPU, block I/O, swap-in and reclaim delays through `getdelays`. (not from Gregg's material: a note on later Linux changes, still to be confirmed) On kernel 6.8 it is off by default (`kernel.task_delayacct = 0`). (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
```sh
# group 3
sysctl kernel.task_delayacct
sysctl -w kernel.task_delayacct=1
# rollback: restore the value printed by the first command, normally:
sysctl -w kernel.task_delayacct=0
```

## Traps checklist
- Do not stop at a generic wait stack or at the first waker; a kworker or IRQ frequently stands in for the true source. ([Who is waking the waker? (Linux chain graph prototype)](https://www.brendangregg.com/blog/2016-02-05/ebpf-chaingraph-prototype.html)) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=3283s), 00:54:43)
- Summed blocked time is not latency, and idle pool towers are not problems. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=1951s), 00:32:31)
- Preemption stacks are not blocking; if off-CPU time is high everywhere on a busy host, deal with CPU saturation first. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html))
- Count-weighted context-switch or block I/O graphs do not measure time. ([Java Mixed-Mode Flame Graphs at Netflix, JavaOne 2015](https://www.brendangregg.com/blog/2015-11-06/java-mixed-mode-flame-graphs.html)) ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html))
- Keep on-CPU and off-CPU graphs apart; combined, blocked time squeezes CPU time into slivers, as blocked threads outnumber running ones by around 100x. (Systems Performance 2e, ch. 5 Applications, 5.4.2) ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=1105s), 00:18:25)
- Avoid logging every scheduler event to a file on busy production hosts; aggregate in kernel. ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:20:26) ([FreeBSD Off-CPU Flame Graphs](https://www.brendangregg.com/blog/2015-03-12/freebsd-offcpu-flame-graphs.html))
- Distrust any graph with detached `[unknown]` towers. ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html))
- Probe names drift: `finish_task_switch` may be inlined or suffixed, and the task state field became `__state` in 5.14, breaking older scripts. Prefer tracepoint-based, current tools. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Watch for map-full or drop warnings, since otherwise lost data goes unnoticed. ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=2132s), 00:35:32) ([Who is waking the waker? (Linux chain graph prototype)](https://www.brendangregg.com/blog/2016-02-05/ebpf-chaingraph-prototype.html))
- An off-CPU stack shows impact, not root cause: database threads blocked on FS reads turned out to be caused by another process eating memory and shrinking the page cache. (Systems Performance 2e, ch. 1 Introduction, 1.11.1)

## Case lessons
- vim: a stale DISPLAY left X11 connect code sleeping about 12 s; syscall counts and CPU looked normal and only elapsed time showed it. The fix gave a 340x speedup. ([DTracing vim Latency](https://www.brendangregg.com/blog/2006-11-04/dtracing-vim-latency.html))
- gnome-terminal: 20 s startup on idle CPUs, stuck in getaddrinfo because the host name had no IPv6 entry and DNS timed out; several layers led to the answer, so use the fastest. ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html))
- tar | gzip: gzip waited in `pipe_wait`, tar was the waker, and tar waited on XFS reads, two hops from the symptom. (BPF Performance Tools, ch. 14 Kernel, 14.4.3) ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html))
- A parent stuck in `do_wait` was a monitoring agent forking many short-lived commands, revealed by off-wake stacks. ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:13:04)
- Listen drops with falling app CPU: a memory-limit daemon held the address-space lock while scanning the heap. ([Subsecond Offset Heat Maps](https://www.brendangregg.com/HeatMaps/subsecondoffset.html)) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=810s), 00:13:30)
- A build with a deliberate 30 s sleep ran about 10x faster once it was removed. (BPF Performance Tools, ch. 13 Applications, 13.2.15)

## Conflicts and changes
- Share solved by the off-CPU graph alone: about 20% (2014 talk), about 60% (2015 blog), about 40% with off-wake reaching about 70% (undated website), and 70-80% of stacks needing the waker (2017 talk); the 2019 BPF book gives no figure and says only that many `offcputime` stacks are inconclusive, showing a blocking path but not its cause. None corrects another; the file keeps the book-era advice that many cases need waker analysis and gives no single number. ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=2293s), 00:38:13) ([Linux perf_events Off-CPU Time Flame Graph](https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html)) (BPF Performance Tools, ch. 14 Kernel, 14.4.2) ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html)) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=2518s), 00:41:58)
- Overhead: the 2019 BPF book warns `offcputime` can pass 10% on busy hosts, and the 2020 book warns scheduler tracing can cost significant overhead at 100,000 or more scheduler events per second; the 2022 talk gives about 1-2% at 1-2M cs/s. Talk thresholds also moved (2014: over 1M/s can take 30-50% CPU; 2016: over 1M/s likely measurable; 2017: 10M/s or more can hurt). With no explicit correction, the file keeps the books' caution plus these dated notes. (BPF Performance Tools, ch. 6 CPUs, 6.3.9) (Systems Performance 2e, ch. 5 Applications, 5.4.2) ([BPF observability tools update](https://www.youtube.com/watch?v=R3g9BdbfwnE&t=1535s), 00:25:35) ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=2117s), 00:35:17) ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1346s), 00:22:26) ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2685s), 00:44:45)
- Linux method: the 2015 perf `sched_stat_sleep` plus `perf inject -s` approach was superseded by BPF `offcputime` (stack maps 4.6, real stacks 4.8+, 4.9 baseline, everything on 5.x). Newer sources win; the perf method remains a fallback. Since 5.19 `perf record --off-cpu` also aggregates in kernel. ([Linux perf_events Off-CPU Time Flame Graph](https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html)) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:20:26) ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g)) (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Frame pointers: the 2019-2020 books assume libc lacks them; the 2024 blog reports Fedora, Ubuntu 24.04 and Arch building with them. The file uses the 2024 status plus a per-layer check. (BPF Performance Tools, ch. 13 Applications, 13.2.9) (Systems Performance 2e, ch. 5 Applications, 5.6.2) ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html))
- `offcputime -u`: the 2016 posts used `-u`, one calling it user stacks only; current bcc and the books treat `-u` as user threads and `-U` as user stacks. The file follows current bcc and says to check `--help`. ([Linux eBPF Off-CPU Flame Graph](https://www.brendangregg.com/blog/2016-01-20/ebpf-offcpu-flame-graph.html)) ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html)) (BPF Performance Tools, ch. 6 CPUs, 6.3.9)
- `--state` numbering: the 2019 book gives 0/1/2 with no caveat. (BPF Performance Tools, ch. 14 Kernel, 14.4.2) Kernel 5.14 later renamed `state` to `__state`, so the file uses 0/1/2 and says to verify. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Probe choice: the 2016 talk describes `offcputime` on a `finish_task_switch` kprobe; the website notes that cpudist uses that kprobe and should use the sched tracepoint for API stability, and that a first attempt at the switch was reverted. The file follows the website. ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:21:08) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
- Palettes: the waker palette was `--color=waker` in the 2016 blog and `--color=wakeup` on the later website page; one talk used `--color=io` for a plain off-CPU time graph, and the website uses `--color=chain` for off-wake graphs. The file uses the website names; verify against the installed flamegraph.pl. ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html)) ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html)) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM))
- Hot/cold graphs: the 2020 book says keep on-CPU and off-CPU separate; the website page (last updated January 2016) calls mixed hot/cold graphs experimental and hard to use, and says splitting them per thread, which bounds off-CPU time to 1000 ms per second, helps only to a point. The file keeps the book default and allows per-thread mixing. (Systems Performance 2e, ch. 5 Applications, 5.4.2) ([Hot/Cold Flame Graphs](https://www.brendangregg.com/FlameGraphs/hotcoldflamegraphs.html))
- Wall-clock sampling cost: the 2014 talk calls periodic sampling cheaper than event tracing; the 2020 book says its cost scales with thread count (10,000 threads about 1000x a CPU profile). The file uses the book's model and keeps sampling for long sleepers and hosts without BPF. ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=2210s), 00:36:50) (Systems Performance 2e, ch. 5 Applications, 5.4.2)
- `mmap_lock` tracepoints: one source gives kernel 5.12+, another 5.10; the exact version was not checked. (not from Gregg's material: a note on later Linux changes, still to be confirmed) The tracepoints `mmap_lock_start_locking`, `mmap_lock_acquire_returned` and `mmap_lock_released` are present on 6.8. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Waker stacks: the 2016 offwaketime truncated waker frames to a depth of 10. ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html)) Current bcc includes user stacks, and the file uses current behavior. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Delay accounting is off by default on kernel 6.8, later than the older sources that relied on it. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) The "about 5.14" change point was not checked. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Step order: the website lists stack repair first and the cost estimate before measuring total off-CPU time, while the 2007 blog opens by confirming the time is off-CPU. The file runs the cheap checks first, since they need no stacks, then repairs stacks before any capture. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html))
- bpftrace launcher one-liner: newer bpftrace docs describe `delete(map, key)`, but bpftrace v0.20.2 on Ubuntu 24.04 refuses that form ("delete() requires one argument"), so the file keeps `delete(@ts[tid])`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
