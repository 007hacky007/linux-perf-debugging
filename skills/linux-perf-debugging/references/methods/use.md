# The USE Method: Utilization, Saturation and Errors

## When to load this file

Load this file when you need a fast, complete health check of a host, container or service and have no clear lead yet. It also applies after 60-second triage, when someone asks "is it the hardware or a limit?", or when you must rule resources in or out before profiling. Other triggers are metrics that look wrong (100% disk busy, high load average, low free memory), a container that is slow on an idle host, and an audit of what your monitoring cannot see.

## What USE answers

- **Utilization** is the share of time a resource was busy over an interval, or the share of its capacity in use. **Saturation** is work queued because the resource cannot service it, measured as queue length or wait time. **Errors** is a count of error events. (Systems Performance 2e, ch. 2 Methodologies, 2.5.9) ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=1703s), 00:28:23)
- Know which utilization definition a metric uses. I/O resources such as disks and NICs report busy time, and capacity resources such as memory report space used. Storage devices are both kinds, so check busy time and fullness. Do not compare percentages across the two kinds as if they were equal. ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=1938s), 00:32:18) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=3583s), 00:59:43) ([The USE Method](https://www.brendangregg.com/usemethod.html))
- Model each resource as a queue. The busy server is utilization, the waiting line is saturation, and failed requests are errors. ([Analyzing OS X Systems Performance with the USE Method](https://www.brendangregg.com/Slides/MacIT2014_Analyzing_OSX_Perf_USE_Method.pdf)) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=1482s), 00:24:42)
- Start from the three questions per resource, not from the metrics your tools print. A question no tool answers is a blind spot. Record it as a "known unknown". (Systems Performance 2e, ch. 2 Methodologies, 2.5.9) ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=1954s), 00:32:34)
- Methodology carries across operating systems: Gregg says years of studying methodologies such as USE carried over well when he moved to Linux at Netflix, so he could start quickly. ([Kernel Recipes interview](https://www.youtube.com/watch?v=t57QqdRIhW4&t=89s), 00:01:29)
- USE replaces the Tools Method (list your tools, read their metrics) and the streetlight anti-method (look only with familiar tools). Both find only what those tools expose, and they hide the gaps. (Systems Performance 2e, ch. 2 Methodologies, 2.5.9) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY&t=729s), 00:12:09)
- USE finds only resource bottlenecks and errors, using about 30 to 40 metrics in total. Gregg estimates it solves about 80% of server issues for about 5% of the effort. ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=3761s), 01:02:41) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2040s), 00:34:00)
- A clean pass rules out resource bottlenecks, and that is a useful result. USE does not find most software or latency issues. Move on to workload characterization, latency or off-CPU analysis. (Systems Performance 2e, ch. 2 Methodologies, 2.5.9) ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=2646s), 00:44:06)
- Latency methods (Method R, time division) can find nearly any issue, but they need knowledge of software internals and take longer. ([The USE Method](https://www.brendangregg.com/usemethod.html))

## Where USE sits in an investigation

- In practice the order is: problem statement, then 60-second checklist (see methods/60s-triage), then USE applied to those statistics, then workload characterization, drill-down and latency analysis. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1666s), 00:27:46) (Systems Performance 2e, ch. 16 Case Study, 16.1.2) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1181s), 00:19:41) ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=1192s), 00:19:52)
- The book's per-resource orders differ:
  - CPU: monitoring, then USE, then profiling. (Systems Performance 2e, ch. 6 CPUs, 6.5)
  - Memory: monitoring, then USE, then usage characterization. (Systems Performance 2e, ch. 7 Memory, 7.4.2)
  - Disk: USE comes first. (Systems Performance 2e, ch. 9 Disks, 9.5.2)
  - Network: monitoring, then USE, then static tuning. (Systems Performance 2e, ch. 10 Network, 10.5)
- Before running a system-wide CPU profile, use USE to confirm the CPUs really are busy. For example, mpstat showing mostly user time and no idle justifies it. ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=1080s), 00:18:00)
- Fast by Friday (2025) has a Tuesday elimination step that clears components from blame using new health tools, and lists USE among the later methodologies that current eBPF tools support. Its functional diagram lets you measure every component. See methods/fast-by-friday. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1160s), 00:19:20) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=842s), 00:14:02)
- Companion methods:
  - **TSA** is thread-oriented. When TSA shows Runnable or Sleeping time, apply USE to the CPUs, CPU limits, disk or network being waited on. See methods/tsa. ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([The USE Method](https://www.brendangregg.com/usemethod.html))
  - **RED** (rate, errors, duration; credited to Tom Wilkie) describes the health of each service, while USE describes the health of each machine. Use RED to find the regressed service, then USE on its hosts. (Systems Performance 2e, ch. 2 Methodologies, 2.5.10) ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=1362s), 00:22:42) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=1498s), 00:24:58)
- Treating USE as both the first and the last step is a trap. Follow it with drill-down, thread state analysis and latency analysis. ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2032s), 00:33:52) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=2646s), 00:44:06)

## First pass: what to check first

1. Read the logs for errors: `dmesg`, GC logs and server logs. ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=1122s), 00:18:42) (Systems Performance 2e, appendix A USE Method: Linux)
2. In containers or the cloud, check imposed limits before physical ones. Limits are usually hit first, and `top` and `iostat` do not show them. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4) ([The New Systems Performance](https://www.youtube.com/watch?v=P3SGzykDE4Q&t=330s), 00:05:30)
3. For each resource, check errors first (objective and quick), then saturation (any non-zero value counts), then utilization (mostly a capacity signal). (Systems Performance 2e, ch. 2 Methodologies, 2.5.9) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=1248s), 00:20:48) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=1242s), 00:20:42)
4. Start with the cheap cells that catch most issues: CPU saturation, memory capacity saturation, NIC utilization and disk utilization. (Systems Performance 2e, ch. 2 Methodologies, 2.5.9) ([The USE Method](https://www.brendangregg.com/usemethod.html))
5. Under time pressure, cover at least CPUs, memory capacity, storage capacity, storage I/O and NICs. Keep controllers, buses and interconnects as a to-do list. ([The USE Method](https://www.brendangregg.com/usemethod.html))
6. Use /proc counters and sysstat first. Escalate to PMCs or tracing only for cells that nothing else answers. (Systems Performance 2e, appendix A USE Method: Linux) ([DTrace workshop](https://www.brendangregg.com/Slides/CS2006_dtrace_workshop_slides.pdf))

```sh
# group 2
sudo dmesg -T
mpstat -P ALL 1 5
vmstat 1 5
sar -q 1 5
cat /proc/pressure/cpu
cat /proc/pressure/memory
cat /proc/pressure/io
cat /sys/devices/system/cpu/online
free -m
sar -B 1 5
iostat -xz 1 5
df -h
df -i
sar -n DEV,EDEV 1 5
nstat -saz
```

Ignore the first report of `vmstat` and `iostat`. It summarizes the time since boot, except that vmstat's procs and memory columns on that line are current values. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.3) (Systems Performance 2e, ch. 6 CPUs, 6.6.2) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf))

Each PSI file has a `some` line (at least one task stalled on the resource) and a `full` line (all non-idle tasks stalled at once); compare the short and long averages, or the delta of the total, between two reads (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))

### First-pass cells

| Resource | Utilization | Saturation | Errors | Sources |
|---|---|---|---|---|
| CPU | Per CPU from `mpstat -P ALL`: 100 minus (%iowait + %steal + %idle) | `vmstat` r or `sar -q` runq-sz above CPU count; PSI cpu; `runqlat` | Machine checks in dmesg, `ras-mc-ctl`, CPUs missing from the online list | (Systems Performance 2e, appendix A USE Method: Linux) (Systems Performance 2e, ch. 6 CPUs, 6.5.2) (Systems Performance 2e, ch. 6 CPUs, 6.6.1) |
| Memory capacity | `free -m` available; `sar -r` kbavail | `vmstat` si/so; `sar -B` pgscank+pgscand; PSI memory; OOM kills | ECC counts (rasdaemon, EDAC); failed allocations; OOM kills | (Systems Performance 2e, appendix A USE Method: Linux) (Systems Performance 2e, ch. 7 Memory, 7.4.2) |
| Storage device I/O | `iostat -xz` %util (busy time only) | aqu-sz above 1, rising await, PSI io, `biolatency -Q` | dmesg, `smartctl`, sysfs `ioerr_cnt` | (Systems Performance 2e, appendix A USE Method: Linux) (Systems Performance 2e, ch. 9 Disks, 9.5.2) |
| Storage capacity | `df -h`, `df -i`, swap totals | Not applicable (nearly full may be slower) | ENOSPC; file system errors in logs | (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html)) |
| Network interface | RX and TX bytes over link speed, per direction (`sar -n DEV` %ifutil) | Drops, overruns, TCP retransmits | `sar -n EDEV`, `ip -s link`, `ethtool -S` | (Systems Performance 2e, appendix A USE Method: Linux) (Systems Performance 2e, ch. 10 Network, 10.5.2) |
| Controllers | Summed IOPS and throughput of attached devices against the rated limit | Plateau at a fixed ceiling | Controller or driver logs | (Systems Performance 2e, appendix A USE Method: Linux) (Systems Performance 2e, ch. 9 Disks, 9.5.2) |
| Interconnects and buses | PMC bus throughput against the maximum, or IPC below about 0.2 | PMC stall cycles | Vendor PMC error events | (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html)) |
| cgroup and cloud limits | Usage against the limit, not against the host | Throttle counters, cgroup PSI, `memory.events` max/high | `oom_kill`, allocation failures | (Systems Performance 2e, ch. 2 Methodologies, 2.5.9) ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([The New Systems Performance](https://www.youtube.com/watch?v=P3SGzykDE4Q&t=353s), 00:05:53) |

## Full procedure

1. **List resources from a functional block diagram.** Follow the data path through CPU sockets, cores and threads, DRAM, NICs, storage devices, controllers, GPUs and other accelerators, and the CPU, memory and I/O interconnects. Skip parts that carry no data. (Systems Performance 2e, ch. 2 Methodologies, 2.5.9) ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=1887s), 00:31:27)
2. **Annotate each bus with its maximum bandwidth.** This can reveal likely bottlenecks before you measure anything ([The USE Method](https://www.brendangregg.com/usemethod.html)). Put the buses in the diagram and check them; doing so has found memory bus and CPU interconnect saturation. ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=1451s), 00:24:11)
3. **Add software resources** (mutexes, thread pools, task limits, file descriptors), then imposed controls (cgroups, instance limits, quotas). (Systems Performance 2e, appendix A USE Method: Linux) (Systems Performance 2e, ch. 2 Methodologies, 2.5.9)
4. **Exclude caches**, because higher utilization makes them perform better. Check hit rates after USE. If you are unsure whether something is a resource, include it. (Systems Performance 2e, ch. 2 Methodologies, 2.5.9) ([The USE Method](https://www.brendangregg.com/usemethod.html))
5. **For every cell, record the tool and statistic that answers it.** Mark unmeasurable cells "unknown" and mark meaningless cells "n/a" (for example storage capacity saturation). Never drop a cell silently. (Systems Performance 2e, ch. 2 Methodologies, 2.5.9) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) (Systems Performance 2e, appendix A USE Method: Linux)
6. **Flag** any high utilization, any saturation and any errors. ([Analyzing OS X Systems Performance with the USE Method](https://www.brendangregg.com/Slides/MacIT2014_Analyzing_OSX_Perf_USE_Method.pdf)) (Systems Performance 2e, ch. 2 Methodologies, 2.3.12)
7. **When a resource looks bad**, investigate it with drill-down, latency or off-CPU analysis, then resume the pass. There is often more than one problem, and the first one found may not be the main one. (Systems Performance 2e, ch. 2 Methodologies, 2.5.9) ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=905s), 00:15:05)
8. **Aim for evidence supporting one of two fixes**: reduce or change the applied load, or tune or upgrade the resource. ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA))

Report the pass as a table so that gaps stay visible: ([The USE Method](https://www.brendangregg.com/usemethod.html))

```text
resource        U                 S                       E           verdict
CPU (per-CPU)   cpu7 100% sys     runqlat p99 40ms        none        SATURATED
memory          avail 2%          pgscand>0, si/so>0      oom_kill=3  SATURATED
disk sda        %util 100 bursts  aqu-sz 8, await 90ms    ioerr_cnt 0 check impact
NIC eth0        rx 30% tx 10%     retrans low             0           ok
mem bus         unknown (no PMCs in VM)                               known unknown
```


## Linux checklist by resource

### CPU

- Examine each CPU separately. One CPU going from 0% to 100% moves a 16-CPU average by only 6.25%. ([Utilization Heat Maps](https://www.brendangregg.com/HeatMaps/utilization.html)) (Systems Performance 2e, appendix A USE Method: Linux) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=549s), 00:09:09)
- A single hot CPU usually means one hot thread or an IRQ mapped to that CPU. Whether it is busy in user or system time decides whether you profile application or kernel code next. ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html)) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=581s), 00:09:41) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=3790s), 01:03:10)
- An mpstat "CPU" is a logical CPU, often a hyperthread. Two busy hyperthread siblings share one core. Map the topology with `lscpu -e`. ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=92s), 00:01:32) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4))
- Above about 50% utilization on 2-way SMT, hyperthreads contend, so utilization does not scale linearly. (Systems Performance 2e, ch. 16 Case Study, 16.1.3) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=84s), 00:01:24)
- On Linux, `vmstat` r counts running plus runnable tasks. Saturation needs r clearly and consistently above the CPU count. Confirm it with run queue latency (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)). A non-zero r alone is only a very coarse sign of possible CPU saturation. ([Performance Analysis for BSD](https://www.youtube.com/watch?v=uvKMptfXtdo))
- Run queue latency is the best CPU saturation metric because it gives magnitude. Run queue length only shows that a problem exists. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=1585s), 00:26:25)
- Judge `runqlat` against an idle baseline on the same host. In Gregg's example the idle histogram was mostly 0 to 15 us, and under load a second mode appeared at 16 to 65 ms. ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html))
- The second field of `/proc/PID/schedstat` is cumulative run-queue delay in ns. Read it twice and use the delta. (Systems Performance 2e, appendix A USE Method: Linux) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E))
- Confirm every CPU is online. The kernel can offline a CPU after correctable ECC errors, and in one case that cost about 10% of throughput. (Systems Performance 2e, ch. 6 CPUs, 6.5.2) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=2319s), 00:38:39) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1821s), 00:30:21)
- High `st` in vmstat means the hypervisor or another tenant is taking CPU, not your workload. See environments/cloud-and-vms. ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=1104s), 00:18:24)
- To estimate impact once CPU saturation is confirmed: threads wait roughly load/CPUs - 1 of the time, and removing that wait gives roughly 1/(1 - wait) speedup. Load 85 on 48 CPUs gives about 4x. (Systems Performance 2e, ch. 16 Case Study, 16.1.3)

```sh
# group 1
mpstat -P ALL 1 5
mpstat -I ALL 1 5
lscpu -e
pidstat 1 5
cat /proc/PID/schedstat
cat /proc/interrupts
```

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
runqlat 10 1
runqlat -P 10 1
runqlen -O 10 1
perf sched record -o $D/perf.data -- sleep 1
perf sched latency -i $D/perf.data
rm -r "$D"
```

- **Overhead of `runqlat`:** it hooks every wakeup and context switch, which can exceed 1M events per second on busy hosts. Keep runs to 10 s. (BPF Performance Tools, ch. 6 CPUs, 6.3.3) (Systems Performance 2e, ch. 6 CPUs, 6.6.16)
- **Overhead of `runqlen`:** it samples at 99 Hz at negligible cost. Its `-O` occupancy works as a single alerting metric. (BPF Performance Tools, ch. 6 CPUs, 6.3.4) (Systems Performance 2e, ch. 6 CPUs, 6.6.17)
- **Overhead of `perf sched`:** it records every scheduler event to perf.data, so it is costly in CPU and disk. Prefer BPF aggregation. Keep it to 1 s and only use it if `runqlat` is missing. (BPF Performance Tools, ch. 6 CPUs, 6.2.5) (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html))

Per-task scheduler statistics have been off by default since kernel 4.6. To enable them:

```sh
# group 3
sysctl -w kernel.sched_schedstats=1
# rollback:
sysctl -w kernel.sched_schedstats=0
```
([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) ([The TSA Method](https://www.brendangregg.com/tsamethod.html))

### Memory capacity

- Count page cache as available. A low "free" value is normal, so read "available". (Systems Performance 2e, ch. 7 Memory, 7.4.2) (Systems Performance 2e, appendix D Solutions to Selected Exercises) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf))
- Check memory saturation first: sustained saturation means a genuine memory problem (Systems Performance 2e, ch. 7 Memory, 7.4.2). "Used" memory around 80% can coexist with zero memory saturation. ([K9Toolkit](https://www.brendangregg.com/k9toolkit.html))
- `pgscand` is direct reclaim, where applications stall. Direct reclaim time and swap-ins reflect application pain. kswapd scanning or swap-outs alone may not hurt. (Systems Performance 2e, appendix A USE Method: Linux) (BPF Performance Tools, ch. 7 Memory, 7.3.10)
- With no swap configured there is no si/so, and the OOM killer acts instead. Sustained si/so for 30 s or more means the working set exceeds RAM. Rising kswapd reclaim without swapping is an early warning. ([Working Set Size Estimation](https://www.brendangregg.com/wss.html))
- The time application threads spend blocked on anonymous page-ins shows paging that applications actually wait on; measure it with thread-state accounting or dynamic tracing. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=664s), 00:11:04)
- Virtual memory utilization matters only under strict overcommit (vm.overcommit_memory=2), where exhaustion produces ENOMEM. (Systems Performance 2e, ch. 7 Memory, 7.4.2)
- The per-process minor-fault rate shows who is growing memory. (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html))
- Correctable ECC errors predict uncorrectable ones. Those appear as unreproducible segfaults or bus errors across unrelated programs. (Systems Performance 2e, appendix A USE Method: Linux) (Systems Performance 2e, ch. 7 Memory, 7.4.2)

```sh
# group 2
free -m
sar -r 1 5
sar -W 1 5
pidstat -r 1 5
sudo slabtop -o -s c
cat /proc/swaps
ls /sys/devices/system/edac/mc/
```

```sh
# group 2
timeout -s INT 10 drsnoop -T
ras-mc-ctl --summary
bpftrace -e 'uretprobe:/lib/x86_64-linux-gnu/libc.so.6:malloc /retval == 0/ { @[comm] = count(); } interval:s:5 { exit(); }'
```

- The `drsnoop` and `ras-mc-ctl` runs are bounded and light. (BPF Performance Tools, ch. 7 Memory, 7.3.9) (Systems Performance 2e, appendix A USE Method: Linux)
- The malloc uprobe can be costly, because malloc can reach about 10M calls/s. Keep it at 5 s and adjust the libc path. Avoid `strace` for this check. ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2755s), 00:45:55)

### Storage devices and capacity

- `%util` measures busy time. SSD, NVMe, RAID, SAN and cloud volumes serve requests in parallel, so they can show 100% and still have headroom. Pair `%util` with aqu-sz and await. (Systems Performance 2e, ch. 9 Disks, 9.3.9) ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c))
- `%util` is a utilization metric, never a saturation one. A high busy-time rate with low PSI io and no latency data does not establish saturation. (Systems Performance 2e, appendix A USE Method: Linux) (Systems Performance 2e, ch. 9 Disks, 9.5.2)
- Queueing raises response time well before 100%. M/D/1 roughly doubles it at 60% and triples it at 80%. Rotational disks cannot preempt an I/O in progress. (Systems Performance 2e, ch. 2 Methodologies, 2.6.5) (Systems Performance 2e, ch. 9 Disks, 9.3.9) ([The USE Method](https://www.brendangregg.com/usemethod.html))
- A busy disk does not prove that the application suffers. Write-back and read-ahead may be harmless. Confirm with off-CPU stacks, `pidstat -d` iodelay, or file system latency. (Systems Performance 2e, ch. 1 Introduction, 1.11.1) (Systems Performance 2e, appendix D Solutions to Selected Exercises) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=1106s), 00:18:26)
- iostat has no error columns, so it cannot complete the pass by itself. (Systems Performance 2e, ch. 9 Disks, 9.6.1) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=702s), 00:11:42)
- SMART error logs (`smartctl -l error`) and `ioerr_cnt` are disk error checks to use if they are available. ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html))
- A file system that the kernel switched to read-only after I/O errors is an error for both the device and capacity rows; look for the remount message in dmesg (lab check pending). ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))
- A failing "sloth disk" can return very slow I/Os of over 1 second without error counts, and its utilization stays at 100% for seconds while peers in the same RAID stripe sit idle. Check per-device latency maximums and peers in the same stripe. ([Utilization Heat Maps](https://www.brendangregg.com/HeatMaps/utilization.html)) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=2104s), 00:35:04)
- IOPS is not utilization. The same disk was 99% busy at about 86 IOPS and at about 21,000 IOPS. ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=1300s), 00:21:40)
- Even a nearly idle disk can show average I/O service times (asvc_t) of about 1 to 16 ms at 0 to 1% busy with very few I/Os per second. ([Solaris Performance: Introduction](https://www.brendangregg.com/Slides/Sun2007_Solaris_Performance_Intro.pdf))
- For a sudden write slowdown on an array, check the controller battery. The array may have dropped to write-through. (Systems Performance 2e, ch. 9 Disks, 9.4.3)
- For per-process disk load use `biotop`, `biosnoop` or `pidstat -d`, because iostat has no per-process view. ([DTrace workshop](https://www.brendangregg.com/Slides/CS2006_dtrace_workshop_slides.pdf)) (Systems Performance 2e, appendix A USE Method: Linux)

```sh
# group 1
iostat -xz 1 5
sar -d -p 1 5
pidstat -d 1 5
cat /sys/block/DEV/device/ioerr_cnt
```

```sh
# group 2
swapon --show
biolatency -Q -D 10 1
timeout -s INT 10 biosnoop -Q
smartctl -a /dev/DEV
nvme smart-log /dev/DEV
```

`biosnoop` emits every I/O to user space, which is expensive at high IOPS. Prefer the in-kernel histogram from `biolatency` and keep `biosnoop` to 10 s. ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) (Systems Performance 2e, ch. 9 Disks, 9.5.4)

### Network interfaces

- Compute utilization from bytes, not packets, per interface and per direction against link speed. In the cloud, also compare against the provider's bandwidth cap. (Systems Performance 2e, ch. 10 Network, 10.3.10) (Systems Performance 2e, ch. 10 Network, 10.5.2) ([How much CPU does a down interface chew?](https://www.brendangregg.com/blog/2006-08-11/how-much-cpu-does-a-down-interface-chew.html))
- Saturation is hard to see directly, so use proxies:
  - drops, overruns and qdisc backlog;
  - softnet `dropped` and `time_squeeze`;
  - TCP retransmits;
  - listen backlog overflows.
  (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=616s), 00:10:16) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=525s), 00:08:45)
- A dropped packet is both a saturation signal and an error, so examine it from both sides. (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html))
- A retransmit can come from any hop along the path, not only the local host. (Systems Performance 2e, ch. 10 Network, 10.5.2)
- Treat the TCP listen backlog as a saturation metric, one per listening port. Measure it per SYN as a distribution, or by its maximum. Listen queue overflows, a counter, are also a TCP saturation signal. ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2615s), 00:43:35) ([Analyzing OS X Systems Performance with the USE Method](https://www.brendangregg.com/Slides/MacIT2014_Analyzing_OSX_Perf_USE_Method.pdf))
- Drops with calm one-second metrics usually mean microbursts. Look at per-event distributions or the per-interval maximum. ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2658s), 00:44:18)
- Run `nstat` with `-s`. Without it, nstat resets counters that others may depend on. (Systems Performance 2e, ch. 10 Network, 10.6.4)
- Late collisions point to bad wiring. (Systems Performance 2e, ch. 10 Network, 10.5.2)

```sh
# group 1
sar -n DEV,EDEV 1 5
sar -n TCP,ETCP 1 5
ip -s -s link
ethtool IFACE
ethtool -S IFACE
cat /sys/class/net/IFACE/speed
tc -s qdisc
cat /proc/net/softnet_stat
ss -lnt
nstat -saz
```

```sh
# group 2
timeout -s INT 10 tcpretrans
```

### Controllers, interconnects and buses

- The OS seldom reports controllers. Sum IOPS and throughput behind each controller and compare with its rated limit and the PCIe slot bandwidth. (Systems Performance 2e, appendix A USE Method: Linux) (Systems Performance 2e, ch. 9 Disks, 9.5.2) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html))
- If totals plateau at the same value under different workloads, suspect the controller or transport. If the limit is unknown, step up a known load and find the knee (see methods/active-benchmarking). (Systems Performance 2e, ch. 9 Disks, 9.5.2) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1940s), 00:32:20) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=3201s), 00:53:21)
- Interconnects need PMCs. IPC below about 0.2 is a sign of high memory interconnect utilization; measure saturation with stall cycles. See techniques/pmcs. (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html))
- Interconnect bottlenecks are rare but hard to fix. The options are reducing load (for example with zero-copy) or changing hardware. ([The USE Method](https://www.brendangregg.com/usemethod.html))
- In one case, 10GbE ports missed line rate while CPU looked idle. PMCs showed CPU-interconnect saturation, and a faster interconnect gave 25 to 75% more throughput. ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1959s), 00:32:39)
- PMCs are often missing or limited inside cloud VMs. Record that as a known unknown. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA)) ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=3281s), 00:54:41)

```sh
# group 2
perf stat -a -- sleep 10
perf stat -e cycles,instructions -a -- sleep 10
perf stat -e uncore_imc/data_reads/,uncore_imc/data_writes/ -a -I 1000 -- sleep 10
```
These runs count PMC events rather than tracing each event. Bound each `perf stat` run to 10 s, and expect missing events in VMs. (Systems Performance 2e, appendix A USE Method: Linux) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA))

### Software resources

| Resource | Utilization | Saturation | Errors | Linux source | Sources |
|---|---|---|---|---|---|
| Kernel mutex | Hold time | Wait time, waiters | Lockups, panics | `/proc/lock_stat` (needs lock statistics in the kernel config; see Conflicts), dynamic instrumentation such as `mlock.bt`; `perf record` profiling for spinning | (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html)) |
| User mutex | Hold time | Waits (futex stacks off-CPU) | `pthread_mutex_lock` error returns | `pmlock.bt`, `pmheld.bt`, `offcputime` | (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html)) |
| Thread pool | Busy threads over total | Queued requests | Rejected requests, thread-creation failures | Application metrics or dynamic tracing | (Systems Performance 2e, ch. 5 Applications, 5.4.4) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=1798s), 00:29:58) |
| Tasks | Count against `threads-max`, `pid_max`, cgroup `pids.max` | Waiting on allocation | fork or `pthread_create` EAGAIN | `/proc/sys/kernel/*`, `pids.current` | (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) |
| File descriptors | `/proc/PID/fd` entries against Max open files; `file-nr` against `file-max` | Usually n/a | EMFILE | `opensnoop -x`, syscall errno counts | (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html)) |
| Microservice | Cluster-average CPU or instance count | p99 minus mean latency; request queueing, timeouts | Request errors | Service dashboards | (Systems Performance 2e, ch. 2 Methodologies, 2.5.9) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=3136s), 00:52:16) |

- Mutex utilization is lock hold time as a percentage of time. A lock that is always held (100%) is a serialization point: parallel work cannot run. ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=2113s), 00:35:13) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=372s), 00:06:12)
- If every pool thread is busy and the queue is non-empty, the pool is saturated. Add threads only if no other resource is the real limit. (Systems Performance 2e, ch. 5 Applications, 5.4.4) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=1475s), 00:24:35)
- Any fixed-size application resource gets the same treatment. For a connection pool, compare active connections with the maximum and measure the work that queues once it is full. ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1511s), 00:25:11) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=2001s), 00:33:21)
- Apply USE to components such as pools and locks, and skip cells that make no sense. For whole-application slowness, prefer latency methods (see methods/latency). ([The USE Method](https://www.brendangregg.com/usemethod.html)) (Systems Performance 2e, ch. 5 Applications, 5.4) (Systems Performance 2e, ch. 5 Applications, 5.4.4)

```sh
# group 1
cat /proc/sys/fs/file-nr
cat /proc/sys/fs/file-max
cat /proc/PID/limits
ls /proc/PID/fd
cat /proc/sys/kernel/threads-max
cat /proc/sys/kernel/pid_max
cat /proc/lock_stat
sar -v 1 5
```

```sh
# group 2
perf lock contention -a -b -- sleep 10
klockstat -d 10
offcputime -df -p PID 10
timeout -s INT 10 opensnoop -x
bpftrace -e 'tracepoint:raw_syscalls:sys_exit /args.ret == -24 || args.ret == -28/ { @[comm, args.ret] = count(); } interval:s:10 { exit(); }'
```

- The lock tools trace frequent events, so bound them to 10 s. Per-call user-mutex tracing can slow the target 2x or more. (Systems Performance 2e, appendix A USE Method: Linux) (Systems Performance 2e, ch. 5 Applications, 5.5.7)
- On Ubuntu 24.04 (kernel 6.8), `perf lock contention -b` fails because that perf was built without BPF skeletons; without `-b` it reports an incompatible file format. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- `offcputime` instruments scheduler events, which can be very frequent on busy hosts, so keep it to 10 s. (BPF Performance Tools, ch. 6 CPUs, 6.3.9)
- The `raw_syscalls` one-liner fires on every syscall. It counts EMFILE (-24) and ENOSPC (-28). Keep it brief, and do not use `strace` or `valgrind drd` in production. ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2685s), 00:44:45) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html))

### Resource controls: cgroups, containers and cloud

- Every cgroup, hypervisor or provider limit is a resource of its own. Measure utilization against the limit: 1 CPU used under a 2-CPU cap is 50%. (Systems Performance 2e, ch. 2 Methodologies, 2.5.9) ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=614s), 00:10:14)
- An exhausted CPU quota saturates well before the physical CPUs reach 100%. If the app is slow but the hardware looks idle, suspect a limit. (Systems Performance 2e, ch. 6 CPUs, 6.5.2) (Systems Performance 2e, appendix A USE Method: Linux)
- Memory under a cap can swap, page anonymously or be OOM-killed while the host still has free RAM. (Systems Performance 2e, ch. 7 Memory, 7.4.2) ([The USE Method](https://www.brendangregg.com/usemethod.html))
- Inside a container, `uptime`, `mpstat`, `free` and `iostat` report the host, while `top` and `pidstat` show only the container's processes. Read cgroup files instead, or take readings from the host. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.1) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM)) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=242s), 00:04:02)
- Throttle counters are cumulative, so read them twice and use the delta. `throttled_usec / nr_throttled` gives the mean stall per throttle event. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- The delta of `nr_throttled` divided by the delta of `nr_periods` gives the share of quota periods in which the cgroup was throttled (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- If disk throttle counters grow at the same rate as the throttle, the cgroup is throttle-limited. Network caps may only be visible from the host and show as rising latency. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4)
- Hard caps have counters. Soft, work-conserving controls (shares, weights) bite only under host contention and have no direct statistic. For those, use reverse diagnosis: list every outcome, then the cheapest metric that rules each one in or out. ([Container Performance Analysis at DockerCon 2017](https://www.brendangregg.com/blog/2017-05-15/container-performance-analysis-dockercon-2017.html)) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- Usage sitting at the cap does not prove capping, since it may just be that many hot threads. Check the throttle counter. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1630s), 00:27:10)
- Under shares, falling utilization can mean a neighbour took your headroom, not that demand dropped. ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=679s), 00:11:19)
- Under an orchestrator, also count container restarts and the recorded reason for the last termination, because an OOM kill may only be visible there (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))

Container CPU decision flow:

1. Is `throttled_usec` (v1: `throttled_time`) increasing? If yes, the container is quota-limited. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) ([Container Performance Analysis at DockerCon 2017](https://www.brendangregg.com/blog/2017-05-15/container-performance-analysis-dockercon-2017.html))
2. If not, is `nonvoluntary_ctxt_switches` increasing? If it is not, the container is not CPU-throttled. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
3. If it is, does the host have idle CPU while the container's cpuset CPUs sit at 100%? Then the container is cpuset-limited. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
4. If the host has no idle CPU: if the other tenants are idle, the container itself saturates the physical CPUs; if they are busy, it is share-limited. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) ([Container Performance Analysis at DockerCon 2017](https://www.brendangregg.com/blog/2017-05-15/container-performance-analysis-dockercon-2017.html))

```sh
# group 1
cat /sys/fs/cgroup/CGROUP/cpu.stat
cat /sys/fs/cgroup/CGROUP/cpu.max
cat /sys/fs/cgroup/CGROUP/cpu.pressure
cat /sys/fs/cgroup/CGROUP/memory.current
cat /sys/fs/cgroup/CGROUP/memory.max
cat /sys/fs/cgroup/CGROUP/memory.events
cat /sys/fs/cgroup/CGROUP/memory.pressure
cat /sys/fs/cgroup/CGROUP/io.stat
cat /sys/fs/cgroup/CGROUP/io.max
cat /sys/fs/cgroup/CGROUP/pids.current
cat /sys/fs/cgroup/CGROUP/pids.max
grep nonvoluntary_ctxt_switches /proc/PID/status
```

```sh
# group 2
runqlat --pidnss -m 10 1
runqlat -p PID 10 1
```

- This `runqlat` run has the same overhead as above, so keep it to 10 s. It breaks run queue latency down by PID namespace for containers. (BPF Performance Tools, ch. 6 CPUs, 6.3.3) (Systems Performance 2e, ch. 6 CPUs, 6.6.16)
- In a share-throttling case, the histogram showed a mode at about 8 to 65 ms, against low microseconds with idle host CPU. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=2165s), 00:36:05)
- A hardware-virtualized guest cannot see the physical devices behind it. Ask the provider for backend USE metrics. See environments/containers-cgroups and environments/cloud-and-vms. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=3610s), 01:00:10) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=5010s), 01:23:30) ([The New Systems Performance](https://www.youtube.com/watch?v=P3SGzykDE4Q&t=946s), 00:15:46)

## Interpreting results

| Observation | Meaning | Next step | Sources |
|---|---|---|---|
| Non-zero error counter | Quick win, even if recoverable: retries add latency, and a degraded redundant pool still serves, just slower | Check whether it is still increasing while performance is bad | (Systems Performance 2e, ch. 9 Disks, 9.5.2) ([The USE Method](https://www.brendangregg.com/usemethod.html)) (Systems Performance 2e, appendix A USE Method: Linux) |
| Any non-zero saturation | Work is waiting, which adds latency | Quantify the wait in ms against request time | ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=2215s), 00:36:55) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=1585s), 00:26:25) |
| 100% utilization | Check saturation; a non-zero queue confirms a bottleneck | Drill down (methods/drill-down) | ([The USE Method](https://www.brendangregg.com/usemethod.html)) |
| Disk at 60 to 70% or more | Queueing probably matters on rotational disks; the exact threshold matters less than the trend | Check aqu-sz and the await distribution | (Systems Performance 2e, ch. 9 Disks, 9.3.9) ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=2135s), 00:35:35) |
| High CPU busy, no queueing | Hardware used well; CPUs preempt, so look at saturation | Restate the complaint as latency or saturation | (Systems Performance 2e, ch. 6 CPUs, 6.3.8, 6.3.10) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=746s), 00:12:26) |
| About 99% busy, near-zero wait | Capacity warning, not yet a workload problem | Plan capacity before queueing starts | ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=1770s), 00:29:30) |
| Peak 80% at 1 to 5 min averages but users see latency | Seconds-long bursts at 100% are hidden | Resample at 1 s or finer, check runqlat or PSI | ([The USE Method](https://www.brendangregg.com/usemethod.html)) (Systems Performance 2e, ch. 1 Introduction, 1.11.1) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=2299s), 00:38:19) |
| Queueing at about 50% CPU | Affinity or pinning, intra-interval bursts, or per-CPU imbalance | `taskset -p`, cpusets, `mpstat -P ALL 1` | ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=3487s), 00:58:07) |
| Value looks fine in isolation | No baseline: a 91% cache hit ratio looked fine until peers showed above 98% | Compare with history, peers, or a micro-benchmark | (Systems Performance 2e, ch. 1 Introduction, 1.11.1) (Systems Performance 2e, ch. 9 Disks, 9.5.3) |
| Saturated resource found | Magnitude match is not an explanation | Find why demand rose (methods/workload-characterization) | (Systems Performance 2e, ch. 16 Case Study, 16.1.3) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=697s), 00:11:37) |

## Patterns and next steps

| Pattern | Likely cause | Confirm with | Sources |
|---|---|---|---|
| High load average, low CPU utilization | D-state tasks: disk, NFS or lock waits | `ps -eo state,pid,comm`, vmstat b, PSI io | (Systems Performance 2e, appendix A USE Method: Linux) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=151s), 00:02:31) ([Performance Analysis for BSD](https://www.youtube.com/watch?v=uvKMptfXtdo&t=316s), 00:05:16) |
| vmstat r persistently above CPU count | CPU saturation | `runqlat`, `sar -q` | (Systems Performance 2e, appendix A USE Method: Linux) |
| High scheduler latency, low utilization | cgroup quota or hypervisor throttling | %steal, `cpu.stat` throttling | (Systems Performance 2e, ch. 6 CPUs, 6.6.16) |
| High %util, low await on NVMe or RAID | Parallel device, probably not saturated | Latency and queue length | (Systems Performance 2e, appendix B sar Summary) (Systems Performance 2e, ch. 9 Disks, 9.3.9) |
| Sustained pgscank or any pgscand | Memory saturation | `drsnoop` for the stalled processes | (Systems Performance 2e, ch. 7 Memory) (BPF Performance Tools, ch. 7 Memory, 7.2.2) |
| Rising retransmits or drops | Network saturation or errors | EDEV counters, link health, path hops | (Systems Performance 2e, appendix A USE Method: Linux) (Systems Performance 2e, ch. 10 Network, 10.5.2) |
| Throughput below line rate on a cloud instance | Instance or cgroup cap | Cap throttle counters | ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=1707s), 00:28:27) |
| One or two stripe disks at 100%, peers idle, no errors | Sloth disk (failing media) | Per-disk latency maximums | ([Utilization Heat Maps](https://www.brendangregg.com/HeatMaps/utilization.html)) |
| All disks hit 100% together in periodic bursts | Likely normal flushing, or a periodic dump with fsync | Confirm app impact before acting | ([Utilization Heat Maps](https://www.brendangregg.com/HeatMaps/utilization.html)) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=761s), 00:12:41) |
| Queue or slot-table full alarm | Saturation from unexpected load | Workload characterization of the extra load | ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=1378s), 00:22:58) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=697s), 00:11:37) |

Field lesson: a customer blamed packet loss for multi-second database latency. A five-minute USE pass found memory exhausted with paging, and disks bursting to 100% because a Redis dump fsynced every 5 minutes. Do the broad pass before deep-tracing the suspect. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=585s), 00:09:45) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=618s), 00:10:18) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=651s), 00:10:51)

Field lesson: in a "system is slow" demo, the pass found no strained resource. A brief trace then showed the program blocked in `accept()`, waiting for work, so the issue went back to the application owner within minutes. ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY&t=612s), 00:10:12)

Field lesson (Apollo 11): the 1202 alarm meant the guidance computer's fixed table of core sets, in effect its run queue, had filled. Workload characterization then traced the extra load to the rendezvous radar, which used about 13 to 15% of CPU on useless work. Find the unexpected load instead of enlarging the queue. ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=650s), 00:10:50) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=697s), 00:11:37) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=1378s), 00:22:58)

## Traps

- **Load averages.** They are exponentially damped, and on Linux they include D-state tasks. One hot thread from idle reads only about 0.6 after a minute. Glance at them for the trend only. (Systems Performance 2e, appendix A USE Method: Linux) ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2426s), 00:40:26)
- **iowait.** It is a form of idle time, not CPU utilization or disk saturation, and it shifts with CPU load. Measure disk latency directly. (Systems Performance 2e, ch. 9 Disks, 9.3.11) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=1154s), 00:19:14) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=519s), 00:08:39)
- **svctm.** Legacy (older sysstat): `svctm` does not apply to current Linux; it is wrong for parallel devices and is gone from newer sysstat, so use await and aqu-sz. (Systems Performance 2e, ch. 9 Disks, 9.6.2) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Averages.** System-wide averages hide one hot CPU or device. For many devices, also count how many are hot, or use a utilization heat map. ([Utilization Heat Maps](https://www.brendangregg.com/HeatMaps/utilization.html)) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=1465s), 00:24:25) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=1560s), 00:26:00)
- **One-second samples.** They hide sub-second stalls. In one case a lock froze all CPUs for about 900 ms and showed only as a dip. ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=3229s), 00:53:49) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=1239s), 00:20:39)
- **Single-score bottleneck detectors.** Distrust them and read the raw metrics instead. Red/green colouring suits errors only. ([K9Toolkit](https://www.brendangregg.com/k9toolkit.html)) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=500s), 00:08:20)
- **Counter correctness.** Counters can be buggy or skipped by new kernel code paths, and rates must use the measured interval. Cross-check suspicious values with a second tool. ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html)) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=729s), 00:12:09) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=1537s), 00:25:37)
- **Forgotten resources.** Do not skip a resource because no metric exists. Buses, controllers, FDs, task limits and locks are the most often forgotten. ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) ([The USE Method](https://www.brendangregg.com/usemethod.html))
- **Too-short resource lists.** A pass over CPU, memory, disk and network alone misses storage capacity, controllers, interconnects, software resources and imposed limits. ([The USE Method](https://www.brendangregg.com/usemethod.html)) (Systems Performance 2e, appendix A USE Method: Linux)
- **Error-path results.** A high benchmark result may be failed requests, because error paths run faster. Always check the error rate. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=2666s), 00:44:26)

## Beyond triage

- **Benchmarks.** Run USE during the benchmark to name the limiter. If nothing reached 100%, the limit was not reached, and the client or a single-threaded tool may be the real limiter. See methods/active-benchmarking. (Systems Performance 2e, ch. 12 Benchmarking, 12.3.4) ([Active Benchmarking](https://www.brendangregg.com/activebenchmarking.html)) (Systems Performance 2e, ch. 12 Benchmarking, 12.3.7)
- **Headroom.** Do not extrapolate headroom linearly from one resource. Check client CPU and per-port NICs too. ([Up to 2 Gbytes/sec NFS](https://www.brendangregg.com/blog/2008-12-15/up-to-2gbs-nfs.html))
- **Monitoring audit.** Pin each tool or metric onto the functional diagram. Unmarked components are blind spots; add them to monitoring or build them with tracing. (BPF Performance Tools, ch. 3 Performance Analysis, 3.2.3) ([Linux Performance Tools at LinuxCon North America 2014](https://www.brendangregg.com/blog/2014-08-23/linux-perf-tools-linuxcon-na-2014.html)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=1615s), 00:26:55)
- **Dashboards.** Working the full checklist by hand is long and tedious, so encode it in dashboards. A dashboard's layout sets the order in which people check things. ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=1440s), 00:24:00) ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html))
- **Subsystem analysis.** Apply USE to each block of a subsystem diagram (for example the storage stack). The questions it raises choose which probes to trace. ([Performance Analysis Superpowers with Linux BPF](https://www.brendangregg.com/Slides/OSS2017_BPF_superpowers.pdf)) ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=1873s), 00:31:13)
- **Agent skills.** USE works as an agent skill, but grade it against labs with known answers before trusting it. A quick skill Gregg wrote scored 17%. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1792s), 00:29:52)

## Conflicts and changes

- **Check order.** The 2012 talks say errors, then utilization, then saturation ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=2072s), 00:34:32) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=3456s), 00:57:36). The 2017 talk and the 2020 book put saturation before utilization ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=1248s), 00:20:48) (Systems Performance 2e, ch. 2 Methodologies, 2.5.9). This file uses errors, saturation, utilization (newer sources).
- **Disk utilization threshold.** The book (2020) gives 60%, citing M/D/1 (Systems Performance 2e, ch. 9 Disks, 9.3.9), and the 2015 talk gives 60/80% ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY&t=2443s), 00:40:43). The website (undated) and the 2012 talk give 70% ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=2135s), 00:35:35). Gregg calls the exact figure arbitrary. This file uses the book's 60% and treats 70% as equivalent.
- **Steal in CPU utilization.** The website includes `st` ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)), while the book (2020) computes 100 - (%iowait + %steal + %idle) (Systems Performance 2e, appendix A USE Method: Linux). This file uses the book's version and treats steal as a separate hypervisor signal.
- **runqlen overhead.** This file follows the 2019 BPF book, which says it samples at 99 Hz at negligible cost (BPF Performance Tools, ch. 6 CPUs, 6.3.4).
- **Stopping rule.** The 2015 talk says finish the checklist and then report, without drilling down by default ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY&t=2443s), 00:40:43). The book (2020) says investigate the finding, then resume the pass (Systems Performance 2e, ch. 2 Methodologies, 2.5.9). This file uses the book's version.
- **Whole applications.** The website says do not force USE onto whole applications ([The USE Method](https://www.brendangregg.com/usemethod.html)). The 2016 talk applies it to an entire application, using busy worker threads as utilization, queued work as saturation and request errors as errors ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=2174s), 00:36:14). This file applies USE to components, including pools.
- **Load average.** The 2007 talk divides load by CPU count as a first impression ([Solaris Performance: Introduction](https://www.brendangregg.com/Slides/Sun2007_Solaris_Performance_Intro.pdf)). The 2020 book excludes it from CPU checks (Systems Performance 2e, appendix A USE Method: Linux). This file uses it as a glance only.
- **Placement in the order.** The website lists workload characterization before USE ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)). The 2012 talks and the 2019 talk put USE right after the problem statement or the 60-second checklist ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=1703s), 00:28:23) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1666s), 00:27:46). This file follows the 2019 talk.
- **Lock statistics config name.** The book (2020) and the website both write CONFIG_LOCK_STATS=y (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)). This file uses CONFIG_LOCK_STAT.
- **iostat columns.** Legacy (older sysstat): `avgqu-sz` and `svctm` do not apply to current Linux iostat, where `aqu-sz` replaces `avgqu-sz` and `svctm` has been removed ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). Current iostat shows `aqu-sz` and splits await into `r_await`/`w_await` ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1211s), 00:20:11).
- **PSI.** The 2018 talk said PSI was not yet merged ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo)). It merged in 4.20 and is in the 2020 book (Systems Performance 2e, ch. 6 CPUs, 6.6.1). It postdates the 2019 BPF book's USE section (not from Gregg's material: a note on later Linux changes, still to be confirmed).
- **cgroup naming.** The book (2020) and the 2017 talks use v1 names (`throttled_time`, `blkio.throttle.*`) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)). This file uses v2 names (`throttled_usec`, `io.max`, `*.pressure`). The lab machine (Ubuntu 24.04, kernel 6.8) mounts cgroup2fs at `/sys/fs/cgroup`, and a new cgroup there has `cpu.stat` with `throttled_usec`, plus `io.max`, `io.stat` and `cpu.pressure` (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). Whether v2 is the default on other systems was not checked (not from Gregg's material: a note on later Linux changes, still to be confirmed).
- **Tool names.** Legacy (SystemTap and older tools): the 2013 checklists name SystemTap, dstat, nicstat, ifconfig and netstat, which are not the current Linux tools ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html)). This file uses BCC/bpftrace, perf, `ip`, `ss` and `nstat`; dstat has been unmaintained since 2019 (not from Gregg's material: a note on later Linux changes, still to be confirmed).
- **CPU and memory error reporting.** `mcelog` is deprecated, and this file uses rasdaemon (not from Gregg's material: a note on later Linux changes, still to be confirmed).
- **Netflix Vector.** The 2014 talk's Vector dashboard was retired for PCP/Grafana tooling (not from Gregg's material: a note on later Linux changes, still to be confirmed).
- **CPU shares.** One 2017 talk defines U and S for shares ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=614s), 00:10:14), while the other calls them an open problem ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=983s), 00:16:23). This file uses the book's reverse-diagnosis flow (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2).
- **Apollo 1202 alarm.** The 2016 talk classes core set exhaustion and its 1202 alarm as the error ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=622s), 00:10:22). The keynote calls the 1202 a "saturation error", raised when a new task cannot launch because the core set area is full ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=1378s), 00:22:58), which is close to the website's description of overflow alarms as saturation turning into errors ([The USE Method](https://www.brendangregg.com/usemethod.html)). This file follows the website: watch occupancy as saturation, and the alarm marks the point where it becomes an error.
- **File descriptor saturation.** The website and the book's chapter 2 give waiting on allocation as possible saturation for process and FD limits ([The USE Method](https://www.brendangregg.com/usemethod.html)) (Systems Performance 2e, ch. 2 Methodologies, 2.5.9). This file follows Appendix A, which marks it not applicable, and treats it as usually n/a (Systems Performance 2e, appendix A USE Method: Linux).
- **bpftrace tracepoint argument syntax.** Current bpftrace docs expose tracepoint arguments as the `args` record and access fields with a dot, as in `args.filename`, so the `raw_syscalls:sys_exit` one-liner uses `args.ret`; its group (2) is unchanged ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), docs/language.md).
