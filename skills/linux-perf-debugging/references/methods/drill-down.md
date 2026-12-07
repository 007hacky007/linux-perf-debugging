# Drill-Down Analysis

## When to load this file
Load this file once triage (problem statement, 60-second checklist, USE, workload characterization) has pointed at a resource, layer, process or time window. Use it to narrow that lead to a cause you can act on. Also load it in these cases:
- A metric is clearly abnormal and you do not know why.
- You must choose the next tracer, probe or map key.
- You need to clear or implicate a layer, for example to answer "is it really the disk?".
- You must decide whether to keep digging or stop.

## The method in one screen

1. Start at the highest-level metric that reflects pain, such as request latency, a fleet metric or a system-wide counter. (BPF Performance Tools, ch. 3 Performance Analysis, 3.2.2) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([How to Build Better Applications with DTrace, part 1](https://www.youtube.com/watch?v=rqmGVNNd0oM&t=255s), 00:04:15)
2. Split it into its next-level components: layers, processes, threads, CPUs, devices or code paths. (BPF Performance Tools, ch. 3 Performance Analysis, 3.2.2) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
3. Pick the largest component, the one with the strongest clue, or the most interesting one. (BPF Performance Tools, ch. 3 Performance Analysis, 3.2.2) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=2777s), 00:46:17)
4. Repeat until you reach a cause you can act on, not just a component you can blame. (BPF Performance Tools, ch. 3 Performance Analysis, 3.2.2)

- **Worked example (hypothetical).** A 100 ms request splits into 90 ms off-CPU. Of that, 89 ms is in the file system and 86 ms is in storage, so stopping there would blame the disks. Drilling further shows that 77 ms goes to access-timestamp updates on writes. Access timestamps are a mount option and can be disabled, which is better than concluding that faster disks are needed. (BPF Performance Tools, ch. 3 Performance Analysis, 3.2.2)
- **Ask why at each level, about five times.** A tool must answer each "why"; a guess does not count. In the book's example chain, a slow database led to paging, then to memory growth, then to an allocator that used too much, and finally to a fragmentation bug. (Systems Performance 2e, ch. 2 Methodologies, 2.5.12) ([Episode 065: 8,000,000 Mogofoo-ops](https://www.youtube.com/watch?v=69RMuhFl1n8&t=2685s), 00:44:45)
- **Choose the direction before drilling.** Drill-down does reach root causes, but it is slow and costly when it heads the wrong way. Let USE, a latency breakdown or elimination pick the direction first. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=2983s), 00:49:43) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=3433s), 00:57:13) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=838s), 00:13:58)
- **Other ways to pick the split.**
  - Time division splits an operation's time into its synchronous parts.
  - By-layer analysis measures latency at each layer.
  - Process of elimination picks tests that each clear about half of what remains, and records what was cleared. ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2017s), 00:33:37)
- **Fleet stages.** Distributed environments have three stages. Monitoring shows what broke and since when. Identification finds the host and the resource. Analysis uses profilers, tracers and source. (Systems Performance 2e, ch. 2 Methodologies, 2.5.12) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=2807s), 00:46:47)

## Step 0: before you drill

- Confirm the problem is real and visible as application latency or throughput. Identify the owning layer or team so the other teams can stand down. ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg)) ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=643s), 00:10:43)
- Check deploys and configuration changes around the time the problem began. Many issues end at this step, and a revert may be the whole fix. ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=1832s), 00:30:32) (Systems Performance 2e, ch. 1 Introduction, 1.7.1)
- In fleets, drill from region to application, then to ASG, then to instance. SSH to a host only at the end. ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=1795s), 00:29:55) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=1071s), 00:17:51) ([From Clouds to Roots: Performance Analysis at Netflix](https://www.brendangregg.com/blog/2014-09-27/from-clouds-to-roots.html))
- In Kubernetes, the same narrowing goes from Service to its label selector to a single pod. You can find a Service's pods through its selector or through the EndpointSlices labelled with its name (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- To map a hot host PID to its container, read /proc/PID/cgroup. The NSpid line of /proc/PID/status gives the in-container PID. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1176s), 00:19:36)
- Run the cheap counter tools first (see methods/60s-triage). Reaching for tracers before counters is an anti-method. ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=1928s), 00:32:08) ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=1010s), 00:16:50)
- Test cheap explanations before deep ones: file system fullness, the page cache hit ratio, and comparison with peer servers when no history exists. (Systems Performance 2e, ch. 1 Introduction, 1.11.1)
- Record negative findings, such as no retransmits, a clean dmesg or plenty of available memory. Turn positive findings into one to three leads, each with a follow-up tool. ([Linux Performance Analysis in 60s (video)](https://www.brendangregg.com/blog/2015-12-03/linux-perf-60s-video.html))
- Write down your questions before choosing tools. Sketch a functional diagram and mark only the components the slow operation passes through. ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2320s), 00:38:40) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=1516s), 00:25:16) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=64s), 00:01:04)
- Check what you can actually see. Inside a container, limited observability and permissions make analysis much slower, and some issues are impractical to analyze, so get host access. (Systems Performance 2e, ch. 16 Case Study, 16.1.2) ([Cloud Performance 8.6.4 File Systems & DTrace](https://www.youtube.com/watch?v=OxziB0s0-PY&t=248s), 00:04:08)
- Time-box the work to about a week. In Fast by Friday, elimination falls on Tuesday, profiling on Wednesday and latency drill-down on Thursday (see methods/fast-by-friday). ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1160s), 00:19:20) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=791s), 00:13:11)

```sh
# group 1
uptime
vmstat 1 5
mpstat -P ALL 1 5
iostat -xz 1 5
pidstat 1 5
cat /proc/pressure/cpu /proc/pressure/memory /proc/pressure/io
journalctl -k -p err
systemctl --failed
cat /proc/PID/cgroup
grep NSpid /proc/PID/status
# Kubernetes scope (lab check pending):
kubectl get endpointslices -l kubernetes.io/service-name=SERVICE -o wide
kubectl get pods -l SELECTOR -o wide
```

## Step 1: choose the first split

| Split | How to measure | Reading |
|---|---|---|
| On-CPU vs off-CPU | Compare a request's CPU time with its elapsed time | CPU close to elapsed: profile the code. CPU far below elapsed: do off-CPU analysis ([MySQL Query Latency with the DTrace pid Provider](https://www.brendangregg.com/blog/2011-03-14/mysql-query-latency-dtrace.html)) ([DTrace workshop](https://www.brendangregg.com/Slides/CS2006_dtrace_workshop_slides.pdf)) ([Breaking Down MySQL/Percona Query Latency With DTrace](https://www.brendangregg.com/Slides/Percona_DTrace.pdf)) |
| User vs system time | `mpstat`, `vmstat`, `pidstat -t` | Mostly sys: kernel stacks and tracing. Mostly usr: application profile ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=610s), 00:10:10) ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:03:29) |
| Average vs per-instance | Per-CPU, per-disk, per-interface views | One of 16 CPUs going from 0 to 100% moves the average only 6.25%, so look per device ([Utilization Heat Maps](https://www.brendangregg.com/HeatMaps/utilization.html)) (Systems Performance 2e, ch. 6 CPUs, 6.5.2) |
| Load vs architecture | Who is sending what, and how much, before blaming hardware | A dominant client or a bad I/O size is a load problem; fix it at the source ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=242s), 00:04:02) ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf)) |
| Top-down vs bottom-up | Start from the request, or from busy resources | Top-down keeps request context. Bottom-up is generic but gives false positives such as async write-back ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=2221s), 00:37:01) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=1913s), 00:31:53) |
| Thread state (TSA) | Rank each thread's time by state | Clear runnable or anonymous paging time above about 10% first, because it confounds the other states (see methods/tsa) ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |

- Use both directions. Profile stacks bottom-up from the busy resource, then confirm top-down with entry/return latency. Always state which view you are using. ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=3300s), 00:55:00) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=321s), 00:05:21)
- **Route by the dominant thread state.** If the whole system is slow, start with USE plus elimination. If one application is slow, start with TSA. Then follow the largest state: ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([Solaris Performance: Introduction](https://www.brendangregg.com/Slides/Sun2007_Solaris_Performance_Intro.pdf)) (BPF Performance Tools, ch. 13 Applications, 13.1.4) ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=197s), 00:03:17) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
  - Executing in user mode: take a CPU profile.
  - Executing in system mode: count syscalls and take kernel stacks.
  - Runnable: run `runqlat`, then check CPU saturation, cgroup throttling and steal.
  - Sleeping: take off-CPU stacks, then find the waker.
  - Lock: find the contended lock, then its holder.
  - Anonymous paging: check memory capacity and limits.
- For request-driven microservices, one community skill starts from rate, errors and duration per service (the RED method) before it drills into hosts (lab check pending). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))

## Step 2: the tracing ladder (cheap to expensive)

Work in this order: count, then add keys, then stacks, then distributions, then per-event output. Conflicts and changes describes a variant of this order. (Systems Performance 2e, appendix C bpftrace One-Liners) (BPF Performance Tools, ch. 4 BCC, 4.6) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=1522s), 00:25:22) ([Ubuntu Xenial bcc/BPF](https://www.brendangregg.com/blog/2016-06-14/ubuntu-xenial-bcc-bpf.html))

- **Take the smallest step that answers the next question.** Collect again while the symptom is live, scope to one PID or cgroup, take a short scoped profile, or read a latency dashboard that already exists. (BPF Performance Tools, ch. 15 Containers, 15.1.2) ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=2573s), 00:42:53) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))

1. Before you enable a wildcard, list the probes it will attach. Hundreds of probes attach slowly, so narrow the pattern rather than raising limits. (Systems Performance 2e, ch. 15 BPF, 15.2.4) (BPF Performance Tools, ch. 5 bpftrace, 5.7.5)
2. Count a whole family, such as `block:*`, `vfs_*` or `sys_enter_*`. Usually only a few probes fire. If the event is quiet, drop that hypothesis. (BPF Performance Tools, ch. 4 BCC, 4.5) ([DTrace workshop](https://www.brendangregg.com/Slides/CS2006_dtrace_workshop_slides.pdf)) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=1522s), 00:25:22)
3. Add keys: `comm`/`pid` first, then a field such as flags, size or return value. To measure volume, switch from `count()` to `sum()`. (BPF Performance Tools, ch. 5 bpftrace, 5.7.12) ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html)) (Systems Performance 2e, appendix C bpftrace One-Liners)
4. Ask why by keying on `kstack`/`ustack`. Most stacks repeat a few paths, so the counts converge quickly. (BPF Performance Tools, ch. 4 BCC, 4.6) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=1612s), 00:26:52) ([How to Build Better Applications with DTrace, part 1](https://www.youtube.com/watch?v=rqmGVNNd0oM&t=941s), 00:15:41)
5. Summarize arguments, return values and latency in the kernel with `hist()`/`lhist()` or `argdist`. (BPF Performance Tools, ch. 4 BCC, 4.8) (BPF Performance Tools, ch. 5 bpftrace, 5.7.12)
6. Emit per-event output only for rare events, or for slow events filtered by a threshold. (BPF Performance Tools, ch. 4 BCC, 4.7) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=1564s), 00:26:04)

- **Tool escalation.** Use canned single-purpose tools first. Next move to the multi-tools (funccount, stackcount, funclatency, argdist, trace), then to bpftrace. Write libbpf code only for products. (BPF Performance Tools, ch. 1 Introduction, 1.9) (BPF Performance Tools, ch. 4 BCC, 4.4.3) ([Linux eBPF Tracing Tools](https://www.brendangregg.com/ebpf.html)) ([Performance Wins with BPF: Getting Started](https://www.facebook.com/atscaleevents/videos/536868690830345), 00:15:15)
- **Event sources.** Prefer tracepoints, then USDT. Use kprobes or uprobes only to fill gaps, because kernel function names drift between versions. (Systems Performance 2e, ch. 7 Memory, 7.5.13) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.6) ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y&t=964s), 00:16:04)
- **Hot because slow, or hot because frequent?** A profile cannot tell you. Check the call rate with `funccount -i 1`; in the book's example the rate was over half a million calls per second. (BPF Performance Tools, ch. 6 CPUs, 6.3.12)
- **Profiles show functions, not objects.** To see which file, argument or request is involved, add context tracing such as statsnoop, USDT or uprobes. (BPF Performance Tools, ch. 6 CPUs, 6.1.3)
- **Two funccounts.** perf-tools (ftrace) and BCC both ship a `funccount`. The ftrace one starts and stops faster for hot kernel functions. (BPF Performance Tools, ch. 2 Technology Background, 2.7) (BPF Performance Tools, ch. 14 Kernel, 14.3.1)

```sh
# group 2
# Listing probes only; negligible overhead.
bpftrace -l 'kprobe:vfs_*'
bpftrace -lv tracepoint:block:block_rq_issue
tplist -v syscalls:sys_enter_read
```

```sh
# group 2
# Overhead: in-kernel counting costs roughly 0.1 us per event; negligible under
# ~1k events/s, measurable at ~10k/s. Every command is bounded to ~10 s.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
bpftrace -e 'tracepoint:block:* { @[probe] = count(); } interval:s:10 { exit(); }'
perf stat -e 'syscalls:sys_enter_*' -a -- sleep 5
funccount -d 10 'vfs_*'
funccount -i 1 -d 10 -p PID FUNC
bpftrace -e 'kprobe:FUNC { @[comm, pid] = count(); } interval:s:10 { exit(); }'
# Stacks cost ~340 ns (kernel) to ~650 ns (user) per event; check the rate first.
stackcount -P -D 10 FUNC
stackcount -f -P -D 10 FUNC > $D/out.folded
funclatency -d 10 FUNC
argdist -i 1 -n 10 -H 't:syscalls:sys_enter_read():int:args->count'
# Per-event output: rare events only, capped at 50 events.
timeout 10 trace -M 50 -K 'r::FUNC (retval < 0) "ret %d", retval'
rm -r "$D"
```

### Overhead budget for each step

Overhead is roughly the event rate times the per-event cost, divided by the CPU count. The rate matters most, because it varies over many orders of magnitude. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1) (BPF Performance Tools, ch. 2 Technology Background, 2.3.1)

| Event rate | Examples | Guidance |
|---|---|---|
| ≤ ~1k/s | exec, open, disk I/O, new TCP sessions | Negligible; per-event output is fine (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) |
| ~10k/s | VFS calls | Measurable; prefer in-kernel aggregation to per-event output (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) (BPF Performance Tools, ch. 5 bpftrace, 5.9) |
| 10k-100k/s | syscalls, packets | Significant per the 2019 book, though SP2e calls under 100k kprobe or tracepoint events/s low frequency; aggregate, filter by PID, keep runs short (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) (Systems Performance 2e, ch. 15 BPF, 15.2.5) |
| millions/s | malloc, lock events | Expensive; run for seconds only. malloc uprobes slowed one program ~4x (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) ([Memory Flame Graphs](https://www.brendangregg.com/FlameGraphs/memoryflamegraphs.html)) |
| all functions | general function tracing | Extreme; avoid (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) |

- Approximate per-event costs on Linux 4.15: kprobe or tracepoint 76-95 ns, kstack key 340 ns, ustack key 650 ns, printf 850 ns, uprobe 1.3 µs, uretprobe 1.9 µs. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.2)
- Even funccount on malloc/free can exceed 30% CPU. Count with a short run first, and keep hot uprobes behind a PID filter and an `exit()` timer. (BPF Performance Tools, ch. 4 BCC, 4.5) (BPF Performance Tools, appendix A bpftrace One-Liners)
- Ranked from highest to lowest overhead: strace, perf record, perf trace, perf stat, BPF, ftrace. Avoid strace on busy production hosts. ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html))
- Measure the tracer's cost against a control run, using the application's own metric. On saturated CPUs the cost shows as lost throughput; otherwise it shows as lost idle time. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.3) ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/dtracevstruss.html))
- **Without BPF:** use perf-tools `funccount`, `kprobe -s` and `funcgraph`, or ftrace hist triggers. They start faster for hot kernel functions (see environments/no-bpf-fallback and techniques/ftrace). (BPF Performance Tools, ch. 2 Technology Background, 2.7) (BPF Performance Tools, ch. 14 Kernel, 14.3.1) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=639s), 00:10:39)

```sh
# group 3
# Kernel stacks behind block inserts, aggregated in-kernel (~0.25 us/event, 2016 figure).
# Needs CONFIG_HIST_TRIGGERS. A non-zero "Dropped:" count means results are incomplete.
cd /sys/kernel/tracing
echo 'hist:key=stacktrace' > events/block/block_rq_insert/trigger
sleep 10
cat events/block/block_rq_insert/hist
# Rollback (always run):
echo '!hist:key=stacktrace' > events/block/block_rq_insert/trigger
```

## Step 3: drill-down paths by symptom

| Symptom | Drill sequence | Load next |
|---|---|---|
| "Storage is slow" | File system latency first, then block, then device (see Step 4) (BPF Performance Tools, ch. 9 Disk I/O, 9.1.3) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2433s), 00:40:33) | resources/disk-and-fs |
| High %usr | Profile, flame graph of the widest towers, search totals, IPC through PMCs, then `perf annotate` (BPF Performance Tools, ch. 6 CPUs, 6.1.3) ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html)) ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html)) | resources/cpu, techniques/flame-graphs |
| High %sys | `syscount -P`, then `argdist` histograms of arguments and return values, and `trace` for less-frequent calls; strace as a last resort (BPF Performance Tools, ch. 6 CPUs, 6.3.10) (BPF Performance Tools, ch. 6 CPUs, 6.3.11) | resources/kernel |
| One hot CPU | `mpstat -P ALL`, `pidstat -t`/`top -H`, `perf record -C CPU`; check `/proc/interrupts` ([Utilization Heat Maps](https://www.brendangregg.com/HeatMaps/utilization.html)) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=581s), 00:09:41) | resources/cpu |
| CPU-bound and slower, same flame graph as a good host | Clock rate (turbostat), IPC, TLB/cache stall breakdown, then map to a change (the KPTI case) ([CPU utilization is WRONG](https://www.youtube.com/watch?v=QkcBASKLyeU&t=128s), 00:02:08) ([CPU utilization is WRONG](https://www.youtube.com/watch?v=QkcBASKLyeU&t=213s), 00:03:33) | techniques/pmcs |
| Box busy but top does not add up | Process creation rate, `execsnoop`, follow PPID to the parent, size the children's CPU ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/lostcpu.html)) ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/dtracevstruss.html)) ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo&t=1060s), 00:17:40) | resources/cpu |
| Latency high, CPUs idle | Off-CPU stacks, then wakers (Step 6) ([Observability Matters: How DTrace Helped Twitter](https://www.brendangregg.com/Slides/OSCON2007_Observability_DTrace_Twitter.pdf)) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=2004s), 00:33:24) | methods/off-cpu |
| Syscall-heavy process | Count by type, size histograms, fd to path, read count per file, ustack on the hot call ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/smc.html)) | resources/kernel |
| Memory growth | Page-fault flame graph, brk/mmap stacks, then malloc/memleak for seconds only ([Memory Flame Graphs](https://www.brendangregg.com/FlameGraphs/memoryflamegraphs.html)) (Systems Performance 2e, ch. 7 Memory, 7.5.13) | resources/memory |
| Network | nstat retransmits, `ip -s link`, `ss -tiepm`, tcplife, tcpretrans; connect vs first-byte latency (Systems Performance 2e, ch. 10 Network, 10.5.1) (BPF Performance Tools, ch. 10 Networking, 10.1.1) | resources/network |
| Container | Host vs cgroup limits (throttling first), CPU flame graph, kernel tools with container keys (BPF Performance Tools, ch. 15 Containers, 15.1.3) ([Container Performance Analysis at DockerCon 2017](https://www.brendangregg.com/blog/2017-05-15/container-performance-analysis-dockercon-2017.html)) | environments/containers-cgroups |
| Odd failures or exits | `exitsnoop`, `opensnoop -x`, stacks at `signal_generate`, errno counts on failing returns ([Slack's Secret STDERR Messages](https://www.brendangregg.com/blog/2021-08-27/slack-crashes-secret-stderr.html)) (BPF Performance Tools, ch. 5 bpftrace, 5.14.4) | techniques/bcc-tools |

- A high syscall count does not mean high cost. In one case, java at about 300k syscalls/s used 1.6% system time on 48 CPUs. Check mode times first. (BPF Performance Tools, ch. 6 CPUs, 6.3.10)
- Network by elimination: a fast connect with a slow first byte points at the remote application. A slow connect points at the network or the remote kernel. (BPF Performance Tools, ch. 10 Networking, 10.1.1) ([CEC2006 DTrace TCP Provider Demo](https://www.brendangregg.com/DTrace/CEC2006_demo.html))
- **Read profiles by inclusive width.** A flat self-time list ranks leaves, and its first screen may cover only a few percent of samples. Use flame-graph search to total scattered functions. If the leaf cannot change (memcpy, a spin lock), walk down its ancestry to a caller you can fix or stop calling. ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html)) ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=195s), 00:03:15) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=886s), 00:14:46)
- **Profile the whole stack.** Do not filter to your own code first, because the cost may sit in libc, the JVM, the JIT or the kernel. ([Java Mixed-Mode Flame Graphs](https://www.youtube.com/watch?v=BHA65BqlqSk&t=100s), 00:01:40) ([How to Build Better Applications with DTrace, part 1](https://www.youtube.com/watch?v=rqmGVNNd0oM&t=1087s), 00:18:07)
- **Instruction level.** `perf annotate` needs debuginfo and precise sampling (`cycles:pp`); without them, skid misattributes samples. One community skill makes annotation mandatory once a function holds 20% or more of samples (lab check pending). ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo)) ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=266s), 00:04:26) ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))
- **Cache-line contention.** For suspected false sharing, `perf c2c` lists hot cache lines and the code that reads or writes each offset. Map those offsets to the struct definition (lab check pending). ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))

```sh
# group 2
# Overhead: syscount ~0.06% at 6k syscalls/s/CPU, ~30% at 3.2M/s/CPU; 10 s runs.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
syscount -P -d 10
perf record -o $D/perf.data -F 99 -a -g -- sleep 10
perf record -o $D/perf.data -C CPU -g -- sleep 10
bpftrace -e 'tracepoint:syscalls:sys_exit_read /args.ret < 0/ { @[-args.ret] = count(); } interval:s:10 { exit(); }'
timeout 10 execsnoop -t
rm -r "$D"
```

```sh
# group 2
# Overhead: precise sampling costs more than plain cycles sampling; 10 s runs.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -e cycles:pp -a -g -o $D/perf.pp.data -- sleep 10
perf annotate --stdio -i $D/perf.pp.data FUNC
# Cache-line contention (lab check pending); load/store sampling is heavier still.
perf c2c record -o $D/perf.c2c.data -a -- sleep 10
perf c2c report --stdio -i $D/perf.c2c.data
rm -r "$D"
```

## Step 4: locate latency by layer (storage, generalizable)

1. Measure first where the application waits: its own request, the syscall layer, or VFS/FS. That time includes FS locks, throttling and cache behaviour, all of which disk tools miss. ([File System Latency: part 1](https://www.brendangregg.com/blog/2011-05-11/file-system-latency-part-1.html)) ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o)) (BPF Performance Tools, ch. 9 Disk I/O, 9.1.3)
2. Run `ext4slower`/`xfsslower` with a threshold below the application's outliers. Empty output clears storage. In about 90% of the cases where customers blamed the disks, this showed nothing slow. ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1966s), 00:32:46) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=3024s), 00:50:24) ([Linux bcc ext4 Latency Tracing](https://www.brendangregg.com/blog/2016-10-06/linux-bcc-ext4dist-ext4slower.html))
3. If slow operations do appear, run a block tracer at the same time and read the two outputs together. ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=2115s), 00:35:15) ([DTracing the Cloud (part 2)](https://www.youtube.com/watch?v=xkDqe6rIMa0&t=1156s), 00:19:16)
4. Split disk time into parts: `biolatency` (device), `biolatency -Q` (adds OS queue time), and the driver-level tools. If driver latency matches block latency, the device is slow. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.1) (BPF Performance Tools, ch. 9 Disk I/O, 9.3.13)
5. For a multimodal distribution, find what separates the slow mode: flags (`-F`), disk (`-D`), size, randomness or code path. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.1) ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE))

| FS / app layer | Block / device | Meaning |
|---|---|---|
| Fast | Busy or slow | Async write-back or readahead that nobody waits on; not the app's problem ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2553s), 00:42:33) ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=574s), 00:09:34) |
| Slow | Matching slow mode | Device or driver; continue to controller, driver and SMART ([File System Latency: part 4](https://www.brendangregg.com/blog/2011-05-24/file-system-latency-part-4.html)) ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=2115s), 00:35:15) |
| Slow | Fast | FS locks, sync bursts, CPU or run queue; switch to off-CPU and scheduler tools ([Linux bcc ext4 Latency Tracing](https://www.brendangregg.com/blog/2016-10-06/linux-bcc-ext4dist-ext4slower.html)) ([File System Latency: part 3](https://www.brendangregg.com/blog/2011-05-18/file-system-latency-part-3.html)) |
| Slow | Many small I/Os | Metadata overhead ([DTracing the Cloud (part 2)](https://www.youtube.com/watch?v=xkDqe6rIMa0&t=1156s), 00:19:16) |
| µs mode absent at block | - | Served from cache (DRAM); storage is out of scope ([DRAM Latency](https://www.brendangregg.com/blog/2009-02-06/dram-latency.html)) ([File System Latency: part 3](https://www.brendangregg.com/blog/2011-05-18/file-system-latency-part-3.html)) |

- **General rule.** Take histograms or heat maps at several layers over the same interval. The lowest layer where a mode appears is where it originates. ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=3014s), 00:50:14) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
- **Workload vs device.** High await with a deep queue means the workload is the cause. High await with a queue of 1-2 and normal sizes means a slow device. Latencies ramping 10, 20, 30 ms mean the disk is draining a queue. ([Poor Disk Performance](https://www.brendangregg.com/blog/2021-05-09/poor-disk-performance.html))
- **Hidden members.** An md device can show zero await and util while its member disks are busy, so read the members instead. ([Performance Wins with BPF: Getting Started](https://www.youtube.com/watch?v=wyfhjr_ufag))
- **Same pattern for networking.** Descend through socket, TCP/UDP, IP, Ethernet and driver. The first layer that shows errors is where the fault is. ([The DTrace Book](https://www.youtube.com/watch?v=kmP-jqP2VHk&t=545s), 00:09:05)
- **Latency pairs.** Time an outer function and an inner candidate. If the times are about equal, drill into the inner one; if not, the time is elsewhere. ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=2517s), 00:41:57)
- **Kernel function_graph.** Follow the child that carries a delay marker, from `+` (over 10 µs) up to `$` (over 1 s). A costly `schedule()` child means the time was spent blocked. (Systems Performance 2e, ch. 14 Ftrace, 14.8)

```sh
# group 2
# Overhead: FS/block tracing is low at normal rates; run ext4dist first to learn the rate.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
ext4dist 10 1
timeout 10 ext4slower 10
biolatency -mD 10 1
biolatency -mQ 10 1
timeout 10 biosnoop -Q > $D/out.biosnoop
awk '$NF > 50' $D/out.biosnoop
stackcount -D 10 t:block:block_rq_insert
cachestat 1 10
rm -r "$D"
```

## Step 5: prove impact and size it

- **Attribute to requests.** Set a per-thread flag at request start. Sum component time and count only while the flag is set, and print both when the summed component time (for example, a query's file system latency) exceeds a threshold. This leaves out background threads. ([Breaking Down MySQL/Percona Query Latency with DTrace 5](https://www.youtube.com/watch?v=SftdlDkSP7o&t=626s), 00:10:26) ([File System Latency: part 3](https://www.brendangregg.com/blog/2011-05-18/file-system-latency-part-3.html)) (BPF Performance Tools, ch. 13 Applications, 13.1.4)
- **Share of request time.** FS share = 100 × blocking FS time / transaction time. Under about 5% rules storage out; about 90% means you should drill deeper into it. (Systems Performance 2e, ch. 8 File Systems, 8.5.2) (Systems Performance 2e, ch. 2 Methodologies, 2.5.6) ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=2068s), 00:34:28)
- **Bound the gain.** Removing 90% blocked time gives at most about 10x, and less if work overlaps. A flame-graph frame's width also caps its win: in one case 10% was visible and 3% was gained. ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=2486s), 00:41:26) ([TensorFlow Library Performance](https://www.brendangregg.com/blog/2022-04-09/tensorflow-library-performance.html)) ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo&t=1274s), 00:21:14)
- **Read time and count together.** A 538 ms query with 83 I/Os was just doing a lot of file system I/O. A 153 ms query that was entirely file system latency from a single I/O is an outlier, possibly caused by a file system lock. ([Breaking Down MySQL/Percona Query Latency with DTrace 5](https://www.youtube.com/watch?v=SftdlDkSP7o&t=693s), 00:11:33) ([File System Latency: part 3](https://www.brendangregg.com/blog/2011-05-18/file-system-latency-part-3.html))
- **Bound from bucket edges.** For example, 25 I/Os in the 4-16 ms buckets add up to roughly 170-340 ms, which cannot explain a 1 s query. ([File System Latency: part 3](https://www.brendangregg.com/blog/2011-05-18/file-system-latency-part-3.html))
- **perf report percentages are relative to the parent.** Multiply down the tree for the absolute share: 20.97% × 63.94% ≈ 13.4%. ([perf CPU Sampling](https://www.brendangregg.com/blog/2014-06-22/perf-cpu-sample.html))
- **CPU-load wait estimate.** Runnable threads wait about load/CPUs - 1 of the time, so a load of 85 on 48 CPUs gives roughly 4x potential. A finding of the right size still needs an explanation. (Systems Performance 2e, ch. 16 Case Study, 16.1.3)
- **Typical win sizes.** Kernel tuning gives about 2-20%, and kernel outliers and bugs give 2-200x. Removing unneeded application work gives the largest wins. ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=71s), 00:01:11) ([DTrace Intro](https://www.brendangregg.com/Slides/dtrace_topics_intro.pdf))

## Step 6: off-CPU and wakeup chains

1. Estimate the tracer's cost from the `cs` column of `vmstat 1`. Quantify off-CPU time cheaply as elapsed minus (user + sys). ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
2. Capture `offcputime --state 2` to drop involuntary-preemption noise, then make a flame graph from it. Width is total blocked time. (BPF Performance Tools, ch. 14 Kernel, 14.4.2) ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html))
3. Filter to frames that mark real request work, such as `do_command`. Idle pool threads dominate the totals, which can exceed wall time. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) (BPF Performance Tools, ch. 13 Applications, 13.2.5) ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html))
4. A stack that ends in a generic wait (pipe, futex, epoll, io_schedule) needs its waker, so use `wakeuptime` or `offwaketime`. (BPF Performance Tools, ch. 14 Kernel, 14.4.3) ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2224s), 00:37:04)
5. If the waker was itself blocked, repeat on it, including kernel threads. In one example, gzip waited on tar, and tar waited on XFS disk reads. (BPF Performance Tools, ch. 14 Kernel, 14.4.3) ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html))

- Off-CPU graphs alone solve about 40% of blocking issues, and off-wake graphs about 70%. Off-wake is usually as far as you need to go. ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html))
- Chains end at timers or interrupts. A kworker or IRQ waker is usually a proxy for the real source, so keep following it. ([Who is waking the waker? (Linux chain graph prototype)](https://www.brendangregg.com/blog/2016-02-05/ebpf-chaingraph-prototype.html)) ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=2697s), 00:44:57)
- Wakeup time excludes the run-queue delay after wakeup; measure that separately with `runqlat`. ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html)) ([Breaking Down MySQL/Percona Query Latency with DTrace 5](https://www.youtube.com/watch?v=SftdlDkSP7o&t=555s), 00:09:15)

```sh
# group 2
# Overhead: scheduler events fire often. ~6% throughput at 102k cs/s on 8 CPUs
# (Linux 4.15). Start short, filter by PID, keep runs at ~10 s.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
offcputime -K --state 2 -f 10 > $D/offcpu.folded
offcputime -df -p PID 10 > $D/offcpu.pid.folded
offwaketime -f -p PID 10 > $D/offwake.folded
wakeuptime -p PID 10
runqlat -p PID 10 1
cpudist -O -p PID 10 1
rm -r "$D"
```

## Step 7: unfamiliar code - find where to probe

- **Known-count method.** Drive a distinctive prime count of operations and wildcard-count the candidates. Keep the functions that fire N times or a clean multiple of N. In the ext4 example this cut 509 functions to about 15. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.3) ([DTrace BoF at LISA10](https://www.youtube.com/watch?v=zdDwYxdZM9M&t=1539s), 00:25:39) ([DTrace workshop](https://www.brendangregg.com/Slides/CS2006_dtrace_workshop_slides.pdf))
- **Kernel sequence.**
  1. Wildcard count.
  2. Check the rate against a known population.
  3. Filter for slow calls.
  4. Take stacks to see ancestry.
  5. Run a depth-limited funcgraph to see children.
  6. Finish with funclatency.

  ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=45s), 00:00:45) ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=106s), 00:01:46) ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g&t=263s), 00:04:23)
- **Inlined or missing functions.** If a function is missing from `/proc/kallsyms`, it was probably inlined. Probe source lines and locals with `perf probe -L`/`-V`. To find the function behind a kernel drop, search the running kernel's source for the log message. (BPF Performance Tools, ch. 4 BCC, 4.6.3) ([Kernel Line Tracing: Linux perf Rides the Rocket](https://www.brendangregg.com/blog/2014-09-11/perf-kernel-line-tracing.html))
- **Struct types.** Get them from BTF; fall back to headers. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **User space.** Check for USDT first (`tplist -p PID`), then use uprobes. On Go, uretprobes can crash the process, and goroutine migration breaks tid-keyed timing. ([Linux bcc/BPF Node.js USDT Tracing](https://www.brendangregg.com/blog/2016-10-12/linux-bcc-nodejs-usdt.html)) ([Golang bcc/BPF Function Tracing](https://www.brendangregg.com/blog/2017-01-31/golang-bcc-bpf-function-tracing.html))
- **Prove the source matters.** Before paying for patch downtime, trace the patched function to confirm that production actually hits it. ([Breaking Down MySQL/Percona Query Latency With DTrace](https://www.brendangregg.com/Slides/Percona_DTrace.pdf))

```sh
# group 2
# Listing and dry runs only; negligible overhead.
tplist -p PID
perf probe -nv FUNC
perf probe -L FUNC
perf probe -V FUNC:LINE
```

```sh
# group 2
# perf-tools (ftrace) variants; per-event kprobe -s only for functions under ~1k calls/s.
funccount -d 10 'tcp_*'
kprobe -s -d 5 'p:FUNC'
funcgraph -m 2 -d 5 FUNC
```

```sh
# group 3
perf probe --add FUNC
perf stat -e probe:FUNC -a -- sleep 10
# Rollback:
perf probe --del probe:FUNC
```

## Step 8: drill down in time

- A whole-window profile averages away short events: a 5 s burst in 15 minutes is under 1% of samples. ([Flame Scope](https://www.brendangregg.com/flamescope.html)) ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=193s), 00:03:13)
- Shorten intervals as you go deeper. In one case, one-minute disk averages of 80% hid one-second bursts to 100% with queueing. (Systems Performance 2e, ch. 1 Introduction, 1.11.1)
- FlameScope: capture timestamped 99 Hz samples and view them as a subsecond-offset heat map. Select a burst or gap and make a flame graph of only that range (see techniques/flame-graphs). ([Flame Scope](https://www.brendangregg.com/flamescope.html)) ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=1793s), 00:29:53)
- If all CPUs go idle at once, the cause is blocking, so use off-CPU tools. A single busy CPU in a gap is doing the work everyone else waits on. ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2506s), 00:41:46) ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=277s), 00:04:37)
- Re-slice a capture you already have before recording again. One trace can be filtered by device, direction or size to test each hypothesis in turn. ([perf Heat Maps](https://www.brendangregg.com/blog/2014-07-01/perf-heat-maps.html)) ([Linux iosnoop Latency Heat Maps](https://www.brendangregg.com/blog/2014-07-23/linux-iosnoop-latency-heat-maps.html))
- Latency order:
  1. Average.
  2. Per-event log.
  3. Histogram.
  4. Outliers by process, direction and size.
  5. Per-interval histograms.
  6. Heat map.

  ([Latency Heat Maps](https://www.brendangregg.com/HeatMaps/latency.html))
- Screening statistics: maxsigma ≥ 6 flags outliers and mvalue ≥ 2.4 flags multimodality. Confirm with a plot, and judge outliers against a domain threshold, such as 50 ms for disks. ([Frequency Trails: Outliers](https://www.brendangregg.com/FrequencyTrails/outliers.html)) ([Frequency Trails: Modes and Modality](https://www.brendangregg.com/FrequencyTrails/modes.html))

```sh
# group 2
# Overhead: 49-99 Hz sampling is low and bounded; perf.data grows with duration.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -F 49 -a -g -o $D/perf.data -- sleep 10
perf script -i $D/perf.data > $D/out.stacks
rm -r "$D"
```

## Step 9: verify the instrumentation

- Calibrate every new tool or script on a known workload and check that the totals match. One popular "disk" tool hooked `vfs_read` and overstated disk I/O about 500x. (BPF Performance Tools, ch. 8 File Systems, 8.1.3) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=1755s), 00:29:15) ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html))
- If a BPF tool prints nothing, count the same event with perf. If perf sees events, the tool is broken; if both read zero, the event is really absent. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.7)
- Output thinner than expected often means you traced one variant, such as `open` when the app calls `openat`. List and count every variant. (BPF Performance Tools, ch. 1 Introduction, 1.8) (BPF Performance Tools, ch. 8 File Systems, 8.4)
- If a predicate matches nothing, count by `comm` without it, because the real process name may differ. ([part 1 (part 2)](https://www.youtube.com/watch?v=mwL_WXeH2IU&t=642s), 00:10:42)
- Treat the data as incomplete when you see lost events, `Dropped:` counts, or one- or two-frame stacks with no origin frame. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.8) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.12) ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html))
- If symbols are missing, fix stacks and symbols first with frame pointers, debuginfo and perf maps. As a fallback, resolve raw addresses to source lines against debuginfo, for example with addr2line (lab check pending). ([Linux perf Examples](https://www.brendangregg.com/perf.html)) (BPF Performance Tools, ch. 2 Technology Background, 2.4) ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))
- Cross-check against an independent counter and physical limits. About 11-12 MB/s from one client is a 100 Mbit/s ceiling, so check `ethtool IFACE`. ([Networking Analytics Example](https://www.brendangregg.com/blog/2009-02-23/networking-analytics-example.html)) ([DRAM Latency](https://www.brendangregg.com/blog/2009-02-06/dram-latency.html))

```sh
# group 1
cat /sys/class/net/IFACE/speed
ethtool IFACE
ls -l /proc/PID/fd
```

```sh
# group 2
perf stat -e block:block_rq_insert,block:block_rq_issue -a -- sleep 10
```

To fix truncated stacks (see techniques/perf):

```sh
# group 3
sysctl kernel.perf_event_max_stack
sysctl -w kernel.perf_event_max_stack=1024
# Rollback: sysctl -w kernel.perf_event_max_stack=OLDVALUE (printed by the first line)
```

## Step 10: when to stop and how to hand off

- Stop when the causes found cover most of the problem. For a 3x CPU increase, a 12% cause is too small, while about 66% suffices. (Systems Performance 2e, ch. 2 Methodologies, 2.3.6)
- Stop when the expected return is below the cost of further analysis, unless the issue may be an early warning of something larger. (Systems Performance 2e, ch. 2 Methodologies, 2.3.6)
- Do not stop at the first finding. Fixing one cause can shift the bottleneck, so drill again after each fix. (BPF Performance Tools, ch. 3 Performance Analysis, 3.1.3) ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html))
- Re-measure with the same tool after the fix, and change one component at a time. ([DTracing vim Latency](https://www.brendangregg.com/blog/2006-11-04/dtracing-vim-latency.html)) ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html))
- Keep a running list of what is ruled in and ruled out, so a handoff states exactly where the drill-down stands (see reporting/reports). ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1089s), 00:18:09) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))
- If you must stop before finding the cause, name the measurement gap. Say which question no available tool can answer, and what access or tracer would close it. ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=430s), 00:07:10) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- Give the owner a quantified share, for example that 80% of transaction time is spent waiting on user-level locks. Findings without a size leave disputes open. ([DTrace Intro](https://www.brendangregg.com/Slides/dtrace_topics_intro.pdf)) ([Brendan Gregg on DTrace Part 3](https://www.youtube.com/watch?v=BEJHIugTq0A&t=243s), 00:04:03)
- A month-long investigation is a process failure; hold a retrospective. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=2023s), 00:33:43) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=1029s), 00:17:09)
- Agent drill-down: start from the dashboard that shows the regression. Check first for an existing incident or investigator, then propose a severity and summary. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=917s), 00:15:17)

## Traps

| Trap | Do instead |
|---|---|
| Ruling out a resource from averages (iostat looked light; biosnoop revealed runaway Perl jobs) | Attribute per event and per process before moving on ([Performance Wins with BPF: Getting Started](https://www.facebook.com/atscaleevents/videos/536868690830345), 00:06:19) ([Performance Wins with BPF: Getting Started](https://www.youtube.com/watch?v=wyfhjr_ufag&t=207s), 00:03:27) |
| Reading disk %busy or await as application latency | Confirm synchronous blocking with FS latency or off-CPU stacks (Systems Performance 2e, ch. 1 Introduction, 1.11.1) ([File System Latency: part 1](https://www.brendangregg.com/blog/2011-05-11/file-system-latency-part-1.html)) |
| Trusting the PID on block completion, softirq or packet events | Attribute at the syscall layer, at `block_rq_insert`, or with issue-time stacks; kworker writers mean write-back (BPF Performance Tools, ch. 9 Disk I/O, 9.3.3) (Systems Performance 2e, ch. 9 Disks, 9.6.5) ([iosnoop For Linux](https://www.brendangregg.com/blog/2014-07-16/iosnoop-for-linux.html)) |
| Treating frequency as cost (memcpy, syscall counts) | Prove cost with elapsed and on-CPU timing ([Observability Matters: How DTrace Helped Twitter](https://www.brendangregg.com/Slides/OSCON2007_Observability_DTrace_Twitter.pdf)) ([DTrace workshop](https://www.brendangregg.com/Slides/CS2006_dtrace_workshop_slides.pdf)) |
| Reading stack counts at `sched_switch` as blocked time | Counts show which paths block, not for how long; use offcputime for durations (Systems Performance 2e, appendix C bpftrace One-Liners) |
| Reading `strace -c` totals as wall time | Add `-w`; elapsed time includes sleeping, as in poll/select ([DTracing vim Latency](https://www.brendangregg.com/blog/2006-11-04/dtracing-vim-latency.html)) ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/prstatvstop.html)) |
| Taking the delta between printed events as duration | Compute latency from entry/return pairs ([Colortrace](https://www.brendangregg.com/blog/2007-01-29/colortrace.html)) ([DTraceToolkit ver 0.99](https://www.brendangregg.com/blog/2007-10-05/dtracetoolkit-099.html)) |
| Summing inclusive times across functions | In one case 3 s of real time summed to 9 s; read inclusive and exclusive time together ([DTraceToolkit ver 0.99](https://www.brendangregg.com/blog/2007-10-05/dtracetoolkit-099.html)) |
| Inflated I/O time on saturated CPUs | Check run-queue latency before blaming the FS ([File System Latency: part 3](https://www.brendangregg.com/blog/2011-05-18/file-system-latency-part-3.html)) ([Breaking Down MySQL/Percona Query Latency with DTrace 5](https://www.youtube.com/watch?v=SftdlDkSP7o&t=555s), 00:09:15) |
| Stale kprobe-based one-liners after kernel upgrades | Check with `bpftrace -l`, prefer tracepoints, re-validate tools (Systems Performance 2e, appendix C bpftrace One-Liners) ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html)) |
| Drilling on broken stacks | Fix frame pointers or JIT maps first; missing frames do not mean cheap code ([Linux perf Examples](https://www.brendangregg.com/perf.html)) (BPF Performance Tools, ch. 2 Technology Background, 2.4) |
| Killing the outlier instance | Root-cause it; it may be an early warning of a fleet issue ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=1503s), 00:25:03) ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=1271s), 00:21:11) |
| Streetlight or blame-someone-else | Bring evidence from a structured drill-down to a named function and condition ([USENIX LISA 2012: Performance Analysis Methodology](https://www.brendangregg.com/blog/2012-12-13/usenix-lisa-2012-performance-analysis-methodology.html)) ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf)) |
| One monolithic trace-everything tool | Use small single-layer summarizing tools; per-packet tcpsnoop broke on 7 kernel updates (BPF Performance Tools, ch. 10 Networking, 10.3.15) (BPF Performance Tools, ch. 3 Performance Analysis, 3.1.1) |
| Feedback loops (tracing your own SSH session or output file) | Exclude the tracer's PID; write output elsewhere (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.11) (Systems Performance 2e, ch. 13 perf, 13.2) |
| Trusting claims over counters ("we don't use ZFS") | Check lifetime counters and keep contradicting evidence ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html)) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=466s), 00:07:46) |
| Attaching after a process has already blocked | Start reproducible workloads under the tracer ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html)) |
| Stopping at the flame graph for CPU-bound work | Check clock rate and IPC; %CPU includes stall cycles ([CPU utilization is WRONG](https://www.youtube.com/watch?v=QkcBASKLyeU&t=128s), 00:02:08) ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html)) |

## Conflicts and changes

- **Tracefs path.** The 2016 hist-trigger post used /sys/kernel/debug/tracing. The 2020 book says tracefs should be mounted on /sys/kernel/tracing, though its examples still use /sys/kernel/debug/tracing because that path was in widespread use. This file uses /sys/kernel/tracing. ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html)) (Systems Performance 2e, ch. 14 Ftrace, 14.2)
- **Per-event affordability thresholds.** The sources give different numbers:
  - Per-event stacks only well under about 1k/s (2016 blog; 2020 book for ftrace). ([Linux eBPF Stack Trace Hack](https://www.brendangregg.com/blog/2016-01-18/ebpf-stack-trace-hack.html)) (Systems Performance 2e, ch. 14 Ftrace, 14.4)
  - Frequently firing probes add overhead, so prefer less-frequent events (2019 book). (BPF Performance Tools, ch. 5 bpftrace, 5.9)
  - Below about 100k/s counts as low frequency for kprobes (2020 book). (Systems Performance 2e, ch. 15 BPF, 15.2.5)

  These describe different actions rather than contradicting each other. This file uses the 2019 rate classes. ([Linux eBPF Stack Trace Hack](https://www.brendangregg.com/blog/2016-01-18/ebpf-stack-trace-hack.html)) (Systems Performance 2e, ch. 14 Ftrace, 14.4) (BPF Performance Tools, ch. 5 bpftrace, 5.9) (Systems Performance 2e, ch. 15 BPF, 15.2.5) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1)
- **Ladder order.** The 2014 talk's drill-down ladder runs: is it called, a frequency count, flags, a size histogram, a latency histogram, then event-by-event dumps, and it does not put stacks in that ladder. ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=1522s), 00:25:22) The 2019 book puts stacks before argument and latency summaries. This file follows the book, but choose by the question: stacks answer why, and histograms answer how much. (BPF Performance Tools, ch. 4 BCC, 4.6) (BPF Performance Tools, ch. 4 BCC, 4.8)
- **Storage starting layer.** The 2019 book starts at the file system. The 2016 checklists first check that disk I/O exists (iostat, then vmstat and df -h) and then measure file system latency (ext4slower) before block latency (bioslower). The 2021 getting-started talk walks up from the block tools. This file keeps the book's version, because the FS layer decides application pain. Starting at the block layer is acceptable only when the disk is already suspected. (BPF Performance Tools, ch. 9 Disk I/O, 9.1.3) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2433s), 00:40:33) ([Performance Wins with BPF: Getting Started](https://www.facebook.com/atscaleevents/videos/536868690830345), 00:09:45)
- **Win sizes.** The sources give different ranges:
  - The 2013 talk puts the gain from removing unneeded application work at up to about 2000x. ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=71s), 00:01:11)
  - Legacy (DTrace): the DTrace intro gives 2-20x for removed work and 5-10% for latency tuning. ([DTrace Intro](https://www.brendangregg.com/Slides/dtrace_topics_intro.pdf))
  - Legacy (DTrace): a DTrace interview says gains are often around 5%.

  These ranges are anecdotal, so this file gives no single number for application wins. ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=71s), 00:01:11) ([DTrace Intro](https://www.brendangregg.com/Slides/dtrace_topics_intro.pdf)) ([Brendan Gregg on DTrace Part 3](https://www.youtube.com/watch?v=BEJHIugTq0A&t=15s), 00:00:15)
- **tcp_drop removed.** The 2018 post traced `tcp_drop()`. ([Linux bcc/eBPF tcpdrop](https://www.brendangregg.com/blog/2018-05-31/linux-tcpdrop.html)) On kernel 6.8 no `tcp_drop*` kprobe is listed, `kprobe:kfree_skb_reason` exists, and the `skb:kfree_skb` tracepoint has a reason field, so this file uses that tracepoint. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) The replacement happened around 5.17-6.0. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Kprobe names drift.** On 6.8 `do_sys_openat2` exists and `do_sys_open` still exists, syscall kprobes are arch-prefixed (`__x64_sys_read` is listed, `sys_read` is not), and `__vfs_read` is gone. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Page functions moved to folios. (not from Gregg's material: a note on later Linux changes, still to be confirmed) The 2019 book's one-liners may need updates, so this file prefers tracepoints.
- **Tool drift.** cachestat changed after the folio rework, and biolatency's `blk_account_io` kprobes changed too. Tools from the 2016 era need re-validation, so this file says to re-check them after upgrades. ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html)) ([CacheKit](https://www.brendangregg.com/cachekit.html)) ([Ubuntu Xenial bcc/BPF](https://www.brendangregg.com/blog/2016-06-14/ubuntu-xenial-bcc-bpf.html))
- **Stack tooling.** The 2016 stackcount was kernel-only, x86_64-only and capped at 10 frames. Native BPF stacks arrived around Linux 4.6. This file uses modern `stackcount`, `trace -K/-U` and `kstack`/`ustack`. ([Linux eBPF Stack Trace Hack](https://www.brendangregg.com/blog/2016-01-18/ebpf-stack-trace-hack.html)) (BPF Performance Tools, ch. 4 BCC, 4.6)
- **offcputime `--state 2`.** The 2019 book gives the task-state numbering (0 running, 1 interruptible, 2 uninterruptible) and uses `--state 2`. This file keeps the flag but says to confirm the value on the running kernel. (BPF Performance Tools, ch. 14 Kernel, 14.4.2) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
- **Probe type.** Where BTF exists, newer bpftrace favours fentry/fexit over the 2019 book's kprobes. This file keeps the kprobe examples and notes the change. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Method name.** The 2017 talks called the method "latency analysis"; the undated website now calls it "time division". This file uses the drill-down form of both. ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=2572s), 00:42:52) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
- **Custom tool tier.** The 2019 book suggests porting mature tools to BCC, while the 2021 talk reserves libbpf/C for products. This file uses the 2021 advice. (BPF Performance Tools, ch. 4 BCC, 4.10) ([Performance Wins with BPF: Getting Started](https://www.facebook.com/atscaleevents/videos/536868690830345), 00:15:39)
- **USDT availability.** The 2010 talks call application USDT providers "the easiest", but they are step three of a four-step strategy: canned tools and application familiarization come first, and application internals come last. ([part 1 (part 2)](https://www.youtube.com/watch?v=mwL_WXeH2IU&t=1162s), 00:19:22) MySQL 8.0 later removed its probes, so this file says to check with `tplist` and fall back to uprobes. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Per-instance GUI step.** The 2017 talks named Netflix Vector for this step. ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=1164s), 00:19:24) ([Performance Analysis Superpowers with Linux BPF](https://www.brendangregg.com/Slides/OSS2017_BPF_superpowers.pdf)) Vector has since been retired, so this file describes the step in general terms. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **PMCs on cloud.** The 2017 posts described limited EC2 PMCs, and the 2021 talk said hypervisors often hide PEBS. Some instance types now expose them, so this file says to verify. ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=266s), 00:04:26)
- **Frame pointers and glibc.** The 2019 book says to rebuild with frame pointers. (BPF Performance Tools, ch. 2 Technology Background, 2.4) Fedora 38+ and Ubuntu 24.04 now build with them by default, and since glibc 2.34, pthread functions live in libc.so.6. This file notes both. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **perf_event_max_stack.** The 2016-2017 posts say the limit has been tunable since 4.8 and had an old default of 127. This file gives the sysctl with a rollback. ([Java Warmup](https://www.brendangregg.com/blog/2016-09-28/java-warmup.html)) ([Java Package Flame Graph](https://www.brendangregg.com/blog/2017-06-30/package-flame-graph.html))
- **Lock tracepoints.** Newer kernels add `lock:contention_begin`/`end` for `perf lock contention`, and mmap_lock tracepoints exist from 5.10. Both postdate the older lock advice, so check them on the current kernel. (BPF Performance Tools, ch. 14 Kernel, 14.4.6) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **bpftrace tracepoint argument syntax.** The Step 3 errno one-liner for failing returns read tracepoint fields as `args->ret` (BPF Performance Tools, ch. 5 bpftrace, 5.14.4). Current bpftrace documents tracepoint arguments as an `args` record whose fields are accessed with a dot, as in `args.filename` ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), docs/language.md). The one-liner now uses `args.ret`. The `argdist` specifier keeps `args->count`, because that is BCC syntax, not bpftrace. ([iovisor/bcc](https://github.com/iovisor/bcc), man/man8/argdist.8)
