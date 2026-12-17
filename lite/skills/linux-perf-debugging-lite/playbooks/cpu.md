# Playbook: CPU busy

Run `scripts/cpu-check.sh` first (run_skill_script): it prints per-CPU and per-process CPU, each process's wait for a CPU, the busiest process's threads, cgroup throttling, pinning, interrupts and steal, scheduler tunables against their defaults, and a CONFIRM command per suspect. Run its CONFIRM lines as printed; use the steps below only for what its verdict leaves open, and for the fix.

Use when triage flags `cpu-busy` or `steal`, one CPU or one process is near 100%, or %sys is high. High CPU alone is not a fault: tie it to the problem metric, and name the limit (one thread, cores, a hot function, system calls, steal, a quota).

## Read triage first
- Busy is us+sy; `wa` is idle time, `st` is steal. top and pidstat %CPU is summed across CPUs: 417 means about four busy CPUs.
- One CPU at 100% while others idle -> a single hot thread or interrupt; more CPUs will not help.
- %steal steadily above zero -> the fix is outside the guest (host or instance type).
- Busy CPU but no process in pidstat explains it -> short-lived processes (step 3).

## Step 1 (group 1): the consumer's threads and limits
```
P=PID; pidstat -t -u -p $P 1 5 | grep Average | head -n 30; grep ctxt_switches /proc/$P/status; cat /proc/$P/cgroup
```
- One thread near 100% -> single-threaded bottleneck. Many threads busy -> the work itself.
- %system high -> step 3 (system calls). %usr high -> step 2 (profile).
- The process sits in a cgroup with a CPU limit -> also run `scripts/cgroup-stats.sh -p PID`.

## Step 2 (group 2): where the CPU time goes
State overhead first: 99 Hz sampling, low and bounded, 10 s, no file.
```
sudo perf record -F 99 -g -p PID -o - -- sleep 10 | sudo perf report -i - -n --stdio --sort comm,symbol | head -n 60
```
- The top symbols and their sample share are the hot code. Multiply call-graph percentages down the tree for an absolute share.
- Stacks one or two frames deep or `[unknown]` are truncated: quote only comm and top symbol.
- Fallback: `sudo profile-bpfcc -F 49 10`.
- Then measure whether the hot code works or waits (group 2, 5 s, counts only): `sudo perf stat -e cycles,instructions -p PID -- sleep 5`. IPC = instructions / cycles. Above about 1: the CPUs do work, so the fix is less work. Under about 0.5 in a simple loop: they stall on memory. Several threads stalling on one shared object: cache-line contention; if each thread writes its own counter or slot and they sit in one 64-byte line (`nm -S BINARY | grep NAME`, adjacent addresses), that is false sharing. `sudo perf c2c record` shows it directly where the CPU exposes it (often not in a VM).

## Step 3 (group 2): system time and hidden consumers
Run only the one that matches; state overhead first.
```
sudo syscount-bpfcc -P -d 10
sudo timeout 10 execsnoop-bpfcc -t
```
- syscount: which process makes the most system calls; a high rate explains high %sys.
- execsnoop: many short-lived processes that top never shows; name the parent that spawns them.
- %irq or %soft high on one CPU -> `cat /proc/interrupts /proc/softirqs` (interrupts not spread).

## Proof (all needed)
The consumer with its CPU share (per CPU and per process), the hot function or syscall rate with its share, and that the slow work waits on CPU: run-queue delay (vmstat `r` above the CPU count, PSI cpu) or the app itself is the hot thread.

## Rule out (measure each)
- CPU quota: `scripts/cgroup-stats.sh -p PID`, `nr_throttled` not rising.
- Steal: mpstat %steal near 0.
- Short-lived processes: execsnoop shows few.
- Another process with the same kind of work: pidstat shares.

## Fix (group 3, propose only)
- Remove or reduce the work (the hot function, the spawning loop, the extra syscalls); move a batch job later.
- Lower a batch job's priority: `renice -n 19 -p PID`; rollback `renice -n ORIGNICE -p PID`.
- Single hot thread: parallelize or shorten it; more CPUs will not help.
- Verify: pidstat %CPU and the app metric with the same commands.
