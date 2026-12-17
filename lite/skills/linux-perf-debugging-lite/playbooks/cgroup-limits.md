# Playbook: container or cgroup limits

Run `scripts/proc-check.sh PID` first (run_skill_script): for the slow process it reads its cgroup's and the parents' cpu.max and throttling, memory, pids and io.max limits with their counters, and prints a CONFIRM command per suspect (`scripts/cpu-check.sh` and `scripts/mem-check.sh` list every throttled or full cgroup on the host). Run its CONFIRM lines as printed; use the steps below only for what its verdict leaves open, and for the fix.

Use when a container, service or cgroup is slow, stalls or is killed while the host has spare CPU or memory. Inside a container, uptime, top's header, mpstat, vmstat, free and iostat show the host; quote the cgroup files instead. Usage exactly at the cap proves nothing: show the counters rising.

## Step 1 (group 1): find limited cgroups
Run `scripts/cgroup-stats.sh -t` (run_skill_script): cgroups that were CPU-throttled or OOM-killed. Then `scripts/cgroup-stats.sh -p PID` for the slow process: cpu.max, cpu.stat, memory.max, memory.current, memory.events, io.max, pids.max and the pressure files.

## Step 2 (group 1): CPU throttle deltas
```
G=/sys/fs/cgroup$(sed -n 's/^0:://p' /proc/PID/cgroup); echo "== $G"; cat $G/cpu.max $G/../cpu.max; stat -c %i $G; cat $G/cpu.stat; sleep 10; cat $G/cpu.stat; stat -c %i $G; cat $G/cpu.pressure
```
Derive, writing each formula:
- Throttled periods = delta `nr_throttled` / delta `nr_periods` (how often the quota was hit).
- Throttled time per second = delta `throttled_usec` / 10 s. Average stall per event = delta `throttled_usec` / delta `nr_throttled`.
- CPUs used = delta `usage_usec` / 1,000,000 / 10 s; compare with quota / period from cpu.max (`200000 100000` = 2 CPUs).
- Inode changed between reads -> the container restarted: discard the deltas.
- Leaf not throttled but threads wait -> read cpu.max and memory.max of every parent.

## Step 3 (group 1): other limits, as rates
```
G=/sys/fs/cgroup$(sed -n 's/^0:://p' /proc/PID/cgroup); cat $G/memory.events $G/io.stat; sleep 10; echo "== after 10 s"; cat $G/memory.events $G/io.stat; cat $G/memory.max $G/memory.current $G/io.max $G/pids.max $G/pids.current
```
- `memory.events` `oom_kill` or `max` rising -> memory.max binds; `high` rising -> memory.high throttles.
- io.stat bytes growing at exactly the io.max rate (a round number) -> I/O throttle.
- pids.current at pids.max -> fork failures.

## Step 4 (group 2): does the throttle delay the task
State overhead first: hooks every wakeup and switch, can pass 10% on busy hosts, 10 s.
```
sudo runqlat-bpfcc --pidnss -m 10 1
```
- Idle host: low microseconds. A mode near 8-65 ms for the container's namespace = it waits for CPU.
- Fallback: `cpu.pressure` from step 2 and nonvoluntary_ctxt_switches in `grep ctxt_switches /proc/PID/status` read twice.

## A frozen cgroup (the service stops for seconds, then goes on)
- `cgroup.events` shows `frozen 1` while the stall lasts: the cgroup freezer stopped every process in it (`docker pause`, `systemctl freeze`, a backup, snapshot or checkpoint job writing `cgroup.freeze`). The processes look asleep and use nothing; their sockets stay open, so clients wait instead of failing. proc-check and intermittent-check report it.
```
G=/sys/fs/cgroup$(sed -n 's/^0:://p' /proc/PID/cgroup); for i in $(seq 40); do echo "$(date +%T) $(grep frozen $G/cgroup.events)"; sleep 1; done | uniq -c -f 1
```
- Who freezes it: `sudo docker events --since 120s --until 0s | grep -E ' (un)?pause '`, the journal of backup or snapshot units at the frozen seconds (`journalctl --since -3min | grep -iE 'backup|snapshot|pause|freez'`), and the job's script.
- Proof: frozen seconds that match the slow requests, and the job that pauses and resumes around its work. Fix (propose): the job snapshots or copies first and compresses outside the pause, or does not pause at all; verify with the service's log over two periods.

## Its own priority, not the neighbour
- A service that alone suffers beside a neighbour that hurts nobody else: read its own settings before blaming the neighbour: `ps -o pid,ni,cls,unit,comm -p PID; ionice -p PID; systemctl show UNIT -p Nice -p CPUWeight -p IOWeight -p IOSchedulingClass -p CPUQuotaPerSecUSec -p AllowedCPUs`. An idle I/O class: `playbooks/disk.md`. A CPU quota or a low weight: steps 2 and 4.

## Proof (all needed)
The configured limit as read, its counters rising across two reads (with the derived rates), and pressure or run-queue data showing the stall delays the task, next to the problem metric.

## Rule out (measure each)
- Host saturation: triage CPU busy and host PSI.
- A parent limit versus the leaf: both cpu.max values.
- The other limits of the same cgroup: memory.events, io.stat, pids from step 3.
- Noisy neighbour: other cgroups in `cgroup-stats.sh -t` and triage pidstat.

## Fix (group 3, propose only)
- Raise the limit: save `cpu.max` first, then `echo "max 100000" > /sys/fs/cgroup/CGROUP/cpu.max` (or a larger quota); rollback `echo "OLDQUOTA OLDPERIOD" > /sys/fs/cgroup/CGROUP/cpu.max`. Same pattern for memory.max and io.max.
- Or reduce the work inside the cgroup.
- Verify: `nr_throttled` stops rising, cpu.pressure falls, the app metric recovers.
