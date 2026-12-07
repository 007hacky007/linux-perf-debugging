# Writing Performance Reports and Presenting Results

## When to load this file
- Writing up a finding, benchmark, regression, handoff or postmortem.
- Reviewing a performance claim from another team or a vendor.
- Choosing charts, summary statistics or a dashboard design.
- Formatting or sanity-checking an AI agent's optimization report.

## 1. First: what every finding must contain

Check each item before you write, and collect anything missing.

1. **Magnitude, in time.** State how much latency or runtime the issue costs, as a share of user-visible request time. A problem that is located but not quantified tends to stall, because nobody prioritizes the fix. ([Brendan Gregg on DTrace Part 3](https://www.youtube.com/watch?v=BEJHIugTq0A&t=243s), 00:04:03) (Systems Performance 2e, ch. 2 Methodologies, 2.3.1-2.3.2)
2. **Request path or not.** Say whether the measured latency is synchronous to the request. Async write-back, prefetch and pipelined TCP can show high per-event latency that no thread waits on. ([Breaking Down MySQL/Percona Query Latency with DTrace  2](https://www.youtube.com/watch?v=Zdws5vm7gRo&t=9s), 00:00:09) (Systems Performance 2e, ch. 2 Methodologies, 2.8)
3. **Limiter plus evidence.** Name the factor that capped the result. Attach tool output, captured during the run, that proves it, for example per-thread CPU output showing that a one-thread benchmark was CPU-bound. A bare number is data, not information. ([Active Benchmarking](https://www.brendangregg.com/activebenchmarking.html)) (Systems Performance 2e, ch. 12 Benchmarking, 12.3.2) ([Episode 065: 8,000,000 Mogofoo-ops](https://www.youtube.com/watch?v=69RMuhFl1n8&t=2175s), 00:36:15)
4. **Ask why the result is X and not 10 times X.** A single benchmark can take 1-2 weeks to debug. ([Evaluating the Evaluation: A Benchmarking Checklist](https://www.brendangregg.com/blog/2018-06-30/benchmarking-checklist.html)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=3161s), 00:52:41)
5. **What was ruled out.** Give measured shares, such as "file system time is under 5% of query time". Excluding components is progress. (Systems Performance 2e, ch. 2 Methodologies, 2.5.6-2.5.7)
6. **Diagnosis class.** State whether it is *load* (the client or application does too much, or the wrong thing) or *architecture* (configuration, a bug, or one undersized component). ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf)) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=242s), 00:04:02)
7. **A decidable recommendation.** Either fix the load at its source, or buy the specific short component (CPU, read cache, write log device). Never write a generic "add more disks". ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf))
8. **Kind of win.** Label each item. Removing unnecessary work, such as an abusive client or a file hit far too often, often gives 2x to 20x. Latency tuning typically gives about 5 to 10%. ([DTrace Intro](https://www.brendangregg.com/Slides/dtrace_topics_intro.pdf)) ([Brendan Gregg on DTrace Part 3](https://www.youtube.com/watch?v=BEJHIugTq0A&t=15s), 00:00:15)
9. **Ownership.** Some wins bring no speedup. Their value is a measured cost that ends cross-team blame and lets the owning layer justify the fix. ([Brendan Gregg on DTrace Part 3](https://www.youtube.com/watch?v=BEJHIugTq0A&t=95s), 00:01:35) ([DTrace Intro](https://www.brendangregg.com/Slides/dtrace_topics_intro.pdf))
10. **Status.** Report "root cause known" separately from "fixed" and from "deployed", because finding the cause is usually the slowest part. You may add "verified" for a fix that was re-measured after deployment (section 2) (lab check pending). ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=248s), 00:04:08) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=220s), 00:03:40) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
11. **Unchecked assumptions.** When time is short, list them as follow-ups: the tool has no bugs, the disk test reached the disks, load was driven to the limit, the workload is relevant. A result studied for less than about a week is probably wrong. (Systems Performance 2e, ch. 12 Benchmarking, 12.1.3)
12. **Coverage gaps.** Name what the evidence cannot show: resources that were not measured, missing symbols, lost samples, permission limits and background noise (lab check pending). ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill)) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
13. **Provenance.** Never present a side experiment or a later reproduction as data captured during the incident. Label the source of every artifact (lab check pending). ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))

Fill in this minimal skeleton, then copy interesting command-line output straight into the ticket or share it with colleagues (lab check pending). (Systems Performance 2e, ch. 2 Methodologies, 2.3.1-2.3.2) ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=660s), 00:11:00) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill)) ([SiyuanSun0736/perf_skill](https://github.com/SiyuanSun0736/perf_skill))

```text
Finding:      <one line, in time units: "X costs N ms of M ms per request (P%)">
In req path:  yes/no (sync vs async evidence)
Limiter:      <resource/code path> - evidence: <tool, interval, artifact path>
Ruled out:    <components with measured share>
Not measured: <resources, symbols, lost samples, permissions>
Class:        load | architecture
Win type:     unnecessary work | latency tuning | ownership only
Estimate:     <arithmetic shown> (observation) or <before/after> (experiment)
Status:       root cause known | fixed | deployed | verified
Next step:    <fix with tradeoff, or the next measurement>
Open checks:  <unverified assumptions>
Environment:  <kernel, CPU, config, versions; ISO 8601 date measured>
```

## 2. Quantify the win

- **Observation-based estimate.** Pick a trusted time metric and measure how request time divides into components. Estimate the gain from removing one component, show the arithmetic, and never claim more than that component's share. ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=464s), 00:07:44) ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=79s), 00:01:19)
  - Example: a 10 ms request spends 9 ms on disk. Served from DRAM at about 10 us, it takes about 1.01 ms, roughly 9x. Count only synchronous latency. (Systems Performance 2e, ch. 2 Methodologies, 2.8)
- **Experiment-based result.** Apply the change, then compare before and after with the same reliable metric. In the example, added DRAM took average transaction latency from 10 ms to 2 ms, 5x. The result is no better than the metric. ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=464s), 00:07:44)
- **Show that the cause explains the regression.** For a 3x CPU rise, a cause worth about 12% of CPU is too small. One worth about 66% explains it. (Systems Performance 2e, ch. 2 Methodologies, 2.3.6)
- **Never turn IOPS, throughput or packet counts into a speedup.** A drop from 100 to 10 IOPS can still be slower, for example when sequential I/O becomes random on a rotational disk. ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=126s), 00:02:06)
- **Caches.** Do not compare caches by hit ratio alone. Report misses per second, and runtime = hits × hit latency + misses × miss latency. (Systems Performance 2e, ch. 2 Methodologies, 2.3.14)
- **Comparison point.** Give efficiency as cycles per operation, compared with similar implementations or protocols. A lone absolute figure cannot be judged. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1826s), 00:30:26) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1669s), 00:27:49)
- **Fleet scale and growth.**
  - Fleet win = local win × share of infrastructure affected. For example, 5% on 40% of the fleet is about 2% overall. ([When to Hire a Computer Performance Engineering Team (2025) part 1 of 2](https://www.brendangregg.com/blog/2025-08-04/when-to-hire-a-computer-performance-engineering-team-2025-part1.html))
  - Report cost per user or per request. A 5% yearly win compounds to about 28% after five years. ([When to Hire a Computer Performance Engineering Team (2025) part 1 of 2](https://www.brendangregg.com/blog/2025-08-04/when-to-hire-a-computer-performance-engineering-team-2025-part1.html))
  - Count enablement wins too, such as self-service flame graphs.

  ([When to Hire a Computer Performance Engineering Team (2025) part 1 of 2](https://www.brendangregg.com/blog/2025-08-04/when-to-hire-a-computer-performance-engineering-team-2025-part1.html))
- **Money.**
  - Rank candidates by a flame graph frame's width × annual compute spend. ([Reducing AI Costs Through an Open AI Ecosystem](https://www.brendangregg.com/Slides/6Degrees_AIOpenEcosystem.pdf))
  - Express cost comparisons as performance per price, so that bigger is better. A five-year capital cost is the traditional basis. (Systems Performance 2e, ch. 12 Benchmarking, 12.1.1; 12.1.2)

### Choosing which fixes to propose
- **Rank by kind of win.** Eliminating work beats tuning it. A useful order is the Hanson and Crain mantras (lab check pending): don't do it; do it, but don't do it again (cache); do it less; do it later; do it when they're not looking; do it concurrently; do it cheaper. ([DTrace Intro](https://www.brendangregg.com/Slides/dtrace_topics_intro.pdf)) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
- **Fix at the source of the load.** Changing the calling code is often cheaper than tuning a lower layer. Still search every layer, because an empty kernel layer is usually a search gap. ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf)) ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=821s), 00:13:41)
- **Tradeoff and test.** State the tradeoff of each proposed change and how it will be tested. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=789s), 00:13:09) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))

### Verifying a fix before reporting it
- **Same metric, same load.** Re-measure with the same trusted time metric and the same instruments that produced the evidence, and show before and after. A quick counter or throughput check is not the experiment result. ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=464s), 00:07:44) ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=126s), 00:02:06) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
- **Confirm the change applied.** Check it before you report any result (section 4, item 10). ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1597s), 00:26:37)
- **Predicted movement.** The user-facing latency and the suspected resource should improve together, as predicted. If only the resource moved, the application gain is unproven (lab check pending). For example, CPU fell by N cores but latency and traffic were not measured. ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=184s), 00:03:04) ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill)) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- **Side effects.** Report the error rate, correctness checks and tail latency next to the gain. Check neighbouring workloads for regressions. (Systems Performance 2e, ch. 12 Benchmarking, 12.3.10) ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))
- **Comparability.** Compare only like with like: the same kernel, machine, CPU count, boot, process instance, profiling settings and averaging window. Flag any mismatch instead of quoting a delta (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- **Deltas.** Give absolute and relative deltas, and no relative delta when the baseline is zero (lab check pending). Never assume that lower is better. ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab)) ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=126s), 00:02:06)
- **Verdict.** Close with one of: improvement supported, regression supported, no clear difference, or insufficient evidence. For "verified", state the measurement and the observation window (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab)) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
- **Profiles.** Compare before and after profiles with differential flame graphs (section 10), not with a text diff of percentage reports. ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html))
- **Iterate.** One dominant bottleneck masks others. After each fix, re-profile and re-rank instead of working down the old list (lab check pending). ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))

## 3. Benchmark reports: disclosure checklist

| Item | What to state |
|---|---|
| Latency | Give latency with every IOPS or throughput figure. Extra threads raise IOPS only through queueing, until latency becomes unusable. ([A quarter million NFS IOPS](https://www.brendangregg.com/blog/2008-12-02/a-quarter-million-nfs-iops.html)) (Systems Performance 2e, ch. 12 Benchmarking, 12.3.7) |
| Headline number | Use the highest throughput at a latency a customer would accept. About 990K IOPS at 5 ms beats about 1M IOPS at more than 50 ms. (Systems Performance 2e, ch. 12 Benchmarking, 12.3.7) |
| Sustained, not peak | Average over minutes to tens of minutes, and use about 15 minutes for variable writes. Show any peak next to the sustained figure. ([Up to 2 Gbytes/sec NFS](https://www.brendangregg.com/blog/2008-12-15/up-to-2gbs-nfs.html)) ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html)) |
| Errors | Give the failure percentage. Failed requests such as HTTP 500s often finish faster and inflate results, and a completed run did not necessarily succeed. ([Evaluating the Evaluation: A Benchmarking Checklist](https://www.brendangregg.com/blog/2018-06-30/benchmarking-checklist.html)) (Systems Performance 2e, ch. 12 Benchmarking, 12.3.10) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=2666s), 00:44:26) |
| Variance | Run about 10 times. Give stddev, percentiles, the full latency distribution and an error margin. Note perturbations such as cron jobs, GC and noisy neighbors. ([Evaluating the Evaluation: A Benchmarking Checklist](https://www.brendangregg.com/blog/2018-06-30/benchmarking-checklist.html)) (Systems Performance 2e, ch. 12 Benchmarking, 12.3.9) |
| Cloud | Test several instances per type and report the median or the distribution. (Systems Performance 2e, ch. 12 Benchmarking, 12.1.3) |
| Hardware parity | Record the instance type or hardware class of every compared system. A mismatch was the first flaw found in a third-party report. ([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4&t=1132s), 00:18:52) |
| Target config | Give CPUs and sockets used, DRAM, disks and RAID, NICs and MTU, mount options (noatime) and record size. If it was not a maximum configuration, say so and relate it to the maximum. ([CIFS at 1 Gbyte/sec](https://www.brendangregg.com/blog/2009-03-03/cifs-at-1gbs.html)) ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html)) |
| Client and load generator | Give the client and network topology, keep-alive settings, and whether the load client saturated (ab is single-threaded). ([Performance Testing the 7000 series, part 1 of 3](https://www.brendangregg.com/blog/2009-03-23/performance-testing-the-7000-series1.html)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=2941s), 00:49:01) |
| Workload | Give client and thread counts, access pattern, I/O size, working set versus cache size, and single node versus cluster. ([A quarter million NFS IOPS](https://www.brendangregg.com/blog/2008-12-02/a-quarter-million-nfs-iops.html)) (Systems Performance 2e, ch. 12 Benchmarking, 12.4) |
| Software and build | Give software and firmware versions, OS, compiler version, flags, and 32- versus 64-bit. Disclose edited benchmark flags. Unequal builds measure the makefile. ([Compilers Love Messing With Benchmarks](https://www.brendangregg.com/blog/2014-05-02/compilers-love-messing-with-benchmarks.html)) ([Episode 065: 8,000,000 Mogofoo-ops](https://www.youtube.com/watch?v=69RMuhFl1n8&t=2323s), 00:38:43) |
| Profiled build | For CPU profiles, state that the build was optimized and had no sanitizers, that symbols were present, and that it ran under representative load. If source-line mapping was unavailable, say so (lab check pending). ([caomengxuan666/perf-skills](https://github.com/caomengxuan666/perf-skills)) ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills)) |
| Layer tested | Say whether file system I/O (buffered, cache included) or the raw device (`--direct=1` or a block device) was measured. Applications mostly see the file system. ([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4&t=1147s), 00:19:07) |
| Measurement point | Prefer server-side numbers, because client caching inflates client-side ones. ([A quarter million NFS IOPS](https://www.brendangregg.com/blog/2008-12-02/a-quarter-million-nfs-iops.html)) ([CIFS at 1 Gbyte/sec](https://www.brendangregg.com/blog/2009-03-03/cifs-at-1gbs.html)) |
| Byte labels | Label wire bytes (headers, ACKs) apart from payload. Label back-end bytes apart from logical bytes, because mirroring doubles device writes. ([CIFS at 1 Gbyte/sec](https://www.brendangregg.com/blog/2009-03-03/cifs-at-1gbs.html)) ([My Sun Storage 7310 perf limits](https://www.brendangregg.com/blog/2009-05-27/my-sun-storage-7310-perf-limits.html)) |
| Best case | Pair cached, 1 MB I/O or many-NIC runs with a realistic run. Label 1-byte IOPS as a ceiling only. Treat vendor hero figures as upper bounds. ([Up to 2 Gbytes/sec NFS](https://www.brendangregg.com/blog/2008-12-15/up-to-2gbs-nfs.html)) (Systems Performance 2e, ch. 12 Benchmarking, 12.1.3) |
| Node scope | Report per-node figures and flag cluster aggregates. Never scale a single-node result by the node count. ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html)) |
| Competitors | Tune competitors properly. Show results to engineering before release to catch self-misconfiguration. Avoid vague "2x faster" claims. (Systems Performance 2e, ch. 12 Benchmarking, 12.1.3) ([Evaluating the Evaluation: A Benchmarking Checklist](https://www.brendangregg.com/blog/2018-06-30/benchmarking-checklist.html)) |
| Date | Date every number and expect it to expire. One software update shifted results about 5%. Re-test rather than reuse. ([My Sun Storage 7310 perf limits](https://www.brendangregg.com/blog/2009-05-27/my-sun-storage-7310-perf-limits.html)) (Systems Performance 2e, ch. 2 Methodologies, 2.3.7) |

Build details matter. On identical hardware, flags alone moved Dhrystone about 64% and the gcc version moved it about 43% (2014-era gcc). ([Compilers Love Messing With Benchmarks](https://www.brendangregg.com/blog/2014-05-02/compilers-love-messing-with-benchmarks.html)) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf))

## 4. Sanity checks before you publish (or when reviewing)

1. **Link arithmetic.** Ops/s × I/O size must fit the link. One GbE carries about 119-120 MB/s per direction, and 10 GbE about 1.16 GiB/s. Total bytes ÷ run time must match the reported throughput. (Systems Performance 2e, ch. 12 Benchmarking, 12.3.8) ([Up to 2 Gbytes/sec NFS](https://www.brendangregg.com/blog/2008-12-15/up-to-2gbs-nfs.html))
2. **Physically impossible numbers.** Checking for broken limits is a sanity test that has refuted many benchmarks; network limits are the easiest to check. ([Evaluating the Evaluation: A Benchmarking Checklist](https://www.brendangregg.com/blog/2018-06-30/benchmarking-checklist.html))
3. **Validate before statistics** ("iostat first, R later"). Careful statistics on invalid data lend false conclusions credibility. ([Active Benchmarking](https://www.brendangregg.com/activebenchmarking.html))
4. **Run-to-run shape.** A stable system run daily for weeks draws a nearly flat line. Moderate swings point to interference. Order-of-magnitude swings almost always point to a measurement or processing bug. ([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4&t=1201s), 00:20:01) ([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4&t=1228s), 00:20:28)
5. **Error size to cause.** An error near 1000x suggests a dropped unit prefix. An error of 10x or 100x suggests a lost or shifted decimal point. ([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4&t=1365s), 00:22:45)
6. **Check the report pipeline.** A firm's fio wrapper stripped unit suffixes, mixing B/s and KB/s for swings of about 1000x. It also deleted decimal points, so 1.6 became 16. Bugs stack, so keep looking after the first one. ([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4&t=1335s), 00:22:15) ([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4&t=1405s), 00:23:25)
7. **Read the wrapper.** If server, client and tool all check out but the numbers are absurd, read the wrapper and report script line by line. ([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4&t=1279s), 00:21:19)
8. **Parse safely.** A script stripped the K from KB/s and the decimal points, so bytes/s and KB/s values were mixed and 1.6 became 16. ([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4))
9. **Do not project headroom.** "67% CPU, so 1.5x left" fails when another resource caps first. Report the remainder as untested. ([Up to 2 Gbytes/sec NFS](https://www.brendangregg.com/blog/2008-12-15/up-to-2gbs-nfs.html))
10. **Before writing "no gain", verify that the change applied.** An agent enabled THP in a live process and saw no gain, but smaps showed only 4% huge-page coverage (`AnonHugePages`). ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1700s), 00:28:20) ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=1106s), 00:18:26)
11. **Cross-check against a predictive metric**, such as TLB stall cycles. If it disagrees with the result, question how the change was applied. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1633s), 00:27:13)
12. **Observer effect.** Discard timings taken while a high-overhead tracer such as strace was attached. Document the overhead of any tool you ship. (Systems Performance 2e, ch. 12 Benchmarking, 12.3.2) ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1597s), 00:26:37)
13. **Monitoring agents.** Some commercial agents exceed 10% overhead and cause latency outliers. Retest with them disabled. ([When to Hire a Computer Performance Engineering Team (2025) part 1 of 2](https://www.brendangregg.com/blog/2025-08-04/when-to-hire-a-computer-performance-engineering-team-2025-part1.html))
14. **Counters.** Present only verified metrics (known workload, second tool, source reading) as facts, and the rest as clues. Kernel counters can be buggy; a NIC byte counter was. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=1535s), 00:25:35) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=729s), 00:12:09)
15. **Interval deltas, not since-boot totals.** For example, do not quote vmstat's first line. Legacy (net-tools): raw `netstat -s` prints since-boot totals; on current Linux, diff /proc/net/snmp and /proc/net/netstat snapshots instead (section 10). ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c)) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf))
16. **Benchmark paradox.** A challenger that must win several coin-toss-quality benchmarks has poor odds (about 12% for three). Accuracy matters most when a migration is at stake. ([Episode 065: 8,000,000 Mogofoo-ops](https://www.youtube.com/watch?v=69RMuhFl1n8&t=1638s), 00:27:18)
17. **Reviewing others' reports.** Ask which tools ran during the test, and see their output. Scores alone are unverified, and a final graph alone is suspect. Most received reports are flawed, and refuting one can take weeks. ([Active Benchmarking](https://www.brendangregg.com/activebenchmarking.html)) ([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4&t=1111s), 00:18:31)

Review checklist for a received claim: clustering; cost and availability; target and client config; network topology; threads, access pattern, I/O size; working set; measurement point; whether target or clients saturated; provenance; averaging interval; latency. ([A quarter million NFS IOPS](https://www.brendangregg.com/blog/2008-12-02/a-quarter-million-nfs-iops.html)) (Systems Performance 2e, ch. 12 Benchmarking, 12.4)

## 5. Statistics to put in the report

| Report this | Why / trap |
|---|---|
| The distribution, percentiles and max, not the mean alone | Over 95% of surveyed production latency distributions had six-sigma outliers, and at least 20% had more than one mode. ([Frequency Trails: What the Mean Really Means](https://www.brendangregg.com/FrequencyTrails/mean.html)) (Systems Performance 2e, ch. 2 Methodologies, 2.8) |
| Check for multiple modes first | Cache hit versus miss and fast versus slow path are common. The mean can fall between modes and describe no real request. ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=329s), 00:05:29) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=433s), 00:07:13) |
| Summary set: mean, stddev, p50, p99, min, max | A gap between mean and median signals a tail, but it may not detect bimodality. ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=288s), 00:04:48) ([Frequency Trails: What the Mean Really Means](https://www.brendangregg.com/FrequencyTrails/mean.html)) |
| Max on its own line | Even p99.9 can conceal how far the tail reaches. ([Frequency Trails: Outliers](https://www.brendangregg.com/FrequencyTrails/outliers.html)) |
| Median and MAD for the bulk; maxsigma = (max - mean) / stddev | A maxsigma of 6 or more shows that outliers exist. Judge their impact against a domain threshold, e.g. 50 ms for disk I/O. ([Frequency Trails: Outliers](https://www.brendangregg.com/FrequencyTrails/outliers.html)) |
| Name the statistic | A trimmed mean sits close to the median. Say exactly which statistic each number is. ([Frequency Trails: What the Mean Really Means](https://www.brendangregg.com/FrequencyTrails/mean.html)) |
| Coefficient of variation (stddev ÷ mean) | Stddev alone means little. CoV compares variability across unrelated datasets. (Systems Performance 2e, ch. 2 Methodologies, 2.8) |
| Harmonic mean for rates; geometric mean for per-layer gains | The arithmetic mean is wrong for rates over fixed work. Weight by size when the parts differ. (Systems Performance 2e, ch. 2 Methodologies, 2.8) ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=168s), 00:02:48) |
| Average together with count and max | One slow query among 5,000/s barely moves the mean. A spike may mean everything slowed, or that one slow query ran alone. ([Breaking Down MySQL/Percona Query Latency with DTrace  2](https://www.youtube.com/watch?v=Zdws5vm7gRo&t=296s), 00:04:56) ([Breaking Down MySQL/Percona Query Latency with DTrace  2](https://www.youtube.com/watch?v=Zdws5vm7gRo&t=380s), 00:06:20) |
| The averaging interval | A one- or five-minute average near 80% CPU can hide CPUs flatlining at 100%. Back up "only 80% CPU" with per-second data. (Systems Performance 2e, ch. 2 Methodologies, 2.8) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=2299s), 00:38:19) |
| Sub-second data for burst hypotheses | Resolution of 10 to 100 ms is increasingly needed. ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=1239s), 00:20:39) |
| Per-CPU or per-device values | One of 16 CPUs going from 0 to 100% moves the average only 6.25%. Use per-component tables (`mpstat -P ALL 1`). ([Utilization Heat Maps](https://www.brendangregg.com/HeatMaps/utilization.html)) ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=382s), 00:06:22) |
| Rare percentiles as frequencies | Multiply p99.9 by the event rate. With fan-out to many dependencies, users reach the tail often. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c)) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf)) |
| Damped values, labeled | The 1, 5 and 15 minute load averages are exponentially damped moving sums that weight recent history more. ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=257s), 00:04:17) |
| Rolling reports | Use per-interval or EWMA statistics with a minimum event count per interval. ([Frequency Trails: Outliers](https://www.brendangregg.com/FrequencyTrails/outliers.html)) |
| Zero versus no data | Keep these visibly distinct. ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf)) |

Adding max, stddev or p99 lines to an average graph still discards the distribution's shape. Summary statistics quietly assume normality. ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=455s), 00:07:35) ([Breaking Down MySQL/Percona Query Latency with DTrace  2](https://www.youtube.com/watch?v=Zdws5vm7gRo))

## 6. Choose the presentation

**Primary metrics.** Latency drives workload analysis: is there an issue, where is it, did the fix work. Utilization drives capacity planning, because latency rises only once queueing begins. IOPS, throughput, offset and size are secondary. ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=184s), 00:03:04) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=1693s), 00:28:13) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=99s), 00:01:39)

**Least verbose view first.** Start with a distribution or heat map. Then use per-second averages with count and max. Use per-event output last; it runs to thousands of lines per second, so save it and sort it offline. ([Breaking Down MySQL/Percona Query Latency with DTrace  2](https://www.youtube.com/watch?v=Zdws5vm7gRo&t=252s), 00:04:12)

| Question | Use | Notes |
|---|---|---|
| Latency over time | Latency heat map: time on x, latency buckets on y, count as color | Each per-interval histogram (`biolatency -T`, BPF map) is one column. Shows modes, outliers, and whether a band persists. ([Heat Maps](https://www.brendangregg.com/heatmaps.html)) (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.1.2) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=260s), 00:04:20) |
| Utilization across many CPUs, disks or hosts | Utilization heat map: utilization bands on y, device count as color | Color by rank so the idle band does not wash out the rest. Use many bands for a data center, and fewer (ten 10% bands) for few devices such as one 16-CPU server, where many bands look like a scatter plot. Pinned top line: saturated subset. Wide spread: imbalance. ([Utilization Heat Maps](https://www.brendangregg.com/HeatMaps/utilization.html)) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=1465s), 00:24:25) |
| Capacity planning | Average utilization line graph | Pair it with the heat map, which serves performance analysis. ([Utilization Heat Maps](https://www.brendangregg.com/HeatMaps/utilization.html)) |
| Incident call update | Short text | Give the average over the last minute, hour, day and week, plus the max and p95/p99 across devices. ([Utilization Heat Maps](https://www.brendangregg.com/HeatMaps/utilization.html)) |
| Bursts inside a second | Subsecond-offset heat map | A small per-second dip was really all CPUs stalled for about 800 ms. ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=526s), 00:08:46) |
| Latency distributions across servers | Frequency trails in a waterfall sorted by CoV | Use a fixed sample count per server. Better for analysis than real-time monitoring. ([Frequency Trails: Introduction](https://www.brendangregg.com/FrequencyTrails/intro.html)) |
| Fleet heat map, one column per server | Per-column color scale | Global color scaling hides individual servers. ([Frequency Trails: Introduction](https://www.brendangregg.com/FrequencyTrails/intro.html)) |
| Where CPU time goes in code | Flame graph (see techniques/flame-graphs) | Width is the share of samples. X order is alphabetical and colors are random. Prefer it over tree maps and sunbursts. ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=1979s), 00:32:59) ([Flame Graphs vs Tree Maps vs Sunburst](https://www.brendangregg.com/blog/2017-02-06/flamegraphs-vs-treemaps-vs-sunburst.html)) |
| Text summary of a profile | Top-N table | Columns: rank, overhead %, cumulative %, function, object. Header: command and sample count. Mark user versus kernel and give the cumulative coverage. Ship the flame graph too (lab check pending). ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills)) |
| Regression between two profiles | Red/blue differential flame graph pair | Switching between two browser tabs misses regressions under 5%. ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html)) |
| Per-event output (execsnoop, tcplife) | Table | Keep columns labeled with units. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.1.3) ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1760s), 00:29:20) |
| Thread or request timing | Timeline (waterfall) chart | Becomes Gantt-like with dependency arrows. Match the chart to the question. (Systems Performance 2e, ch. 2 Methodologies, 2.10) |
| Few events | Scatter plot | Saturates visually when dense, and becomes impractical around 100k events/s. ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=166s), 00:02:46) (Systems Performance 2e, ch. 2 Methodologies, 2.10) |
| Attributing a pattern | Hue by process or application | Click to highlight or unhighlight one component at a time. ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=1181s), 00:19:41) |
| Tying top-level latency to its source | Synchronized per-layer graphs on a shared time axis | Match band, magnitude and on/off timing across layers. ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=2909s), 00:48:29) |

A visualization narrows the search but does not prove the cause. Confirm the root cause with command-line tracing, and treat surprising patterns as evidence. ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=1689s), 00:28:09) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=4724s), 01:18:44)

### Chart traps: check before trusting or publishing a chart

- [ ] **Color scale.** Linear color washes out outliers, which are usually under 1% of events; a 0.3% outlier cloud was hidden this way. Use false color, and remember that it makes color comparisons non-linear. ([Heat Map Analytics](https://www.brendangregg.com/blog/2009-03-17/heat-map-analytics.html)) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=2664s), 00:44:24)
- [ ] **Axis orientation.** Some tools swap the axes. ([Heat Maps](https://www.brendangregg.com/heatmaps.html))
- [ ] **Outlier clipping.** One 1 s event can compress everything under 10 ms, so zoom or exclude the top 5%, 1% or 0.1%. Set clipping to 0% when the tail is the subject. ([Heat Map Analytics](https://www.brendangregg.com/blog/2009-03-17/heat-map-analytics.html)) ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf))
- [ ] **Zoomed-out graphs** plot the max per pixel. That inflates low values and hides dips, so zoom in before judging minima. ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf))
- [ ] **Autoscaled axes and stale breakdowns.** Check axes and time ranges before comparing graphs. ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf))
- [ ] **SSD and NVMe `%util`.** Do not present it as saturation without queue and latency context. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- [ ] **Average or max lines for many devices.** An average hides one hot device, and a max cannot tell one from many. ([Utilization Heat Maps](https://www.brendangregg.com/HeatMaps/utilization.html))
- [ ] **Charts to avoid:**
  - Traffic-light colors on subjective metrics (latency, IOPS).
  - Tachometers with arbitrary zones; pie charts for real-time data.
  - Walls of identical strip charts; animations.
  - Per-CPU color tables whose row order implies meaning.
  - 3D wireframes as the default view.

  ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c)) ([Status Dashboard](https://www.brendangregg.com/blog/2008-11-10/status-dashboard.html)) ([Utilization Heat Maps](https://www.brendangregg.com/HeatMaps/utilization.html)) ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ))
- [ ] **Weather-style status labels** (such as Sunny) sit next to the actual values. Use them for triage, then drill into individual datasets for detail. ([Fishworks Overview](https://www.brendangregg.com/Slides/CEC2008_fishworks_overview.pdf))

## 7. Dashboards and monitoring reports

- **Choosing metrics.** Pick them from the questions you need answered. Keep them few, each with a documented use case and units; sar is a good model. ([USENIX/LISA 2013 Metrics Workshop](https://www.brendangregg.com/blog/2014-05-16/usenix-lisa-2013-metrics-workshop.html)) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf))
- **Per component.** Collect the latency distribution, request rate, errors, saturation or queue time, and traffic origin. Add per-server latency histograms. ([USENIX/LISA 2013 Metrics Workshop](https://www.brendangregg.com/blog/2014-05-16/usenix-lisa-2013-metrics-workshop.html))
- **Workload questions.** Answer who generates load, what they access, and how long operations take. A GUI should add breakdowns, not reskin CLI counters. ([Fishworks Overview](https://www.brendangregg.com/Slides/CEC2008_fishworks_overview.pdf)) ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf))
- **One-screen status summary.** Cover capacity usage, service states, hardware faults, key activity rates and recent alerts. Each item links to deeper analysis. ([Status Dashboard](https://www.brendangregg.com/blog/2008-11-10/status-dashboard.html))
- **Health and activity.** Show binary health as good or bad. Show activity as a gradient against thresholds calibrated from your own max-load benchmarks. Place it next to its history (7d, 24h, 60m, now) on one scale. ([Status Dashboard](https://www.brendangregg.com/blog/2008-11-10/status-dashboard.html))
- **Baseline overlay.** An overlay of the same time last week serves the same purpose. (Systems Performance 2e, ch. 2 Methodologies, 2.5.16-2.5.17)
- **Throughput.** It is only a first signal. Confirm with latency before calling something a problem. ([Status Dashboard](https://www.brendangregg.com/blog/2008-11-10/status-dashboard.html))
- **Elimination dashboards (Fast by Friday).**
  - Traffic lights are acceptable when each verdict is objective: ok, issue, possible issue, unknown, tool error. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1272s), 00:21:12) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=838s), 00:13:58)
  - Ignore green components and deep-dive red or orange ones. See methods/fast-by-friday.

  ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1160s), 00:19:20) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=838s), 00:13:58)
- **Recent issues.** The proposed `*health` tools did not exist as of 2023-2025. Keep a dashboard of the metrics behind recent issues instead. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1261s), 00:21:01)
- **sar-style line graphs** are the basics, not complete instance analysis. Ask vendors for heat maps, flame graphs and tracing. ([Netflix Instance Analysis Requirements](https://www.brendangregg.com/blog/2015-06-23/netflix-instance-analysis-requirements.html))
- **BPF GUIs.** At fleet scale, BPF tools come through GUIs: Grafana with PCP, and Cloudflare ebpf_exporter into Prometheus. Since 2019 Vector is retired, pmproxy replaced pmwebd, and the Grafana PCP plugins merged. (BPF Performance Tools, ch. 17 Other BPF Performance Tools)
- **ebpf_exporter heat map.** In Grafana, query `rate(ebpf_exporter_run_queue_latency_seconds_bucket[20s])` with legend `{{le}}`. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.3.3)
- **PCP heat map.** Use metric `bcc.runq.latency` in a Heatmap panel, format "time series buckets", bucket bound "upper". (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.2.2)
- **FlameCommander** pushes centrally kept bpftrace tools to hosts on demand. Build on mainline tools, because private ports go stale. ([Performance Wins with BPF: Getting Started](https://www.facebook.com/atscaleevents/videos/536868690830345), 00:11:08) ([Performance Wins with BPF: Getting Started](https://www.facebook.com/atscaleevents/videos/536868690830345), 00:12:45)
- **Overhead and storage**, chosen on purpose:
  - Live polling costs nothing unwatched but keeps minutes of history. Archives (pmseries with Redis, Prometheus) cost resources continuously. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.2.1)
  - Refreshed panels slow dashboard loading, so set unused ones to empty. Pausing a display does not stop collection. ([Status Dashboard](https://www.brendangregg.com/blog/2008-11-10/status-dashboard.html)) ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf))
  - Per-second dashboards across a cloud add CPU and packet cost. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c))
  - **Heat map archives.** They grow, so keep only non-zero cells and downsample for display. Use coarser buckets at high latencies. ([Heat Map Analytics](https://www.brendangregg.com/blog/2009-03-17/heat-map-analytics.html)) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=2770s), 00:46:10)
  - **Size example.** Per-second history compressed over 12x. Disk I/O by latency took about 515 MB for 31 days, against 36 MB for 130 days of CPU. ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf))
- **Text parsing.** Parsing tool output costs more than reading kernel interfaces directly. (Systems Performance 2e, ch. 2 Methodologies, 2.9)
- **Alert-triggered recordings.** Alerts can start and stop expensive detailed recordings. Restrict access to sensitive per-file and per-client breakdowns. ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf))

## 8. Investigation records, handoffs and retrospectives

Keep a running findings list, one entry per day, so any handoff states what is ruled in or out. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1089s), 00:18:09) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))

| Day | Finding to record |
|---|---|
| Monday | The issue is real, of known size, on known systems, and not just config or load. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1089s), 00:18:09) |
| Tuesday | It is not a known recent issue, and it lies in these components. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1360s), 00:22:40) |
| Wednesday | These code paths are responsible. |
| Thursday | The latency distribution, the outliers and the source component. |
| Friday | An inefficiency was found, or the code is already efficient. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1926s), 00:32:06) |

- **Write up each case.** Use a ticket, wiki or gist, and ideally a redacted blog post or talk. Load tests plus slides are not root-cause analysis. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1938s), 00:32:18)
- **Flame graphs.** Keep them in the write-up, because they may expose missed issues years later. ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=1029s), 00:17:09)
- **Retrospective.** Add recurring issues to the recent-issue checklist. Ask what would have found the cause within a week, and treat weeks of searching as a gap in tools or process. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=2077s), 00:34:37) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=1029s), 00:17:09)
- **Prevention.** Also add an alert on the saturation or error metric that would have caught the issue (lab check pending). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
- **Shell record.** Keep the scrollback, copy useful output into the ticket, and paste shell `history` as a reproducible record. ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=660s), 00:11:00)
- **Pasted output.** Keep it under 80 columns, with labeled columns and units. Gregg flagged missing units in agent-read `klockstat` output. ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1822s), 00:30:22) ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=344s), 00:05:44)
- **Traceable claims.** Every claim should trace to a command and its output. Record dead ends and exonerated hypotheses, mark unknowns, and use absolute ISO 8601 timestamps (lab check pending). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
- **Tunables.** Keep tunable changes and their reasons in version control, or copied settings become unexplained legacy. (Systems Performance 2e, ch. 2 Methodologies, 2.3.7)
- **Forensic data.** Capture sar data and /proc snapshots before, during and after runs. Do not tar /proc, because its files report zero size; cat or cp each file instead. (Systems Performance 2e, ch. 12 Benchmarking, 12.3.9)
- **History.** Keep archived per-interval history (sar files, PCP archives, a metrics store) long enough for late-reported incidents. Save the graphs that told the story so others can re-check them. ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf)) ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html))

### Report types for incidents (lab check pending)
- **Triage note (5-15 minutes):** sweep results, exonerated resources, known unknowns, the next method, and any immediate mitigation. ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
- **RCA report:**
  - problem statement;
  - hypotheses with confidence labels and how each could be falsified;
  - measurements and the methodology trail;
  - causal chain;
  - actions: mitigation, permanent fix, detection, hardening;
  - verification plan.

  ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
- **Postmortem:**
  - impact, including what was not affected;
  - trigger, root cause and contributing factors, with unverified ones marked;
  - detection time;
  - investigation log (time, command, hypothesis, result);
  - prevention: prevent, detect, mitigate, document.

  Title it by mechanism, not symptom. Write the summary last. Mark empty sections "N/A - reason". ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
- **Rollback and cleanup.** In any report, state what was changed, how to undo it, and what was rolled back or cleaned up. ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill)) (Systems Performance 2e, ch. 2 Methodologies, 2.3.7)

## 9. Reports produced by or for AI agents (newest material)

- **Optimization report format.** Ask for a ranked table of N candidates (e.g. 10), with no code yet. Include columns for expected speedup and for tradeoffs. Drop items others already work on. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=144s), 00:02:24) ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=789s), 00:13:09)
- **Human selects, agent executes.** A person picks rows by number. The agent tests approved items and returns only PR links. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=144s), 00:02:24)
- **The tradeoffs column is the human gate.** Agents have proposed disabling critical or newly launched features to save CPU. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=2328s), 00:38:48)
- **Always include significance and next steps.** State whether, why and how much each finding matters, with actionable fixes and follow-up commands. Put this request in the prompt so it is always included. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1045s), 00:17:25) ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=383s), 00:06:23)
- **Re-slice before trusting.** Sort findings by layer: application, library, runtime, kernel, hypervisor. An empty layer is usually a search gap; a list of 100 findings lacked kernel wins until a second pass. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=821s), 00:13:41) ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1716s), 00:28:36)
- **Regression triage report.** Drill down from the dashboard, check for existing incidents, then propose a severity and summary or file the ticket. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=917s), 00:15:17)
- **Profile input format:**
  - A PNG flame graph is lossy but forces a whole-profile view, and it worked surprisingly well. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=457s), 00:07:37)
  - SVG elides some thin leaves, so like a screenshot it summarizes the big picture. With raw profiles, agents may read about 10% and stop. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1291s), 00:21:31)
  - The proposed best option is a pre-aggregated JSON summary plus raw text. Ask whether all the data was processed. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=602s), 00:10:02)
- **Run summary.** After a profiling run, state the target, the scope options (`-a`, `-g`), events, duration and output paths. Say if the agent fell back to a different tool (lab check pending). ([SiyuanSun0736/perf_skill](https://github.com/SiyuanSun0736/perf_skill))
- **Data provenance.** Prefer established tools for repeatability, proven accuracy and known overhead. For agent-built "infographics", check how each panel's data was collected. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=978s), 00:16:18) ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=777s), 00:12:57)
- **Review how results were produced.** Check the commands run against an overhead budget under 0.1%, crash risk and observer effect. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=2027s), 00:33:47)
- **Grades and KPIs.** Suspect a surprisingly high skill grade until isolation is confirmed; one 86% score was inflated by visible prior results. Do not use PR counts as a KPI across layers. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1895s), 00:31:35) ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=865s), 00:14:25)
- **Date-stamp skills and reports.** Their knowledge inherits the era of their sources, largely the 2010s here. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=2519s), 00:41:59)

## 10. Commands for producing report data

Record the environment and read history for a baseline. Replace DD with the day of month and IFACE with the interface. The sa path varies by distribution. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=969s), 00:16:09) ([Compilers Love Messing With Benchmarks](https://www.brendangregg.com/blog/2014-05-02/compilers-love-messing-with-benchmarks.html)) ([Fishworks Overview](https://www.brendangregg.com/Slides/CEC2008_fishworks_overview.pdf))

```sh
# group 1
uname -r
lscpu
cat /proc/cmdline
cat /proc/loadavg
cat /proc/pressure/cpu
ethtool IFACE
sar -d -f /var/log/sa/saDD
sar -n DEV -f /var/log/sa/saDD
mpstat -P ALL 1 10
iostat -xz 1 10
```

The commands below print versions and export sar history. Their overhead is negligible. ([Compilers Love Messing With Benchmarks](https://www.brendangregg.com/blog/2014-05-02/compilers-love-messing-with-benchmarks.html)) ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf))

```sh
# group 2
# negligible overhead; read-only, output to terminal
gcc --version
sadf -d /var/log/sa/saDD -- -u
```

Snapshot counters file by file (not with tar) before, during and after a run, and save the shell history. Overhead is negligible; files are written to the current directory. (Systems Performance 2e, ch. 12 Benchmarking, 12.3.9) ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=660s), 00:11:00)

```sh
# group 2
for f in /proc/meminfo /proc/vmstat /proc/diskstats /proc/net/snmp /proc/net/netstat; do echo "== $f"; cat "$f"; done > snap.before
# repeat with snap.during and snap.after
history > investigation-history.txt
```

Use these for heat map input and a maxsigma figure.
- Legacy (DTrace): DTrace quantizes data into buckets inside the kernel and passes summaries to user land once a second, which keeps overhead minimal. ([Breaking Down MySQL/Percona Query Latency with DTrace  2](https://www.youtube.com/watch?v=Zdws5vm7gRo&t=682s), 00:11:22) On Linux, `biolatency` likewise builds histograms in the kernel, so its overhead is low. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- `biosnoop` overhead grows with IOPS, so it is bounded to 10 s. `-s INT` makes it exit cleanly and flush. ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1283s), 00:21:23) ([Breaking Down MySQL/Percona Query Latency with DTrace  2](https://www.youtube.com/watch?v=Zdws5vm7gRo&t=792s), 00:13:12)
- On kernel 6.8, `biosnoop-bpfcc -Q` printed a Python traceback and no events, and the lab found no working form. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- The awk line reads the last column (LAT ms).
- On Ubuntu, append -bpfcc to the tool names.

([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec)) ([Heat Maps](https://www.brendangregg.com/heatmaps.html)) ([Frequency Trails: Outliers](https://www.brendangregg.com/FrequencyTrails/outliers.html)) ([Breaking Down MySQL/Percona Query Latency with DTrace  2](https://www.youtube.com/watch?v=Zdws5vm7gRo&t=682s), 00:11:22)

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
biolatency -mT 1 10
biolatency -D 1 10
timeout -s INT 10 biosnoop -Q > $D/io.log
awk 'NR>1 && $NF+0==$NF {x=$NF; n++; s+=x; q+=x*x; if(x>m)m=x} END {mu=s/n; sd=sqrt(q/n-mu*mu); printf "n=%d mean=%.3f sd=%.3f max=%.3f maxsigma=%.2f\n", n, mu, sd, m, (m-mu)/sd}' $D/io.log
rm -r "$D"
```

```text
n=48213 mean=0.412 sd=0.937 max=61.204 maxsigma=64.88
```

Subsecond-offset data: 99 Hz on-CPU samples in 10 ms slots (keys 0-99), printed each second and stopped after 10 s. Overhead is low. ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=725s), 00:12:05)

```sh
# group 2
bpftrace -e 'profile:hz:99 { @[(nsecs % 1000000000) / 10000000] = count(); } interval:s:1 { print(@); clear(@); } interval:s:10 { exit(); }'
```

Differential flame graph pair for a regression report.
- Use the same `-F`, duration and scope for both runs.
- 99 Hz across all CPUs for 10 s has low overhead; the commands below write their data files under /tmp. ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html))
- `-n` normalizes when load differed between runs.
- The 2014 post names `-x` for stripping addresses; confirm the option with `difffolded.pl -h`. ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html))
- Present diff2 (what grew) and diff1 (the only view showing vanished paths) together. ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html))

([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html))

```sh
# group 2
D=$(mktemp -d); echo "$D"  # private directory; note the path printed here
perf record -F 99 -a -g -o $D/perf.before -- sleep 10
perf script -i $D/perf.before > $D/out.stacks1
# apply the change, then run the rest as one command starting with D=<the printed path>,
# capturing again with identical settings
perf record -F 99 -a -g -o $D/perf.after -- sleep 10
perf script -i $D/perf.after > $D/out.stacks2
stackcollapse-perf.pl $D/out.stacks1 > $D/out.folded1
stackcollapse-perf.pl $D/out.stacks2 > $D/out.folded2
difffolded.pl -n $D/out.folded1 $D/out.folded2 | flamegraph.pl > $D/diff2.svg
difffolded.pl -n $D/out.folded2 $D/out.folded1 | flamegraph.pl --negate > $D/diff1.svg
rm -r "$D"  # copy the .svg out first if you want to keep it
```

Machine-readable benchmark output.
- fio generates I/O load and writes files.

([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4)) ([Episode 065: 8,000,000 Mogofoo-ops](https://www.youtube.com/watch?v=69RMuhFl1n8))

```sh
# group 3
fio --output-format=json JOBFILE
```

## Conflicts and changes

- **Observation-based estimate example.** The sources agree on the method but differ in the example:
  - 2010 talk: flash at about 0.1 ms gives about 1.1 ms, roughly 9x. ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=533s), 00:08:53)
  - LISA13 workshop: a cache gives about 1 ms, "9x or 10x".
  - Systems Performance 2e: DRAM at about 10 us gives 1.01 ms, "roughly 9x". (Systems Performance 2e, ch. 2 Methodologies, 2.8)

  This file uses the book's example with its stated result (roughly 9x) and requires the arithmetic to be shown. ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=533s), 00:08:53) ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=98s), 00:01:38) (Systems Performance 2e, ch. 2 Methodologies, 2.8)
- **Traffic-light colors.** The 2008-2016 sources reject them on subjective metrics. The 2023 and 2025 Fast by Friday talks accept them for objective elimination verdicts. This file applies both rules. ([Status Dashboard](https://www.brendangregg.com/blog/2008-11-10/status-dashboard.html)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c)) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1160s), 00:19:20)
- **Time resolution.** The book says to check the averaging interval, since 5-minute averages masked seconds of 100% CPU. The 2016 talk asks for per-second data. The visualizations talk says 10-100 ms is increasingly needed for bursts. This file uses per-second as the minimum and sub-second for bursts. (Systems Performance 2e, ch. 2 Methodologies, 2.8) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=1239s), 00:20:39)
- **Summary statistics set.** LISA13 gives mean, stddev, p50, p99, min and max, and reads a mean-median gap as a tail signal. The frequency trails page discusses the max, the mean, the standard deviation, max sigma, and the median with MAD as robust statistics. This file uses both. ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=288s), 00:04:48) ([Frequency Trails: Outliers](https://www.brendangregg.com/FrequencyTrails/outliers.html))
- **BPF GUIs (since the 2019 book).** Vector is retired, pmproxy replaced pmwebd, and the Grafana PCP plugins merged. Check the current project docs. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **fio output format.** 2013-era text output differs from fio 3.x. This file uses JSON output, and you should check its field names for the installed version. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **`*health` tools.** They were proposed in 2023 and still did not exist in 2025. Keep a recent-issues dashboard instead. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1358s), 00:22:38) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1261s), 00:21:01)
- **Modern storage.** The visualizations talks predate common NVMe. This file adds that `%util` there is not saturation without queue and latency context. (not from Gregg's material: a note on later Linux changes, still to be confirmed) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4))
- **Compiler sensitivity figures.** The 64% and 43% Dhrystone deltas come from 2014-era gcc. They are kept only as evidence that build details need disclosure. ([Compilers Love Messing With Benchmarks](https://www.brendangregg.com/blog/2014-05-02/compilers-love-messing-with-benchmarks.html))
- **Community additions.**
  - From community skills: fix verification, verdict labels, comparability checks, coverage gaps and incident report templates. All are marked lab check pending. ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill)) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab)) ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))
  - Where community advice differed from Gregg (text diffs of profiles, throughput-only verification, observations with no fixes), this file follows Gregg. ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html)) ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=126s), 00:02:06) ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1045s), 00:17:25)

  ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill)) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab)) ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))
