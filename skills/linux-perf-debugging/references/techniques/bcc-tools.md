# BCC tools (BPF Compiler Collection)

## When to load this file
Load this file after counter-based triage (vmstat, iostat, mpstat, the 60-second checklist) when you need kernel-level visibility on a live host. Typical cases:
- short-lived processes that top cannot see;
- latency histograms per layer (file system, block, run queue);
- slow operations above a threshold;
- off-CPU or waker stacks;
- TCP sessions, retransmits or drops, and DNS latency;
- a custom count or histogram of a kernel or user function.

Also load it when a BCC tool will not start, prints nothing, or prints numbers you do not trust.

## 1. Readiness check (do this first)

1. Most tools need Linux 4.9 or later and a few run on 4.4. Any current 5.x or 6.x kernel has every core feature. (Systems Performance 2e, ch. 15 BPF, 15.1.1) ([Linux eBPF Tracing Tools](https://www.brendangregg.com/ebpf.html))
2. The kernel needs CONFIG_BPF, CONFIG_BPF_SYSCALL, CONFIG_BPF_EVENTS and the BPF JIT, which are usually on by default. The CO-RE libbpf-tools also need CONFIG_DEBUG_INFO_BTF=y, which shows up as /sys/kernel/btf/vmlinux. Syscall tracepoints need CONFIG_FTRACE_SYSCALLS. (BPF Performance Tools, ch. 4 BCC, 4.3) ([Performance Wins with BPF: Getting Started](https://www.facebook.com/atscaleevents/videos/536868690830345), 00:18:49) ([BPF binaries: BTF, CO-RE, and the future of BPF perf tools](https://www.brendangregg.com/blog/2020-11-04/bpf-co-re-btf-libbpf.html)) (BPF Performance Tools, ch. 1 Introduction, 1.8)
3. Find the tools using the table below. If a bare tool name fails, that does not prove the tool is absent; it may just be off PATH or carry a suffix or prefix. (BPF Performance Tools, ch. 4 BCC, 4.3)
4. The tools run as root. Kernel 5.8 added CAP_BPF and CAP_PERFMON. Unprivileged BPF is usually disabled, and you should leave kernel.unprivileged_bpf_disabled non-zero. The error "Need super-user privileges" means the process lacks root or CAP_SYS_ADMIN. (BPF Performance Tools, ch. 4 BCC, 4.4.2) (BPF Performance Tools, ch. 11 Security, 11.1.2) ([BPF observability tools update (Developing BPF guidelines)](https://www.youtube.com/watch?v=Y-ROv4LsO0Q&t=626s), 00:10:26)
5. Inside a container, tracing usually needs host privileges. Run from the host, or from a privileged debug container that can share the target's namespaces. (Systems Performance 2e, ch. 4 Observability Tools, 4.1.2) ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=2003s), 00:33:23) (BPF Performance Tools, ch. 15 Containers, 15.1.2)
6. Before running a tool, read its `-h` (examples are at the end), the FIELDS and OVERHEAD sections of its man page, and its `*_example.txt`. The example numbers come from test systems, so they are not baselines. (BPF Performance Tools, ch. 4 BCC, 4.4.2) ([Ubuntu Xenial bcc/BPF](https://www.brendangregg.com/blog/2016-06-14/ubuntu-xenial-bcc-bpf.html)) ([USENIX/LISA 2016 Linux bcc/BPF Tools](https://www.brendangregg.com/blog/2017-04-29/usenix-lisa-2016-bcc-bpf-tools.html))

| Distro / build | Package | Location and naming |
|---|---|---|
| Debian, Ubuntu | `bpfcc-tools` or `bcc-tools` | `/usr/sbin` with a `-bpfcc` suffix (`opensnoop-bpfcc`), or unsuffixed in `/usr/share/bcc/tools` (BPF Performance Tools, ch. 4 BCC, 4.3) ([Performance Wins with BPF: Getting Started](https://www.facebook.com/atscaleevents/videos/536868690830345), 00:04:22) |
| Fedora, RHEL, upstream | `bcc-tools` | `/usr/share/bcc/tools`, often not on PATH (BPF Performance Tools, ch. 4 BCC, 4.3) (Systems Performance 2e, ch. 15 BPF, 15.1.1) |
| Snap | `bcc` | tools prefixed `bcc.` (BPF Performance Tools, ch. 4 BCC, 4.3) |
| libbpf-tools (CO-RE) | name varies by distro and release | standalone binaries; check which version the distro ships ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)) ([BPF observability tools update (Developing BPF guidelines)](https://www.youtube.com/watch?v=Y-ROv4LsO0Q&t=116s), 00:01:56) |

This file uses upstream tool names. On Debian/Ubuntu, append `-bpfcc`.

- Python BCC tools compile at runtime and need LLVM/Clang plus kernel headers, which can exceed 100 MB. libbpf-tools are small ELF binaries (opensnoop is about 151 KB stripped) that need only libelf, libz and libc. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)) ([BPF binaries: BTF, CO-RE, and the future of BPF perf tools](https://www.brendangregg.com/blog/2020-11-04/bpf-co-re-btf-libbpf.html)) ([Performance Wins with BPF: Getting Started](https://www.facebook.com/atscaleevents/videos/536868690830345), 00:17:50)
- Prefer the libbpf versions where they exist. Some packages still ship only the Python versions under suffixed names. ([BPF observability tools update (Developing BPF guidelines)](https://www.youtube.com/watch?v=Y-ROv4LsO0Q&t=116s), 00:01:56) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Install the tools before incidents, ideally in the base image, and run each one once to prove it works. Installing on an overloaded host during an incident is slow. (Systems Performance 2e, ch. 4 Observability Tools, 4.1.2) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=734s), 00:12:14) ([bpftrace (DTrace 2.0) for Linux 2018](https://www.brendangregg.com/blog/2018-10-08/dtrace-for-linux-2018.html))

Replace KERNEL with the output of `uname -r`:

```sh
# group 1
uname -r
ls -l /sys/kernel/btf/vmlinux
grep -E 'CONFIG_BPF|CONFIG_DEBUG_INFO_BTF|CONFIG_FTRACE_SYSCALLS' /boot/config-KERNEL
ls /usr/share/bcc/tools
ls /usr/share/bcc/tools/doc
ls /usr/sbin
```

```sh
# group 2
# Overhead: negligible (reads one sysctl value)
sysctl kernel.unprivileged_bpf_disabled
```

```sh
# group 3
# Debian/Ubuntu. Rollback: apt-get remove bpfcc-tools
apt-get install bpfcc-tools linux-headers-KERNEL
# Fedora/RHEL. Rollback: dnf remove bcc-tools
dnf install bcc-tools
# Current shell only. Rollback: start a new shell
export PATH=$PATH:/usr/share/bcc/tools
```

## 2. Where BCC fits: escalation order

1. Start with fixed counters (vmstat, mpstat, iostat), which are essentially free. (Systems Performance 2e, ch. 4 Observability Tools, 4.2.1)
2. Run the single-purpose BCC tool that matches the question, with no options, and read its output before going further. (Systems Performance 2e, ch. 15 BPF, 15.1.3) (BPF Performance Tools, ch. 4 BCC, 4.4.3)
3. If no canned tool fits, use the multi-tools (funccount, stackcount, argdist, funclatency, trace). These require you to pick the event source yourself. (BPF Performance Tools, ch. 4 BCC, 4.4.4) (Systems Performance 2e, ch. 15 BPF, 15.1.4)
4. If visibility is still missing, write bpftrace; see techniques/bpftrace. (BPF Performance Tools, ch. 1 Introduction, 1.9) ([BPF binaries: BTF, CO-RE, and the future of BPF perf tools](https://www.brendangregg.com/blog/2020-11-04/bpf-co-re-btf-libbpf.html))
5. Write libbpf C or BCC Python only for products, agents or other complex tools. ([BPF binaries: BTF, CO-RE, and the future of BPF perf tools](https://www.brendangregg.com/blog/2020-11-04/bpf-co-re-btf-libbpf.html)) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=2679s), 00:44:39)

- The stated goal is for canned tools to solve more than 90% of issues, so exhaust them before writing code. ([Performance Wins with BPF: Getting Started](https://www.facebook.com/atscaleevents/videos/536868690830345)) ([BPF Internals (eBPF)](https://www.youtube.com/watch?v=_5Z2AU7QTH4&t=299s), 00:04:59)
- BPF is not always the best tool. Ftrace function counting attaches faster and costs less for hot kernel counts (see techniques/ftrace). perf is better for binary dumps and PMCs (see techniques/perf, techniques/pmcs). (BPF Performance Tools, ch. 2 Technology Background, 2.7) (BPF Performance Tools, ch. 5 bpftrace, 5.2.4) (Systems Performance 2e, ch. 14 Ftrace, 14.13.6)
- Prefer tools built on tracepoints and USDT over those built on kprobes and uprobes, because the stable probes survive kernel and application upgrades. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5) (BPF Performance Tools, ch. 2 Technology Background, 2.9)
- Do not fork or port the tools. They follow kernel internals, so private copies rot and can silently report wrong numbers. ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html)) ([Performance Wins with BPF: Getting Started](https://www.facebook.com/atscaleevents/videos/536868690830345), 00:13:15)

The name suffix tells you the output style and the cost profile:

| Suffix | Output | Cost profile |
|---|---|---|
| `*snoop` | one line per event | scales with event rate; use on rare events ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=869s), 00:14:29) ([DTrace Tools](https://www.brendangregg.com/dtrace.html)) |
| `*slower` | events above a threshold | pays per event even when it prints nothing (BPF Performance Tools, ch. 8 File Systems, 8.3.21) ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=932s), 00:15:32) |
| `*top`, `*stat` | interval summaries | in-kernel counts, cheap ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1236s), 00:20:36) |
| `*count` | counts | in-kernel, cheap per event |
| `*dist`, `*lat`, `*latency` | log2 histograms | in-kernel; the cheap choice at high rates ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1260s), 00:21:00) |

## 3. Estimate overhead before you trace

Overhead is roughly event rate times per-event cost, divided by CPU count. The rate dominates because it spans many orders of magnitude. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1)

| Event rate | Examples | Expected overhead |
|---|---|---|
| up to ~1k/s | exec, open, disk I/O, new TCP sessions, 100 Hz sampling | negligible (<0.1%) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) |
| ~10k/s | VFS calls | measurable (~1%) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) |
| tens of thousands/s | syscalls, packets | significant (>5%) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) |
| up to millions/s | memory allocations, lock events, context switches | expensive (>30%) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1426s), 00:23:46) |
| billions/s | instructions, cycles | not traceable one by one; the cost would be extreme (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) |

Approximate per-event costs, measured on Linux 4.15. Treat them as scaling guides and re-measure on current hardware. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.2) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.6) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.7)

| Action | Cost |
|---|---|
| kprobe / tracepoint / kretprobe | ~76 ns / ~96 ns / ~210 ns |
| in-kernel count or histogram | ~190-230 ns |
| kernel / user stack as key | ~340 ns / ~650 ns |
| print per event | ~850 ns |
| uprobe / uretprobe | ~1.3 us / ~1.9 us |

Rules:
- Get the rate cheaply first: `perf stat -e TRACEPOINT -a`, `funccount -i 1`, `syscount`, or the `cs` column of `vmstat 1` for scheduler tools. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1) ([BPF observability tools update](https://www.youtube.com/watch?v=R3g9BdbfwnE&t=1535s), 00:25:35)
- Cost follows the rate at which the probe fires, not the rate at which the filter matches. A predicate that never matches still runs on every event. ([Fishworks Analytics](https://www.brendangregg.com/Slides/CEC2008_analytics.pdf)) (BPF Performance Tools, ch. 8 File Systems, 8.3.21)
- Printing each event costs about 4 to 10 times as much as aggregating in the kernel. Above roughly 10k events/s, aggregate instead of emitting events. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.2) (BPF Performance Tools, ch. 2 Technology Background, 2.3.1)
- The same rate can be harmless on a 128-CPU host and crippling on a 1-CPU VM, so always factor in CPU count. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1)
- Broad wildcards attach many probes. That slows attach and detach and adds cost per call, so narrow the pattern first. (Systems Performance 2e, ch. 15 BPF, 15.2.4) ([Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=oc9000dM9-k&t=1098s), 00:18:18)
- To measure a tool's cost, compare the application's own metric with the tool running and stopped. Saturated CPUs show the cost as lost throughput; CPUs with headroom show it as less idle time. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.3)
- For a new scheduler tracer, trace for about 0.1 s first. Then lengthen the run while watching system CPU, request rate and latency. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
- If the estimate is too high: aggregate instead of printing, filter early by PID or minimum duration, pick a rarer event, or shorten the window. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1) (Systems Performance 2e, ch. 6 CPUs, 6.6.20)

| Known-expensive usage | Reported cost |
|---|---|
| `memleak` on a busy allocator | 10x slowdown or more; reduce with `-s RATE` sampling (BPF Performance Tools, ch. 7 Memory, 7.3.2) |
| uprobes on hot functions; `funccount` on malloc/free | 10x slowdown; over 30% CPU (BPF Performance Tools, ch. 2 Technology Background, 2.8) (BPF Performance Tools, ch. 4 BCC, 4.5) |
| Java extended USDT tools (javacalls, javaflow, javaobjnew) | 10x or more; use only in a lab (BPF Performance Tools, ch. 12 Languages, 12.3.6) |
| scheduler tools (runqlat, runqslower, cpudist, offcputime, offwaketime) | can exceed 10% on busy hosts (BPF Performance Tools, ch. 6 CPUs, 6.1.2) (BPF Performance Tools, ch. 14 Kernel, 14.4.3) |
| `offcputime` at ~102k switches/s on 8 CPUs | ~6% throughput, ~13% for 1 s at startup, 6-7 s symbolization (perf dump: 9-12%) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) |
| `cachestat`, readahead tool under extreme load | 30% or more (BPF Performance Tools, ch. 8 File Systems, 8.3.16) |

| Cheap enough to run long or continuously | Why |
|---|---|
| execsnoop, tcplife, tcpretrans, tcpconnect, tcpaccept, biolatency | rare events or in-kernel histograms ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html)) (Systems Performance 2e, ch. 10 Network, 10.6.9) |
| profile (49 Hz), runqlen (99 Hz) | fixed sampling rate, counted in kernel (BPF Performance Tools, ch. 6 CPUs, 6.3.4) (BPF Performance Tools, ch. 6 CPUs, 6.3.8) |
| drsnoop | low-rate tracepoints, negligible cost (BPF Performance Tools, ch. 7 Memory, 7.3.9) |

Always-on monitoring should cost under 0.1%. Treat tools that cost 1-3% as ad hoc only. (BPF Performance Tools, ch. 8 File Systems, 8.3.8) ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2421s), 00:40:21)

```sh
# group 2
# Overhead: low (in-kernel counting); bounded to 5-10 s
perf stat -e sched:sched_switch -a -- sleep 5
funccount -d 10 'vfs_*'
syscount -d 10
```

## 4. First pass: the BCC checklist sweep

Use this sweep when counters have not pointed anywhere. Run each tool briefly; each one clears or implicates one area. (BPF Performance Tools, ch. 3 Performance Analysis, 3.4) ([Linux eBPF Tracing Tools](https://www.brendangregg.com/ebpf.html)) ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=2099s), 00:34:59)

| # | Tool | Question | Look for |
|---|---|---|---|
| 1 | execsnoop | short-lived processes? | relaunch loops, PATH misses (RET -2) ([Linux Monitoring at Scale with eBPF](https://www.youtube.com/watch?v=44nV6Mj11uw&t=1390s), 00:23:10) ([Performance Wins with BPF: Getting Started](https://www.facebook.com/atscaleevents/videos/536868690830345), 00:05:09) |
| 2 | opensnoop | misconfiguration, missing files? | repeated ENOENT on an app path ([opensnoop For Linux](https://www.brendangregg.com/blog/2014-07-25/opensnoop-for-linux.html)) |
| 3 | ext4slower / xfsslower / btrfsslower / zfsslower | slow FS ops the app waits on? | no output clears the FS layer ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g&t=997s), 00:16:37) |
| 4 | biolatency | disk latency shape? | modes and tails (source case used perf-tools iolatency) ([Sudden Disk Utilization](https://www.brendangregg.com/blog/2016-09-03/sudden-disk-busy.html)) |
| 5 | biosnoop | which I/Os are slow, and who issued them? | outliers, foreign processes ([Performance Wins with BPF: Getting Started](https://www.youtube.com/watch?v=wyfhjr_ufag&t=207s), 00:03:27) |
| 6 | cachestat | page cache misses? | miss rate versus history or peers (Systems Performance 2e, ch. 1 Introduction, 1.11.1) |
| 7-8 | tcpconnect, tcpaccept | unexpected connections? | new dependencies, no pooling ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA)) ([tcpconnect and tcpaccept for Linux (bcc)](https://www.brendangregg.com/blog/2015-10-31/tcpconnect-tcpaccept-bcc.html)) |
| 9 | tcpretrans | packet loss? | TCP state of each retransmit |
| 10 | gethostlatency | slow DNS? | repeated slow lookups |
| 11 | runqlat | CPU saturation? | ms-range second mode ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html)) |
| 12 | profile | what is on CPU? | feed into a flame graph |

Newer versions of the list add tcplife (unexpected sessions) and drop tcpaccept and gethostlatency. Either list works. ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html)) ([Extended BPF: A New Type of Software](https://www.youtube.com/watch?v=7pmXdG8-7WU&t=1269s), 00:21:09)

Summary tools (biolatency, cachestat, runqlat) take positional interval and count arguments, so bound them that way; wrap only tools lacking a duration option. (BPF Performance Tools, appendix C BCC Tool Development) ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html))

```sh
# group 2
# Overhead: negligible for exec/open/TCP/histogram tools at normal rates;
# ext4slower and biosnoop scale with the FS and disk op rate; runqlat can be
# measurable on hosts with very high context-switch rates. All runs are bounded.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
timeout -s INT 10 execsnoop -t
opensnoop -x -d 10
timeout -s INT 10 ext4slower 10
biolatency -m 10 1
timeout -s INT 10 biosnoop -Q
cachestat-perf 1 10
timeout -s INT 10 tcpconnect -t
timeout -s INT 10 tcpaccept -t
bpftrace -e 'tracepoint:tcp:tcp_retransmit_skb { @[ntop(args.daddr)] = count(); } interval:s:10 { exit(); }'
timeout -s INT 10 gethostlatency
runqlat -m 10 1
profile -F 99 -af 10 > $D/out.folded
rm -r "$D"
```

## 5. Single-purpose tools by subsystem

For interpretation in depth, see resources/cpu, resources/memory, resources/disk-and-fs, resources/network, resources/scheduler-and-locks and methods/off-cpu.

### Processes and syscalls
- `execsnoop` prints PCOMM, PID, PPID, RET and ARGS. Options are `-t` for timestamps, `-x` to include failed execs, `-n`/`-l` for name or argument filters, and `--max-args`, which defaults to 20. (BPF Performance Tools, ch. 6 CPUs, 6.3.1) (Systems Performance 2e, ch. 5 Applications, 5.5.5)
- execsnoop misses processes created by fork or clone without exec. It captures arguments inside the probe, whereas reading /proc/PID/cmdline later is racy. (BPF Performance Tools, ch. 6 CPUs, 6.3.1) ([execsnoop For Linux: See Short-Lived Processes](https://www.brendangregg.com/blog/2014-07-28/execsnoop-for-linux.html))
- When CPU is busy and top names no culprit, run execsnoop and follow the PPID to the long-lived parent. That parent (a script, cron job or monitoring plugin) is the real cause. ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/lostcpu.html)) ([execsnoop For Linux: See Short-Lived Processes](https://www.brendangregg.com/blog/2014-07-28/execsnoop-for-linux.html))
- To catch periodic jobs, leave execsnoop running on a supposedly idle host for up to an hour. (BPF Performance Tools, ch. 1 Introduction, 1.4) ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html))
- `exitsnoop` shows process age and exit code or signal; `-x` lists non-zero exits only. Signal 6 (ABRT) means an abort or failed assertion. (BPF Performance Tools, ch. 6 CPUs, 6.3.2) ([Slack's Secret STDERR Messages](https://www.brendangregg.com/blog/2021-08-27/slack-crashes-secret-stderr.html))
- `killsnoop` is kprobe-based and missed a SIGABRT delivered through tgkill. The tracepoint-based `sigsnoop` catches all signals. ([Slack's Secret STDERR Messages](https://www.brendangregg.com/blog/2021-08-27/slack-crashes-secret-stderr.html))
- `syscount` options: `-T` top N, `-P` per process, `-p PID`, `-L` total latency, `-i` interval, `-d` duration. Reach for strace only after BPF tools. (BPF Performance Tools, ch. 6 CPUs, 6.3.10) ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html))
- syscount latency is elapsed time summed over all threads, so it can exceed wall time. A large total with little CPU means the thread is blocked waiting. (BPF Performance Tools, ch. 13 Applications, 13.2.7) ([DTrace Tools](https://www.brendangregg.com/dtrace.html))
- A high syscall count does not by itself mean high CPU: 300k syscalls/s used only 1.6% system time on 48 CPUs. (BPF Performance Tools, ch. 6 CPUs, 6.3.10)
- `syscount -x` exists, but syscount-bpfcc fails to compile with the packaged BCC on kernel 6.8. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

### CPU and scheduler
- `profile` samples all CPUs at 49 Hz and counts stacks in the kernel, which makes it cheaper than perf. Options: `-F`, `-U`/`-K`, `-a` (annotate), `-d` (delimiter), `-f` (folded), `-p PID`, `-C CPU`. (Systems Performance 2e, ch. 6 CPUs, 6.6.14) ([Linux eBPF Tracing Tools](https://www.brendangregg.com/ebpf.html)) ([Linux 4.9's Efficient BPF-based Profiler](https://www.brendangregg.com/blog/2016-10-21/linux-efficient-profiler.html))
- Sample at 49 or 99 Hz, never at 50 or 100, so samples do not lock step with timers. At 99 Hz, 8 CPUs for one second should give about 800 samples. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.2)
- A warning that some stacks could not be shown means the stack map filled up. Raise `--stack-storage-size`. (Systems Performance 2e, ch. 6 CPUs, 6.6.14) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.12)
- `runqlat` histograms the time from wakeup to running. Options: `-m`, `-P` per PID, `-L` per thread, `--pidnss` per PID namespace (roughly per container), `-p PID`, `-T`. (Systems Performance 2e, ch. 6 CPUs, 6.6.16) ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html))
- Reading runqlat: a healthy mode sits in microseconds. A second mode in the milliseconds (8-16 ms or tens of ms) means CPU saturation. Compare against the same host's idle baseline. (BPF Performance Tools, ch. 6 CPUs, 6.3.3) ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html))
- Long run-queue waits while CPUs look idle point to hypervisor or cgroup throttling. Examples were waits of 65-131 ms on a 2-CPU instance at 15% busy, and a share-throttling mode at 8-65 ms. (Systems Performance 2e, ch. 6 CPUs, 6.6.16) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=2165s), 00:36:05)
- If runqlat reports lost events or slows the host, switch to `runqlen`. It samples at 99 Hz for negligible cost; `-C` gives per-CPU balance and `-O` gives occupancy for alerting. (Systems Performance 2e, ch. 6 CPUs, 6.6.16) (Systems Performance 2e, ch. 6 CPUs, 6.6.17)
- `runqslower` prints waits above 10000 us by default. It costs as much as runqlat even when it prints nothing. (BPF Performance Tools, ch. 6 CPUs, 6.3.5)
- `cpudist` gives on-CPU slice lengths (`-O` for off-CPU, `-P` per process). Slices of 0-7 us, versus 2-4 ms on a healthy host, mean threads are ejected before caches warm. A mode around 4-15 ms means threads use their full slice, which suggests oversubscription. (Systems Performance 2e, ch. 16 Case Study, 16.1.7) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=431s), 00:07:11) (BPF Performance Tools, ch. 6 CPUs, 6.3.6)
- `softirqs` and `hardirqs` (`-d` for histograms) show interrupt time that profilers may miss. Use them when CPU is busy but the profile does not explain it. (Systems Performance 2e, ch. 6 CPUs, 6.6.18-19) (BPF Performance Tools, ch. 6 CPUs, 6.3.13)
- More tools: `cpuunclaimed` shows idle CPUs while other queues wait. `llcstat` needs PMCs, which VMs often lack. `klockstat` shows kernel mutex wait and hold times. (BPF Performance Tools, ch. 6 CPUs, 6.3.16) (Systems Performance 2e, ch. 15 BPF, 15.1.3) On Ubuntu 24.04 all three exist and start; their behaviour was not verified. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- `deadlock` (named `deadlock_detector` in older BCC) finds lock-order inversions but has high overhead, so keep runs short. (BPF Performance Tools, ch. 13 Applications, 13.2.16) ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=2082s), 00:34:42)

### Off-CPU and wakeups (method: see methods/off-cpu; rendering: see techniques/flame-graphs)
- `offcputime` sums blocked time in microseconds per stack. Options: `-p PID`, `-u`/`-k` (user or kernel threads only), `-U`/`-K` (stack type), `-f`, `-d`, `-m` minimum us, `-M` maximum us, `--state`. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) (Systems Performance 2e, ch. 5 Applications, 5.5.3) (BPF Performance Tools, ch. 6 CPUs, 6.3.9)
- Workflow:
  1. Fix stack walking.
  2. Check the context-switch rate.
  3. Run `cpudist -O`.
  4. Run `offcputime -K`.
  5. Run `offcputime -df`, render it, and grep the folded output for request-path frames.
  ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
- `--state 2` keeps only uninterruptible (D-state) waits. These towers explain load average that does not come from CPU, such as disk I/O or rwsem locks. ([Linux Load Averages: Solving the Mystery](https://www.brendangregg.com/blog/2017-08-08/linux-load-averages.html)) (BPF Performance Tools, ch. 14 Kernel, 14.4.2)
- Idle pool threads (poll, epoll, futex or condition waits, nanosleep) dominate the totals. Skip them, cap with `-M`, and look for the stall that matches the observed latency. (Systems Performance 2e, ch. 5 Applications, 5.4.2) ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html))
- Off-CPU durations include run-queue wait. On a saturated host, check runqlat before blaming the stack shown. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html))
- When blocked stacks end in generic waits (pipe, socket read, futex), use `wakeuptime` (waker stacks) or `offwaketime` (waker printed inverted above `--`). (BPF Performance Tools, ch. 14 Kernel, 14.4.3) ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html))
- If the waker is a kworker, rerun offwaketime without `-u`, because that flag hides kernel threads. A waker reached through handle_irq was probably just on-CPU when the interrupt arrived. ([Linux Wakeup and Off-Wake Profiling](https://www.brendangregg.com/blog/2016-02-01/linux-wakeup-offwake-profiling.html))

### Memory
- `memleak -p PID` traces user allocators through uprobes; without a PID it traces the kernel kmem tracepoints. Its results are only candidates, so read the code to tell a leak from growth or a cache. (BPF Performance Tools, ch. 7 Memory, 7.3.2) (Systems Performance 2e, ch. 7 Memory, 7.4.6)
- memleak `-o` keeps only allocations older than a cutoff, which filters out normal churn; `-s RATE` samples to cut cost. (BPF Performance Tools, ch. 7 Memory, 7.3.2) ([Linux BPF Superpowers](https://www.facebook.com/atscaleevents/videos/1693888610884236/), 00:22:57)
- Try cheaper methods before allocation tracing: search CPU profiles for malloc paths, or count stacks on page faults, brk and mmap. (Systems Performance 2e, ch. 7 Memory, 7.5.13) ([Memory Flame Graphs](https://www.brendangregg.com/FlameGraphs/memoryflamegraphs.html))
- The `t:exceptions:page_fault_*` tracepoints exist only on x86; elsewhere use the handle_mm_fault kprobe. (BPF Performance Tools, ch. 7 Memory, 7.3.6) ([Memory Flame Graphs](https://www.brendangregg.com/FlameGraphs/memoryflamegraphs.html))
- `drsnoop` prints each direct reclaim stall, and `oomkill` reports the OOM trigger and victim. Both cost almost nothing. (Systems Performance 2e, ch. 7 Memory, 7.5.11) (BPF Performance Tools, ch. 7 Memory, 7.3.1)

### File systems
- Run the per-file-system tools before the disk tools, because they show what applications actually wait for. Run a `*dist` tool first for shape and rate, then a `*slower` tool below the outlier size. (Systems Performance 2e, ch. 8 File Systems, 8.6.13) ([Linux bcc ext4 Latency Tracing](https://www.brendangregg.com/blog/2016-10-06/linux-bcc-ext4dist-ext4slower.html))
- `ext4slower` and its siblings print TIME, COMM, PID, T (R/W/O/S), BYTES, OFF_KB, LAT(ms) and FILENAME. The default threshold is 10 ms, `-j` gives CSV, and `-p PID` filters. (Systems Performance 2e, ch. 8 File Systems, 8.6.14)
- A threshold of 0 prints every operation; limit such runs to about 10 seconds. If nothing appears at the threshold, many small operations may be adding up, so lower it. (Systems Performance 2e, ch. 8 File Systems, 8.6.14) ([Linux bcc ext4 Latency Tracing](https://www.brendangregg.com/blog/2016-10-06/linux-bcc-ext4dist-ext4slower.html))
- These tools cover only read, write, open and fsync. A clean result therefore does not clear getattr or other inode operations. ([Linux bcc ext4 Latency Tracing](https://www.brendangregg.com/blog/2016-10-06/linux-bcc-ext4dist-ext4slower.html))
- Reading `*dist` output: a microsecond mode is cache hits and a millisecond mode is storage. Fast writes with a slow fsync show where the disk cost is really paid. (Systems Performance 2e, ch. 8 File Systems, 8.6.13) (BPF Performance Tools, ch. 8 File Systems, 8.3.22)
- `opensnoop` prints PID, COMM, FD (-1 on failure), ERR (2 = ENOENT) and PATH. Options: `-x` failures only, `-T`, `-p PID`, `-n NAME`. (BPF Performance Tools, ch. 1 Introduction, 1.9) (Systems Performance 2e, ch. 8 File Systems, 8.6.10)
- ENOENT bursts from the linker and NSS path searches are normal. Repeated failures on one app-specific path mean misconfiguration, and EMFILE means a file descriptor limit was hit. ([opensnoop For Linux](https://www.brendangregg.com/blog/2014-07-25/opensnoop-for-linux.html)) (Systems Performance 2e, appendix A USE Method: Linux)
- `vfsstat` gives rates only, and its counts include socket and pipe I/O. `filetop -C` ranks files; `-a` adds sockets. (BPF Performance Tools, ch. 8 File Systems, 8.3.8) (Systems Performance 2e, ch. 8 File Systems, 8.6.11)
- `nfsdist` and `nfsslower` see only the NFS client side. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- `cachestat` is kprobe-based (BPF Performance Tools, ch. 8 File Systems, 8.3.16) and broke with the folio conversion around 5.16 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). Validate it on a test box: drop caches, read a known file twice, and expect misses first and then about 100% hits. ([Linux Page Cache Hit Ratio](https://www.brendangregg.com/blog/2014-12-31/linux-page-cache-hit-ratio.html))
- Judge the absolute miss rate and compare the hit ratio with peers: 91% looked healthy until peer hosts showed above 98%. ([Linux Page Cache Hit Ratio](https://www.brendangregg.com/blog/2014-12-31/linux-page-cache-hit-ratio.html)) (Systems Performance 2e, ch. 1 Introduction, 1.11.1)

### Disk
- `biolatency` options: `-m` (milliseconds), `-Q` (include OS queue time), `-D` (per disk), `-F` (per I/O flag set), `-T`, plus interval and count. Running it with and without `-Q` separates kernel queueing from device time. (Systems Performance 2e, ch. 9 Disks, 9.6.6) (BPF Performance Tools, appendix C BCC Tool Development)
- Read biolatency for the main mode, any second mode and the tail, then split the modes with `-F` or `-D`. On a rotational disk, modes under 1 ms and at 8-16 ms are normal. (Systems Performance 2e, ch. 9 Disks, 9.6.6) ([Sudden Disk Utilization](https://www.brendangregg.com/blog/2016-09-03/sudden-disk-busy.html))
- `biosnoop` prints completion TIME, COMM, PID, DISK, T, SECTOR, BYTES and LAT(ms); the issue time is TIME minus LAT. Never write its output to the disk being traced. (Systems Performance 2e, ch. 9 Disks, 9.6.7) (Systems Performance 2e, ch. 9 Disks, 9.5.4)
- Reading biosnoop around an outlier:
  - Similar start times with rising latency mean a batch queued on the device. (Systems Performance 2e, ch. 9 Disks, 9.6.7)
  - Normal completions just before the outlier mean the device reordered it.
  - Nothing completing for about the outlier's duration means a stall, such as hypervisor descheduling.
  (Systems Performance 2e, ch. 9 Disks, 9.6.7)
- Process attribution in biosnoop and biotop is best effort. kworker writers are write-back, so use the file system tools to find who dirtied the pages. (Systems Performance 2e, ch. 9 Disks, 9.6.8) (BPF Performance Tools, ch. 9 Disk I/O, 9.3.3)
- To find who issues I/O, use `stackcount t:block:block_rq_insert`. Use `bitesize` for I/O size per process. (Systems Performance 2e, ch. 15 BPF, 15.1.5) (BPF Performance Tools, ch. 9 Disk I/O, 9.3.4)

| FS layer | Block layer | Interpretation |
|---|---|---|
| high latency | high latency | device slow or saturated ([Linux bcc ext4 Latency Tracing](https://www.brendangregg.com/blog/2016-10-06/linux-bcc-ext4dist-ext4slower.html)) |
| high latency | normal | locks, FS internals, CPU or scheduler delay; follow with offcputime ([Linux bcc ext4 Latency Tracing](https://www.brendangregg.com/blog/2016-10-06/linux-bcc-ext4dist-ext4slower.html)) ([File System Latency: part 2](https://www.brendangregg.com/blog/2011-05-13/file-system-latency-part-2.html)) |
| microsecond mode present | microsecond mode absent | page cache hits; confirm with cachestat ([DRAM Latency](https://www.brendangregg.com/blog/2009-02-06/dram-latency.html)) |
| normal | slow mode | usually async writeback that the app does not wait on ([File System Latency: part 4](https://www.brendangregg.com/blog/2011-05-24/file-system-latency-part-4.html)) |

### Network
- `tcplife` prints one line per closed session with PID, COMM, addresses, ports, TX_KB, RX_KB and MS. It hooks state changes, so it is cheap enough to run as a flow log. Options: `-t`, `-w`, `-L`/`-D` ports, `-s` CSV. (Systems Performance 2e, ch. 10 Network, 10.6.9) ([Linux bcc/BPF tcplife: TCP Lifespans](https://www.brendangregg.com/blog/2016-11-30/linux-bcc-tcplife.html))
- `tcpretrans` (`-c` per-flow counts, `-l` tail loss probes) is cheap because retransmits are rare. SYN_SENT suggests listen backlog drops or an overloaded remote; ESTABLISHED suggests loss on the path. (Systems Performance 2e, ch. 10 Network, 10.6.11) (BPF Performance Tools, ch. 3 Performance Analysis, 3.4.9)
- `tcpstates` reports how long a session stays in each TCP state. ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html))
- `tcptop` hooks the send and receive path, so check the rate first. It does not see sendfile traffic. (Systems Performance 2e, ch. 10 Network, 10.6.10) (BPF Performance Tools, ch. 10 Networking, 10.3.14)
- `gethostlatency` uses libc uprobes. It misses static binaries, Go's pure resolver, musl and direct DNS clients. ([Linux eBPF/bcc uprobes](https://www.brendangregg.com/blog/2016-02-08/linux-ebpf-bcc-uprobes.html)) (BPF Performance Tools, ch. 10 Networking, 10.3.21)
- `tcpconnlat` measures true handshake latency; syscall-level timing of non-blocking connects looks deceptively tiny. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

### Applications and runtimes
- List USDT probes with `tplist -l BINARY` or `tplist -p PID`. If none show, check `readelf -n` for stapsdt notes. A probe gated by a semaphore fires only when you pass `-p PID`. ([Linux bcc/BPF Node.js USDT Tracing](https://www.brendangregg.com/blog/2016-10-12/linux-bcc-nodejs-usdt.html)) ([Hacking Linux USDT with Ftrace](https://www.brendangregg.com/blog/2015-07-03/hacking-linux-usdt-ftrace.html)) (BPF Performance Tools, ch. 4 BCC, 4.11)
- `ucalls`, `uflow`, `ugc`, `uobjnew`, `ustat` and `uthreads` (`-l LANG PID`) need a runtime built with USDT. Method-entry probes are expensive on hot code. ([DTraceToolkit ver 0.99](https://www.brendangregg.com/blog/2007-10-05/dtracetoolkit-099.html)) ([Observability Matters: How DTrace Helped Twitter](https://www.brendangregg.com/Slides/OSCON2007_Observability_DTrace_Twitter.pdf)) ([USENIX/LISA 2016 Linux bcc/BPF Tools](https://www.brendangregg.com/blog/2017-04-29/usenix-lisa-2016-bcc-bpf-tools.html))
- `mysqld_qslower` needs MySQL USDT, which MySQL 8.0 removed. Use `dbslower` and `dbstat`, which fall back to uprobes. (BPF Performance Tools, ch. 13 Applications, 13.2.10) ([Breaking Down MySQL/Percona Query Latency With DTrace](https://www.brendangregg.com/Slides/Percona_DTrace.pdf))
- For Java, filter by PID rather than comm, because comm holds the thread name. Run jmaps immediately before the tool, and do not trust symbol dumps older than about 60 s. (BPF Performance Tools, ch. 12 Languages, 12.3.3) (BPF Performance Tools, ch. 12 Languages, 12.3.4)
- For a JIT process in a container, the `/tmp/perf-PID.map` file lives in the container's /tmp under a different PID; reach it through `/proc/PID/root`. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- Never use uretprobes on Go, and never place uprobes on JIT-compiled code. (BPF Performance Tools, ch. 12 Languages, 12.1.2) ([Golang bcc/BPF Function Tracing](https://www.brendangregg.com/blog/2017-01-31/golang-bcc-bpf-function-tracing.html))

### Other tools in the collection
- File systems: `fileslower` is a catch-all across FS types with higher cost; `cachetop` splits cachestat by process; `dcstat` gives dentry cache hit ratio, and `dcsnoop` prints misses per event at higher cost. (BPF Performance Tools, ch. 8 File Systems, 8.3.21) (BPF Performance Tools, ch. 8 File Systems, 8.3.18)
- `statsnoop` finds stat loops, `syncsnoop` timestamps syncs for correlation with latency spikes, `filelife` lists short-lived files, and `mdflush` timestamps md RAID flushes. (BPF Performance Tools, ch. 8 File Systems, 8.3.3) (BPF Performance Tools, ch. 8 File Systems, 8.3.7) (BPF Performance Tools, ch. 9 Disk I/O, 9.3.9)
- `slabratetop` shows slab allocation rates per cache, complementing slabtop's sizes; `criticalstat` reports IRQ-off sections over 100 us and needs debug preempt configs. (BPF Performance Tools, ch. 14 Kernel, 14.4.10) (BPF Performance Tools, ch. 14 Kernel, 14.4.14)
- `mountsnoop`, `udpconnect` and `sslsniff` also exist; sslsniff shows TLS plaintext through OpenSSL, GnuTLS and NSS, so treat its output as sensitive. (Systems Performance 2e, ch. 8 File Systems, 8.6.17) (Systems Performance 2e, ch. 10 Network, 10.6.15) On Ubuntu 24.04 (bcc 0.29.1) udpconnect is not packaged and sslsniff does not compile. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- `tcptracer` streams TCP connect, accept and close events in one trace (lab check pending). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
- The collection keeps growing and options change between releases, so list the installed tools directory and read `-h` instead of trusting old tool maps. ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html)) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))

```sh
# group 2
# Overhead: profile/runqlen fixed and low; runqlat/offcputime/offwaketime scale
# with context switches (check vmstat cs first); biosnoop scales with IOPS.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
profile -F 99 -p PID 10
runqlat -m -P 10 1
runqlen -C -O 10 1
cpudist -p PID 10 1
offcputime -df -p PID 10 > $D/off.folded
flamegraph.pl --color=io --countname=us < $D/off.folded > $D/off.svg
offcputime -K --state 2 -f 10 > $D/dstate.folded
offwaketime -f -p PID 10 > $D/offwake.folded
ext4dist -m 10 1
biolatency -Q -D 10 1
biolatency -m -Q -D 10 1
timeout -s INT 10 tcplife -t
bpftrace -e 'tracepoint:tcp:tcp_retransmit_skb { @[ntop(args.daddr)] = count(); } interval:s:10 { exit(); }'
syscount -mL -d 10 -p PID
rm -r "$D"  # copy the .svg out first if you want to keep it
```

## 6. Multi-tools: funccount, stackcount, funclatency, argdist, trace

Event syntax is shared across these tools (argdist needs an explicit `p::` or `r::` for kernel functions). (BPF Performance Tools, ch. 4 BCC, 4.5.2) (BPF Performance Tools, ch. 4 BCC, 4.8.1)

| Form | Target |
|---|---|
| `name` or `p::name` | kernel function |
| `r::name` | kernel function return (`retval`) |
| `c:name`, `lib:name`, `/path:name` | user function (c = libc) |
| `t:system:name` | tracepoint |
| `u:lib:name` | USDT probe |

| Tool | Use | Key options and traps |
|---|---|---|
| funccount | does the event happen, and how often? | `-i` interval, `-d` duration, `-r` regex, `-D` print the program (BPF Performance Tools, ch. 4 BCC, 4.5.4) |
| stackcount | which code paths lead to it? | `-D` is duration and `-d` is delimiter (swapped versus funccount); `-P`, `-f`, `-K`/`-U` (BPF Performance Tools, ch. 4 BCC, 4.6) |
| funclatency | duration distribution of one function | default unit is ns; `-u`/`-m`, `-p`, `-i` ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=1018s), 00:16:58) ([bcc: Taming Linux 4.3+ Tracing Superpowers](https://www.brendangregg.com/blog/2015-09-22/bcc-linux-4.3-tracing.html)) |
| argdist | distribution of an argument, return value or latency | `-H` or `-C` required; signature needed, even `()`; `$latency` is in ns (BPF Performance Tools, ch. 4 BCC, 4.8.1) (Systems Performance 2e, ch. 15 BPF, 15.1.5) |
| trace | per-event detail, only for low-rate events | args start at arg1 (bpftrace uses arg0); `-M N` stops after N events; `-K`/`-U` add stacks (BPF Performance Tools, ch. 4 BCC, 4.7.6) (BPF Performance Tools, ch. 12 Languages, 12.2.6) |

Drill-down:
1. Count with a narrow wildcard and an interval, for example `funccount -i 1 'tcp*send*'`, to find active functions and their rates. ([bcc: Taming Linux 4.3+ Tracing Superpowers](https://www.brendangregg.com/blog/2015-09-22/bcc-linux-4.3-tracing.html)) ([Linux ftrace Function Counting](https://www.brendangregg.com/blog/2014-07-13/linux-ftrace-function-counting.html))
2. Read the counts to learn which functions are active and narrow the targets. ([Linux ftrace Function Counting](https://www.brendangregg.com/blog/2014-07-13/linux-ftrace-function-counting.html))
3. Use `stackcount -P` for callers and `funclatency` or `argdist` for distributions. Call `trace` last, filtered and capped with `-M`. (BPF Performance Tools, ch. 4 BCC, 4.6) ([Linux eBPF Stack Trace Hack](https://www.brendangregg.com/blog/2016-01-18/ebpf-stack-trace-hack.html))
- funccount separates functions that are hot because they are called often (around 500k/s) from those that are hot because each call is slow. (BPF Performance Tools, ch. 6 CPUs, 6.3.12)
- Known-count discovery: run a count derived from a prime (the book scales 23 up to 230,000 one-byte writes) and keep functions whose counts land just above it. In the book's ext4 example, 509 functions shrank to 15. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.3)
- Socket fields are in network byte order, so port 53 prints as 13568. Struct reads need a declared signature, or `-I` headers where BTF is absent. (BPF Performance Tools, ch. 4 BCC, 4.7.4) ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=346s), 00:05:46)

Unit traps: `*slower` thresholds are in ms, runqslower in us, offcputime `-m`/`-M` in us, and argdist `$latency` and funclatency in ns by default. (Systems Performance 2e, ch. 15 BPF, 15.1.5) (BPF Performance Tools, ch. 6 CPUs, 6.3.5)

```sh
# group 2
# Overhead: proportional to the matched functions' combined call rate; check
# the rate with the first command before running the rest. Bounded runs.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
funccount -i 1 -d 10 'tcp_send*'
stackcount -P -D 10 ip_output
stackcount -f -P -D 10 t:block:block_rq_insert > $D/out.txt
funclatency -u -d 10 vfs_read
argdist -d 10 -H 'r::vfs_read()'
argdist -d 10 -C 't:syscalls:sys_exit_connect():int:args->ret:args->ret<0'
timeout 10 trace -M 100 -T 't:syscalls:sys_enter_read (args->count > 20000) "read %d bytes", args->count'
tplist -v syscalls:sys_enter_read
rm -r "$D"
```

```sh
# group 3
# Known-count workload for tool validation; creates testfile.
# Rollback: rm testfile
dd if=/dev/zero of=testfile bs=1 count=230000
```

## 7. Reading output correctly

- Nothing is traced until the banner ("Tracing ... Hit Ctrl-C to end", or "Sampling") appears after compile and attach. (BPF Performance Tools, appendix C BCC Tool Development)
- Log2 histograms: read the number of modes, where most events fall, and lone counts in high buckets. The buckets widen as values grow, so use biosnoop or linear buckets when you need resolution. (BPF Performance Tools, ch. 1 Introduction, 1.4) (BPF Performance Tools, ch. 3 Performance Analysis, 3.4.4) ([Frequency Trails](https://www.brendangregg.com/frequencytrails.html))
- Latency tools deliberately drop completions whose start was missed when tracing began; this is not data loss. biosnoop shows such I/O with `?` or an empty comm. (BPF Performance Tools, appendix C BCC Tool Development) (BPF Performance Tools, ch. 9 Disk I/O, 9.3.2)
- profile and stackcount sort ascending, so the hottest stack is printed last. Each stack is printed leaf first and ends with comm, PID and count. (BPF Performance Tools, ch. 6 CPUs, 6.3.8) (Systems Performance 2e, ch. 6 CPUs, 6.6.14)
- A parent shown calling a function it never calls in the source usually means an intermediate function was inlined; this is not a tracing bug. (BPF Performance Tools, ch. 4 BCC, 4.6.3)
- "Possibly lost N samples" or map-full warnings mean the output is partial and rates are lower bounds. Narrow the scope or enlarge buffers until the drops stop. (BPF Performance Tools, ch. 12 Languages, 12.3.13) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.12) ([eBPF Observability Tools Are Not Security Tools](https://www.brendangregg.com/blog/2023-04-28/ebpf-security-issues.html))
- PID and comm attribution is unreliable in several cases:
  - TCP kprobes, retransmits and drops often fire in softirq context.
  - Disk completions run asynchronously.
  - comm can be spoofed.
  Attribute through syscall-level probes, or verify with /proc/PID/exe. (BPF Performance Tools, ch. 10 Networking, 10.1.4) (Systems Performance 2e, ch. 10 Network, 10.6.12) ([eBPF Observability Tools Are Not Security Tools](https://www.brendangregg.com/blog/2023-04-28/ebpf-security-issues.html))
- Broken user stacks show only one or two frames, no origin frame such as main, hex values or `[unknown]`. Stacks that stop at libc mean the library lacks frame pointers. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.8) (BPF Performance Tools, ch. 13 Applications, 13.2.9)
- For hex or `[unknown]` frames, check in order: broken stack walking, a process that exited before symbolization, a JIT runtime with no `/tmp/perf-PID.map`, and a stripped binary with no debuginfo. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.9) (BPF Performance Tools, ch. 12 Languages, 12.2.1)
- Fix broken stacks with `-fno-omit-frame-pointer` or Java's `-XX:+PreserveFramePointer`, which often costs under 1%. Fedora and Ubuntu 24.04 build with frame pointers by default. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.8.1) ([The Return of the Frame Pointers](https://www.brendangregg.com/blog/2024-03-17/the-return-of-the-frame-pointers.html))
- Netflix production stacks reached roughly 1000 frames, which prompted the `kernel.perf_event_max_stack` sysctl. Truncated towers need a higher limit, and deeper walks cost more. ([BPF observability tools update](https://www.youtube.com/watch?v=R3g9BdbfwnE&t=622s), 00:10:22)

## 8. When a tool fails or the numbers look wrong

1. If the tool will not start, check `dmesg`. "Could not insert probe ... -2" means the kernel function is missing: a typo, inlining or a rename. (BPF Performance Tools, ch. 4 BCC, 4.12.6)
2. Print the generated program with `-D` (funccount), `-v` (trace, argdist), `--debug` (stackcount) or `--ebpf` (many tools). (BPF Performance Tools, ch. 4 BCC, 4.12.2)
3. If the tool is silent, count the same event with perf. If perf sees events and BCC does not, the tool is broken; if both see zero, the event is not happening. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.7)
4. If loading fails opaquely, run the tool under strace for bpf, perf_event_open and ioctl. A negative return from `BPF_PROG_LOAD` means the verifier rejected the program. ([BPF Internals (eBPF)](https://www.youtube.com/watch?v=_5Z2AU7QTH4&t=1718s), 00:28:38)
5. If a kprobe tool prints nonsense values, the declared signature probably does not match this kernel; nothing checks it without BTF. Decode the arguments from your kernel's source. (BPF Performance Tools, appendix C BCC Tool Development) ([Linux bcc Tracing Security Capabilities](https://www.brendangregg.com/blog/2016-10-01/linux-bcc-security-capabilities.html))
6. If a uprobe never fires, check whether the program is now statically linked or the function has moved. If only the return probe never fires, suspect tail-call optimization. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.7) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.10)
7. If the host slows sharply after starting a printing tool, suspect a feedback loop, such as tracing writes while redirecting output to the same file system, or tcp_sendmsg over SSH. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.11)
8. Cross-check suspicious results against a tool from another framework (perf, ftrace, iostat) and against a known workload you wrote. (Systems Performance 2e, ch. 4 Observability Tools, 4.6) (Systems Performance 2e, ch. 14 Ftrace, 14.13.6) ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html))
9. Kernels before 4.17 can keep probes left by a crashed tool, and those probes keep costing CPU. Newer BCC uses fd-based probes that disappear on exit; such probes are absent from `kprobe_events`. (BPF Performance Tools, ch. 4 BCC, 4.12.7) (Systems Performance 2e, ch. 14 Ftrace, 14.6)
10. Loaded BPF programs are invisible to top, ps and lsmod. Use bpftool to list them and what they are attached to. ([BPF: A New Type of Software](https://www.brendangregg.com/blog/2019-12-02/bpf-a-new-type-of-software.html)) ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=2480s), 00:41:20)

```sh
# group 1
dmesg
cat /sys/kernel/debug/tracing/kprobe_events
cat /sys/kernel/debug/tracing/uprobe_events
```

```sh
# group 2
# Overhead: negligible for listing; perf stat counts one event for 10 s;
# strace stops opensnoop on each traced syscall (tool startup only).
bpftool prog show
bpftool perf list
bpflist -vv
perf stat -e EVENT -a -- sleep 10
timeout 10 funccount -D 'vfs_*'
timeout -s INT 10 strace -fe bpf,perf_event_open,ioctl opensnoop
```

```sh
# group 3
# Check that a kprobe target exists. Rollback: the last line deletes the probe.
perf probe FUNC
perf stat -e probe:FUNC -a -- sleep 5
perf probe --del probe:FUNC
# Per-program runtime stats (small overhead). Rollback: the second line.
sysctl -w kernel.bpf_stats_enabled=1
sysctl -w kernel.bpf_stats_enabled=0
# Remove leftover probes (pre-4.17). Without -F it resets the facilities bcc
# uses; -F also resets non-bcc ftrace state, including other users' tracers,
# which you must restart by hand.
reset-trace -v
```

Known renames that break old tools and one-liners:

| Old target | Replacement | Since |
|---|---|---|
| `do_sys_open` | `do_sys_openat2` (the old name survives as a wrapper on 6.8) | 5.6 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| `sys_read`, `SyS_read` kprobes | `__x64_sys_read`; prefer syscall tracepoints | 4.17 ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g)) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| `blk_start_request`, `blk_account_io_*` | `blk_start_request` is gone; `blk_account_io_*` are local symbols on 6.8, not reliably attachable; use block tracepoints | 5.0 and later (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| `tcp_drop` (tcpdrop) | `skb:kfree_skb` tracepoint with drop reason | ~5.17+ (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| `tcp_set_state` kprobe | `sock:inet_sock_set_state` | 4.16 ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html)) |
| `__alloc_fd` | `alloc_fd` | 5.11 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| `task_struct->state` | `__state` | 5.14 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| `finish_task_switch` | may need a wildcard (`.isra.0`) | newer kernels (BPF Performance Tools, ch. 15 Containers, 15.3.2) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) |
| page cache functions (cachestat) | folio functions (`account_page_dirtied` is absent on 6.8) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) | ~5.16 (not from Gregg's material: a note on later Linux changes, still to be confirmed) |
| libpthread paths | merged into libc.so.6 | glibc 2.34 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| `deadlock_detector` tool name | `deadlock` | newer BCC (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |

## 9. Traps checklist

- Tracing frequent events (scheduler, allocations, locks, packets) without measuring their rate first. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5)
- Printing every event when a count or a histogram would answer the question. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.2) ([BPF Tools](https://www.brendangregg.com/Slides/IOVisor2017_bpftools.pdf))
- Trusting kprobe-based tools after a kernel upgrade. Version numbers mislead because of backports, so test that the functions exist and re-validate the output. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.6) ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html))
- Blaming a busy resource without off-CPU evidence that the application waits on it synchronously. (Systems Performance 2e, ch. 1 Introduction, 1.11.1)
- Assuming a disk-level tool sees what the application sees. It misses cached reads and buffered writes, and a tool that hooks VFS counts cache hits as disk reads. ([Top 10 DTrace scripts for Mac OS X](https://www.brendangregg.com/blog/2011-10-10/top-10-dtrace-scripts-for-mac-os-x.html)) ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html))
- Reading only aggregate histograms. Use interval output as heat-map columns to see change over time. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.1.2) ([Heat Maps](https://www.brendangregg.com/heatmaps.html))
- Using execsnoop, opensnoop, bashreadline or tcplife for security. They favor low overhead over completeness, read user pointers with a race window, and expose secrets passed in arguments. ([BPF observability tools update (Developing BPF guidelines)](https://www.youtube.com/watch?v=Y-ROv4LsO0Q&t=825s), 00:13:45) ([DTrace Tools](https://www.brendangregg.com/dtrace.html))
- Option defaults differ between front ends: mysqld_qslower defaults to 1 ms in BCC and 0 in bpftrace. Always check `-h`. (BPF Performance Tools, ch. 13 Applications, 13.2.10)
- Using perf-tools `iosnoop` or `iolatency` at high IOPS. They post-process every event in user space; biolatency aggregates in the kernel and scales further. Without BPF, see environments/no-bpf-fallback. (Systems Performance 2e, ch. 14 Ftrace, 14.13) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=2637s), 00:43:57)

## Conflicts and changes

- **Overhead thresholds.** The sources give different scales: below about 10k events/s negligible and above 100k/s measurable (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=2199s), 00:36:39); below 100k/s counts as low frequency (Systems Performance 2e, ch. 15 BPF, 15.2.5) (2020); below 1k/s negligible and around 1M/s measurable ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1346s), 00:22:26); 100k-1M/s measurable ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2685s), 00:44:45). This file uses the book's rate classes (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) (2019), because methods follow the books.
- **offcputime cost.** The sources report more than 5% at high switch rates (BPF Performance Tools, ch. 13 Applications, 13.2.5) (2019), about 6% at 102k switches/s on 8 CPUs ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) (undated), and about 1-2% at 1-2M switches/s ([BPF observability tools update](https://www.youtube.com/watch?v=R3g9BdbfwnE&t=1535s), 00:25:35) (2022). This file keeps the book's caution and says to measure on the host.
- **profile `--stack-storage-size` default.** The sources say 2048 ([Linux 4.9's Efficient BPF-based Profiler](https://www.brendangregg.com/blog/2016-10-21/linux-efficient-profiler.html)) (2016) and 16,384 (Systems Performance 2e, ch. 6 CPUs, 6.6.14) (2020). This file uses the newer value; check `-h`.
- **offcputime `-u` flag.** In 2016 `-u` meant user stacks only ([Linux eBPF Off-CPU Flame Graph](https://www.brendangregg.com/blog/2016-01-20/ebpf-offcpu-flame-graph.html)) (2016). Current tools use `-U`/`-K` for stack type and `-u` for user threads only (BPF Performance Tools, ch. 6 CPUs, 6.3.9) (2019) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)). This file uses the current flags.
- **Cleanup of fd-based probes.** One source gives kernel 4.17 (BPF Performance Tools, ch. 4 BCC, 4.12.7) (2019) and the appendix gives 5.2 for the tracefs path (BPF Performance Tools, appendix D C BPF) (2019). This file uses 4.17 as the boundary for leftover probes.
- **tcp_drop removal.** Dated notes on old talks give around 5.17, around 5.19/6.0, or later 5.x. This file uses "~5.17+" for `skb:kfree_skb` with drop reasons. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **BCC Python's role.** The book recommends BCC for complex tools and agents (BPF Performance Tools, ch. 1 Introduction, 1.3) (2019). The newer post deprecates new BCC Python tools in favor of libbpf C with CO-RE and calls Appendix C outdated ([BPF binaries: BTF, CO-RE, and the future of BPF perf tools](https://www.brendangregg.com/blog/2020-11-04/bpf-co-re-btf-libbpf.html)) (2020) ([BPF Performance Tools (Book)](https://www.brendangregg.com/bpf-performance-tools-book.html)). The newer source explicitly replaces the older one, so this file uses it.
- **cachestat.** The book calls it experimental and kprobe-based, needing upkeep per kernel (Systems Performance 2e, ch. 8 File Systems, 8.6.12) (2020). A later source says it has problems on newer kernels, prints output that doesn't make sense, and needs an overhaul ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html)) (2021). This file keeps the tool and adds a validation step. Linux 6.5 added a cachestat() syscall. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **killsnoop.** Listed as the signal tool (Systems Performance 2e, ch. 15 BPF, 15.1.3) (2020); later shown to miss tgkill signals, with sigsnoop preferred ([Slack's Secret STDERR Messages](https://www.brendangregg.com/blog/2021-08-27/slack-crashes-secret-stderr.html)) (2021). This file uses the newer advice.
- **KVM and dashboards.** The book's kvmexits tool was bpftrace; BCC later added `kvmexit` (BPF Performance Tools, ch. 16 Hypervisors, 16.4.1) (2019). The book used the PCP BCC PMDA and Vector (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.1) (2019); newer PMDAs and grafana-pcp replaced them, and this file does not use them (not from Gregg's material: a note on later Linux changes, still to be confirmed).
- **runqlat millisecond tail.** The runqlat post notes a small low-millisecond tail even on an idle host ([Linux bcc/BPF Run Queue (Scheduler) Latency](https://www.brendangregg.com/blog/2016-10-08/linux-bcc-runqlat.html)) (2016), and the book flags a mode at 8-16 ms (BPF Performance Tools, ch. 6 CPUs, 6.3.3) (2019). This file looks for a distinct millisecond mode and compares it with the host's idle baseline.
- **opensnoop duration bound (section 4 sweep).** The reference bounded opensnoop with `timeout -s INT 30 opensnoop -x`, while its own rule reserves `timeout` for tools that have no duration option (BPF Performance Tools, appendix C BCC Tool Development) ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html)). Current BCC opensnoop has `-d DURATION`, the total trace duration in seconds ([iovisor/bcc](https://github.com/iovisor/bcc), man/man8/opensnoop.8). The command is now `opensnoop -x -d 10` (the skill's 10-second limit); it stays group 2.
- **reset-trace scope (section 8, group 3).** The reference's comment said `reset-trace -v` also clears all ftrace state, including other users' tracers (BPF Performance Tools, ch. 4 BCC, 4.12.7). The current man page says resetting tracing facilities that bcc does not use, ftrace among them, needs `-F` (Force). It also says you should not normally need `-F`. `-v` only adds verbose output ([iovisor/bcc](https://github.com/iovisor/bcc), man/man8/reset-trace.8). The command is unchanged and the comment now describes the `-F` behavior.
