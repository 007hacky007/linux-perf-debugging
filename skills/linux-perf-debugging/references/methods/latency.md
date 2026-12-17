# Latency Analysis (Time Division)

## When to load this file
Load this file in these situations:
- Requests, queries or I/O are slow, or p99 or tail latency rose.
- Disks, network, DNS or noisy neighbours are blamed without a time measurement.
- Averages look fine while users complain, or stalls are intermittent or periodic.
- A busy resource has to be turned into the request time it costs.

It normally follows the 60-second triage and a USE pass that came back clean or ambiguous. ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))

## Where this method fits

- Gregg's site now calls this the Time Division Method (formerly Latency Analysis). It has four steps: time the operation, split it into synchronous parts, keep splitting until the source is found, then estimate the gain of fixing it. ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
- The default order is problem statement, workload characterization, USE, CPU profile, off-CPU analysis, then time division. Time-box the time-division work to about a week. ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
- Latency methods can find almost any issue, but they need knowledge of software internals. Switch to them when USE is clean, and use them for whole applications, where USE fits poorly. ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=3346s), 00:55:46)
- Do not start deep tracing before basic triage (see methods/60s-triage and methods/use). Trace only with a specific question in mind. ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=1192s), 00:19:52)
- By-layer variant: measure latency at each layer, preferably as histograms: runtime, executable, libraries, syscalls, kernel and drivers. Dig into the lowest layer where the latency first appears. ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
- Method R variant: pick the user actions that matter to the business and break down their response time. Fix only what gives the best net payoff. ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
- In Fast by Friday, latency is Thursday's work. It is done when you know four things: the distribution over time, its outliers, the component it comes from, and that it is not a low-level hardware issue. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1510s), 00:25:10) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1658s), 00:27:38)

## Step 1: Frame the problem as time

1. Name the latency exactly: connect, request, first byte, device I/O or run queue. In networking, "latency" often means connection setup only. (Systems Performance 2e, ch. 1 Introduction, 1.6) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=2988s), 00:49:48)
2. Get it as a number, such as "p99 went from 40 to 400 ms" or "10% slower". Without a number you cannot show an improvement. (Systems Performance 2e, ch. 2 Methodologies, 2.3.1) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
3. Set a measurable goal before analysis, such as a mean of 5 ms, p95 at or below 100 ms, or no request over 1 s. Without a goal the work becomes a fishing trip. (Systems Performance 2e, ch. 5 Applications, 5.1.1) (BPF Performance Tools, ch. 3 Performance Analysis, 3.1.1)
4. Confirm that the application is hurt. Get request latency from application stats or by tracing request entry and return. A busy disk matters only if it shows up in request time. ([MySQL Query Latency with the DTrace pid Provider](https://www.brendangregg.com/blog/2011-03-14/mysql-query-latency-dtrace.html)) ([How to Build Better Applications with DTrace, part 1](https://www.youtube.com/watch?v=rqmGVNNd0oM&t=255s), 00:04:15)
5. Read the latency data the app already exposes before tracing, such as MySQL's performance_schema. It must already be on, since a restart means downtime and may hide the issue for days. ([File System Latency: part 5](https://www.brendangregg.com/blog/2011-06-03/file-system-latency-part-5.html))
6. In fleets, find the outlier instance with per-instance metrics first. Retries, failover and autoscaling make a slow node show up as cost or latency rather than as errors. ([From Clouds to Roots: Performance Analysis at Netflix](https://www.brendangregg.com/blog/2014-09-27/from-clouds-to-roots.html))
7. For services, check RED: rate, errors, and duration as a distribution. Steady rate with growing duration points inside the service; rate and duration rising together point at load. (Systems Performance 2e, ch. 2 Methodologies, 2.5.10)
8. A green dashboard or a passing health check does not show that latency is fine. Measure the latency the application actually experiences. ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=379s), 00:06:19)

Why use time rather than IOPS or utilization:
- IOPS and throughput do not map to user pain. Fewer, larger or more random I/Os can be worse, and async I/O can run at high rates without delaying anyone. (Systems Performance 2e, ch. 1 Introduction, 1.6) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=743s), 00:12:23)
- Time is a common unit. A 100 ms disk wait and a 10 ms network wait inside one query can be ranked directly; raw counts of different resources cannot. ([Breaking Down MySQL/Percona Query Latency with DTrace  2](https://www.youtube.com/watch?v=Zdws5vm7gRo&t=62s), 00:01:02)
- Use utilization, not latency, for capacity planning, because latency only climbs after queueing has started. ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=1693s), 00:28:13)

## Step 2: Decompose the time (binary search)

1. Time the whole operation. ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
2. Split it into synchronous parts: time on CPU (and which code), time blocked on disk, network or locks, and time queued for a CPU. (BPF Performance Tools, ch. 3 Performance Analysis, 3.1.1)
3. Recurse into the largest part at each layer; this is Method R's response-time decomposition. Across services, split a slow request into its downstream calls and follow the slowest one. (Systems Performance 2e, ch. 2 Methodologies, 2.5.14) ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=1033s), 00:17:13)
4. Stop at a fix, not at a component to blame. For example, a mount option disabling FS access timestamps can beat buying faster disks. (BPF Performance Tools, ch. 3 Performance Analysis, 3.2.2)
5. Estimate the gain before fixing. Removing X of a total T gives at most T/(T-X), so 80 ms of disk in a 100 ms query caps the gain at 5x. The gain is lower when parts run in parallel. (Systems Performance 2e, ch. 1 Introduction, 1.6) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=2486s), 00:41:26)
6. After the fix, report measured results separately from estimates. ([Observability Matters: How DTrace Helped Twitter](https://www.brendangregg.com/Slides/OSCON2007_Observability_DTrace_Twitter.pdf))

Example chain for a slow query: confirm the latency, then on-CPU or off-CPU, what it waits on (FS), disk or lock, queue or service, setup or transfer. (Systems Performance 2e, ch. 2 Methodologies, 2.5.13)

**First split: wall time against CPU time**

| Observation | Meaning | Next |
|---|---|---|
| Request CPU time close to wall time (178 ms with 177 on CPU) | Expensive work | Profile on-CPU (see techniques/flame-graphs) and review the query plan ([MySQL Query Latency with the DTrace pid Provider](https://www.brendangregg.com/blog/2011-03-14/mysql-query-latency-dtrace.html)) |
| CPU far below wall (283 ms total, about 0 on CPU) | Request was blocked | Off-CPU stacks, then wakers (see methods/off-cpu) ([MySQL Query Latency with the DTrace pid Provider](https://www.brendangregg.com/blog/2011-03-14/mysql-query-latency-dtrace.html)) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) |
| Runnable but waiting for a CPU | CPU saturation, quota or affinity | runqlat (see resources/scheduler-and-locks) ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html)) |
| Process slow, no CPU or I/O at all | Deliberate sleep, timeout or retry loop | Trace nanosleep and clock_nanosleep with user stacks ([DTracing vim Latency](https://www.brendangregg.com/blog/2006-11-04/dtracing-vim-latency.html)) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |

**Stop and prune rules**
- Stop when the causes found explain most of the latency. A cause worth 12% of a 3x slowdown is not the answer. (Systems Performance 2e, ch. 2 Methodologies, 2.3.6)
- Excluding a component is progress. If FS time is under about 5% of query time, FS and disks are cleared; move on, usually to a CPU profile. ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=2068s), 00:34:28) ([File System Latency: part 3](https://www.brendangregg.com/blog/2011-05-18/file-system-latency-part-3.html))
- Use histogram bucket edges as an upper bound. For example, 25 I/Os in the 4-16 ms buckets total at most about 340 ms, which cannot explain a 1 s query. ([File System Latency: part 3](https://www.brendangregg.com/blog/2011-05-18/file-system-latency-part-3.html))
- Read component time with its op count. Many moderate I/Os mean excess work (check plan, indexes, caching); one op filling the request is a pathological I/O to drill into. ([Breaking Down MySQL/Percona Query Latency with DTrace 5](https://www.youtube.com/watch?v=SftdlDkSP7o&t=693s), 00:11:33) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=3127s), 00:52:07)
- Measure a candidate's share before working on it. Large systems are full of visible inefficiencies that cost under 1%. ([How to Build Better Applications with DTrace, part 1](https://www.youtube.com/watch?v=rqmGVNNd0oM&t=318s), 00:05:18)
- Look for unneeded work first. Removing it can bring a very large gain, while typical wins are near 5%. ([Brendan Gregg on DTrace Part 3](https://www.youtube.com/watch?v=BEJHIugTq0A&t=51s), 00:00:51)
- Confirm cost by measured time, not by call frequency. At Twitter, backtrace() took 40% of CPU time. ([Observability Matters: How DTrace Helped Twitter](https://www.brendangregg.com/Slides/OSCON2007_Observability_DTrace_Twitter.pdf))

**Arithmetic traps**
- Never add nested times together. A parent's inclusive time already contains its children; in one case 3 s of real time summed to 9 s. ([DTraceToolkit ver 0.99](https://www.brendangregg.com/blog/2007-10-05/dtracetoolkit-099.html))
- For multithreaded requests, CPU time summed across threads can exceed wall time. Subtracting it from elapsed time then does not give blocked time; use per-thread CPU time or the critical path (lab check pending). ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))

**Latency pairs.** Time an outer span (A to B) and an inner candidate (C to D) over the same operations. If the two times are close, drill into the inner span; if not, the time is elsewhere. Repeat, halving the search each round. ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=2517s), 00:41:57) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=2663s), 00:44:23)

Use several small single-layer tools rather than one big cross-layer tracer. Big tracers are tied to one app, cost more, and break across kernel versions. (BPF Performance Tools, ch. 3 Performance Analysis, 3.1.1) ([File System Latency: part 4](https://www.brendangregg.com/blog/2011-05-24/file-system-latency-part-4.html))

**Per-request attribution.** Set a per-thread in-request flag and add component time only while it is set, which excludes background threads. When a request ends above a threshold, print request ms, component ms and op count. ([Breaking Down MySQL/Percona Query Latency with DTrace 5](https://www.youtube.com/watch?v=SftdlDkSP7o&t=626s), 00:10:26) (BPF Performance Tools, ch. 13 Applications, 13.1.4)

## Step 3: Measure at the layer the application waits on

- Only synchronous time on the request path is user pain. Any off-CPU wait on that path adds latency directly. Write-back, readahead, prefetch and background threads can be slow while nobody waits on them. ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html)) (Systems Performance 2e, ch. 2 Methodologies, 2.8)
- Start at the FS or VFS layer, not at the block device. FS latency includes cache misses, FS locks, allocation, throttling and flush waits that disk statistics cannot see. (BPF Performance Tools, ch. 8 File Systems, 8.1.3) ([File System Latency: part 2](https://www.brendangregg.com/blog/2011-05-13/file-system-latency-part-2.html))
- Device I/O can differ from what the app asked for:
  - Inflated by other tenants, metadata, RAID read-modify-write or prefetch.
  - Deflated by cache hits or write cancellation.

  ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg)) ([File System Latency: part 1](https://www.brendangregg.com/blog/2011-05-11/file-system-latency-part-1.html))
- Case: disks were 93-99% busy at about 9 ms, while mysqld FS I/O completed in microseconds from cache (99.9% hits). The disks were off the query path. ([File System Latency: part 3](https://www.brendangregg.com/blog/2011-05-18/file-system-latency-part-3.html)) ([Breaking Down MySQL/Percona Query Latency with DTrace 5](https://www.youtube.com/watch?v=SftdlDkSP7o&t=348s), 00:05:48)

| Layer | Tooling | Strength | Catch |
|---|---|---|---|
| Application | USDT, uprobes, app stats | Request context such as SQL text | Probes change between app versions ([File System Latency: part 3](https://www.brendangregg.com/blog/2011-05-18/file-system-latency-part-3.html)) (BPF Performance Tools, ch. 13 Applications, 13.1.4) |
| Syscall | syscalls tracepoints, perf trace | Stable and documented | Includes sockets and /proc; many read variants (Systems Performance 2e, ch. 8 File Systems, 8.5.2) |
| VFS | kprobe vfs_read | One point for all FS | Filter to the FS of interest, since other VFS users such as sockets pollute the results; Legacy (DTrace): the post traced Solaris VFS with the fbt provider (fop_read) ([File System Latency: part 4](https://www.brendangregg.com/blog/2011-05-24/file-system-latency-part-4.html)) (not from Gregg's material: a note on later Linux changes, still to be confirmed) |
| File system | ext4slower/dist, xfs*, btrfs*, nfs*, zfs* | Shows what apps wait on, with file names | Tied to the FS implementation (Systems Performance 2e, ch. 8 File Systems, 8.6.13) |
| Block | biolatency, biosnoop | Device behaviour, queue against service time | Async, mixes processes, and the issuing PID is unreliable (BPF Performance Tools, ch. 9 Disk I/O, 9.1.1) ([iosnoop For Linux](https://www.brendangregg.com/blog/2014-07-16/iosnoop-for-linux.html)) |
| Driver | nvmelatency, scsilatency | Device time against kernel time | Matches biolatency only when the device itself is slow (BPF Performance Tools, ch. 9 Disk I/O, 9.3.13) |

**Compare at least two layers and find the lowest layer where a mode first appears.** ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=2671s), 00:44:31) ([File System Latency: part 4](https://www.brendangregg.com/blog/2011-05-24/file-system-latency-part-4.html))

| FS or app latency | Block latency | Conclusion |
|---|---|---|
| Slow, same mode | Slow | Device, driver or controller: drill down there ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=2115s), 00:35:15) (Systems Performance 2e, ch. 9 Disks, 9.5.5) |
| Slow | Fast or idle | Above the device: FS locks, FS CPU, allocation, journal or flush waits, throttling, run-queue wait, or very large I/O sizes ([DTrace book sample chapter: File Systems](https://www.brendangregg.com/blog/2011-02-23/dtrace-book-sample-chapter-file-systems.html)) ([DTracing the Cloud (part 2)](https://www.youtube.com/watch?v=xkDqe6rIMa0&t=1156s), 00:19:16) |
| Fast | Slow or busy | Async FS flush or readahead; the app may be unaffected ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=574s), 00:09:34) |
| Mode present at NFS/VFS | Absent | Served from cache above the disk; confirm with a cache-hit counter ([DRAM Latency](https://www.brendangregg.com/blog/2009-02-06/dram-latency.html)) |
| One slow FS op | Many small disk I/Os | Metadata work adding up ([DTracing the Cloud (part 2)](https://www.youtube.com/watch?v=xkDqe6rIMa0&t=1156s), 00:19:16) |

Things above the device that look like I/O latency:
- Run-queue wait after an I/O wakeup is counted as I/O time and can reach milliseconds. Check runqlat before blaming storage. ([File System Latency: part 3](https://www.brendangregg.com/blog/2011-05-18/file-system-latency-part-3.html))
- Large I/O sizes (tens of MB) take tens of ms even from cache, so check size and rate before hunting for locks. ([Performance Analysis: new tools and concepts from the cloud 3](https://www.youtube.com/watch?v=KpHATWgSUcQ&t=743s), 00:12:23)
- Throttling can make FS latency high while the disks are healthy. Check cgroup v2 io.max, io.stat and io.pressure, plus dirty-page write-back throttling. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

**Storage checklist, in order:** (1) confirm any disk I/O exists; (2) rule out CPU (sys time from cached FS work) and swapping; (3) look for nearly full file systems; (4) find slow ops at the FS layer, and only then check block outliers; (5) review distributions, rates and error counters. ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2433s), 00:40:33)

**Disk time terms:** wait time is queued in the OS; service time runs from issue to completion and may include the device's internal queue; request time is their sum, and it is what a synchronous app feels. (BPF Performance Tools, ch. 9 Disk I/O, 9.1.1)

**Network latency parts** (measure each; see resources/network):

| Part | Includes | Reading |
|---|---|---|
| DNS lookup | Resolver and server | A slow first lookup then faster ones suggests caching; slowness under many in-flight lookups can mean a cloud UDP session limit (BPF Performance Tools, ch. 10 Networking, 10.3.21) ([Linux eBPF Tracing Tools](https://www.brendangregg.com/ebpf.html)) |
| Ping RTT | Network plus both kernels | Not app latency; ICMP may be prioritized differently (Systems Performance 2e, ch. 10 Network, 10.3.5) |
| TCP connect | Network plus remote kernel | Slow connect points at the network, the remote backlog or SYN drops (BPF Performance Tools, ch. 10 Networking, 10.1.1) ([The DTrace Book](https://www.youtube.com/watch?v=kmP-jqP2VHk&t=529s), 00:08:49) |
| First byte | Adds remote app time | Fast connect with slow first byte points at the server app ([DTrace TCP Provider](https://www.brendangregg.com/DTrace/DTrace_Network_Providers.html)) |
| Retransmits | RTO timer or fast retransmit | Timer retransmits cost at least 200 ms and double each time (Systems Performance 2e, ch. 10 Network, 10.4.1) |
| Lifespan | Whole session | tcplife: tens to hundreds of ms to remote hosts reveals dependency latency ([BPF Observability](https://www.brendangregg.com/Slides/NetConf_BPF_observability.pdf)) |

- Measure network latency both idle and under load, because bufferbloat and queueing only appear under load. (BPF Performance Tools, ch. 10 Networking, 10.1.3) (Systems Performance 2e, ch. 10 Network, 10.5.4)

**Other latency sources to check before going deeper:**
- CPU: run-queue wait, cgroup CFS throttling (rising nr_throttled and throttled_usec while %idle looks fine), and VM steal time. (Systems Performance 2e, ch. 5 Applications, 5.4.5) ([File System Latency: part 3](https://www.brendangregg.com/blog/2011-05-18/file-system-latency-part-3.html))
- Memory: direct reclaim and swap-ins are what users feel. Scanning and swap-outs alone may be harmless; quantify with drsnoop and swapin. (BPF Performance Tools, ch. 7 Memory, 7.3.9) (Systems Performance 2e, ch. 7 Memory, 7.2.2)
- Kernel jitter comes from three sources:
  - interrupts-off sections;
  - SMIs or hypervisor interference (hwlat tracer);
  - timer granularity of up to 10 ms at 100 Hz.

  (Systems Performance 2e, ch. 14 Ftrace, 14.9) (Systems Performance 2e, ch. 3 Operating Systems, 3.4.1)
- VMs: guest latency is resource latency plus hypervisor latency. Estimate the hypervisor part by comparing with bare metal (see environments/cloud-and-vms). (BPF Performance Tools, ch. 16 Hypervisors, 16.3.5)
- Multithreaded or distributed requests: find the critical path that everything waits on. Much measured latency is background work that never delays the client. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1581s), 00:26:21) ([Colony Graphs: Process Execution](https://www.brendangregg.com/ColonyGraphs/execution.html))

## Step 4: Commands

Start with low-overhead counters. These give averages, never distributions:

```sh
# group 1
iostat -xz 1 10
vmstat 1 10
pidstat -d 1 10
cat /proc/pressure/io
cat /proc/pressure/cpu
cat /proc/pressure/memory
cat /sys/fs/cgroup/CGROUP/cpu.stat
cat /sys/fs/cgroup/CGROUP/io.pressure
cat /proc/PID/task/TID/schedstat
lsblk -d -o NAME,ROTA
nstat -saz TcpExtListenOverflows TcpExtListenDrops TcpExtTCPTimeouts
ss -ltn
ss -tin
sar -n TCP,ETCP 1 10
```

Reading iostat:
- Read r_await and w_await separately (both include queue time), aqu-sz for saturation, and areq-sz for size. Skip the first report, which covers time since boot. (Systems Performance 2e, ch. 9 Disks, 9.6.1) (BPF Performance Tools, ch. 9 Disk I/O, 9.2.1)
- await is the mean time of an I/O request, made up of the wait in the driver queue plus the device response, and it is the key delivered-performance metric. Focus on r_await when write latency is mitigated; confirm app impact at the FS layer. (BPF Performance Tools, ch. 9 Disk I/O, 9.2.1) ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2553s), 00:42:33)
- Watch whether await climbs as the device gets busier. Under M/D/1, mean response about doubles at 60% utilization and triples at 80%, and disks above about 60% busy may already add latency. (Systems Performance 2e, ch. 2 Methodologies, 2.6.5) (Systems Performance 2e, ch. 9 Disks, 9.3.9)
- %util is not headroom on RAID, md, SSD, NVMe or cloud volumes, which serve I/O in parallel. md devices can even show zero await while their member disks are busy. (BPF Performance Tools, ch. 9 Disk I/O, 9.1.1) ([Performance Wins with BPF: Getting Started](https://www.youtube.com/watch?v=wyfhjr_ufag))
- Legacy (older sysstat): svctm is derived, wrong for parallel devices, and gone from new sysstat; use r_await and w_await. With kernel 5.5+ and recent sysstat, f/s and f_await show flushes. (Systems Performance 2e, ch. 9 Disks, 9.6.1) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

Reading the other counters:
- %iowait is a form of idle time, not disk latency. pidstat -d iodelay shows real per-process block and swap-in delay. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=1123s), 00:18:43) (Systems Performance 2e, ch. 9 Disks, 9.6.4)
- PSI avg10 well above avg300 means pressure is building now. PSI needs kernel 4.20+, and per-cgroup files exist. (Systems Performance 2e, ch. 9 Disks, 9.6.3) ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo))
- Check per-thread CPU queue latency; on Linux, diff /proc/PID/task/TID/schedstat over an interval. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- For a LISTEN socket in ss -ltn, Recv-Q is the current accept queue and Send-Q is the effective limit. `nstat -s` leaves the counter history alone. ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1521s), 00:25:21) (Systems Performance 2e, ch. 10 Network, 10.6.4)

File system and disk distributions:

```sh
# group 2
# Overhead: block tools are cheap (disk IOPS are usually low; check iostat first).
# FS tools cost about 1-3% at 1M ops/s, even when they print nothing.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
ext4dist 10 1
xfsdist 10 1
timeout 10 ext4slower 10
timeout 10 xfsslower 10
timeout 10 fileslower 10
biolatency -m 10 1
biolatency -m -Q 10 1
biolatency -m -D 10 1
biolatency -m 10 1
biolatency -m -T 1 10
timeout 10 biosnoop -Q > $D/out.biosnoop
rm -r "$D"
```
- Run the FS dist and slower tools before the disk tools. If nothing exceeds a 10 ms threshold over a meaningful window, FS I/O is ruled out as the cause of single outliers. (BPF Performance Tools, ch. 8 File Systems, 8.3.21) (Systems Performance 2e, ch. 8 File Systems, 8.6.13)
- Pick the threshold from the ticket. For 50 ms app outliers, use about 25 ms; matches support the storage hypothesis, and none means look elsewhere. ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=936s), 00:15:36) ([Solving Problems with DTrace on Any Platform](https://www.youtube.com/watch?v=7mjG3UXCZxQ&t=2570s), 00:42:50)
- No output does not clear many fast ops that add up. Check the rate with ext4dist before using threshold 0, and keep `ext4slower 0` to about 10 s. ([Linux bcc ext4 Latency Tracing](https://www.brendangregg.com/blog/2016-10-06/linux-bcc-ext4dist-ext4slower.html)) (Systems Performance 2e, ch. 8 File Systems, 8.6.14)
- biolatency without -Q reports device time only; a big difference from the -Q run means OS queueing. -D splits by disk, and -F splits by I/O flags, which shows flushes and sync I/O. ([BPF Tools](https://www.brendangregg.com/Slides/IOVisor2017_bpftools.pdf)) ([Linux eBPF Tracing Tools](https://www.brendangregg.com/ebpf.html)) ([The DTrace Book](https://www.youtube.com/watch?v=kmP-jqP2VHk&t=321s), 00:05:21) On kernel 6.8, -F fails because the blk_account_io_done probe is missing. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

CPU, scheduler and blocking:

```sh
# group 2
# Overhead: scheduler tools trace context switches (can exceed 1M/s); over 10% possible on busy hosts.
runqlat -m 10 1
runqlat -P 10 1
timeout 10 runqslower 10000
offcputime -f -p PID 10
offwaketime -f -p PID 10
cpudist -O -p PID 10 1
timeout -s INT 10 perf trace -s -p PID
timeout -s INT 10 perf trace --duration 50 -p PID
syscount -L -p PID -d 10
```
- runqlat is the main CPU-saturation latency metric. Run-queue length is secondary and load averages show only trends. Use `--pidnss` in containers. runqslower takes its threshold in microseconds. (BPF Performance Tools, ch. 6 CPUs, 6.3.4) (BPF Performance Tools, ch. 6 CPUs, 6.2.1)
- runqslower costs about as much as runqlat even when it prints nothing. For 24x7 monitoring, run the cheaper runqlen; keep runqlat for ad hoc use. (BPF Performance Tools, ch. 6 CPUs, 6.3.5) (BPF Performance Tools, ch. 6 CPUs, 6.3.4)
- offcputime -m sets the minimum block time in us, and -M drops very long waits, which are usually idle loops. On busy hosts, off-CPU time includes run-queue wait. (Systems Performance 2e, ch. 5 Applications, 5.5.3)
- Generic waits (futex, poll, pipe read) need waker stacks. The real cause may be several hops away: gzip waited on tar, which waited on disk. ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html))

Network and application dependencies:

```sh
# group 2
# Overhead: these hook lookups, connects, retransmits or state changes, not packets; low.
timeout 10 gethostlatency
timeout 10 tcpretrans
timeout 10 tcpconnlat
timeout 10 tcplife
timeout 10 tcpsynbl
timeout 10 mysqld_qslower PID 10
timeout 10 dbslower -p PID -x /usr/sbin/mysqld -m 10 mysql
```
- Trace session and exception events rather than per-packet latency, which gets expensive at millions of packets per second. (BPF Performance Tools, ch. 10 Networking, 10.1.2)
- A non-blocking connect returns "in progress" almost at once, so its syscall time looks tiny. Use soconnlat for the full connection latency. (BPF Performance Tools, ch. 10 Networking, 10.3.9)
- MySQL 8.0 dropped its USDT probes, so query tools need uprobes on dispatch_command, whose symbols change between versions. List the symbols first. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

Custom entry-to-return timing (see techniques/bpftrace):

```sh
# group 2
# Step 1: measure the event rate for 1 s before adding heavier actions.
bpftrace -e 'kprobe:vfs_read { @ = count(); } interval:s:1 { exit(); }'
# Syscall latency on stable tracepoints, 10 s, one process.
bpftrace -e 'tracepoint:syscalls:sys_enter_read /pid == PID/ { @s[tid] = nsecs; } tracepoint:syscalls:sys_exit_read /@s[tid]/ { @us = hist((nsecs - @s[tid]) / 1000); delete(@s[tid]); } interval:s:10 { exit(); } END { clear(@s); }'
# Block I/O keyed by request (dev, sector); one histogram per second = heat map column.
bpftrace -e 'tracepoint:block:block_rq_issue { @s[args.dev, args.sector] = nsecs; } tracepoint:block:block_rq_complete /@s[args.dev, args.sector]/ { @us = hist((nsecs - @s[args.dev, args.sector]) / 1000); delete(@s[args.dev, args.sector]); } interval:s:1 { print(@us); clear(@us); } interval:s:10 { exit(); } END { clear(@s); }'
# Wall time against on-CPU time per query (needs BTF; uprobes cost more per event).
bpftrace -e 'uprobe:/usr/sbin/mysqld:*dispatch_command* { @t[tid] = nsecs; @c[tid] = curtask->se.sum_exec_runtime; } uretprobe:/usr/sbin/mysqld:*dispatch_command* /@t[tid]/ { @wall_us = hist((nsecs - @t[tid]) / 1000); @oncpu_us = hist((curtask->se.sum_exec_runtime - @c[tid]) / 1000); delete(@t[tid]); delete(@c[tid]); } interval:s:10 { exit(); } END { clear(@t); clear(@c); }'
funclatency -m -d 10 FUNC
timeout 10 argdist -C 'r::vfs_read():u32:$PID:$latency > 100000'
```
The core pattern: at entry, save nsecs keyed by tid; at return, filter on the start entry existing, add the delta to hist() and delete the key. Put units in map names and clear the start map in END. (BPF Performance Tools, ch. 5 bpftrace, 5.7.12) (Systems Performance 2e, ch. 15 BPF, 15.2.4)

Notes on the pattern:
- When completion happens in another context, key by request: the request pointer, dev plus sector, or a request ID. The same applies to event-loop servers. (BPF Performance Tools, appendix C BCC Tool Development) (BPF Performance Tools, ch. 13 Applications, 13.1.4)
- Keying on dev plus sector assumes no concurrent I/O to the same sector. BCC tools key on the request pointer instead. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.1)
- Go goroutines move between threads, so tid keys are unreliable there, and uretprobes can crash Go programs. Put uprobes on the return instructions instead. (BPF Performance Tools, ch. 12 Languages, 12.5.3)
- Key the histogram by return size, ustack, comm or FS type until the slow population stands out. (Systems Performance 2e, ch. 5 Applications, 5.5.7) (Systems Performance 2e, ch. 8 File Systems, 8.6.15)
- argdist's $latency is in ns (100000 = 100 us). (Systems Performance 2e, ch. 15 BPF, 15.1.5) (not from Gregg's material: a note on later Linux changes, still to be confirmed) The __vfs_read kretprobe is not traceable on kernel 6.8; use vfs_read. bpftrace 0.20.2 accepts args.field. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Older bpftrace writes args->field. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Validate every new latency tool against a known workload, such as an explicit sleep of known length. One widely shared "disk" tool really hooked vfs_read and was off by about 500x. (BPF Performance Tools, ch. 12 Languages, 12.1.5) ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html))

Post-processing per-event output into outlier lists and heat maps:

```sh
# group 2
# No tracing overhead; works on the saved capture. LAT(ms) is the last biosnoop column.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
awk '$NF > 50' $D/out.biosnoop
awk 'NR>1 && $NF+0==$NF {x=$NF; n++; s+=x; q+=x*x; if(x>m)m=x} END {mu=s/n; sd=sqrt(q/n-mu*mu); printf "n=%d mean=%.3f sd=%.3f max=%.3f maxsigma=%.2f\n", n, mu, sd, m, (m-mu)/sd}' $D/out.biosnoop
awk -v t=THRESHOLD '$NF > t' $D/out.biosnoop
awk 'NR > 1 { print $1, 1000 * $NF }' $D/out.biosnoop > $D/lat.txt
./trace2heatmap.pl --unitstime=s --unitslatency=us --maxlat=2000 $D/lat.txt > $D/io.svg
rm -r "$D"  # copy the .svg out first if you want to keep it
```
- When the metric is well understood, a fixed THRESHOLD such as 50 or 100 ms is the simplest outlier test. The six sigma test, which flags a max at least 6 sd above the mean, is a detection test on the sample and not a rule for choosing THRESHOLD. The heat map script was a quick job and likely has bugs; per-event tracing also costs overhead in production. ([Frequency Trails: Outliers](https://www.brendangregg.com/FrequencyTrails/outliers.html)) ([Latency Heat Maps](https://www.brendangregg.com/HeatMaps/latency.html))

No-BPF fallback (ftrace perf-tools; see environments/no-bpf-fallback):

```sh
# group 2
# Overhead: post-processing runs in user space; iosnoop used ~36% of a CPU at 5.7k IOPS (2014).
./iosnoop -Qts 10
./iolatency 1 10
./funcslower -d 10 vfs_read 10000
./funcgraph -m 3 -d 5 do_nanosleep
```
- funcslower takes its threshold in microseconds. With function_graph, move to the child that carries the time; a schedule() child means off-CPU time. (Systems Performance 2e, ch. 14 Ftrace, 14.13.4) (Systems Performance 2e, ch. 14 Ftrace, 14.8)
- iolatency fell behind above about 50k IOPS. In-kernel histograms scale much better. ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=2637s), 00:43:57)

Changes to system state, each with a rollback:

```sh
# group 3
# hwlat spins CPUs with IRQs off: experiment only, not on latency-sensitive production.
echo hwlat > /sys/kernel/tracing/current_tracer
timeout 10 cat /sys/kernel/tracing/trace_pipe
# rollback
echo nop > /sys/kernel/tracing/current_tracer
```
- Inner or outer values far above the 10 us threshold point to SMIs, firmware or hypervisor interference. (Systems Performance 2e, ch. 14 Ftrace, 14.9)

```sh
# group 3
sysctl kernel.sched_schedstats
sysctl -w kernel.sched_schedstats=1
# rollback
sysctl -w kernel.sched_schedstats=0
```
- The sched_stat tracepoints need CONFIG_SCHEDSTATS, and since Linux 4.5 also kernel.sched_schedstats set to 1. The overhead to watch for comes from the high rate of scheduler events written to perf.data. ([Linux perf_events Off-CPU Time Flame Graph](https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html))

```sh
# group 3
sysctl kernel.task_delayacct
sysctl -w kernel.task_delayacct=1
# rollback
sysctl -w kernel.task_delayacct=0
```
- Delay accounting is needed for delay figures (pidstat -d iodelay, iotop delay columns) on kernels where it is off by default. ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2204s), 00:36:44) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

```sh
# group 3
cat /sys/block/DEV/queue/nr_requests
echo 4 > /sys/block/DEV/queue/nr_requests
# rollback: echo ORIGINAL > /sys/block/DEV/queue/nr_requests (value printed above)
```
- Use this only as a before-and-after experiment when reads queue behind write batches. Compare heat maps and weigh the throughput loss. ([Linux iosnoop Latency Heat Maps](https://www.brendangregg.com/blog/2014-07-23/linux-iosnoop-latency-heat-maps.html)) On blk-mq, the meaning of nr_requests depends on the scheduler. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

## Step 5: Interpret the distribution

**Reference latencies** (check against your device's baseline before calling anything a fault):

| Value | Usual meaning |
|---|---|
| Mostly 0-21 us | Page cache or DRAM hit ([DRAM Latency](https://www.brendangregg.com/blog/2009-02-06/dram-latency.html)) |
| On-disk cache hit under 100 us; NVMe about 10-20 us; flash reads 100-1000 us | Device cache or flash service (Systems Performance 2e, ch. 9 Disks, 9.3.2) |
| HDD sequential about 1 ms; 7200 rpm random about 8 ms, at most 10 | Rotational access (Systems Performance 2e, ch. 9 Disks, 9.3.2) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=1412s), 00:23:32) |
| Above 10 ms on HDD; 50-100 ms; above 100 ms | Queueing, with dozens queued at the top end (Systems Performance 2e, ch. 9 Disks, 9.3.2) |
| Slow storage threshold | Above 10 ms in enterprise settings, above about 50 ms for cloud web (Systems Performance 2e, ch. 9 Disks, 9.3.2) |
| Base plus multiples of about 8.3 ms on 7200 rpm | Sector retries, one rotation each ([Poor Disk Performance](https://www.brendangregg.com/blog/2021-05-09/poor-disk-performance.html)) |
| Disk I/O stalling for seconds, no logged errors | Disk not completing I/O (for example controller or ECC errors); past 1 s it should declare itself dead ([DTracing the Cloud (part 2)](https://www.youtube.com/watch?v=xkDqe6rIMa0)) |
| runqlat 0-15 us with a sparse ms tail | Healthy ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html)) |
| runqlat mode at 16-65 ms | Saturation, or CPU-share throttling while other tenants are busy ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html)) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=2165s), 00:36:05) |
| Spikes near 200 ms, 400 ms or 1 s | TCP timer retransmits (Systems Performance 2e, ch. 10 Network, 10.4.1) |
| Round seconds (5, 10, 20 s) | Timeout and retry loop, often DNS on port 53 ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html)) |
| qdisc-fq or nettxlat histograms above their usual range | Network queueing (BPF Performance Tools, ch. 10 Networking, 10.3.24) |

The cache and disk tier numbers come from 2009-2011 hardware. On SSD or NVMe the disk mode can sit much lower and overlap the cache mode. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

**Reading histograms**
- Averages hide modes and outliers. With two modes the mean lands where no request lies, so explain each mode on its own. (Systems Performance 2e, ch. 2 Methodologies, 2.8) ([Frequency Trails: What the Mean Really Means](https://www.brendangregg.com/FrequencyTrails/mean.html))
- Outliers are normal. Over 95% of fleet latency distributions had six-sigma outliers, and 20 to 72% were multimodal by count (71-91% by latency cost). ([Frequency Trails: What the Mean Really Means](https://www.brendangregg.com/FrequencyTrails/mean.html)) ([Frequency Trails: Modes and Modality](https://www.brendangregg.com/FrequencyTrails/modes.html))
- With an SLA, look at outliers first. Report percentiles plus the max, and use the median and MAD for the bulk. (BPF Performance Tools, ch. 1 Introduction, 1.4) ([Frequency Trails: Outliers](https://www.brendangregg.com/FrequencyTrails/outliers.html))
- A short capture cannot rule out rare tails. Fleet FS outliers occurred about once per 10,000 to 100,000 events but lasted 3 to 5 s, so state the window covered and judge counts against it. ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=2545s), 00:42:25) ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=1453s), 00:24:13)
- Log2 rows span from the bucket value to just below the next power of two: 131072 ns means 131-262 us. A `(..., 0)` bucket holds negative values, usually errors. ([MySQL Query Latency with the DTrace pid Provider](https://www.brendangregg.com/blog/2011-03-14/mysql-query-latency-dtrace.html)) (BPF Performance Tools, ch. 5 bpftrace, 5.14.4)
- Log2 buckets are too coarse for modes that sit close together; use lhist() over a known range, or raw events. View a narrow range for modes and a wide range for outliers. (BPF Performance Tools, ch. 3 Performance Analysis, 3.4.4) ([Frequency Trails: Introduction](https://www.brendangregg.com/FrequencyTrails/intro.html))
- For a bimodal shape, find what separates the slow mode: flags (-F), disk (-D), size, randomness, process, file or stack. Then tune so more I/O lands in the fast mode. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.1)
- Two modes in funclatency output usually mean cache hits and misses. Run stackcount to find the code path feeding the slow mode. ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=987s), 00:16:27)
- Weight modes by latency cost. A rare slow mode, such as cache-miss disk I/O, often costs the most total time and is usually the culprit. ([Frequency Trails: Modes and Modality](https://www.brendangregg.com/FrequencyTrails/modes.html))
- I/O size confounds comparisons. Histogram the sizes before calling a high minimum a device fault, since 1-2 MB I/Os set a floor. ([MeetBSD CA: Performance Analysis of BSD](https://www.brendangregg.com/blog/2015-03-06/performance-analysis-bsd.html))
- At high rates p99.9 is hit constantly, especially when one request fans out to many dependencies. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c))
- The interval matters. 60% over 5 minutes can be 3 minutes at 100%, and per-minute averages hide multi-second bursts. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=3710s), 01:01:50) (Systems Performance 2e, ch. 1 Introduction, 1.11.1)

**Outlier and mode tests**
- Max sigma is (max - mean) / sd; 6 or more flags outliers. Then list only those events and gather context for them. The test shows that outliers exist, not how much they hurt. ([Frequency Trails: Outliers](https://www.brendangregg.com/FrequencyTrails/outliers.html))
- Two modes plus a tail raise the standard deviation and lower max sigma. Long-tailed distributions give false positives; MAD is a possible improvement (a "mad max test") and a robust statistic. ([Frequency Trails: Outliers](https://www.brendangregg.com/FrequencyTrails/outliers.html))
- mvalue: 2 means one mode and 4 means two equal modes. Flag at 2.4 or more, then always look at the plot. ([Frequency Trails: Modes and Modality](https://www.brendangregg.com/FrequencyTrails/modes.html))

```sh
# group 2
# Overhead: one 10 s biolatency run (low); the awk gives a rough single-bin-size mvalue.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
biolatency 10 1 > $D/hist.txt
awk -F'[:|]' '/->/ { c=$2+0; s+=(c>l?c-l:l-c); if(c>m)m=c; l=c } END { s+=l; if(m) printf "mvalue: %.2f\n", s/m }' $D/hist.txt
rm -r "$D"
```

**Heat maps** (time on x, latency bucket on y, colour as count):
- One histogram over a long capture hides drift. Use per-interval histograms; one-second columns are almost always fine enough. ([Latency Heat Maps](https://www.brendangregg.com/HeatMaps/latency.html)) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=1959s), 00:32:39)
- How to read the shapes:
  - Horizontal bands are modes or code paths.
  - Isolated high cells are outliers.
  - Sloped shapes mean queue buildup.
  - Regular vertical stripes mean periodic flushes.

  ([Heat Maps](https://www.brendangregg.com/heatmaps.html)) ([Linux iosnoop Latency Heat Maps](https://www.brendangregg.com/blog/2014-07-23/linux-iosnoop-latency-heat-maps.html))
- Display traps: linear colour hides outliers under 1% of events, one huge outlier squashes the y axis (cap with --maxlat), a linear y axis hides the DRAM band, and default clipping can drop the tail. ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=2664s), 00:44:24) ([Hybrid Storage Pool: Top Speeds](https://www.brendangregg.com/blog/2009-10-08/hybrid-storage-pool-top-speeds.html)) ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf))
- For intermittent CPU spikes, use FlameScope sub-second heat maps (see techniques/flame-graphs). Darker blocks hold more samples; select the spike's darker column and flame-graph it. ([Flame Scope](https://www.brendangregg.com/flamescope.html))

## Step 6: Per-event outlier reading (biosnoop and similar)

- For each event, record type, size, start, end, latency and result. Look at what completed just before an outlier, and compute the start as TIME minus LAT. (Systems Performance 2e, ch. 2 Methodologies, 2.5.15) (Systems Performance 2e, ch. 9 Disks, 9.6.7)

| Pattern | Meaning |
|---|---|
| Latencies climbing steadily with near-identical starts | A batch served in turn: queueing, not a slow device (Systems Performance 2e, ch. 9 Disks, 9.6.7) |
| Outlier whose neighbours also ran long | Queueing (Systems Performance 2e, ch. 9 Disks, 9.6.7) |
| Outlier while neighbours finished normally | Device reordered requests (Systems Performance 2e, ch. 9 Disks, 9.6.7) |
| No completions for the outlier's duration | Stall, for example the hypervisor descheduled the VM (Systems Performance 2e, ch. 9 Disks, 9.6.7) |
| Reads over 150 ms right after write bursts | Suspected: reads queued behind RAID write-back cache flushes (Systems Performance 2e, ch. 9 Disks, 9.7.2) |
| Read issued before another device's write burst, finished after it | An unidentified shared queue somewhere in the guest system ([iosnoop For Linux](https://www.brendangregg.com/blog/2014-07-16/iosnoop-for-linux.html)) |
| Large QUE, short LAT | OS or I/O scheduler queueing (BPF Performance Tools, ch. 9 Disk I/O, 9.3.2) |
| Large LAT, short QUE | Device or on-device queue (BPF Performance Tools, ch. 9 Disk I/O, 9.3.2) |
| One disk slow among identical peers | That drive, even if SMART and dmesg are clean ([Shouting in the Datacenter (making of)](https://www.youtube.com/watch?v=lMPozJFC8g0&t=57s), 00:00:57) |

## Step 7: Symptom table

| Symptom | Check | Likely cause |
|---|---|---|
| "Disks are slow" claim | FS ops over 10 ms; FS share of query time | Usually nothing slow at VFS (about 90% of such cases), so look elsewhere ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1966s), 00:32:46) |
| Disks 100% in bursts, queries blocked | Time fsync and read/write | fsync near 1 s; in another case, a Redis snapshot rewrite ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=737s), 00:12:17) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=761s), 00:12:41) |
| Disk busy and bimodal, no outliers | biosnoop issuers | Workload, such as a monitor calling stat() in a loop ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=2784s), 00:46:24) |
| Low util and await, app slow | biosnoop, then ps | Runaway job doing scattered reads (Cassandra case) ([Performance Wins with eBPF: Getting Started](https://www.youtube.com/watch?v=bGAVrtb_tFs&t=246s), 00:04:06) |
| Write QUE in seconds | iosched, configured scheduler | Scheduler starving writes (BPF Performance Tools, ch. 9 Disk I/O, 9.3.2) |
| Write spikes not explained by counters | biolatency -F, f_await | Slow SCSI cache-flush commands, invisible in iostat reads and writes ([The DTrace Book](https://www.youtube.com/watch?v=kmP-jqP2VHk&t=321s), 00:05:21) |
| Latency rises, CPU looks low | runqlat, cpu.stat throttling | Short bursts or CFS quota ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2130s), 00:35:30) |
| Run-queue waits over 10 ms at 55% idle | Per-CPU runqlen | Imbalance in bursty multithreaded apps (BPF Performance Tools, ch. 6 CPUs, 6.3.5) |
| Large "time in component X" | Thread states of X (TSA) | X mostly Runnable or paging, not executing ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |
| Client connect delays at peaks | tcpsynbl, listen drops | Full backlog drops SYNs, so clients retransmit; listen(2) sets it, somaxconn caps it (BPF Performance Tools, ch. 10 Networking, 10.3.17) |
| ping RTT inflated on a busy host | superping | Scheduler delay, not the network (BPF Performance Tools, ch. 10 Networking, 10.3.23) |
| Guest jitter | %steal, cpustolen | Steal, possibly the I/O proxy (BPF Performance Tools, ch. 16 Hypervisors, 16.3.4) |

## Overhead budget

- Cost is event rate times per-event cost. Kprobes cost about 70-100 ns, and uprobes about 2-2.5 us because they trap; re-measure on your kernel. ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2294s), 00:38:14) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=3089s), 00:51:29)
- Rough rule: about 10k events/s is fine, 100k/s is measurable, and 1M/s is risky. Count the rate with funccount first. ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=2331s), 00:38:51) ([Linux 4.x Tracing Tools: Using BPF Superpowers (youtube talk)](https://www.youtube.com/watch?v=UmOU3I36T2U&t=2564s), 00:42:44)
- Aggregate in kernel maps and fetch only summaries such as histogram counts. ([eBPF: One Small Step](https://www.brendangregg.com/blog/2015-05-15/ebpf-one-small-step.html))
- Slower tools and filters that never match still instrument every op, so their cost scales with the op rate. (BPF Performance Tools, ch. 8 File Systems, 8.3.21) ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf))
- Aim for under 0.1% overhead for always-on use; tools costing 1-3% or more are for ad hoc use only. Compare runs with and without the tool. (BPF Performance Tools, ch. 8 File Systems, 8.3.8) ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=2560s), 00:42:40)
- Never take latencies from strace. ptrace slowed targets by 62x to over 400x in various tests; use perf trace or BPF instead. ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html)) ([Linux perf Examples](https://www.brendangregg.com/perf.html))
- perf sched record logs every scheduler event, so keep it to about 1 s. ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html))

## Traps

- A missing start filter, delete or tid key causes three bugs. Tracing that starts mid-call gives `nsecs - 0` garbage, the map grows without bound, and pid keys let threads overwrite each other. (BPF Performance Tools, ch. 5 bpftrace, 5.17.1) (BPF Performance Tools, appendix B bpftrace Cheat Sheet)
- Recursion overwrites a single start slot. Converting to ms before sum() floors away sub-ms time. ([MySQL Query Latency with the DTrace pid Provider](https://www.brendangregg.com/blog/2011-03-14/mysql-query-latency-dtrace.html)) (BPF Performance Tools, ch. 5 bpftrace, 5.14.7)
- kretprobe retval is unsigned, so cast it, or errors show up as huge numbers. (BPF Performance Tools, ch. 5 bpftrace, 5.9.3)
- Summed off-CPU or syscall time is not elapsed time. futex reached about 108 s in a 10 s window, mostly from idle workers. (BPF Performance Tools, ch. 13 Applications, 13.2.7) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
- Idle waits (pool workers, epoll, keep-alive reads) dominate off-CPU output. Focus on waits under the request handler. (BPF Performance Tools, ch. 13 Applications, 13.1.4) (Systems Performance 2e, ch. 5 Applications, 5.4.2)
- Attaching to an already-blocked process misses the start of the wait. Launch reproducible cases under the tracer, and raise the stack frame limit so stacks are complete. ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html))
- Kprobe latency tools silently break when functions are renamed or inlined. Prefer tracepoints, then fentry, then kprobes, and verify probes on the running kernel. (BPF Performance Tools, appendix C BCC Tool Development) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=2904s), 00:48:24)

## Conflicts and changes

- **Event-rate overhead thresholds differ between sources.**
  - The 2014 talk: 10k/s fine, 100k/s measurable, 1M/s risky ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=2331s), 00:38:51).
  - The 2016 designing-tools talk is stricter: under 1k/s negligible ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1346s), 00:22:26).
  - The 2017 talk is looser: 10M/s can hurt ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2685s), 00:44:45).
  - The 2020 book calls under about 100k/s low frequency (Systems Performance 2e, ch. 15 BPF, 15.2.5).

  This file uses the 2014/2016 middle rule (also ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=2199s), 00:36:39)) and requires measuring the rate first.
- **Utilization at which queueing matters.** The 2020 book says above about 60% (Systems Performance 2e, ch. 9 Disks, 9.3.9); an undated talk gives about 70% as a rough rule ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1639s), 00:27:19). This file uses 60%.
- **SYN retransmit delays.**
  - Older talks cite 1 or 3 s ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1050s), 00:17:30); the 2020 book says one or more seconds (Systems Performance 2e, ch. 10 Network, 10.3.5).
  - A 2012 talk gives the retransmit interval as usually 1 or 3 s ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg)).

  This file expects clusters near 1, 3 and 7 s.
- **Listen backlog.** The 2012 talks show a cap of 128 ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38)); somaxconn is 4096 on kernel 6.8 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8), a default since Linux 5.4, and listen() can still set a lower limit (not from Gregg's material: a note on later Linux changes, still to be confirmed). This file uses the newer default.
- **Method order.**
  - A 2012 talk puts latency after a stack profile step that covers off-CPU stacks ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=4807s), 01:20:07); an undated talk ends with drill-down, which checks latency per level ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=2417s), 00:40:17).
  - The website and the 2025 talk put it after CPU and off-CPU analysis ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1510s), 00:25:10).

  This file uses the newer order.
- **Cache and disk tier latencies** come from 2009-2011 HDD systems, and SSD/NVMe modes can overlap the cache mode (not from Gregg's material: a note on later Linux changes, still to be confirmed). This file notes this under its reference table.
- **Block kprobes.** blk_start_request and blk_account_io_* broke in 5.x (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). block_rq_issue/complete replace them, and block_io_start/done exist on 6.5+ (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). This file uses tracepoints.
- **sysstat changes.** Legacy (older sysstat): svctm was removed, avgqu-sz became aqu-sz, and await was split into r_await and w_await (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). Flush columns arrived with kernel 5.5 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). This file uses the current names.
- **PSI** was unmerged at the 2018 talk ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo)) and was merged in 4.20 (not from Gregg's material: a note on later Linux changes, still to be confirmed). This file uses PSI for the first look.
- **MySQL USDT probes** were removed in 8.0 (not from Gregg's material: a note on later Linux changes, still to be confirmed). This file uses uprobes on current builds.
- **bpftrace syntax**: bpftrace 0.20.2 runs args.field (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8); the change from args->field was not tested (not from Gregg's material: a note on later Linux changes, still to be confirmed). This file uses args. and notes the old form.
- **Delay accounting** has been off by default since about kernel 5.14, which postdates the 2020 book's pidstat -d guidance (Systems Performance 2e, ch. 9 Disks, 9.6.4) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). This file adds a group 3 enable step with rollback.
- **tcpsynbl name.** The network block ran `tcpsynbl.bt` (BPF Performance Tools, ch. 10 Networking, 10.3.17). The current doc describes the BCC tool `tcpsynbl`, whose only options are -4 and -6 ([iovisor/bcc](https://github.com/iovisor/bcc), man/man8/tcpsynbl.8). The command is now `tcpsynbl`.
- **dbslower on MySQL 8.0.** The reference ran `dbslower mysql -p PID -m 10`, yet notes that 8.0 has no USDT probes (not from Gregg's material: a note on later Linux changes, still to be confirmed). The current doc offers -x PATH so the tool works without USDT, and lists the engine last ([iovisor/bcc](https://github.com/iovisor/bcc), man/man8/dbslower.8). On Ubuntu 24.04 the usage line accepts -x and takes the engine last (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8); a live run was not tested (not from Gregg's material: a note on later Linux changes, still to be confirmed). The command is now `dbslower -p PID -x /usr/sbin/mysqld -m 10 mysql`, reusing the mysqld path from the reference's uprobe.
- **bpftrace delete().** The one-liners use the `delete(@map[key])` form (BPF Performance Tools, ch. 5 bpftrace, 5.7.12). The newer stdlib takes map and key as separate arguments ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), docs/stdlib.md). bpftrace 0.20.2 on kernel 6.8 rejects that with 'delete() requires one argument (2 provided)', so this file keeps the one-argument form (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8).
