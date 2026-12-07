# Flame Graphs

## When to load this file
Load this file when CPU is busy and you need to know which code is responsible, or when `perf report` output is too long to read. It also covers threads that are slow but not on-CPU, comparing two builds or hosts, and stacks that come out broken, hex or `[unknown]`. Java and Node.js profiles need JIT symbols, and this file covers those too. Load it when a profile looks normal but users report intermittent stalls, or when you need to attribute page faults, disk I/O or GPU work to code paths.

## 1. Pick the flame graph type for the question

| Question | Graph | Width means | Capture |
|---|---|---|---|
| What is burning CPU? | CPU | Share of timed samples (frame plus children) (BPF Performance Tools, ch. 2 Technology Background, 2.5) ([Flame Graphs](https://www.brendangregg.com/flamegraphs.html)) | `perf record -F 99 -g`, BCC `profile -f` |
| Latency is high but CPUs idle, or why do threads block? | Off-CPU | Summed blocked time, often µs ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html)) (BPF Performance Tools, ch. 6 CPUs, 6.3.9) | `offcputime -f` |
| The blocked stack is a generic wait (pipe, futex, cond var). Who woke it? | Off-wake / wakeup | Blocked time, with the waker stack on top (BPF Performance Tools, ch. 14 Kernel, 14.4.4) ([Performance Analysis Superpowers with Linux BPF](https://www.brendangregg.com/Slides/OSS2017_BPF_superpowers.pdf)) | `offwaketime -f`, `wakeuptime -f` |
| What explains the load average or D-state? | D-state off-CPU | Uninterruptible blocked time ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) | `offcputime -K --state 2 -f` |
| What grows RSS? | Page fault | Fault count, not bytes held (BPF Performance Tools, ch. 7 Memory, 7.3.6) ([Memory Flame Graphs](https://www.brendangregg.com/FlameGraphs/memoryflamegraphs.html)) | `perf record -e page-faults -g` |
| Who issues disk I/O or network sends? | Event | Event count, not latency ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw)) ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html)) | `perf record -e block:block_rq_issue -g` |
| What changed between two runs? | Differential | Widths from one profile, colour by delta ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html)) | `difffolded.pl` |
| Is hot code stall-bound or instruction-bound? | CPI | Width is cycles, colour shows stalls vs instructions ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html)) | PMC sampling |
| Is something brief or periodic averaged away? | FlameScope slice | Samples within a selected time range ([Flame Scope](https://www.brendangregg.com/flamescope.html)) (Systems Performance 2e, ch. 6 CPUs, 6.7.4) | `perf record` plus `perf script` |
| Which CPU stack drives GPU stalls? | AI/GPU flame graph | GPU stall samples joined to the CPU stack ([AI Flame Graphs](https://www.brendangregg.com/blog/2024-10-29/ai-flame-graphs.html)) | `iaprof` (Intel only) |

For the off-CPU method itself, see methods/off-cpu.

## 2. Where flame graphs sit in an investigation
- Take a sampled CPU flame graph before function counting or tracing. It has low, bounded overhead and often answers the question by itself. ([Linux ftrace Function Counting](https://www.brendangregg.com/blog/2014-07-13/linux-ftrace-function-counting.html)) ([Extended BPF: A New Type of Software](https://www.youtube.com/watch?v=7pmXdG8-7WU&t=1656s), 00:27:36) (Systems Performance 2e, ch. 1 Introduction, 1.7.2)
- After triage (see methods/60s-triage), user CPU above about 90% spread across all CPUs leads straight to a CPU flame graph. ([Linux Performance Analysis in 60s (video)](https://www.brendangregg.com/blog/2015-12-03/linux-perf-60s-video.html)) ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html))
- In a fleet, use cloud-wide metrics to find the bad instance first, then profile that instance. ([YOW! 2018 Cloud Performance Root Cause Analysis at Netflix](https://www.brendangregg.com/blog/2019-04-26/yow2018-cloud-performance-netflix.html)) ([From Clouds to Roots: Performance Analysis at Netflix](https://www.brendangregg.com/blog/2014-09-27/from-clouds-to-roots.html))
- Match the picture to the question. A flame graph answers where CPU goes; a "when did it change" question needs a time-ordered view such as a time-series chart or a subsecond-offset heat map. ([The 3rd Annual Solaris Family Reunion: Brendan Gregg](https://www.youtube.com/watch?v=y1udlhcYhbE&t=159s), 00:02:39) ([Metrics Workshop at LISA13 - Part 11 - Statistics & Visualizations](https://www.youtube.com/watch?v=HKmgdLcx8jQ&t=549s), 00:09:09)
- Profile user stacks when %usr dominates and kernel stacks when %sys dominates. A system-wide profile shows both. ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg&t=628s), 00:10:28) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=610s), 00:10:10)
- Pair CPU and off-CPU flame graphs. Together they cover all of a thread's time, and CPU graphs alone miss blocking. ([Efficient CPU flame graphs and Off-CPU flame graphs](https://www.youtube.com/watch?v=PIJL2BGjL-4&t=3776s), 01:02:56) ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=2886s), 00:48:06)
- During benchmarks, profile the target and the client in steady state, and check that the hot path matches what the benchmark claims to test (see methods/active-benchmarking). ([Episode 065: 8,000,000 Mogofoo-ops](https://www.youtube.com/watch?v=69RMuhFl1n8&t=1698s), 00:28:18) (Systems Performance 2e, ch. 12 Benchmarking, 12.3.3)
- If fast and slow systems have matching flame graphs, stop looking at code and check clock rate, IPC and stalls (see techniques/pmcs). ([CPU utilization is WRONG](https://www.youtube.com/watch?v=QkcBASKLyeU&t=128s), 00:02:08)

## 3. Step 0: confirm that stacks and symbols work
Fix stacks and symbols before trusting any graph. Broken stacks have cost teams days or weeks, so fix them before an incident. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=734s), 00:12:14) ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=1474s), 00:24:34)

```sh
# group 1
cat /proc/sys/kernel/perf_event_max_stack
ls -l /tmp/perf-PID.map
dmesg | grep -i pmu
```
```sh
# group 2
# read-only inspection; pmap reads the target's mappings briefly; objdump on a large binary costs some CPU
pmap PID
file BIN
readelf -s BIN
ldd BIN
objdump -d BIN | head -200
```

Symptom → cause → fix:

| Symptom in perf script or the graph | Cause | Fix |
|---|---|---|
| Stacks often fewer than 3 frames deep (1 or 2), a flat "grass" strip, or no `main`/`__libc_start_main`/`start_thread` root ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo)) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.8) | Frame pointers omitted (gcc default since 2004) ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) | `-fno-omit-frame-pointer` (plus `-mno-omit-leaf-frame-pointer`), or `--call-graph dwarf` ([Linux perf Examples](https://www.brendangregg.com/perf.html)) (Systems Performance 2e, ch. 5 Applications, 5.6.2) |
| Detached tower on `[unknown]` or ending in libc (`pthread_cond_wait`, `read+68`) ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) (BPF Performance Tools, ch. 13 Applications, 13.2.9) | libc/libpthread built without frame pointers | Use a frame-pointer libc or distro, or trace the app's own callers (BPF Performance Tools, ch. 13 Applications, 13.2.9) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=1660s), 00:27:40) |
| Deep stacks with hex or `[unknown]` frames ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k)) | Stripped binary, JIT code, or no kallsyms | `-dbgsym`/`-debuginfo` packages, an unstripped build, or a JIT perf map (BPF Performance Tools, ch. 12 Languages, 12.2.1) ([Linux perf Examples](https://www.brendangregg.com/perf.html)) |
| Hex frames from processes that already exited | Process exited before symbols resolved | perf copes better because it records mmap events ([DTrace workshop](https://www.brendangregg.com/Slides/CS2006_dtrace_workshop_slides.pdf)) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.9) |
| Towers not rooted at `start_thread`, or orphan frames at far left ([Java Warmup](https://www.brendangregg.com/blog/2016-09-28/java-warmup.html)) | Stack depth cap (a sysctl, added because some stacks exceed a thousand frames) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=4356s), 01:12:36) | Raise `kernel.perf_event_max_stack` (below) |
| Tall tower of repeated junk reaching the depth limit | Walk looped on a bad frame pointer | Discard it ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) |
| Believable but wrong function names | Junk RBP value resolved to an unrelated symbol | Distrust it, and compare with `perf record -g` plus `perf script` (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.8) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.7) |
| A parent calls something it never calls in source | Inlining | Check that the middle function is missing from /proc/kallsyms (BPF Performance Tools, ch. 4 BCC, 4.6.3) |

- A trailing hex value that lies outside every mapping in `pmap PID` is a broken walk, not a missing symbol. Stripping drops `.symtab` but keeps `.dynsym`, and `ldd` shows which library really holds a function. (BPF Performance Tools, ch. 12 Languages, 12.4)
- In `objdump` output, function starts should show `push %rbp; mov %rsp,%rbp`. If most lack it, the library has no frame pointers. ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html))
- Frame pointers usually cost under 1%. Rare outliers near 10% have no confirmed single cause (instruction-cache spillover is only a theory, and one Python case came from gcc switching to %rbp-relative offsets), so measure on your workload. ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.8.1)
- Fedora, Ubuntu 24.04 LTS and Arch now build with frame pointers. ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) Some applications and dependencies still lack frame pointers and need recompiling, so check every layer anyway: app, runtime and graphics libraries. ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) ([Doom GPU Flame Graphs](https://www.brendangregg.com/blog/2025-05-01/doom-gpu-flame-graphs.html))
- `--call-graph dwarf` is expensive in CPU and disk and impractical for JIT runtimes. `--call-graph lbr` reaches only 16-32 frames and needs a PMU, which VMs often lack. ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) (Systems Performance 2e, ch. 13 perf, 13.9.3)
- ORC walks kernel stacks. BPF user stacks still need frame pointers, because DWARF unwinding is too costly in BPF. User-space SFrames are emerging; check on current toolchains. ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=827s), 00:13:47) ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html))
- Do not rebuild at a lower optimization level to get better stacks, because it can change the behaviour you are chasing. (Systems Performance 2e, ch. 5 Applications, 5.3.1)

```sh
# group 3
# raises per-sample cost; rollback: sysctl -w kernel.perf_event_max_stack=OLDVALUE (value from the group 1 cat)
sysctl -w kernel.perf_event_max_stack=1024
```

### JIT runtimes and interpreters
- **Java**: run with `-XX:+PreserveFramePointer` (JDK 8u60+). Without it C2 reuses %rbp and every Java stack breaks. A graph showing only JVM and kernel frames means it is missing. ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac))
- Java JIT symbols come from `/tmp/perf-PID.map`. Prefer the JVM's own `jcmd PID Compiler.perfmap` (or `-XX:+DumpPerfMapAtExit` on 17+); perf-map-agent/`jmaps` is barely maintained. async-profiler avoids both frame pointers and maps. ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY)) (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Write the map immediately after recording, because the JIT moves code. Distrust maps older than about a minute on busy hosts, and profiles longer than about 2 minutes. (BPF Performance Tools, ch. 12 Languages, 12.3.4) ([Java Warmup](https://www.brendangregg.com/blog/2016-09-28/java-warmup.html)) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k))
- Inlining hides up to about two in three Java frames. `-XX:-Inline` can slow the app about 80%. Use `jmaps -u`/unfoldall or modest `MaxInlineSize`/`InlineSmallCode` changes instead. (BPF Performance Tools, ch. 12 Languages, 12.3.7) ([Java Performance Analysis on Linux with Flame Graphs](https://www.brendangregg.com/Slides/JavaOne2016_JavaFlameGraphs.pdf))
- "Interpreter" frames mean methods are not yet compiled. Wait 1-2 minutes after startup before profiling steady state. (BPF Performance Tools, ch. 12 Languages, 12.3.2) ([Java Mixed-Mode Flame Graphs](https://www.youtube.com/watch?v=BHA65BqlqSk&t=2412s), 00:40:12)
- **Node.js**: use `--perf-basic-prof-only-functions`. The full map can grow to gigabytes, and Node 10+ also needs `--interpreted-frames-native-stack`. ([node.js Flame Graphs on Linux](https://www.brendangregg.com/blog/2014-09-17/node-flame-graphs-on-linux.html)) (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Python**: frame-pointer walking shows only interpreter frames. Use `-X perf` on 3.12+ or a Python-aware profiler. **Go** keeps frame pointers by default. ([Flame Graphs](https://www.brendangregg.com/flamegraphs.html)) ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html))
- For other interpreted languages, map native runtime frames to script methods with language probes or a sampling language profiler such as rbspy. ([Observability Matters: How DTrace Helped Twitter](https://www.brendangregg.com/Slides/OSCON2007_Observability_DTrace_Twitter.pdf)) (Systems Performance 2e, ch. 5 Applications, 5.3.2)

```sh
# group 2
# attaches to the JVM briefly; low overhead
jcmd PID VM.flags | grep PreserveFramePointer
```
```sh
# group 3
# writes /tmp/perf-PID.map; jmaps can burn >1 s CPU (10.5 s on a 174 GB heap)
# rollback: rm /tmp/perf-PID.map
jcmd PID Compiler.perfmap
jmaps
```
Overhead figures for jmaps: (BPF Performance Tools, ch. 12 Languages, 12.3.4).

### Containers and VMs
- `perf record -a --cgroup CGROUP` (short form `-G CGROUP`; the option works only in per-CPU mode, so pair either form with `-a`) limits samples to one container. The cgroup path differs under cgroup v2 (see environments/containers-cgroups). (BPF Performance Tools, ch. 15 Containers, 15.2.7) (Systems Performance 2e, ch. 13 perf, 13.9.1) ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-record.txt)
- Before 4.14, host perf looked for container binaries and maps on host paths. Recent perf reads the container's mount namespace; on older versions copy the files out or run perf inside. ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=1699s), 00:28:19) ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY))
- In VMs without a PMU, perf falls back to `cpu-clock`. IRQ-disabled kernel code and hypervisor time are then missed, so kernel shares are understated (see environments/cloud-and-vms). (BPF Performance Tools, ch. 6 CPUs, 6.2.4) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))

## 4. Capture and render a CPU flame graph
Get the FlameGraph scripts first (they are not packaged on all distros):

```sh
# group 3
# rollback: rm -rf FlameGraph
git clone https://github.com/brendangregg/FlameGraph
```

- The renderer reads folded stacks: one line per unique stack, with the frames delimited. Each profiler needs its own stack-collapse step (for example `stackcollapse-perf.pl` for perf). ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=677s), 00:11:17) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=2506s), 00:41:46)
- Output from JFR or async-profiler can also be folded through a matching converter and rendered the same way (lab check pending). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))

**A. BCC `profile` (4.9+, cheapest).** It counts unique stacks in the kernel with no perf.data, and is more efficient than perf. ([Linux 4.9's Efficient BPF-based Profiler](https://www.brendangregg.com/blog/2016-10-21/linux-efficient-profiler.html)) ([Linux eBPF Tracing Tools](https://www.brendangregg.com/ebpf.html)) On Debian/Ubuntu the `bpfcc-tools` package installs it under /usr/share/bcc/tools. ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html))

```sh
# group 2
# overhead: rate x CPUs, aggregated in kernel; keep runs to 10 s unless the user approved longer
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
profile -adf -F 99 10 > $D/out.folded
profile -df -F 99 -p PID 10 > $D/pid.folded
./flamegraph.pl --hash --title="CPU" < $D/out.folded > $D/cpu.svg
rm -r "$D"  # copy the .svg out first if you want to keep it
```
- Options: `-f` folded, `-d` inserts a `-` delimiter between kernel and user stacks (drawn grey), `-a` tags kernel frames `_[k]` for the java palette, `-U`/`-K` restrict to user or kernel, and the default rate is 49 Hz. (BPF Performance Tools, ch. 6 CPUs, 6.3.8) ([Linux 4.9's Efficient BPF-based Profiler](https://www.brendangregg.com/blog/2016-10-21/linux-efficient-profiler.html))
- A warning that stacks could not be displayed means the stack map filled up. Raise `--stack-storage-size` and treat the profile as incomplete until the warning stops. (Systems Performance 2e, ch. 6 CPUs, 6.6.14) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.12)

**B. Classic perf (any kernel, keeps timestamps).** This pipeline writes every sample to perf.data and post-processes it, which costs CPU and disk. It is still the input that FlameScope needs. ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html)) (Systems Performance 2e, ch. 5 Applications, 5.5.1)

```sh
# group 2
# overhead: low at 99 Hz, plus perf.data disk writes; write -o outside any traced filesystem
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -F 99 -a -g -o $D/perf.data -- sleep 10
perf script -i $D/perf.data --header > $D/out.stacks
./stackcollapse-perf.pl $D/out.stacks > $D/out.folded
grep -v -e cpu_idle -e do_idle -e cpuidle $D/out.folded | ./flamegraph.pl --hash > $D/cpu.svg
perf record -o $D/perf.data -F 99 -g -p PID -- sleep 10
perf record -o $D/perf.data -F 99 -e cpu-clock --cgroup=CGROUP -a -- sleep 10
rm -r "$D"  # copy the .svg out first if you want to keep it
```
- Keep `out.stacks` and the folded file. They can be re-rendered, grepped (for example `ext4`, `sys_(read|write)`, a request handler) or rendered on another machine. ([Linux perf Examples](https://www.brendangregg.com/perf.html)) (Systems Performance 2e, ch. 13 perf, 13.11) ([Flame Graph Search](https://www.brendangregg.com/blog/2015-08-11/flame-graph-search.html))
- Remove idle stacks in system-wide profiles, or idle dominates. Say you did, because it changes the percentage baseline. ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html)) ([Flame Graph Search](https://www.brendangregg.com/blog/2015-08-11/flame-graph-search.html))

**C. perf report folded (4.5+).** Use `--no-children`, threshold 0 and caller order, then reshape with awk to put the comm at the root. The syntax has changed across versions. ([Linux 4.5 perf folded format](https://www.brendangregg.com/blog/2016-04-30/linux-perf-folded.html)) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k))

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf report -i $D/perf.data --stdio --no-children -n -g folded,0,caller,count -s comm > $D/out.report
rm -r "$D"
```

**D. perf built-in (5.8+).** This needs perf with Python scripting and the d3 template installed, so minimal builds lack it. Gregg still used the original scripts in 2023. (Systems Performance 2e, ch. 6 CPUs, 6.6.13) ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY)) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1459s), 00:24:19)

```sh
# group 2
perf script flamegraph -a -F 99 -- sleep 20
```
On Ubuntu 24.04 (perf 6.8.12) this fails with "Couldn't find script `flamegraph'"; use `perf record -F 99 -a -g -- sleep 20; perf script | ./stackcollapse-perf.pl | ./flamegraph.pl > cpu.svg` instead. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

**E. bpftrace.** Count stacks on a timed probe and fold the output with `stackcollapse-bpftrace.pl`. The `/pid/` filter drops the idle task. (BPF Performance Tools, ch. 6 CPUs, 6.3.8) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
bpftrace -e 'profile:hz:99 /pid/ { @[kstack(), ustack(), comm] = count(); } interval:s:10 { exit(); }' > $D/out.bt
./stackcollapse-bpftrace.pl $D/out.bt | ./flamegraph.pl > $D/cpu.svg
rm -r "$D"  # copy the .svg out first if you want to keep it
```

**Java mixed-mode** (Java green, inlined aqua, C++ yellow, kernel orange, other native red): ([Coloring Flame Graphs: Code Hues](https://www.brendangregg.com/blog/2017-07-30/coloring-flamegraphs-code-type.html))

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -F 49 -a -g -o $D/perf.data -- sleep 10
# now run the group 3 map step from section 3, then:
perf script -i $D/perf.data | ./stackcollapse-perf.pl --all | grep -v cpu_idle | ./flamegraph.pl --color=java --hash > $D/java.svg
rm -r "$D"  # copy the .svg out first if you want to keep it
```

Useful `flamegraph.pl` options: `--title`, `--width` (default 1200), `--countname` (us, ms, pages, bytes), `--hash` (stable colours across graphs), `--minwidth 0` (keep tiny frames), `--bgcolors`, `--reverse --inverted`, `--negate`, `--colors` (hot, mem, io, java, js, chain). `-h` lists them all. ([Where has my disk space gone? Flame graphs for file systems](https://www.brendangregg.com/blog/2017-02-05/file-system-flame-graph.html)) ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw))
- Gregg's examples spell the palette option both `--color=` and `--colors=`; confirm what your copy accepts with `flamegraph.pl -h`. (BPF Performance Tools, ch. 13 Applications, 13.2.5) ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw))

## 5. Sampling rate and overhead
- Sample at 99 or 49 Hz (199 also works), never 100 or 50. Round rates can lock step with timer-driven work and report 0% or 100% for a periodic task. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.2) ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html)) ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=1521s), 00:25:21)
- 997 Hz is too costly for routine use with deep stacks. Use 49 Hz for multi-minute captures. ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY&t=928s), 00:15:28) ([FlameScope Origin](https://www.brendangregg.com/blog/2018-12-15/flamescope-origin.html))
- Without `-F`, perf samples at about 4000 Hz per CPU, and tracepoints record every event, so always pass `-F` or `-c`. (Systems Performance 2e, ch. 13 perf, 13.4.1)

| Method | Cost driver | Guidance |
|---|---|---|
| Timed sampling | Rate × CPUs (99 Hz × 16 CPUs ≈ 1,584 samples/s) ([Linux eBPF Off-CPU Flame Graph](https://www.brendangregg.com/blog/2016-01-20/ebpf-offcpu-flame-graph.html)) | Low; lower the rate and sample longer for near-zero cost (BPF Performance Tools, ch. 6 CPUs, 6.2.4) |
| perf record pipeline | Plus perf.data writes and Perl folding ([Linux 4.9's Efficient BPF-based Profiler](https://www.brendangregg.com/blog/2016-10-21/linux-efficient-profiler.html)) | Prefer BCC `profile` on busy hosts |
| BCC `profile` | In-kernel aggregation, but user-space symbolization scales with unique stacks ([BPF observability tools update](https://www.youtube.com/watch?v=R3g9BdbfwnE&t=159s), 00:02:39) | 10-60 s runs; measure before running continuously ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html)) |
| `offcputime`/`offwaketime` | Context-switch rate, can exceed 1M/s ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1426s), 00:23:46) | See section 7 |
| uprobes on malloc | Every call; 2-10× slowdown (BPF Performance Tools, ch. 7 Memory, 7.1.2) (Systems Performance 2e, ch. 7 Memory, 7.5.13) | Search "malloc" in a CPU graph first |
| Continuous profiling | Fleet target under 0.1% ([AI Flame Graphs with eBPF](https://www.youtube.com/watch?v=W4IaI-OEFf8&t=350s), 00:05:50) | Around 5% can get instances killed as unhealthy |

- Total samples can exceed elapsed time × rate, because every CPU is sampled. ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html)) (BPF Performance Tools, ch. 6 CPUs, 6.2.4)

## 6. Read a CPU flame graph (procedure)
Ground rules: the y-axis is stack depth with the root at the bottom. The x-axis is alphabetical so that stacks merge; it is **not time**. Width is the share of samples including children, and default colours are random. (Systems Performance 2e, ch. 5 Applications, 5.4.1) ([USENIX/LISA 2013 Blazing Performance with Flame Graphs](https://www.brendangregg.com/blog/2017-04-23/usenix-lisa-2013-flame-graphs.html)) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=4722s), 01:18:42)

1. **Check the sample count.** Compare the root total with rate × seconds × CPUs; 49 Hz × 30 s × 16 CPUs ≈ 23,520 means fully busy. A few hundred means the host was nearly idle (drained or out of the load balancer), so re-profile under load. ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY&t=1288s), 00:21:28)
2. **Check stack quality** using the section 3 table. Do not read a broken graph as "cheap code". ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html)) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=1717s), 00:28:37)
3. **Find the widest plateaus on the top edge.** These are the functions on-CPU and the quick-win candidates. (BPF Performance Tools, ch. 2 Technology Background, 2.5) ([eBPF: Fueling New Flame Graphs & more • Brendan Gregg • YOW! 2022](https://www.youtube.com/watch?v=HKQR7wVapgk&t=912s), 00:15:12)
4. **Walk down the ancestry** to the feature that owns the cost. A generic leaf (memcpy, spin lock) usually points to a fixable caller, and the bigger win often sits lower. (Systems Performance 2e, ch. 6 CPUs, 6.5.4) ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=1374s), 00:22:54)
5. **Separate expected work from avoidable overhead.** Remove overhead first (one case: an embedded JS engine at 43%). Tune expected plateaus such as socket writes last. ([Java Flame Graphs](https://www.brendangregg.com/blog/2014-06-12/java-flame-graphs.html))
6. **Search (Ctrl-F, regex)** to total scattered frames such as `lock`, `spin`, `copy`, `xen` or `tcp_`. The matched % counts nested matches once. ([Flame Graph Search](https://www.brendangregg.com/blog/2015-08-11/flame-graph-search.html)) (BPF Performance Tools, ch. 2 Technology Background, 2.5)
7. **Explain every component above about 1%** (the CPU profile method). ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=1587s), 00:26:27)
8. **Look at shape, not just width.** A kernel-coloured tower in a user-space workload deserves attention. ([TensorFlow Library Performance](https://www.brendangregg.com/blog/2022-04-09/tensorflow-library-performance.html))
9. **Apply the mantras to unfamiliar frames**, starting with whether the work is needed at all. (Systems Performance 2e, ch. 5 Applications, 5.4.1)
10. **Bound the gain.** A frame's width is the most removing it can save, not a forecast: one 10% tower gave about 3%. Re-profile after the fix. ([TensorFlow Library Performance](https://www.brendangregg.com/blog/2022-04-09/tensorflow-library-performance.html)) ([[SCaLE 13x] Brendan Gregg | Linux Profiling at Netflix](https://www.youtube.com/watch?v=5iQmm8J6sxU&t=1411s), 00:23:31)
11. **Go deeper.** Width cannot separate slow calls from frequent calls, so measure call rate with `funccount -i 1`. Frame names become kprobe and uprobe targets for tracing arguments and requests. (BPF Performance Tools, ch. 6 CPUs, 6.3.12) (BPF Performance Tools, ch. 13 Applications, 13.2.3)

When handing a profile to an AI agent, give it both a summary and the raw folded file, and do not give it too much at once. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=648s), 00:10:48)

```sh
# group 1
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
awk '{c=$NF; t+=c; if ($0 ~ /REGEX/) m+=c} END {printf "%.1f%% matched\n", 100*m/t}' $D/out.folded
awk '{c=$NF; sub(/ [0-9]+$/, ""); k=split($0, f, ";"); s[f[k]]+=c; t+=c} END {for (x in s) printf "%6.2f%% %s\n", 100*s[x]/t, x}' $D/out.folded | sort -rn | head -25
wc -l $D/out.folded
rm -r "$D"
```
`wc -l` on the folded file counts unique stack and process-name combinations. (BPF Performance Tools, ch. 4 BCC, 4.6.2)

### Footprints of non-CPU problems
- CPU frames in `ext4`/`xfs`/`btrfs`/`zfs`, `blk`, `tcp`, `utex` or `alloc` show off-CPU activity exists but not how much. Size it with an off-CPU graph. (Systems Performance 2e, ch. 5 Applications, 5.4.1) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=2691s), 00:44:51)
- CPU profiles under-count hard interrupt time, so measure it separately with hardirqs and softirqs (see resources/cpu). (BPF Performance Tools, ch. 6 CPUs, 6.1.3) (Systems Performance 2e, ch. 6 CPUs, 6.6.18)
- A thin strand on a "hairy" graph can be a shared leaf landing on random code. Re-render with `--reverse --inverted`, and change the layout so readers can see it is not a normal flame graph. ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html)) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=1471s), 00:24:31)

## 7. Off-CPU, wakeup and off-wake graphs
```sh
# group 2
# overhead scales with context-switch rate; ~6% throughput at ~102k switches/s on 8 CPUs; check vmstat cs first
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
offcputime -df -p PID 10 > $D/off.folded
./flamegraph.pl --color=io --countname=us --title="Off-CPU Time" < $D/off.folded > $D/off.svg
grep APPFRAME $D/off.folded | ./flamegraph.pl --color=io --countname=us > $D/app_off.svg
offcputime -K --state 2 -f 10 > $D/dstate.folded
offwaketime -f -p PID 10 > $D/offwake.folded
./flamegraph.pl --color=chain --countname=us < $D/offwake.folded > $D/offwake.svg
wakeuptime -f 10 > $D/wakeup.folded
rm -r "$D"  # copy the .svg out first if you want to keep it
```
Overhead figure: ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)).

- Use a distinct palette or background (io colours, blue) so nobody mistakes an off-CPU graph for a CPU graph. A `sleep 1` process shows about 1000 ms, which is a quick sanity check. ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=1862s), 00:31:02) ([Linux perf_events Off-CPU Time Flame Graph](https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html))
- Widths sum across threads. A total near trace duration × thread count, or a tower wider than the trace, is an idle pool, not one long stall. ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=1947s), 00:32:27) ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html))
- Idle waits (poll, epoll, futex, cond waits, `wait4`) dominate and yield nothing. Grep for a request-path frame found in the CPU graph, such as MySQL `do_command`, or cap long waits with `-M`. (BPF Performance Tools, ch. 13 Applications, 13.2.5) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
- `--state 2` drops involuntary preemption. Random-looking stacks on paths that should not block mean CPU saturation, not blocking. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=2361s), 00:39:21)
- For a D-state graph, a tower's milliseconds divided by the interval gives its share of the load average. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html))
- In an off-wake graph, the blocked stack sits below a `--` divider and the waker stack, printed reversed, sits above. Example: gzip blocked on a pipe was waiting on tar. ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html)) ([Performance Analysis Superpowers with Linux BPF](https://www.brendangregg.com/Slides/OSS2017_BPF_superpowers.pdf))
- Chain graphs follow wakers of wakers ([Who is waking the waker? (Linux chain graph prototype)](https://www.brendangregg.com/blog/2016-02-05/ebpf-chaingraph-prototype.html)). They stayed a prototype, so multi-hop chains need custom bpftrace on `sched_wakeup` and `sched_switch`. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Keep on-CPU and off-CPU graphs separate. In merged hot/cold graphs, off-CPU time crushes CPU time into slivers, and per-thread views help only to a point. One 99 Hz sample is about 10.1 ms. (Systems Performance 2e, ch. 5 Applications, 5.4.2) ([Hot/Cold Flame Graphs](https://www.brendangregg.com/FlameGraphs/hotcoldflamegraphs.html))
- `perf record --off-cpu` exists since 5.19 but needs a BPF-enabled perf build; Ubuntu's perf 6.8.12 ignores it (no BUILD_BPF_SKEL=1). (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Without BPF, see environments/no-bpf-fallback (perf inject with schedstats). ([Linux perf_events Off-CPU Time Flame Graph](https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html))
- Legacy (BSD): periodically sampling the kernel stacks of sleeping threads uses FreeBSD `procstat -ka`, which itself has high overhead; the author would like it on Linux (a gdb macro, at least) but presents no Linux equivalent. ([FreeBSD Off-CPU Flame Graphs](https://www.brendangregg.com/blog/2015-03-12/freebsd-offcpu-flame-graphs.html))

## 8. Event and memory flame graphs
- Any event with a stack can become a flame graph. Use only events the thread causes synchronously on-CPU. Disk completion, readahead and TCP receive give misleading stacks. ([Java Performance Analysis on Linux with Flame Graphs](https://www.brendangregg.com/Slides/JavaOne2016_JavaFlameGraphs.pdf)) ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY))
- Event graphs cost in proportion to the event rate. Measure the rate with `perf stat` before recording stacks. ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=2117s), 00:35:17) (Systems Performance 2e, ch. 13 perf, 13.8)

```sh
# group 2
# cost = event rate; check rate first, keep durations bounded
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf stat -e page-faults -a -- sleep 5
perf record -o $D/perf.data -e page-faults -g -p PID -- sleep 10
perf script -i $D/perf.data | ./stackcollapse-perf.pl | ./flamegraph.pl --color=mem --countname=pages > $D/faults.svg
perf record -o $D/perf.data -e block:block_rq_issue -a -g -- sleep 10
perf record -o $D/perf.data -e syscalls:sys_enter_connect -e syscalls:sys_enter_accept4 -a -g -- sleep 10
perf record -o $D/perf.data -e LLC-load-misses -c 10000 -a -g -- sleep 10
stackcount -f -P -D 10 ktime_get > $D/ev.folded
rm -r "$D"  # copy the .svg out first if you want to keep it
```
- Page faults are cheap and a good first memory graph; the SP2e example records for 60 s. They show first-touch code that grows RSS, not allocation sites or leaks. ([Memory Flame Graphs](https://www.brendangregg.com/FlameGraphs/memoryflamegraphs.html)) (Systems Performance 2e, ch. 7 Memory, 7.5.10) ([llnode for Node.js Memory Leak Analysis](https://www.brendangregg.com/blog/2016-07-13/llnode-nodejs-memory-leak-analysis.html))
- `stackcount` can trace the `exceptions:page_fault_user` and `exceptions:page_fault_kernel` tracepoints for fault stacks. (BPF Performance Tools, ch. 7 Memory, 7.3.6)
- Before reading a context-switch graph, check CPU saturation, because involuntary switches look like random paths ([Java Mixed-Mode Flame Graphs at Netflix, JavaOne 2015](https://www.brendangregg.com/blog/2015-11-06/java-mixed-mode-flame-graphs.html)). On BPF kernels prefer `offcputime`. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- The perf `block:block_rq_insert` graph has widths proportional to I/O counts, not time, while the biostacks (bcc/eBPF) block I/O time flame graph shows I/O duration ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html)). Both `block:block_rq_insert` and `block:block_rq_issue` exist on kernel 6.8 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). On blk-mq kernels `block_rq_issue` may catch more than `block_rq_insert`. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- PMC graphs (LLC, stalls) may not work in VMs. Confirm counter access with `perf stat` first, and use PEBS `:p`/`:pp` for accurate IPs. ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=2110s), 00:35:10)

## 9. Regression comparison and differential graphs
- Keep a reference CPU flame graph and its folded file for each major workload. Flipping browser tabs works because alphabetical order keeps towers in place. ([Golang Flame Graphs](https://www.youtube.com/watch?v=YY90HRtuyM4&t=552s), 00:09:12) ([eBPF: Fueling New Flame Graphs & more • Brendan Gregg • YOW! 2022](https://www.youtube.com/watch?v=HKQR7wVapgk&t=3787s), 01:03:07)
- Capture both profiles with identical rate, duration, scope and load. Profile canary and baseline at the same time with the same traffic. ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html)) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=3909s), 01:05:09)

```sh
# group 2
# post-processing only; run off-host if the target is busy
./stackcollapse-perf.pl before.stacks | grep -v cpu_idle > before.folded
./stackcollapse-perf.pl after.stacks | grep -v cpu_idle > after.folded
./difffolded.pl -n before.folded after.folded | ./flamegraph.pl > diff2.svg
./difffolded.pl -n after.folded before.folded | ./flamegraph.pl --negate > diff1.svg
```
- In diff2, widths come from the "after" profile: red grew and blue shrank. Only diff1 shows paths that vanished, so render both. ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html)) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=1310s), 00:21:50)
- An almost all-red or all-blue graph means the load differed between runs, so normalize with `-n`. Use `-x` to drop hex addresses, and strip inlining for JIT runtimes. ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html)) ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY&t=1738s), 00:28:58)
- Colour reflects a frame's own samples. A pale frame with red children means the change is in the children. ([Differential Flame Graphs](https://www.brendangregg.com/blog/2014-11-09/differential-flame-graphs.html))
- An extra or missing frame on the same hot path between two hosts points to different compiler flags or inlining. Check build flags before blaming the kernel. ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=415s), 00:06:55) ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=2237s), 00:37:17)
- Small differences between separate captures, such as 4.3% vs 3.91%, may be noise. ([Java Package Flame Graph](https://www.brendangregg.com/blog/2017-06-30/package-flame-graph.html))

## 10. CPI flame graphs
- Width is cycles and colour is CPI: blue is stall-bound (work on memory locality), red is instruction-bound (do less work). Use one after a CPU graph shows where time goes. ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html)) ([Efficient CPU flame graphs and Off-CPU flame graphs](https://www.youtube.com/watch?v=PIJL2BGjL-4&t=3799s), 01:03:19)

```sh
# group 2
# needs PMCs; coarse period and short run (example produced a 14 MB log)
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf stat -a -e cycles,instructions -- sleep 10
perf list | grep -i stall
perf record -o $D/perf.data -a -g -c 1000000 -e resource_stalls.any,cycles -- sleep 10
perf script -i $D/perf.data > $D/cpi.stacks
rm -r "$D"
```
- Split the stacks by event, fold each, and run `difffolded.pl -n stalls.folded cycles.folded`. Without `-n` every frame is red. Stall event names vary by CPU. ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html))
- Spin loops show red yet do no useful work, and VM or page-table code is blue by nature. ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html)) ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html))

## 11. Time slices: FlameScope
- A 30 s graph averages away short events: a 100 ms stall is about 0.3%. When the graph looks normal but users report intermittent slowness, slice by time. (Systems Performance 2e, ch. 6 CPUs, 6.7.4) ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=2384s), 00:39:44)

```sh
# group 2
# deep stacks x many CPUs is a lot of data; bound to minutes
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -F 49 -a -g -o $D/fs.data -- sleep 10
perf script -i $D/fs.data --header > $D/out.stacks
rm -r "$D"
```
- Load the output into the maintained Netflix d3 FlameScope; Gregg's original prototypes may not work. Capture at least one full period of the problem. ([Flame Scope](https://www.brendangregg.com/flamescope.html))

| Heat map pattern | Meaning |
|---|---|
| Horizontal line; two lines 500 ms apart | A timer-aligned wakeup; usually one thread firing twice a second ([FlameScope Pattern Recognition](https://www.brendangregg.com/blog/2018-11-08/flamescope-pattern-recognition.html)) |
| Diagonal line | Work followed by a fixed sleep; a steeper line means more work per wakeup ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2073s), 00:34:33) |
| Even speckle | Request-driven pool; density tracks utilization ([FlameScope Pattern Recognition](https://www.brendangregg.com/blog/2018-11-08/flamescope-pattern-recognition.html)) |
| Short dark vertical bars (50-400 ms) | Usually GC or another all-CPU perturbation ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2409s), 00:40:09) |
| White or pale cells | Few or no samples; colour shows sample count, darker for more ([Flame Scope](https://www.brendangregg.com/flamescope.html)) |
| Near-white block with one faint line | Single-threaded work on a global lock; select the line to see the holder ([FlameScope Pattern Recognition](https://www.brendangregg.com/blog/2018-11-08/flamescope-pattern-recognition.html)) |

- Do not dismiss anomalies at capture edges. A 15-minute latency spike blamed on GC was an application cache refresh at the very start of a profile. ([FlameScope Origin](https://www.brendangregg.com/blog/2018-12-15/flamescope-origin.html))
- Do not tune warmup costs (interpreter frames, C2 at about 55%, heap pre-touch) as if they were steady state. ([Java Warmup](https://www.brendangregg.com/blog/2016-09-28/java-warmup.html))

## 12. GPU and AI flame graphs (2024-2025)
- These attach GPU stall samples to the CPU stacks that launched the GPU programs. CPU frames are red (C), yellow (C++) and orange (kernel), separator frames are gray, source code is aqua and GPU instructions are green. ([AI Flame Graphs](https://www.brendangregg.com/blog/2024-10-29/ai-flame-graphs.html)) ([AI Flame Graphs with eBPF](https://www.youtube.com/watch?v=W4IaI-OEFf8&t=312s), 00:05:12)
- Use `iaprof record > profile.txt` then `iaprof flame < profile.txt > flame.svg`. It is Intel-only and needs eustall driver support (Battlemage needs Linux 6.15+). ([Doom GPU Flame Graphs](https://www.brendangregg.com/blog/2025-05-01/doom-gpu-flame-graphs.html))
- Its overhead is unmeasured and above the 0.1% target, so treat it as a lab tool. Stall shares are not utilization, and a lightly loaded GPU gives few samples. ([AI Flame Graphs with eBPF](https://www.youtube.com/watch?v=W4IaI-OEFf8&t=1827s), 00:30:27) ([AI Flame Graphs](https://www.brendangregg.com/blog/2024-10-29/ai-flame-graphs.html))
- GPU stacks of 2-6 frames are expected. Do not compare widths between CPU-only and GPU samples in the same graph. ([AI Flame Graphs with eBPF](https://www.youtube.com/watch?v=W4IaI-OEFf8&t=1599s), 00:26:39)

## 13. Diagnostic patterns

| Signal | Likely meaning → next step |
|---|---|
| One process at 100% with one narrow tight stack | Probable infinite loop rather than useful work (BPF Performance Tools, ch. 6 CPUs, 6.2.1) |
| Java graph with no green frames, C2/CompileBroker towers dominant | JIT compiler stuck or burning CPU → look for a JDK bug, upgrade, review JIT tunables ([Java Mixed-Mode Flame Graphs](https://www.youtube.com/watch?v=BHA65BqlqSk&t=667s), 00:11:07) (BPF Performance Tools, ch. 12 Languages, 12.3.7) |
| Wide `unmap_page_range`/`page_remove_rmap` under execve | Process creation churn → shell builtins, long-lived processes, or large pages (Systems Performance 2e, ch. 6 CPUs, 6.5.4) |
| Many thin paths ending in `_raw_spin_lock*`/`native_queued_spin_lock_slowpath` | Spin lock contention; frames below name the lock → leaf-merged graph (see resources/scheduler-and-locks) (BPF Performance Tools, ch. 14 Kernel, 14.4.6) |
| Lock and spin frames dominate at high core counts, and throughput rises when CPUs are removed | Lock contention limits scaling → find the lock from the frames below ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1573s), 00:26:13) |
| `copy_user_*` under `vfs_read`/`sys_read` | Kernel copying file data for read() calls ([perf CPU Sampling](https://www.brendangregg.com/blog/2014-06-22/perf-cpu-sample.html)) |
| `clock_gettime`/`gettimeofday` ending in pvclock or xen hypercall frames | Slow clocksource → try tsc (one case went from 32% to 1.6%) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) |
| `swapper` towers in `do_idle`/`native_safe_halt` | Idle loop, not work → filter them out (BPF Performance Tools, ch. 4 BCC, 4.6) (Systems Performance 2e, ch. 13 perf, 13.10) |
| Unexpected kernel subsystem towers (ZFS reclaim with ZFS unused) | Read down to the leaf callees and question them ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html)) |
| `madvise` → `zap_page_range` plus page faults under memcpy | Allocator churn (MADV_DONTNEED) ([TensorFlow Library Performance](https://www.brendangregg.com/blog/2022-04-09/tensorflow-library-performance.html)) |
| Automatic NUMA balancing frames revealed by leaf merge | Kernel NUMA work stealing CPU (over half in one case) ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html)) |
| I/O throttling frames during a "disk" problem | An I/O throttling resource control is the limiter → check its settings (Systems Performance 2e, ch. 12 Benchmarking, 12.3.3) ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=1929s), 00:32:09) |
| Off-CPU tower ending in fsync/`jbd2_log_wait_commit` on the request path | Journal commit latency → review sync and durability settings (BPF Performance Tools, ch. 13 Applications, 13.2.5) |
| CPU busy but the graph does not explain it | IRQ time or IRQ-disabled paths under cpu-clock → hardirqs, softirqs (BPF Performance Tools, ch. 6 CPUs, 6.2.4) |
| A single function with nothing beneath (benchmark) | Drill to instruction level (see techniques/perf); one case was 85% on a `div` ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=152s), 00:02:32) |

## 14. Pitfalls
- Reading the x-axis as time or width as cost per call. Flame charts put time on the x-axis and become unreadable on multithreaded servers. ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html)) ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=2442s), 00:40:42)
- Swapping in treemaps or sunbursts. Readers compare lengths better than the areas or angles those layouts use. ([Flame Graphs vs Tree Maps vs Sunburst](https://www.brendangregg.com/blog/2017-02-06/flamegraphs-vs-treemaps-vs-sunburst.html))
- Tuning from the top text stack. In one MySQL profile the top stacks held under 3% of samples while a wide `JOIN::exec` tower held the cost. ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html)) ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=428s), 00:07:08)
- Assuming the profile is complete. It omits off-CPU time, very short functions, IRQ time and short-lived processes. (Systems Performance 2e, ch. 6 CPUs, 6.5.4) (BPF Performance Tools, ch. 6 CPUs, 6.2.4)
- Trusting runtime-only profilers. They miss kernel, GC and JIT time, and hprof showed a blocked `epollWait` as hot. ([Java CPU Sampling Using hprof](https://www.brendangregg.com/blog/2014-06-09/java-cpu-sampling-using-hprof.html)) (Systems Performance 2e, ch. 5 Applications, 5.4.1)
- Sorting frames by size (some tools do) makes towers move between profiles and breaks comparison. ([Flame Graphs](https://www.brendangregg.com/flamegraphs.html)) ([eBPF: Fueling New Flame Graphs & more • Brendan Gregg • YOW! 2022](https://www.youtube.com/watch?v=HKQR7wVapgk&t=3798s), 01:03:18)
- Stopping at the graph. A flame graph plus a few charts is not analysis, and pattern matching covers only about 15% of the job. ([On "AI Brendans" or "Virtual Brendans"](https://www.brendangregg.com/blog/2025-11-28/ai-virtual-brendans.html))
- A partial profile with missing symbols can still solve some problems, so do not discard it outright. ([perf CPU Sampling](https://www.brendangregg.com/blog/2014-06-22/perf-cpu-sample.html))

## 15. Handing flame graphs to an AI agent (newest sources)
- A pasted screenshot or PNG forces a whole-profile view. Agents given raw profiles risk reading about 10% and stopping. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1291s), 00:21:31) ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=457s), 00:07:37)
- A JSON or pruned SVG summary is the proposed middle ground. Give the summary first and keep the folded file for drill-down. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=602s), 00:10:02)
- Profile-to-PR workflow: ask for about 10 optimizations in a table with expected speedup and tradeoffs. A human picks rows, and each fix is tested and linked to its PR. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=144s), 00:02:24) ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=789s), 00:13:09)
- Categorize findings by stack layer and search again in any empty layer. Ask for kernel and hypervisor items explicitly if none appear. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=821s), 00:13:41) ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1716s), 00:28:36)
- Store flame graphs with each case write-up and CI benchmark result, so later regressions come with their explanation. ([Flame Graphs](https://www.brendangregg.com/flamegraphs.html)) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70))

## Conflicts and changes
- **BCC `profile --stack-storage-size` default.** A 2016 blog says 2048 ([Linux 4.9's Efficient BPF-based Profiler](https://www.brendangregg.com/blog/2016-10-21/linux-efficient-profiler.html)). The BPF book (2019) and SP2e (2020) say 16,384 (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.12) (Systems Performance 2e, ch. 6 CPUs, 6.6.14). This file uses the newer 16,384; confirm with `profile -h`.
- **Minimum kernel for BCC `profile`.** The website's CPU flame graph page gives 4.8+ ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html)). The 2016 blog and later talks give 4.9+ ([Linux 4.9's Efficient BPF-based Profiler](https://www.brendangregg.com/blog/2016-10-21/linux-efficient-profiler.html)) ([Extended BPF: A New Type of Software](https://www.youtube.com/watch?v=7pmXdG8-7WU&t=1656s), 00:27:36). This file says 4.9+.
- **Wakeup palette name.** The 2016 blog uses `--color=waker` ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html)). The undated off-CPU page uses `--color=wakeup` ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html)). This file gives no wakeup palette command; check `flamegraph.pl -h`.
- **`offcputime -u`.** In the 2016 posts it meant user stacks ([Linux eBPF Off-CPU Flame Graph](https://www.brendangregg.com/blog/2016-01-20/ebpf-offcpu-flame-graph.html)); current bcc uses `-u` for user threads and `-U` for user stacks (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). This file uses current bcc.
- **How often off-CPU stacks alone solve blocking.** Estimates are about 20% (2014) ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=2293s), 00:38:13) and about 60% (2015/2016 blogs) ([Linux perf_events Off-CPU Time Flame Graph](https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html)). No source corrects another, so this file says to plan for wakeup analysis.
- **Off-CPU tracing overhead.** The BPF book says it can become significant, over 10%, for busy production workloads (BPF Performance Tools, ch. 6 CPUs, 6.3.9). An undated page measured about 6% at 102k switches/s ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)), and a 2022 talk cites about 1-2% CPU at 1-2M/s ([BPF observability tools update](https://www.youtube.com/watch?v=R3g9BdbfwnE&t=1535s), 00:25:35). This file keeps the book's caution and requires short PID-filtered runs.
- **BCC `profile` overhead.** The books call timed sampling negligible to low (BPF Performance Tools, ch. 6 CPUs, 6.3.8). A 2021 blog calls it noticeable and advises 10-60 s runs ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html)). This file uses bounded runs and measures before running continuously.
- **Java palette kernel colour.** Talks from 2015 and 2016 show kernel in red ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo)) ([Java Performance Analysis on Linux with Flame Graphs](https://www.brendangregg.com/Slides/JavaOne2016_JavaFlameGraphs.pdf)). The BPF book (2019) and a 2017 blog show orange (BPF Performance Tools, ch. 12 Languages, 12.3.7) ([Coloring Flame Graphs: Code Hues](https://www.brendangregg.com/blog/2017-07-30/coloring-flamegraphs-code-type.html)). This file uses orange.
- **Frame pointers in distro libraries.** The 2019/2020 books say packaged glibc lacks them (BPF Performance Tools, ch. 13 Applications, 13.2.9). A 2024 blog reports Fedora, Ubuntu 24.04 and Arch now build with them ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)). This file uses the newer state but still requires checking each layer.
- **Java JIT maps.** The books and 2016 talks use perf-map-agent/`jmaps` (BPF Performance Tools, ch. 12 Languages, 12.3.7) ([Java Performance Analysis on Linux with Flame Graphs](https://www.brendangregg.com/Slides/JavaOne2016_JavaFlameGraphs.pdf)). This file prefers `jcmd Compiler.perfmap` and async-profiler and keeps jmaps as a fallback.
- **Node.js maps.** A 2014 source uses `--perf-basic-prof` (also accepted as `--perf_basic_prof`), and its 2016 update mentions `--perf_basic_prof_only_functions` to cut map file growth ([node.js Flame Graphs on Linux](https://www.brendangregg.com/blog/2014-09-17/node-flame-graphs-on-linux.html)). The BPF book (2019) prefers the linux-perf module (BPF Performance Tools, ch. 12 Languages, 12.5.1), and later sources add `--perf-basic-prof-only-functions` and `--interpreted-frames-native-stack` (not from Gregg's material: a note on later Linux changes, still to be confirmed). This file uses only-functions plus interpreted frames.
- **Sampling rate.** The first SP book uses 997 Hz ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=3063s), 00:51:03). Legacy (DTrace): a 2006 workshop sampled stacks at 100 Hz or more and used 997 Hz in a `lockstat -kIi 997` example, which profiles kernel CPU use ([DTrace workshop](https://www.brendangregg.com/Slides/CS2006_dtrace_workshop_slides.pdf)). On current Linux use `perf record -F 99` or BCC `profile`. (not from Gregg's material: a note on later Linux changes, still to be confirmed) A 2022 talk says the 2011 case profiled "way too fast" at 997 Hz and got away with it because the stacks were shallow, and explains that profilers pick odd rates like 99 or 997 Hz to avoid lockstep sampling ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY&t=928s), 00:15:28). This file uses 49/99 Hz.
- **FlameScope rate.** A 2018 talk says sample at 99 Hz or more so every 20 ms row gets samples ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2759s), 00:45:59). This file uses 49 Hz; use 99 Hz when few CPUs are busy.
- **CPI construction.** The 2014 blog diffs stall cycles against cycles ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html)). 2015 and 2022 talks use cycles and instructions ([Java Mixed-Mode Flame Graphs](https://www.youtube.com/watch?v=BHA65BqlqSk&t=3255s), 00:54:15) ([Efficient CPU flame graphs and Off-CPU flame graphs](https://www.youtube.com/watch?v=PIJL2BGjL-4&t=3819s), 01:03:39). Both keep blue for stalls; this file shows the stall form.
- **perf cgroup filter.** A 2017 talk called `-G` unreliable ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)). The BPF book (2019) recommends `--cgroup` (BPF Performance Tools, ch. 15 Containers, 15.2.7). This file follows the book.
- **Container symbols.** 2017 talks needed copies or renamed maps ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=1699s), 00:28:19). This was fixed around 4.14, and recent perf reads the container namespace ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY)). This file uses the newer behaviour.
- **bpftrace folding.** The BPF book names no folding script (BPF Performance Tools, ch. 6 CPUs, 6.3.8). A 2016 blog and the website name `stackcollapse-bpftrace.pl` (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). This file uses it.
- **perf's built-in flame graph.** SP2e (2020) and a 2022 talk give `perf script flamegraph` from 5.8 (Systems Performance 2e, ch. 6 CPUs, 6.6.13). In 2023 Gregg still used the original scripts ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1459s), 00:24:19). This file lists both and treats the FlameGraph scripts as the default.
- **Off-CPU without BPF.** The 2015 perf inject method ([Linux perf_events Off-CPU Time Flame Graph](https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html)) was superseded by BPF `offcputime` ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:20:26) and, from 5.19, `perf record --off-cpu`, which depends on a BPF-enabled perf build (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). This file uses the BPF methods and points to environments/no-bpf-fallback.
- **BPF stack walkers.** The BPF book (2019) says BPF could use neither DWARF nor LBR (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.8.1). A 2019 talk adds that DWARF is too costly in BPF ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=827s), 00:13:47), and SFrames are emerging ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)). This file keeps frame pointers as the requirement for BPF user stacks; check on current kernels.
- **`perf record --cgroup` vs `-G` (section 3, Containers and VMs).** The reference presented `--cgroup` and `-G CGROUP` with `-a` as alternatives, which implied that only `-G` needs `-a` (BPF Performance Tools, ch. 15 Containers, 15.2.7) (Systems Performance 2e, ch. 13 perf, 13.9.1). Current perf documents `-G` and `--cgroup` as one option, usable only in per-CPU mode ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-record.txt). The bullet now gives `perf record -a --cgroup CGROUP`, names `-G` as the short form, and notes that both need `-a`. The section 4 command already passed `-a` and is unchanged.
- **bpftrace stack builtins (section 4E).** The reference wrote bare `kstack` and `ustack` in the map key (BPF Performance Tools, ch. 6 CPUs, 6.3.8). The current bpftrace stdlib documents only the call forms `kstack()` and `ustack()`, with optional mode and limit arguments. Bare forms are listed only for builtins such as `comm` and `pid` ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), docs/stdlib.md). On bpftrace 0.20.2 both forms parse and run, and the call forms are safer (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). The one-liner now uses `kstack()` and `ustack()`. The block stays group 2.
