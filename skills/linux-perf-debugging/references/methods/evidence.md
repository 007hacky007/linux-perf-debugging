# Proving a performance root cause (evidence)

## When to load this file
Read this file once you have found a likely cause and before you write the answer. Typical moments are "it's CPU throttling", "the disk is slow", "threads are stuck in D state", "it's a lock", "this function is hot" or "it's memory pressure". Also read it when the problem comes and goes, or when a tool failed or was refused and you must decide what still counts as proof. The file covers four things:

- the minimum evidence for each kind of verdict;
- how to confirm that evidence and quote it;
- how to handle intermittent problems;
- how to record what you could not check.

Method background is in methods/scientific-method, methods/drill-down and methods/use. Resource internals are in the resources/* files.

## Rules of evidence (apply to every verdict)

1. After broad triage, narrow the findings to a few leads, and examine those before digging elsewhere. Confirm each decisive number with a short targeted command, and keep its output. ([Linux Performance Analysis in 60s (video)](https://www.brendangregg.com/blog/2015-12-03/linux-perf-60s-video.html)) ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf)) (Systems Performance 2e, ch. 16 Case Study)
2. One-second average metrics can hide microbursts. ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2663s), 00:44:23)
3. Skip the first report line of vmstat, iostat and pidstat, because it averages since boot. Quote interval lines only. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.3) ([Psio](https://www.brendangregg.com/psio.html)) ([CacheKit](https://www.brendangregg.com/cachekit.html))
4. Paste the exact output lines the verdict depends on, with units. A misread unit prefix once hid a real 1000x regression, and a script that stripped "KB/s" units once mixed bytes/s with KB/s and created a false 1000x variance. ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=915s), 00:15:15) ([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4&t=1335s), 00:22:15)
5. State the cause as a fraction of user-visible time, such as average transaction or query time. File system time of 180 of 200 ms (90%) means removing it could improve performance up to 10x, while 2 of 200 ms (1%) steers the investigation elsewhere. (Systems Performance 2e, ch. 8 File Systems, 8.5.2) ([File System Latency: part 3](https://www.brendangregg.com/blog/2011-05-18/file-system-latency-part-3.html)) ([DTrace Intro](https://www.brendangregg.com/Slides/dtrace_topics_intro.pdf))
6. Show that the application actually blocks on the resource. Being busy is not enough, because write-back and read-ahead keep disks busy while no request waits. (Systems Performance 2e, ch. 1 Introduction, 1.11.1) (Systems Performance 2e, ch. 8 File Systems, 8.5.2) (Systems Performance 2e, ch. 9 Disks, 9.3.9)
7. Confirm the decisive number with an independent counter, or with a second tool that reads a different data source. ([DRAM Latency](https://www.brendangregg.com/blog/2009-02-06/dram-latency.html)) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf))
8. Prefer distributions to averages. A mean hides modes and outliers, and it can land where no request actually falls. (BPF Performance Tools, ch. 1 Introduction, 1.4) ([Frequency Trails: What the Mean Really Means](https://www.brendangregg.com/FrequencyTrails/mean.html))
9. Stop when the causes you found explain the bulk of the problem, when the potential ROI is less than the cost of analysis, or when there are bigger ROIs elsewhere. For a 3x CPU rise, a cause worth 12% does not explain the bulk, while one near 66% would. (Systems Performance 2e, ch. 2 Methodologies, 2.3.6) A methodology also helps decide when to give up: it is better to try for a week and then turn attention elsewhere than to spend six months. ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
10. A magnitude that fits is still not an explanation. You must also say why the demand grew. (Systems Performance 2e, ch. 16 Case Study, 16.1.3)
11. Write down negative findings, such as zero retransmits or a clean kernel log. Also write down every metric you could not get, and label it a known unknown. ([Linux Performance Analysis in 60s (video)](https://www.brendangregg.com/blog/2015-12-03/linux-perf-60s-video.html)) ([The USE Method](https://www.brendangregg.com/usemethod.html))
12. Write the chain from the symptom down to the cause, one "why" per link, and attach the evidence for each link. List contributing factors and test artifacts separately from the root cause, because a single cause is rare. (Systems Performance 2e, ch. 2 Methodologies, 2.5.12) (Systems Performance 2e, ch. 16 Case Study, 16.1.8) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
13. Write the initial hypotheses down and test each one. In the book's case study, the initial guesses were cache contention relieved by running one component in isolation, and CPU bursting on the container platform. (Systems Performance 2e, ch. 16 Case Study, 16.1.1) Legacy (DTrace) example: a one-liner on malloc sizes rejected huge (5 GB) mallocs by finding only small allocations. ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=2943s), 00:49:03)
14. Change one factor at a time and revert any change that did not help. After a fix, measure again with the same tool. A predicted gain is only an estimate until you have measured it. (Systems Performance 2e, ch. 2 Methodologies, 2.5.6) ([DTracing vim Latency](https://www.brendangregg.com/blog/2006-11-04/dtracing-vim-latency.html)) ([Observability Matters: How DTrace Helped Twitter](https://www.brendangregg.com/Slides/OSCON2007_Observability_DTrace_Twitter.pdf))

### Units you will quote

| Field | Unit | Note |
|---|---|---|
| cgroup v2 `cpu.stat` `throttled_usec`, `usage_usec` | microseconds | cgroup v1 used `throttled_time` in nanoseconds (BPF Performance Tools, ch. 15 Containers, 15.2.6) |
| `/proc/PID/schedstat` fields 1 and 2 | nanoseconds | field 2 is the cumulative time spent waiting on a run queue ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E)) (Systems Performance 2e, appendix A USE Method: Linux) |
| `runqlat` | µs, or ms with `-m` | power-of-two buckets read as `[a, b)` ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html)) (BPF Performance Tools, ch. 5 bpftrace, 5.14.3) |
| `runqslower` threshold | microseconds | default threshold is 10000 (BPF Performance Tools, ch. 6 CPUs, 6.3.5) |
| `offcputime -m/-M`, totals | microseconds | totals add up across all threads (Systems Performance 2e, ch. 5 Applications, 5.5.3) (BPF Performance Tools, ch. 13 Applications, 13.2.5) |
| `ext4slower`/`xfsslower` threshold and LAT | milliseconds | default threshold is 10 ms (BPF Performance Tools, ch. 8 File Systems, 8.3.21) |
| iostat `r_await`/`w_await` | ms | includes time in the driver request queue. Legacy (older sysstat): the column is `avgqu-sz`, the average number of requests waiting and active on the device (BPF Performance Tools, ch. 9 Disk I/O, 9.2.1) ([Poor Disk Performance](https://www.brendangregg.com/blog/2021-05-09/poor-disk-performance.html)). Current sysstat: `aqu-sz` is the mean queue length (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| PSI `avg10/avg60/avg300` | percent of time stalled | the `some` line means one or more tasks were stalled (Systems Performance 2e, ch. 9 Disks, 9.6.3) (Systems Performance 2e, ch. 6 CPUs, 6.6.1) |
| `perf report` overhead | percent of samples | call-graph percentages are relative to the parent frame ([perf CPU Sampling](https://www.brendangregg.com/blog/2014-06-22/perf-cpu-sample.html)) |

## Minimum proof set per verdict

| Verdict | Required together | Not proof on its own |
|---|---|---|
| CPU quota throttling | the quota (cgroup v1 `cpu.cfs_quota_us`) and `nr_throttled` and `throttled_time` (ns) rising across two reads ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1514s), 00:25:14); the cgroup v2 names are `cpu.max` and `throttled_usec`; also run-queue or pressure data (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) | usage that sits exactly at the cap ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1630s), 00:27:10) |
| CPU saturation | CPU consumers with their shares, plus run-queue latency or PSI cpu | load average, which on Linux also counts D-state tasks (BPF Performance Tools, ch. 6 CPUs, 6.3.3) (Systems Performance 2e, ch. 6 CPUs, 6.5.1) (Systems Performance 2e, ch. 6 CPUs, 6.6.1) |
| Tasks stuck in D state | the tasks, their wait point, the device and the layers under it, the state of each, and kernel log lines | high load while CPUs sit idle ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) (BPF Performance Tools, ch. 14 Kernel, 14.4.2) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=137s), 00:02:17) |
| Slow or throttled writes | per-device latency and utilization, the writer and its share, its sync pattern, and any I/O limit next to the observed rate | `%util` close to 100% on a device that serves requests in parallel (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4) ([Psio](https://www.brendangregg.com/psio.html)) (Systems Performance 2e, ch. 9 Disks, 9.3.9) |
| Lock contention | the holder, the waiters, wait and hold durations, and the share of request time | futex totals swollen by idle worker threads (BPF Performance Tools, ch. 13 Applications, 13.2.14) (Systems Performance 2e, ch. 5 Applications, 5.4.6) (BPF Performance Tools, ch. 13 Applications, 13.2.7) |
| Code-level CPU cost | the hot function and its sample share, complete stacks, and the line or instruction when the code is at fault | call counts, since a frequent call is not necessarily costly ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=152s), 00:02:32) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.8) ([Observability Matters: How DTrace Helped Twitter](https://www.brendangregg.com/Slides/OSCON2007_Observability_DTrace_Twitter.pdf)) |
| Memory pressure | reclaim or swap rates, PSI memory, the limit next to usage, and an application-visible stall | a low "free" figure (Systems Performance 2e, ch. 7 Memory, 7.4.2) (BPF Performance Tools, ch. 7 Memory) (Systems Performance 2e, ch. 7 Memory) |

### CPU quota or throttling

The proof has three parts:
1. The configured limit, quoted as read.
2. Throttle counters that grow between two readings.
3. Per-namespace run-queue latency or `cpu.pressure` showing that the stall actually delays the task. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=2236s), 00:37:16)

(not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=2236s), 00:37:16)

```sh
# group 1
cat /sys/fs/cgroup/CGROUP/cpu.max
cat /sys/fs/cgroup/CGROUP/../cpu.max
cat /proc/PID/cgroup
stat -c %i /sys/fs/cgroup/CGROUP
cat /sys/fs/cgroup/CGROUP/cpu.stat
sleep 10
cat /sys/fs/cgroup/CGROUP/cpu.stat
stat -c %i /sys/fs/cgroup/CGROUP
cat /sys/fs/cgroup/CGROUP/cpu.pressure
mpstat -P ALL 1 5
grep nonvoluntary_ctxt_switches /proc/PID/status
```

Derive these numbers from the two readings:
- The share of periods that were throttled: Δ`nr_throttled` divided by Δ`nr_periods`. (BPF Performance Tools, ch. 15 Containers, 15.2.6)
- Throttled time accumulated per second of wall clock: Δ`throttled_usec` divided by the elapsed time. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- The average stall per throttle event: Δ`throttled_time` divided by Δ`nr_throttled`, with cgroup v1 `throttled_time` in nanoseconds. ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=1868s), 00:31:08) On cgroup v2 the field is `throttled_usec`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

```text
cpu.max: 200000 100000
t0 nr_periods 5120  nr_throttled 812  throttled_usec 40210000
t1 nr_periods 5220  nr_throttled 893  throttled_usec 44380000
-> 81 of 100 periods throttled, 417 ms of throttled time per second, ~51 ms per event
```

- (lab check pending) The throttled-period ratio is how often the quota was hit, not the share of CPU time lost. The kernel may add up `throttled_usec` across CPUs, so do not report it as a bounded fraction of wall time. ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- (lab check pending) A limit on a parent cgroup can bind while the leaf shows no throttling. Read `cpu.max` and `memory.max` on every ancestor listed in `/proc/PID/cgroup`. ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab)) ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))
- (lab check pending) If the cgroup directory inode changed between the two reads, the container was recreated, so discard those deltas. ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- If the throttle counters stay flat while involuntary switches climb, check these statistics in order: throttled time, nonvoluntary context switches, host idle CPU, cpuset CPUs at 100% busy, and all other tenants idle. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) In the talk's decision flow, idle host CPU while the container is still switched off CPU points to something unusual, such as interrupts, that needs further digging. If other tenants are not idle, that means share contention; if they are idle, the physical CPU is throttled. ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=2084s), 00:34:44)
- Inside a container, `free`, `mpstat` and the load average describe the host, while `top` shows host figures in its summary and lists only container processes. Quote the cgroup files or a host-side view instead. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.1) (BPF Performance Tools, ch. 15 Containers, 15.2.2)

```sh
# group 2
# overhead: hooks every wakeup and switch; can pass 10% on busy hosts; keep to 10 s
runqlat --pidnss -m 10 1
```

A confirming experiment needs the owner's agreement first. Lift the cap and watch whether usage rises. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1630s), 00:27:10) ([What is Observability](https://www.brendangregg.com/blog/2021-05-23/what-is-observability.html))

```sh
# group 3
# save the current quota and period from cpu.max first (group 1 above)
echo "max 100000" > /sys/fs/cgroup/CGROUP/cpu.max
# rollback:
echo "OLDQUOTA OLDPERIOD" > /sys/fs/cgroup/CGROUP/cpu.max
```

Package note: Ubuntu and Debian name the BCC tools with a `-bpfcc` suffix and place them in `/usr/sbin`, with no `/usr/share/bcc/tools` directory, so the unsuffixed names above fail on Ubuntu 24.04. Run for example `sudo runqlat-bpfcc --pidnss -m 10 1`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Fedora and RHEL install them in `/usr/share/bcc/tools`. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

### CPU saturation and run-queue latency

Gather these three pieces:
- The CPU consumers and the share each takes, both per CPU and per process. (Systems Performance 2e, ch. 6 CPUs, 6.5.1)
- A run-queue latency histogram, growth in schedstat field 2, or PSI cpu. (BPF Performance Tools, ch. 6 CPUs, 6.3.3) (Systems Performance 2e, appendix A USE Method: Linux)
- The `r` column of `vmstat 1`, a run-queue length (saturation) metric, as a cross-check. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html))

```sh
# group 1
vmstat 1 5
mpstat -P ALL 1 5
pidstat -u 1 5
cat /proc/pressure/cpu
cat /proc/PID/schedstat
sleep 10
cat /proc/PID/schedstat
```

- On Linux, `vmstat r` counts both running and runnable tasks. Call it saturation only when r stays well above the CPU count, not merely above zero. ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) (Systems Performance 2e, appendix A USE Method: Linux)
- Field 2 of `/proc/PID/schedstat` (`sched_info.run_delay`) is a per-process CPU saturation metric. ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E)) Its change divided by elapsed time is the share of wall time the task spent queued for a CPU. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Reference shapes: a healthy 48-CPU host had its mode at 2-15 µs, while an overloaded build server was tri-modal, with its slowest mode in the 8-16 ms bucket. Always compare with an idle baseline from the same host. (BPF Performance Tools, ch. 6 CPUs, 6.3.3) ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html)) The book's example runqlat histogram has a main mode at 2-3 µs and another large mode at 16-32 ms. (BPF Performance Tools, ch. 3 Performance Analysis, 3.4.10)
- To size the impact, estimate the waiting share as load/CPUs minus 1, and the speedup as 1/(1 minus that share). A load of 85 on 48 CPUs works out to about 4x. (Systems Performance 2e, ch. 16 Case Study, 16.1.3)
- A thread leaves the CPU when it blocks on I/O or a lock, yields, uses up its time slice, is preempted, is interrupted by a device, or exits. (Systems Performance 2e, appendix D Solutions to Selected Exercises)

```sh
# group 2
# runqlen samples at 99 Hz, negligible cost; runqlat traces the scheduler, keep to 10 s
runqlen 10 1
runqlat -m -p PID 10 1
perf stat -e cs -a -I 1000 -- sleep 5
```

### Tasks blocked in uninterruptible (D) state

Gather these five pieces:
- Which tasks are in D state, taken from several snapshots, because one snapshot is not a profile. ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=2210s), 00:36:50) ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html))
- What each task waits on, read from its kernel stack, for example with `offcputime --state 2`. (BPF Performance Tools, ch. 14 Kernel, 14.4.2)
- The device or mount involved, and which disks were busy, with per-event disk I/O latency. ([Performance Wins with BPF: Getting Started](https://www.youtube.com/watch?v=wyfhjr_ufag&t=187s), 00:03:07) ([The DTrace Book](https://www.youtube.com/watch?v=kmP-jqP2VHk&t=196s), 00:03:16)
- The health of that device and of each of its layers. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=3569s), 00:59:29)
- Whether the I/O is slow or stuck. Read the device's completed I/O twice, a few seconds apart (`/sys/block/DEV/stat`, `/sys/block/DEV/inflight`). If tasks wait but nothing completes, the requests are held in a layer, not served slowly by the disk, and "tasks blocked on I/O" is not yet the root cause: find the layer that holds them. Usual holders: a suspended device-mapper device (`/sys/block/dm-N/dm/suspended` is 1; `sudo dmsetup info` shows State SUSPENDED), an NFS server that stopped answering ("not responding" in dmesg), multipath with no working path that queues I/O (`multipath -ll`), a frozen file system (fsfreeze), and a failed md array (`/proc/mdstat`). (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- What the blocked tasks' kernel stacks name, and who holds that layer. Without root `wchan` reads `-`, so read one thread's stack with `sudo cat /proc/PID/task/TID/stack`. `percpu_rwsem_wait` directly above `vfs_write` is a frozen file system (`fsfreeze -f`, often from a snapshot or backup tool; `fsfreeze -u MOUNT` thaws it), `rpc_` or `nfs_` frames are an NFS server, `jbd2_journal_wait_updates` and other `jbd2_` frames are the ext4 journal, and `blk_io_schedule` or `rq_qos_wait` is the device or an io.max throttle. Then name the process or job that holds the layer, from the processes started near the onset (`ps -eo pid,etimes,args --sort=-etimes`), its unit and its log. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- System log lines, a standard place to check server status. ([Fishworks Overview](https://www.brendangregg.com/Slides/CEC2008_fishworks_overview.pdf))

```sh
# group 2
ps -eLo state,pid,tid,wchan:32,comm
cat /proc/PID/task/TID/wchan
sudo cat /proc/PID/task/TID/stack
vmstat 1 5
cat /proc/pressure/io
lsblk -o NAME,TYPE,MAJ:MIN,ROTA,MOUNTPOINT
cat /proc/mdstat
grep nfs /proc/mounts
iostat -xz 1 5
dmesg -T
# slow or stuck: completed I/O and in-flight requests per device, read twice
cat /sys/block/DEV/stat /sys/block/DEV/inflight; sleep 5; cat /sys/block/DEV/stat /sys/block/DEV/inflight
# device-mapper layers: 1 means suspended (no root needed); dmsetup needs sudo
grep . /sys/block/dm-*/dm/name /sys/block/dm-*/dm/suspended
sudo dmsetup info
```

- Take repeated thread snapshots in a loop, about every 0.1 s for about a minute, to build an off-CPU profile. ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=2210s), 00:36:50)
- Reading `/proc/PID/task/TID/stack` requires root. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) The kernel configuration can also leave it empty. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- `io_schedule` under `vfs_read` or `generic_file_read_iter` in the stack means the thread is waiting on storage reads. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
- `xfs_buf_submit_wait` beneath a lookup or stat path means metadata is being read from disk. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
- `rwsem_down_read_failed`, `mutex_lock` or `down()` in the stack mean a kernel lock wait, not disk I/O. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html))
- D state does not always mean disk. In 4.12 roughly 400 kernel paths used TASK_UNINTERRUPTIBLE, and a hung NFS mount can push load into the thousands while CPUs sit idle. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=137s), 00:02:17)
- Inspect every layer. An md device can report zero await and utilization while its member disks are busy, so quote the members as well as the virtual device. ([Performance Wins with BPF: Getting Started](https://www.youtube.com/watch?v=wyfhjr_ufag&t=187s), 00:03:07) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=3621s), 01:00:21)
- A disk that reports no soft errors is not cleared, because disks can show bad latency without them. Break latency down by disk to find the slow one. ([Shouting in the Datacenter (making of)](https://www.youtube.com/watch?v=lMPozJFC8g0&t=57s), 00:00:57)

```sh
# group 2
# offcputime traces the scheduler; cost tracks the switch rate; filter by PID, 10 s
offcputime -K --state 2 -p PID 10
biolatency -D -m 10 1
nfsiostat 1 5
nfsstat -c
smartctl -a /dev/DEV
```

In `--state`, 0 is TASK_RUNNING, 1 is TASK_INTERRUPTIBLE and 2 is TASK_UNINTERRUPTIBLE. (BPF Performance Tools, ch. 14 Kernel, 14.4.2)

### Slow or throttled writes

Gather these four pieces, then use file-system-layer latency to show whether the application really waits:
- Block-device metrics such as iostat; file-system latency, as measured by ext4slower, is more useful because block I/O is asynchronous to the application. ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=574s), 00:09:34)
- The process that writes, and its share of the total I/O. ([Psio](https://www.brendangregg.com/psio.html))
- How it syncs: fsync calls, O_SYNC or O_DSYNC opens, or plain buffered writes. ([SLOG Screenshots](https://www.brendangregg.com/blog/2009-06-26/slog-screenshots.html))
- Any configured I/O limit, quoted beside the rate actually observed. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4)

```sh
# group 1
iostat -xz 1 5
pidstat -d 1 5
cat /proc/PID/io
grep -E 'Dirty|Writeback' /proc/meminfo
cat /proc/sys/vm/dirty_ratio
cat /proc/sys/vm/dirty_background_ratio
cat /proc/sys/vm/dirty_expire_centisecs
cat /proc/PID/fdinfo/FD
cat /sys/fs/cgroup/CGROUP/io.max
cat /sys/fs/cgroup/CGROUP/io.stat
sleep 10
cat /sys/fs/cgroup/CGROUP/io.stat
cat /sys/fs/cgroup/CGROUP/io.pressure
```

- High await together with a deep queue means the workload is to blame, for example write bursts or very large I/O. ([Poor Disk Performance](https://www.brendangregg.com/blog/2021-05-09/poor-disk-performance.html))
- High await with a queue of about 1-2 and normal request sizes means the device itself is slow. ([Poor Disk Performance](https://www.brendangregg.com/blog/2021-05-09/poor-disk-performance.html))
- In biosnoop, latencies that climb step by step (10, 20, 30, 40 ms) show the device working off a queue. Uniformly large latencies with no climb point to a slow device. ([Poor Disk Performance](https://www.brendangregg.com/blog/2021-05-09/poor-disk-performance.html))
- Kernel threads issue write-back, so a flush thread can show up with disk I/O. Attribute I/O per process from per-process block counters. ([Psio](https://www.brendangregg.com/psio.html)) (BPF Performance Tools, ch. 9 Disk I/O, 9.3.3) On Linux these are `write_bytes` in `/proc/PID/io` and `pidstat -d`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- The `flags:` field in fdinfo is octal. On x86, O_DSYNC is 010000 and O_SYNC is 04010000. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- I/O throttling is shown when cgroup I/O counters grow at exactly the rate set in `io.max`. A plateau at a suspiciously round figure is the usual tell. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Report a high `w_await` only if file-system latency is high too. Write-back normally hides write latency, so reads stuck behind flushes, seen in `r_await`, are often the real pain. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1170s), 00:19:30) (Systems Performance 2e, ch. 9 Disks, 9.6.1)

```sh
# group 2
# FS-level tools time every operation (cost grows with op rate); 10 s, repeat if needed
timeout 10 ext4slower 10
timeout 10 biolatency -D -F -m 8 1
timeout 10 syncsnoop
timeout 10 bpftrace -e 'tracepoint:syscalls:sys_enter_fsync,tracepoint:syscalls:sys_enter_fdatasync { @[comm, probe] = count(); } interval:s:8 { exit(); }'
```

### Locks

The proof names who holds the lock, who waits for it and how long each waits. It then turns the wait into a share of request or transaction time. (Systems Performance 2e, ch. 5 Applications, 5.4.6) ([DTrace Intro](https://www.brendangregg.com/Slides/dtrace_topics_intro.pdf))

```sh
# group 2
# count the call rate first; uprobes cost ~1.3-1.9 us per event and can slow the target 2x
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
funccount -d 1 'c:pthread_mutex_*lock'
perf lock contention -a -b -- sleep 10
klockstat -d 10
timeout -s INT 10 pmlock.bt PID
timeout -s INT 10 pmheld.bt PID
offwaketime -f -p PID 10
perf record -a -g -F 99 -o $D/perf.data -- sleep 10
# cache-line contention; samples memory accesses, keep to 10 s
perf c2c record -a -o $D/c2c.data -- sleep 10
rm -r "$D"
```

- For user-space mutexes, match lock addresses between pmlock (wait times) and pmheld (hold times). The holder's stack shows which code to change. (BPF Performance Tools, ch. 13 Applications, 13.2.14) (Systems Performance 2e, ch. 5 Applications, 5.5.7)
- Spin locks burn CPU rather than blocking. They appear as `native_queued_spin_lock_slowpath` beneath `_raw_spin_lock*`, and the frames above name the lock. (BPF Performance Tools, ch. 14 Kernel, 14.4.6)
- An off-CPU stack ending in futex or a condition variable shows only the thread that waited. The waker stack shows who released it. (BPF Performance Tools, ch. 14 Kernel, 14.4.3) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=2518s), 00:41:58)
- A large futex share in a profile or syscall count is not proof of contention, because idle workers waiting for work dominate it. Confirm with stacks on the request path. (BPF Performance Tools, ch. 13 Applications, 13.2.7)
- `perf c2c` (4.10+) finds cache-line contention and false sharing between threads, which matters when lock or atomic frames are hot. (Systems Performance 2e, ch. 3 Operating Systems, 3.4.1) ([Linux perf Examples](https://www.brendangregg.com/perf.html))
- An optional confirming experiment: confine the workload to fewer CPUs. One multithreaded application ran 28x faster pinned to one CPU, and a benchmark doubled its throughput on 1 CPU against 72. Both results confirmed contention. Undo the pinning afterwards, because it is not the fix. ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2267s), 00:37:47) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1573s), 00:26:13)
- (lab check pending) A core-count sweep gives a stronger contention signal. Pin to 1, 2, N/4, N/2 and N CPUs and record throughput at each step. Gains far below linear per added core mark the knee, and that is the point to profile and compare against the 1-CPU profile. ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))
- `/proc/lock_stat`, with waittime and holdtime columns, is available with CONFIG_LOCK_STATS=y. ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html)) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html))

```sh
# group 3
# diagnostic only; first record the current mask
taskset -cp PID
taskset -cp 0 PID
# rollback:
taskset -cp ORIGCPULIST PID
```

### Code-level CPU cost

The proof is the hot function and its share of samples. When the code itself is at fault, add the line or the instruction. ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=152s), 00:02:32) ([Flame Graph Search](https://www.brendangregg.com/blog/2015-08-11/flame-graph-search.html))

```sh
# group 2
# 99 Hz sampling: low, bounded overhead; 10 s, no file
perf record -F 99 -a -g -o - -- sleep 10 | perf report -i - -n --stdio --sort comm,symbol
# annotate needs a file: a private temporary directory, removed afterwards
D=$(mktemp -d); perf record -e cycles:pp -g -p PID -o $D/pp.data -- sleep 10; perf annotate -i $D/pp.data --stdio FUNC; rm -r $D
```

- Check that the total sample count is close to rate × seconds × CPUs. A very small count means the host was idle or taken out of rotation. ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY&t=1288s), 00:21:28)
- Multiply call-graph percentages down the tree to get an absolute share. For example, 20.97% of 63.94% is about 13.4%. ([perf CPU Sampling](https://www.brendangregg.com/blog/2014-06-22/perf-cpu-sample.html))
- A frame's share caps the possible gain but does not predict it. Removing one 10% tower recovered only 3%. ([TensorFlow Library Performance](https://www.brendangregg.com/blog/2022-04-09/tensorflow-library-performance.html))
- Stacks only one or two frames deep that never reach main or start_thread are truncated. Repair frame pointers before quoting any code path. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.8) (Systems Performance 2e, ch. 5 Applications, 5.6.2)
- Instruction-level attribution needs precise sampling (`:pp`). Without it, skid spreads samples onto neighbouring instructions, and hypervisors often hide PEBS. ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=266s), 00:04:26) ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo&t=2740s), 00:45:40)
- If the fast and slow systems show nearly identical profiles, the cause lies below the code. Quote the clock rate and IPC from both systems. ([CPU utilization is WRONG](https://www.youtube.com/watch?v=QkcBASKLyeU&t=171s), 00:02:51)
- On a shared host, profile and count with `-p PID` instead of `-a`, so other tenants do not pollute the numbers. (Systems Performance 2e, ch. 16 Case Study, 16.1.6)

### Memory pressure

Gather these four pieces:
- Reclaim and swap activity, as rates per second. (Systems Performance 2e, appendix A USE Method: Linux)
- PSI memory figures for the host or the cgroup. (Systems Performance 2e, ch. 7 Memory, 7.5.2)
- The memory limit, quoted next to current usage. ([The USE Method](https://www.brendangregg.com/usemethod.html))
- Evidence that the application itself stalls, such as direct reclaim or swap-ins. (BPF Performance Tools, ch. 7 Memory)

```sh
# group 1
vmstat 1 5
sar -B 1 5
cat /proc/pressure/memory
free -m
cat /sys/fs/cgroup/CGROUP/memory.current
cat /sys/fs/cgroup/CGROUP/memory.max
cat /sys/fs/cgroup/CGROUP/memory.high
cat /sys/fs/cgroup/CGROUP/memory.events
sleep 10
cat /sys/fs/cgroup/CGROUP/memory.events
dmesg -T
```

- Swapping (`si`/`so` in vmstat) and page scanning (`pgscank` and `pgscand` in `sar -B`) are memory saturation metrics. (Systems Performance 2e, appendix A USE Method: Linux)
- Continually nonzero `si`/`so`, or page scanning sustained for more than 10 seconds, indicates memory pressure, and a higher `pgscand` (direct reclaim) rate is bad. A low "free" with plenty "available" is just the page cache doing its job. (Systems Performance 2e, ch. 7 Memory)
- A container can swap or be OOM-killed while the host has free RAM. Judge usage against `memory.max` and against changes in `max`, `high` and `oom_kill` in memory.events. (not from Gregg's material: a note on later Linux changes, still to be confirmed) ([The USE Method](https://www.brendangregg.com/usemethod.html))
- The pain shows up as time in direct reclaim and as swap-ins. Scanning by kswapd, or swap-outs alone, may hurt no request. (BPF Performance Tools, ch. 7 Memory, 7.3.10)

```sh
# group 2
# drsnoop and swapin trace reclaim and swap-in events; usually low rate; 10 s
# Ubuntu 24.04's bpfcc-tools has no swapin: use swapin.bt or the per-process counters in resources/memory.md (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
timeout 10 drsnoop -T
timeout 10 swapin
```

## Intermittent problems

1. **Measure the symptom from the service's own log.** Extract timestamps and durations, and report the worst cases against normal (count, median, maximum) plus when the worst cases happened. One-minute averages hide multi-second stalls. (Systems Performance 2e, ch. 1 Introduction, 1.11.1) ([Frequency Trails: Outliers](https://www.brendangregg.com/FrequencyTrails/outliers.html))
2. **Watch the suspect resource with timestamps across at least one full period.** For an issue that recurred every 15 minutes, a 15-minute timed CPU profile with perf covered one period. ([Flame Scope](https://www.brendangregg.com/flamescope.html)) On a production host, cover the period with group 1 counters, which cost almost nothing, and keep each tracer or profiler within the approved limit (10 s unless the user approved more): repeat short runs at the spike times. A longer profile needs the user's approval for its duration. (not from Gregg's material: this skill's safety rule)
3. **Line the moments up.** Proof needs both timing (bad events coincide with resource spikes) and location (the spikes belong to the suspect device, cgroup or process). System-wide pressure alone does not name the process responsible. ([Shouting in the Datacenter](https://www.youtube.com/watch?v=tDacjrSCeq4&t=81s), 00:01:21) ([Shouting in the Datacenter](https://www.youtube.com/watch?v=tDacjrSCeq4&t=92s), 00:01:32) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
4. **Repeat the trigger after a change.** In one case, after the missing screws were restored, a second shout confirmed that the latency still appeared. ([Shouting in the Datacenter (making of)](https://www.youtube.com/watch?v=lMPozJFC8g0&t=262s), 00:04:22)
5. **Identify what produces the bursts.** Match timestamped events from syncsnoop, writeback and mdflush against the spike times. (BPF Performance Tools, ch. 8 File Systems, 8.3.3) (BPF Performance Tools, ch. 8 File Systems, 8.3.17) (BPF Performance Tools, ch. 9 Disk I/O, 9.3.9)
6. **If the pause is short and on-CPU,** take a long, low-rate timestamped profile, once the user has approved its duration. Find the stripe or gap on a subsecond-offset heat map and build a flame graph for that range only. White gaps across every CPU mean off-CPU blocking. ([Flame Scope](https://www.brendangregg.com/flamescope.html)) ([FlameScope Pattern Recognition](https://www.brendangregg.com/blog/2018-11-08/flamescope-pattern-recognition.html))

```sh
# group 1: counters cost almost nothing; 60 s per command, in the foreground; repeat to cover the period
iostat -xzt 1 60
pidstat -h -u -d -w 1 60
for i in $(seq 60); do echo "$(date +%T) $(head -1 /proc/pressure/io) $(head -1 /proc/pressure/cpu)"; sleep 1; done
for i in $(seq 60); do echo "$(date +%T) $(tr '\n' ' ' < /sys/fs/cgroup/CGROUP/cpu.stat)"; sleep 1; done
# group 2: a short profile at a spike time (49 Hz, low overhead), repeated if needed
timeout 10 perf record -F 49 -a -g -o - -- sleep 8 | perf report -i - --stdio --sort comm,symbol
```

- A reproduction attempt that fails does not refute the original observation, because faults tied to the environment may simply not have been triggered. ([Shouting in the Datacenter (making of)](https://www.youtube.com/watch?v=lMPozJFC8g0&t=164s), 00:02:44)
- Attaching to a task that is already blocked misses the start of its wait. If the problem can be reproduced, launch the workload under the tracer. ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html))

## When a tool fails or is denied

Work down this ladder:
1. Kernel-internals tracing is often operator-only; ask the operator to run the tool on your behalf. ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1465s), 00:24:25)
2. Fall back from BCC to a bpftrace one-liner. (BPF Performance Tools, ch. 5 bpftrace)
3. Fall back to perf or Ftrace. Both offer kprobe interfaces: perf(1) and the Ftrace kprobe_events file. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=639s), 00:10:39) (BPF Performance Tools, ch. 2 Technology Background, 2.7.2)
4. Fall back to sampling /proc and /sys. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))
5. Record what you could not check, why, and what would prove it. ([The USE Method](https://www.brendangregg.com/usemethod.html))

| Failure | Check | Fallback |
|---|---|---|
| Permission denied inside a container | tenants usually cannot trace kernel internals or the block-device I/O stack | ask the operator to run the tool for you ([Cloud Performance 8.6.4 File Systems & DTrace](https://www.youtube.com/watch?v=OxziB0s0-PY&t=248s), 00:04:08) ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1465s), 00:24:25) |
| perf EPERM in a container | the runtime's default seccomp profile blocked `perf_event_open`, so lowering paranoid does not help | profile from the host with `--cgroup` ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=2334s), 00:38:54) (BPF Performance Tools, ch. 15 Containers, 15.2.7) |
| Missing symbols or hex-only frames | perf writes supplemental symbol files (`/tmp/perf-PID.map`) to the container's /tmp, which differs from the host's | use perf namespace support or `/proc/PID/root` to reach them (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) |
| "Could not insert probe" or empty output | the kprobe target function does not exist, for example because its name has a typo | list probes with `bpftrace -l` and switch to tracepoints (BPF Performance Tools, ch. 4 BCC, 4.12.6). Appendix C gives `bpftrace -l` one-liners for listing tracepoints and USDT probes and notes that one-liners may depend on specific tracepoints or functions (Systems Performance 2e, appendix C bpftrace One-Liners) |
| BPF tool prints nothing | count the same event with `perf stat`; zero from both means the event truly is not firing | trust the perf count over the silent tool (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.7) |
| Lost events or a "Dropped" count | the perf output buffer or the BPF stack map overflowed | tune the tool, for example enlarge the stack map with profile's stack-storage-size option (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.12) |
| No tracer installed at all | crisis tools were never staged on the image | sample /proc and /sys as shown below ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y&t=653s), 00:10:53) ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)) |

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
bpftrace -l 'tracepoint:block:*'
perf stat -e block:block_rq_issue,sched:sched_switch -a -- sleep 5
# bpftrace stand-in for biolatency (tracepoints; low event rate at typical IOPS; 10 s)
bpftrace -e 't:block:block_rq_issue { @s[args.dev, args.sector] = nsecs; } t:block:block_rq_complete /@s[args.dev, args.sector]/ { @us = hist((nsecs - @s[args.dev, args.sector]) / 1000); delete(@s, (args.dev, args.sector)); } interval:s:10 { exit(); }'
# /proc kernel-stack sampling when BPF is unavailable: about 1 Hz x thread count, 10 s
for i in $(seq 1 10); do for t in /proc/[0-9]*/task/[0-9]*; do awk -v c="$(cat $t/comm 2>/dev/null)" '{ sub(/\+0x.*/, "", $2); s = (s == "" ? $2 : $2 ";" s) } END { if (s != "") print c ";" s " 1" }' $t/stack 2>/dev/null; done; sleep 1; done > $D/offcpu.folded
rm -r "$D"
```

On bpftrace 0.20.2 both `args->dev` and `args.dev` work. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Which release introduced each spelling was not checked. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

```sh
# group 1
cat /proc/diskstats
sleep 5
cat /proc/diskstats
cat /proc/sys/kernel/perf_event_paranoid
cat /proc/sys/kernel/kptr_restrict
cat /proc/sys/kernel/unprivileged_bpf_disabled
cat /proc/sys/kernel/sched_schedstats
cat /proc/sys/kernel/task_delayacct
```

- `cat /proc/diskstats` works as a rudimentary iostat, but reading it needs the kernel documentation. It can confirm that disks are busy, and tracing tools are needed to go further. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))
- On kernel 6.8 both `task_delayacct` and `sched_schedstats` read 0 by default. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Delay accounting has been off by default since about 5.14, and the `sched_stat_*` events need schedstats switched on. If both read 0, either report that or enable them with agreement. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

```sh
# group 3
# note the current values from the group 1 reads above first
sysctl -w kernel.task_delayacct=1
sysctl -w kernel.sched_schedstats=1
# rollback after measuring (use the original values if they were not 0):
sysctl -w kernel.task_delayacct=0
sysctl -w kernel.sched_schedstats=0
```

## Validate the instrument before quoting it

- Point any new or custom tool at a known workload first, such as a fixed number of calls or a known sleep, and check that it reports exactly that. (BPF Performance Tools, ch. 12 Languages, 12.1.5) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=1755s), 00:29:15)
- Check results against physical limits: ops/s times size must fit within the NIC or disk ceiling. One supposed disk tool was counting cache hits and overstated disk I/O about 500x. ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html)) (Systems Performance 2e, ch. 12 Benchmarking, 12.3.8)
- Cache tools need regular maintenance and go out of date as the systems they measure change. cachestat, for example, is experimental, was written for Ftrace's function profiler, and needs frequent maintenance to keep working. ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html)) ([CacheKit](https://www.brendangregg.com/cachekit.html))
- To test a claim like "we don't use X", read lifetime counters, not current state. ARC counters that were all zero proved ZFS had served no I/O while it was still consuming CPU. ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html))
- If the metrics shift when tracing begins, suspect the tracer itself. Throw away any numbers collected while strace was attached. ([What is Observability](https://www.brendangregg.com/blog/2021-05-23/what-is-observability.html)) (Systems Performance 2e, ch. 12 Benchmarking, 12.3.2)

## Traps

- At block completion or in softirq context, the PID and comm belong to whichever task happened to be on CPU. (BPF Performance Tools, ch. 10 Networking, 10.1.4) I/O is often queued and later issued by a kernel thread, so `block_rq_issue` may not show the originating process either. Attribute at insert time, which misses I/O that was never queued (Systems Performance 2e, ch. 9 Disks, 9.6.5), or at the syscall layer. (BPF Performance Tools, ch. 10 Networking, 10.1.4)
- Off-CPU and syscall totals add up over all threads and are dominated by idle pools. Futex time once reached about 108 s inside a 10 s window. (BPF Performance Tools, ch. 13 Applications, 13.2.7)
- Never add up nested (inclusive) times across functions. In one example, 3 s of real time summed to 9 s. ([DTraceToolkit ver 0.99](https://www.brendangregg.com/blog/2007-10-05/dtracetoolkit-099.html))
- (lab check pending) Elapsed time minus user+sys estimates blocked time only for a single thread. For a multithreaded process, CPU summed across threads can exceed elapsed time, so the subtraction means nothing. ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill)) (Systems Performance 2e, ch. 6 CPUs, 6.6.8)
- Off-CPU durations can include scheduling delay. In one case the system was otherwise idle, so a 20-second off-CPU wait was unlikely to have come from scheduling. ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html))
- `%iowait` is a form of idle time, not disk latency, and extra CPU work makes it shrink. ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf)) (Systems Performance 2e, ch. 9 Disks, 9.3.11)
- A cgroup limit can saturate while the host hardware stays idle, so comparing only against hardware capacity misses it. (Systems Performance 2e, ch. 6 CPUs, 6.5.2) (BPF Performance Tools, ch. 15 Containers, 15.1)
- A change that "made no difference" may never have been applied. Read back the live value before drawing that conclusion. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1597s), 00:26:37) ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1525s), 00:25:25)
- A findings list with one empty layer, such as nothing in the kernel, often means no one looked there. Treat that layer as unchecked until it has been examined. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=821s), 00:13:41)

## Reporting the evidence

Attach this block to every verdict. Paste lines verbatim from saved output and keep their units. (Systems Performance 2e, ch. 16 Case Study, 16.1.8)

```text
VERDICT: ONE_SENTENCE_WITH_SHARE_OF_USER_VISIBLE_TIME
CAUSAL CHAIN: SYMPTOM <- LINK <- LINK <- ROOT CAUSE (evidence per link)
EVIDENCE (verbatim, with command, interval, time):
  $ cat /sys/fs/cgroup/CGROUP/cpu.max      -> 200000 100000
  $ cat .../cpu.stat (t0, t0+10s)          -> nr_throttled 812 -> 893; throttled_usec 40210000 -> 44380000
  $ runqlat --pidnss -m 10 1               -> mode 16-31 ms (count 2214)
DERIVED: 81% of periods throttled; 417 ms throttled time per second
CROSS-CHECK: INDEPENDENT_COUNTER_OR_TOOL AND ITS VALUE
HYPOTHESES REJECTED: HYPOTHESIS, TEST, NUMBER THAT CLEARED IT
CONTRIBUTING FACTORS: ...
NOT CHECKED: WHAT, WHY (DENIED OR MISSING TOOL), WHAT WOULD PROVE IT
TEST ARTIFACTS: e.g. no neighbours on the test host
STATUS: observed | supported | confirmed
```

- (lab check pending) Keep what was observed apart from the mechanism you inferred from it. Label each finding as observed (raw output only), supported (fits the evidence but has no independent check) or confirmed (cross-checked, or changed by an experiment). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill)) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- With incomplete evidence, say which parts are proven and which are suspected. Name the single cheapest next measurement that would tell the remaining hypotheses apart. (Systems Performance 2e, ch. 2 Methodologies, 2.5.6) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) ([simple-tec/linux-performance-annlysis-skill](https://github.com/simple-tec/linux-performance-annlysis-skill))

## Conflicts and changes

- **How often off-CPU flame graphs solve a blocking problem.** A 2014 talk puts it near 20% ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=2293s), 00:38:13). The 2015 blog post says about 60% ([Linux perf_events Off-CPU Time Flame Graph](https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html)). The undated off-CPU page gives about 40%, or 70% with off-wake graphs ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html)). None of them corrects the others. This file requires waker analysis for every generic-wait stack and quotes no single rate.
- **Utilization where disk queueing starts to hurt.** The 2020 book gives about 60%, from the M/D/1 model (Systems Performance 2e, ch. 2 Methodologies, 2.6.5). The undated USE page and the USE talk give about 70% ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1639s), 00:27:19). The book's figure is kept. Both are rules of thumb for rotational disks, and await plus queue length are what count as evidence.
- **Schedstats default.** The 2015 post says to turn them on from 4.5 ([Linux perf_events Off-CPU Time Flame Graph](https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html)). The 2017 post says schedstats became a kernel tunable (sysctl `kernel.sched_schedstats`) in 4.6 and was changed to be off by default ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)). This file uses the newer wording and tells you to read the value on the target host.
- **CPU throttle counters.** The 2017 talks and the 2019 book use the cgroup v1 field `throttled_time` in nanoseconds ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1521s), 00:25:21) (BPF Performance Tools, ch. 15 Containers, 15.2.6). Current v2 hosts expose `throttled_usec` and `cpu.max` (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). This file uses the v2 names and notes the v1 unit.
- **Event-rate thresholds for tracing overhead.** The 2014 guidance calls rates above 10k events/s measurable ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=2117s), 00:35:17). The 2016 guidance calls rates under 10k/s hard to measure ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1346s), 00:22:26). The 2017 guidance calls 100k-1M/s measurable ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2685s), 00:44:45). The figures reflect different eras and tracers, so this file estimates cost as event rate × per-event cost and bounds every run.
- **cachestat reliability.** The 2019 BPF book presents it as a hit-ratio tool (BPF Performance Tools, ch. 8 File Systems, 8.3.16). On newer kernels, after the folio changes, its output can be meaningless (not from Gregg's material: a note on later Linux changes, still to be confirmed). The newer warning wins, so cachestat output must be checked against disk reads.
- **Probes for block latency.** Older biolatency versions relied on kprobes on `blk_start_request` and `blk_account_io_*` ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo)). Newer guidance uses the `block:block_rq_issue/complete` tracepoints, or `block_io_start/done` on 6.5 and later. Both tracepoint pairs exist on kernel 6.8 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8), but the 6.5 boundary was not checked (not from Gregg's material: a note on later Linux changes, still to be confirmed). This file uses tracepoints.
- **`offcputime` flags.** The 2016 post used `-u` to mean user stacks, while current bcc uses it for user threads ([Linux eBPF Off-CPU Flame Graph](https://www.brendangregg.com/blog/2016-01-20/ebpf-offcpu-flame-graph.html)). This file says to check `--help` on the installed version.
- **Delay accounting default.** Older talks list delay accounting as one way to measure thread states on Linux, without saying whether it is enabled by default ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E)). On kernel 6.8 it reads 0 (off) by default (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8), and the claim that it has been off since about 5.14 was not checked (not from Gregg's material: a note on later Linux changes, still to be confirmed). This file follows the newer behaviour.
- **Meaning of the kubectl top CPU column.** The 2019 BPF book describes it as cumulative CPU milliseconds (BPF Performance Tools, ch. 15 Containers, 15.2.4). This file does not accept kubectl top as proof.
- **Kernel option for lock statistics.** The 2020 book writes CONFIG_LOCK_STATS (Systems Performance 2e, appendix A USE Method: Linux), and so does the Linux USE checklist ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)). This file uses their spelling.
- **`perf report` sort key for functions.** The current perf-report documentation lists the function-name sort key as `symbol` ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-report.txt). The command uses `--sort comm,symbol`.
- **bpftrace `delete()` syntax in the biolatency stand-in.** The 2019 book gives the element form `delete(@map[key])`, where the map may take more than one key (BPF Performance Tools, ch. 5 bpftrace, 5.14.5). Current bpftrace documents `delete(map, key)` with multi-value keys written as a tuple, and marks the old element form as deprecated ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), docs/stdlib.md). The one-liner now uses `delete(@s, (args.dev, args.sector))`.
