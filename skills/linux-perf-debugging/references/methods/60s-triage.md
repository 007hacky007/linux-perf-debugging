# 60-Second Triage: The First Minute on a Linux Host

## When to load this file
Load this file when you have just reached a slow or misbehaving Linux host or container host and nobody knows which resource is involved. It also applies when dashboards have not explained the problem and you need a fast, low-risk sweep that clears or implicates CPU, memory, disk and network before you pick deeper tools. Load it as well when you need to read the output of uptime, dmesg, vmstat, mpstat, pidstat, iostat, free, sar or top during an incident.

## What this pass is and is not
- It is about ten traditional counter tools run in a fixed order during the first minute. It needs no BPF, so it works almost anywhere. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3) (Systems Performance 2e, ch. 1 Introduction, 1.10.1) ([Brendan Gregg: Overview](https://www.brendangregg.com/overview.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1666s), 00:27:46) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=1112s), 00:18:32)
- Its job is to catch obvious problems or produce clues that point to deeper tools. It is triage, not root-cause analysis. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3) ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=1192s), 00:19:52)
- It is the default start when nobody knows where to look, and it often finds the issue by itself. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=820s), 00:13:40) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=1112s), 00:18:32)
- A clean pass does not prove the host is healthy. A checklist only finds what its author foresaw. ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=2796s), 00:46:36) (BPF Performance Tools, ch. 3 Performance Analysis, 3.2.4) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=2797s), 00:46:37)
- In Gregg's method order, this checklist comes first, then USE and workload characterization (see methods/use, methods/workload-characterization). ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1666s), 00:27:46)
- The tools only read statistics the kernel already keeps, on Linux mostly under /proc, so their overhead is negligible. Always run them before any tracing tool. ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=1202s), 00:20:02) ([Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=oc9000dM9-k&t=1872s), 00:31:12)
- Do not start with custom tracing. Without this pass you miss easy problems and work without scope. ([part 1 (part 2)](https://www.youtube.com/watch?v=mwL_WXeH2IU&t=861s), 00:14:21) ([Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=oc9000dM9-k&t=1912s), 00:31:52)
- Do not run every tool you know instead of this list. That is the tools or streetlight anti-method (see methods/anti-methods). ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=3093s), 00:51:33) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=3291s), 00:54:51) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=361s), 00:06:01)
- Do not replace the list with a shortcut such as sorting `ps` by CPU and listing listeners. That skips load, run queue, disk and network error checks. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3) ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html))
- The method is portable. On an unfamiliar OS, keep the steps fixed and find the local tool that supplies each metric. ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html))

## Before you type anything
1. Get a one-line problem statement. Is there a real problem, how is it measured, since when, what changed, and why was this component blamed? A reporter's theory such as "slow disks" is often only a guess (see methods/problem-statement). (Systems Performance 2e, ch. 1 Introduction, 1.11.1) (BPF Performance Tools, ch. 3 Performance Analysis, 3.1.1)
2. At fleet scale, look at dashboards first: fleet-wide, then per instance. SSH in to run the checklist only when they fail to explain the issue. ([Linux Performance Analysis in 60s (video)](https://www.brendangregg.com/blog/2015-12-03/linux-perf-60s-video.html)) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA)) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=1727s), 00:28:47)
3. In an outage, the goal is to locate and mitigate the failing component. Do a short fixed sweep and do not watch interval output for minutes. Deep analysis comes later. ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=1945s), 00:32:25)
4. On production, try observability tools first: benchmarks and load generators change system state and can perturb workloads. A consultant may start with observability tools only, to earn trust for production access. ([What is Observability](https://www.brendangregg.com/blog/2021-05-23/what-is-observability.html)) (Systems Performance 2e, ch. 1 Introduction, 1.7)
5. Get host access if you can. Inside a container, metrics and permissions are limited. (Systems Performance 2e, ch. 16 Case Study, 16.1.2)
6. Move fast in auto-healing fleets. Failover leaves affected hosts idle and restarts erase evidence. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.1) ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))
7. Save every output as you go. Gregg's own case study lacked a saved output for one check. (Systems Performance 2e, ch. 16 Case Study, 16.1.6)
8. If the user already captured some of these outputs, reuse them, but check their timestamps against the incident window (lab check pending). ([simple-tec/linux-performance-annlysis-skill](https://github.com/simple-tec/linux-performance-annlysis-skill))
9. When a tool is missing or lacks permission, write that down as an unknown instead of silently skipping the step, and fix the gap afterwards. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)) ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))
10. For an A/B question such as old versus new platform, run the same commands on both hosts at the same moment so the traffic mix matches. On shared hosts, filter by PID. (Systems Performance 2e, ch. 16 Case Study, 16.1.2) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))

## The checklist, in order
The order goes from broad health (load, kernel errors) to rolling system stats, then per-CPU, per-process, disk, memory, network, TCP, and a final cross-check. ([EuroBSDcon: System Performance Analysis Methodologies](https://www.brendangregg.com/blog/2017-10-28/bsd-performance-analysis-methodologies.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1676s), 00:27:56) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=3113s), 00:51:53)

| # | Command | Question | Stop or move on when |
|---|---|---|---|
| 1 | `uptime` | Is load rising, steady or falling? | After a few seconds. It is only a trend clue. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=987s), 00:16:27) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=458s), 00:07:38) |
| 2 | `dmesg -T \| tail` | Did the kernel report errors that can cause performance issues, such as OOM kills or SYN floods? | When no such errors appear. ([Linux Performance Analysis in 60s (video)](https://www.brendangregg.com/blog/2015-12-03/linux-perf-60s-video.html)) (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.2) |
| 3 | `vmstat -SM 1` | Is there CPU saturation, swapping, or a shift in the user/system split? | Skip the first line, then read 3 to 5 lines. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.3) (Systems Performance 2e, ch. 1 Introduction, 1.10.1) |
| 4 | `mpstat -P ALL 1` | Is any single CPU hot? Are irq, soft or steal high? | When every CPU is balanced and not pinned. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.4) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=549s), 00:09:09) |
| 5 | `pidstat 1` | Which processes use CPU, and does that change over time? | When the consumers are known. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.5) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=932s), 00:15:32) |
| 6 | `iostat -xz 1` | What load do the disks get, and what latency and queueing result? | No device shows I/O: stop looking at disks. ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1170s), 00:19:30) |
| 7 | `free -m` | Is `available` near zero? Is swap in use? | When `available` is ample. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.7) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1250s), 00:20:50) |
| 8 | `sar -n DEV 1` | Is any interface near its link or instance limit? | When throughput is well below the limit. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.8) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA)) |
| 9 | `sar -n TCP,ETCP 1` | What are the connection rates, and are retransmits or failures rising? | When retrans/s is zero or at its usual baseline. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.9) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1246s), 00:20:46) |
| 10 | `top` | Does the overall picture agree with steps 1 to 9? | Done. Turn the findings into leads. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.10) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA)) |

The sources run the interval tools with no count, so they run until interrupted. The counts below make them exit on their own when run non-interactively. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0)) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0))

```sh
# group 1
uptime
nproc
dmesg -T | tail -50
journalctl -k -n 50 --no-pager
vmstat -SM 1 5
mpstat -P ALL 1 5
pidstat 1 5
iostat -xz 1 5
free -m
sar -n DEV,EDEV 1 5
sar -n TCP,ETCP 1 5
top -b -n 1
```

- `nproc` is there because a load value means nothing without the CPU count. The mpstat header also shows it. (Systems Performance 2e, ch. 16 Case Study, 16.1.3)
- `dmesg` needs root on many distros because of `kernel.dmesg_restrict`. `journalctl -k` is the fallback. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- `sar -n DEV,EDEV` adds interface errors and drops to step 8. `sar -n TCP,ETCP,DEV 1` merges steps 8 and 9 into one command. ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA))
- SP2e's checklist uses `iostat -sxz 1` for disk IOPS, throughput, average wait time and percent busy. (Systems Performance 2e, ch. 1 Introduction, 1.10.1)
- mpstat, pidstat, iostat and sar come from the sysstat package, which is often not installed by default (see "When the tools are missing"). ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))

Optional variants that make the output easier to read non-interactively:

```sh
# group 1
uname -a
iostat -xzy 1 5
top -b -n 2 -d 1
pidstat -u -p PID 1 5
```

- `uname -a` records the kernel version, which decides whether PSI (4.20+) exists and whether delay accounting is on by default (lab check pending). ([simple-tec/linux-performance-annlysis-skill](https://github.com/simple-tec/linux-performance-annlysis-skill)) (Systems Performance 2e, ch. 6 CPUs, 6.6.1)
- `iostat -y` omits the since-boot first report, so every printed report is live (lab check pending). ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))
- A single batch iteration of top may show its CPU summary percentages averaged since boot. Two iterations one second apart, reading the second frame, avoid that (lab check pending). ([simple-tec/linux-performance-annlysis-skill](https://github.com/simple-tec/linux-performance-annlysis-skill))
- `pidstat -p PID` restricts the log to the processes you care about on a shared host. (Systems Performance 2e, ch. 16 Case Study, 16.1.6) ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))

To keep a record (step 7 above), write the outputs to files:

```sh
# group 3
# changes the system: writes files under /tmp/triage. Rollback: rm -rf /tmp/triage
mkdir -p /tmp/triage
vmstat -SM 1 5 | tee /tmp/triage/vmstat.txt
mpstat -P ALL 1 5 | tee /tmp/triage/mpstat.txt
iostat -xz 1 5 | tee /tmp/triage/iostat.txt
```

## Reading each command

### uptime
- The three values are 1-, 5- and 15-minute exponentially damped moving sums, not true window averages. One steady runnable thread reads only about 0.62 after one minute, about 62% of its true load of 1.0. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.1) ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) (Systems Performance 2e, ch. 6 CPUs, 6.6.1) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=458s), 00:07:38)
- Linux also counts D-state (uninterruptible) tasks: disk and NFS I/O and some lock waits. Load is therefore total demand, so load above the CPU count only may mean CPU saturation on Linux: confirm it with other tools. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) (Systems Performance 2e, appendix A USE Method: Linux) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=989s), 00:16:29) ([Performance Analysis for BSD](https://www.youtube.com/watch?v=uvKMptfXtdo&t=316s), 00:05:16)
- 1-minute well above 15-minute: the problem is recent and getting worse. All three equal and high: it is probably still happening, so continue down the list. ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA)) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=1168s), 00:19:28) (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.1)
- 1-minute well below 15-minute on a host reported as slow: the load trend is decreasing. Use the load-average trend to judge whether a problem is increasing, decreasing or steady. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) (Systems Performance 2e, ch. 16 Case Study, 16.1.3)
- Compare against this host's own known-good level, not a universal threshold. One system ran fine at a load/CPU ratio of 5.5 to 8, while most suffer near 2. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html))
- High load with nothing busy in top can mean D-state tasks or a flood of short-lived processes. ([Brendan Gregg: Overview](https://www.brendangregg.com/overview.html)) ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=1377s), 00:22:57)

### dmesg -T | tail
- Look for OOM-killer lines (victim and its RSS), SYN flood warnings on a port, I/O or hardware errors, and full filesystems. The kernel often names the problem directly. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.2) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=1978s), 00:32:58) ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html))
- A Linux oops can kill one process while the box stays up. A healthy-looking host may already have hit a kernel bug. ([Solaris to Linux Migration 2017](https://www.brendangregg.com/blog/2017-09-05/solaris-to-linux-2017.html))
- Machine-check and memory errors show up here. Degrading hardware can cost performance before it fails outright. For detail, use rasdaemon (`ras-mc-ctl --summary`) and the EDAC counters. mcelog is deprecated. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Check thermal throttling messages here too when CPU speed looks low. (Systems Performance 2e, ch. 6 CPUs, 6.5.1)
- Make reading logs a habit. Gregg once traced truncated web pages to a log entry showing the hosting provider killing PHP at a short CPU-time limit. ([A New, Static, Blog](https://www.brendangregg.com/blog/2014-04-20/a-new-static-blog.html))

### vmstat -SM 1
- Skip the first line, which holds since-boot averages for the rate columns. The procs and memory columns show current values. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.3) (Systems Performance 2e, ch. 6 CPUs, 6.6.2) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=599s), 00:09:59)
- The first line is also a free baseline. If it matches the live lines, the "sudden" problem may have existed since boot. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1162s), 00:19:22) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=690s), 00:11:30)
- `r` is running plus runnable tasks and excludes I/O, so it is a better CPU saturation signal than load. Saturation means `r` stays clearly above the CPU count. (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html)) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA)) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=919s), 00:15:19)
- Linux load includes D-state tasks while `r` is the CPU run queue length, so high load with low `r` points to D-state I/O or lock waits. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html))
- Non-zero `si`/`so` means swapping, a performance cliff usually caused by an application growing until it fills memory. A low `free` value by itself is normal. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.3) (Systems Performance 2e, ch. 7 Memory, 7.5.1) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=944s), 00:15:44)
- `us` dominant: profile user code. High `sy`: look at syscalls and I/O. A shift away from the workload's normal user/system ratio means kernel work or I/O patterns changed. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.3) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1130s), 00:18:50) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=547s), 00:09:07)
- One community checklist treats `sy` averaging above about 20% as worth exploring. Use it only as a prompt, against this workload's usual ratio (lab check pending). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
- `wa` is a form of idle time, not busy time, so even a constant `wa` is not a disk verdict: confirm with iostat latency. `st` is CPU taken by the hypervisor or other tenants. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.3) (Systems Performance 2e, ch. 6 CPUs, 6.6.2) (Systems Performance 2e, ch. 9 Disks, 9.3.11)
- Plain `vmstat 1` reports memory in KiB. `-SM` switches to megabytes. (Systems Performance 2e, ch. 1 Introduction, 1.10.1) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
- `sar -B 1` reports page scans (pgscank/pgscand) and pages paged in and out. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1185s), 00:19:45)

### mpstat -P ALL 1
- The main use is checking balance. One CPU near 100% while the rest idle is a single-threaded bottleneck or concentrated IRQ/softirq work, and the average hides it. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.4) (Systems Performance 2e, ch. 6 CPUs, 6.5.1) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=549s), 00:09:09) ([Solaris Performance: Introduction](https://www.brendangregg.com/Slides/Sun2007_Solaris_Performance_Intro.pdf))
- In a 2-CPU mpstat example, one CPU was at 84 to 85% user while the other was at 14 to 17% user and 82 to 86% idle, about 50% idle overall. The slides attribute this to under-utilised CPUs caused by poor threading architecture. ([Solaris Performance: Introduction](https://www.brendangregg.com/Slides/Sun2007_Solaris_Performance_Intro.pdf))
- Utilization is 100 minus %idle. Then route on the dominant column: %iowait to disk tools, %sys to kernel profiling, %irq/%soft to interrupt distribution, %steal to causes outside the guest. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.4) (Systems Performance 2e, ch. 6 CPUs, 6.6.3) (Systems Performance 2e, ch. 16 Case Study, 16.1.3)
- Legacy (Solaris): mpstat's first line with an interval is the since-boot summary. Compare it with live values: values far apart mean behavior changed recently. ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4)) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=56s), 00:00:56)
- A "CPU" here is a logical CPU: 2 sockets x 4 cores x 2 hyperthreads gives 16. ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=92s), 00:01:32) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4)) On Linux, `lscpu -e` maps them. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

### pidstat 1
- It prints a scrolling log rather than redrawing, so brief states stay visible and you can paste the output into a ticket. Prefer it over top for evidence. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.5) (BPF Performance Tools, ch. 6 CPUs, 6.2.1) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=504s), 00:08:24)
- %CPU is summed across CPUs, so 500 means about five busy CPUs. One sysstat release briefly capped it at 100, so know your version. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.5) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA))
- `-t` gives per-thread rows that find the thread behind a hot CPU. System-heavy threads lead to kernel analysis, user-heavy threads to a profiler. (Systems Performance 2e, ch. 6 CPUs, 6.6.7) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=935s), 00:15:35)

### iostat -xz 1
- Ignore the first report, which covers time since boot. `-z` hides idle devices. (Systems Performance 2e, ch. 9 Disks, 9.6.1) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=800s), 00:13:20) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0))
- The left-hand columns are the applied workload: `r/s`, `w/s`, `rkB/s`, `wkB/s`, merges. Sometimes the problem is simply too much load. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.6) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1170s), 00:19:30) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=800s), 00:13:20)
- `r_await` (ms, queueing plus service) is what readers experience and usually matters most. A high `w_await` may be background write-back that no application waits on. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.6) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1170s), 00:19:30) ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html))
- An `aqu-sz` above 1 can mean saturation, but devices that serve I/O in parallel blur this signal. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.6) (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html))
- `%util` above about 60% usually costs performance, and SP2e also flags average await over about 10 ms. SSD, NVMe, RAID and cloud volumes can show 100% and still accept more work. (Systems Performance 2e, ch. 9 Disks, 9.5.1) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1194s), 00:19:54) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=879s), 00:14:39)
- Legacy (older sysstat): `svctm` is inferred and misleading, and newer sysstat removes it, so ignore it. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=864s), 00:14:24) (Systems Performance 2e, ch. 9 Disks, 9.6.2)
- If someone blames the disks, measure at the filesystem layer as well. Busy disks may be doing write-back or readahead the application never waits on. ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=1883s), 00:31:23) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=1065s), 00:17:45)

### free -m
- Judge headroom from `available`, which counts reclaimable page cache. A large buff/cache helps filesystem performance and is not a leak. `-w` splits buffers from cache. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.7) (Systems Performance 2e, ch. 7 Memory, 7.5.1) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1250s), 00:20:50)
- Compare the cache size with the working set. A dataset larger than the cache defeats it. ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html))
- Before calling it memory pressure, confirm swapping (si/so), scanning (`sar -B`) and memory PSI. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Inside a container, `free` does not reflect the cgroup memory limit. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac))

### sar -n DEV,EDEV 1
- Compare `rxkB/s` and `txkB/s` with the link or instance limit, one direction at a time. `%ifutil` appears when the link speed is known, and `ethtool` reports the speed. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.8) (Systems Performance 2e, ch. 10 Network, 10.5.2) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA)) ([Solaris Performance: Introduction](https://www.brendangregg.com/Slides/Sun2007_Solaris_Performance_Intro.pdf))
- Throughput stuck at a round number suggests an interface, instance or firewall limit. ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2761s), 00:46:01)
- Interface statistics include errors as well as byte counts, so check both. ([Solaris Performance: Introduction](https://www.brendangregg.com/Slides/Sun2007_Solaris_Performance_Intro.pdf))

### sar -n TCP,ETCP 1
- `active/s` counts outbound connects and `passive/s` counts inbound accepts, which characterizes the load. A non-zero `retrans/s` suggests network or remote-host trouble. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.9) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA)) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=1285s), 00:21:25)
- Retransmitted divided by sent segments is a crude health ratio. Expect a higher baseline with mobile or distant clients. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1246s), 00:20:46)
- `atmptf/s` and `orsts/s` are among the TCP error metrics that `sar -n ETCP` reports. (Systems Performance 2e, appendix B sar Summary)

### top
- Use it last, to confirm load, the CPU split, memory, top processes and zombies. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.10) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1684s), 00:28:04)
- top refreshes the screen, so use it to double-check and confirm the metrics from steps 1 to 9. If it looks very different, take more samples before concluding. ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=1882s), 00:31:22) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
- %CPU is not normalized: 417 means about four CPUs. top misses short-lived processes, may hide kernel threads, and costs CPU itself (htop even more). (Systems Performance 2e, ch. 6 CPUs, 6.6.6) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1012s), 00:16:52) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=647s), 00:10:47)
- A high %CPU can be memory stall cycles. Check IPC with `perf stat` before calling a process CPU-bound (see techniques/pmcs). ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=699s), 00:11:39)
- Interactive top redraws the screen and loses transient states. Terminal flow control (Ctrl-S to pause, Ctrl-Q to resume) can freeze a frame long enough to read it (lab check pending). (BPF Performance Tools, ch. 6 CPUs, 6.2.1) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))

## Cheap extras in the same pass
These cost as little as the main list. They cover pressure stall information, D-state tasks, per-process disk I/O, context switches, TCP counters, paging scans, interrupts and topology. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM)) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=109s), 00:01:49) (Systems Performance 2e, ch. 7 Memory, 7.4.1)

```sh
# group 1
cat /proc/loadavg
cat /proc/pressure/cpu /proc/pressure/memory /proc/pressure/io
ps -eo state,pid,comm
ps -eo pid,comm,rss --sort=-rss | head -20
pidstat -t 1 5
pidstat -d 1 5
pidstat -w 1 5
nstat -saz
ip -s link
sar -B 1 5
sar -w 1 5
free -w -m
df -h
cat /proc/interrupts
cat /proc/softirqs
lscpu -e
```

- PSI (Linux 4.20+) reports stall percentages per resource over avg10, avg60 and avg300. It names the pressured resource more directly than load does. avg10 well above avg300 means pressure is building. (Systems Performance 2e, ch. 6 CPUs, 6.6.1) (Systems Performance 2e, ch. 7 Memory, 7.5.2) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=967s), 00:16:07)
- Tasks in state D in the `ps` listing are counted in the load average. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html))
- Sorting `ps` by RSS gives a quick list of the largest memory consumers when dmesg shows OOM or `available` is low (lab check pending). (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.2) ([SiyuanSun0736/perf_skill](https://github.com/SiyuanSun0736/perf_skill))
- Do not sort `ps` by %CPU to find hot processes: it is a lifetime average, while `pidstat 1` shows current use per interval. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.5) ([SiyuanSun0736/perf_skill](https://github.com/SiyuanSun0736/perf_skill))
- `pidstat -d` exposes unexpected disk consumers, such as a cron backup or a journaling thread instead of the database. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1327s), 00:22:07)
- `pidstat -w` with high involuntary context switches suggests CPU contention. ([Solaris Performance: Introduction](https://www.brendangregg.com/Slides/Sun2007_Solaris_Performance_Intro.pdf)) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=2375s), 00:39:35)
- Use `nstat -s`. Plain `nstat` resets the counter history that others may depend on. (Systems Performance 2e, ch. 10 Network, 10.6.4)
- In `sar -B`, `pgscank/s` is kswapd scanning and `pgscand/s` is direct reclaim. Scanning sustained for more than about 10 s means memory pressure. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1185s), 00:19:45) (Systems Performance 2e, ch. 7 Memory, 7.4.1)
- To check for process churn when top's processes do not add up, count exec events per second with `perf stat -e sched:sched_process_exec -I 1000`. (BPF Performance Tools, ch. 6 CPUs, 6.2.5)
- For a specific suspicion such as a file descriptor leak, try basic checks like `lsof` or counting entries in `/proc/PID/fd` before reaching for BPF. ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=1192s), 00:19:52)

## Turning findings into leads
1. Read with a USE mindset: errors first (unambiguous), saturation second (something is waiting), utilization last (50 to 80% busy may not matter). ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=1242s), 00:20:42) (Systems Performance 2e, ch. 16 Case Study, 16.1.2)
2. Write one line per resource. Record positive findings (abnormal) and negative findings (zero retransmits, ample `available`, clean dmesg). ([Linux Performance Analysis in 60s (video)](https://www.brendangregg.com/blog/2015-12-03/linux-perf-60s-video.html))
3. Use the negative findings to defer whole areas until the leads are examined. Turn the positive findings into a few leads, each paired with a follow-up tool; the 2015 demo had two. ([Linux Performance Analysis in 60s (video)](https://www.brendangregg.com/blog/2015-12-03/linux-perf-60s-video.html))
4. Give each row a verdict such as OK, suspect or exonerated. Cleared resources stay cleared only for now, and anything not checked is a known unknown (lab check pending). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
5. Judge each value against a baseline: this host's history, the since-boot line, or peer hosts. A 91% cache hit ratio looked fine until peers showed more than 98%. (Systems Performance 2e, ch. 1 Introduction, 1.11.1) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1162s), 00:19:22)
6. Rough impact estimate, valid only when vmstat `r` is close to the load: threads wait about load/CPUs minus 1 of the time, and removing that wait gives about 1/(1 - wait) speedup. (Systems Performance 2e, ch. 16 Case Study, 16.1.3)
7. For example, load 85 on 48 CPUs gives about 0.77 waiting and roughly a 4x gain. A matching magnitude still explains nothing, so keep drilling (see methods/drill-down). (Systems Performance 2e, ch. 16 Case Study, 16.1.3)

Example finding sheet, after the 2015 demo: ([Linux Performance Analysis in 60s (video)](https://www.brendangregg.com/blog/2015-12-03/linux-perf-60s-video.html))

```text
load: steady | dmesg: clean | cpu: usr >90%, even across CPUs, some idle
mem: available ample, no si/so | disk: not pursued | net: low throughput
tcp: retrans 0, steady active/s
leads: 1) CPU profile + flame graph  2) identify remote endpoints, measure latency
deferred: memory, disk, filesystem
```

### Reading to next tool

| Triage reading | Interpretation | Next step |
|---|---|---|
| High load, low CPU utilization | D-state disk/NFS or lock waits, not CPU | vmstat `b`, `ps` state D, PSI io, then `offcputime` (see methods/off-cpu); if their device completes no I/O at all, the I/O is stuck in a layer: check each layer's state (methods/evidence, D state) ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) ([Brendan Gregg: Overview](https://www.brendangregg.com/overview.html)) ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) |
| vmstat `r` clearly above CPU count, `us` high | CPU saturation | pidstat for consumers, runqlat for wait, then CPU flame graph (see techniques/flame-graphs) (Systems Performance 2e, ch. 6 CPUs, 6.5.1) (Systems Performance 2e, appendix A USE Method: Linux) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA)) |
| Mostly `us`, evenly spread | Application CPU work | `perf record -F 99 -a -g` and a flame graph ([Linux Performance Analysis in 60s (video)](https://www.brendangregg.com/blog/2015-12-03/linux-perf-60s-video.html)) (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.3) |
| One CPU at 100% | Single hot thread or IRQ; more CPUs will not help | `pidstat -t` or `top -H`, then profile that thread (Systems Performance 2e, ch. 6 CPUs, 6.5.1) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=581s), 00:09:41) |
| Hot CPU dominated by %soft or %irq | Interrupts concentrated on one CPU | /proc/interrupts, IRQ affinity, RSS/RPS, irqbalance ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) |
| High `sy` | Syscall, I/O or context-switch cost | syscount or `perf trace` summary; `perf stat -e cs` if saturated with no I/O ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1130s), 00:18:50) (Systems Performance 2e, ch. 16 Case Study, 16.1.3) |
| Non-zero %steal | Hypervisor or neighbours taking CPU | Fix lies outside the guest: instance type or host (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.3) (Systems Performance 2e, appendix B sar Summary) |
| CPU busy but top does not add up | Short-lived processes (scripts, crash loops, cron) | execsnoop, or atop ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/dtracevstruss.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1020s), 00:17:00) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=533s), 00:08:53) |
| OOM in dmesg | Memory ran out | `free` available, vmstat si/so, per-process RSS (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.2) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA)) |
| si/so non-zero | Memory exhausted; disk load may be a side effect | See resources/memory ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) |
| App blames disk, iostat shows no I/O | Not the disk | Check vmstat for high `sy` (cached FS on CPU) and swapping ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2495s), 00:41:35) |
| High await, high util, deep queue | Workload saturating the device | Reduce or spread load; confirm with biolatency (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.6) |
| High await, queue about 1 to 2, normal I/O sizes | Device itself slow | biolatency, biosnoop ([Poor Disk Performance](https://www.brendangregg.com/blog/2021-05-09/poor-disk-performance.html)) |
| Heavy reads, buff/cache smaller than dataset | Cache busting | cachestat hit ratio ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html)) |
| SYN flood in dmesg | Accept backlog overflow from a surge or an attack | Check `passive/s` and the SNMP counters (`nstat -s`) (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.2) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA)) |
| Rising retrans/s | Network path or remote host | tcpretrans: ESTABLISHED points to the path, SYN_SENT to an overloaded remote; one remote versus many separates host from network (BPF Performance Tools, ch. 3 Performance Analysis, 3.4.9) ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA)) |
| Interface throughput near link speed | NIC saturated | Rebalance or scale out (see resources/network) (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.8) |
| Very high syscall rate, no memory scanning | Polling or redundant-call loop | Count syscalls by process, then by stack ([How to Build Better Applications With Oracle Solaris DTrace](https://www.brendangregg.com/Slides/OOW2010_DTrace.pdf)) ([part 1 (part 2)](https://www.youtube.com/watch?v=mwL_WXeH2IU&t=1011s), 00:16:51) |

## Escalation after the checklist
- If the counters already point at one subsystem, go directly to that subsystem's tools (see resources/cpu, resources/disk-and-fs, resources/network). ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2040s), 00:34:00)
- If nothing stands out, sweep the BPF book's BCC checklist in order: execsnoop, opensnoop, ext4slower (or the xfs/btrfs/zfs variant), biolatency, biosnoop, cachestat, tcpconnect, tcpaccept, tcpretrans, runqlat, profile. The 2017 talk's version has twelve tools, adding gethostlatency between tcpretrans and runqlat. (BPF Performance Tools, ch. 3 Performance Analysis, 3.4) ([USENIX/LISA 2016 Linux bcc/BPF Tools](https://www.brendangregg.com/blog/2017-04-29/usenix-lisa-2016-bcc-bpf-tools.html)) ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2077s), 00:34:37)
- These tools cover what the counters cannot show: short-lived processes, latency distributions, and why a resource is busy. ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=1443s), 00:24:03) (BPF Performance Tools, ch. 3 Performance Analysis, 3.4)
- Overhead scales with the event rate. Prefer tools that trace rare events (TCP state changes, retransmits) over per-packet ones. If unsure, measure the workload with the tool on and off. ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=1645s), 00:27:25) ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=2560s), 00:42:40)
- Tool locations differ by distro. Ubuntu/Debian installs them with a `-bpfcc` suffix (`execsnoop-bpfcc`, in /usr/sbin), and the tools ran with sudo. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Fedora/RHEL puts them in /usr/share/bcc/tools, and running without root was not checked. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Without BPF, the ftrace-based perf-tools versions are a fallback (see environments/no-bpf-fallback). ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=364s), 00:06:04) ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g&t=609s), 00:10:09)

```sh
# group 2
# overhead: execsnoop, tcpconnect, tcpaccept, tcpretrans negligible (rare events);
# profile and perf record: sampling at 49-99 Hz per CPU, low;
# opensnoop, ext4slower, biolatency, biosnoop, cachestat: proportional to open/IO/cache event rate;
# runqlat: every wakeup and context switch, noticeable above ~1M events/s, keep runs short;
# perf record writes $D/perf.data.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
timeout 10 execsnoop -t
timeout 10 opensnoop -x
timeout 10 ext4slower 10
biolatency -m 10 1
sudo timeout -s INT 10 biosnoop-bpfcc
cachestat 1 5
timeout 10 tcpconnect
timeout 10 tcpaccept
timeout 10 tcpretrans
runqlat 10 1
# On kernel 6.8, tcpretrans-bpfcc (bcc 0.29.1) fails to compile: include/linux/bpf-cgroup.h reports BPF_CGROUP_UNIX_CONNECT undeclared. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
profile -F 49 10
perf record -o $D/perf.data -F 99 -a -g -- sleep 10
rm -r "$D"
```

Overhead sources for the comment above: (BPF Performance Tools, ch. 6 CPUs, 6.3.1) (BPF Performance Tools, ch. 6 CPUs, 6.3.8) (Systems Performance 2e, ch. 10 Network, 10.6.11) (BPF Performance Tools, ch. 6 CPUs, 6.3.3) (Systems Performance 2e, ch. 6 CPUs, 6.6.16)

- Write custom tracing only after the counters and the ready-made tools, because it costs cycles on every event it instruments (see techniques/bpftrace). ([Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=oc9000dM9-k&t=1902s), 00:31:42)
- `iotop` ranks threads by the share of time they spend waiting on I/O, which compares better than byte counts. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1623s), 00:27:03) It depends on delay accounting, which is off by default on kernel 6.8. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) The ranking by wait share and the exact 5.14 start version were not verified. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

```sh
# group 2
# overhead: low, reads /proc per-task delay stats; bounded to 3 samples of 5 s
iotop -bod5 -n 3
timeout 10 syscount -P -d 10
```

```sh
# group 3
# enables delay accounting (small per-task cost). Rollback: sysctl -w kernel.task_delayacct=0
sysctl -w kernel.task_delayacct=1
```

## Per-resource follow-on checklists
Use these when one resource is implicated, before moving to the resource files. ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2433s), 00:40:33) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2719s), 00:45:19)

**Disk**
1. Any I/O at all in `iostat -xz 1`? If not, stop. ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html))
2. Rule out swapping and high `sy` in vmstat. Check for nearly full filesystems with `df -h`. ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2433s), 00:40:33)
3. Check filesystem latency before block latency: `ext4slower 10`, `ext4dist 1`, then `biolatency 1`. ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html))
4. Check error counters. ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html))

```sh
# group 1
cat /sys/block/DEV/device/ioerr_cnt
```

```sh
# group 2
# overhead: low, one-shot reads of the device SMART error log and the rasdaemon error database; both exit immediately; need root
smartctl -l error /dev/DEV
ras-mc-ctl --summary
```

**Network**
1. Interface limits and errors with `sar -n DEV,EDEV 1`, then `sar -n TCP,ETCP 1`. ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html))
2. Check DNS in /etc/resolv.conf, which is often to blame. Use `mpstat -P ALL 1` to look for a CPU hot with softirq. ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2719s), 00:45:19)
3. Run tcpconnect and tcpaccept. Check routes, firewall configuration, protocol counters, and retransmits with tcpretrans. ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) On current Linux, `ip route` shows routes, `ss -tin` shows per-socket TCP internals, and `nstat -saz` shows protocol counters. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
4. Do not use ping as a stand-in for TCP latency, since networks may treat ICMP differently. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=999s), 00:16:39)

**CPU**
1. Run uptime, vmstat, mpstat and pidstat, then a CPU flame graph and a subsecond-offset heat map for gaps and perturbations. ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=3051s), 00:50:51)
2. Run `perf stat -a -- sleep 10` for IPC and LLC (PMCs may be unavailable in VMs), `turbostat` for low clock rates, and optionally execsnoop. ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) (Systems Performance 2e, ch. 6 CPUs, 6.5.1)

**Memory**
1. Check `sar -B` scanning, `/proc/pressure/memory`, vmstat si/so, dmesg for OOM, and top for the largest consumers. (Systems Performance 2e, ch. 7 Memory, 7.4.1)

## Containers and cloud
- On container hosts, run the host checklist first. Most container complaints turn out to be ordinary CPU, disk or network problems (see environments/containers-cgroups). ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=748s), 00:12:28) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=1147s), 00:19:07)
- Inside a container, `uptime`, `mpstat`, `free` and `iostat` mostly show the host, while `pidstat` and `top` show only the container's processes. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=2223s), 00:37:03) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=242s), 00:04:02)
- High load with no busy local process, or disk traffic with no local I/O, therefore comes from neighbours. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=2232s), 00:37:12)
- PSI (Linux 4.20) splits load into CPU, memory and I/O. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=967s), 00:16:07)

```sh
# group 1
cat /sys/fs/cgroup/CGROUP/cpu.stat
cat /sys/fs/cgroup/CGROUP/cpu.pressure
cat /sys/fs/cgroup/CGROUP/memory.pressure
cat /sys/fs/cgroup/CGROUP/io.pressure
```

- In cloud guests, check %steal. Provider-imposed limits may be invisible from inside, and a hardware-virtualized guest cannot see the physical devices (see environments/cloud-and-vms). ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=3610s), 01:00:10) (Systems Performance 2e, appendix B sar Summary)

## If the event has already passed
- If the 1-minute load is falling, or nothing is happening now, compare with this host's own recorded history. ([Status Dashboard](https://www.brendangregg.com/blog/2008-11-10/status-dashboard.html))
- Coarse intervals smooth away spikes. One disk read 80% busy at one-minute granularity but showed bursts to 100% with queueing at one-second granularity. (Systems Performance 2e, ch. 1 Introduction, 1.11.1)

```sh
# group 1
sar -q -f /var/log/sa/saDD
sar -u -f /var/log/sa/saDD
sar -d -f /var/log/sa/saDD
sar -n DEV -f /var/log/sysstat/saDD
```

## When the tools are missing
- Preinstall a crisis toolkit in base images. Installing mid-incident fails on broken repos, egress firewalls, read-only roots and overloaded hosts. In Gregg's example almost an hour passed without a diagnosis. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=669s), 00:11:09)
- Do not disable security controls to install tools mid-incident, because the risk can outlast the outage. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))
- The 2024 Ubuntu set: procps, util-linux, sysstat, iproute2, numactl, tcpdump, linux-tools-common plus linux-tools for the running kernel, bpfcc-tools, bpftrace, trace-cmd, nicstat, ethtool, tiptop, cpuid, msr-tools. Add GPU vendor tools as needed. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))
- Include the linux-tools package for the running kernel (`linux-tools-$(uname -r)`). An immutable filesystem can block installs during an incident. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))

```sh
# group 3
# installs packages; do this when building images, not on a sick host.
# Rollback: apt-get remove the same package list (then apt-get autoremove).
apt-get install procps util-linux sysstat iproute2 numactl tcpdump linux-tools-common linux-tools-$(uname -r) bpfcc-tools bpftrace trace-cmd nicstat ethtool tiptop cpuid msr-tools
```

- Without sysstat, read `/proc/diskstats` twice and subtract, using the kernel's iostats documentation. This confirms a disk is busy but not why. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))
- The last-resort tracer is raw ftrace via /sys/kernel/debug/tracing. See techniques/ftrace. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))
- On a sick host, do not try to repair the package manager. Use another host or image, or fall back to /proc, and record the gap for later. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))

```sh
# group 1
cat /proc/diskstats
sleep 1
cat /proc/diskstats
```

## Traps
- Reading the first vmstat or iostat line as current activity. It is a since-boot average. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.3) ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=912s), 00:15:12)
- Treating load average as CPU load, or dwelling on it. Use it for a first impression, then move on to vmstat and mpstat; SP2e allows at most five minutes on it. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) (Systems Performance 2e, ch. 6 CPUs, 6.6.1) ([Solaris Performance: Introduction](https://www.brendangregg.com/Slides/Sun2007_Solaris_Performance_Intro.pdf))
- Trusting averages. The all-CPU average hides hot CPUs, and await hides bimodal latency and outliers. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.4) ([Poor Disk Performance](https://www.brendangregg.com/blog/2021-05-09/poor-disk-performance.html)) ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=1631s), 00:27:11)
- Treating `%util` as remaining capacity on parallel devices. Legacy (older sysstat): trusting `svctm`. (Systems Performance 2e, ch. 9 Disks, 9.3.9) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=879s), 00:14:39)
- Treating `%iowait` as CPU busy or as a disk verdict. It is idle time that moves with CPU load. (Systems Performance 2e, ch. 9 Disks, 9.3.11) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=519s), 00:08:39)
- Calling a disk a bottleneck from its average latency alone. Check its busy percentage too: disks at 0 to 1% busy have shown average service times of roughly 1 to 16 ms. ([Solaris Performance: Introduction](https://www.brendangregg.com/Slides/Sun2007_Solaris_Performance_Intro.pdf))
- Treating low `free` as a problem instead of checking `available`. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.7) (Systems Performance 2e, ch. 7 Memory, 7.5.1)
- Using interactive top as evidence, or trusting snapshot tools that miss short-lived processes. (BPF Performance Tools, ch. 6 CPUs, 6.2.1) (BPF Performance Tools, ch. 3 Performance Analysis, 3.4.1) ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/dtracevstruss.html))
- Running heavy tools during triage. A ptrace tracer cut throughput by about 64% in one test and slowed a target about 200x in a worst case, and unfiltered tcpdump on busy links drops packets. ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/dtracevstruss.html)) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1446s), 00:24:06) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1482s), 00:24:42)
- Skipping errors because they are not in the headline columns. ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=1248s), 00:20:48) ([Solaris Performance: Introduction](https://www.brendangregg.com/Slides/Sun2007_Solaris_Performance_Intro.pdf))
- Applying fixed thresholds or red/green colouring to workload-dependent metrics. Colour only objective states such as errors. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1101s), 00:18:21) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=357s), 00:05:57)
- Expecting monitoring GUIs to show something new. Most read the same counters as vmstat, iostat and sar. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=354s), 00:05:54) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA))
- Digging into areas the triage already cleared. ([Linux Performance Analysis in 60s (video)](https://www.brendangregg.com/blog/2015-12-03/linux-perf-60s-video.html))
- Treating a clean pass as proof of health. ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=2796s), 00:46:36)

## Cases reduced to lessons
- **Container faster than VM**: both hosts were triaged at once. The VM sat at load 85 on 48 CPUs, about 98% busy, against about 22% on the container host. (Systems Performance 2e, ch. 16 Case Study, 16.1.3)
- Disk and network were cleared by iostat and sar, and drill-down later found context-switch, LLC and IPC differences. (Systems Performance 2e, ch. 16 Case Study, 16.1.3)
- **Large-file job slow**: iostat showed about 128 KB reads, a queue of about 25 and 100% util. free showed about 48 GB of cache against a dataset of about 100 GB. ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html))
- cachestat confirmed cache busting, and a smaller-input control run validated it. ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html))
- **"Slow disks" ticket**: one-second iostat showed bursts. Peer comparison of cache hit ratio found a non-production process starving the page cache, so the disks were fine. (Systems Performance 2e, ch. 1 Introduction, 1.11.1)
- **Periodic benchmark perturbation**: top missed it. execsnoop found a failing init script restarting in a loop, so run execsnoop before benchmarking. ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=1443s), 00:24:03) ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=1367s), 00:22:47)
- **Clocksource regression**: top and execsnoop first ruled out other consumers and churn. Only then did side-by-side flame graphs expose the cost of reading the time. ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))

## Conflicts and changes
- **dmesg form**: the BPF book (2019) uses `dmesg | tail`, while SREcon (2016) and SP2e (2020) add `-T`. This file uses `dmesg -T`. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3) ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) (Systems Performance 2e, ch. 1 Introduction, 1.10.1)
- **vmstat units**: the BPF book (2019), the 2019 talk and the 2016 talk's checklist use `vmstat 1`; the 2014 talk and the 2016 talk's vmstat example slide use `vmstat -Sm 1`; SP2e (2020) uses `vmstat -SM 1`. All select current values. This file uses the newest book's `-SM`. Check the man page for the m/M unit difference. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0)) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY)) (Systems Performance 2e, ch. 1 Introduction, 1.10.1)
- **iostat flags**: most sources use `-xz`, SP2e (2020) uses `-sxz`, 2014 uses `-xmdz`, and one 2016 slide printed `-xnz`, which is wrong on Linux. This file uses `-xz` and mentions `-sxz`. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3) (Systems Performance 2e, ch. 1 Introduction, 1.10.1) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY)) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA))
- **Time spent on load average**: 2013 says about 10 s, 2019 about 5 s and the 2017 blog a few seconds, while SP2e (2020) allows up to about five minutes. This file says a few seconds, matching the incident-mode advice. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=539s), 00:08:59) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=987s), 00:16:27) (Systems Performance 2e, ch. 6 CPUs, 6.6.1) ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html))
- **Load average naming**: the 2013 talk calls the values exponentially damped moving averages, the 2017 blog calls them moving sums, and SP2e uses both (average in the text, sum in Table 6.9). This file uses moving sums; the trend reading is the same. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=458s), 00:07:38) ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) (Systems Performance 2e, ch. 6 CPUs, 6.6.1)
- **Load/CPU rule**: Legacy (Solaris): 2007 Solaris material treats load/CPUs above 1.0 as saturation, which does not apply to current Linux. Newer Linux sources (2013 talk, 2017 blog, SP2e 2020) correct this because Linux counts D-state tasks. This file uses the newer view and checks vmstat `r` against the CPU count. ([Solaris Performance: Introduction](https://www.brendangregg.com/Slides/Sun2007_Solaris_Performance_Intro.pdf)) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=522s), 00:08:42) ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) (Systems Performance 2e, appendix A USE Method: Linux)
- **vmstat `r` threshold**: the BPF book (2019) and the USE rosetta page say above the CPU count, and the 2016 talk gives no threshold. This file uses sustained and clearly above. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.3) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html)) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA))
- **BCC follow-up list**: the BPF book (2019) has eleven tools, the 2016/2017 talks add gethostlatency, and the undated BPF talk calls tcplife a favourite but leaves it off its checklist. This file uses the book's eleven. Add gethostlatency when DNS is suspected. (BPF Performance Tools, ch. 3 Performance Analysis, 3.4) ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2040s), 00:34:00) ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=1542s), 00:25:42)
- **nstat usage**: SP2e (2020) warns that plain `nstat` resets history. This file uses `nstat -saz`. (Systems Performance 2e, ch. 10 Network, 10.6.4)
- **Disk thresholds**: SP2e (2020) flags util over 60% and await over about 10 ms, while 2007 material shows about 9 to 16 ms average service times on disks at 0 to 1% busy without judging them, and treats busy as utilisation and wait as saturation. This file keeps the SP2e flags as prompts and requires an IOPS check. (Systems Performance 2e, ch. 9 Disks, 9.5.1) ([Solaris Performance: Introduction](https://www.brendangregg.com/Slides/Sun2007_Solaris_Performance_Intro.pdf))
- **Dashboards**: SREcon (2016) recommends turning this checklist into a dashboard, while SP2e (2020) prefers custom dashboards designed around USE. This file says check dashboards first, ideally USE-based. ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) (Systems Performance 2e, ch. 1 Introduction, 1.10.1)
- **Crisis toolkit**: the 2019 talk lists sysstat, bcc, bpftrace, perf, iproute2 and msr-tools, and the 2024 post gives a fuller list. This file uses the 2024 list. The 2024 post also expects bpfcc-tools to give way to libbpf-tools (check current distros). ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=669s), 00:11:09) ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))
- Legacy (older sysstat and procps): the 2019 iostat slide shows `aqu-sz`, and the talk says `free` recently gained an `available` column. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0)) Also, `avgqu-sz` is now `aqu-sz` on current Linux, `svctm` was removed, and `free` replaced the `-/+ buffers/cache` row with `available`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Legacy (deprecated tools): `netstat` is no longer the tool to use on current Linux; use `nstat` and `ss`. Likewise `dstat` is no longer updated, and `pcp-dstat` replaces it. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1482s), 00:24:42) On the lab system netstat, ifconfig, dstat, pcp-dstat and mcelog are not installed, while ip, ss and nstat are present. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) `ifconfig` also does not apply to current Linux; use `ip`. `mcelog` gave way to rasdaemon. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **pidstat %CPU**: the BPF book (2019) notes that one sysstat release capped it at 100%. Verify your version. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.5)
- **Kernel changes**: PSI arrived in 4.20, after the 2016 lists, and appears in the 2019 talk. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=967s), 00:16:07) (Systems Performance 2e, ch. 6 CPUs, 6.6.1) Delay accounting has been off by default since 5.14, which affects iotop. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **BPF availability**: the 2016-2017 talks required kernels 4.4 to 4.9 for BCC follow-ups. ([Linux 4.x Tracing Tools: Using BPF Superpowers (youtube talk)](https://www.youtube.com/watch?v=UmOU3I36T2U&t=2469s), 00:41:09) On 6.8 with BTF most BCC tools run, but some break (tcpretrans, biolatency -F). CO-RE applies to libbpf-tools, not the BCC Python tools. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Evolution of the list**: Legacy (Solaris): K9Toolkit (2006) printed a per-resource utilization/saturation summary and does not apply to current Linux, where this checklist fills that role. The 2013 talk used a larger ad hoc set including htop, ping, nicstat and dstat (now `pcp-dstat`). ([K9Toolkit](https://www.brendangregg.com/k9toolkit.html)) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM))
- The list of commands for the first 60 seconds was published in 2015. The 2024 post separately recommends preinstalling a crisis toolkit, based on SysPerf 2 Table 4.1. ([Linux Performance Analysis in 60s (video)](https://www.brendangregg.com/blog/2015-12-03/linux-perf-60s-video.html)) ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))
- **Community additions**: `iostat -y`, two-frame batch top, `uname -a`, an RSS-sorted `ps`, the `sy` 20% prompt, Ctrl-S/Ctrl-Q in top, and per-row verdicts come from community skills, not Gregg's sources. They are marked lab check pending. ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill)) ([simple-tec/linux-performance-annlysis-skill](https://github.com/simple-tec/linux-performance-annlysis-skill)) ([SiyuanSun0736/perf_skill](https://github.com/SiyuanSun0736/perf_skill)) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
