# Playbook: run-queue latency (CPU saturation)

Run `scripts/cpu-check.sh` first (run_skill_script): it prints the run queue against the CPU count, how long each process waits for a CPU (schedstat), cgroup throttling and pinning, scheduler tunables (base slice, granularity) against their defaults, and a CONFIRM command per suspect. Run its CONFIRM lines as printed; use the steps below only for what its verdict leaves open, and for the fix.

Use when triage flags `cpu-pressure`, vmstat `r` stays well above the CPU count, or load per CPU is above 1 with CPUs busy. Threads are runnable but wait for a CPU. Load average alone is not proof: on Linux it also counts D-state tasks.

## Step 1 (group 1): who competes, and how long the slow app waits
Field 2 of schedstat is time spent waiting for a CPU, in ns. Read every thread of the slow process twice in one command:
```
P=PID; nproc; for t in /proc/$P/task/*; do echo "${t##*/} $(cat $t/comm) $(cat $t/schedstat)"; done; sleep 10; echo "== after 10 s"; for t in /proc/$P/task/*; do echo "${t##*/} $(cat $t/comm) $(cat $t/schedstat)"; done; sar -q 1 5
```
- Wait share = (field 2 after - field 2 before) / 10,000,000,000 ns. Above about 10% of thread time: CPU contention is a main cause.
- `runq-sz` (sar -q) against the CPU count, not against zero.
- Triage pidstat names the consumers and their %CPU: the competitors. Add up processes of one service (cpu-check's services section): 200 workers at 2% each are a bigger competitor than one process at 150%.
- Context switches far above the work done (vmstat `cs` in the hundreds of thousands, a few % CPU per process): tasks are woken for nothing. Find which service switches (cpu-check names it) and what one of its processes waits on: `sudo timeout 5 strace -c -f -p PID` (calls that mostly fail, such as accept with EAGAIN, mean many waiters woken for one event).

## Step 2 (group 2): run-queue latency distribution
State overhead first: runqlat traces every switch; measurable above about 100k switches/s (check vmstat `cs`); 10 s.
```
sudo runqlat-bpfcc -m 10 1
```
- Healthy: nearly all under 1 ms. A second mode in 16-65 ms = saturation, pinning or share contention. A tail into seconds with idle CPUs = a scheduler problem.
- Fallback if it fails: the schedstat deltas from step 1 and `cat /proc/pressure/cpu`.

## Step 3 (group 1): is a limit or pinning involved
Run `scripts/cgroup-stats.sh -t` (run_skill_script), then in one command:
```
taskset -cp PID; cat /sys/fs/cgroup/CGROUP/cpuset.cpus.effective
```
- Any row in `-t` with `nr_throttled` > 0 for the slow app's cgroup -> switch to `playbooks/cgroup-limits.md`.
- Pinned to fewer CPUs than the work needs -> those CPUs saturate while others idle (compare mpstat per CPU in triage).

## Size it
- Waiting share is about load / CPUs - 1; speedup if removed is 1 / (1 - share). Example: load 85 on 48 CPUs: 85/48 - 1 = 0.77, about 4x.

## Proof (all needed)
The CPU consumers with their shares, plus run-queue latency (runqlat), schedstat wait growth or PSI cpu for the slow app.

## Rule out (measure each)
- CPU quota: `scripts/cgroup-stats.sh -t` shows no throttling for the app's cgroup.
- Steal: mpstat %steal near 0.
- Interrupts: %irq and %soft low on every CPU.
- Pinning: taskset list covers all CPUs.

## Fix (group 3, propose only)
- Remove or reschedule the competing work; lower its priority: `renice -n 19 -p PID`, rollback `renice -n ORIGNICE -p PID`.
- Unpin, or give the app more CPUs. Verify: schedstat wait share and runqlat under 1 ms, the app metric recovers.
