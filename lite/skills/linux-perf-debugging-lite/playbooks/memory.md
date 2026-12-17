# Playbook: memory pressure, swapping, OOM

Run `scripts/mem-check.sh` first (run_skill_script): it prints available memory, swap, reclaim and major-fault rates, OOM kills, every cgroup's memory.current against memory.max and its events, and the biggest and fastest-growing processes, and a CONFIRM command per suspect. Run its CONFIRM lines as printed; use the steps below only for what its verdict leaves open, and for the fix.

Use when triage flags `swapping` or `memory-pressure`, the kernel log shows an OOM kill, or available memory is near zero. Low "free" with plenty "available" is the page cache working, not a problem. Latency bursts with plenty of memory, while threads wait briefly in D state under mmap, munmap or page faults, are the memory-map lock: see `playbooks/threads-and-locks.md` (Memory-map lock).

## Step 1 (group 1): kills, headroom, top consumers
```
echo "== OOM"; journalctl -k --no-pager -g 'out of memory|killed process' | tail -n 20; echo "== free"; free -mw; echo "== swaps"; cat /proc/swaps; echo "== psi"; cat /proc/pressure/memory; echo "== top rss"; ps -eo pid,pmem,vsz,rss,maj_flt,min_flt,comm --sort=-rss | head -n 12
```
- An OOM kill line names the victim; it proves memory ran out, not which process grew.
- Judge headroom by `available`. PSI avg10 well above avg300 = pressure building; any `full` = all tasks stalled.

## Step 2 (group 1): reclaim and growth
```
sar -B 1 5; pidstat -r -p PID 1 5
```
- `pgscank/s` sustained beyond about 10 s = pressure. Any sustained `pgscand/s` = applications block in direct reclaim. `%vmeff` under about 30% = reclaim struggles.
- si/so (triage vmstat) held 30 s or more = the working set exceeds RAM. so above 0 with si 0 is usually cold pages leaving.
- RSS rising across samples, high `minflt/s` = growth; `majflt/s` = page-ins.

## Step 3 (group 1): a container or service limit
Run `scripts/cgroup-stats.sh -p PID` (run_skill_script).
- `memory.current` near `memory.max` -> the cgroup is at its limit while the host may have free RAM. `memory.events` `oom_kill` or `max` rising -> the limit kills or blocks it; `high` rising -> memory.high throttles it.
- Read `memory.events` twice to get rates (one command: `cat F; sleep 10; cat F`).

## Step 4 (group 2): application-visible stalls
State overhead first: drsnoop traces direct reclaim events, usually a low rate, 10 s.
```
sudo timeout 10 drsnoop-bpfcc -T
```
- Each line is a process stalled in direct reclaim, with its latency: the impact on the app.
- Fallback if it fails: `pgscand/s` from step 2 and the app's `majflt/s`.

## Proof (all needed)
Reclaim or swap rates, PSI memory, the limit next to usage, and an application-visible stall (direct reclaim, swap-ins, major faults, or the OOM kill of the app). Name the consumer and say whether it grows (leak) or is simply too big (sizing).

## Rule out (measure each)
- Page cache only: `available` high, no scanning.
- Host versus cgroup limit: host `available` against `memory.max`.
- Disk: a disk busy from swap or cache churn is memory, not storage (si/so with the disk load).
- Leak versus sizing: RSS trend across two samples.

## Fix (group 3, propose only)
- Fix or cap the growing consumer; move the memory-hungry job elsewhere or later.
- Raise the cgroup limit: save `memory.max`, then write the new value; rollback by writing the old value back.
- `sysctl -w vm.swappiness=VALUE`; rollback `sysctl -w vm.swappiness=OLDVALUE`.
- Verify: si/so 0, `pgscand/s` 0, PSI memory near 0, no new OOM kill, the app metric recovers.
