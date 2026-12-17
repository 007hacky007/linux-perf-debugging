# Disks and file systems: quick card
Condensed from `references/resources/disk-and-fs.md`. Open a section of the full file only when this card is not enough.

## When it applies
- "The disks are slow", high `%util` or await in iostat, or high iowait, load average or PSI io.
- An app stalls on read, write, fsync, open or stat, and you must decide if storage is to blame at all.
- Rule: apps wait on the file system, not on disks. Start at FS latency; go to the block layer only if the latency is there. A busy disk proves nothing.

## First checks, in order
1. `iostat -xz 1 5` (group 1): any disk I/O at all? None -> look at CPU, memory or network.
2. `vmstat 1 5`, `free -m` (group 1): high `sy` can be cached FS work on CPU; non-zero `si`/`so` means memory pressure (see resources/memory).
3. `df -h`, `df -i` (group 1): past roughly 90% full, allocation slows.
4. `journalctl -k -p err -b`, `cat /sys/block/DEV/device/ioerr_cnt` (group 1): errors before tuning.
5. `cat /sys/fs/cgroup/CGROUP/io.max`, `cat /sys/fs/cgroup/CGROUP/io.stat`, `cat /sys/fs/cgroup/CGROUP/io.pressure` (group 1): imposed limits; a plateau at a round rate suggests a throttle or cloud IOPS cap.
6. `timeout -s INT 10 ext4slower 10`, then `ext4dist -m 10 1` (group 2): nothing over the threshold -> storage is cleared for that app.
7. `biolatency -m -Q 10 1`, `biolatency -m -D 10 1`, `timeout -s INT 10 biosnoop -Q`, `biotop -C 5 2` (group 2): block latency, outliers, who issues I/O.
8. `cachestat 1 10`, `vfsstat 1 10` (group 2): hit ratio; logical vs physical (iostat) rates.
Also group 1: `pidstat -d 1 5`, `cat /proc/pressure/io`, `grep -E 'Dirty|Writeback' /proc/meminfo`.

## How to read them
- iostat: the first report is since boot; use 1 s intervals.
- `r_await` matters most; high `w_await` is usually write-back nobody waits on.
- Sustained `r_await` above about 10 ms under load suggests slow or overloaded disks (cloud: about 50 ms).
- `%util`: queueing starts near 60% on rotational disks; weak signal on SSD, NVMe, RAID, cloud.
- `aqu-sz` above 1 is a hint only. `rareq-sz` 8 KB or less = random I/O. Ignore `svctm`.
- High await + deep queue = workload queueing. High await + queue near 1-2 + normal sizes = slow device.
- `%iowait` is CPU idle, not disk load. Use PSI, `pidstat -d` iodelay or biolatency.
- PSI io: `some` = one task stalled, `full` = all; avg10 well above avg300 = rising.
- `*dist` modes: under about 15 us = page cache; hundreds of us to ms = disk; fsync carries write cost.
- biolatency with vs without `-Q`: a large gap = OS queueing, not a slow device.
- Healthy cache hit ratio sits in the upper 90s; watch absolute misses.
- Inside a container, iostat shows host devices; no matching `pidstat -d` = neighbours.
- Device busy, no process's `pidstat -d` writes add up to it -> the kernel writes on someone's behalf: a loop device worker (`loopN`), the ext4 journal (`jbd2`), writeback flushers, or a `sync`/`dirsync` mount (`findmnt -o TARGET,OPTIONS`) turning each small write into a flush. Blame another writer only once `biotop` or `biosnoop` names it.

## Symptom -> next check
- FS fast, block busy -> write-back, read-ahead or another process; `biotop` only if capacity matters.
- FS slow, block slow and matching -> `biolatency -Q -D`, `biosnoop`, device health.
- FS slow, block normal -> FS locks, CPU, run-queue, throttling: offcputime, runqlat, `io.max` (methods/off-cpu).
- Many small reads, many RM -> metadata: statsnoop, dcstat, perf with rwbs M filter.
- Fast writes, slow fsync -> journal or device commit: ext4dist fsync.
- Read outliers after write bursts -> correlate biosnoop with syncsnoop.
- One disk slow, no errors -> `biolatency -D`, per-disk await.
- 100% busy, near-zero throughput, multi-second I/O -> silently failing disk or controller.
- Slow, disks not busy -> cgroup `io.max` or cloud volume cap.
- kworker at issue -> trace `block_rq_insert` for the real requester.

## What proves it
- Measure FS and block latency over the same interval and compare.
- Bound the gain: FS time as a share of request time; under 5% rules out storage. Count only off-CPU blocked time.
- Off-CPU stacks showing request threads block on I/O (`io_schedule` under `vfs_read`; `fsync -> ext4_sync_file -> jbd2_log_wait_commit`).
- Hypothesis test: run `*slower` at about half the app's outlier size; no matches refute disk.
- Read latency with count: one slow I/O = outlier; many fast I/O = too much work.
- Group 3 changes (scheduler, read_ahead_kb, remount, drop_caches): record current values, ask first, one at a time, with rollback.

## Go deeper
- Reading `iostat -xz 1`: full column table.
- Deciding which layer adds latency: FS vs block table.
- File system layer tools / Block layer tools: tool details and overhead.
- Who issued the I/O: perf block tracepoints, stacks.
- Caches and read-ahead: cachestat, read-ahead, ZFS ARC.
- Interpreting latency distributions: modes, outliers, heat maps.
- Diagnostic patterns: full symptom table.
- Containers, cloud and NFS: throttling, overlayfs, NFS.
- Static checks and tuning: group 3 commands with rollback.
- Benchmark sanity checks: before trusting a disk benchmark.
- Overhead budget and fallbacks: costly tools, no BPF.
