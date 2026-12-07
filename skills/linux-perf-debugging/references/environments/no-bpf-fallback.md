# Investigating without BPF: counters, perf and Ftrace fallbacks

## When to load this file
Load this file when BCC, bpftrace or libbpf-tools are missing or will not load. Common causes are an old kernel, no BTF and no headers, no LLVM, no root or CAP_BPF, kernel lockdown, a minimal image, or a host too sick to install packages. Also load it when you need a BPF-free substitute for a specific tool (profile, offcputime, runqlat, execsnoop, biolatency, funccount, tcpretrans), or when a BPF tool shows nothing and you want an independent cross-check.

## 1. First: find out what is missing

Check each prerequisite before choosing a fallback.

```sh
# group 1
uname -r
ls -l /sys/kernel/btf/vmlinux
grep -E 'CONFIG_(BPF|BPF_SYSCALL|BPF_JIT|HAVE_EBPF_JIT|BPF_EVENTS|DEBUG_INFO_BTF|FTRACE|FUNCTION_PROFILER|HIST_TRIGGERS|KPROBE_EVENTS|UPROBE_EVENTS|SCHEDSTATS|TASK_DELAY_ACCT)=' /boot/config-KVER
ls /sys/kernel/tracing
cat /sys/kernel/tracing/current_tracer
cat /sys/kernel/tracing/available_tracers
cat /proc/sys/kernel/unprivileged_bpf_disabled
cat /sys/kernel/security/lockdown
```

| Missing piece | Symptom | Use instead |
|---|---|---|
| Kernel before 4.9, or CONFIG_BPF, BPF_SYSCALL, BPF_JIT, HAVE_EBPF_JIT or BPF_EVENTS unset | Major BPF components bpftrace uses arrived between 4.1 and 4.9; 4.9 or newer is recommended | perf, Ftrace and perf-tools (sections 5 and 6) (BPF Performance Tools, ch. 5 bpftrace, 5.3.1) |
| Partial 4.x BPF: kprobes 4.1, uprobes 4.3, stacks 4.6, tracepoints 4.7, sampling and PMCs 4.9 | `profile` and stack-based tools fail | `perf record -g` for stacks, `perf record -F` for profiles ([BPF Tools](https://www.brendangregg.com/Slides/IOVisor2017_bpftools.pdf)) ([Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=oc9000dM9-k&t=634s), 00:10:34) ([Linux BPF/bcc Road Ahead, March 2016](https://www.brendangregg.com/blog/2016-03-28/linux-bpf-bcc-road-ahead-2016.html)) |
| No BTF | CO-RE libbpf-tools and BTF-aware bpftrace will not load | BCC Python if headers and LLVM are present, otherwise non-BPF tools ([BPF binaries: BTF, CO-RE, and the future of BPF perf tools](https://www.brendangregg.com/blog/2020-11-04/bpf-co-re-btf-libbpf.html)) ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html)) |
| LLVM/Clang only | BCC cannot compile | `ply`, which cannot walk structs or include headers (BPF Performance Tools, ch. 5 bpftrace, 5.15.3) |
| BTF present, no disk space for the BCC stack | - | Copy in stripped libbpf-tools (about 150-230 KB each) or a bpftrace binary ([BPF binaries: BTF, CO-RE, and the future of BPF perf tools](https://www.brendangregg.com/blog/2020-11-04/bpf-co-re-btf-libbpf.html)) |
| Not root, and no CAP_BPF plus CAP_PERFMON (5.8+) | Permission errors | Counters, /proc, sar ([Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=oc9000dM9-k&t=2041s), 00:34:01) (BPF Performance Tools, ch. 5 bpftrace, 5.7.1) |
| Secure Boot lockdown | tracefs or kprobes restricted | Counters and perf sampling; verify on the running kernel (not from Gregg's material: a note on later Linux changes, still to be confirmed) |
| Ftrace build options | Mounting tracefs fails | perf only (Systems Performance 2e, ch. 14 Ftrace, 14.2) |
| PMU (common in VMs) | `perf stat` prints "not supported" | Software events, `cpu-clock` sampling, MSR tools such as showboost ([eBPF: Unlocking the Kernel](https://www.youtube.com/watch?v=Wb_vD3XZYOA&t=607s), 00:10:07) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k)) |
| Packages | Commands not found | /proc, raw tracefs, or a statically built perf (`LDFLAGS=-static`) copied in ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)) ([Linux perf Examples](https://www.brendangregg.com/perf.html)) |

- Before 4.6, bcc funccount could hang the kernel. Before 4.8, a memcg bug broke uprobe allocations (some 4.4 kernels got the fix). Use perf-tools on such kernels. ([DTrace for Linux 2016](https://www.brendangregg.com/blog/2016-10-27/dtrace-for-linux-2016.html))
- A BCC tool that cannot find its function after an upgrade means it was renamed or removed. Switch to a tracepoint version or fix the probe. ([Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=oc9000dM9-k&t=1699s), 00:28:19)
- Do not repair the package manager on the sick host or weaken security controls. Work from another host or image, or use /proc and tracefs, and record the gap as a readiness fix. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))
- `perf` (and turbostat) comes from the `linux-tools-KVER` package matching the running kernel, `linux-tools-$(uname -r)`. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))
- Legacy (SystemTap, dtrace4linux, ktap, early DTrace ports): dtrace4linux is a prototype that can panic or freeze kernels, and SystemTap panicked, froze and started slowly for one speaker. The dtrace4linux and Oracle Linux DTrace ports lack momentum, and perf-tools (ftrace/perf_events) cover older kernels, so use perf-tools there. Where SystemTap is already standard, use its stapbpf backend. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM)) ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html)) ([DTrace Tools](https://www.brendangregg.com/dtrace.html)) (Systems Performance 2e, ch. 4 Observability Tools, 4.5)

## 2. Escalation ladder: cheapest first

| Step | Tools | Cost | Go deeper when |
|---|---|---|---|
| 1. Counters | vmstat, mpstat, pidstat, iostat, sar, nstat, ss, /proc, PSI | Close to zero; the kernel keeps these anyway (Systems Performance 2e, ch. 4 Observability Tools, 4.2.1) ([Brendan Gregg on DTrace Part 2](https://www.youtube.com/watch?v=4in4DpL4XFY&t=395s), 00:06:35) | They show where, not why |
| 2. Timed sampling | `perf record -F 99 -a -g` | You set the rate, so the cost is predictable (Systems Performance 2e, ch. 4 Observability Tools, 4.2.2) (Systems Performance 2e, ch. 13 perf, 13.9.2) | Time is not on-CPU |
| 3. Event counts | `perf stat -e`, perf-tools `funccount` | Kept in the kernel, no data file written ([Linux perf Examples](https://www.brendangregg.com/perf.html)) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=1245s), 00:20:45) | You need to know which event and its rate |
| 4. Event tracing | perf and Ftrace tracepoints, perf-tools, hist triggers | Scales with event rate; tracepoints preferred (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5) (Systems Performance 2e, ch. 13 perf, 13.8) | No tracepoint fits |
| 5. Dynamic probes | `perf probe`, `kprobe_events`, perf-tools `kprobe`/`uprobe` | Scales with call rate times the work done per event ([Linux perf Examples](https://www.brendangregg.com/perf.html)) | - |
| 6. ptrace, debuggers | strace, ltrace, gdb | Can slow the target over 100x; last resort (Systems Performance 2e, ch. 4 Observability Tools, 4.3.10) ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html)) | - |

- Among built-in tracers, try Ftrace for counts, graphs, tracepoints and kprobes, then perf for sampling. BPF is only needed for programmable logic. ([Give me 15 minutes and I'll change your view of Linux tracing](https://www.brendangregg.com/blog/2016-12-27/linux-tracing-in-15-minutes.html)) ([Choosing a Linux Tracer (2015)](https://www.brendangregg.com/blog/2015-07-08/choosing-a-linux-tracer.html))
- Do not stall on choosing a tool. Gregg often fixed issues with Ftrace simply because BCC was absent. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=639s), 00:10:39) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1358s), 00:22:38)
- If you have only minutes on a host, save a fixed set of tool outputs to files and study them later. ([DTrace workshop](https://www.brendangregg.com/Slides/CS2006_dtrace_workshop_slides.pdf))
- With no tracing at all, reason from indirect metrics. Apply a known load, use queueing theory and time-series plots, and read the source. ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=440s), 00:07:20)

## 3. Counters: the first minutes

```sh
# group 1
uptime
dmesg -T
vmstat 1 5
mpstat -P ALL 1 5
pidstat 1 5
pidstat -d 1 5
pidstat -w 1 5
pidstat -r 1 5
iostat -xz 1 5
free -mw
sar -n DEV,EDEV 1 5
sar -n TCP,ETCP 1 5
cat /proc/pressure/cpu /proc/pressure/memory /proc/pressure/io
top -b -n 1
```

- The 60-second checklist needs no BPF: uptime, dmesg, vmstat, mpstat, pidstat, iostat, free, `sar -n DEV`, `sar -n TCP,ETCP`, top. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3) ([Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=oc9000dM9-k&t=1872s), 00:31:12) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA))
- Look at dmesg early, because an oops can kill a single process while the host stays up. ([Solaris to Linux Migration 2017](https://www.brendangregg.com/blog/2017-09-05/solaris-to-linux-2017.html))
- Skip the first vmstat and iostat line, which averages everything since boot. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=912s), 00:15:12)
- top rereads /proc/PID/stat for every process on each refresh. With thousands of processes, top or a scraping agent can lead the CPU list. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.1) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=603s), 00:10:03)
- PSI in `/proc/pressure/*` reports saturation with no tracing at all. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) It arrived in 4.20. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Many stats pair a cumulative count with a cumulative time. Read both twice: count delta over interval is the rate, and time delta over count delta is mean latency. (Systems Performance 2e, ch. 4 Observability Tools, 4.2.1)
- When scripting two snapshots, measure the real interval with a monotonic clock instead of trusting the sleep length, since the window also includes the time spent reading files (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- `/proc/diskstats` is cumulative as well. Its deltas show that a disk is busy, not the reason. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))

### Per-process state from /proc

```sh
# group 1
cat /proc/PID/status
cat /proc/PID/sched
cat /proc/PID/schedstat
cat /proc/PID/stack
cat /proc/PID/wchan
cat /proc/PID/io
cat /proc/PID/cgroup
cat /proc/PID/smaps_rollup
ls -l /proc/PID/fd
ps -eLo pid,tid,stat,wchan:32,comm
ps -eo pid,ppid,etime,time,pcpu,rss,args --sort=-pcpu
grep processes /proc/stat
```

- `sched` and `schedstat` hold CPU runtime, latency and time slices. `fd/` (see also `fdinfo/`) maps descriptors to files, and `cgroup` shows membership; `stack`, `wchan` and `io` are also listed. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.1)
- Field 2 of `/proc/PID/schedstat` (or `task/TID/schedstat`) is cumulative run-queue wait in ns. Read it twice and subtract. ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E)) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html))
- `schedstat` requires CONFIG_SCHEDSTATS. When ps cannot run, shell built-ins can still read /proc. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.1)
- Reading /proc text is cheap; Gregg never saw such readers appear in CPU flame graphs. ([Solaris to Linux Migration 2017](https://www.brendangregg.com/blog/2017-09-05/solaris-to-linux-2017.html))
- Tick-based CPU accounting samples per tick (4 ms at HZ=250), so short bursts and IRQ time are imprecise. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.1)
- `ps` misses processes shorter than its interval. A high `processes` or proc/s rate without a visible CPU hog is the hint. ([Colony Graphs: Process Execution](https://www.brendangregg.com/ColonyGraphs/execution.html)) ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/dtracevstruss.html))

### Delay accounting: runqlat without BPF

```sh
# group 3
sysctl -w kernel.task_delayacct=1
# rollback: sysctl -w kernel.task_delayacct=0
```

```sh
# group 2
# overhead: negligible; one taskstats query over netlink
getdelays -dp PID
```

- Delay accounting (`getdelays` from the kernel's tools/accounting, `pidstat -d` iodelay, `iotop`) reports per-task waits. High CPU delay means run-queue latency. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.3) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2204s), 00:36:44)
- High IO delay means waiting on disk. SWAP or RECLAIM delay points to memory pressure. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.3)
- On kernel 6.8 `kernel.task_delayacct` is 0 by default, and the sysctl toggles it. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) It has been off by default since roughly 5.14, and without it iodelay and iotop show zeros. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

## 4. sar: history that tracing cannot recover

```sh
# group 1
sar -u ALL -P ALL 1 5
sar -q 1 5
sar -w 1 5
sar -B 1 5
sar -W 1 5
sar -r 1 5
sar -d -p 1 5
sar -v 1 5
sar -n SOCK,TCP,ETCP,DEV,EDEV 1 5
sar -f /var/log/sysstat/saDD -s 02:00:00 -e 04:00:00
```

- sar is often the only record of the overnight event. Archives are `/var/log/sysstat/saDD` (Debian/Ubuntu) or `/var/log/sa/saDD`; `-s`/`-e` set the window. (Systems Performance 2e, appendix B sar Summary) (Systems Performance 2e, ch. 4 Observability Tools, 4.4.2)
- A missing saDD file means collection was never on. Use live mode now and enable collection for next time. (Systems Performance 2e, ch. 4 Observability Tools, 4.4.2)

| sar reading | Meaning |
|---|---|
| Nonzero pgscand/s with low %vmeff | Direct reclaim (Systems Performance 2e, appendix B sar Summary) |
| Steady pswpin/s or pswpout/s | Memory saturation (Systems Performance 2e, appendix B sar Summary) |
| High proc/s | Short-lived process churn (Systems Performance 2e, appendix B sar Summary) |
| Rising retrans/s, atmptf/s or orsts/s | Loss or failed connects (Systems Performance 2e, appendix B sar Summary) |

- Legacy (older sysstat): the avgrq-sz and svctm columns; current sysstat shows areq-sz and has no svctm, so check the local man page. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- `sadf -j`, `-d` and `-g` export JSON, CSV and SVG. (Systems Performance 2e, ch. 4 Observability Tools, 4.4.2)

```sh
# group 3
systemctl enable --now sysstat
# rollback: systemctl disable --now sysstat
```

- The book enables Ubuntu collection with `ENABLED="true"` in /etc/default/sysstat, and Gregg uses a 5-minute cron with `debian-sa1 1 1 -S ALL`. Newer distros use systemd timers. (Systems Performance 2e, ch. 4 Observability Tools, 4.4.2)

## 5. perf: the main fallback profiler and tracer

### Workflow: list, count, then record

1. Find the event with `perf list 'subsys:*'`; tracepoints are the stable choice. ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=1245s), 00:20:45) ([Linux perf Examples](https://www.brendangregg.com/perf.html))
2. Count it with `perf stat -e EVENT -a`, which is cheap and gives the rate. (Systems Performance 2e, ch. 13 perf, 13.8) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.7)
3. At a low rate, `perf record`. At a high rate, add `--filter`, narrow with `-p`, `--cgroup` or `:u`/`:k`, use `-c`/`-F`, or shorten. ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k)) ([Linux perf Examples](https://www.brendangregg.com/perf.html))
4. Read with `perf report` or `perf script`; for scripted parsing, fix fields with `-F` and keep `--header`. (Systems Performance 2e, ch. 13 perf, 13.11)

```sh
# group 2
# overhead: counting only, low; tells you whether recording is affordable
perf stat -e sched:sched_switch -a -- sleep 1
perf stat -e raw_syscalls:sys_enter -I 1000 -a -- sleep 5
perf stat -e page-faults -I 1000 -a -- sleep 5
perf stat -d -a -- sleep 5
```

```sh
# group 2
# overhead: 99 Hz per CPU, low; if /tmp is on the file system you are studying, pipe instead (-o - | perf report -i -)
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -F 99 -a -g -o $D/perf.data -- sleep 10
perf report -i $D/perf.data -n --stdio
perf script -i $D/perf.data --header -F comm,pid,tid,cpu,time,event,ip,sym,dso,trace
perf record -o $D/perf.data -F 99 -e cpu-clock --cgroup=CGROUP -a -- sleep 10
rm -r "$D"
```

- Flame graphs need only perf plus `stackcollapse-perf.pl` and `flamegraph.pl`; on 4.5+ `perf report -g folded` skips the collapse. See techniques/flame-graphs. ([Linux 4.9's Efficient BPF-based Profiler](https://www.brendangregg.com/blog/2016-10-21/linux-efficient-profiler.html)) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k))
- Use 99 or 49 Hz, not 100 Hz, so sampling does not line up with periodic work. (Systems Performance 2e, ch. 4 Observability Tools, 4.2.2) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.2)
- perf may resolve frames that BPF prints as `[unknown]`: `--call-graph dwarf` with debuginfo, or `--call-graph lbr` (16 frames Haswell, 32 Skylake). (Systems Performance 2e, ch. 13 perf, 13.9.3) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.8.1)
- Lacking a PMU, perf quietly uses hrtimer `cpu-clock` (see `dmesg` or `perf record -v`), which cannot see IRQ-disabled code. (BPF Performance Tools, ch. 6 CPUs, 6.2.4) (Systems Performance 2e, ch. 13 perf, 13.9.2)

### Replacing common BPF tools

| BPF tool | Fallback without BPF |
|---|---|
| profile | `perf record -F 99 -a -g` and a flame graph (Systems Performance 2e, ch. 13 perf, 13.9.2) ([Linux BPF/bcc Road Ahead, March 2016](https://www.brendangregg.com/blog/2016-03-28/linux-bpf-bcc-road-ahead-2016.html)) |
| offcputime | `sched:sched_switch` with `-g` after a rate check, or /proc stack sampling (section 7) (Systems Performance 2e, ch. 13 perf, 13.9.3) ([FreeBSD Off-CPU Flame Graphs](https://www.brendangregg.com/blog/2015-03-12/freebsd-offcpu-flame-graphs.html)) |
| runqlat | Delay accounting, schedstat field 2, or a brief `perf sched timehist` (Systems Performance 2e, ch. 4 Observability Tools, 4.3.3) |
| execsnoop | `sched:sched_process_exec` via perf, perf-tools `execsnoop`, or atop/lastcomm if accounting was on (BPF Performance Tools, ch. 6 CPUs, 6.2.5) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=541s), 00:09:01) |
| opensnoop | perf-tools `opensnoop`, or `perf probe` plus `perf record` on do_sys_open ([opensnoop For Linux](https://www.brendangregg.com/blog/2014-07-25/opensnoop-for-linux.html)) |
| biosnoop / biolatency | perf-tools `iosnoop` / `iolatency`, `blktrace`, block tracepoints ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y)) ([BPF Tools](https://www.brendangregg.com/Slides/IOVisor2017_bpftools.pdf)) |
| syscount | `perf trace -s`, or `perf stat -e 'syscalls:sys_enter_*' -p PID` ([Linux perf Examples](https://www.brendangregg.com/perf.html)) |
| funccount | perf-tools `funccount`; it uses Ftrace function profiling, which is more efficient and less constrained than the kprobe-based BCC version (BPF Performance Tools, ch. 2 Technology Background, 2.7) (Systems Performance 2e, ch. 14 Ftrace, 14.13.6) |
| funclatency | Function profiler averages, `funcslower`, `funcgraph`, synthetic events (Systems Performance 2e, ch. 14 Ftrace, 14.3) (Systems Performance 2e, ch. 14 Ftrace, 14.10.7) |
| trace / stackcount | perf-tools `kprobe -s`, or `perf probe` then `perf record -g` ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y)) |
| tcpretrans | `tcp:tcp_retransmit_skb` via perf or tracefs, or perf-tools `tcpretrans` ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html)) ([Linux ftrace TCP Retransmit Tracing](https://www.brendangregg.com/blog/2014-09-06/linux-ftrace-tcp-retransmit-tracing.html)) |
| cachestat | perf-tools `cachestat` (Systems Performance 2e, ch. 14 Ftrace, 14.13) |
| (none) | function_graph / `funcgraph` has no BCC equivalent (Systems Performance 2e, ch. 14 Ftrace, 14.13.6) |

### Event recipes

```sh
# group 2
# overhead: grows with event rate; count with perf stat first
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -e sched:sched_process_exec -a -- sleep 10
timeout -s INT 10 perf trace -s -p PID
perf trace -e openat -a -- sleep 5
perf record -e block:block_rq_issue --filter 'bytes >= 65536' -a -g -o $D/perf.data -- sleep 10
perf stat -e 'ext4:*' -a -- sleep 10
perf record -o $D/perf.data -e page-faults -a -g -- sleep 10
perf record -o $D/perf.data -e tcp:tcp_retransmit_skb -a -- sleep 10
perf record -o $D/perf.data -e skb:kfree_skb -a -- sleep 10
rm -r "$D"
```

- `perf trace` buffers in the kernel, can run system-wide and is far lighter than strace. (BPF Performance Tools, ch. 8 File Systems, 8.2.4) (Systems Performance 2e, ch. 13 perf, 13.12.1) On 6.8 `--filter` exists but only works after a `-e` tracepoint event, and `--no-syscalls` is listed. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Its `--filter` appeared in 5.5, and before 4.19 `-e` also traced every syscall unless `--no-syscalls` was added. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- On kernel 6.8 (perf 6.8.12) `perf trace -e openat` prints the filename as a raw pointer, not a string. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- If a CPU profile is dominated by kernel frames, summarize syscalls with `perf trace -s` before considering any strace run. ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/smc.html)) ([Brendan Gregg on DTrace Part 2](https://www.youtube.com/watch?v=4in4DpL4XFY&t=280s), 00:04:40)
- Recent kernels put a drop reason in `skb:kfree_skb`, readable with perf alone. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- If perf counts an event that a BPF tool reports as absent, the tool is broken; if both read zero, nothing happened. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.7)

### Dynamic probes with perf probe

```sh
# group 3
# adds probes; overhead scales with call rate while enabled
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf probe --add vfs_read
perf stat -e probe:vfs_read -a -- sleep 10
perf probe --del probe:vfs_read
perf probe -x /lib/x86_64-linux-gnu/libc.so.6 --add 'fopen filename=+0(%di):string mode=%si:u8'
perf record -o $D/perf.data -e probe_libc:fopen -a -- sleep 5
perf probe --del 'probe_libc:fopen'
# rollback for leftovers: perf probe -l, then perf probe -d 'probe:*' and perf probe -d 'probe_libc:*'
rm -r "$D"
```

- Probes stay until deleted, so always remove them. Use `-x BINARY` for uprobes and `%return` with `$retval` for returns. (Systems Performance 2e, ch. 13 perf, 13.7.1) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.7) ([Linux perf Examples](https://www.brendangregg.com/perf.html))
- Named arguments need kernel debuginfo. Run `perf probe -nv 'FUNC VAR'` on an identical host that has it and copy the register location. (Systems Performance 2e, ch. 13 perf, 13.7.1) ([opensnoop For Linux](https://www.brendangregg.com/blog/2014-07-25/opensnoop-for-linux.html))
- With debuginfo, `perf probe -L FUNC` lists probe-able lines and `perf probe -V FUNC:LINE` the variables visible there. ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=3071s), 00:51:11)
- Otherwise use the registers for your architecture's calling convention (for x86_64, the AMD64 ABI; %di holds the first argument) and `+0(...)` to dereference strings. (Systems Performance 2e, ch. 13 perf, 13.7.2) ([Linux perf Examples](https://www.brendangregg.com/perf.html))
- USDT: find `stapsdt` notes with `readelf -n`, run `perf buildid-cache --add BINARY`, then `perf probe PROVIDER:PROBE`; a probe with a semaphore (is-enabled) stays silent until the semaphore is set. (Systems Performance 2e, ch. 13 perf, 13.7.3) ([Hacking Linux USDT with Ftrace](https://www.brendangregg.com/blog/2015-07-03/hacking-linux-usdt-ftrace.html))
- A perf built without libelf lacks `probe`, and without libaudit lacks `trace`; check its build warnings. ([Linux perf Examples](https://www.brendangregg.com/perf.html))

### Hacktogram: histograms with perf alone

```sh
# group 2
# overhead: each bucket adds per-event cost; beyond ~12 buckets the target slowed up to 50%
perf stat -e syscalls:sys_enter_read --filter 'count < 1024' -e syscalls:sys_enter_read --filter 'count >= 1024 && count < 1048576' -e syscalls:sys_enter_read --filter 'count >= 1048576' -a sleep 5
```

- Enable one tracepoint repeatedly, each copy filtered to a non-overlapping bucket. perf-tools `perf-stat-hist` automates this with power-of-4 buckets. ([perf Hacktogram](https://www.brendangregg.com/blog/2014-07-10/perf-hacktogram.html)) (Systems Performance 2e, ch. 14 Ftrace, 14.13.3)

### perf sched: scheduler latency by dumping events

```sh
# group 2
# overhead: writes every sched event; ~1.9 MB per second on 8 CPUs, far more on busy hosts
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf sched record -o $D/sched.data -- sleep 1
perf sched latency -i $D/sched.data
perf sched timehist -MVw -i $D/sched.data
rm -r "$D"
```

1. `perf sched latency` lists mean and max delay per task, plus when the max occurred. ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html))
2. `perf sched timehist` (4.10+) gives wait time, sch delay and run time per switch. ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html))
3. Long wait means blocked (go off-CPU); long sch delay means CPU contention; long run time means CPU-bound. ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html))
4. Sanity check: `sleep 1` reads roughly 1000 ms wait, 0.006 ms delay and 0.27 ms run. ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html))

- Each timehist line names the outgoing task. On a dying cloud instance, record now and copy the file off first. ([perf sched for Linux CPU scheduler analysis](https://www.brendangregg.com/blog/2017-03-16/perf-sched.html))
- `sched_stat_*` events need schedstats; from 4.5 they also need `kernel.sched_schedstats=1`, which adds a small cost, so switch it off afterwards. ([Linux perf_events Off-CPU Time Flame Graph](https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html))
- `/proc/lock_stat` requires CONFIG_LOCK_STATS=y; without it, lock spinning still shows in CPU profiles. ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html))

```sh
# group 3
# overhead: small per scheduler event while enabled
sysctl -w kernel.sched_schedstats=1
# rollback: sysctl -w kernel.sched_schedstats=0
```

## 6. Ftrace: already in the kernel

Ftrace is driven only through tracefs files and has no user-space dependencies. It has shipped since 2.6.27, so it is usually there when BCC is not. (Systems Performance 2e, ch. 14 Ftrace, 14.1) ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y&t=518s), 00:08:38) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=639s), 00:10:39)

```sh
# group 1
cat /sys/kernel/tracing/current_tracer
cat /sys/kernel/tracing/kprobe_profile
cat /sys/kernel/tracing/uprobe_profile
grep -i tcp /sys/kernel/tracing/available_filter_functions
grep do_sys_open /proc/kallsyms
cat /sys/kernel/tracing/events/block/block_rq_issue/format
```

- Use `/sys/kernel/tracing`. Older systems use `/sys/kernel/debug/tracing` and may first need debugfs mounted (`mount -t debugfs none /sys/kernel/debug`, undo with `umount`). (Systems Performance 2e, ch. 14 Ftrace, 14.2)
- Only one `current_tracer` can run. Confirm `nop` before starting, and check `kprobe_profile` for probes left by agents. (Systems Performance 2e, ch. 14 Ftrace, 14.2) (Systems Performance 2e, ch. 14 Ftrace, 14.6)
- Concurrent users of the main buffer interfere, so give each session its own buffer under `instances/`. ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g&t=780s), 00:13:00) ([Solaris to Linux Migration 2017](https://www.brendangregg.com/blog/2017-09-05/solaris-to-linux-2017.html)) (Systems Performance 2e, ch. 14 Ftrace, 14.2)

### 6.1 perf-tools front ends (prefer these to raw files)

The Debian/Ubuntu package is perf-tools-unstable. (Systems Performance 2e, ch. 4 Observability Tools, 4.1.2)

```sh
# group 2
# overhead: funccount aggregates in-kernel (low); snoop tools pipe each event to awk (rate-bound)
funccount -i 1 -d 10 'vfs_*'
funcgraph -m 3 -d 1 do_nanosleep
timeout -s INT 10 funcslower vfs_read 10000
execsnoop -t -d 10
opensnoop -t -x -d 5
iosnoop -Q 5
iolatency 1 10
timeout -s INT 10 cachestat 1
kprobe -s -d 5 'p:tcp_retransmit_skb'
tpoint -d 5 block:block_rq_issue
```

- perf-tools are shell and awk wrappers over Ftrace, need no module or debuginfo, run on 3.x, and ship usage text, man pages and examples. ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=2274s), 00:37:54) ([USENIX/LISA 2014 New Tools and Old Secrets (perf-tools)](https://www.brendangregg.com/blog/2015-03-17/usenix-lisa-2014-linux-ftrace-perf-tools.html)) ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g&t=583s), 00:09:43)
- Drill down: sampled flame graph, then `funccount` on a subsystem glob, then `kprobe -s` for stacks, then arguments. ([Linux ftrace Function Counting](https://www.brendangregg.com/blog/2014-07-13/linux-ftrace-function-counting.html)) ([USENIX/LISA 2014 New Tools and Old Secrets (perf-tools)](https://www.brendangregg.com/blog/2015-03-17/usenix-lisa-2014-linux-ftrace-perf-tools.html))
- To map a code path, issue 23 operations (a prime) or a power-of-ten multiple such as 230,000 (`dd bs=1 count=230000`) while counting `ext4_*`; such counts stand apart from powers of 2 and 10, so matching counts or multiples mark the path. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.3)
- Not every kernel function is visible to Ftrace, so check both `/proc/kallsyms` and `available_filter_functions` before probing. ([Linux ftrace Function Counting](https://www.brendangregg.com/blog/2014-07-13/linux-ftrace-function-counting.html))
- To prove a tunable took effect, count functions unique to that option, using the alternative's functions (such as `dd_*` versus `bfq_*`) as control. (not from Gregg's material: a note on later Linux changes, still to be confirmed) On 6.8 the `dd_*` functions are traceable, but `bfq_*` needs the bfq module loaded first. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- `iolatency` reveals multimodal latency that iostat averages conceal. ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=2391s), 00:39:51)
- perf-tools `tcpretrans` handles only IPv4 on x86_64. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) It misses sessions under about 1 s, and newer kernels have the tracepoint. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- `cachestat` costs about 2% and is approximate, since the kernel functions it counts keep changing. ([Linux Page Cache Hit Ratio](https://www.brendangregg.com/blog/2014-12-31/linux-page-cache-hit-ratio.html)) ([CacheKit](https://www.brendangregg.com/cachekit.html))
- These scripts are unsupported and may need per-kernel edits; gawk needs `--non-decimal-data` for hex. ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y&t=1846s), 00:30:46) ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y))

### 6.2 trace-cmd and perf ftrace

```sh
# group 2
# overhead: function_graph on hot paths is heavy; limit depth and duration
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
trace-cmd record -o $D/trace.dat -p function_graph -g do_nanosleep sleep 10
trace-cmd record -o $D/trace.dat -p function -l 'vfs_*' -P PID sleep 5
trace-cmd record -o $D/trace.dat -e 'sched:*' sleep 2
trace-cmd report -i $D/trace.dat
perf ftrace trace -G do_nanosleep -a sleep 10
rm -r "$D"
```

- trace-cmd writes binary `trace.dat` cheaply, cleans up and can stream remotely, but offers no PMCs, no timed sampling and no new probes. (Systems Performance 2e, ch. 14 Ftrace, 14.11)
- Hand-building raw tracefs sessions is slow under pressure; trace-cmd does the same work more easily. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))

### 6.3 Raw tracefs recipes

Function profiler:

```sh
# group 3
# overhead: per call of matched functions; an empty filter profiles the whole kernel
echo 'tcp*' > /sys/kernel/tracing/set_ftrace_filter
echo 1 > /sys/kernel/tracing/function_profile_enabled
sleep 10
echo 0 > /sys/kernel/tracing/function_profile_enabled
head /sys/kernel/tracing/trace_stat/function0
echo > /sys/kernel/tracing/set_ftrace_filter
```

- It reports per-CPU hits, total and mean time and standard deviation (s^2); when off, the patched-out `__fentry__` costs almost nothing. (Systems Performance 2e, ch. 14 Ftrace, 14.3)

Filtered tracepoint and kprobe:

```sh
# group 3
echo 'bytes > 65536' > /sys/kernel/tracing/events/block/block_rq_insert/filter
echo 1 > /sys/kernel/tracing/events/block/block_rq_insert/enable
timeout 10 cat /sys/kernel/tracing/trace_pipe
echo 0 > /sys/kernel/tracing/events/block/block_rq_insert/enable
echo 0 > /sys/kernel/tracing/events/block/block_rq_insert/filter
echo 'p:myprobe do_nanosleep' >> /sys/kernel/tracing/kprobe_events
echo 1 > /sys/kernel/tracing/events/kprobes/myprobe/enable
timeout 10 cat /sys/kernel/tracing/trace_pipe
echo 0 > /sys/kernel/tracing/events/kprobes/myprobe/enable
echo '-:myprobe' >> /sys/kernel/tracing/kprobe_events
```

- Filters take `field op value`, `~` being a glob. A `traceoff` trigger on an error event preserves what led up to it. (Systems Performance 2e, ch. 14 Ftrace, 14.5)
- Append kprobes with `>>` under a unique name; `$argN` needs 4.20+, otherwise use registers, and `r:` with `$retval` gets returns. (Systems Performance 2e, ch. 14 Ftrace, 14.6) ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g&t=124s), 00:02:04)
- Trace single calls only below about 1,000/s; the trace header shows entries-in-buffer and entries-written counts. (Systems Performance 2e, ch. 14 Ftrace, 14.4)
- In function_graph, set `set_graph_function` to the slow parent and follow the longest child; a `schedule()` child means off-CPU time. (Systems Performance 2e, ch. 14 Ftrace, 14.8)
- Raw uprobes need a file offset, and one inside an instruction corrupts every sharer of that text; use `perf probe -x` instead. (Systems Performance 2e, ch. 14 Ftrace, 14.7) ([Linux uprobe: User-Level Dynamic Tracing](https://www.brendangregg.com/blog/2015-06-28/linux-ftrace-uprobe.html))
- The `irqsoff` and `preemptoff` tracers trace events with code location and latency, and the `wakeup*` tracers measure maximum scheduler latency. (Systems Performance 2e, ch. 14 Ftrace, 14.1)
- `hwlat` spins a CPU with interrupts off; values well above its 10 us threshold point to SMIs, firmware or hypervisor steal. It perturbs the host, so treat it as an experiment. (Systems Performance 2e, ch. 14 Ftrace, 14.9)

### 6.4 Hist triggers and synthetic events (4.7+, CONFIG_HIST_TRIGGERS)

```sh
# group 3
# overhead: ~0.25 us per event (2016), aggregated in the kernel
echo 'hist:key=common_pid.execname' > /sys/kernel/tracing/events/raw_syscalls/sys_enter/trigger
sleep 10
cat /sys/kernel/tracing/events/raw_syscalls/sys_enter/hist
echo '!hist:key=common_pid.execname' > /sys/kernel/tracing/events/raw_syscalls/sys_enter/trigger
```

- Hist triggers aggregate in-kernel from a shell, supporting `.execname`, `.syscall`, `.log2`, compound keys, `key=stacktrace` and `if` filters. Prefix `!` to remove. (Systems Performance 2e, ch. 14 Ftrace, 14.10) ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html))
- Nonzero `Dropped:` means the 2048-entry table overflowed; raise `:size=` or use `.log2`. (Systems Performance 2e, ch. 14 Ftrace, 14.10) ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html))
- Negative errnos print as huge unsigned values, so add `if ret >= 0` when summing bytes. ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html))

Syscall latency histogram:

```sh
# group 3
echo 'syscall_latency u64 lat_us; long id' >> /sys/kernel/tracing/synthetic_events
echo 'hist:keys=common_pid:ts0=common_timestamp.usecs' >> /sys/kernel/tracing/events/raw_syscalls/sys_enter/trigger
echo 'hist:keys=common_pid:lat_us=common_timestamp.usecs-$ts0:onmatch(raw_syscalls.sys_enter).trace(syscall_latency,$lat_us,id)' >> /sys/kernel/tracing/events/raw_syscalls/sys_exit/trigger
echo 'hist:keys=lat_us.log2,id.syscall:sort=lat_us' >> /sys/kernel/tracing/events/synthetic/syscall_latency/trigger
sleep 10
cat /sys/kernel/tracing/events/synthetic/syscall_latency/hist
# rollback, reverse order:
echo '!hist:keys=lat_us.log2,id.syscall:sort=lat_us' >> /sys/kernel/tracing/events/synthetic/syscall_latency/trigger
echo '!hist:keys=common_pid:lat_us=common_timestamp.usecs-$ts0:onmatch(raw_syscalls.sys_enter).trace(syscall_latency,$lat_us,id)' >> /sys/kernel/tracing/events/raw_syscalls/sys_exit/trigger
echo '!hist:keys=common_pid:ts0=common_timestamp.usecs' >> /sys/kernel/tracing/events/raw_syscalls/sys_enter/trigger
echo '!syscall_latency' >> /sys/kernel/tracing/synthetic_events
```

- In the book's example, poll, epoll_wait, futex and nanosleep showed the highest latencies, the nanosleep entry coming from a `sleep 10` command. (Systems Performance 2e, ch. 14 Ftrace, 14.10.7)

## 7. Off-CPU analysis without BPF

Off-CPU and waker flame graphs rely on cheap scheduler tracing, so without BPF they are costly or approximate. ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1441s), 00:24:01) ([FreeBSD Off-CPU Flame Graphs](https://www.brendangregg.com/blog/2015-03-12/freebsd-offcpu-flame-graphs.html))

| Approach | Cost | Gives |
|---|---|---|
| `time CMD`, real minus user+sys | Free | Total off-CPU time ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) |
| `perf trace -s`, or `strace -c` against `strace -c -w` | Low (perf) to high (strace) | Which syscalls wait ([DTracing vim Latency](https://www.brendangregg.com/blog/2006-11-04/dtracing-vim-latency.html)) ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html)) |
| `ps` wchan, `/proc/PID/stack` | Free | Where a task blocks right now (Systems Performance 2e, ch. 4 Observability Tools, 4.3.1) |
| Timed sampling of `/proc/PID/task/*/stack` | Threads × rate, not switch rate | Approximate kernel-only counts, no durations ([FreeBSD Off-CPU Flame Graphs](https://www.brendangregg.com/blog/2015-03-12/freebsd-offcpu-flame-graphs.html)) ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=2210s), 00:36:50) |
| `perf record -e sched:sched_switch -g` | Highest | Stacks with durations after processing (Systems Performance 2e, ch. 13 perf, 13.9.3) ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) |

```sh
# group 2
# overhead: ~100 reads of each thread's kernel stack; scales with thread count; needs root
for i in $(seq 1 100); do
  for t in /proc/PID/task/[0-9]*; do
    awk -v c="$(cat $t/comm 2>/dev/null)" '{ sub(/\+0x.*/, "", $2); s = (s == "" ? $2 : $2 ";" s) }
      END { if (s != "") print c ";" s " 1" }' $t/stack 2>/dev/null
  done
  sleep 0.1
done > offcpu.folded
flamegraph.pl --color=io --title="Off-CPU (sampled)" offcpu.folded > offcpu.svg
```

- Gather around 100 samples at least; a single snapshot proves little. Sampling also sees threads blocked since before you started. ([Flame Graphs on FreeBSD](https://www.youtube.com/watch?v=fMV1upo88Zw&t=1168s), 00:19:28)
- Time the sampler before speeding it up: 500 threads at 9 Hz is about 4,500 stacks/s. ([FreeBSD Off-CPU Flame Graphs](https://www.brendangregg.com/blog/2015-03-12/freebsd-offcpu-flame-graphs.html))

```sh
# group 2
# overhead: high; at ~102k switches/s on 8 CPUs, ~9% throughput loss and 224 MB per 10 s
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -e sched:sched_switch -a -g -o $D/offcpu.data -- sleep 1
perf record -e sched:sched_switch -e sched:sched_wakeup -a -g -o $D/wake.data -- sleep 1
rm -r "$D"
```

- Check `cs` in `vmstat 1` first; capture about 1 s, prefer `-p PID`, limit depth with `/max-stack=N/`, post-process at low priority. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html)) (Systems Performance 2e, ch. 13 perf, 13.9.3) ([Linux perf_events Off-CPU Time Flame Graph](https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html))
- Processing is costly too: a 60 s trace took 212 s through `perf script`. ([Off-CPU Analysis](https://www.brendangregg.com/offcpuanalysis.html))
- These stacks show where threads waited, not what woke them; wide idle-worker towers are expected. ([Linux perf_events Off-CPU Time Flame Graph](https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html)) ([FreeBSD Off-CPU Flame Graphs](https://www.brendangregg.com/blog/2015-03-12/freebsd-offcpu-flame-graphs.html))

## 8. Per-resource fallback recipes

| Resource | Counters first | Deeper without BPF |
|---|---|---|
| CPU | `mpstat -P ALL`, `sar -q` runq-sz versus CPU count | 99 Hz perf flame graph; `perf stat` IPC if PMCs exist (BPF Performance Tools, ch. 6 CPUs, 6.2) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0)) |
| Interrupts | `/proc/interrupts`, `/proc/softirqs` (counts, not time) | Timed stack sampling with `perf record -a -g`, though time in hard interrupts may not be visible to timer-based CPU profilers (BPF Performance Tools, ch. 6 CPUs, 6.3.14) (not from Gregg's material: a note on later Linux changes, still to be confirmed) |
| Process churn | `sar -w` proc/s, `/proc/stat` processes | `sched:sched_process_exec`, perf-tools `execsnoop` (BPF Performance Tools, ch. 6 CPUs, 6.2.5) ([Colony Graphs: Process Execution](https://www.brendangregg.com/ColonyGraphs/execution.html)) |
| Memory | `pidstat -r`, `sar -B`, `/proc/vmstat`, `slabtop -o` | `perf record -e page-faults -a -g`; `smaps_rollup`, `pmap -x` for heap versus RSS ([DTrace Tools](https://www.brendangregg.com/dtrace.html)) ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=2771s), 00:46:11) |
| File systems | `df -h`, mount options, `free -mw`, `sar -v` | `perf stat -e 'ext4:*'`, `cachestat` against iostat (BPF Performance Tools, ch. 8 File Systems, 8.2) (Systems Performance 2e, ch. 8 File Systems, 8.6.5) (BPF Performance Tools, ch. 8 File Systems, 8.1.3) |
| Disk | `iostat -xz`, `/proc/PID/io`, `pidstat -d` | `iosnoop`/`iolatency`, `blktrace`, block tracepoints for latency heat maps ([Psio](https://www.brendangregg.com/psio.html)) ([Heat Map Analytics](https://www.brendangregg.com/blog/2009-03-17/heat-map-analytics.html)) ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=1247s), 00:20:47) |
| Network | `ss -tiepm`, `ip -s link`, `nstat`, `sar -n DEV,EDEV,TCP,ETCP`, `ethtool -S` | `tcp:*` and `skb:kfree_skb` tracepoints; brief tcpdump (BPF Performance Tools, ch. 10 Networking, 10.2) ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html)) |
| Listen backlog | `ss -ltn` Recv-Q versus Send-Q, nstat ListenOverflows/ListenDrops | Sample repeatedly to tell bursts from sustained overload ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1094s), 00:18:14) |
| Kernel locks | `/proc/lock_stat` (needs CONFIG_LOCK_STATS=y) | Spinning in `perf record -a -g -F 997` ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html)) |
| DNS | `getent ahosts NAME`, nsswitch.conf, resolv.conf | Whole-second stalls hint at resolver timeouts ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html)) |

```sh
# group 1
ss -tiepm
ss -ltn
ip -s link
nstat -saz
ethtool -S DEV
cat /proc/vmstat
```

- Plain `nstat` (no `-s`) resets its history so the next run shows deltas, which disturbs other nstat users. (BPF Performance Tools, ch. 10 Networking, 10.2.3)
- iostat sees only the block layer, with no per-process or file-system latency; it cannot prove disks guilty. ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1755s), 00:29:15)

```sh
# group 2
# overhead: blktrace per-I/O, moderate; tcpdump clones every skb, bounded by -c
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
timeout -s INT 10 blktrace -d /dev/DEV -o - | blkparse -i -
timeout 10 tcpdump -i DEV -c 1000 -w $D/cap.pcap
rm -r "$D"
```

- tcpdump burns CPU even on filtered-out packets, has no process view and drops on busy links; for rare TCP events use a tracepoint. (BPF Performance Tools, ch. 10 Networking, 10.2.8) ([Linux 4.x Tracing Tools: Using BPF Superpowers (youtube talk)](https://www.youtube.com/watch?v=UmOU3I36T2U&t=1276s), 00:21:16) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=810s), 00:13:30)

## 9. strace and other ptrace tools: last resort

```sh
# group 2
# overhead: SEVERE; target stops on each syscall; 62x to 442x slowdowns measured
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
sudo timeout -s INT 5 strace -c -p PID
sudo timeout -s INT 5 strace -c -w -f -p PID
sudo timeout -s INT 5 strace -ttT -o $D/strace.out -p PID
sudo timeout -s INT 5 strace -f -k -e trace=nanosleep,clock_nanosleep -p PID
strace -f --seccomp-bpf -e trace=execve COMMAND
rm -r "$D"
```

```sh
# group 3
# rollback if the target stays stopped (state T) after strace:
kill -CONT PID
```

- ptrace halts the target at every syscall entry and exit; a worst-case `dd bs=1` ran about 442x slower, filters or not. ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html)) ([Brendan Gregg on DTrace Part 2](https://www.youtube.com/watch?v=4in4DpL4XFY&t=280s), 00:04:40)
- Over 100x can trigger timeouts or failover, and races may vanish while attached. (BPF Performance Tools, ch. 6 CPUs, 6.3.10) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=710s), 00:11:50)
- strace 6.8 lists `--seccomp-bpf`, and `strace -f --seccomp-bpf -e trace=execve` worked. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Since 5.3 it stops only on chosen syscalls, but those remain expensive. ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html)) (not from Gregg's material: a note on later Linux changes, still to be confirmed) ([Brendan Gregg on DTrace Part 2](https://www.youtube.com/watch?v=4in4DpL4XFY&t=314s), 00:05:14)
- Use strace to spot unexpected syscalls and errors such as ENOSPC or EMFILE, not to time them; its `-T` and `-c` times are inflated. ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html)) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html))
- `strace -c` (CPU) versus `-c -w` (wall) splits compute from waiting: once 14 s elapsed against 26 ms CPU. ([DTracing vim Latency](https://www.brendangregg.com/blog/2006-11-04/dtracing-vim-latency.html))
- `-k` prints user stacks if strace was built with unwinding; sleeps may arrive as `clock_nanosleep`, so trace it with `nanosleep`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html))
- If strace hurts, check the syscall rate and switch to filtered `perf trace`; ltrace and gdb cost the same as strace. ([Brendan Gregg on DTrace Part 2](https://www.youtube.com/watch?v=4in4DpL4XFY&t=314s), 00:05:14) (Systems Performance 2e, ch. 4 Observability Tools, 4.2.3)

## 10. Overhead rules and traps

- Overhead ≈ event rate × per-event cost ÷ CPU count. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.1)
- Minimum costs: tracepoint ~96 ns, kprobe ~76 ns, kretprobe ~212 ns, uprobe ~1.3 us, uretprobe ~1.9 us; stack walks add more. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.6) (Systems Performance 2e, ch. 4 Observability Tools, 4.3.7) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=2331s), 00:38:51)
- About 10k events/s is fine, 100k/s is measurable, 1M/s may be prohibitive when every event reaches user space. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=2331s), 00:38:51)
- Pick lower-rate events carrying the same fact: connect, accept or retransmit rather than each send; exec rather than each syscall. ([Linux Monitoring at Scale with eBPF](https://www.youtube.com/watch?v=44nV6Mj11uw&t=1163s), 00:19:23)
- iosnoop live mode took about 36% of a CPU at 5.7k IOPS; buffered duration mode (a trailing seconds argument; `-d` selects a device) is cheaper but drops silently when full. ([iosnoop For Linux](https://www.brendangregg.com/blog/2014-07-16/iosnoop-for-linux.html)) ([brendangregg/perf-tools](https://github.com/brendangregg/perf-tools), man/man8/iosnoop.8)
- Scheduler and network rates need hist-trigger aggregation, not per-event awk. (Systems Performance 2e, ch. 14 Ftrace, 14.13) ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g&t=871s), 00:14:31)
- Dumping high-rate events can stall a host: 5 s of `sys_enter_read` made 132 MB and `perf script` reached 3.3 GB RSS. ([perf Hacktogram](https://www.brendangregg.com/blog/2014-07-10/perf-hacktogram.html))
- Avoid self-tracing loops: write perf.data with `-o` to another file system, and exclude your own SSH session. (BPF Performance Tools, ch. 8 File Systems, 8.2.4) (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.11)
- `perf record` samples software and PMC events at ~4000 Hz by default and is throttled silently; check lost events with `perf report -D`. (Systems Performance 2e, ch. 13 perf, 13.4.1)
- Function names drift (`do_sys_openat2` from 5.6, `__x64_sys_*`); trust `available_filter_functions`, not version numbers, given backports. (BPF Performance Tools, ch. 18 Tips, Tricks, and Common Problems, 18.6) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg&t=3540s), 00:59:00) ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y))
- Cross-check unfamiliar metrics with another framework or a known synthetic workload, and compare throughput with and without the tool. (Systems Performance 2e, ch. 4 Observability Tools, 4.6) ([DTrace Troubleshooting](https://www.brendangregg.com/DTrace/dtracevstruss.html))
- Write `echo 0 > file` with a space; `0>` redirects a descriptor instead. (Systems Performance 2e, ch. 14 Ftrace, 14.3)
- Reading `trace_pipe` consumes it. Afterwards restore `nop` and clear filters, events, probes and triggers; perf-tools `reset-ftrace` does this. (Systems Performance 2e, ch. 14 Ftrace, 14.4) ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y))

## 11. Readiness fixes to record afterwards

- Bake into images: sysstat, procps, util-linux, iproute2, numactl, linux-tools-common plus `linux-tools-KVER`, trace-cmd, perf-tools-unstable, nicstat, ethtool, msr-tools, bpfcc-tools (Ubuntu) or bcc-tools (Fedora/RHEL), and bpftrace. (Systems Performance 2e, ch. 4 Observability Tools, 4.1.2) ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Confirm CONFIG_FTRACE, working stack walking and each tool on production, and keep a privileged debug container image. (Systems Performance 2e, ch. 4 Observability Tools, 4.1.2) ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))
- Preinstall packages such as sysstat in advance; collectors only help retrospectively if they were already running. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))

```sh
# group 3
apt-get install sysstat procps util-linux iproute2 numactl linux-tools-common linux-tools-KVER trace-cmd perf-tools-unstable nicstat ethtool msr-tools bpfcc-tools bpftrace
# rollback: apt-get remove the same list; do this in the image pipeline, not on a sick host
```

## Conflicts and changes

- **Tracefs path.** Books and 2014-2016 posts use `/sys/kernel/debug/tracing`; `/sys/kernel/tracing` exists since 4.1. This file uses the latter, debugfs as fallback. (Systems Performance 2e, ch. 14 Ftrace, 14.2) ([From DTrace to Linux](https://www.youtube.com/watch?v=TMXZcgnhXvg)) ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html))
- **Ftrace aggregation.** The 2015 post says Ftrace already counts and times events in-kernel but cannot run programmable logic such as latency histograms there, and a 2017 source says it cannot aggregate in-kernel; hist triggers (4.7; 2016 blog, 2020 book) changed that. This file uses hist triggers. ([Choosing a Linux Tracer (2015)](https://www.brendangregg.com/blog/2015-07-08/choosing-a-linux-tracer.html)) ([Linux Monitoring at Scale with eBPF](https://www.youtube.com/watch?v=44nV6Mj11uw&t=660s), 00:11:00) ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html)) (Systems Performance 2e, ch. 14 Ftrace, 14.10)
- **BPF stacks version.** The 2016-01 post first guessed 4.5, and a 2017 update to it says 4.8; the 2016-03 post says 4.6. This file uses 4.6. ([Linux eBPF Off-CPU Flame Graph](https://www.brendangregg.com/blog/2016-01-20/ebpf-offcpu-flame-graph.html)) ([Linux BPF/bcc Road Ahead, March 2016](https://www.brendangregg.com/blog/2016-03-28/linux-bpf-bcc-road-ahead-2016.html))
- **`perf lock contention`.** It works without BPF in record/report mode (`perf lock record`, then `perf lock contention -i FILE`); only `-b` needs BPF, which this perf build lacks. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Off-CPU without BPF.** The 2020 book gives a `sched_switch` recipe; the 2023 talk calls it impractical. This file keeps the book recipe, limited to short rate-checked captures. (Systems Performance 2e, ch. 13 perf, 13.9.3) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=1441s), 00:24:01)
- **Off-CPU perf workflow.** The 2015 post used `sched_stat_sleep`, `perf inject -s` and `perf script -f`; the 2020 book records `sched_switch` with stacks. This file uses the book. ([Linux perf_events Off-CPU Time Flame Graph](https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html)) (Systems Performance 2e, ch. 13 perf, 13.9.3)
- **strace cost.** Measured slowdowns: ~200x (2013), 442x (2014), 62x (website, undated). seccomp-bpf (strace 5.3) partly changes the 2014 claim that filters do not help. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1446s), 00:24:06) ([strace Wow Much Syscall](https://www.brendangregg.com/blog/2014-05-11/strace-wow-much-syscall.html)) ([Linux perf Examples](https://www.brendangregg.com/perf.html)) (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Rate thresholds.** The 2020 book: negligible under 10k/s, measurable over 100k/s; the memory page prefers BPF above ~10k/s with stacks. This file uses the book, with 10k/s as caution for stack dumps. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5) ([Memory Flame Graphs](https://www.brendangregg.com/FlameGraphs/memoryflamegraphs.html)) ([Linux eBPF Off-CPU Flame Graph](https://www.brendangregg.com/blog/2016-01-20/ebpf-offcpu-flame-graph.html))
- **Per-event cost.** Book ~96 ns per tracepoint (2020) versus ~0.25 us with hist aggregation (2016); both kept in context. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.5) ([Hist Triggers in Linux 4.7](https://www.brendangregg.com/blog/2016-06-08/linux-hist-triggers.html))
- **Ftrace concurrency.** 2016-2017 sources call Ftrace single-user; the 2020 book offers `instances/`. This file uses instances. ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g&t=775s), 00:12:55) ([Solaris to Linux Migration 2017](https://www.brendangregg.com/blog/2017-09-05/solaris-to-linux-2017.html)) (Systems Performance 2e, ch. 14 Ftrace, 14.2)
- **Legacy (SystemTap).** 2011 and 2013 sources report panics; the 2019 book calls it unreliable outside RHEL; the 2020 book suggests stapbpf. This file avoids it except stapbpf and uses perf and Ftrace instead. ([Using SystemTap](https://www.brendangregg.com/blog/2011-10-15/using-systemtap.html)) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=3239s), 00:53:59) (BPF Performance Tools, ch. 5 bpftrace, 5.2.4) (Systems Performance 2e, ch. 4 Observability Tools, 4.5)
- **Delay accounting.** The 2020 book predates its 5.14 default-off change; this file adds the enable step. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.3) Kernel 6.8 has it off by default. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) The 5.14 version is untested. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **sysstat collection.** The 2020 book uses /etc/default/sysstat and cron; newer distros use systemd timers. This file uses `systemctl`. (Systems Performance 2e, ch. 4 Observability Tools, 4.4.2)
- **BTF distros.** The 2020 post names Ubuntu 20.10 first; the 2021 post lists Fedora 30 and RHEL 8.2. This file checks `/sys/kernel/btf/vmlinux` instead. ([BPF binaries: BTF, CO-RE, and the future of BPF perf tools](https://www.brendangregg.com/blog/2020-11-04/bpf-co-re-btf-libbpf.html)) ([How To Add eBPF Observability To Your Product](https://www.brendangregg.com/blog/2021-07-03/how-to-add-bpf-observability.html))
- **perf-tools versus BPF cost.** The 2017 talk says BPF summaries are cheaper but perf-tools sometimes win; the 2020 book prefers Ftrace counting. This file uses `funccount` for function counts. ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=2058s), 00:34:18) (Systems Performance 2e, ch. 14 Ftrace, 14.13.6)
- **iosnoop buffered mode.** The current perf-tools man page defines `-d` as a device filter, and buffering comes from the trailing duration argument (in seconds), which section 6.1 already uses as `iosnoop -Q 5` ([brendangregg/perf-tools](https://github.com/brendangregg/perf-tools), man/man8/iosnoop.8). The section 10 bullet now names the duration argument.
- **perf ftrace subcommand.** Section 6.2 ran `perf ftrace -G do_nanosleep -a sleep 10` with no subcommand; that line carries no citation in the reference. The current perf-ftrace synopsis takes one of `trace`, `latency` or `profile` before the command ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-ftrace.txt). The line now reads `perf ftrace trace -G do_nanosleep -a sleep 10`. The block stays group 2.
