# bpftrace: ad hoc one-liners and short tracing scripts

## When to load this file
Load this file when canned tools (sysstat, perf, BCC) cannot answer a specific question. Typical needs are a custom count, a size or latency histogram, a stack breakdown, an argument or return-value check, or per-request attribution of a kernel or user event. (BPF Performance Tools, ch. 1 Introduction, 1.3) (BPF Performance Tools, ch. 3 Performance Analysis, 3.2.1)

Also load it when a published one-liner fails to attach, prints nothing or prints nonsense. Load it as well when you must judge a one-liner's overhead before running it on a production host. (Systems Performance 2e, appendix C bpftrace One-Liners) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1)

## 1. Decide whether bpftrace is the right tool

Escalation ladder:
1. Use traditional tools and canned BCC tools first (see techniques/bcc-tools); bpftrace fits quick one-liners, BCC fits larger tools, and mixing the two is often the quickest route. (BPF Performance Tools, ch. 1 Introduction, 1.9) (BPF Performance Tools, ch. 5 bpftrace, 5.2) ([Performance Wins with BPF: Getting Started](https://www.youtube.com/watch?v=wyfhjr_ufag&t=905s), 00:15:05)
2. Write a bpftrace one-liner or short script when no tool answers who, why, what or how-over-time. (BPF Performance Tools, ch. 3 Performance Analysis, 3.2.1) (Systems Performance 2e, ch. 15 BPF, 15.1.7) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=868s), 00:14:28)
3. Port only heavily used tools to BCC or libbpf, for options and robustness; about 1 in 10 tools gets there. ([Performance Wins with BPF: Getting Started](https://www.youtube.com/watch?v=wyfhjr_ufag&t=1037s), 00:17:17) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=2446s), 00:40:46)

Use something else in these cases:
- **Counting kernel function calls:** Ftrace-based `funccount` (perf-tools) attaches and detaches faster and needs no BPF (see techniques/ftrace). (BPF Performance Tools, ch. 2 Technology Background, 2.7) (BPF Performance Tools, ch. 5 bpftrace, 5.2.4) (Systems Performance 2e, ch. 10 Network, 10.6.12)
- **CPU profiling to perf.data, PMCs, binary event dumps:** use perf (see techniques/perf, techniques/pmcs). (Systems Performance 2e, ch. 4 Observability Tools, 4.5) (BPF Performance Tools, ch. 5 bpftrace, 5.2.4)
- **Embedded or constrained systems that cannot carry LLVM/Clang:** use ply, which cannot walk structs. (BPF Performance Tools, ch. 5 bpftrace, 5.15.3) (BPF Performance Tools, appendix D C BPF) ([bpftrace (DTrace 2.0) for Linux 2018](https://www.brendangregg.com/blog/2018-10-08/dtrace-for-linux-2018.html))
- **Syscall statistics in production:** avoid strace, whose ptrace slows the target over 100x (442x in one worst case); syscall tracepoints summarize in the kernel. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.10) ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html))
- **Raw BPF:** avoid writing tracing tools as raw BPF instructions, since bpftrace and BCC nearly always cover the need; C tools make sense only in narrow cases such as faster startup or avoiding LLVM. (BPF Performance Tools, appendix D C BPF) (BPF Performance Tools, appendix E BPF Instructions) ([eBPF: One Small Step](https://www.brendangregg.com/blog/2015-05-15/ebpf-one-small-step.html))
- **Always-on monitoring:** tracing is for drill-down; a metric you keep tracing should become a counter in the app or kernel. ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=1899s), 00:31:39) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=5120s), 01:25:20) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=2446s), 00:40:46)

State the question before choosing a probe, for example "how long does X take" or "how often does Y happen". A tracer run without a question produces noise. ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2797s), 00:46:37) ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=171s), 00:02:51)

If an AI model writes bpftrace for you, put the overhead budget, a preference for tracepoints over kprobes, and the output format in the prompt. Review the result, because models tend to overuse kprobes. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=711s), 00:11:51)

## 2. Pre-flight checks

Requirements:
- **Kernel:** Linux 4.9 or newer. (BPF Performance Tools, ch. 5 bpftrace, 5.3.1) (Systems Performance 2e, ch. 15 BPF, 15.2.1) (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Kernel config:** `CONFIG_BPF`, `CONFIG_BPF_SYSCALL`, `CONFIG_BPF_JIT`, `CONFIG_HAVE_EBPF_JIT`, `CONFIG_BPF_EVENTS`, plus `CONFIG_FTRACE_SYSCALLS` for syscall tracepoints. (BPF Performance Tools, ch. 5 bpftrace, 5.3.1) (BPF Performance Tools, ch. 4 BCC, 4.3)
- **Privileges:** root, or CAP_BPF plus CAP_PERFMON on 5.8 and newer. (BPF Performance Tools, ch. 4 BCC, 4.4.2) (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Where to trace:** from the host, which sees every container; unprivileged containers generally cannot trace, and FaaS tenants cannot trace at all. (BPF Performance Tools, ch. 15 Containers, 15.1.2) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=734s), 00:12:14)
- **Non-interactive sudo:** when an agent runs bpftrace via sudo, use `sudo -n` so a missing credential fails at once instead of hanging on a prompt (lab check pending). ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))
- **BTF:** `/sys/kernel/btf/vmlinux` (around 5.2+) lets bpftrace dereference kernel structs without headers; otherwise include headers matching the running kernel. ([bpftrace (DTrace 2.0) for Linux 2018](https://www.brendangregg.com/blog/2018-10-08/dtrace-for-linux-2018.html)) ([BPF Performance Tools: Linux System and Application Observability (book)](https://www.brendangregg.com/blog/2019-07-15/bpf-performance-tools-book.html)) ([BPF Internals (eBPF)](https://www.youtube.com/watch?v=_5Z2AU7QTH4&t=724s), 00:12:04)
- **Stacks:** user stacks need frame pointers in the app, libc and libpthread, or debuginfo; Fedora 38+ and Ubuntu 24.04 enable frame pointers by default. (Systems Performance 2e, ch. 4 Observability Tools, 4.1.2) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.8.1) (BPF Performance Tools, ch. 12 Languages, 12.2.2)
- **Install in advance:** put bpftrace on hosts before incidents (packages, images or static binaries), prove each tool works once, and keep a privileged debug image on container hosts. (Systems Performance 2e, ch. 4 Observability Tools, 4.1.2) (Systems Performance 2e, ch. 15 BPF, 15.2.1) ([bpftrace (DTrace 2.0) for Linux 2018](https://www.brendangregg.com/blog/2018-10-08/dtrace-for-linux-2018.html))

```sh
# group 2
# overhead: negligible (version, config and listing queries; nothing attaches)
bpftrace --version
uname -r
ls -l /sys/kernel/btf/vmlinux
grep -E 'CONFIG_BPF=|CONFIG_BPF_SYSCALL=|CONFIG_BPF_JIT=|CONFIG_HAVE_EBPF_JIT=|CONFIG_BPF_EVENTS=|CONFIG_FTRACE_SYSCALLS=|CONFIG_DEBUG_INFO_BTF=' /boot/config-$(uname -r)
sysctl kernel.unprivileged_bpf_disabled kernel.perf_event_paranoid
bpftool prog show
bpftool perf
```

BPF programs loaded by agents or other tracers do not appear in `top` or `ps`. List them with `bpftool` before blaming kernel overhead on anything else. ([eBPF: Fueling New Flame Graphs & more • Brendan Gregg • YOW! 2022](https://www.youtube.com/watch?v=HKQR7wVapgk&t=2908s), 00:48:28) ([BPF: A New Type of Software](https://www.brendangregg.com/blog/2019-12-02/bpf-a-new-type-of-software.html)) (BPF Performance Tools, ch. 2 Technology Background, 2.3.4)

```sh
# group 2
# overhead: negligible (one BEGIN probe, exits at once); install smoke test
bpftrace -e 'BEGIN { printf("tracing works\n"); exit(); }'
```

**Syntax version check.** The dot form `args.field` already works on bpftrace 0.20.2, and `args->field` also parses. Switch to `->` if your parser rejects the dot form. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5)

## 3. Estimate overhead before attaching

Overhead is roughly event rate times per-event cost, divided by CPU count. The rate is the big unknown: a million events per second can cripple a 1-CPU VM yet barely touch a 128-CPU host. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5)

Step 1: measure the event rate cheaply.

```sh
# group 2
# overhead: low (counting only); 1-second windows
perf stat -e 'TRACEPOINT' -a -- sleep 1
bpftrace -e 'kprobe:FUNC { @calls = count(); } interval:s:1 { exit(); }'
bpftrace -l 'kprobe:vfs_*' | wc -l
```

The last command shows how many probes a wildcard would attach. BCC `funccount -d 1` also measures rates (see techniques/bcc-tools). (BPF Performance Tools, ch. 13 Applications, 13.2.14) (Systems Performance 2e, ch. 15 BPF, 15.2.4) ([Linux 4.x Tracing Tools: Using BPF Superpowers (youtube talk)](https://www.youtube.com/watch?v=UmOU3I36T2U&t=2564s), 00:42:44)

Step 2: place the rate in a class; figures assume a minimal action such as a map count. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1)

| Rate | Example events | Overhead |
|---|---|---|
| under ~1k/s | exec, opens, disk I/O, 100 Hz profiling | negligible, under 0.1% (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) |
| ~10k/s | VFS calls | measurable, about 1% (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) |
| tens of k/s | syscalls, packets | significant, over 5% (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) |
| millions/s | malloc, locks | expensive, over 30% (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) |
| ~100M/s | general function calls | extreme (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) |
| billions/s | cycles, instructions | extreme; individual events cannot be traced directly, only in CPU simulators (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) |

For tracepoints alone, under about 10k/s is negligible and over about 100k/s (for example `sched:*`) is measurable; the general rate table instead puts VFS calls up to 10k/s at roughly 1% and syscalls or packets up to 50k-100k/s above 5%. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5)

Approximate per-event costs, from bpftrace on Linux 4.15 with the JIT: (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.2) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.6)

| Action | Cost |
|---|---|
| kprobe | ~76 ns |
| tracepoint | ~95 ns |
| kprobe + map count | ~190 ns |
| kretprobe | ~210 ns |
| kernel stack key | ~340 ns |
| entry/return timing + hist | ~640 ns |
| user stack key | ~650 ns |
| printf per event | ~850 ns |
| uprobe | ~1.3 µs |
| uretprobe | ~1.9 µs |

Rules that follow from these numbers:
- **Aggregate in the kernel.** Per-event printf costs 4 to 10 times an in-kernel aggregate. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.2) (BPF Performance Tools, ch. 2 Technology Background, 2.3.1) ([BPF Internals (eBPF)](https://www.youtube.com/watch?v=_5Z2AU7QTH4&t=253s), 00:04:13)
- **Per-event output** suits rare events only: exec, kill, module loads, I/O errors, operations over a threshold. (BPF Performance Tools, appendix A bpftrace One-Liners) ([DTrace for Linux 2016](https://www.brendangregg.com/blog/2016-10-27/dtrace-for-linux-2016.html))
- **User stacks cost more than kernel stacks** because their frames need translating, so sample them at a lower rate than kernel stacks. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.2) ([Performance Analysis for BSD](https://www.youtube.com/watch?v=uvKMptfXtdo))
- **A uretprobe (~2 µs) can outlast the fast function you are timing.** (Systems Performance 2e, ch. 4 Observability Tools, 4.3.7)
- **Bound every run:** cap duration with `interval` plus `exit()`, attach points with narrow patterns and a PID filter, and stack volume with `ustack(N)`/`kstack(N)`. (BPF Performance Tools, ch. 2 Technology Background, 2.8) (BPF Performance Tools, ch. 4 BCC, 4.5) (BPF Performance Tools, ch. 5 bpftrace, 5.12.3) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- **Budget:** a 24x7 tool must stay under 0.1%; tools costing 1-3% or more are for short ad hoc runs. (BPF Performance Tools, ch. 8 File Systems, 8.3.8)
- **Worked estimate:** 1M context switches/s across 10 CPUs at about 1 µs each costs about 10% of CPU. (BPF Performance Tools, ch. 6 CPUs, 6.3.3)
- **Stress-test scaling:** a 30% slowdown at 3.2M syscalls/s per CPU implies about 0.06% at 6k/s per CPU. (BPF Performance Tools, ch. 6 CPUs, 6.3.10)
- **Long runs:** prefer `profile:hz` sampling, whose cost is set by the sample rate rather than the event rate. (BPF Performance Tools, ch. 6 CPUs, 6.1.2) (BPF Performance Tools, ch. 1 Introduction, 1.2)
- **Known-expensive targets:** malloc/free uprobes (10x+), pthread mutex uprobes (costly because lock calls happen so often), JVM extended probes, `sched_switch`/`sched_wakeup`, `finish_task_switch`, `k:tcp_*` and per-packet probes. (BPF Performance Tools, ch. 2 Technology Background, 2.8) (BPF Performance Tools, ch. 6 CPUs, 6.1.2) (BPF Performance Tools, ch. 13 Applications, 13.2.14) (BPF Performance Tools, ch. 12 Languages, 12.3.6)
- **Also expensive:** `raw_syscalls` on busy hosts, `software:page-faults:1`, and wildcard `vfs_*`, `scsi*` or driver prefixes; run these for seconds, on one PID, or on a test host. (Systems Performance 2e, appendix C bpftrace One-Liners) (BPF Performance Tools, appendix A bpftrace One-Liners) (BPF Performance Tools, ch. 2 Technology Background, 2.8) (BPF Performance Tools, ch. 4 BCC, 4.5)
- **Wide wildcards:** `syscalls:sys_enter_*` attached 316 probes, whereas the one `raw_syscalls:sys_enter` probe gives the totals. (BPF Performance Tools, ch. 6 CPUs, 6.3.10) ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf)) (BPF Performance Tools, ch. 14 Kernel, 14.6.1)
- **Probe-count limit:** over 512 matches once meant slow serial attach; narrow the pattern rather than raising the limit. (BPF Performance Tools, ch. 5 bpftrace, 5.7.5) (Systems Performance 2e, ch. 15 BPF, 15.2.4)
- **Feedback loops:** tracing writes or TCP sends while the tool's own output takes that path can explode the rate; exclude the tracer's PID or use `-o` elsewhere. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.11) ([USENIX/LISA 2014 New Tools and Old Secrets (perf-tools)](https://www.brendangregg.com/blog/2015-03-17/usenix-lisa-2014-linux-ftrace-perf-tools.html))
- **Verify the real overhead:** compare the app's own metric with and without tracing; saturated hosts lose throughput, others lose idle. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.3) ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=2560s), 00:42:40)
- **Careful measurement:** pin with `taskset`, take the fastest of about 10 runs, check the standard deviation, and call table figures estimates until then. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.2) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- **`system()` on a frequent event forks once per event;** it needs `--unsafe` and belongs on rare probes only. (BPF Performance Tools, ch. 5 bpftrace, 5.13.7) ([BPF Theremin, Tetris, and Typewriters](https://www.brendangregg.com/blog/2019-12-22/bpf-theremin.html))

## 4. Choose and discover probes

Preference order:

| Domain | Prefer | Then | Last resort |
|---|---|---|---|
| Kernel | tracepoint | fentry/fexit (BTF), LSM `security_*` | kprobe/kretprobe (BPF Performance Tools, ch. 11 Security, 11.1.4) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=2904s), 00:48:24) |
| User | USDT | uprobe on public API | uprobe on internals ([Linux Monitoring at Scale with eBPF](https://www.youtube.com/watch?v=44nV6Mj11uw&t=1419s), 00:23:39) |

- **Stability:** tracepoints and USDT are best-effort stable; kprobes and uprobes break on renames, inlining or signature changes, giving attach errors, empty output or plausible wrong numbers. (BPF Performance Tools, ch. 1 Introduction, 1.7) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.6) ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=1668s), 00:27:48)
- **Pick the rarest event that answers the question:** connect/accept/close or TCP state changes rather than packets, retransmits rather than tcpdump. (BPF Performance Tools, ch. 10 Networking, 10.1.2) ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1538s), 00:25:38) ([Extended BPF: A New Type of Software](https://www.youtube.com/watch?v=7pmXdG8-7WU&t=1327s), 00:22:07)
- **Workflow:** state the question as an event, wildcard-list candidates, attach with a minimal action, trigger the event yourself to see it fire, then add the real action. ([Brendan Gregg on DTrace](https://www.youtube.com/watch?v=NpixXOLSFn4&t=406s), 00:06:46) ([Brendan Gregg on DTrace Part 4](https://www.youtube.com/watch?v=JLH7EEXHdb4&t=367s), 00:06:07)

```sh
# group 2
# overhead: negligible (probe listing and file reads; nothing attaches)
bpftrace -l 'tracepoint:block:*'
bpftrace -lv tracepoint:block:block_rq_issue
bpftrace -lv tracepoint:syscalls:sys_enter_openat
bpftrace -l 'kprobe:tcp_*'
bpftrace -lv 'fentry:vfs_read'
bpftrace -l 'uprobe:/lib/x86_64-linux-gnu/libc.so.6:pthread_mutex*'
bpftrace -l 'usdt:/usr/sbin/mysqld:*'
readelf -n BIN
ldd BIN
grep -w FUNC /proc/kallsyms
cat /sys/kernel/tracing/events/block/block_rq_issue/format
```

Discovery notes:
- `-lv` shows tracepoint fields and BTF arguments, as does the tracefs `format` file (tracefs is at `/sys/kernel/tracing` or `/sys/kernel/debug/tracing`). (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) (BPF Performance Tools, ch. 5 bpftrace, 5.9.1)
- List probes before trusting any published one-liner, and check that functions exist rather than trusting version numbers, which backports blur. (Systems Performance 2e, appendix C bpftrace One-Liners) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.6)

Syscalls:
- Trace `openat` (and `openat2`), not only `open`; modern libc mostly calls openat. (BPF Performance Tools, ch. 1 Introduction, 1.8) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- `sys_enter_*` shows attempts; use `sys_exit_*` and `args.ret` for the outcome. (BPF Performance Tools, ch. 5 bpftrace, 5.12.2)
- `sys_exit_read` misses pread, readv and mmap access. (BPF Performance Tools, appendix B bpftrace Cheat Sheet) (BPF Performance Tools, appendix A bpftrace One-Liners)
- Syscall kprobe names became `__x64_sys_*` in 4.17, so use syscall tracepoints. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

USDT:
- Packaged builds often lack USDT: MySQL needs `-DENABLE_DTRACE=1` (8.0 dropped its probes), the JDK `--enable-dtrace-probes`, CPython `--with-dtrace`. (not from Gregg's material: a note on later Linux changes, still to be confirmed) ([DTrace meets JavaScript](https://www.brendangregg.com/blog/2006-09-18/dtrace-meets-javascript.html))
- Pass `-p PID` for semaphore-guarded probes. (BPF Performance Tools, ch. 2 Technology Background, 2.10) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=4191s), 01:09:51)

Uprobes:
- A uprobe hits every process using the binary or library, including running ones, so filter on `pid`. ([Golang bcc/BPF Function Tracing](https://www.brendangregg.com/blog/2017-01-31/golang-bcc-bpf-function-tracing.html)) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=3961s), 01:06:01)
- A symbol absent from the named file gives silence: pthread moved into `libc.so.6` in glibc 2.34 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8); also readline sits in libreadline, `memcpy` resolves via ifunc, and paths vary by distro. (not from Gregg's material: a note on later Linux changes, still to be confirmed) (BPF Performance Tools, ch. 12 Languages, 12.2.3) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.7)
- Never put uprobes on JIT-compiled code (sample with perf maps instead), and never use uretprobes on Go. (BPF Performance Tools, ch. 12 Languages, 12.1.2) ([BPF observability tools update](https://www.youtube.com/watch?v=R3g9BdbfwnE&t=1734s), 00:28:54) ([Golang bcc/BPF Function Tracing](https://www.brendangregg.com/blog/2017-01-31/golang-bcc-bpf-function-tracing.html))
- C++ names are mangled: match with wildcards, decode with `c++filt`, and expect arguments shifted by one for `this`. (BPF Performance Tools, ch. 12 Languages, 12.5.2) ([Breaking Down MySQL/Percona Query Latency With DTrace](https://www.brendangregg.com/Slides/Percona_DTrace.pdf))

Unprobeable functions:
- Inlined, notrace or blacklisted functions cannot be probed; probe a caller or callee. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.10) ([Linux ftrace Function Counting](https://www.brendangregg.com/blog/2014-07-13/linux-ftrace-function-counting.html))
- A return probe that never fires suggests a tail call; measure at the caller. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.10)

Arguments:
- `argN` counts from 0, whereas BCC `trace` counts from 1. (BPF Performance Tools, ch. 12 Languages, 12.2.3) ([Linux bcc Tracing Security Capabilities](https://www.brendangregg.com/blog/2016-10-01/linux-bcc-security-capabilities.html))
- kprobe arguments and `retval` are raw 64-bit; cast them, e.g. `(int32)retval`, or negative errors print as huge numbers. (BPF Performance Tools, ch. 5 bpftrace, 5.9.3) (Systems Performance 2e, appendix C bpftrace One-Liners)
- Prefer typed fentry arguments or tracepoint fields over register-level access. (not from Gregg's material: a note on later Linux changes, still to be confirmed) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=2788s), 00:46:28)

## 5. Language quick reference

| Element | Form |
|---|---|
| Program | `probe[,probe] /filter/ { actions }` |
| Kernel probes | `tracepoint`/`t`, `kprobe`/`k`, `kretprobe`/`kr`, `fentry`, `fexit`, `rawtracepoint` |
| User probes | `uprobe`/`u`, `uretprobe`/`ur`, `usdt`/`U` |
| Timed probes | `profile:hz:N` (all CPUs), `interval:s:N` (one CPU) (BPF Performance Tools, appendix B bpftrace Cheat Sheet) (BPF Performance Tools, ch. 5 bpftrace, 5.9.6) |
| Other probes | `software`, `hardware`, `watchpoint`, `BEGIN`, `END` |
| Variables | `@map`, `@map[key, key]`, `@x[tid]` per-thread, `$scratch` |
| Builtins | `pid` (tgid), `tid`, `comm`, `cpu`, `nsecs`, `cgroup`, `curtask` |
| Probe context | `arg0..N`, `retval`, `args`, `func`, `probe`, `kstack`, `ustack(N)` |
| Aggregations | `count`, `sum`, `avg`, `min`, `max`, `stats`, `hist`, `lhist(v,min,max,step)` (BPF Performance Tools, ch. 5 bpftrace, 5.14.4) (BPF Performance Tools, appendix B bpftrace Cheat Sheet) |
| Map control | `delete(@m[k])` (newer releases: `delete(@m, k)`), `clear`, `zero`, `print(@m, top, div)` ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), docs/stdlib.md) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| Helpers | `str`, `join`, `ntop`, `ksym`, `usym`, `kaddr`, `cgroupid`, `time`, `printf` |
| Unsafe | `system()`, `signal()` and `override()` need `--unsafe`; `override()` can corrupt the kernel ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), docs/stdlib.md) |
| Options | `-l`, `-lv`, `-p PID`, `-c 'CMD'` (`cpid`), `-o FILE`, `-f json`, `-v`, `-d` (BPF Performance Tools, ch. 5 bpftrace, 5.8) ([DTrace workshop](https://www.brendangregg.com/Slides/CS2006_dtrace_workshop_slides.pdf)) ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html)) |

Sources for the table: (BPF Performance Tools, appendix B bpftrace Cheat Sheet) (Systems Performance 2e, ch. 15 BPF, 15.2.5) ([Linux eBPF Tracing Tools](https://www.brendangregg.com/ebpf.html)) ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf))

Semantics that bite:
- **Lifetime:** probes exist only while the program runs; Ctrl-C or `exit()` removes them and prints every map not yet cleared. (BPF Performance Tools, ch. 1 Introduction, 1.8) (BPF Performance Tools, appendix B bpftrace Cheat Sheet)
- **Counters:** `@x = count()` is per-CPU and accurate; `@x++` is shared and lost about 0.01% of updates on 8 CPUs. (BPF Performance Tools, ch. 5 bpftrace, 5.7.11) (Systems Performance 2e, ch. 15 BPF, 15.2.4) ([BPF observability tools update (Developing BPF guidelines)](https://www.youtube.com/watch?v=Y-ROv4LsO0Q&t=217s), 00:03:37)
- **Types and scope:** the first assignment fixes a map's types, `$vars` live in one action block, and reading an unset variable is a compile error. (BPF Performance Tools, ch. 5 bpftrace, 5.7.10) (Systems Performance 2e, ch. 15 BPF, 15.2.4)
- **Deferred work:** printf, time, cat, join, system, print, clear and zero run in user space after the event, and stacks symbolize late, so short-lived processes show hex. (BPF Performance Tools, ch. 5 bpftrace, 5.13) (Systems Performance 2e, ch. 15 BPF, 15.2.5)
- **Filters** cannot hold struct casts or dereferences; move those into an `if` in the action, and guard divisors against zero. (BPF Performance Tools, ch. 8 File Systems)
- **Positional parameters** `$1..$N` are integers; wrap with `str($1)` for strings. (BPF Performance Tools, ch. 5 bpftrace, 5.12.4) (BPF Performance Tools, appendix B bpftrace Cheat Sheet)
- **pid, tid, comm:** `pid` is the process, `tid` the thread, `comm` the thread name, so `comm == "java"` misses "C2 CompilerThre"; filter Java by pid. (BPF Performance Tools, ch. 5 bpftrace, 5.15.2) (BPF Performance Tools, ch. 12 Languages, 12.3.3)
- **2019-era limits** (check your version): 64-byte strings (`BPFTRACE_MAX_STRLEN`), 4096 map keys and 512 probes, all still defaults on bpftrace 0.20.2 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8); seven printf arguments; raise them when output truncates or maps fill. (BPF Performance Tools, ch. 5 bpftrace, 5.8) (BPF Performance Tools, ch. 5 bpftrace, 5.13.3) (BPF Performance Tools, ch. 11 Security, 11.2.2) (not from Gregg's material: a note on later Linux changes, still to be confirmed) ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), docs/stdlib.md)
- **Integer arithmetic only:** sum raw nanoseconds and scale with `print(@, 0, 1000000)`; dividing before `sum()` floors away sub-unit time. (Systems Performance 2e, ch. 15 BPF, 15.2.5) (BPF Performance Tools, ch. 5 bpftrace, 5.14.7)

## 6. Core patterns

### 6.1 Count broadly, then narrow
Work in this order and stop once the question is answered: ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=1522s), 00:25:22) (Systems Performance 2e, appendix C bpftrace One-Liners) (BPF Performance Tools, appendix A bpftrace One-Liners)
1. Count every event in the family, keyed by `probe`.
2. Pick the busy or unexpected events.
3. Key them by `comm` or `pid`.
4. Measure magnitude with `sum()` or `hist()` of sizes.
5. Take a latency histogram.
6. Count stacks to find the code path.
7. Only then print filtered per-event output.

```sh
# group 2
# overhead: low (block events run at disk rates); costs more at very high NVMe IOPS; each run stops itself
bpftrace -e 'tracepoint:block:* { @[probe] = count(); } interval:s:10 { exit(); }'
bpftrace -e 'tracepoint:block:block_rq_issue { @[comm, args.rwbs] = count(); @bytes = hist(args.bytes); } interval:s:10 { exit(); }'
bpftrace -e 'tracepoint:block:block_rq_insert { @[kstack, ustack, comm] = count(); } interval:s:10 { exit(); }'
```

Thin or empty output can mean the filter or probe never matched the real target, for example because the process has another name or only one variant of the call was probed. List the variants with a wildcard and count hits by process name and probe. (BPF Performance Tools, ch. 1 Introduction, 1.8) ([part 1 (part 2)](https://www.youtube.com/watch?v=mwL_WXeH2IU&t=642s), 00:10:42)

### 6.2 Latency between entry and return
Steps: (BPF Performance Tools, ch. 5 bpftrace, 5.7.12) (Systems Performance 2e, ch. 15 BPF, 15.2.4) ([A thorough introduction to bpftrace](https://www.brendangregg.com/blog/2019-08-19/bpftrace.html))
1. At entry, store `@s[tid] = nsecs`, keyed by tid so threads do not collide. (BPF Performance Tools, ch. 5 bpftrace, 5.7.12) (BPF Performance Tools, appendix B bpftrace Cheat Sheet)
2. At return, filter on `/@s[tid]/`; otherwise calls already in flight give `nsecs - 0` outliers. (BPF Performance Tools, ch. 5 bpftrace, 5.17.1) (Systems Performance 2e, ch. 15 BPF, 15.2.4)
3. Put the delta into `hist()` in a map named for its unit (`@us`, `@ns`). (BPF Performance Tools, ch. 5 bpftrace, 5.7.12) ([DTrace workshop](https://www.brendangregg.com/Slides/CS2006_dtrace_workshop_slides.pdf))
4. `delete()` the start key, or entries leak and cause false matches. ([A thorough introduction to bpftrace](https://www.brendangregg.com/blog/2019-08-19/bpftrace.html)) ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf))
5. In END, `clear()` helper maps so they are not dumped. (BPF Performance Tools, ch. 5 bpftrace, 5.14.6)

```sh
# group 2
# overhead: syscall tracepoints on one PID, about 0.6 us per read; 10 s
timeout 10 bpftrace -e 'tracepoint:syscalls:sys_enter_read /pid == PID/ { @s[tid] = nsecs; }
  tracepoint:syscalls:sys_exit_read /@s[tid]/ { @us = hist((nsecs - @s[tid]) / 1000); delete(@s[tid]); }
  interval:s:10 { exit(); } END { clear(@s); }'
```

When timing VFS, split or filter by file system type, or sockets, pipes and ttys make it look slow. Long reads on sockfs or devpts mean the reader awaits input. ([File System Latency: part 4](https://www.brendangregg.com/blog/2011-05-24/file-system-latency-part-4.html)) ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html)) (Systems Performance 2e, ch. 8 File Systems, 8.6.15)

```sh
# group 2
# overhead: VFS reads can reach ~10k/s or more (~1% at that rate); needs BTF or headers; 10 s
timeout 10 bpftrace -e 'kprobe:vfs_read { @s[tid] = nsecs; @f[tid] = arg0; }
  kretprobe:vfs_read /@s[tid]/ { $f = (struct file *)@f[tid];
    @us[str($f->f_inode->i_sb->s_type->name)] = hist((nsecs - @s[tid]) / 1000);
    delete(@s[tid]); delete(@f[tid]); }
  interval:s:10 { exit(); } END { clear(@s); clear(@f); }'
```

On bpftrace 0.20.2 the `s_type->name` lookup fails even with BTF present, because `struct file_system_type` has no field `name` there; no working form was found. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

### 6.3 Keys when start and end run in different contexts
- **Block I/O:** issue and completion run on different threads, so key by `(dev, sector)` or the request pointer; `(dev, sector)` assumes one in-flight I/O per sector. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.1) ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html)) ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf))
- **Go:** goroutines migrate between threads, so key timing by goroutine ID, not tid. (BPF Performance Tools, ch. 12 Languages, 12.5.3) ([Golang bcc/BPF Function Tracing](https://www.brendangregg.com/blog/2017-01-31/golang-bcc-bpf-function-tracing.html))
- **Thread-pool servers:** stash request context by tid at request start and read it at the resource event; event-loop runtimes need a request ID or connection pointer. (BPF Performance Tools, ch. 13 Applications, 13.1.4) ([BPF observability tools update](https://www.youtube.com/watch?v=R3g9BdbfwnE&t=677s), 00:11:17)

```sh
# group 2
# overhead: low at disk rates; per-device latency, one histogram per second for 10 s
timeout 10 bpftrace -e 'tracepoint:block:block_rq_issue { @s[args.dev, args.sector] = nsecs; }
  tracepoint:block:block_rq_complete /@s[args.dev, args.sector]/ {
    @us[args.dev] = hist((nsecs - @s[args.dev, args.sector]) / 1000);
    delete(@s[args.dev, args.sector]); }
  interval:s:1 { print(@us); clear(@us); }
  interval:s:30 { exit(); } END { clear(@s); }'
```

Issue-to-complete time is device time; insert-to-issue time is OS queueing. On 6.5+, `block:block_io_start` and `block:block_io_done` also exist. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

### 6.4 Time series and thresholds
- `interval:s:1 { print(@x); clear(@x); }` emits one histogram per second, one heat-map column each; a single long histogram hides change over time. ([Latency Art: X marks the spot](https://www.brendangregg.com/blog/2009-06-12/latency-art-x-marks-the-spot.html)) ([Breaking Down MySQL/Percona Query Latency with DTrace  2](https://www.youtube.com/watch?v=Zdws5vm7gRo&t=682s), 00:11:22) (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.1.2)
- Interval probes can go finer than the usual 1 s granularity, much as a custom vmstat printing every 100 ms did. ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1699s), 00:28:19)
- Emit only events over a threshold, such as I/O of 500 ms or more by device, slow queries, or queries spending over 100 ms in file system I/O; this cuts output and overhead. ([Shouting in the Datacenter](https://www.youtube.com/watch?v=tDacjrSCeq4&t=81s), 00:01:21) ([Linux MySQL Slow Query Tracing with bcc/BPF](https://www.brendangregg.com/blog/2016-10-04/linux-bcc-mysqld-qslower.html)) ([Breaking Down MySQL/Percona Query Latency with DTrace 5](https://www.youtube.com/watch?v=SftdlDkSP7o&t=626s), 00:10:26)

### 6.5 Profiling with the profile probe
- Sample at 49 or 99 Hz, never 50 or 100, to avoid lockstep with timers; `/pid/` drops the idle task. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.2) (Systems Performance 2e, ch. 15 BPF, 15.2.3)
- Sanity check: 8 CPUs for 1 s give about 800 samples; one PID busy for 5 s at 99 Hz gives about 495, so far fewer means it was mostly off-CPU. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.2) ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))
- Only unique stacks and their counts leave the kernel. ([BPF observability tools update](https://www.youtube.com/watch?v=R3g9BdbfwnE&t=78s), 00:01:18) (BPF Performance Tools, ch. 5 bpftrace, 5.12.3)

```sh
# group 2
# overhead: low, fixed by the 49 Hz rate; 30 s; writes the stack file named by -o
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
bpftrace -o $D/stacks.bt -e 'profile:hz:49 /pid/ { @[kstack, ustack, comm] = count(); } interval:s:10 { exit(); }'
rm -r "$D"
```

```sh
# group 2
# overhead: low, fixed by the 99 Hz rate on one PID; 5 s; user stacks cut to 8 frames
sudo -n bpftrace -e 'profile:hz:99 /pid == PID/ { @[ustack(8)] = count(); } interval:s:5 { exit(); }'
```

`ustack(8)` keeps output small but may drop the callers you need, so raise N when stacks end before a recognizable entry point. (BPF Performance Tools, ch. 5 bpftrace, 5.12.3) ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))

Fold output with `stackcollapse-bpftrace.pl` (see techniques/flame-graphs). For JIT runtimes, write the perf map at exit with `--unsafe` and `END { system("jmaps"); }`; maps older than about 60 s mislead on busy hosts. (Systems Performance 2e, ch. 7 Memory, 7.5.13) (BPF Performance Tools, ch. 12 Languages, 12.3.4) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=1234s), 00:20:34)

### 6.6 Errors and stacks
- Count failed syscalls by process, syscall ID and errno; many are normal, like EAGAIN (11) from non-blocking polls or ENOENT from path searches. ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf)) ([Top 10 DTrace scripts for Mac OS X](https://www.brendangregg.com/blog/2011-10-10/top-10-dtrace-scripts-for-mac-os-x.html)) ([ktap Examples](https://www.brendangregg.com/ktap.html))
- Filter on one errno to catch a specific failure, for example -28 (ENOSPC). ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html))
- Translate syscall IDs with `ausyscall --dump`; the `sys_call_table` ksym trick is x86-64 only and may fail on newer kernels. ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf)) (BPF Performance Tools, ch. 14 Kernel, 14.6.1)
- Add `kstack` or `ustack` to any key to turn "what" into "why". ([NFS Analytics example](https://www.brendangregg.com/blog/2009-11-17/nfs-analytics-example.html)) ([Linux bcc Tracing Security Capabilities](https://www.brendangregg.com/blog/2016-10-01/linux-bcc-security-capabilities.html))

```sh
# group 2
# overhead: fires on every syscall exit; measurable on busy hosts; 5 s
bpftrace -e 'tracepoint:raw_syscalls:sys_exit /args.ret < 0/ { @[comm, args.id, -args.ret] = count(); } interval:s:5 { exit(); }'
```

### 6.7 Request-level split of CPU time and elapsed time
For a slow request, set the time it spent on-CPU against its elapsed time. ([MySQL Query Latency with the DTrace pid Provider](https://www.brendangregg.com/blog/2011-03-14/mysql-query-latency-dtrace.html)) ([Breaking Down MySQL/Percona Query Latency With DTrace](https://www.brendangregg.com/Slides/Percona_DTrace.pdf)) On Linux, read `curtask->se.sum_exec_runtime` (BTF) at entry and return. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- CPU near elapsed: profile on-CPU. CPU far below elapsed: go off-CPU (see methods/off-cpu). ([MySQL Query Latency with the DTrace pid Provider](https://www.brendangregg.com/blog/2011-03-14/mysql-query-latency-dtrace.html))
- The counter grows only while the thread runs on a CPU. ([Breaking Down MySQL/Percona Query Latency With DTrace](https://www.brendangregg.com/Slides/Percona_DTrace.pdf))

## 7. Starter menu (bounded)

For depth, see resources/cpu, resources/memory, resources/disk-and-fs, resources/network, resources/scheduler-and-locks and environments/containers-cgroups.

```sh
# group 2
# overhead: low (rare events or disk-rate events, in-kernel counts); each run stops itself
bpftrace -e 'tracepoint:syscalls:sys_enter_execve { printf("%-16s ", comm); join(args.argv); } interval:s:10 { exit(); }'
bpftrace -e 'tracepoint:syscalls:sys_enter_openat { printf("%s %s\n", comm, str(args.filename)); } interval:s:10 { exit(); }'
bpftrace -e 'tracepoint:syscalls:sys_enter_kill { printf("%s (%d) sig %d -> %d\n", comm, pid, args.sig, args.pid); } interval:s:10 { exit(); }'
bpftrace -e 'tracepoint:block:block_rq_complete /args.error/ { printf("dev %d,%d %s err %d\n", args.dev >> 20, args.dev & 0xfffff, args.rwbs, args.error); } interval:s:10 { exit(); }'
bpftrace -e 'tracepoint:tcp:tcp_retransmit_skb { @[ntop(args.daddr), kstack] = count(); } interval:s:10 { exit(); }'
bpftrace -e 'tracepoint:sock:inet_sock_set_state /args.protocol == 6/ { @[args.oldstate, args.newstate] = count(); } interval:s:10 { exit(); }'
bpftrace -e 'tracepoint:vmscan:* { @[probe] = count(); } interval:s:10 { exit(); }'
bpftrace -e 'tracepoint:syscalls:sys_enter_brk { @[ustack, comm] = count(); } interval:s:10 { exit(); }'
bpftrace -e 'software:major-faults:1 { @[comm, pid] = count(); } interval:s:10 { exit(); }'
bpftrace -e 'tracepoint:syscalls:sys_enter_connect { @[ustack, comm] = count(); } interval:s:10 { exit(); }'
bpftrace -e 'profile:hz:99 { @[cgroup] = count(); } interval:s:10 { exit(); }'
```

```sh
# group 2
# overhead: measurable on busy hosts (every syscall, freed packet, context switch or send); 5 s, filter to one PID where possible
bpftrace -e 'tracepoint:raw_syscalls:sys_enter { @[pid, comm] = count(); } interval:s:5 { exit(); }'
bpftrace -e 'tracepoint:syscalls:sys_exit_read /pid == PID/ { @ret = hist(args.ret); } interval:s:5 { exit(); }'
bpftrace -e 'tracepoint:skb:kfree_skb { @[args.reason] = count(); } interval:s:5 { exit(); }'
bpftrace -e 'tracepoint:sched:sched_switch /pid == PID/ { @[kstack, ustack] = count(); } interval:s:5 { exit(); }'
bpftrace -e 'kprobe:tcp_sendmsg /pid == PID/ { @bytes = hist(arg2); } interval:s:5 { exit(); }'
bpftrace -e 'software:page-faults:100 /pid == PID/ { @[ustack] = count(); } interval:s:5 { exit(); }'
```

```sh
# group 2
# overhead: HIGH (malloc uprobes can slow the target 2x to 10x+); test host, or a few seconds on one PID
bpftrace -e 'uprobe:/lib/x86_64-linux-gnu/libc.so.6:malloc /pid == PID/ { @bytes = hist(arg0); } interval:s:5 { exit(); }'
bpftrace -e 'uretprobe:/lib/x86_64-linux-gnu/libc.so.6:malloc /pid == PID && retval == 0/ { @fail[ustack] = count(); } interval:s:5 { exit(); }'
```

Notes on the menu:
- **Versions:** `tcp_retransmit_skb`, `inet_sock_set_state` and the `kfree_skb` reason field all exist on 6.8. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) They need 4.15+, 4.16+ and about 5.17+ respectively. (not from Gregg's material: a note on later Linux changes, still to be confirmed) (BPF Performance Tools, ch. 2 Technology Background, 2.9)
- **`inet_sock_set_state`** fires for every protocol, hence the TCP filter. ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html)) (BPF Performance Tools, ch. 10 Networking, 10.3.13)
- **`software:page-faults:100`** samples one fault in 100 to bound cost; `:1` fires on every fault. (BPF Performance Tools, ch. 5 bpftrace, 5.9.5) (BPF Performance Tools, appendix A bpftrace One-Liners)
- **Allocator callers:** try CPU profiles or page-fault and brk stacks first; they cost far less than malloc uprobes. (Systems Performance 2e, ch. 7 Memory, 7.5.13) (BPF Performance Tools, ch. 7 Memory, 7.1.2)
- **Heap growth:** glibc serves large allocations via mmap, which brk misses, so trace `sys_enter_mmap` too. ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg)) ([Performance Analysis: new tools and concepts from the cloud 3](https://www.youtube.com/watch?v=KpHATWgSUcQ&t=114s), 00:01:54)
- **Container keys:** `cgroup`, `cgroupid("/sys/fs/cgroup/CGROUP")` or `curtask->nsproxy->uts_ns->name.nodename`, all valid only in process context. (BPF Performance Tools, ch. 15 Containers, 15.1.2) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- **Shipped `.bt` tools** come first, for example biolatency, biosnoop, runqlat, tcpretrans, execsnoop, opensnoop and capable, along with pmlock/pmheld and naptime. (BPF Performance Tools, ch. 13 Applications, 13.2) ([A thorough introduction to bpftrace](https://www.brendangregg.com/blog/2019-08-19/bpftrace.html))

## 8. Interpreting output

Illustrative `hist()` output (bimodal):

```text
@us:
[64, 128)             12 |@@                                                  |
[128, 256)           210 |@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@|
[256, 512)            35 |@@@@@@@@                                            |
[4K, 8K)              48 |@@@@@@@@@@@                                         |
```

How to read it:
- **Buckets:** `[a, b)` is a up to but excluding b; rows start at power-of-two bounds (`131072` ns covers 131-262 µs); `(..., 0)` holds negative errors. (BPF Performance Tools, ch. 5 bpftrace, 5.14.3) ([MySQL Query Latency with the DTrace pid Provider](https://www.brendangregg.com/blog/2011-03-14/mysql-query-latency-dtrace.html)) ([Breaking Down MySQL/Percona Query Latency with DTrace 3](https://www.youtube.com/watch?v=V5MrnAD3Fio&t=136s), 00:02:16)
- **Two modes** usually mean cache hits (µs) and device access (ms); re-key by `args.ret` or `ustack` to see which path or size makes each. (BPF Performance Tools, ch. 5 bpftrace, 5.14.3) ([Cloud Performance 8.6.4 File Systems & DTrace](https://www.youtube.com/watch?v=OxziB0s0-PY&t=223s), 00:03:43) (Systems Performance 2e, ch. 5 Applications, 5.5.7)
- Legacy (ktap): a syscall latency example from this tool, which current Linux does not ship, showed 33 syscalls bunched at 100 ms; on current Linux, look for such round-value clusters in a bpftrace `hist()` of syscall latency. ([ktap Examples](https://www.brendangregg.com/ktap.html))
- **Undersized buffers:** read or write sizes dominated by 0-1 byte buckets point at tiny application buffers. ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=295s), 00:04:55) ([Little Shop of Performance Horrors - Trailer](https://www.youtube.com/watch?v=e55rvBsvlyo&t=226s), 00:03:46) ([Active Benchmarking: bonnie++](https://www.brendangregg.com/ActiveBenchmarking/bonnie++.html))
- **`rwbs`** carries the block I/O type flags; counting by it splits I/O by type. (BPF Performance Tools, appendix A bpftrace One-Liners)
- **Block `dev`:** published one-liners show `args.dev` as a plain integer. (BPF Performance Tools, appendix A bpftrace One-Liners)
- **`sched_switch` stack counts** show which paths block, not for how long; use offcputime or offcpuhist for durations (see methods/off-cpu). (Systems Performance 2e, appendix C bpftrace One-Liners) (BPF Performance Tools, ch. 13 Applications, 13.2.6)
- **Async block issue:** `kworker` or `dmcrypt_write` as comm means the kernel issued it; attribute at `block_rq_insert` or the syscall. ([BPF Internals (eBPF)](https://www.youtube.com/watch?v=_5Z2AU7QTH4&t=1962s), 00:32:42) (Systems Performance 2e, ch. 9 Disks, 9.6.5) (Systems Performance 2e, appendix C bpftrace One-Liners)
- **Softirq network events:** `pid` and `comm` belong to whatever task happened to be on CPU. (Systems Performance 2e, appendix C bpftrace One-Liners) (Systems Performance 2e, ch. 10 Network, 10.6.12) ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html))
- **`vfs` read bytes far above `disk` bytes** mean the reads came from the page cache or from another subsystem behind VFS, such as sockets; disk reads charged to the kernel's name were asynchronous readahead. ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html))
- **Counts across related functions** reveal which ones are actually in use and help narrow the potential targets. ([Linux ftrace Function Counting](https://www.brendangregg.com/blog/2014-07-13/linux-ftrace-function-counting.html))
- **Retransmits concentrated on one remote address** point to a path or peer problem. (BPF Performance Tools, appendix A bpftrace One-Liners) (Systems Performance 2e, ch. 10 Network, 10.6.12)
- **Event order:** per-CPU buffers can print out of order, so add timestamps, sort, and never read line order as causality. ([BPF Internals (eBPF)](https://www.youtube.com/watch?v=_5Z2AU7QTH4&t=1848s), 00:30:48) ([DTrace workshop](https://www.brendangregg.com/Slides/CS2006_dtrace_workshop_slides.pdf))
- **Gaps between printed events** are not function durations; measure those with entry/return pairs. ([Colortrace](https://www.brendangregg.com/blog/2007-01-29/colortrace.html))
- **Unnamed leaf frames under a named caller** usually mean a stripped binary needing debuginfo; assembly digest loops showed this in one lab run (lab check pending). (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.9) ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))
- **Lost-event warnings or "stack traces could not be displayed"** mean incomplete output: enlarge buffers or stack maps, aggregate in kernel, or lower the rate. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.12) ([eBPF Observability Tools Are Not Security Tools](https://www.brendangregg.com/blog/2023-04-28/ebpf-security-issues.html))

## 9. Traps checklist

| Symptom | Likely cause | Fix |
|---|---|---|
| Huge latency outliers at start | No `/@s[tid]/` start check | Add the filter, print the inputs (BPF Performance Tools, ch. 5 bpftrace, 5.17.1) |
| Probe attaches, output empty | Symbol in another library, inlined, or wrong variant (open vs openat) | `ldd`, wildcard list, count per probe ([Linux eBPF/bcc uprobes](https://www.brendangregg.com/blog/2016-02-08/linux-ebpf-bcc-uprobes.html)) (BPF Performance Tools, ch. 1 Introduction, 1.8) |
| "function not found" after upgrade | kprobe target renamed or inlined | Find the tracepoint or the new name with `-l` ([BPF Performance Tools: Linux System and Application Observability (book)](https://www.brendangregg.com/blog/2019-07-15/bpf-performance-tools-book.html)) |
| Return value must be tested or summed as signed | `retval` not cast | Cast it, as in `(int32)retval > 0` or `sum((int32)retval)` (Systems Performance 2e, appendix C bpftrace One-Liners) |
| Stacks only 1-2 frames, or `[unknown]` | No frame pointers, JIT without map, stripped binary, process exited | Fix the unwinder or symbols before concluding (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.9) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.8.1) |
| Wrong process blamed for I/O or packets | Async or softirq context | Save pid/comm when the I/O is queued or at the syscall, since later events may run outside process context (BPF Performance Tools, ch. 9 Disk I/O, 9.3.2) (BPF Performance Tools, ch. 10 Networking, 10.1.4) |
| Counts slightly low | `@x++` under concurrency | Use `count()` (BPF Performance Tools, ch. 5 bpftrace, 5.7.11) |
| Maps grow, memory rises | Missing `delete()` or unbounded keys (raw addresses, retval) | Delete entries, choose keys deliberately (BPF Performance Tools, appendix A bpftrace One-Liners) ([Who is waking the waker? (Linux chain graph prototype)](https://www.brendangregg.com/blog/2016-02-05/ebpf-chaingraph-prototype.html)) |
| Ports or ICMP ids look wrong | Network byte order | Byte-swap on little-endian CPUs (BPF Performance Tools, ch. 10 Networking, 10.3.6) |
| `ntop(2, ...)` output garbled | IPv6 address | Handle the IPv6 family (Systems Performance 2e, appendix C bpftrace One-Liners) |
| Struct field missing | Kernel renamed it (`task_struct->state` became `__state` in 5.14) | Check BTF with `-lv` (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| Target app crashed | uretprobe on Go, uprobe on JIT code, misaligned offset | Never do these (BPF Performance Tools, ch. 12 Languages, 12.1.2) (BPF Performance Tools, ch. 12 Languages, 12.5.3) |
| Kernel hang risk | kretprobes on spin lock functions | Use CPU profiles instead (BPF Performance Tools, ch. 14 Kernel, 14.4.6) |

- **Safety is not correctness:** a verified program can still print nonsense and still burn CPU and memory. (BPF Performance Tools, ch. 1 Introduction, 1.1) ([No More Blue Fridays](https://www.brendangregg.com/blog/2024-07-22/no-more-blue-fridays.html))
- **x86-only items:** `kvmexits` reason names fail on other architectures; also verify the published `exceptions:page_fault_user` and `sys_call_table` (`* 8`) one-liners on your own architecture. (BPF Performance Tools, appendix A bpftrace One-Liners) (BPF Performance Tools, ch. 16 Hypervisors, 16.4.1)
- **Not an audit trail:** `comm` can be spoofed and argument reads can race, so do not treat output as security evidence. ([eBPF Observability Tools Are Not Security Tools](https://www.brendangregg.com/blog/2023-04-28/ebpf-security-issues.html)) ([Linux eBPF/bcc uprobes](https://www.brendangregg.com/blog/2016-02-08/linux-ebpf-bcc-uprobes.html))

Interface drift since the 2019-2020 books (check on the running system):

| Old | Now |
|---|---|
| `sys_read`/`SyS_read` kprobes | `__x64_sys_*` since 4.17; use syscall tracepoints (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| `do_sys_open` | `do_sys_openat2` exists, but `do_sys_open` remains on 6.8 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| `blk_account_io_*` (old biolatency.bt) | still local symbols on 6.8 but not dependable; use `block_rq_*` tracepoints (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| `tcp_drop()` (tcpdrop) | removed; use `skb:kfree_skb` with `reason` (~5.17) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| `tcp_set_state` kprobe | `sock:inet_sock_set_state` (4.16+) (BPF Performance Tools, ch. 2 Technology Background, 2.9) |
| `finish_task_switch` | may be `finish_task_switch.isra.0`; use a wildcard (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| readahead and page-cache functions (readahead.bt) | renamed or converted to folios in 5.x (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| `ext4_readpages` | `ext4_readahead` around 5.8 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| `kmem` tracepoint fields | reworked in 6.x (not from Gregg's material: a note on later Linux changes, still to be confirmed) |
| `block_rq_issue` request_queue argument | absent on 6.8 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8); dropped around 5.11 (not from Gregg's material: a note on later Linux changes, still to be confirmed) |
| `cap_capable` `audit` argument | `opts` bitmask around 5.1 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| `smp_call_function_many_cond` kprobe | `ipi:ipi_send_cpu`/`ipi_send_cpumask` tracepoints exist, but the kprobe target remains on 6.8 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| libpthread | merged into `libc.so.6` with glibc 2.34 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| Go stack arguments (`reg("sp")`) | register ABI on amd64 since Go 1.17 (not from Gregg's material: a note on later Linux changes, still to be confirmed) |
| `nanosleep` | glibc sleeps through `clock_nanosleep`; trace both (not from Gregg's material: a note on later Linux changes, still to be confirmed) |

## 10. Validate a new script before trusting it
1. Drive a workload you control with a distinctive count, such as a multiple of the prime 23 (`dd ... bs=1 count=230000`), which rarely matches unrelated counts, or a named function called 7 or 21 times. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.3) (BPF Performance Tools, ch. 12 Languages, 12.1.5) ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=2085s), 00:34:45)
2. Functions called slightly more often than that count are probably on the path. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.3)
3. Exercise slow and error paths too, since tools often see only the fast path. ([BPF observability tools update (Developing BPF guidelines)](https://www.youtube.com/watch?v=Y-ROv4LsO0Q&t=246s), 00:04:06)
4. Cross-check against `iostat`, interface counters, tcpdump, fio or iperf, and do the arithmetic against hardware limits. (BPF Performance Tools, ch. 8 File Systems, 8.1.3) (BPF Performance Tools, ch. 10 Networking) ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html))
5. Confirm the probe layer can know what it reports; a VFS-based "disk" tool was off by about 500x. ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html))
6. Mark kprobe or uprobe scripts version-specific, and keep a small tested toolkit apart from unmaintained idea scripts. (BPF Performance Tools, ch. 12 Languages, 12.4) ([The DTraceToolkit Project Has Ended](https://www.brendangregg.com/blog/2015-05-15/dtracetoolkit-has-ended.html))

## 11. Debugging bpftrace and inspecting BPF on a host

Debug order:
1. **Confirm the probe fires:** add `printf()` to see it fire and to show the inputs of calculations. (BPF Performance Tools, ch. 5 bpftrace, 5.17.1)
2. **Fix semantic errors first:** errors like "Unknown identifier" give line and column, and the kernel never saw the program. ([BPF Internals (eBPF)](https://www.youtube.com/watch?v=_5Z2AU7QTH4&t=759s), 00:12:39)
3. **Inspect the build:** `-v` shows bytecode, verifier output and program ID; `-d` shows AST and LLVM IR. (BPF Performance Tools, ch. 5 bpftrace, 5.17.3) ([BPF Internals (eBPF)](https://www.youtube.com/watch?v=_5Z2AU7QTH4)) On 0.20.2, `-d` takes no stage argument. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
4. **Verifier rejections:** the 512-byte stack (a 256-byte string uses half), the instruction limit (about 1M since 5.2/5.3), loops (bounded since 5.3), unsafe reads. (BPF Performance Tools, ch. 2 Technology Background, 2.3.11) ([BPF Internals (eBPF)](https://www.youtube.com/watch?v=_5Z2AU7QTH4&t=1235s), 00:20:35) ([BPF Theremin, Tetris, and Typewriters](https://www.brendangregg.com/blog/2019-12-22/bpf-theremin.html))
5. **Fixes:** move data into maps or use a newer kernel. (BPF Performance Tools, ch. 2 Technology Background, 2.3.11)
6. **Probe never fires:** count the event with `perf stat -e EVENT -a`; perf counting while bpftrace does not means a tool bug, and both zero means no event. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.7)

```sh
# group 2
# overhead: negligible on the target; strace slows only the bpftrace process; each run stops itself
bpftrace -v -e 'kprobe:vfs_read { @ = count(); } interval:s:1 { exit(); }'
bpftrace -d -e 'kprobe:do_nanosleep { @ = count(); } interval:s:1 { exit(); }'
timeout 10 strace -f -e trace=bpf,perf_event_open bpftrace -e 'kprobe:vfs_read { @ = count(); } interval:s:1 { exit(); }'
```

```sh
# group 2
# overhead: negligible (reads loaded program and map metadata; nothing attaches)
bpftool prog show
bpftool perf
bpftool map list
bpftool prog dump xlated id ID
cat /sys/kernel/tracing/kprobe_events
```

Reading `bpftool` output:
- `bpftool perf` lists the PID, program ID and hooked function of each attached tracer. (BPF Performance Tools, ch. 2 Technology Background, 2.3.4)
- `bpftool prog` reports a tag per program plus its xlated and jited byte sizes. (BPF Performance Tools, appendix E BPF Instructions)
- Use `bpf_trace_printk` and trace_pipe only for debugging; they are shared and drained by whoever reads. (BPF Performance Tools, appendix D C BPF) (BPF Performance Tools, appendix C BCC Tool Development)

Leftover probes: before about 4.17/5.2, tracefs-created kprobes could outlive a dead tool and keep costing CPU; newer kernels remove fd-based probes automatically. (BPF Performance Tools, appendix D C BPF) (BPF Performance Tools, ch. 4 BCC, 4.12.7)

```sh
# group 3
# resets tracing state used by bcc tools; with -F it resets all tracing facilities, including other users' Ftrace tracers and kprobes.
# Rollback: none automatic; restart any tracing tools that were legitimately running.
reset-trace
```

## Conflicts and changes
- **Tracepoint field syntax.** Books (2019, 2020) write `args->field`; `args.field` already works on bpftrace 0.20.2. This file uses dots, with `->` as fallback. (BPF Performance Tools, ch. 5 bpftrace) (Systems Performance 2e, ch. 15 BPF) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5)
- **fentry naming.** The 2020 book says `kfunc`/`kretfunc`, and an undated keynote also speaks of kfuncs; later material says `fentry`/`fexit`, which this file uses. bpftrace 0.20.2 accepts `fentry` but still lists it as `kfunc`. (Systems Performance 2e, ch. 15 BPF, 15.2.5) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=2904s), 00:48:24)
- **Privileges.** UID 0 was required in 2019; on 5.8+ CAP_BPF plus CAP_PERFMON suffices (annotated 2019); a 2025 talk still expects root over SSH and warns that containers may need extra settings before eBPF works. This file gives both. (BPF Performance Tools, ch. 5 bpftrace, 5.7.1) (BPF Performance Tools, ch. 4 BCC, 4.4.2) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=734s), 00:12:14)
- **Overhead thresholds.** 2019: under 1k/s negligible, 10k/s ~1%; 2020: tracepoints negligible under ~10k/s, measurable over ~100k/s, and under 100k/s "low"; 2014: 10k fine, 100k measurable, 1M risky; 2016: 1M/s measurable. This file uses the 2019 table and says to measure. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.1) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5) (Systems Performance 2e, ch. 15 BPF, 15.2.5) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=2331s), 00:38:51) ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1346s), 00:22:26)
- **Uprobe cost.** 1.3/1.9 µs (2019); at least 1.2 µs, ~15x a kprobe (2022); ~2 µs, ~50x (undated); still slow (2025). This file uses the book table and says to re-measure. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1.2) ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=2985s), 00:49:45) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=626s), 00:10:26) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1657s), 00:27:37)
- **Malloc uprobe slowdown.** 10x+ (2019), over 10% up to 10x (2019), 2x+ (2020). Legacy (DTrace): an undated figure of ~25% was taken under DTrace and does not carry over to current Linux, where you should measure bpftrace uprobes yourself. This file treats it as high and short-run only. (BPF Performance Tools, ch. 2 Technology Background, 2.8) (BPF Performance Tools, ch. 7 Memory, 7.1.2) (Systems Performance 2e, ch. 7 Memory, 7.5.13) ([Blazing Performance with Flame Graphs](https://www.youtube.com/watch?v=nZfNehCzGdw&t=3538s), 00:58:58)
- **Instruction limit.** A 2022 talk says the 4,000 limit from 2014 was announced at NetConf 2018 to rise to ~1M; other sources date the rise to 5.2 (2019) and 5.3 (2019, 2020). This file says 5.2/5.3 and to check. (BPF Performance Tools, ch. 2 Technology Background, 2.3.11) ([eBPF: Fueling New Flame Graphs & more • Brendan Gregg • YOW! 2022](https://www.youtube.com/watch?v=HKQR7wVapgk&t=1948s), 00:32:28) ([BPF Theremin, Tetris, and Typewriters](https://www.brendangregg.com/blog/2019-12-22/bpf-theremin.html)) (Systems Performance 2e, ch. 3 Operating Systems, 3.4.1)
- **Wildcard limit.** 512 probes attached serially in 2019; multi-kprobe attach came in 5.18 and defaults changed. This file says to count and narrow regardless. (BPF Performance Tools, ch. 5 bpftrace, 5.7.5) (not from Gregg's material: a note on later Linux changes, still to be confirmed) (Systems Performance 2e, ch. 15 BPF, 15.2.4)
- **Loops.** Only `unroll(N)`, N≤20, in 2019; `while` on 5.3+ (2020); `for` in newer bpftrace (annotation). This file treats loops as version-dependent. (BPF Performance Tools, ch. 5 bpftrace, 5.10.4) (Systems Performance 2e, ch. 15 BPF, 15.2.5)
- **String and printf limits.** 64-byte strings (max ~200) and seven printf arguments in 2019; newer releases raise both, so this file says to check. (BPF Performance Tools, ch. 5 bpftrace, 5.13.3) (BPF Performance Tools, ch. 11 Security, 11.2.2)
- **Map deletion.** In 2017 bpftrace removed entries by assigning `@start[tid] = delete();`; by 2018 it used brackets, `delete(@start[tid])`; current docs give the comma form `delete(@x, tid)`, which 0.20.2 rejects, so this file uses brackets (see the change below). ([Performance Analysis Superpowers with Linux BPF](https://www.brendangregg.com/Slides/OSS2017_BPF_superpowers.pdf)) ([bpftrace (DTrace 2.0) for Linux 2018](https://www.brendangregg.com/blog/2018-10-08/dtrace-for-linux-2018.html)) ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), docs/stdlib.md) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Builtin names.** `stack` and `name` became `kstack` and `probe` (2019); this file uses the new names. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **retval typing.** Untyped 64-bit needing masks (2019) versus int casts (2020); this file casts. (BPF Performance Tools, ch. 10 Networking, 10.3.7) (Systems Performance 2e, appendix C bpftrace One-Liners)
- **Instruction-offset probes.** bpftrace lacked them (2019), yet the same book suggests offsets for inlined functions; this file says check your version. (BPF Performance Tools, ch. 2 Technology Background, 2.7) (BPF Performance Tools, ch. 12 Languages, 12.2.4) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.10)
- **USDT semaphores.** `-p PID` was required (2019), but 4.20+ kernels have uprobe reference counters; this file still passes `-p PID`. (BPF Performance Tools, ch. 2 Technology Background, 2.10) (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Syscall-name trick.** The 2019 book reads `sys_call_table` via `kaddr`; it may break on newer x86 (annotation), so this file uses `ausyscall`. (BPF Performance Tools, ch. 6 CPUs, 6.4.2) (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Debug flags.** `-d`/`-dd` (2019) and a bare `-d` (2021) print the AST and LLVM IR; later releases may change the flag, so check `--help`. (BPF Performance Tools, ch. 5 bpftrace, 5.17.2) ([BPF Internals (eBPF)](https://www.youtube.com/watch?v=_5Z2AU7QTH4))
- **Disk latency source.** Old `biolatency.bt` used `blk_account_io_*` kprobes (2019); they remain on 6.8 but are unreliable (`biolatency -F` reports probe not available), so this file uses block tracepoints. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **`delete()` syntax (changed).** Current docs give `delete(@m, k)`, with multi-value keys as a tuple, and mark the bracket form deprecated. The comma form fails on bpftrace 0.20.2 (Ubuntu 24.04) with "delete() requires one argument (2 provided)", so the table and scripts use `delete(@s[tid])`, `delete(@f[tid])` and `delete(@s[args.dev, args.sector])`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) A compile-time warning for an unused return value was not seen. (not from Gregg's material: a note on later Linux changes, still to be confirmed) ([A thorough introduction to bpftrace](https://www.brendangregg.com/blog/2019-08-19/bpftrace.html)) ([Performance Analysis Superpowers with Linux BPF](https://www.brendangregg.com/Slides/OSS2017_BPF_superpowers.pdf)) ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), docs/stdlib.md)
- **String-length variable (changed).** The reference named the string limit `BPFTRACE_STRLEN`. Current docs name the environment variable `BPFTRACE_MAX_STRLEN`. (BPF Performance Tools, ch. 5 bpftrace, 5.8) (BPF Performance Tools, ch. 5 bpftrace, 5.13.3) ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), docs/stdlib.md)
- **`override()` needs `--unsafe` (changed).** The reference said only `system()` and `signal()` need `--unsafe`. Current docs mark `override()` unsafe too, so it also needs the `--unsafe` flag. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), docs/stdlib.md) ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), man/adoc/bpftrace.adoc)
- **`reset-trace` scope (changed).** The reference's comment said plain `reset-trace` clears all Ftrace state, including other users' tracers. The current BCC man page says only `-F` resets every tracing facility, including ftrace that bcc does not use. The comment now describes the default scope and notes what `-F` adds. The command and its group 3 are unchanged. (BPF Performance Tools, appendix D C BPF) (BPF Performance Tools, ch. 4 BCC, 4.12.7) ([iovisor/bcc](https://github.com/iovisor/bcc), man/man8/reset-trace.8)
