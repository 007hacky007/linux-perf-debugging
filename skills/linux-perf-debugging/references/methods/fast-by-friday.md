# Fast by Friday

## When to load this file

Read this file when an investigation needs a plan for the whole process rather than one tool. Typical triggers: a performance complaint arrives with no obvious lead, an issue has gone weeks without a root cause, or someone asks what to look at first, what to rule out, and when to stop. It also covers hardware or software evaluations with a fixed deadline, and post-incident reviews asking why an investigation ran long. The file gives the stages in order, the fact to log after each stage, readiness checks, and common traps.

## What the method is

- **Goal.** When an issue is reported on Monday, its root cause or causes should be identified by Friday, five working days later. Some issues currently take months, and stacks keep getting more complex, so analysis has to get faster. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=54s), 00:00:54) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=108s), 00:01:48) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=41s), 00:00:41) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1023s), 00:17:03)
- **"Solved" means the root cause is known.** A written or deployed fix is not part of that definition. Report results on those terms and keep "solved" and "fixed" separate. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=248s), 00:04:08) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=160s), 00:02:40) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=332s), 00:05:32)
- **Finding is the slow part.** The work has three phases: found, fixed and deployed. After a large win (roughly 30-50%) is understood, the fix and rollout usually happen fast. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=248s), 00:04:08) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=220s), 00:03:40)
- **Scope.** It applies to bottleneck hunts, tuning decisions, and hardware or software evaluations, including the final week of a vendor bake-off. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=146s), 00:02:26) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=324s), 00:05:24)
- **Why evaluations need it.** An evaluation that runs out of time ends in an arbitrary product pick. The engineering effort is wasted and the available performance is never captured. ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1550s), 00:25:50)
- **Flat performance is a warning.** When product performance has not improved for months or years, two causes are named: bottlenecks not found in time, or no time to evaluate new hardware, software and tunables. ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=130s), 00:02:10)
- **Two uses.** Use it as a deadline for one live issue. Also use it for reviews: any investigation that took more than a week is a process failure, and the review should name the missing tool or step. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=2023s), 00:33:43) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=185s), 00:03:05) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=1029s), 00:17:09)
- **What makes it possible.** The deadline depends on programmable tracing that is safe on live production kernels, needing no reboot or debug kernel. In practice that means eBPF, perf and Ftrace. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=1156s), 00:19:16) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=2205s), 00:36:45)
- **Why live measurement matters.** Instrumenting on the fly turns weeks of adding metrics and redeploying into roughly an hour. Gregg has answered measurement requests in production while the meeting was still going. ([eBPF: Unlocking the Kernel](https://www.youtube.com/watch?v=Wb_vD3XZYOA&t=1658s), 00:27:38) ([eBPF: Unlocking the Kernel](https://www.youtube.com/watch?v=Wb_vD3XZYOA&t=1674s), 00:27:54) ([eBPF: Unlocking the Kernel](https://www.youtube.com/watch?v=Wb_vD3XZYOA&t=1689s), 00:28:09)

## How an agent runs it

1. Start a fact log before touching the host (template below). After each stage, add one fact you have established. The search space shrinks, and whoever takes over can see what is ruled in and what is ruled out. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1089s), 00:18:09) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))
2. Run the readiness checks under Preparation. Each missing tool, missing privilege or broken stack is a finding in its own right, and it must be fixed in the prior weeks so that everything works on Monday. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70)) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))
3. Keep the stages in this order: Monday quantify, static tuning and load; Tuesday checklist then elimination; Wednesday profiling; Thursday latency, logs and critical path; Friday efficiency; then the write-up. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=721s), 00:12:01) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=556s), 00:09:16)
4. With hours instead of days, keep the order and time-box each stage. The order already places the stages most likely to find the issue quickly ahead of the slow ones. ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1178s), 00:19:38)
5. Stop once the root cause is known. Hand over the fact log with its evidence: flame graphs, histograms and diffs. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=190s), 00:03:10) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))

```text
FACT LOG - ISSUE: short title, reported DATE
Prep: tools ok / missing X; stacks ok / broken in Y; eBPF allowed? yes/no
Mon:  real, size = p99 +N% since DATE, on hosts H1,H2; not just config (diff vs good host);
      not just load (latency rose while request rate flat)
Tue:  not known recent issue (checklist items cleared: ...);
      components: ok = ..., possible issue = ..., issue = ...
Wed:  code paths responsible: ... (flame graph files: ...)
Thu:  latency distribution over time: ...; outliers: ...; source component: ...
Fri:  inefficiency found: ... OR code is already efficient, no "problem"
Root cause: ...   Status: solved (not fixed / not deployed)
```

| Stage | Question answered | Fact to append (industry maturity) |
|---|---|---|
| Prior weeks: preparation | Can we observe anything at all? | Tools, access, stacks and diagram in place (1/5) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=734s), 00:12:14) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) |
| Monday: quantify, static tuning, load | Real? How big? Where? Config or load? | Real, sized, located, and neither only config nor only load (4/5) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=885s), 00:14:45) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) |
| Tuesday: checklist, elimination | Already known? Which components? | Not a known recent issue, plus implicated components (2/5) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1108s), 00:18:28) |
| Wednesday: profiling | Which code paths are responsible? | Responsible code paths, flame graphs saved (3/5) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1373s), 00:22:53) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) |
| Thursday: latency, logs, critical path | Where does the time go, over time? | Latency distribution over time, outliers, source component (3/5) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1510s), 00:25:10) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) |
| Friday: efficiency, algorithms | Is the code as efficient as it should be? | Inefficiency found, or code already efficient with no "problem" (1/5) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1734s), 00:28:54) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) |
| After: case study, retrospective | Why did this take as long as it did? | Gap to close, checklist item to add (1/5) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1938s), 00:32:18) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) |

The maturity ratings mark where tooling is weakest. Plan for gaps in preparation, elimination tooling, efficiency analysis and retrospectives, and give those stages extra time. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70)) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))

## Preparation (prior weeks): readiness checks

All of these should exist before an issue arrives. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=734s), 00:12:14) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=572s), 00:09:32) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=356s), 00:05:56)

- [ ] Crisis tools present on every host image.
- [ ] Working stacks and symbols for kernel, libraries and apps.
- [ ] Host tracing and distributed tracing.
- [ ] Root SSH for performance engineers.
- [ ] A functional diagram of components, buses and interconnects, so each part can be checked one by one. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=842s), 00:14:02)
- [ ] Access to source code.
- [ ] Debuggers installed by default (from the Intel-era keynote). ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1209s), 00:20:09)
- [ ] In containers or Kubernetes, eBPF and tracing confirmed as working; these environments can need various settings to allow them. See environments/containers-cgroups. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70))
- [ ] For AI-assisted work, code, profiler, metric and communication sources wired up ahead of time. They serve the purpose that frame pointers and symbols serve for flame graphs. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=643s), 00:10:43)

Field lessons:

- Gregg reports that an engagement's first two weeks often go into enabling tools, access and stacks. Treat each gap you hit as a finding and log it. ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=392s), 00:06:32)
- Do not count on installing packages during an incident. It takes too long, and the network or package mirrors may be unreachable at that moment. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=858s), 00:14:18)
- Ftrace is usually available where the BPF tools are not, and Gregg has used it through his own Ftrace-based perf-tools. See environments/no-bpf-fallback and techniques/ftrace. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=639s), 00:10:39)
- Set aside time to repair frame pointers, JIT symbol maps and Python stack walking. That is usually most of the setup for a new profiler; PyTorch needed over a week of OS work. ([AI Flame Graphs](https://www.brendangregg.com/blog/2024-10-29/ai-flame-graphs.html))

### Packages

- Core crisis set: procps, sysstat, linux-tools-common/perf, bcc-tools and bpftrace. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=748s), 00:12:28) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=377s), 00:06:17)
- Extended set: the Ftrace-based perf-tools; for the full crisis tool list, see Systems Performance 2nd edition, pages 131-132. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))
- Ubuntu 24.04 includes many of these out of the box. Ubuntu packages BCC as bpfcc-tools with a `-bpfcc` suffix on each binary (such as `profile-bpfcc`). Check other distros and your own images yourself. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=870s), 00:14:30) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

```sh
# group 1
uname -r
command -v perf bpftrace trace-cmd sar ethtool numactl
ls /usr/sbin/*-bpfcc
ls -l /sys/kernel/btf/vmlinux
ls /sys/kernel/tracing
grep -E 'CapPrm|CapEff' /proc/self/status
```

```sh
# group 3
# Preparation only, never during an incident. Ubuntu/Debian package names.
apt-get install procps sysstat bpfcc-tools bpftrace trace-cmd linux-tools-common linux-tools-KERNELVERSION
# Rollback: remove only what this command newly installed, for example
# apt-get remove bpfcc-tools bpftrace trace-cmd linux-tools-KERNELVERSION
```

### Stack readiness test

Exercise each tool once on a target host before trouble starts. `perf record` should give readable stacks, and a one-line bpftrace probe should attach. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=788s), 00:13:08) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=356s), 00:05:56)

```sh
# group 2
# Version checks: negligible overhead.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf --version
bpftrace --version
# Overhead: 49 Hz sampling on all CPUs for 5 s, negligible; writes a small file in $D.
perf record -F 49 -a -g -o $D/ready.data -- sleep 5
perf script -i $D/ready.data | head -60
# Overhead: one BEGIN probe that exits immediately.
bpftrace -e 'BEGIN { printf("bpftrace ok\n"); exit(); }'
rm -r "$D"
```

What failed preparation looks like, with shallow stacks and unresolved frames: ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=759s), 00:12:39)

```text
mysqld 21402 [003] 81233.104512:   20408163 cpu-clock:
            7f9c3a1d2e40 [unknown] (/usr/lib/x86_64-linux-gnu/libc.so.6)
            55e1c09f3b21 [unknown] (/usr/sbin/mysqld)
```

- Stack traces and symbols must be fixed in preparation, before Monday, since Wednesday's profiling needs them. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70))
- Flame graphs are worthless without working stacks. The 2004 arguments for omitting frame pointers (i386 register pressure, gdb not needing them, keeping up with icc) are obsolete. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1482s), 00:24:42)
- Fedora and Ubuntu recently enabled frame pointers by default, so stack tracing works out of the box in Ubuntu 24.04 and the latest Fedora. Older releases, other distros and self-built runtimes may still omit them. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70)) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))
- Upcoming stack aids include SFrame unwinding, Intel shadow stacks, and eBPF stack walkers bundled with runtimes. Check whether your platform has any yet. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=2070s), 00:34:30)

## Monday: quantify, static tuning, load

### 1. Problem statement (before logging in)

Ask these first. A phone call is enough, and sometimes the answers alone settle the issue. See methods/problem-statement. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=885s), 00:14:45) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=675s), 00:11:15) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=460s), 00:07:40)

- What makes you think there is a performance problem?
- Did this system ever perform well?
- What changed recently?
- Can it be expressed as latency or runtime?

Interpreting the answers:

- Teams often fail to mention that the system was always slow, which sends you chasing a regression that never happened. If it never performed well, treat it as capacity or design and go to static tuning. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=916s), 00:15:16) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))
- A shift in a metric nobody understands does not by itself prove a problem. If client-facing latency or runtime is unchanged, there may be no performance problem. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=947s), 00:15:47) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))

### 2. Static performance tuning

Do static tuning before dynamic analysis, since many issues are simple misconfiguration. See methods/static-tuning. ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=498s), 00:08:18) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1239s), 00:20:39)

- Examine the system at rest: hardware and software versions including libraries, earlier errors, configuration, tunables and compiler choices. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=736s), 00:12:16) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=969s), 00:16:09)
- This also works on a host taken out of rotation with no load. Use one when the live host is off limits. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=995s), 00:16:35)
- In customer evaluations the product is frequently fine but deployed badly: a wrong tunable, outdated firmware, or an accelerator present but unused. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=253s), 00:04:13)
- Before reading tunables, look for auto-tuners such as TuneD, bpftune or commercial AI tuners, which alter settings by themselves. If nobody knows what changed, diff `sysctl -a`, `/sys` settings and config files with a known-good host. ([On "AI Brendans" or "Virtual Brendans"](https://www.brendangregg.com/blog/2025-11-28/ai-virtual-brendans.html))

```sh
# group 1
uname -r
lscpu
cat /proc/cmdline
lsblk -o NAME,ROTA,SCHED,SIZE
dmesg -T --level=err,warn
ethtool -i IFACE
systemctl is-active tuned bpftune
```

```sh
# group 2
# Overhead: negligible; one-shot reads, writes a file in /tmp.
tuned-adm active
sysctl -a 2>/dev/null > /tmp/sysctl.THISHOST
# Run the same on a known-good host, copy its file here, then compare.
diff /tmp/sysctl.GOODHOST /tmp/sysctl.THISHOST
# Cleanup: rm /tmp/sysctl.THISHOST /tmp/sysctl.GOODHOST
```

### 3. Load versus implementation

- Plot request rate over latency on ordinary monitoring line charts. Latency that follows demand means load, a capacity-planning matter. Latency that climbed while load stayed flat means an implementation problem. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1008s), 00:16:48) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=531s), 00:08:51) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=768s), 00:12:48)
- Consider outside events as well. From Netflix on-call: a major sports result can trigger an abrupt traffic surge. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1029s), 00:17:09)

```sh
# group 1
sar -q 1 5
sar -u 1 5
sar -n DEV 1 5
```

End of Monday: log that the issue is real, how big it is, which systems it hits, and that it is not merely config or merely load. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1089s), 00:18:09) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))

## Tuesday: recent-issue checklist, then elimination

### 1. Known-issue checklist (minutes)

- Open with quick ad hoc checks for the dozen or so latest or most frequent issues. A hit can end the case within minutes. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1108s), 00:18:28) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=552s), 00:09:12)
- The checklist started as paper lists for field work. A dashboard of the metrics behind recent issues serves better, and some entries need small dedicated tools. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1120s), 00:18:40) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=564s), 00:09:24)
- In the 2025 framing, AI matching of flame graphs and metrics against known issues is today's version of this checklist. It may yield roughly 10-50% gains where little performance work has been done. ([On "AI Brendans" or "Virtual Brendans"](https://www.brendangregg.com/blog/2025-11-28/ai-virtual-brendans.html))
- On a hit, apply the known fix and verify it with a new profile; on a miss, move to full drill-down. Matching covers only about 15% of the job: analysis and tuning are 2 of 10 activities, and agents do only half of the analysis, giving 1.5 of 10. About half of Gregg's analysis work is on never-before-seen issues. ([On "AI Brendans" or "Virtual Brendans"](https://www.brendangregg.com/blog/2025-11-28/ai-virtual-brendans.html))

### 2. Elimination (mandatory)

Nobody can deep-dive every subsystem in a week, so prove which subsystems are not involved. Narrow to a few "maybe" components or a single "definitely". ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1160s), 00:19:20) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=838s), 00:13:58) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=604s), 00:10:04)

Steps:

1. Walk the functional diagram from Preparation, component by component. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=842s), 00:14:02)
2. Read traffic-light health dashboards: ignore green, concentrate on red or orange. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1177s), 00:19:37) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))
3. Where a dashboard is ambiguous, run microbenchmark experiments that test what the component can deliver. See methods/active-benchmarking. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1195s), 00:19:55) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))
4. Assign each component a verdict from the 2025 set: ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1261s), 00:21:01)

| Verdict | What to log and do |
|---|---|
| ok | Cleared; remove it from the search |
| issue | Implicated; drill into it on Wednesday and Thursday ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1261s), 00:21:01) |
| possible issue | Keep on the shortlist and confirm with one targeted check ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1261s), 00:21:01) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1358s), 00:22:38) |
| unknown | No usable data yet; write a quick check or move on ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1261s), 00:21:01) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1915s), 00:31:55) |
| tool error | Check failed; repair or replace the tool before trusting it ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1261s), 00:21:01) |

5. When a suspect component has no tool (for example the dynamic linker), write a quick bpftrace latency tool. A result showing it is fast still clears it. ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1915s), 00:31:55)

```sh
# group 2
# Latency histogram for one user-space function (e.g. in the dynamic linker or a library).
# Overhead: cost per event x event rate. Uprobes were quoted at ~2-2.5 us per event (two events per call here),
# so 100k calls/s would cost ~0.4-0.5 CPU-seconds per second. Bounded to 5 s; check the call rate first.
timeout 5 bpftrace -e 'uprobe:LIBPATH:FUNC { @s[tid] = nsecs; } uretprobe:LIBPATH:FUNC /@s[tid]/ { @us = hist((nsecs - @s[tid]) / 1000); delete(@s[tid]); }'
```

- Most existing BCC and bpftrace tools serve later methods (workload characterization, USE, latency, off-CPU), not elimination. Expect to improvise; that is why this stage rates 2/5. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1244s), 00:20:44) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1284s), 00:21:24)
- Before relying on automated verdicts from dashboards, ML or rule engines, identify unreliable metrics and blind spots. Bad inputs give bad verdicts. ([On "AI Brendans" or "Virtual Brendans"](https://www.brendangregg.com/blog/2025-11-28/ai-virtual-brendans.html))

### Health-tool design rules (when you write a quick check)

Gregg proposes `*health` or `*diagnosis` tools, such as a TCP health tool or an XFS exoneration tool, as the server equivalent of a laptop diagnostics boot that names the bad part. These remain proposals and mostly do not exist. ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=679s), 00:11:19) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1284s), 00:21:24)

- A crude tool that half works is better than nothing, and "maybe" is a fine answer. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1264s), 00:21:04)
- Assess the real production workload; never build a self-test that generates its own load. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1358s), 00:22:38)
- Run checks from safest to most invasive, escalating or asking the user only after an earlier check raises a flag. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1358s), 00:22:38)
- Use anything that works: eBPF, perf, Ftrace or simple /proc scraping. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))
- Maturity path: prototype in bpftrace, port the frequently used ones to BCC, then make always-wanted measurements such as page-cache hit ratio into native kernel counters. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=2446s), 00:40:46)
- Keep health tools in the target project's repository, maintained like unit tests and written alongside that subsystem's developers. At minimum, authors should document how to judge their subsystem's health. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1315s), 00:21:55) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=684s), 00:11:24) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1503s), 00:25:03)
- Newcomer-written tools overlook caveats, and tools living in third-party repositories fall out of sync with the code. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=695s), 00:11:35)

### Worked example: ZFS L2ARC health check

Risks: CPU burned scanning lists, write bandwidth to the cache device, and metadata crowding out the working set. Small record sizes make all three worse. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1085s), 00:18:05)

1. **Counters (safe).** Is L2ARC in use, is recordsize below 32K, is it scanning constantly, is cache-device I/O heavy? Any yes gives "possible issue". ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1170s), 00:19:30)
2. **Experiment (invasive).** Because L2ARC is just a cache, it can be turned off while you watch throughput. Report good or bad with a figure. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1184s), 00:19:44)

```sh
# group 1
cat /proc/spl/kstat/zfs/arcstats
```

```sh
# group 2
# Overhead: negligible; reads kstats and samples pool I/O for 5 s.
arc_summary
zfs get recordsize,secondarycache POOL
zpool iostat -v POOL 1 5
```

```sh
# group 3
# Detaches the cache device so throughput can be compared without L2ARC. Ask the user first.
zpool remove POOL CACHEDEV
# Rollback: zpool add POOL cache CACHEDEV
# (L2ARC is cold after rollback and needs time to warm up)
```

End of Tuesday: log that it is not a known recent issue and list the components still implicated. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1360s), 00:22:40)

## Wednesday: profiling

Profile the implicated components using CPU flame graphs (what code runs) and off-CPU flame graphs with waker variants (why threads block). See techniques/flame-graphs and methods/off-cpu. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1379s), 00:22:59) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1441s), 00:24:01) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=730s), 00:12:10)

- Per Gregg, flame graphs solve more issues than his specialized eBPF tools, and CPU plus off-CPU flame graphs together solve most issues, if stack walking was prepared. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1470s), 00:24:30) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1389s), 00:23:09)

Steps:

1. Establish whether time is spent on-CPU or off-CPU. Busy CPUs call for a CPU flame graph, otherwise an off-CPU one. This replaces guessing disk, then network, then locks. ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=2004s), 00:33:24)
2. Keep sample rates low and durations fixed. eBPF profilers sum stacks in the kernel, which is cheaper than emitting every sample. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70)) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=751s), 00:12:31)
3. Off-CPU profiling is not practical without eBPF, and even then its cost grows with the context-switch rate, so start with short runs on busy hosts. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70)) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=765s), 00:12:45)
4. When off-CPU stacks finish in futex, condition-variable or epoll waits, gather waker stacks with `wakeuptime` or `offwaketime`. The cause lies in whatever slowed the waker. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1506s), 00:25:06)
5. For hot frames, look at CPI flame graphs. They show whether frames are stall-cycle heavy or instruction-retired heavy, and each case gives the developer a different actionable item. Accuracy on Intel needs PMCs/PEBS. See techniques/pmcs. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))
6. For AI and GPU workloads, use GPU/AI flame graphs, which tie accelerator work to the CPU stacks that launched it. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1452s), 00:24:12)
7. For offloaded workloads, verify that crypto, compression or matrix engines are switched on and used. Idle offload engines are an often-missed win. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=660s), 00:11:00)

```sh
# group 2
# CPU profile. Overhead: 49 Hz per CPU, low; writes $D/perf.data.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -F 49 -a -g -- sleep 10
perf script -i $D/perf.data > $D/out.stacks
# BCC alternative with in-kernel aggregation (Ubuntu: profile-bpfcc). Overhead: low.
profile -F 49 -adf 10 > $D/out.folded
# Off-CPU for one process (Ubuntu: offcputime-bpfcc). Overhead scales with context-switch rate;
# on busy hosts start at 5 s.
offcputime -df -p PID 10 > $D/offcpu.folded
# Off-CPU plus waker stacks (Ubuntu: offwaketime-bpfcc). Same scaling; keep it short.
offwaketime -f 10 > $D/offwake.folded
# CPI = cycles / instructions. Overhead: PMC counting, negligible.
perf stat -e cycles,instructions -a -- sleep 10
rm -r "$D"
```

Reading the results:

- Search shows what percentage of samples include a frame. You will meet unfamiliar runtime, library and kernel frames; learning the dozen that dominate is worth it. ([AI Flame Graphs](https://www.brendangregg.com/blog/2024-10-29/ai-flame-graphs.html))
- For "same software, more CPU", compare two flame graphs. In the first flame graph case a MySQL host burned 30% more CPU, the text profile exceeded 500,000 lines, and its top stack was under 2%. Two flame graphs revealed a tail-call optimization lost to different compiler flags. ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=195s), 00:03:15) ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=415s), 00:06:55)

End of Wednesday: log the responsible code paths. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1489s), 00:24:49) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))

## Thursday: latency, logs, critical path

Details are in methods/latency and methods/drill-down.

1. **Drill down.** Split the slow operation into parts and keep descending into the slow part. ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=791s), 00:13:11) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1431s), 00:23:51)
2. **Distributions, not averages.** Compare histograms between layers, use heat maps for the distribution over time, and capture outliers, which can matter more than the modes. An average can conceal two modes or a long tail. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1510s), 00:25:10) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=803s), 00:13:23)
3. **Concurrency.** If latency rises with concurrency, separate on-CPU from off-CPU first, then look at run-queue latency. Long run-queue waits indicate CPU saturation rather than the application path. ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=2004s), 00:33:24)
4. **Event logs.** Per-event tracing with `*snoop` tools or custom event logs exposes the event patterns that set off the issue. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1571s), 00:26:11) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=820s), 00:13:40)
5. **Conditional latency.** Programmable tracing can time latency only under a condition, such as one workload's queue time while it waits behind another. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=931s), 00:15:31)
6. **Critical path.** Determine which latencies truly delay the client across threads and services; big asynchronous or background latency may not affect users. Tooling here is still immature and laborious. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1581s), 00:26:21) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=831s), 00:13:51)

```sh
# group 2
# Ubuntu names: biolatency-bpfcc, ext4slower-bpfcc, runqlat-bpfcc, runqslower-bpfcc.
# Disk I/O latency histogram, one 10 s interval. Overhead: per block I/O, low at typical IOPS.
biolatency 10 1
# ext4 operations slower than 10 ms, bounded to 30 s. Overhead scales with file-op rate.
timeout 10 ext4slower 10
# Run-queue latency histogram, one 10 s interval. Overhead scales with context-switch rate.
runqlat 10 1
# Run-queue waits over 10000 us, bounded to 30 s.
timeout 10 runqslower 10000
```

Interpretation:

- Evenly spaced vertical stripes on a heat map (every 5 s in his file system example) suggest periodic flushes, writeback or cron jobs interfering with foreground I/O. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1563s), 00:26:03)
- Overhead equals cost per event times event rate. Per-packet kernel probes are affordable on big servers; user-space probes at millions of events per second are not. ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=3089s), 00:51:29)
- The quoted figures were about 2-2.5 us per uprobe event against about 69 ns per kprobe, a gap of roughly 50x. ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=626s), 00:10:26)
- Uprobes got faster in newer 6.x kernels, so measure on your own kernel. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Uprobe-based zero-instrumentation tracing of library and API calls was still too slow when these talks were given. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=899s), 00:14:59) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1657s), 00:27:37)
- Hardware counters go last because config, code paths and static tuning usually offer larger wins; this placement comes from the 2023 version. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1584s), 00:26:24)

End of Thursday: log the latency distribution over time, its outliers and the component they come from. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1702s), 00:28:22) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))

## Friday: efficiency and algorithms

Use this stage when profiles and traces reveal nothing obvious yet wins likely remain. ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=937s), 00:15:37)

1. State cost per unit of work, such as CPU cycles per request, or energy or carbon per request. One number on its own is meaningless without something to compare. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1898s), 00:31:38) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1669s), 00:27:49) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=941s), 00:15:41)
2. Send identical microbenchmark requests through competing implementations or protocols and compute cycles per operation for each. A multiple-times gap shows the headroom in the worse one. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1812s), 00:30:12) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=958s), 00:15:58)
3. Divide cycles by requests completed over the same interval, applying the same repeatable load to each implementation. ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=958s), 00:15:58) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))
4. Overall efficiency is capped by the least efficient component. Where nothing comparable exists, turn to modeling, theory and better algorithms (big-O), such as another lookup or caching structure. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1911s), 00:31:51) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))
5. Benchmark algorithm changes rather than trusting big-O, since constant factors, cache effects and scale can flip the ranking. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1875s), 00:31:15)

```sh
# group 2
# Overhead: PMC counting, negligible. Run during a fixed, repeatable load; note requests completed.
perf stat -e cycles -a -- sleep 10
```

```text
Illustrative only (Gregg's NFSv3 vs CIFS figures were invented examples):
impl     cycles (10 s)     requests (10 s)   cycles/op
A        3.95e9            10000             395k
B        2.20e10           10000             2.2M      -> B has ~5.5x headroom vs A
```

- His NFSv3 vs CIFS figures were made up to demonstrate the method, so reuse the method and ignore the numbers. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70))
- This stage is mostly unsolved, as no general tool tells you how efficient code ought to be. Concluding that the code is already efficient, with no problem, is a legitimate outcome. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1895s), 00:31:35) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))

End of Friday: log the inefficiency you found, or that no problem exists. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1926s), 00:32:06) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))

## After the week: case study, retrospective, fixing

- Record the case in a ticket, wiki or gist, and ideally a redacted blog post or talk. Keep the flame graphs; someone may find a missed issue in them years later. See reporting/reports. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1938s), 00:32:18) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=1029s), 00:17:09)
- Move recurring issues into Tuesday's checklist or an automated tuner. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70)) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))
- In the retrospective, ask what would have surfaced this within five days. Each win that took weeks exposes a tooling or method gap. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=2004s), 00:33:24) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0))
- Published case studies make the case for dedicated performance engineering, as opposed to "performance testing" that only runs load tests and makes slides. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1991s), 00:33:11)
- Produce a flame graph per day or per commit from a repeatable test, plus a differential against the prior run. Regressions become visible, and the next investigation begins with data. ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=3121s), 00:52:01)
- Send tuning wins for third-party software upstream so they become defaults. ([On "AI Brendans" or "Virtual Brendans"](https://www.brendangregg.com/blog/2025-11-28/ai-virtual-brendans.html))

Fixing sits outside the five days. To pick a fix, go through the mantras credited to Craig Hanson and Pat Crain, in this order: ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=2137s), 00:35:37) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=2308s), 00:38:28)

| Mantra | Typical fix |
|---|---|
| Don't do it | Eliminate the work, the biggest source of wins ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=2137s), 00:35:37) |
| Do it, but don't do it again | Cache |
| Do it less | Batch |
| Do it later | Make it asynchronous |
| Do it when they're not looking | Run off-peak |
| Do it concurrently | Parallelize |
| Do it cheaper | Use a cheaper implementation |

## AI agents as accelerators (newest sources)

- **Profile-to-PR loop.** Pull an hour of CPU profile from the continuous profiler and request about 10 candidate optimizations as a table with a trade-offs column, without code yet. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=789s), 00:13:09)
- Remove items others already own, pick rows on purpose, and only then have them implemented, tested and submitted as PRs. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=789s), 00:13:09)
- Agents can drill down from a climbing P90 dashboard, look for existing incidents, and suggest severity and a summary. As round-the-clock bots fed by continuous profiling, ftrace and eBPF, they can take sub-investigations handed off by on-call engineers. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=917s), 00:15:17)
- **Check agent output.** Request a per-layer breakdown; a list with no kernel findings likely means the search missed something. Agents may read about 10% of a raw profile and stop; a flame graph screenshot or SVG gives them the big picture. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1716s), 00:28:36)
- Review agent commands before execution, and keep anything run in production under a 0.1% overhead target. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=2027s), 00:33:47)
- Retain in-house expertise. Some eBPF line charts and a flame graph are not an expert, and known-issue matching is not complete analysis. Judge tools by what they find and fix. ([On "AI Brendans" or "Virtual Brendans"](https://www.brendangregg.com/blog/2025-11-28/ai-virtual-brendans.html))
- The longer-range aim is systems designed to yield actionable metrics quickly, so SRE dashboards could cut "fast by Friday" down to "fast by five minutes". ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=497s), 00:08:17) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=2108s), 00:35:08)

## Traps and anti-methods

| Trap | Do instead |
|---|---|
| Waiting for an incident to install tools, get root, fix symbols or permit eBPF in containers | Prepare ahead; these delays dominate long investigations ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=737s), 00:12:17) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=392s), 00:06:32) |
| Shipping a new build with extra metrics or logs for each new question | Instrument live with eBPF: about an hour instead of weeks ([eBPF: Unlocking the Kernel](https://www.youtube.com/watch?v=Wb_vD3XZYOA&t=1658s), 00:27:38) |
| Assuming a regression, or treating any shifted metric as a problem | Ask whether it ever performed well and whether client latency really changed ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=913s), 00:15:13) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) |
| Jumping to dynamic analysis before ruling out misconfiguration and plain load | Do static tuning and the load overlay first, on Monday ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=498s), 00:08:18) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1239s), 00:20:39) |
| Deep-diving every component, or guessing one subsystem after another | Eliminate on Tuesday, then split on-CPU from off-CPU ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1164s), 00:19:24) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1300s), 00:21:40) |
| Using data-dump tools when a verdict is needed, or opening with invasive tests | Use verdict checks ordered from safe to invasive ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) |
| Chasing hardware counters early, or stalling over tool choice | Use whatever finishes in time: Ftrace, /proc scrapers, rough scripts ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) |
| Studying latency off the critical path, or only averages and modes | Use critical path analysis, distributions, heat maps and outliers ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1615s), 00:26:55) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=803s), 00:13:23) |
| Blanket uprobe tracing on hot paths | Compute cost per event times rate first ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=3149s), 00:52:29) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1688s), 00:28:08) |
| Judging efficiency from one number | Compare cycles per operation across alternatives ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1867s), 00:31:07) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) |
| Celebrating a months-long investigation, or skipping the write-up | Run a retrospective and log the gap to close ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=2004s), 00:33:24) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) |
| Learning eBPF programming before using existing tools | Use existing tools first, publish wins, write code only when needed ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=889s), 00:14:49) |
| Treating proposals as shipping tools | Health tools and five-minute dashboards are still visions; check what exists ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1261s), 00:21:01) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=668s), 00:11:08) |

## Conflicts and changes

- **Health-tool verdicts.** The 2023 talk used good, maybe and bad; the 2025 talk uses ok, issue, possible issue, unknown and tool error. This file uses the newer 2025 five-state set, which replaces the older one. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1261s), 00:21:01)
- **Wednesday contents.** One 2023 talk puts CPI flame graphs on Wednesday; the 2025 talk adds GPU/AI flame graphs. This file follows the 2025 agenda and keeps CPI as an optional hot-frame check, since 2025 does not explicitly drop it. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1423s), 00:23:43)
- **Thursday ending.** In 2023 Thursday ends with PMCs and logs "not a low-level hardware issue"; in 2025 it logs only latency distribution, outliers and source component. This file uses the 2025 fact and keeps hardware counters as a final optional check. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1702s), 00:28:22)
- **Checklist tooling.** The 2023 talks cited automated tuners such as Intel Granulate, which may no longer be sold. The 2025 blog presents AI known-issue matching as the modern checklist but limits it to about 15% of the job. This file uses the 2025 framing. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=586s), 00:09:46) ([On "AI Brendans" or "Virtual Brendans"](https://www.brendangregg.com/blog/2025-11-28/ai-virtual-brendans.html))
- **Frame pointers.** The 2023 talks treat missing frame pointers as normal; the 2025 talk notes Fedora and Ubuntu recently enabled them by default, with stack tracing working out of the box in Ubuntu 24.04 and the latest Fedora. This file uses the 2025 status but keeps the readiness test for older or self-built software. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70))
- **Uprobe cost.** The undated Intel-era keynote quotes about 2-2.5 us per uprobe event; a 2023 talk mentions faster uprobes only as future work not yet done and calls uprobe overhead too high to use today. This file uses the old figure only for budgeting and says to re-measure locally. ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=626s), 00:10:26) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0))
- **Preparation list.** The undated Intel-era keynote adds default-installed debuggers, absent from the 2023 and 2025 lists. This file includes them as an addition, not a conflict. ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1209s), 00:20:09) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70))
- **Source labels, for review.** The source table titles key 2023-ebpf-summit as the Kernel Recipes 2023 talk and key 2023-kernel-recipes-ebpf-summit as the eBPF Summit 2023 talk, which looks swapped. This file cites the keys exactly as the digest gives them. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0))
- **bpftrace map delete syntax (Tuesday uprobe latency one-liner).** On bpftrace 0.20.2 (Ubuntu 24.04) use `delete(@s[tid])`. The two-argument `delete(@s, tid)` needs a newer bpftrace. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
