# Workload Characterization

## When to load this file
Load this file in any of these situations:
- a resource is busy and nobody has shown who is using it;
- CPU is high but top shows no culprit, or a host that should be idle is not;
- disk or network counters look ordinary yet something seems wrong;
- a benchmark is noisy;
- request rate and latency rose together;
- you are about to tune something;
- you need to write down a workload for a benchmark, a capacity plan or a report.

(BPF Performance Tools, ch. 1 Introduction, 1.4) (Systems Performance 2e, ch. 2 Methodologies, 2.5.10) (Systems Performance 2e, ch. 2 Methodologies, 2.5.11)

## The method in brief

- Workload characterization (WC) looks only at the load applied to a target. It does not cover the performance that results, so latency and errors belong to other methods. (Systems Performance 2e, ch. 2 Methodologies, 2.5.11) (BPF Performance Tools, ch. 3 Performance Analysis, 3.2.1) ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=213s), 00:03:33)
- The largest wins usually come from work that should not happen at all. Typical examples are stray benchmarks, forgotten cron backups, crash loops, polling agents and DoS traffic. Removing work pays off in multiples, while tuning pays off in percentages. (Systems Performance 2e, ch. 2 Methodologies, 2.5.11) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1762s), 00:29:22) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1376s), 00:22:56) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=3362s), 00:56:02)
- Answer every question, even the ones you think you already know. Clients assumed to be web servers have turned out to be a DoS attack. Database load that seemed obvious has turned out to be a cron backup. (Systems Performance 2e, ch. 2 Methodologies, 2.5.11) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=2243s), 00:37:23) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=314s), 00:05:14)
- When a direct counter contradicts your theory about where the load comes from, believe the counter. ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=466s), 00:07:46)
- Expect three costs. The method only finds load-type problems, it takes time, and most attributes you examine will turn out normal. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=3391s), 00:56:31) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw))

| Question | What to collect | Main tools |
|---|---|---|
| Who | PID, comm, UID, remote IP, container or cgroup. For services, also client, customer and region | pidstat, execsnoop, biotop, tcplife, tcptop (Systems Performance 2e, ch. 2 Methodologies, 2.5.11) (BPF Performance Tools, ch. 3 Performance Analysis, 3.2.1) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) |
| Why | User and kernel stacks behind the event, as counts or as a flame graph | stackcount, bpftrace ustack/kstack keys, perf record -g (Systems Performance 2e, ch. 2 Methodologies, 2.5.11) (BPF Performance Tools, ch. 3 Performance Analysis, 3.2.1) |
| What | Rates, bytes, size distribution, operation mix, sync or async, random or sequential, request type or URL | iostat, bitesize, rwbs counts, read size histograms (Systems Performance 2e, ch. 2 Methodologies, 2.5.11) (BPF Performance Tools, ch. 3 Performance Analysis, 3.2.1) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) |
| What (CPU) | Instructions, cycles, IPC and stall types, read from PMCs | perf stat ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1748s), 00:29:08) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=978s), 00:16:18) |
| How over time | Per-second series, daily and weekly cycles, comparison with history | Interval output, sar archives, FlameScope (Systems Performance 2e, ch. 2 Methodologies, 2.9) (BPF Performance Tools, ch. 3 Performance Analysis, 3.2.1) |

- Typical monitoring covers "who" and "how over time" only. You usually have to supply "why" from profiling and the CPU "what" from PMCs yourself. ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=1024s), 00:17:04) ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo))
- Consider interrupts and devices as answers to "who", not just processes. Gregg's look back at the Apollo 11 1202 alarm makes the point. A list of CPU consumers would have exposed the rendezvous radar spending roughly 13 to 15% of cycles on useless work. ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=697s), 00:11:37) (Systems Performance 2e, ch. 6 CPUs, 6.5.3)

## Where it fits in an investigation

1. State the problem (see methods/problem-statement).
2. Decide whether you face a load problem or an implementation problem. Chart request rate and latency next to each other. If latency rises with demand, the cause is load. If latency rises while demand stays flat, the cause is the implementation. Also look for outside events such as a release or press coverage. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1008s), 00:16:48) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=531s), 00:08:51) (Systems Performance 2e, ch. 2 Methodologies, 2.5.10)
3. Run the 60-second triage and a USE pass to locate the busy resource (see methods/60s-triage and methods/use). ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=2178s), 00:36:18) ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=1192s), 00:19:52)
4. Characterize the load on that resource with this file. Without any other lead, begin here, since growing load accounts for many incidents. ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2033s), 00:33:53) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
5. When the load is known and legitimate, move on to methods/drill-down, methods/latency or methods/off-cpu. (Systems Performance 2e, ch. 8 File Systems, 8.5.3) (Systems Performance 2e, ch. 9 Disks, 9.5.4)

- Write the questions down before choosing instrumentation. Starting from whatever metrics are on hand produces numbers that answer nothing. ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=2667s), 00:44:27) ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=484s), 00:08:04)
- Draw a functional diagram covering syscalls, VFS, file system, block, TCP/IP and the scheduler. Then describe the load arriving at each block. This exposes caches that see no traffic and balancers that route everything to one backend. ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=1280s), 00:21:20) ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=1873s), 00:31:13)
- WC is the top-down view: it begins at requests and keeps their application context. Bottom-up resource analysis can raise false alarms, such as a busy disk the application never waits for. Difficult problems need both directions. (Systems Performance 2e, ch. 2 Methodologies, 2.4) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=2221s), 00:37:01) (Systems Performance 2e, ch. 1 Introduction, 1.4)
- A profile tells you where CPU time goes. To explain why that work increased, you need request and application context. (Systems Performance 2e, ch. 1 Introduction, 1.4) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=2221s), 00:37:01)

## Step 1: Read the free counters first

The kernel updates these counters regardless of whether anyone reads them, so reading them has no measurable cost. (BPF Performance Tools, ch. 9 Disk I/O, 9.2.1) ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf))

```sh
# group 1
uptime
vmstat 1 5
mpstat -P ALL 1 5
pidstat 1 5
pidstat -t 1 5
pidstat -d 1 5
pidstat -w 1 5
iostat -dxz 1 5
sar -n DEV,EDEV 1 5
sar -n TCP,ETCP 1 5
sar -n SOCK 1 5
sar -w 1 5
sar -B 1 5
nstat -s
ss -tiepm
free -mw
grep processes /proc/stat
cat /proc/PID/io
sar -d -f /var/log/sa/saDD -s 03:00:00 -e 04:00:00
```

| Counter | What it says about the load |
|---|---|
| First vmstat and iostat line | An average since boot. Ignore it, or use it as the baseline for the per-second lines after it (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.3) (BPF Performance Tools, ch. 9 Disk I/O, 9.2.1) |
| iostat r/s, w/s, rkB/s, wkB/s, rqm/s, rareq-sz, wareq-sz | These columns describe the workload. await, aqu-sz and %util describe the resulting performance, so read the left-hand side here ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1170s), 00:19:30) ([Performance Analysis for BSD](https://www.youtube.com/watch?v=uvKMptfXtdo&t=482s), 00:08:02) |
| rkB/s divided by r/s, or areq-sz | Mean I/O size. At or below 8 KB, suspect random I/O that could not be merged. A nonzero rqm/s shows sequential I/O being merged (BPF Performance Tools, ch. 9 Disk I/O, 9.2.1) (Systems Performance 2e, ch. 9 Disks, 9.6.1) |
| sar -n TCP active/s, passive/s | active/s is outbound connects and passive/s is inbound accepts. Their sum gives the connection rate. retrans/s over oseg/s gives the retransmit ratio (BPF Performance Tools, ch. 10 Networking, 10.2.5) (Systems Performance 2e, ch. 10 Network, 10.6.6) |
| sar -n DEV rxkB/s, txkB/s, rxpck/s, txpck/s | Per-interface throughput and packet rate. Packet counts by themselves cannot give throughput (Systems Performance 2e, ch. 10 Network, 10.5.3) (Systems Performance 2e, ch. 10 Network, 10.3.10) |
| NIC bytes divided by packets | Mean packet size, as nicstat reports in rAvs and wAvs ([K9Toolkit](https://www.brendangregg.com/k9toolkit.html)) ([CEC2006 DTrace TCP Provider Demo](https://www.brendangregg.com/DTrace/CEC2006_demo.html)) |
| sar -n SOCK, `ss -s` | Socket counts. Watch for listening and established counts that keep rising over time (lab check pending) ([simple-tec/linux-performance-annlysis-skill](https://github.com/simple-tec/linux-performance-annlysis-skill)) (Systems Performance 2e, ch. 10 Network, 10.6.6) |
| sar -w proc/s, or two reads of the /proc/stat processes line | Rate of process creation. Judge cswch/s against this host's own baseline (Systems Performance 2e, appendix B sar Summary) ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/lostcpu.html)) |
| pidstat -d | Read and write rates per process, plus iodelay. Buffered writers show zero iodelay because the flushing kworkers take it (Systems Performance 2e, ch. 9 Disks, 9.6.4) |
| /proc/PID/io | Per-process counters that separate character (syscall) I/O from block I/O (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| User/system split | CPU-bound work sits near 99/1 and a network web server near 70/30. I/O-bound work shows more system time and more voluntary switches (Systems Performance 2e, ch. 6 CPUs, 6.3.9) |
| mpstat %irq, %soft | CPU spent in interrupts and softirqs. Count it when asking who generates CPU work (Systems Performance 2e, ch. 6 CPUs, 6.5.3) |
| sar -B fault/s | A large value is not a problem on its own, and builds can exceed 1M/s. Sustained high faults in a single long-lived process indicate growth or churn (BPF Performance Tools, ch. 7 Memory, 7.2.2) |

- `nstat -s` shows the counters and leaves the history file alone. Plain `nstat` resets that file, which spoils the deltas other users depend on. (BPF Performance Tools, ch. 10 Networking, 10.2.3) (Systems Performance 2e, ch. 10 Network, 10.6.4)
- Because `pidstat 1` scrolls, it leaves a record of intermittent load. `top` repaints the screen, and brief states vanish with each refresh. ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=504s), 00:08:24)
- Counters cannot be split by process, file or stack. Tracing supplies those keys, so move on to Step 2 once the counters identify a resource. (BPF Performance Tools, ch. 5 bpftrace, 5.7.12) (Systems Performance 2e, ch. 15 BPF, 15.2.4)

## Step 2: Who is causing the load

Notes for every group 2 block below:
- On Ubuntu the BCC tools can be installed as the `bpfcc-tools` package (formerly `bcc-tools`). ([Linux eBPF Tracing Tools](https://www.brendangregg.com/ebpf.html)) Distribution packages on Debian and Ubuntu add a `-bpfcc` suffix, for example `execsnoop-bpfcc`, and install to `/usr/sbin/<tool>-bpfcc`, not `/usr/share/bcc/tools`, which is the Fedora and RHEL location. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Install the tools ahead of time, since installing them mid-incident may not be possible. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=858s), 00:14:18)
- Runs end via timeout or a set duration.
- The bpftrace programs use `args.field`, which bpftrace v0.20.2 runs. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Older releases require `args->field`. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

### Processes, including short-lived ones
`top`, `ps` and interval monitoring cannot see processes that start and finish between samples. Many such processes last under 10 ms. (BPF Performance Tools, ch. 3 Performance Analysis, 3.4.1) ([Colony Graphs: Process Execution](https://www.brendangregg.com/ColonyGraphs/execution.html)) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=1799s), 00:29:59)

1. Confirm the load with `vmstat 1`, and note how CPU splits between user and system. ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/lostcpu.html))
2. Run `pidstat 1`. Suspect churn when the leading process differs in every sample and its PIDs no longer exist. ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/lostcpu.html))
3. Read the fork rate from the proc/s column of `sar -w 1`. ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/lostcpu.html)) (Systems Performance 2e, appendix B sar Summary)
4. Trace exec and exit events. (BPF Performance Tools, ch. 6 CPUs, 6.3.1) ([execsnoop For Linux: See Short-Lived Processes](https://www.brendangregg.com/blog/2014-07-28/execsnoop-for-linux.html))
5. Walk the PPID chain upward to the long-lived parent that keeps spawning. Fix that parent rather than any single child. ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/lostcpu.html)) ([Colony Graphs: Process Execution](https://www.brendangregg.com/ColonyGraphs/execution.html))

Overhead: exec rates are normally below 1,000/s, so tracing them is nearly free, and execsnoop can stay running. (BPF Performance Tools, ch. 6 CPUs, 6.3.1) ([Colony Graphs: Process Execution](https://www.brendangregg.com/ColonyGraphs/execution.html)) ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html))

```sh
# group 2
perf stat -e sched:sched_process_exec -I 1000 -a -- sleep 10
timeout -s INT 10 execsnoop -t
timeout -s INT 10 execsnoop -x
timeout -s INT 10 exitsnoop
bpftrace -e 'tracepoint:sched:sched_process_exec { @[comm] = count(); } interval:s:10 { exit(); }'
```

- Identical commands returning at a fixed period suggest cron, a monitoring script or a service stuck in a crash loop. A nonzero RET marks an exec that failed. (BPF Performance Tools, ch. 1 Introduction, 1.4) ([execsnoop For Linux: See Short-Lived Processes](https://www.brendangregg.com/blog/2014-07-28/execsnoop-for-linux.html))
- A burst of RET -2 (ENOENT) for one command across several directories is a shell walking PATH. Fix the PATH variable on the instances. ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=1322s), 00:22:02)
- The same binary starting every few minutes with a fresh PID is a restart loop that has gone unnoticed. ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html))
- Before benchmarking a host that is meant to be idle, leave execsnoop running for as long as an hour to catch periodic jobs. (BPF Performance Tools, ch. 1 Introduction, 1.4)
- Worker pools that only fork or clone will never show up in execsnoop. Lifetime from birth to exit is not CPU time, since a pipe reader waits for its writer. (BPF Performance Tools, ch. 6 CPUs, 6.3.1) ([Linux perf Examples](https://www.brendangregg.com/perf.html)) ([Colony Graphs: Process Execution](https://www.brendangregg.com/ColonyGraphs/execution.html))
- If the dynamic linker config and libc are opened again and again, process startup itself is a large share of the CPU cost. ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/lostcpu.html))

### Syscalls
Count syscalls first by process and then by type. Whichever calls dominate choose the next thing to trace. (BPF Performance Tools, ch. 6 CPUs, 6.3.10) ([ktap Examples](https://www.brendangregg.com/ktap.html)) ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html))

Overhead scales with the syscall rate. In a stress test at 3.2M syscalls/s/CPU, syscount cost 30%, which extrapolates to about 0.06% at 6k/s/CPU. Measure the rate before tracing. (BPF Performance Tools, ch. 6 CPUs, 6.3.10) (Systems Performance 2e, ch. 13 perf, 13.8)

```sh
# group 2
perf stat -e raw_syscalls:sys_enter -I 1000 -a -- sleep 10
timeout -s INT 10 syscount -P
timeout -s INT 10 syscount -p PID -L
timeout -s INT 10 syscount -x
timeout -s INT 10 perf trace -s -p PID
bpftrace -e 'tracepoint:raw_syscalls:sys_enter { @[pid, comm] = count(); } interval:s:10 { exit(); }'
bpftrace -e 'tracepoint:raw_syscalls:sys_exit /args.ret < 0/ { @[comm, args.id, -args.ret] = count(); } interval:s:5 { exit(); }'
```

- Use the one `raw_syscalls:sys_enter` probe rather than the `syscalls:sys_enter_*` wildcard. The wildcard attaches hundreds of tracepoints (316 on the book's kernel), so it starts slowly. (BPF Performance Tools, ch. 6 CPUs, 6.3.10) (Systems Performance 2e, appendix C bpftrace One-Liners)
- Most failures are harmless, such as EAGAIN, or ENOENT while libraries and NSS search paths. Repeated failures on a single application path indicate misconfiguration. ([Top 10 DTrace scripts for Mac OS X](https://www.brendangregg.com/blog/2011-10-10/top-10-dtrace-scripts-for-mac-os-x.html)) ([opensnoop For Linux](https://www.brendangregg.com/blog/2014-07-25/opensnoop-for-linux.html))

### Files and file systems
Go from the top down. Start with vfsstat operation rates, then drill down to separate file system I/O from networking such as sockets, and then ask which files are accessed. (BPF Performance Tools, ch. 8 File Systems, 8.3.8) (BPF Performance Tools, ch. 8 File Systems, 8.1.2)

At over 1M events/s, VFS tools cost roughly 1 to 3%, so run them ad hoc. opensnoop is almost free because opens are rare. (BPF Performance Tools, ch. 8 File Systems, 8.3.8) (BPF Performance Tools, ch. 4 BCC, 4.9.1)

```sh
# group 2
vfsstat 1 10
timeout -s INT 10 opensnoop -Tx
timeout -s INT 10 opensnoop -Tp PID
filetop -C 5 2
funccount -d 10 't:syscalls:sys_enter_*open*'
bpftrace -e 'tracepoint:syscalls:sys_enter_openat { @[comm, str(args.filename)] = count(); } interval:s:10 { exit(); }'
```

- Set the logical rate from vfsstat against the physical rate from iostat r/s and w/s. When they differ by orders of magnitude, the cache is absorbing reads. When they are close, look at the hit ratio, direct I/O and sync flags. (BPF Performance Tools, ch. 8 File Systems, 8.1.3) ([File System Latency: part 2](https://www.brendangregg.com/blog/2011-05-13/file-system-latency-part-2.html))
- VFS counts also cover sockets, pipes, /proc, /dev and ttys. Split them out with fsrwstat, filetype or vfssize before blaming storage. (BPF Performance Tools, ch. 8 File Systems, 8.3.8) ([How to Build Better Applications With Oracle Solaris DTrace](https://www.brendangregg.com/Slides/OOW2010_DTrace.pdf))
- Probe openat rather than open. Reads can also come through pread, readv and mmap, so when output seems too thin, count by probe across a wildcard. (BPF Performance Tools, ch. 1 Introduction, 1.8) ([opensnoop For Linux](https://www.brendangregg.com/blog/2014-07-25/opensnoop-for-linux.html)) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4))
- The `-T` timestamps reveal periodic behavior. In one case a supervisor opened a status file twice per second. (BPF Performance Tools, ch. 4 BCC, 4.9.2) (BPF Performance Tools, ch. 8 File Systems, 8.3.1)
- A per-operation frequency count for one process, such as lookups, getattrs, reads, writes and locks, shows its file system operation mix. ([Cloud Performance 8.6.4 File Systems & DTrace](https://www.youtube.com/watch?v=OxziB0s0-PY&t=18s), 00:00:18)

### Disk
Disk I/O rates are usually low, around 100 IOPS, which makes block tracing cheap. Per-event biosnoop output still becomes costly at thousands of IOPS. ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1346s), 00:22:26) ([iosnoop For Linux](https://www.brendangregg.com/blog/2014-07-16/iosnoop-for-linux.html))

```sh
# group 2
biotop -C 5 2
timeout -s INT 10 biosnoop
timeout -s INT 10 bitesize
bpftrace -e 'tracepoint:block:block_rq_insert /args.bytes/ { @[comm, args.rwbs] = hist(args.bytes); } interval:s:10 { exit(); }'
bpftrace -e 'tracepoint:block:block_rq_issue { @n[args.rwbs] = count(); @b[args.rwbs] = sum(args.bytes); } interval:s:10 { exit(); }'
```

- The rwbs letters are R read, W write, S sync, M metadata, A read-ahead, F flush/FUA, D discard, E erase and N none. RM means a metadata read. Many WS events point to journal or fsync-driven writes. (BPF Performance Tools, ch. 9 Disk I/O, 9.1.1) ([Sudden Disk Utilization](https://www.brendangregg.com/blog/2016-09-03/sudden-disk-busy.html))
- Low %util does not clear a disk. In the Netflix Cassandra case iostat looked calm, yet biosnoop showed Perl issuing 4 KB reads, and `ps -ef` then turned up a pile of log-rotation jobs. ([Performance Wins with BPF: Getting Started](https://www.facebook.com/atscaleevents/videos/536868690830345), 00:06:19) ([Performance Wins with BPF: Getting Started](https://www.facebook.com/atscaleevents/videos/536868690830345), 00:07:35)
- Rank processes by I/O time, not bytes, because a random byte is more expensive than a sequential one. ([Psio](https://www.brendangregg.com/psio.html)) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1623s), 00:27:03)

### Network
Trace connections and sessions, not individual packets. tcplife hooks only state changes, so its cost tracks the connection rate, and sessions occur about 100x less often than packets. (BPF Performance Tools, ch. 10 Networking, 10.1.2) ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf)) ([Linux bcc/BPF tcplife: TCP Lifespans](https://www.brendangregg.com/blog/2016-11-30/linux-bcc-tcplife.html))

```sh
# group 2
timeout -s INT 10 tcplife -t
timeout -s INT 10 tcpconnect -t
timeout -s INT 10 tcpaccept -t
tcptop -C 5 2
bpftrace -e 'tracepoint:syscalls:sys_enter_connect { @[comm, ustack] = count(); } interval:s:10 { exit(); }'
```

- Learn who talks to whom and how often, how long sessions last and how many bytes they carry. Then identify the PID and endpoint behind the throughput. (BPF Performance Tools, ch. 10 Networking, 10.1.3) ([tcpconnect and tcpaccept for Linux (bcc)](https://www.brendangregg.com/blog/2015-10-31/tcpconnect-tcpaccept-bcc.html))
- Lots of short sessions to one service hint at missing connection pooling, caching or keep-alive. (BPF Performance Tools, ch. 10 Networking, 10.1.3) ([BPF Performance Tools (Book)](https://www.brendangregg.com/bpf-performance-tools-book.html))
- Surprise outbound connections suggest a misconfigured dependency or a new client. Surprise inbound connections suggest the workload changed. ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2808s), 00:46:48)
- Sessions that start and end between two `ss` polls are never seen, and scanning more than 15k sockets can use over 100 ms of CPU. ([Linux bcc tcptop](https://www.brendangregg.com/blog/2016-10-15/linux-bcc-tcptop.html))
- Avoid full packet capture for learning who is talking. It costs a lot, lacks process context and is blind to drops inside the kernel. ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=315s), 00:05:15) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=560s), 00:09:20)

### Containers and tenants
- Within a container, uptime, mpstat, vmstat, free and iostat report the entire host. Describe each tenant using cgroup counters, `systemd-cgtop`, `docker stats` or `crictl stats`. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.1) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1802s), 00:30:02)
- To link a hot host PID to its container, read `/proc/PID/cgroup`, which holds a single `0::` line on cgroup v2. The NSpid line shows the PID as seen inside the container. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- With CPU shares, a container that slows down without any code change may have lost its burst headroom to busier neighbors. ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=679s), 00:11:19)
- For the cgroup files themselves, see environments/containers-cgroups.

```sh
# group 1
ps -eo cgroup:64,ppid,pid,rss,pcpu,comm
cat /proc/PID/cgroup
grep NSpid /proc/PID/status
cat /sys/fs/cgroup/CGROUP/cpu.stat
```

Overhead: sampling at 99 Hz carries a small, fixed cost. ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo)) The bpftrace `cgroup` builtin requires kernel 4.18 or later. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

```sh
# group 2
timeout -s INT 10 systemd-cgtop
bpftrace -e 'profile:hz:99 { @[cgroup, comm] = count(); } interval:s:10 { exit(); }'
```

## Step 3: Why the load is issued

- At the hot event, count stacks as aggregation keys instead of printing every stack. Loops produce the same stacks repeatedly, so the counts converge fast. ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=1623s), 00:27:03) ([How to Build Better Applications with DTrace, part 1](https://www.youtube.com/watch?v=rqmGVNNd0oM&t=941s), 00:15:41)
- When a function fires more than you expect, run funccount first and stackcount second, adding `-P` for a per-PID split. (BPF Performance Tools, ch. 4 BCC, 4.6) ([Linux eBPF Tracing Tools](https://www.brendangregg.com/ebpf.html))
- For CPU load, a 99 Hz profile across the system rendered as a flame graph answers "why". A frame's width is the upper bound on what removing it can save (see techniques/flame-graphs). ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo)) ([Flame Graph Search](https://www.brendangregg.com/blog/2015-08-11/flame-graph-search.html))
- Stacks through ext4_rename and filemap_flush show an application-issued rename causing disk I/O, and a sync stack reaching ext4_sync_fs shows sync driving it. Stacks that start in stat() path lookups show an application driving metadata reads. ([Linux eBPF Stack Trace Hack](https://www.brendangregg.com/blog/2016-01-18/ebpf-stack-trace-hack.html)) ([Sudden Disk Utilization](https://www.brendangregg.com/blog/2016-09-03/sudden-disk-busy.html))
- Stacks can reach submit_bio via jbd2_journal_commit_transaction and kjournald2. ([Linux eBPF Stack Trace Hack](https://www.brendangregg.com/blog/2016-01-18/ebpf-stack-trace-hack.html)) ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html))
- `block:block_rq_issue` may fire in a dispatch context. (not from Gregg's material: a note on later Linux changes, still to be confirmed) (Systems Performance 2e, ch. 9 Disks, 9.6.5) To see who submitted the I/O, use the insert tracepoint, `submit_bio`, or `block:block_io_start`, which exists on kernel 6.8. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- For heap or RSS growth, page-fault stacks reveal the code that first touches new memory. Prefer them to malloc uprobes, which can make the target 2x or more slower. (Systems Performance 2e, ch. 7 Memory, 7.5.10) (Systems Performance 2e, ch. 7 Memory, 7.5.13) (BPF Performance Tools, ch. 7 Memory, 7.3.6)

Overhead: stack counts at block or connect rates are cheap. Build hosts can exceed 1M page faults/s, so count faults with perf stat before recording them. Use `-o` to put perf.data on a different file system, or perf ends up tracing its own writes. ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=1158s), 00:19:18) (BPF Performance Tools, ch. 7 Memory, 7.2.2) ([Linux perf Examples](https://www.brendangregg.com/perf.html))

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
timeout -s INT 10 stackcount -P t:block:block_rq_insert
timeout -s INT 10 stackcount submit_bio
perf record -e block:block_rq_issue --filter 'rwbs ~ "*M*"' -g -a -o $D/perf.data -- sleep 10
perf record -e syscalls:sys_enter_connect -a -g -o $D/perf.data -- sleep 10
perf stat -e page-faults -a -- sleep 5
perf record -e page-faults -a -g -o $D/perf.data -- sleep 10
perf record -F 99 -a -g -o $D/perf.data -- sleep 10
perf report -n --stdio -i $D/perf.data
perf stat -e cycles,instructions -a -- sleep 10
rm -r "$D"
```

## Step 4: What the load consists of

Read histograms rather than averages. Power-of-two buckets expose mixed workloads, and the `(..., 0)` bucket collects negative returns, meaning errors. (BPF Performance Tools, ch. 5 bpftrace, 5.14.3) (Systems Performance 2e, appendix C bpftrace One-Liners) (Systems Performance 2e, ch. 2 Methodologies, 2.8)

Overhead: read tracepoints may fire hundreds of thousands of times per second. Check the rate with `perf stat` first, and limit runs to a few seconds. (Systems Performance 2e, ch. 13 perf, 13.8) ([perf Hacktogram](https://www.brendangregg.com/blog/2014-07-10/perf-hacktogram.html))

```sh
# group 2
perf stat -e syscalls:sys_enter_read -I 1000 -a -- sleep 5
bpftrace -e 'tracepoint:syscalls:sys_enter_read { @req = hist(args.count); } tracepoint:syscalls:sys_exit_read { @ret = hist(args.ret); } interval:s:5 { exit(); }'
bpftrace -e 'tracepoint:syscalls:sys_exit_read /args.ret > 0/ { @[comm] = hist(args.ret); } interval:s:5 { exit(); }'
bpftrace -e 'tracepoint:syscalls:sys_exit_read /args.ret == 1/ { @[comm, ustack] = count(); } interval:s:5 { exit(); }'
timeout -s INT 10 argdist -C 't:raw_syscalls:sys_enter():int:args->id'
```

Note that argdist keeps the older `args->` form.

| Attribute | How to read it |
|---|---|
| Requested vs returned size | A gap means buffers much larger than what reads actually return. A tall 1-byte bucket means unbuffered I/O, which the application must fix, not the disk (Systems Performance 2e, ch. 5 Applications, 5.5.7) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=257s), 00:04:17) |
| Two modes in a size histogram | Two workloads are blended. Key by comm or by stack to see who owns each mode ([eBPF: One Small Step](https://www.brendangregg.com/blog/2015-05-15/ebpf-one-small-step.html)) |
| Disk I/O size | Sequential work gains from the largest workable size, possibly up to about 128 KB. Random work should match the application's record size. At the syscall level, applications issuing tiny read() calls also gain from raising their read size (BPF Performance Tools, ch. 9 Disk I/O, 9.3.4) ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY&t=3227s), 00:53:47) |
| Random vs sequential | Small I/O with long service times suggests random access. Confirm with biopattern, seeksize, or contiguous sectors in biosnoop (BPF Performance Tools, ch. 9 Disk I/O, 9.3.6) ([perf Static Tracepoints](https://www.brendangregg.com/blog/2014-06-29/perf-static-tracepoints.html)) |
| IOPS | Says nothing without size, pattern, direction and concurrency. A single disk at 99% busy managed 86 IOPS in one test and 21,000 in another (Systems Performance 2e, ch. 9 Disks, 9.3.7) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=1300s), 00:21:40) |
| Sync vs async writes | Look for O_SYNC/O_DSYNC, fsync calls and WS in rwbs. Only synchronous loads benefit from log devices ([SLOG Screenshots](https://www.brendangregg.com/blog/2009-06-26/slog-screenshots.html)) (Systems Performance 2e, ch. 8 File Systems, 8.5.3) |
| Logical vs physical I/O | Metadata, read-modify-write and RAID can inflate disk I/O, while caching and merging can deflate it. Characterize at the layer the application waits on (Systems Performance 2e, ch. 8 File Systems, 8.3.12) ([DTracing the Cloud (part 2)](https://www.youtube.com/watch?v=xkDqe6rIMa0&t=546s), 00:09:06) |
| Working set vs page cache | Read throughput above baseline with steady per-I/O latency can mean the files no longer fit in page cache while the disk is fine (BPF Performance Tools, ch. 9 Disk I/O, 9.2.1) ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html)) |
| Network message sizes | Small sends and receives mean a chatty, syscall-heavy protocol. Because of TSO/GSO, tcp_sendmsg sizes differ from wire sizes (Systems Performance 2e, appendix C bpftrace One-Liners) ([CEC2006 DTrace TCP Provider Demo](https://www.brendangregg.com/DTrace/CEC2006_demo.html)) |
| Cache effect | Track misses per second alongside the hit ratio. A 99.9% ratio can mask a large and growing miss rate ([Activity of the ZFS ARC](https://www.brendangregg.com/blog/2012-01-09/activity-of-the-zfs-arc.html)) ([CacheKit](https://www.brendangregg.com/cachekit.html)) |

## Step 5: How the load changes over time

- Use 1 s intervals, sometimes 100 ms. A 60% average over 5 minutes can conceal 3 minutes at 100%. ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1639s), 00:27:19) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=1239s), 00:20:39)
- Compare against this host's own last 60 minutes, 24 hours and 7 days. Without history, compare against peers. In the SP2e case, a 91% cache hit ratio versus above 98% on peers revealed the cause. ([Status Dashboard](https://www.brendangregg.com/blog/2008-11-10/status-dashboard.html)) (Systems Performance 2e, ch. 1 Introduction, 1.11.1)
- Align the time the workload changed with the time the regression started. Plot several metrics on a shared 1 s timeline to see which ones move together. ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf)) (Systems Performance 2e, ch. 2 Methodologies, 2.9)
- Watch for hourly and 5- or 10-minute jobs, nightly backups, log rotation, releases and sales. Unexpected dips can come from outages or large sporting events. (Systems Performance 2e, ch. 2 Methodologies, 2.9)
- When CPU climbs while completed requests stay flat, the extra work is internal, for example cache refreshes, metrics libraries or GC. ([FlameScope Origin](https://www.brendangregg.com/blog/2018-12-15/flamescope-origin.html))
- During warmup, split profiles by time. One Java service spent about 55% of CPU in the C2 compiler in its 30-60 s profile, and the compiler share then shrank until the production workload settled around the 10-minute mark. ([Java Warmup](https://www.brendangregg.com/blog/2016-09-28/java-warmup.html))

Overhead: interval counts are aggregated in the kernel. ([perf Counting](https://www.brendangregg.com/blog/2014-07-03/perf-counting.html))

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
funccount -i 1 -d 10 't:block:*'
funccount -i 1 -d 10 t:sched:sched_process_fork
bpftrace -e 'tracepoint:raw_syscalls:sys_enter { @[comm] = count(); } interval:s:1 { print(@, 5); clear(@); } interval:s:10 { exit(); }'
perf record -F 49 -a -g -o $D/perf.data -- sleep 10
rm -r "$D"
```

- Load the 120 s recording into FlameScope and select a band to get a flame graph for just that period. A 5 s burst within a 15-minute profile hardly appears in a full flame graph. ([Flame Scope](https://www.brendangregg.com/flamescope.html)) ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=2384s), 00:39:44)

| Subsecond-offset heat map pattern | Meaning |
|---|---|
| Even speckle with medium shading | Requests arriving at random. The density tracks utilization ([FlameScope Pattern Recognition](https://www.brendangregg.com/blog/2018-11-08/flamescope-pattern-recognition.html)) ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2283s), 00:38:03) |
| Darkening over several minutes | Load is increasing, for example a balancer shifting traffic onto a newly started instance ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2368s), 00:39:28) |
| Recurring vertical bands | Periodic jobs or flushes. Match the period against background jobs ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2385s), 00:39:45) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1563s), 00:26:03) |
| Drifting diagonal | A loop that sleeps a whole second after a little work and so drifts later each second ([Subsecond Offset Heat Maps](https://www.brendangregg.com/HeatMaps/subsecondoffset.html)) ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1136s), 00:18:56) |
| White gaps | The target ran nothing, for example because it was blocked ([Subsecond Offset Heat Maps](https://www.brendangregg.com/HeatMaps/subsecondoffset.html)) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=810s), 00:13:30) |

## Step 6: Describe the load, then decide

For each resource, write one line that combines the attributes you measured. (Systems Performance 2e, ch. 9 Disks, 9.5.4) (Systems Performance 2e, ch. 8 File Systems, 8.5.3)

```text
disk:    light random 8 KB reads ~350 IOPS, 96% reads, occasional 2-5 s bursts of 128 KB sequential writes
fs:      random 4 KB reads ~18k/s (peak ~39k/s) plus ~200 sync writes/s
network: TX-heavy, peak 200 MB/s at 210k pkt/s out, 10 MB/s at 70k pkt/s in, 3000 inbound conn/s
```

Then decide whether the load is legitimate. Rule out a forgotten benchmark, a DDoS, an unrealistic test, and an agent gathering data that nobody reads. Fix illegitimate load where it originates rather than tuning the server to absorb it. ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=893s), 00:14:53) ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=2752s), 00:45:52)

Try fixes in this order:
1. Avoid the work entirely.
2. Do it once and cache the result.
3. Do less of it, or do it less often.
4. Defer it.
5. Move it to a time when nobody waits.
6. Run it in parallel.
7. Make each unit cheaper.

([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=2691s), 00:44:51) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70)) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))

- If the work must remain, constrain it with resource controls, for instance by capping a backup job's CPU and network use. (Systems Performance 2e, ch. 2 Methodologies, 2.5.11)
- Measure the waste before acting, since many visible inefficiencies cost under 1%. A process polling 96 file descriptors it had opened by accident used only 0.02% CPU. (BPF Performance Tools, ch. 10 Networking, 10.3.9) ([How to Build Better Applications with DTrace, part 1](https://www.youtube.com/watch?v=rqmGVNNd0oM&t=318s), 00:05:18)
- After the fix, recheck the metric that first raised the alarm and quantify the gain. State it per unit of work, for example req/s per CPU. ([Sudden Disk Utilization](https://www.brendangregg.com/blog/2016-09-03/sudden-disk-busy.html)) ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html)) (Systems Performance 2e, ch. 5 Applications, 5.1.1)
- When the description will drive a benchmark, keep distributions and variance instead of averages so that production bursts reappear (see methods/active-benchmarking). (Systems Performance 2e, ch. 12 Benchmarking, 12.3.5) (Systems Performance 2e, ch. 12 Benchmarking, 12.2.2)

## Overhead: pick the cheapest event that answers the question

Overhead equals event rate times cost per event. Find the rate with counters, `perf stat` or a short funccount before attaching anything heavier. ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1283s), 00:21:23) (BPF Performance Tools, ch. 4 BCC, 4.5) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=1158s), 00:19:18)

| Event rate | Guidance |
|---|---|
| Below ~1,000/s | Negligible. Printing every event is acceptable, as with exec, open and connect ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1346s), 00:22:26) (Systems Performance 2e, ch. 14 Ftrace, 14.4) |
| ~10,000/s | Per-event output gets costly here: copying 10,000 disk I/O records/s to user space and parsing them there is the BPF book's high-overhead example. Aggregate in the kernel instead. The 2017 talk calls under 1,000/s negligible and only 100k/s and above measurable ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2685s), 00:44:45) (BPF Performance Tools, ch. 2 Technology Background, 2.3.1) |
| ~100k to 1M/s | Measurable cost. Use only count, sum and hist, keep runs to seconds, or pick a rarer event ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2685s), 00:44:45) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=2331s), 00:38:51) |
| Above 1M/s | Tracing may hurt. funccount on malloc/free can exceed 30% CPU, and a uprobe costs roughly 50 times a kprobe (BPF Performance Tools, ch. 4 BCC, 4.5) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=656s), 00:10:56) |

- Ordered from most to least frequent: packets, TCP send/receive, syscalls, then connection setup and state changes. Trace exec rather than every syscall. ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1452s), 00:24:12) ([Linux Monitoring at Scale with eBPF](https://www.youtube.com/watch?v=44nV6Mj11uw&t=1163s), 00:19:23)
- Hold always-on observability to 0.1% CPU or lower. Run profile and runqlat only for 10 to 60 s. ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2421s), 00:40:21) (BPF Performance Tools, ch. 8 File Systems, 8.3.8) ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html))
- Keep strace away from production characterization. Gregg measured ptrace stops making dd between 62x and 442x slower. Use syscount or `perf trace -s` instead. (Systems Performance 2e, ch. 5 Applications, 5.5.4) ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html)) ([Linux perf Examples](https://www.brendangregg.com/perf.html))
- Skip fatrace on busy hosts. On one workload it took about 67% CPU, against about 1.1% for opensnoop. (BPF Performance Tools, ch. 8 File Systems, 8.2.5)
- Do not `perf record` hot tracepoints. Five seconds of sys_enter_read yielded 5.8M samples, and `perf script` then grew to 3.3 GB RSS. ([perf Hacktogram](https://www.brendangregg.com/blog/2014-07-10/perf-hacktogram.html))
- If throughput fell while detailed tracing was active, turn tracing off and measure again, since the observer may itself be the load. ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf))

## Interpreting results: symptom -> check -> meaning

| Symptom | Check | Meaning |
|---|---|---|
| CPU busy, nothing in top | execsnoop plus a system-wide profile | Short-lived helpers such as shell loops, cron jobs or retry loops running between samples ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=316s), 00:05:16) ([[SCaLE 13x] Brendan Gregg | Linux Profiling at Netflix](https://www.youtube.com/watch?v=5iQmm8J6sxU&t=1205s), 00:20:05) |
| p99 outliers in a benchmark on an "idle" host | execsnoop -t | Background scripts, for example a startup script retrying an application that is missing. Remove them and rerun ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=1921s), 00:32:01) (BPF Performance Tools, ch. 1 Introduction, 1.4) |
| Disk well over 80% busy with little data I/O | iostat, iosnoop, perf filtered on rwbs for metadata stacks, statsnoop | A monitoring agent calling stat() on files. Agents can generate the very load they report ([Sudden Disk Utilization](https://www.brendangregg.com/blog/2016-09-03/sudden-disk-busy.html)) (BPF Performance Tools, ch. 8 File Systems, 8.3.2) |
| Disk at 100% util, ~124 KB reads, ~33 ms r_await | Compare with what the device can do | The device is healthy and the files outgrew page cache. Characterize before declaring a fault (BPF Performance Tools, ch. 9 Disk I/O, 9.2.1) |
| High open rate | opensnoop, then stackcount on sys_enter_openat | In one case, new balancer code made Java reread /proc/loadavg around 100 times/s (BPF Performance Tools, ch. 8 File Systems, 8.3.1) |
| One syscall dominates or keeps failing | Size histogram and errno counts | Pointless work, such as failing close calls or 1-byte reads ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=226s), 00:03:46) ([Little Shop of Performance Horrors - Trailer](https://www.youtube.com/watch?v=e55rvBsvlyo&t=212s), 00:03:32) |
| futex at the top of the syscall list | funccount on syscalls | futex can simply be the most frequent syscall, as in the book's funccount example (see resources/scheduler-and-locks) (BPF Performance Tools, ch. 4 BCC, 4.5.1) |
| ~300k syscalls/s | CPU mode times | Not necessarily costly: Java at that rate used 1.6% system time on 48 CPUs (BPF Performance Tools, ch. 6 CPUs, 6.3.10) |
| High ktime_get rate on an idle box | stackcount -P | Idle-loop activity in swapper (PID 0), which is harmless (BPF Performance Tools, ch. 4 BCC, 4.6) |
| Retransmits | Group by remote host | Clustered on one host points to a path or peer issue. Spread over all hosts points to a local or network-wide issue (Systems Performance 2e, appendix C bpftrace One-Liners) (BPF Performance Tools, appendix A bpftrace One-Liners) |
| Ops/s jumped | Split by client, then file, then read/write mix | A single dominant client is load to fix at its source, not grounds for buying hardware ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf)) ([Networking Analytics Example](https://www.brendangregg.com/blog/2009-02-23/networking-analytics-example.html)) |
| A client plateaus near 11-12 MB/s | Convert to bits per second | That is a 100 Mbit/s ceiling. In one case a bad cable had forced the link down ([Networking Analytics Example](https://www.brendangregg.com/blog/2009-02-23/networking-analytics-example.html)) |
| Disk I/O that no process explains | Kernel stacks at block insert | Kernel work such as writeback, journaling, scrub, resilver or readahead ([Cloud Performance 8.6.4 File Systems & DTrace](https://www.youtube.com/watch?v=OxziB0s0-PY&t=274s), 00:04:34) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=1760s), 00:29:20) |
| Fleet performance shifts with no deploy | Instance count and scaling events next to RPS | Autoscaling resized the pool ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=2181s), 00:36:21) |

## Traps

- Block and network probes report whichever task happened to be on-CPU. Async writeback shows up as kworker, and softirq packet work lands on an unrelated task. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.3) (BPF Performance Tools, ch. 10 Networking, 10.1.4) ([iosnoop For Linux](https://www.brendangregg.com/blog/2014-07-16/iosnoop-for-linux.html))
- For dependable PID attribution, trace syscalls, connect or block insert. For buffered writes, find the process that dirtied the pages via `/proc/PID/io` write_bytes or file system tools. (Systems Performance 2e, ch. 10 Network, 10.6.12) ([Psio](https://www.brendangregg.com/psio.html)) (Systems Performance 2e, ch. 9 Disks, 9.6.5)
- comm holds a thread name, so filter Java and other runtimes by PID. Count by comm before filtering on an expected name, because that predicate might match nothing. (BPF Performance Tools, ch. 5 bpftrace, 5.15.2) ([part 1 (part 2)](https://www.youtube.com/watch?v=mwL_WXeH2IU&t=642s), 00:10:42)
- Unbounded keys such as return values or raw addresses produce huge maps. Filter with a predicate such as `/retval > 0/` on kretprobes like sock_sendmsg and sock_recvmsg to keep negative returns out of byte sums. (BPF Performance Tools, appendix A bpftrace One-Liners) (BPF Performance Tools, ch. 5 bpftrace, 5.14.2)
- Prefer count() to `@x++`, which is a single global integer that can drop increments under concurrency. (Systems Performance 2e, ch. 15 BPF, 15.2.4)
- Rates partly reflect performance, since a faster system shows higher syscall rates for identical work. Likewise a CPU drop may simply mean less work got done, so normalize by throughput before comparing. (Systems Performance 2e, ch. 6 CPUs, 6.5.3) (Systems Performance 2e, ch. 5 Applications, 5.1.1)
- Test each new tool or probe on a known workload. Trigger an action a prime number of times, such as 17, and check that the count agrees. ([DTrace workshop](https://www.brendangregg.com/Slides/CS2006_dtrace_workshop_slides.pdf)) ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=2085s), 00:34:45)
- Uncalibrated counters mislead. NIC byte counters once showed about half the true bytes, so verify them with a transfer of known size. ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=764s), 00:12:44)
- A tracer writing to an SSH session can end up tracing its own output in a loop, so send output to a file. ([USENIX/LISA 2014 New Tools and Old Secrets (perf-tools)](https://www.brendangregg.com/blog/2015-03-17/usenix-lisa-2014-linux-ftrace-perf-tools.html))
- Legacy (net-tools): `netstat` without `-n` resolves IP addresses to host names. On current Linux use ss and nstat instead. (BPF Performance Tools, ch. 10 Networking, 10.2.4) (Systems Performance 2e, ch. 10 Network, 10.6.5)
- Kprobe-based tools such as cachestat, dcstat and tcptop depend on kernel function names and can miscount after an upgrade. Prefer tracepoint-based tools. ([CacheKit](https://www.brendangregg.com/cachekit.html)) ([Linux eBPF Tracing Tools](https://www.brendangregg.com/ebpf.html)) ([Linux Page Cache Hit Ratio](https://www.brendangregg.com/blog/2014-12-31/linux-page-cache-hit-ratio.html))
- Several people running top on a large host add load themselves: with roughly 3,000 processes, top consumed about 14% CPU. ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/prstatvstop.html))

## Fallback without BPF

For details, see environments/no-bpf-fallback and techniques/ftrace. Ftrace hist triggers require kernel 4.7 or later and `CONFIG_HIST_TRIGGERS`. They count by process or stack in the kernel, at roughly 0.25 us per event as measured in 2016. ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html)) (Systems Performance 2e, ch. 14 Ftrace, 14.10)

These commands alter tracing state. The `!hist` lines undo them, so run those lines even if you stop early. A nonzero `Dropped:` means the 2048-entry table overflowed, so repeat with `:size=4096`. (Systems Performance 2e, ch. 14 Ftrace, 14.10.1-14.10.5) ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html))

```sh
# group 3
cd /sys/kernel/tracing
echo 'hist:keys=common_pid.execname,id.syscall' > events/raw_syscalls/sys_enter/trigger
sleep 10
cat events/raw_syscalls/sys_enter/hist
echo '!hist:keys=common_pid.execname,id.syscall' > events/raw_syscalls/sys_enter/trigger
echo 'hist:key=stacktrace' > events/block/block_rq_insert/trigger
sleep 10
cat events/block/block_rq_insert/hist
echo '!hist:key=stacktrace' > events/block/block_rq_insert/trigger
```

- Since kernel 5.14, the pidstat -d iodelay column stays at zero until delay accounting is enabled. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) The same for the iotop IO% column is untested. (not from Gregg's material: a note on later Linux changes, still to be confirmed) The rollback line is in the block below.

```sh
# group 3
sysctl -w kernel.task_delayacct=1
# rollback: sysctl -w kernel.task_delayacct=0
```

- Without BPF, short-lived processes can still be caught with `perf trace -e 'sched:sched_process_*'`, the perf-tools execsnoop, or process accounting. ([Colony Graphs: Process Execution](https://www.brendangregg.com/ColonyGraphs/execution.html)) ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=1198s), 00:19:58)

## Conflicts and changes

- **Where WC sits relative to USE.** The sources order the methods differently:
  - web-methodology (undated) places WC ahead of USE. ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
  - The 2012 methodology talk goes USE, then a stack profile, then WC. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=4812s), 01:20:12)
  - The undated USE talk puts the problem statement method first, USE second and WC third. ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=2178s), 00:36:18)
  - SP2e (2020) varies the order by resource, with disks going USE, then monitoring, then WC. (Systems Performance 2e, ch. 9 Disks, 9.5)
  - Fast by Friday (2025) adds a check of load against implementation on Monday. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1008s), 00:16:48)
  - This file runs the 2025 load check first, then triage and USE, then WC on the flagged resource. It begins with WC when no lead exists. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1008s), 00:16:48) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2033s), 00:33:53)
- **Meaning of "what".** The 2019 and 2020 books mean IOPS, throughput and type. The 2017 and 2019 talks mean CPU cycles, instructions and stalls from PMCs. This file applies the book meaning generally and the PMC meaning for CPU. (Systems Performance 2e, ch. 2 Methodologies, 2.5.11) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=978s), 00:16:18) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1748s), 00:29:08)
- **Size of wins.** For removing work, the estimates are 2x to 2000x (2013), 2x to 10x (2017) and 2x to 20x (undated). For tuning, they are 2 to 20% (2013), 1 to 30% (2017) and 5 to 10% (undated). This file keeps only the common claim: removal gains multiples, tuning gains percentages. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM)) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1376s), 00:22:56) ([DTrace Intro](https://www.brendangregg.com/Slides/dtrace_topics_intro.pdf))
- **strace cost.** The 2013 talk saw about 200x on dd, the 2014 blog saw 442x with no help from `-e`, and SP2e (2020) saw 73x. From strace 5.3, `--seccomp-bpf -f` stops the target only on filtered syscalls. This file still keeps strace out of production; if unavoidable, keep runs short and use `--seccomp-bpf`. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1446s), 00:24:06) ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html)) (Systems Performance 2e, ch. 5 Applications, 5.5.4) ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY&t=2654s), 00:44:14)
- **Rate thresholds.** SP2e (2020) counts rates under about 100k/s as low frequency for BPF. The 2019 BPF book gives 10,000 trace records/s as an example of costly per-event processing that in-kernel aggregation avoids. The 2017 talk calls under 1,000/s negligible and 100k to 1M/s measurable. This file follows the more cautious BPF book and aggregates from about 10k/s. (Systems Performance 2e, ch. 15 BPF, 15.2.5) (BPF Performance Tools, ch. 2 Technology Background, 2.3.1) ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2685s), 00:44:45)
- **Where tracing starts to hurt.** The 2014 talk says around 1M events/s may be prohibitive. The 2016 talk says only that overhead will probably be measurable above about 1M/s, and the 2017 talk puts the harmful level at 10M/s or more. This file uses the lower 1M/s mark. ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=2331s), 00:38:51) ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2685s), 00:44:45) ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1346s), 00:22:26)
- **Always-on budget.** The 2017 goal was under 1% CPU, while the 2019 Netflix talk and the BPF book set 0.1%. This file uses 0.1%. ([Linux Monitoring at Scale with eBPF](https://www.youtube.com/watch?v=44nV6Mj11uw&t=1390s), 00:23:10) ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2421s), 00:40:21) (BPF Performance Tools, ch. 8 File Systems, 8.3.8)
- **bpftrace syntax.** The 2019-2020 books use `args->field`. (Systems Performance 2e, appendix C bpftrace One-Liners) Current bpftrace favors `args.field`, and this file writes `args.` for bpftrace. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **tcplife probe.** tcplife began with kprobes on tcp_set_state() and uses the `sock:inet_sock_set_state` tracepoint from 4.16. The `tcp:tcp_set_state` tracepoint (4.15) was removed before tcplife used it. This file relies on the 4.16 tracepoint. ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html)) ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf))
- **Syscall probes.** The 2016-2017 talks put kprobes on `sys_read` and `do_sys_open`. ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ)) Kprobes on `sys_<name>` need the `__x64_sys_` prefix, and `do_sys_open` still exists on 6.8 alongside `do_sys_openat2`. This file uses syscall tracepoints and openat. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Block attribution.** The 2019-2020 books trace I/O at block_rq_issue and suggest block_rq_insert only as an alternative when I/O is queued and later issued by a kernel thread, noting that insert misses I/O that never queued. This file uses insert, with the alternatives listed in Step 3. (Systems Performance 2e, ch. 9 Disks, 9.6.5)
- **iostat columns.** Legacy (older sysstat): the avgrq-sz and avgqu-sz columns are areq-sz and aqu-sz on current Linux, and svctm was dropped. Discard stats need 4.19 and flush stats need 5.5. This file uses the new names. (Systems Performance 2e, ch. 9 Disks, 9.6.1) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Delay accounting.** SP2e (2020) relies on pidstat -d iodelay without caveat. (Systems Performance 2e, ch. 9 Disks, 9.6.4) Delay accounting is off by default from kernel 5.14, so this file adds the sysctl with its rollback. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Containers.** The 2017-2020 books and talks assume cgroup v1 and docker stats. cgroup v2 is now the default, and `crictl stats` stands in for docker stats on many Kubernetes nodes. This file uses v2 paths and the cgroup builtin. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac))
- **Kprobe-based cache tools.** cachestat-bpfcc printed all zeros for hits and misses while a 500 MB file was read on kernel 6.8, so cross-check cachestat and dcstat. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) The folio rework as the cause is unverified. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Short-lived processes.** In 2014-2015, atop and process accounting were the way to find them. execsnoop replaced them, and the ftrace perf-tools remain the fallback without BPF. ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY&t=1868s), 00:31:08) ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y))
- **Tool packaging.** The BCC Python tools are moving to libbpf-tools, which use CO-RE and require BTF. ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html)) On glibc 2.39 pthread code lives in libc.so.6 and libpthread.so.0 remains only as a stub. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) MySQL 8.0 dropping its USDT probes is unchecked. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **iotop write accounting.** The 2014 talk used iotop to find backups, but SP2e (2020) found that iotop 0.6 undercounted writes. This file prefers biotop. ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=1219s), 00:20:19) (Systems Performance 2e, ch. 9 Disks, 9.6.8)
- **Cloud PMCs.** In 2015 cloud guests frequently lacked PMCs. ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo)) Many instance types now expose some, so verify with perf stat before depending on them. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
