# CPUs: utilization, saturation, profiling and cycle analysis

## When to load this file
Load this file when any of these apply:
- CPUs look busy or load averages are high.
- A host or container is slow and you cannot tell whether CPU is the cause.
- %sys, %irq or %soft is high, or one CPU is pegged while the others idle.
- The CPUs are busy but no process accounts for it.
- A faster or bigger instance did not help.
- CPU cost per request changed after a deploy, a kernel, compiler or instance change, or a mitigation update.

## First pass: order of checks

1. Get a number for the problem first: latency, runtime or throughput. High CPU on its own is not a fault and may just mean the hardware is well used. ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=741s), 00:12:21) (Systems Performance 2e, ch. 6 CPUs, 6.3.8)
2. Check errors and offline CPUs first. Correctable ECC errors can lead to a CPU being taken offline, so confirm every CPU is online. (BPF Performance Tools, ch. 6 CPUs, 6.1.3) (Systems Performance 2e, ch. 6 CPUs, 6.5.2) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=3869s), 01:04:29)
3. `uptime`: read only the trend (1-minute against 15-minute), spend a few seconds on it, then move on. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=987s), 00:16:27) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=470s), 00:07:50)
4. `vmstat 1`: look at us+sy, compare `r` with the CPU count, and check `st`. Skip the first line, which averages since boot. (Systems Performance 2e, ch. 6 CPUs, 6.5.1) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA)) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf))
5. `mpstat -P ALL 1`: look for single hot CPUs, imbalance, and %irq or %soft concentrated on one CPU. (Systems Performance 2e, ch. 6 CPUs, 6.5.1) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA))
6. `pidstat 1` and `pidstat -t 1`: find who consumes CPU and how it splits between user and system time. Unlike top, pidstat scrolls, so it keeps history. (Systems Performance 2e, ch. 6 CPUs, 6.5.1) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=358s), 00:05:58)
7. Saturation: read PSI, then use `runqlen` and `runqlat` (see Saturation below). ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2376s), 00:39:36)
8. Why busy: take a CPU profile and render a flame graph. (BPF Performance Tools, ch. 6 CPUs, 6.1.3) (Systems Performance 2e, ch. 6 CPUs, 6.5.1)
9. What the CPU is doing: measure IPC with `perf stat`, the real clock rate with `turbostat`, and look in `dmesg` for thermal throttling. (Systems Performance 2e, ch. 6 CPUs, 6.5.1)
10. If the numbers do not add up: check for short-lived processes (`execsnoop`) and interrupt time (`hardirqs`, `softirqs`). (BPF Performance Tools, ch. 6 CPUs, 6.1.3) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
11. If the CPU checks come back clean, continue with off-CPU, latency or lock analysis (see methods/off-cpu, resources/scheduler-and-locks). ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html))

```sh
# group 1
uptime
vmstat 1 5
mpstat -P ALL 1 5
pidstat 1 5
pidstat -t 1 5
pidstat -w 1 5
sar -q 1 5
cat /proc/pressure/cpu
cat /sys/devices/system/cpu/online
lscpu
lscpu -e
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor
dmesg -T
```

- Install CPU tools before an incident: sysstat, linux-tools matching the running kernel (for perf and turbostat), bpfcc-tools, bpftrace, msr-tools and tiptop. Installing them mid-incident often fails. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)) ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo))
- On Ubuntu the BCC tools carry a `-bpfcc` suffix, for example `runqlat-bpfcc` and `profile-bpfcc`. (Systems Performance 2e, ch. 5 Applications, 5.5.2)
- **Static checks before workload analysis.** Record CPU model and flags, cores against hardware threads, sockets, cache sizes, clock and governor, mitigations, and software CPU limits (cgroup or cloud caps). This catches older hardware and forgotten caps. (Systems Performance 2e, ch. 6 CPUs, 6.5.7) ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2119s), 00:35:19)
- The biggest wins usually come from removing work that should not exist: forgotten cron jobs, fork storms, stray benchmarks. These often give 2x to 10x. Tunables give less. ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=2295s), 00:38:15) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1762s), 00:29:22) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1376s), 00:22:56)

## Utilization: what the counters really say

| Metric | What it measures | Trap or next step |
|---|---|---|
| vmstat us, sy, wa, st | System-wide busy time is us+sy. wa is idle time and st is steal. | Ignore the first line. Compare us/sy with the workload's usual ratio. (Systems Performance 2e, appendix A USE Method: Linux) (Systems Performance 2e, ch. 6 CPUs, 6.6.2) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=547s), 00:09:07) |
| mpstat per CPU | Busy is 100 minus (%iowait + %steal + %idle). | Always read per CPU, because averages hide one pegged CPU. (Systems Performance 2e, appendix A USE Method: Linux) (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.4) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=790s), 00:13:10) |
| top or pidstat %CPU | Summed across CPUs, so 417 means about four busy CPUs. | In top, `I` toggles a per-CPU-count view. Calibrate against a known busy loop. (Systems Performance 2e, ch. 6 CPUs, 6.6.6) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf)) |
| ps %CPU | CPU time divided by the process lifetime. | Not current usage. Use pidstat. (Systems Performance 2e, ch. 6 CPUs, 6.6.5) |
| top %Cpu(s) against the per-process sum | Both come from /proc/stat accounting, which can be wrong. | One 4-CPU example showed about 130% against 190%. Cross-check with a profiler or PMCs. ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=543s), 00:09:03) |
| %iowait | Idle time while disk I/O was pending. | It drops when CPU load rises, so it is a weak disk signal. Measure disk latency directly. ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf)) (Systems Performance 2e, appendix B sar Summary) |
| %steal | CPU time the hypervisor gave elsewhere. | The fix lies outside the guest: resize, move or dedicate the instance. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.3) (Systems Performance 2e, appendix B sar Summary) ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=1104s), 00:18:24) |
| %irq, %soft | Interrupt time, owned by no process. | Measure with hardirqs or softirqs (see Hidden consumers). (BPF Performance Tools, ch. 6 CPUs, 6.2.1) (Systems Performance 2e, ch. 6 CPUs, 6.6.18, 6.6.19) |
| Any %CPU | Busy or stalled. It includes memory stalls, spinning and turbo effects. | Pair it with IPC and the real clock rate. ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html)) (Systems Performance 2e, ch. 6 CPUs, 6.3.8) ([CPU utilization is WRONG](https://www.youtube.com/watch?v=QkcBASKLyeU&t=37s), 00:00:37) |
| 1-minute and 5-minute averages | Hide bursts: 80% can contain seconds at 100%. | Use per-second data, or finer to test a burst theory. (Systems Performance 2e, ch. 2 Methodologies, 2.5.9) ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=222s), 00:03:42) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=1239s), 00:20:39) |
| Tick-based accounting | Coarse, 4 ms at HZ=250. | Misleads for short bursts and IRQ time. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.1) |
| mpstat, vmstat, uptime inside a container | Report host-wide figures. | Read the cgroup files instead. (BPF Performance Tools, ch. 15 Containers, 15.2.2) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.1) |

- **Say what a percentage is relative to.** When reporting per-process %CPU, state whether 100 means one CPU (top, pidstat default) or the whole host, and for containers whether usage is measured against the quota. (Systems Performance 2e, ch. 6 CPUs, 6.6.6) (BPF Performance Tools, ch. 6 CPUs, 6.2.1) (Systems Performance 2e, ch. 6 CPUs, 6.5.2)
- **Prefer established tools to parsing /proc/stat yourself.** vmstat and mpstat have known accuracy and overhead. If you must compute from raw /proc/stat deltas, note that guest time is already counted inside user and nice, so do not add it twice (lab check pending). ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=978s), 00:16:18) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- **One CPU hot while the others idle.** Check that CPU's %irq and %soft. Then find the thread with `pidstat -t 1` or `top -H`. A hot thread needs more parallelism and a hot interrupt needs IRQ affinity or RSS changes. Adding CPUs will not help either. ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=581s), 00:09:41) (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.4)
- **Imbalance across CPUs.** Causes include a thread pool smaller than the CPU count, cpuset or affinity limits, single-threaded code, or bugs. Check with `runqlen -C`. A few hot CPUs suggest a concurrency cap rather than a core shortage. (BPF Performance Tools, ch. 6 CPUs, 6.2.1) ([When to Hire a Computer Performance Engineering Team (2025) part 1 of 2](https://www.brendangregg.com/blog/2025-08-04/when-to-hire-a-computer-performance-engineering-team-2025-part1.html))
- **mpstat counts hardware threads.** On 2-way SMT, sibling contention starts above roughly 50% busy and per-thread speed drops. Map the topology with `lscpu -e`. ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=92s), 00:01:32) (Systems Performance 2e, ch. 16 Case Study, 16.1.3) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=84s), 00:01:24)
- **Usual user/sys ratios.** CPU-bound work runs near 99/1, a network web server near 70/30, and I/O-bound work shows more sys and more voluntary switches. (Systems Performance 2e, ch. 6 CPUs, 6.3.9)

## Saturation: run queue latency first

- **Primary metric.** Run queue latency (time spent runnable but not running) is the primary CPU saturation metric. Queue length is secondary. (BPF Performance Tools, ch. 6 CPUs, 6.3.4) ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2376s), 00:39:36)
- **vmstat r and sar -q runq-sz** count running plus runnable tasks. Compare them with the CPU count, not with zero. (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.3)
- **PSI.** `/proc/pressure/cpu` (kernel 4.20+) reports stall percentages over 10, 60 and 300 s (Systems Performance 2e, ch. 6 CPUs, 6.6.1). On 2 CPUs, 3 busy threads read about 50 and 4 or more read about 100. Read the `some` line; whether a CPU `full` line exists varies by kernel. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Per task.** Field 2 of `/proc/PID/schedstat` (or `/proc/PID/task/TID/schedstat`) is cumulative run-queue wait in ns. Read it twice and subtract. (Systems Performance 2e, appendix A USE Method: Linux) ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=197s), 00:03:17)
- **Context switches.** Legacy (Solaris): `prusage -x` gives a per-process context-switch report with VCTX and ICTX columns. ([Psio](https://www.brendangregg.com/psio.html)) On Linux, read `pidstat -w` (cswch/s, nvcswch/s) or `/proc/PID/status`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Rising involuntary switches on a CPU-saturated VM show run queue contention; `/proc/PID/status` calls them nonvoluntary_ctxt_switches. (Systems Performance 2e, ch. 16 Case Study, 16.1.7)
- **Any non-zero saturation can be a problem.** Short bursts can saturate CPUs even when longer averages look low. CPUs tolerate high utilization better than disks do. ([The USE Method](https://www.brendangregg.com/usemethod.html))

### Load averages: trend only
- Linux load counts runnable tasks plus D-state tasks (disk, NFS, some locks), so it is not a CPU metric. An NFS server can show load in the thousands with idle CPUs. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) (BPF Performance Tools, ch. 6 CPUs, 6.2.1) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=151s), 00:02:31)
- The averages are exponentially damped. One busy thread started from idle reads only about 0.62 after 60 s, and there is no universal threshold. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=221s), 00:03:41)
- A 1-minute value above the 15-minute value means load is building. Below it, the event may be over, or an autoscaler may have moved traffic away. (Systems Performance 2e, ch. 6 CPUs, 6.6.1) (Systems Performance 2e, ch. 16 Case Study, 16.1.3)
- High load with low CPU means D-state tasks. Check vmstat `b`, `ps` state D, PSI io and `offcputime --state 2`. (BPF Performance Tools, ch. 14 Kernel, 14.4.2) (Systems Performance 2e, ch. 6 CPUs, 6.6.1)

### Measuring run queue latency
Overhead differs between the tools:
- `runqlen` samples at 99 Hz, a fixed and negligible cost, so run it first. (BPF Performance Tools, ch. 6 CPUs, 6.3.4) ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2376s), 00:39:36)
- `runqlat`, `runqslower` and `cpudist` hook every wakeup and context switch. That can exceed 1M events/s, which can cost more than 10% on busy hosts. Check vmstat `cs` first, keep runs to about 10 s, and filter by PID. (BPF Performance Tools, ch. 6 CPUs, 6.1.2) (BPF Performance Tools, ch. 6 CPUs, 6.3.3) ([BPF observability tools update](https://www.youtube.com/watch?v=R3g9BdbfwnE&t=1535s), 00:25:35)

```sh
# group 2
runqlen -C 10 1
runqlen -O 10 1
runqlat -m 10 1
runqlat -m -P 10 1
runqlat -m -p PID 10 1
runqlat -m --pidnss 10 1
timeout 10 runqslower 10000
cpudist -m -p PID 10 1
cpuunclaimed 1 10
```

On this KVM guest cpuunclaimed exits with a skewed-offsets error on 6.8. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

| Observation | Meaning |
|---|---|
| runqlat mode in low microseconds, nearly all under 1 ms | Healthy. A 48-CPU host at 42% busy had its mode at 2 to 15 us. (BPF Performance Tools, ch. 6 CPUs, 6.3.3) ([Performance Analysis Superpowers with Linux BPF](https://www.brendangregg.com/Slides/OSS2017_BPF_superpowers.pdf)) |
| A second mode in the tens of ms | Saturation, pinning that blocks migration, cgroup share contention, or a scheduler problem. ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=2471s), 00:41:11) ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html)) |
| Near-identical repeated summaries (`runqlat -m 5 3`) | Sustained saturation. Fix capacity, limits or placement rather than chasing a transient. ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html)) |
| Tail reaching into seconds | Suspect a scheduler bug, not missing capacity. ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=2489s), 00:41:29) |
| High latency while host CPU looks low (around 20 to 50%) | Bursts inside the interval, a cgroup quota, affinity or cpusets, or NUMA placement. ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2194s), 00:36:34) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=3487s), 00:58:07) |
| `runqlen -C` uneven, or `cpuunclaimed` firing often | Load imbalance or scheduler misconfiguration. `-O` occupancy makes a good single alert metric. (BPF Performance Tools, ch. 6 CPUs, 6.3.4) (BPF Performance Tools, ch. 6 CPUs, 6.3.17) |
| runqslower waits over 10 ms on a mostly idle host | Bursty multithreaded imbalance. Occasional waits are normal; persistent ones need investigation. (BPF Performance Tools, ch. 6 CPUs, 6.3.5) |
| cpudist mode at 4 to 15 ms | Threads use up their quantum and are switched out involuntarily, which means oversubscription. (BPF Performance Tools, ch. 6 CPUs, 6.3.6) |
| cpudist slices in microseconds with millions of switches/s | Switching overhead and cold caches. One app moved to a container platform ran 3x faster with ms-length slices. (BPF Performance Tools, ch. 6 CPUs, 6.3.6) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=389s), 00:06:29) |

- **Baseline.** Judge "high" against the same host when idle. Idle hosts still show a small tail into low milliseconds. ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html))
- **Thread state rules.** If a thread spends more than about 10% of its time in Runnable or Anonymous Paging, tune that first. To find a CPU limit, check CPU overload (mpstat) and resource controls, and check processor binding. ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
- **Estimating the gain.** For CPU-driven load, threads wait about load/CPUs - 1 of the time, and the possible speedup is about 1/(1 - wait). Load 85 on 48 CPUs suggested about 4x. (Systems Performance 2e, ch. 16 Case Study, 16.1.3) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=2289s), 00:38:09)
- **Off-CPU stacks in code that should never block** are involuntary preemption. Treat them as CPU saturation and fix CPU load first. ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY)) ([Java Mixed-Mode Flame Graphs at Netflix, JavaOne 2015](https://www.brendangregg.com/blog/2015-11-06/java-mixed-mode-flame-graphs.html))

`perf sched` records every scheduler event. In one test, 1 s on 8 CPUs wrote 1.9 MB, and the book recorded 125 MB in 10 s. Use it only for per-event detail, keep the window to about 1 s, and prefer runqlat and runqlen. ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html)) (Systems Performance 2e, ch. 6 CPUs, 6.6.13) (BPF Performance Tools, ch. 6 CPUs, 6.2.5)

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf sched record -o $D/perf.data -- sleep 1
perf sched latency -i $D/perf.data
perf sched timehist -i $D/perf.data -MVw
rm -r "$D"
```

- **Reading timehist.** "sch delay" is run-queue contention, "wait time" is blocking (an off-CPU matter) and "run time" is CPU work. `-M` shows migrations. ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html)) (BPF Performance Tools, ch. 14 Kernel, 14.3.2)

Two switches add per-task scheduler data:
- Delay accounting (per-task CPU delay) is off by default on 6.8, switched at runtime by sysctl `kernel.task_delayacct`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

```sh
# group 3
sysctl -w kernel.task_delayacct=1
# rollback: sysctl -w kernel.task_delayacct=0
sysctl -w kernel.sched_schedstats=1
# rollback: sysctl -w kernel.sched_schedstats=0
```

## Errors

- **Where CPU errors appear:** machine check exceptions in dmesg, in rasdaemon (`ras-mc-ctl --summary`) and in PMC error events (Systems Performance 2e, appendix A USE Method: Linux) ([The USE Method](https://www.brendangregg.com/usemethod.html)). `mcelog` is deprecated in favor of rasdaemon. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Other sources:** the IPMI event log (`ipmitool sel list`), and processor error PMCs where the vendor exposes them, such as AMD scrubber ECC counts read by `perf stat` as raw events. Few are publicly documented. (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html))
- **Offlined CPU signature:** a fixed drop of about 10% partway through a run was a CPU offlined after correctable ECC errors. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=3869s), 01:04:29) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1821s), 00:30:21)
- **Thermal throttling:** check the counters under `/sys/devices/system/cpu/cpu*/thermal_throttle/` and the dmesg messages. ([Analyzing OS X Systems Performance with the USE Method](https://www.brendangregg.com/Slides/MacIT2014_Analyzing_OSX_Perf_USE_Method.pdf)) (Systems Performance 2e, ch. 6 CPUs, 6.5.1)

```sh
# group 1
cat /sys/devices/system/cpu/online
journalctl -k -p err --no-pager
grep -r . /sys/devices/system/cpu/cpu0/thermal_throttle
ls /sys/devices/system/edac/mc
```

Overhead of these queries is negligible; they need root.

```sh
# group 2
ras-mc-ctl --summary
ras-mc-ctl --errors
ipmitool sel list
```

## Why the CPUs are busy: profiling
For details see techniques/flame-graphs, techniques/perf, techniques/bcc-tools and techniques/bpftrace.

- **Method.** Profile all CPUs and account for every component above about 1% of samples. ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=1587s), 00:26:27)
- **Rate and duration.** Sample at 49 or 99 Hz for 10 to 60 s. Round rates such as 100 Hz can run in step with periodic work. (Systems Performance 2e, ch. 6 CPUs, 6.5.4) ([Linux 4.9's Efficient BPF-based Profiler](https://www.brendangregg.com/blog/2016-10-21/linux-efficient-profiler.html)) ([Java Mixed-Mode Flame Graphs](https://www.youtube.com/watch?v=BHA65BqlqSk&t=1261s), 00:21:01)
- **Overhead.** At 99 Hz with frame pointers the overhead is negligible. BCC `profile` (4.9+) counts stacks in the kernel and costs less than perf, which writes every sample to perf.data. Continuous profiling should aim for under 0.1%. ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=2860s), 00:47:40) (BPF Performance Tools, ch. 6 CPUs, 6.3.8) ([AI Flame Graphs with eBPF](https://www.youtube.com/watch?v=W4IaI-OEFf8&t=350s), 00:05:50)
- **Use a system profiler.** Runtime-only profilers miss kernel, GC and JIT time, and they count threads blocked in epoll as running. Test a profiler on an idle process: if mpstat says idle but the profiler reports CPU, distrust the profiler. (Systems Performance 2e, ch. 5 Applications, 5.4.1) ([Java CPU Sampling Using hprof](https://www.brendangregg.com/blog/2014-06-09/java-cpu-sampling-using-hprof.html)) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=731s), 00:12:11)

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
profile -adf -F 99 10 > $D/out.folded
perf record -o $D/perf.data -F 99 -a -g -- sleep 10
perf script -i $D/perf.data --header > $D/out.stacks
perf record -o $D/perf.data -F 99 -g -p PID -- sleep 10
perf record -o $D/perf.data -e cycles:k -a -g -- sleep 10
bpftrace -e 'profile:hz:49 { @[kstack, ustack, comm] = count(); } interval:s:10 { exit(); }'
funccount -i 1 -d 10 FUNC
rm -r "$D"
```

- **Sanity check the sample count.** Compare the root count with rate x seconds x CPUs. At 49 Hz for 30 s on 16 CPUs, about 23,520 means fully busy and under 500 means nearly idle. ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY&t=1288s), 00:21:28)
- **Remove idle.** Drop idle stacks (`cpu_idle`, `do_idle`, `intel_idle`, swapper) so that percentages reflect busy time. ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=2709s), 00:45:09) ([Flame Graph Search](https://www.brendangregg.com/blog/2015-08-11/flame-graph-search.html))
- **Reading order.**
  1. Scan top-down for wide plateaus, which are quick wins. (Systems Performance 2e, ch. 6 CPUs, 6.5.4)
  2. Read bottom-up for bigger wins higher in the code hierarchy. (Systems Performance 2e, ch. 6 CPUs, 6.5.4)
  3. Merge scattered frames that share a leaf, such as spin locks, with an icicle view. (Systems Performance 2e, ch. 6 CPUs, 6.5.4)
- **Self time and inclusive time both matter.** Self time (wide leaves) gives low-level tuning targets. Inclusive width of a subsystem's lowest frame gives its total cost and often the bigger, removable win. (Systems Performance 2e, ch. 5 Applications, 5.4.1) ([Java Flame Graphs](https://www.brendangregg.com/blog/2014-06-12/java-flame-graphs.html))
- **Generic leaves.** When the hot leaf is memcpy, a string function, a syscall entry or a spin lock, the fix rarely lives there: walk down to the caller you can change or avoid. ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=1367s), 00:22:47) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=886s), 00:14:46)
- **Width caps the gain.** Removing a path with 2% of samples saves at most about 2% CPU. Use search to total code spread across many towers. ([[SCaLE 13x] Brendan Gregg | Linux Profiling at Netflix](https://www.youtube.com/watch?v=5iQmm8J6sxU&t=1411s), 00:23:31) ([Flame Graph Search](https://www.brendangregg.com/blog/2015-08-11/flame-graph-search.html))
- **Slow or frequent?** A wide frame may be costly per call or just called often. `funccount` gives the call rate, and keying by kstack finds the callers to reduce. (BPF Performance Tools, ch. 6 CPUs, 6.3.12) ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html))
- **Non-CPU footprints.** File system, block, tcp, futex or lock frames are only a lower bound on those costs. Measure them with off-CPU analysis (see methods/off-cpu). (Systems Performance 2e, ch. 5 Applications, 5.4.1) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=2691s), 00:44:51)
- **Avoid raw `perf report` text.** In one MySQL profile the two top stacks together were under 3% of samples and the text output ran to 591,622 lines; a perf report example ran to about six thousand lines. Use a flame graph instead. ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html)) (BPF Performance Tools, ch. 6 CPUs, 6.2.4)
- **Regressions.** Compare against stored baseline profiles with differential flame graphs. Also render the reverse diff, because code that disappeared does not show otherwise. ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html)) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=1310s), 00:21:50) ([Golang Flame Graphs](https://www.youtube.com/watch?v=YY90HRtuyM4&t=552s), 00:09:12)
- **JIT runtimes.** Let warm-up finish before profiling: a flame graph from the first 10 seconds is mostly interpreter frames; wait a minute or two until machine code appears. JIT compiler cost during warm-up is not steady state. ([Java Mixed-Mode Flame Graphs](https://www.youtube.com/watch?v=BHA65BqlqSk&t=2412s), 00:40:12) ([Java Warmup](https://www.brendangregg.com/blog/2016-09-28/java-warmup.html))

### Is the profile trustworthy?

| Sign | Cause | Fix |
|---|---|---|
| 1 to 2 frame stacks, `[unknown]`, towers detached at libc | Missing frame pointers | Build with `-fno-omit-frame-pointer` (usually under 1% cost), or use `--call-graph dwarf` or `lbr`. Fedora and Ubuntu 24.04 now build with frame pointers. ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) (Systems Performance 2e, ch. 13 perf, 13.9.3) |
| Hex-only frames in native code | Stripped binary | `file BIN` shows whether it is stripped. Install -dbgsym or -debuginfo packages. (BPF Performance Tools, ch. 12 Languages, 12.2.1) (Systems Performance 2e, ch. 5 Applications, 5.6.1) |
| Hex frames in Java or Node | No JIT map | Use `-XX:+PreserveFramePointer` (8u60+) plus jmaps, perf-map-agent or `jcmd PID Compiler.perfmap`. For Node use `--perf-basic-prof-only-functions`. Dump the map right after profiling. (BPF Performance Tools, ch. 12 Languages, 12.3.4) ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k)) |
| Towers not rooted at thread start, cut near 127 frames | `kernel.perf_event_max_stack` | Raise it to 1024 (tunable since 4.8). ([Java Warmup](https://www.brendangregg.com/blog/2016-09-28/java-warmup.html)) ([BPF observability tools update](https://www.youtube.com/watch?v=R3g9BdbfwnE&t=618s), 00:10:18) |
| `profile` warns that stacks are missing | Stack map full | Raise `--stack-storage-size`. (Systems Performance 2e, ch. 6 CPUs, 6.6.14) |
| Instruction hotspots land on neighbors | Skid | Use precise events (`cycles:pp`, PEBS) before trusting annotate. ([Linux perf Examples](https://www.brendangregg.com/perf.html)) ([[SCaLE 13x] Brendan Gregg | Linux Profiling at Netflix](https://www.youtube.com/watch?v=5iQmm8J6sxU&t=2834s), 00:47:14) |


## Hidden consumers: when per-process CPU does not add up

### Short-lived processes
1. Compare system busy time from vmstat with the sum of per-process %CPU, and note when no process explains the load. ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/lostcpu.html))
2. Check the process creation rate with `sar -w` proc/s or by counting exec events. (Systems Performance 2e, appendix B sar Summary) (BPF Performance Tools, ch. 6 CPUs, 6.3.1)
3. Run `execsnoop -t` for 10 to 30 s and group the results by PPID. The spawning parent is the real culprit. ([execsnoop For Linux: See Short-Lived Processes](https://www.brendangregg.com/blog/2014-07-28/execsnoop-for-linux.html)) ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/lostcpu.html))
4. Use `exitsnoop` for lifetimes and exit codes, which reveal crash loops. (BPF Performance Tools, ch. 6 CPUs, 6.3.2)
5. Quantify the cost with a system-wide profile or with cgroup CPU usage, which includes exited children. ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=1160s), 00:19:20)

- **Signs of exec churn:** high sys time, a minor-fault rate with no memory pressure, a top entry that changes every refresh, and a flame-graph plateau under `execve`. ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/dtracevstruss.html)) (Systems Performance 2e, ch. 6 CPUs, 6.5.4)
- **Overhead:** execsnoop costs almost nothing because exec rates are usually below 1000/s. It misses fork-only or clone-only workers; threadsnoop traces new threads created with pthread_create(), not such processes. Without BPF, see environments/no-bpf-fallback. (BPF Performance Tools, ch. 6 CPUs, 6.3.1) (BPF Performance Tools, ch. 13 Applications, 13.2.2)

```sh
# group 1
sar -w 1 5
grep processes /proc/stat
```

```sh
# group 2
perf stat -e sched:sched_process_exec -I 1000 -a -- sleep 10
timeout 10 execsnoop -t
timeout 10 exitsnoop -t
```

### Interrupts
- `/proc/interrupts` and `/proc/softirqs` give counts but not time. `hardirqs` and `softirqs` give time per IRQ or per type. Their cost grows with the interrupt rate, so keep runs short. (BPF Performance Tools, ch. 6 CPUs, 6.3.13) (BPF Performance Tools, ch. 6 CPUs, 6.3.14) (Systems Performance 2e, ch. 6 CPUs, 6.6.18-19)
- For scale, net_rx took 1358 ms over 10 s on 48 CPUs, about 3% of CPU. A high NET_RX count can simply mean heavy legitimate traffic. (BPF Performance Tools, ch. 6 CPUs, 6.3.13) ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1027s), 00:17:07)
- One CPU saturated in %soft or %irq means receive work is stuck on that CPU. Spread it with RSS or RPS, IRQ affinity or irqbalance. (Systems Performance 2e, appendix B sar Summary) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA))

```sh
# group 1
cat /proc/interrupts
cat /proc/softirqs
mpstat -I SUM -P ALL 1 5
```

```sh
# group 2
hardirqs 10 1
softirqs 10 1
```

### High %sys
1. Use `syscount` for the top syscalls and `syscount -P` for the top processes. (BPF Performance Tools, ch. 6 CPUs, 6.3.10)
2. Histogram arguments and return values (argdist, bpftrace) and compare what was requested with what came back. (BPF Performance Tools, ch. 6 CPUs, 6.3.11)
3. Look for signs of waste: reads of 0 to 2 bytes, floods of EAGAIN, very high futex or sched_yield rates. (BPF Performance Tools, ch. 6 CPUs, 6.3.11) (BPF Performance Tools, ch. 13 Applications, 13.2.7)
4. If syscalls do not explain %sys, profile kernel stacks and look at page faults, kernel threads and interrupts. (Systems Performance 2e, ch. 5 Applications, 5.4.3) ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html))

- **Syscall counts are not CPU cost.** Java at about 300k syscalls/s used 1.6% system time on 48 CPUs. With `-L`, totals add up across idle threads and can exceed wall time. (BPF Performance Tools, ch. 6 CPUs, 6.3.10) (BPF Performance Tools, ch. 13 Applications, 13.2.7)
- **Causes can be kernel-side.** Not every kernel cost traces back to an application caller: unused modules, NUMA balancing, clocksources and agent cross calls burn CPU on their own (see below). ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html)) (Systems Performance 2e, ch. 3 Operating Systems, 3.4.1) (BPF Performance Tools, ch. 14 Kernel, 14.4.11)
- **Kernel spin locks** show as `native_queued_spin_lock_slowpath` or `osq_lock` frames. The parent frames name the lock. Examine it with `perf lock contention` or `klockstat` (see resources/scheduler-and-locks). (not from Gregg's material: a note on later Linux changes, still to be confirmed) (BPF Performance Tools, ch. 14 Kernel, 14.4.6) `perf lock contention` works on recorded data, but Ubuntu perf lacks the `-b` BPF mode. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Cross calls and TLB shootdowns** appear as CAL, TLB and RES rows in /proc/interrupts. In one case an agent reading /proc/cpuinfo each second sent a cross call to every CPU. ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=287s), 00:04:47) (BPF Performance Tools, ch. 6 CPUs, 6.3.15)
- **Loaded but unused modules** can burn CPU through reclaim callbacks. ZFS ARC reclaim took about 38% sys on hosts that never mounted ZFS. ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html)) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=466s), 00:07:46)
- **Do not use strace here.** It can slow the target by over 100x. `perf trace -s` and BPF tools are far cheaper. (BPF Performance Tools, ch. 6 CPUs, 6.3.10) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1294s), 00:21:34)

Overhead of the tools below scales with the syscall rate. syscount slowed a stress test of 3.2M syscalls/s/CPU by 30%, which implies about 0.06% at 6k/s/CPU. (BPF Performance Tools, ch. 6 CPUs, 6.3.10)

```sh
# group 1
grep -E 'CAL|TLB|RES' /proc/interrupts
lsmod
```

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
syscount -d 10
syscount -P -d 10
syscount -L -d 10 -p PID
argdist -i 10 -n 1 -H 't:syscalls:sys_enter_read():int:args->count'
perf stat -e raw_syscalls:sys_enter -a -I 1000 -- sleep 10
timeout -s INT 10 perf trace -s -p PID
sudo perf lock record -a -o $D/l.data -- sleep 10
sudo perf lock -i $D/l.data contention
rm -r "$D"
```

## Is "busy" CPU doing work? IPC, stalls and clock rate
For event selection and PMC details see techniques/pmcs.

1. Measure IPC with `perf stat`, system-wide or per PID. Counting mode is nearly free. (BPF Performance Tools, ch. 6 CPUs, 6.2.2) (Systems Performance 2e, ch. 6 CPUs, 6.5.5)
2. Check the output for scaling. `<not supported>` means the event is hidden, not zero. A bracketed percentage means the counters were multiplexed and the value is scaled, so request fewer events. ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.9)
3. Classify the workload with the IPC table below.
4. If stall-bound, break the stalls down: L1, LLC and TLB misses, `--topdown`, sampling on miss events, and `perf c2c` for false sharing. (Systems Performance 2e, ch. 6 CPUs, 6.5.5) ([MeetBSD CA: Performance Analysis of BSD](https://www.brendangregg.com/blog/2015-03-06/performance-analysis-bsd.html)) ([Linux perf Examples](https://www.brendangregg.com/perf.html))
5. Verify the real clock rate before comparing runs. ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=980s), 00:16:20)
6. When two systems produce matching flame graphs but run at different speeds, check the clock, then IPC, then stall causes, then tie the cause to a system change. In the KPTI case this explained a 27% loss. ([CPU utilization is WRONG](https://www.youtube.com/watch?v=QkcBASKLyeU&t=273s), 00:04:33)

| IPC | Likely | Action |
|---|---|---|
| Below about 0.2 (CPI above 5) | Stall-bound on memory or interconnect | Improve locality, bind to a NUMA node, use huge pages, copy less. A faster clock only adds stall cycles. (Systems Performance 2e, ch. 6 CPUs, 6.5.5) (Systems Performance 2e, ch. 6 CPUs, 6.3.7) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) |
| About 0.2 to 0.8 | Typical production, stall-heavy | IPC 0.7 to 0.8 with LLC hit 77 to 80% means the working set exceeds the LLC. ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=804s), 00:13:24) ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) |
| Above about 1 | Instruction-bound | Profile and remove work. A faster clock helps. (Systems Performance 2e, ch. 6 CPUs, 6.5.5) ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw&t=673s), 00:11:13) |
| High, with spin frames | Busy-waiting with no progress | Fix the lock, not the CPU. ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html)) |
| Sharp drop at the same %CPU | TLB walks (for example KPTI) | Check `tlbstat`, PCID and huge pages. ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html)) |

- **Calibrate thresholds locally.** The IPC ceiling equals the core's retire width, so measure known CPU-bound and memory-bound programs on the target hardware. Ignore CPI on CPUs below about 5% busy. ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html)) ([AMD64 PICs, CPI](https://www.brendangregg.com/blog/2007-02-27/amd64-pics.html))
- **Cache and TLB targets.** Aim for an LLC hit ratio near 99%. A KPTI stress test showed 27% DTLB and 22% ITLB walk cycles in `tlbstat`; similar numbers in production would justify TLB tuning. ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=1443s), 00:24:03) (BPF Performance Tools, ch. 6 CPUs, 6.2.2)
- **Branch mispredicts.** A mispredict rate around 1 to 1.5% was the baseline in one 2017 talk; much higher deserves investigation. Making hot-loop branches predictable or branch-free (for example conditional moves) is one fix (lab check pending). ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw)) ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))
- **Instruction-bound numeric loops.** Check the CPU's vector flags (avx2, avx512f) and annotate the hot loop with precise events. Scalar floating-point code where packed SIMD is available is a candidate; vectorization is often blocked by aliasing (`restrict`), loop-carried dependencies or strided access (lab check pending). ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills)) ([Linux perf Examples](https://www.brendangregg.com/perf.html))
- **Validating a change.** NUMA tuning moved IPC from 0.72 to 0.89, matching a 20 to 30% throughput gain. (Systems Performance 2e, ch. 6 CPUs, 6.6.13)
- **Clock rate traps.** `cpu MHz` in /proc/cpuinfo is the current, possibly power-saved speed. Get the real rate from turbostat `Bzy_MHz` or from the ratio of `cycles` to `ref-cycles`, always using deltas. (Systems Performance 2e, ch. 16 Case Study, 16.1.4) ([The MSRs of EC2](https://www.brendangregg.com/blog/2014-09-15/the-msrs-of-ec2.html)) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf))
- **Impossible readings can be real.** One EC2 instance ran at 130 to 160 MHz against a 2500 MHz base. Confirm with a second tool and a timed microbenchmark, then replace the instance. ([Sloth Cloud Instance](https://www.brendangregg.com/blog/2018-05-19/sloth-cloud-instance.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1567s), 00:26:07)
- **Governor and turbo.** An apparent 1.8x efficiency gain was really 1.6 GHz against 3.0 GHz. Turbo varies by more than 10% between hosts, so record MHz for every benchmark. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=980s), 00:16:20) ([The MSRs of EC2](https://www.brendangregg.com/blog/2014-09-15/the-msrs-of-ec2.html))

Overhead: counting is nearly free. For sampling on PMC events, use a large period (`-c`), never every event. Clock-rate tools read MSRs to show the real clock rate. (BPF Performance Tools, ch. 2 Technology Background, 2.12) ([Linux perf Examples](https://www.brendangregg.com/perf.html)) ([CPU utilization is WRONG](https://www.youtube.com/watch?v=QkcBASKLyeU&t=171s), 00:02:51)

```sh
# group 1
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor
grep MHz /proc/cpuinfo
grep -m1 flags /proc/cpuinfo
```

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf stat -a -- sleep 10
perf stat -e cycles,instructions -p PID -- sleep 10
perf stat -e cycles,ref-cycles,instructions -a -- sleep 10
perf stat -d -a -- sleep 10
perf stat -e branches,branch-misses -a -- sleep 10
perf stat -e dTLB-load-misses,iTLB-load-misses -a -- sleep 10
perf stat --topdown -a -I 1000 -- sleep 10
perf record -o $D/perf.data -e LLC-load-misses -c 10000 -a -g -- sleep 10
perf c2c record -o $D/perf.data -a -- sleep 10
timeout 15 turbostat --interval 5
cpupower frequency-info
cpupower idle-info
rm -r "$D"
```

perf c2c record fails on a KVM guest on 6.8 because memory events are unsupported. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

## Kernel and platform costs on compute work

| Cost | Signature | What to do |
|---|---|---|
| KPTI and other mitigations | Lower IPC, more TLB-walk cycles. Cost scales with syscall and switch rate: about 2% at 50k syscalls/s/CPU, 0.1 to 6% on Netflix workloads. | Check vulnerabilities and pcid. Reduce syscalls. Measure A/B at saturation. Disabling mitigations is a security risk. (Systems Performance 2e, ch. 3 Operating Systems, 3.4.3) ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html)) (Systems Performance 2e, ch. 6 CPUs, 6.9) |
| Slow clocksource | Clock-read frames (`pvclock_clocksource_read`, `check_events`) | On Xen, tsc cut CPU about 30% and latency 43%. On KVM or Nitro, switch only with a specific reason. ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=2060s), 00:34:20) |
| Automatic NUMA balancing | Wide shared tower in the icicle view | Measure migrations (`numamove.bt`) before setting `kernel.numa_balancing=0`. (BPF Performance Tools, ch. 14 Kernel, 14.4.11) ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html)) |
| CPU migration and cold caches | Same code runs slower and samples spread across many CPUs | Count `cpu-migrations` and histogram sample CPUs, then try binding. In a 14% Perl-loop gap between two systems, migration was only one possible cause, beside versions, compilers, libraries and clock speed. ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=583s), 00:09:43) ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1358s), 00:22:38) |
| THP | Results ranged from 5% less CPU to 25% more user CPU, plus defrag sys time | Netflix went back to `madvise`. Confirm with TLB PMCs. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1751s), 00:29:11) ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1622s), 00:27:02) |
| Legacy (Xen PV): hypercall frames in syscall stacks | `xen_hypercall_xen_version` and `check_events` under `syscall_trace_enter` | Shown only as sample perf report output from older profilers. ([Reducing AI Costs Through an Open AI Ecosystem](https://www.brendangregg.com/Slides/6Degrees_AIOpenEcosystem.pdf)) |
| Build differences | A frame present in one flame graph but missing from the other | Different optimization levels (-O3 against -O1) cost 30% CPU; a missing tail-call frame was the visible sign. Compare compiler versions and flags before blaming the kernel. ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=415s), 00:06:55) ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=334s), 00:05:34) |

```sh
# group 1
grep -r . /sys/devices/system/cpu/vulnerabilities
grep -c pcid /proc/cpuinfo
cat /sys/devices/system/clocksource/clocksource0/current_clocksource
cat /sys/devices/system/clocksource/clocksource0/available_clocksource
cat /proc/sys/kernel/numa_balancing
cat /sys/kernel/mm/transparent_hugepage/enabled
numastat
```

```sh
# group 2
perf stat -e cpu-migrations,context-switches -p PID -- sleep 10
bpftrace -e 'profile:hz:99 /pid == $1/ { @cpu = lhist(cpu, 0, 256, 1); } interval:s:10 { exit(); }' PID
```

## VMs and containers (CPU view only)
For details see environments/cloud-and-vms, environments/containers-cgroups and environments/kubernetes.

- **Steal.** Steady non-zero `%steal` is the hypervisor taking CPU. One hypervisor throttling case showed run-queue waits of 65 to 131 ms at 15% utilization. (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.2) (Systems Performance 2e, ch. 6 CPUs, 6.6.16)
- **No PMU.** perf falls back to `cpu-clock` sampling. That misses IRQ-disabled code, so add hardirqs and softirqs. If `cycles` is not supported, no IPC is available. (BPF Performance Tools, ch. 6 CPUs, 6.2.4) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
- **Limits first.** Measure usage against the quota or cap: it can bind, and queueing begin, long before physical CPUs reach 100%, and top does not show it. (Systems Performance 2e, ch. 6 CPUs, 6.5.2) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4)
- **Container throttling decision.**
  1. Read `cpu.stat` twice. A rising `throttled_usec` (v1: `throttled_time`) means the `cpu.max` cap binds. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) ([Container Performance Analysis at DockerCon 2017](https://www.brendangregg.com/blog/2017-05-15/container-performance-analysis-dockercon-2017.html))
  2. If it is not rising, check involuntary switches. If they are flat, the container is not CPU-limited. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
  3. If they are rising and the host has idle CPU, suspect cpusets or affinity, because shares only bite on a busy host. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) ([Container Performance Analysis at DockerCon 2017](https://www.brendangregg.com/blog/2017-05-15/container-performance-analysis-dockercon-2017.html))
  4. If the host is busy, compare usage with the shares: busy neighbors mean share-limited. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)

```sh
# group 1
cat /sys/fs/cgroup/CGROUP/cpu.stat
cat /sys/fs/cgroup/CGROUP/cpu.max
cat /sys/fs/cgroup/CGROUP/cpu.pressure
```

Profile or count one container from the host by filtering perf with `--cgroup` (`-G`). (BPF Performance Tools, ch. 15 Containers, 15.2.7)

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -F 99 -e cpu-clock --cgroup=CGROUP -a -g -- sleep 10
perf stat -e cycles,instructions -a -- sleep 5
rm -r "$D"
```

## Time-varying CPU: slice before summarizing
- **Short events vanish in a whole profile.** A 5 s burst inside 15 minutes is under 1% of samples, and 100 ms is 0.3% of a 30 s graph. Use FlameScope (see techniques/flame-graphs). ([Flame Scope](https://www.brendangregg.com/flamescope.html)) (Systems Performance 2e, ch. 6 CPUs, 6.7)

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -F 49 -a -g -- sleep 10
perf script -i $D/perf.data --header > $D/profile.stacks
rm -r "$D"
```

| Heat map pattern | Meaning |
|---|---|
| Dark vertical bars of about 50 to 400 ms with all CPUs busy | Usually garbage collection. ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2409s), 00:40:09) |
| White gaps with all CPUs idle | Blocking. Switch to off-CPU analysis. ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2506s), 00:41:46) ([Subsecond Offset Heat Maps](https://www.brendangregg.com/HeatMaps/subsecondoffset.html)) |
| One faint line with everything else idle | A single lock holder that others wait on. Flame-graph only that window. ([FlameScope Pattern Recognition](https://www.brendangregg.com/blog/2018-11-08/flamescope-pattern-recognition.html)) ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=277s), 00:04:37) |
| Horizontal band or diagonal line | Timer-aligned wakeup, or work followed by a fixed sleep. ([FlameScope Pattern Recognition](https://www.brendangregg.com/blog/2018-11-08/flamescope-pattern-recognition.html)) |

## Experiments and changes (only after measuring)
Record the current values first (governor, clocksource, nice, affinity, `kernel.perf_event_max_stack`) with the group 1 commands above. Kernel tuning usually yields 1 to 30%. Tunables copied from other sites go stale. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1376s), 00:22:56) ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=1414s), 00:23:34)

```sh
# group 3
sysctl -w kernel.numa_balancing=0
# rollback: sysctl -w kernel.numa_balancing=1
cpupower frequency-set -g performance
# rollback: cpupower frequency-set -g PREVGOVERNOR
echo tsc > /sys/devices/system/clocksource/clocksource0/current_clocksource
# rollback: write PREVSOURCE to the same file
chrt -b -p 0 PID
# rollback: chrt -o -p 0 PID
taskset -cp CPULIST PID
# rollback: taskset -cp ORIGLIST PID
renice -n 10 -p PID
# rollback: renice -n ORIGNICE -p PID
cpupower idle-set -D LATENCY_US
# rollback: cpupower idle-set -E
sysctl -w kernel.perf_event_max_stack=1024
# rollback: sysctl -w kernel.perf_event_max_stack=PREVVALUE
modprobe msr
# rollback: modprobe -r msr
```

- **Scalability test.** Restrict the workload to fewer CPUs with `taskset`. If throughput rises (one case doubled, another ran 28x faster), you have lock contention. Fix the lock rather than shipping the pinning. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1573s), 00:26:13) ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2267s), 00:37:47)
- **Clocksource changes** made via sysfs apply immediately and do not persist. Canary them while watching latency and clock drift. ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
- **Priority.** Give low-priority work positive nice or SCHED_BATCH, then confirm scheduler latency stays low for the important work. Real-time classes can lock out everything, including your shell. (Systems Performance 2e, ch. 6 CPUs, 6.5.8)
- **Performance governor.** It costs energy, so keep it only if it measurably helps. Keep turbo on in production and off for repeatable benchmarks. (Systems Performance 2e, ch. 6 CPUs, 6.9)

## Overhead quick reference

| Tool class | Cost | Guidance |
|---|---|---|
| vmstat, mpstat, sar, pidstat, /proc, PSI, perf stat counting | Negligible | Use freely. Prefer pidstat over top on hosts with thousands of processes. (BPF Performance Tools, ch. 6 CPUs, 6.2.1) (Systems Performance 2e, ch. 4 Observability Tools, 4.2.1) |
| profile, runqlen, perf record at 49 or 99 Hz | Low, set by the sample rate | perf.data post-processing costs CPU and disk on big hosts. (BPF Performance Tools, ch. 6 CPUs, 6.3.8) ([Linux 4.9's Efficient BPF-based Profiler](https://www.brendangregg.com/blog/2016-10-21/linux-efficient-profiler.html)) |
| runqlat, runqslower, cpudist, offcputime | Scales with the switch rate. Can exceed 10% on busy hosts. | Keep runs to about 10 s and filter by PID. 1M switches/s at 1 us each costs about 10% of 10 CPUs. (BPF Performance Tools, ch. 6 CPUs, 6.3.3) (BPF Performance Tools, ch. 6 CPUs, 6.3.9) |
| perf sched, sched_switch dumps to perf.data | Very high: about 100 MB per second is possible | Count first with perf stat. ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:20:26) (Systems Performance 2e, ch. 13 perf, 13.5) |
| strace | Over 100x slowdown | Avoid on production CPU paths. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1294s), 00:21:34) (BPF Performance Tools, ch. 6 CPUs, 6.3.10) |

Under about 10k events/s is negligible and over about 100k/s is measurable. For scale, about a million kernel events/s at about 69 ns each costs roughly 1 ms per CPU on a 64-CPU server, while user-space events at about 2.5 us add up. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=3089s), 00:51:29) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=2201s), 00:36:41)

## Symptom to next step

| Symptom | Next step |
|---|---|
| CPUs busy, top shows no culprit | Run execsnoop, hardirqs or softirqs, and a system-wide profile. ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=1064s), 00:17:44) (Systems Performance 2e, ch. 6 CPUs) |
| Latency high, CPU utilization low | Check steal, `cpu.stat` throttling and runqlat. (Systems Performance 2e, ch. 6 CPUs, 6.6.16) ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2194s), 00:36:34) |
| Faster CPUs did not help | Measure IPC and look for interconnect stalls, locks and false sharing. ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html)) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=2282s), 00:38:02) |
| 100% CPU, no app frames in the profile | Runtime internals such as a looping JIT compiler. Use a system profiler. ([Java Mixed-Mode Flame Graphs](https://www.youtube.com/watch?v=BHA65BqlqSk&t=667s), 00:11:07) ([[SCaLE 13x] Brendan Gregg | Linux Profiling at Netflix](https://www.youtube.com/watch?v=5iQmm8J6sxU&t=759s), 00:12:39) |

## Traps
- **Misread metrics.** Reading %CPU as useful work, load average as CPU demand, `ps` pcpu as current use, %iowait as a disk metric, or comparing vmstat `r` with zero. ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html)) ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) (Systems Performance 2e, appendix A USE Method: Linux) (Systems Performance 2e, appendix B sar Summary)
- **Stopping too early.** Stopping at "CPU bound" without naming the limit: clock, thread pool, cores, memory stalls or throttling. ([When to Hire a Computer Performance Engineering Team (2025) part 1 of 2](https://www.brendangregg.com/blog/2025-08-04/when-to-hire-a-computer-performance-engineering-team-2025-part1.html)) ([CPU utilization is WRONG](https://www.youtube.com/watch?v=QkcBASKLyeU&t=136s), 00:02:16)
- **Bad profiles.** Trusting profiles with broken stacks, stale JIT maps, idle samples left in, or no PEBS for instruction-level claims. ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=266s), 00:04:26)
- **Unequal comparisons.** Comparing hosts with different CPU models, LLC sizes, clock rates or neighbor load. One "3x faster" platform was an idle host against a saturated one. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=67s), 00:01:07) (Systems Performance 2e, ch. 16 Case Study, 16.1.8)
- **Unverified theories.** Blaming a component from a plausible theory instead of from cumulative counters and a profile. ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=466s), 00:07:46) ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=2161s), 00:36:01)

## Conflicts and changes
- **IPC thresholds.** Systems Performance 2e (2020) uses below about 0.2 as low and above about 1 as high (Systems Performance 2e, ch. 6 CPUs, 6.5.5). The 2017 sources split at 1.0; the post says that value was chosen from prior PMC work and should be calibrated with CPU-bound and memory-bound test workloads ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw)) ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html)). The 2021 talks call above about 2.0 instruction-bound and put production at 0.2 to 0.8 ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=1043s), 00:17:23) ([Computing Performance 2021: What's on the Horizon](https://www.brendangregg.com/Slides/YOW2021_ComputingPerformance.pdf)). Another talk uses about 0.5 or less as stall-bound ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=648s), 00:10:48), and a 2009 Opteron-era talk used CPI of 6 or more ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=2559s), 00:42:39). This file uses the book values plus local calibration.
- **System-wide utilization from vmstat.** The 2013 USE Linux checklist counts us+sy+st ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)). The 2020 book counts us+sy (Systems Performance 2e, appendix A USE Method: Linux). This file uses us+sy and reads st separately as steal; a 2013 talk likewise says to check the vmstat idle and stolen columns ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=1104s), 00:18:24).
- **USE check order.** The 2012 talk goes errors, utilization, saturation ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=2072s), 00:34:32). The 2017 talk goes errors, saturation, utilization ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=1248s), 00:20:48). The book says errors first (Systems Performance 2e, ch. 6 CPUs, 6.5.2). This file uses errors, then saturation, then utilization.
- **PMCs in cloud guests.** In 2014 to 2015, Xen guests had none ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo&t=2490s), 00:41:30). In 2017 the seven architectural PMCs became available on EC2 dedicated host types ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)), yet many instance types still lack PMCs and perf falls back to software events (BPF Performance Tools, ch. 6 CPUs, 6.2.4). Test per instance type.
- **Frame pointers by default.** The 2019 book says gcc omits them (BPF Performance Tools, ch. 2 Technology Background, 2.4). Since 2023 to 2024, Fedora and Ubuntu 24.04 LTS build with them ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)). Check the distro first.
- **Java symbols.** The book uses perf-map-agent and jmaps (BPF Performance Tools, ch. 12 Languages, 12.3.4). Newer JDKs (17+) offer `jcmd PID Compiler.perfmap` (not from Gregg's material: a note on later Linux changes, still to be confirmed). Both are listed.
- **KPTI cost.** The 2020 book gives 0.1 to 6% on Netflix workloads (Systems Performance 2e, ch. 3 Operating Systems, 3.4.3). The 2018 talk says up to 600% slower at 10M syscalls/s ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo&t=2295s), 00:38:15). Different operating points; newer CPUs skip KPTI (not from Gregg's material: a note on later Linux changes, still to be confirmed).
- **Clocksource.** The xen-to-tsc win (2014 to 2017) applied to older Xen types. kvm-clock measured about 20% slower than tsc in 2019 ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA)). Switch only for a specific reason on KVM or Nitro.
- **Defaults that changed with kernel versions.** PSI arrived in 4.20, and a 2018 talk still called it unmerged (Systems Performance 2e, ch. 6 CPUs, 6.6.1) ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo)). On 6.8 migration cost lives in debugfs and delay accounting is off by default. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **cgroup v1 to v2.** v1 `throttled_time` became v2 `throttled_usec`, with the limit in `cpu.max` (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). v2 names are used.
- **Scheduler.** On 6.8 debugfs lists `base_slice_ns`, fitting EEVDF, and `runqlat` still runs, so the run-queue latency method is unchanged. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) The move from CFS came in 6.6. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **`perf stat --topdown` interval.** Current perf docs recommend always pairing `--topdown` with `-I`, at intervals of no more than a few seconds. The reason is that the 8-bit metric fields lose precision unless they are reset regularly, and their own example uses `-I1000` ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/topdown.txt). The command is now `perf stat --topdown -a -I 1000 -- sleep 10`. `-I` takes milliseconds ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-stat.txt). The block stays group 2.
