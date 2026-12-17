# Problem statement: quick card

Condensed from `references/methods/problem-statement.md`. Open a section of the full file only when this card is not enough.

## When it applies
- A new issue arrives ("slow", "suddenly worse", "CPU is high", "disks are slow", "drops packets", "memory leak"), before you log in or run any tool.
- The reporter brings their own diagnosis, a war room has no owner, or the symptom is a metric (IOPS, utilization) instead of latency or run time.

## Steps, in order
1. Frame the incident: start time, impact (business metric, %), scope (regions, client types), a second signal, external factors. Prove it is real, find the owning layer, then dig. Begin at the customer.
   - Collected output or a bundle in the request: analyze it first. Service or host unclear: ask one short question and wait. Production host: agree a window before anything beyond read-only checks.
2. Ask the six questions and write the replies into the ticket:
   - Q1 What evidence shows there is a performance problem?
   - Q2 Did this system ever perform well?
   - Q3 What changed recently in software, hardware or load?
   - Q4 Can the problem be stated as latency or run time?
   - Q5 Are other people or applications affected, or just the reporter?
   - Q6 What is the environment: software, hardware, versions, configuration, topology? (Add container or VM CPU and memory limits.)
3. Run the read-only checks below to back Q1, Q2 and Q6. For Q3 read package history, deploy logs, config diffs and the change log.
4. Set a measurable goal before looking at metrics: lower latency or lower cost, with a target. Say which latency (connection or request). No target: ask the owner; if none, note the gap and give a before and after comparison.
5. Quantify and rank: express each issue as a share of operation time. Removing X of T gives at most T/(T-X). Fix the biggest first. Count only time the request waits on.
6. Turn the statement into a measurement: use the quoted latency, slightly lowered, as a tracing threshold.

## Read-only checks that back the answers
Group 1:
- `uptime` - Q1, timing: 15-min load far above 1-min means the event has passed.
- `vmstat 1 5` - Q2: first line is since boot; same as live lines means long-standing, not a regression.
- `iostat -xz 1 3` - Q2: first report is since boot, compare with later intervals.
- `uname -a`, `cat /proc/cmdline`, `lscpu` - Q6: kernel, boot parameters, CPU model; old versions with known fixed bugs.
- `lsblk -d -o NAME,ROTA,MODEL` - Q6: ROTA=1 rotational, 0 SSD. Reporters often get this wrong.
- `df -h` - Q6: environment.
- `journalctl -k -n 100` - Q3, Q6: kernel warnings or errors near the start time.

Group 2, negligible overhead, capped at 10 s, to map a process name to PIDs:
- `timeout 10 pgrep -ax NAME`
- `timeout 10 ps -C NAME -o pid,cmd`

Group 2, BCC tools, low overhead that rises with event rate, each stops after 10 s (Step 6):
- `timeout 10 tcpconnlat 3000` - only TCP connects slower than 3000 ms.
- `timeout 10 ext4slower 100` - only ext4 operations slower than 100 ms.
- `timeout 10 xfsslower 100` - same for xfs.

## Reading the answers -> next step
- "Suddenly slow" but live vmstat/iostat match since-boot -> never good; treat as capacity or design, go to static tuning.
- Metric only ("CPU is high", "1000 IOPS") -> not a problem statement yet; ask for user latency or errors, baseline, read/write split, I/O sizes.
- High load average or one error line -> an observation to test, not a cause.
- Many unrelated apps slow together -> check shared network, Wi-Fi, DNS, shared storage first.
- Q3 points to load (DDoS, new users) -> fix the load, not the system.
- Q3 points to a deploy or image update -> match the change log, weigh a rollback; test even "impossible" claims with data.
- Reporter blames network or disks -> treat it as a hypothesis; run a quick USE pass across all resources first.
- "Memory leak" -> decide: true leak, app or runtime retention, or allocator retention; check those before mature OS code.
- Asked for hotspots or PMCs at once -> get a quantified user-facing problem first.
- Load gone when you log in, or bad instance gone -> keep the frame, run static checks; capture live or reproduce if you can.

## Done when
- A real issue of this size affects these systems.
- It is not just config.
- It is not just load.
- The ticket keeps apart what the reporter saw, what you measured and what you conclude, with window and interval next to every number.
- Hand off: start time, impact, scope, Q1-Q6 answers, measurements, hypotheses to confirm or reject, next method (`methods/workload-characterization` or `methods/use`; `methods/static-tuning` for never-good or config cases).

## Go deeper
- Step 1: Frame the incident (first minutes) - incident framing details and agent rules before touching a host.
- When the reported symptom is a metric, not a latency - IOPS, CPU or load reports.
- Extra questions when a component is already blamed - "slow disks", "memory leak", good vs bad cases.
- Step 4: Set a measurable goal - example targets and Apdex.
- Step 6: Turn the statement into a measurement - testing "it must be the disks".
- Traps - before you start measuring.
- Field cases - worked examples of wrong blame.
- Exit criteria and handoff - the full ticket template.
