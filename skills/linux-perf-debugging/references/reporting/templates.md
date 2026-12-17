# Report Templates: Triage Note, RCA and Postmortem

## When to load this file
Load this file when the user wants a written record beyond the answer format in SKILL.md: a quick status during an incident (triage note), the full analysis of a cause (RCA), or the review after an incident (postmortem). What each must contain, and why, is in reporting/reports.md (sections 1, 2 and 8). These templates turn that into forms to fill in. The structure of the three report types is adapted from thecsdoctor's skill ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill), MIT). A worked example is in reporting/example-noisy-neighbor.md.

Rules for all three:
- Times are absolute, with the zone: 2026-12-04 14:05 UTC.
- Every number points to the command that produced it. Keep the commands and outputs in an appendix or the ticket.
- Mark a section with nothing to say "N/A - reason", never leave it out.
- Title it by mechanism ("Disk queue saturation from a scan job on the shared volume"), not by symptom ("Database slow").
- Write the summary last.
- Unknown is "unknown", never zero. Unverified claims say so.

## Triage note (5 to 15 minutes in)

```markdown
# Triage: <service or host> - <one-line symptom>, <date time zone>

Verdict so far: bottleneck <resource or "not found yet">; where <app / kernel / hypervisor / other tenant / dependency>;
culprit <name or "unknown">; confidence <suspected / likely / confirmed>.

Problem statement: <what is slow or failing, how it is measured, since when, what changed, who is affected>
Environment: <bare metal / VM / container / pod>, kernel <version>, <CPUs>, <memory>

Checked and normal (exonerated): <resource: the numbers>
Abnormal: <resource: the numbers, and why it matters>
Known unknowns: <what could not be seen, and why>
Mitigation in place or proposed: <change, its group, rollback> or N/A - reason
Next: <the method or measurement, and who runs it>
```

## RCA (root-cause analysis)

```markdown
# <Mechanism> on <system>

## Summary
<Three sentences: what happened to whom, the cause, the fix. Written last.>

## Verdict
- Bottleneck: <resource or subsystem>
- Where: <application / kernel / hypervisor or cloud / another tenant or process / external dependency>
- Culprit: <process, cgroup, pod or device>
- Confidence: <confirmed / likely / suspected>, because <the test that matched its prediction>

## Problem statement
<what, how measured, since when, what changed, who is affected, what "fixed" means>

## Timeline (UTC)
| Time | Event or measurement | Source |
|---|---|---|

## Hypotheses
| # | Hypothesis | Prediction if true | Test (command) | Result | Status |
|---|---|---|---|---|---|
| H1 | | | | | confirmed / refuted / open |

## Causal chain
<culprit> -> <mechanism> -> <resource effect, with numbers> -> <symptom the user saw, with numbers>

## Evidence
<Each finding: the command, the relevant output lines, what they show.>

## Ruled out
<Each alternative: the evidence that excludes it.>

## Not checked
<What could not be seen, and why.>

## Actions
Ranked by the mantras: don't do it, do it but don't do it again, do it less, do it later, do it when nobody is
waiting, do it concurrently, do it more cheaply.
| Kind | Action | Group | Expected effect | Rollback | Owner |
|---|---|---|---|---|---|
| Mitigation | | | | | |
| Permanent fix | | | | | |
| Detection | <the saturation or error metric and alert that would have caught it> | | | | |

## Verification plan
- Before: `umask 077; sh scripts/collect-evidence.sh -d 30 -p <PID> > ~/evidence-before.txt` under the normal workload.
- Apply the approved change.
- After: the same command into `~/evidence-after.txt`, with the same workload and window length.
- Compare: `sh scripts/compare-evidence.sh ~/evidence-before.txt ~/evidence-after.txt`, plus the application's own metric from the
  problem statement. The fix is confirmed only when that metric is back to <target>.
```

The hypothesis table follows the scientific method: each hypothesis makes a prediction, a test checks it, and a refuted hypothesis is recorded, not deleted. (Systems Performance 2e, ch. 2 Methodologies, 2.5.6) The mantra order puts eliminating work first, because removing unnecessary work usually wins far more than tuning. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=2137s), 00:35:37) (Systems Performance 2e, ch. 2 Methodologies, 2.3.4)

## Postmortem

```markdown
# Postmortem: <mechanism> - <date>

## Summary
<Written last: impact, cause, resolution, in three sentences.>

## Impact
<Who and what was affected, for how long, how badly (numbers). What was NOT affected.>

## Detection
<When it started, when it was noticed, by whom or which alert, and the gap between them.>

## Trigger, root cause and contributing factors
- Trigger: <the event that started it>
- Root cause: <the mechanism>
- Contributing: <factors that made it worse or slower to find; mark unverified ones "unverified">

## Investigation log
| Time (UTC) | Command or action | Hypothesis | Result |
|---|---|---|---|

## Resolution
<What was changed, by whom, when; how it was verified (before and after evidence); what was rolled back.>

## Prevention
| Kind | Action | Owner | Due |
|---|---|---|---|
| Prevent | | | |
| Detect | | | |
| Mitigate faster | | | |
| Document | <add to the recent-issues checklist> | | |

## What went well, what did not
<Including the tools or access that were missing, and how long finding the cause took.>
```

Ask in the review what would have found the cause within a week, and add recurring causes to the recent-issues checklist. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=2077s), 00:34:37)

## Conflicts and changes
- The templates are a structure, not Gregg's text. The sections on hypotheses, the mantras and the retrospective question carry his sources above; the triage, RCA and postmortem split is adapted from thecsdoctor's skill.
