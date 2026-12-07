# Cloud instances and virtual machines

## When to load this file
Load this file when the workload runs on a cloud instance or a hardware VM (KVM, Xen, Nitro, Firecracker) and any of these is true: in-guest CPU looks modest but latency is high; steal is non-zero; `perf stat` prints `<not supported>`; "identical" instances perform differently; a new instance type, image or kernel regressed; or cloud disks or network seem capped. Also load it on a KVM or Xen host that needs to see what its guests are doing, or to narrow a fleet incident down to one instance. For containers, see environments/containers-cgroups. For Kubernetes, see environments/kubernetes. (BPF Performance Tools, ch. 16 Hypervisors, 16.1.2)

## 1. Orient first: your position decides what you can see

| Position | Can see | Cannot see |
|---|---|---|
| Hardware VM guest (HVM, KVM, Nitro) | Its own kernel, apps, virtual CPUs and devices. perf, Ftrace and BPF work as root | Host, neighbours, physical devices, hypervisor time (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.2) ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=2064s), 00:34:24) |
| KVM host | qemu processes, vCPU threads, VM exits, virtio and tap/vhost I/O | Guest kernel stacks and the application behind each I/O ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=374s), 00:06:14) (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.1) |
| Container host (shared kernel) | Every tenant's processes and their kernel use, which is enough to prove or disprove neighbour interference | Nothing extra; see environments/containers-cgroups ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=510s), 00:08:30) |
| FaaS, SaaS | Application timestamps and client-side timing only | The OS. The operator must do the analysis (Systems Performance 2e, ch. 11 Cloud Computing, 11.5) |

- A hardware VM has two kernels, two schedulers and two TCP/IP stacks. KVM issues took about 5 to 10 times longer to debug than OS-virtualized ones, so plan to collect evidence on both sides. ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=2570s), 00:42:50) ([Virtualization Performance: Zones, KVM, Xen](https://www.brendangregg.com/blog/2013-01-11/virtualization-performance-zones-kvm-xen.html))
- A guest cannot see provider-imposed caps or physical devices. Ask for provider metrics or APIs, or ask the provider to trace kernel-level symptoms. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=3610s), 01:00:10) ([The New Systems Performance](https://www.youtube.com/watch?v=P3SGzykDE4Q&t=946s), 00:15:46)
- Tenant contexts can lack the capabilities tracing needs, so if tracing fails, check privileges first. On Linux: `kernel.perf_event_paranoid`, `kernel.kptr_restrict`, `kernel.unprivileged_bpf_disabled`, container capabilities. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

### Identify the hypervisor and the path each resource takes
Overhead depends on how each resource is virtualized. Software emulation ran 2 to 10 times slower, paravirtualization cost 10 to 50%, and hardware virtualization cost 0.1 to 1.5%. Nitro often measured below 1%. ([AWS EC2 Virtualization 2017: Introducing Nitro](https://www.brendangregg.com/blog/2017-11-29/aws-ec2-virtualization-2017.html)) A tuned VM with SR-IOV networking and NVMe disks should be within about 3% of bare metal. A bigger gap suggests emulated devices or missing tuning. ([Solaris to Linux Migration 2017](https://www.brendangregg.com/blog/2017-09-05/solaris-to-linux-2017.html))

1. Name the main bottleneck resource: CPU, memory, network or storage. ([AWS EC2 Virtualization 2017: Introducing Nitro](https://www.brendangregg.com/blog/2017-11-29/aws-ec2-virtualization-2017.html))
2. Classify that resource's path as emulated, paravirtualized, or hardware (SR-IOV, NVMe, posted interrupts, APICv). ([AWS EC2 Virtualization 2017: Introducing Nitro](https://www.brendangregg.com/blog/2017-11-29/aws-ec2-virtualization-2017.html)) (BPF Performance Tools, ch. 16 Hypervisors, 16.1.2)
3. If the path is paravirtualized or goes through a proxy such as QEMU, consider another instance type before you tune the application. ([AWS EC2 Virtualization 2017: Introducing Nitro](https://www.brendangregg.com/blog/2017-11-29/aws-ec2-virtualization-2017.html)) (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.2)
4. The more work moves into hardware, the fewer hypervisor events the guest can trace. On Nitro, steal is often the only hypervisor-specific metric left. (BPF Performance Tools, ch. 16 Hypervisors, 16.1.1)

```sh
# group 1
systemd-detect-virt
lscpu
dmesg | grep -i hypervisor
dmesg | grep PMU
journalctl -k --grep=xen
journalctl -k --grep=balloon
cat /sys/hypervisor/type
ethtool -i IFACE
ethtool IFACE
lsblk -d -o NAME,ROTA,TRAN,MODEL
cat /sys/devices/system/clocksource/clocksource0/current_clocksource
cat /sys/devices/system/clocksource/clocksource0/available_clocksource
```

| Evidence | Meaning |
|---|---|
| `ena` or `ixgbevf` in `ethtool -i` | SR-IOV networking. `vif` or xen_netfront means PV networking ([Xen Feature Detection](https://www.brendangregg.com/blog/2014-05-09/xen-feature-detection.html)) ([AWS EC2 Virtualization 2017: Introducing Nitro](https://www.brendangregg.com/blog/2017-11-29/aws-ec2-virtualization-2017.html)) |
| `xvd*` disks | Legacy (Xen PV): PV block devices ([Xen Feature Detection](https://www.brendangregg.com/blog/2014-05-09/xen-feature-detection.html)). Current guests show `nvme*` for the hardware path (not from Gregg's material: a note on later Linux changes, still to be confirmed) |
| Xen HVM line, then messages about unplugging emulated NICs and disks | PV netfront and blkfront replaced the emulated devices ([Xen Feature Detection](https://www.brendangregg.com/blog/2014-05-09/xen-feature-detection.html)) |
| HVM callback-vector line missing | Emulated PCI interrupts, whose cost grows with I/O rate and may land on one CPU ([Xen Feature Detection](https://www.brendangregg.com/blog/2014-05-09/xen-feature-detection.html)) |
| Balloon driver in the kernel log | The hypervisor can reclaim guest memory and force the guest to page (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.3) |

None of these count as evidence of what the guest is using:
- `vmx` or `svm` flags in the guest's cpuinfo, which may be masked. ([Xen Feature Detection](https://www.brendangregg.com/blog/2014-05-09/xen-feature-detection.html))
- `/sys/hypervisor/properties/capabilities`, which describes the host. ([Xen Feature Detection](https://www.brendangregg.com/blog/2014-05-09/xen-feature-detection.html))
- `CONFIG_XEN_PVHVM=y`, which shows support, not active use. ([Xen Feature Detection](https://www.brendangregg.com/blog/2014-05-09/xen-feature-detection.html))
- virt-what output. ([Xen Feature Detection](https://www.brendangregg.com/blog/2014-05-09/xen-feature-detection.html))
- The EC2 "HVM" label, which names only the AMI boot type. ([AWS EC2 Virtualization 2017: Introducing Nitro](https://www.brendangregg.com/blog/2017-11-29/aws-ec2-virtualization-2017.html))

## 2. First checks inside a guest (in this order)

1. **Is the problem still happening?** In an auto-healing fleet, a high 15-minute load with a low or falling 1-minute load means traffic has moved away. Switch to historical data. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.1) (Systems Performance 2e, ch. 16 Case Study, 16.1.3)
2. **Read logs and dmesg** before running tools. ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=1122s), 00:18:42)
3. **Imposed limits before hardware.** Tenant caps usually bind before physical limits, and pre-cloud checklists never ask about them. Check cgroup CPU, memory and I/O limits, CPU credits, the bandwidth allowance and volume IOPS caps. ([The New Systems Performance](https://www.youtube.com/watch?v=P3SGzykDE4Q&t=330s), 00:05:30) (Systems Performance 2e, ch. 6 CPUs, 6.5.7)
4. **Steal per CPU** (section 4.1). (BPF Performance Tools, ch. 16 Hypervisors, 16.1.2)
5. **Clocksource** (section 4.3). It changes between bare metal and VMs. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c))
6. **CPU model and real clock rate**, because you may have landed on older hardware (section 4.4). ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2119s), 00:35:19)
7. **PMC availability**, before you plan any cycle-level work (section 4.5). ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=3281s), 00:54:41)
8. **USE over the remaining virtual resources**, each measured against its limit. Judge disks by latency, not %util. (Systems Performance 2e, appendix A USE Method: Linux) ([The USE Method](https://www.brendangregg.com/usemethod.html))

```sh
# group 1
vmstat 1 5
mpstat -P ALL 1 5
sar -u 1 5
cat /proc/pressure/cpu
cat /sys/fs/cgroup/CGROUP/cpu.max
cat /sys/fs/cgroup/CGROUP/cpu.stat
cat /sys/fs/cgroup/CGROUP/memory.events
cat /sys/fs/cgroup/CGROUP/io.stat
cat /sys/devices/system/cpu/smt/control
grep . /sys/devices/system/cpu/vulnerabilities/*
iostat -xz 1 5
sar -n DEV 1 5
sar -n TCP,ETCP 1 5
nstat -az TcpRetransSegs
free -m
```

- A rising `nr_throttled` or `throttled_usec` in `cpu.stat` means the CPU cap is binding. A rising `high` count in `memory.events` means the memory cap is engaging. ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2210s), 00:36:50) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Rising `max` or `oom_kill` counts are expected to mean the same, but were not observed. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Standard metrics can stay at zero during cap-driven paging. Every resource control therefore needs its own counter that shows when it engaged. ([Performance Analysis: new tools and concepts from the cloud 3](https://www.youtube.com/watch?v=KpHATWgSUcQ&t=482s), 00:08:02)
- sysstat tools behave normally inside EC2 guests. Inside containers, by contrast, many tools report host-wide numbers. ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=2025s), 00:33:45)

## 3. Fleet first, one instance last

Checking hosts one at a time does not scale, so narrow the scope before you log in. ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=428s), 00:07:08)

1. Start from the alert or the cost report. Record the timestamp, then size the impact by region and client type against the historic trend. ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=1571s), 00:26:11) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=932s), 00:15:32)
2. Line up deploys and property changes with the onset time. Many incidents end here with a rollback to the previous ASG. ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=1832s), 00:30:32)
3. Rule out external causes such as sports events, ISP outages, holidays, or your own failover and chaos tests. ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=3231s), 00:53:51)
4. Break metrics down by region, application, ASG and instance. Check dependencies with a dependency graph, distributed tracing, or demand correlation (D = R × X). Treat any correlation as a lead, not proof. ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=1845s), 00:30:45) ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=1702s), 00:28:22)
5. On the chosen instance, work through statistics, then profiling, then tracing, then PMCs and MSRs. Profiling resolved most Netflix issues. ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=2637s), 00:43:57)
6. Capture data in the first minutes. Failover leaves sick hosts idle, restarts clear symptoms, and heavy tracing can make the platform move traffic away. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)) ([Java Mixed-Mode Flame Graphs](https://www.youtube.com/watch?v=BHA65BqlqSk&t=3472s), 00:57:52)
7. Confirm the profiled instance is loaded. The root-frame sample count should be near rate × seconds × CPUs; at 49 Hz for 30 s on 16 CPUs, that is about 23,520. ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY&t=1288s), 00:21:28)
8. After the fix, add the monitoring or alert that would have caught the problem sooner. ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g))

- Fleet averages hide hot devices: one CPU at 100% out of 16 moves the average by only 6.25%. Use utilization heat maps, and keep hostname as a dimension so you can click through to the outlier. ([Utilization Heat Maps](https://www.brendangregg.com/HeatMaps/utilization.html)) ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg&t=520s), 00:08:40)
- Instances in one microservice cluster do similar work, so profiling one is usually representative. Prefer bounded captures of 5 to 10 minutes, once the user has approved that duration. A low-rate daily baseline profile per instance (about 19 Hz for 60 s) gives you something to diff against during an incident. ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2771s), 00:46:11) ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo&t=3490s), 00:58:10)

| Symptom | Likely cause / next check |
|---|---|
| Latency and errors rise while traffic is flat and instance count drops | Premature scale-down is saturating the remaining instances ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=1448s), 00:24:08) |
| Errors confined to newly launched instances | Instances receive traffic before they are healthy ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=1511s), 00:25:11) |
| Scaling keeps adding instances but latency does not improve | A faulty scaling metric, or a limit in a dependency or the network ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=420s), 00:07:00) |
| Instance count roughly doubles overnight | A deploy regression absorbed by autoscaling. Compare the new ASG's latency with the old one ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=1906s), 00:31:46) |
| A new instance's load climbs over several minutes | The load balancer is ramping traffic onto it; this is not a fault ([FlameScope Pattern Recognition](https://www.youtube.com/watch?v=ogEhUnQdQiU&t=2368s), 00:39:28) |
| Cost creeps up over months | Visible only on long-window cost dashboards per application ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=1913s), 00:31:53) |

- **Bad-instance anti-method:** killing the latency outlier and moving on ignores an early warning that may soon affect ten instances. Terminating it can sometimes be cost effective, but root-cause it whenever possible. ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=1503s), 00:25:03) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=1545s), 00:25:45)
- Autoscaling turns performance bugs into cost, and scaling out or rolling back cannot fix a dependency or cloud networking problem. ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=863s), 00:14:23) High latency cannot be auto-scaled away. Do root cause analysis when cost grows or an upgrade is blocked. ([Cloud Performance Root Cause Analysis at Netflix](https://www.youtube.com/watch?v=LLZmTuTSEB8&t=1298s), 00:21:38)

## 4. CPU in a guest

### 4.1 Steal time
- Steal is reported as `st` in vmstat, `%steal` per CPU in mpstat, `%steal` in sar -u, and the steal field of /proc/stat. Read it per CPU, because an average can hide one starved vCPU. (Systems Performance 2e, ch. 6 CPUs, 6.6.2) (BPF Performance Tools, ch. 16 Hypervisors, 16.3.4)
- Steal has three possible sources. One is other tenants. Another is hypervisor or I/O-proxy work done for this guest's own I/O. The third is an instance-type cap or exhausted CPU credits. In the book's Xen example, a tight cap pushed st above 90%. (BPF Performance Tools, ch. 16 Hypervisors, 16.3.4) (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.2)
- Per-CPU busy time in a VM is 100 - (%iowait + %steal + %idle). Report steal separately, as a contention signal. (Systems Performance 2e, appendix A USE Method: Linux)
- High steal is fixed outside the guest: use a larger or dedicated instance, another type, or another host. Do not tune the application for it. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.3) (BPF Performance Tools, ch. 16 Hypervisors, 16.3.4)
- **Low utilization with high run-queue latency:** a 2-CPU instance at about 15% busy had runqlat waits of 65 to 131 ms, caused by hypervisor throttling. Check the steal and quota counters. (Systems Performance 2e, ch. 6 CPUs, 6.6.16) (BPF Performance Tools, ch. 6 CPUs, 6.1.3)
- Threads that are Runnable much of the time while CPU looks moderate point to a cap or throttling. A dashboard's "time in" a component such as MySQL includes those run-queue waits. Run thread-state analysis on the component's threads before you blame it. ([The TSA Method](https://www.brendangregg.com/tsamethod.html))
- Before blaming neighbours, collect evidence: steal, latency at the syscall or kernel level, or the provider's physical metrics. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4) (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.3)

```sh
# group 2
# runqlat traces scheduler events: overhead grows with context-switch rate
runqlat 10 1
# cpustolen.bt (BPF book) kprobes every steal-clock read: noticeable on busy guests
timeout 10 bpftrace cpustolen.bt
```
- cpustolen.bt uses kretprobes on `xen_steal_clock` and `kvm_steal_clock` and prints a microsecond histogram of steal per read. Its zero bucket is kept so stolen time can be expressed as a fraction of total time (0.1% in the book). Other hypervisors need their own steal_clock function, because `paravirt_steal_clock()` cannot be traced. (BPF Performance Tools, ch. 16 Hypervisors, 16.3.4)

### 4.2 CPU caps and quotas
- A quota can make a workload CPU-bound on a mostly idle host. `vmstat` r does not show this; run-queue latency, `cpu.stat` throttling and `cpu.pressure` do. ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=376s), 00:06:16) (BPF Performance Tools, ch. 6 CPUs, 6.1.3)
- Monitor usage relative to the limit, not only percent busy. Scheduler bugs can also stall run queues for seconds (44 s in one cloud case). (Systems Performance 2e, ch. 6 CPUs, 6.5.6) ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38))

### 4.3 Clocksource cost
Signs that time reads are the bottleneck:
- Time functions such as `gettimeofday`, `clock_gettime`, `currentTimeMillis` or `nanoTime` hold a large share of CPU. ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
- Stacks enter the kernel above the `[vdso]` frame, so each time read is a syscall (seen when Xen pvclock had no vDSO support). In one microbenchmark, sys time dropped near zero only with tsc. ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
- `hypercall_page` and `check_events` frames, reached mostly from the vDSO's `clock_gettime`, can sit under clock reads. ([perf CPU Sampling](https://www.brendangregg.com/blog/2014-06-22/perf-cpu-sample.html))

Case (2014, EC2 Xen): after a CentOS to Ubuntu migration, a Cassandra cluster used over 30% more CPU and had higher write latency. About a third of CPU went to `javaTimeMillis` calling the Xen pvclock path. Switching to `tsc` cut write latency by 43%, and the share of CPU spent on time calls fell from about 32% to 1.6%. ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))

| current_clocksource | Action |
|---|---|
| `xen` (legacy Xen) | Try `tsc` on a canary; AWS recommends it on Xen-based EC2. On Xen, the order from slowest to fastest is hpet, xen, tsc ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA)) |
| `kvm-clock` (Nitro, KVM) | AWS recommends it. It measured only about 20% slower than tsc in 2019, so switch only when a profile shows clock cost ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) |
| `tsc` | Nothing to switch. Watch for drift: TSC has a history of unstable or non-monotonic clocks ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=2060s), 00:34:20) |

```sh
# group 1
dmesg | grep -i tsc
```

```sh
# group 3
# record the current value first, then switch (takes effect immediately)
cat /sys/devices/system/clocksource/clocksource0/current_clocksource
echo tsc > /sys/devices/system/clocksource/clocksource0/current_clocksource
# rollback: write back the value recorded above
echo PREVIOUS > /sys/devices/system/clocksource/clocksource0/current_clocksource
```
- First check dmesg for TSC instability warnings. Then canary the change and watch production latency. Only after that, persist it with the boot parameter `clocksource=tsc`. ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=2004s), 00:33:24) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))

### 4.4 Real clock rate and CPU model
- In VMs, do not trust `cpu MHz` or cpuid. The hypervisor may fake them, and `cpu MHz` is the current frequency, which may be power-saved. ([The noploop CPU Benchmark](https://www.brendangregg.com/blog/2014-04-26/the-noploop-cpu-benchmark.html)) (Systems Performance 2e, ch. 16 Case Study, 16.1.4)
- Effective MHz = base MHz × ΔAPERF / ΔMPERF. Always use deltas. A result above the base means turbo; below it means throttling. Measure with turbostat (`Bzy_MHz`), with showboost (maintained only for Netflix's environment), or with cycles/ref-cycles where PMCs exist. ([The MSRs of EC2](https://www.brendangregg.com/blog/2014-09-15/the-msrs-of-ec2.html)) (Systems Performance 2e, ch. 6 CPUs, 6.6.10)
- **Case (2018):** an EC2 instance showed turbostat Bzy_MHz of about 126 to 143 (showboost up to 161) against a 2500 MHz base, while `TSC_MHz` stayed near 2500. The kernel log was clean, and changing the clocksource did nothing. The post's only conclusion was an EC2 problem such as BIOS. ([Sloth Cloud Instance](https://www.brendangregg.com/blog/2018-05-19/sloth-cloud-instance.html))
- Turbo differs between hosts with cooling and rack position, enough to skew comparisons by roughly 5 to 30%. Record effective MHz with every benchmark run. ([The MSRs of EC2](https://www.brendangregg.com/blog/2014-09-15/the-msrs-of-ec2.html)) ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=3047s), 00:50:47)
- Guests may filter MSRs, and RAPL or power fields read 0 when they are hidden. Never write to or fuzz MSRs on shared infrastructure. (Systems Performance 2e, ch. 6 CPUs, 6.9.4) ([The MSRs of EC2](https://www.brendangregg.com/blog/2014-09-15/the-msrs-of-ec2.html))
- With neither PMCs nor MSRs available, estimate the clock with a calibrated NOP loop (noploop) and cross-check it with lmbench `mhz`. ([The noploop CPU Benchmark](https://www.brendangregg.com/blog/2014-04-26/the-noploop-cpu-benchmark.html))

```sh
# group 3
modprobe msr
# rollback: modprobe -r msr
```

```sh
# group 2
# periodic MSR reads; low overhead; needs root and the msr module
timeout 30 turbostat --interval 5
```

### 4.5 PMCs inside guests
Test PMC access before you plan any cycle-level work. `<not supported>` or zero counts mean the hypervisor hides the counters, not that the value is zero. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.9) ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw&t=279s), 00:04:39)

```sh
# group 2
# lists available events; negligible overhead
perf list
# counting mode: low overhead
perf stat -e cycles,instructions,ref-cycles -a -- sleep 10
# the seven Intel architectural events, as raw codes
perf stat -a -e r003c,r00c0,r013c,r4f2e,r412e,r00c4,r00c5 -- sleep 10
```

```text
     <not supported>      cycles
     <not supported>      instructions
```

- A restricted guest usually gets only the seven architectural events: core cycles, instructions, reference cycles, LLC references, LLC misses, branches and branch mispredicts. These give IPC, turbo ratio, LLC hit ratio and branch miss rate. `pmcarch` needs only these, so it often works, while `perf stat --topdown` and the stalled-cycles events usually do not. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw&t=725s), 00:12:05) (Systems Performance 2e, ch. 6 CPUs, 6.6.11)
- Bracketed percentages in perf stat output mean a multiplexed, scaled estimate. An IPC above 80 with nearly zero GHz is a virtualization artifact. ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw)) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA))
- Without PMCs you lose IPC and LLC classification, CPI flame graphs, LBR stacks and PEBS. Without PEBS, instruction-level samples skid onto neighbouring instructions. In your USE pass, record the interconnects and memory bus as known unknowns. ([Efficient CPU flame graphs and Off-CPU flame graphs](https://www.youtube.com/watch?v=PIJL2BGjL-4&t=3799s), 01:03:19) ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=266s), 00:04:26) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=2045s), 00:34:05)
- This matters because 90% CPU can mean about 20% retiring instructions and 70% stalled. Autoscaling on %CPU may be paying for memory bandwidth, so pair %CPU with IPC. ([CPU utilization is WRONG](https://www.youtube.com/watch?v=QkcBASKLyeU&t=60s), 00:01:00) ([CPU Utilization is Wrong](https://www.brendangregg.com/blog/2017-05-09/cpu-utilization-is-wrong.html))
- A cloud may offer no hardware PMUs (Netflix, 2014). If you need PMCs, move to a larger, dedicated or bare-metal instance, or test off-cloud. Otherwise fall back to MSRs, software events, BPF and flame graphs. (Systems Performance 2e, ch. 4 Observability Tools, 4.3.9) ([eBPF: Unlocking the Kernel](https://www.youtube.com/watch?v=Wb_vD3XZYOA&t=607s), 00:10:07)

### 4.6 Profiling without a PMU
- Without a PMU, the default cycles event fails, or perf falls back to hrtimer `cpu-clock` sampling. Pass `-e cpu-clock` explicitly; `perf record -v` prints the fallback warning. The software event does not count real cycles. ([Linux perf Examples](https://www.brendangregg.com/perf.html)) (BPF Performance Tools, ch. 6 CPUs, 6.2.4)
- Timer sampling misses code that runs with IRQs disabled, and hypervisor time is never visible. Guest flame graphs therefore understate kernel and hypervisor cost, so add hardirqs and softirqs. (BPF Performance Tools, ch. 6 CPUs, 6.2.4) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))

```sh
# group 2
# 99 Hz timer sampling: low overhead; works without PMCs
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -F 99 -e cpu-clock -a -g -- sleep 10
# traces every interrupt: overhead rises with interrupt rate
hardirqs 10 1
softirqs 10 1
rm -r "$D"
```

Reading guest profiles (details in techniques/flame-graphs):
- Frames that appear only in guests, such as virtio kicks (`iowrite16` under `vp_notify`) or `xen_hypercall*`, are virtualization overhead. Guest profiles do not carry over to bare metal. ([Linux perf Examples](https://www.brendangregg.com/perf.html)) ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html))
- A wide hypervisor plateau is an artifact, so skip to the next widest real path. If the graph looks hairy, merge it leaf-first (icicle). One case turned out to be Xen TLB flushes plus NUMA page handling. ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=980s), 00:16:20) ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY&t=1542s), 00:25:42)
- In wakeup analysis, a `swapper/N` waker with hrtimer or Xen event-channel frames is a timer interrupt. ([Off-CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/offcpuflamegraphs.html))

### 4.7 SMT, NUMA, neighbours, mitigations
- vCPUs on SMT instances are hardware threads; check threads per core with lscpu. Siblings start to contend above roughly 50% busy. ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=858s), 00:14:18) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=84s), 00:01:24)
- Prefer several single-socket instances over one two-socket instance, to avoid remote-memory hops. ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=701s), 00:11:41)
- Signs of a neighbour thrashing the caches: IPC falling over time, CPI jumping when a new workload lands, or a high context-switch rate together with microsecond on-CPU slices in cpudist. Intel CAT (4.10+) can reserve LLC space. (Systems Performance 2e, ch. 3 Operating Systems, 3.4.1) ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=431s), 00:07:11)
- Large multi-socket instances around kernel 3.13 spent about 60% of CPU in NUMA balancing. Disabling it was a stopgap, so re-evaluate rather than disabling it by default. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1846s), 00:30:46)
- KPTI cost 0.1 to 6% on Netflix cloud workloads, varying with syscall rate. PCID (4.14+, if the CPU has pcid), huge pages and fewer syscalls reduce it. (Systems Performance 2e, ch. 3 Operating Systems, 3.4.3)
- Mitigation overhead stacks across the hypervisor, microcode, KPTI and retpoline. Host patches changed EC2 overhead during 2018, so overhead can differ between instances. ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html)) ([#Linux Performance 2018 - Brendan Gregg - #Percona Live 2018](https://www.youtube.com/watch?v=3jhl0v8MuDg&t=245s), 00:04:05)

```sh
# group 1
grep -o -w -m1 pcid /proc/cpuinfo
```

```sh
# group 2
# cpudist traces scheduler switches: overhead grows with switch rate
cpudist -p PID 10 1
perf stat -e cs -a -I 1000 -- sleep 10
```

```sh
# group 3
# only when a profile shows NUMA-balancing cost
sysctl -w kernel.numa_balancing=0
# rollback: sysctl -w kernel.numa_balancing=1
```

## 5. Disks and cloud volumes

1. **Look for a throttle first:** the volume IOPS cap, and cgroup `io.max`, `io.latency` and `io.pressure`. Disk tools cannot see cloud throttling; it shows only as file system latency or in throttle counters. (Systems Performance 2e, ch. 9 Disks, 9.5.3) ([File System Latency: part 5](https://www.brendangregg.com/blog/2011-06-03/file-system-latency-part-5.html))
2. **Measure at the file system layer, where the app waits.** Block I/O is often asynchronous to the application. Start the slow-op tracer at 10 ms; in about 90% of "blame the disk" cases it printed nothing. On a badly behaving volume, raise the threshold (100 ms, then 1000 ms) until the output is readable. ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1966s), 00:32:46) ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=2068s), 00:34:28)
3. **Express FS time as a share of request or query time.** If it is under about 5%, storage is ruled out, so profile CPU next. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=2197s), 00:36:37) ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=2068s), 00:34:28)
4. **Locate the layer.** Slow at both the FS and block layers implicates the device, the volume or the path to it. Slow at the FS but fast at the block layer implicates the file system or a throttle. ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=2115s), 00:35:15)
5. **Ignore %util as a saturation signal.** Cloud volumes serve I/O in parallel. Use await, aqu-sz and latency histograms, compared against a fio baseline. (BPF Performance Tools, ch. 9 Disk I/O, 9.2.1) (Systems Performance 2e, ch. 9 Disks, 9.3.9)

Rough thresholds for slow disk I/O are above about 10 ms for enterprise storage and above about 50 ms in cloud web contexts. (Systems Performance 2e, ch. 9 Disks, 9.3.2)

```sh
# group 2
# *slower time every FS op and print only slow ones; cost rises with op rate
timeout 10 ext4slower 10
timeout 10 xfsslower 10
# per-I/O tracing: overhead rises with IOPS
biolatency -D 10 1
timeout 10 biosnoop -Q
```

Walking an outlier in biosnoop:
- Check whether the I/O's size or pattern explains the latency, for example a read queued behind a write flush. (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.3)
- If nothing completed for about the outlier's duration, suspect a stall such as hypervisor descheduling. (Systems Performance 2e, ch. 9 Disks, 9.6.7)
- If the delaying I/O belonged to another device, suspect a shared queue in the virtual storage path; a Xen guest showed one that was never identified. ([iosnoop For Linux](https://www.brendangregg.com/blog/2014-07-16/iosnoop-for-linux.html))
- Filter latency by device ID. One latency cloud on "SSD" storage came from the rotational boot disk. ([perf Heat Maps](https://www.brendangregg.com/blog/2014-07-01/perf-heat-maps.html))

Other cloud storage signals:
- Distinct latency bands near 1, 2 and 3 seconds on network-backed volumes point to packet loss on the storage network. Rare multi-second outliers vanish in averages, so use histograms. ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1704s), 00:28:24)
- If a disk metric steps up with no application change, suspect a new agent. A monitoring agent's `stat()` calls once pushed %util above 80%. ([Sudden Disk Utilization](https://www.brendangregg.com/blog/2016-09-03/sudden-disk-busy.html))
- Netflix found noisy, bimodal drive latency on some instances. Measuring each node with biolatency, evicting bad nodes, then moving to sizes with dedicated drives removed the outliers. (BPF Performance Tools, ch. 9 Disk I/O, 9.3.1)
- Low %util during heavy writes can come from write-back caching while the physical disks stay busy out of sight. SMART data and `ioerr_cnt` are usually unavailable. (Systems Performance 2e, ch. 9 Disks, 9.3.9) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2479s), 00:41:19)

## 6. Network

- Compute utilization per direction against the provider's bandwidth limit, not only against the negotiated speed. A plateau at a round number points to an instance or cloud throttle. (Systems Performance 2e, ch. 10 Network, 10.5.2) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2761s), 00:46:01)
- Latency rising while throughput holds steady suggests a throttle that is queueing packets. That throttle may be visible only from the host. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4)
- Interface error counters should read zero in cloud instances. Look at limits, retransmits and drops instead. (BPF Performance Tools, ch. 10 Networking, 10.2.5)
- High packet rates through emulated or PV NICs add per-packet overhead and jitter. Confirm that SR-IOV/ENA is in use. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- For intermittent request latency, run gethostlatency. If slowness tracks the number of concurrent lookups, suspect a resolver-side cap; in the book's case it was a per-host limit on UDP sessions. (BPF Performance Tools, ch. 10 Networking, 10.3.21)
- Run a USE checklist before packet capture. In one "network drops" case, USE revealed memory exhaustion with paging, plus disk bursts as Redis fsynced a 1 GB snapshot every five minutes. ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=761s), 00:12:41)
- Test the cloud network directly with iperf between instances on different hosts. Study the slower mode of a bimodal result. iperf's "Bandwidth" column actually reports throughput. ([Virtualization Performance: Zones, KVM, Xen](https://www.brendangregg.com/blog/2013-01-11/virtualization-performance-zones-kvm-xen.html)) (Systems Performance 2e, ch. 2 Methodologies, 2.5.19)
- For out-of-band capture, use the cloud's traffic-mirroring service instead of running tcpdump on the instance. (Systems Performance 2e, ch. 10 Network, 10.5.6)
- `xennet_poll` or `xen_evtchn_do_upcall` in retransmit stacks show traffic passing through hypervisor callbacks. If loss is widespread, consider the virtual NIC. ([Linux ftrace TCP Retransmit Tracing](https://www.brendangregg.com/blog/2014-09-06/linux-ftrace-tcp-retransmit-tracing.html)) ([Linux bcc/eBPF tcpdrop](https://www.brendangregg.com/blog/2018-05-31/linux-tcpdrop.html))

```sh
# group 1
nstat -az TcpExtListenDrops TcpExtListenOverflows
ip -s link
```

```sh
# group 2
# traces resolver calls: low overhead
timeout 10 gethostlatency
# traces retransmits only, far cheaper than packet capture
timeout 10 tcpretrans
# generates load on the link for 10 s; needs an iperf server on HOST
iperf -c HOST -t 10
```

Xen guest on EC2 (2014, xen_netfront): a driver bug with TSO, where a huge skb could span more than 16 pages (MAX_SKB_FRAGS), overflowing the driver ring buffer. The workaround was to turn TSO off. ([Kernel Line Tracing: Linux perf Rides the Rocket](https://www.brendangregg.com/blog/2014-09-11/perf-kernel-line-tracing.html))
```sh
# group 3
ethtool -K IFACE tso off
# rollback: ethtool -K IFACE tso on
```

## 7. Host side: KVM, Xen, Firecracker

Order of work for an operator:
1. Analyze physical resources as usual. (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.3)
2. Look for guests pinned at their limits, and advise them to resize. (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.3)
3. Characterize what each guest is doing from its VM exits. (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.1)
4. With authorization, log into the guest. (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.3)

- Each KVM guest is a `qemu-system-x86` process. In `pidstat -t`, threads named `CPU n/KVM` that show %guest are guest compute; other busy threads are QEMU I/O-proxy work. The `-name` argument in ps identifies the guest. (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.1)
- vCPUs are ordinary host threads, so run-queue latency on them shows contention at the host level. ([Virtualization Performance: Zones, KVM, Xen](https://www.brendangregg.com/blog/2013-01-11/virtualization-performance-zones-kvm-xen.html)) ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=2556s), 00:42:36)
- When totalling host CPU, note that guest time in /proc/stat is also counted inside user time (and guest_nice inside nice). Do not add the guest columns on top of user (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))

```sh
# group 1
pidstat -tp PID 1 5
ps -wwfp PID
```

```sh
# group 2
# exit-rate dependent; no overhead figure published; bounded
timeout 10 perf kvm stat live
runqlat -p PID 10 1
# lists the tracepoint format only; no tracing overhead
bpftrace -lv t:kvm:kvm_exit
# kvmexits.bt (BPF book) traces every exit and entry: cost grows with exit rate
timeout 10 bpftrace kvmexits.bt
```

| Exit reason | Reading |
|---|---|
| HLT | Idle vCPUs halting. It dominates exit time (about 99.6% in the book), so ignore it (BPF Performance Tools, ch. 16 Hypervisors, 16.2) |
| IO_INSTRUCTION | Virtual device I/O. Durations in milliseconds (outliers of 2 to 8 ms) suggest a slow emulation path such as QEMU (BPF Performance Tools, ch. 16 Hypervisors, 16.4.1) (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.1) |
| EPT_VIOLATION | Mostly 0.5 to 8 µs in the book's example, tail near 128 µs (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.1) |
| MSR_WRITE | Timer and APIC programming. Frequent but short (BPF Performance Tools, ch. 16 Hypervisors, 16.2) |
| EXTERNAL_INTERRUPT, PENDING_INTERRUPT | Virtual NIC or disk activity (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.1) |

- The reason table in kvmexits.bt is for Intel VMX only; AMD SVM uses different codes. The tool works only with in-kernel KVM, so if it shows nothing, trace qemu with uprobes. (BPF Performance Tools, ch. 16 Hypervisors, 16.4.1) BCC now also has a `kvmexit` tool. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- The host reads guest instruction pointers at exits but has no guest symbols or process context; using CR3 to identify the process is only a long-discussed idea. `perf kvm --guest record` needs the guest's kallsyms. (BPF Performance Tools, ch. 16 Hypervisors, 16.4.2) (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.1)
- In a host flame graph, a wide `vcpu_enter_guest` plateau is guest execution. Inspect the narrower exit paths beside it. ([CPU Flame Graphs](https://www.brendangregg.com/FlameGraphs/cpuflamegraphs.html))
- I/O through SR-IOV or pass-through does not appear in host iostat. Infer it from I/O-related PMCs. (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4)
- **Xen dom0:** in `xentop`, VBD_OO (queued block requests) is the saturation metric. `xentrace` with xenanalyze shows hypervisor scheduling. CPU used by dom0 back-ends is not charged to the guests. (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.1) (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.3)
- **Firecracker:** from the host, each microVM is one process. 200% CPU means two busy vCPUs, and you cannot see which guest processes use them. (Systems Performance 2e, ch. 11 Cloud Computing, 11.4.4)
- **Unikernels:** rebuild with frame pointers, snapshot vCPU stacks from dom0 with `xenctx -C -s MAP DOMID`, and fold the stacks into a flame graph. xenctx pauses the guest for every snapshot, so measure its impact first. ([Unikernel Profiling: Flame Graphs from dom0](https://www.brendangregg.com/blog/2016-01-27/unikernel-profiling-from-dom0.html))

## 8. Legacy Xen PV guests

These tools do nothing on Nitro or other HVM guests. If every `xen:` tracepoint reads zero, hypervisor cost is hidden inside resource latencies; compare against bare metal instead. ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2944s), 00:49:04) (BPF Performance Tools, ch. 16 Hypervisors, 16.3.5)

```sh
# group 1
grep HYP /proc/interrupts
```

```sh
# group 2
# all trace hypercall or callback paths; cost scales with their rate on busy guests
timeout 10 funccount 't:xen:*'
timeout 10 argdist -C 't:xen:xen_mc_flush():int:args->mcidx'
timeout 10 stackcount 't:xen:xen_mc_issue'
timeout 10 funclatency xen_mc_flush
timeout 10 bpftrace xenhyper.bt
timeout 10 bpftrace -e 'kprobe:xen_evtchn_do_upcall { @[comm] = count(); }'
timeout 10 funclatency xen_evtchn_do_upcall
```
- A multicall runs `xen_mc_batch`, then one `xen_mc_entry` per hypercall, then `xen_mc_issue`. The real hypercall happens only at `xen_mc_flush`, and `mcidx` = 0 means no hypercall was made. funclatency on the flush gives the guest-side hypercall latency: mostly 256 ns to 2 µs in the book, with a tail reaching 65 to 262 µs. (BPF Performance Tools, ch. 16 Hypervisors, 16.3.1)
- In the book, `sys_clone → copy_page_range → xen_set_pte_at` was the commonest multicall path in stackcount output; such stacks explain excessive multicalls. (BPF Performance Tools, ch. 16 Hypervisors, 16.3.1)
- The name table in xenhyper.bt comes from kernel headers, so update it for each kernel version. (BPF Performance Tools, ch. 16 Hypervisors, 16.3.2)
- In the book, Xen callbacks mostly hit idle swapper threads and usually took 1 to 32 µs. (BPF Performance Tools, ch. 16 Hypervisors, 16.3.3)

For unexplained jitter that comes from outside the OS, the hwlat tracer reports SMI or hypervisor gaps above 10 µs. It spins one CPU with IRQs disabled, so treat it as an experiment. (Systems Performance 2e, ch. 14 Ftrace, 14.9)
```sh
# group 3
echo hwlat > /sys/kernel/tracing/current_tracer
timeout 10 cat /sys/kernel/tracing/trace_pipe
# rollback
echo nop > /sys/kernel/tracing/current_tracer
```

## 9. Choosing and comparing instance types

- The instance type is the biggest single tunable. Choose it by the bounding resource, which you find by expert estimate, by observing a canary, or by load testing. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=443s), 00:07:23)
- Flowchart: large disk capacity needs a storage family. A disk-I/O-bound workload needs DRAM if the hourly working set can be cached, and NVMe if it cannot. Otherwise, choose between compute-optimized and memory-optimized types. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA)) ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=347s), 00:05:47)
- When ranking by price/performance, measure only at a throughput where p99 is still acceptable with headroom; otherwise the winner may be unusable. Validate on a canary or a new ASG carrying real traffic, with rollback ready. ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=708s), 00:11:48)
- Select again when the bounding resource shifts (warm-up, data growth, code change), when new generations appear, or when per-service cost creeps up. ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=746s), 00:12:26)

Comparing platforms (see methods/active-benchmarking):
- Test several instances per type and use the median. Landing on a different instance between runs counts as a changed factor. (Systems Performance 2e, ch. 12 Benchmarking, 12.1.3)
- Hold everything else equal: CPU model, LLC size, hardware generation, effective MHz, gcc and library versions, and tenancy. gcc alone shifted Dhrystone results by about 43 to 64%. (Systems Performance 2e, ch. 16 Case Study, 16.1.4) ([Compilers Love Messing With Benchmarks](https://www.brendangregg.com/blog/2014-05-02/compilers-love-messing-with-benchmarks.html))
- **Case:** a service went from 3 to 4 s on a VM to about 1 s in a container. The VM was saturated, with load 85 on 48 CPUs; IPC was 0.57 versus 1.52, and the LLC was 33 MB versus 45 MB. The new host had no neighbours, so the gain will shrink. Split traffic and run identical commands on both hosts at the same moment. (Systems Performance 2e, ch. 16 Case Study, 16.1.3) (Systems Performance 2e, ch. 16 Case Study, 16.1.5) (Systems Performance 2e, ch. 16 Case Study, 16.1.8)
- Name the limiter while the benchmark runs. A 2.6x "CPU win" was 85% one div instruction, and production spent under 1% of its cycles in div. ([Processor Benchmarking](https://www.youtube.com/watch?v=-Y4pDLhqKI4&t=186s), 00:03:06)
- Reproduce provider comparisons before believing them. Results that swing by powers of ten usually mean a reporting bug, such as dropped unit suffixes. ([Benchmarking Gone Wrong](https://www.youtube.com/watch?v=vm1GJMp0QN4&t=1335s), 00:22:15)

## 10. Base images, tools and static tuning (dated)

- Bake crisis tools into the base image and verify that they run: sysstat, BCC, bpftrace, iproute2, trace-cmd, msr-tools, and linux-tools matching the running kernel. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))
- Installing tools mid-incident fails on broken repos, egress firewalls, read-only roots or an overloaded host. One disk case was lost about five minutes before traffic moved away. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html)) ([Linux Performance Analysis: New Tools and Old Secrets](https://www.youtube.com/watch?v=R4IKeMQhM0Y&t=653s), 00:10:53)
- Kernel debuginfo is too large for fleets. On 5.x kernels, use BTF. On older kernels, run `perf probe -nv` on one host that has debuginfo and reuse the register form it prints on identical builds. ([BPF: Tracing and More](https://www.youtube.com/watch?v=JRFNIKUROPE&t=991s), 00:16:31) ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g&t=517s), 00:08:37)
- Test perf on the exact kernel on a non-production instance first. Keep always-on observability overhead at about 0.1% or less. ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo)) ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2421s), 00:40:21)
- If sys% rises after an image update, profile the affected instances. One case was an unused ZFS module burning CPU in ARC reclaim, fixed upstream by an early bail-out. ([ZFS Is Mysteriously Eating My CPU](https://www.brendangregg.com/blog/2021-09-06/zfs-is-mysteriously-eating-my-cpu.html))
- Layer tuning: generic in the base image, experimental as an optional package, workload-specific in application images. Canary each tunable, one at a time. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA))

Netflix's 2014 to 2017 EC2 tunable list was labelled "best before 2018". Do not copy it (see methods/static-tuning). ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA))

| Item then | Status now |
|---|---|
| Xen clocksource → tsc | Legacy Xen only. Nitro uses kvm-clock ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) |
| noop I/O scheduler; XFS `nobarrier` ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA)) | noop is gone and `none` is the default on 6.8 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). nobarrier was removed in 4.19 and risks data loss (not from Gregg's material: a note on later Linux changes, still to be confirmed) |
| somaxconn 1000 ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)) | The default is 4096 on 6.8, so 1000 would lower it (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). It has been 4096 since 5.4 (not from Gregg's material: a note on later Linux changes, still to be confirmed) |
| THP never (2014), madvise (2017) | Varied by workload and CPU, from about 5% less to 25% more %usr CPU (more in %sys defrag), so measure ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1751s), 00:29:11) |

## 11. Quick interpretation table

| Symptom | Check | Likely meaning |
|---|---|---|
| Slow guest, modest in-guest CPU | `%steal`, cpu.stat, runqlat | Steady steal means host contention or a cap. Rising throttle counts mean the quota ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=427s), 00:07:07) |
| Clock functions hot in profile | current_clocksource | A slow paravirtual clocksource ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1939s), 00:32:19) |
| "Identical" instances differ | turbostat MHz, CPU model, LLC | Turbo, hardware generation or a sick host ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=3047s), 00:50:47) |
| Throughput plateaus below line rate | Instance bandwidth limit, throttle counters | Apply USE to both the cap and the NIC ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=1707s), 00:28:27) |
| Tenant blames neighbours for slow queries | FS latency as a share of query time | If the share is small, profile CPU ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=2068s), 00:34:28) |
| Existing tasks slow down when a workload lands | CPI before and after | Neighbour cache interference ([PMCs on the Cloud](https://www.youtube.com/watch?v=i5Ml9uY2rBw)) |
| Team won't upgrade the kernel or runtime because it is slower | Diff the tunables | One legacy tunable often hides the gains ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=977s), 00:16:17) |
| Unexplained guest stall on KVM | Guest stacks plus host qemu and vCPU data | You need both sides ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=2574s), 00:42:54) |

## 12. Traps

- Treating virtual resources as dedicated hardware. They may be capped and contended without any sign in the guest. (BPF Performance Tools, ch. 16 Hypervisors, 16.1.2) (Systems Performance 2e, appendix A USE Method: Linux)
- Reading steal as "other tenants only". It can include I/O-proxy work done for this guest. (BPF Performance Tools, ch. 16 Hypervisors, 16.3.4)
- Reading `<not supported>` or zero PMC or RAPL fields as real values, or trusting guest flame-graph proportions for kernel or hypervisor time. ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) (BPF Performance Tools, ch. 6 CPUs, 6.2.4)
- Trying to separate device latency from hypervisor overhead inside an HVM guest. Compare with bare metal instead. (BPF Performance Tools, ch. 16 Hypervisors, 16.3.5)
- Taking the TSC or the nominal MHz as the real clock rate. ([Sloth Cloud Instance](https://www.brendangregg.com/blog/2018-05-19/sloth-cloud-instance.html))
- Treating 100% %util on a cloud volume as proof that the volume is saturated. (Systems Performance 2e, ch. 9 Disks, 9.3.9)
- Blaming invisible neighbours or a "bad instance" without data. Usually the application is at fault, although latency outliers more often come from the environment. ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1913s), 00:31:53) ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=2350s), 00:39:10)
- Assuming the cause must be inside the guest. Host, BIOS and hypervisor faults need the provider. ([Sloth Cloud Instance](https://www.brendangregg.com/blog/2018-05-19/sloth-cloud-instance.html))
- Acting on dated virtualization advice ("PV is fastest") or old bugs (KVM interrupt coalescing, the netfront TSO bug) without checking the hypervisor and kernel. ([Xen Modes: What Color Is Your Xen?](https://www.brendangregg.com/blog/2014-05-07/what-color-is-your-xen.html)) ([Solving Problems with DTrace on Any Platform](https://www.youtube.com/watch?v=7mjG3UXCZxQ&t=3821s), 01:03:41)

## Conflicts and changes
- **Steal in CPU utilization:** Systems Performance 2e appendix A (2020) computes busy time without steal, while the USE rosetta page (generated 2013) adds st to Linux CPU utilization. This file keeps the book's formula and reports steal separately. (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Rosetta Stone of Performance Checklists](https://www.brendangregg.com/USEmethod/use-rosetta.html))
- **Meaning of steal:** besides time given to other guests, the books (2019, 2020) include hypervisor and I/O-proxy work for the guest itself. This file follows them. (BPF Performance Tools, ch. 16 Hypervisors, 16.3.4) (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.2)
- **PMC availability:** none on EC2 Xen (2014 to 2015), then the architectural set via vpmu on dedicated sizes (2017), then hundreds on Nitro (2017 to 2018). The 2020 book says PMCs exist only if the hypervisor exposes them, and talks from 2021 to 2022 say many VMs are still limited. Newest view: test each instance type. ([Linux Profiling at Netflix](https://www.youtube.com/watch?v=_Ik8oiQvWgo&t=2490s), 00:41:30) ([The PMCs of EC2: Measuring IPC](https://www.brendangregg.com/blog/2017-05-04/the-pmcs-of-ec2.html)) ([AWS EC2 Virtualization 2017: Introducing Nitro](https://www.brendangregg.com/blog/2017-11-29/aws-ec2-virtualization-2017.html)) ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=1736s), 00:28:56)
- **Clocksource advice:** Netflix tuning (2015, 2017) switched to tsc. The 2021 post says AWS recommends kvm-clock on Nitro, measures it only about 20% slower, and notes that Xen pvclock lacked vDSO support while Nitro clocks are much faster. This file uses the 2021 post. ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
- **Netflix tunable list (2014 to 2017):** THP went from never to madvise. Later notes record noop→none, removal of nobarrier (4.19), the somaxconn default of 4096 (5.4) and the change to swappiness 0 (3.5). This file treats the list as historical. ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA))
- **PV versus HVM:** the 2014 post already favoured HVM with PVHVM over PV, calling "PV is fastest" obsolete; its 2017 update notes Nitro arrived instead of PVH. ([Xen Modes: What Color Is Your Xen?](https://www.brendangregg.com/blog/2014-05-07/what-color-is-your-xen.html)) The 2017 talk likewise advises HVM with PVHVM and SR-IOV, or the new C5 hypervisor. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA)) This file prefers HVM with hardware paths and Nitro. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **KVM versus zones network gap:** this file treats the large gaps measured in 2013 as historical. ([Virtualization Performance: Zones, KVM, Xen](https://www.brendangregg.com/blog/2013-01-11/virtualization-performance-zones-kvm-xen.html))
- **NUMA balancing:** the early 2016 Ubuntu Trusty (3.13) tuning list disabled it as a temporary workaround for a bug fixed in later kernels. This file re-evaluates it instead of disabling it. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1846s), 00:30:46) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0))
- **Debuginfo:** the `perf probe -nv` workaround dates from 2015 to 2016. ([Linux 4.x Tracing Tools: Using BPF Superpowers](https://www.youtube.com/watch?v=GsMs3n8CB6g&t=517s), 00:08:37) (not from Gregg's material: a note on later Linux changes, still to be confirmed) BTF replaces it (present on 6.8), and this file prefers BTF. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **KVM exit tooling:** kvmexits.bt comes from the 2019 book. BCC later added `kvmexit`, and tracepoint fields may change, so verify them on the current kernel. (BPF Performance Tools, ch. 16 Hypervisors, 16.4.1)
- **Always-on overhead target:** under 1% (2017) versus 0.1% or less (2019). This file uses the newer, stricter target. ([Linux Monitoring at Scale with eBPF](https://www.youtube.com/watch?v=44nV6Mj11uw&t=1390s), 00:23:10) ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2421s), 00:40:21)
- **Debug time for hardware VMs:** about 10x in the 2013 post versus 5 to 10x in the 2014 talk. This file states the range. ([Virtualization Performance: Zones, KVM, Xen](https://www.brendangregg.com/blog/2013-01-11/virtualization-performance-zones-kvm-xen.html)) ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=2570s), 00:42:50)
- **Turbo skew between instances:** above 10%, with about 5% host-to-host variance (2014 post), versus about 30% (2014 talks). This file says roughly 5 to 30% and says to measure. ([The MSRs of EC2](https://www.brendangregg.com/blog/2014-09-15/the-msrs-of-ec2.html)) ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=3047s), 00:50:47)
- **Container-versus-VM case figures:** the 2019 talk gives IPC of 0.56 versus 1.5, the 2020 book 0.57 versus 1.52. This file uses the book's numbers. ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=149s), 00:02:29) (Systems Performance 2e, ch. 16 Case Study, 16.1.5)
