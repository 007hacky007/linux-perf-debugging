# PMCs: hardware performance counters (IPC, caches, TLB, stalls, clock rate)

## When to load this file
Load this file in these situations:
- CPUs look busy but throughput does not scale, or faster or more CPUs did not help.
- You need to know whether "busy" means retiring instructions or waiting on memory.
- Two hosts, instance types or software versions differ in CPU cost, and software metrics leave part of the gap unexplained.
- You suspect cache, TLB, NUMA, memory-bus or interconnect limits.
- You want to attribute cache misses or stalls to code paths.
- A benchmark or overhead claim needs checking.
- `perf stat` prints `<not supported>` and you must decide what is still possible.

## What PMCs answer and when to use them

- PMCs run in two modes. **Counting** (`perf stat`) has near-zero overhead and quantifies a problem. **Overflow sampling** (`perf record -c N`) interrupts every N events and shows which code path is responsible. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.9) (BPF Performance Tools, ch. 2 Technology Background, 2.12)
- CPU utilization counts memory-stall cycles as busy, because the stall happens inside an instruction. IPC (instructions per cycle), or its inverse CPI, separates executing from stalled. (Systems Performance 2e, ch. 6 CPUs, 6.3.8) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=2443s), 00:40:43) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=699s), 00:11:39)
- On typical Netflix instances about 20% of cycles made progress and about 70% stalled. Capacity plans and autoscaling based on %CPU can therefore mislead. ([PMCs on the Cloud (meetup)](https://www.youtube.com/watch?v=86Wj_-pWcwE&t=3301s), 00:55:01) ([CPU utilization is WRONG](https://www.youtube.com/watch?v=QkcBASKLyeU&t=60s), 00:01:00)
- PMCs are the last step of both the CPU and the memory strategies. Profile stacks first (see techniques/flame-graphs), then use PMCs to explain why the hot code is slow. (BPF Performance Tools, ch. 6 CPUs, 6.1.3) (BPF Performance Tools, ch. 7 Memory, 7.1.3) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA)) ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=1485s), 00:24:45)
- In Fast by Friday, PMC work comes on Thursday, last, because configuration, code paths and static tuning usually hold bigger wins (see methods/fast-by-friday). ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1584s), 00:26:24)
- In the USE method, PMCs are the only view of memory-bus, CPU-interconnect and I/O-interconnect utilization and saturation, which are otherwise blind spots (see methods/use). ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=2443s), 00:40:43) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=2041s), 00:34:01) ([Solaris Performance: Introduction](https://www.brendangregg.com/Slides/Sun2007_Solaris_Performance_Intro.pdf))
- In TSA, PMCs split the Executing state into memory-stall cycles and productive cycles (see methods/tsa). ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
- Start from a quantified problem on busy CPUs. Do not go hunting with counters. Ignore CPI on CPUs below about 5% busy, where it is noisy and irrelevant. ([AMD64 PICs, CPI](https://www.brendangregg.com/blog/2007-02-27/amd64-pics.html))
- Deep cycle analysis with CLI tools and vendor manuals can take days. Intel VTune, AMD uProf, pmu-tools and perf's named events shorten it. (Systems Performance 2e, ch. 6 CPUs, 6.5.5) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=4291s), 01:11:31) ([Brendan Gregg - Linux Profiling at Netflix - SCALE 13x](https://www.youtube.com/watch?v=TnrXR6rYtQk&t=3226s), 00:53:46)
- If an agent summarizes PMC output, ask it explicitly for fixes and next measurements. Without vendor-level knowledge the raw output is hard to interpret. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1045s), 00:17:25) ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=288s), 00:04:48)

## Step 0: confirm PMC access before planning anything

```sh
# group 2
# Read-only and instant; negligible overhead.
perf list
sysctl kernel.perf_event_paranoid
dmesg | grep -i pmu
dmesg | grep -i pebs
```

```sh
# group 2
# Counting mode for 1 s: near-zero overhead.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf stat -e cycles,instructions -a -- sleep 1
# 1 s timer profile at 99 Hz, low overhead; writes $D/perf.data.
# -v prints a warning if perf falls back from hardware cycles to cpu-clock.
perf record -o $D/perf.data -v -F 99 -a -- sleep 1
rm -r "$D"
```

| Signal | Meaning | Action |
|---|---|---|
| `<not supported>` for cycles and instructions | The hypervisor hides PMCs. This is a platform limit, not a perf bug, and the value is not zero. | Use bare metal or an instance type with PMCs. Otherwise rely on software metrics and flame graphs. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw&t=254s), 00:04:14) ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.9) |
| Zero counts for hardware events | No PMC access in the guest | Same as above ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=248s), 00:04:08) ([eBPF: Unlocking the Kernel](https://www.youtube.com/watch?v=Wb_vD3XZYOA&t=607s), 00:10:07) |
| `perf record -v` warns of a cpu-clock fallback | Timer sampling cannot see code that runs with IRQs disabled (parts of the scheduler and interrupt paths) | Measure IRQ time separately (see resources/cpu). (BPF Performance Tools, ch. 6 CPUs, 6.2.4) |
| dmesg says PEBS was disabled due to CPU errata | Precise sampling is unavailable | Update intel-microcode and reboot. ([Linux perf Examples](https://www.brendangregg.com/perf.html)) |
| Permission errors | `perf_event_paranoid` blocks hardware events. In containers, perf tools need `CAP_PERFMON`, `CAP_SYS_PTRACE` and `CAP_SYS_ADMIN`. | Run from the host, or have the owner adjust settings (see environments/containers-cgroups). ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30)) |
| Kernel-mode counts suspiciously low | A restrictive paranoid level drops kernel counts, and perf labels them `:u`, so it is silent only if unnoticed. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Container settings may also drop them. (not from Gregg's material: a note on later Linux changes, still to be confirmed) | Check before trusting kernel-heavy numbers. |
| IPC above 80, or near-zero GHz, in a VM | A c5.18xl `perf stat` example showed 84.32 IPC and 0.006 GHz with all PMCs available | Such values can appear even when the instance exposes PMCs. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA)) |

- Exposure depends on the hypervisor and the instance type:
  - 2014 EC2 Xen guests had no PMCs.
  - 2017 dedicated Xen hosts exposed the seven architectural events. Gregg's `vpmu=ipc`/`vpmu=arch` Xen patch is one example of such a whitelist, though EC2's implementation may differ. ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html))
  - Nitro exposed hundreds, and bare metal exposes all of them.

  ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) ([AWS EC2 Virtualization 2017: Introducing Nitro](https://www.brendangregg.com/blog/2017-11-29/aws-ec2-virtualization-2017.html)) ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw&t=389s), 00:06:29)
- Test every instance type rather than assuming. Full-socket and metal sizes expose the most, and PEBS is sometimes present too. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA)) ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4)) ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0))
- Missing PMCs do not block code-path profiling, because timer-based `perf record -F 99 -a -g` works in guests. They do block IPC, cache and stall analysis (see environments/cloud-and-vms). ([From Clouds to Roots: Performance Analysis at Netflix](https://www.brendangregg.com/blog/2014-09-27/from-clouds-to-roots.html)) ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2701s), 00:45:01)
- Without PMCs, MSRs may still give the real clock rate and turbo ratio (Step 3). Alternatively move to an instance type that exposes PMCs. Gregg expected wins of 5-10% or more from that visibility. ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k)) ([AWS EC2 Virtualization 2017: Introducing Nitro](https://www.brendangregg.com/blog/2017-11-29/aws-ec2-virtualization-2017.html))
- On 3.x kernels, PMC accounting bugs produced bogus IPC. The 2017 cloud work used kernel 4.4 or later. ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html))

## Step 1: count cycles, instructions and IPC

```sh
# group 2
# Counting mode only: near-zero overhead. Every command is bounded by sleep, timeout or COMMAND.
perf stat -a -- sleep 10
perf stat -a -d -- sleep 10
perf stat -e cycles,instructions -p PID -- sleep 10
perf stat -e cycles,instructions -a -I 1000 -- sleep 10
perf stat -e cycles,instructions -a -A -I 1000 -- sleep 5
perf stat -e cycles:k,instructions:k -a -- sleep 10
perf stat -e cycles:u,instructions:u -a -- sleep 10
perf stat -d COMMAND
timeout 10 pmcarch 1
timeout 10 pmcarch -p PID 1
```

Illustrative shape of the output (values invented):

```text
 Performance counter stats for 'system wide':

     40,012.53 msec cpu-clock          #    4.000 CPUs utilized
 116,437,280,451      cycles           #    2.910 GHz                 (75.02%)
  72,190,113,906      instructions     #    0.62  insn per cycle      (75.02%)
   <not supported>      stalled-cycles-backend
```

**Reading the output**
- By default `perf stat` reports these counters. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.9) (Systems Performance 2e, ch. 6 CPUs, 6.6.13) (BPF Performance Tools, ch. 6 CPUs, 6.2.2)
  - task-clock, context switches, migrations and faults
  - cycles, with GHz
  - instructions, with IPC
  - branches and branch misses

  `-d` adds L1-dcache and LLC counters.
- Read "insn per cycle" as IPC, and take CPI as 1/IPC. The cycles line also gives the effective GHz ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html)) ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html)). Older perf prints "insns per cycle" (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- A percentage in parentheses or brackets means the counter was multiplexed and the value scaled. Treat it as an estimate, and count fewer events at once for accuracy. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw)) ([Linux perf Examples](https://www.brendangregg.com/perf.html))

**Scoping the count**
- For imbalance, `-A` gives per-CPU counts, `-I` per-interval counts, and `--per-core` or `--per-socket` aggregated counts. (Systems Performance 2e, ch. 13 perf, 13.8.3)
- perf counts user and kernel by default, and `:u` or `:k` restricts to one. Make sure kernel mode is included for kernel-heavy work such as NFS or networking. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

**Choosing events**
- Request the smallest event set that answers the question, and say why each event is there. Keep the list near the number of hardware counters, so the counts stay exact. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.9) ([AMD64 PICs, CPI](https://www.brendangregg.com/blog/2007-02-27/amd64-pics.html))
- Pair events so that each ratio has both halves, as pmcarch does:
  - cycles with instructions
  - branches with branch misses
  - LLC references with LLC misses

  (Systems Performance 2e, ch. 6 CPUs, 6.6.11) ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw&t=725s), 00:12:05)
- To keep both halves of a ratio in the same time slices when multiplexing, use perf's brace group syntax, shown in the block below. A group larger than the free counters may not be counted at all (lab check pending). ([SiyuanSun0736/perf_skill](https://github.com/SiyuanSun0736/perf_skill))

```sh
# group 2
# Counting mode, near-zero overhead. Braces ask perf to schedule each group as a unit.
perf stat -e '{cycles,instructions},{branches,branch-misses}' -a -- sleep 10
```

**Tools**
- `pmcarch` (pmc-cloud-tools) covers the seven architectural PMCs in counting mode. It prints CYCLES and INSTRUCTIONS (raw counts), IPC, BR_RETIRED, BR_MISPRED, BMR%, LLCREF, LLCMISS and LLC% each interval. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw&t=799s), 00:13:19) (Systems Performance 2e, ch. 6 CPUs, 6.6.11) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=160s), 00:02:40)
- Treat pmcarch as a source of event ideas for perf. Without the script, use `perf stat` with cycles, instructions, branch and LLC events. (Systems Performance 2e, ch. 6 CPUs, 6.6.11) ([Computing Performance 2021: What's on the Horizon](https://www.brendangregg.com/Slides/YOW2021_ComputingPerformance.pdf))
- `tiptop` gives a top-like per-process view of IPC, cache-miss % and branch-miss %. It is largely unmaintained and may not compile. (not from Gregg's material: a note on later Linux changes, still to be confirmed) ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=155s), 00:02:35) ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html))
- For efficiency comparisons, compute cycles per operation for competing implementations under identical traffic: `perf stat` cycles divided by the operation count. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1669s), 00:27:49)
- Preinstall the counter tooling in the crisis kit. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)) (Systems Performance 2e, ch. 4 Observability Tools, 4.1.2)
  - `linux-tools-$(uname -r)`, which provides perf and turbostat
  - `cpuid` and `msr-tools`
  - Gregg's msr-cloud-tools and pmc-cloud-tools

## Step 2: interpret IPC

| IPC (CPI) | Reading | Next step |
|---|---|---|
| Below about 0.2 (CPI about 5 or more), CPU busy | Stall-bound, usually on memory, the memory bus or the interconnect, including remote NUMA. A faster clock only adds stall cycles. | Step 4: break down cache, TLB, NUMA and uncore activity. (Systems Performance 2e, ch. 6 CPUs, 6.5.5) (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=133s), 00:02:13) |
| About 0.2 to 1 | Stall-heavy. Production commonly lands at 0.2-0.8, and Netflix services showed 0.11-0.7. | IPC near 0.6 implies about 2x headroom from better memory behaviour. Drill into stalls. ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=804s), 00:13:24) ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=1354s), 00:22:34) |
| Above about 1 (book) | Instruction-bound: the cycles mostly retire instructions | Use a CPU flame graph to remove work. A faster clock helps here. (Systems Performance 2e, ch. 6 CPUs, 6.3.7) ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html)) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA)) |
| High, but throughput is flat | Spin locks or busy-waits retire instructions quickly while making no progress | Check lock contention (see resources/scheduler-and-locks). ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=3367s), 00:56:07) ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html)) |
| Falling across a change or over time | Likely causes: remote NUMA memory or interconnect contention, cache thrashing by a co-tenant, KPTI TLB flushing, or hyperthread contention above about 50% busy | Compare cache and TLB events and tlbstat before and after. (Systems Performance 2e, ch. 6 CPUs, 6.4.1) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=84s), 00:01:24) |

**Calibrating the thresholds**
- These thresholds are processor-dependent. Calibrate them on the target hardware and runtime, and repeat on new hardware. (Systems Performance 2e, ch. 6 CPUs, 6.5.5) ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html)) ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw&t=597s), 00:09:57)
  1. Measure a known memory-bound program.
  2. Measure a known instruction-bound program.
  3. Use the midpoint of the two IPC values as your split. ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html))
- Compare IPC with the core's retire width. On a 4-wide core, 0.78 is about 20% of peak. A NOP loop should approach the issue width, which makes it a sanity check for the counters. ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html)) ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html))
- Practical targets: about 1.5 is a good result after tuning, and microbenchmarks reach about 4. A register-only microbenchmark on the 3-wide AMD64 peaked at CPI about 0.34 (about 3 IPC), so the maximum depends on the CPU model. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw&t=539s), 00:08:59) ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=804s), 00:13:24) ([AMD64 PICs, CPI](https://www.brendangregg.com/blog/2007-02-27/amd64-pics.html))

**Using IPC**
- IPC measures how efficiently instructions run, not whether they are useful. A register-only spin loop raises IPC while wasting CPU. (Systems Performance 2e, ch. 6 CPUs, 6.3.7)
- Use IPC as a before/after validation metric. A NUMA tuning raised IPC from 0.72 to 0.89 (+24%), matching a 20-30% throughput gain. (Systems Performance 2e, ch. 6 CPUs, 6.6.13)
- A 3x IPC gap alone can explain a 3x latency gap between hosts. Also compare the CPU model and LLC size, because hardware differences shift IPC. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=218s), 00:03:38) (Systems Performance 2e, ch. 16 Case Study, 16.1.4)
- If IPC is flat and the code is unchanged but cost per operation moved, check the clock rate next. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=1053s), 00:17:33)

## Step 3: check the real clock rate before comparing

```sh
# group 2
# Read-only and instant; negligible overhead.
cpupower frequency-info
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor
grep "model name" /proc/cpuinfo
```

```sh
# group 2
# Counting mode, near-zero overhead.
perf stat -e cycles,ref-cycles -a -- sleep 10
# turbostat and rdmsr read MSRs (root plus the msr module). Negligible overhead.
timeout 20 turbostat --interval 5
rdmsr -a 0xe8
rdmsr -a 0xe7
```

```sh
# group 3
modprobe msr
# rollback: modprobe -r msr
cpupower frequency-set -g performance
# rollback: cpupower frequency-set -g GOVERNOR   (the value read from scaling_governor above)
```

**Measuring the clock**
- Turbo Boost and SpeedStep change the clock, so the same %CPU can mean different amounts of work. Compare `cycles` with `ref-cycles`, or use turbostat. ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf)) ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=980s), 00:16:20)
- Record the effective MHz with every benchmark. Identical instances benchmarked up to about 30% apart because of turbo, and identical servers differed by about 5% from cooling and rack position. ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=3047s), 00:50:47) ([The MSRs of EC2](https://www.brendangregg.com/blog/2014-09-15/the-msrs-of-ec2.html))
- In turbostat, compare `Bzy_MHz` across hosts. `Avg_MHz` includes idle time, and `TSC_MHz` is invariant, so it does not reflect core speed. ([Sloth Cloud Instance](https://www.brendangregg.com/blog/2018-05-19/sloth-cloud-instance.html))
- Effective MHz equals base × ΔAPERF/ΔMPERF (MSRs 0xe8 and 0xe7). ([The MSRs of EC2](https://www.brendangregg.com/blog/2014-09-15/the-msrs-of-ec2.html))
  - A ratio above 1 means turbo, and below 1 means throttling.
  - Always use deltas, never single reads.

**Cases**
- Cycles per operation fell 1.8x as load rose. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=864s), 00:14:24)
  - Caches, IPC and flame graphs were ruled out in turn.
  - The governor was running at about 1.6 GHz at low load and 3.0 GHz at high load. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c))
- An EC2 instance ran at about 130-160 MHz against a 2500 MHz base. ([Sloth Cloud Instance](https://www.brendangregg.com/blog/2018-05-19/sloth-cloud-instance.html))
  - turbostat confirmed the showboost reading, and simple timed commands were very slow. ([Sloth Cloud Instance](https://www.brendangregg.com/blog/2018-05-19/sloth-cloud-instance.html))
  - The cause was on the host side, so escalate or replace the instance. ([Sloth Cloud Instance](https://www.brendangregg.com/blog/2018-05-19/sloth-cloud-instance.html))

**VMs and MSR access**
- On VMs, don't infer speed from TSC or `/proc/cpuinfo` MHz. `cpu MHz` is the current, possibly power-saved, frequency; take the base from `model name`. ([Sloth Cloud Instance](https://www.brendangregg.com/blog/2018-05-19/sloth-cloud-instance.html)) (Systems Performance 2e, ch. 16 Case Study, 16.1.4)
- MSR access can be blocked. (Systems Performance 2e, ch. 6 CPUs, 6.9.4) ([The MSRs of EC2](https://www.brendangregg.com/blog/2014-09-15/the-msrs-of-ec2.html))
  - Guests may filter MSRs, so turbostat and showboost can fail.
  - RAPL power fields read 0 in VMs.
  - Kernel lockdown or secure boot may also restrict MSR access.
- Never write or fuzz MSRs on production or shared hardware. MSR layouts are model-specific, so check them in the Intel SDM for your model. ([The MSRs of EC2](https://www.brendangregg.com/blog/2014-09-15/the-msrs-of-ec2.html))
- CPU temperature rises initially with load and then drops sharply; the post asks whether fans kicked in but found no fan RPM MSRs to confirm. ([The MSRs of EC2](https://www.brendangregg.com/blog/2014-09-15/the-msrs-of-ec2.html))

## Step 4: break down the stalls

### 4a. Top-down split (where supported)

```sh
# group 2
# Counting mode, near-zero overhead.
perf stat -M TopdownL1 -a -- sleep 10
```

On a Broadwell VM, plain `--topdown` printed negative bad speculation, so use `-M TopdownL1`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

- The top-down tree sorts issue slots into four categories. ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))

  | Issue slot | Category | Meaning |
  |---|---|---|
  | uop issued and retired | Retiring | Useful work (good) |
  | uop issued, never retired | Bad Speculation | Branch mispredicts |
  | No uop issued, allocation stall | Back-End Bound | Memory or execution units ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) |
  | No uop issued, no allocation stall | Front-End Bound | Fetch, decode, i-cache, code layout ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) |

- Drill into the dominant category. ([MeetBSD CA: Performance Analysis of BSD](https://www.brendangregg.com/blog/2015-03-06/performance-analysis-bsd.html)) ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html))
  - The frontend covers fetch, decode, i-cache and mispredicts.
  - The backend covers memory, data cache and execution resources.
- Top-down needs more than the seven architectural PMCs. pmu-tools `toplev` automates it, and support varies by CPU and perf version. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw)) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=1615s), 00:26:55) ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html))
- The generic `stalled-cycles-frontend` and `stalled-cycles-backend` events often show unsupported on Intel. Use top-down instead. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw)) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=1316s), 00:21:56)

### 4b. Caches

```sh
# group 1
lscpu
getconf -a
cat /sys/devices/system/cpu/cpu0/cache/index0/size
```

```sh
# group 2
# Counting mode, near-zero overhead. Keep event lists short to avoid multiplexing.
perf stat -e instructions,cycles,L1-dcache-load-misses,LLC-load-misses,dTLB-load-misses -a -- sleep 10
perf stat -e LLC-loads,LLC-load-misses,LLC-stores,LLC-prefetches -p PID -- sleep 10
perf stat -e L1-icache-load-misses,L1-dcache-loads,L1-dcache-load-misses,LLC-loads,LLC-load-misses -a -I 1000 -- sleep 5
perf stat -e cache-references,cache-misses -a -- sleep 10
```

**Reading cache events**
- L1 misses are loads that go beyond L1, and LLC misses approximate main-memory loads. The gap between the two shows how much L2 and L3 help. (Systems Performance 2e, ch. 6 CPUs, 6.6.13) (BPF Performance Tools, ch. 7 Memory, 7.2.3)
- The generic `cache-references` and `cache-misses` events are a rough stand-in for the LLC events, and give an approximate LLC hit ratio. ([Working Set Size Estimation](https://www.brendangregg.com/wss.html)) (BPF Performance Tools, appendix B bpftrace Cheat Sheet)
- Low IPC plus a high LLC miss rate means memory-bound. The next step is sampling stacks on `LLC-load-misses` (Step 5). (Systems Performance 2e, ch. 16 Case Study, 16.1.5) ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y))
- When throughput drops, compare the LLC hit ratio rather than the reference count, because references fall with throughput anyway. ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html))

**Reference points**
- For the LLC hit ratio, aim near 99% and treat 77% as poor; one comparison showed about 30% on a saturated host and about 90% on a container host. ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=1442s), 00:24:02) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=270s), 00:04:30)
  - A cache-thrashed host showed 30% with IPC 0.56.
  - A healthy host showed 90% with IPC 1.5.
- An LLC hit rate well below L1 (about 75-85% vs 98%) with low IPC points to data layout, working-set size or NUMA placement. ([CacheKit](https://www.brendangregg.com/cachekit.html)) ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html))
- High L1 I-cache misses suggest a large code footprint, such as JIT output or heavy inlining, or frequent switching between programs. ([CacheKit](https://www.brendangregg.com/cachekit.html)) ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo&t=2422s), 00:40:22)

**Before inferring sizes**
- Working-set size (WSS) inference from hit ratios is weak. ([Working Set Size Estimation](https://www.brendangregg.com/wss.html))
  - About 100% hits with a high reference count suggests a single-threaded WSS smaller than that cache, and only possibly bigger than the caches before it; a multi-threaded WSS can span several caches. ([Working Set Size Estimation](https://www.brendangregg.com/wss.html))
  - Never interpolate the WSS from a moderate hit ratio; confirm with a page-based tool. ([Working Set Size Estimation](https://www.brendangregg.com/wss.html))
- Check cache sizes and the NUMA layout before interpreting miss rates. An lmbench `lat_mem_rd` sweep shows each level's size and latency. ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU)) ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2154s), 00:35:54)

### 4c. TLB

```sh
# group 1
grep pcid /proc/cpuinfo
grep AnonHugePages /proc/PID/smaps
```

```sh
# group 2
# Counting mode, near-zero overhead. Walk-cycle event names are Intel-specific; check perf list.
perf stat -e dTLB-load-misses,iTLB-load-misses -a -- sleep 10
perf stat -e cycles,dtlb_load_misses.walk_active,itlb_misses.walk_active -a -- sleep 10
timeout 10 tlbstat -C0 1
```

In a KVM guest on kernel 6.8, `dtlb_load_misses.walk_active` is not found. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

**Measuring walk cycles**
- `tlbstat` reports these columns. (Systems Performance 2e, ch. 6 CPUs, 6.6.12) ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo&t=2256s), 00:37:36) ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html))
  - cycles, instructions and IPC
  - DTLB and ITLB walks
  - DTLB% and ITLB%: the share of cycles with a page walk active (Systems Performance 2e, ch. 6 CPUs, 6.6.12)

  With perf, divide walk-active cycles by total cycles.
- A KPTI stress test spent about half of its cycles in TLB walks; similar shares in production would point tuning at the TLB. (BPF Performance Tools, ch. 6 CPUs, 6.2.2)

**Cases**
- In the KPTI cases, IPC fell to 0.10 (from 0.86 without PTI) with about half of all cycles in DTLB and ITLB walks. ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html)) ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8)) (Systems Performance 2e, ch. 6 CPUs, 6.6.12)
  - With THP, DTLB walks fell to nearly zero.
  - Check PCID support.
- If ITLB walks stay high after enabling huge pages, check in smaps whether program text is on huge pages. ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html))
- THP was enabled for high TLB stalls and gave no gain. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=1106s), 00:18:26) ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1597s), 00:26:37)
  - AnonHugePages covered only 4%, because the setting never applied to existing memory. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=1106s), 00:18:26)
  - Restart the app, then re-measure with PMCs.
- THP can also regress. On Ivy Bridge, limited large-page TLB entries made THP about 25% slower; verify with TLB-miss counters (see resources/memory). ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1622s), 00:27:02)

### 4d. Branches

- About 1-1.5% branch misprediction (BMR%) was the typical baseline, and around 2% was not the problem in the examples. Several percent or more deserves stack sampling on branch misses. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw)) ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=804s), 00:13:24) ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html))
- Per-branch taken probability on Intel uses the recipe below. (lab check pending) ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))
  1. Sample the taken and not-taken retired-branch events, precise and user-only, in one group. Use a lower `-c` for short runs. ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))
  2. Annotate with `perf annotate`.
  3. Correct for macrofusion: when a compare fuses with the following conditional jump, the counts land on the compare, so move them to the jump. ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))
  4. Compute taken% as taken / (taken + not-taken), per source line.

```sh
# group 2
# Intel only; check perf list for the branch event names. Overflow sampling every 1000 branches: overhead scales with the branch rate. Writes perf.data.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -c 1000 -e '{BR_INST_RETIRED.NEAR_TAKEN:upp,BR_INST_RETIRED.NOT_TAKEN:upp,cycles:u}' -- COMMAND
perf annotate --source --ignore-vmlinux -l -n --stdio -i $D/perf.data
rm -r "$D"
```

### 4e. Memory bus, interconnect and NUMA

```sh
# group 2
# Read-only and instant; negligible overhead.
numastat
numactl --hardware
```

```sh
# group 2
# Counting mode, near-zero overhead. Uncore PMU names are vendor-specific; check perf list for imc, df or upi.
perf stat -e uncore_imc/data_reads/,uncore_imc/data_writes/ -a -I 1000 -- sleep 10
timeout 10 pcm-memory
```

In a KVM guest on kernel 6.8, `uncore_imc` fails with "Bad event or PMU". (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

```sh
# group 3
# Experiment: bind to one NUMA node. Rollback: stop the command and restart it without numactl.
numactl --cpunodebind=0 --membind=0 COMMAND
```

**USE metrics for interconnects**
- In USE terms, interconnect utilization is port or bus throughput against its maximum, saturation is stall cycles, and errors are whatever vendor events exist. (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) ([The USE Method](https://www.brendangregg.com/usemethod.html))
- Core counters cannot show the memory bus. (Systems Performance 2e, appendix A USE Method: Linux)
  - Intel uncore IMC events give memory-bus throughput.
  - `amd_df` gives the AMD data fabric.
  - Intel PCM also reports per-socket bandwidth.
- For I/O interconnects without PMCs, infer utilization from iostat and network throughput. (Systems Performance 2e, appendix A USE Method: Linux)
- On multi-socket hosts, compare uncore memory bandwidth with numastat locality. Some PMCs separate local from remote accesses. (Systems Performance 2e, ch. 6 CPUs, 6.6.13) (Systems Performance 2e, ch. 7 Memory) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html))

**Testing for NUMA and interconnect limits**
- Binding to one node can be quicker than studying PMC manuals; a 50% gain points at NUMA. Offlining CPUs is only a partial test, because that node's memory stays in use. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=2328s), 00:38:48)
- Drill down on an interconnect in this order. A plateau after the mitigations means the limit is hardware. ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html))
  1. Measure CPI.
  2. Measure per-socket and per-link bandwidth against the maximum.
  3. Map the hot links to the topology.
  4. Mitigate with zero-copy, device placement or binding.
  5. Re-measure.
- A busy link shared by many cores causes stalls even when it is below 100% in a one-second sample. ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html))
- Case: 10GbE ports could not reach line rate while kernel CPI was about 11.7. ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html)) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1959s), 00:32:39)
  - An interconnect upgrade gave 25-75% more throughput.
  - Faster CPUs on the old interconnect gave nothing.

**Hardware and errors**
- Bandwidth-bound workloads at IPC 0.1-0.2 can gain up to about 2x from DDR5 or HBM. Latency-bound ones gain little, because DRAM latency has stayed around 14 ns. ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=856s), 00:14:16) ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=1726s), 00:28:46)
- For CPU errors, rely mainly on MCEs in dmesg. Error PMCs, such as AMD's ECC scrubber event, are rare and read as raw events. (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html))

### 4f. False sharing and single units

```sh
# group 2
# Samples memory accesses; overhead is not quantified in the sources, so keep the window short. Writes perf.data.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf c2c record -o $D/perf.data -- -a sleep 10
perf c2c report -i $D/perf.data --stdio
# Counting mode, near-zero overhead. Intel event name; check perf list.
perf stat -e arith.divider_active,cycles -a -- sleep 10
rm -r "$D"
```

In a KVM guest on kernel 6.8, `arith.divider_active` is not found, and `perf c2c` and `perf mem` report "memory events not supported". (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

- `perf c2c` (4.10+) finds cacheline contention. False sharing, such as adjacent locks on one line, is fixed by padding each lock to its own cache line. (Systems Performance 2e, ch. 13 perf, 13.13) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=2209s), 00:36:49) ([Linux perf Examples](https://www.brendangregg.com/perf.html))
- A win confined to one hardware unit cannot exceed that unit's share of production cycles. ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4)) ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=186s), 00:03:06)
  - A claimed 2.6x divider win meant under 1% on services that spent under 1% of cycles in `div`. ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=186s), 00:03:06)
- AVX-SSE transition penalty on Intel: count `other_assists.avx_to_sse` and `other_assists.sse_to_avx`. A non-zero avx_to_sse count confirms the penalty. These events exist only on some generations. (lab check pending) ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))
- SIMD use on Intel: compare the `fp_arith_inst_retired` scalar and packed counts. Vectorization is active when the packed counts are non-zero and the scalar count is negligible. (lab check pending) ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))

```sh
# group 2
# Counting mode, near-zero overhead; bounded by COMMAND. Intel event names vary by generation; check perf list.
perf stat -e other_assists.avx_to_sse,other_assists.sse_to_avx COMMAND
perf stat -e fp_arith_inst_retired.scalar_double,fp_arith_inst_retired.256b_packed_double,fp_arith_inst_retired.512b_packed_double COMMAND
```

## Step 5: attribute events to code (overflow sampling)

```sh
# group 2
# Overflow sampling: cost scales with the sample rate. Measure the event rate with perf stat first.
# Each command runs 5-10 s and writes perf.data.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -e LLC-load-misses -c 10000 -a -g -- sleep 10
perf record -o $D/perf.data -e L1-dcache-load-misses -c 100000 -a -g -- sleep 5
perf record -o $D/perf.data -e cycles:pp -a -g -- sleep 10
perf record -o $D/perf.data -vv -e cycles:pp -a -- sleep 1
perf report -i $D/perf.data -n --stdio
perf report -i $D/perf.data -D | tail -20
perf annotate -i $D/perf.data --stdio FUNCTION
rm -r "$D"
```

```sh
# group 2
# Read-only and instant; negligible overhead.
sysctl kernel.perf_event_max_sample_rate kernel.perf_cpu_time_max_percent kernel.perf_event_max_stack
```

**Choosing the period**
- `-c N` takes one sample, with a stack when `-g` is given, every N events. This attributes misses to code paths, for example kernel `copy_user` for a read-heavy tool. (BPF Performance Tools, ch. 6 CPUs, 6.2.3) (BPF Performance Tools, ch. 7 Memory, 7.2.3) ([SCALE13x: Linux Profiling at Netflix](https://www.brendangregg.com/blog/2015-02-27/linux-profiling-at-netflix.html))
- Use a large sampling period for high-frequency events, so fewer events go into each sample. (BPF Performance Tools, ch. 7 Memory, 7.2.3) ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html)) ([Performance Analysis for BSD](https://www.youtube.com/watch?v=uvKMptfXtdo&t=1789s), 00:29:49)
  - Use a large value for frequent events such as L1 misses, because too low a value perturbs the workload. (BPF Performance Tools, ch. 7 Memory, 7.2.3)
  - Even one sample in 1,000,000 events over 10 s produced 14 MB. ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html))
- Overhead depends on the interrupt rate and on whether you capture only the PC or full stacks. ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html))
- Without `-c`, perf record frequency-samples PMC events at about 4000 Hz per CPU and does not say so. `-vv` reveals it. (Systems Performance 2e, ch. 13 perf, 13.4.1)

**Lost samples and truncated stacks**
- `kernel.perf_event_max_sample_rate` and `kernel.perf_cpu_time_max_percent` silently throttle samples. Check for lost events at the end of `perf report -D`. (Systems Performance 2e, ch. 13 perf, 13.4.1)
- Truncated stacks on Linux: raise `kernel.perf_event_max_stack` (see techniques/perf). (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Legacy (BSD): the FreeBSD post set `kern.hwpmc.callchaindepth=32` in `/boot/loader.conf`, rebooted, and used `-z 32`. ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html))

### Skid and precise events

| Modifier | Meaning |
|---|---|
| none | Arbitrary skid (default) ([[SCaLE 13x] Brendan Gregg | Linux Profiling at Netflix](https://www.youtube.com/watch?v=5iQmm8J6sxU&t=2856s), 00:47:36) |
| `:p` | Constant skid ([[SCaLE 13x] Brendan Gregg | Linux Profiling at Netflix](https://www.youtube.com/watch?v=5iQmm8J6sxU&t=2871s), 00:47:51) |
| `:pp` | Zero skid requested; use this one in practice ([Brendan Gregg - Linux Profiling at Netflix - SCALE 13x](https://www.youtube.com/watch?v=TnrXR6rYtQk&t=2880s), 00:48:00) ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=266s), 00:04:26) |
| `:ppp` | Zero skid required; Gregg never saw it work ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo)) ([[SCaLE 13x] Brendan Gregg | Linux Profiling at Netflix](https://www.youtube.com/watch?v=5iQmm8J6sxU&t=2895s), 00:48:15) |

- Skid and out-of-order execution land samples past the causing instruction. A NOP-loop test put samples on every fourth instruction. ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c)) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.9)
- Without precise events, per-instruction time is inaccurate, though an experienced engineer may recognise that something is not quite right. ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=266s), 00:04:26) ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4))
- Precise sampling uses Intel PEBS or AMD IBS. (Systems Performance 2e, ch. 13 perf, 13.3) (Systems Performance 2e, ch. 13 perf, 13.9.2) ([Linux perf Examples](https://www.brendangregg.com/perf.html))
  - Only some events support it, and `perf list` marks them as Precise event. (Systems Performance 2e, ch. 13 perf, 13.3)
  - Confirm `precise_ip` with `perf record -vv`.
- Cache-miss sampling needs PEBS for an accurate instruction pointer. Without it, `perf annotate` blames where execution resumed. (BPF Performance Tools, ch. 2 Technology Background, 2.12) ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY)) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k))

### BPF on PMC overflow

```sh
# group 2
# One event in 1,000,000 fires the probe: low overhead. Counts are aggregated in kernel; exits after 10 s.
bpftrace -e 'hardware:cache-misses:1000000 { @[comm] = count(); } interval:s:10 { exit(); }'
bpftrace -e 'hardware:cache-misses:1000000 { @[comm, ustack] = count(); } interval:s:10 { exit(); }'
# BCC llcstat: LLC refs, misses and hit% per PID and CPU; samples 1 in 100 events by default (-c changes it); low overhead.
llcstat 10
```

- The bpftrace probe form is `hardware:EVENT:PERIOD` (alias `h`). Event names include cpu-cycles, instructions, cache-references, cache-misses, branch-instructions, bus-cycles, frontend-stalls, backend-stalls and ref-cycles. (BPF Performance Tools, appendix B bpftrace Cheat Sheet) (BPF Performance Tools, ch. 5 bpftrace, 5.9.5)
- From Linux 4.9, BPF can attach to PMC overflow events and count stacks in kernel instead of dumping every sample. For plain counts, keep using perf stat (see techniques/bpftrace, techniques/bcc-tools). (BPF Performance Tools, ch. 6 CPUs, 6.2.3) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) (BPF Performance Tools, ch. 5 bpftrace, 5.2.4)
- llcstat is a sampling tool, so its ratios can be inconsistent. Misses may even exceed references for a process. (BPF Performance Tools, ch. 6 CPUs, 6.3.16)

### Event and CPI flame graphs

- Any counter can drive a flame graph. LLC-miss graphs show the code paths that cause physical memory access. ([Java Mixed-Mode Flame Graphs at Netflix, JavaOne 2015](https://www.brendangregg.com/blog/2015-11-06/java-mixed-mode-flame-graphs.html)) ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=2848s), 00:47:28)
- A CPI flame graph uses cycles for width and CPI for color. ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html)) ([Efficient CPU flame graphs and Off-CPU flame graphs](https://www.youtube.com/watch?v=PIJL2BGjL-4&t=3799s), 01:03:19) ([Java Mixed-Mode Flame Graphs at Netflix, JavaOne 2015](https://www.brendangregg.com/blog/2015-11-06/java-mixed-mode-flame-graphs.html))
  - Blue is stall-bound: fix locality and data layout.
  - Red is instruction-bound: do less work.
- Build one in these steps. Full steps are in techniques/flame-graphs. ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html))
  1. Sample `cycles` and `instructions` at the same fixed `-c`. (not from Gregg's material: a note on later Linux changes, still to be confirmed) The color shows cycles per instruction. ([Efficient CPU flame graphs and Off-CPU flame graphs](https://www.youtube.com/watch?v=PIJL2BGjL-4))
  2. Fold each event separately.
  3. Combine them with `difffolded.pl`.
  4. Render in differential mode.
- Check the color direction against a known case, because `--negate` and the argument order flip it. This palette differs from other flame graph types. ([CPI Flame Graphs: Catching Your CPUs Napping](https://www.brendangregg.com/blog/2014-10-31/cpi-flame-graphs.html))

```sh
# group 2
# Overflow sampling 1 in 2,000,000 events for 10 s: modest overhead; writes perf.data.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -e cycles,instructions -c 2000000 -a -g -- sleep 10
rm -r "$D"
```

### Other hardware sources

- `perf mem record COMMAND` followed by `perf mem report` profiles memory accesses using PMC sampling. It depends on the hardware. (Systems Performance 2e, ch. 7 Memory, 7.5.10)
- LBR stacks (`--call-graph lbr`) need PMU access and reach only 16-32 frames, which is too shallow for full flame graphs. (Systems Performance 2e, ch. 13 perf, 13.9.3) ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) ([Linux perf Examples](https://www.brendangregg.com/perf.html))
- Intel PT traces every instruction, and its output is huge: over 260k lines for one `date` run. (Systems Performance 2e, ch. 13 perf, 13.13) ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=742s), 00:12:22) ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=1240s), 00:20:40)
  - Decode it with `perf script --insn-trace --xed`.
  - Keep the windows tiny.
  - Use it for deep dives, not triage.

```sh
# group 2
# Very high data volume: trace one short command only. Writes perf.data.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -e intel_pt//u -- COMMAND
perf script -i $D/perf.data --insn-trace --xed
rm -r "$D"
```

## Event names, raw events and portability

```sh
# group 2
# Counting mode, near-zero overhead. Raw codes are model-specific; check the vendor manual.
perf stat -e r003c,r00c0 -a -- sleep 5
perf stat -e cpu/event=0x0e,umask=0x01,inv,cmask=0x01/ -a -- sleep 5
perf stat -M METRICGROUP -a -- sleep 10
```

**Finding events**
- `perf list` shows these categories. (Systems Performance 2e, ch. 13 perf, 13.3)
  - Hardware events and Hardware cache events
  - Kernel PMU events
  - Vendor and uncore categories
  - Raw descriptors
  - pfm-events (5.8+)
- Prefer generic named events where they work. Switch to vendor names or raw events when the generic ones are missing, read zero, or give values that look wrong. (Systems Performance 2e, ch. 13 perf, 13.4) ([Linux perf Examples](https://www.brendangregg.com/perf.html)) ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw))

**Raw events**
- The raw form `rUUEE` combines umask and event; alternatively use `cpu/event=..,umask=../`. (Systems Performance 2e, ch. 13 perf, 13.4) ([Linux perf Examples](https://www.brendangregg.com/perf.html))
  - Use raw events when no name exists, or when a named value looks wrong. (Systems Performance 2e, ch. 13 perf, 13.4)
  - Name mappings can be buggy on new CPUs.
- The seven Intel architectural events are portable and enumerable via CPUID. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw)) ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.9)

  | Event | Raw code |
  |---|---|
  | Core cycles | `r003c` |
  | Instructions | `r00c0` |
  | Reference cycles | `r013c` |
  | LLC references | `r4f2e` |
  | LLC misses | `r412e` |
  | Branches | `r00c4` |
  | Mispredicts | `r00c5` |

**Portability**
- Event names and counter counts vary by CPU, so commands copied from another vendor may fail or measure something else. This maintenance cost helped retire CacheKit. ([MeetBSD CA: Performance Analysis of BSD](https://www.brendangregg.com/blog/2015-03-06/performance-analysis-bsd.html)) ([CacheKit](https://www.brendangregg.com/cachekit.html)) ([Performance Analysis for BSD](https://www.youtube.com/watch?v=uvKMptfXtdo&t=1805s), 00:30:05)
- Calibrate ambiguous events with synthetic workloads and check which counters move. ([AMD64 PICs, CPI](https://www.brendangregg.com/blog/2007-02-27/amd64-pics.html))
  - a register loop
  - sequential reads
  - strided reads

## Traps checklist

- [ ] Reading "100% CPU" without IPC: much of it may be stall cycles, and memory stalls are not iowait. (Systems Performance 2e, ch. 6 CPUs, 6.3.8) ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html))
- [ ] Too many events at once: CPUs have only about 2-12 counters, so perf multiplexes and the values become estimates. Keep lists near the counter count. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1903s), 00:31:43) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.9) ([AMD64 PICs, CPI](https://www.brendangregg.com/blog/2007-02-27/amd64-pics.html))
- [ ] Reading `<not counted>` as zero: the event never got a counter, for example because a group was larger than the free counters. Split the group or count fewer events. (lab check pending) ([SiyuanSun0736/perf_skill](https://github.com/SiyuanSun0736/perf_skill))
- [ ] Treating `<not supported>` as zero, or trusting generic stalled-cycles or LLC events that read 0 on some CPUs. ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) ([Linux perf Examples](https://www.brendangregg.com/perf.html))
- [ ] Comparing hosts without matching clock rate, CPU model, LLC size and context-switch rate. In the case study, 2M/s vs 1K/s switches thrashed the caches. (Systems Performance 2e, ch. 16 Case Study, 16.1.4) (Systems Performance 2e, ch. 16 Case Study, 16.1.6) ([CPU utilization is WRONG](https://www.youtube.com/watch?v=QkcBASKLyeU&t=151s), 00:02:31)
- [ ] Trusting instruction-level samples without precise events, especially for cache-miss events. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.9) ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=266s), 00:04:26)
- [ ] Applying one IPC threshold everywhere: old CPI rules date from 3-wide Opterons, and current cores are wider. ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=2590s), 00:43:10) ([AMD64 PICs, CPI](https://www.brendangregg.com/blog/2007-02-27/amd64-pics.html)) ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw&t=597s), 00:09:57)
- [ ] Assuming SMT siblings are cores: a sibling can use one thread's stall cycles, and high-IPC workloads contend more on a shared core. (Systems Performance 2e, ch. 6 CPUs, 6.3.6) ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html))
- [ ] Accepting a benchmark win or overhead figure at face value. A ~10% slowdown blamed on frame pointers could not be debugged without PMCs, and I-cache spillover is only a proposed theory for microbenchmark results. Also check whether the CPU special-cases the instruction under test. ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1561s), 00:26:01)
- [ ] Stopping at a throughput delta: explain the mechanism with counters such as IPC and TLB walk cycles. ([#Linux Performance 2018 - Brendan Gregg - #Percona Live 2018](https://www.youtube.com/watch?v=3jhl0v8MuDg&t=421s), 00:07:01)

## Diagnostic patterns

| Symptom | Counter evidence | Direction |
|---|---|---|
| Busy CPUs, faster CPUs don't help | Low IPC, high LLC miss %, high backend stalls | Reduce footprint, copies and allocations; improve locality, NUMA and zero-copy; buy bigger caches or faster memory. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw&t=621s), 00:10:21) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=1351s), 00:22:31) ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=1715s), 00:28:35) |
| VM vs container, same app, 2.6x apart | IPC 0.57 vs 1.52; LLC hit 30% vs 90% | Compare LLC size, workload complexity and context-switch rate. (Systems Performance 2e, ch. 16 Case Study, 16.1.5) (Systems Performance 2e, ch. 16 Case Study, 16.1.4) |
| High CPU with many migrations | High stalls or low IPC plus many cpu-migrations | Try affinity, cpusets or NUMA binding, then confirm CPU drops. ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1358s), 00:22:38) |
| JIT code grew very large | L1 I-cache and LLC misses rise | Reducing inlining gained about 5%; MaxInlineLevel defaults changed in JDK 14. ([[SCaLE 13x] Brendan Gregg | Linux Profiling at Netflix](https://www.youtube.com/watch?v=5iQmm8J6sxU&t=2480s), 00:41:20) (not from Gregg's material: a note on later Linux changes, still to be confirmed) |
| Server got cheaper per request as clients grew | Software metrics left a gap; IPC and LLC explained the rest | Track IPC and LLC against load. ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) |
| Fleet IPC drops on some hosts | Co-located workload causing cache interference | Collect architectural PMCs continuously, CPI2-style. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw)) ([PMCs on the Cloud (meetup)](https://www.youtube.com/watch?v=86Wj_-pWcwE)) |
| Benchmark plateaus, assumed bottleneck not saturated | Uncore, interconnect or NUMA link activity | Check them with PMCs, which commercial tools rarely show. ([When to Hire a Computer Performance Engineering Team (2025) part 1 of 2](https://www.brendangregg.com/blog/2025-08-04/when-to-hire-a-computer-performance-engineering-team-2025-part1.html)) |

## Accelerators (newer than the books)

- On Intel GPUs, EU stall sampling gives device instruction pointers and stall reasons. These are joined with eBPF CPU stacks into AI flame graphs. Read each tower bottom-up from the driver ioctl. ([AI Flame Graphs with eBPF](https://www.youtube.com/watch?v=W4IaI-OEFf8&t=180s), 00:03:00) ([AI Flame Graphs with eBPF](https://www.youtube.com/watch?v=W4IaI-OEFf8&t=312s), 00:05:12)
- Stall samples are not utilization: unlike timer-based samples, they do not see unstalled resource usage. `sbid` means a software scoreboard dependency. ([AI Flame Graphs](https://www.brendangregg.com/blog/2024-10-29/ai-flame-graphs.html))
- `iaprof` is an Intel-only prototype. Treat it as a lab tool. ([AI Flame Graphs with eBPF](https://www.youtube.com/watch?v=W4IaI-OEFf8&t=1827s), 00:30:27)
  - It needs EU stall support in the driver.
  - Its overhead was not measured.
- GTPin costs about 2x and is not for production. ([AI Flame Graphs with eBPF](https://www.youtube.com/watch?v=W4IaI-OEFf8&t=139s), 00:02:19)

## Conflicts and changes

- **IPC thresholds.** This file uses the book's version with per-platform calibration and gives the talks' figures as context. (Systems Performance 2e, ch. 6 CPUs, 6.5.5)
  - The books use roughly <0.2 low and >1 high, with calibration (Systems Performance 2e, ch. 6 CPUs, 6.5.5) (2020).
  - The 2009 talk used CPI ≥6 ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=2590s), 00:43:10) (2009).
  - The 2016 talk and an undated talk used about 2.0 as high and about 0.5 as low ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c)) (2016) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=683s), 00:11:23). The 2019 talk used about 1.5 as healthy and about 0.5 as poor ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=205s), 00:03:25) (2019).
  - The 2017 talks use a 1.0 split ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw)) (2017).
  - The 2018-2022 talks use <0.2 stall-bound and >2.0 instruction-bound ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=3367s), 00:56:07) ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=1730s), 00:28:50) (2018, 2022).
- **Number of hardware counters.** The sources give different counts, but they agree that the number is small. This file uses "about 2-12" and says to keep event lists short. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1903s), 00:31:43)
  - The books say perhaps as few as six (Systems Performance 2e, ch. 4 Observability Tools, 4.3.9) (2020) (BPF Performance Tools, ch. 2 Technology Background, 2.12) (2019).
  - A 2013 talk gives roughly 2-12 ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1903s), 00:31:43) (2013).
  - The 2007 post says 4 on Opteron ([AMD64 PICs, CPI](https://www.brendangregg.com/blog/2007-02-27/amd64-pics.html)); current CPUs typically have 4-8 plus fixed counters (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8).
- **Stall events.** `stalled-cycles-frontend/backend` appear as useful events in ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=2320s), 00:38:40) (2016). ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw)) (2017) shows them as `<not supported>` on an EC2 m4.16xl instance. This file uses the newer advice: top-down (`--topdown`, `-M TopdownL1`, toplev).
- **Cloud PMC access.** The newer state wins, and this file says to test each instance type. ([AWS EC2 Virtualization 2017: Introducing Nitro](https://www.brendangregg.com/blog/2017-11-29/aws-ec2-virtualization-2017.html))
  - EC2 guests did not have PMCs enabled by default in 2014-2015, although Xen can expose them to guests ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=3126s), 00:52:06) ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo))
  - Nitro and metal expose many or all PMCs per ([AWS EC2 Virtualization 2017: Introducing Nitro](https://www.brendangregg.com/blog/2017-11-29/aws-ec2-virtualization-2017.html)) (2017).
- **`:ppp`.** This file recommends `:pp`.
  - ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:33:52) (2016) suggests `:ppp` when precision matters.
  - The books list `cycles:ppp` first among default events (Systems Performance 2e, ch. 13 perf, 13.9.2) (2020).
  - ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo)) (2015) and ([[SCaLE 13x] Brendan Gregg | Linux Profiling at Netflix](https://www.youtube.com/watch?v=5iQmm8J6sxU&t=2900s), 00:48:20) report that `:ppp` never worked for Gregg.
- **Clock-rate tooling.** The file uses turbostat first.
  - `showboost` and `cputemp` are msr-cloud-tools shown working in EC2 ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=3102s), 00:51:42) (2014).
  - `turbostat` is the modern equivalent (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8).
  - MSRs were readable in 2014 Xen guests, but after XSA-108 AWS disabled the temperature MSRs ([The MSRs of EC2](https://www.brendangregg.com/blog/2014-09-15/the-msrs-of-ec2.html)) (2014).
- **Raw events.** The file uses named events and keeps raw events as a fallback. (Systems Performance 2e, ch. 13 perf, 13.3)
  - In 2015, Linux often needed raw codes ([MeetBSD CA: Performance Analysis of BSD](https://www.brendangregg.com/blog/2015-03-06/performance-analysis-bsd.html)) (2015).
  - Intel publishes event codes as JSON files and pfm-events arrived in 5.8 (2020), but readable names may be missing for your processor, and some PMCs may never get one (Systems Performance 2e, ch. 13 perf, 13.4)
- **`perf stat -a` default.** (BPF Performance Tools, ch. 6 CPUs, 6.2.2) (2019) notes that system-wide recently became the default. This file always passes `-a` explicitly to be safe across versions.
- **`--topdown` vendor support.** The file says support varies by CPU and perf version. On a Broadwell VM, `-M TopdownL1` worked while `--topdown` gave negative bad speculation. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) AMD was untested. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
  - ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE)) (undated) mentions only Intel, which added PEBS.
  - ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=3276s), 00:54:36) (2016) and ([Performance Analysis Methodology](https://www.brendangregg.com/methodology.html)) describe it as Intel.
- **LBR depth.** The file uses 16-32, as also given by ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html)) (2024).
  - The book gives 16 (Haswell) and 32 (Skylake) frames (Systems Performance 2e, ch. 13 perf, 13.9.3) (2020).
  - ([Linux perf Examples](https://www.brendangregg.com/perf.html)) says 8-32.
- **Interconnects.** The file uses the modern names.
  - The HyperTransport-era advice comes from ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=4200s), 01:10:00) (2012) and ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html)) (2009).
  - It now applies through Intel UPI and AMD Infinity Fabric uncore PMUs (not from Gregg's material: a note on later Linux changes, still to be confirmed).
- **`perf stat --topdown` interval (Step 4a).** The perf topdown documentation says the metric fields are 8 bits wide and lose precision over long periods, so use `-I` with a short interval ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/topdown.txt).
- **`perf annotate` vmlinux option (Step 4d).** The reference used `--no-vmlinux` ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills)). The current perf-annotate documentation names the option `--ignore-vmlinux` ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-annotate.txt), and the command now uses it.
- **`perf c2c record` syntax (Step 4f).** In the current perf-c2c synopsis, record-command options such as `-a` belong after `--`, followed by the command. The command is now `perf c2c record -- -a sleep 10` ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-c2c.txt).
