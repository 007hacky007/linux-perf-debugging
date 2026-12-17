# Scientific Method: Testing Performance Hypotheses

## When to load this file
Load this file when a suspect exists but is not yet proven. It also applies when cheaper methods (problem statement, 60-second triage, USE, a CPU profile) have not explained the problem. (Systems Performance 2e, ch. 2 Methodologies, 2.5.6) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=2039s), 00:33:59) Other triggers:
- Someone asserts a cause, such as "it's the disk", "we don't use ZFS" or "THP will help". ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html)) ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/prstatvstop.html))
- A tunable change "made no difference".
- A metric or benchmark result looks impossible or too good.
- You need to decide whether a finding explains enough to stop.
- You must test findings produced by another agent.

## Where this method fits

- The loop has five steps: question, hypothesis, prediction, test and analysis. A refuted hypothesis sends you back to form a new one. (Systems Performance 2e, ch. 2 Methodologies, 2.5.6) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([USENIX LISA 2012: Performance Analysis Methodology](https://www.brendangregg.com/blog/2012-12-13/usenix-lisa-2012-performance-analysis-methodology.html)) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=3007s), 00:50:07) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=2039s), 00:33:59)
- Use it once you have a suspect, or after problem statement, USE and profiling have failed to explain the issue. It is not a first-look method. (Systems Performance 2e, ch. 2 Methodologies, 2.5.6) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=1954s), 00:32:34)
- It is the disciplined replacement for changing tunables at random until the problem seems to go away (see methods/anti-methods). ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=1545s), 00:25:45)
- Sibling hypothesis-testing methods are five whys, process of elimination and differential diagnosis. Process of elimination is covered below. ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=3270s), 00:54:30) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=3037s), 00:50:37)
- Run it as a fast diagnosis cycle. Each round of instrumentation targets exactly one hypothesis, and its data suggests the next, narrower hypothesis. (Systems Performance 2e, ch. 2 Methodologies, 2.5.7) ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o)) ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf))
- The modern form works through code:
  1. Find the function in the source that implements the suspected behavior. ([The New Systems Performance](https://www.youtube.com/watch?v=P3SGzykDE4Q&t=573s), 00:09:33)
  2. Trace its entry and return.
  3. Compare the per-call results with the hypothesis, then refine.

  Black-box inference by experiment is the fallback when you cannot read or trace the code. ([The New Systems Performance](https://www.youtube.com/watch?v=P3SGzykDE4Q&t=573s), 00:09:33) ([The New Systems Performance](https://www.youtube.com/watch?v=P3SGzykDE4Q&t=249s), 00:04:09) ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=440s), 00:07:20)
- Choosing the question is harder than writing the tracing program. USE, workload characterization and drill-down are where the questions come from. ([BPF Performance Tools: Linux System and Application Observability (book)](https://www.brendangregg.com/blog/2019-07-15/bpf-performance-tools-book.html)) ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2797s), 00:46:37) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=3591s), 00:59:51) ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=1536s), 00:25:36)

## The loop as a checklist

| Step | Do | Record | Sources |
|---|---|---|---|
| 1 Question | Write one specific question before choosing a tool or browsing existing dashboards. | The question | ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=2667s), 00:44:27) ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2797s), 00:46:37) |
| 2 Hypotheses | List every plausible cause across all layers, and write them into the problem statement so each is later explicitly confirmed or rejected. | H1..Hn | (Systems Performance 2e, ch. 16 Case Study, 16.1.1) ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=2784s), 00:46:24) |
| 3 Prediction | For each hypothesis, write down the concrete value a test should show if it holds, before you run the test. | Expected numbers | ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html)) ([Shouting in the Datacenter (making of)](https://www.youtube.com/watch?v=lMPozJFC8g0&t=21s), 00:00:21) |
| 4 Test | Pick the cheapest observational or experimental test that separates the hypotheses and can prove one wrong. | Command, time, raw output | (Systems Performance 2e, ch. 2 Methodologies, 2.5.6) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=2882s), 00:48:02) |
| 5 Analysis | Compare the result with the prediction. Confirm, reject or refine the hypothesis, quantify its share of the problem, and revert any change that did not help. | Verdict and share | (Systems Performance 2e, ch. 2 Methodologies, 2.5.6) (Systems Performance 2e, ch. 2 Methodologies, 2.3.6) |

Keep a running log and save every output, including dead ends and rejected hypotheses. Dead ends are normal, and missing saved outputs hurt later write-ups. (Systems Performance 2e, ch. 16 Case Study, 16.2) ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf)) ([gdb Debugging Full Example (Tutorial): ncurses](https://www.brendangregg.com/blog/2016-08-09/gdb-example-ncurses.html)) ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf))

```text
Q1   Why did write p99 rise after moving to the new instance type?
H1   slower clocksource on new host
     predict: time-call loop much slower there; clock reads visible under syscalls in profile
     test:    read current_clocksource on both; 100M-iteration time-call loop (cheap experiment)
     result:  ...            verdict: CONFIRMED | REJECTED | UNCLEAR     share: ...%
H2   syscall tracing overhead
     ...
Changes made: ... (old value recorded? reverted? yes/no)
Dead ends:    ...
```

## Step 1-2: Form hypotheses

- Start from data, not belief. Take a full-stack CPU profile even when the answer seems known, because Gregg was repeatedly surprised by profiles. ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=314s), 00:05:14) ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=2145s), 00:35:45)
- The profile must include kernel stacks. An application-only profiler would have missed the kernel ZFS cost completely. ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=675s), 00:11:15)
- List suspects in every layer: application, database, language VM, libraries, kernel, hardware, and a legitimate growth in work or stored data. Each layer stays a suspect until a measurement clears it. Do not favor your own layer. ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=2789s), 00:46:29) ([The New Systems Performance](https://www.youtube.com/watch?v=P3SGzykDE4Q&t=119s), 00:01:59)
- Derive candidates from the evidence you have. List every explanation the profile stacks allow, for example syscall tracing overhead versus a slower clocksource. Ask colleagues and search early, because both are cheap. ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
- Compare the boundary between good and bad cases with resource sizes. Files of 40 GB or less were fast and 100 GB files were slow on a host with about 48 GB of page cache. That boundary alone pointed at cache capacity. ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html))
- Reverse diagnosis works in four steps:
  1. Enumerate all possible outcomes.
  2. Work back to the metric that positively identifies each outcome.
  3. Order the checks with the cheapest and most definitive first.
  4. Confirm with an experiment.

  For container CPU the outcomes are a physical CPU limit, cap throttling, share throttling, or no throttling (see environments/containers-cgroups). ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1705s), 00:28:25)
- Treat user claims, folklore and expert certainty as hypotheses, including claims that sound impossible. One team blamed ZFS for over 30% of CPU though it did not use ZFS; sys was about 38%. ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html)) ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=2161s), 00:36:01) ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/prstatvstop.html))
- Expect several contributing factors. One migration case resolved into CPU saturation, a smaller LLC, a fuller workload, and the absence of noisy neighbors. Keep testing after the first hit. (Systems Performance 2e, ch. 16 Case Study, 16.1.8) (Systems Performance 2e, ch. 16 Case Study, 16.2)
- Know roughly what the result should be before measuring. A shortfall from expectation is something to explain, not the final answer. ([Shouting in the Datacenter (making of)](https://www.youtube.com/watch?v=lMPozJFC8g0&t=21s), 00:00:21)

## Step 3: Choose the cheapest test that separates the hypotheses

### Observational or experimental

| Kind | What it does | Use first when | Sources |
|---|---|---|---|
| Observational | Measures without changing anything: profiles, counters, tracing, static checks. | The system is in production and not yours, or you do not yet understand it. | (Systems Performance 2e, ch. 2 Methodologies, 2.5.6) ([What is Observability](https://www.brendangregg.com/blog/2021-05-23/what-is-observability.html)) ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2333s), 00:38:53) |
| Experimental | Changes a tunable, the load, or CPU and memory binding, then measures the effect. | Observation has stalled, a long study can be short-cut, or the source is unavailable. | ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=2077s), 00:34:37) ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2267s), 00:37:47) ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=440s), 00:07:20) |

- Before each step, list the next tests of both kinds and pick the cheapest one that tells the theories apart. The clocksource case had four candidates:
  - Fixing the Java stacks was observational.
  - Rebuilding the kernel without syscall tracing was an expensive experiment.
  - Microbenchmarking the time call was a cheap experiment.
  - Switching the clocksource was also a cheap experiment.

  ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) (Systems Performance 2e, ch. 2 Methodologies, 2.5.6)
- When evidence is incomplete, name the single next test that would best settle the open question, and run that one rather than a broad sweep. (Systems Performance 2e, ch. 2 Methodologies, 2.5.6) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
- Switch hands when stuck. If observation cannot confirm a cause, experiment. If an experiment puzzles you, observe the system while it runs. ([What is Observability](https://www.brendangregg.com/blog/2021-05-23/what-is-observability.html))
- An experiment can be faster than study. Disabling extra sockets gave a 50% gain and implicated NUMA, with no need to read PMC manuals. Experimentation is roughly half of performance skill. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=2328s), 00:38:48) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=737s), 00:12:17)
- When the source is readable, reading it is faster and more reliable than inference by experiment. ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=517s), 00:08:37)
- On a production system someone has trusted you with, begin with read-only observability tools. ([What is Observability](https://www.brendangregg.com/blog/2021-05-23/what-is-observability.html))
- Run cheap experiments first, such as swapping the allocator backend, then observe the suspected mechanism directly. ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=2882s), 00:48:02)

### Tracing escalation ladder

1. Ask whether the suspect event fires at all, using a plain in-kernel count. If the count is zero or tiny, drop the hypothesis. ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=1522s), 00:25:22)
2. If it fires, escalate one step at a time:
   1. Count by a key.
   2. Build a size histogram.
   3. Build a latency histogram.
   4. Count stacks.
   5. Only then print filtered per-event output.

   ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=1522s), 00:25:22) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=3246s), 00:54:06)
3. Count an event's rate with `perf stat` before recording it. At low rates you can record it. At high rates, filter in the kernel or aggregate with BPF. ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=1158s), 00:19:18)
4. Chain narrowing questions and keep intermediate results. For example, find which files client X touches, then the read/write mix on file F, then the offsets of writes slower than 1.5 ms. ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf))

### Process of elimination

- Process of elimination is a binary search over components:
  1. Choose a quick test that could clear about half of the untested components. ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
  2. If they clear, test the other half.
  3. If a single component fails to clear, recurse into it.
  4. If a result is unclear, treat those components as still untested and choose a different test. ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))

  ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
- Clearing a big component is real progress. A file system that accounts for under 5% of query time eliminates the storage path. Proving something is not the cause is as valuable as finding the cause. (Systems Performance 2e, ch. 2 Methodologies, 2.5.6) ([How to Build Better Applications with DTrace, part 1](https://www.youtube.com/watch?v=rqmGVNNd0oM&t=289s), 00:04:49)
- Worked example: CPU cycles per operation fell 1.8x as load rose. Flat IPC largely cleared caches and branch prediction, flame graphs at both loads showed the same code, and the real clock rate (about 1.6 GHz at low load, 3.0 GHz at high) explained it. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=978s), 00:16:18) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=980s), 00:16:20)
- Clear a subsystem by showing it is idle. In a 25% regression after huge pages were enabled, ftrace showed that kernel page allocation was not active. That moved the hypothesis to MMU and TLB effects. ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=3024s), 00:50:24)
- Run identical instrumentation on a bad host and a known-good host. No difference is still a result. Matching NIC driver function counts pointed at hardware, which turned out to be failed optics on the switch. ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html))
- Swapping parts is acceptable only to rule out a whole class. For example, move the disk to known-good hardware to rule out hardware. ([OS X 10.9.3 Recurring Panics](https://www.brendangregg.com/blog/2014-05-23/osx-10.9.3-is-toxic.html))
- Negative results redirect the search. In about 90% of "the disks are slow" cases, a VFS slow-operation tracer showed nothing slow. ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1966s), 00:32:46)

## Step 4: Design the test so it can fail

### Rules

- Prefer tests that can rule a hypothesis out, as a malloc size check ruled out 5 GB allocations growing the heap. ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=2931s), 00:48:51)
- Make predictions concrete enough to check. For a rerun with a 32 GB input, the prediction was a hit ratio near 100%, a flat CACHE_MB and almost no disk r/s. That is what happened. ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html))
- Change one factor at a time, record the old value before each change, and revert a change that did not help before testing the next hypothesis. A comparison where the network path, versions, tunables and host all differ is invalid. (Systems Performance 2e, ch. 2 Methodologies, 2.5.6) (Systems Performance 2e, ch. 12 Benchmarking, 12.1.3) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
- Hold the workload steady and known so that any latency change can be attributed to the factor you introduce. Watch the distribution live. ([Shouting in the Datacenter](https://www.youtube.com/watch?v=tDacjrSCeq4&t=29s), 00:00:29) ([Shouting in the Datacenter](https://www.youtube.com/watch?v=tDacjrSCeq4&t=58s), 00:00:58) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf))
- Confirmation needs two kinds of evidence:
  - Time correlation: the effect appears exactly when the factor is applied.
  - Localization: the affected events trace back to the exposed component.

  ([Shouting in the Datacenter](https://www.youtube.com/watch?v=tDacjrSCeq4&t=81s), 00:01:21) ([Shouting in the Datacenter](https://www.youtube.com/watch?v=tDacjrSCeq4&t=92s), 00:01:32)
- Run a control: restore the normal state and apply the factor again. With the screws back in, a second shout still produced the latency, though the loose drive alone had not reproduced the problem. ([Shouting in the Datacenter (making of)](https://www.youtube.com/watch?v=lMPozJFC8g0&t=251s), 00:04:11) ([Shouting in the Datacenter (making of)](https://www.youtube.com/watch?v=lMPozJFC8g0&t=267s), 00:04:27)
- A failed reproduction does not disprove an observation. Intermittent faults can depend on conditions that are hard to trigger on purpose. ([Shouting in the Datacenter (making of)](https://www.youtube.com/watch?v=lMPozJFC8g0&t=164s), 00:02:44)
- Test against distributions, not averages. Toggle the feature on and off under steady load and compare full distributions at more than one layer. Linux tools for this are biolatency, ext4dist or zfsdist, and zpool iostat -w. ([L2ARC Screenshots](https://www.brendangregg.com/blog/2009-01-30/l2arc-screenshots.html)) ([DRAM Latency](https://www.brendangregg.com/blog/2009-02-06/dram-latency.html)) ([Shouting in the Datacenter](https://www.youtube.com/watch?v=tDacjrSCeq4&t=13s), 00:00:13)

### Controls checklist before comparing runs or systems

- [ ] Same time: split traffic at the load balancer, or profile the old and new systems simultaneously and diff the flame graphs. Use a canary and a baseline under the same load. (Systems Performance 2e, ch. 16 Case Study, 16.1.2) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=3909s), 01:05:09)
- [ ] Clock rate: check the governor, SpeedStep and Turbo. Turbo alone can shift cross-system comparisons by about 30%. Pin the governor before comparing cycle-based metrics. ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=1527s), 00:25:27) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c))
- [ ] Warm-up: first runs on freshly booted servers were about 15% slower. ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM))
- [ ] Versions: a gcc upgrade was worth up to 50%, and an OpenSSL change about 30%. ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o), 00:05:34, 00:22:45)
- [ ] Observer: never benchmark with strace attached. If throughput drops while tracing, disable all tracing and measure again. (Systems Performance 2e, ch. 12 Benchmarking, 12.3.2) ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf)) ([What is Observability](https://www.brendangregg.com/blog/2021-05-23/what-is-observability.html))
- [ ] Test artifacts: name factors such as the absence of noisy neighbors on a new host, because they may vanish in production. (Systems Performance 2e, ch. 16 Case Study, 16.1.8)

### Test patterns

| Pattern | How | Example | Sources |
|---|---|---|---|
| Known workload with rate matching | Issue an odd prime number of operations (17, 23) while frequency-counting functions. Functions that fire N times belong to that operation. | An ssh to localhost goes through the TCP handshake, so some TCP packets will happen. | ([DTrace BoF at LISA10](https://www.youtube.com/watch?v=zdDwYxdZM9M&t=1553s), 00:25:53) ([DTrace BoF at LISA10](https://www.youtube.com/watch?v=zdDwYxdZM9M&t=1788s), 00:29:48) ([DTrace BoF at LISA10](https://www.youtube.com/watch?v=zdDwYxdZM9M&t=1239s), 00:20:39) |
| Negative test | Make performance worse on purpose to confirm a mechanism. | Shrink a cache with tunables, shrink the record size, or reduce memory until swapping starts (lab only). | (Systems Performance 2e, ch. 2 Methodologies, 2.5.6) (Systems Performance 2e, ch. 7 Memory, 7.4.10) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=2427s), 00:40:27) |
| Exaggerate the factor | Scale up the suspected input. | Legacy (Solaris): 3,000 idle sleep processes raised top to about 14% CPU and prstat to about 9%. | ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/prstatvstop.html)) |
| Lift the limit | Raise a cap and see whether usage grows. | Container CPU sitting exactly at its cap. | ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1630s), 00:27:10) |
| Threshold test | Trace operations slower than about half the known outlier size. | For 50 ms outliers run `ext4slower 25`. No output clears storage. | ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=936s), 00:15:36) |
| Bind or pin | Pin to one CPU or one NUMA node. | A 28x speedup on one CPU confirmed lock contention. Offlining CPUs only half tests NUMA because the node's memory and buses stay in use. | ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2267s), 00:37:47) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=2357s), 00:39:17) |
| Slice one capture | Test many hypotheses from a single trace. | In one block trace, flat IOPS rejected the burst hypothesis and smaller I/O sizes rejected the size hypothesis. Excluding one device exposed a rotational boot disk. A reads-only filter showed the spikes were write flushes. | ([perf Heat Maps](https://www.brendangregg.com/blog/2014-07-01/perf-heat-maps.html)) |
| Minimal reproducer | Build the smallest case and compare it with the theoretical behavior. | Pin 2, then 4, CPU-bound threads to one CPU and expect fair alternation. Separately, turning GPU acceleration off stopped the crashes. | ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=2472s), 00:41:12) ([OS X 10.9.3 Recurring Panics](https://www.brendangregg.com/blog/2014-05-23/osx-10.9.3-is-toxic.html)) |
| Accidental control | Reuse natural experiments. | Faster CPUs gave the same maximum throughput, so CPU speed was not the limit. | ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html)) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=2612s), 00:43:32) |
| Canary | Change one tunable on a canary, watch the latency graphs, then roll out wider. | Clocksource change. | ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) |

## Step 5: Validate the instrument and the experiment

### Before trusting a tool or metric

1. Learn how the metric is computed, averaged and updated. Read the man page first, then the source. ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=1535s), 00:25:35)
2. Cross-check it with a second tool that reads a different data source, such as a dynamic tracer. ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=1537s), 00:25:37)
3. Run a known workload. Use a distinctively named function called a distinctive number of times (7, 21, 23), with a known sleep-based latency. The tool's counts must match exactly. A shortfall means a path is not instrumented. (BPF Performance Tools, ch. 12 Languages, 12.1.5) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=1755s), 00:29:15) ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html))
4. Check results against physical limits:
   - A 4-CPU host cannot exceed 400%.
   - Ops/s times I/O size must fit within the NIC, PCIe or disk ceiling. (Systems Performance 2e, ch. 12 Benchmarking, 12.3.8) ([Performance Testing the 7000 series, part 1 of 3](https://www.brendangregg.com/blog/2009-03-23/performance-testing-the-7000-series1.html))
   - One direction of 1 GbE tops out near 119 MiB/s.
   - A result above a ceiling usually means a cache was measured.

   ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf)) (Systems Performance 2e, ch. 12 Benchmarking, 12.3.8) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM)) ([Performance Testing the 7000 series, part 1 of 3](https://www.brendangregg.com/blog/2009-03-23/performance-testing-the-7000-series1.html)) ([Evaluating the Evaluation: A Benchmarking Checklist](https://www.brendangregg.com/blog/2018-06-30/benchmarking-checklist.html))
5. Check units:
   - A jump of about 1000x suggests a dropped prefix.
   - Clean powers of ten suggest a lost decimal point.
   - After fixing one error, keep looking, because errors stack, including errors in post-processing scripts. ([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4&t=1405s), 00:23:25)

   ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=915s), 00:15:15) ([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4&t=1335s), 00:22:15) ([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4&t=1405s), 00:23:25)

More checks:

- Doubt benchmark numbers by default. Nearly every benchmark handed to Gregg had been run or read wrongly, and people new to a tool accept bogus results because they have no expected value. ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=1117s), 00:18:37)
- When the meaning of a metric or behavior is unclear, research it in roughly this order: man pages, books, web, co-workers, talk slides, support, source code, experimentation, social media (lab check pending). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
- The strongest check pairs source and experiment: read how the kernel computes the counter, then run a tiny program that should move it and confirm it does. ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY&t=1459s), 00:24:19)
- Measure the same quantity at independent points, such as the client, the switch port counters and the server, and confirm the figures agree end to end. ([Performance Testing the 7000 series, part 1 of 3](https://www.brendangregg.com/blog/2009-03-23/performance-testing-the-7000-series1.html))
- Calibrate counters with a known transfer. A 10 MB NFS copy showed the NIC byte counters reporting about half the real bytes. Packet count times packet size is a second check. ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=764s), 00:12:44)
- Cross-check a derived figure against an independent counter. A latency mode of about 467/s out of 2,633 reads/s matched the cache hit counter. On Linux, compare ext4dist or nfsdist with cachestat or arcstat. ([DRAM Latency](https://www.brendangregg.com/blog/2009-02-06/dram-latency.html))
- Check a surprising reading with a second tool and a timed microbenchmark. showboost reported about 130-160 MHz on a 2,500 MHz part. turbostat agreed, and trivial perl and cksum runs were slower by the same factor. ([Sloth Cloud Instance](https://www.brendangregg.com/blog/2018-05-19/sloth-cloud-instance.html))
- Investigate small mismatches and read the probe points. A "disk" tool that probed vfs_read counted cache hits and was off by about 500x. ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html))
- Kprobe-based tools can undercount silently after kernel changes. Re-validate them after upgrades, prefer tracepoints, and recheck cachestat on every kernel. ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=1668s), 00:27:48) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c)) ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html)) ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf))
- Verify claims such as "we don't use X" with lifetime counters, not with current state. Current mounts do not prove past use. All-zero ARC counters proved ZFS had served no I/O since boot. ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html)) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=466s), 00:07:46)
- A successful return is not a correct result. getdents kept returning 0 after each read, and matching find_ge_pid's input to its return caught it sometimes giving NULL rather than the next pid. ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf))
- Clean smartctl and dmesg output does not clear a slow disk, because drives can slow down badly without logging errors. ([Shouting in the Datacenter (making of)](https://www.youtube.com/watch?v=lMPozJFC8g0&t=57s), 00:00:57)
- Plot a metric over time before modeling it. A step response exposes damping, such as load average reaching about 0.62 after one minute of one hot thread. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=222s), 00:03:42)
- Keep a list of metrics you have proven correct. Treat all others as clues to check against the proven ones. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=1545s), 00:25:45)

### Did the experiment actually happen?

1. Measure before and after the change and compute the percentage difference. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1597s), 00:26:37)
2. Confirm the value actually in effect, because a setting that is installed or available is not necessarily active:
   - A sysctl may need an application restart before it applies.
   - An application's own `listen()` backlog overrides the system value. In the talk one process had a backlog of 8 while another had 128. ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1349s), 00:22:29) ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1525s), 00:25:25)
   - Legacy (DTrace): the talk got those values from a script that reads the in-effect backlog out of the kernel. ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1349s), 00:22:29) On Linux, Send-Q in `ss -ltn` shows the backlog in effect. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
   - THP does not rebuild existing mappings. One process had THP enabled but `AnonHugePages` coverage of only 4%. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=1106s), 00:18:26)

   ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1135s), 00:18:55) ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1313s), 00:21:53) ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1525s), 00:25:25) ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=1106s), 00:18:26)
3. Cross-check the result against an independent low-level metric that predicts the gain, such as TLB stall cycles for THP. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1597s), 00:26:37)
4. If the outcome contradicts that metric, question how the change was applied. An agent that enabled THP in a running process reported no gain because the experiment never really ran. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1597s), 00:26:37)

More checks:

- To confirm kernel behavior, trace the kernel function that reads the tunable instead of assuming the setting worked. ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY)) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY))
- Check the expected effect one layer at a time. An SSD cache raised DRAM hits/s, but the hit ratio was unchanged because faster clients sent more requests. ([L2ARC Screenshots](https://www.brendangregg.com/blog/2009-01-30/l2arc-screenshots.html))

## Step 6: Analyze, quantify, decide whether to stop

- When evidence contradicts your reasoning, believe the direct counter and dig into the code. Unexpected callees are the lead. In the ZFS case these were RNG calls under ARC eviction of empty lists, plus lock waits. ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html)) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=466s), 00:07:46) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=534s), 00:08:54)
- A matching magnitude is not an explanation. Load 85 on 48 CPUs predicted the roughly 4x gap, but the cause of the load still needed PMCs, context switch counts and cpudist. (Systems Performance 2e, ch. 16 Case Study, 16.1.3)
- Call count is not cost. Many snprintf calls under backtrace() led to deep Ruby stacks, and the time measured there (about 40% of CPU) was confirmed before acting. ([Observability Matters: How DTrace Helped Twitter](https://www.brendangregg.com/Slides/OSCON2007_Observability_DTrace_Twitter.pdf))
- A flame graph share is an upper bound on the win, not a prediction. Removing a 10% page-fault tower gained about 3%. ([TensorFlow Library Performance](https://www.brendangregg.com/blog/2022-04-09/tensorflow-library-performance.html))
- Quantify by observation using latency as the common currency. If 9 ms of a 10 ms request is synchronous disk I/O, serving it from DRAM gives roughly 9x to 10x at best. IOPS or throughput deltas cannot be converted into a speedup. (Systems Performance 2e, ch. 2 Methodologies, 2.8) ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=98s), 00:01:38) ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=126s), 00:02:06) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=464s), 00:07:44)
- Quantify by experiment: apply the change and compare the same metric before and after. For example, adding more DRAM to raise cache hits cut average transaction latency from 10 ms to 2 ms (5x). Skip this when a production trial is expensive. (Systems Performance 2e, ch. 2 Methodologies, 2.8.1) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=464s), 00:07:44) ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=156s), 00:02:36)
- Use Amdahl bounds. 90% of time blocked on one component allows at most about 10x. A share under 5% means reject the hypothesis and move on. ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=2068s), 00:34:28) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=3087s), 00:51:27)
- Estimates are not results. The CRC32 gain of about 15% was an estimate, while the exception fix was measured at about 30% less CPU. Re-measure after every change. ([Observability Matters: How DTrace Helped Twitter](https://www.brendangregg.com/Slides/OSCON2007_Observability_DTrace_Twitter.pdf))
- Measure an issue's size before fixing it, because many candidates cost under 1%. Rank by measured magnitude, and weigh rare outliers by how often they occur against their impact. ([How to Build Better Applications with DTrace, part 1](https://www.youtube.com/watch?v=rqmGVNNd0oM&t=318s), 00:05:18) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=361s), 00:06:01) ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=2552s), 00:42:32)
- Stop when the causes found explain most of the problem. For a 3x CPU rise, a 12% cause is not enough and 66% would be. Also stop when the expected return falls below the cost, and cap the effort at about a week of trying several methods. (Systems Performance 2e, ch. 2 Methodologies, 2.3.6) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
- Accept a result only after any gap from expectation is explained. Treat unexplained or too-good wins with suspicion. ([Shouting in the Datacenter (making of)](https://www.youtube.com/watch?v=lMPozJFC8g0&t=21s), 00:00:21) (Systems Performance 2e, ch. 16 Case Study, 16.1.8) ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1895s), 00:31:35)
- A hack that happens to work is not a fix. CPU binding is a diagnostic or a stopgap, and the real fix is the locking. ([gdb Debugging Full Example (Tutorial): ncurses](https://www.brendangregg.com/blog/2016-08-09/gdb-example-ncurses.html)) ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2267s), 00:37:47)
- Note any settings that were chosen by guesswork so later analysts know they were never tested. ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=451s), 00:07:31)

### Stating the conclusion

- Write the result as a causal chain from cause to symptom, with evidence behind every link. Keep trigger, root cause and contributing factors apart, and ask whether removing the cause would prevent recurrence (lab check pending). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
- The chain must account for anomalies and any gap from expectation. How much of the problem it must explain is set by the stop rule above: most of the magnitude, not every last percent. ([Shouting in the Datacenter (making of)](https://www.youtube.com/watch?v=lMPozJFC8g0&t=21s), 00:00:21) (Systems Performance 2e, ch. 2 Methodologies, 2.3.6)
- Keep what you saw separate from the mechanism you inferred. Label each finding observed, suspected or confirmed, and reserve "confirmed" for a hypothesis whose prediction held and that survived a confirming change or a control run (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab)) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill)) ([simple-tec/linux-performance-annlysis-skill](https://github.com/simple-tec/linux-performance-annlysis-skill)) ([Shouting in the Datacenter (making of)](https://www.youtube.com/watch?v=lMPozJFC8g0&t=262s), 00:04:22)
- A host-wide saturation signal does not single out a culprit process; tie it to one with per-process or per-cgroup counts (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- For writing up the result, see reporting/reports.

## Commands for common hypothesis tests

| Hypothesis | Test | Rejected if | Supported if | Sources |
|---|---|---|---|---|
| ZFS burns CPU because it is in use | `mount`, lifetime arcstats hits and misses | No ZFS mounts and lifetime counters at zero: keep drilling into the profile | Nonzero lifetime hits and misses | ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=466s), 00:07:46) ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html)) |
| Listen backlog too small | `ss -ltn` Recv-Q and Send-Q, `nstat` overflow counters | Counters flat and Recv-Q well under Send-Q | Overflows and drops rising. A Send-Q below the configured value means the app overrides it | ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1349s), 00:22:29) ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1231s), 00:20:31) |
| Drops come from bursts, not sustained load | Queue depth over time | Queue stays full, so add CPU | Short spikes, so a longer queue helps | ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1094s), 00:18:14) |
| One disk is bad | `iostat -xz` r_await and w_await across peer disks, `biolatency -D` | Peers equal at similar IOPS | One disk much slower at similar IOPS | ([Shouting in the Datacenter (making of)](https://www.youtube.com/watch?v=lMPozJFC8g0&t=44s), 00:00:44) |
| Storage causes the app outliers | `ext4slower` at half the outlier size | No slow operations | Matching slow operations | ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=936s), 00:15:36) |
| Working set exceeds page cache | `cachestat`, `free -m`, `iostat` | Hit ratio high with few disk reads | Hit ratio falls and disk r/s rises once the input exceeds the cache | ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html)) |
| Clocksource is slow | Current and available clocksource, time-call loop | Same source and same per-call time on both hosts | Higher per-call time, with sys near zero only after switching to tsc | ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) |
| Clock rate changed between runs | Governor, `cycles` vs `ref-cycles`, `turbostat` | Ratio constant | Ratio shifts with load | ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c)) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf)) |
| CPU migration slows the process | Histogram of which CPUs the process ran on | Stays on one CPU | Spread over many CPUs, losing cache warmth and memory locality | ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=583s), 00:09:43) |
| Lock contention | Pin the multithreaded app to one CPU | No speedup | Large speedup (28x in the example) | ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2267s), 00:37:47) |
| Heap growth from giant allocations, a leak, or fragmentation | `pmap -x`, malloc size histogram, malloc vs free counts | No giant sizes, so not allocation size. Balanced counts, so not a leak | Growing heap with balanced counts means fragmentation. A fit-policy change that stops growth confirms it | ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=3012s), 00:50:12) |
| THP would help, or did help | dTLB misses before, `AnonHugePages` after | Low TLB stalls | Stalls high before and falling after the mappings are backed by huge pages | ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1608s), 00:26:48) ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=1106s), 00:18:26) |
| Allocator returns pages | Count madvise calls by behavior | No calls | Value 4 is MADV_DONTNEED (immediate). Value 8 is MADV_FREE (lazy reclaim) | ([TensorFlow Library Performance](https://www.brendangregg.com/blog/2022-04-09/tensorflow-library-performance.html)) |
| A source-identified path causes stalls | `funclatency` on that function | Short per-call times | spa_sync calls taking hundreds to thousands of ms | ([The New Systems Performance](https://www.youtube.com/watch?v=P3SGzykDE4Q&t=573s), 00:09:33) |

For BCC tool package names and paths, see techniques/bcc-tools.

```sh
# group 1
cat /proc/spl/kstat/zfs/arcstats
cat /sys/devices/system/clocksource/clocksource0/current_clocksource
cat /sys/devices/system/clocksource/clocksource0/available_clocksource
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor
cat /sys/kernel/mm/transparent_hugepage/enabled
grep AnonHugePages /proc/PID/smaps_rollup
grep ctxt_switches /proc/PID/status
cat /sys/fs/cgroup/CGROUP/cpu.stat
free -m
ss -ltn
nstat -asz TcpExtListenOverflows TcpExtListenDrops
iostat -xz 1 5
```

```sh
# group 2
# Overhead: negligible to low (counting mode, state queries); each bounded to about 10-15 s.
# PMC events may be missing inside VMs.
mount
pmap -x PID
smartctl -a /dev/DEV
cpupower frequency-info
perf stat -e cycles,ref-cycles,instructions -a -- sleep 10
perf stat -e cpu-migrations,context-switches -p PID -- sleep 10
perf stat -e cs -p PID -I 1000 -- sleep 10
perf stat -e dTLB-load-misses -p PID -- sleep 10
turbostat --interval 5 --num_iterations 3
time perl -e 'for ($i=0;$i<100000;$i++){$j++}'
```

Under intel_pstate the governor semantics differ, so confirm the effective clock with turbostat. Exact TLB walk-cycle event names depend on the CPU. (not from Gregg's material: a note on later Linux changes, still to be confirmed) On kernel 6.8 in a KVM guest, the dTLB-load-misses command prints `<not counted>`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

```sh
# group 2
# Overhead: proportional to event rate; usually low for block and file system events
# at moderate IOPS. Bounded to 10 s. perf record writes $D/perf.data.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
cachestat 1 10
timeout -s INT 10 ext4slower 25
biolatency -m 10 1
biolatency -D 10 1
funclatency -m -d 10 spa_sync
timeout -s INT 10 bpftrace -e 'tracepoint:syscalls:sys_enter_madvise { @[comm, args->behavior] = count(); }'
perf record -o $D/perf.data -e block:block_rq_issue -e block:block_rq_complete -a -- sleep 10
perf record -o $D/perf.data -F 99 -a -g -- sleep 10
rm -r "$D"
```

```sh
# group 2
# Overhead: can be HIGH. Wildcard kprobes over hundreds of functions and uprobes on hot
# user functions (malloc, every function of a large binary) slow the target, and uprobes
# can be slow to attach. Prefer a test system, keep runs to 10-20 s, narrow patterns early.
funccount -d 10 'tcp_*'
timeout -s INT 10 bpftrace -e 'kprobe:tcp_* { @[func] = count(); }'
funccount -d 10 -p PID '/usr/sbin/mysqld:*'
timeout -s INT 10 bpftrace -e 'uprobe:/lib/x86_64-linux-gnu/libc.so.6:malloc /pid == PID/ { @bytes = hist(arg0); }'
timeout -s INT 10 bpftrace -e 'uprobe:/lib/x86_64-linux-gnu/libc.so.6:malloc /pid == PID/ { @malloc = count(); } uprobe:/lib/x86_64-linux-gnu/libc.so.6:free /pid == PID/ { @free = count(); }'
timeout -s INT 10 bpftrace -e 'kprobe:find_ge_pid /comm == "ps"/ { @want[tid] = arg0; } kretprobe:find_ge_pid /@want[tid]/ { printf("asked for %d, got 0x%lx\n", @want[tid], retval); delete(@want[tid]); }'
# Known-workload validation: run a test script with known call counts under bash meanwhile.
funccount -d 10 '/bin/bash:execute_*'
funclatency -m -d 10 /bin/bash:execute_function
```

Notes on this block:

- For a wildcard count, start the count, generate the controlled workload (exactly N operations), and stop. Functions with zero or tiny counts are irrelevant. ([DTrace BoF at LISA10](https://www.youtube.com/watch?v=zdDwYxdZM9M&t=1239s), 00:20:39) ([DTrace BoF at LISA10](https://www.youtube.com/watch?v=zdDwYxdZM9M&t=1772s), 00:29:32)
- With the known test program, the bash functions that counted exactly 7 and 21 identified the function-call and builtin paths. (BPF Performance Tools, ch. 12 Languages, 12.4.1-12.4.3)
- The find_ge_pid one-liner reproduces a 2019 production case with no stated kernel version, so its relevance today is unknown. ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf))

```sh
# group 3
# Clocksource experiment: canary host first, watch production latency graphs.
cat /sys/devices/system/clocksource/clocksource0/current_clocksource
echo tsc > /sys/devices/system/clocksource/clocksource0/current_clocksource
# Rollback (immediate): echo OLDSOURCE > /sys/devices/system/clocksource/clocksource0/current_clocksource
# Persist only after the canary proves it: boot parameter clocksource=tsc; remove it to roll back.
```

```sh
# group 3
# Fix the clock rate for repeatable comparisons.
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor
cpupower frequency-set -g performance
# Rollback: cpupower frequency-set -g OLDGOVERNOR
```

```sh
# group 3
# Pinning and NUMA binding experiments (diagnostic, not fixes).
taskset -cp PID
taskset -cp 0 PID
# Rollback: taskset -cp OLDCPULIST PID   (OLDCPULIST from the first command)
taskset -c 0 CMD
numactl --cpunodebind=0 --membind=0 CMD
# Rollback: restart CMD without taskset or numactl
```

```sh
# group 3
# Lab only: exaggerate process count to test a per-process scaling cost.
for i in $(seq 3000); do sleep 600 & done
# Rollback: kill $(jobs -p)   (they also exit by themselves after 600 s)
```

These group 3 blocks implement the clocksource canary, governor pinning, migration and NUMA binding, and the process-count scaling test described above. ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) ([Sloth Cloud Instance](https://www.brendangregg.com/blog/2018-05-19/sloth-cloud-instance.html)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c)) ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o)) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=2304s), 00:38:24) ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2267s), 00:37:47) ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/prstatvstop.html))

## Microbenchmarks as cheap experiments

- To test whether one call got slower, call it in a tight loop (for example 100 million times), time the run, and divide by the iteration count. ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
- Compile at -O0 or add a cheap side effect, then disassemble the binary to confirm the compiler kept the loop. ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) (Systems Performance 2e, ch. 12 Benchmarking, 12.3.6)
- When the per-call cost is tens of nanoseconds, partially unroll the loop so that loop overhead does not inflate the result. ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
- Ask whether the CPU special-cases the instruction under test, and try several instruction variants. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1561s), 00:26:01)
- Simplify with care. A Perl or Python loop still exercises the interpreter build, libc and malloc. For pure CPU comparisons use a tight NOP loop, pin it, and disable turbo. ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=739s), 00:12:19)
- Keep small load generators that each produce one known workload, and small go-to scripts that answer one recurring question with yes or no. ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=737s), 00:12:17) ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1231s), 00:20:31) ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1896s), 00:31:36)
- For full benchmark discipline, see methods/active-benchmarking.

## Overhead and safety rules

- Tracing cost scales with the event rate. Low-rate probes are cheap. At a million or more events per second, look for a lower-rate event that answers the same question. ([The New Systems Performance](https://www.youtube.com/watch?v=P3SGzykDE4Q&t=1180s), 00:19:40)
- Heavy instrumentation measures a different system: a process slowed 1000x gives precise timings of the wrong thing. Prefer sampling or in-kernel aggregation. ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=2166s), 00:36:06)
- Experiments that an agent runs in production should cost under about 0.1%. Weigh the observer effect, crash risk, where the tool binary came from, and exposure of customer data. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=2027s), 00:33:47)
- Attaching gdb -p halts the target and carries risk, so keep it as a last resort. Writing registers or forcing returns belongs in a lab only. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1656s), 00:27:36) ([gdb Debugging Full Example (Tutorial): ncurses](https://www.brendangregg.com/blog/2016-08-09/gdb-example-ncurses.html))
- Destructive experiments such as shrinking memory, flushing caches or changing tunables need agreement and usually belong off production. (Systems Performance 2e, ch. 7 Memory, 7.4.10) ([What is Observability](https://www.brendangregg.com/blog/2021-05-23/what-is-observability.html))
- Tune last, and only with observational or benchmark evidence. The exception is an area too hard to observe, where flipping the tunable may be the most practical experiment once the production risk has been weighed. ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=1954s), 00:32:34) ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY)) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY))
- When the problem is urgent, test with dynamic tracing right away, without a restart, and accept a small overhead. Later, turn what you learned into cheaper built-in metrics. ([The New Systems Performance](https://www.youtube.com/watch?v=P3SGzykDE4Q&t=1253s), 00:20:53)

## Validating agent findings (newest sources)

- Re-slice the results by stack layer. An empty layer, such as no kernel or hypervisor items, usually means the agent never looked there. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=821s), 00:13:41) ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1716s), 00:28:36)
- Agents may stop early on raw profile text. Ask whether all the data was processed, and supply a summary along with the raw data. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=648s), 00:10:48)
- Use a summary to find things, not to prove them: check each significant claim against the saved raw output before stating it (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- Grade skills on about 100 labs with known answers. Run each in one session and score it in a separate session, with no earlier results, lab source, history or shared results pages. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1792s), 00:29:52)
- Treat a surprisingly high score as suspect. An 86% grade was contaminated because the agent read earlier results from a shared wiki. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1895s), 00:31:35) ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=1236s), 00:20:36)
- Have humans review the trade-offs before an agent-found fix ships. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=2347s), 00:39:07)

## Traps

- Changing several factors at once, or not reverting a change that did not help. (Systems Performance 2e, ch. 2 Methodologies, 2.5.6)
- Treating an unvalidated metric or tracing script as evidence. Subtly wrong numbers steer decisions for months, and wrong data is worse than no data. ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html)) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=1755s), 00:29:15) ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o))
- Trusting a metric because it is popular, old or vendor-supplied. Driver counters, /proc/stat and benchmark tools have all been wrong. ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=3154s), 00:52:34) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=543s), 00:09:03) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=729s), 00:12:09)
- Only observing when a cheap experiment would settle the question, or experimenting without observing what the experiment actually does. ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) ([What is Observability](https://www.brendangregg.com/blog/2021-05-23/what-is-observability.html))
- Skipping the profile because "we already know", or explaining away a contradicting counter. ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=314s), 00:05:14) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=466s), 00:07:46)
- Stopping at the first finding or a matching magnitude, without quantifying its share or explaining its cause. (Systems Performance 2e, ch. 2 Methodologies, 2.3.6) (Systems Performance 2e, ch. 16 Case Study, 16.1.3) ([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4&t=1393s), 00:23:13)
- Testing outlier hypotheses with averages, which hide modes and rare multi-second events. ([DRAM Latency](https://www.brendangregg.com/blog/2009-02-06/dram-latency.html)) ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=2376s), 00:39:36)
- Concluding "no effect" from a change that never took effect (a restart was needed, new mappings were needed, or the app overrode the setting). ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1672s), 00:27:52) ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1135s), 00:18:55)
- Rejecting a hypothesis after one failed reproduction, or skipping the control run. ([Shouting in the Datacenter (making of)](https://www.youtube.com/watch?v=lMPozJFC8g0&t=164s), 00:02:44) ([Shouting in the Datacenter (making of)](https://www.youtube.com/watch?v=lMPozJFC8g0&t=262s), 00:04:22)
- Comparing PMC ratios or benchmarks across runs that differ in clock rate, compiler or library versions. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c)) ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o))
- Changing the environment without evidence, for example altering TERM during a crash hunt, which did not help. ([gdb Debugging Full Example (Tutorial): ncurses](https://www.brendangregg.com/blog/2016-08-09/gdb-example-ncurses.html))

## Conflicts and changes

- **Black-box inference.** In the 1990s, inference by experiment was the main expert technique. By the 2010s, source access and dynamic tracing had made it a fallback. The 2009 talk puts experimentation at about half of performance skill, while the 2013 talk says reading the source is faster and more reliable when you can. This file uses source and tracing first and experiment-only inference as the fallback. ([The New Systems Performance](https://www.youtube.com/watch?v=P3SGzykDE4Q&t=249s), 00:04:09) ([The New Systems Performance](https://www.youtube.com/watch?v=P3SGzykDE4Q&t=292s), 00:04:52) (undated) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=737s), 00:12:17) (2009) ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=517s), 00:08:37) (2013)
- **When to apply the method.** The 2020 book applies it once a suspect exists. The 2012 talk reserves it for harder problems that cheaper methods have not explained. These are compatible, and the file uses both. (Systems Performance 2e, ch. 2 Methodologies, 2.5.6) (2020) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=2543s), 00:42:23) (2012)
- **Speedup arithmetic.** The 2020 book estimates about 9x for serving 9 ms of synchronous disk time in a 10 ms request from DRAM. The 2010 talk swaps the disk for flash at about 0.1 ms and gets 10 ms to 1.1 ms, about 9x. The 2013 workshop says 9x or 10x. The file states 9x to 10x as an upper estimate and requires re-measuring. (Systems Performance 2e, ch. 2 Methodologies, 2.8) (2020) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=533s), 00:08:53) (2010) ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=102s), 00:01:42) (2013)
- **Clocksource.** A 2014 result on Xen showed tsc more than 20x faster on a time-call microbenchmark and 43% lower write latency. A 2019 test found kvm-clock about 20% slower than tsc, and AWS advised kvm-clock on Nitro in 2021. All appear in the same 2021 post. The file uses the newer guidance and tests on the current platform. ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) (2021 post covering 2014 and 2019+)
- **Kprobe-based tools.** The 2013 talk warns that kernel-function probes change meaning across versions. Page cache functions have since moved to folios. The file requires re-validating cachestat and similar tools on every kernel. ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=1668s), 00:27:48) (2013) (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Debuginfo.** Manual struct digging and full kernel debuginfo (2013-2014) are replaced on 5.x kernels by BTF, used through `bpftrace -lv` or `pahole`. The file uses BTF. ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=1364s), 00:22:44) (2013) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=2706s), 00:45:06) (2014)
- **PMCs in the cloud.** PMCs were unavailable on EC2 in 2014, but many current instance types expose them. The file treats PMCs as usually available, while noting they may be missing in VMs. ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=3053s), 00:50:53) (2014) (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **The intermittent ps bug.** This 2019 case narrowed the failure down to find_ge_pid() sometimes returning NULL rather than the next struct pid. The source shows the idr_get_next code and a Sept 2017 RFC patch that swaps the PID bitmap for the IDR API, but it does not say the bug was traced to that change, and Gregg says he will keep digging after the keynote. The file keeps the method and drops any claim that the bug is current. ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf)) (2019)
- **gdb on live processes.** The 2016 blog treats register writes as risky and lab-only. SREcon26 (undated, newest) calls gdb -p risky because it halts the application, so only a last resort. The file follows both. ([gdb Debugging Full Example (Tutorial): ncurses](https://www.brendangregg.com/blog/2016-08-09/gdb-example-ncurses.html)) (2016) ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1656s), 00:27:36) (undated, newest)
- **Production experiment limits.** The 2021 blog opens every engagement with observability tools alone. SREcon26 adds a cost ceiling of about 0.1% for agent experiments. The file applies both. ([What is Observability](https://www.brendangregg.com/blog/2021-05-23/what-is-observability.html)) (2021) ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=2027s), 00:33:47) (undated, newest)
- **Platform of the original cases.** The 2007-2012 cases used DTrace or Analytics on Solaris and illumos (the shouting demo, the Surge allocator case, the L2ARC and DRAM heat maps). The file gives Linux equivalents: BCC, bpftrace, perf and ftrace. ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo)) (2012) ([L2ARC Screenshots](https://www.brendangregg.com/blog/2009-01-30/l2arc-screenshots.html)) (2009) ([Shouting in the Datacenter](https://www.youtube.com/watch?v=tDacjrSCeq4&t=29s), 00:00:29) (2008 demo)
- **Vibration.** The making-of talk ties the vibration to spinning disks and fans in a JBOD with loose brackets. ([Shouting in the Datacenter (making of)](https://www.youtube.com/watch?v=lMPozJFC8g0&t=129s), 00:02:09) (undated) It does not carry over to SSD or NVMe, so the file limits the lesson to spinning disks. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Effective clock.** The 2014 talk read MSRs through its own showboost tool to see the true clock under Turbo Boost. The file confirms the effective clock with turbostat. ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=1561s), 00:26:01) (2014)
- **bpftrace map delete syntax.** The original find_ge_pid one-liner saved `@nr[tid] = arg0` and later ran `delete(@nr[tid])`. ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf)) On bpftrace 0.20.2 the single-argument form `delete(@want[tid])` works, while `_ = delete(@want, tid)` and `delete(@want, tid)` are rejected. The one-liner uses `delete(@want[tid]);`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
