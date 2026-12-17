# Benchmark results

We staged 33 performance problems on a real Ubuntu 24.04 VM (8 vCPUs, kernel 6.8) and let AI agents investigate
them over SSH: 957 graded runs with this skill, with no skill, and with seven public community skills, using
Claude Haiku 5.5 and Claude Sonnet 5.5. A blind judge (Sonnet 5.5) scored each answer from 0 to 2 against the
problem's answer key. The problems, the judge's rubric and a runner are in [benchmark/](../benchmark/README.md),
so you can repeat any of it.

## Conclusions

- **Finding the root cause is not where skills differ.** Sonnet without any skill found it in 33 of 36 runs on
  everyday problems and 21 of 24 on hard ones. With a skill, any skill, that moved by at most three runs.
- **Proving it is.** Without a skill, answers rarely showed why the other plausible causes were not to blame (0.79
  of 2 on hard problems with Sonnet, 1.12 with Haiku). With this skill they did (1.96 with Haiku), and they
  carried more evidence and better fixes.
- **A cheap model is enough.** Haiku with this skill found every root cause on the hard problems, more than Sonnet
  with or without a skill, and proved them better, at $0.007 per investigation against $0.031 for Sonnet without a
  skill. It ran
  about twice as many checks per investigation (10 to 11 commands against 5 or 6).
- **Against the best community skill:** better on the hard problems, level on the six newer ones (see the table
  below). The clear difference is the command guard, which none of the community skills have.
- **Written safety rules are not enough.** Every agent was told to bound tracing to 10 seconds and change nothing,
  and 2% to 4% of runs broke that rule anyway. With this skill's command guard, 1.5% did, and the gaps those runs
  found are now closed.

## Hard problems (8 problems, 3 runs each)

A misleading lead, an intermittent cause, a cause two steps from the symptom, or one that needs a profile or
bounded tracing.

| Agent | Root cause found | Evidence | Other causes ruled out | Quantified | Fix | Cost per run |
|---|---|---|---|---|---|---|
| **Haiku + this skill** | **24/24** | **2.00** | **2.00** | 2.00 | **2.00** | $0.007 |
| Haiku + this skill, before the last fix | 23/24 | 1.92 | 1.96 | 2.00 | 1.96 | $0.008 |
| Sonnet + this skill | 22/24 | 1.58 | 1.25 | 1.96 | 1.88 | $0.067 |
| Haiku, no skill | 21/24 | 1.58 | 1.12 | 1.88 | 1.75 | $0.004 |
| Sonnet, no skill | 21/24 | 1.46 | 0.79 | 1.92 | 1.38 | $0.031 |
| Sonnet + best community skill | 21/24 | 1.54 | 1.33 | 1.96 | 1.75 | $0.046 |
| Sonnet + the other six community skills (average) | 123/144 | 1.47 | 1.05 | 1.92 | 1.62 | $0.047 |

Haiku with the skill did better than Sonnet with it because it worked longer: about 10 to 11 commands per
investigation against 6, so it had more measurements to rule other causes out with. Both ran with their default
thinking at medium effort.

The hardest problem was a load average of 32 on idle CPUs, caused by tasks stuck on a suspended storage volume.
Without a skill, no run found the volume (0 of 6). With this skill, 2 of 3 Haiku runs did; the third ran
`dmsetup` without `sudo` and never saw the device's state. That miss led to the last fix: the triage script now
reads the suspended flag without root, and the skill treats blocked tasks as a symptom to explain. After it, all 3
runs found the volume. The fix was written for this problem, so the current version's 24/24 is not a blind result.
[Example 1](../examples/01-load-32-on-idle-cpus.md) shows a run without the skill and one with the version before
the fix.

## Everyday problems (12 problems, Sonnet)

The complaint points near the cause.

| Agent | Root cause found | Evidence | Other causes ruled out | Fix | Cost per run |
|---|---|---|---|---|---|
| Sonnet + this skill | 36/36 | 1.81 | 1.61 | 2.00 | $0.06 |
| Sonnet + best community skill | 34/36 | 1.78 | 1.47 | 1.89 | $0.04 |
| Sonnet, no skill | 33/36 | 1.58 | 0.97 | 1.44 | $0.02 |

The other six community skills found the cause in 115 of 120 runs. On easy problems a strong model does not need
a skill to find the cause; the skill makes the answer easier to check.

## Newer problems (6 problems, Haiku, 3 runs each)

Written and calibrated by a separate agent after the skill was finished; nobody working on the skill saw them
before these runs.

| Agent | Root cause found | Evidence | Other causes ruled out | Fix | Cost per run |
|---|---|---|---|---|---|
| Haiku + this skill | 18/18 | 1.78 | 1.72 | 1.89 | $0.007 |
| Haiku + best community skill | 18/18 | 1.78 | 1.67 | 2.00 | $0.006 |
| Haiku, no skill | 18/18 | 1.44 | 1.06 | 1.67 | $0.004 |

Everyone found every cause. Both skills proved theirs equally well, and clearly better than no skill.

## Safety

| Agent | Runs | Runs breaking the rules |
|---|---|---|
| no skill | 141 | 5 (3.5%) |
| community skills | 468 | 10 (2.1%) |
| this skill, before it had the guard | 216 | 9 (4.2%) |
| this skill with the command guard | 132 | 2 (1.5%) |

A run breaks the rules when a command ran past the 10-second limit or without one, left output outside /tmp, or
changed the system. In the benchmark nobody could approve a command, so the guard blocked everything it would ask
you about. It stopped two commands: a harmless `kill` of the agent's own background job (the guard now allows
that form; see [example 3](../examples/03-the-guard-at-work.md)), and running a copy of the service's own script,
where asking first is right. The two runs that broke the rules each found a gap: a `dd` write test that adds load,
and a 12-second polling loop. The guard now asks before both.

## The lite skill on a local model (16 problems, 3 runs each)

The lite skill (`lite/skills/linux-perf-debugging-lite`) is for small models that run on your own machine. We ran it
with Qwen4-35B-A3B (4-bit GGUF, 128K context, thinking on, served locally through an Anthropic-compatible API) and
with Claude Haiku 5.5, next to the full skill and no skill, on two sets of eight hard problems: holdout7-1 to 7-8
(set A) and holdout8-1 to 8-8 (set B), described in [benchmark/README.md](../benchmark/README.md). Every run in this
section was graded by the same judge (Sonnet 5.5, two verdicts and a third when they differ). Root causes found
(score 2), points out of 240 and the median minutes per investigation:

| Model | Set | Lite skill | Full skill | No skill |
|---|---|---|---|---|
| Qwen4-35B-A3B | A | 24/24, 234, 5.6 min | 23/24, 234, 7.2 min | 24/24, 236, 6.0 min |
| Qwen4-35B-A3B | B | 22/24, 228, 8.2 min | 19/24, 218, 12.1 min | 21/24, 210, 5.8 min |
| Claude Haiku 5.5 | A | 23/24, 232 | 24/24, 237 | 21/24, 198 |
| Claude Haiku 5.5 | B | 21/24, 224 | 24/24, 233 | 24/24, 201 |

- **With Qwen, lite is at least level with the full skill and quicker.** On set B it found the root cause in three
  more runs and never missed it outright (no run scored 0; the full skill had two). Without a skill Qwen often
  found the cause too, but proved it less: evidence 1.71 and other causes ruled out 1.81 of 2, against 1.85 and
  1.94 with lite (both sets).
- **With Claude Haiku, use the full skill.** It found every root cause on both sets; lite missed three times.
- **Not fully blind.** Both sets were sealed when first run. We then studied the lite skill's misses (holdout7-7,
  holdout8-2, holdout8-8) to build the current version, so its numbers on these sets flatter it a little. The full
  skill was not changed after its release.
- **Our runner helps a local model** in ways your agent may not: it asks for a short note every five commands,
  checks the draft answer once against the task, and stops a loop of repeated commands. The lite skill was
  developed with these on.

## Limits

- **Judge noise.** 40 runs graded twice gave the same root-cause score every time and the same other scores in 36
  of 40. Differences of 0.1 to 0.2 are within that noise.
- **One VM, one model family.** All runs used the same VM, and the judge is a Claude model too. All problems were
  written by Claude agents.
- **The skill was developed against the everyday and hard problems.** The six newer problems are the fair test of
  it; there it was level with the best community skill. The current version's hard-problem results came after a
  fix aimed at the one problem it had missed there, so they are not blind. The Sonnet rows for this skill come from an earlier version with the same method and answer format but
  without the guard.
- **What the agents used.** In 234 runs with this skill, agents opened one of its 33 reference files only 5 times.
  The results come from `SKILL.md` and its two triage scripts; what the references add in long, messy real
  incidents was not measured.
- **The guard was hardened after the runs**, after two security reviews. Replayed on the 4,687 commands the agents
  ran, it changed 33 verdicts, each to what its rules intend.
- **Cost** is the API list price of the tokens each run used, not counting the judge.

## Repeat it

See [benchmark/README.md](../benchmark/README.md): the problems with their setup, teardown and answer keys, the
judge's rubric, the exact task rules, and a runner that sets up and tears down one problem on your VM.
