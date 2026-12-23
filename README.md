<p align="center">
  <img src="docs/hero.svg" alt="linux-perf-debugging: an Agent Skill that investigates slow Linux servers like a performance engineer, next to an excerpt of a real run that finds a suspended storage volume" width="100%">
</p>

# linux-perf-debugging

**An Agent Skill that makes your AI agent investigate a slow Linux server the way a performance engineer does:
measure first, follow a method, prove the root cause, and never change your system without asking.**

- **A cheap model does the job.** In our benchmark, Claude Haiku 5.5 with this skill found every root cause on our
  hard problems (24 of 24; 23 before a fix we made after seeing the miss), more than Claude Sonnet 5.5 with or
  without a skill, and proved them better, for about $0.007 per investigation against $0.031 for Sonnet without a
  skill.
- **It stays inside the lines, and that is enforced.** Told "bound tracing to 10 seconds, change nothing", agents
  with and without skills still broke that rule in 2% to 4% of runs. This skill's command guard checks every shell
  command before it runs, and every command and its output is logged for you.

It works with Claude Code, Codex and any agent that reads the open Agent Skills format (`SKILL.md`). The methods
come from Brendan Gregg's books, website, blog and talks, rewritten in our own words, with every statement citing
its source. This project is not affiliated with or endorsed by Brendan Gregg.

## Two skills: full and lite

This repository holds two versions. Install one of them, not both.

| | `linux-perf-debugging` (full) | `linux-perf-debugging-lite` |
|---|---|---|
| For | Claude models and other strong models | small models you run yourself (tested with Qwen4-35B-A3B) |
| How it works | a method to follow, 33 reference files loaded when needed | a short fixed procedure: one triage, then one collector script per problem class that measures for the model and prints its suspects, the command that confirms each one and what it rules out |
| Benchmarked with | Claude Haiku 5.5, Claude Sonnet 5.5, Qwen4-35B-A3B | Qwen4-35B-A3B, Claude Haiku 5.5 |

On Claude Haiku the full skill found more root causes than the lite one on both sets below, so use the full skill
with Claude models. On Qwen4-35B-A3B the lite skill found as many root causes as the full skill, or more, and
finished sooner (details under [Benchmark](#benchmark)). Both share the same command guard and command log.

## Install

**Claude Code, as a plugin** (includes the command guard and the command log; updates with `/plugin`):

```sh
claude plugin marketplace add 007hacky007/linux-perf-debugging
claude plugin install linux-perf-debugging@linux-perf-debugging --scope user
```

Or inside Claude Code: `/plugin marketplace add 007hacky007/linux-perf-debugging`, then
`/plugin install linux-perf-debugging@linux-perf-debugging`.

For a small local model, install the lite plugin instead:

```sh
claude plugin marketplace add 007hacky007/linux-perf-debugging
claude plugin install linux-perf-debugging-lite@linux-perf-debugging --scope user
```

**Any agent, the easy way:** paste this into Claude Code, Codex or another coding agent:

> Install the linux-perf-debugging skill from https://github.com/007hacky007/linux-perf-debugging by following
> its INSTALL.md.

(Say "the lite version" for a small local model.)

To install by hand, for Codex or for other agents, see [Other ways to install](#other-ways-to-install) below.
Check that it works by asking *"This server is slow. What do you check first?"*: the agent should ask whether to
use auto or careful mode, then ask what is slow.

## Why use it

Strong models already know Brendan Gregg's methods; they have read the same books and blog posts. In our benchmark,
Claude Sonnet 5.5 without any skill found the root cause in 33 of 36 everyday problems. What the skill adds:

- **Answers you can check.** Every claim comes with the command and the numbers behind it, what was ruled out and
  how, what could not be checked, and fixes ranked with their risk, rollback and a way to verify them. On hard
  problems, answers without a skill rarely ruled out the other plausible causes (0.79 of 2 with Sonnet); with
  this skill they did (1.96 with Haiku).
- **Safety that does not depend on the model's judgment.** Every command has a safety group (below), and in
  Claude Code a guard blocks unbounded or over-long tracing and asks you before anything that changes the system
  or adds load. In 132 benchmark runs with the guard on, 2 broke the rules (1.5%), each through a gap in the guard
  that is now closed. You do not have to write safety rules into every prompt.
- **A record of what ran on your servers.** The command log keeps every command, its exit code, the agent's
  reason and the output, at no extra token cost.
- **You stay in control.** Careful mode hands you paste-ready commands for servers the agent cannot or should not
  touch, and you paste the output back.
- **Current Linux.** Claims about today's Linux were checked on Ubuntu 24.04 with kernel 6.8: tool names, what
  distro builds leave out, which old tools are gone or broken (on Ubuntu, BCC tools end in `-bpfcc`).
- **A method, not tool roulette.** A 60-second triage, then the USE and TSA methods and a drill-down, with a
  written report at the end (triage note, RCA or postmortem). That matters most in messy incidents with several
  problems at once, partial access and missing tools.

You don't need it for a clear, single-cause problem on a strong model that you already give safe rules: it will
find the cause on its own.

**Typical problems it handles:** "the server is slow" or "load is high" (CPU, or tasks stuck on I/O?); a service
that got slower after a release or a move (CPU throttling, too many threads, a hot function, lock contention);
swapping, OOM kills in containers and pods, slow leaks; slow disks and periodic stalls; retransmits, drops and
connection backlogs; steal time and noisy neighbours in VMs and the cloud; and "did my fix work?", with the same
measurements before and after.

## What it does

You describe the problem the way you would to a colleague: *"API latency on db-3 went from 20 ms to 400 ms after
this morning's deploy."* The agent then:

1. **Asks how to work.** In **auto mode** it runs read-only commands itself and asks before anything else. In
   **careful mode** it hands you commands in one paste-ready block.
2. **Pins down the problem**: what is slow, how it is measured, since when, what changed, who is affected.
3. **Finds the environment**: bare metal, VM, cloud, container or Kubernetes pod; kernel; which tools work.
4. **Works through a method instead of guessing**, keeping a table of hypotheses, the prediction each makes and
   the measurement that tests it.
5. **Goes as deep as the problem needs**: CPU profiles and flame graphs, off-CPU analysis, perf, ftrace, BCC,
   bpftrace, hardware counters, down to the source line.
6. **Answers with a verdict first**: the bottleneck, where it is, the culprit by name and how sure it is; then the
   evidence, what it ruled out, what it could not check, and the fixes.
7. **Checks the fix** by capturing the same evidence again and comparing before and after.

### Safe by design

| Group | What it means | Examples | In auto mode |
|---|---|---|---|
| 1 | Read-only, negligible overhead | `vmstat`, `iostat`, `/proc` reads, `kubectl get` | runs it |
| 2 | Read-only but adds overhead | `perf record`, `bpftrace`, `tcpdump`, `strace` | asks first, states the overhead, bounds the duration |
| 3 | Changes the system | `sysctl -w`, restarts, cgroup writes, installs | never runs it; proposes it with evidence and rollback |

It does not read process environments, Kubernetes Secrets or packet payloads, and it reminds you to redact host
names, IPs and tokens before you share output.

**The command guard** (`guard/guard.sh`, a Claude Code PreToolUse hook) runs before every shell command, but only
in a session that has used this skill. It blocks a tracer or profiler that would run longer than 10 seconds or has
no time limit, and one that would leave its output outside `/tmp`, and tells the agent how to fix the command. It
asks you before anything that changes the system (`sysctl -w`, writes under `/proc/sys` or `/sys`, restarts,
`kill`, network and firewall changes, mounts, package installs, `kubectl` and `docker` changes), before load
generators (`dd`, `fio`, `stress-ng`, `iperf` and others), and before any other command kept running past the
limit. It reads the command as text and never runs it; it knows the usual forms, not every possible one, so the
skill's own rules still apply. Once on, it stays on for that session: start a new session for unrelated work.

### Command log

In a session that has used the skill, the plugin writes down every shell command the agent runs, including those
the guard blocked:

```text
### 2026-12-06 19:56:52  exit 0
why: Check load averages and uptime
$ ssh web-api-server-1 uptime
 19:56:52 up 17 days,  6:06,  2 users,  load average: 3.40, 2.97, 3.15
```

One file per session, readable only by you, in `~/.claude/linux-perf-debugging/logs/`. At the end of every turn
that ran commands, Claude Code shows you one line with the count and the file; the agent does not see it. Logs are
never deleted automatically, and command output can contain host names or other sensitive data, so treat them like
the servers' own logs. Settings go in the environment Claude Code starts from (your shell, or `"env"` in
`~/.claude/settings.json`):

| Variable | Default | What it does |
|---|---|---|
| `LPD_LOG` | `full` | `full`: command, exit code, the agent's reason and output; `commands`: the same without the reason; `off`: no log |
| `LPD_LOG_DIR` | `~/.claude/linux-perf-debugging/logs` | where the log files go |
| `LPD_LOG_MAX_BYTES` | `20000` | output longer than this is cut, with a note of how much was left out |
| `LPD_MAX_TRACE_SECONDS` | `10` | the guard's time limit for tracing and profiling |

The guard and the log need Claude Code's hooks: the plugin sets them up; for a hand-installed folder see
[INSTALL.md](INSTALL.md). In Codex there is no log, and the guard can only block, not ask: INSTALL.md describes
how to set it up there, untested.

## Benchmark

We staged 33 performance problems on a real Ubuntu 24.04 VM and let agents investigate them over SSH, 957 graded
runs in all: with this skill, with no skill, and with seven public community skills. Hard problems, three runs
each, scored 0 to 2 by a blind judge:

| Agent | Root cause found | Evidence | Other causes ruled out | Fix | Cost per run |
|---|---|---|---|---|---|
| Claude Haiku 5.5 + this skill | 24/24 | 2.00 | 2.00 | 2.00 | $0.007 |
| Claude Haiku 5.5, no skill | 21/24 | 1.58 | 1.12 | 1.75 | $0.004 |
| Claude Sonnet 5.5, no skill | 21/24 | 1.46 | 0.79 | 1.38 | $0.031 |
| Claude Sonnet 5.5 + best community skill | 21/24 | 1.54 | 1.33 | 1.75 | $0.046 |

**The lite skill on a local model.** Qwen4-35B-A3B (4-bit, 128K context, run locally with thinking on), two sets of
8 hard problems, three runs each, all graded by the same judge:

| Set | Lite skill | Full skill | No skill |
|---|---|---|---|
| Set A (holdout7) | 24/24 root causes, 234/240 points, 5.6 min | 23/24, 234/240, 7.2 min | 24/24, 236/240, 6.0 min |
| Set B (holdout8) | 22/24, 228/240, 8.2 min | 19/24, 218/240, 12.1 min | 21/24, 210/240, 5.8 min |

Minutes are the median per investigation. Both sets were sealed when we first ran them; we then studied the lite
skill's misses (one problem in set A, two in set B) to build the current version, so its numbers flatter it a little.
The full skill was never changed after its release. On Claude Haiku 5.5 the lite skill found 23/24 and 21/24 root causes on the
same sets, the full skill 24/24 and 24/24.

Full results and their limits: [docs/benchmark.md](docs/benchmark.md).

**See it work:** three real runs with every command, its output and the final answer, with and without the skill,
in [examples/](examples/README.md).

## Using it

Good first messages:

- "checkout-api's p99 went from 30 ms to 400 ms since Monday. The server is web-api-server-1, I have SSH. Auto mode."
- "Careful mode: our Kubernetes pod `ingest-5f9` keeps getting OOMKilled. What should I run?"
- "Here is the output of `vmstat 1 5` and `iostat -x 1 5` from a slow database host: ..."
- "We applied the fix; compare the evidence before and after."

## What is in the box

- **SKILL.md**: the workflow, the safety rules and a routing table, about 130 lines.
- **33 reference files**, loaded when needed: methods, resources (CPU, memory, disks, network, scheduler and locks,
  kernel), environments (containers, Kubernetes, cloud and VMs, hosts without BPF), techniques (flame graphs,
  perf, ftrace, BCC, bpftrace, hardware counters, code profiling) and reporting templates.
- **5 read-only POSIX shell scripts**: `env-detect.sh` (environment and working tools), `triage-60s.sh` (the
  first-minute checks), `cgroup-stats.sh` (throttling, limits, OOM kills and pressure of a cgroup),
  `collect-evidence.sh` (a bounded evidence bundle) and `compare-evidence.sh` (two bundles side by side).
- **The command guard and command log** (`guard/guard.sh`): POSIX shell and awk, no dependencies.
  Its tests run with `sh tests/guard.sh` and never execute the commands they check.
- **Sources for every statement** in `references/sources.md`: book chapter and section, blog post, or talk with a
  timestamp. Claims about Linux after Gregg's material are marked and were checked on Ubuntu 24.04, kernel 6.8.

**The lite skill** (`lite/skills/linux-perf-debugging-lite`): `SKILL.md` of about 100 lines with a fixed procedure,
a stop test and an answer form; 10 short playbooks; 14 read-only POSIX shell scripts: a 60-second triage and one
collector per problem class (CPU, memory, disks, blocked tasks, processes and threads, off-CPU time, TCP latency
and streams, intermittent stalls), each ending in a verdict with its suspects, the command that confirms each one
and what the data rules out; and the same command guard.

## Other ways to install

**Claude Code, by hand** (without the guard and the log unless you add the hooks from [INSTALL.md](INSTALL.md)):

```sh
git clone --depth 1 https://github.com/007hacky007/linux-perf-debugging /tmp/lpd
mkdir -p ~/.claude/skills
cp -R /tmp/lpd/skills/linux-perf-debugging ~/.claude/skills/
```

For one project only, copy it to `.claude/skills/` inside that project. Then run `/reload-skills` or start a new
session; `/skills` should list `linux-perf-debugging`.

**Codex** (not tested by us; these are the locations in OpenAI's current Codex documentation):

```sh
git clone --depth 1 https://github.com/007hacky007/linux-perf-debugging /tmp/lpd
mkdir -p ~/.agents/skills
cp -R /tmp/lpd/skills/linux-perf-debugging ~/.agents/skills/
```

For one project only, use `.agents/skills/` inside the project. Restart Codex if it does not list the skill.

**Any other agent:** copy `skills/linux-perf-debugging` to wherever your agent loads skills from. Everything
inside is linked by relative path.

**The lite skill by hand:** the same steps with `lite/skills/linux-perf-debugging-lite` in place of
`skills/linux-perf-debugging`.

**Updating and removing:** for the plugin, open `/plugin` in Claude Code and update or uninstall it from the list.
By hand, delete the `linux-perf-debugging` folder from your skills folder, then copy the new one.

## Sources and license

Every source is listed in `skills/linux-perf-debugging/references/sources.md`: Gregg's books (*Systems
Performance*, 2nd ed.; *BPF Performance Tools*), his website and blog, his talks, and the upstream documentation of
bcc, bpftrace, perf and perf-tools. Ideas from seven community skills were compared topic by topic; where one of
them was better, its idea was merged in and credited. Text adapted from MIT-licensed skills keeps their notices in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

MIT license, see [LICENSE](LICENSE). Version 1.1.1 (lite: 1.0.1).
