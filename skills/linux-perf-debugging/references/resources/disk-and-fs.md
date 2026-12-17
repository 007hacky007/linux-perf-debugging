# Disks and file systems

## When to load this file
Load this file when someone reports that "the disks are slow", or when iostat shows high %util or await. It also applies when iowait, load average or PSI io is high, or when an application stalls on read, write, fsync, open or stat. Use it to decide whether storage is to blame for request latency at all. It also covers page cache hit ratio, read-ahead, write-back stalls, I/O scheduler choice, full file systems, storage errors and disk benchmarks that look too good.

## Core rule: measure where the application waits
- Applications wait on file system operations, not on disks. Caching, read-ahead and write-back sit between the two, so start at file system latency and go down to the block layer only if the latency is there. (BPF Performance Tools, ch. 8 File Systems, 8.1.3) (Systems Performance 2e, ch. 8 File Systems, 8.3.1) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=2578s), 00:42:58)
- A busy disk proves nothing about the application. Write-back, read-ahead, scrubs, rebuilds, backups and other tenants keep disks busy while no request waits on them. (Systems Performance 2e, ch. 8 File Systems, 8.3.12) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=1106s), 00:18:26)
- Disk I/O can differ from application I/O in five ways:
  - unrelated: tenants, rebuilds;
  - indirect: prefetch, flush;
  - implicit: mmap;
  - deflated: cache hits, write cancellation, coalescing;
  - inflated: metadata, journaling, RAID read-modify-write, record size larger than the I/O. (Systems Performance 2e, ch. 8 File Systems, 8.3.12) ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg))
- Disk-level tools cannot see FS lock contention, FS CPU time, FS-internal queueing, cache-flush waits or I/O throttling. ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg)) ([Breaking Down MySQL/Percona Query Latency With DTrace](https://www.brendangregg.com/Slides/Percona_DTrace.pdf))

## First checks, in order
1. Check whether there is any disk I/O at all with iostat. If no device shows activity, stop blaming disks and look at CPU, memory or network. ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2433s), 00:40:33) ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html))
2. Check whether it is really a CPU or memory problem:
   - High `sy` in vmstat can be a cached FS workload running on CPU. ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2515s), 00:41:55)
   - Non-zero `si`/`so` means the disk load is a side effect of memory pressure (see resources/memory). ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2525s), 00:42:05) ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html))
3. Check capacity with `df -h` and `df -i`. Past roughly 90% full, some file systems slow allocation and turn sequential writes random, and copy-on-write file systems suffer most. (BPF Performance Tools, ch. 8 File Systems, 8.2.1) (Systems Performance 2e, ch. 8 File Systems, 8.3.16)
4. Check errors before tuning, because they are often quick wins. Redundant pools keep running on failing disks, only more slowly. (Systems Performance 2e, ch. 9 Disks, 9.5.2) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1548s), 00:25:48)
5. Check imposed limits: cgroup `io.max`, and cloud volume IOPS caps. iostat cannot show them, and throughput plateauing at a suspiciously round rate suggests a throttle. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4) (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.3)
6. Check FS latency with `ext4slower`, then `ext4dist` (or the xfs, btrfs, zfs or nfs variants). If nothing exceeds the threshold, the storage stack is cleared for that application. (BPF Performance Tools, ch. 8 File Systems, 8.1.3) ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=932s), 00:15:32) Slides from 2017 use ext4slower as an example of filtered event output, tracing ext4 operations that take longer than 1 ms. ([BPF Tools](https://www.brendangregg.com/Slides/IOVisor2017_bpftools.pdf))
7. Check block latency: `biolatency` (split by -D, -F, -Q), then `biosnoop` for outliers and `biotop` for who issues the I/O. (BPF Performance Tools, ch. 9 Disk I/O, 9.1.3) (Systems Performance 2e, ch. 9 Disks, 9.5.1)
8. Check the cache: the cachestat hit ratio, and logical rates (vfsstat) against physical rates (iostat). (BPF Performance Tools, ch. 8 File Systems, 8.1.3)

```sh
# group 1
iostat -xz 1 5
vmstat 1 5
pidstat -d 1 5
df -h
df -i
free -m
cat /proc/pressure/io
grep -E 'Dirty|Writeback' /proc/meminfo
lsblk -d -o NAME,ROTA,TRAN,MODEL
cat /sys/block/DEV/queue/scheduler
cat /sys/block/DEV/queue/read_ahead_kb
cat /sys/block/DEV/device/ioerr_cnt
journalctl -k -p err -b
cat /sys/fs/cgroup/CGROUP/io.max
cat /sys/fs/cgroup/CGROUP/io.stat
cat /sys/fs/cgroup/CGROUP/io.pressure
ps -eo state,pid,comm
```

- **PSI io (4.20+).** `some` means at least one task stalled on I/O; `full` means all runnable tasks stalled. When avg10 is well above avg300, pressure is rising. (Systems Performance 2e, ch. 9 Disks, 9.6.3)
- **pidstat -d.** iodelay is real blocked time on disk, including swap-in. Buffered writers show 0 there, because the flush kworkers carry the delay. (Systems Performance 2e, ch. 9 Disks, 9.6.4)
- **Free memory.** Low "free" is normal because the page cache is reclaimable. Use the `available` column (MemAvailable). ZFS ARC counts as used memory, not as cache. (Systems Performance 2e, ch. 8 File Systems, 8.3.2) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=1201s), 00:20:01)
- **Load average.** Linux load includes D-state tasks, so high load with idle CPUs can be disk or NFS waits. Many D-state paths are locks rather than disk (rwsem, mutex), so confirm with a D-state off-CPU graph. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=151s), 00:02:31)
- **Device health.** Check `ioerr_cnt` and `smartctl` for errors, if available. ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html))

## USE checklist for storage
- **Devices.** Utilization is %util; saturation is aqu-sz, await, PSI io and the queue time from `biolatency -Q`; errors come from ioerr_cnt, `smartctl -a`, bioerr and the kernel log. (Systems Performance 2e, ch. 9 Disks, 9.5.2) (Systems Performance 2e, appendix A USE Method: Linux)
- **Controllers.** They have no busy metric. Sum IOPS and throughput of the disks behind each card (`iostat -sxz 1`) and compare with the card's limits, or find the plateau by stepping up a known load. (Systems Performance 2e, ch. 9 Disks, 9.5.2) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1940s), 00:32:20)
  - When summing, count each request once: a partition, a device-mapper volume and its member disk can all report the same I/O (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- **Capacity.** Utilization is `df -h` and swap (`swapon -s`, `free`, or SwapFree/SwapTotal in /proc/meminfo). Saturation does not apply; errors show as ENOSPC via tracing, system logs and app logs. (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html))
  - Also look in the kernel log for a file system that remounted itself read-only after errors (lab check pending). ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))

## Reading `iostat -xz 1`
The first report is the average since boot. Use it as a baseline for the per-second reports, not as current data. (BPF Performance Tools, ch. 9 Disk I/O, 9.2.1) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0)) Recent sysstat's `-y` flag omits that report (lab check pending). ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))

| Column | Meaning | How to read it |
|---|---|---|
| r/s, w/s | Completed IOPS | Not comparable without size, direction, randomness and concurrency (Systems Performance 2e, ch. 9 Disks, 9.3.7) ([Systems Performance Book](https://www.brendangregg.com/sysperfbook.html)) |
| rkB/s, wkB/s | Throughput | Average size is rkB/s divided by r/s ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html)) |
| rareq-sz, wareq-sz | Average request size in KB | 8 KB or less suggests random I/O that could not be merged (Systems Performance 2e, ch. 9 Disks, 9.6.1) |
| rrqm/s, wrqm/s | Merged requests | Above zero is a sign of sequential I/O (Systems Performance 2e, ch. 9 Disks, 9.6.1) |
| r_await, w_await | Average ms including OS queue time | r_await matters most, because write-back usually hides write latency (Systems Performance 2e, ch. 9 Disks, 9.6.1) (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.6) |
| aqu-sz | Average queue length. Legacy (older sysstat): named avgqu-sz | Above 1 can mean saturation, but this is ambiguous on parallel devices (Systems Performance 2e, appendix A USE Method: Linux) (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.6) |
| %util | Time the device was busy, not its capacity | On rotational disks queueing starts near 60%; on SSD, NVMe, RAID and cloud volumes it is a weak signal (Systems Performance 2e, ch. 9 Disks, 9.5.1) ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY&t=2443s), 00:40:43) |
| f/s, f_await | Flush requests (kernel 5.5+ with recent sysstat) | Older iostat showed no flush cost at all (Systems Performance 2e, ch. 9 Disks, 9.6.1) ([The DTrace Book](https://www.youtube.com/watch?v=kmP-jqP2VHk&t=337s), 00:05:37) |
| Legacy (older sysstat): svctm | Derived, not measured | Ignore it; it has been removed from newer sysstat (Systems Performance 2e, ch. 9 Disks, 9.3.1) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |

- **Queueing versus a slow device:**
  - High await with a deep queue means queueing driven by the workload: flushes, batches or large I/O. ([Poor Disk Performance](https://www.brendangregg.com/blog/2021-05-09/poor-disk-performance.html))
  - High await with a queue near 1-2 and normal sizes means the device itself is slow. ([Poor Disk Performance](https://www.brendangregg.com/blog/2021-05-09/poor-disk-performance.html))
- **Thresholds:**
  - A sustained r_await above about 10 ms under load suggests slow or overloaded disks. (Systems Performance 2e, ch. 2 Methodologies, 2.5.4)
  - "Slow" means over 10 ms for enterprise storage and over about 50 ms in cloud web contexts. (Systems Performance 2e, ch. 2 Methodologies, 2.5.4) (Systems Performance 2e, ch. 9 Disks, 9.3.2)
- **Intervals.** Use 1-second intervals. In one case a 1-minute average of 80% busy hid bursts to 100% that came with queueing. (Systems Performance 2e, ch. 1 Introduction, 1.11.1) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=3710s), 01:01:50)
- **What a 100% %util can hide:**
  - On a RAID LUN, only some member disks may be busy.
  - An md device can show zero await while its member disks are busy, so read the members instead. (Systems Performance 2e, ch. 9 Disks, 9.3.9) ([Performance Wins with BPF: Getting Started](https://www.youtube.com/watch?v=wyfhjr_ufag))
- **High %util with little data moved** can mean a silently failing device when I/O takes seconds. ([DTracing the Cloud (part 2)](https://www.youtube.com/watch?v=xkDqe6rIMa0&t=487s), 00:08:07)
- **High w_await** is usually write-back that nobody waits on. Confirm with FS-level tools before acting. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1170s), 00:19:30) ([DTracing the Cloud (part 2)](https://www.youtube.com/watch?v=xkDqe6rIMa0&t=497s), 00:08:17)
- **%iowait** is a form of CPU idle, not disk load.
  - It falls when CPU work is added and rises when software becomes more efficient, with the same disks. (Systems Performance 2e, ch. 9 Disks, 9.3.11) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf))
  - Use PSI, pidstat iodelay or biolatency instead. (Systems Performance 2e, ch. 9 Disks, 9.3.11) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Containers.** Inside a container, iostat shows host-wide devices. If `pidstat -d` shows no matching activity, the I/O belongs to neighbours. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.3) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac))
- **Kernel-issued I/O.** When a device is busy but no process's `pidstat -d` writes add up to its throughput, kernel threads are writing on someone's behalf: a loop device worker (`loopN`), the ext4 journal (`jbd2`), writeback flushers, or a `sync` or `dirsync` mount option (`findmnt -o TARGET,OPTIONS`) that turns each small write into a flush. Blame another writer only once `biotop` or `biosnoop` names it. (not from Gregg's material: Linux mount(8) and ext4 documentation) (lab check pending)

## Deciding which layer adds latency
Measure the file system layer and the block layer over the same interval, then compare them. ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=2671s), 00:44:31) ([File System Latency: part 4](https://www.brendangregg.com/blog/2011-05-24/file-system-latency-part-4.html))

| FS/VFS latency | Block latency | Meaning | Next step |
|---|---|---|---|
| Fast; `*slower` prints nothing | Busy or slow | Async write-back, read-ahead or another process; harmless to this app | Use biotop or biosnoop only if capacity matters ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg)) ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2553s), 00:42:33) |
| Slow | Slow, with matching values | The device or its queue | biolatency -Q -D, biosnoop, device health (Systems Performance 2e, ch. 9 Disks, 9.5.5) |
| Slow | Normal or idle | FS locks, FS CPU, run-queue delay, metadata, throttling | offcputime, runqlat, io.max (see methods/off-cpu) ([Linux bcc ext4 Latency Tracing](https://www.brendangregg.com/blog/2016-10-06/linux-bcc-ext4dist-ext4slower.html)) ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o)) |
| Slow, from many small I/O | Many small reads | Metadata | statsnoop, dcstat, perf with an rwbs M filter ([DTracing the Cloud (part 2)](https://www.youtube.com/watch?v=xkDqe6rIMa0&t=1156s), 00:19:16) |

- **Bound the gain.** Compute FS time as a share of request time. (Systems Performance 2e, ch. 8 File Systems, 8.5.2)
  - 180 ms of a 200 ms request allows up to 10x.
  - Under 5% rules out the whole storage stack.
  - Count only time the thread was actually blocked off-CPU. (Systems Performance 2e, ch. 8 File Systems, 8.5.2) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=674s), 00:11:14)
- **Read time together with count:**
  - One slow I/O is an outlier problem.
  - Many fast I/O mean too much work, and app-level caching or I/O reduction is the fix. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=3138s), 00:52:18) ([Breaking Down MySQL/Percona Query Latency with DTrace 5](https://www.youtube.com/watch?v=SftdlDkSP7o&t=693s), 00:11:33)
- **Hypothesis test.** If the app shows outliers of a known size (say 50 ms), run `*slower` at about half that value. Matches support the disk hypothesis; no matches refute it. ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=936s), 00:15:36)
- **Confirm that request threads block on I/O** with off-CPU stacks. (Systems Performance 2e, ch. 1 Introduction, 1.11.1) (BPF Performance Tools, ch. 13 Applications, 13.2.5)
  - `fsync → ext4_sync_file → jbd2_log_wait_commit` means journal-bound commits. (BPF Performance Tools, ch. 13 Applications, 13.2.5)
  - `io_schedule` under `vfs_read` means storage reads. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
- **Run-queue delay.** App-level and syscall-level I/O times include waiting for a CPU after wakeup, so check runqlat when CPUs are saturated. ([File System Latency: part 3](https://www.brendangregg.com/blog/2011-05-18/file-system-latency-part-3.html)) ([Breaking Down MySQL/Percona Query Latency with DTrace 5](https://www.youtube.com/watch?v=SftdlDkSP7o&t=555s), 00:09:15)

## File system layer tools
On Ubuntu, BCC tools carry a `-bpfcc` suffix, and libbpf-tools builds exist; the book's bpftrace tools (biostacks, biopattern, seeksize, readahead, writesync, fsrwstat, icstat) may not be packaged. (BPF Performance Tools, ch. 8 File Systems, 8.3) (BPF Performance Tools, ch. 9 Disk I/O, 9.3)

```sh
# group 2
# Overhead scales with the FS op rate, and logical I/O can top 100k/s.
# Keep runs to tens of seconds.
ext4dist -m 10 1                  # per-op histograms built in kernel: low
timeout -s INT 10 ext4slower 10   # times every op, prints only those >10 ms
timeout -s INT 10 opensnoop -x    # failed opens; negligible below ~1000 opens/s
timeout -s INT 10 filelife        # short-lived temporary files
vfsstat 1 10                      # ~1-3% at >1M events/s
filetop -a -C 5 2                 # busiest files; -a adds non-regular types; T = R regular, S socket, O other
cachestat 1 10                    # kprobe-based; can exceed 30% under extreme load
dcstat 1 10                       # dentry cache refs, slow path, misses, HIT%
timeout -s INT 10 statsnoop       # stat() loops
timeout -s INT 10 syncsnoop       # sync/fsync timestamps for matching spikes
```

- **The `*slower` tools** default to 10 ms and print TIME, COMM, PID, T (R/W/O/S), BYTES, OFF_KB, LAT(ms) and FILENAME. (Systems Performance 2e, ch. 8 File Systems, 8.6.14) (BPF Performance Tools, ch. 8 File Systems, 8.3.21)
  - A threshold of 0 traces everything; run it for only about 10 s. (Systems Performance 2e, ch. 8 File Systems, 8.6.14)
  - `-p PID` filters a process and `-j` gives CSV. (Systems Performance 2e, ch. 8 File Systems, 8.6.14) (BPF Performance Tools, ch. 8 File Systems, 8.3.21)
- **Judge the rate of slow operations over time:**
  - One slow op in four minutes is a gentle rate; it exonerated the storage and disproved "the disks are slow". ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=1453s), 00:24:13)
  - A slow I/O every 100 ms would start to hurt percentiles. ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=1453s), 00:24:13)
- **Coverage limits.** ext4dist and ext4slower see only read, write, open and fsync, so a clean result does not rule out getattr or other metadata cost. ([Linux bcc ext4 Latency Tracing](https://www.brendangregg.com/blog/2016-10-06/linux-bcc-ext4dist-ext4slower.html))
- **Reading `*dist` histograms:**
  - A mode under about 15 µs is page cache.
  - Hundreds of µs to milliseconds is disk.
  - Writes look fast because they are buffered; fsync carries the real cost. (Systems Performance 2e, ch. 8 File Systems, 8.6.13)
  - Bi-modal distributions can occur; isolate each mode with other tools to explain it. (BPF Performance Tools, ch. 8 File Systems, 8.1.3)
- **fileslower** traces every VFS read and write before filtering, so it costs more than it looks. Slow I/O on a background thread may never touch requests. (BPF Performance Tools, ch. 8 File Systems, 8.3.12)
- **VFS counts include more than files:** sockets, pipes, /proc and ttys. Separate real files with filetop types, or filter by FS type. (BPF Performance Tools, ch. 8 File Systems) ([Cloud Performance 8.6.4 File Systems & DTrace](https://www.youtube.com/watch?v=OxziB0s0-PY&t=207s), 00:03:27)
- **opensnoop.** FD -1 with ERR 2 is ENOENT.
  - Library-path and NSS probing is normal.
  - Repeated misses on one application path mean misconfiguration.
  - Follow hot paths with stackcount on `sys_enter_openat`. ([opensnoop For Linux](https://www.brendangregg.com/blog/2014-07-25/opensnoop-for-linux.html)) (BPF Performance Tools, ch. 8 File Systems, 8.3.1)
- **syncsnoop, writeback and mdflush.** Line up their timestamps with dashboard spikes. Sync or write-back bursts queue reads behind writes; in one case filebeat flushed md every 5 s. (BPF Performance Tools, ch. 8 File Systems, 8.3.17) (BPF Performance Tools, ch. 9 Disk I/O, 9.3.9)
- **writesync** finds writes to O_SYNC/O_DSYNC files. Without tracing, check the file flags of a running process with lsof. (BPF Performance Tools, ch. 8 File Systems, 8.3.14) ([SLOG Screenshots](https://www.brendangregg.com/blog/2009-06-26/slog-screenshots.html))
- **mmap I/O** bypasses syscalls entirely; use mmapfiles and fmapfault for it. Trace `openat` as well as `open`, and pread/readv variants as well as read. (BPF Performance Tools, ch. 8 File Systems) (BPF Performance Tools, appendix B bpftrace Cheat Sheet)

## Block layer tools

```sh
# group 2
# biolatency aggregates in kernel: cheap. Per-event tools cost more at high IOPS.
biolatency -mT 1 10                # ms buckets with timestamps, 10 intervals
biolatency -m -D 10 1              # per disk (-D and -F cannot be combined; -F fails on 6.8)
biolatency -m -Q 10 1              # include OS queue time
timeout -s INT 10 biosnoop -Q      # one line per I/O; adds QUE(ms)
biotop -C 5 2                      # I/O by process
timeout -s INT 10 bitesize         # size histogram per process
bpftrace -e 't:block:block_rq_issue { @[args.rwbs, comm] = count(); } interval:s:10 { exit(); }'
bpftrace -e 't:block:block_rq_complete /args.error != 0/ { @[args.dev, args.rwbs, args.error] = count(); } interval:s:10 { exit(); }'
```

Older bpftrace uses `args->field` instead of `args.field`. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0)) (not from Gregg's material: a note on later Linux changes, still to be confirmed)

- **biolatency** measures issue to completion.
  - `-Q` adds OS queue time; a large gap with and without `-Q` means OS queueing rather than a slow device. ([BPF Tools](https://www.brendangregg.com/Slides/IOVisor2017_bpftools.pdf))
  - `-D` and `-F` locate the slow mode. (Systems Performance 2e, ch. 9 Disks, 9.6.6) ([BPF Tools](https://www.brendangregg.com/Slides/IOVisor2017_bpftools.pdf))
- **Log2 buckets** widen as they go and distort the shape. Stack per-interval output as columns of a latency heat map. (BPF Performance Tools, ch. 3 Performance Analysis, 3.4.4) (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.1.2)
- **biosnoop** prints TIME, COMM, PID, DISK, T, SECTOR (in 512-byte units), BYTES and LAT(ms), plus QUE with `-Q`. (Systems Performance 2e, ch. 9 Disks, 9.6.7) (BPF Performance Tools, ch. 9 Disk I/O, 9.3.2)
  - Start time is TIME minus LAT.
  - I/O issued before tracing began shows a blank comm or "?". (Systems Performance 2e, ch. 9 Disks, 9.6.7) (BPF Performance Tools, ch. 9 Disk I/O, 9.3.2)
- **Read biosnoop patterns** around each outlier:
  - Latencies climbing step by step with near-equal start times mean a batch served in turn: queueing. (Systems Performance 2e, ch. 9 Disks, 9.6.7) ([Poor Disk Performance](https://www.brendangregg.com/blog/2021-05-09/poor-disk-performance.html))
  - Slow neighbours also mean queueing.
  - Normal neighbours mean the device reordered.
  - No completions at all for the duration mean a stall, such as the hypervisor descheduling the VM. (Systems Performance 2e, ch. 9 Disks, 9.6.7)
- **Uniformly large latencies** with irregular completions and no ramp mean a slow device. Check dmesg and device health. ([Poor Disk Performance](https://www.brendangregg.com/blog/2021-05-09/poor-disk-performance.html))
- **Size and pattern:**
  - `bitesize` gives a histogram summary of disk I/O size. ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y))
  - `biopattern` and `seeksize` measure randomness, which mostly matters on rotational disks. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.5)
- **biostacks** histograms latency per initiating kernel stack. It explains "mystery" I/O: swap-ins, read-ahead triggered by lookups, scrubbers and jbd2. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.7) (Systems Performance 2e, ch. 9 Disks, 9.6.9) Its kprobes target functions renamed on newer kernels. On kernel 6.8, biostacks.bt warns that blk_account_io_start is not traceable (inlined or notrace), and no working form was found. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Errors and drivers:**
  - bioerr: decode dev as `major = dev >> 20`, `minor = dev & 0xfffff`. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.8)
  - scsiresult: anything besides DID_OK/SAM_STAT_GOOD needs a look. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.12)
  - nvmelatency: driver latency equal to block latency means a slow device. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.13)
- **Localize intermittent errors** by tracing them at each layer: syscall return, block completion, SCSI result. The first layer that shows them localizes the fault. ([The DTrace Book](https://www.youtube.com/watch?v=kmP-jqP2VHk&t=273s), 00:04:33)
- **rwbs flags:**
  - R read, W write, S sync, M metadata, A read-ahead.
  - F flush/FUA, D discard, N none.
  - They combine, as in WS, RA and RM. (BPF Performance Tools, ch. 9 Disk I/O, 9.1.1) ([Sudden Disk Utilization](https://www.brendangregg.com/blog/2016-09-03/sudden-disk-busy.html))
- **Custom latency tools** must key in-flight I/O by request pointer, or by (dev, sector) on tracepoints, never by thread ID, and must delete the start entries. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.1) ([A thorough introduction to bpftrace](https://www.brendangregg.com/blog/2019-08-19/bpftrace.html))

## Who issued the I/O

```sh
# group 2
# Count first, then record. Write perf.data to a file system you are not tracing.
# Overhead: every event is copied to user space; keep windows at 10 s.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf stat -e 'block:*' -a -- sleep 10
perf record -e block:block_rq_issue -a -g -o $D/perf.data -- sleep 10
perf record -e block:block_rq_insert -a -g -o $D/perf.data -- sleep 10
perf record -e block:block_rq_issue --filter 'rwbs ~ "*M*"' -a -g -o $D/perf.data -- sleep 10
perf report -i $D/perf.data --stdio -n
rm -r "$D"
```

- **comm/PID at issue** is whatever task was on CPU. At completion it is meaningless (swapper, interrupts), and on blk-mq I/O may be dispatched from kworkers. ([perf Static Tracepoints](https://www.brendangregg.com/blog/2014-06-29/perf-static-tracepoints.html))
- **kworker or dmcrypt_write at issue:** trace `block_rq_insert` for the real requester. Note that insert misses I/O that bypasses the scheduler queue. (Systems Performance 2e, ch. 9 Disks, 9.6.5) ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY))
- **Write-back writers.** The task that dirtied the pages is visible in `write_bytes` of `/proc/PID/io`, in `pidstat -d`, or with VFS-level tracing. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.3)
- **Reading stacks bottom-up:**
  - `rename` (via filemap_flush) or `sync` roots mean the application drives the I/O synchronously. ([Linux eBPF Stack Trace Hack](https://www.brendangregg.com/blog/2016-01-18/ebpf-stack-trace-hack.html))
  - `kjournald2` or kworker roots mean background journaling or write-back.
  - `lookup`/`iget` under stat means metadata walks. ([Linux eBPF Stack Trace Hack](https://www.brendangregg.com/blog/2016-01-18/ebpf-stack-trace-hack.html)) ([Sudden Disk Utilization](https://www.brendangregg.com/blog/2016-09-03/sudden-disk-busy.html))
- **Block I/O flame graphs** show counts (IOPS), not time. Render with `--colors=io --countname=io` (see techniques/flame-graphs). ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw))
- **Disk reads from JVM GC or page-fault stacks** mean the heap was swapped out. Check swap and memory pressure. ([Java Mixed-Mode Flame Graphs](https://www.youtube.com/watch?v=BHA65BqlqSk&t=3000s), 00:50:00) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=2899s), 00:48:19)
- **Rank processes** by I/O time, which is the most useful measurement. ([Psio](https://www.brendangregg.com/psio.html)) Then count I/O per file pathname to find hot files. ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/smc.html)) Legacy (DTrace): one case counted read()s per file pathname to locate the hot file. ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/smc.html))

## Caches and read-ahead
- **Inventory every cache layer** before tuning disks: application, page cache (which holds the buffer cache), dentry, inode, ZFS ARC/L2ARC, controller and on-disk caches. Find which layer missed. (Systems Performance 2e, ch. 3 Operating Systems, 3.2.11) (Systems Performance 2e, ch. 8 File Systems, 8.4.3)
- **Reading cachestat** (HITS, MISSES, DIRTIES, RATIO, BUFFERS_MB, CACHED_MB):
  - Misses with CACHED_MB rising mean a cold read is filling the cache. (BPF Performance Tools, ch. 8 File Systems, 8.3.16) ([Linux Page Cache Hit Ratio](https://www.brendangregg.com/blog/2014-12-31/linux-page-cache-hit-ratio.html))
  - A collapse in CACHE_MB (the page cache size) follows dropping caches with drop_caches; in one case it fell from 191 to 8 MB. ([Linux Page Cache Hit Ratio](https://www.brendangregg.com/blog/2014-12-31/linux-page-cache-hit-ratio.html))
- **Watch absolute misses, not only the ratio.**
  - Every miss pays disk latency, so raising the hit ratio from 90% toward 100% can give far more than 10%. (BPF Performance Tools, ch. 8 File Systems, 8.3.16) (Systems Performance 2e, ch. 2 Methodologies, 2.3.14)
  - A healthy cached workload sits in the upper 90s. (Systems Performance 2e, ch. 2 Methodologies, 2.3.14) ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html))
- **Validate cachestat** on a test box: drop caches, read a known file twice, and expect size/4 KiB misses, then about 100% hits. Cross-check against iostat reads. ([Linux Page Cache Hit Ratio](https://www.brendangregg.com/blog/2014-12-31/linux-page-cache-hit-ratio.html))
- **Cliff test.** If job time rises sharply above an input size near the page cache size, re-reads are going to disk. Confirm with a smaller control input; the fix is more memory or fewer full passes. ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html))
- **Warm-up time** is about cache size divided by fill rate. For example, 2000 reads/s of 8 KB needs over 2 hours to fill 128 GB, so never judge a cold cache. (Systems Performance 2e, ch. 2 Methodologies, 2.3.14) ([L2ARC Screenshots](https://www.brendangregg.com/blog/2009-01-30/l2arc-screenshots.html))
- **Metadata walks.**
  - Tools: dcstat, icstat and slabtop.
  - Sign: a dentry HIT% collapse with a MISS/s spike.
  - Cause: find, backup, updatedb or a scanner; check cron timing.
  - A low inode-cache hit% next to a high dentry hit% is expected. ([CacheKit](https://www.brendangregg.com/cachekit.html))
- **Per-file residency.**
  - `pcstat` is third-party; `fincore` from util-linux does the same.
  - Database files only partly cached explain high read latency. ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=1262s), 00:21:02) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=966s), 00:16:06)
- **Read-ahead.**
  - `readahead.bt` shows unused pages and age at first use.
  - Ages within about 32 ms mean effective read-ahead.
  - Ages of hours or days mean read-ahead is too aggressive and loads pages the app does not need, and many unused pages suggest cache pollution; where pages are used quickly, consider raising the read-ahead tunables. ([Extended BPF: A New Type of Software](https://www.youtube.com/watch?v=7pmXdG8-7WU&t=1567s), 00:26:07) ([Performance Wins with BPF: Getting Started](https://www.facebook.com/atscaleevents/videos/536868690830345), 00:17:20)
  - In one case a distro default change from 128 KB to 2 MB cost Cassandra about 40%. ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1775s), 00:29:35)
- **ZFS ARC:**
  - Use `arcstat 1`, `arc_summary` and `/proc/spl/kstat/zfs/arcstats`.
  - Track misses per second, and use interval deltas rather than since-boot percentages. ([Activity of the ZFS ARC](https://www.brendangregg.com/blog/2012-01-09/activity-of-the-zfs-arc.html))
  - Ghost lists hold only metadata and track how each algorithm would perform, to balance MRU and MFU; graph hits and ghost hits per list to see workload shifts. ([Activity of the ZFS ARC](https://www.brendangregg.com/blog/2012-01-09/activity-of-the-zfs-arc.html))

## Workload characterization checklist
- **FS layer:** operation mix and rates, read and write sizes, sync-write share, random or sequential, which files and processes, errors, and cache effectiveness. Capture maxima and distributions, not just means. (BPF Performance Tools, ch. 8 File Systems, 8.1.2) (Systems Performance 2e, ch. 8 File Systems, 8.5.3)
- **Disk layer:** IOPS, throughput, size, read/write ratio, randomness, per-disk balance, non-data commands (flush, discard) and the kernel call path. (Systems Performance 2e, ch. 9 Disks, 9.5.4) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=1687s), 00:28:07)
- **Remove unnecessary I/O first.** The bigger wins usually come from removing work: forgotten cron jobs, growing logs, duplicate maintenance jobs, or one hot client or file. (Systems Performance 2e, ch. 9 Disks, 9.5.4) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=1198s), 00:19:58) ([Brendan Gregg on DTrace Part 3](https://www.youtube.com/watch?v=BEJHIugTq0A&t=26s), 00:00:26)
- **Read-size histograms:**
  - Floods of 1-byte reads mean unbuffered I/O; one case did 12 million mostly one-byte sequential reads of a 72 KB file. ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/smc.html)) ([Little Shop of Performance Horrors - Trailer](https://www.youtube.com/watch?v=e55rvBsvlyo&t=212s), 00:03:32)
  - Read-return histograms include -1 and 0 buckets, and checking the read returns verifies the successful bytes read. ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/smc.html)) (BPF Performance Tools, ch. 8 File Systems, 8.4.3)
- **I/O size tuning:**
  - Match random I/O size to the app's record size.
  - Use the largest workable size for sequential I/O; a sweet spot near 128 KB may exist. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.4)

## Interpreting latency distributions

| Source | Typical latency |
|---|---|
| Page cache or ARC hit | Likely memory cache hits form a mode between 0 and 15 µs at the FS layer (Systems Performance 2e, ch. 8 File Systems, 8.6.13); one talk placed the bulk of a bi-modal read/write latency distribution between 2 and 16 µs ([Solving Problems with DTrace on Any Platform](https://www.youtube.com/watch?v=7mjG3UXCZxQ&t=2537s), 00:42:17) |
| On-disk cache hit | Under 100 µs |
| NVMe flash | About 10-20 µs; flash reads 100-1,000 µs (Systems Performance 2e, ch. 9 Disks, 9.3.2) |
| 7,200 rpm random read | About 8 ms; sequential about 1 ms (Systems Performance 2e, ch. 9 Disks, 9.3.2) |
| Queued HDD | Over 10 ms, and over 100 ms with dozens queued (Systems Performance 2e, ch. 9 Disks, 9.3.2) |

- **Multiple modes** usually mean cache hits versus media, reads versus writes, or two devices. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.1)
  - Split them with -D, -F, bitesize and biopattern, and analyze each mode separately. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.1)
  - The mean can fall where no I/O lies. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.1) ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=329s), 00:05:29)
- **Outliers above about 100 ms** need explaining one by one. Chase them first under an SLA, because a single one can break it. (Systems Performance 2e, ch. 9 Disks, 9.5.1) (BPF Performance Tools, ch. 1 Introduction, 1.4)
- **Rotation multiples.** On a 7,200 rpm disk, latencies clustering at the base latency plus multiples of 8.3 ms mean retries or ECC struggles. ([Poor Disk Performance](https://www.brendangregg.com/blog/2021-05-09/poor-disk-performance.html))
- **A 128-255 ms cluster** seen on a production container instance sounds like queueing rather than rotational latency, since the kernel queued many I/Os at once; that queueing can be instrumented in more detail. ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=1671s), 00:27:51)
- **A floor near 1 ms with 1-2 MB I/O** is transfer time, not a fault. Histogram the sizes first. ([MeetBSD CA: Performance Analysis of BSD](https://www.brendangregg.com/blog/2015-03-06/performance-analysis-bsd.html))
- **Heat maps:**
  - Bands at fixed periods are flush or commit queueing.
  - Bands that rise with load are queueing.
  - A band appearing after adding a cache tier means the tier serves reads. ([File System Latency: part 5](https://www.brendangregg.com/blog/2011-06-03/file-system-latency-part-5.html)) ([Visualizations for Performance Analysis](https://www.youtube.com/watch?v=ml-t-9g6Mjc&t=2507s), 00:41:47)
- **Split one capture several ways:** by device, direction, size and offset. In one case, an "SSD" latency cloud came from a rotational boot disk, and the spikes were write flushes. ([perf Heat Maps](https://www.brendangregg.com/blog/2014-07-01/perf-heat-maps.html))

## Diagnostic patterns

| Symptom | Likely cause | Confirm or act |
|---|---|---|
| Disks 100% busy, app fine | Async flush, read-ahead or another process | ext4slower on the app; biotop for who ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg)) ([Breaking Down MySQL/Percona Query Latency With DTrace](https://www.brendangregg.com/Slides/Percona_DTrace.pdf)) |
| Low %util, latency-sensitive app hurt | Foreign process, e.g. duplicated log-rotation jobs | biosnoop, then `ps -ef` ([Performance Wins with BPF: Getting Started](https://www.youtube.com/watch?v=wyfhjr_ufag&t=207s), 00:03:27) ([Performance Wins with BPF: Getting Started](https://www.facebook.com/atscaleevents/videos/536868690830345), 00:07:35) |
| Sudden step in busy disk, many RM reads | Monitoring agent stat()-ing the tree | perf with rwbs M filter and stacks; disable the agent ([Sudden Disk Utilization](https://www.brendangregg.com/blog/2016-09-03/sudden-disk-busy.html)) ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=2784s), 00:46:24) |
| Read outliers after write bursts | Reads queued behind flushes or controller destaging | Correlate biosnoop; try kyber or mq-deadline (Systems Performance 2e, ch. 9 Disks, 9.7.2) ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo&t=2855s), 00:47:35) |
| Fast writes, slow fsync | Journal or device commit | ext4dist fsync; batch fsyncs; separate log device (Systems Performance 2e, ch. 8 File Systems, 8.6.13) ([SLOG Screenshots](https://www.brendangregg.com/blog/2009-06-26/slog-screenshots.html)) |
| Disks busy for over 1 s every few minutes, queries blocked | App snapshot plus fsync (Redis) | biotop, ext4slower; tune persistence config ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=761s), 00:12:41) |
| One disk slow, no errors | Sloth or degrading drive | biolatency -D, per-disk await; replace ([Utilization Heat Maps](https://www.brendangregg.com/HeatMaps/utilization.html)) ([Shouting in the Datacenter (making of)](https://www.youtube.com/watch?v=lMPozJFC8g0&t=57s), 00:00:57) |
| All disks of an enclosure slow together | Shared cause: vibration, HBA, path | Split by enclosure and path ([Shouting in the Datacenter](https://www.youtube.com/watch?v=tDacjrSCeq4&t=92s), 00:01:32) ([Unusual Disk Latency](https://www.brendangregg.com/blog/2008-12-31/unusual-disk-latency.html)) |
| 100% busy, near-zero throughput, multi-second I/O | Silently failing disk or controller | Offline it ([DTracing the Cloud (part 2)](https://www.youtube.com/watch?v=xkDqe6rIMa0&t=378s), 00:06:18) |
| Aggregate IOPS or throughput plateaus at one value across workloads | Controller or transport limit | Sum per-card disks, compare with card limits (Systems Performance 2e, ch. 9 Disks, 9.5.2) |
| FS reads over 10 ms, disks idle | Very large reads copied from cache | Check I/O size ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=2704s), 00:45:04) |
| Slower than expected, disks not busy, throttle function in profile | Configured io.max or volume cap | Check cgroup and cloud limits (Systems Performance 2e, ch. 12 Benchmarking, 12.3.3) ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=1929s), 00:32:09) |
| Sudden array write drop | Battery failed, array now write-through | Vendor tool event log (Systems Performance 2e, ch. 9 Disks, 9.4.3) |
| Nightly slow periods | Patrol reads, consistency checks, rebuilds | Controller event log (Systems Performance 2e, ch. 9 Disks, 9.6.12) |
| Kernel CPU in `arc_*` with no ZFS in use | Reclaim on an empty ARC (bug) | Lifetime arcstats all zero; unload or upgrade ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html)) |
| Periodic EIO on an empty removable device | Media polling | Issue stacks show TEST UNIT READY; harmless (BPF Performance Tools, ch. 9 Disk I/O, 9.3.8) |
| Network volume latency in 1, 2 and 3 s bands | Packet loss on the storage network | See resources/network ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1704s), 00:28:24) |

## Containers, cloud and NFS
- **Containers.** Check throttling (`io.max`, `io.stat`) before blaming devices; blkthrot.bt counts throttled and non-throttled I/O per blk cgroup ID. See environments/containers-cgroups. (Systems Performance 2e, ch. 9 Disks, 9.5.3) (BPF Performance Tools, ch. 15 Containers, 15.3.3)
- **Overlayfs.** overlayfs.bt takes one PID namespace ID as a filter and prints read and write latency histograms; in the book's example, reads were mostly 16-64 µs. (BPF Performance Tools, ch. 15 Containers, 15.3.4)
- **Tracing from containers.** Kernel block I/O stack tracing cannot be done from inside a container, so only the host operator can do it. Tenants can still trace their own processes, such as application query latency and syscalls. ([Cloud Performance 8.6.4 File Systems & DTrace](https://www.youtube.com/watch?v=OxziB0s0-PY&t=248s), 00:04:08) ([DTracing the Cloud (part 2)](https://www.youtube.com/watch?v=xkDqe6rIMa0))
- **Cloud VMs.** Identify the storage path first: emulated, Xen `xvd*` paravirtual, or NVMe on Nitro. %busy on virtual devices is hard to read, so focus on latency. See environments/cloud-and-vms. ([AWS EC2 Virtualization 2017: Introducing Nitro](https://www.brendangregg.com/blog/2017-11-29/aws-ec2-virtualization-2017.html)) (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.2)
- **Choosing instance types:**
  - A cacheable working set calls for more DRAM.
  - A non-cacheable one calls for the best NVMe.
  - Constrain IOPS rankings with a p99 latency SLA. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=582s), 00:09:42) ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=708s), 00:11:48)
- **NFS.** Break load down by client, file and op before tuning threads. ([Little Shop of Performance Horrors - Trailer](https://www.youtube.com/watch?v=e55rvBsvlyo&t=389s), 00:06:29) ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf))
  - Tools: `nfsstat -s/-c`, `nfsiostat 1`, `nfsslower`, `nfsdist`.
  - Many COMMITs or creates mean sync-metadata-bound work. ([SLOG Screenshots](https://www.brendangregg.com/blog/2009-06-26/slog-screenshots.html))

## Static checks and tuning
- **Static checklist:**
  - FS type and fill level, mount options (atime, discard, sync), record size. (Systems Performance 2e, ch. 8 File Systems, 8.5.5)
  - RAID level and stripe width, disk type (SMR, QLC), firmware, controller battery. (Systems Performance 2e, ch. 9 Disks, 9.5.6)
  - Scheduler and queue settings, and cgroup I/O controls.
  - Systems repurposed from the workload they were configured for. (Systems Performance 2e, ch. 8 File Systems, 8.5.5) (Systems Performance 2e, ch. 9 Disks, 9.5.6)
- **RAID layout.** A single wide parity stripe (e.g. RAID-Z2 across 12 disks) gives about one disk's random IOPS. Use mirrors or narrow vdevs. ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=1345s), 00:22:25) (Systems Performance 2e, ch. 9 Disks, 9.5.6)
- **Schedulers on 5.0+** are none, mq-deadline, bfq and kyber, the multi-queue default since 5.0. Kyber targets read and write latency and gave Netflix up to about 300x lower p99. SP2e ties ionice priorities and classes to CFQ. (Systems Performance 2e, ch. 9 Disks, 9.4.4) ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=1365s), 00:22:45)
- **Change defaults only with evidence,** one setting at a time, and revalidate after every kernel change. (Systems Performance 2e, ch. 9 Disks, 9.9) ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html))

```sh
# group 3
# Record current values before changing anything.
cat /sys/block/DEV/queue/scheduler
echo kyber > /sys/block/DEV/queue/scheduler
# rollback: echo OLDSCHED > /sys/block/DEV/queue/scheduler
echo 128 > /sys/block/DEV/queue/read_ahead_kb
# rollback: echo OLDKB > /sys/block/DEV/queue/read_ahead_kb
mount -o remount,noatime MOUNTPOINT
# rollback: mount -o remount,relatime MOUNTPOINT
sysctl -w kernel.task_delayacct=1     # enables iotop delay columns (off by default since 5.14)
# rollback: sysctl -w kernel.task_delayacct=0
sync; echo 3 > /proc/sys/vm/drop_caches   # test systems only; no rollback, the cache refills
```

- **noatime and relatime.** In one drill-down, 77 ms of 78 ms of file system write time, within 89 ms blocked on the file system, went to access timestamp updates. relatime, the default since 2.6.30, avoids most of them. (BPF Performance Tools, ch. 3 Performance Analysis, 3.2.2) (Systems Performance 2e, ch. 8 File Systems, 8.8.2)
- **Durability-sensitive settings.**
  - O_DIRECT is not O_SYNC.
  - Disabling barriers or using `sync=disabled` risks losing acknowledged writes.
  - XFS removed `nobarrier`. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Write stalls.** Compare Dirty and Writeback with the `vm.dirty_*` sysctls. Very large dirty ratios on big-RAM hosts build long flush stalls. ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0))

## Benchmark sanity checks
- **Keep iostat running during any disk benchmark.** Implausible throughput with idle disks means you are measuring the page cache. See methods/active-benchmarking. ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=1777s), 00:29:37) ([Performance Analysis for BSD](https://www.youtube.com/watch?v=uvKMptfXtdo&t=1241s), 00:20:41)
- **Test the layer the application uses.** Buffered I/O on a mounted FS shows what apps see, while direct I/O isolates the device. Do not force direct I/O when production runs from cache. ([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4&t=1147s), 00:19:07) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=2624s), 00:43:44)
- **Report latency with IOPS.** Give the highest IOPS that still has acceptable latency: about 990K at 5 ms, not 1M at over 50 ms. (Systems Performance 2e, ch. 12 Benchmarking, 12.3.7)
- **Parse fio output as JSON,** never scraped text, because human units auto-scale. Never write test data to a raw device path that holds data. ([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4&t=1335s), 00:22:15) (Systems Performance 2e, ch. 9 Disks, 9.8)

## Overhead budget and fallbacks
- **Check event rates first.** Disk I/O is usually under 1000 IOPS and cheap to trace, while logical I/O can exceed 100k/s. (BPF Performance Tools, ch. 8 File Systems, 8.1.2) Aim for under 0.1% overhead for 24x7 monitoring tools. (BPF Performance Tools, ch. 8 File Systems, 8.3.8)
- **Expensive tools:** cachestat and readahead (30% or more under extreme load), dcsnoop, `ext4slower 0`, and fileslower at high rates. (BPF Performance Tools, ch. 8 File Systems) ([Linux bcc ext4 Latency Tracing](https://www.brendangregg.com/blog/2016-10-06/linux-bcc-ext4dist-ext4slower.html))
- **fatrace** cost about 67% CPU where opensnoop cost about 1.1% on the same workload, so prefer opensnoop. (BPF Performance Tools, ch. 8 File Systems, 8.2.5)
- **strace** can slow a target by more than 100x. Prefer `perf trace` or BPF. (BPF Performance Tools, ch. 8 File Systems, 8.2.3) (Systems Performance 2e, ch. 5 Applications, 5.5.4)
- **perf record on FS events** writes perf.data and creates more events; one run hit 1.3 GB. Aggregate in kernel instead. (BPF Performance Tools, ch. 8 File Systems, 8.2.4)
- **Without BPF** (see environments/no-bpf-fallback):
  - perf-tools `iosnoop`, `iolatency` and `bitesize` work via ftrace.
  - iosnoop's practical ceiling is about 10-15k IOPS.
  - `/proc/diskstats` deltas confirm busy disks but not why. ([iosnoop For Linux](https://www.brendangregg.com/blog/2014-07-16/iosnoop-for-linux.html)) ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))

```sh
# group 3
# ftrace hist trigger: in-kernel stacks behind disk I/O (CONFIG_HIST_TRIGGERS, 4.7+)
echo 'hist:key=stacktrace' > /sys/kernel/tracing/events/block/block_rq_issue/trigger
sleep 10
cat /sys/kernel/tracing/events/block/block_rq_issue/hist
# rollback (always):
echo '!hist:key=stacktrace' > /sys/kernel/tracing/events/block/block_rq_issue/trigger
```

- **Pre-stage block tracing tools on images.** Gregg once lost a disk investigation because the host was too slow to install a tracer before the load moved away. ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y&t=653s), 00:10:53)

## Conflicts and changes
- **%util queueing threshold.** The books and the 2015 talk say about 60% (SP2e 2020, BPF 2019, 2015). The 2012 USE talks and the USE web page say about 70%. This file uses 60% for rotational disks and neither for parallel devices. (Systems Performance 2e, ch. 9 Disks, 9.5.1) (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.6) ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY&t=2443s), 00:40:43) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=2135s), 00:35:35) ([The USE Method](https://www.brendangregg.com/usemethod.html))
- **aqu-sz above 1 as saturation.** SP2e appendix A (2020) treats it as a saturation sign; the BPF book (2019) calls it ambiguous on parallel devices. This file treats it as a hint only. (Systems Performance 2e, appendix A USE Method: Linux) (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.6)
- **Failing-device signature.** Digests of the same 2018 talk disagree: "uniformly extreme latency" versus "extreme outliers in an otherwise normal distribution". The 2021 blog shows both shapes, so this file lists both. ([#Linux Performance 2018 - Brendan Gregg - #Percona Live 2018](https://www.youtube.com/watch?v=3jhl0v8MuDg&t=990s), 00:16:30) ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo&t=2855s), 00:47:35) ([Poor Disk Performance](https://www.brendangregg.com/blog/2021-05-09/poor-disk-performance.html))
- **Flame graph tracepoint.** The 2015-2017 talks used `block_rq_insert`. SP2e (2020) uses insert to find the real requester. This file defaults to issue and uses insert for kworker attribution. ([Java Mixed-Mode Flame Graphs](https://www.youtube.com/watch?v=BHA65BqlqSk)) (Systems Performance 2e, ch. 9 Disks, 9.6.5)
- **biolatency overhead.** The BPF book (2019) calls it negligible below about 1000 IOPS; a 2019 talk says it is safe at tens of thousands of IOPS. This file calls it cheap but says to check at very high IOPS. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.1) ([Extended BPF: A New Type of Software](https://www.youtube.com/watch?v=7pmXdG8-7WU&t=1404s), 00:23:24)
- **cachestat overhead.** The 2014 blog measured about 2% for the ftrace version; the BPF book (2019) warns of 30% or more under extreme load. This file treats it as expensive under heavy cache activity. ([Linux Page Cache Hit Ratio](https://www.brendangregg.com/blog/2014-12-31/linux-page-cache-hit-ratio.html)) (BPF Performance Tools, ch. 8 File Systems, 8.3.16)
- **iosnoop ceiling.** A 2014 talk says iolatency falls behind above about 50k IOPS because its user-level processing cannot keep up; the 2014 blog measured iosnoop at about 15k live. This file uses the blog's figure for iosnoop. ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=2637s), 00:43:57) ([iosnoop For Linux](https://www.brendangregg.com/blog/2014-07-16/iosnoop-for-linux.html))
- **iostat columns.** Legacy (older sysstat): the iostat slide in the 2014 talk displays the columns avgqu-sz and svctm. Current sysstat (per SP2e 2020) uses aqu-sz and rareq-sz/wareq-sz and removed svctm. This file uses the new names. ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=629s), 00:10:29) (Systems Performance 2e, ch. 9 Disks, 9.6.1)
- **Flush statistics.** Older iostat showed no flush cost. Kernel 5.5+ with recent sysstat shows f/s and f_await. (Systems Performance 2e, ch. 9 Disks, 9.6.1) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) A 2011 post said only ZFS flushed on sync writes. ([File System Latency: part 2](https://www.brendangregg.com/blog/2011-05-13/file-system-latency-part-2.html)) Whether that is outdated, because ext4 and XFS flush too, was not tested. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Schedulers.** noop, deadline and CFQ were removed in 5.0. The Netflix 2016-2017 `noop` setting maps to `none`, and current choices include kyber. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0)) (Systems Performance 2e, ch. 9 Disks, 9.4.4)
- **Netflix tunables.**
  - nobarrier (2015-2019) was removed from XFS around 4.19.
  - Online discard (2017) gave way to fstrim being often preferred (2019).
  - read_ahead_kb went from 256 (2017) to 128 (2019).
  - This file treats all of these as dated examples. ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=2330s), 00:38:50)
- **cachestat.** The 2016-2017 talks present a kprobe tool. ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=2194s), 00:36:34) It may have broken with the folio rework (about 5.16+). (not from Gregg's material: a note on later Linux changes, still to be confirmed) A cachestat() syscall is present on 6.8, and cachestat-bpfcc ran without error there. This file says to validate it before trusting it. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Block kprobes.** The `blk_start_request` and `blk_account_io_*` kprobes in 2016-2019 tools broke on 5.0 and later. Use the `block_rq_issue`/`block_rq_complete` tracepoints, or `block_io_start` on 6.5+. ([Linux 4.x Tracing Tools: Using BPF Superpowers (youtube talk)](https://www.youtube.com/watch?v=UmOU3I36T2U&t=1832s), 00:30:32) ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf)) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Opens.** 2017 examples probe `do_sys_open`. ([BPF Tools](https://www.brendangregg.com/Slides/IOVisor2017_bpftools.pdf)) `do_sys_openat2` exists, but `do_sys_open` still exists as a wrapper on 6.8. This file uses syscall tracepoints instead, as the safer choice. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Read-ahead probes.** The 2019-2021 readahead.bt kprobes were renamed in 5.8-5.10 and then moved to folio functions. Use the current upstream copy. ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf)) (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **iotop.** It was recommended in 2013-2015 talks. Its delay columns read zero since 5.14 unless delay accounting is enabled, and SP2e (2020) notes that iotop 0.6 undercounted writes, so cross-check with biotop. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1623s), 00:27:03) (Systems Performance 2e, ch. 9 Disks, 9.6.8)
- **Overlayfs cost.** SP2e (2020) says it depends on the workload and its IOPS rate and should be negligible only for low-IOPS servers (say, under 1000 IOPS); a 2017 talk calls it negligible; a 2017 blog warns of hidden overhead on hot paths. This file says to measure it with overlayfs.bt. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.2) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) ([AWS EC2 Virtualization 2017: Introducing Nitro](https://www.brendangregg.com/blog/2017-11-29/aws-ec2-virtualization-2017.html))
- **ZFS txg interval.** It was about 30 s in 2009. ([SLOG Screenshots](https://www.brendangregg.com/blog/2009-06-26/slog-screenshots.html)) Current OpenZFS `zfs_txg_timeout` defaults to 5 s. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Kubernetes I/O isolation.** SP2e (2020) says Pods had no block I/O limits; verify on current versions. (Systems Performance 2e, ch. 11 Cloud Computing, 11.1.6)
- **Paths and syntax.** tracefs moved from /sys/kernel/debug/tracing to /sys/kernel/tracing. bpftrace moved from `args->` to `args.`. (Systems Performance 2e, ch. 14 Ftrace, 14.2) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0))
- **filetop file types.** filetop shows only regular files by default, and `-a` is needed to show all files, including TCP sockets, which the VFS bullet relies on to separate real files. (BPF Performance Tools, ch. 8 File Systems, 8.3.13) The current bcc man page agrees that sockets, FIFOs and other non-regular types appear only with `-a`, so the command is `filetop -a -C 5 6`, in group 2. ([iovisor/bcc](https://github.com/iovisor/bcc), man/man8/filetop.8)
