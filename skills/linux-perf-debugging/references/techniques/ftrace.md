# Ftrace: the kernel's built-in tracer

## When to load this file
Load this file when you need kernel tracing on a host where BCC or bpftrace is missing, blocked or too old. It covers the cheapest way to count kernel function calls, and how to get a kernel call graph with child timings (function_graph). It also covers in-kernel histograms without BPF (hist triggers), and latency from interrupts-off sections, wakeups, OS noise, hardware or firmware. Finally, it covers early-boot tracing and cleaning up tracers or probes that someone left running on a host. (Systems Performance 2e, ch. 14 Ftrace, 14.1) (Systems Performance 2e, ch. 14 Ftrace, 14.13.6) ([Solving Problems with DTrace on Any Platform](https://www.youtube.com/watch?v=7mjG3UXCZxQ&t=3526s), 00:58:46)

## 1. Choose between Ftrace, perf and BPF

Start tracing only after the counter tools have narrowed where to look (see methods/60s-triage). ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=1928s), 00:32:08) ([DTrace workshop](https://www.brendangregg.com/Slides/CS2006_dtrace_workshop_slides.pdf))

| Need | Use | Why |
|---|---|---|
| Counting kernel functions that match a wildcard | Ftrace function profiler (funccount or raw tracefs) | It counts inside the kernel, and it starts faster and costs less than BPF kprobe counting (Systems Performance 2e, ch. 14 Ftrace, 14.13.6) (BPF Performance Tools, ch. 2 Technology Background, 2.7) (BPF Performance Tools, ch. 5 bpftrace, 5.2.4) ([Two kernel mysteries and the most technical talk I've ever seen](https://www.brendangregg.com/blog/2019-10-15/kernelrecipes-kernel-ftrace-internals.html)) |
| Child calls of one kernel function, with durations | function_graph (trace-cmd, funcgraph, perf ftrace trace -G) | BCC has no equivalent; perf's own events do not show call flow, and `perf ftrace trace -G` only wraps Ftrace (Systems Performance 2e, ch. 14 Ftrace, 14.13.6) (Systems Performance 2e, ch. 14 Ftrace, 14.12) ([Choosing a Linux Tracer (2015)](https://www.brendangregg.com/blog/2015-07-08/choosing-a-linux-tracer.html)) ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-ftrace.txt) |
| Kernel tracing when nothing can be installed | Raw tracefs files or perf-tools scripts | Ftrace ships with the kernel and is nearly always available (Systems Performance 2e, ch. 14 Ftrace, 14.1) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=639s), 00:10:39) ([DTrace Tools](https://www.brendangregg.com/dtrace.html)) |
| Histograms on fixed keys, without BPF | Hist triggers (4.7+) | The kernel aggregates, so events are not streamed to user space ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html)) (Systems Performance 2e, ch. 14 Ftrace, 14.10) |
| Timed CPU sampling or PMCs | perf (see techniques/perf, techniques/pmcs) | Neither Ftrace nor trace-cmd can sample on a timer or read PMCs (Systems Performance 2e, ch. 14 Ftrace, 14.11.3) ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y&t=1292s), 00:21:32) |
| Custom keys, saved timestamps, correlated stacks, typed struct access | BCC or bpftrace (see techniques/bcc-tools, techniques/bpftrace) | Ftrace is not programmable beyond the fixed hist-trigger aggregations (BPF Performance Tools, ch. 6 CPUs, 6.2.5) ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=652s), 00:10:52) ([BPF Observability](https://www.brendangregg.com/Slides/NetConf_BPF_observability.pdf)) |
| Tracing early boot, before userspace exists | Ftrace kernel command-line options | Boot-time tracing buffers events before userspace is up; BPF tools cannot attach until then (not from Gregg's material: a note on later Linux changes, still to be confirmed) (Systems Performance 2e, ch. 3 Operating Systems, 3.4.1) |
| An Ftrace script falls behind the event rate | perf, or a BPF summary | Same events, but perf copies data to user space more efficiently ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y&t=1213s), 00:20:13) |

- Gregg's Netflix split: Ftrace for dependency-free kernel code-path digging, perf for profiling and PMCs, BCC for complex ready-made tools, bpftrace for one-liners. (Systems Performance 2e, ch. 4 Observability Tools, 4.5)
- Ftrace already does function counts, slow-call filtering, kprobes with stacks and arguments, call graphs and histograms; do not assume these need BPF. ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=286s), 00:04:46) ([BPF Observability](https://www.brendangregg.com/Slides/NetConf_BPF_observability.pdf))
- On BPF-capable hosts, BPF is programmatic and can do things Ftrace can't; keep the Ftrace versions as the fallback for older kernels and where they are more efficient, such as funccount for kernel function counting (see environments/no-bpf-fallback). (not from Gregg's material: a note on later Linux changes, still to be confirmed) ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY)) ([USENIX/LISA 2016 Linux bcc/BPF Tools](https://www.brendangregg.com/blog/2017-04-29/usenix-lisa-2016-bcc-bpf-tools.html))
- Several perf-tools scripts (funccount, opensnoop, execsnoop) have the same names as BCC tools but are separate programs. ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=1519s), 00:25:19) ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=667s), 00:11:07)

## 2. First checks (read-only, before changing anything)

1. Locate tracefs. Use `/sys/kernel/tracing`; books, older talks and even a 2024 post show the debugfs path `/sys/kernel/debug/tracing`. (Systems Performance 2e, ch. 14 Ftrace, 14.2) ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g&t=642s), 00:10:42) ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))
2. Check for other users. `current_tracer` should be `nop`, and `kprobe_events` and `uprobe_events` should be empty or owned by known agents, since Ftrace is effectively single-user. Leave any active session undisturbed. (Systems Performance 2e, ch. 14 Ftrace, 14.2) (Systems Performance 2e, ch. 14 Ftrace, 14.6) ([Choosing a Linux Tracer (2015)](https://www.brendangregg.com/blog/2015-07-08/choosing-a-linux-tracer.html))
3. Check build options: `CONFIG_FUNCTION_PROFILER` for counting, `CONFIG_DYNAMIC_FTRACE` for function tracing, `CONFIG_FTRACE_SYSCALLS` for syscalls tracepoints, `CONFIG_HIST_TRIGGERS` for hist triggers. (Systems Performance 2e, ch. 14 Ftrace, 14.3) ([Linux ftrace Function Counting](https://www.brendangregg.com/blog/2014-07-13/linux-ftrace-function-counting.html)) ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html))
4. Check the target is traceable. Present in `/proc/kallsyms` but absent from `available_filter_functions` means inlined or notrace; probe a caller or callee instead. ([Linux ftrace Function Counting](https://www.brendangregg.com/blog/2014-07-13/linux-ftrace-function-counting.html)) (BPF Performance Tools, ch. 14 Kernel, 14.7)
5. Check front ends. trace-cmd and the perf-tools scripts (package perf-tools-unstable) belong in base images before any incident; run each once to prove it works. (Systems Performance 2e, ch. 4 Observability Tools, 4.1.2) ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)) ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y&t=653s), 00:10:53)
6. On Secure Boot hosts, kernel lockdown may limit tracefs and kprobes (check on current kernels). (not from Gregg's material: a note on later Linux changes, still to be confirmed)

```sh
# group 1
grep -E 'tracefs|debugfs' /proc/mounts
ls /sys/kernel/tracing
ls /sys/kernel/debug/tracing
cat /sys/kernel/tracing/current_tracer
cat /sys/kernel/tracing/available_tracers
cat /sys/kernel/tracing/kprobe_events
cat /sys/kernel/tracing/uprobe_events
ls /sys/kernel/tracing/instances
grep -c . /sys/kernel/tracing/available_filter_functions
grep -w vfs_read /sys/kernel/tracing/available_filter_functions
grep -w vfs_read /proc/kallsyms
grep -E 'FUNCTION_PROFILER|DYNAMIC_FTRACE|FTRACE_SYSCALLS|HIST_TRIGGERS' /boot/config-KVER
ls -l /usr/bin/trace-cmd /usr/bin/perf /usr/bin/rtla
```

Script install paths differ by package.

If tracefs is missing, mount it. A failing mount usually means a kernel built without Ftrace. (Systems Performance 2e, ch. 14 Ftrace, 14.2)

```sh
# group 3
mount -t tracefs tracefs /sys/kernel/tracing
# rollback:
umount /sys/kernel/tracing
```

## 3. Core method: count first, then trace

1. Drive a known workload with a distinctive count such as 17 or 23 operations; functions firing exactly N times, or a clean multiple, belong to it. ([DTrace BoF at LISA10](https://www.youtube.com/watch?v=zdDwYxdZM9M&t=1539s), 00:25:39) (BPF Performance Tools, ch. 14 Kernel, 14.2) ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g&t=28s), 00:00:28)
2. Count a subsystem glob (`tcp*`, `vfs_*`, `ext4*`, `bio_*`, `*ovl*`, a driver prefix) over a fixed window, shrinking thousands of candidates to the few that fire. (Systems Performance 2e, ch. 14 Ftrace, 14.3) ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=45s), 00:00:45) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac))
3. Sort by Hit for frequent functions and by Avg or Time for slow ones; read kernel source where a name is unclear. (Systems Performance 2e, ch. 14 Ftrace, 14.3) (BPF Performance Tools, ch. 6 CPUs, 6.2.5) ([BPF Observability](https://www.brendangregg.com/Slides/NetConf_BPF_observability.pdf))
4. Compare against a known population, or a failing host against a healthy one; if nothing differs, widen the glob, and then consider hardware. ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=106s), 00:01:46) ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html))
5. Check the rate before per-event tracing: trace individual calls only below roughly 1,000/s; above that, keep to counts, hist triggers or filtered traces. (Systems Performance 2e, ch. 14 Ftrace, 14.4)
6. On the short list, use stacks for why, kprobes for arguments and returns, `funcgraph -m N` for children, and funcslower for outliers. ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g&t=96s), 00:01:36) ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=243s), 00:04:03) (Systems Performance 2e, ch. 14 Ftrace, 14.13.5)
7. Move to BPF (BCC `trace`, `funclatency`) when registers are not enough or you need latency histograms. ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=346s), 00:05:46)

Gregg normally begins with a sampled CPU flame graph, which has bounded overhead, and switches to function counting to dig into one subsystem (see techniques/flame-graphs). ([Linux ftrace Function Counting](https://www.brendangregg.com/blog/2014-07-13/linux-ftrace-function-counting.html))

Expected overhead of funccount is low: the kernel does the counting and only totals cross to user space. Keep globs narrow on busy servers. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=2179s), 00:36:19) ([Brendan Gregg on DTrace Part 3](https://www.youtube.com/watch?v=BEJHIugTq0A&t=302s), 00:05:02)

```sh
# group 2
funccount -d 10 'vfs_*'
funccount -i 1 -d 10 -t 5 'tcp_*'
funccount -i 1 -d 10 'bio_*'
funccount -d 10 '*ovl*'
```

The same count with raw tracefs. Never leave the filter empty, or the profiler covers every kernel function. (Systems Performance 2e, ch. 14 Ftrace, 14.3) ([BPF Observability](https://www.brendangregg.com/Slides/NetConf_BPF_observability.pdf))

```sh
# group 3
cd /sys/kernel/tracing
cat current_tracer
echo 'tcp*' > set_ftrace_filter
echo 1 > function_profile_enabled
sleep 10
echo 0 > function_profile_enabled
head -30 trace_stat/function0
# rollback: profiling is already off; clear the filter
echo > set_ftrace_filter
```

Reading counts:
- Columns are Function, Hit, Time, Avg and s^2 (standard deviation), with one file per CPU; add the CPUs together. (Systems Performance 2e, ch. 14 Ftrace, 14.3) ([Linux ftrace Function Counting](https://www.brendangregg.com/blog/2014-07-13/linux-ftrace-function-counting.html))
- perf-tools funccount prints in ascending order, so the hottest function is at the bottom. ([USENIX/LISA 2014 New Tools and Old Secrets (perf-tools)](https://www.brendangregg.com/blog/2015-03-17/usenix-lisa-2014-linux-ftrace-perf-tools.html)) ([Two kernel mysteries and the most technical talk I've ever seen](https://www.brendangregg.com/blog/2019-10-15/kernelrecipes-kernel-ftrace-internals.html))
- Counting all functions, even with millions of `_raw_spin_lock` and `_cond_resched` calls, caused no noticeable slowdown in one test. ([Two kernel mysteries and the most technical talk I've ever seen](https://www.brendangregg.com/blog/2019-10-15/kernelrecipes-kernel-ftrace-internals.html))
- Related functions such as bio_alloc, bio_init and bio_endio can show identical counts (536 each in one example). ([Linux ftrace Function Counting](https://www.brendangregg.com/blog/2014-07-13/linux-ftrace-function-counting.html))
- A zero count during reproduction excludes that path; a silent page allocator during a huge-pages regression pointed to MMU effects needing PMCs. ([Linux ftrace Function Counting](https://www.brendangregg.com/blog/2014-07-13/linux-ftrace-function-counting.html)) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=3024s), 00:50:24)
- The matches a funccount glob prints can include names such as `deadline_remove_request.isra.4`. ([ftrace: The Hidden Light Switch](https://www.brendangregg.com/blog/2014-08-30/ftrace-the-hidden-light-switch.html))
- Spin-lock counts show only frequency; kretprobes on spin-lock functions are not allowed (deadlock risk), so measure spin time with CPU profiles. (BPF Performance Tools, ch. 14 Kernel, 14.4.6)
- To prove a tunable is in effect, count functions only that setting executes, plus the alternative's functions as a control. ([ftrace: The Hidden Light Switch](https://www.brendangregg.com/blog/2014-08-30/ftrace-the-hidden-light-switch.html)) ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=2712s), 00:45:12)

## 4. Going deeper

### 4.1 Tracepoints with in-kernel filters
- Favour tracepoints; reach for function or kprobe targets only for gaps, since internal functions shift between releases. ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=2904s), 00:48:24) ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y&t=964s), 00:16:04)
- Get field names from the event's `format` file; fields are not a stable ABI (block_rq_complete's `errors` was renamed `error`). (Systems Performance 2e, ch. 14 Ftrace, 14.5) ([perf Static Tracepoints](https://www.brendangregg.com/blog/2014-06-29/perf-static-tracepoints.html)) ([Brendan Gregg on DTrace Part 4](https://www.youtube.com/watch?v=JLH7EEXHdb4&t=556s), 00:09:16)
- Filters are `field op value`: numeric ops `== != < <= > >= &`, string ops `== != ~` (glob), joined with `&&`, `||` and parentheses. (Systems Performance 2e, ch. 14 Ftrace, 14.5)
- On block events, `nr_sector > 200` keeps big I/O and `rwbs == "WS"` keeps sync writes. ([Brendan Gregg - Linux Profiling at Netflix - SCALE 13x](https://www.youtube.com/watch?v=TnrXR6rYtQk&t=3056s), 00:50:56)
- The trigger file takes traceon, traceoff, snapshot, stacktrace, enable_event, disable_event, hist, enable_hist and disable_hist, each optionally with `if`. (Systems Performance 2e, ch. 14 Ftrace, 14.5)
- Flight recorder: attach `traceoff` or `snapshot` to an error event so the buffer preserves the lead-up. (Systems Performance 2e, ch. 14 Ftrace, 14.5)

tpoint overhead may be higher than expected; its `-d` option sets the trace duration and turns on buffering. ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y))

```sh
# group 2
tpoint -l
timeout 10 tpoint -v block:block_rq_issue
tpoint -H -d 10 block:block_rq_insert
tpoint -d 10 block:block_rq_issue 'rwbs ~ "*W*"'
timeout 10 tpoint -s block:block_rq_issue | head -100
```

```sh
# group 3
cd /sys/kernel/tracing
echo 'bytes > 65536' > events/block/block_rq_insert/filter
echo 1 > events/block/block_rq_insert/enable
timeout 10 cat trace_pipe
# rollback:
echo 0 > events/block/block_rq_insert/enable
echo 0 > events/block/block_rq_insert/filter
```

Shell trap: put a space between the digit and `>`. Typed as `0>` or `1>`, the shell treats it as a file-descriptor redirect and writes nothing. (Systems Performance 2e, ch. 14 Ftrace, 14.3)

### 4.2 Why is it called: kernel stacks
- `kprobe -s` emits a stack per hit; read it bottom-up from the syscall or interrupt that entered the kernel. ([USENIX/LISA 2014 New Tools and Old Secrets (perf-tools)](https://www.brendangregg.com/blog/2015-03-17/usenix-lisa-2014-linux-ftrace-perf-tools.html)) ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g&t=195s), 00:03:15)
- Per-hit stacks get expensive on hot functions; aggregate them in kernel with a hist trigger keyed on `stacktrace`. (BPF Performance Tools, ch. 14 Kernel, 14.3.1)
- On localhost traffic, a single stack may include both send and receive paths. ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g&t=195s), 00:03:15)

Each hit costs a kprobe (about 76 ns) plus a stack walk and user-space output, so bound the run with `head` or `-d`. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.6) ([USENIX/LISA 2014 New Tools and Old Secrets (perf-tools)](https://www.brendangregg.com/blog/2015-03-17/usenix-lisa-2014-linux-ftrace-perf-tools.html))

```sh
# group 2
timeout 10 kprobe -s 'p:ip_output' | head -50
kprobe -s -d 5 'p:tcp_v4_connect'
```

The stack-keyed hist trigger below costs roughly 0.25 us per event (2016 figure, before the stack walk); keep the window short. ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html)) (BPF Performance Tools, ch. 14 Kernel, 14.3.1)

```sh
# group 3
cd /sys/kernel/tracing
echo 'p:kprobes/myprobe FUNC' >> kprobe_events
echo 'hist:key=stacktrace' > events/kprobes/myprobe/trigger
sleep 10
cat events/kprobes/myprobe/hist
# rollback, in this order:
echo '!hist:key=stacktrace' > events/kprobes/myprobe/trigger
echo '-:myprobe' >> kprobe_events
```

### 4.3 Arguments and return values: kprobes
- Entry: `p[:[GRP/]EVENT] [MOD:]SYM[+offs]|MEMADDR [FETCHARGS]`. Return: `r[MAXACTIVE][:[GRP/]EVENT] SYM[+0] [FETCHARGS]`. Remove: `-:[GRP/]EVENT`. (Systems Performance 2e, ch. 14 Ftrace, 14.6)
- From 4.20 use `name=$argN`; older kernels need registers, on x86_64 %di, %si, %dx, then %r10 (syscalls) or %cx (functions), %r8, %r9. (Systems Performance 2e, ch. 14 Ftrace, 14.6) ([Linux bcc Tracing Security Capabilities](https://www.brendangregg.com/blog/2016-10-01/linux-bcc-security-capabilities.html))
- Type suffixes include `:u8`, `:u16` and `:string`; dereference with `+0($arg2):string`, read returns with `$retval`, and expect hex output. (Systems Performance 2e, ch. 14 Ftrace, 14.6) ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY)) ([Linux bcc Tracing Security Capabilities](https://www.brendangregg.com/blog/2016-10-01/linux-bcc-security-capabilities.html))
- Check the function prototype in source before trusting what a register holds. ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=166s), 00:02:46)
- Offset dereferences are accepted without any check when the probe is created; a bad offset yielding garbage or a fault at hit time was not tested. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Use BPF with BTF for struct fields. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Rosetta stone: on a debuginfo host with the identical kernel build, `perf probe -nv 'FUNC:LINE VARS'` prints the raw register-and-offset form to reuse only on that build. ([Kernel Line Tracing: Linux perf Rides the Rocket](https://www.brendangregg.com/blog/2014-09-11/perf-kernel-line-tracing.html)) ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g&t=517s), 00:08:37)
- Create and delete probe definitions by appending with `>>`, and choose distinctive probe names so different users of kprobes can be told apart. (Systems Performance 2e, ch. 14 Ftrace, 14.6)
- Newer BCC makes kprobes via perf_event_open (4.17+), so they are missing from `kprobe_events` but may appear in `kprobe_profile` (check on current kernels). (Systems Performance 2e, ch. 14 Ftrace, 14.6) (BPF Performance Tools, ch. 2 Technology Background, 2.7)

Per-event cost is about 76 ns for a kprobe and 212 ns for a kretprobe; bound with `-d` or `head` and use `-p` for in-kernel PID filtering. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.6) ([USENIX/LISA 2014 New Tools and Old Secrets (perf-tools)](https://www.brendangregg.com/blog/2015-03-17/usenix-lisa-2014-linux-ftrace-perf-tools.html))

```sh
# group 2
kprobe -d 5 'p:do_sys_openat2'
kprobe -d 5 'r:do_sys_openat2 $retval'
kprobe -d 5 'p:icmp_out_count type=%si:u8'
kprobe -p PID -d 10 'p:do_sys_openat2 filename=+0(%si):string' 'filename ~ "*stat"'
perf probe -nv 'icmp_out_count net->ifindex'
```

```sh
# group 3
cd /sys/kernel/tracing
echo 'p:myprobe do_nanosleep' >> kprobe_events
echo 1 > events/kprobes/myprobe/enable
timeout 10 cat trace_pipe
cat kprobe_profile
# rollback:
echo 0 > events/kprobes/myprobe/enable
echo '-:myprobe' >> kprobe_events
```

`kprobe_profile` lists hits and misses per probe; a miss is a hit that failed to be recorded. (Systems Performance 2e, ch. 14 Ftrace, 14.6)

### 4.4 Where the time goes: function_graph and funcslower
1. Set the slow parent as graph root (`set_graph_function`, funcgraph FUNC, or trace-cmd `-g FUNC`) and cap the depth. (Systems Performance 2e, ch. 14 Ftrace, 14.8) ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=243s), 00:04:03)
2. Read each child's duration and delay marker. (Systems Performance 2e, ch. 14 Ftrace, 14.8)
3. Descend into the child holding most of the parent's time and repeat. (Systems Performance 2e, ch. 14 Ftrace, 14.8)
4. A `schedule()` child means the thread was blocked off-CPU (see methods/off-cpu). (Systems Performance 2e, ch. 14 Ftrace, 14.8)

| Marker | Duration above |
|---|---|
| `$` | 1 s |
| `@` | 100 ms |
| `*` | 10 ms |
| `#` | 1 ms |
| `!` | 100 us |
| `+` | 10 us |

- Graphing all children inflates timings (one sleep: 1000383 us unfiltered, 1000130 us filtered); locate with the full graph, measure with a filtered run. (Systems Performance 2e, ch. 14 Ftrace, 14.8)
- Display columns are toggled in `options/funcgraph-*` (cpu, proc, duration, overhead, abstime, irqs, tail, overrun). (Systems Performance 2e, ch. 14 Ftrace, 14.8)
- The gap between two output lines is not a function's duration; children, interrupts or blocking can fill it. ([Colortrace](https://www.brendangregg.com/blog/2007-01-29/colortrace.html))
- On small or single-CPU VMs, interrupts can make funcslower latencies look worse. ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=142s), 00:02:22)
- funcslower prints only calls exceeding its microsecond threshold, so output stays small. (Systems Performance 2e, ch. 14 Ftrace, 14.13.4) ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=142s), 00:02:22)

function_graph is expensive on hot functions and floods output without a depth cap; use `-m`, tight filters and runs of a few seconds. ([Performance Analysis with BPF](https://www.youtube.com/watch?v=nhxq6jLGc_w&t=243s), 00:04:03)

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
timeout -s INT 5 funcgraph -m 3 do_nanosleep
timeout -s INT 5 funcgraph -Htp PID vfs_read
timeout -s INT 10 funcslower vfs_read 10000
trace-cmd record -o $D/trace.dat -p function_graph -g do_nanosleep sleep 5
trace-cmd report -i $D/trace.dat
perf ftrace trace -G do_nanosleep -a sleep 5
rm -r "$D"
```

```sh
# group 3
cd /sys/kernel/tracing
echo do_nanosleep > set_graph_function
echo 3 > max_graph_depth
echo function_graph > current_tracer
timeout 5 cat trace_pipe
# rollback:
echo nop > current_tracer
echo > set_graph_function
echo 0 > max_graph_depth
```

### 4.5 Per-event function tracer
- A line carries TASK-PID, CPU, flags (irqs-off, need-resched, hardirq/softirq, preempt depth), timestamp and `function <- parent`. (Systems Performance 2e, ch. 14 Ftrace, 14.4)
- `set_ftrace_notrace` and `set_ftrace_pid` are also among the tracefs files. (Systems Performance 2e, ch. 14 Ftrace, 14.2)
- `options/stacktrace` appends a kernel stack per event, and `options/userstacktrace` appends user stacks. (Systems Performance 2e, ch. 14 Ftrace, 14.4)
- The trace header shows entries-in-buffer and entries-written counts; `buffer_size_kb` is the tracefs file for the buffer size. (Systems Performance 2e, ch. 14 Ftrace, 14.4)
- Stream low rates from `trace_pipe`; for high rates copy `trace` before changing the tracer, as setting `nop` empties the buffer. (Systems Performance 2e, ch. 14 Ftrace, 14.4)

```sh
# group 3
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
cd /sys/kernel/tracing
echo '*sleep' > set_ftrace_filter
echo function > current_tracer
sleep 10
cat trace > $D/ftrace.out
# rollback:
echo nop > current_tracer
echo > set_ftrace_filter
rm -r "$D"
```

### 4.6 Hist triggers and synthetic events (4.7+)
- Syntax: `hist:keys=...` plus optional `:values=`, `:sort=`, `:size=N`, `:pause`, `:continue`, `:clear` and an `if` filter; prefix `!` to remove. (Systems Performance 2e, ch. 14 Ftrace, 14.10) ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html))
- `.execname` maps PID to name, `.syscall` maps ID to syscall name, `.log2` makes power-of-two buckets, and a `stacktrace` key counts code paths. (Systems Performance 2e, ch. 14 Ftrace, 14.10)
- Widen keys step by step: per process, then add `ret`, then sum `values=ret if ret >= 0` to get bytes. ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html)) (Systems Performance 2e, ch. 14 Ftrace, 14.10)
- Totals give Hits, Entries and Dropped; non-zero Dropped means the table (2048 by default) filled and top entries are inexact, so raise `:size=` or use `.log2`. (Systems Performance 2e, ch. 14 Ftrace, 14.10) ([BPF Observability](https://www.brendangregg.com/Slides/NetConf_BPF_observability.pdf)) ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html))
- For a user-function hist trigger, create the uprobe with `perf probe` (better error checks than echo) and remove it with `perf probe --del`. ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html))
- Hist triggers also work on memory events, for example a trigger on kmalloc. ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo))

```text
{ common_pid: COMM [ PID] } hitcount: N
...
Totals:
    Hits: N
    Entries: N
    Dropped: 0
```

```sh
# group 3
# rollback: each trigger is removed with ! right after its read; rerun those lines if interrupted
cd /sys/kernel/tracing
echo 'hist:key=common_pid.execname' > events/raw_syscalls/sys_enter/trigger
sleep 10
cat events/raw_syscalls/sys_enter/hist
echo '!hist:key=common_pid.execname' > events/raw_syscalls/sys_enter/trigger
echo 'hist:keys=id.syscall:vals=hitcount if common_pid==PID' > events/raw_syscalls/sys_enter/trigger
sleep 10
cat events/raw_syscalls/sys_enter/hist
echo '!hist:keys=id.syscall:vals=hitcount if common_pid==PID' > events/raw_syscalls/sys_enter/trigger
echo 'hist:key=stacktrace' > events/block/block_rq_insert/trigger
sleep 10
cat events/block/block_rq_insert/hist
echo '!hist:key=stacktrace' > events/block/block_rq_insert/trigger
```

Synthetic events give latency histograms without BPF: sys_enter stores a per-PID timestamp, sys_exit computes the delta and emits the event; remove with `!` in reverse order. (Systems Performance 2e, ch. 14 Ftrace, 14.10.7)

```sh
# group 3
cd /sys/kernel/tracing
echo 'syscall_latency u64 lat_us; long id' >> synthetic_events
echo 'hist:keys=common_pid:ts0=common_timestamp.usecs' >> events/raw_syscalls/sys_enter/trigger
echo 'hist:keys=common_pid:lat_us=common_timestamp.usecs-$ts0:onmatch(raw_syscalls.sys_enter).trace(syscall_latency,$lat_us,id)' >> events/raw_syscalls/sys_exit/trigger
echo 'hist:keys=lat_us.log2,id.syscall:sort=lat_us' >> events/synthetic/syscall_latency/trigger
sleep 10
cat events/synthetic/syscall_latency/hist
# rollback, reverse order:
echo '!hist:keys=lat_us.log2,id.syscall:sort=lat_us' >> events/synthetic/syscall_latency/trigger
echo '!hist:keys=common_pid:lat_us=common_timestamp.usecs-$ts0:onmatch(raw_syscalls.sys_enter).trace(syscall_latency,$lat_us,id)' >> events/raw_syscalls/sys_exit/trigger
echo '!hist:keys=common_pid:ts0=common_timestamp.usecs' >> events/raw_syscalls/sys_enter/trigger
echo '!syscall_latency u64 lat_us; long id' >> synthetic_events
```

In this histogram poll, epoll_wait, futex and nanosleep often show the highest latencies (a `sleep 10` appears as nanosleep); judge latency by syscall type. (Systems Performance 2e, ch. 14 Ftrace, 14.10.7)

### 4.7 uprobes (last resort through Ftrace)
- Prefer BCC, bpftrace or perf for user-level probes; the perf-tools `uprobe` script is experimental and raw `uprobe_events` validates nothing. ([Linux uprobe: User-Level Dynamic Tracing](https://www.brendangregg.com/blog/2015-06-28/linux-ftrace-uprobe.html)) (Systems Performance 2e, ch. 14 Ftrace, 14.7)
- Every hit traps into the kernel (about 1.3 us uprobe, 1.9 us uretprobe), so probing malloc or gettimeofday visibly slows the target. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.7) ([Linux uprobe: User-Level Dynamic Tracing](https://www.brendangregg.com/blog/2015-06-28/linux-ftrace-uprobe.html)) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=1688s), 00:28:08)
- A raw offset inside an instruction corrupts every process sharing that binary's text, and readelf offsets can mislead for PIE binaries. (Systems Performance 2e, ch. 14 Ftrace, 14.7) ([Hacking Linux USDT with Ftrace](https://www.brendangregg.com/blog/2015-07-03/hacking-linux-usdt-ftrace.html))
- Events report the virtual address even for offset-defined probes, so expect the numbers to differ. ([Hacking Linux USDT with Ftrace](https://www.brendangregg.com/blog/2015-07-03/hacking-linux-usdt-ftrace.html))
- Probing readline or query strings can reveal sensitive data; test on an unimportant binary, never your own login shell. ([Linux uprobe: User-Level Dynamic Tracing](https://www.brendangregg.com/blog/2015-06-28/linux-ftrace-uprobe.html))
- For USDT, rely on perf, BCC or bpftrace; hand-writing semaphores into /proc/PID/mem is outdated and unsafe. ([Hacking Linux USDT with Ftrace](https://www.brendangregg.com/blog/2015-07-03/hacking-linux-usdt-ftrace.html))

The script call below is restricted to one PID and buffered with `-d` to cut overhead. ([Linux uprobe: User-Level Dynamic Tracing](https://www.brendangregg.com/blog/2015-06-28/linux-ftrace-uprobe.html))

```sh
# group 2
uprobe -l BINARY
uprobe -p PID -d 10 'r:libc:fopen file=$retval' 'file == 0'
```

```sh
# group 3
cd /sys/kernel/tracing
echo 'p:myuprobe BINARY:OFFSET' >> uprobe_events
echo 1 > events/uprobes/myuprobe/enable
timeout 10 cat trace_pipe
# rollback:
echo 0 > events/uprobes/myuprobe/enable
echo '-:myuprobe' >> uprobe_events
```

### 4.8 Latency and noise tracers
- `irqsoff`, `preemptoff` and `preemptirqsoff` capture the longest interrupts-off or preemption-off stretch and its location; production kernels often lack the required debug configs (the book names CONFIG_PREEMPTIRQ_EVENTS; check on current kernels). (Systems Performance 2e, ch. 14 Ftrace, 14.1) (Systems Performance 2e, ch. 3 Operating Systems, 3.2.4) (BPF Performance Tools, ch. 14 Kernel, 14.4.14)
- `wakeup` and `wakeup_rt` measure maximum CPU scheduler latency; `wakeup_dl` also appears in `available_tracers`. (Systems Performance 2e, ch. 14 Ftrace, 14.1)
- `rtla timerlat top` shows timer wakeup lateness; read typical and tail values separately, and if the tail is bad use osnoise to blame IRQs, softirqs or threads. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=391s), 00:06:31) ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1151s), 00:19:11)
- osnoise and timerlat need 5.14+ and rtla roughly 5.17+; osnoise works by running a CPU-bound load. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=695s), 00:11:35)
- hwlat (4.9+) detects latency from outside the OS (SMIs, firmware, a hypervisor taking time) by spinning with interrupts off, one CPU at a time. (Systems Performance 2e, ch. 14 Ftrace, 14.9) (Systems Performance 2e, ch. 3 Operating Systems, 3.4.1)
- hwlat reports iterations above `tracing_thresh` (10 us default) as `inner/outer(us)`; thousands of microseconds signal external disturbance. Adjust with `hwlat_detector/width` and `window`. (Systems Performance 2e, ch. 14 Ftrace, 14.9)
- Keep hwlat to maintenance windows, since it can monopolise a CPU. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=391s), 00:06:31) (Systems Performance 2e, ch. 14 Ftrace, 14.9)

The talk limits its timerlat run to five seconds; hwlat-style tracers, by contrast, can be intrusive and peg a core. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes))

```sh
# group 2
rtla timerlat top -d 5
rtla osnoise top -d 10
```

```sh
# group 3
cd /sys/kernel/tracing
echo hwlat > current_tracer
timeout 10 cat trace_pipe
# rollback:
echo nop > current_tracer
```

### 4.9 Boot-time tracing
- Tracing before userspace starts helps with device driver initialisation problems; on Linux, enable Ftrace on the kernel command line (the 2020 book dates early-boot tracing to 5.6). ([Solving Problems with DTrace on Any Platform](https://www.youtube.com/watch?v=7mjG3UXCZxQ&t=3526s), 00:58:46) (Systems Performance 2e, ch. 3 Operating Systems, 3.4.1)
- Boot-time tracing buffers events in the kernel; read them once userspace is up, or from a crash dump. ([Solving Problems with DTrace on Any Platform](https://www.youtube.com/watch?v=7mjG3UXCZxQ&t=3526s), 00:58:46)

## 5. perf-tools canned tools (no-BPF fallback)

These are unsupported shell and awk hacks that may need per-kernel edits; each has `-h`, a man page with an OVERHEAD section, and an examples file. ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y&t=1846s), 00:30:46) (Systems Performance 2e, ch. 14 Ftrace, 14.13) ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY))

| Tool | Shows | Caveat | BPF replacement |
|---|---|---|---|
| iosnoop | COMM, PID, TYPE (rwbs), DEV, BLOCK, BYTES, LATms per block I/O; `-Q` includes queue time | The man page puts the live-mode ceiling near 10k IOPS (about one CPU consumed), while the 2014 blog estimates an upper bound of about 15k IOPS; buffered mode overflows near 50k events, about the rate where user-level processing of Ftrace output can fall behind ([brendangregg/perf-tools](https://github.com/brendangregg/perf-tools), man/man8/iosnoop.8) ([iosnoop For Linux](https://www.brendangregg.com/blog/2014-07-16/iosnoop-for-linux.html)) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=2637s), 00:43:57) | |
| iolatency | Per-interval block I/O latency histogram | Aggregates in user space and lags above about 50k IOPS ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=2637s), 00:43:57) | |
| opensnoop | COMM, PID, FD, FILE, with FD -1 for failures; `-x` for failures only | Depends on tracing the getname() return value, a brittle hack that varies with the kernel version ([opensnoop For Linux](https://www.brendangregg.com/blog/2014-07-25/opensnoop-for-linux.html)) | |
| execsnoop | PID, PPID, ARGS, including short-lived processes | Dynamically traces stub_execve() or do_execve() and reads argv by treating the `%si` register as an array of strings; skip its first two output lines ([execsnoop For Linux: See Short-Lived Processes](https://www.brendangregg.com/blog/2014-07-28/execsnoop-for-linux.html)) On kernel 6.8 it fails, because do_execve cannot be kprobed there. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) | execsnoop (BCC) (not from Gregg's material: a note on later Linux changes, still to be confirmed) |
| tcpretrans | Retransmits with endpoints and state; with `-s`, timer stacks mean RTO, ACK stacks mean fast retransmit | IPv4 only; samples `/proc/net/tcp` about once a second and can miss short sessions ([Linux ftrace TCP Retransmit Tracing](https://www.brendangregg.com/blog/2014-09-06/linux-ftrace-tcp-retransmit-tracing.html)) The IPv4 and `/proc/net/tcp` design is confirmed from the script comments (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8); the behaviour was not observed (not from Gregg's material: a note on later Linux changes, still to be confirmed) | tcpretrans (BCC) (not from Gregg's material: a note on later Linux changes, still to be confirmed) |
| cachestat | Per-second page cache HITS, MISSES, DIRTIES, RATIO at about 2% overhead | Hooks internals that change across kernels (folios); validate on a known workload ([Linux Page Cache Hit Ratio](https://www.brendangregg.com/blog/2014-12-31/linux-page-cache-hit-ratio.html)) ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html)) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=9U4jFpsEyYE&t=1499s), 00:24:59) | cachestat (BCC) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c)) |
| killsnoop, bitesize, syscount | Signals, I/O size histogram, syscall counts | bitesize and syscount use perf rather than Ftrace; only killsnoop uses Ftrace (Systems Performance 2e, ch. 14 Ftrace, 14.13) ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y)) | bitehist for I/O size histograms, among many BCC tools ([Linux 4.x Tracing Tools: Using BPF Superpowers (youtube talk)](https://www.youtube.com/watch?v=UmOU3I36T2U&t=2370s), 00:39:30) |

- On newer kernels without BPF, enabling the `tcp/tcp_retransmit_skb` tracepoint directly replaces the kprobe-based tcpretrans. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

These scripts pipe every event into awk: moderate overhead at disk I/O rates, and Gregg saw at worst about a 5x slowdown of the target. ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y&t=1846s), 00:30:46) ([USENIX/LISA 2014 New Tools and Old Secrets (perf-tools)](https://www.brendangregg.com/blog/2015-03-17/usenix-lisa-2014-linux-ftrace-perf-tools.html))

```sh
# group 2
iosnoop -Q -ts 10
iosnoop -p PID 10
timeout -s INT 10 iolatency 1
timeout 10 opensnoop-bpfcc -x
timeout 10 opensnoop-bpfcc -n NAME
timeout 10 execsnoop-bpfcc -t
timeout -s INT 10 tcpretrans -s
timeout 10 cachestat-bpfcc 1
```

Comparing iosnoop runs with and without `-Q` separates OS queue time from device time. ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg)) ([iosnoop For Linux](https://www.brendangregg.com/blog/2014-07-16/iosnoop-for-linux.html))

## 6. Front ends: trace-cmd, KernelShark, perf ftrace
- trace-cmd writes a binary `trace.dat` cheaply, restores tracer state itself, and can send to a remote listener with `-N`. (Systems Performance 2e, ch. 14 Ftrace, 14.11)
- Record options: `-p` tracer, `-e` event, `-f` filter, `-R` trigger, `-l` function filter, `-g` graph root, `-n` exclude, `-F` command, `-P` PID, `-T` stacks, `-b` buffer. (Systems Performance 2e, ch. 14 Ftrace, 14.11)
- trace-cmd only uses kprobes and uprobes that are already defined under `events/`. (Systems Performance 2e, ch. 14 Ftrace, 14.11)
- KernelShark renders `trace.dat` as per-CPU task timelines; use it on wakeup chains after recording `sched:*`. (Systems Performance 2e, ch. 14 Ftrace, 14.11.5) ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y))
- `perf ftrace trace -T` (function) and `perf ftrace trace -G` (function_graph) print to stdout without perf.data; current perf ftrace takes a `trace`, `latency` or `profile` subcommand. (Systems Performance 2e, ch. 14 Ftrace, 14.12) ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-ftrace.txt)

trace-cmd overhead is low for block events (typically under 10,000/s) but can be high for scheduler events (often over 100,000/s) and for function tracing of busy globs; keep runs to seconds. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5)

```sh
# group 2
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
trace-cmd list -t
trace-cmd list -e syscalls:
trace-cmd record -o $D/trace.dat -p function -l 'tcp_*' sleep 10
timeout -s INT 10 trace-cmd record -o $D/trace.dat -p function -l 'vfs_*' -P PID
trace-cmd record -o $D/trace.dat -e block_rq_issue -T sleep 10
trace-cmd record -o $D/trace.dat -e 'sched:*' sleep 5
trace-cmd report -i $D/trace.dat
perf ftrace trace -T do_nanosleep -a sleep 10
rm -r "$D"
```

After `perf ftrace` or `trace-cmd record`, tracing can stay off and `set_event_pid` stay set, hiding later events; reset with `echo 1 > /sys/kernel/tracing/tracing_on`, `echo nop > /sys/kernel/tracing/current_tracer` and `echo > /sys/kernel/tracing/set_event_pid`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

## 7. Interpreting results

| Observation | Meaning | Next step |
|---|---|---|
| Block I/O under kworker, flush, jbd2 or `wb_workfn` stacks | Async writeback or journaling, not synchronous app I/O | Follow stacks to the source path, such as ext4 writepages ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html)) ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y&t=260s), 00:04:20) |
| COMM/PID at block issue or retransmit does not match the suspect | Shows whatever was on-CPU (interrupt, queue kick, writeback), not the owner | Use `-Q` or stacks to attribute ([iosnoop For Linux](https://www.brendangregg.com/blog/2014-07-16/iosnoop-for-linux.html)) ([Linux ftrace TCP Retransmit Tracing](https://www.brendangregg.com/blog/2014-09-06/linux-ftrace-tcp-retransmit-tracing.html)) |
| Bimodal latency, a large 0-1 ms mode plus a larger 16-32 ms mode, with a smaller 8-16 ms bucket | Rotating disks with some queueing, normal under high load | Look for writes clustered just before slow reads ([Sudden Disk Utilization](https://www.brendangregg.com/blog/2016-09-03/sudden-disk-busy.html)) ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y&t=2048s), 00:34:08) |
| Heavy RM (metadata read) I/O | stat or path-lookup walks, for example a disk-usage monitor | Confirm the culprit with stacks ([Sudden Disk Utilization](https://www.brendangregg.com/blog/2016-09-03/sudden-disk-busy.html)) ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=2968s), 00:49:28) |
| cachestat ratio drops with many misses | Working set has outgrown the page cache | Rerun with a smaller input and expect close to 100% hits ([Analyzing a High Rate of Paging](https://www.brendangregg.com/blog/2021-08-30/high-rate-of-paging.html)) |
| Hist `ret` near 18446744073709551605 | Negative errno printed as unsigned | Add `if ret >= 0` before summing bytes ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html)) |
| DEV column shows numbers such as 202,144 or 202,0 | Devices are printed as major,minor, not names | Identify the device before concluding ([Sudden Disk Utilization](https://www.brendangregg.com/blog/2016-09-03/sudden-disk-busy.html)) |
| Output never stops over SSH | The tracer is catching its own terminal output | Write to a file or exclude your sshd PID ([USENIX/LISA 2014 New Tools and Old Secrets (perf-tools)](https://www.brendangregg.com/blog/2015-03-17/usenix-lisa-2014-linux-ftrace-perf-tools.html)) |
| Garbage output after a kernel upgrade | Renamed kprobe targets, struct offsets or registers | Switch to tracepoints or rewrite for this kernel ([The DTraceToolkit Project Has Ended](https://www.brendangregg.com/blog/2015-05-15/dtracetoolkit-has-ended.html)) |
| Known-workload totals come up short | A code path was probably not instrumented | Debug the tracing to find out why ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=1755s), 00:29:15) |
| Target crashes or spins after a uprobe | Old kernel or misaligned raw address | Remove the probe; very old kernels may need a reboot ([Linux uprobe: User-Level Dynamic Tracing](https://www.brendangregg.com/blog/2015-06-28/linux-ftrace-uprobe.html)) |
| cap_capable stacks via `security_vm_enough_memory_mm` | Memory heuristic, not real privilege use | Filter on `audit != 0` ([Linux bcc Tracing Security Capabilities](https://www.brendangregg.com/blog/2016-10-01/linux-bcc-security-capabilities.html)) |

- To see the live I/O scheduler, read the queue scheduler file first; on blk-mq (5.0+) count `dd_*`, `bfq_*` or `kyber_*` to prove activity. (not from Gregg's material: a note on later Linux changes, still to be confirmed) With `none`, counts can be near zero but not strictly zero. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

```sh
# group 1
cat /sys/block/DEV/queue/scheduler
cat /proc/partitions
grep -E 'do_sys_open|__x64_sys_openat' /proc/kallsyms
```

- When an AI interprets raw Ftrace output, ask explicitly whether each finding matters, how much, and what to run next. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1151s), 00:19:11) ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=391s), 00:06:31)

## 8. Overhead budget
- Overhead is about per-event cost times event rate; get the rate from funccount before any per-event tracing. ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2685s), 00:44:45) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=3089s), 00:51:29) ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y&t=2402s), 00:40:02)
- For in-kernel counts and summaries: under about 10k events/s is negligible, over about 100k/s is measurable, and near 1M/s hurts even with BPF. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=2199s), 00:36:39) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=2331s), 00:38:51)
- For per-event text sent to user space, keep under about 1,000 events/s. (Systems Performance 2e, ch. 14 Ftrace, 14.4) ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2685s), 00:44:45)
- Measured costs: enabled tracepoint about 96 ns, hist-trigger event about 0.25 us, kprobe about 76 ns, uprobe about 1.3 us. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.6) ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html))
- Ftrace counting is the cheapest way to get syscall rates on a busy host; strace is the costliest. ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html))
- Reduce overhead by filtering in kernel, filtering by PID, using buffered `-d` mode, bounding duration, and aggregating instead of streaming. ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y)) ([Linux uprobe: User-Level Dynamic Tracing](https://www.brendangregg.com/blog/2015-06-28/linux-ftrace-uprobe.html)) ([USENIX/LISA 2014 New Tools and Old Secrets (perf-tools)](https://www.brendangregg.com/blog/2015-03-17/usenix-lisa-2014-linux-ftrace-perf-tools.html))
- Globs matching thousands of hot functions attach slowly and cost more; try broad patterns on a test host first. ([Brendan Gregg on DTrace Part 3](https://www.youtube.com/watch?v=BEJHIugTq0A&t=542s), 00:09:02) ([DTrace BoF at LISA10](https://www.youtube.com/watch?v=zdDwYxdZM9M&t=1636s), 00:27:16)
- For plain counting on the network path, wildcard bpftrace kprobes like `k:tcp_*` cost far more than Ftrace funccount. (Systems Performance 2e, ch. 10 Network, 10.6.12)
- Idle hooks are almost free because each `__fentry__` call site stays patched to a NOP until tracing starts. ([Two kernel mysteries and the most technical talk I've ever seen](https://www.brendangregg.com/blog/2019-10-15/kernelrecipes-kernel-ftrace-internals.html)) ([BPF Internals (eBPF)](https://www.youtube.com/watch?v=_5Z2AU7QTH4&t=1761s), 00:29:21)

## 9. Cleanup and concurrency
1. Before starting, confirm `current_tracer` is `nop` with no unknown probes; use `instances/` for a private buffer or perf_event_open-based tools. (Systems Performance 2e, ch. 14 Ftrace, 14.2) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5)
2. Save `trace` first: switching to `nop` or writing an empty line to `trace` both clear the buffer. (Systems Performance 2e, ch. 14 Ftrace, 14.4)
3. `trace_pipe` consumes as it reads, so concurrent readers split the stream; `bpf_trace_printk()` writes to the same buffer, so tag your messages. (BPF Performance Tools, appendix D C BPF) (BPF Performance Tools, ch. 4 BCC, 4.12.1)
4. When done, restore `nop`, clear filters, disable events, delete kprobes and uprobes, and remove hist triggers in reverse order. (Systems Performance 2e, ch. 14 Ftrace, 14.4-14.10.7) ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html))
5. If overhead remains after tracing, look for agent-owned leftovers in `kprobe_events`, `kprobe_profile` and `uprobe_profile`. (Systems Performance 2e, ch. 14 Ftrace, 14.6) ([Linux uprobe: User-Level Dynamic Tracing](https://www.brendangregg.com/blog/2015-06-28/linux-ftrace-uprobe.html))
6. Reset tools (`reset-ftrace` from perf-tools, `reset-trace.sh` from the BPF book, which removes all enabled Ftrace events; current bcc reset-trace needs `-F` to reset facilities bcc does not use) erase Ftrace state, including other sessions' event sources; use them only when nobody else is tracing. (BPF Performance Tools, ch. 4 BCC, 4.12.7) ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y)) ([iovisor/bcc](https://github.com/iovisor/bcc), man/man8/reset-trace.8)

```sh
# group 1
cat /sys/kernel/tracing/current_tracer
cat /sys/kernel/tracing/set_ftrace_filter
cat /sys/kernel/tracing/kprobe_events
cat /sys/kernel/tracing/uprobe_events
cat /sys/kernel/tracing/kprobe_profile
cat /sys/kernel/tracing/uprobe_profile
```

```sh
# group 3
# wipes ALL tracing state; no rollback, re-create any sessions you still need
reset-ftrace
```

## 10. Traps
- Never stream every event from a hot function or tracepoint before measuring its rate. ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y)) (Systems Performance 2e, ch. 14 Ftrace, 14.4)
- Kernel names drift: `do_sys_open` to `do_sys_openat2` (5.6), syscalls to `__x64_sys_*` (4.17), folio changes broke cachestat; check `available_filter_functions` before reusing one-liners. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=3540s), 00:59:00) ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ))
- Register arguments depend on architecture and calling convention; distrust them off x86_64 and use `$argN` on 4.20+. ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g&t=123s), 00:02:03) (Systems Performance 2e, ch. 14 Ftrace, 14.6)
- Argument numbering varies: bcc trace starts at 1 (arg3, arg4), while the Ftrace kprobe tool uses x86_64 registers such as %dx and %cx. ([Linux bcc Tracing Security Capabilities](https://www.brendangregg.com/blog/2016-10-01/linux-bcc-security-capabilities.html))
- Tracers have bugs; when output looks off, cross-check Ftrace against a BPF tool on a known workload. (Systems Performance 2e, ch. 14 Ftrace, 14.13.6) ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html))
- Trace an error to its origin before blaming the tracer; in one mass-probe demo the allocation error likely came from the terminal. ([Brendan Gregg on DTrace Part 3](https://www.youtube.com/watch?v=BEJHIugTq0A&t=556s), 00:09:16)
- Maintain a small tested kit of under about 20 tools and treat other scripts as ideas needing repair. ([The DTraceToolkit Project Has Ended](https://www.brendangregg.com/blog/2015-05-15/dtracetoolkit-has-ended.html))
- On 2014-era kernels dynamic tracing could hang or panic the system; try it on a non-production host first (check on current kernels). ([Linux ftrace Function Counting](https://www.brendangregg.com/blog/2014-07-13/linux-ftrace-function-counting.html)) ([Linux Page Cache Hit Ratio](https://www.brendangregg.com/blog/2014-12-31/linux-page-cache-hit-ratio.html))

## Conflicts and changes
- Hist trigger version: a 2018 slide says 4.17 ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo)); this file uses 4.7, from the 2016 blog ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html)).
- "Ftrace cannot yet do custom in-kernel aggregations" is stated in a 2014 post ([ftrace: The Hidden Light Switch](https://www.brendangregg.com/blog/2014-08-30/ftrace-the-hidden-light-switch.html)); 2014-2016 sources also still show funccount counting in kernel through the function profiler ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y)); this file follows the newer hist-trigger view of the 2016 blog and the 2020 book ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html)) (Systems Performance 2e, ch. 14 Ftrace, 14.10).
- tracefs path: this file uses `/sys/kernel/tracing`, with the debugfs path as fallback, although the books (2019, 2020) show `/sys/kernel/debug/tracing` in examples (Systems Performance 2e, ch. 14 Ftrace, 14.2) (BPF Performance Tools, ch. 14 Kernel, 14.3.1) and so do a 2024 blog and other sources ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)) ([BPF Observability](https://www.brendangregg.com/Slides/NetConf_BPF_observability.pdf)).
- Leftover kprobe auto-cleanup: BPF book ch. 4 (2019) says 4.17 (BPF Performance Tools, ch. 4 BCC, 4.12.7); appendix D (2019) says 5.2 (BPF Performance Tools, appendix D C BPF). Unresolved here, so this file has you inspect `kprobe_events` by hand (Systems Performance 2e, ch. 14 Ftrace, 14.6).
- Ftrace counting vs BPF kprobes: 2019 books and 2016-2019 blogs prefer Ftrace funccount (BPF Performance Tools, ch. 2 Technology Background, 2.7) (BPF Performance Tools, ch. 5 bpftrace, 5.2.4) ([Two kernel mysteries and the most technical talk I've ever seen](https://www.brendangregg.com/blog/2019-10-15/kernelrecipes-kernel-ftrace-internals.html)); this file keeps that view, but newer probe types such as fprobe postdate the 2020 book, so check on current kernels (Systems Performance 2e, ch. 14 Ftrace, 14.13.6).
- Overhead thresholds: a 2017 talk calls under 1,000/s negligible, 100k-1M/s measurable and 10M/s harmful ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2685s), 00:44:45); the 2020 book and 2014/2016 talks use 10k/s negligible, 100k/s measurable (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=2331s), 00:38:51) ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c&t=2199s), 00:36:39). This file uses 10k/100k for in-kernel summaries and 1,000/s for per-event output (Systems Performance 2e, ch. 14 Ftrace, 14.4).
- Wide globs: the 2019 blog found `funccount '*'` harmless on a laptop ([Two kernel mysteries and the most technical talk I've ever seen](https://www.brendangregg.com/blog/2019-10-15/kernelrecipes-kernel-ftrace-internals.html)); undated talks warn wide globs are slow and costly, so this file uses narrow globs ([Brendan Gregg on DTrace Part 3](https://www.youtube.com/watch?v=BEJHIugTq0A&t=542s), 00:09:02).
- trace-cmd role: 2015 talks call it a specialist tool ([Brendan Gregg - Linux Profiling at Netflix - SCALE 13x](https://www.youtube.com/watch?v=TnrXR6rYtQk&t=3581s), 00:59:41); this file follows the 2024 blog, which puts it in the preinstalled crisis kit ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)).
- perf-tools uprobe: the 2015 blog calls it a demo and points elsewhere for real work ([Linux uprobe: User-Level Dynamic Tracing](https://www.brendangregg.com/blog/2015-06-28/linux-ftrace-uprobe.html)); the 2020 book advises against raw `uprobe_events` and recommends a higher-level tracer such as BCC or bpftrace. This file orders BCC, bpftrace or perf first, then the script, then raw offsets (Systems Performance 2e, ch. 14 Ftrace, 14.7).
- hwlat: the 2020 book says avoid casual use (Systems Performance 2e, ch. 14 Ftrace, 14.9); this file follows the stricter newer talk, which limits it to maintenance windows ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=391s), 00:06:31).
- I/O scheduler check: the 2014 blog counts scheduler functions ([ftrace: The Hidden Light Switch](https://www.brendangregg.com/blog/2014-08-30/ftrace-the-hidden-light-switch.html)); on blk-mq kernels the scheduler file is read first. This file reads the file, then counts to prove activity (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8).
- Reset tool name: `reset-ftrace` from perf-tools (2014) and `reset-trace` from the BPF book (2019) have the same effect; both are listed ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y)) (BPF Performance Tools, ch. 4 BCC, 4.12.7).
- Kernel renames after older sources: `do_sys_open` became `do_sys_openat2` in 5.6 and `SyS_*` became `__x64_sys_*` in 4.17; this file uses the new names (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html)).
- Call-flow tracing in perf: the 2015 blog says perf cannot walk kernel call flow ([Choosing a Linux Tracer (2015)](https://www.brendangregg.com/blog/2015-07-08/choosing-a-linux-tracer.html)); the 2020 book documents `perf ftrace -G`, a thin wrapper over function_graph. This file lists perf ftrace as an Ftrace front end, not a perf-native capability (Systems Performance 2e, ch. 14 Ftrace, 14.12).
- perf ftrace subcommand: the reference ran `perf ftrace -G ...` and `perf ftrace -T ...` with no subcommand, and called `latency` and `profile` newer additions to check (Systems Performance 2e, ch. 14 Ftrace, 14.12). The current perf-ftrace synopsis takes a `trace`, `latency` or `profile` subcommand, so the table in section 1, the commands in sections 4.4 and 6 and the section 6 bullet now use `perf ftrace trace -G` / `perf ftrace trace -T` ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-ftrace.txt). The commands stay group 2.
- iosnoop live-mode limit: the reference said live mode tops out near 15k IOPS ([iosnoop For Linux](https://www.brendangregg.com/blog/2014-07-16/iosnoop-for-linux.html)). The current perf-tools iosnoop man page gives about 10,000 IOPS for unbuffered mode, at which point iosnoop uses one CPU; the table now says 10k ([brendangregg/perf-tools](https://github.com/brendangregg/perf-tools), man/man8/iosnoop.8).
- reset-trace scope: the reference said `reset-trace` erases all Ftrace state, like `reset-ftrace` (BPF Performance Tools, ch. 4 BCC, 4.12.7). The current bcc reset-trace man page says only `-F` resets facilities not used by bcc, including ftrace. Section 9 now names `reset-trace -F` for a full reset ([iovisor/bcc](https://github.com/iovisor/bcc), man/man8/reset-trace.8).
