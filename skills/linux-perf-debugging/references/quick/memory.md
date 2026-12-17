# Memory: quick card
Condensed from `references/resources/memory.md`. Open a section of the full file only when this card is not enough.

## When it applies
- OOM kills, swapping, low-free-memory alerts, RSS that keeps rising, or a container killed at its limit.
- Latency spikes with kswapd or direct reclaim, or disk reads rising without extra work (page cache too small).
- High %CPU that may really be memory stalls; huge pages, NUMA or RAM sizing.

## First checks, in order
Do a broad pass before following the reporter's theory.
1. `journalctl -k --no-pager -g 'out of memory|killed process'`, `dmesg -T --level=err,warn` (group 1): OOM kills, which often name the culprit.
2. `free -mw` (group 1): judge headroom by `available`, not `free`.
3. `vmstat -SM 1 5`, `cat /proc/swaps` (group 1): swap configured and moving? Non-zero si/so is swapping. Skip the first line.
4. `sar -B 1 5`, `cat /proc/pressure/memory` (group 1): pgscank/s, pgscand/s, %vmeff; PSI stall time.
5. `ps -eo pid,pmem,vsz,rss,maj_flt,min_flt,comm --sort=-rss`, `pidstat -r 1 5` (group 1): rank by RSS; minor-fault rate is growth, major-fault rate is page-ins.
6. In a container (group 1): `cat /sys/fs/cgroup/CGROUP/memory.events`, `memory.current`, `memory.max`, `memory.pressure`. Host-wide tools mislead.
7. `timeout 10 drsnoop -T` (group 2, rare events, negligible): each direct reclaim with process and latency.
8. No swapping, scanning, pressure or OOM: capacity is probably fine. Move on, but measure IPC before calling the work CPU-bound.
Also group 1: `sar -W 1 5`, `slabtop -o -s c`, `cat /proc/sys/vm/overcommit_memory`.

## How to read them
- Little free next to big buff/cache = page cache working. On ZFS the ARC shows as used.
- so above 0 with si at 0 is usually cold pages leaving. Swap used is space, not activity.
- si/so held 30 s or more: WSS exceeds RAM. Scanning or kswapd wakeups without swapping: WSS close to RAM.
- pgscank/s sustained beyond about 10 s = pressure. Any sustained pgscand/s = apps block in direct reclaim.
- %vmeff near 100% is healthy; under about 30% reclaim struggles.
- PSI avg10 well above avg300 = pressure building; any `full` = system-wide stalls.
- Impact = direct reclaim time and swap-ins. Scanning or swap-outs alone may harm nothing.
- Summed RSS over-counts shared pages: use PSS. RSS is not WSS.
- `memory.current` includes page cache and kernel memory. Diff two reads of `memory.events`. `memory.max` with too little reclaimable ends in OOM kill; `memory.high` throttles.
- Cache hit ratio: high 90s when well cached. Watch misses/s; misses x 4 KiB ~ disk read bytes.
- IPC under about 0.2 = stall-bound. LLC hit ratio near 99% is the aim, 77% is poor.
- malloc uprobes (2x and up) and memleak (10x or more): seconds only, PID-filtered, never system-wide.

## Symptom -> next check
- si/so steadily non-zero -> rank by RSS, decide leak or sizing.
- pgscand/s or D-RECLAIMms above zero -> `timeout 10 drsnoop -T`.
- Container OOM-killed, host has spare memory -> `memory.events`, `memory.max`.
- Kernel memory large, processes small -> slabtop, kmem stacks, memleak without PID.
- RSS rising, little outstanding in leak tool -> fragmentation: allocator policy, arenas.
- Faults persist hours after warmup -> trace madvise.
- Disk saturated by swapping or cache churn -> memory, not storage: si/so, `cachestat 1 10`.
- High %CPU, IPC well under 1 -> LLC, TLB, NUMA checks.
- tmpfs `/tmp` holds big files -> `df -h /tmp`, Shmem.
- Sub-second stalls in mmap/munmap -> address-space lock: `offcputime -p PID 10`, `mmap_lock` tracepoints.

## What proves it
- An OOM kill proves only that memory ran out, not which allocations or a leak.
- Growth: confirm the trend over time and whether it is intended. memleak lists survivors, not proven leaks. A page-fault stack is first touch, not the allocation site.
- Unequal alloc/free totals suggest a leak; equal totals with a growing heap suggest fragmentation. Change one mechanism and confirm growth stops.
- Paging blamed: confirm queries block on swap reads (`do_swap_page` in off-CPU kernel stacks). Anonymous paging over about 10% of thread time: fix it first.
- Group 3: record current values, one change at a time on a canary, with rollback (e.g. `sysctl -w vm.swappiness=VALUE`, rollback `sysctl -w NAME=OLDVALUE`). Confirm the setting is live; many apply only after restart.

## Go deeper
- 1. Check first (about 2 minutes) - full group 1 command list.
- 2. USE checklist for memory - ECC errors, cgroup USE.
- 3. Reading the counters - counter table, reclaim order.
- 4. Go deeper - reclaim impact, OOM, leaks, kernel memory, page cache, WSS, stalls, containers.
- 5. Overhead guide - cost classes before tracing.
- 6. Interpreting results - full symptom table.
- 7. Static checks and tuning (only after observation) - knobs with rollback.
- 8. Traps - common misreadings.
- Conflicts and changes - thresholds and kernel changes.
