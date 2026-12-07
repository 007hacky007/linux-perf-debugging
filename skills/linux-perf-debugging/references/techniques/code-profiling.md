# Code profiling: from hot function to line and instruction, scaling, false sharing and hardware counters

## When to load this file
Load this file once triage has shown that a process or service is CPU-bound. It answers these questions:
- which function, source line or instruction is burning the CPU;
- why the program does not get faster with more threads or CPUs;
- whether threads are fighting over cache lines;
- whether the CPU is doing useful work or stalling;
- how to show the result as a flame graph, a differential flame graph or a time view.

General CPU triage is in resources/cpu, perf basics in techniques/perf, PMC background in techniques/pmcs, and flame graph reading rules in techniques/flame-graphs.

## Start here: readiness and choosing a flow

1. Confirm the target is CPU-bound first; see resources/cpu.
2. Check in this order: perf works, stacks walk, symbols resolve, PMCs work. Then test under load before trusting any output. ([Brendan Gregg - Linux Profiling at Netflix - SCALE 13x](https://www.youtube.com/watch?v=TnrXR6rYtQk&t=1894s), 00:31:34) ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo&t=1801s), 00:30:01)
3. Before recording, decide the event, the target (PID or cgroup), the rate and the duration. After recording, check for lost samples and for symbol coverage. ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill)) (Systems Performance 2e, ch. 13 perf, 13.4.1)
4. Pick a flow:

| Question | Flow |
|---|---|
| Which function, line or instruction is hot? | 1 |
| Why does adding threads or CPUs not help? | 2 |
| Are threads bouncing shared cache lines? | 3 |
| Is the CPU retiring work or stalling? | 4 |
| How do I show or compare results? | 5 |

```sh
# group 1
uname -r
cat /proc/sys/kernel/perf_event_paranoid
cat /proc/sys/kernel/perf_event_max_stack
ls -l /tmp/perf-PID.map
dmesg
```

- On Ubuntu, perf comes from `linux-tools-common` plus `linux-tools-$(uname -r)`. If the kernel is upgraded without the matching package, perf will not run. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)) (Systems Performance 2e, ch. 4 Observability Tools, 4.1.2)
- Ubuntu and Debian name the BCC tools with a `-bpfcc` suffix (for example `profile-bpfcc`, installed in `/usr/sbin`). (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Fedora and RHEL install them under `/usr/share/bcc/tools`. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Hardware events need a `perf_event_paranoid` value that allows them. A restrictive value blocks non-root access with an explicit error ("Access to performance monitoring and observability operations is limited"), as on Ubuntu where it is 4, so run perf with sudo. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) A container setting can also drop counts. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Lowering `perf_event_paranoid` is a host-wide security change, because kernel-level tracing access is equivalent to root. Ask the owner before changing it, and restore the original value afterwards ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills)). Over-broad tracing privileges expose the kernel and its buffers. ([part 1 (part 2)](https://www.youtube.com/watch?v=mwL_WXeH2IU&t=1617s), 00:26:57)
- Inside Docker, the default seccomp profile blocks `perf_event_open`. Profile from the host, or deliberately grant CAP_SYS_ADMIN (`docker run --cap-add sys_admin`). ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1947s), 00:32:27) ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=2003s), 00:33:23) CAP_SYS_ADMIN and CAP_PERFMON (`--cap-add perfmon`) allow `perf_event_open` in Docker, but CAP_SYS_PTRACE did not. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Do not hand out broad capabilities persistently. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Clone the FlameGraph repository to get `stackcollapse-perf.pl` and `flamegraph.pl`. ([Linux perf Examples](https://www.brendangregg.com/perf.html))

```sh
# group 3
git clone https://github.com/brendangregg/FlameGraph
sysctl -w kernel.perf_event_paranoid=VALUE
```
Rollback (ORIGINAL is the value read in the group 1 check):
```sh
# group 3
rm -rf FlameGraph
sysctl -w kernel.perf_event_paranoid=ORIGINAL
```

## Flow 1: from CPU profile to hot function, line and instruction

### 1a. Capture a profile

- Overhead: timed sampling costs a fixed number of samples per second, equal to the rate times the CPU count. At 99 Hz with frame pointers the cost is effectively negligible; DWARF unwinding and higher rates cost more. ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=2860s), 00:47:40) ([FreeBSD Off-CPU Flame Graphs](https://www.brendangregg.com/blog/2015-03-12/freebsd-offcpu-flame-graphs.html))
- `perf record` writes every sample to perf.data, and post-processing takes seconds of CPU. BCC `profile` (4.9+) counts stacks in the kernel and is cheaper. ([Linux 4.9's Efficient BPF-based Profiler](https://www.brendangregg.com/blog/2016-10-21/linux-efficient-profiler.html)) (BPF Performance Tools, ch. 6 CPUs, 6.3.8)
- Sample at 99 or 49 Hz, never 100 Hz, so sampling does not fall into step with timer-driven work. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.2) (Systems Performance 2e, ch. 6 CPUs, 6.5.4)
- Always pass `-F`. Without it, perf samples at about 4000 Hz per CPU and reports this only in `-vv` output, as `freq 1`. (Systems Performance 2e, ch. 13 perf, 13.4.1)
- A run without `-g` gives a cheap leaf-only profile, which is enough to rank self time. Add stacks when you need the ancestry. ([Java Package Flame Graph](https://www.brendangregg.com/blog/2017-06-30/package-flame-graph.html))
- Profile optimized release builds without ASAN or Valgrind. Both add large overhead and distort the profile; the community figures are 2-5x and 10-20x (lab check pending). ([caomengxuan666/perf-skills](https://github.com/caomengxuan666/perf-skills))

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -F 99 -g -p PID -- sleep 10
perf record -o $D/perf.data -F 99 -a -g -- sleep 10
perf record -o $D/perf.data -F 99 --call-graph dwarf -p PID -- sleep 10
perf record -o $D/perf.data -F 99 -e cpu-clock -g -p PID -- sleep 10
profile-bpfcc -F 99 -f -p PID 10 > $D/out.folded
rm -r "$D"
```

- The default event is the first available of `cycles:ppp`, `cycles:pp`, `cycles:p`, `cycles`, then the software event `cpu-clock` when PMCs are unavailable. (Systems Performance 2e, ch. 13 perf, 13.9.2)
- Under the `cpu-clock` fallback, code running with interrupts disabled is not sampled, so IRQ handlers and some scheduler paths are missing. (BPF Performance Tools, ch. 6 CPUs, 6.2.4) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
- Sanity check: the root sample count should be close to rate × seconds × busy CPUs. Far fewer means the target was idle, so profile again under load. ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY&t=1288s), 00:21:28)

### 1b. Validate stacks and symbols before reading anything

| Symptom | Cause | Fix |
|---|---|---|
| Stacks of one or two frames, flat "grass", roots not at `main`/`start_thread` | Frame pointers missing | Rebuild with `-fno-omit-frame-pointer`, or use `--call-graph dwarf`/`lbr` (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.8) ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo&t=1924s), 00:32:04) |
| Detached tower on `[unknown]` or ending at libc write/futex/pthread functions | libc built without frame pointers | Use a distro that enables frame pointers by default (Fedora, Ubuntu; 24.04 LTS has announced it) ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) |
| Hex addresses instead of names | Stripped binary, or kernel without kallsyms | Install `-dbg`/`-dbgsym`/`-debuginfo`; check CONFIG_KALLSYMS ([Linux perf Examples](https://www.brendangregg.com/perf.html)) (BPF Performance Tools, ch. 12 Languages, 12.2.1) |
| `[unknown]` JIT frames, or perf warns it cannot open the map | Missing or stale `/tmp/perf-PID.map` | Refresh the map as the JIT keeps compiling: snapshot it before and after, or use perf's timestamped symbol logs ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY&t=2412s), 00:40:12) |
| Towers cut at a fixed depth, orphan frames at far left | `kernel.perf_event_max_stack` (127 historically) | Raise to 1024; also pass `--max-stack 1024` to `perf script`/`perf report`, whose parsing default is 127 ([Java Warmup](https://www.brendangregg.com/blog/2016-09-28/java-warmup.html)) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=2142s), 00:35:42) ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-script.txt) ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-report.txt) |
| Plausible but wrong function names | Garbage RBP resolving to an unrelated symbol | Fix frame pointers, or use dwarf/lbr (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.8.1) (Systems Performance 2e, ch. 5 Applications, 5.6.2) |
| Tall tower of repeated junk frames reaching the depth limit | Random frame-pointer data that points to itself | The same fault adds a single junk frame when the data happens to be a valid pointer ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) |

- Measure the share of samples that did not resolve and report it as a coverage gap. Never guess function names from raw addresses. ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill)) ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html))
- C/C++: add `-g` to the existing optimization flags, plus `-fno-omit-frame-pointer` and `-mno-omit-leaf-frame-pointer`. Change nothing else, or the hotspots move. The frame-pointer cost is usually under 1%. (Systems Performance 2e, ch. 5 Applications, 5.6.2) ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))
- `%rbp` can serve as the frame pointer for walking stacks, handled in each function's prologue and epilogue, though the x86-64 ABI makes this use optional. ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html))
- `file` reports whether a binary is stripped and `readelf -s` lists its symbols. Stripping drops `.symtab`, so the binary's own local functions disappear. (BPF Performance Tools, ch. 12 Languages, 12.2.1)
- `--call-graph lbr` is Intel-only and shallow: 16 frames on Haswell, 32 on Skylake. That is too shallow for flame graphs, and it needs PMU access. (Systems Performance 2e, ch. 13 perf, 13.9.3) ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html))
- The kernel throttles the sampling rate and drops events to protect itself. Limits include `kernel.perf_event_max_sample_rate` and `kernel.perf_cpu_time_max_percent`; check lost events with `perf report -D | tail -20`. (Systems Performance 2e, ch. 13 perf, 13.4.1)
- Java: run with `-XX:+PreserveFramePointer` (JDK 8u60+). The flag only takes effect at startup, so verify it with `jcmd PID VM.flags`. ([Java Performance Analysis on Linux with Flame Graphs](https://www.brendangregg.com/Slides/JavaOne2016_JavaFlameGraphs.pdf)) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=2658s), 00:44:18)
- Java symbols come from `/tmp/perf-PID.map`, written by perf-map-agent (`jmaps`) or by `jcmd PID Compiler.perfmap` on JDK 17+. Write the map right after recording, because the JIT keeps moving code. ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html)) ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY&t=2299s), 00:38:19)
- A Java map dump can use over 1 s of CPU, mostly inside the JVM. On busy hosts, distrust maps taken more than about 60 s from the samples. (BPF Performance Tools, ch. 12 Languages, 12.3.4)
- Inlining hides up to about two of every three Java frames. Disabling it with `-XX:-Inline` shows many more frames but can be 80% slower. ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=2060s), 00:34:20) Inlined flame graphs often make enough sense. Alternatives are perf-map-agent's unfoldall option or tuning `MaxInlineSize`/`InlineSmallCode`. ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k))
- async-profiler is a common Java alternative. It needs no frame pointers and avoids safepoint bias. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Node.js: prefer `--perf-basic-prof-only-functions`, because the map from the full flag grew to gigabytes. Node 10+ also needs `--interpreted-frames-native-stack`. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Python 3.12+ emits perf maps with `-X perf`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Go has kept frame pointers by default for years. (not from Gregg's material: a note on later Linux changes, still to be confirmed) ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html))
- Containers: perf from about 4.14 resolves symbols in the target's namespaces. Older perf needs the binaries copied out and the map renamed to the host PID. ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=1759s), 00:29:19) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1389s), 00:23:09)

Overhead: brief.
```sh
# group 2
jcmd PID VM.flags
file BINARY
readelf -s BINARY
objdump -d BINARY
perf report -D | tail -20
```

The sysctl raises the stack cap, added because Netflix production stacks go about a thousand frames deep. The NMI concern was about proposed extra work finding the function start while walking stacks in the NMI handler; the NMI path already does a lot, so the idea was to defer the lookup. ([BPF observability tools update](https://www.youtube.com/watch?v=R3g9BdbfwnE&t=635s), 00:10:35)
```sh
# group 3
jmaps
jcmd PID Compiler.perfmap
sysctl -w kernel.perf_event_max_stack=1024
```
Rollback (remove the map only after `perf script` has run; ORIGINAL is the value read in the group 1 check):
```sh
# group 3
rm /tmp/perf-PID.map
sysctl -w kernel.perf_event_max_stack=ORIGINAL
```

### 1c. Find the hot function

- Prefer a flame graph (Flow 5) over `perf report` text. In one example the text ran to over 8,000 lines, and its first two stacks covered only about 3% of samples. ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html)) In another, the full perf report output was about six thousand lines. (BPF Performance Tools, ch. 6 CPUs, 6.2.4)
- CPU Profile Method: understand every component that takes more than about 1% of samples, not just the top few. ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
- In `perf report`, Self is time in the function alone and Children includes its descendants. Read both: `--no-children` ranks by self time, and Children finds expensive subtrees. (Systems Performance 2e, ch. 13 perf, 13.10) ([Linux 4.5 perf folded format](https://www.brendangregg.com/blog/2016-04-30/linux-perf-folded.html))
- Caller order is the default when the Children column is shown (itself the default, since Linux 4.4); with `--no-children` the default order is callee. `-g callee` gives a leaf-first view; read both orders. (Systems Performance 2e, ch. 13 perf, 13.10) (Systems Performance 2e, ch. 6 CPUs, 6.6.13) ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-report.txt)
- In the default `graph` mode, call-graph percentages are absolute. Only `fractal` mode (`-g fractal`) shows them relative to the parent; there, multiply down the tree: 20.97% × 63.94% is about 13.4% absolute. ([perf CPU Sampling](https://www.brendangregg.com/blog/2014-06-22/perf-cpu-sample.html)) ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-report.txt)
- `perf report` rows carry a `[k]` or `[.]` marker; in one example the top row was `swapper` in `native_safe_halt`. (Systems Performance 2e, ch. 13 perf, 13.10)
- A frame's width is the most you could gain by removing it, not a forecast. A 10% page-fault tower yielded about a 3% win. ([TensorFlow Library Performance](https://www.brendangregg.com/blog/2022-04-09/tensorflow-library-performance.html))
- When the hot leaf is generic (memcpy, a spin lock), walk down to the caller that owns the work and fix it there. ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=1367s), 00:22:47) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=886s), 00:14:46)
- Kernel time is not always caused by user code. In one case ZFS ARC reclaim ate over 30% of CPU capacity on hosts that did not use ZFS, with 38% of total CPU time in the kernel. ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=2161s), 00:36:01) ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html))

Overhead: post-processing only, which costs seconds of CPU on large /tmp/perf.data files. ([Linux 4.9's Efficient BPF-based Profiler](https://www.brendangregg.com/blog/2016-10-21/linux-efficient-profiler.html))
```sh
# group 2
perf report -n --stdio --no-children
perf report -n --stdio -g callee
perf report --stdio --no-header -F +srcfile,srcline
timeout 10 perf top -p PID
```
- The srcfile and srcline fields add source locations to each row. They need debuginfo (lab check pending). ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))

### 1d. Slow per call, or just called often?

- Sampling cannot separate a slow function from a frequent one. Measure the call rate: about 500k calls per second means the function is simply called a lot. (BPF Performance Tools, ch. 6 CPUs, 6.3.12) ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html))
- A profile names functions but not the objects being processed. Add custom tracing for filenames or requests when that context matters. (BPF Performance Tools, ch. 6 CPUs, 6.1.3)
- Overhead: about 76 ns per kprobe hit and about 1.3 µs per uprobe hit on one measured system. Count briefly, and do not uprobe very hot user functions for long. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.6) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.2)

```sh
# group 2
timeout 10 funccount -i 1 FUNCTION
funccount -d 5 'BINARY:FUNCTION'
```

### 1e. From function to source line and instruction

1. Record a precise cycles event on the target, then confirm `precise_ip` in the `-vv` output ([Linux perf Examples](https://www.brendangregg.com/perf.html)). Instruction-level profiling relies on PEBS to see time in the right instruction. ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=255s), 00:04:15)
2. Run `perf annotate --stdio` on the hot function. It shows per-instruction percentages and needs debuginfo. Source is interleaved with the assembly by default (`--source`); `-l` prints matching source lines and may be slow (lab check pending). (Systems Performance 2e, ch. 13 perf, 13.2) ([Linux perf Examples](https://www.brendangregg.com/perf.html)) ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills)) ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-annotate.txt)
3. Look for a single instruction carrying most samples. In one case 85% sat on one `div`, so a "CPU benchmark" was really a divide benchmark. ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=152s), 00:02:32)
4. When matching a source constant C in the disassembly, also search for C-1 in decimal and hex, because gcc may rewrite `< C` as `<= C-1`. ([Compilers: Let Me Obfuscate That For You](https://www.brendangregg.com/blog/2014-04-27/let-me-obfuscate-that-for-you.html))
5. `addr2line -e BINARY -f -i ADDR` maps a hot address to its function and inline chain (lab check pending). ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))
6. For timestamped per-instruction flow, use Intel PT. The output is huge (one `date` run gave over 260k lines), so scope it tightly. (Systems Performance 2e, ch. 13 perf, 13.13) ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=742s), 00:12:22)

Overhead: precise sampling at default rates is low. Intel PT generates enormous traces, so use it only on a short command. (Systems Performance 2e, ch. 13 perf, 13.13) ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=742s), 00:12:22)
```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -e cycles:pp -g -p PID -- sleep 10
perf record -o $D/perf.data -vv -e cycles:pp -p PID -- sleep 1
perf annotate -i $D/perf.data --stdio FUNCTION
perf annotate -i $D/perf.data --stdio -l FUNCTION
addr2line -e BINARY -f -i ADDR
perf record -o $D/perf.data -e intel_pt//u -- COMMAND
perf script -i $D/perf.data --insn-trace --xed
rm -r "$D"
```

Traps:
- Without precise sampling, skid places samples after the causing instruction. A NOP-loop test showed hits on only every fourth NOP. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=1882s), 00:31:22) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf))
- Hypervisors can block PMCs and PEBS. Without PEBS, instruction-level tools still work, but the time shown per instruction is inaccurate. ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=266s), 00:04:26)
- If `dmesg` says PEBS was disabled because of CPU errata, install current intel-microcode and reboot. ([Linux perf Examples](https://www.brendangregg.com/perf.html))
- Rebuilding at a lower optimization level to get better stacks can change behavior enough to hide the problem. (Systems Performance 2e, ch. 5 Applications, 5.3.1)

## Flow 2: scaling analysis when more threads or CPUs do not help

1. Run at 1 and N threads under identical load, with per-CPU utilization visible. Single-threaded results mislead on multi-CPU boxes. (Systems Performance 2e, ch. 6 CPUs, 6.5.11)
2. Look for the serial part: one CPU at 100% user time in `mpstat -P ALL 1` while the others are mostly idle. Then profile it. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.4) A single-threaded workload saturates one CPU and is worth investigating (Legacy (Solaris) mpstat example: one CPU at 100% system time, 0% idle). ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=562s), 00:09:22)
3. If one thread takes most samples, the work is serialized. In one case a single mysqld thread took about 55 of 99 samples. (BPF Performance Tools, ch. 13 Applications, 13.2.4)
4. In `perf script` output, a long run of samples from one CPU while the other CPUs are absent means a single thread is doing work everyone else waits on. ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=277s), 00:04:37)
5. Bound the gain. Spending 90% of time runnable means CPU saturation, and fixing it could give an estimated 10x speedup. ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=2349s), 00:39:09) A thread 80% blocked on a lock could run five times faster without that contention. ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:02:11)
6. Run the fewer-CPUs experiment with `taskset`. If throughput rises, suspect lock contention; it doubled on 1 CPU versus 72 in one case and rose 28x in another. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1573s), 00:26:13) ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2267s), 00:37:47)
7. Confirm with lock evidence (table below), then fix the locking. Pinning is a diagnostic or a stopgap, not the fix. ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2267s), 00:37:47) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1638s), 00:27:18)
8. If there is no lock evidence, check hardware limits. Hyperthread siblings contend above about 50% busy, and memory bandwidth, NUMA and false sharing all cap scaling. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=84s), 00:01:24) ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=604s), 00:10:04)

- Sweep core counts with `taskset -c` (1, 2, nproc/4, nproc/2, nproc). The first step that scales below about 0.80 per core of ideal is the profiling target. A 1-versus-N throughput ratio under 1.05 means the workload is not threaded (lab check pending). ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))
- Record compared profiles identically, with the same rate, duration and scope. ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html)) `-a` profiles all processes; `-p PID` profiles one PID but is broken on some older kernels. ([Java Performance Analysis on Linux with Flame Graphs](https://www.brendangregg.com/Slides/JavaOne2016_JavaFlameGraphs.pdf))
- Spreading work over more cores can make things worse, because it lowers cache hit rates and adds interconnect traffic. ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html))
- Some runtimes cap themselves: Node.js uses little more than about two CPUs. ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=924s), 00:15:24)
- Lock hold time near 100% means someone always holds the lock, so running things in parallel will not work. ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=2113s), 00:35:13)
- For container CPU quotas, see environments/containers-cgroups.

| Lock evidence | Where | Meaning |
|---|---|---|
| `native_queued_spin_lock_slowpath`, `_raw_spin_lock*` (BPF Performance Tools, ch. 14 Kernel, 14.4.6) or `osq_lock` near the top of a CPU profile | perf record / perf top (spinning shows up in profiles, e.g. `perf record -a -g -F 997`) | Kernel lock spinning; parent frames name the lock ([mpstat Key Fields](https://www.youtube.com/watch?v=6IAzaPFpIG4&t=473s), 00:07:53) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) |
| futex or `pthread_cond_wait` towers in off-CPU stacks | offcputime | User lock waits, or simply idle workers (BPF Performance Tools, ch. 13 Applications, 13.2.5) ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) |
| Long wait tail on one lock address, then long hold times | pmlock.bt / pmheld.bt | Contended pthread mutex and its holding code path (BPF Performance Tools, ch. 13 Applications, 13.2.14) |
| Contended kernel locks with stacks | `perf lock contention` (lock:contention_* tracepoints) | Kernel contention summary on newer kernels (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| High IPC while throughput stays flat | perf stat | Spinning, not useful work ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8)) |
| Faint single-CPU stripe in a subsecond heat map | FlameScope | Global lock; select the stripe to see the holder ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2572s), 00:42:52) |

```sh
# group 1
mpstat -P ALL 1 5
pidstat -t -p PID 1 5
taskset -cp PID
```

- Overhead: `offcputime` hooks every context switch and can exceed 5% on busy hosts. Check the switch rate first, filter by PID, and keep runs short. (BPF Performance Tools, ch. 13 Applications, 13.2.5) ([BPF observability tools update](https://www.youtube.com/watch?v=R3g9BdbfwnE&t=1535s), 00:25:35)
- Writing the same switch events to perf.data cost 9% throughput (spikes to 12%) and 224 MB in 10 s, plus about 35 s of one CPU for `perf script`. The BPF summary cost about 6%. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
- Overhead: the uprobes behind pmlock and pmheld can slow the application 2x or more. Filter by PID and keep runs brief. (Systems Performance 2e, appendix A USE Method: Linux) (BPF Performance Tools, ch. 13 Applications, 13.2.14)
- `perf lock contention -b` is BPF-based and needs a perf built with BPF skeletons. Ubuntu 24.04's 6.8 perf lacks them ("no BUILD_BPF_SKEL=1"), so use `perf lock record -a -- sleep 10; perf lock contention` instead. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
sudo perf lock contention -a -b -- sleep 10
offcputime -df -p PID 10 > $D/off.folded
timeout -s INT 10 pmlock.bt PID
timeout -s INT 10 pmheld.bt PID
rm -r "$D"
```

- Idle pool threads waiting in `pthread_cond_wait` or futex are not contention, so futex counts alone prove nothing. Grep the folded stacks for a request-path frame before blaming a lock. (BPF Performance Tools, ch. 13 Applications, 13.1.4) (BPF Performance Tools, ch. 13 Applications, 13.2.7) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=1947s), 00:32:27)
- Off-CPU stacks show where a thread waited, not who held the lock. Use `offwaketime` or `wakeuptime` to see the waker. (BPF Performance Tools, ch. 14 Kernel, 14.4.2) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=2377s), 00:39:37)

Fewer-CPUs experiment:
```sh
# group 3
taskset -cp 0 PID
```
Rollback (CPULIST is the list printed by the group 1 `taskset -cp PID`):
```sh
# group 3
taskset -cp CPULIST PID
```

## Flow 3: false sharing and cache-line contention

When to use: adding CPUs does not raise throughput, threads write shared data, or IPC is low with backend stalls dominant. ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=2108s), 00:35:08) ([Linux perf Examples](https://www.brendangregg.com/perf.html))

1. Check PMC access first (Flow 4, step 1).
2. Record cache-to-cache transfers for a short window under real load, then read the report. `perf c2c` needs Linux 4.10 or later. (Systems Performance 2e, ch. 13 perf, 13.13) (Systems Performance 2e, ch. 3 Operating Systems, 3.4.1)
3. Map the hottest lines to data structures and code.
4. Fix the layout, then re-measure throughput at N threads and IPC. Use IPC as the before/after check. (Systems Performance 2e, ch. 6 CPUs, 6.6.13)

Overhead: no figure given; keep the window near 10 s.
```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf c2c record -o $D/perf.data -a -- sleep 10
perf c2c report -i $D/perf.data
perf c2c report -i $D/perf.data --full-symbols --stdio --double-cl > $D/c2c_report.txt
perf mem record -o $D/perf.data -- COMMAND
perf mem report -i $D/perf.data
rm -r "$D"
```

- Always redirect the stdio report to a file, because it runs to thousands of lines. `--double-cl` groups lines by 128 bytes, and `--full-symbols` avoids truncated names (lab check pending). ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))
- In the Shared Data Cache Line Table, read Tot Hitm, LclHitm and RmtHitm, and skip lines under about 5% of Tot Hitm. The Pareto block gives the offset, symbol and source line for each access (lab check pending). ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))
- `perf mem record` profiles a command's memory accesses, and `perf mem report` summarizes them. (Systems Performance 2e, ch. 7 Memory, 7.5.10)
- Fixes: pad each hot lock to its own cache line, and give a hash table of locks at least as many buckets as CPUs. (Systems Performance 2e, ch. 5 Applications, 5.2.5)
- Adjacent locks on one cache line cause coherency traffic. Splitting a lock into a hashed array works: ZFS L2ARC hashes buffers across 256 locks. ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=2174s), 00:36:14)

| c2c signal (lab check pending) | Category | Fix |
|---|---|---|
| Different offsets on one hot line from different threads | False sharing | Pad or separate the fields ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills)) (Systems Performance 2e, ch. 5 Applications, 5.2.5) |
| `lock cmpxchg`/`lock xchg` in a tight loop above about 10% of samples | Test-and-set spin | Test-and-test-and-set ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills)) |
| `lock xadd`/`add`/`inc` on a counter whose result is ignored | Statistics counter | Per-CPU or per-thread counters ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills)) |
| Same offset, genuinely shared data | True sharing | Atomics, RCU for read-mostly data, finer or reader/writer locks ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills)) |

## Flow 4: asking the hardware a question with PMCs

Background: see techniques/pmcs.

### Step 1: check availability
- `<not supported>` for cycles, instructions and branches means the hypervisor blocks PMC access from guests. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw&t=254s), 00:04:14) `<not supported>` also appears for stalled-cycles-frontend and stalled-cycles-backend, which are outside the architectural set; the architectural PMCs are exposed on dedicated hosts. ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) In a KVM guest on the lab system, cycles and instructions counted, while `<not supported>` applied to LLC and stalled-cycles events. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Many Nitro and metal instance types now expose more. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- A dmesg line saying only software events are available means the guest has no hardware counters. ([Sloth Cloud Instance](https://www.brendangregg.com/blog/2018-05-19/sloth-cloud-instance.html))
- All PMCs are available on a c5.18xl, as its `perf stat` output showed. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA))
- Xen guests cannot access the CPU counters, which complicates low-level CPU profiling. ([From Clouds to Roots: Performance Analysis at Netflix](https://www.brendangregg.com/blog/2014-09-27/from-clouds-to-roots.html))

Overhead: counting mode is near zero. (BPF Performance Tools, ch. 2 Technology Background, 2.12.1) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.9)
```sh
# group 2
perf stat -e cycles,instructions -p PID -- sleep 10
perf list
```

### Step 2: choose events
- `perf list` shows hardware, cache, kernel PMU and vendor groups, including uncore. "(Precise event)" marks events with PEBS support. (Systems Performance 2e, ch. 13 perf, 13.3)
- Names vary by microarchitecture. Use raw `rUUEE` or `cpu/event=..,umask=../` codes from vendor manuals when a name is missing or its value looks wrong. (Systems Performance 2e, ch. 13 perf, 13.4)
- Intel architectural raw codes: `r003c` cycles, `r00c0` instructions, `r013c` reference cycles, `r4f2e`/`r412e` LLC references/misses, `r00c4`/`r00c5` branches/mispredicts. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw))
- Before trusting an unfamiliar event, calibrate it with synthetic workloads of known behavior (register loop, sequential reads, strided reads). ([AMD64 PICs, CPI](https://www.brendangregg.com/blog/2007-02-27/amd64-pics.html))

### Step 3: count, and avoid or spot multiplexing
- Only a fixed number of PMC registers (perhaps as few as six) can be used at once; if you request more events, perf cycles through the sets automatically (Systems Performance 2e, ch. 4 Observability Tools, 4.3.9). The AMD Opteron measures only four at a time. ([AMD64 PICs, CPI](https://www.brendangregg.com/blog/2007-02-27/amd64-pics.html))
- `perf stat` can print a percentage in parentheses next to a count, for example 62.35%. (BPF Performance Tools, ch. 6 CPUs, 6.2.2)
- There is no ideal way around the counter limit; shuffle measurements between different sets of events. Legacy (Solaris): CacheKit measured I$, D$ and E$ hit statistics one by one. ([AMD64 PICs, CPI](https://www.brendangregg.com/blog/2007-02-27/amd64-pics.html)) ([CacheKit](https://www.brendangregg.com/cachekit.html))
- Brace groups such as `{instructions,cycles}` are scheduled together, so their ratio comes from the same time slices. `<not counted>` means a group never got a counter; split it (lab check pending). ([SiyuanSun0736/perf_skill](https://github.com/SiyuanSun0736/perf_skill))
- `-r N` repeats a command N times and reports the mean and stddev. ([Linux perf Examples](https://www.brendangregg.com/perf.html))
- `:u` and `:k` restrict counting to user or kernel mode. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) For kernel-heavy work such as NFS, count kernel code as well as user code, for example to measure kernel CPI. ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html))
- With `-I`, each row covers only that interval, and the last row is a partial interval. (Systems Performance 2e, ch. 13 perf, 13.8.2)

Overhead: counting mode, near zero.
```sh
# group 2
perf stat -d -p PID -- sleep 10
perf stat -e '{instructions,cycles},{branches,branch-misses}' -p PID -- sleep 10
perf stat -e cycles:u,instructions:u -p PID -- sleep 10
perf stat -e cycles:k,instructions:k -p PID -- sleep 10
perf stat -e L1-dcache-load-misses,LLC-loads,LLC-load-misses,dTLB-load-misses -p PID -- sleep 10
perf stat -e L1-icache-load-misses,branches,branch-misses -p PID -- sleep 10
perf stat -r 5 -e cycles,instructions -- COMMAND
perf stat --topdown -I 1000 -a -- sleep 10
perf stat -M TopdownL1 -a -- sleep 10
```

### Step 4: read IPC

| IPC | Reading | Next step |
|---|---|---|
| Below ~0.2 | Stall-bound, usually memory; a faster clock only adds stall cycles | Cache, TLB and NUMA counters; sample misses (Systems Performance 2e, ch. 6 CPUs, 6.5.5) (Systems Performance 2e, ch. 6 CPUs, 6.3.7) |
| ~0.2 to ~0.8 | Typical of production in 2021 talks; about 0.6 suggests roughly 2x headroom | Top-down breakdown, cache misses ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=804s), 00:13:24) |
| Above ~1 | Instruction-bound | Profile and remove work (Flow 1) (Systems Performance 2e, ch. 6 CPUs, 6.5.5) |
| High while throughput is flat | Spinning or busy-waiting | Lock analysis (Flow 2) ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) (Systems Performance 2e, ch. 6 CPUs, 6.3.7) |

- Thresholds depend on the processor. Calibrate with a known memory-bound and a known instruction-bound workload, and compare IPC with retire width: 0.78 on a 4-wide core is about 20% of peak. (Systems Performance 2e, ch. 6 CPUs, 6.5.5) ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html))
- Ignore CPI on CPUs that are less than about 5% busy, where it is noise. ([AMD64 PICs, CPI](https://www.brendangregg.com/blog/2007-02-27/amd64-pics.html))
- IPC works as a before/after check: a NUMA tuning raised it from 0.72 to 0.89, matching a 20-30% throughput gain. (Systems Performance 2e, ch. 6 CPUs, 6.6.13)

### Step 5: top-down and stall breakdown
- `--topdown` or `-M TopdownL1` splits cycles into retiring, bad speculation, frontend-bound and backend-bound. It needs more than the seven architectural counters. ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw))
- `stalled-cycles-frontend/backend` often read as unsupported on Intel, so do not depend on them. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw))
- If backend-bound dominates, sample L1 and LLC misses with stacks and try `perf c2c`. Frontend-bound points to fetch, decode, i-cache or code layout. ([Linux perf Examples](https://www.brendangregg.com/perf.html)) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))

### Step 6: caches, TLB and branches
- The gap between L1 misses and LLC misses shows what L2 and L3 contribute. LLC misses approximate main-memory loads, and dTLB misses compare the working set with TLB reach. (Systems Performance 2e, ch. 6 CPUs, 6.6.13)
- Aim for an LLC hit ratio near 99%; 77% is poor. ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=1443s), 00:24:03)
- A branch-mispredict rate of about 1-1.5% was observed in production. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw)) ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) Much higher deserves sampling to find the code. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw)) Branch-misses were 3.12% for a software build and 0.17% for a no-op loop. ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html))
- High L1 i-cache misses suggest a large code footprint (JIT, heavy inlining). Relaxing Java inlining once gained about 5%. ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo&t=2422s), 00:40:22)
- A worst-case KPTI test without pcid showed IPC falling from 0.86 to 0.10. ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html)) In a stress test with the worst KPTI overhead, about 27% of cycles were in DTLB walks and 22% in ITLB walks; if production shows similar numbers, direct tuning toward the TLB. (BPF Performance Tools, ch. 6 CPUs, 6.2.2)

Overhead: counting mode.
```sh
# group 2
perf stat -e cycles,dtlb_load_misses.walk_active,itlb_misses.walk_active -a -- sleep 10
```

### Step 7: sample on counter overflow to find the code
1. Measure the event's rate with `perf stat` before choosing a period. (BPF Performance Tools, ch. 7 Memory, 7.2.3)
2. Choose `-c` so samples stay modest. Sources range from about 100 to 20,000 for LLC misses and use about 10,000 for L1 misses or LLC loads; derive the period from the measured rate. ([Linux perf Examples](https://www.brendangregg.com/perf.html)) ([PMCs on the Cloud (meetup)](https://www.youtube.com/watch?v=86Wj_-pWcwE&t=4824s), 01:20:24)
3. A small `-c` on a frequent event produces enough samples to disturb the workload, so increase the period. (BPF Performance Tools, ch. 7 Memory, 7.2.3)
4. Add `:p` or `:pp` where supported, so the instruction pointer is not skewed by skid. (BPF Performance Tools, ch. 7 Memory, 7.2.3) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=2110s), 00:35:10)
5. Render the result as a flame graph of the code paths that lead to the misses. ([Java Mixed-Mode Flame Graphs at Netflix, JavaOne 2015](https://www.brendangregg.com/blog/2015-11-06/java-mixed-mode-flame-graphs.html))

Overhead: one interrupt per N events. Stacks cost more than the instruction pointer alone. ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html))
```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -e LLC-load-misses -c 10000 -g -p PID -- sleep 10
perf record -o $D/perf.data -e L1-dcache-load-misses:pp -c 100000 -g -p PID -- sleep 10
perf record -o $D/perf.data -e mem_load_retired.l3_miss -c 50000 -a -g -- sleep 10
perf report -i $D/perf.data -n --stdio
rm -r "$D"
```

### Step 8: rule out clock rate
- Compare `cycles` with `ref-cycles`, or read turbostat `Bzy_MHz`. An apparent 1.8x efficiency gain turned out to be the governor running at 1600 versus 3000 MHz. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=980s), 00:16:20) ([Sloth Cloud Instance](https://www.brendangregg.com/blog/2018-05-19/sloth-cloud-instance.html))

Overhead: counting mode. turbostat needs root and the msr module.
```sh
# group 2
perf stat -e cycles,ref-cycles -p PID -- sleep 10
turbostat --interval 5
```
```sh
# group 3
modprobe msr
```
Rollback:
```sh
# group 3
modprobe -r msr
```

### Step 9: bound a micro-architectural win
- A win confined to one hardware unit cannot exceed that unit's share of production cycles. A benchmark spent 85% in `div`, but PMCs showed div time under 1% in some production microservices. ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=186s), 00:03:06)

Overhead: counting mode.
```sh
# group 2
perf stat -e arith.divider_active,cycles -a -- sleep 10
```

## Flow 5: rendering results

Full reading rules are in techniques/flame-graphs.

### CPU flame graph
Overhead: the `perf script` and folding steps cost seconds of CPU; BCC `profile` avoids /tmp/perf.data entirely. ([Linux 4.9's Efficient BPF-based Profiler](https://www.brendangregg.com/blog/2016-10-21/linux-efficient-profiler.html)) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=2585s), 00:43:05)
```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf script --header > $D/out.stacks
./stackcollapse-perf.pl $D/out.stacks > $D/out.folded
grep -v cpu_idle $D/out.folded | ./flamegraph.pl --hash --title "CPU PID" > $D/cpu.svg
./stackcollapse-perf.pl --all $D/out.stacks | ./flamegraph.pl --color=java --hash > $D/java.svg
perf report --stdio --no-children -n -g folded,0,caller,count -s comm > $D/folded.txt
perf script report flamegraph
profile-bpfcc -F 99 -adf -p PID 10 > $D/out.folded
rm -r "$D"  # copy the .svg out first if you want to keep it
```
- Keep the `--header` output and the folded file. Folding is the slow step, and a saved file can be re-filtered and re-rendered. ([Linux perf Examples](https://www.brendangregg.com/perf.html)) (Systems Performance 2e, ch. 13 perf, 13.11)
- The folded `perf report` command above uses `--no-children` and a threshold of 0 (`-g folded,0,caller,count`). ([Linux 4.5 perf folded format](https://www.brendangregg.com/blog/2016-04-30/linux-perf-folded.html))
- `perf script report flamegraph` needs the d3-flame-graph template file (`/usr/share/d3-flame-graph/d3-flamegraph-base.html`), which can be built from the d3-flame-graph software if missing (Systems Performance 2e, ch. 6 CPUs, 6.6.13). On Linux 5.8+, `perf script flamegraph` writes flamegraph.html. ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY&t=1923s), 00:32:03)
- Remove idle stacks and say that you did, since it changes the baseline. Idle function names vary (`cpu_idle`, `do_idle`, `intel_idle`). ([Flame Graph Search](https://www.brendangregg.com/blog/2015-08-11/flame-graph-search.html)) ([Linux perf Examples](https://www.brendangregg.com/perf.html))
- The java palette relies on `--all` tags: green JIT, aqua inlined, yellow C++, orange kernel, red other native code. ([Coloring Flame Graphs: Code Hues](https://www.brendangregg.com/blog/2017-07-30/coloring-flamegraphs-code-type.html))
- If BCC `profile` warns that stacks could not be displayed, raise `--stack-storage-size` and treat the profile as incomplete. (Systems Performance 2e, ch. 6 CPUs, 6.6.14) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.12)
- Search reports the inclusive percentage of all matches. Use it to total a function scattered across many towers. ([Flame Graph Search](https://www.brendangregg.com/blog/2015-08-11/flame-graph-search.html)) (BPF Performance Tools, ch. 2 Technology Background, 2.5.4)

### Differential flame graph (before/after, 1 versus N)
1. Record both profiles with the same `-F`, event, stack mode, duration and scope. ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html)) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
2. Fold both with idle removed, then render the diff with `-n` normalization. Red frames grew and blue frames shrank. ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html))
3. Also render the reverse view with the inputs swapped and `--negate`, because code that vanished has no width in the "after" graph. ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html)) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=1394s), 00:23:14)

Overhead: text processing only.
```sh
# group 2
./stackcollapse-perf.pl before.stacks | grep -v cpu_idle > before.folded
./stackcollapse-perf.pl after.stacks | grep -v cpu_idle > after.folded
./difffolded.pl -n before.folded after.folded | ./flamegraph.pl > diff2.svg
./difffolded.pl -n after.folded before.folded | ./flamegraph.pl --negate > diff1.svg
perf diff before.data after.data
```
- A graph that is almost entirely red or blue means load differed between runs, so normalize with `-n`. Use `-x` to strip hex addresses that would otherwise look like changes. ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html))
- A smaller share in the after profile can come from other work growing, not from the function getting cheaper. ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab)) ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html))
- For Java, compare un-inlined stacks so that run-to-run inlining choices do not show up as changes. ([eBPF: Fueling New Flame Graphs & more • Brendan Gregg • YOW! 2022](https://www.youtube.com/watch?v=HKQR7wVapgk&t=3757s), 01:02:37)

### CPI flame graph (where stalls are)
1. Sample `cycles` and `instructions`, or a stall event such as `resource_stalls.any`, at the same fixed `-c` period. ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html))
2. Split the `perf script` output by event name (for example with awk). (not from Gregg's material: a note on later Linux changes, still to be confirmed) Fold each part and merge the two with `difffolded.pl -n`. ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html))
3. Width is cycles. Blue frames are stall-heavy (improve locality) and red frames are instruction-heavy (do less work). ([Efficient CPU flame graphs and Off-CPU flame graphs](https://www.youtube.com/watch?v=PIJL2BGjL-4&t=3799s), 01:03:19) ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html))
4. Without `-n`, everything renders red. ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html))

Overhead: output grows fast and can perturb the workload; 10 s at one event per million produced a 14 MB raw file, so keep runs short. ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html))
```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -e cycles,instructions -c 2000000 -g -p PID -- sleep 10
perf script -i $D/perf.data > $D/cpi.stacks
rm -r "$D"
```
- CPI graphs need PMC access, and accurate attribution on Intel needs PEBS. Spin loops show red but do no useful work. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1441s), 00:24:01) ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html))

### Time views: heat maps and timelines
- A whole-profile flame graph averages away bursts: 5 s inside a 15-minute profile is under 1% of samples. FlameScope draws a subsecond-offset heat map and graphs a selected range. ([Flame Scope](https://www.brendangregg.com/flamescope.html)) ([FlameScope Pattern Recognition](https://www.brendangregg.com/blog/2018-11-08/flamescope-pattern-recognition.html))
- Sample at 99 Hz or more so every heat-map row has samples (49 Hz was a demo rate). Bound captures to about 5-10 minutes, because deep stacks on many CPUs make a lot of data. ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2782s), 00:46:22)
- Patterns: a faint single-CPU stripe is a lock holder; white blocks mean threads were blocked (move to off-CPU analysis); dark 50-400 ms bars are usually GC. ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2572s), 00:42:52) ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2506s), 00:41:46) ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2409s), 00:40:09)
- For scheduler timelines (`perf sched map`, `timehist`), see resources/scheduler-and-locks.

Overhead: 49 Hz sampling is low; file size grows with duration and stack depth. ([Linux 4.9's Efficient BPF-based Profiler](https://www.brendangregg.com/blog/2016-10-21/linux-efficient-profiler.html)) ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2782s), 00:46:22)
```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -F 49 -a -g -- sleep 10
perf script -i $D/perf.data --header > $D/profile.stacks
rm -r "$D"
```

### Reporting
- Store a flame graph with every benchmark or CI result, so a regression comes with its explanation. ([Flame Graphs](https://www.brendangregg.com/flamegraphs.html)) ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY&t=2871s), 00:47:51)
- Explain a throughput delta with the counters behind it (IPC, TLB walks) rather than stopping at the throughput number. ([#Linux Performance 2018 - Brendan Gregg - #Percona Live 2018](https://www.youtube.com/watch?v=3jhl0v8MuDg&t=421s), 00:07:01)
- See reporting/reports for structure.

## Interpretation quick reference

| Finding | Likely meaning | Next |
|---|---|---|
| One wide flat frame with nothing above it | Cost sits inside that function | Instruction-level profiling with perf ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=135s), 00:02:15) |
| No Java frames, JVM C++ compiler frames dominate | JIT compiler looping or a JVM bug | Search the frame names for a known bug; upgrade ([Java Mixed-Mode Flame Graphs](https://www.youtube.com/watch?v=BHA65BqlqSk&t=667s), 00:11:07) |
| Wide multibyte conversion frames in a text tool | Locale cost (`LANG=C` gave about 2000x) | Check the locale ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=1710s), 00:28:30) |
| Extra wrapper frame on one build only | Missing compiler optimization | Compare build flags ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=2237s), 00:37:17) |
| Low IPC, high LLC misses | Memory-bound | Miss sampling, NUMA, data layout (Systems Performance 2e, ch. 13 perf) (Systems Performance 2e, ch. 16 Case Study, 16.1.5) |
| Throughput rises when pinned to fewer CPUs | Lock contention | Flow 2 lock evidence ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1573s), 00:26:13) |
| Identical flame graphs but different speed | Clock rate, IPC or stalls | Flow 4 steps 4-8 ([CPU utilization is WRONG](https://www.youtube.com/watch?v=QkcBASKLyeU&t=128s), 00:02:08) |

## Conflicts and changes
- IPC thresholds: Systems Performance 2e (2020) treats below ~0.2 as low and above ~1 as high, with local calibration (Systems Performance 2e, ch. 6 CPUs, 6.5.5). 2017 talks split at ~1.0 ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw&t=621s), 00:10:21); 2018 uses <0.2 and >2.0 ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=3367s), 00:56:07); 2021 calls 0.2-0.8 typical of production and ~1.5 a practical ceiling ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=804s), 00:13:24). No source explicitly corrects the book, so this file uses the book thresholds plus calibration, with the newer numbers as dated context.
- Folded output from `perf report`: Gregg's perf page (undated) says Linux 4.4 ([Linux perf Examples](https://www.brendangregg.com/perf.html)); the 2016 post says 4.5 ([Linux 4.5 perf folded format](https://www.brendangregg.com/blog/2016-04-30/linux-perf-folded.html)). This file says 4.5; check `perf report -g` on the target.
- Default call-graph order: the perf page (undated) describes a callee-based default ([Linux perf Examples](https://www.brendangregg.com/perf.html)); the 2020 book says caller order has been the default since 4.4 (Systems Performance 2e, ch. 13 perf, 13.10). This file uses the book and advises reading both orders.
- BCC `profile --stack-storage-size` default: 2048 in 2016 ([Linux 4.9's Efficient BPF-based Profiler](https://www.brendangregg.com/blog/2016-10-21/linux-efficient-profiler.html)) versus 16,384 in the 2020 book (Systems Performance 2e, ch. 6 CPUs, 6.6.14). This file only says to raise it when warned; check `-h` on the installed version.
- `:ppp` precision: the 2019 BPF book says more p's request more precision (BPF Performance Tools, ch. 7 Memory, 7.2.3); the 2015 talk says Gregg never saw `:ppp` work ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo&t=2808s), 00:46:48). This file recommends `:pp` and verifying `precise_ip` with `-vv`.
- CPI flame graph construction: the 2014 post passed the stall profile first with `-n`, giving blue for stalls ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html)).
- Stack depth cap: fixed at 127 frames before Linux 4.8 and tunable with `kernel.perf_event_max_stack` since then ([Java Performance Analysis on Linux with Flame Graphs](https://www.brendangregg.com/Slides/JavaOne2016_JavaFlameGraphs.pdf)) ([BPF observability tools update](https://www.youtube.com/watch?v=R3g9BdbfwnE&t=618s), 00:10:18). This file uses the tunable.
- Cloud PMCs: some 2014-2017 sources report none, or only the seven architectural events ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)); a late-2017 post reports all PMCs on Nitro instances (c5, m5) and on Bare Metal instances ([AWS EC2 Virtualization 2017: Introducing Nitro](https://www.brendangregg.com/blog/2017-11-29/aws-ec2-virtualization-2017.html)). This file says to test each instance type.
- Sampling rate: the Systems Performance book talk uses 997 Hz ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=3063s), 00:51:03); most other sources use 99 or 49 Hz, and one calls 999 Hz too costly for routine use ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=1144s), 00:19:04). This file uses 99 or 49 Hz, with 997 Hz only for resolving kernel spin locks ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)).
- LLC-miss sampling period: the perf page and the 2020 book use `-c 100` ([Linux perf Examples](https://www.brendangregg.com/perf.html)) (Systems Performance 2e, ch. 13 perf, 13.2); a 2017 PMC talk samples once every 10,000 LLC misses ([PMCs on the Cloud (meetup)](https://www.youtube.com/watch?v=86Wj_-pWcwE&t=4828s), 01:20:28). This file says to derive the period from the rate measured with `perf stat`.
- Truncated stacks (1b table): the reference said raising `kernel.perf_event_max_stack` to 1024 fixes towers cut at a fixed depth ([Java Warmup](https://www.brendangregg.com/blog/2016-09-28/java-warmup.html)) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=2142s), 00:35:42); current docs give `perf script` and `perf report` their own `--max-stack` limit with a default of 127 ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-script.txt) ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-report.txt). The fix now also passes `--max-stack 1024` to those commands.
- `perf stat --topdown` (Flow 4 step 3): current docs recommend always using `-I` with an interval of no more than a few seconds, so the 8-bit metrics keep precision ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/topdown.txt). The command uses `-I 1000`.
