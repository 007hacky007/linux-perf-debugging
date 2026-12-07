# Problem Statement

## When to load this file
Load this file as soon as a new performance issue comes in, before you log in anywhere or run a single tool. Common triggers are a ticket or chat message reporting that something is "slow", "suddenly worse", "CPU is high", "disks are slow", "the network drops packets" or "memory leak". Also load it when the reporter arrives with their own diagnosis, when a war room has no agreed owner, or when the symptom is given as a metric such as IOPS or utilization rather than as latency or run time.

## Where it fits

- Frame the problem before you touch the system. This can usually be done over the phone or from the ticket text, and sometimes the answers settle the issue on their own. (Systems Performance 2e, ch. 2 Methodologies, 2.5.5) ([USENIX LISA 2012: Performance Analysis Methodology](https://www.brendangregg.com/blog/2012-12-13/usenix-lisa-2012-performance-analysis-methodology.html)) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY&t=873s), 00:14:33) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=460s), 00:07:40) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1143s), 00:19:03) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=651s), 00:10:51)
- The current default sequence after this step is workload characterization, USE, CPU profile, off-CPU analysis and time division (see methods/workload-characterization, methods/use). ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
- In Fast by Friday this is the opening Monday task. Static tuning and a check for simple load growth also happen that day (see methods/fast-by-friday, methods/static-tuning). ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=885s), 00:14:45) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=675s), 00:11:15) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1209s), 00:20:09)
- The step is quick and settles one class of issues, but its reach is narrow. When the problem is framed, move on to USE or workload characterization. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=2017s), 00:33:37)
- The questions should decide which tools you run. Moving from problem statement to USE and then to workload characterization keeps you out of the streetlight anti-method (see methods/anti-methods). ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=2003s), 00:33:23)
- Running tools is easy. Knowing what to ask is the hard part. ([Solving Problems with DTrace on Any Platform](https://www.youtube.com/watch?v=7mjG3UXCZxQ&t=664s), 00:11:04)

## Step 1: Frame the incident (first minutes)

Go through these in order. Then put the answers at the top of the ticket and in the incident channel. ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=1013s), 00:16:53)

1. **Timestamp.** Record when it started before anything else, because every later piece of evidence is compared against that time. ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=932s), 00:15:32)
2. **Impact.** Size the drop in the business metric. A 10% dip and a 50% dip are different incidents. ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=932s), 00:15:32)
3. **Scope.** Establish whether one region or every region is hit, and which device or client types are affected. ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=932s), 00:15:32)
4. **Second signal.** Look for an independent confirmation, such as more support calls, so you do not chase a monitoring artifact. ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=977s), 00:16:17)
5. **External factors.** Consider:
   - big sporting events, power or ISP outages, storms and holidays;
   - vendor firmware rollouts and your own chaos exercises.

   Social media reflects what users are going through. ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=3231s), 00:53:51)
6. **Prove it is real.** When several teams are involved, first show evidence that a genuine issue exists. In the Riak case the evidence ran from growing memory to paging to poor performance. ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg)) ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=643s), 00:10:43)
7. **Find the owner.** Work out which layer or team is responsible (app, runtime, allocator or OS) so the other teams can leave the war room. ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg)) ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=643s), 00:10:43)
8. **Only then dig deeper.** Without trustworthy metrics, the work gets stuck at proving the issue or at locating its owner. ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg))
9. **Begin at the customer.** Start from the application and measure what users experience, such as query latency. Plenty of tickets prove not to be real problems. ([Solving Problems with DTrace on Any Platform](https://www.youtube.com/watch?v=7mjG3UXCZxQ&t=694s), 00:11:34)

### Before an agent touches a host

- If the request already carries collected output or a data bundle, analyze that first. Hold off on asking for access or collecting again until you have done so (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- If it is unclear which service, process or host is affected, put one short question to the reporter and wait for the reply. Do not sweep other clusters or unrelated hosts meanwhile (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab)) ([SiyuanSun0736/perf_skill](https://github.com/SiyuanSun0736/perf_skill))
- Find out whether the host is production, and agree on a time window before running anything beyond plain read-only checks (lab check pending). ([simple-tec/linux-performance-annlysis-skill](https://github.com/simple-tec/linux-performance-annlysis-skill))
- If all you have is a process name, map it to PIDs with the commands below. Return to the reporter only when several live matches are left (lab check pending). ([SiyuanSun0736/perf_skill](https://github.com/SiyuanSun0736/perf_skill))

```sh
# group 2
# expected overhead: negligible, one snapshot of the process table; each command is capped at 10 s
timeout 10 pgrep -ax NAME
timeout 10 ps -C NAME -o pid,cmd
```

## Step 2: Ask the six questions

Ask all six and write the replies into the ticket. The books, the methodology page and most talks give the same list; one keynote names only some of the questions and then says "and so on". (Systems Performance 2e, ch. 2 Methodologies, 2.5.5) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([USENIX LISA 2012: Performance Analysis Methodology](https://www.brendangregg.com/blog/2012-12-13/usenix-lisa-2012-performance-analysis-methodology.html)) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=1662s), 00:27:42) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=1543s), 00:25:43) ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY&t=873s), 00:14:33) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=1324s), 00:22:04) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=649s), 00:10:49) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=651s), 00:10:51) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1143s), 00:19:03)

| # | Question | What it catches | What to do with the answer |
|---|---|---|---|
| Q1 | What evidence shows there is a performance problem? | Non-problems, such as a counter that only looks big or a metric the reporter has misread. | If latency or run time seen by users is unchanged, there may be nothing to fix. Say so, then downgrade or close the ticket. (Systems Performance 2e, ch. 2 Methodologies, 2.5.5) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=885s), 00:14:45) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=675s), 00:11:15) |
| Q2 | Did this system ever perform well? | Distinguishes a regression from a design or sizing that was weak from the start. Reporters often omit that it has always been slow. | If it was never good, handle it as capacity or design. Go to static tuning and sizing checks rather than hunting for a change. (Systems Performance 2e, ch. 2 Methodologies, 2.5.5) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=1543s), 00:25:43) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=1324s), 00:22:04) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=885s), 00:14:45) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=706s), 00:11:46) |
| Q3 | What changed recently in software, hardware or load? | Deploys, config pushes and base OS image updates, plus load shifts such as news or social media surges, new users or launches. | Line up the start time with the central change log or push map. Many incidents end with a rollback. (Systems Performance 2e, ch. 2 Methodologies, 2.5.5) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=1543s), 00:25:43) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=1856s), 00:30:56) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=1715s), 00:28:35) ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html)) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1143s), 00:19:03) |
| Q4 | Can the problem be stated as latency or run time? | Sets priority (10% slower is not 10x slower) and supplies the number that later confirms the fix. | If it cannot yet be stated that way, quantify it before doing any analysis (Step 4). (Systems Performance 2e, ch. 2 Methodologies, 2.5.5) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=1895s), 00:31:35) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1209s), 00:20:09) |
| Q5 | Are other people or applications affected, or just the reporter? | Tells shared causes apart from local ones. | When everything is slow, check shared infrastructure first: power, network, office Wi-Fi, DNS or shared storage. (Systems Performance 2e, ch. 2 Methodologies, 2.5.5) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=1914s), 00:31:54) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=760s), 00:12:40) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=757s), 00:12:37) |
| Q6 | What is the environment: software, hardware, versions, configuration, topology? | Poorly matched configs: double-parity RAID across six disks for a workload it fits badly, an instance too small for the work, or old versions with known, already-fixed bugs. | Review the configuration now rather than after hours of latency work. Search the project or vendor bug tracker for "performance". (Systems Performance 2e, ch. 2 Methodologies, 2.5.5) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=1649s), 00:27:29) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=1485s), 00:24:45) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=1942s), 00:32:22) (BPF Performance Tools, ch. 3 Performance Analysis, 3.1.3) |

- For containers or VMs, add the CPU and memory limits or quotas to the Q6 answer. A workload held back by a limit can look like a slow host (lab check pending). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))

### When the reported symptom is a metric, not a latency

- Do not take IOPS, throughput or "CPU is high" as the problem. Ask how users are affected. ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=1452s), 00:24:12) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=746s), 00:12:26) (Systems Performance 2e, ch. 1 Introduction, 1.6) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=1720s), 00:28:40)
- Heavy asynchronous I/O can run without any slowness that users would notice. ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=1459s), 00:24:19) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=1122s), 00:18:42) (Systems Performance 2e, ch. 1 Introduction, 1.11.1) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=1732s), 00:28:52)
- A small number of large I/Os can do more harm than many small ones. (Systems Performance 2e, ch. 1 Introduction, 1.6) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=1787s), 00:29:47)
- "1000 IOPS" alone frames nothing. Request the baseline, the latency, the read/write split and the I/O sizes. ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=1278s), 00:21:18) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=545s), 00:09:05) (Systems Performance 2e, ch. 1 Introduction, 1.6) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=1720s), 00:28:40)
- Exact resource figures such as disk await or run-queue length are no substitute for the user-facing latency or run time that Q4 requires. Keep them for the USE pass. (Systems Performance 2e, ch. 2 Methodologies, 2.5.5) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) (Systems Performance 2e, ch. 1 Introduction, 1.6)
- A high load average or one error line does not on its own establish a cause. Log it as an observation still to be tested (lab check pending). ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))

### Extra questions when a component is already blamed

- Ask how it was measured, how long it has been going on, and why that component came under suspicion. "Slow disks" is frequently a guess, so check the other resources as well. (Systems Performance 2e, ch. 1 Introduction, 1.11.1)
- Handle the reporter's diagnosis as a hypothesis to test, not as a settled finding. ([Solving Problems with DTrace on Any Platform](https://www.youtube.com/watch?v=7mjG3UXCZxQ&t=899s), 00:14:59)
- Ask which tools they used and how they read the results. This helps push back on claims that blame another team's component. (Systems Performance 2e, ch. 2 Methodologies, 2.5.3) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=1264s), 00:21:04)
- Find what distinguishes good cases from bad ones. If big files are slow and small ones fast, compare that size boundary with RAM and the page cache size. ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html))
- A steep drop-off near the cache size points to a cache that is too small for the working set. ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html))
- Describe the symptom against an expectation, for example 736 MB/s now compared with roughly 1.1 GB/s before. ([Networking Analytics Example](https://www.brendangregg.com/blog/2009-02-23/networking-analytics-example.html))
- Before going deeper, confirm the basic workload assumptions, such as the operation type and whether every client is still running. ([Networking Analytics Example](https://www.brendangregg.com/blog/2009-02-23/networking-analytics-example.html))
- Describe the symptom exactly, for example short latency spikes about every 15 minutes, and compare it with other metrics. ([FlameScope Origin](https://www.brendangregg.com/blog/2018-12-15/flamescope-origin.html))
- CPU edging up while completed requests stay level points to periodic internal work rather than added demand. ([FlameScope Origin](https://www.brendangregg.com/blog/2018-12-15/flamescope-origin.html))
- For "memory leak", ask what the reporter means. A true leak is memory lost with no remaining references. Such reports are generally the application growing its memory use instead. ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=521s), 00:08:41)
- Each of those memory cases has a different owner and a different fix, so decide early which one you face. ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=521s), 00:08:41)
- Before measuring, speak with the owning team. Ask what the application is, where it runs, what was changed, and what difference they measured (for example 3-4 s dropping to 1 s). (Systems Performance 2e, ch. 16 Case Study, 16.1.1)
- For an improvement no one can explain, ask whether it will last or rests on something temporary. Write down your starting hypotheses so each can be confirmed or ruled out. (Systems Performance 2e, ch. 16 Case Study, 16.1.1)

## Step 3: Read-only checks that back the answers

These inexpensive reads support Q2 (since boot versus now), Q1 (is it still occurring) and Q6 (environment). ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=649s), 00:10:49) (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.1) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=747s), 00:12:27)

```sh
# group 1
uptime
vmstat 1 5
iostat -xz 1 3
uname -a
cat /proc/cmdline
lscpu
lsblk -d -o NAME,ROTA,MODEL
df -h
journalctl -k -n 100
```

| Check | Feeds | What to look for |
|---|---|---|
| First `vmstat` line and first `iostat` report versus later intervals | Q2 | The first output summarizes everything since boot. If the live intervals look the same, the condition is long-standing rather than a sudden regression. ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=649s), 00:10:49) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=651s), 00:10:51) |
| `uptime` load averages | Q1, timing | A 15-minute load far above the 1-minute load suggests the event has passed or traffic was already shifted elsewhere. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.1) (Systems Performance 2e, ch. 16 Case Study, 16.1.3) |
| `uname`, `/proc/cmdline`, `lscpu` | Q6 | Kernel version, boot parameters and CPU model. Compare old versions with known performance bugs that were later fixed. ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=969s), 00:16:09) (BPF Performance Tools, ch. 3 Performance Analysis, 3.1.3) |
| `lsblk` ROTA column | Q6 | ROTA=1 means a rotational disk and 0 an SSD. Reporters often get the disk type wrong. ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=831s), 00:13:51) |
| `journalctl -k` | Q3, Q6 | Recent kernel warnings or errors that coincide with the start time. ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=969s), 00:16:09) |

Sample `uptime` output showing the "already over" pattern, where the 1-minute load sits far below the 15-minute value: (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.1)

```text
 14:02:11 up 41 days,  3:10,  2 users,  load average: 1.12, 6.80, 18.45
```

For Q3, review package history, deploy logs, config diffs and the central change or push log. ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=1715s), 00:28:35)

If the load has disappeared by the time you log in, keep the problem statement as the frame and run static checks on the quiet system (see methods/static-tuning). ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=2859s), 00:47:39)

## Step 4: Set a measurable goal

1. **Pick the goal before looking at metrics.** It is either lower user latency or lower running cost. Without a goal, BPF tools make it easy to spend hours on numbers that do not matter. (BPF Performance Tools, ch. 3 Performance Analysis, 3.1.1) (Systems Performance 2e, ch. 1 Introduction, 1.1)
2. **Make it measurable** so you know when you are done or how much is left. Latency, rate, throughput, utilization and price/performance are all usable. (BPF Performance Tools, ch. 3 Performance Analysis, 3.1.1)
3. **Attach a target.** A figure like 1 ms disk latency has no meaning until it is set against a goal, such as a mean response time or a share of requests below a limit. (Systems Performance 2e, ch. 1 Introduction, 1.5.1)
4. **Say which latency.** Keep connection latency and request latency apart, since in networking the word often refers only to connection setup. (Systems Performance 2e, ch. 1 Introduction, 1.6) (Systems Performance 2e, ch. 2 Methodologies, 2.3.1) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=3002s), 00:50:02)
5. **Latency goal, next move.** Split request time into on-CPU time, time blocked on resources, and time waiting for a CPU (see methods/latency, methods/off-cpu). (BPF Performance Tools, ch. 3 Performance Analysis, 3.1.1)
6. **Cost goal, next move.** Summarize resource usage rather than timing individual responses (see methods/workload-characterization). (BPF Performance Tools, ch. 3 Performance Analysis, 3.1.1)
7. **No target available.** Ask the owner to supply one. If none arrives, note the gap and give a descriptive before and after comparison rather than making up a pass threshold (lab check pending). (Systems Performance 2e, ch. 1 Introduction, 1.5.1) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))

| Goal type | Example target |
|---|---|
| Latency | Mean of 5 ms, p95 no higher than 100 ms, and no request above 1 s. (Systems Performance 2e, ch. 5 Applications, 5.1.1) |
| Throughput or efficiency | N req/s on a server of a stated size, or disk utilization below 50% while handling N req/s. (Systems Performance 2e, ch. 5 Applications, 5.1.1) |
| Cloud with mixed instance sizes | Throughput per unit of the constraining resource, such as req/s per CPU, with the operation mix stated. (Systems Performance 2e, ch. 5 Applications, 5.1.1) |
| User satisfaction | Apdex = (satisfied + 0.5 x tolerable) / total, which yields a score from 0 to 1. (Systems Performance 2e, ch. 5 Applications, 5.1.1) |

Hold a known, quantified problem (for example 150 ms mean latency) before turning to advanced tools such as PMCs. Use them to explain that problem rather than to wander (see techniques/pmcs). ([AMD64 PICs, CPI](https://www.brendangregg.com/blog/2007-02-27/amd64-pics.html))

## Step 5: Quantify and rank issues

- Expect several issues at once. Measure the workload effect of each, estimate its possible speedup, and fix the biggest one first; that also justifies the engineering effort. (BPF Performance Tools, ch. 3 Performance Analysis, 3.1.3) (Systems Performance 2e, ch. 1 Introduction, 1.5.4) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=674s), 00:11:14)
- Express each finding as a share of operation time, for example 90% of query time blocked in the file system. ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=2413s), 00:40:13)
- If a component accounts for X of total time T, removing it yields at most T/(T-X) speedup. (Systems Performance 2e, ch. 1 Introduction, 1.6)
- Worked example: a 100 ms query that spends 80 ms on disk can become at most 5x faster. (Systems Performance 2e, ch. 1 Introduction, 1.6)
- Removing 90% of the time gives about 10x at best, and less when work runs in parallel. ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=2486s), 00:41:26)
- Count only time the request really waits on. Background write-back does not slow it down. (Systems Performance 2e, ch. 2 Methodologies, 2.8)
- Hand the owner the cost as a share of transaction time that users see, so the fix can be justified. One example is most of a transaction spent waiting on user-level locks. ([Brendan Gregg on DTrace Part 3](https://www.youtube.com/watch?v=BEJHIugTq0A&t=243s), 00:04:03)
- Every system has lots of minor issues. Put effort into those whose cost in user latency you have actually measured. ([Brendan Gregg on DTrace Part 3](https://www.youtube.com/watch?v=BEJHIugTq0A&t=243s), 00:04:03)

## Step 6: Turn the statement into a measurement

Use the latency quoted in the ticket as a tracing threshold. If connections supposedly take 3.5 s, trace only the ones above 3 s and see what caused them. ([Solving Problems with DTrace on Any Platform](https://www.youtube.com/watch?v=7mjG3UXCZxQ&t=2570s), 00:42:50)

These are BCC tools; see techniques/bcc-tools for package names.

Overhead is low but grows with the event rate.

```sh
# group 2
# expected overhead: low, rises with event rate; each run stops after 10 s
timeout 10 tcpconnlat 3000
timeout 10 ext4slower 100
timeout 10 xfsslower 100
```

- `tcpconnlat 3000` prints only TCP connections that needed more than 3000 ms to establish. ([Solving Problems with DTrace on Any Platform](https://www.youtube.com/watch?v=7mjG3UXCZxQ&t=2570s), 00:42:50)
- Legacy (DTrace): the talk describes a small DTrace script that takes a threshold argument (100 ms) and logs only slower operations. ([Solving Problems with DTrace on Any Platform](https://www.youtube.com/watch?v=7mjG3UXCZxQ&t=2570s), 00:42:50) On Linux, `ext4slower 100` prints only ext4 file system operations slower than 100 ms. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Choose each threshold slightly under the latency the reporter quoted, so only the matching events show up. ([Solving Problems with DTrace on Any Platform](https://www.youtube.com/watch?v=7mjG3UXCZxQ&t=2570s), 00:42:50)

To test a claim like "the database is slow, so it must be the disks" (techniques in methods/drill-down):

- Split each query's time into time spent in the file system and all other time. ([Solving Problems with DTrace on Any Platform](https://www.youtube.com/watch?v=7mjG3UXCZxQ&t=899s), 00:14:59)
- If file system time is only a small part of the query, the disks are cleared. ([Solving Problems with DTrace on Any Platform](https://www.youtube.com/watch?v=7mjG3UXCZxQ&t=899s), 00:14:59)
- In the talk's example, a 254 ms query spent 209 ms in the file system, so file system time dominated. That alone does not prove the disks, since the time could be lock contention or similar, so drill down further. ([Solving Problems with DTrace on Any Platform](https://www.youtube.com/watch?v=7mjG3UXCZxQ&t=977s), 00:16:17)

When teams keep pointing at each other, instrument the suspect component directly. That includes closed-source binaries where the license permits. ([Brendan Gregg on DTrace Part 3](https://www.youtube.com/watch?v=BEJHIugTq0A&t=95s), 00:01:35) ([Brendan Gregg on DTrace Part 3](https://www.youtube.com/watch?v=BEJHIugTq0A&t=183s), 00:03:03)

## Reading the answers

| Reporter says / answer pattern | Interpretation and next move |
|---|---|
| "It suddenly got slow" | Compare live vmstat and iostat with history and ask Q2. If it has always looked this way, nothing regressed; handle it as capacity or design. ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=651s), 00:10:51) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=649s), 00:10:49) |
| Urgent ticket about old behavior | An urgent ticket can describe something that has been unchanged for weeks or longer. Check the start date before treating it as an incident. ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY&t=873s), 00:14:33) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=649s), 00:10:49) |
| "CPU is high" with no user metric | Not a problem statement yet. Ask for latency or errors showing harm to users; busy hardware with no user pain may simply be doing its work. ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=741s), 00:12:21) |
| "The server is laggy", nothing more | Ask the six questions and pin down the affected service before gathering any baseline data. (Systems Performance 2e, ch. 2 Methodologies, 2.5.5) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) |
| Many unrelated apps slow together | Look at shared dependencies (network, Wi-Fi, DNS, shared storage) before tuning any one app. ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=757s), 00:12:37) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=1914s), 00:31:54) |
| Q3 points to load | Before tracing, rule out plain load growth such as a DDoS, new users or a benchmark aimed at undersized hardware. Fix the load rather than the system. ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1209s), 00:20:09) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=883s), 00:14:43) |
| Q3 points to a deploy or image update | Match it to the change log and weigh a rollback. Check even claims that seem impossible against data. ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=1715s), 00:28:35) ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html)) |
| "The network drops packets" (from traceroute) | Do not take on that theory. Run a quick USE pass across all resources first (see methods/use). ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=471s), 00:07:51) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=340s), 00:05:40) |
| "Memory leak", or OS blamed for rapid memory growth | Choose between a true leak, retention by the app or runtime, and retention by the allocator. Examine app, runtime and allocator before mature OS code. ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=521s), 00:08:41) ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=606s), 00:10:06) |
| Asked for a "hotspot report" or hardware counters straight away | Obtain a quantified, user-facing problem first. Then use profiles or PMCs to explain it (see techniques/pmcs). ([AMD64 PICs, CPI](https://www.brendangregg.com/blog/2007-02-27/amd64-pics.html)) (BPF Performance Tools, ch. 3 Performance Analysis, 3.1.1) |
| Surprisingly large improvement | Ask whether it will last. Test conditions such as an absence of neighbors may account for it. (Systems Performance 2e, ch. 16 Case Study, 16.1.1) |
| Autoscaled fleet, bad instance already gone | Capture data while the issue is live, or reproduce it. Failing that, fall back to static checks. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.1) (Systems Performance 2e, ch. 16 Case Study, 16.1.3) |

## Traps

- **Measuring before framing.** A vague complaint needs the six questions, not an immediate collection run. (Systems Performance 2e, ch. 2 Methodologies, 2.5.5) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
- **No goal.** The work slides into an aimless tour of metrics that merely look interesting. (BPF Performance Tools, ch. 3 Performance Analysis, 3.1.1) (Systems Performance 2e, ch. 5 Applications, 5.1.1)
- **Taking on the reporter's guess.** "It's the network" or "slow disks" can send whole support tiers off course. Run a checklist before any deep tracing. (Systems Performance 2e, ch. 1 Introduction, 1.11.1) (Systems Performance 2e, ch. 2 Methodologies, 2.5.3) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=1175s), 00:19:35) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=820s), 00:13:40)
- **Blame-someone-else.** Assuming with no evidence that a part you do not own is at fault, such as blaming mature OS code for rapid memory growth. ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=465s), 00:07:45) ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=606s), 00:10:06)
- **Presuming a regression.** If you never ask whether it was ever good, you search for changes that did not happen. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=916s), 00:15:16)
- **Treating any moving metric as a problem.** A metric with no link to latency or run time may not matter. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=947s), 00:15:47) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))
- **Trusting "we don't use X".** Confirm with counters, or the true resource consumer stays out of sight. ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html))
- **Acting before the problem is established.** In the Riak case, swapping the allocator on an untested belief that the OS was to blame cost time and fixed nothing. ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=702s), 00:11:42)
- **Naming a cause without its cost.** A probable culprit without a measured latency share leaves vendors stuck arguing over who should act. ([Brendan Gregg on DTrace Part 3](https://www.youtube.com/watch?v=BEJHIugTq0A&t=95s), 00:01:35)
- **Stopping at the first finding.** Measure how much of the problem it accounts for, and expect further causes. (Systems Performance 2e, ch. 2 Methodologies, 2.3.6) (Systems Performance 2e, ch. 16 Case Study, 16.1.3)
- **Running out of time.** Evaluations that run long finish with arbitrary decisions. Quantifying on day one keeps a Friday deadline achievable. ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1550s), 00:25:50)

## Field cases

- **Network blamed, memory at fault.** A customer put multi-second database latency down to packet loss in traceroute, and two support tiers pursued that idea. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=340s), 00:05:40) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=194s), 00:03:14) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=471s), 00:07:51)
- **Same case, outcome.** A USE pass lasting under five minutes found memory exhausted and paging. It also found disks reaching 100% busy from Redis snapshot fsyncs. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=601s), 00:10:01) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=651s), 00:10:51) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=761s), 00:12:41)
- **Same case, lesson.** Take the description of symptoms, then do a broad check rather than chasing the reporter's diagnosis. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=585s), 00:09:45) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=576s), 00:09:36)
- **ZFS blamed, and actually guilty.** Following a base image update, a team said ZFS was using over 30% CPU, although no ZFS file system was mounted. ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html))
- **Same case, lesson.** Pin down what changed and exactly what is claimed. Then test the claim with data, even if experience says it is impossible. ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html))
- **Disks blamed, memory at fault.** Asking about measurement, duration, recent changes and the grounds for suspicion revealed disks behaving normally for their load. (Systems Performance 2e, ch. 1 Introduction, 1.11.1)
- **Same case, cause.** A non-production process was squeezing the page cache, so more I/O went to disk. (Systems Performance 2e, ch. 1 Introduction, 1.11.1)
- **Database "suddenly slow".** It had been overloaded since boot and had never been fast at all. ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=649s), 00:10:49) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=651s), 00:10:51)
- **Unexplained win.** A large latency drop after a move to containers turned out to stem from test conditions, such as having no noisy neighbors. (Systems Performance 2e, ch. 16 Case Study, 16.1.8)

## Exit criteria and handoff

In Fast by Friday the problem statement is the first Monday method, followed by static tuning and the load-versus-implementation check. ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=460s), 00:07:40) The Monday step, and therefore the problem statement, is finished once all three of these hold: ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1089s), 00:18:09) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=786s), 00:13:06)

1. A real issue of this size affects these systems. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1089s), 00:18:09) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=786s), 00:13:06)
2. It is not just config.
3. It is not just load.

In the ticket, keep three things separate: what the reporter saw, what you measured, and what you conclude from it. State the sampling window and interval next to every number (lab check pending). ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill)) ([simple-tec/linux-performance-annlysis-skill](https://github.com/simple-tec/linux-performance-annlysis-skill))

Paste a filled-in block like this into the ticket:

```text
Start time:        YYYY-MM-DD HH:MM TZ
Impact:            business metric, % change
Scope:             region(s), client/device types, systems
Production host?:  yes / no, agreed measurement window
Second signal:     e.g. support calls, social media
External factors:  events, outages, firmware, chaos tests
Q1 evidence:
Q2 ever good?:     yes (since when) / never
Q3 changes:        code, config, image, hardware, load
Q4 metric:         which latency (request/connection), current vs expected, goal
Q5 others hit?:
Q6 environment:    kernel, cmdline, CPU, disks (ROTA), instance type, versions, container/VM limits
Measurements:      value, source command, window and interval
Hypotheses:        list, each to confirm or reject
Next method:       workload-characterization / use / static-tuning
```

Next steps:
- Continue with methods/workload-characterization or methods/use.
- For never-good or config cases, use methods/static-tuning.
- For writing up the results, see reporting/reports.

## Conflicts and changes

- **Method order.** The 2012 talk went problem statement, USE, stack profile, workload characterization, drill-down, then latency analysis. The methodology page (undated in the table, updated 2025 per the digest) goes problem statement, workload characterization, USE, CPU profile, off-CPU, then time division. Both start with the problem statement, and this file follows the newer page. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=4807s), 01:20:07) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
- **Number of questions.** Systems Performance 2e (2020), the methodology page and talks since 2012 list six questions. The 2025 Fast by Friday talk shows only the first four and emphasizes Q1 and Q2. The 2023 eBPF Summit talk voices more than Q1 and Q2, and it also asks for the issue to be put in terms of latency or runtime. The 2023 Kernel Recipes talk voices four questions (what suggests a problem, whether the system ever performed well, what changed recently, and how to state the problem as latency or runtime) and points to the book. This shifts emphasis rather than replacing the list, so the file keeps all six and takes on the emphasis. (Systems Performance 2e, ch. 2 Methodologies, 2.5.5) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=1662s), 00:27:42) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=885s), 00:14:45) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=675s), 00:11:15) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=460s), 00:07:40)
- **Monday pairing.** The 2023 and 2025 Fast by Friday talks put static tuning and a load-versus-implementation check beside the problem statement, with the load check read from monitoring line charts. The 2020 book does not, so the file layers the pairing on top of the book method. (Systems Performance 2e, ch. 2 Methodologies, 2.5.5) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1008s), 00:16:48) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=531s), 00:08:51) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1209s), 00:20:09)
- **Goal phrasing.** The first edition of Systems Performance called the goals better price/performance and fewer latency outliers. BPF Performance Tools (2019) and Systems Performance 2e (2020) call them lower latency or lower cost, and the file follows the newer books. ([Systems Performance Book](https://www.brendangregg.com/sysperfbook.html)) (BPF Performance Tools, ch. 3 Performance Analysis, 3.1.1) (Systems Performance 2e, ch. 1 Introduction, 1.1)
