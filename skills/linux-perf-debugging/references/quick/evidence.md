# Evidence and proof: quick card

Condensed from `references/methods/evidence.md`. Open a section of the full file only when this card is not enough.

## When it applies
- You found a likely cause ("throttling", "the disk is slow", "D state", "a lock", "this function is hot", "memory pressure") and are about to write the answer.
- The problem comes and goes, or a tool failed or was refused and you must decide what still counts as proof.

## Steps, in order
1. Narrow to a few leads. Confirm each decisive number with a short targeted command and keep its output.
2. Collect the minimum proof set for the verdict (not proof alone in brackets):
   - CPU throttling: the limit, `nr_throttled` and `throttled_usec` rising across two reads, run-queue or `cpu.pressure` data (usage exactly at the cap).
   - CPU saturation: consumers with shares, plus run-queue latency or PSI cpu (load average).
   - D state: the tasks, their wait point, the device and layers under it, the state of each, kernel log (high load, idle CPUs).
   - Slow writes: per-device latency and util, the writer and its share, sync pattern, any I/O limit next to the rate (`%util` near 100%).
   - Lock: holder, waiters, wait and hold times, share of request time (futex totals from idle workers).
   - Code CPU cost: hot function and sample share, complete stacks, line when code is at fault (call counts).
   - Memory pressure: reclaim or swap rates, PSI memory, limit next to usage, app-visible stall (low "free").
3. Read counters twice and use the delta. Skip the first line of vmstat, iostat, pidstat (since boot).
4. Show the app blocks on the resource; busy is not enough. Cross-check with an independent counter or second tool. Prefer distributions to averages.
5. State the cause as a share of user-visible time, and say why demand grew.
6. Comes and goes: measure it from the service's own log (count, median, max, when), watch the suspect with timestamped group 1 counters over a full period, repeat short traces at spike times. Proof needs timing and location.
7. Tool fails: ask the operator to run it, then a bpftrace one-liner, then perf or Ftrace, then /proc and /sys sampling. Record what you could not check.

## Commands
Group 1:
- `cat /sys/fs/cgroup/CGROUP/cpu.max`, then `cat /sys/fs/cgroup/CGROUP/cpu.stat` and `stat -c %i /sys/fs/cgroup/CGROUP`, `sleep 10`, both again - throttle deltas.
- `cat /proc/PID/schedstat`, `sleep 10`, again - field 2 is run-queue wait in ns.
- `cat /sys/block/DEV/stat /sys/block/DEV/inflight; sleep 5; cat /sys/block/DEV/stat /sys/block/DEV/inflight` - slow or stuck.
- `grep . /sys/block/dm-*/dm/name /sys/block/dm-*/dm/suspended` - 1 means suspended.
- `iostat -xzt 1 60`, `pidstat -h -u -d -w 1 60` - intermittent; foreground, repeat to cover the period.
Group 2, each bounded to 10 s:
- `ps -eLo state,pid,tid,wchan:32,comm` - D tasks; take several snapshots.
- `runqlat --pidnss -m 10 1` - hooks every switch, can pass 10% on busy hosts.
- `offcputime -K --state 2 -p PID 10` - wait point; cost tracks switch rate.
- `timeout 10 ext4slower 10` - does the app wait on the FS.
- `perf lock contention -a -b -- sleep 10` - lock waits.
- `perf record -F 99 -a -g -o - -- sleep 10 | perf report -i - -n --stdio --sort comm,symbol` - code cost, no file.
- `timeout 10 drsnoop -T` - direct reclaim stalls.
Group 3, owner's agreement, save `cpu.max` first:
- `echo "max 100000" > /sys/fs/cgroup/CGROUP/cpu.max` - lift the cap, watch usage. Rollback: `echo "OLDQUOTA OLDPERIOD" > /sys/fs/cgroup/CGROUP/cpu.max`.

## Reading the results -> next step
- Delta `nr_throttled`/`nr_periods` -> how often the quota was hit, not CPU time lost; never report `throttled_usec` as a share of wall time.
- Leaf not throttled, threads wait -> read `cpu.max` and `memory.max` on every ancestor in `/proc/PID/cgroup`.
- Cgroup dir inode changed between reads -> container recreated; discard the deltas.
- Throttle flat, involuntary switches climb -> check host idle CPU, cpuset CPUs at 100%, other tenants idle.
- Tasks wait but the device completes no I/O -> a layer holds it: suspended dm, NFS "not responding", multipath without a path, frozen FS, failed md.
- Kernel stack of a D-state thread -> layer (`wchan` reads `-` without root; `sudo cat /proc/PID/task/TID/stack`): `percpu_rwsem_wait` above `vfs_write` = frozen FS (fsfreeze, a snapshot or backup tool; thaw is `fsfreeze -u MOUNT`); `rpc_`/`nfs_` = NFS server; `jbd2_*` = ext4 journal; `blk_io_schedule`/`rq_qos_wait` = the device or io.max.
- A layer is held by someone: name the process or job that holds it (`ps -eo pid,etimes,args --sort=-etimes | tail`, its unit, its log) and what it is doing, not only the layer.
- Stack in `rwsem_down_read_failed`, `mutex_lock` or `down()` -> kernel lock wait, not disk.
- High `w_await`, FS latency low -> not the pain; look at `r_await` behind flushes.
- `io.stat` rate flat at the `io.max` value (round number) -> I/O throttling.
- BPF tool prints nothing -> count the event with `perf stat`; zero from both means not firing.
- Change "made no difference" -> read back the live value; it may never have applied.

## Done when
- Verdict block filled: VERDICT with share of user-visible time, CAUSAL CHAIN (one why per link, evidence each), EVIDENCE verbatim with command, interval, time and units, DERIVED, CROSS-CHECK, HYPOTHESES REJECTED, CONTRIBUTING FACTORS, NOT CHECKED, TEST ARTIFACTS.
- Each finding labelled observed, supported or confirmed.
- Incomplete evidence: say what is proven and suspected, and the single cheapest next measurement.

## Go deeper
- Rules of evidence (apply to every verdict) - all 14 rules, units to quote.
- Minimum proof set per verdict - commands and readings per verdict.
- Intermittent problems - lining up logs with samples.
- When a tool fails or is denied - failure table, /proc fallbacks.
- Validate the instrument before quoting it - calibrating tools.
- Traps - attribution and summing errors.
- Reporting the evidence - the full verdict template.
