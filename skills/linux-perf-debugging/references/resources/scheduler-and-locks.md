# Scheduler latency and lock contention

## When to load this file

Read this file when threads are runnable but not running, or when request latency is high and CPU profiles do not explain it. Other triggers are a high load average, `vmstat` `r` above the CPU count, odd context-switch or migration rates, or a container or VM that is slow while the host has idle CPU. Load it too when some CPUs are hot while others idle, when throughput falls as threads or CPUs are added, or when you suspect futex, mutex, spin-lock or kernel-lock contention, including a global lock that stalls every thread at once.

## 1. Check first: cheap counters

Start with the basic counter checklist. Bring in BPF tools only afterwards, to drill down. ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=1192s), 00:19:52) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=651s), 00:10:51)

```sh
# group 1
uptime
vmstat 1 5
mpstat -P ALL 1 5
sar -q 1 5
sar -w 1 5
pidstat -w 1 5
pidstat -t -u -p PID 1 5
cat /proc/pressure/cpu
cat /proc/PID/task/TID/schedstat
cat /proc/PID/sched
grep ctxt /proc/PID/status
ps -eLo pid,tid,psr,stat,wchan:32,comm
cat /sys/fs/cgroup/CGROUP/cpu.stat
cat /sys/fs/cgroup/CGROUP/cpu.max
cat /sys/fs/cgroup/CGROUP/cpu.pressure
cat /sys/fs/cgroup/CGROUP/cpuset.cpus.effective
taskset -cp PID
cat /proc/sys/kernel/sched_schedstats
cat /proc/sys/kernel/task_delayacct
```

The schedstat counters are cumulative. Read them twice and subtract.

```text
/proc/PID/task/TID/schedstat:   ON_CPU_NS   RUNQUEUE_WAIT_NS   TIMESLICES
```
([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html)) ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A))

| Signal | Meaning | Next |
|---|---|---|
| `vmstat` `r` stays above the CPU count | On Linux `r` includes running tasks, so compare it with the CPU count, not zero. Skip the first line, which is a since-boot summary | Section 4 (Systems Performance 2e, ch. 6 CPUs, 6.6.2) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) ([Performance Analysis for BSD](https://www.youtube.com/watch?v=uvKMptfXtdo&t=443s), 00:07:23) |
| `sar -q` runq-sz above the CPU count | Same signal as `r`, and sar can also read it from archives | Use it to look back at earlier periods (Systems Performance 2e, appendix B sar Summary) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html)) |
| High load, low CPU, `b` > 0 or D tasks | Linux load also counts D-state tasks (disk, NFS, some kernel locks) | `offcputime --state 2`, section 8 ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) (Systems Performance 2e, ch. 6 CPUs, 6.6.1) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=151s), 00:02:31) |
| 1-min load vs 15-min load | Higher means rising. Much lower means the problem has already passed | Glance briefly, then confirm with latency metrics ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=987s), 00:16:27) ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) |
| PSI `some` in `/proc/pressure/cpu` (4.20+) | Share of time at least one task waited for a CPU. A CPU `full` line depends on the kernel | Per cgroup: `cpu.pressure` (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) ([The USE Method](https://www.brendangregg.com/usemethod.html)) |
| schedstat field 2 grows | The task is waiting for a CPU instead of running | Section 4, then cgroup limits (Systems Performance 2e, appendix A USE Method: Linux) (Systems Performance 2e, ch. 5 Applications, 5.4.5) |
| High involuntary switches (`nvcswch/s`) | The task was switched out involuntarily (preempted) | runqlat, `cpu.stat` (not from Gregg's material: a note on later Linux changes, still to be confirmed) (Systems Performance 2e, appendix D Solutions to Selected Exercises) |
| High voluntary switches (`cswch/s`) | The task gave up the CPU voluntarily | Section 8 (not from Gregg's material: a note on later Linux changes, still to be confirmed) (Systems Performance 2e, appendix D Solutions to Selected Exercises) |
| `sar -w` cswch/s has changed | Only meaningful against this host's own baseline | Switch stacks (Systems Performance 2e, appendix B sar Summary) |
| One CPU hot in mpstat | Either one hot thread or IRQ/softirq work (`%irq`, `%soft`) | Section 6 ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html)) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=581s), 00:09:41) |
| `%steal`/`st` above zero in a guest | The hypervisor is taking CPU from the guest | see environments/cloud-and-vms ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=427s), 00:07:07) |
| `nr_throttled`, `throttled_usec` rising | The quota adds latency even while host CPUs are idle | Section 5 ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=409s), 00:06:49) ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2194s), 00:36:34) |

Prerequisites:
- Schedstats need CONFIG_SCHEDSTATS and `/proc/PID/sched` needs CONFIG_SCHED_DEBUG. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.1) On newer kernels the per-task schedstat file depends on CONFIG_SCHED_INFO. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Some `/proc/PID/sched` fields need `kernel.sched_schedstats=1`. (not from Gregg's material: a note on later Linux changes, still to be confirmed) The scheduler debug dump is at `/sys/kernel/debug/sched/debug`, but no per-task `wait-time` field was seen there and `wait_sum` stayed 0 on a short check. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Delay accounting (`getdelays -dp PID`, which reports per-task CPU delay) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.3) is disabled by default on 6.8. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) It has been off since about 5.14 and reads zero until you enable it. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Inside a container, mpstat and other tools built on `/proc/stat` report the whole host. Use the cgroup files to see your own share. ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=242s), 00:04:02)

## 2. Frame the time by thread state

Divide each thread's time into on-CPU run time, scheduler delay (runnable after a wakeup or preemption, but not yet on a CPU) and wait time (blocked off-CPU). Only scheduler delay reflects CPU contention. Large wait time calls for off-CPU analysis. ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html)) ([Linux perf Examples](https://www.brendangregg.com/perf.html)) (BPF Performance Tools, ch. 6 CPUs, 6.3.3)

| State | Linux evidence | Go to |
|---|---|---|
| On-CPU | schedstat field 1, `pidstat -u`. This time may be spent spinning on a lock | see techniques/flame-graphs ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |
| Runnable | schedstat field 2, `pidstat` %wait, runqlat, `perf sched` | Section 4, plus cgroup limits (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |
| Lock | futex frames in off-CPU stacks, klockstat, pmlock/pmheld, offwaketime | Section 9 (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html)) |
| Uninterruptible (D) | Uninterruptible sleep, such as disk I/O. On Linux: `offcputime --state 2` ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) | resources/disk-and-fs ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html)) |
| Sleeping | Trace `nanosleep`, e.g. naptime.bt (BPF Performance Tools, ch. 13 Applications, 13.2.15), plus `clock_nanosleep` on newer glibc (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) | Analyze the reason and duration of the sleeps (Systems Performance 2e, ch. 5 Applications, 5.4.5) |
| Yield | A high `sched_yield` rate | stackcount it to look for a spin/yield loop (BPF Performance Tools, ch. 13 Applications, 13.2.7) |
| Idle | Condvar, epoll, accept or keep-alive reads in pool threads | Filter these out. They are not contention ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) (Systems Performance 2e, ch. 5 Applications, 5.4.5) |

- When Runnable is more than about 10% of thread time, remove it first, because it skews every other state. ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
- Bound the possible gain with 1/(1 - fraction). A thread 80% blocked on a lock could be up to 5x faster, and one that is 90% runnable up to 10x. ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:02:11) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=2289s), 00:38:09)
- Break any "time spent in component X" metric into thread states. If X's threads are mostly Runnable, the time is going to other processes or tenants. ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2312s), 00:38:32)
- I/O latency timed in the application also contains the run-queue wait after the wakeup. Rule out CPU saturation before you trust it. ([File System Latency: part 3](https://www.brendangregg.com/blog/2011-05-18/file-system-latency-part-3.html)) ([Breaking Down MySQL/Percona Query Latency with DTrace 5](https://www.youtube.com/watch?v=SftdlDkSP7o&t=548s), 00:09:08)
- If a runtime schedules its own user-level threads, the kernel cannot see them, so trace the runtime's scheduler instead. ([part 1 (part 2)](https://www.youtube.com/watch?v=mwL_WXeH2IU&t=1793s), 00:29:53)

## 3. Budget overhead before tracing

Busy hosts see from 100k to over 1M scheduler events per second. Estimate tracing cost as event rate times cost per event. (Systems Performance 2e, ch. 15 BPF, 15.2.5) ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2294s), 00:38:14) (BPF Performance Tools, ch. 6 CPUs, 6.3.3)

```sh
# group 2
# Counting only (in-kernel): low overhead, 5 s.
perf stat -e context-switches,cpu-migrations -a -- sleep 5
perf stat -e sched:sched_switch -a -I 1000 -- sleep 5
perf stat -A -e sched:sched_switch -a -- sleep 5
perf stat -e cs -p PID -I 1000 -- sleep 5
```

- With `-I`, ignore the partial final row. `-A` splits the counts per CPU. On shared hosts use `-p PID` so other tenants do not skew the result. ([perf Counting](https://www.brendangregg.com/blog/2014-07-03/perf-counting.html)) (Systems Performance 2e, ch. 16 Case Study, 16.1.6)

| Rate or tool | Expected cost |
|---|---|
| Under ~10k events/s | Negligible (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5) |
| ~100k-1M events/s | Measurable. Keep runs short and filter by PID (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5) ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2685s), 00:44:45) |
| runqlen, profile, threaded.bt | Fixed-rate sampling, negligible and safe in production (BPF Performance Tools, ch. 6 CPUs, 6.3.4) ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2376s), 00:39:36) |
| runqlat, runqslower, cpudist, offcputime | They hook every switch or wakeup and can exceed 10% on very busy hosts, even when nothing is printed (BPF Performance Tools, ch. 6 CPUs, 6.1.2) (BPF Performance Tools, ch. 6 CPUs, 6.3.5) |
| offcputime, 2022 figure | About 1-2% CPU at 1-2M switches/s ([BPF observability tools update](https://www.youtube.com/watch?v=R3g9BdbfwnE&t=1535s), 00:25:35) |
| wakeuptime, offwaketime | Cost more than offcputime because wakeups are traced too ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/)) |
| pidnss.bt | Kprobes on the context switch path (finish_task_switch). Overhead can become significant for busy I/O workloads (BPF Performance Tools, ch. 15 Containers, 15.3.2) |
| `perf sched record` and switch-stack `perf record` | Every event goes to disk. One test lost 9% throughput at 102k switches/s and then needed long post-processing ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) |
| pthread uprobes | 1.3-2.5 µs per call. Overhead can be significant because the calls are very frequent (about 44k-49k/s in one example) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.7) (BPF Performance Tools, ch. 13 Applications, 13.2.14) |
| mlock.bt, mheld.bt | Can have significant overhead on busy workloads because mutex_lock() is called frequently (BPF Performance Tools, ch. 14 Kernel, 14.4.5) |

Work up the ladder in order: counts, then in-kernel BPF summaries, and `perf sched record` only when you need every event. ([Linux perf Examples](https://www.brendangregg.com/perf.html)) ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html)) At high switch rates begin with very short windows (even 0.1 s), and lengthen them while you watch request rate and latency. Compare throughput with and without the tool. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=2560s), 00:42:40)

Packaging: Ubuntu ships BCC tools with a `-bpfcc` suffix (`runqlat-bpfcc`). (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Fedora and RHEL install them in `/usr/share/bcc/tools`. (not from Gregg's material: a note on later Linux changes, still to be confirmed) The `*.bt` tools below come from the BPF Performance Tools book. (BPF Performance Tools, ch. 13 Applications, 13.2.14) (BPF Performance Tools, ch. 14 Kernel, 14.4.5) Options differ between BCC and libbpf-tools builds, so run `-h` first. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

## 4. Quantify CPU saturation: run-queue latency

The primary saturation metric is run-queue latency, measured from wakeup or preemption until the thread runs, because it shows how much the wait costs. Queue length is secondary: use it for cheap monitoring and use latency to quantify. (BPF Performance Tools, ch. 6 CPUs, 6.3.3) (BPF Performance Tools, ch. 6 CPUs, 6.3.4) ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) CPU profilers are blind to this time. When on-CPU profiles leave tail latency unexplained, run runqlat on that PID. ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html))

1. **Watch cheaply** with `runqlen` (99 Hz sampling). Its `-O` occupancy, the share of time with waiters, can serve as a single alert metric. (BPF Performance Tools, ch. 6 CPUs, 6.3.4) (Systems Performance 2e, ch. 6 CPUs, 6.6.17)
2. **Quantify** with a short `runqlat` run. Options: `-m` for ms, `-P` per PID, `-L` per TID, `-p PID`, `--pidnss` per PID namespace, `-T` for timestamps. (BPF Performance Tools, ch. 6 CPUs, 6.3.3) ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html))
3. **Catch single waits** with `runqslower MIN_US`, which prints each wait over the threshold (default 10000 µs) with comm and PID. (BPF Performance Tools, ch. 6 CPUs, 6.3.5)
4. **Check balance** with `runqlen -C`, cpuwalk and `mpstat -P ALL`. `cpuunclaimed` shows CPUs idling while work is queued elsewhere, which means a balancing or affinity problem, not a lack of capacity. (BPF Performance Tools, ch. 6 CPUs, 6.3.17) (Systems Performance 2e, ch. 15 BPF, 15.1.3)
5. **Characterize slices** with `cpudist`, a histogram of on-CPU time per wakeup (`-O` gives off-CPU time). Pair it with runqlat. (BPF Performance Tools, ch. 6 CPUs, 6.3.6) ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html))
6. **Find the consumers** once saturation is confirmed: see resources/cpu and techniques/flame-graphs. (Systems Performance 2e, ch. 6 CPUs, 6.5.1)

```sh
# group 2
# runqlen: 99 Hz sampling, negligible.
runqlen 10 1
runqlen -C 10 1
runqlen -O 10 1
# Per-event tools: measurable above 100k switches/s; 10 s.
runqlat -m 10 1
runqlat -P 10 1
runqlat -p PID 10 1
runqlat --pidnss -m 10 1
cpudist -m -P 10 1
cpudist -O -p PID 10 1
timeout -s INT 10 runqslower 10000
timeout -s INT 10 cpuunclaimed
```

| Histogram shape | Reading |
|---|---|
| Mode in single- or double-digit µs with a thin tail | Healthy. Example: 48 CPUs at 42% busy gave a 2-15 µs mode with rare 8-16 ms outliers (BPF Performance Tools, ch. 6 CPUs, 6.3.3) ([Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=oc9000dM9-k&t=1211s), 00:20:11) |
| Over 100k events, only 5 in 4-8 ms | Rules out scheduler latency (a Netflix reference) ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=1801s), 00:30:01) |
| Second mode in the 16-65 ms range | Threads wait out other threads' slices: saturation, pinning, share contention or a scheduler problem ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html)) ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=2471s), 00:41:11) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=2165s), 00:36:05) |
| Large 16-32 ms mode | Clearly bad (BPF Performance Tools, ch. 3 Performance Analysis, 3.4.10) |
| Successive intervals look identical | Sustained saturation rather than a burst. Fix capacity, limits or placement ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html)) |
| High latency without clear saturation | Can reveal inefficient kernel scheduling, for example on multi-NUMA systems. Split with `-P`/`-L`, then check affinity and pinning ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html)) ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2234s), 00:37:14) |
| Tail reaching seconds while CPU has headroom | A scheduler problem, not a capacity shortfall ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=2489s), 00:41:29) |
| cpudist slices of a few µs with high switch rates | Switch overhead and cold caches (BPF Performance Tools, ch. 6 CPUs, 6.3.6) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=431s), 00:07:11) |
| cpudist mode at 4-15 ms | Full quanta used up and threads preempted. Confirm oversubscription with runqlat (BPF Performance Tools, ch. 6 CPUs, 6.3.6) |
| runqlen 0 mostly, 1 in about 0.4% of samples | The running task is excluded, so 1 already means a waiter (BPF Performance Tools, ch. 6 CPUs, 6.3.4) |

- Do not collapse the histogram into an average, which hides the saturation mode. Compare it with an idle baseline of the same host. ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html))
- Coarse intervals hide bursts. A minute at 20% CPU can be 10 s at 100% followed by idle, and 1 s data can miss stalls of hundreds of ms. ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2130s), 00:35:30) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=2299s), 00:38:19) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=1239s), 00:20:39)
- A run-queue latency heat map separates periodic bursts from a steady outlier band, which a single histogram cannot. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.1.2)
- On 2-way SMT, sibling threads compete above about 50% CPU, so per-thread speed drops before the CPUs look full. Use `lscpu -e` to map CPUs to cores. (Systems Performance 2e, ch. 16 Case Study, 16.1.3) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=84s), 00:01:24) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=109s), 00:01:49)

## 5. Quotas, shares and steal

For the full treatment see environments/containers-cgroups and environments/cloud-and-vms. Scheduler-specific checks:

- Treat a quota as a resource. Utilization is usage over the cap, and saturation is the throttle counters, read as deltas between two samples. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=628s), 00:10:28) ([Container Performance Analysis at DockerCon 2017](https://www.brendangregg.com/blog/2017-05-15/container-performance-analysis-dockercon-2017.html))
- On v2, compare `nr_throttled` with `nr_periods` and watch `throttled_usec`. (BPF Performance Tools, ch. 15 Containers, 15.2.6) The cpuacct.* names are absent on v2. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) v1 used `throttled_time` in ns. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- A cap can sit on an ancestor cgroup, so read `cpu.max` and `cpu.stat` at each level up the tree (lab check pending). ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))
- Throttled time divided by `nr_throttled` gives the mean stall per throttle event, about 52 ms in one example. ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=1872s), 00:31:12)
- Usage that sits right at the cap is not proof of throttling, since it can simply equal the number of hot threads. Check the counter, or raise the cap as a test. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1630s), 00:27:10)
- Under a cap, more threads can mean less throughput. One test went from 4.54 to 1.96 Gbit/s when moving from 4 to 8 threads. ([Virtualization Performance: Zones, KVM, Xen](https://www.brendangregg.com/blog/2013-01-11/virtualization-performance-zones-kvm-xen.html))

Reverse diagnosis, in order:
1. Throttled time is growing: the hard cap is the limit. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1705s), 00:28:25) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=2044s), 00:34:04)
2. Throttled time and involuntary switches are both flat: not CPU-limited, so look at the application or at off-CPU causes. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1705s), 00:28:25)
3. Involuntary switches are rising while the host has idle CPU: something unusual, such as interrupts, is preempting the tasks. ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=2135s), 00:35:35)
4. No idle CPU and the neighbors are idle: this container alone needs more CPU than the host has. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1781s), 00:29:41)
5. No idle CPU and the neighbors are busy: share contention. Look for a millisecond mode in `runqlat --pidnss`, and find a PID's namespace with `ls -l /proc/PID/ns/pid`. ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=2479s), 00:41:19) (BPF Performance Tools, ch. 15 Containers, 15.3.1)

- Weights (`cpu.shares` on v1, `cpu.weight` on v2) only apply under contention. The ceiling is your weight over the busy cgroups' weights, and the floor is your weight over all allocated weights. (not from Gregg's material: a note on later Linux changes, still to be confirmed) ([Zone examples](https://www.brendangregg.com/zones.html))
- With shares, utilization can drop while performance gets worse, because a neighbor has taken the burst headroom. ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=679s), 00:11:19)
- `pidnss.bt` counts switches across PID namespaces. High counts confirm CPU sharing with neighbors. The bpftrace `cgroup` builtin (4.18+) can key latency by cgroup instead. (BPF Performance Tools, ch. 15 Containers, 15.3.2) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac))
- On KVM, vCPUs are host threads. Check the run-queue latency of the qemu threads from the host, and run `perf kvm stat live`. ([Virtualization Performance: Zones, KVM, Xen](https://www.brendangregg.com/blog/2013-01-11/virtualization-performance-zones-kvm-xen.html)) ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=2556s), 00:42:36)

## 6. Imbalance, affinity, migrations, cross calls

- Some CPUs busy while others idle usually comes from a thread pool smaller than the CPU count, cpuset or affinity limits, a single-threaded bottleneck, or IRQ affinity. (BPF Performance Tools, ch. 6 CPUs, 6.2.1) ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([Utilization Heat Maps](https://www.brendangregg.com/HeatMaps/utilization.html))
- For a hot CPU, check whether the time is `%usr`/`%sys` (profile it with `perf top -C N`) or `%irq`/`%soft` (compare `/proc/interrupts` and `/proc/softirqs`, then review IRQ affinity, RSS/RPS and irqbalance). The relief is to parallelize the work or move the IRQ load. ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=581s), 00:09:41) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html))
- High Runnable time with every CPU saturated makes the waiting thread a victim. Profile the top CPU consumers on the host. ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
- Containers pinned to the same CPUs while others sit idle create scheduler latency. Stale bindings may also clash with IRQ affinity or span sockets after hardware changes. (Systems Performance 2e, ch. 5 Applications, 5.2.7)
- Migrations cool caches and the TLB. Count them with `perf stat -e cpu-migrations`. A per-CPU histogram of samples shows a single thread wandering. ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1358s), 00:22:38) ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=583s), 00:09:43)
- In some operating systems, frequent mmaps hurt through synchronous TLB shootdowns and CPU cross-calls, which show up in CPU flame graphs. ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=3859s), 01:04:19) On Linux, IPIs appear as the `CAL`, `TLB` and `RES` rows in `/proc/interrupts`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Legacy (Solaris): over 10,000 cross calls per second in mpstat's per-CPU `xcal` column is a high rate worth investigating; on Linux compare the per-CPU `CAL` counts. ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=366s), 00:06:06)

```sh
# group 1
grep -E 'CAL|TLB|RES' /proc/interrupts
cat /proc/softirqs
ps -eLo pid,tid,psr,pcpu,comm
```

```sh
# group 2
# 99 Hz sampling: negligible; 10 s.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
timeout -s INT 10 bpftrace -e 'profile:hz:99 /pid == PID/ { @cpu = lhist(cpu, 0, 64, 1); }'
perf record -o $D/perf.data -C N -F 99 -g -- sleep 10
# IPI senders: kprobe on a hot path, 5 s; symbol varies by kernel.
perf list 'ipi:*'
timeout -s INT 5 bpftrace -e 'kprobe:smp_call_function_many_cond { @[kstack] = count(); }'
rm -r "$D"
```

From about 6.5, the `ipi:ipi_send_cpu` and `ipi:ipi_send_cpumask` tracepoints can replace that kprobe. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

## 7. perf sched: every event, analyzed offline

Use `perf sched` when you need every event, or when the host is about to vanish (copy `/tmp/perf.data` off first). For routine work prefer runqlat and runqlen, which summarize in the kernel and do not drop events. ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html)) (Systems Performance 2e, ch. 6 CPUs, 6.6.13) (BPF Performance Tools, ch. 6 CPUs, 6.2.5)

```sh
# group 2
# Writes every sched event (~1.9 MB/s on a busy 8-CPU host). 1-5 s.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf sched record -o $D/perf.data -- sleep 1
perf sched latency -i $D/perf.data
perf sched timehist -i $D/perf.data -MVw
perf sched map -i $D/perf.data
perf sched script -i $D/perf.data
perf record -o $D/perf.data -e sched:sched_switch -a -g -- sleep 1
# Involuntary switches only; verify prev_state encoding.
perf stat -e sched:sched_switch --filter 'prev_state == 0' -a -I 1000 -- sleep 5
rm -r "$D"
```

- `perf sched latency` gives a row per task with runtime, switches, average and maximum delay, and the time of the maximum. Use that time to find the events in `perf sched script`. Names shown are the post-exec comm. ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html)) (Systems Performance 2e, ch. 6 CPUs, 6.6.13)
- `perf sched timehist` (4.10+) has wait time, sch delay and run time columns. High sch delay means saturation, and high wait time means blocking. (BPF Performance Tools, ch. 14 Kernel, 14.3.2) ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html))
- Sanity check: `sleep 1` should show about 1000 ms wait, 0.006 ms delay and 0.27 ms run. Each line names the outgoing task, and `-n` adds the incoming one. ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html)) ([Linux perf Examples](https://www.brendangregg.com/perf.html))
- In `perf sched map`, `*` marks the CPU that switched and `.` marks idle; read the timestamp column for time. Migration `m` markers appear in the CPU column of `perf sched timehist -MV`, not in map. ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html))
- Note how often ksoftirqd, migration/N and rcu_sched take CPUs away from the application. ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html))
- The report ends with a count of lost events. `perf sched replay` only approximates the workload, so do not use it as evidence. (Systems Performance 2e, ch. 6 CPUs, 6.6.13) ([Linux perf Examples](https://www.brendangregg.com/perf.html))
- For wakeup chains between threads, record `sched:*` with trace-cmd and view the per-CPU timelines in KernelShark. (Systems Performance 2e, ch. 14 Ftrace, 14.11.5)

## 8. Why threads leave the CPU: switch stacks, off-CPU, wakeups

For the general method see methods/off-cpu and techniques/flame-graphs. Points specific to the scheduler and locks:

- Counting `sched:sched_switch` by kernel and user stack shows why threads switch. The kernel stack gives the reason and the user stack gives the code path, but these are counts, not durations. (BPF Performance Tools, appendix A bpftrace One-Liners) (Systems Performance 2e, appendix C bpftrace One-Liners)
- Switch stacks in code that should never block are involuntary preemption, which means CPU saturation. Deal with that before reading the rest. ([Java Mixed-Mode Flame Graphs at Netflix, JavaOne 2015](https://www.brendangregg.com/blog/2015-11-06/java-mixed-mode-flame-graphs.html)) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=2873s), 00:47:53) ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY))
- Stacks that end in user code with only a return-to-user kernel path (e.g. `exit_to_usermode_loop`) are slice preemptions in state 0. `--state 2` keeps only TASK_UNINTERRUPTIBLE time. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) (BPF Performance Tools, ch. 14 Kernel, 14.4.2)
- Reading off-CPU towers: `do_futex` means user lock waits, preemption means run-queue latency, nanosleep means deliberate sleeps, and pipe or socket reads mean waiting on another party. ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:09:03)
- Off-CPU, futex and lock totals are summed over all threads and can greatly exceed wall time. Idle pool threads dominate them. (BPF Performance Tools, ch. 13 Applications, 13.2.7) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=1937s), 00:32:17)
- To isolate request work, grep the folded stacks for a frame on the request path, or pass `-M 900000` to drop waits of 900 ms or more. ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=1947s), 00:32:27) (Systems Performance 2e, ch. 5 Applications, 5.5.3)
- A blocked stack shows where a thread waited but not what released it. Off-CPU graphs alone solve about 40% of cases, and about 70% when waker stacks are added. ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html)) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=2518s), 00:41:58)
- `wakeuptime` weights waker stacks by blocked time but leaves out the run-queue delay after the wakeup. `offwaketime` joins waker and blocked stacks at a `--` divider. ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html)) (BPF Performance Tools, ch. 14 Kernel, 14.4.4)
- If the waker was itself blocked, run offcputime on the waker next. kworker or softirq wakers usually relay work from a producer, so include kernel threads. (BPF Performance Tools, ch. 14 Kernel, 14.4.3) ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html))
- A task that wakes many unrelated threads through `handle_irq` was only current during the interrupt. A `swapper/N` waker with hrtimer frames is a timer. ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html)) ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html))
- Blocked time matching a fixed period points to a periodic producer such as a monitor, a cron job or a timer. ([Who is waking the waker? (Linux chain graph prototype)](https://www.brendangregg.com/blog/2016-02-05/ebpf-chaingraph-prototype.html))
- Cases: gzip blocked on a pipe from tar, which was waiting on XFS reads, so disk latency was the root cause. A parent stuck in `do_wait` exposed an agent spawning too many children. (BPF Performance Tools, ch. 14 Kernel, 14.4.3) ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:13:04)

```sh
# group 2
# Per-event tracepoint, can cost >5% at high cs; 10 s.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
timeout -s INT 10 bpftrace -e 'tracepoint:sched:sched_switch { @[kstack, ustack, comm] = count(); }'
timeout -s INT 10 stackcount -p PID t:sched:sched_switch
offcputime-bpfcc -df -p PID 10 > $D/out.stacks
offcputime -K --state 2 -f 10 > $D/out.dstate.stacks
# Wakeup tracing adds cost beyond offcputime.
wakeuptime -p PID 10
offwaketime -f -p PID 10 > $D/out.offwake
perf record -o $D/perf.data --off-cpu -p PID -- sleep 10
rm -r "$D"
```

On Ubuntu 24.04, perf ignores `--off-cpu` (no BPF skeleton); use `offcputime-bpfcc -p PID 10`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

Without BPF, sample `/proc/PID/task/*/stack` about ten times a second and count identical stacks. The cost scales with threads times rate, and you get counts rather than durations. See environments/no-bpf-fallback. ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=2210s), 00:36:50) ([FreeBSD Off-CPU Flame Graphs](https://www.brendangregg.com/blog/2015-03-12/freebsd-offcpu-flame-graphs.html))

## 9. Lock analysis

| Lock | Utilization | Saturation | Errors |
|---|---|---|---|
| Any mutex | Hold time per interval. Near 100% leaves no parallelism | Waiters or spinners, or time spent acquiring | Failed calls, deadlock, recursive acquire ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=2078s), 00:34:38) ([Performance Analysis for BSD](https://www.youtube.com/watch?v=uvKMptfXtdo&t=1005s), 00:16:45) |
| Kernel mutex | holdtime-total over acquisitions in `/proc/lock_stat` (debug kernels) | waittime-total over contentions, mlock.bt, spin profiles | Lockups and panics: use kdump and crash (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) |
| pthread mutex | pmheld.bt, or drd on test systems only | pmlock.bt, user-stack profiles | EAGAIN, EINVAL, EPERM, EDEADLK, ENOMEM, EOWNERDEAD (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) |
| Thread or connection pool | Busy threads over total; check each thread too | Requests queued for a worker | Rejected requests, failed thread creation (Systems Performance 2e, ch. 5 Applications, 5.4.4) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=1798s), 00:29:58) |

Lock tools usually report hold-time histograms, so work out the held percentage yourself. ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=2137s), 00:35:37) For every hot lock, find the holder and the reason for its long hold. That answer may lead to another lock. (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=1538s), 00:25:38)

### 9.1 Start with a CPU profile

1. A CPU profile is nearly free. It shows spin locks and the spinning phase of adaptive mutexes, but not the blocked phase, so check off-CPU time as well. (Systems Performance 2e, ch. 5 Applications, 5.4.6) (BPF Performance Tools, ch. 14 Kernel, 14.2)
2. Kernel spin contention appears as `%sys` with `native_queued_spin_lock_slowpath` under `_raw_spin_lock*`, or as `osq_lock`. The parent frames identify the lock. (BPF Performance Tools, ch. 14 Kernel, 14.4.6) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=450s), 00:07:30)
3. Merge contention scattered over many towers with a reversed (icicle) flame graph, then split it by caller. (Systems Performance 2e, ch. 6 CPUs, 6.5.4) ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=856s), 00:14:16)
4. Size the suspected lock path (20% or 0.2%?) by mousing over flame graph frames to read their sample counts and percentages. ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg&t=813s), 00:13:33) Anything above about 1% of CPU is only a floor, because the blocked time is probably much larger. ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=2691s), 00:44:51)
5. Spinning can retire many instructions without progress. A stuck service with high IPC needs a check for spin or busy-wait frames. ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=600s), 00:10:00)
6. The spin primitive itself cannot be changed. Walk down the stack to a caller you can fix or avoid. ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=886s), 00:14:46) ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=1374s), 00:22:54)

```sh
# group 2
# 99 Hz all CPUs, 10 s: low overhead.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -a -g -F 99 -- sleep 10
rm -r "$D"
```

### 9.2 Kernel locks

1. `perf lock contention -a -b` is BPF-based and relies on the `lock:contention_begin/end` tracepoints, which postdate the 2019 book. (BPF Performance Tools, ch. 14 Kernel, 14.4.5) The tracepoints exist on 6.8, but Ubuntu's perf has no BPF skeletons, so `-b` fails. Use `perf lock record -a -o lk.data -- sleep 1` then `perf lock contention -i lk.data`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
2. `klockstat` gives mutex wait and hold times with stacks. Rerun it with PID and stack filters to tie the lock to one code path before changing anything. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=344s), 00:05:44) ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1151s), 00:19:11)
3. Run `mlock.bt` and then `mheld.bt` for acquisition latency and hold time per lock address, keyed by kernel stack and comm. (BPF Performance Tools, ch. 14 Kernel, 14.4.5)
4. `funccount '*spin_lock*'` gives counts only. kretprobes on spin lock functions are not allowed (deadlock risk), so time the traceable parent functions found with stackcount. (BPF Performance Tools, ch. 14 Kernel, 14.4.6)
5. D-state off-CPU stacks containing `rwsem_down_read_failed`, `mutex_lock` or `down()` are kernel lock waits. One rwsem case involved a log daemon reading `/proc/PID/cmdline`. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html))
6. File system lock waits (`xfs_buf_lock`, inode rwsem, jbd2) do not show in disk latency. Suspect them when FS-layer latency is high while the disks are idle. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=2771s), 00:46:11)
7. Classic `perf lock` depends on debug kernel options (CONFIG_LOCKDEP, CONFIG_LOCK_STAT). ([Linux perf Examples](https://www.brendangregg.com/perf.html)) `/proc/lock_stat` needs CONFIG_LOCK_STATS=y, so check the kernel config before relying on them. (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html))

```sh
# group 1
cat /proc/lock_stat
```

```sh
# group 2
# BPF contention summary, 10 s; can drop events under heavy load.
perf lock contention -a -b -- sleep 10
klockstat -d 10
klockstat -p PID -s 5 -d 10
# Kernel mutex kprobes: costly when busy; 10 s.
timeout -s INT 10 mlock.bt
timeout -s INT 10 mheld.bt
timeout -s INT 10 funccount '*spin_lock*'
```

### 9.3 User-space (pthread) locks

1. Get the call rate with `funccount -d 1 'c:pthread_mutex_*lock'`, where `c:` means libc. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) (BPF Performance Tools, ch. 4 BCC, 4.5.3)
2. Large futex counts or times usually come from workers waiting for work. Read the stacks before calling it contention. A small syscall on the request path is often the better target. (BPF Performance Tools, ch. 13 Applications, 13.2.7)
3. `pmlock.bt PID` histograms wait time per lock address, user stack and comm. Save the output to a file. (BPF Performance Tools, ch. 13 Applications, 13.2.14) (Systems Performance 2e, ch. 5 Applications, 5.5.7)
4. `pmheld.bt PID` gives hold times. Match the addresses between the two outputs, and for unsymbolized locks read the source at the holder's function plus offset. (BPF Performance Tools, ch. 13 Applications, 13.2.14) (Systems Performance 2e, ch. 5 Applications, 5.5.7)
5. Cheaper alternatives are the libpthread USDT probes (`mutex_entry` to `mutex_acquired`, listed with `tplist -p PID`) or kprobes on the kernel futex functions. ([Linux bcc/BPF Node.js USDT Tracing](https://www.brendangregg.com/blog/2016-10-12/linux-bcc-nodejs-usdt.html)) (Systems Performance 2e, ch. 5 Applications, 5.5.7)
6. Express lock wait as a share of transaction time, which is what gets a fix prioritized. ([DTrace Intro](https://www.brendangregg.com/Slides/dtrace_topics_intro.pdf)) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=2413s), 00:40:13)
7. Fix by resizing the thread pool or by shortening the critical sections that pmheld reveals. BCC `deadlock` finds lock-order inversions but is expensive. (BPF Performance Tools, ch. 13 Applications, 13.2.14) (BPF Performance Tools, ch. 13 Applications, 13.2.16)

```sh
# group 2
# uprobes ~1-2.5 us/call, app may slow 2x. PID filter, short runs.
funccount -d 1 'c:pthread_mutex_*lock'
timeout -s INT 10 pmlock.bt PID
timeout -s INT 10 pmheld.bt PID
tplist -p PID
timeout -s INT 5 bpftrace -e 'uprobe:/lib/x86_64-linux-gnu/libc.so.6:pthread_mutex_trylock /pid == PID/ { @[ustack] = count(); }'
offcputime -U -p PID 10
```

- Library paths differ by distro. Since glibc 2.34 the pthread functions are in `libc.so.6`, so book paths like `libpthread-2.27.so` need changing. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- These tools leave out trylock latency because trylock should never wait. (BPF Performance Tools, ch. 13 Applications, 13.2.14)
- Hot compare-and-swap or trylock frames can lead into a contended library lock. Legacy (Solaris) example: a profile dominated by atomic_cas_64, set_lock_byte64 and mutex_trylock led via __memp_alloc and __memp_fget into libdb's __db_pthread_mutex_lock. ([How to Build Better Applications With Oracle Solaris DTrace](https://www.brendangregg.com/Slides/OOW2010_DTrace.pdf))
- User stacks often stop at libc because it lacks frame pointers. Fedora 38+ and Ubuntu 24.04 build with frame pointers. Elsewhere use frame-pointer builds of libc. (BPF Performance Tools, ch. 13 Applications, 13.2.9) (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- `threaded.bt PID` counts samples per thread. One dominant thread (about 55 of 99 in a mysqld case) means serialized work, so check pmlock or look for an event loop. (BPF Performance Tools, ch. 13 Applications, 13.2.4)

### 9.4 Global locks seen as CPU gaps

- On a FlameScope subsecond heat map, a near-white block with one faint line marks a global lock: the holder runs while everyone else waits. Select the line to see the holder's work. ([FlameScope Pattern Recognition](https://www.brendangregg.com/blog/2018-11-08/flamescope-pattern-recognition.html)) ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2572s), 00:42:52)
- A completely white block (all CPUs idle for hundreds of ms) means the threads were blocked, so move to off-CPU analysis. ([FlameScope Pattern Recognition](https://www.brendangregg.com/blog/2018-11-08/flamescope-pattern-recognition.html))
- Sample at 49 or 99 Hz to avoid lockstep with timers. See techniques/flame-graphs. ([Subsecond Offset Heat Maps](https://www.brendangregg.com/HeatMaps/subsecondoffset.html))
- Case: ~500 ms stalls with one CPU busy, caused by single-threaded JVM code-cache cleanup, made per-second CPU fall from 80% to 30%. ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=364s), 00:06:04) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2885s), 00:48:05)
- Case: a memory-scanning daemon held a process's address-space lock, so the database blocked. On Linux, suspect agents reading `/proc/PID/smaps` and look for off-CPU stacks in mmap, munmap or page-fault paths. ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=810s), 00:13:30) (not from Gregg's material: a note on later Linux changes, still to be confirmed) The `mmap_lock:*` tracepoints exist on 6.8, so check them. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Match the gap's start, end and duration against other processes' activity. Brief periodic blockers do not show in top. ([Subsecond Offset Heat Maps](https://www.brendangregg.com/HeatMaps/subsecondoffset.html)) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=810s), 00:13:30)

```sh
# group 2
# 49 Hz sampling: low overhead; FlameScope input. 10 s here; a longer run (FlameScope works best with minutes) needs the user's approval for its duration.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -F 49 -a -g -- sleep 10
perf script -i $D/perf.data --header > $D/out.perf
rm -r "$D"
```

### 9.5 Scalability experiments and fixes

- Negative scaling suggests lock contention. As an experiment, pin the work to fewer CPUs with taskset (section 11): one case doubled throughput and another ran 28x faster. Fix the lock afterwards rather than shipping the pinning. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1573s), 00:26:13) ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2267s), 00:37:47)
- First make sure the target really runs several threads, for example with `ps -o nlwp= -p PID`. Since glibc 2.34 the absence of a libpthread link proves nothing. ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills)) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Core-count sweep (lab check pending): pin one load to 1, 2, nproc/4, nproc/2 and nproc CPUs, and compute each step's gain as (Score(N) - Score(prev)) / (N - prev) / Score(1). Profile at the first step under about 0.80. ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))
- Profile the process with `-p PID` rather than `-a`, at 1 CPU and at that step, and compare the top functions. Ones that jump several ranks or double their share are contention candidates (lab check pending). ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills)) (Systems Performance 2e, ch. 16 Case Study, 16.1.6)
- Design fixes: move locks off hot paths, split one lock into a hashed array with at least as many buckets as CPUs, and pad each lock to its own cache line. ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=2174s), 00:36:14) (Systems Performance 2e, ch. 5 Applications, 5.2.5)
- `perf c2c` (4.10+) finds cacheline contention and false sharing. Try it when IPC is low and threads share data. ([Linux perf Examples](https://www.brendangregg.com/perf.html)) (Systems Performance 2e, ch. 13 perf, 13.13)
- Reading c2c lines (lab check pending): busy offsets that differ within one line suggest false sharing; a `lock cmpxchg`/`xchg` retry loop on one word is a test-and-set spin; an atomic counter nobody reads back suits per-CPU counting. ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))
- Latency pairs: time an outer function and an inner candidate. If the times match, the latency is inside the candidate. Check the names in `/proc/kallsyms` first. ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=2517s), 00:41:57) ([Activity of the ZFS ARC](https://www.brendangregg.com/blog/2012-01-09/activity-of-the-zfs-arc.html))

```sh
# group 1
ps -o nlwp= -p PID
```

```sh
# group 2
# Cacheline sampling, 10 s: moderate overhead.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf c2c record -o $D/perf.data -a -- sleep 10
perf c2c report -i $D/perf.data
timeout -s INT 10 funclatency FUNC
# 99 Hz on one process, 10 s: low overhead.
perf record -o $D/perf.data -F 99 -g -p PID -- sleep 10
perf report -i $D/perf.data --stdio --no-children -n --sort=comm,dso,sym
perf annotate -i $D/perf.data --stdio SYMBOL
rm -r "$D"
```

## 10. Kernel latency sources: IRQs and preemption off

- The ftrace tracers `irqsoff` and `preemptoff` trace events with code location and latency, and `wakeup_rt` measures the maximum scheduler latency for RT tasks. (Systems Performance 2e, ch. 14 Ftrace, 14.1)
- `hwlat` reveals jitter from SMIs or the hypervisor. It spins a CPU with IRQs off, so keep it away from latency-sensitive hosts. BCC `criticalstat` finds long atomic sections. (Systems Performance 2e, ch. 14 Ftrace, 14.9) (Systems Performance 2e, ch. 15 BPF, 15.1.3)

```sh
# group 3
# Sets the global ftrace tracer (adds overhead). Rollback: echo nop.
echo preemptirqsoff > /sys/kernel/tracing/current_tracer
sleep 10
cat /sys/kernel/tracing/tracing_max_latency
echo nop > /sys/kernel/tracing/current_tracer
```

## 11. Tuning and experiments

Test each change on a canary that takes real traffic, and measure before and after. Tunable lists go stale. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=2335s), 00:38:55)

```sh
# group 3
# Rollback: set each back to 0 (small ongoing cost while on).
sysctl -w kernel.sched_schedstats=1
sysctl -w kernel.task_delayacct=1
# Rollback: renice -n ORIGNICE -p PID
renice -n 19 -p PID
# Save chrt -p PID first; rollback: chrt -o -p 0 PID
chrt -b -p 0 PID
# Experiment only. Save taskset -cp PID; rollback: taskset -cp ORIGLIST PID
taskset -cp 0 PID
# Save systemctl show -p CPUWeight UNIT; rollback: set it back.
systemctl set-property UNIT CPUWeight=N
# Rollback: sysctl -w kernel.numa_balancing=1
sysctl -w kernel.numa_balancing=0
```

- Start background agents and backups with positive nice values, then confirm with runqlat that the important work still has low latency. Nice only matters under contention. (Systems Performance 2e, ch. 6 CPUs, 6.5.8) ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2226s), 00:37:06)
- Real-time classes remove scheduler latency, but a runaway RT thread can starve the machine, including your shell. Limit it with RLIMIT_RTTIME. (Systems Performance 2e, ch. 6 CPUs, 6.5.8)
- Exclusive cpusets keep caches warm but take CPUs from everything else, and IRQs can still land there through irqbalance or smp_affinity. (Systems Performance 2e, ch. 6 CPUs, 6.5.10) (Systems Performance 2e, ch. 6 CPUs, 6.9)
- Netflix used SCHED_BATCH and in 2017 disabled automatic NUMA balancing. Check `numa_*` in `/proc/vmstat` and re-evaluate rather than copying either choice. ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1846s), 00:30:46)
- Set weights through systemd properties, read them back, and give the admin slice enough weight that your shell is not starved. ([Zone examples](https://www.brendangregg.com/zones.html))

## 12. Diagnostic patterns

| Symptom | Likely cause | Confirm |
|---|---|---|
| App looks CPU-bound on a mostly idle host | Quota throttling, or cpuset/affinity limits | `cpu.stat` deltas, `runqlat --pidnss` (BPF Performance Tools, ch. 6 CPUs, 6.1.3) (BPF Performance Tools, ch. 15 Containers, 15.2.6) |
| 65-131 ms waits on a 2-CPU guest ~15% busy | Hypervisor CPU throttling | `%steal`, throttle counters (Systems Performance 2e, ch. 6 CPUs, 6.6.16) |
| 8-16 ms runqlat mode, runq-sz twice the CPUs, 0% idle | Oversubscription (make -j72 on 36 CPUs) | `sar -q`, mpstat (BPF Performance Tools, ch. 6 CPUs, 6.3.3) |
| runqslower hits over 10 ms with ~55% idle | Bursty imbalance before migration, normal if occasional | `runqlen -C`, cpuunclaimed (BPF Performance Tools, ch. 6 CPUs, 6.3.5) |
| Queuing near 50% CPU | Affinity (including runtimes that pin threads, such as Erlang), hidden bursts, imbalance | `taskset -p`, per-second mpstat ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=3487s), 00:58:07) |
| ~2M switches/s, µs slices, poor LLC hit ratio, extra %sys | Switch storm on a saturated host | pidstat -w, cpudist, techniques/pmcs (Systems Performance 2e, ch. 16 Case Study, 16.1.7) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=404s), 00:06:44) |
| High load with low CPU | D-state waits or short-lived processes | `offcputime --state 2`, execsnoop (BPF Performance Tools, ch. 14 Kernel, 14.4.2) ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=1367s), 00:22:47) |
| Lock held ~90-100% of each interval | Serialization, so more threads will not help | Shard the lock or shorten the critical section ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=3979s), 01:06:19) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=2113s), 00:35:13) |
| Two threads on one CPU alternate whole seconds | Scheduler fairness bug that appears under saturation | perf sched, schedstat field 2 ([Subsecond Offset Heat Maps](https://www.brendangregg.com/HeatMaps/subsecondoffset.html)) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=975s), 00:16:15) |
| Java thread "RUNNABLE" while CPU is idle | Blocked in epoll, since JVM state is not CPU state | Off-CPU stacks ([Java Performance Analysis on Linux with Flame Graphs](https://www.brendangregg.com/Slides/JavaOne2016_JavaFlameGraphs.pdf)) |
| Listen backlog filling | App calls accept too slowly, often because it is CPU-starved | runqlat on the app ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg)) |

## 13. Traps

- Reading load as CPU demand or as a true average. It includes D state and is damped: one busy thread shows about 0.62 after a minute. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=222s), 00:03:42)
- Blaming any lock for high load. Only uninterruptible (D) waits, which include some kernel locks, add to load, so check task states with `ps` first. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) (Systems Performance 2e, ch. 5 Applications, 5.4.5)
- Mixing up blocked wait time with runnable scheduler delay. On busy hosts, off-CPU totals include run-queue latency. ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html)) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
- Calling idle pool waits (condvar, epoll, futex) contention. The kernel cannot tell Idle from Lock. ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) (BPF Performance Tools, ch. 13 Applications, 13.2.5)
- Taking futex counts or `__schedule` frames as proof of contention or a switch storm. Split voluntary from involuntary switches, then time the waits. (BPF Performance Tools, ch. 13 Applications, 13.2.7) (Systems Performance 2e, appendix C bpftrace One-Liners) (Systems Performance 2e, appendix D Solutions to Selected Exercises)
- Trusting host metrics inside a capped container or VM. ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg)) ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=376s), 00:06:16)
- Letting your own tracer perturb the system. Count `next_comm` on sched_switch, and never use ptrace tools here. ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/dtracevstruss.html)) ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=2220s), 00:37:00)
- Relying on kprobe-based scheduler tools across kernels. `finish_task_switch` may carry `.isra.0`, and prev_state meaning has changed, so prefer tracepoints and BTF. (BPF Performance Tools, ch. 6 CPUs, 6.3.3) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=oc9000dM9-k&t=1684s), 00:28:04)
- Running ftrace perf-tools that stream through awk at scheduler event rates. They cannot keep up. (Systems Performance 2e, ch. 14 Ftrace, 14.13)

## Conflicts and changes

- **Time spent on load averages:** the Systems Performance 2e digest (2020) says about five minutes (Systems Performance 2e, ch. 6 CPUs, 6.6.1), and the 2019 talk says about five seconds ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=987s), 00:16:27). This is a practice claim, so the file follows the talk: a brief glance.
- **mmap_lock tracepoints:** from 5.12 (not from Gregg's material: a note on later Linux changes, still to be confirmed) or from 5.10 (not from Gregg's material: a note on later Linux changes, still to be confirmed), both undated. They exist on 6.8. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) The file says to check on the running kernel.
- **schedstats default:** enable from 4.5 (2015) ([Linux perf_events Off-CPU Time Flame Graph](https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html)), and off by default since 4.6 (2017) ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)). The file enables it when needed and disables it afterwards.
- **perf lock:** the classic version needs lockdep and lock_stat (undated page) ([Linux perf Examples](https://www.brendangregg.com/perf.html)). Newer kernels have contention tracepoints, but `-b` needs a perf built with BPF skeletons, which Ubuntu's lacks (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). The file uses `perf lock contention`.
- **Wakeup tools:** captured kernel stacks only in 2016 ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html)). Current bcc adds user stacks and changes `-u` (not from Gregg's material: a note on later Linux changes, still to be confirmed). The file says to check `--help`.
- **Scheduler and tunables:** the books describe CFS (2020) (Systems Performance 2e, ch. 3 Operating Systems, 3.4.1). Kernel 6.8 uses EEVDF (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8), the default since 6.6 (not from Gregg's material: a note on later Linux changes, still to be confirmed). `sched_migration_cost_ns` and sched_debug moved to debugfs in 5.13 (not from Gregg's material: a note on later Linux changes, still to be confirmed). `schedtool -B` (2014) is replaced by `chrt -b` (not from Gregg's material: a note on later Linux changes, still to be confirmed), which works on 6.8 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8).
- **Tooling and ABI changes:** Legacy (DTrace, SystemTap): scripts from 2012-2013 do not apply to current Linux; use BCC and bpftrace instead (not from Gregg's material: a note on later Linux changes, still to be confirmed). `perf record --off-cpu` arrived in 5.19 (not from Gregg's material: a note on later Linux changes, still to be confirmed), but Ubuntu's perf ignores it (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). `task_struct->state` became `__state` in 5.14 (not from Gregg's material: a note on later Linux changes, still to be confirmed). pthread functions moved into libc.so.6 in glibc 2.34 (not from Gregg's material: a note on later Linux changes, still to be confirmed). bpftrace changed `args->` to `args.` (not from Gregg's material: a note on later Linux changes, still to be confirmed). The file uses the current forms.
