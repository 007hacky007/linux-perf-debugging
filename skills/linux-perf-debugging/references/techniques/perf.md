# perf: the Linux profiler and multi-tool

## When to load this file
Load this file when you need to run or interpret perf. That includes CPU profiling with stacks, counting events or PMCs (IPC, cache misses, syscall or context-switch rates), recording tracepoints or dynamic probes with stacks, summarizing syscalls with `perf trace`, and measuring scheduler delay with `perf sched`. Also load it when perf output looks wrong: hex addresses, `[unknown]` or one-frame stacks, `<not supported>` counters, huge perf.data files or lost events. Load it too when BPF tools are unavailable and perf is the fallback (Systems Performance 2e, ch. 13 perf) ([Linux perf Examples](https://www.brendangregg.com/perf.html)).

## What perf is for, and when to switch tools
- perf is the in-tree front end to perf_events. It does timer sampling, PMC counting and sampling, tracepoints, kprobes, uprobes and USDT (Systems Performance 2e, ch. 13 perf) ([Linux perf Examples](https://www.brendangregg.com/perf.html)).
- Gregg's split: perf for CPU profiles and PMCs, ftrace for kernel code-path digging, BCC for ready-made tools, and bpftrace for one-liners (Systems Performance 2e, ch. 4 Observability Tools, 4.5).
- perf counts in the kernel or copies each recorded event to user space, and since 4.4 can attach BPF programs to events. For histograms, latency between events or high-rate events, use BPF or ftrace hist triggers (see techniques/bcc-tools, techniques/bpftrace, techniques/ftrace) (BPF Performance Tools, ch. 5 bpftrace, 5.2.4) ([Linux perf Examples](https://www.brendangregg.com/perf.html)).
- perf cannot trace function flow with timing. Use ftrace function_graph for that (see techniques/ftrace) ([Choosing a Linux Tracer (2015)](https://www.brendangregg.com/blog/2015-07-08/choosing-a-linux-tracer.html)).
- Without BPF, perf plus ftrace is the main fallback (see environments/no-bpf-fallback) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.7) ([Brendan Gregg: Overview](https://www.brendangregg.com/overview.html)).
- Profile before you start ad hoc tracing. Gregg says many Netflix wins came from CPU flame graphs rather than CLI tracing ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf)).
- Every command has three parts ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo)) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k)):
  - an action: `stat`, `record` or `trace`;
  - an event: `-e` or `-F`;
  - a scope: `-a`, `-p PID`, `-C CPU`, `--cgroup` or a command.

  A trailing `sleep N` only sets the duration. In the one-liners, lowercase `-c` gives a sample period ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo)) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k)).

### Quick chooser

| Question | perf action | Section |
|---|---|---|
| What code is on-CPU? | `perf record -F 99 -a -g -- sleep 30`, then a flame graph (Systems Performance 2e, ch. 13 perf, 13.9.2) | Step 2 |
| Are busy CPUs stalled or retiring work? | `perf stat -a -- sleep 10`, then read IPC (Systems Performance 2e, ch. 6 CPUs, 6.5.5) | Step 1 |
| How often does an event fire? | `perf stat -e EVENT -a -I 1000` ([perf Counting](https://www.brendangregg.com/blog/2014-07-03/perf-counting.html)) | Step 1 |
| Which code path leads to an event? | `perf record -e EVENT -a -g`, only after checking the rate (Systems Performance 2e, ch. 13 perf, 13.8) | Tracepoints |
| Which syscalls dominate, and how slow are they? | `perf trace -s -p PID` (Systems Performance 2e, ch. 5 Applications, 5.5.1) | perf trace |
| Do tasks wait for a CPU? | `perf sched timehist` over a short window ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html)) | perf sched |
| Which code causes cache misses? | `perf record -e LLC-load-misses -c N -a -g` (BPF Performance Tools, ch. 6 CPUs, 6.2.3) | PMC sampling |
| What are a kernel function's arguments? | `perf probe` (Systems Performance 2e, ch. 13 perf, 13.7.1) | perf probe |
| Is there false sharing? | `perf c2c record` and then `report` (4.10+) (Systems Performance 2e, ch. 13 perf, 13.13) | Other subcommands |
| What changed between two runs? | A differential flame graph ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html)) | Step 3 |
| Which VM exits dominate on a KVM host? | `perf kvm stat live` (BPF Performance Tools, ch. 16 Hypervisors, 16.2) | VMs |

## Step 0: readiness (ideally before the incident)
Check these in Gregg's order. First, perf runs. Next, stacks reach main or a thread start. Then symbols resolve and PMCs work. Last, overhead has been tested under load on this exact kernel ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo&t=1801s), 00:30:01) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k)).

- **Packages.** On Ubuntu and Debian, `linux-tools-common` and `linux-tools-$(uname -r)` supply perf ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)).
- **Bake perf into images.** Installing mid-outage often fails because of broken repos, egress firewalls or read-only roots. If perf is missing, do not repair the package manager on the sick host. Fall back to /proc and tracefs ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=669s), 00:11:09).
- **Self-built perf.** Build warnings mean features are missing without any other sign ([Linux perf Examples](https://www.brendangregg.com/perf.html)):
  - without libelf there is no `probe`;
  - without libdw or libunwind there is no DWARF unwinding;
  - without libaudit there is no `trace`;
  - without newt there is no TUI;
  - without libbfd there is no demangling.

  A static build can be copied into containers ([Linux perf Examples](https://www.brendangregg.com/perf.html)).
- **Privileges.** perf needs root or CAP_PERFMON (5.8+) (not from Gregg's material: a note on later Linux changes, still to be confirmed). `perf_event_paranoid` gates unprivileged use; a restrictive setting drops kernel-mode counts, but perf labels the event `cycles:u`, so it is visible, and Ubuntu defaults to 4 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). Treat this access as root-equivalent (not from Gregg's material: a note on later Linux changes, still to be confirmed).
- **Loosening access.** Lower `perf_event_paranoid` only for the session, after the owner agrees, and roll it back; never persist it or set broad file capabilities on perf (lab check pending) ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills)) ([part 1 (part 2)](https://www.youtube.com/watch?v=mwL_WXeH2IU&t=1615s), 00:26:55).
- **Kernel safety.** Old kernels had perf panic bugs, so test on the exact kernel, off production, first ([Linux perf Examples](https://www.brendangregg.com/perf.html)) ([[SCaLE 13x] Brendan Gregg | Linux Profiling at Netflix](https://www.youtube.com/watch?v=5iQmm8J6sxU&t=3630s), 01:00:30).
- **Debuginfo.** Roughly 1 GB, it is left out of default images for size, so decide on it deliberately ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)).

```sh
# group 2
# overhead: negligible; read-only checks
perf --version
cat /proc/sys/kernel/perf_event_paranoid
cat /proc/sys/kernel/perf_event_max_stack
cat /proc/sys/kernel/kptr_restrict
```

```sh
# group 3
apt-get install linux-tools-common linux-tools-$(uname -r)
# rollback: apt-get remove linux-tools-$(uname -r)
# only with the owner's approval; first note the current value
sysctl -w kernel.perf_event_paranoid=1
# rollback: sysctl -w kernel.perf_event_paranoid=OLDVALUE
```

## Step 1: count before you record (perf stat)
1. Measure the event rate with `perf stat`. Counting sums events inside the kernel and passes only the totals to user space (Systems Performance 2e, ch. 13 perf, 13.8) ([perf Counting](https://www.brendangregg.com/blog/2014-07-03/perf-counting.html)).
2. To discover which events are active, use wildcards such as `'sched:*'` or `'syscalls:sys_enter_*'` ([perf Counting](https://www.brendangregg.com/blog/2014-07-03/perf-counting.html)).
3. Narrow the scope with `-p PID`, `-A` (per CPU) or `--filter`. Add `-I 1000` to see whether the rate is steady or bursty ([perf Counting](https://www.brendangregg.com/blog/2014-07-03/perf-counting.html)).
4. Only then `perf record` the few events you need. If they fire too often, add `--filter`, `-c`, `-F` or a shorter window (Systems Performance 2e, ch. 13 perf, 13.8).
5. At hundreds of thousands of events per second, aggregate in the kernel with BPF or hist triggers ([perf Hacktogram](https://www.brendangregg.com/blog/2014-07-10/perf-hacktogram.html)) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=1245s), 00:20:45).

Rate guide:
- Estimate overhead as event rate × per-event cost ÷ CPU count. Handling in the kernel costs little below about 10k events/s and becomes measurable above about 100k/s. Dumping every event costs far more (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=2199s), 00:36:39).
- Counting is not free at extreme rates. Above roughly 100k syscalls/s per CPU, `perf stat` on syscalls disturbs the system. On a syscall-heavy dd it caused a 2.5x slowdown, against 62x for `strace -c` ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html)) ([Linux perf Examples](https://www.brendangregg.com/perf.html)).

```sh
# group 2
# overhead: in-kernel counting, low below ~100k events/s per CPU; runs bounded to 10 s
# (the last line runs COMMAND five times)
perf stat -a -- sleep 10
perf stat -d -p PID -- sleep 10
perf stat -e raw_syscalls:sys_enter -a -I 1000 -- sleep 10
perf stat -e 'syscalls:sys_enter_*' -p PID -- sleep 10 2>&1 | awk '$1'
perf stat -e 'sched:sched_process_*' -a -- sleep 10
perf stat -A -e sched:sched_switch -a -I 1000 -- sleep 10
perf stat -e 'vmscan:*' -a -I 1000 -- sleep 10
perf stat -e major-faults,minor-faults -p PID -- sleep 10
perf stat -e cycles,ref-cycles,instructions -a -- sleep 10
perf stat -r 5 -x , -- COMMAND
```

Reading the output:
- With no `-e`, perf stat shows task-clock, context switches, migrations, faults, cycles (with GHz), instructions (with IPC), branches and branch misses. `-d` adds L1 and LLC counters (Systems Performance 2e, ch. 4 Observability Tools, 4.3.9) (BPF Performance Tools, ch. 6 CPUs, 6.2.2).
- A CPU counts only a few events at once (four on a 2007 Opteron), and extra events rotate between sets, so keep event lists short ([AMD64 PICs, CPI](https://www.brendangregg.com/blog/2007-02-27/amd64-pics.html)).
- `<not supported>` or zero inside a VM means the hypervisor hides that PMC. It does not mean the true value is zero ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw&t=254s), 00:04:14).
- Report `<not counted>` and permission errors exactly as perf prints them, never as zeros (lab check pending) ([SiyuanSun0736/perf_skill](https://github.com/SiyuanSun0736/perf_skill)).
- With `-I`, each row covers one interval. The last row is a partial interval that ends at Ctrl-C (Systems Performance 2e, ch. 13 perf, 13.8.2).
- perf stat writes to stderr. The error "Too many events are opened" means you need to raise `ulimit -n` ([perf Counting](https://www.brendangregg.com/blog/2014-07-03/perf-counting.html)) ([Linux perf Examples](https://www.brendangregg.com/perf.html)).
- `-r N` reports the mean and stddev over N runs of a command. `-x ,` gives delimited output for parsing ([Linux perf Examples](https://www.brendangregg.com/perf.html)).
- IPC is meaningful only on busy CPUs ([AMD64 PICs, CPI](https://www.brendangregg.com/blog/2007-02-27/amd64-pics.html)).
  - Book rule of thumb: IPC under about 0.2 means stall-bound or memory-bound work, and IPC over about 1 means instruction-bound work. Calibrate the thresholds with a known memory-bound program and a known CPU-bound program (Systems Performance 2e, ch. 6 CPUs, 6.5.5) ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw&t=597s), 00:09:57).
  - As of 2021, production IPC commonly sat at 0.2 to 0.8, with about 1.5 as a practical ceiling ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=804s), 00:13:24).
  - For interpretation in depth, see techniques/pmcs.
- Spin locks raise IPC without doing useful work, so read IPC next to throughput ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)).
- Before comparing runs, compare `cycles` with `ref-cycles` and check MHz with turbostat. In one case an apparent 1.8x gain was only a higher clock ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=980s), 00:16:20).

## Step 2: CPU profile with perf record
1. Confirm that stacks and symbols work (next section). Otherwise the profile misleads ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=482s), 00:08:02) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c)).
2. Record for a bounded window of 10 to 60 s, either system-wide or for one PID ([Linux perf Examples](https://www.brendangregg.com/perf.html)) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=1493s), 00:24:53).
3. Check the sample count: expect about rate × seconds × CPUs. At 49 Hz for 30 s on 16 CPUs, about 23,520 samples means the CPUs were fully busy. Under about 500 means the host was idle, so profile again under load ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY&t=1288s), 00:21:28).
4. Before you use the profile, check that no events were lost and that symbols resolve. A zero exit status and an existing perf.data prove nothing. Also confirm the target PID was not reused during the window (lab check pending) (Systems Performance 2e, ch. 13 perf, 13.4.1) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab)).
5. Summarize the samples as a flame graph rather than reading text (Step 3) (BPF Performance Tools, ch. 6 CPUs, 6.2.4).

```sh
# group 2
# overhead: timed sampling at a fixed rate x CPUs (99 Hz x 8 CPUs ~ 800 samples/s),
# plus perf.data writes and later post-processing; windows bounded
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -F 99 -a -g -- sleep 10
perf record -o $D/perf.data -F 99 -g -p PID -- sleep 10
perf record -F 99 -a -g -o $D/perf.data -- sleep 10
perf record -o $D/perf.data -e cycles:k -a -g -- sleep 10
perf record -o $D/perf.data -F 99 -a -e cpu-clock -g -- sleep 10
perf record -o $D/perf.data -F 99 -C N -g -- sleep 10
rm -r "$D"
```

- Sample at 99 or 49 Hz, never 100. A round rate falls into step with timer-driven work and can report a task at 0% or 100% (BPF Performance Tools, ch. 6 CPUs, 6.2.4) (Systems Performance 2e, ch. 13 perf, 13.9.2).
- The default event is the first available of `cycles:ppp`, `:pp`, `:p`, plain `cycles`, then the software event `cpu-clock`. That last one is common in VMs (Systems Performance 2e, ch. 13 perf, 13.9.2).
- `-a` is the default since 4.11 when no command is given. On some 3.x kernels `-p PID` spun perf at 100% CPU; on those kernels, use `-a` and filter afterwards (Systems Performance 2e, ch. 6 CPUs, 6.6.13) ([Linux perf Examples](https://www.brendangregg.com/perf.html)).
- `-p PID` covers that process's threads and the children it creates during the window. Children that already existed are missed, so for pre-forked workers use `-a` or `--cgroup` (lab check pending) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab)).
- When system time is high, sample only kernel-mode instructions with `perf record -e cycles:k -a` ([SCALE13x: Linux Profiling at Netflix](https://www.brendangregg.com/blog/2015-02-27/linux-profiling-at-netflix.html)).
- The kernel silently throttles sampling to `kernel.perf_event_max_sample_rate` and `perf_cpu_time_max_percent`. Check for lost events with `perf report -D | tail -20` (Systems Performance 2e, ch. 13 perf, 13.4.1).
- Sampling sees on-CPU time only. For blocked time, see methods/off-cpu (Systems Performance 2e, ch. 6 CPUs, 6.5.4).
- On busy hosts with many CPUs, BCC `profile` (4.9+) counts stacks in the kernel and costs less. Keep perf when you need per-sample timestamps for FlameScope or time slicing ([Linux 4.9's Efficient BPF-based Profiler](https://www.brendangregg.com/blog/2016-10-21/linux-efficient-profiler.html)) (BPF Performance Tools, ch. 6 CPUs, 6.3.8).
- For intermittent problems, record within the approved limit, or for 1 to 10 minutes once the user has approved that duration, and keep the `perf script` timestamps. Then open them in FlameScope. Round-the-clock profiling is usually unnecessary; Netflix captures roughly hourly ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU)).

## Step 3: read the output
- `perf report -n --stdio` runs to thousands or tens of thousands of lines. Never judge from the first screen, a `| head` or a `--percent-limit` cut. In one MySQL case, each top stack was under 3% (BPF Performance Tools, ch. 6 CPUs, 6.2.4) ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html)).
- Columns (Systems Performance 2e, ch. 13 perf, 13.10):
  - Overhead is the share of samples, and `-n` adds raw counts.
  - `[kernel.kallsyms]` means kernel code.
  - `[k]` marks kernel symbols and `[.]` marks user symbols.
- "Children" includes time in descendants, while "Self" covers the function alone. Children values overlap, so never sum them (Systems Performance 2e, ch. 13 perf, 13.10) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab)).
- Nested percentages are relative to the parent. Multiply along the path to get the absolute share ([perf CPU Sampling](https://www.brendangregg.com/blog/2014-06-22/perf-cpu-sample.html)).
- Since 4.4 the default is caller order while the Children column is on (the default); with `--no-children` the default is callee. `-g callee` gives the leaf-first view, and you should look at both (Systems Performance 2e, ch. 13 perf, 13.10) ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-report.txt).
- For a flat self-time list where each function appears once, use `--no-children -g none` (lab check pending) ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills)).
- `swapper` with `native_safe_halt` (or `cpu_idle`, `do_idle`, `intel_idle`) is the idle loop. Remove it, and state which baseline your percentages use (Systems Performance 2e, ch. 13 perf, 13.10) ([Flame Graph Search](https://www.brendangregg.com/blog/2015-08-11/flame-graph-search.html)).
- When citing a function, give its self share, caller path, event and scope. The denominator is samples of that event, not wall time ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab)) (Systems Performance 2e, ch. 13 perf, 13.10).
- Report unresolved frames as unresolved, and never guess names from raw addresses. An unresolved share of about 1% or more is a coverage gap to fix first (lab check pending) ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill)).
- For scripts, set the `perf script` fields with `-F` and keep `--header`, so parsing survives perf upgrades (Systems Performance 2e, ch. 13 perf, 13.11).
- Flame graphs (see techniques/flame-graphs): pipe `perf script` through `stackcollapse-perf.pl` and `flamegraph.pl` from a cloned FlameGraph repo, and keep the folded file to re-filter or diff later. Since 4.5, `perf report -g folded` skips the slow collapse step; use it with `--no-children` and threshold 0 ([Linux perf Examples](https://www.brendangregg.com/perf.html)) ([Linux 4.5 perf folded format](https://www.brendangregg.com/blog/2016-04-30/linux-perf-folded.html)).
- Since 5.8, perf has a built-in `perf script report flamegraph`, which needs Python scripting and the d3 template. In 2023 Gregg said he still uses his original scripts (Systems Performance 2e, ch. 13 perf, 13.11.1) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1459s), 00:24:19).
- To compare profiles, record before and after with the same `-F`, duration and scope. Render a differential flame graph with `difffolded.pl`, plus the reverse view with `--negate` ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html)).
- Profiles are only comparable when the event, stack mode, target and workload also match. A smaller share can simply mean other work grew, so compare raw counts too (lab check pending) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab)).
- `perf annotate --stdio` shows per-instruction percentages. It needs debuginfo, and the numbers are only trustworthy with precise sampling (see PMC sampling) (Systems Performance 2e, ch. 13 perf, 13.2) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf)).

```sh
# group 2
# overhead: post-processing reads and symbolizes every sample; can use a full CPU for seconds
# to minutes on large captures, so copy perf.data off busy hosts first
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf report -n --stdio
perf report -n --stdio -g callee
perf report -n --stdio --no-children -g none
perf report -D | tail -20
perf script --header -F comm,pid,tid,cpu,time,event,ip,sym,dso,trace > $D/out.stacks
perf report --stdio --no-children -n -g folded,0,caller,count -s comm > $D/folded.txt
./stackcollapse-perf.pl $D/out.stacks > $D/out.folded
grep -v cpu_idle $D/out.folded | ./flamegraph.pl > $D/cpu.svg
./difffolded.pl -n $D/before.folded $D/after.folded | ./flamegraph.pl > $D/diff.svg
perf diff $D/perf.before.data $D/perf.after.data
perf annotate --stdio
rm -r "$D"
```

## Fixing stacks and symbols

| Symptom | Cause | Fix |
|---|---|---|
| Hex addresses instead of names | Stripped binary, JIT code without a map, or no kallsyms | Install dbgsym/debuginfo packages, add a JIT map, check `CONFIG_KALLSYMS` ([perf CPU Sampling](https://www.brendangregg.com/blog/2014-06-22/perf-cpu-sample.html)) |
| Stacks 1-2 frames deep, `[unknown]`, or a detached tower ending in libc write/futex/epoll wrappers | Application or libc built without frame pointers | Build with `-fno-omit-frame-pointer`; Fedora and Ubuntu 24.04 ship frame pointers; else use dwarf or lbr ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) |
| Java stacks broken in perf | No frame pointers in JVM code | Add `-XX:+PreserveFramePointer` (JDK 8u60+) so perf can walk them ([Java Mixed-Mode Flame Graphs at Netflix, JavaOne 2015](https://www.brendangregg.com/blog/2015-11-06/java-mixed-mode-flame-graphs.html)) |
| JIT frames as hex or `[perf-PID.map]`, or a warning that the map is missing | No `/tmp/perf-PID.map` | Write a map (below); it must exist when `perf script` runs ([node.js Flame Graphs on Linux](https://www.brendangregg.com/blog/2014-09-17/node-flame-graphs-on-linux.html)) |
| Wrong JIT names in a long capture | Stale map after recompilation | Dump the map right after recording; distrust snapshots older than about 60 s (BPF Performance Tools, ch. 12 Languages, 12.3.4) |
| Deep Java towers not rooted at thread start | perf keeps only the top 127 frames by default | Raise `kernel.perf_event_max_stack` (tunable from 4.8) ([Java Warmup](https://www.brendangregg.com/blog/2016-09-28/java-warmup.html)) |
| Tall tower of repeated junk frames up to the frame limit | Self-referencing loop from a bad register | Treat that stack as invalid; one stray junk frame can be ignored ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) |
| Believable but wrong function name | Garbage RBP value | Fix frame pointers or use dwarf or lbr (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.8.1) |

Unwinder choices:
- **Frame pointers** are preferred. They usually cost under 1%, and 0 to 3% for Java. Rare outliers near 10% are not well understood, so measure on your own workload ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) ([Java Mixed-Mode Flame Graphs](https://www.youtube.com/watch?v=BHA65BqlqSk&t=2088s), 00:34:48).
- **`--call-graph dwarf`** is a fallback, not the default.
  - It copies a chunk of stack per sample and needs debuginfo.
  - It costs much more CPU and disk, and fits JIT runtimes poorly ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)).
  - Because each copy has a fixed size, deep stacks can come out truncated (lab check pending) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab)).
- **`--call-graph lbr`** is Intel only and usually reaches just 16 frames (Haswell) or 32 (Skylake), so keep it as a last resort (Systems Performance 2e, ch. 13 perf, 13.9.3).
- **ORC** walks kernel stacks on x86-64 since about 4.14 (not from Gregg's material: a note on later Linux changes, still to be confirmed), but covers the kernel only where built in; Ubuntu 6.8 uses the frame-pointer unwinder, not ORC (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8).
- **BPF tools cannot use dwarf or lbr.** When a BPF tool shows broken stacks, compare against `perf script`, which may resolve more frames ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=503s), 00:08:23) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.8).

- **Your own code.** Profile the optimized build with only `-g` added, never sanitizer or Valgrind builds, and resolve single addresses with `addr2line -f -i` (lab check pending) ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills)) ([caomengxuan666/perf-skills](https://github.com/caomengxuan666/perf-skills)).

JIT runtimes:
- **Java.** Two ways to get a symbol map:
  - jmaps (perf-map-agent), run right after recording as the JVM user. On large apps the dump can use over 1 s of CPU, mostly in the JVM (BPF Performance Tools, ch. 12 Languages, 12.3.4).
  - On JDK 17+, `jcmd PID Compiler.perfmap` (not from Gregg's material: a note on later Linux changes, still to be confirmed).

  async-profiler is an alternative that needs no frame pointers (BPF Performance Tools, ch. 12 Languages, 12.3.4).
- **Node.** Use `--perf-basic-prof-only-functions` rather than `--perf-basic-prof`, whose map can grow to gigabytes. Node 10+ also needs `--interpreted-frames-native-stack` (not from Gregg's material: a note on later Linux changes, still to be confirmed).
- **Python 3.12+.** Use `-X perf` (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8).

```sh
# group 2
# overhead: read-only; objdump and nm scan the binary and use some CPU for a few seconds
ls -l /tmp/perf-PID.map
sysctl kernel.perf_event_max_stack
objdump -d /lib/x86_64-linux-gnu/libc.so.6 | grep -c 'push   %rbp'
file BINARY
objdump --dwarf=info BINARY | grep -c DW_TAG
addr2line -e BINARY -f -i ADDR
```

```sh
# group 2
# overhead: jcmd VM.flags is a light JVM attach; dwarf copies stack per sample (large
# perf.data, keep to one PID and 10 s); lbr needs a PMU
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
jcmd PID VM.flags
perf record -o $D/perf.data -F 99 -p PID --call-graph dwarf -- sleep 10
perf record -o $D/perf.data -F 99 -a --call-graph lbr -- sleep 10
rm -r "$D"
```

```sh
# group 3
# writes /tmp/perf-PID.map and costs ~1 s of JVM CPU; rollback: rm /tmp/perf-PID.map
jmaps
jcmd PID Compiler.perfmap
# raise the stack cap; first note the current value with: sysctl kernel.perf_event_max_stack
sysctl -w kernel.perf_event_max_stack=1024
# rollback: sysctl -w kernel.perf_event_max_stack=OLDVALUE
```

## PMC sampling: which code causes misses or stalls
- `-e EVENT -c N` takes one sample, with its stack, every N events. Measure the rate with perf stat first, and avoid a small N on very frequent events (BPF Performance Tools, ch. 7 Memory, 7.2.3) ([Linux perf Examples](https://www.brendangregg.com/perf.html)).
- Starting values for N: about 10,000 for L1 misses and LLC loads, and 100 up to 10,000 for LLC misses depending on the rate ([Linux perf Examples](https://www.brendangregg.com/perf.html)) ([PMCs on the Cloud (meetup)](https://www.youtube.com/watch?v=86Wj_-pWcwE&t=4824s), 01:20:24).
- Skid puts samples on the wrong instruction, typically showing up as hits on every fourth NOP. Add `:p`, `:pp` or `:ppp` (PEBS on Intel, IBS on AMD) and confirm `precise_ip` with `-vv` (BPF Performance Tools, ch. 7 Memory, 7.2.3) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf)).
- If dmesg says PEBS was disabled for errata, installing current intel-microcode and rebooting fixes it ([Linux perf Examples](https://www.brendangregg.com/perf.html)).
- Hypervisors may block PMCs and PEBS. Lacking PEBS, instruction-level tools keep working, yet their per-instruction time is inaccurate ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=266s), 00:04:26).
- `perf stat -M TopdownL1` or `--topdown` splits cycles into frontend, backend, bad speculation and retiring where supported. Event names differ by CPU, so check `perf list` ([CacheKit](https://www.brendangregg.com/cachekit.html)).
- For CPI flame graphs, uncore events and raw codes, see techniques/pmcs.

```sh
# group 2
# overhead: one interrupt per N events; choose N from the perf stat rate; 5-10 s windows
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
dmesg | grep -i pebs
perf list
perf record -o $D/perf.data -e LLC-load-misses -c 10000 -a -g -- sleep 10
perf record -o $D/perf.data -e L1-dcache-load-misses -c 100000 -a -g -- sleep 5
perf record -o $D/perf.data -e cycles:pp -a -g -- sleep 10
perf record -o $D/perf.data -vv -e cycles:pp -a -- sleep 1
perf stat -M TopdownL1 -a -- sleep 10
rm -r "$D"
```

## Tracepoints and event profiles
- Find events with `perf list 'subsys:*'`. Tracepoint sets change between kernels; for example, `sock:inet_sock_set_state` appeared in 4.15, and `tcp:tcp_set_state` does not exist on 6.8 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8).
- Field names for `--filter` are in each event's `format` file, shown in the book as `/sys/kernel/debug/tracing/events/SUBSYS/EVENT/format` (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5).
- Tracepoints record every event. Software and hardware events silently sample at about 4000 Hz, so use `-c 1` to catch every one and confirm with `-vv` (Systems Performance 2e, ch. 13 perf, 13.5) (Systems Performance 2e, ch. 13 perf, 13.4.1).
- When tracing file system or disk events, write the `-o` output to a different file system. A feedback loop once reached 14M samples and 1.3 GB (BPF Performance Tools, ch. 8 File Systems, 8.2.4) (Systems Performance 2e, ch. 13 perf, 13.2).
- The comm and PID on an event belong to whatever task was on-CPU. Completion, writeback, readahead and TCP receive are asynchronous, so their stacks blame the wrong task (BPF Performance Tools, ch. 9 Disk I/O, 9.2.2) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=2724s), 00:45:24).
- To find who requests disk I/O, trace the issue side. On blk-mq, `block_rq_insert` can miss requests, so prefer `block_rq_issue` (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8).
- With stacks, many profile and trace event types can be drawn as flame graphs ([USENIX/LISA 2013 Blazing Performance with Flame Graphs](https://www.brendangregg.com/blog/2017-04-23/usenix-lisa-2013-flame-graphs.html)).

| Question | Event and filter |
|---|---|
| Short-lived process churn | `sched:sched_process_exec`; fork-only worker pools never exec ([Linux perf Examples](https://www.brendangregg.com/perf.html)) |
| Who issues disk I/O | `block:block_rq_issue -g`; add `rwbs ~ "*M*"` for metadata, `rwbs == "WS"` for sync writes, `nr_sector > 200` for large I/O (Systems Performance 2e, ch. 9 Disks, 9.6.5) ([Sudden Disk Utilization](https://www.brendangregg.com/blog/2016-09-03/sudden-disk-busy.html)) |
| Disk errors | `block:block_rq_complete --filter 'error != 0'`; the field was once named `errors` (BPF Performance Tools, ch. 9 Disk I/O, 9.3.8) ([perf Static Tracepoints](https://www.brendangregg.com/blog/2014-06-29/perf-static-tracepoints.html)) |
| What grows RSS | `page-faults -g`; the event is rare, so repeat short recordings or ask the user to approve 2 minutes or more; shows first touch, not what holds memory ([Linux perf Examples](https://www.brendangregg.com/perf.html)) ([llnode for Node.js Memory Leak Analysis](https://www.brendangregg.com/blog/2016-07-13/llnode-nodejs-memory-leak-analysis.html)) |
| What wakes kswapd | `vmscan:mm_vmscan_wakeup_kswapd -ag` (Systems Performance 2e, ch. 7 Memory, 7.5.10) |
| Why threads leave the CPU | `sched:sched_switch -g`; check CPU saturation first, since involuntary switches show random paths ([Java Mixed-Mode Flame Graphs at Netflix, JavaOne 2015](https://www.brendangregg.com/blog/2015-11-06/java-mixed-mode-flame-graphs.html)) |
| Who opens outbound connections | `syscalls:sys_enter_connect -g` (Systems Performance 2e, ch. 13 perf, 13.2) |
| Network paths | `net:net_dev_xmit`, `skb:consume_skb`, `tcp:tcp_retransmit_skb` (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| TLB shootdowns from mmap churn | Count `tlb:tlb_flush` ([Performance Analysis: new tools and concepts from the cloud 3](https://www.youtube.com/watch?v=KpHATWgSUcQ&t=43s), 00:00:43) |

```sh
# group 1
cat /sys/kernel/tracing/events/block/block_rq_complete/format
```

```sh
# group 2
# overhead: every matching event is copied to user space; run perf stat on the event first,
# filter in kernel, keep windows short, write output off the traced file system
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -e sched:sched_process_exec -a -- sleep 10
perf record -e block:block_rq_issue --filter 'rwbs ~ "*M*"' -a -g -o $D/perf.data -- sleep 10
perf record -e block:block_rq_complete --filter 'error != 0' -a -o $D/perf.data -- sleep 10
perf record -o $D/perf.data -e page-faults -a -g -- sleep 10
perf record -o $D/perf.data -e syscalls:sys_enter_connect -a -g -- sleep 10
perf record -o $D/perf.data -e sched:sched_switch -a -g -- sleep 1
perf script -i $D/perf.data
rm -r "$D"
```


## perf trace (syscalls without strace's cost)
- perf trace writes through per-CPU buffers. strace stops the target twice per syscall, and in tests that caused 73x to 442x slowdowns, so keep strace off busy production hosts (Systems Performance 2e, ch. 5 Applications, 5.5.4) ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html)).
- Start with `-s`, which gives a per-thread summary of syscall counts with min/avg/max times (in msec) and relative stddev, then narrow with `-e NAME` (Systems Performance 2e, ch. 5 Applications, 5.5.1) ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-trace.txt).
- `-s` times are elapsed times and include blocking. A large gap against CPU time means off-CPU waiting; for example, a 14 s vim startup was mostly nanosleep ([DTracing vim Latency](https://www.brendangregg.com/blog/2006-11-04/dtracing-vim-latency.html)).
- Before 4.19, `-e X` also traced all syscalls, so add `--no-syscalls` on old kernels. `--filter` needs 5.5+ (Systems Performance 2e, ch. 13 perf, 13.12.1).
- Argument decoding has been weaker than strace's: on 5.0, openat showed a pointer instead of the filename. It has since improved, for example by decoding signal names, so verify it on your version (BPF Performance Tools, ch. 8 File Systems, 8.2.4) ([Slack's Secret STDERR Messages](https://www.brendangregg.com/blog/2021-08-27/slack-crashes-secret-stderr.html)).

```sh
# group 2
# overhead: buffered tracing, far below strace but measurable at very high syscall rates; 10 s
timeout -s INT 10 perf trace -s -p PID
timeout -s INT 10 perf trace --duration 50 -p PID
timeout -s INT 10 perf trace -e mmap,munmap,madvise -p PID
timeout -s INT 10 perf trace -e 'sched:sched_process_*'
```

## perf sched and off-CPU
- `perf sched record` writes every scheduler event: 1.9 MB for 1 s on 8 CPUs, and 125 MB for 10 s on a busier system. Ring buffers can drop events, and the report notes any drops at the end (BPF Performance Tools, ch. 6 CPUs, 6.2.5) (Systems Performance 2e, ch. 6 CPUs, 6.6.13).
- `perf sched timehist` (4.10+) prints wait time, sch delay and run time per switch. `-w` adds wakeups, `-M` adds migrations and `-V` adds a per-CPU column ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html)).
- How to read timehist (BPF Performance Tools, ch. 14 Kernel, 14.3.2):
  - Large sch delay means CPU saturation or a quota (see resources/scheduler-and-locks).
  - Large wait time means blocking (see methods/off-cpu).
  - Large run time means CPU-bound work.
- `perf sched latency` gives each task's average and maximum delay. `perf sched map` shows switches only, not latency ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html)).
- On busy hosts, BPF `runqlat` and `runqlen` summarize in the kernel at far lower cost (BPF Performance Tools, ch. 6 CPUs, 6.2.5).
- Do not build off-CPU profiles by dumping scheduler events through perf: it cost 9% throughput and 224 MB in 10 s (about 6% for BPF), then `perf script` used about one CPU for 35 s ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:20:26). Use BCC `offcputime`; `perf record --off-cpu` needs a perf built with BPF skeletons, which Ubuntu's perf lacks (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8).
- `--filter 'prev_state == 0'` on `sched_switch` keeps only involuntary switches. The encoding of `prev_state` varies by kernel (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8).
- `perf lock contention` uses the newer `lock:contention_*` tracepoints and works without BPF; its `-b` mode is not built into Ubuntu perf (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). Classic `perf lock` needs CONFIG_LOCKDEP and CONFIG_LOCK_STAT ([Linux perf Examples](https://www.brendangregg.com/perf.html)).

```sh
# group 2
# overhead: perf sched dumps every scheduler event (MBs per second, possible drops);
# keep to 1 s and check the cs rate first with perf stat -e cs
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf sched record -o $D/perf.data -- sleep 1
perf sched timehist -i $D/perf.data -MVw
perf sched latency -i $D/perf.data
perf sched map -i $D/perf.data
perf lock contention -a -b -- sleep 5
perf record -o $D/perf.data --off-cpu -p PID -- sleep 10
rm -r "$D"
```

On Ubuntu 24.04, perf has no BPF skeletons, so `perf lock contention -b` fails and `--off-cpu` is ignored. Use `perf lock record -a -- sleep 5` then `perf lock contention`, and `offcputime-bpfcc -df -p PID 10` (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8).

## perf probe (kprobes, uprobes, USDT)
1. Inspect the target first: `-L FUNC` lists the lines you can probe, `-V FUNC` lists variables, and `-nv 'FUNC VAR'` is a dry run. All three need debuginfo (Systems Performance 2e, ch. 13 perf, 13.7.1) ([Kernel Line Tracing: Linux perf Rides the Rocket](https://www.brendangregg.com/blog/2014-09-11/perf-kernel-line-tracing.html)).
2. Add the probe with `perf probe --add`, then record it for a bounded window, optionally filtered on an argument (Systems Performance 2e, ch. 13 perf, 13.7.1) (Systems Performance 2e, ch. 13 perf, 13.2).
3. Remove the probe with `perf probe --del`, since probes stay installed until deleted ([Linux uprobe: User-Level Dynamic Tracing](https://www.brendangregg.com/blog/2015-06-28/linux-ftrace-uprobe.html)).

Notes:
- Per-hit cost on one system: kprobe about 76 ns, uprobe about 1.3 µs. Later 6.x kernels sped up uprobes, so re-measure. Avoid probing hot functions such as malloc system-wide (Systems Performance 2e, ch. 4 Observability Tools, 4.3.6) (not from Gregg's material: a note on later Linux changes, still to be confirmed).
- Without debuginfo, use processor-specific register aliases such as `bytes=%cx`. On x86_64 %di and %si hold the first two arguments, and `+0(%di):string` dereferences a pointer (Systems Performance 2e, ch. 13 perf, 13.7.1) (Systems Performance 2e, ch. 13 perf, 13.7.2).
- Rosetta-stone trick: run `-nv` on a host that has debuginfo, then reuse the register form in production. This only works on an identical build; on any other build the values are silently wrong ([Kernel Line Tracing: Linux perf Rides the Rocket](https://www.brendangregg.com/blog/2014-09-11/perf-kernel-line-tracing.html)).
- Internal functions change between kernels; for example, `do_sys_openat2` was added in 5.6, yet `do_sys_open` still exists on 6.8 as a wrapper. Prefer tracepoints (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8).
- perf checks uprobe instruction alignment. Raw misaligned uprobes can crash or corrupt the target ([Linux uprobe: User-Level Dynamic Tracing](https://www.brendangregg.com/blog/2015-06-28/linux-ftrace-uprobe.html)).
- For USDT, run `readelf -n BINARY`, then `perf buildid-cache --add BINARY`, then `perf probe sdt_PROVIDER:NAME`. Semaphore-guarded probes need Linux 4.20+ (Systems Performance 2e, ch. 13 perf, 13.7.3).

```sh
# group 2
# overhead: listing and dry runs only read debuginfo; recording costs per hit (kprobe ~76 ns,
# uprobe ~1 us or more); bounded windows
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf probe -l
perf probe -L tcp_sendmsg
perf probe -V tcp_sendmsg
perf probe -nv 'tcp_sendmsg size'
readelf -n BINARY
perf stat -e probe:tcp_sendmsg -a -- sleep 5
perf record -o $D/perf.data -e probe:tcp_sendmsg --filter 'size > 0' -a -g -- sleep 5
rm -r "$D"
```

```sh
# group 3
perf probe --add 'tcp_sendmsg size'
# rollback: perf probe --del tcp_sendmsg
perf probe -x /lib/x86_64-linux-gnu/libc.so.6 --add 'fopen filename=+0(%di):string'
# rollback: perf probe --del probe_libc:fopen
perf buildid-cache --add BINARY
perf probe sdt_PROVIDER:NAME
# rollback: perf probe --del sdt_PROVIDER:NAME; perf buildid-cache --remove BINARY
```

## Other subcommands
- `perf c2c record` followed by `perf c2c report` (4.10+) finds cache-line contention and false sharing (Systems Performance 2e, ch. 13 perf, 13.13) ([Linux perf Examples](https://www.brendangregg.com/perf.html)).
- Send the c2c report to a file, because it runs to thousands of lines ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills)). Then (lab check pending):
  - add `--full-symbols` so names are not truncated;
  - skip cache lines under about 5% of total HITM.
- `perf top -F 49 -ns comm,dso` gives a live profile without a data file. `perf top -C N` watches one CPU (Systems Performance 2e, ch. 13 perf, 13.2) ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=581s), 00:09:41).

```sh
# group 2
# overhead: c2c samples loads and stores (moderate) for 10 s; report and archive are
# post-processing that write files in /tmp or the current directory
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf c2c record -o $D/perf.data -a -- sleep 10
perf c2c report -i $D/perf.data --stdio --full-symbols > $D/c2c.txt
rm -r "$D"
```

## Containers, VMs and KVM hosts
- To profile one container from the host, use `--cgroup CGROUP` (`-G`) with `-a`. The book gives a cgroup v1 path, and on v2 the path differs, so check the sample count (see environments/containers-cgroups) (BPF Performance Tools, ch. 15 Containers, 15.2.7) (Systems Performance 2e, ch. 13 perf, 13.9.1).
- Container symbols: perf 4.14+ resolves binaries in the target's namespaces, but JIT maps sit in the container's /tmp under the container PID. If symbols fail, copy the map via `/proc/PID/root/tmp` and rename it to the host PID ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=1754s), 00:29:14) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2).
- perf inside Docker fails because the default seccomp profile blocks `perf_event_open`, and lowering paranoid does not help. Prefer profiling from the host, or grant CAP_PERFMON deliberately ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30)).
- Signs that a guest is using the software-timer fallback:
  - PMU messages in dmesg;
  - the cpu-clock warning from `perf record -v`;
  - `perf_swevent_hrtimer` appearing as an hrtimer callback.

  (BPF Performance Tools, ch. 6 CPUs, 6.2.4) (BPF Performance Tools, ch. 14 Kernel, 14.6)
- With that fallback, code running with IRQs disabled and hypervisor time are missing from the profile. Measure IRQ time separately with hardirqs and softirqs (see environments/cloud-and-vms) (BPF Performance Tools, ch. 6 CPUs, 6.2.4) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)).
- In 2017, Xen guests got only seven architectural PMC events, on dedicated hosts or types such as m4.16xl, while C5 exposed them all. Test with `perf stat -e cycles` and question odd output; one c5.18xl run showed 84.32 IPC ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA)).
- On a KVM host, `perf kvm stat live` breaks down VM exits. Skip HLT, which reflects only idle vCPUs, and chase IO_INSTRUCTION, EPT_VIOLATION and EXTERNAL_INTERRUPT (BPF Performance Tools, ch. 16 Hypervisors, 16.2) (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.1).

```sh
# group 1
cat /sys/devices/system/clocksource/clocksource0/current_clocksource
```

```sh
# group 2
# overhead: sampling as in Step 2, scoped to one cgroup; kvm stat traces exits (moderate); 10-30 s
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -F 99 -e cpu-clock --cgroup=CGROUP -a -g -- sleep 10
perf record -o $D/perf.data -v -F 99 -a -- sleep 1
timeout -s INT 10 perf kvm stat live
rm -r "$D"
```

## Overhead summary

Gregg's newest production budget is under 0.1% overhead, and it also weighs crash risk and customer data exposure ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=2027s), 00:33:47). Treat perf.data and `perf script` dumps as sensitive: keep them on trusted hosts and do not upload them as-is (lab check pending) ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill)).

## Diagnostic patterns

| Symptom | perf step | Reading |
|---|---|---|
| `native_queued_spin_lock_slowpath` or `osq_lock` hot | `perf record -a -g`, at up to 997 Hz for detail | The frames below the lock function name the contended lock (BPF Performance Tools, ch. 14 Kernel, 14.4.6) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) |
| BPF tool shows zero | `perf stat -e` on the same event | If perf counts events, the tool is broken; if both show zero, the event is not occurring (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.7) |
| Path costs X% of the flame graph | Fix it, then re-measure | X% is only the upper bound of the gain; one 10% tower gave 3% ([TensorFlow Library Performance](https://www.brendangregg.com/blog/2022-04-09/tensorflow-library-performance.html)) |

## Conflicts and changes
- **IPC thresholds.** The sources disagree:
  - Book (2020): under about 0.2 is stall-bound and over about 1 is instruction-bound (Systems Performance 2e, ch. 6 CPUs, 6.5.5).
  - 2017 blog: the split is at 1 ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html)).
  - 2018 talk: the thresholds are 0.2 and 2.0 ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=3367s), 00:56:07).
  - 2019 talk: 0.5 is poor and 1.5 healthy ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=149s), 00:02:29).
  - 2021 talk: production runs 0.2 to 0.8, with a ceiling around 1.5 ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=804s), 00:13:24).

  This file uses the book's thresholds with local calibration, plus the 2021 range as a dated note (Systems Performance 2e, ch. 6 CPUs, 6.5.5).
- **Default call-graph order.** The book and a 2016 blog say caller order since 4.4 (Systems Performance 2e, ch. 13 perf, 13.10). The undated perf page says callee ([Linux perf Examples](https://www.brendangregg.com/perf.html)). This file uses caller and tells you to view both (Systems Performance 2e, ch. 13 perf, 13.10).
- **perf trace -s output fields.** The book's `-s` output already lists per-thread syscall calls with total, min, avg and max msec plus stddev (%) (Systems Performance 2e, ch. 5 Applications, 5.5.1), matching the current perf-trace doc ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-trace.txt).
- **Folded report version.** The perf page says 4.4 ([Linux perf Examples](https://www.brendangregg.com/perf.html)); the blog and a 2017 talk say 4.5. This file uses 4.5 ([Linux 4.5 perf folded format](https://www.brendangregg.com/blog/2016-04-30/linux-perf-folded.html)).
- **perf sched timehist.** A blog and the perf page say 4.10+ ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html)). A 2018 talk says the "4.4 to 4.16 era" ([#Linux Performance 2018 - Brendan Gregg - #Percona Live 2018](https://www.youtube.com/watch?v=3jhl0v8MuDg&t=1105s), 00:18:25). This file uses 4.10 ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html)).
- **USDT in perf.** A 2015 blog calls it in development, with a 2017 note that recent kernels have it ([Hacking Linux USDT with Ftrace](https://www.brendangregg.com/blog/2015-07-03/hacking-linux-usdt-ftrace.html)); the perf page says 4.10+ ([Linux perf Examples](https://www.brendangregg.com/perf.html)). The book says semaphores need 4.20. This file gives 4.20 for semaphores and says to check (Systems Performance 2e, ch. 13 perf, 13.7.3).
- **Off-CPU via perf.** A 2015 blog uses `perf inject` on scheduler events ([Linux perf_events Off-CPU Time Flame Graph](https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html)). A 2016 talk says this was never usable in production ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:20:26). The website gives the measured cost ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)). This file uses offcputime or `--off-cpu` (not from Gregg's material: a note on later Linux changes, still to be confirmed).
- **Container symbols.** A 2017 talk says 4.14 fixed namespace lookup ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=1754s), 00:29:14). The 2020 book says perf now handles namespaces and calls map copying the older fix (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2). This file says to try recent perf first and copy maps only if it fails ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY&t=2423s), 00:40:23).
- **Cgroup profiling.** A 2017 talk calls `-G` unreliable ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)); the 2019 book recommends it. This file follows the book and adds a sample-count check (BPF Performance Tools, ch. 15 Containers, 15.2.7).
- **Frame-pointer cost.** The books say usually under 1% (BPF Performance Tools, ch. 2 Technology Background, 2.4). A 2024 blog reports rare ~10% outliers lacking a confirmed cause. A 2019 talk calls a 10% claim unproven ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=4384s), 01:13:04). This file says under 1% is typical and to measure ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)).
- **Counting cost.** The books call counting nearly free (BPF Performance Tools, ch. 2 Technology Background, 2.12). A 2018 blog shows disturbance above about 100k syscalls/s per CPU, and the perf page measured 2.5x on dd. This file says counting is cheap except at extreme rates ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html)).
- **strace slowdown figures.** The figures are over 100x (BPF Performance Tools, ch. 8 File Systems, 8.2.3), 442x ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html)) and 62x for `strace -c` ([Linux perf Examples](https://www.brendangregg.com/perf.html)). These come from different tests, so this file quotes 73x to 442x (Systems Performance 2e, ch. 5 Applications, 5.5.4).
- **perf trace as an strace replacement.** The 2019 book shows weak decoding on 5.0 (BPF Performance Tools, ch. 8 File Systems, 8.2.4). A 2019 talk says the replacement never happened. A 2021 blog shows signal decoding. This file uses perf trace for summaries and says to verify decoding ([Slack's Secret STDERR Messages](https://www.brendangregg.com/blog/2021-08-27/slack-crashes-secret-stderr.html)).
- **Uprobe cost.** It is about 1.3 µs (2020) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.7) and at least 1.2 µs (2022), and 6.x kernels improved it. This file says to re-measure (not from Gregg's material: a note on later Linux changes, still to be confirmed).
- **BPF via perf.** The perf page describes loading clang-compiled BPF ([Linux perf Examples](https://www.brendangregg.com/perf.html)). The BPF book notes that `perf record -e prog.c` was later removed. This file says to use BCC or bpftrace (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8).
- **Java symbol maps.** perf-map-agent and jmaps are the older route (BPF Performance Tools, ch. 12 Languages, 12.3.4). JDK 17+ `jcmd Compiler.perfmap` is newer. This file lists both and prefers jcmd where it is available (not from Gregg's material: a note on later Linux changes, still to be confirmed).
- **Frame pointers by default.** The books require rebuilding (BPF Performance Tools, ch. 2 Technology Background, 2.4). A 2024 blog says Fedora and Ubuntu 24.04 ship them. This file uses the 2024 status ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)).
- **Who issued the disk I/O.** The book and 2014 blogs say to trace `block_rq_insert` to find the originator (Systems Performance 2e, ch. 9 Disks, 9.6.5). The flame-graph pages and a 2022 talk say insert can miss requests on blk-mq. This file prefers `block_rq_issue` (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8).
