# Worked Example: an RCA for a Noisy Neighbour on a Shared Disk

## When to load this file
Load this file when you are about to write an RCA and want to see the template in reporting/templates.md filled in.
It comes from a real run of this skill. The problem was created on purpose on a lab VM (Ubuntu 24.04, kernel 6.8,
8 CPUs, one virtual disk): one tenant's database commits slowed down while another tenant ran an analytics scan.
The numbers below are the ones that run measured. Read it for the shape, not as advice about your system.

The task given was: tenant-a's database commits got several times slower since last week, while its own load did
not change; find out why.

---

```markdown
# Disk queue saturation from tenant-b's random-read scan delays tenant-a's synchronous writes

## Summary
tenant-a's commits slowed because tenant-b-analytics issues about 63,000 random 4 KB reads per second on the
shared disk sda, building a device queue of about 245 requests; tenant-a's synchronous writes and flushes wait
behind it. No I/O isolation is configured between the tenants. Proposed fix: weight or cap tenant-b's I/O.

## Verdict
- Bottleneck: disk I/O on sda (queueing)
- Where: another tenant on the same host
- Culprit: tenant-b-analytics.service (/tenant.slice/tenant-b.slice), four warehouse-scan workers
- Confidence: likely. The pattern fits every measurement, but the confirming test (per-process block I/O
  latency, or pausing tenant-b) was not run.

## Problem statement
tenant-a-db commits several times slower than before, for about a week; tenant-a's own load unchanged. Fixed means
commit latency back at its earlier level. Times: N/A - lab reproduction, no incident timeline.

## Hypotheses
| # | Hypothesis | Prediction if true | Test (command) | Result | Status |
|---|---|---|---|---|---|
| H1 | Another process saturates the shared disk | high queue and utilization on sda; the load comes from another cgroup | iostat -x 1 2; ps -eo pid,comm,cgroup | sda r/s 63,151, aqu-sz 245.65, %util 68.8; warehouse-scan in tenant-b.slice | confirmed |
| H2 | tenant-a is stalled on I/O | io pressure in tenant-a's cgroup; its process in D state | cat tenant-a.slice/io.pressure; top | full avg10 0.77 (tenant-b about 0); python3 in state D | confirmed |
| H3 | Memory pressure | low available memory, swap activity, memory PSI | free -m; vmstat; /proc/pressure/memory | 15.3 GB free, no swap, memory PSI 0 now | refuted |
| H4 | CPU contention | busy CPUs, run-queue growth, CPU PSI full | mpstat; /proc/pressure/cpu | about 72% idle, CPU PSI some under 8%, no full stall | refuted |
| H5 | I/O limits misconfigured | io.max or io.weight set on a tenant | cat tenant.slice/*/io.max io.weight | no such files: no limits, no weights | refuted (and it is part of the cause: nothing isolates the tenants) |

## Causal chain
warehouse-scan (4 workers, tenant-b) -> about 63,000 random 4 KB reads/s, 250 MB/s -> sda queue about 245, %util
69-100 -> tenant-a's writes and flushes wait (w_await 12.9 ms, f_await 14.4 ms against 6.4 ms and 0.52 ms since
boot) -> commits several times slower

## Evidence
- iostat -x, sda: r/s 63,151; rkB/s 252,604; aqu-sz 245.65; %util 68.8; w/s 80; w_await 12.9 ms; f_await 14.4 ms.
  The since-boot line: w_await 6.4 ms, f_await 0.52 ms.
- vmstat: bi about 254,000 KB/s, one task blocked. mpstat: iowait 10-11%, up to 24% on some CPUs.
- PSI: system io full avg10 11.07, avg300 18.68; tenant-a.slice io full avg10 0.77; tenant-b.slice about 0.
- top: the four warehouse-scan processes are the busiest tasks; tenant-a's python3 is in state D.

## Ruled out
- Memory: 15.3 GB free, no swap, memory PSI 0 in the current window.
- CPU: about 72% idle, CPU PSI some under 8%, no full stall; steal 5-6%, too small for a several-fold slowdown.
- Network: TCP retransmit counters 0.

## Not checked
- dmesg (needed more privileges).
- Per-process block I/O latency (biolatency, biosnoop); the tenants' io.stat (io controller not enabled there).
- Whether warehouse-scan is new since last week (assumed from the task).

## Actions
Ranked by the mantras: don't do it, do it but don't do it again, do it less, do it later, do it when nobody is
waiting, do it concurrently, do it more cheaply.
| Kind | Action | Group | Expected effect | Rollback | Owner |
|---|---|---|---|---|---|
| Mitigation | Run the scan off-hours (do it later / when nobody is waiting) | 3 | tenant-a's commits normal during the day | restore the schedule | tenant-b |
| Permanent fix | Enable the io controller on tenant.slice; IOWeight 500 for tenant-a and 50 for tenant-b, or cap tenant-b with IOReadIOPSMax. With scheduler none on sda, weights may need io.cost; a cap works with io.max. | 3 | tenant-a's w_await back near 6 ms | systemctl revert / set-property back | platform |
| Permanent fix | Larger sequential reads and fewer workers in the scan (do it less, more cheaply); or separate disks | 3 | lower queue depth | revert the job's settings | tenant-b |
| Detection | Alert on per-tenant io pressure (full avg10) and on sda aqu-sz | 3 | earlier warning | remove the alert | platform |

## Verification plan
- Before: `umask 077; sh scripts/collect-evidence.sh -d 30 -p <tenant-a PID> > ~/evidence-before.txt` while the
  scan runs.
- Confirm first, with approval: `biolatency-bpfcc -D 10 1` or `biosnoop-bpfcc` for 10 s (group 2), or pause
  tenant-b briefly and watch tenant-a's commit latency.
- Apply the approved fix, then the same collection into `~/evidence-after.txt` with the scan running.
- Compare: `sh scripts/compare-evidence.sh ~/evidence-before.txt ~/evidence-after.txt` (sda await and utilization,
  tenant-a's io pressure), and tenant-a's own commit latency, which is the metric that decides.
```

---

What made this RCA useful:
- **The verdict comes first**, and its confidence is honest: "likely", because the confirming test was not run,
  and the report says which test that is.
- **Refuted hypotheses stay in the table**, with the numbers that refuted them, so nobody re-checks memory and CPU
  tomorrow.
- **The since-boot line of iostat** gave a baseline in the same output: w_await 12.9 ms now against 6.4 ms on
  average since boot.
- **Fixes are ranked and reversible**, each with a group and a rollback, and none was run without approval.

## Conflicts and changes
- Not from Gregg's material: this is an example made with this skill on a lab VM. The methods it applies (USE, the
  scientific method, the mantras) are sourced in their own files.
