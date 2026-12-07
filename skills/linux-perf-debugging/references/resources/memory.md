# Memory

## When to load this file
Load this file for OOM kills, swapping, low-free-memory alerts, RSS that keeps rising, or a container killed at its limit. It also covers latency spikes that coincide with kswapd or direct reclaim, and disk reads that rise without extra work, which can mean the page cache is too small. Use it when high %CPU may really be memory stalls, and for questions about huge pages, NUMA or RAM sizing. (BPF Performance Tools, ch. 7 Memory, 7.1.3) (Systems Performance 2e, ch. 7 Memory)

## 1. Check first (about 2 minutes)

Do a broad pass before following the reporter's theory. In one case, the customer suspected packet drops behind multi-second database latency, and a USE pass of under five minutes found memory exhausted and paging. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=340s), 00:05:40) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=471s), 00:07:51)

1. Search the whole kernel log for OOM kills, which often name the culprit, such as a killed database or JVM. If the ring buffer has wrapped, read the journal. (BPF Performance Tools, ch. 7 Memory, 7.1.3) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=1978s), 00:32:58)
2. Judge headroom from the `available` column, not `free`. Little free memory next to a large buff/cache only means the page cache is working. (BPF Performance Tools, ch. 7 Memory, 7.2.2) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=1201s), 00:20:01)
3. Check whether swap is configured and moving. Non-zero vmstat si/so means swapping. Ignore the first vmstat line. (BPF Performance Tools, ch. 7 Memory, 7.1.3) (Systems Performance 2e, ch. 7 Memory, 7.5.1)
4. Check reclaim and stall time: `sar -B` pgscank/s, pgscand/s and %vmeff, and PSI in `/proc/pressure/memory`. (Systems Performance 2e, ch. 7 Memory, 7.4.1) (Systems Performance 2e, ch. 7 Memory, 7.5.4)
5. Rank processes by RSS, then read the minor-fault rate (growth) and the major-fault rate (page-ins). (BPF Performance Tools, ch. 7 Memory, 7.1.3) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html))
6. In a container, host-wide tools mislead, so go to section 4.8. (BPF Performance Tools, ch. 15 Containers, 15.2.2) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=2200s), 00:36:40)
7. With no swapping, scanning, pressure or OOM, memory capacity is probably fine. Move on, but measure IPC before calling the workload CPU-bound (section 4.7). ([How to Build Better Applications With Oracle Solaris DTrace](https://www.brendangregg.com/Slides/OOW2010_DTrace.pdf)) ([CPU utilization is WRONG](https://www.youtube.com/watch?v=QkcBASKLyeU&t=60s), 00:01:00)

```sh
# group 1
dmesg -T --level=err,warn
journalctl -k --no-pager -g 'out of memory|killed process'
free -mw
vmstat -SM 1 5
cat /proc/swaps
cat /proc/pressure/memory
sar -B 1 5
sar -W 1 5
sar -r ALL 1 5
grep -E 'MemAvailable|Dirty|Writeback|Committed_AS|CommitLimit|Shmem|Slab|SUnreclaim|AnonHugePages' /proc/meminfo
grep -E 'pgmajfault|pgscan|pgsteal|pswpin|pswpout|compact_|numa_' /proc/vmstat
ps -eo pid,pmem,vsz,rss,maj_flt,min_flt,comm --sort=-rss
pidstat -r 1 5
cat /proc/sys/vm/overcommit_memory
```

```text
              total        used        free      shared     buffers       cache   available
Mem:          64302       14820         512         110         210       48760       48400
```
This host is healthy: free is tiny, but available is large because most of the cache can be reclaimed. (Systems Performance 2e, ch. 7 Memory, 7.2.6) (BPF Performance Tools, ch. 7 Memory, 7.2.2)

## 2. USE checklist for memory

One talk checks errors (easiest to read), then utilization, then saturation; SP2e starts with saturation, since continual saturation signals a memory issue. ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=2072s), 00:34:32) (Systems Performance 2e, ch. 7 Memory, 7.4.2)

| Resource | Utilization | Saturation | Errors |
|---|---|---|---|
| Main memory | In use and not available, page cache counted as available (`free -m` available, `sar -r` kbavail) | si/so, `sar -W`, pgscank+pgscand, PSI some/full, per-process minor-fault rate (field 10 of `/proc/PID/stat`) | OOM kills, failed allocations (often hidden by apps), ECC via `ras-mc-ctl` and EDAC (Systems Performance 2e, ch. 7 Memory, 7.4.2) (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) |
| cgroup memory limit | `memory.current` against `memory.max` | `memory.events` high/max, `memory.pressure`, memcg reclaim | `memory.events` oom_kill ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([Zone examples](https://www.brendangregg.com/zones.html)) (BPF Performance Tools, ch. 7 Memory, 7.3.8) |
| Memory bus, DRAM, interconnect | Only as stall cycles or uncore PMCs | IPC below about 0.2 hints at heavy bus use | Record what cannot be measured as a known unknown ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=1132s), 00:18:52) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1358s), 00:22:38) |

Page-fault latency would be the ideal saturation metric but needs tracing; `drsnoop` gives direct reclaim latency instead. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

Correctable ECC errors precede uncorrectable ones, which appear as random segfaults in unrelated programs. (Systems Performance 2e, ch. 7 Memory, 7.4.2) In one case the only symptom was a fixed throughput drop of about 10% after a CPU was offlined for correctable ECC errors. ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1821s), 00:30:21)

```sh
# group 1
grep . /sys/devices/system/edac/mc/mc0/ce_count /sys/devices/system/edac/mc/mc0/ue_count
cat /sys/devices/system/cpu/online
```

`ras-mc-ctl` ships with rasdaemon, which replaces the deprecated `mcelog`; it only reads its error database, so overhead is negligible. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

```sh
# group 2
ras-mc-ctl --summary
ras-mc-ctl --errors
```

## 3. Reading the counters

| Counter | Meaning | Watch for |
|---|---|---|
| `free` available | Memory available for use, including the file system cache; the free column shows only completely unused memory | Legacy (older procps): `-/+ buffers/cache` row, absent from current procps (BPF Performance Tools, ch. 7 Memory, 7.2.2) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| vmstat first line | Memory columns current, rate columns since-boot averages | Read only interval lines (BPF Performance Tools, ch. 7 Memory, 7.2.2) (Systems Performance 2e, ch. 7 Memory, 7.5.1) |
| vmstat si/so | Swap-in and swap-out (anonymous paging) | Persistently non-zero; so above 0 with si at 0 is usually cold pages leaving (Systems Performance 2e, ch. 7 Memory, 7.5.1) (BPF Performance Tools, ch. 7 Memory, 7.3.10) |
| `sar -B` pgscank/s | Background kswapd scanning | Sustained beyond about 10 s signals pressure (Systems Performance 2e, ch. 7 Memory, 7.5.4) (Systems Performance 2e, ch. 7 Memory, 7.4.1) |
| `sar -B` pgscand/s | Direct reclaim scanning, apps block | Any sustained value (Systems Performance 2e, ch. 7 Memory, 7.5.4) (Systems Performance 2e, appendix B sar Summary) |
| `sar -B` %vmeff | Pages stolen over pages scanned | Near 100% healthy; under about 30% reclaim struggles (Systems Performance 2e, ch. 7 Memory, 7.5.4) |
| majflt/s | Faults served from disk | Working set above memory, or cold cache ([bpftrace (DTrace 2.0) for Linux 2018](https://www.brendangregg.com/blog/2018-10-08/dtrace-for-linux-2018.html)) |
| `/proc/vmstat` pgscan, pgsteal, pswpin, pswpout | Since-boot totals behind `sar -B` and `sar -W` | Diff two reads for rates; the swap totals are page counts (lab check pending) (Systems Performance 2e, ch. 7 Memory, 7.5.4) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab)) |
| `sar -r` %commit, kbdirty | Estimated memory committed to the workload; dirty data | kbdirty large and rising means writeback lags (Systems Performance 2e, ch. 7 Memory, 7.5.4) (Systems Performance 2e, appendix B sar Summary) |
| PSI some/full (4.20+) | Time with at least one task (some) or all runnable tasks (full) stalled | avg10 well above avg300 means pressure is building; any `full` means system-wide stalls (Systems Performance 2e, ch. 7 Memory, 7.5.2) ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo)) |
| RSS, %MEM | Populated pages, shared pages included | Summed RSS over-counts, so use PSS; RSS is not WSS (Systems Performance 2e, ch. 7 Memory, 7.5.7) (Systems Performance 2e, ch. 7 Memory, 7.5.9) ([How To Measure the Working Set Size on Linux](https://www.brendangregg.com/blog/2018-01-17/measure-working-set-size.html)) |
| `pmap -x`, smaps_rollup | RSS and dirty per mapping; `-XX` adds Pss, Swap, AnonHugePages | `[ anon ]` growth is usually heap (Systems Performance 2e, ch. 7 Memory, 7.5.9) (BPF Performance Tools, ch. 7 Memory, 7.2.2) |
| Swap used | Space occupied, not activity | Ongoing pswpin/pswpout matters more (Systems Performance 2e, ch. 7 Memory, 7.5.4) (Systems Performance 2e, appendix B sar Summary) |

Free memory shrinking after boot is expected, because the page cache borrows idle RAM and returns it on demand. (Systems Performance 2e, ch. 7 Memory, 7.2.6) On ZFS hosts free(1) counts the ARC as used, so read arcstats (section 4.5). ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c)) ([Activity of the ZFS ARC](https://www.brendangregg.com/blog/2012-01-09/activity-of-the-zfs-arc.html))

Reclaim order: free lists, page cache, kswapd swapping, slab shrinkers, then the OOM killer. (Systems Performance 2e, ch. 7 Memory, 7.3.2) (BPF Performance Tools, ch. 7 Memory, 7.1.1) kswapd wakes below the low watermark; below the min watermark the allocating thread reclaims directly and stalls until pages are freed. (BPF Performance Tools, ch. 7 Memory, 7.1.1) Anonymous pages can only be freed by swapping, so without swap they stay until an OOM kill. (BPF Performance Tools, ch. 7 Memory, 7.1.1)

Legacy (Solaris): zoneadmd scanning the memory of a tens-of-GB Riak process held its address-space lock (as_lock) for hundreds of ms and caused TCP listen drops (section 4.3). ([Subsecond Offset Heat Maps](https://www.brendangregg.com/HeatMaps/subsecondoffset.html)) Run `pmap` on such processes sparingly. (not from Gregg's material: a note on later Linux changes, still to be confirmed) `smem -rk` ranks processes by PSS by reading every smaps file, so the same caution applies (lab check pending). ([simple-tec/linux-performance-annlysis-skill](https://github.com/simple-tec/linux-performance-annlysis-skill)) (Systems Performance 2e, ch. 7 Memory, 7.5.9)

```sh
# group 2
pmap -x PID
pmap -XX PID
smem -rk
```

## 4. Go deeper

### 4.1 Is memory pressure hurting the application?

Direct reclaim time and swap-ins measure impact; scanning or swap-outs alone may harm nothing. (BPF Performance Tools, ch. 7 Memory, 7.3.10)

1. `drsnoop -T` prints each direct reclaim with process, latency in ms and pages reclaimed. Judge it by event rate times duration. (BPF Performance Tools, ch. 7 Memory, 7.3.9) (Systems Performance 2e, ch. 7 Memory, 7.5.11)
2. The book tool `vmscan` prints D-RECLAIMms, M-RECLAIMms (memcg) and shrink_slab time per second; D-RECLAIMms above zero means applications stall. (BPF Performance Tools, ch. 7 Memory, 7.3.8)
3. Count swap-ins per process with `swapin` or `swapin.bt`. Users feel swap-ins, for example as a slow ssh login. (BPF Performance Tools, ch. 7 Memory, 7.3.10) ([Analyzing OS X Systems Performance with the USE Method](https://www.brendangregg.com/Slides/MacIT2014_Analyzing_OSX_Perf_USE_Method.pdf))
4. Thread state analysis: if anonymous paging exceeds about 10% of a thread's time, fix it first. Usually the app is sized beyond RAM or its cgroup limit: reconfigure, restart, re-measure. ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2279s), 00:37:59)
5. Swap-in waits show only in the kernel part of off-CPU stacks, for example `do_swap_page`. See methods/off-cpu. ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=664s), 00:11:04)
6. Linux has something similar to microstate accounting, called delay accounting, which can show that an application waited on anonymous page-ins. ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc)) Delay accounting gives per-task swap-in and reclaim delay via `getdelays`. (not from Gregg's material: a note on later Linux changes, still to be confirmed) It is off by default. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) The 5.14 version is untested, and PSI is only per system or cgroup. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
7. To see what wakes kswapd, record `vmscan:mm_vmscan_wakeup_kswapd` with stacks. ([Linux perf Examples](https://www.brendangregg.com/perf.html)) (Systems Performance 2e, ch. 7 Memory, 7.5.10)

Expected overhead: drsnoop, vmscan tracepoints and kswapd wake counts cost almost nothing because the events are rare; offcputime costs more on switch-heavy hosts. (BPF Performance Tools, ch. 7 Memory, 7.3.9) ([Working Set Size Estimation](https://www.brendangregg.com/wss.html)) The swap-in kprobe was renamed (`swap_readpage` to `swap_read_folio`), so list it first. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
timeout 10 drsnoop -T
perf stat -e 'vmscan:*' -a -- sleep 10
perf stat -e vmscan:mm_vmscan_kswapd_wake -I 1000 -a -- sleep 10
perf record -o $D/perf.data -e vmscan:mm_vmscan_wakeup_kswapd -ag -- sleep 10
bpftrace -l 'kprobe:swap_read*'
bpftrace -e 'kprobe:swap_read_folio { @[comm, pid] = count(); } interval:s:10 { exit(); }'
getdelays -d -p PID
offcputime -K -p PID 10
rm -r "$D"
```

Enable delay accounting only during the investigation, since it adds bookkeeping to every task. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

```sh
# group 3
sysctl kernel.task_delayacct
sysctl -w kernel.task_delayacct=1
# rollback
sysctl -w kernel.task_delayacct=0
```

Interpretation:
- si/so held for 30 s or more means WSS exceeds RAM; scanning or kswapd wakeups without swapping mean WSS is close to RAM. ([Working Set Size Estimation](https://www.brendangregg.com/wss.html))
- One burst of paging that stops is usually cold memory leaving once; real pressure shows pages churning out and back. ([Working Set Size Estimation](https://www.brendangregg.com/wss.html))
- Swap-device I/O in `biosnoop`, or JVM GC frames issuing disk reads, is a memory problem, not a disk one. ([Analyzing OS X Systems Performance with the USE Method](https://www.brendangregg.com/Slides/MacIT2014_Analyzing_OSX_Perf_USE_Method.pdf)) ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY))
- Sustained paging of a latency-sensitive database is a smoking gun, yet confirm queries block on swap reads before concluding. ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=835s), 00:13:55) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=651s), 00:10:51)

### 4.2 OOM kills

- The report has a trigger line (process, gfp_mask, order, oom_score_adj), a Mem-Info summary, and a process table ending in "Killed process". (BPF Performance Tools, ch. 7 Memory, 7.2.1)
- Huge active_anon with almost no file pages means anonymous memory filled RAM. (BPF Performance Tools, ch. 7 Memory, 7.2.1)
- Under overcommit, malloc() nearly always succeeds and exhaustion appears later as a kill; strict mode (`overcommit_memory=2`) fails the request instead. ([Solaris to Linux Migration 2017](https://www.brendangregg.com/blog/2017-09-05/solaris-to-linux-2017.html)) (Systems Performance 2e, ch. 7 Memory, 7.2.4)
- Without swap there is no slow-paging phase before the kill; Netflix chose this deliberately for redundant fleets. (Systems Performance 2e, ch. 7 Memory, 7.3.2) (BPF Performance Tools, ch. 7 Memory, 7.1.1)
- The killer picks a large process, never kernel threads or init; tune it via `/proc/PID/oom_score_adj`, and htop can show scores. (BPF Performance Tools, ch. 7 Memory, 7.1.1) ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o))
- A container process killed while `free` shows gigabytes spare hit its cgroup limit (section 4.8). ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=2261s), 00:37:41)
- A kill proves only that memory ran out, not which allocations caused it or that a leak exists; continue in section 4.3. (Systems Performance 2e, ch. 7 Memory, 7.4.6) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))

BCC `oomkill` prints trigger and victim PIDs, pages and load averages; it is cheap enough to leave running but relies on a kprobe. (BPF Performance Tools, ch. 7 Memory, 7.3.1) A uretprobe keeping only NULL returns catches failed mallocs; malloc fires constantly, so run it for seconds with LIBC set to your distro's libc path. ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) ([Analyzing OS X Systems Performance with the USE Method](https://www.brendangregg.com/Slides/MacIT2014_Analyzing_OSX_Perf_USE_Method.pdf))

```sh
# group 2
timeout 10 oomkill
timeout 10 bpftrace -e 'uretprobe:LIBC:malloc /retval == 0/ { @failed[comm, ustack] = count(); }'
```

### 4.3 Process memory growth: leak, growth or fragmentation

First ask whether the growth is intended, as with cache warmup, and confirm the trend from RSS over time. (Systems Performance 2e, ch. 7 Memory, 7.4.6) ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=497s), 00:08:17) A true leak is lost, unreferenced memory; most growth is the app holding data, and mature OS code is rarely at fault. ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=521s), 00:08:41)

RSS often stays high after free() or when load drops, because allocators keep freed memory and glibc trims only the heap top. (Systems Performance 2e, ch. 7 Memory, 7.3.3) ([Memory Flame Graphs](https://www.brendangregg.com/FlameGraphs/memoryflamegraphs.html))

| View | Explains | Cost |
|---|---|---|
| Page faults | First touch, which is what raises RSS | Low; growth faults are infrequent ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=1669s), 00:27:49) ([Memory Flame Graphs](https://www.brendangregg.com/FlameGraphs/memoryflamegraphs.html)) |
| brk() | Paths that extend the heap; often 0/s, so trace for minutes | Negligible ([Memory Flame Graphs](https://www.brendangregg.com/FlameGraphs/memoryflamegraphs.html)) (BPF Performance Tools, ch. 7 Memory, 7.3.4) |
| mmap() | Large allocations (glibc default 128 KiB and up) and arenas; only never-unmapped mappings mean growth | Negligible (BPF Performance Tools, ch. 7 Memory, 7.3.3) |
| malloc/free uprobes | Real allocation sites, bytes, outstanding allocations | High, 2x to 10x or more; seconds only ([Memory Flame Graphs](https://www.brendangregg.com/FlameGraphs/memoryflamegraphs.html)) (Systems Performance 2e, ch. 7 Memory, 7.5.13) |

Procedure:
1. Fix stack walking first: `-fomit-frame-pointer` breaks frame-pointer stack walking, and JIT runtimes such as Java need symbol help or the stacks show only hexadecimal addresses. ([Memory Flame Graphs](https://www.brendangregg.com/FlameGraphs/memoryflamegraphs.html)) ([part 1 (part 2)](https://www.youtube.com/watch?v=mwL_WXeH2IU&t=86s), 00:01:26)
2. Measure the event rate with `perf stat -I 1000`, splitting minor and major faults for the PID. Above about 10,000/s, aggregate in kernel with bpftrace or stackcount instead of `perf record`. ([Memory Flame Graphs](https://www.brendangregg.com/FlameGraphs/memoryflamegraphs.html)) (Systems Performance 2e, ch. 7 Memory, 7.5.13)
3. Record page faults with stacks, which show the code paths that first used memory and caused RSS growth, and render a flame graph. See techniques/flame-graphs. ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY&t=2488s), 00:41:28) (BPF Performance Tools, ch. 7 Memory, 7.3.6)
4. Trace brk and mmap with user stacks; a brk stack can be innocent, having merely crossed the heap boundary. (BPF Performance Tools, ch. 7 Memory, 7.3.4) ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=3826s), 01:03:46)
5. Compare heap extent with allocator in-use bytes; a large extent with little in use means fragmentation or retention. ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=2882s), 00:48:02)
6. Histogram malloc request sizes to test whether giant allocations are the cause. ([Performance Analysis: new tools and concepts from the cloud 3](https://www.youtube.com/watch?v=KpHATWgSUcQ&t=63s), 00:01:03)
7. Briefly run `memleak -p PID` to list outstanding allocations. (BPF Performance Tools, ch. 7 Memory, 7.3.2) ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:22:57) Add `-o MS` to keep only those older than MS ms. (BPF Performance Tools, ch. 7 Memory, 7.3.2) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
8. Total bytes allocated and freed per interval: unequal totals suggest a leak, equal totals with a growing heap suggest fragmentation (placement policy, glibc arenas). ([Performance Analysis: new tools and concepts from the cloud 3](https://www.youtube.com/watch?v=KpHATWgSUcQ&t=205s), 00:03:25)
9. Change one suspected mechanism and confirm growth stops; in the worked case, moving from instant-fit to best-fit cured it. ([Performance Analysis: new tools and concepts from the cloud 3](https://www.youtube.com/watch?v=KpHATWgSUcQ&t=316s), 00:05:16)
10. Diff against a non-growing sibling or a pre-deploy baseline and look for new towers. ([Memory Flame Graphs](https://www.brendangregg.com/FlameGraphs/memoryflamegraphs.html))

Expected overhead: aggregated fault, brk and mmap tracing is cheap. perf samples software events at a default period, while `-c 1` records every event and costs more. ([Linux perf Examples](https://www.brendangregg.com/perf.html)) (Systems Performance 2e, ch. 7 Memory, 7.5.13) Keep user-stack captures on busy events to about 5 s. ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw)) `exceptions:page_fault_user` exists only on x86; elsewhere use `software:page-faults`. (Systems Performance 2e, appendix C bpftrace One-Liners) (BPF Performance Tools, appendix A bpftrace One-Liners)

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf stat -e syscalls:sys_enter_brk,syscalls:sys_enter_mmap,page-faults -I 1000 -a -- sleep 10
perf stat -e page-faults,minor-faults,major-faults -p PID -- sleep 10
perf record -o $D/perf.data -e page-faults -g -p PID -- sleep 10
perf script -i $D/perf.data --header > $D/out.stacks
stackcollapse-perf.pl < $D/out.stacks | flamegraph.pl --hash --colors=mem --bgcolors=green --countname=pages --title="Page Fault Flame Graph" > $D/pf.svg
bpftrace -e 'software:page-faults:1 /pid == PID/ { @[ustack, comm] = count(); } interval:s:10 { exit(); }'
bpftrace -e 'tracepoint:syscalls:sys_enter_brk /pid == PID/ { @[ustack] = count(); } interval:s:10 { exit(); }'
bpftrace -e 'tracepoint:syscalls:sys_enter_mmap /pid == PID/ { @[ustack] = sum(args.len); } interval:s:10 { exit(); }'
timeout 10 mmapsnoop -T
memleak -p PID -o 60000 10 1
timeout 10 bpftrace -e 'uprobe:LIBC:malloc /pid == PID/ { @bytes = hist(arg0); }'
rm -r "$D"  # copy the .svg out first if you want to keep it
```

Older bpftrace needs `args->len` instead of `args.len`. (not from Gregg's material: a note on later Linux changes, still to be confirmed) The book tool `ffaults` attributes faults to backing files and costs more at high fault rates. (BPF Performance Tools, ch. 7 Memory, 7.3.7) Wide malloc frames in an ordinary CPU flame graph are a free memory clue that needs no allocator tracing. (BPF Performance Tools, ch. 7 Memory, 7.1.2) (Systems Performance 2e, ch. 7 Memory, 7.4.1)

Allocators can report their own state without tracing, though their debug modes cost time and space and are off by default. ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg)) For one command, `/usr/bin/time -v` gives a detailed breakdown next to user and system time. ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2583s), 00:43:03)

Managed runtimes: a fault graph shows first touch, not what keeps memory alive. For V8, compare two `llnode` dumps taken apart and look for types whose counts keep rising. ([llnode for Node.js Memory Leak Analysis](https://www.brendangregg.com/blog/2016-07-13/llnode-nodejs-memory-leak-analysis.html)) Elsewhere, count live objects per allocation site; a steady climb across GCs flags a leak. ([DTrace meets JavaScript](https://www.brendangregg.com/blog/2006-09-18/dtrace-meets-javascript.html)) JVM `clear_page_*` frames under `os::pretouch_memory` are a one-time startup pre-touch. ([Java Warmup](https://www.brendangregg.com/blog/2016-09-28/java-warmup.html))

`gcore` can freeze a large process for a long time, so use it only when that pause is acceptable. ([llnode for Node.js Memory Leak Analysis](https://www.brendangregg.com/blog/2016-07-13/llnode-nodejs-memory-leak-analysis.html))

```sh
# group 3
gcore PID
# rollback: none; delete the core file when finished
```

Allocator churn case (2022): hours after warmup a service still spent about 10% of CPU in page faults, which is abnormal. jemalloc called `madvise()` with the `MADV_DONTNEED` flag, which dropped the mappings so that they refaulted; switching allocators won 3%, not 10%. ([TensorFlow Library Performance](https://www.brendangregg.com/blog/2022-04-09/tensorflow-library-performance.html)) Legacy (Solaris): munmap-heavy loads burn CPU on TLB cross calls; Linux lazy TLB mode batches these, so Linux seems unaffected. ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=2059s), 00:34:19) ([Performance Analysis: new tools and concepts from the cloud 3](https://www.youtube.com/watch?v=KpHATWgSUcQ&t=43s), 00:00:43)

Both commands are cheap: madvise is rare relative to faults, and the TLB tracepoint is only counted. ([TensorFlow Library Performance](https://www.brendangregg.com/blog/2022-04-09/tensorflow-library-performance.html))

```sh
# group 2
timeout 10 bpftrace -e 'tracepoint:syscalls:sys_enter_madvise { @[comm, args.behavior] = count(); }'
perf stat -e tlb:tlb_flush -a -- sleep 10
```

Address-space lock stalls: a process scanning a big process's memory can hold its address-space lock for hundreds of ms, blocking mmap and munmap, unseen in one-second graphs. (not from Gregg's material: a note on later Linux changes, still to be confirmed) ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=3344s), 00:55:44) Confirm by tracing the blocked calls: on Linux, `offcputime` or the three `mmap_lock` tracepoints present on 6.8. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

```sh
# group 2
bpftrace -l 'tracepoint:mmap_lock:*'
offcputime -p PID 10
```

### 4.4 Kernel memory

When memory is gone and no process explains it, check slab; one oversized cache (dentry, inode, buffer_head) names the subsystem. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1522s), 00:25:22) (BPF Performance Tools, ch. 14 Kernel, 14.3.3) Weigh slab against total RAM, since dentry and inode caches are mostly reclaimable. Track `Slab`, `SUnreclaim`, `VmallocUsed` and `Percpu` over time. (BPF Performance Tools, ch. 14 Kernel, 14.3.3) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=899s), 00:14:59)

```sh
# group 1
slabtop -o -s c
grep -E 'Slab|SUnreclaim|VmallocUsed|Percpu' /proc/meminfo
```

Order: `slabtop`, `slabratetop` for rates, kmem tracepoint stacks, then `memleak` without a PID for unfreed kernel allocations. (BPF Performance Tools, ch. 14 Kernel) (Systems Performance 2e, ch. 7 Memory, 7.5.5) Rate tools cost noticeably at high allocation rates, so run them for seconds. (not from Gregg's material: a note on later Linux changes, still to be confirmed) On Ubuntu 24.04, `slabratetop` fails to compile on 6.8; use `bpftrace -e 'kprobe:kmem_cache_alloc { @[comm] = count(); } interval:s:10 { exit(); }'`. kmem fields differ from older kernels, so check with `bpftrace -lv`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

```sh
# group 2
slabratetop 1 10
bpftrace -e 't:kmem:mm_page_alloc { @[kstack(5), comm] = count(); } interval:s:10 { exit(); }'
memleak -o 10000 10 1
```

Without BPF, an ftrace hist trigger keyed on stacktrace totals kmalloc bytes_req and bytes_alloc in kernel. See techniques/ftrace. ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo))

```sh
# group 3
echo 'hist:keys=stacktrace:vals=bytes_req,bytes_alloc:sort=bytes_alloc' > /sys/kernel/tracing/events/kmem/kmalloc/trigger
sleep 10
cat /sys/kernel/tracing/events/kmem/kmalloc/hist
# rollback
echo '!hist:keys=stacktrace:vals=bytes_req,bytes_alloc:sort=bytes_alloc' > /sys/kernel/tracing/events/kmem/kmalloc/trigger
```

Cases:
- A network driver leaked about 17 MB/s until the kernel held 122 of 128 GB; the visible symptom was a cached-read benchmark sinking to disk speed. ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=811s), 00:13:31)
- Kernel towers of 9% and 29% in ZFS ARC reclaim appeared on hosts that never used ZFS, because the loaded module's shrinker ran on each low-memory event. Profile shrinker cost, and trust lifetime counters over mount lists. ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=256s), 00:04:16) ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html))

### 4.5 Page cache effectiveness

Linux has no /proc page-cache hit or miss counters, so `cachestat` infers them from kernel functions. For filesystem latency see resources/disk-and-fs. ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c))

1. Confirm with `iostat` that disk reads rose for the same work, then run `cachestat 1` against a healthy peer or the old kernel. ([Linux Page Cache Hit Ratio](https://www.brendangregg.com/blog/2014-12-31/linux-page-cache-hit-ratio.html))
2. Watch misses per second, not just the ratio; misses times 4 KiB roughly equals bytes read from disk. ([Linux Page Cache Hit Ratio](https://www.brendangregg.com/blog/2014-12-31/linux-page-cache-hit-ratio.html)) ([CacheKit](https://www.brendangregg.com/cachekit.html))
3. Validate the tool first: the folio conversion renamed its probed functions. (not from Gregg's material: a note on later Linux changes, still to be confirmed) perf-tools cachestat errors out on 6.8 rather than misreporting; BCC accuracy is untested. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
4. Check per-file residency with `fincore` (util-linux) or `pcstat`; `cachetop` shows cachestat columns per process. ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=966s), 00:16:06)
5. In filesystem latency histograms, a microsecond mode is likely cache hits; a slower mode is misses, about 256 us to 2 ms from flash. ([DRAM Latency](https://www.brendangregg.com/blog/2009-02-06/dram-latency.html)) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=1359s), 00:22:39)

Expected overhead: the ftrace cachestat costs about 2% and needs no BPF; the BCC version and cachetop print the same columns. ([Linux Page Cache Hit Ratio](https://www.brendangregg.com/blog/2014-12-31/linux-page-cache-hit-ratio.html))

```sh
# group 2
cachestat 1 10
timeout 10 cachetop 1
fincore FILE
pcstat FILE
timeout 10 readahead.bt
```

```text
    HITS   MISSES  DIRTIES HITRATIO   BUFFERS_MB  CACHED_MB
    1024     9150        0   10.07%          210      48760
```
A steady miss rate like this, with CACHED_MB flat on a full cache, means the data does not fit. ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html)) ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf))

Interpretation:
- Well-cached workloads stay in the high 90s; short dips during scans are normal, a persistently low ratio is not. ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html)) ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf))
- Cache-busting case: 100 GB inputs took hours and 40 GB minutes with 48 GB of cache; a 32 GB control hit about 100%. Fix with more memory or a single-pass algorithm, not disk work. ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html))
- "Slow disks" can be a squeezed page cache: in the SP2e case a stray process cut hits to 91% against over 98% on peers. (Systems Performance 2e, ch. 1 Introduction, 1.11.1)
- Backups, find, updatedb and similar walks evict hot pages, so check whether cron times match the slowdown. ([L2ARC Screenshots](https://www.brendangregg.com/blog/2009-01-30/l2arc-screenshots.html)) ([CacheKit](https://www.brendangregg.com/cachekit.html))
- readahead.bt: ages mostly under about 32 ms are good, many never-used pages mean readahead is too large; its kprobes were renamed on 5.x and later. ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf)) (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- sar fault counts are no cache hit ratio for read()/write(), since they reflect only mmap-style access. ([Linux Page Cache Hit Ratio](https://www.brendangregg.com/blog/2014-12-31/linux-page-cache-hit-ratio.html))

ZFS ARC: compute per-interval hits and misses from arcstats, compare `size` with `c` and `c_max`, and check reclaim before capping `zfs_arc_max` by habit. ([Activity of the ZFS ARC](https://www.brendangregg.com/blog/2012-01-09/activity-of-the-zfs-arc.html)) ([Solaris to Linux Migration 2017](https://www.brendangregg.com/blog/2017-09-05/solaris-to-linux-2017.html))

```sh
# group 1
grep -E '^(hits|misses|size|c|c_min|c_max|l2_hdr_size) ' /proc/spl/kstat/zfs/arcstats
```

Dropping caches reveals cache dependence but hurts until they refill, so do it only in a lab or between benchmark runs. ([Linux Page Cache Hit Ratio](https://www.brendangregg.com/blog/2014-12-31/linux-page-cache-hit-ratio.html)) ([Performance Testing the 7000 series, part 2 of 3](https://www.brendangregg.com/blog/2009-04-02/performance-testing-the-7000-series2.html))

```sh
# group 3
echo 1 > /proc/sys/vm/drop_caches
# rollback: none; the cache refills from disk as data is read again
```

### 4.6 Working set size (WSS)

RSS counts populated memory, not memory in use, and standard tools do not report WSS. ([Working Set Size Estimation](https://www.brendangregg.com/wss.html)) (Systems Performance 2e, ch. 7 Memory, 7.2.10) Pick the unit from the goal: bytes over about a minute for RAM sizing, cachelines or pages over a second or less for CPU caches and TLB. ([Working Set Size Estimation](https://www.brendangregg.com/wss.html))

Escalate from the cheapest step:
1. Ask the developers what one request touches. ([Working Set Size Estimation](https://www.brendangregg.com/wss.html))
2. Watch paging and scanning (section 4.1). ([Working Set Size Estimation](https://www.brendangregg.com/wss.html), 2)
3. Infer from PMC hit ratios: near 100% LLC hits bounds WSS below the LLC size, but never interpolate from a middling ratio. ([Working Set Size Estimation](https://www.brendangregg.com/wss.html))
4. Run accessed-bit or idle-page experiments, in a lab first. ([Working Set Size Estimation](https://www.brendangregg.com/wss.html)) ([How To Measure the Working Set Size on Linux](https://www.brendangregg.com/blog/2018-01-17/measure-working-set-size.html))

`wss.pl` clears PTE accessed bits via `/proc/PID/clear_refs` and sums Referenced; it adds about 10% latency and can stall over a second above 100 GB. (Systems Performance 2e, ch. 7 Memory, 7.5.12) ([Working Set Size Estimation](https://www.brendangregg.com/wss.html)) Clearing bits can mislead reclaim, especially while swapping; check `Est(s)`, since a slow walk inflates the result. ([Working Set Size Estimation](https://www.brendangregg.com/wss.html)) ([How To Measure the Working Set Size on Linux](https://www.brendangregg.com/blog/2018-01-17/measure-working-set-size.html)) The idle-page method (4.3+) spares reclaim flags and costs about 5%; touched pages are those whose idle bit was cleared. Never SIGSTOP the target. ([Working Set Size Estimation](https://www.brendangregg.com/wss.html)) ([How To Measure the Working Set Size on Linux](https://www.brendangregg.com/blog/2018-01-17/measure-working-set-size.html))

```sh
# group 3
wss.pl PID 1
wss.pl -P 10 PID 0.01
# rollback: none possible; referenced bits are set again as pages are touched
```

A WSS profile over doubling intervals shows the hot plateau and cold tail; size RAM for the plateau plus headroom, not RSS. ([How To Measure the Working Set Size on Linux](https://www.brendangregg.com/blog/2018-01-17/measure-working-set-size.html)) ([Working Set Size Estimation](https://www.brendangregg.com/wss.html)) DAMON (5.15+) and cgroup v2 workingset counters are lower-overhead options. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

### 4.7 Memory stalls inside %CPU: IPC, caches, TLB, NUMA

%CPU counts stall cycles as busy: a host shown 90% busy can be about 70% stalled, and faster CPUs will not help. See techniques/pmcs. ([CPU utilization is WRONG](https://www.youtube.com/watch?v=QkcBASKLyeU&t=60s), 00:01:00) ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw&t=128s), 00:02:08) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=2443s), 00:40:43)

1. Confirm a real problem on busy CPUs; CPI on nearly idle CPUs is noise. ([AMD64 PICs, CPI](https://www.brendangregg.com/blog/2007-02-27/amd64-pics.html))
2. Measure IPC: under about 0.2 is stall-bound, over about 2.0 instruction-bound unless spin locks inflate it; calibrate on your hardware. ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=1043s), 00:17:23) ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=3367s), 00:56:07) ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw&t=597s), 00:09:57)
3. Check the LLC hit ratio (near 99% is the aim, 77% is poor), then TLB misses, then NUMA locality. Use the hit ratio, not raw reference counts or a generic cache-misses percentage. ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=804s), 00:13:24) ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html))
4. Attribute stalls to code by sampling cache misses with `-c` chosen from the `perf stat` rate and PEBS `:p`/`:pp`/`:ppp` against skid, or use a CPI flame graph where blue frames are stalled. (BPF Performance Tools, ch. 7 Memory, 7.2.3) ([Linux perf Examples](https://www.brendangregg.com/perf.html)) ([System Performance Analysis Methodologies (BSD)](https://www.youtube.com/watch?v=ay41Uq1DrvM&t=2127s), 00:35:27)
5. Measure before rewriting for locality, since such rewrites are expensive. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw)) ([PMCs on the Cloud (meetup)](https://www.youtube.com/watch?v=86Wj_-pWcwE))

Expected overhead: PMC counting is nearly free, sampling cost grows with interrupt rate. In VMs `<not supported>` is not zero, so check what the instance exposes. (BPF Performance Tools, ch. 7 Memory, 7.2.3) ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html))

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf stat -a -e cycles,instructions,LLC-loads,LLC-load-misses,dTLB-load-misses,iTLB-load-misses -- sleep 10
perf stat -a --topdown -I 1000 -- sleep 10
perf record -o $D/perf.data -e LLC-load-misses:pp -c 10000 -ag -- sleep 5
perf stat -e cpu-migrations,context-switches -p PID -- sleep 10
perf c2c record -o $D/perf.data -a -- sleep 10
perf c2c report -i $D/perf.data --stdio
rm -r "$D"
```

```sh
# group 1
cat /sys/devices/system/cpu/vulnerabilities/meltdown
cat /sys/kernel/mm/transparent_hugepage/enabled
cat /sys/kernel/mm/transparent_hugepage/defrag
cat /proc/sys/kernel/numa_balancing
grep AnonHugePages /proc/PID/smaps_rollup
numastat
```

Findings and cases:
- A new host ran 3x faster (IPC 1.5 against 0.56, LLC hits 90% against 30%) because co-tenants and 2M context switches/s had thrashed the old host's caches. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=149s), 00:02:29) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=431s), 00:07:11)
- KPTI case: MySQL ran 27% slower with near-identical flame graphs, lower IPC and more TLB-miss cycles; check clock, IPC, stall breakdown, then the change. ([CPU utilization is WRONG](https://www.youtube.com/watch?v=QkcBASKLyeU&t=213s), 00:03:33)
- PCID and huge pages cut KPTI cost and newer CPUs skip KPTI, so re-measure instead of reusing 2018 numbers. ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo&t=2309s), 00:38:29) ([#Linux Performance 2018 - Brendan Gregg - #Percona Live 2018](https://www.youtube.com/watch?v=3jhl0v8MuDg&t=447s), 00:07:27)
- THP: verify real coverage; in one case smaps showed only 4% AnonHugePages after THP was supposedly enabled. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=1106s), 00:18:26) ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1700s), 00:28:20)
- A THP mode change leaves existing mappings alone, so restart the app; never attach gdb to a live process to call prctl. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=1106s), 00:18:26)
- Verify a THP experiment by measuring before and after, confirming huge pages in smaps, and comparing the gain with the TLB stall share. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1608s), 00:26:48)
- THP has caused compaction and khugepaged latency; diagnose with `compact_*` counters in /proc/vmstat. (Systems Performance 2e, ch. 7 Memory, 7.6.2) ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html))
- NUMA: numa_hit should dominate numa_miss. Bind CPUs and memory to one node; a large gain implicates NUMA. (Systems Performance 2e, ch. 7 Memory, 7.5.6) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=2328s), 00:38:48)
- Automatic NUMA balancing has consumed 40% to over half of CPU on some kernels, visible as a hairy kernel flame graph merged from the leaves. (BPF Performance Tools, ch. 14 Kernel, 14.4.11) ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html))
- Memory bus utilization needs uncore PMCs (`uncore_imc`, `perf stat -M`) or vendor tools; core counters cannot show it. (Systems Performance 2e, appendix A USE Method: Linux)
- `perf c2c` finds false sharing. Hot-line accessors at differing offsets hint at false sharing, a shared field at true sharing; confirm in the struct layout, and if no line passes the threshold, record longer or under load (lab check pending). ([Linux perf Examples](https://www.brendangregg.com/perf.html)) ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))

The binding test runs the command under a new placement policy. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=2304s), 00:38:24) (Systems Performance 2e, ch. 7 Memory, 7.6.4)

```sh
# group 3
numactl --cpunodebind=0 --membind=0 CMD
# rollback: run CMD again without numactl
```

### 4.8 Containers, cgroups and VMs

In a container, `free`, `vmstat` and the top header show host values, so read the cgroup files. See environments/containers-cgroups. (BPF Performance Tools, ch. 15 Containers, 15.2.2) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=2261s), 00:37:41)

```sh
# group 1
cat /proc/PID/cgroup
cat /sys/fs/cgroup/CGROUP/memory.current
cat /sys/fs/cgroup/CGROUP/memory.max
cat /sys/fs/cgroup/CGROUP/memory.high
cat /sys/fs/cgroup/CGROUP/memory.events
cat /sys/fs/cgroup/CGROUP/memory.stat
cat /sys/fs/cgroup/CGROUP/memory.pressure
cat /sys/fs/cgroup/CGROUP/memory.swap.current
```

- A tenant can page against its own cap while host scan rates read zero, so each resource control needs its own metric. ([Performance Analysis: new tools and concepts from the cloud 3](https://www.youtube.com/watch?v=KpHATWgSUcQ&t=394s), 00:06:34) ([The USE Method](https://www.brendangregg.com/usemethod.html))
- Reaching `memory.max` with too little reclaimable memory ends in an OOM kill; `memory.high` throttles instead. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- RSS pinned at the cap while VSZ grows means the cap forces reclaim; check memory.events high, memory.stat pgscan/pgsteal, and swap-ins. ([Zone examples](https://www.brendangregg.com/zones.html))
- `memory.current` includes page cache and kernel memory charged to the group, so it is not summed RSS; memory.events counts accumulate, so diff two reads (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- Runtimes sizing heaps from host memory overshoot the limit. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM)) JDK 10+ and 8u191+ detect cgroup limits. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- In VMs a balloon driver can reclaim guest memory and force guest paging (search dmesg for balloon), and guest and host may cache data twice. See environments/cloud-and-vms. (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.3)


```sh
# group 2
docker stats --no-stream
systemd-cgtop -m -n 5
bpftrace -e 'software:major-faults:1 { @[comm, cgroup] = count(); } interval:s:10 { exit(); }'
```

## 5. Overhead guide

Cost is roughly event rate times cost per event, so measure the rate before tracing. ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2685s), 00:44:45) ([Memory Flame Graphs](https://www.brendangregg.com/FlameGraphs/memoryflamegraphs.html))

| Class | Examples | Expected cost |
|---|---|---|
| Counters | /proc, vmstat, sar, PSI, cgroup files, PMC counting | Close to zero ([Linux perf Examples](https://www.brendangregg.com/perf.html)) |
| Rare events | drsnoop, mmapsnoop, brk tracing, infrequent events generally | Negligible (BPF Performance Tools, ch. 7 Memory) ([Working Set Size Estimation](https://www.brendangregg.com/wss.html)) |
| Moderate | fault sampling, ffaults, kmem/kpages, slabratetop, readahead.bt | Grows with fault or allocation rate (BPF Performance Tools, ch. 7 Memory, 7.3.7) (BPF Performance Tools, ch. 14 Kernel) |
| Heavy | malloc uprobes (2x and up), memleak (10x or more), funccount on malloc (over 30% CPU) | Seconds only, PID-filtered, never system-wide (Systems Performance 2e, ch. 7 Memory, 7.5.13) (BPF Performance Tools, ch. 7 Memory, 7.3.2) (BPF Performance Tools, ch. 4 BCC, 4.5) |
| Intrusive | wss.pl (about 10%), idle-page walks (about 5%), valgrind (20-30x), gcore | Lab or approved windows ([Working Set Size Estimation](https://www.brendangregg.com/wss.html)) (Systems Performance 2e, ch. 7 Memory, 7.5.14) |

Under about 1K events/s is negligible, 100K to 1M/s measurable, 10M/s (malloc territory) harmful. ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2685s), 00:44:45) Reduce cost with in-map aggregation, shallow stacks, PID filters and `interval:s:N { exit(); }`. (BPF Performance Tools, appendix A bpftrace One-Liners) (Systems Performance 2e, ch. 7 Memory, 7.5.13)

## 6. Interpreting results

| Observation | Meaning | Next |
|---|---|---|
| Low free, healthy available, big cache | Page cache working | Stop (BPF Performance Tools, ch. 7 Memory, 7.2.2) (Systems Performance 2e, ch. 7 Memory) |
| About 80% used, zero memory saturation | Utilization alone, no saturation | Look at saturation before acting ([K9Toolkit](https://www.brendangregg.com/k9toolkit.html)) |
| si/so steadily non-zero | Real pressure | Rank by RSS, decide leak or sizing (Systems Performance 2e, ch. 7 Memory, 7.5.1) |
| pgscand/s or D-RECLAIMms above zero | Apps stall in reclaim | `drsnoop -T` (Systems Performance 2e, ch. 7 Memory) (BPF Performance Tools, ch. 7 Memory, 7.3.8) |
| %vmeff below 30% | Few freeable pages | Expect latency; check dirty and locked memory (Systems Performance 2e, ch. 7 Memory, 7.5.4) |
| Kernel memory large, processes small | Slab growth or kernel leak | slabtop, kmem stacks, memleak without PID (BPF Performance Tools, ch. 14 Kernel) |
| Summed RSS exceeds RAM | Shared pages counted repeatedly | Use PSS (Systems Performance 2e, ch. 7 Memory) |
| Little outstanding in leak tool, RSS rising | Fragmentation | Allocator policy, arenas, another allocator ([Performance Analysis: new tools and concepts from the cloud 3](https://www.youtube.com/watch?v=KpHATWgSUcQ&t=241s), 00:04:01) |
| Faults persist hours after warmup | Allocator release and refault | Trace madvise ([TensorFlow Library Performance](https://www.brendangregg.com/blog/2022-04-09/tensorflow-library-performance.html)) |
| Disk saturated by swapping or cache churn | Memory pressure, not storage | si/so; cachestat, data size against cache ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2525s), 00:42:05) ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html)) |
| High %CPU, IPC well under 1 | Stall-bound | LLC, TLB, NUMA checks ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html)) |
| Container OOM-killed, host has spare memory | cgroup limit reached | memory.events, memory.max (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| tmpfs `/tmp` holds big files | RAM consumed, paging possible | `df -h /tmp`, Shmem ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=1120s), 00:18:40) |

## 7. Static checks and tuning (only after observation)

Review total RAM and each app's share, allocator, NUMA layout, huge pages configured and used, overcommit, swap, and cgroup or ulimit limits. (Systems Performance 2e, ch. 7 Memory, 7.4.7) Database cache sizing is a frequent big win: too small hurts hits, too large causes paging. (Systems Performance 2e, ch. 7 Memory, 7.4.3)

```sh
# group 1
grep . /proc/sys/vm/swappiness /proc/sys/vm/min_free_kbytes /proc/sys/vm/watermark_scale_factor /proc/sys/vm/overcommit_memory /proc/sys/vm/dirty_ratio /proc/sys/vm/dirty_background_ratio /proc/sys/vm/vfs_cache_pressure /proc/sys/kernel/numa_balancing
df -h /tmp
cat /proc/swaps
```

Knobs (book defaults are for kernel 5.3; confirm locally and change one at a time on a canary):
- Raising `vm.min_free_kbytes` or `vm.watermark_scale_factor` wakes kswapd earlier and avoids direct reclaim for bursty allocators; lowering them risks earlier OOM. (Systems Performance 2e, ch. 7 Memory, 7.6.1) (BPF Performance Tools, ch. 7 Memory, 7.3.8)
- `vm.swappiness=0` has meant swapping only near OOM since 3.5, not swap off, and can raise OOM risk; many use 1. ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=2679s), 00:44:39)
- If writers stall in bursts, compare Dirty and Writeback with the limits and lower `dirty_background_ratio` to flush sooner. ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1740s), 00:29:00) ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html))
- `vm.vfs_cache_pressure=0` stops dentry and inode reclaim and can easily cause OOM. (Systems Performance 2e, ch. 7 Memory, 7.6.1)
- Disable THP, or use `madvise`, only after a measured regression, and `kernel.numa_balancing=0` only when profiles show migration cost. ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1622s), 00:27:02) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1846s), 00:30:46)
- tcmalloc or jemalloc via LD_PRELOAD ease allocator lock contention; `MALLOC_ARENA_MAX` limits glibc arena fragmentation. (Systems Performance 2e, ch. 7 Memory, 7.6.3)


```sh
# group 3
sysctl -w vm.min_free_kbytes=VALUE
sysctl -w vm.watermark_scale_factor=VALUE
sysctl -w vm.swappiness=VALUE
sysctl -w vm.dirty_background_ratio=VALUE
sysctl -w kernel.numa_balancing=0
echo madvise > /sys/kernel/mm/transparent_hugepage/enabled
# rollback: sysctl -w NAME=OLDVALUE for each; echo OLDMODE > /sys/kernel/mm/transparent_hugepage/enabled
```

Many memory settings apply only after a restart or on fresh mappings, so confirm the setting is live before measuring. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1672s), 00:27:52) ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=1106s), 00:18:26)

## 8. Traps

- Reading `free` as headroom instead of available or kbavail; on ZFS the ARC also shows as used. (Systems Performance 2e, ch. 7 Memory) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf))
- Treating scanning or swap-outs as harm; direct reclaim time and swap-ins are the impact metrics. (BPF Performance Tools, ch. 7 Memory, 7.3.10)
- Trusting host-wide metrics or `free` inside containers or under per-tenant caps. ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=2261s), 00:37:41) ([Performance Analysis: new tools and concepts from the cloud 3](https://www.youtube.com/watch?v=KpHATWgSUcQ&t=394s), 00:06:34)
- Calling growth a leak without checking intent or alloc/free balance; memleak lists survivors, not proven leaks. (Systems Performance 2e, ch. 7 Memory, 7.4.6) ([Memory Flame Graphs](https://www.brendangregg.com/FlameGraphs/memoryflamegraphs.html))
- Reading a page-fault stack as the allocation site, when it shows only first touch. ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=1742s), 00:29:02)
- Leaving malloc uprobes or memleak running on busy production services. ([Performance Analysis: new tools and concepts from the cloud 3](https://www.youtube.com/watch?v=KpHATWgSUcQ&t=276s), 00:04:36)
- Trusting kprobe tools (cachestat, readahead.bt, swapin) without validating them on your kernel, or hard-coding libc paths. ([Linux Page Cache Hit Ratio](https://www.brendangregg.com/blog/2014-12-31/linux-page-cache-hit-ratio.html)) (Systems Performance 2e, appendix C bpftrace One-Liners)
- Treating high %CPU as compute without IPC, or buying faster CPUs for stall-bound work. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw)) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=2282s), 00:38:02)
- Copying swappiness, THP or NUMA settings from old posts or other teams. ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=2650s), 00:44:10) ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html))
- Relying on one-second averages that hide sub-second address-space lock stalls. ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=3344s), 00:55:44) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=1248s), 00:20:48)
- Legacy (Solaris): reusing its scan-rate thresholds; on Linux, judge scan, steal and PSI. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Benchmarking right after boot with cold allocator and kernel caches; do a throwaway warmup run. ([Performance Testing the 7000 series, part 2 of 3](https://www.brendangregg.com/blog/2009-04-02/performance-testing-the-7000-series2.html)) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM))

## Conflicts and changes

- IPC thresholds: SP2e and a 2013 talk put stall-bound below about 0.2; 2017 PMC talks split at 1.0; 2016 talks call 0.5 low and 2.0 high; 2018 and 2021 talks use 0.2 and 2.0. This file uses 0.2/2.0 with local calibration. (Systems Performance 2e, appendix A USE Method: Linux) ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw&t=621s), 00:10:21) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c)) ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=1043s), 00:17:23)
- Tracing rates: a 2016 talk calls under 10K/s negligible and over 100K/s measurable; 2017 says about 1K/s negligible, 100K to 1M/s measurable and 10M/s harmful; 2019 says about 100/s negligible, 10M/s measurable. This file uses the newer figures. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=2199s), 00:36:39) ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2685s), 00:44:45) ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2294s), 00:38:14)
- Uprobe speed: the BPF book hoped for 10-100x faster uprobes, which has not broadly happened; a 2022 talk put a hit above 1.2 us, 15x a kprobe, with speedups still to come. Re-measure. (BPF Performance Tools, ch. 7 Memory, 7.1.2) ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=2985s), 00:49:45)
- Malloc tracing cost: a 2012 talk only says keep runs brief; 4x Perl and 33% MySQL (web page, 4.15), 2x or more (SP2e), memleak 10x or more (BPF book). Different workloads, so this file gives the range. ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg)) ([Memory Flame Graphs](https://www.brendangregg.com/FlameGraphs/memoryflamegraphs.html)) (Systems Performance 2e, ch. 7 Memory, 7.5.13) (BPF Performance Tools, ch. 7 Memory, 7.3.2)
- mmap_lock tracepoints: the heat-map page says kernel 5.12, the Visualizations note 5.10; this file names no version. `bpftrace -l` lists three on 6.8. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) The 5.10 and 5.12 versions are untested. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- ftrace hist triggers: the 2018 talk says 4.17, its digest note 4.7; this file states no minimum. ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo))
- NUMA balancing cost: up to 40% (BPF book), about 60% near 3.13 (2017 talks), fixed later (SP2e). This file says measure, not disable by default. (BPF Performance Tools, ch. 14 Kernel, 14.4.11) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1846s), 00:30:46) (Systems Performance 2e, ch. 7 Memory, 7.6.1)
- THP: Netflix used `never` in 2014 and `madvise` in 2017; later talks say re-evaluate and verify coverage, which this file follows. ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)) ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=2350s), 00:39:10)
- swappiness=0: used by Netflix 2014-2017; since 3.5 it swaps only near OOM, many use 1; SP2e gives 0-100 (default 60), with 0 still able to swap when short. This file uses the current meaning. ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1458s), 00:24:18) (Systems Performance 2e, ch. 7 Memory, 7.6)
- Legacy (older procps): `free` in 2013-2016 talks prints `-/+ buffers/cache`; current procps prints `available` (3.14+) instead, which this file uses. ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=645s), 00:10:45) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c))
- Renamed kernel functions: `swap_readpage` became `swap_read_folio`, cachestat and readahead kprobes changed with folios, kmem fields changed in 6.x. This file says list probes first. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Saturation: the 2012 talk reads it as paging or swapping, the BPF book via vmstat, sar and tracing; SP2e and later add PSI (4.20+, also per cgroup). This file uses both. ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc)) (Systems Performance 2e, ch. 7 Memory, 7.5.2)
- Delay accounting is off by default (`kernel.task_delayacct` is 0 on 6.8). (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) The 2012 talks recommended it, so this file adds the enable step; the 5.14 change is untested. ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=737s), 00:12:17) (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- cgroup files: both books describe v1 (memory.limit_in_bytes, memsw, kmem); v2 replaced them and dropped kmem limits. This file uses v2. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.3) (Systems Performance 2e, ch. 7 Memory, 7.6.5)
- Slab allocators: SP2e-era material covers SLAB and SLUB; 6.8 sets only CONFIG_SLUB=y. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) SLAB and SLOB were removed in 6.x (version untested). (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Freed heap: illumos/libumem material keeps freed heap until exit; on Linux glibc can return memory via munmap and `malloc_trim`, and jemalloc and tcmalloc use madvise. This file uses Linux behavior. ([Performance Analysis: new tools and concepts from the cloud 3](https://www.youtube.com/watch?v=KpHATWgSUcQ&t=21s), 00:00:21) (Systems Performance 2e, ch. 7 Memory, 7.3.3)
- WSS tools: the 2018 pages describe clear_refs and idle-page methods; newer notes add DAMON (5.15+) and MGLRU, which changes how active/inactive lists read. ([How To Measure the Working Set Size on Linux](https://www.brendangregg.com/blog/2018-01-17/measure-working-set-size.html)) ([Working Set Size Estimation](https://www.brendangregg.com/wss.html))
- Idle-page counting: the WSS page and the 2018 blog (quoting the kernel doc) count bits still set after the wait as idle; cleared bits are touched, so this file counts those for WSS. ([Working Set Size Estimation](https://www.brendangregg.com/wss.html)) ([How To Measure the Working Set Size on Linux](https://www.brendangregg.com/blog/2018-01-17/measure-working-set-size.html))
- Container-aware JVMs: 2017 talks warn of host-sized heaps. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM)) JDK 10+ and 8u191+ now detect limits. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- madvise one-liner (section 4.3): the reference read the tracepoint field as `args->behavior`. Current bpftrace docs treat tracepoint arguments as the `args` record and access fields with a dot (`args.filename`). The command now uses `args.behavior`, matching the file's other one-liners; group 2 is unchanged. ([TensorFlow Library Performance](https://www.brendangregg.com/blog/2022-04-09/tensorflow-library-performance.html)) ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), docs/language.md)
- Top-down command (section 4.7): the reference ran `perf stat -a --topdown -- sleep 10` without an interval. The current perf topdown doc recommends always using `-I` with `perf stat --topdown`, at intervals of no more than a few seconds, so the metrics keep their precision. `-I 1000` was added; perf-stat lists `-I msecs` as interval printing. Group 2 is unchanged. (BPF Performance Tools, ch. 7 Memory, 7.2.3) ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/topdown.txt) ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-stat.txt)
