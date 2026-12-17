# Playbook: intermittent stalls

Run `scripts/intermittent-check.sh 60` first (run_skill_script): it samples once a second and prints the seconds that stood out, what ran then, whether they repeat, and a CONFIRM command for the lead. Run its CONFIRM lines as printed; use the steps below only for what its verdict leaves open, and for the fix.

Use when the problem comes and goes and the 30 s triage caught nothing. Proof needs both timing (bad moments coincide with a resource spike) and location (the spike belongs to one process, cgroup or device). Averages hide multi-second stalls.

## Step 1: measure the symptom from the service's own log
Read the log or metric the task names. Extract the bad events: count, median, maximum, and the times of the worst. Note the period if they repeat (every N seconds or minutes).

## Step 2 (group 1): timestamped pressure across a full period
60 s in the foreground; give the tool a timeout above 60 s.
```
for i in $(seq 60); do echo "$(date +%T) $(head -1 /proc/pressure/io) $(head -1 /proc/pressure/cpu) $(head -1 /proc/pressure/memory)"; sleep 1; done
```
- A jump in one resource's `some avg10` at the stall times names the resource. Nothing moves -> the stall is inside the app (`playbooks/threads-and-locks.md`), or something stops the service from outside: a frozen cgroup (intermittent-check lists them; `playbooks/cgroup-limits.md`) or a job that runs at the same period. Read the whole journal at one stall, not only the service's: `journalctl --no-pager -q -S HH:MM:SS -U HH:MM:SS | cut -c1-200 | tail -n 30`.
- Longer period: repeat once per period; do not leave anything running in the background.

## Step 3 (group 1): who is active at the spike
Run the counter that matches the resource from step 2, timed to cover a spike:
```
iostat -xzt 1 30
pidstat -h -u -d -w 1 30 | head -n 200
```
- A process or device whose activity rises exactly at the spike times is the suspect. A process that appears only at those times (a cron job, a backup, a script) is the lead: inspect it (`ps -o pid,etimes,args -p PID`, `cat /proc/PID/cgroup`).
- For a cgroup: `for i in $(seq 60); do echo "$(date +%T) $(tr '\n' ' ' < /sys/fs/cgroup/CGROUP/cpu.stat)"; sleep 1; done`.

## Step 4 (group 2): catch the burst source
State overhead first; each 10 s or less, run at a spike time, repeat only if the spike was missed.
```
sudo timeout 10 execsnoop-bpfcc -t
sudo timeout 10 perf record -F 49 -a -g -o - -- sleep 8 | sudo perf report -i - --stdio --sort comm,symbol | head -n 60
```
- execsnoop: short-lived processes started at the spike (name their parent).
- perf: what runs on CPU during the spike.

## Proof (all needed)
The stall times from the service's log, a resource spike at the same times, and the process, cgroup or device that owns the spike, with numbers.

## Rule out (measure each)
- The other resources: their pressure lines stay flat at the stall times.
- Other processes: pidstat shows no other activity change at the spike.
- A failed reproduction does not refute the original observation.

## Fix (group 3, propose only)
- Move the burst source off the hot path (do it later, spread it out, lower its priority: `renice -n 19 -p PID`, rollback `renice -n ORIGNICE -p PID`).
- Verify: the service's log shows no stalls over at least two periods.
