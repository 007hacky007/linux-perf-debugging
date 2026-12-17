# Kernel: kernel CPU time, syscalls, interrupts, locks, kernel memory and kernel probes

## When to load this file
Load this file when %sys, %irq or %soft is high or unexplained, load is high on idle CPUs, tasks sit in D state, or memory grows with no owning process. Also load it for suspected kernel locks, interrupts or functions, after a kernel, mitigation, clocksource or tunable change, when kprobe tools break, or to audit loaded BPF programs.

## 1. First checks (read-only, minutes)

1. Read the kernel log before you run any tool. Oopses, OOM kills, thermal throttling, TSC instability and SYN-flood warnings frequently explain the problem on their own. Hardware or machine-check error lines also belong in this scan (lab check pending). ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=1122s), 00:18:42) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=1187s), 00:19:47) (Systems Performance 2e, ch. 6 CPUs, 6.5.1) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
2. Separate user time from kernel time: vmstat `sy`, per-CPU `%sys`/`%irq`/`%soft` in mpstat, and per-thread usr/sys in pidstat. A CPU-bound app sits near 99/1 usr/sys and a network web server near 70/30. Judge against the workload's usual ratio, not a fixed cutoff. A shift away from that ratio means the kernel work has changed; in one fleet, 38% sys on a cloud app was the outlier worth chasing. (Systems Performance 2e, ch. 6 CPUs, 6.3.9) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=547s), 00:09:07) ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY)) ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html))
3. Do not take the load average as CPU demand. Linux also counts D-state tasks (disk, NFS, some locks). Compare load with vmstat `r`, the D-state tasks and PSI. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=458s), 00:07:38) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=791s), 00:13:11)
4. Read PSI (4.20+, `CONFIG_PSI`). It reports the share of time tasks stalled on CPU, memory and I/O, averaged over 10, 60 and 300 s. A nonzero, rising value means that resource is saturated. (Systems Performance 2e, ch. 3 Operating Systems, 3.4.1) ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo))
5. If memory is missing and no process owns it, track `Slab`, `SUnreclaim`, `VmallocUsed` and `Percpu` over time, then run slabtop. ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=891s), 00:14:51) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1673s), 00:27:53)
6. Note the kernel version. Probe names and tunables depend on it, but backports make version numbers unreliable, so test for each feature directly. (Systems Performance 2e, ch. 3 Operating Systems, 3.4.1) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.6)

```sh
# group 1
dmesg -T
vmstat 1 5
mpstat -P ALL 1 5
pidstat -t 1 5
cat /proc/loadavg
ps -eo state,pid,wchan:32,comm
cat /proc/pressure/cpu
cat /proc/pressure/memory
cat /proc/pressure/io
cat /proc/meminfo
slabtop -o -s c
cat /proc/interrupts
cat /proc/softirqs
uname -r
```

| Signal | Go to |
|---|---|
| High %sys, or kernel towers in a CPU profile ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=610s), 00:10:10) | §2 |
| High system time driven by syscalls ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0)) | §3 |
| High %irq or %soft, or a single CPU hot in %soft (Systems Performance 2e, ch. 6 CPUs, 6.6.3) | §4 |
| Lock frames, or high %sys on all CPUs with low throughput ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=386s), 00:06:26) | §5 |
| High load, idle CPUs and D-state tasks ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) | §6 |
| Memory growth that process RSS does not explain ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY)) | §7 |
| IPC fell while %CPU stayed the same, or clock-read frames are hot ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html)) | §9 |
| A tool goes silent or reports odd values after a kernel upgrade ([Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=oc9000dM9-k&t=1684s), 00:28:04) | §11 |

## 2. High %sys: kernel CPU drill-down

1. Confirm the split per CPU. If one CPU is pegged in `%soft` on a proxy, every NIC interrupt is probably landing on that CPU (see §4). (Systems Performance 2e, ch. 6 CPUs, 6.6.3) (Systems Performance 2e, ch. 10 Network, 10.4.3)
2. Sample kernel stacks on all CPUs at 99 Hz for a bounded time and draw a flame graph (see techniques/flame-graphs). Do not use exactly 100 Hz, because samples would line up with timer-driven kernel work. (Systems Performance 2e, ch. 6 CPUs, 6.5.4) ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html))
3. Make sure kernel frames were actually collected. Run as root, perf records kernel and user stacks together. A non-root run with `perf_event_paranoid` at 2 blocks kernel profiling, and hidden symbols show as `[unknown]` or hex (§13). If kernel frames are missing, report the kernel as not assessed rather than healthy, and rerun with root or `CAP_PERFMON`. ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=2571s), 00:42:51) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=821s), 00:13:41) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
4. Drop idle frames (`cpu_idle`, `do_idle`, `intel_idle`, `poll_idle`, `cpuidle_enter`, swapper) before you read the hot paths. ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html)) ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=2709s), 00:45:09)
5. Identify the subsystem from the kernel towers and look for leaf callees that do not belong. Then read the source and its history to find the commit that added the cost. ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html)) ([Performance Analysis for BSD](https://www.youtube.com/watch?v=uvKMptfXtdo&t=1035s), 00:17:15)
6. If the profile cannot account for the busy CPU, measure hardirq and softirq time separately (§4), because the sampling interrupt may not fire inside handlers. VMs without a PMU fall back to cpu-clock sampling, which misses IRQ-disabled code and all hypervisor time. (Systems Performance 2e, ch. 6 CPUs, 6.6.18-19) (BPF Performance Tools, ch. 6 CPUs, 6.2.4) ([Linux perf Examples](https://www.brendangregg.com/perf.html))
7. Towers rooted at syscall entry lead to §3. High sys is not automatically syscall- or I/O-bound: page faults, kernel threads, interrupts, lock spinning and NUMA balancing are kernel time too. ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=3237s), 00:53:57) (Systems Performance 2e, ch. 5 Applications, 5.4.3) (BPF Performance Tools, ch. 14 Kernel, 14.4.11)
8. If an expected path only became more expensive, use `perf annotate` and PMCs: IPC, TLB walk cycles and LLC hit ratio (see techniques/pmcs). ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html))
9. If the graph is full of small frames scattered across many stacks, invert the merge order (leaf to root) to reveal them; the book's example is lock contention. (Systems Performance 2e, ch. 6 CPUs, 6.5.4) ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html))
10. A tower's width is the most you could save, not what you will save. In one case a 10% tower yielded about 3%. ([TensorFlow Library Performance](https://www.brendangregg.com/blog/2022-04-09/tensorflow-library-performance.html))

```sh
# group 2
# overhead: low at 99 Hz. perf writes every sample to $D/perf.data; BCC profile and bpftrace aggregate in the kernel.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -F 99 -a -g -- sleep 10
perf report -i $D/perf.data -n --stdio
profile -K -F 99 10
bpftrace -e 'profile:hz:99 { @[kstack] = count(); } interval:s:10 { exit(); }'
bpftrace -e 'tracepoint:syscalls:sys_enter_madvise { @[comm, args->behavior] = count(); } interval:s:10 { exit(); }'
rm -r "$D"
```

If `profile` warns about stacks it could not display, raise `--stack-storage-size`. (Systems Performance 2e, ch. 6 CPUs, 6.6.14)

| Hot kernel frames | Meaning | Next |
|---|---|---|
| `pvclock_clocksource_read`, xen clock reads | Slow clocksource; a fast time read shows only `[vdso]` | §9 ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) |
| `unmap_page_range`, `page_remove_rmap` under execve | Churn from process creation | Use builtins or long-lived processes, or try large pages (Systems Performance 2e, ch. 6 CPUs, 6.5.4) ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/smc.html)) |
| `native_queued_spin_lock_slowpath`, `_raw_spin_lock*`, `osq_lock` | Lock spinning; parent frames name the lock | §5 (BPF Performance Tools, ch. 14 Kernel, 14.4.6) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=473s), 00:07:53) |
| Page-migration and NUMA-balancing functions | Automatic NUMA balancing, seen at 40-60% CPU | §7 (BPF Performance Tools, ch. 14 Kernel, 14.4.11) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=1471s), 00:24:31) |
| TLB shootdown or cross-call frames plus frequent mmap/munmap | Remapping churn that charges every core | Count mmap by stack; IPIs in §4 ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=3859s), 01:04:19) |
| `get_random_bytes`/`extract_entropy` under a non-crypto subsystem | Costly RNG on a hot path (ZFS ARC reclaim case) | A cheap RNG or round-robin would do ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html)) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k)) |
| Page-fault tower under memcpy in a long-running process | Constant refaulting after jemalloc's `madvise` MADV_DONTNEED | Trace sys_madvise() flags with kprobes or tracepoints; try rebuilding with glibc malloc instead of jemalloc ([TensorFlow Library Performance](https://www.brendangregg.com/blog/2022-04-09/tensorflow-library-performance.html)) |
| `tracesys`, `syscall_trace_enter` | Audit or AppArmor syscall tracing | Benchmark other syscalls to see if the cost is general ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) |
| `xen_hypercall_*`, `xen_evtchn_do_upcall`, `vcpu_enter_guest` | Virtualization, guest side or KVM host side | See environments/cloud-and-vms ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html)) ([Linux perf Examples](https://www.brendangregg.com/perf.html)) |

- Do not blame the kernel for an almost entirely user-mode workload without evidence. It can still matter through NUMA placement, CPU clock speed, interrupts and migrations. One trivial loop ran 14% slower on one system, though versions, compilers or libraries could also explain that gap. ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=182s), 00:03:02) ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=583s), 00:09:43)
- When application calls drive the kernel work, report both: the kernel subsystem as the layer and the application path beneath the syscall tower as the trigger. Read the stacks bottom-up to connect them. ([Linux eBPF Stack Trace Hack](https://www.brendangregg.com/blog/2016-01-18/ebpf-stack-trace-hack.html)) ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=3318s), 00:55:18) ([simple-tec/linux-performance-annlysis-skill](https://github.com/simple-tec/linux-performance-annlysis-skill))

## 3. Syscall layer

1. Count syscalls by type and by process, aggregating in the kernel. ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html)) (BPF Performance Tools, ch. 6 CPUs, 6.1.3) ([ktap Examples](https://www.brendangregg.com/ktap.html))
2. Look for calls that are redundant, unexpected, tiny or failing. Find the cause in source, environment or config, then time the fix before and after. ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html))
3. Translate counts into CPU before you act. Java making 300k syscalls/s used only 1.6% system time on 48 CPUs. (BPF Performance Tools, ch. 6 CPUs, 6.3.10) ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/prstatvstop.html))
4. `perf trace -s` and `syscount -L` report elapsed time, which includes blocking. If poll, epoll_wait, nanosleep or futex lead, that is usually idle waiting; confirm CPU cost with an on-CPU profile. (Systems Performance 2e, ch. 14 Ftrace, 14.10.7) ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/prstatvstop.html))
5. If real time far exceeds user+sys, collect user stacks on both `nanosleep` and `clock_nanosleep`. In the vim case, 14 s of startup held only 26 ms of CPU; the rest was sleeps in X11 connect code caused by a stale DISPLAY. ([DTracing vim Latency](https://www.brendangregg.com/blog/2006-11-04/dtracing-vim-latency.html)) (Systems Performance 2e, ch. 6 CPUs, 6.6.8)
6. Errors: a failed syscall reports an error code (errno); the Linux syscall exit tracepoints return it as a negative value. EAGAIN, ETIMEDOUT and EINTR are usually normal. ENOENT bursts on open/stat/access mean a path search. Follow up any EMFILE or ENOMEM. ([DTrace workshop](https://www.brendangregg.com/Slides/CS2006_dtrace_workshop_slides.pdf)) ([DTrace Tools](https://www.brendangregg.com/dtrace.html)) ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html))
7. Enter tracepoints record attempts only; use `sys_exit_*` and `ret` to see the outcome. (BPF Performance Tools, ch. 5 bpftrace, 5.12.2)

On Ubuntu, BCC tools carry a -bpfcc suffix (syscount-bpfcc).

```sh
# group 2
# overhead: one raw_syscalls probe. syscount slowed a 3.2M syscalls/s/CPU stress test by 30%, about 0.06% at 6k/s/CPU.
syscount -P -d 10
syscount -x -d 10
syscount -L -p PID -d 10
perf stat -e raw_syscalls:sys_enter -a -I 1000 -- sleep 10
timeout -s INT 10 perf trace -s -p PID
bpftrace -e 'tracepoint:raw_syscalls:sys_exit /args->ret < 0/ { @[comm, args->id, -args->ret] = count(); } interval:s:10 { exit(); }'
bpftrace -e 'tracepoint:syscalls:sys_enter_nanosleep,tracepoint:syscalls:sys_enter_clock_nanosleep /pid == PID/ { @[ustack] = count(); } interval:s:10 { exit(); }'
```

- strace halts the target at each syscall entry and exit, and `-e` filtering does not reduce that. High-syscall-rate applications can slow by an order of magnitude (the book measured dd 73x slower), and strace's own timings are inflated. (Systems Performance 2e, ch. 5 Applications, 5.5.4) ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html))
- In production use `perf trace` or BPF. strace 5.3+ with `--seccomp-bpf -f` stops only on the filtered syscalls. If strace leaves the target in state T, send `kill -CONT PID`. ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1294s), 00:21:34)

```sh
# group 2
# overhead: SEVERE (ptrace, often 100x+). Lab or disposable targets only; bounded to 10 s.
timeout -s INT 10 strace -c -w -f -p PID
```

- `gettimeofday` and `getcpu` normally run through the vDSO, with no mode switch into the kernel. (Systems Performance 2e, ch. 3 Operating Systems, 3.2.2)
- If `perf list` has no `syscalls:*` events, the kernel lacks `CONFIG_FTRACE_SYSCALLS`. (BPF Performance Tools, ch. 1 Introduction, 1.8)

## 4. Interrupts, softirqs, IPIs, timers, deferred work

- `/proc/interrupts` and `/proc/softirqs` are counts only. Take time from mpstat `%irq`/`%soft` or `sar -u ALL`, then use BCC `softirqs` per type and `hardirqs` per device or NIC queue. (BPF Performance Tools, ch. 6 CPUs, 6.2.1) (BPF Performance Tools, ch. 6 CPUs, 6.3.13 6.3.14) (Systems Performance 2e, appendix B sar Summary)
- No process is charged for interrupt CPU, and top hides it, so also check ksoftirqd. If one CPU is hot, review IRQ affinity, RSS/RPS and irqbalance; `net_rx` dominates on network-heavy hosts. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=647s), 00:10:47) (Systems Performance 2e, ch. 3 Operating Systems, 3.2.4)
- Legacy (Solaris): mpstat `xcal` cross calls come from cache/MMU coherency, signals, thread-priority wakeups and power management; over 10,000 per second is high. ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=366s), 00:06:06)
- IPI probes: `ipi:ipi_send_cpu`/`ipi_send_cpumask` from about 6.5, and `tlb:tlb_flush` on x86. Otherwise kprobe `smp_call_function_many_cond`, whose name varies by version. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Deferred work: histogram each work function's run time from the workqueue execute tracepoints to expose slow kworker CPU. dm-crypt `kcryptd_crypt` ran 4-32 us; a graphics commit took 8-32 ms. (BPF Performance Tools, ch. 14 Kernel, 14.4.12)
- Jitter sources are the tick (`CONFIG_HZ`, NO_HZ_FULL for isolated cores), IRQ-off sections and firmware/SMIs. Tick-based CPU accounting has tick resolution: 4 ms at HZ=250. (Systems Performance 2e, ch. 3 Operating Systems, 3.2.5) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.1)
- Judge timer latency for the typical value and the tail separately; in the talk the tail was not clean and the AI recommended running OS noise next. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=391s), 00:06:31)
- The ftrace `irqsoff`, `preemptoff` and `wakeup*` tracers record the worst section and where it was. BCC `criticalstat` needs debug preempt configs that production kernels seldom have. (Systems Performance 2e, ch. 14 Ftrace, 14.1) (BPF Performance Tools, ch. 14 Kernel, 14.4.14)

```sh
# group 1
mpstat -I ALL 1 5
sar -u ALL 1 5
grep -E 'CONFIG_HZ|CONFIG_NO_HZ|CONFIG_PREEMPT|CONFIG_IRQ_TIME_ACCOUNTING' /boot/config-KVER
```

```sh
# group 2
# overhead: hardirqs/softirqs grow with the interrupt rate; smp_call and workqueue probes are moderate. Bounded to 10 s.
softirqs 10 1
hardirqs 10 1
perf list 'ipi:*'
bpftrace -e 'kprobe:smp_call_function_many_cond { @[kstack] = count(); } interval:s:10 { exit(); }'
bpftrace -e 't:workqueue:workqueue_execute_start { @[ksym(args->function)] = count(); } interval:s:10 { exit(); }'
funclatency -u -d 10 tcp_tasklet_func
rtla timerlat top -d 5
```

`hwlat` spins with IRQs off on rotating CPUs, so it is an experiment rather than an observation; run it only in a maintenance window. Values in the thousands of us point to SMIs, firmware or the hypervisor. (Systems Performance 2e, ch. 14 Ftrace, 14.9) ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=391s), 00:06:31)

```sh
# group 3
# changes: holds one CPU with IRQs off for each width period. Rollback: last line.
echo hwlat > /sys/kernel/tracing/current_tracer
timeout 10 cat /sys/kernel/tracing/trace_pipe
echo nop > /sys/kernel/tracing/current_tracer
```

## 5. Kernel locks

1. Spin locks show up as CPU time; read them in CPU flame graphs, where the parent frames identify the lock and the path. `funccount '*spin_lock*'` only gives rates, because kretprobes on spin locks are not allowed. (BPF Performance Tools, ch. 14 Kernel, 14.4.6) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html))
2. Mutexes have three paths: fast, optimistic spin (counted as CPU) and blocking (off-CPU, §6). (BPF Performance Tools, ch. 14 Kernel, 14.1.1)
3. On recent kernels, start with BCC `klockstat`. Ubuntu's perf lacks BPF skeletons, so `perf lock contention -b` fails; use `perf lock record -a -o lk.data -- sleep 1` then `perf lock contention -i lk.data`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
4. Book method for older kernels: `mlock.bt` shows acquisition latency by lock address and stack, then `mheld.bt` on that address shows who holds it too long. Both kprobe hot mutex functions, so overhead can be significant. (BPF Performance Tools, ch. 14 Kernel, 14.4.5)
5. `/proc/lock_stat` needs a lock-statistics kernel option, which the source page names `CONFIG_LOCK_STATS=y` (see Conflicts). Utilization is holdtime-total/acquisitions; saturation is waittime-total/contentions. ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html))
6. Lock scalability fixes: move locks off hot paths, split one lock into many hashed locks, and pad each to its own cache line; `perf c2c` reveals false sharing. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

```sh
# group 2
# overhead: perf lock contention -b and klockstat aggregate in BPF; mlock.bt can be significant on hot mutexes. 10 s each.
perf lock contention -a -b -- sleep 10
timeout -s INT 10 klockstat
funccount -d 10 '*spin_lock*'
timeout -s INT 10 mlock.bt PID
timeout -s INT 10 mheld.bt PID
```

## 6. D state, load averages and kernel off-CPU

- Linux load includes TASK_UNINTERRUPTIBLE, which about 400 kernel paths used in 4.12, locks among them; TASK_IDLE waits are left out. Do not divide load by the CPU count. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) (Systems Performance 2e, ch. 6 CPUs, 6.6.1)
- When load exceeds what CPU and disk explain, build a D-state off-CPU flame graph with `--state 2` (4.8+). Search it for `rwsem_down_read_failed`, `mutex_lock`, `down()` and `io_schedule`. Check the state numbering on newer kernels. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) (BPF Performance Tools, ch. 14 Kernel, 14.4.2)
- A tower's blocked ms divided by interval ms equals its load contribution. Include kernel workers such as writeback flushers. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html))
- `/proc/PID/stack` shows where a blocked thread waits inside the kernel, since its user stack does not move during the syscall. (Systems Performance 2e, ch. 5 Applications, 5.4.5) (Systems Performance 2e, ch. 3 Operating Systems, 3.2.7)
- When the blocked stack ends in a generic wait (pipe, lock, io_schedule), find the waker with `wakeuptime` or `offwaketime`. In one case gzip waited on tar, and tar waited on XFS disk reads. (BPF Performance Tools, ch. 14 Kernel, 14.4.3) (BPF Performance Tools, ch. 14 Kernel, 14.4.4)
- Asynchronous kernel work such as writeback is charged to kworker or flusher threads, not to the application that caused it. ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1974s), 00:32:54) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=2684s), 00:44:44)

```sh
# group 1
cat /proc/PID/stack
```

```sh
# group 2
# overhead: traces schedule()/wakeups, which can exceed 1M events/s; can cost over 10% on busy hosts. Keep runs short.
offcputime -K --state 2 -f 10
wakeuptime -p PID 10
offwaketime -f -p PID 10
runqlat 10 1
```

## 7. Kernel memory: slab, page allocations, leaks, NUMA balancing

1. Find the biggest cache with `slabtop -s c` and `sar -r ALL` (kbslab), and judge it against RAM. About 300 MB on a 180 GB host is trivial, and big dentry, inode or buffer_head caches can usually be reclaimed. (Systems Performance 2e, ch. 7 Memory, 7.5.5) (BPF Performance Tools, ch. 14 Kernel, 14.3.3)
2. Get allocation rates from `slabratetop` and per-second `kmem:*` counts, and allocating stacks from `kmem.bt`, `kpages.bt` or a kmalloc hist trigger. (BPF Performance Tools, ch. 14 Kernel, 14.4.10) (BPF Performance Tools, ch. 14 Kernel, 14.4.7 14.4.8) ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo))
3. For a leak, watch `SUnreclaim` climb and run `memleak` without a PID for outstanding kernel allocations by stack. Survivors may be legitimate caches; kmemleak needs a debug kernel. (BPF Performance Tools, ch. 14 Kernel, 14.4.9) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=811s), 00:13:31)
4. High `shrink_slab` time or direct reclaim (`pgscand` in `sar -B`) means kernel caches are being reclaimed under pressure, and direct reclaim is a performance cliff. (BPF Performance Tools, ch. 7 Memory, 7.3.8) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1185s), 00:19:45)
5. With `kernel.numa_balancing=1`, `numamove.bt` shows migration time per second. If it stays high, A/B test with balancing off. (BPF Performance Tools, ch. 14 Kernel, 14.4.11) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1846s), 00:30:46) On newer kernels the probed function may now be `migrate_misplaced_folio`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

- SLUB is the only slab allocator on 6.8 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8); `kmem` field changes by version are untested, so verify fields and kprobe targets first (not from Gregg's material: a note on later Linux changes, still to be confirmed). BCC `slabratetop` fails to build on Ubuntu 24.04 (`slub_def.h` missing); use the libbpf `slabratetop` (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8).

```sh
# group 1
cat /proc/slabinfo
cat /proc/vmstat
sar -r ALL 1 5
sar -B 1 5
cat /proc/sys/kernel/numa_balancing
```

```sh
# group 2
# overhead: kmalloc/kmem_cache_alloc are very hot; slabratetop, kmem.bt and memleak add noticeable cost. 10-30 s only.
slabratetop -C 1 10
perf stat -e 'kmem:*' -a -I 1000 -- sleep 10
timeout -s INT 10 kmem.bt
timeout -s INT 10 kpages.bt
memleak 5 2
timeout -s INT 10 numamove.bt
```

```sh
# group 3
# kmalloc hist trigger (overhead while active). Rollback: the "!" line removes it.
echo 'hist:keys=stacktrace:vals=bytes_req,bytes_alloc:sort=bytes_alloc' > /sys/kernel/tracing/events/kmem/kmalloc/trigger
sleep 10
cat /sys/kernel/tracing/events/kmem/kmalloc/hist
echo '!hist:keys=stacktrace:vals=bytes_req,bytes_alloc:sort=bytes_alloc' > /sys/kernel/tracing/events/kmem/kmalloc/trigger
# NUMA balancing A/B test. Rollback: sysctl -w kernel.numa_balancing=1
sysctl -w kernel.numa_balancing=0
```

## 8. Kernel software resources (USE)

| Resource | Utilization | Saturation | Errors |
|---|---|---|---|
| File descriptors | `file-nr` vs `file-max`; process fds vs "Max open files" | Not applicable; record that | EMFILE, counted from syscall exits (§3) rather than strace ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html)) (Systems Performance 2e, ch. 5 Applications, 5.5.4) |
| Tasks | Task count vs `threads-max`, `pid_max`, cgroup `pids.max` | Tasks blocked on allocation (page scanning in `sar -B`) | Fork failures, `pthread_create` EAGAIN, kthread ENOMEM ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) (Systems Performance 2e, appendix A USE Method: Linux) |
| Kernel mutexes | holdtime-total / acquisitions | waittime-total / contentions | Dynamic tracing (for example, recursive mutex enter); debug lockups and panics with kdump/crash ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html)) |
| Kernel tables | `sar -v`: dentries, inodes, file handles, ptys | - | - (Systems Performance 2e, appendix B sar Summary) |

Kernel and driver counters can be wrong when a new code path skips the update. Calibrate odd values against a workload you control. ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html)) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=653s), 00:10:53)

```sh
# group 1
cat /proc/sys/fs/file-nr
cat /proc/sys/fs/file-max
cat /proc/PID/limits
ls /proc/PID/fd
cat /proc/sys/kernel/threads-max
cat /proc/sys/kernel/pid_max
sar -v 1 5
```

## 9. Cost of kernel entry: KPTI, mitigations, clocksource

**KPTI and speculative-execution mitigations**
- KPTI cost rises with per-CPU syscall, context-switch, interrupt and page-fault rates, and a large hot working set makes the TLB flushes hurt more. Netflix production saw 0.1-6%. (Systems Performance 2e, ch. 3 Operating Systems, 3.4.3) ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html))
- Estimate it from syscalls/s plus context switches/s per CPU and the working set size (expect extra flush cost beyond about 10 MB). Then A/B identical servers driven to CPU saturation. ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html)) ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo&t=2164s), 00:36:04)
- Explain the A/B gap with mpstat %sys, IPC and DTLB/ITLB walk cycles. A saturated MySQL test lost 27%: IPC dropped from 1.04 to 0.84 and TLB-walk cycles grew from 3.5% to 19%. ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo&t=2149s), 00:35:49) ([#Linux Performance 2018 - Brendan Gregg - #Percona Live 2018](https://www.youtube.com/watch?v=3jhl0v8MuDg&t=302s), 00:05:02)
- Warning sign: IPC collapses at unchanged %CPU, or `tlbstat` shows DTLB/ITLB walks near 27%/22% of cycles. Remedies are PCID (4.14+), huge pages, and fewer syscalls via batching or larger I/O. (BPF Performance Tools, ch. 6 CPUs, 6.2.2) (Systems Performance 2e, ch. 3 Operating Systems, 3.4.3) ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo&t=2309s), 00:38:29)
- `nopti` and similar flags remove security protections, so use them only in controlled A/B tests. Record the microcode version and active mitigations. (Systems Performance 2e, ch. 6 CPUs, 6.5.7)
- CPUs without the Meltdown flaw run without KPTI, while later issues such as MDS and Retbleed bring their own costs. Measure again instead of reusing the 2018 numbers. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

**Clocksource**
- A slow clocksource makes every timestamp expensive. On Xen guests, switching from `xen` to `tsc` cut CPU by up to 30% and average latency by 43%; each read went from about 0.68 us to 33 ns. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=2060s), 00:34:20) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
- On Xen, hpet is slowest, then xen, then tsc. Nitro/KVM guests use kvm-clock or tsc; kvm-clock was only about 20% slower in 2019, so switching there needs a reason. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA)) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
- Confirm the TSC is stable (look for dmesg warnings) before switching. Make it persistent with the `clocksource=tsc` boot option, first on a canary, then in the base image. ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1939s), 00:32:19) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))

```sh
# group 1
grep . /sys/devices/system/cpu/vulnerabilities/meltdown /sys/devices/system/cpu/vulnerabilities/spectre_v2
grep -c pcid /proc/cpuinfo
cat /sys/kernel/mm/transparent_hugepage/enabled
cat /sys/devices/system/clocksource/clocksource0/current_clocksource
cat /sys/devices/system/clocksource/clocksource0/available_clocksource
```

```sh
# group 2
# overhead: PMC counting is negligible; one raw_syscalls tracepoint counted in the kernel. 10 s each.
perf stat -e cycles,instructions,dTLB-load-misses,iTLB-load-misses -a -- sleep 10
perf stat -e raw_syscalls:sys_enter -a -- sleep 10
timeout -s INT 10 tlbstat -C0 1
```

```sh
# group 3
# Read current_clocksource first. Rollback: write the old value (for example xen or kvm-clock) back to the same file.
echo tsc > /sys/devices/system/clocksource/clocksource0/current_clocksource
```

## 10. Studying an unfamiliar kernel code path

1. Write the load generator first, so the event fires a distinctive number of times; 230,000 one-byte writes, for instance. Then look for functions counted at N or 2N. (BPF Performance Tools, ch. 14 Kernel, 14.2) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.3) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.4)
2. Check for existing tracepoints or tools. If the path burns more than about 5% CPU, profile it (§2); profile rarer events for longer. (BPF Performance Tools, ch. 14 Kernel, 14.2)
3. Count a subsystem's functions by wildcard. Equal counts (`bio_alloc`, `bio_init`, `bio_endio`) suggest one per-operation path; a zero while reproducing excludes a path. ([Linux ftrace Function Counting](https://www.brendangregg.com/blog/2014-07-13/linux-ftrace-function-counting.html)) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.3)
4. Count stacks on the interesting function and read them bottom-up. Rename or fsync roots mean the application drives the work; jbd2, kworker or `wb_workfn` roots mean background I/O. (BPF Performance Tools, ch. 14 Kernel, 14.2) ([Linux eBPF Stack Trace Hack](https://www.brendangregg.com/blog/2016-01-18/ebpf-stack-trace-hack.html))
5. Follow the child calls with `funcgraph`, always limiting depth with `-m`. Markers: `+` >10 us, `!` >100 us, `#` >1 ms, `*` >10 ms, `@` >100 ms, `$` >1 s. A `schedule()` child means the time was spent blocked. (Systems Performance 2e, ch. 14 Ftrace, 14.8) ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=243s), 00:04:03)
6. Inspect arguments and return values with `trace`, `argdist` or bpftrace, time the function with `funclatency`, and only then write a custom tool. (BPF Performance Tools, ch. 14 Kernel, 14.2) ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=726s), 00:12:06)

- perf-tools `funccount` (the Ftrace function profiler) is cheaper and attaches faster than BCC's kprobe version; use it for hot functions and on kernels without BPF. (Systems Performance 2e, ch. 14 Ftrace, 14.13.6) (BPF Performance Tools, ch. 2 Technology Background, 2.7.3)
- Inlined functions are missing from `/proc/kallsyms` and cannot be probed. With debuginfo, `perf probe -L`/`-V` lists probeable lines and locals; otherwise probe a parent or child. ([Kernel Line Tracing: Linux perf Rides the Rocket](https://www.brendangregg.com/blog/2014-09-11/perf-kernel-line-tracing.html)) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.10)
- A function present in kallsyms but absent from `available_filter_functions` is notrace. Match compiler clones such as `.isra.N` with wildcards. ([Linux ftrace Function Counting](https://www.brendangregg.com/blog/2014-07-13/linux-ftrace-function-counting.html))
- `perf probe -nv` on a host with debuginfo prints a register/offset definition. It is valid only on identical builds; elsewhere it may install fine and report wrong values. ([Kernel Line Tracing: Linux perf Rides the Rocket](https://www.brendangregg.com/blog/2014-09-11/perf-kernel-line-tracing.html)) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k))
- Check every derived metric against your known workload; one popular "disktop" counted cache hits as disk I/O and was about 500x off. If BPF reports zero, recount with perf to tell a broken tool from an absent event. ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html)) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.7)
- To tell which tunable is live, count calls to each alternative's functions; the post did this with `deadline*` and `noop*` to find the active I/O scheduler. ([ftrace: The Hidden Light Switch](https://www.brendangregg.com/blog/2014-08-30/ftrace-the-hidden-light-switch.html)) ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=2712s), 00:45:12) On multiqueue block kernels use `dd_*` for mq-deadline, or `bfq_*` and `kyber_*`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

```sh
# group 2
# overhead: counts kept in the kernel; wildcards over hot functions cost more. funcgraph is costly on hot functions; keep -m and short -d.
funccount -d 10 'ext4_f*'
funccount -i 1 -d 10 'vfs_*'
stackcount -D 10 submit_bio
funcgraph -m 3 -d 5 vfs_read
funclatency -u -d 10 vfs_read
timeout -s INT 10 funcslower -u 10000 vfs_read
timeout -s INT 10 argdist -C 'r::vfs_read():int:$retval'
funccount -i 1 -d 10 'dd_*'
perf probe -L FUNC
perf probe -V FUNC:LINE
```

```sh
# group 3
# Creates a kprobe. Rollback: the --del line.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf probe 'FUNC:LINE VAR'
perf record -o $D/perf.data -e probe:FUNC -aR -- sleep 10
perf script -i $D/perf.data
perf probe --del 'probe:FUNC'
rm -r "$D"
```

## 11. Choosing probes and surviving kernel version drift

- Order of preference: tracepoints or USDT, then LSM `security_*` hooks, and arbitrary kprobes last. On BTF kernels, fentry/fexit (5.5+) cost less than kprobes and give typed arguments. (BPF Performance Tools, ch. 11 Security, 11.1.4) ([Linux Monitoring at Scale with eBPF](https://www.youtube.com/watch?v=44nV6Mj11uw&t=1419s), 00:23:39) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=2904s), 00:48:24)
- Tracepoint families: `sched:`, `syscalls:`/`raw_syscalls:`, `kmem:`, `vmscan:`, `irq:`, `workqueue:`, `timer:`, `block:`, `sock:`, `tcp:`, `skb:`. `preemptirq:` needs a config option. (BPF Performance Tools, ch. 14 Kernel, 14.1.2) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=2351s), 00:39:11)
- Tracepoints are stable only on a best-effort basis: `tcp:tcp_set_state` (4.15) gave way to `sock:inet_sock_set_state` (4.16), and `block_rq_issue` lost an argument around 5.11. List fields on the target kernel. ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html)) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- A broken kprobe shows as "function not found", as "Could not insert probe ... -2" in dmesg, or as empty output. Output that looks plausible but is wrong is the worst case. (BPF Performance Tools, ch. 1 Introduction, 1.7) (BPF Performance Tools, ch. 4 BCC, 4.12.6) ([Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=oc9000dM9-k&t=1684s), 00:28:04)
- Bytecode compiled without CO-RE can load on another kernel and silently read wrong struct offsets. Tools that only read tracepoint arguments are portable. ([BPF binaries: BTF, CO-RE, and the future of BPF perf tools](https://www.brendangregg.com/blog/2020-11-04/bpf-co-re-btf-libbpf.html))

| Old target | Use instead | Since |
|---|---|---|
| `sys_read`, `SyS_*` kprobes | `__x64_sys_*`, or better `syscalls:` tracepoints (not from Gregg's material: a note on later Linux changes, still to be confirmed) ([bpftrace (DTrace 2.0) for Linux 2018](https://www.brendangregg.com/blog/2018-10-08/dtrace-for-linux-2018.html)) | 4.17 |
| `syscalls:sys_enter_open` | `sys_enter_openat`; both exist on 6.8 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8), glibc calls openat (not from Gregg's material: a note on later Linux changes, still to be confirmed) | glibc |
| `do_sys_open` | `do_sys_openat2` (not from Gregg's material: a note on later Linux changes, still to be confirmed); `do_sys_open` still exists on 6.8 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) | 5.6 |
| `blk_account_io_*`, `blk_start_request` | `block:block_rq_issue/complete`, `block:block_io_start/done` (6.5) (not from Gregg's material: a note on later Linux changes, still to be confirmed); `blk_start_request` is gone and `blk_account_io_*` is not attachable on 6.8 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) | 5.0 / 6.5 |
| `__alloc_fd`, `__close_fd` | reworked; `alloc_fd` (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) | 5.11 |
| `tcp_drop()` | `skb:kfree_skb` with its `reason` field (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) | ~5.17 |
| `mark_page_accessed`, `__page_cache_alloc` | `__page_cache_alloc` is gone, `mark_page_accessed` remains and `cachestat()` exists on 6.8 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8); cachestat-style kprobes break on folio functions (not from Gregg's material: a note on later Linux changes, still to be confirmed) | 6.x |
| `ext4_readpages` | `ext4_readahead` (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) | ~5.8 |
| `finish_task_switch` | `sched:` tracepoints (may be inlined or `.isra.0`) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) | varies |
| `cap_capable(..., int audit)` | `opts` bitmask argument (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) | ~5.1 |
| deadline, noop, cfq | `mq-deadline` (`dd_*`), `bfq_*`, `kyber_*` (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) | 5.0 |

```sh
# group 1
grep -w FUNC /proc/kallsyms
grep -w FUNC /sys/kernel/tracing/available_filter_functions
cat /sys/kernel/tracing/events/SUBSYS/EVENT/format
```

```sh
# group 2
# overhead: listing only, negligible.
bpftrace -l 'tracepoint:block:*'
bpftrace -lv tracepoint:sock:inet_sock_set_state
perf list 'sched:*'
```

## 12. Overhead budget for kernel tracing

Before tracing, multiply event rate by per-event cost and spread it across all CPUs. The rate is the main unknown, so count the event for one second first. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1) (Systems Performance 2e, ch. 15 BPF, 15.2.5)

| Event rate | Cost class |
|---|---|
| ≤1k/s (exec, opens, disk I/O, new TCP sessions) | negligible (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) |
| ~10k/s (VFS) | measurable (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) |
| 10k-100k/s (syscalls, packets) | significant (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) |
| millions/s (allocations, locks, scheduler) | expensive; aggregate in kernel, short runs (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) (BPF Performance Tools, ch. 14 Kernel) |

- Per-event costs measured 2019-2020: kprobe ~76 ns, tracepoint ~96 ns, kretprobe ~212 ns, kernel stack key ~340 ns, per-event printf ~850 ns, uprobe ~1.3 us. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.2) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.6)
- Printing each event costs 4-10x an in-kernel aggregate, so emit per-event output only well under about 1,000/s. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.2) ([Linux eBPF Stack Trace Hack](https://www.brendangregg.com/blog/2016-01-18/ebpf-stack-trace-hack.html))
- `syscalls:sys_enter_*` attaches over 300 probes, `raw_syscalls:sys_enter` just one; bpftrace capped wildcards at 512 probes by default. (BPF Performance Tools, ch. 6 CPUs, 6.3.10) (BPF Performance Tools, ch. 5 bpftrace, 5.8)
- Avoid feedback loops such as tracing writes while the tool writes, tracing TCP over your SSH session, or tracing ext4 while logging to ext4. Exclude the tracer's PID or write output somewhere untraced. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.11) ([USENIX/LISA 2014 New Tools and Old Secrets (perf-tools)](https://www.brendangregg.com/blog/2015-03-17/usenix-lisa-2014-linux-ftrace-perf-tools.html))

## 13. BPF programs, leftover probes and tracing prerequisites

- BPF programs are kernel software that `ps`, `top` and `lsmod` cannot show. In 2019 Netflix servers ran about 15 and Facebook servers about 40, so list them when kernel CPU or memory is unexplained. ([BPF: A New Type of Software](https://www.brendangregg.com/blog/2019-12-02/bpf-a-new-type-of-software.html)) ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=2480s), 00:41:20)
- `bpftool perf` maps PIDs to attach points. A program lacking a jited size runs interpreted, unless the kernel has `CONFIG_BPF_JIT_ALWAYS_ON`. (BPF Performance Tools, ch. 2 Technology Background, 2.3.4) (BPF Performance Tools, appendix E BPF Instructions) (BPF Performance Tools, ch. 11 Security, 11.1.3)
- Passing the verifier makes a program safe, not efficient; stage agent updates through canaries. ([No More Blue Fridays](https://www.brendangregg.com/blog/2024-07-22/no-more-blue-fridays.html))
- Leftover probes keep costing CPU. Read `kprobe_events` and `kprobe_profile`: high hits mean live probes, nonzero misses mean lost events. Since 4.17, BCC's fd-based probes disappear when the tool crashes. (Systems Performance 2e, ch. 14 Ftrace, 14.6) (BPF Performance Tools, ch. 4 BCC, 4.12.7)
- Ftrace is effectively single-user: confirm `current_tracer` is `nop` before starting, or use `instances/`. tracefs is at `/sys/kernel/tracing`, or `/sys/kernel/debug/tracing` on older systems. (Systems Performance 2e, ch. 14 Ftrace, 14.2) ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g&t=733s), 00:12:13)
- Required configs: `CONFIG_BPF`, `CONFIG_BPF_SYSCALL`, `CONFIG_BPF_EVENTS`, `CONFIG_BPF_JIT`, plus BTF at `/sys/kernel/btf/vmlinux`, on by default since Ubuntu 20.10, Fedora 30 and RHEL 8.2. (BPF Performance Tools, ch. 4 BCC, 4.3) ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html))
- Privileges: root or `CAP_SYS_ADMIN`, or from 5.8 `CAP_BPF` plus `CAP_PERFMON` (not from Gregg's material: a note on later Linux changes, still to be confirmed). Also check `perf_event_paranoid` (2 blocks unprivileged kernel profiling), `kptr_restrict` (0 exposes kernel symbols) and unprivileged BPF; Ubuntu 24.04 showed 4, 1 and 2, so defaults differ (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). Containers usually lack these, so trace from the host. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=870s), 00:14:30)
- Kernel frames shown as `[unknown]` or raw hex point to a privilege or symbol setting you can change, not a hard limit. One community skill reports that `kptr_restrict` 1 hides kernel addresses, 2 hides them more broadly, and 1 is a common default (lab check pending). ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) ([caomengxuan666/perf-skills](https://github.com/caomengxuan666/perf-skills))
- Secure Boot lockdown can block tracefs and kprobes. On older kernels, a BPF load failing on memory means `RLIMIT_MEMLOCK` is too low. (not from Gregg's material: a note on later Linux changes, still to be confirmed) (BPF Performance Tools, appendix D C BPF)
- Before any incident, install perf built for the running kernel (the linux-tools package for `uname -r`), BCC and bpftrace, and try each once. ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=1060s), 00:17:40) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=669s), 00:11:09) (Systems Performance 2e, ch. 4 Observability Tools, 4.1.2)

```sh
# group 1
cat /sys/kernel/tracing/current_tracer
cat /sys/kernel/tracing/kprobe_events
cat /sys/kernel/tracing/kprobe_profile
ls -l /sys/kernel/btf/vmlinux
grep -E 'CONFIG_BPF|CONFIG_DEBUG_INFO_BTF|CONFIG_FTRACE|CONFIG_PSI|CONFIG_SCHEDSTATS|CONFIG_LOCK_STAT' /boot/config-KVER
cat /proc/sys/kernel/perf_event_paranoid
cat /proc/sys/kernel/kptr_restrict
cat /proc/sys/kernel/unprivileged_bpf_disabled
cat /proc/sys/net/core/bpf_jit_enable
```

```sh
# group 2
# overhead: bpftool listing is negligible; strace adds ptrace cost only to the short bpftrace process.
bpftool prog show
bpftool perf
bpftool map list
bpftool prog dump xlated id ID
timeout 10 strace -fe bpf,perf_event_open,ioctl bpftrace -e 'tracepoint:block:block_rq_issue { @[comm] = count(); } interval:s:2 { exit(); }'
```

```sh
# group 3
# Per-program run time and count (5.1+). Small overhead while on. Rollback: the next line after bpftool.
sysctl -w kernel.bpf_stats_enabled=1
bpftool prog show
sysctl -w kernel.bpf_stats_enabled=0
# Optional accounting. Rollback: sysctl -w kernel.task_delayacct=0 and sysctl -w kernel.sched_schedstats=0
sysctl -w kernel.task_delayacct=1
sysctl -w kernel.sched_schedstats=1
# Last resort: clears ALL Ftrace state, other users' tracers included. No rollback; restart those tools.
reset-trace -F -v
```

## 14. Kernel bugs, oopses and signals

- A Linux oops can kill one process while the system keeps running, so check dmesg first. On LTS kernels an oops is almost always a known bug; search for it, or else report to the subsystem list in MAINTAINERS. ([Solaris to Linux Migration 2017](https://www.brendangregg.com/blog/2017-09-05/solaris-to-linux-2017.html))
- If each oops names a different process, compare their stacks and suspect a driver corrupting kernel memory. ([OS X 10.9.3 Recurring Panics](https://www.brendangregg.com/blog/2014-05-23/osx-10.9.3-is-toxic.html))
- Symbolize only with a kernel image that matches the crashing kernel's exact version, since a mismatch produces incorrect translations. ([OS X 10.9.3 Recurring Panics](https://www.brendangregg.com/blog/2014-05-23/osx-10.9.3-is-toxic.html)) On Linux, use the vmlinux of the exact build with `decode_stacktrace.sh` or `faddr2line` on function+offset, and `crash` or `drgn` on live or dumped memory. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- If a tracing session hangs or reboots the box, suspect the tracer and collect a kdump. Test tracing features on the exact kernel build before production. ([The 3rd Annual Solaris Family Reunion: Brendan Gregg](https://www.youtube.com/watch?v=y1udlhcYhbE&t=327s), 00:05:27) ([Brendan Gregg - Linux Profiling at Netflix - SCALE 13x](https://www.youtube.com/watch?v=TnrXR6rYtQk&t=3633s), 01:00:33)
- When a process vanishes, read `core_pattern` and `ulimit -c`, get the exit signal with `exitsnoop`, then trace `signal:signal_generate` with stacks. A tgkill whose target equals the sender means the process aborted itself. ([Slack's Secret STDERR Messages](https://www.brendangregg.com/blog/2021-08-27/slack-crashes-secret-stderr.html))

```sh
# group 1
journalctl -k -b -1
cat /proc/sys/kernel/core_pattern
```

```sh
# group 2
# overhead: exits and signals are rare, so negligible. Bounded to 60 s.
timeout -s INT 10 exitsnoop -t
bpftrace -e 't:signal:signal_generate /comm == "COMM"/ { printf("%d %s%s\n", args->sig, kstack, ustack); } interval:s:10 { exit(); }'
```

## 15. Traps

- In softirq context, tracepoints report whichever task was on CPU, often `swapper/N`. Treat PID and COMM there as approximate, or attribute at the syscall or socket layer. ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html)) (Systems Performance 2e, ch. 10 Network, 10.6.12)
- Per-event output is drained from per-CPU buffers one at a time, so it is not time-ordered; add timestamps and sort. Dropped events or missing stacks mean the data is incomplete. ([BPF Internals (eBPF)](https://www.youtube.com/watch?v=_5Z2AU7QTH4&t=1848s), 00:30:48) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.12)
- Raw kprobe arguments and `retval` are u64; cast them or errnos appear as huge numbers. Hist-trigger returns are also printed unsigned. (BPF Performance Tools, ch. 5 bpftrace, 5.9.3) ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html))
- Stacks cut at 127/128 frames point to `kernel.perf_event_max_stack`; a tower of one repeated junk frame means the walk is invalid. ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html))

```sh
# group 3
# Read the current value first (often 127). Rollback: sysctl -w kernel.perf_event_max_stack=OLD
sysctl -w kernel.perf_event_max_stack=1024
```

## Conflicts and changes

- strace slowdown: an order of magnitude (dd 73x) in (Systems Performance 2e, ch. 5 Applications, 5.5.4) (2020); about 442x in ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html)) (2014); about 62x in ([Linux perf Examples](https://www.brendangregg.com/perf.html)) (undated); 100-1000x in ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1294s), 00:21:34) (2019). These are different workloads.
- BPF instruction limit raised from 4K to 1 million: in 5.2 per (BPF Performance Tools, ch. 2 Technology Background, 2.3.11) (2019), with no version given in ([Extended BPF: A New Type of Software](https://www.youtube.com/watch?v=7pmXdG8-7WU)) (2019), but 5.3 per ([BPF Theremin, Tetris, and Typewriters](https://www.brendangregg.com/blog/2019-12-22/bpf-theremin.html)) (2019).
- Bounded loops: 5.3 per (Systems Performance 2e, ch. 3 Operating Systems, 3.4.1) (2020); 5.2 per ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=1564s), 00:26:04) (2019).
- BPF kprobe support: 3.19 per (Systems Performance 2e, ch. 3 Operating Systems, 3.4.1) (2020); 4.1 per ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g)) (2016) and ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=1634s), 00:27:14) (2017).
- BPF stack traces: support had just landed in net-next and was hoped for the 4.5 series per ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/)) (2016).
- Hist triggers: 4.7 per ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html)) (2016); a 2018 slide said 4.17 ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo)) (2018), flagged as an error.
- KPTI arrival: testing on 4.14.11 and 4.14.12, with full PCID support introduced in 4.14, per ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html)) (2018); 4.15 with backports per ([CPU utilization is WRONG](https://www.youtube.com/watch?v=QkcBASKLyeU&t=273s), 00:04:33) (2018).
- KPTI cost: 0.1-6% in production per (Systems Performance 2e, ch. 3 Operating Systems, 3.4.3) (2020); 1% to over 800% per ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html)) (2018).
- KPTI worst-case microbenchmark: over 800% per ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html)) (2018); as bad as 600% slower at ~10M syscalls/s per ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo&t=2295s), 00:38:15) (2018) and about 600% per ([#Linux Performance 2018 - Brendan Gregg - #Percona Live 2018](https://www.youtube.com/watch?v=3jhl0v8MuDg&t=447s), 00:07:27) (undated).
- TLB walk share in the KPTI worst case: about 27% DTLB and 22% ITLB per (BPF Performance Tools, ch. 6 CPUs, 6.2.2) (2019); 27% plus 23% per ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html)) (2018).
- Xen-to-tsc latency gain of 43%: "average latency" per ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=2060s), 00:34:20) (2017) and ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1939s), 00:32:19) (2014); "write latency" per ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) (2021).
- `tcp_drop()` removal: about 5.17 or about 5.19/6.0, depending on the account (not from Gregg's material: a note on later Linux changes, still to be confirmed). The file says ~5.17 and points to `skb:kfree_skb` reasons.
- Tracepoint cost thresholds: ~10k/s "measurable" per (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) (2019), but negligible below 10k/s and measurable above 100k/s per (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5) (2020). The file uses the BPF book's classes.
- Uprobe cost: ~1.3 us per (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.2) (2019), ~1.2 us per ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=2985s), 00:49:45) (2022), 2-2.5 us per ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=626s), 00:10:26) (undated); 6.x optimized uprobes. The file uses the book's value and says to re-measure.
- Lock-stat option name: `CONFIG_LOCK_STAT` in (BPF Performance Tools, ch. 14 Kernel, 14.3.4) (2019); `CONFIG_LOCK_STATS` in ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) (2013) and (Systems Performance 2e, appendix A USE Method: Linux) (2020). The file uses `CONFIG_LOCK_STAT`.
- tracefs path: `/sys/kernel/debug/tracing` in (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5) (2020), ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y)) (2014, which notes debugfs may need mounting) and ([BPF Observability](https://www.brendangregg.com/Slides/NetConf_BPF_observability.pdf)) (undated). The file uses `/sys/kernel/tracing` with the old path as fallback.
- NUMA balancing: disabled as a workaround in ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=2685s), 00:44:45) (2016) and ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1846s), 00:30:46) (2017); measure-then-test in (BPF Performance Tools, ch. 14 Kernel, 14.4.11) (2019). The file measures first and only then tests with it off.
- Mutex contention: `mlock.bt`/`mheld.bt` in (BPF Performance Tools, ch. 14 Kernel, 14.4.5) (2019); `lock:contention` tracepoints exist but Ubuntu's perf cannot do `-b` (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8).
- Defaults changed since the books: delay accounting and schedstats are off on 6.8 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8); the version numbers (~5.14, 4.6, sched_debug ~5.13) and EEVDF in 6.6 are untested (not from Gregg's material: a note on later Linux changes, still to be confirmed).
- §4 `softirqs` command: the reference ran `softirqs -d 10 1`, using `-d` as if it set a duration, alongside `hardirqs 10 1` for per-type time (BPF Performance Tools, ch. 6 CPUs, 6.3.13 6.3.14). In current BCC, `-d` is a flag that switches output to time-distribution histograms and takes no value; duration comes from the positional interval and count ([iovisor/bcc](https://github.com/iovisor/bcc), man/man8/softirqs.8). Changed to `softirqs 10 1`.
- §13 `reset-trace` command: the reference ran `reset-trace -v` under a comment saying it clears all Ftrace state, other users' tracers included (Systems Performance 2e, ch. 14 Ftrace, 14.2). In current BCC, `-v` only adds verbose output, and resetting tracing facilities that BCC does not use (ftrace) needs `-F` (force) ([iovisor/bcc](https://github.com/iovisor/bcc), man/man8/reset-trace.8). Added `-F` so the command does what its comment says: `reset-trace -F -v`. The block was already group 3, so its group is unchanged.
