# Static Performance Tuning

## When to load this file
Load this file in any of these situations:
- A host is slow but no resource looks busy.
- The load is gone by the time you log in, or the host was drained from service.
- The problem statement says "it was never fast".
- A new product, instance type or platform underperforms in an evaluation.
- Performance changed after an OS, kernel, microcode, image or hypervisor change.
- Two "identical" hosts perform differently.
- You are about to change, copy or approve a tunable.

## What static tuning is

- **Definition.** Static performance tuning inspects the configured state of a system at rest, not its activity. It looks for misconfiguration, degraded components and imposed limits. It is credited to Richard Elling (2000) and works on idle hosts as well as loaded ones. (Systems Performance 2e, ch. 2 Methodologies, 2.5.17) ([Linux Performance Tools 2014](https://www.brendangregg.com/blog/2014-11-22/linux-perf-tools-2014.html)) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=2843s), 00:47:23) ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1218s), 00:20:18)
- **Why it matters.** A misconfiguration can cap performance while every resource looks idle, so tools that only measure load miss this whole class of problem. Plain misconfiguration is a frequent root cause. ([Linux Performance Tools 2014](https://www.brendangregg.com/blog/2014-11-22/linux-perf-tools-2014.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1617s), 00:26:57) (Systems Performance 2e, ch. 4 Observability Tools, 4.1.1)
- **Safety.** Static tools only read configuration and should be safe in production. Tuning tools change state, and benchmarks add load that can cause contention. ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=406s), 00:06:46)
- **Four questions for every component** (Systems Performance 2e, ch. 2 Methodologies, 2.5.17):
  1. Is it sensible, or is it outdated or underpowered?
  2. Does its configuration suit this workload?
  3. Did autoconfiguration choose well?
  4. Is it degraded or in an error state?

## When to run it (check first)

| Situation | What to do | Source |
|---|---|---|
| Any new issue (Fast by Friday, Monday) | Do it in this order: problem statement, then static tuning, then "is it just load?". All of this comes before any dynamic tracing. | ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=969s), 00:16:09) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=736s), 00:12:16) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=498s), 00:08:18) ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1209s), 00:20:09) |
| "It was never fast" | Stop hunting for a regression. Check sizing and configuration instead. | ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=1324s), 00:22:04) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=885s), 00:14:45) |
| Load is gone, or the host is drained | Static checks still work because they need no load. | ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=969s), 00:16:09) ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=747s), 00:12:27) |
| Vendor or customer evaluation | Look for a wrong tunable, old firmware or an unused accelerator before any load analysis. | ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=498s), 00:08:18) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=494s), 00:08:14) |
| Freshly deployed host performs badly | Check whether it landed on older hardware or carries a forgotten CPU cap. | ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=2018s), 00:33:38) ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2201s), 00:36:41) |
| Repurposed system | Expect leftover settings from its previous workload. | (Systems Performance 2e, ch. 8 File Systems, 8.5.5) (Systems Performance 2e, ch. 9 Disks, 9.5.6) |
| After a kernel, OS, image or instance-generation change | Re-check every setting, because defaults change. | ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=191s), 00:03:11) ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) |

Ask for configuration details at the very start, because they are cheap and often solve the case. One example is double-parity RAID chosen for an unsuitable workload: it is better found early than after hours of latency analysis. (Systems Performance 2e, ch. 9 Disks, 9.5.6) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=1649s), 00:27:29)

## Procedure

1. **Record the environment** in the problem statement: software, versions, configuration and algorithms. ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=1636s), 00:27:16)
2. **Inventory each resource**: CPU, memory, file systems, disks and controllers, network, kernel, virtualization and application. Record versions, sizes, speeds and every non-default setting. (Systems Performance 2e, ch. 2 Methodologies, 2.5.17) (Systems Performance 2e, ch. 4 Observability Tools, 4.1.1)
3. **Check degraded and error states first**, because they are quick to confirm or rule out. Examples are offline CPUs, failed RAID members, a dead controller battery, SMART errors, NIC errors and duplex mismatch. (Systems Performance 2e, ch. 6 CPUs, 6.5.2) (Systems Performance 2e, ch. 9 Disks, 9.5.2) (Systems Performance 2e, ch. 10 Network, 10.5.2) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=979s), 00:16:19)
4. **Compare configuration against the workload.** Check that I/O sizes line up end to end, that caches are sized to the working set, and that thread pools suit the CPU count. (Systems Performance 2e, ch. 5 Applications, 5.4.7) ([Performance Testing the 7000 series, part 2 of 3](https://www.brendangregg.com/blog/2009-04-02/performance-testing-the-7000-series2.html))
5. **Question every non-default tunable.** Find out why it was set and whether the value was measured or guessed. Flag guessed values so later analysts do not mistake them for deliberate choices. (Systems Performance 2e, ch. 5 Applications, 5.4.7) (Systems Performance 2e, ch. 10 Network, 10.5.8) ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=436s), 00:07:16)
6. **Look for imposed limits**: cgroups, ulimits, cloud CPU quotas, bandwidth caps and I/O throttling. These are common in the cloud. (Systems Performance 2e, ch. 5 Applications, 5.4.7) (Systems Performance 2e, ch. 6 CPUs, 6.5.7) (Systems Performance 2e, ch. 9 Disks, 9.5.6) (Systems Performance 2e, ch. 10 Network, 10.5.8) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=3610s), 01:00:10)
   - In containers, read the CPU quota, memory limit and effective cpuset at every level of the process's cgroup path, not just the leaf, because a parent's limit also applies. On Kubernetes, also record the pod's requests and limits (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
7. **Look for hidden actors.** Auto-tuners such as TuneD or bpftune, and loaded BPF programs, change behavior without showing up in `top` or `ps`. ([On "AI Brendans" or "Virtual Brendans"](https://www.brendangregg.com/blog/2025-11-28/ai-virtual-brendans.html)) ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=2480s), 00:41:20)
8. **Only then change anything.** Change one setting at a time and measure before and after (see "Changing a setting" below). (Systems Performance 2e, ch. 6 CPUs, 6.6.13) ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY))

### Inventory commands

All read-only and cheap; some need root.
```sh
# group 1
uname -r
cat /proc/cmdline
lscpu
cat /proc/cpuinfo
cat /sys/devices/system/cpu/online
cat /sys/devices/system/cpu/smt/control
grep . /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor
grep . /sys/devices/system/cpu/vulnerabilities/*
grep -c pcid /proc/cpuinfo
grep -E 'CONFIG_HZ|CONFIG_NO_HZ|CONFIG_PREEMPT' /boot/config-$(uname -r)
cat /sys/devices/system/clocksource/clocksource0/current_clocksource
cat /sys/devices/system/clocksource/clocksource0/available_clocksource
journalctl -k --grep 'error|fail|throttl'
free -mw
cat /proc/swaps
cat /sys/kernel/mm/transparent_hugepage/enabled
cat /sys/kernel/mm/transparent_hugepage/defrag
grep -i huge /proc/meminfo
df -h
df -i
lsblk -o NAME,ROTA,SCHED,SIZE,MODEL
ip -s link
ip route
ip route get ADDR
ethtool IFACE
ethtool -i IFACE
ethtool -k IFACE
tc qdisc show
lsmod
lspci
systemctl list-units --type=service
```

Further inventory items come from a community static-tool list and collector (lab check pending). They cover the libraries a running process really loaded, SCSI devices, CPU and cache topology, page size and clock tick, the boot ID, cgroup limits and installed tools. The boot ID tells you whether two snapshots straddle a reboot. ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill)) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
```sh
# group 1
grep '\.so' /proc/PID/maps
getconf PAGESIZE
getconf CLK_TCK
cat /proc/sys/kernel/random/boot_id
cat /proc/PID/cgroup
cat /sys/fs/cgroup/CGROUP/memory.max
cat /sys/fs/cgroup/CGROUP/cpuset.cpus.effective
command -v perf bpftrace iostat pidstat vmstat
```

Firmware and partition inventory is read-only with negligible overhead, but these commands need root. dmidecode returns little in paravirtual and many cloud guests. ldd may invoke the binary's loader, so run it only on trusted binaries. ([Xen Feature Detection](https://www.brendangregg.com/blog/2014-05-09/xen-feature-detection.html)) (Systems Performance 2e, ch. 7 Memory, 7.5.14) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
```sh
# group 2
dmidecode
fdisk -l
ldd BINARY
lsscsi
lstopo-no-graphics
```

Tunables and limits; read-only, negligible overhead, some need root.
```sh
# group 2
sysctl vm.swappiness vm.overcommit_memory vm.min_free_kbytes vm.vfs_cache_pressure
sysctl vm.dirty_ratio vm.dirty_background_ratio vm.dirty_expire_centisecs kernel.numa_balancing kernel.task_delayacct
sysctl net.ipv4.tcp_congestion_control net.ipv4.tcp_available_congestion_control
sysctl net.ipv4.tcp_rmem net.ipv4.tcp_wmem net.core.rmem_max net.core.wmem_max
sysctl net.core.somaxconn net.ipv4.tcp_max_syn_backlog net.core.netdev_max_backlog
sysctl net.ipv4.ip_forward net.ipv4.ip_local_port_range net.ipv4.tcp_tw_reuse
cat /sys/block/DEV/queue/scheduler
cat /sys/block/DEV/queue/nr_requests
cat /sys/block/DEV/queue/read_ahead_kb
cat /sys/fs/cgroup/CGROUP/cpu.max
cat /sys/fs/cgroup/CGROUP/cpu.stat
cat /sys/fs/cgroup/CGROUP/io.max
ss -ltn
cat /etc/resolv.conf
tuned-adm active
bpftool prog show
crontab -l
```

Storage layout and state; read-only, negligible overhead, some need root.
```sh
# group 2
tune2fs -l /dev/DEV
mdadm --detail /dev/md0
blockdev --getra /dev/DEV
cat /proc/net/bonding/bond0
zpool status
zpool list -v
zfs get recordsize,atime,compression,dedup,primarycache,logbias,sync POOL/DATASET
cat /proc/spl/kstat/zfs/arcstats
```

The next block uses hardware and MSR probes. These need root. turbostat and cpupower may need the `msr` module, and hypervisors often hide MSRs from guests. Overhead is low; the sampling commands are bounded to about 10 to 15 s. ([Linux Performance Tools 2014](https://www.brendangregg.com/blog/2014-11-22/linux-perf-tools-2014.html)) (not from Gregg's material: a note on later Linux changes, still to be confirmed) On EC2, MSRs have long been enabled and give basic details such as the timestamp clock, temperature and power, while PMC availability depends on the instance type. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA))
```sh
# group 2
timeout 12 turbostat --interval 5
numactl --hardware
findmnt
cpupower frequency-info
cpupower idle-info
smartctl --all /dev/DEV
lshw
zpool iostat -v -l 1 10
zpool iostat -w
zdb -mm POOL
```

Sample `scheduler` output. The value in brackets is the one in use:
```text
[mq-deadline] kyber bfq none
```
Sample `cpu.stat` with a CPU cap that is binding. Throttling counters rising between two reads means the cap limits the workload:
```text
nr_periods 84210
nr_throttled 23177
throttled_usec 912345678
```

## Checklists by resource

### CPU
| Check | Red flag | Source |
|---|---|---|
| CPU count, cores vs hardware threads, sockets, SMT | Fewer CPUs than expected. SMT disabled as a Spectre-class mitigation changes capacity. | (Systems Performance 2e, ch. 6 CPUs, 6.5.7) ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2119s), 00:35:19) ([Computing Performance 2021: What's on the Horizon](https://www.brendangregg.com/Slides/YOW2021_ComputingPerformance.pdf)) |
| All CPUs online | Offline CPUs. The kernel may offline a CPU after correctable ECC errors. | (Systems Performance 2e, ch. 6 CPUs, 6.5.2) (BPF Performance Tools, ch. 6 CPUs, 6.1.3) |
| `model name`, `cache size`, `siblings` vs `cpu cores`, `flags`, `bugs` | Older generation deployed by mistake. "Equivalent" instance types can differ: 2.5 GHz with 33 MB LLC vs 2.3 GHz with 45 MB. | (Systems Performance 2e, ch. 16 Case Study, 16.1.4) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=2018s), 00:33:38) |
| Frequency governor | powersave or ondemand holds the clock low on lightly loaded hosts. This is OS scaling, separate from hardware turbo. | (BPF Performance Tools, ch. 6 CPUs, 6.3.7) ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY)) ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=818s), 00:13:38) |
| Real clock rate (turbostat or MSRs) | One host stuck near 130 MHz ran about 10x slower. Turbo differences reached about 30% between identical instances. | ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1567s), 00:26:07) ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=3047s), 00:50:47) |
| Thermal throttling, BIOS turbo and power settings, BIOS bugs | Throttling messages in the kernel log, turbo disabled in BIOS, known firmware bugs. | (Systems Performance 2e, ch. 6 CPUs, 6.5.1) (Systems Performance 2e, ch. 6 CPUs, 6.5.7) |
| Deep C-states | A C10 state needed 890 us to exit, causing sporadic wakeup latency on idle, latency-sensitive hosts. | (Systems Performance 2e, ch. 6 CPUs, 6.6.21) |
| Microcode, errata, mitigations, PCID | Mitigation cost grows with syscall and context-switch rate. PCID (kernel 4.14+) reduces KPTI cost. | (Systems Performance 2e, ch. 6 CPUs, 6.5.7) (Systems Performance 2e, ch. 3 Operating Systems, 3.4.3) |
| CPU caps (cgroup `cpu.max`, cloud quotas) | Rising `nr_throttled` and `throttled_usec`. | ([Systems Performance book](https://www.youtube.com/watch?v=eRstxL7gurU&t=2172s), 00:36:12) (Systems Performance 2e, ch. 6 CPUs, 6.5.7) |
| GPUs and accelerators | Present but unused. | (Systems Performance 2e, ch. 6 CPUs, 6.5.7) ([Fast by Friday: Why eBPF is Essential](https://www.youtube.com/watch?v=s1mobd8t_u0&t=498s), 00:08:18) |

`cpu MHz` in /proc/cpuinfo shows the current, possibly power-saved frequency, not the rated speed. An idle host showed about 1200 MHz. (Systems Performance 2e, ch. 16 Case Study, 16.1.4)

### Memory
| Check | Red flag | Source |
|---|---|---|
| Total RAM vs each application's configured share; DRAM type, speed, channels; memory tested | Applications sized beyond RAM; untested DIMMs; poorly populated channels. | (Systems Performance 2e, ch. 7 Memory, 7.4.7) |
| NUMA vs UMA, a NUMA-aware OS and its NUMA tunables, `numa_balancing` | High system CPU in `task_numa_*`. Balancing once cost about 60% of CPU on kernel ~3.13. | (Systems Performance 2e, ch. 7 Memory, 7.4.7) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1846s), 00:30:46) |
| Huge pages configured and actually used | THP enabled but only 4% `AnonHugePages` coverage; compaction or khugepaged latency. | (Systems Performance 2e, ch. 7 Memory, 7.4.7) ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=1106s), 00:18:26) |
| Swap and `swappiness` | No swap turns leaks into OOM kills. `swappiness=0` (kernel 3.5+) swaps only near OOM. | (Systems Performance 2e, ch. 7 Memory) ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1338s), 00:22:18) |
| `overcommit_memory` | Unexpected kills. Check this setting together with the kernel log. | ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=1874s), 00:31:14) (Systems Performance 2e, ch. 7 Memory, 7.4.7) |
| `vfs_cache_pressure`, `min_free_kbytes` | A value of 0 never reclaims dentries and inodes, leading to OOM. Lowering min_free_kbytes makes OOM come sooner. | (Systems Performance 2e, ch. 7 Memory, 7.6.1) |
| Memory allocator | The default allocator where a per-thread-caching allocator (tcmalloc or jemalloc via LD_PRELOAD) would fit. | (Systems Performance 2e, ch. 7 Memory, 7.4.7) |
| Application cache sizes | Too small gives a poor hit rate; too large causes paging. These are common big wins. | (Systems Performance 2e, ch. 7 Memory, 7.4.3) |
| /tmp on tmpfs | Working files consume RAM, which can cause paging and 10 to 100x slowdowns. | ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=1120s), 00:18:40) |
| ZFS ARC size | ARC competes with applications. Cap it with `zfs_arc_max`. | ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=1300s), 00:21:40) |
| `vm.dirty_*` vs Dirty and Writeback in /proc/meminfo | Periodic write stalls. A ratio setting and its `_bytes` counterpart are mutually exclusive. | (Systems Performance 2e, ch. 7 Memory, 7.6.1) ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) |

### File systems
| Check | Red flag | Source |
|---|---|---|
| Fullness, including inodes (`df -h`, `df -i`) | Allocators slow down as file systems fill. Thresholds depend on the file system (see Conflicts). | (BPF Performance Tools, ch. 8 File Systems, 8.2.1) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=2018s), 00:33:38) ([System Methodology: Holistic Performance Analysis on Modern Systems](https://www.youtube.com/watch?v=eO94l0aGLCA&t=3219s), 00:53:39) |
| Type, version, known bugs | An old version with known performance bugs. | (Systems Performance 2e, ch. 8 File Systems, 8.5.5) |
| Mount options: atime, data=, barriers, discard, compression, sync | atime writes on every read (relatime is the default since 2.6.30); unexpected sync options. | (Systems Performance 2e, ch. 8 File Systems, 8.8.2) (BPF Performance Tools, ch. 8 File Systems, 8.2.2) |
| Record size, end to end (application → NFS rsize/wsize → record size) | ZFS default 128K used for small random I/O; back-end reads exceed what the requests need. | (Systems Performance 2e, ch. 8 File Systems, 8.8.3) ([Performance Testing the 7000 series, part 2 of 3](https://www.brendangregg.com/blog/2009-04-02/performance-testing-the-7000-series2.html)) |
| Compression and dedup | gzip usually costs more CPU than it saves; lz4 is light. Test with realistic data, because zero-filled files flatter compression. | (Systems Performance 2e, ch. 8 File Systems, 8.8.3) ([Performance Testing the 7000 series, part 2 of 3](https://www.brendangregg.com/blog/2009-04-02/performance-testing-the-7000-series2.html)) ([DTracing the Cloud (part 2)](https://www.youtube.com/watch?v=xkDqe6rIMa0&t=2346s), 00:39:06) |
| O_SYNC/O_DSYNC use, sync policy | Durability flags nobody needs. Prefer fsync at commit points. ZFS `sync=disabled` gives up durability. | (BPF Performance Tools, ch. 8 File Systems, 8.3.14) (Systems Performance 2e, ch. 8 File Systems, 8.8.1) |
| Log device (ZFS SLOG) or external journal | Synchronous writes with no dedicated log device. | (Systems Performance 2e, ch. 8 File Systems, 8.4.5) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=1602s), 00:26:42) |
| Pool layout | A single wide RAID-Z2 stripe (about 12 disks) gives roughly one disk's random IOPS. Pooled storage does not isolate workloads. | (Systems Performance 2e, ch. 9 Disks, 9.5.6) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=1345s), 00:22:25) (Systems Performance 2e, ch. 8 File Systems, 8.4.6) |
| Pool state, fill and fragmentation | Degraded or resilvering pool. As each metaslab fills, the allocator switches it from first fit to a slower best fit, then ZFS moves to a fresh metaslab, giving square-wave performance. | ([DTracing the Cloud (part 2)](https://www.youtube.com/watch?v=xkDqe6rIMa0&t=2346s), 00:39:06) ([DTracing the Cloud (part 2)](https://www.youtube.com/watch?v=xkDqe6rIMa0&t=1370s), 00:22:50) |
| Caches (L2ARC, `primarycache`) | L2ARC does not help streaming reads or writes. Archive datasets are polluting ARC. | ([ZFS L2ARC](https://www.brendangregg.com/blog/2008-07-22/zfs-l2arc.html)) (Systems Performance 2e, ch. 8 File Systems, 8.8.3) |
| Read-ahead | Read-ahead pages first used many seconds after being read in mean read-ahead is too aggressive. Read-ahead is far less useful on SSDs. | (BPF Performance Tools, ch. 8 File Systems, 8.3.26) |

### Disks and controllers
| Check | Red flag | Source |
|---|---|---|
| Device type (`ROTA`), SMR, firmware | ROTA=1 where SSDs were expected; SMR drives under write-heavy or RAID use. | ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=831s), 00:13:51) (Systems Performance 2e, ch. 9 Disks, 9.5.6) |
| Controllers: slot speed, disks per HBA, firmware | A card in a slow slot or an overloaded HBA. | (Systems Performance 2e, ch. 9 Disks, 9.5.6) |
| Controller battery (`MegaCli -AdpAllInfo -aALL`, or storcli on newer controllers) | A failed battery forces write-through and writes slow sharply. | (Systems Performance 2e, ch. 9 Disks, 9.4.3) |
| RAID level and stripe width | Small writes on RAID-5/6 pay read-modify-write. RAID-10 suits write-heavy loads. Align stripe size to write size. | (Systems Performance 2e, ch. 9 Disks, 9.4.3) |
| I/O scheduler | Pre-5.0 names (noop, deadline, cfq) in old advice. Current choices are none, mq-deadline, bfq and kyber. | (Systems Performance 2e, ch. 9 Disks, 9.4.4) ([#Linux Performance 2018 - Brendan Gregg - #Percona Live 2018](https://www.youtube.com/watch?v=3jhl0v8MuDg&t=990s), 00:16:30) |
| `nr_requests`, `read_ahead_kb` | Readahead mismatched to the access pattern. A default jump to 2 MB cost Cassandra about 40%. | ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1775s), 00:29:35) |
| SMART and controller event logs | Grown defects; scheduled patrol reads or consistency checks. | (Systems Performance 2e, ch. 9 Disks, 9.6.12, 9.6.13) |
| Alignment and TRIM | 512e emulation may need read-modify-write to map 512-byte writes onto 4 KB sectors. Misaligned 4 KB I/O spans two sectors and inflates sector I/O. Flash needs discard or scheduled fstrim. | (Systems Performance 2e, ch. 9 Disks, 9.4.1.1) |
| cgroup `io.max`, `io.weight`, `io.latency` | A tenant throttled by its I/O limit. | (Systems Performance 2e, ch. 9 Disks, 9.5.6) ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38)) |

Disk defaults are normally sensible. Change them only when evidence supports it. (Systems Performance 2e, ch. 9 Disks, 9.9)

### Network
| Check | Red flag | Source |
|---|---|---|
| Negotiated speed, duplex, autonegotiation, error counters | 1 Gb/s on a 10 Gb/s link; half duplex; carrier or collision errors pointing at cabling or negotiation. | (Systems Performance 2e, ch. 2 Methodologies, 2.5.17) ([Linux Performance Tools 2014](https://www.brendangregg.com/blog/2014-11-22/linux-perf-tools-2014.html)) (Systems Performance 2e, ch. 10 Network, 10.3.8) |
| Routes (`ip route get ADDR`) | An unexpected gateway or egress interface. Asking the kernel avoids misreading complex tables by eye. | ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=850s), 00:14:10) (Systems Performance 2e, ch. 10 Network, 10.5.8) |
| MTU end to end | Jumbo frames not enabled on every switch in the path cause problems. Where ICMP is blocked, large packets vanish silently. | (Systems Performance 2e, ch. 10 Network, 10.3.4) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=1486s), 00:24:46) |
| Offloads (`ethtool -k`) | Untested offload paths can regress badly. Settings marked "fixed" cannot be changed. | (BPF Performance Tools, ch. 10 Networking, 10.2.7) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=915s), 00:15:15) |
| Bonding hash policy and per-link counters | Few clients hashed onto one link, because each flow is pinned to a single link. | ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=1865s), 00:31:05) ([Performance Testing the 7000 series, part 2 of 3](https://www.brendangregg.com/blog/2009-04-02/performance-testing-the-7000-series2.html)) |
| Path capacity (PCIe slot, switch backplane) | A dual-port 10 GbE card in a PCIe Gen2 x4 slot tops out near 16 Gb/s. | (Systems Performance 2e, ch. 10 Network, 10.4.2) |
| Congestion control, qdisc and pacing | Assuming Cubic without checking. BBR on kernels before about 4.13 needed the fq qdisc. | (BPF Performance Tools, ch. 10 Networking, 10.1.1) ([#Linux Performance 2018 - Brendan Gregg - #Percona Live 2018](https://www.youtube.com/watch?v=3jhl0v8MuDg&t=928s), 00:15:28) ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=1469s), 00:24:29) |
| Socket buffers | Raising min or default instead of max costs memory per connection. Verify against observed usage. | (Systems Performance 2e, ch. 10 Network, 10.8.1) (BPF Performance Tools, ch. 10 Networking, 10.3.8) |
| Listen backlog | The effective backlog is the lower of the application's `listen()` value and `somaxconn`. Send-Q in `ss -ltn` shows it. | ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1525s), 00:25:25) ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1135s), 00:18:55) |
| `ip_forward`, DNS resolver distance, firewalls, cloud bandwidth caps | Host acting as a router by mistake; remote resolver; a provider limit. | (Systems Performance 2e, ch. 10 Network, 10.5.8) |
| IRQ placement (`/proc/irq/N/smp_affinity`, irqbalance, RPS/XPS) | NIC interrupts landing on CPUs that do not suit the workload. | ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM)) |

### Kernel, mitigations, virtualization
- **Kernel version first**, because it decides which options exist. Examples: BBR 4.9, Kyber 4.12, cgroup v2 CPU controller 4.15, PSI and EDT 4.20, multi-queue block default in 5.0. Old kernels also cannot run many BCC tools. (Systems Performance 2e, ch. 3 Operating Systems, 3.4.1) ([#Linux Performance 2018 - Brendan Gregg - #Percona Live 2018](https://www.youtube.com/watch?v=3jhl0v8MuDg&t=649s), 00:10:49) ([#Linux Performance 2018 - Brendan Gregg - #Percona Live 2018](https://www.youtube.com/watch?v=3jhl0v8MuDg&t=990s), 00:16:30)
- **Boot parameters and build options**: the tick (CONFIG_HZ, NO_HZ, NO_HZ_FULL) and the preemption model. (Systems Performance 2e, ch. 3 Operating Systems, 3.2.5, 3.2.15)
- **Mitigation state.** Record the active mitigations, PCID and the THP mode, since KPTI cost depends on all three. CPUs not affected by Meltdown run without KPTI. ([#Linux Performance 2018 - Brendan Gregg - #Percona Live 2018](https://www.youtube.com/watch?v=3jhl0v8MuDg&t=447s), 00:07:27) ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo&t=2309s), 00:38:29)
- **Do not disable mitigations for speed through boot flags.** It is a security risk, and published flag lists tend to omit the kernel documentation's warnings. (Systems Performance 2e, ch. 6 CPUs, 6.9.9)
- **Clocksource.** Check it before instrumenting hot code. On Xen, the xen clocksource cost about 30% of CPU compared with tsc. ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=2454s), 00:40:54) ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1939s), 00:32:19)
- **Delay accounting** has been off by default since kernel 5.14. Enable it before relying on iotop IO% or getdelays. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Virtualization, Nitro/KVM.** Confirm virtio, ENA and NVMe drivers. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Virtualization, legacy Xen.** Confirm `xvd*` disks, `ethtool -i` driver `vif`, and the netfront and HVM callback vector lines in the boot log. ([Xen Feature Detection](https://www.brendangregg.com/blog/2014-05-09/xen-feature-detection.html))
- **Configured is not active.** `/sys/hypervisor/properties/capabilities` describes the host. Missing vmx or svm flags in a guest prove nothing. Boot messages and bound drivers show what is really active. ([Xen Feature Detection](https://www.brendangregg.com/blog/2014-05-09/xen-feature-detection.html))
- **Emulated devices and interrupts** add overhead that grows with I/O rate. Consider another instance type, image or kernel. ([Xen Feature Detection](https://www.brendangregg.com/blog/2014-05-09/xen-feature-detection.html))

### Application, build and preparation
- **Versions.** Compare application, compiler, build flags and library versions between fast and slow systems. A gcc upgrade gave up to 50%, and an OpenSSL version difference was worth 30%. ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=334s), 00:05:34) ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=1365s), 00:22:45) (Systems Performance 2e, ch. 5 Applications, 5.4.7)
- **Libraries actually loaded.** Shared objects listed in `/proc/PID/maps` (or `ldd` on a trusted binary) show which library builds a process uses (lab check pending). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill)) (Systems Performance 2e, ch. 5 Applications, 5.4.7)
- **Optimization flags.** `gcc -Q -O3 --help=optimizers` shows what an optimization level enables. Check that the build is 64-bit and uses SIMD. (Systems Performance 2e, ch. 5 Applications, 5.3.1) (Systems Performance 2e, ch. 5 Applications, 5.4.7)
- **Special modes**: a debug mode or debug build, or a degraded mode entered after an error. (Systems Performance 2e, ch. 5 Applications, 5.4.7) (Systems Performance 2e, ch. 2 Methodologies, 2.5.17)
- **Sizing**: cache sizes, thread pool size, memory allocator and large pages for the heap. (Systems Performance 2e, ch. 5 Applications, 5.4.7)
- **Background work**: low-priority work should run with a positive nice value, and backups can use the ionice idle class. Real-time classes can starve the whole host, so cap them with RLIMIT_RTTIME. (Systems Performance 2e, ch. 6 CPUs, 6.5.8) (Systems Performance 2e, ch. 9 Disks, 9.9.1)
- **Preparation is part of the static state**: debuggers installed, frame pointers, symbols and SSH access. Fedora 38+ and Ubuntu 24.04+ re-enabled frame pointers by default. ([Brendan Gregg (Intel)- ebpf keynote-eBPF Day India Workshop](https://www.youtube.com/watch?v=XsIx4lG-iTk&t=1209s), 00:20:09) ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=2668s), 00:44:28)

## Verify that a setting is really in effect

Reading back a sysctl, sysfs value or config file does not prove that the setting is active. Work through these levels:

1. **Read it back.** Configured values can fail to apply or get overwritten. ([ftrace: The Hidden Light Switch](https://www.brendangregg.com/blog/2014-08-30/ftrace-the-hidden-light-switch.html)) ([Zone examples](https://www.brendangregg.com/zones.html))
2. **Check the per-process effective value.**
   - A system-wide setting may need an application restart to apply.
   - The application may pass a smaller value of its own.
   - Example: listen backlog = min(`listen()` argument, `somaxconn`), and Send-Q on LISTEN sockets in `ss -ltn` shows it.
   ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1135s), 00:18:55) ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1313s), 00:21:53) ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1525s), 00:25:25)
3. **Check actual use.**
   - THP can be enabled while `AnonHugePages` stays tiny.
   - Changing the THP setting, or calling prctl on a running process, does not rebuild existing mappings. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=1106s), 00:18:26)
   - Restart the application, or wait for khugepaged, which collapses pages slowly.
   ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=1106s), 00:18:26) ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1672s), 00:27:52)
4. **Check an independent metric that predicts the gain**, such as TLB-miss stall cycles for huge pages, or IPC. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1597s), 00:26:37) (Systems Performance 2e, ch. 6 CPUs, 6.6.13)
5. **Check the code path.**
   - Count calls to functions specific to the chosen option, with the alternative option's functions as a control. ([ftrace: The Hidden Light Switch](https://www.brendangregg.com/blog/2014-08-30/ftrace-the-hidden-light-switch.html))
   - Steady counts that scale with I/O mean the option is active. ([ftrace: The Hidden Light Switch](https://www.brendangregg.com/blog/2014-08-30/ftrace-the-hidden-light-switch.html))
   - Zero counts for the chosen option's functions, while the alternative's functions are active, mean the option is not in use.
   ([ftrace: The Hidden Light Switch](https://www.brendangregg.com/blog/2014-08-30/ftrace-the-hidden-light-switch.html))

```sh
# group 1
grep AnonHugePages /proc/PID/smaps_rollup
ss -ltn
grep '^dd_' /sys/kernel/tracing/available_filter_functions
```

Kernel tracing, each bounded to 10 to 30 s.
- **Which funccount**: the first `funccount` is the perf-tools ftrace script ([ftrace: The Hidden Light Switch](https://www.brendangregg.com/blog/2014-08-30/ftrace-the-hidden-light-switch.html)), which works where BPF is unavailable. The second is the BCC tool. Package names and paths for BCC are covered in techniques/bcc-tools. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Other schedulers**: use `bfq_*` or `kyber_*` for those schedulers. List the names first, because compilers emit clones such as `.isra`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **argdist case**: a proposed patch to one of Netflix's runtimes would raise the socket maximum buffer size from 128 KB to 16 MB, but argdist showed the in-use maximum was already 12 MB from tuning years earlier. ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=2020s), 00:33:40)
```sh
# group 2
./funccount -i 1 -d 10 'dd_*'
funccount -i 1 -d 10 'dd_*'
bpftrace -e 'kprobe:dd_* { @[func] = count(); } interval:s:1 { print(@); clear(@); } interval:s:10 { exit(); }'
timeout 10 argdist -i 5 -H 'p::tcp_cleanup_rbuf(struct sock *sk, int copied):int:copied'
perf stat -e dTLB-load-misses -p PID -- sleep 10
perf stat -a -- sleep 10
```

If the system already runs near the value a proposed change would set, the change will not help, so skip it. ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=2062s), 00:34:22)

## Changing a setting

### Before you change anything
- **Look at the workload first.** Observation usually yields bigger wins, by finding work to remove, and it shows which tunables matter. ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=437s), 00:07:17)
- **Rank candidates by expected value** ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=2206s), 00:36:46):
  1. List the hot-path components.
  2. List only their tunables.
  3. Estimate the speedup of each.
  4. Test the highest-value one first.
- **Treat each tunable as a hypothesis**: question, hypothesis, prediction, test, analysis. Find supporting evidence first, and weigh the risk now and when the load shifts. A cheap live flip, such as the clocksource, can itself be the test. ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY)) ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
- **Tuning interfaces.** The kernel uses `sysctl` and /sys; storage uses `tune2fs`, `ionice` and `blockdev`; network uses `ethtool`, `ip` and `tc`; processes use `nice`, `taskset`, cpusets, `numactl` and `prlimit`. ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=683s), 00:11:23) ([Solaris Performance: Introduction](https://www.brendangregg.com/Slides/Sun2007_Solaris_Performance_Intro.pdf)) (Systems Performance 2e, ch. 7 Memory)
  - A community tool list adds `chcpu`, `hdparm` and `swapon` as further tuning tools (lab check pending). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
- **Measure the condition the tunable controls.**
  - Example: queue fill and drops across the fleet.
  - Raise a queue limit only for burst-driven drops. Sustained overload needs more CPU or less work per request.
  ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1231s), 00:20:31) ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1094s), 00:18:14)
- **Expect modest wins from tuning**:

| Change type | Typical size | Source |
|---|---|---|
| Kernel tunables (buffers, NUMA, writeback) | Single digits to tens of percent | ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=207s), 00:03:27) ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1168s), 00:19:28) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1376s), 00:22:56) |
| Kernel tuning for tail latency | Latency outliers cut by about 10x | ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1168s), 00:19:28) |
| Kernel bugs, disabled features | 2 to 200x | ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=229s), 00:03:49) |
| Removing application work | Multiples (2 to 10x and beyond) | ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1376s), 00:22:56) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM)) (Systems Performance 2e, ch. 2 Methodologies, 2.3.4) |

### Apply: one change, read the old value, keep the rollback
Every command below changes live state. For each one, the comment gives the "before" read and the rollback, with OLDVALUE as the value you read. Apply changes on one canary host first. Read-ahead and `nr_requests` follow the same before-read and rollback pattern. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA)) ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html))
```sh
# group 3
# before: cat /sys/block/DEV/queue/scheduler   rollback: echo OLDVALUE > /sys/block/DEV/queue/scheduler
echo mq-deadline > /sys/block/DEV/queue/scheduler
# before: sysctl net.ipv4.tcp_available_congestion_control net.ipv4.tcp_congestion_control
# rollback: sysctl -w net.ipv4.tcp_congestion_control=OLDVALUE
sysctl -w net.ipv4.tcp_congestion_control=bbr
# raise only MAX; keep MIN and DEFAULT as read   rollback: sysctl -w net.ipv4.tcp_rmem='OLDMIN OLDDEFAULT OLDMAX'
sysctl -w net.ipv4.tcp_rmem='MIN DEFAULT MAX'
# also raise the application's listen() backlog, restart it, re-check Send-Q   rollback: sysctl -w net.core.somaxconn=OLDVALUE
sysctl -w net.core.somaxconn=N
# rollback: sysctl -w kernel.task_delayacct=0
sysctl -w kernel.task_delayacct=1
# existing mappings unchanged: restart the app, then check AnonHugePages   rollback: echo OLDVALUE > the same file
echo madvise > /sys/kernel/mm/transparent_hugepage/enabled
# check the kernel log for TSC instability first   rollback: echo OLDVALUE > the same file
echo tsc > /sys/devices/system/clocksource/clocksource0/current_clocksource
# rollback: mount -o remount,OLDOPTIONS MOUNTPOINT   (relatime is the usual default)
mount -o remount,noatime MOUNTPOINT
# affects only newly written blocks   rollback: zfs inherit recordsize DATASET (or zfs set recordsize=OLDVALUE)
zfs set recordsize=8K DATASET
# rollback: zfs set compression=OLDVALUE DATASET
zfs set compression=lz4 DATASET
# whole path must support it   rollback: ip link set dev IFACE mtu OLDVALUE
ip link set dev IFACE mtu 9000
# rollback: echo OLDVALUE > /sys/module/zfs/parameters/zfs_arc_max
echo BYTES > /sys/module/zfs/parameters/zfs_arc_max
# rollback: cpupower idle-set -E
cpupower idle-set -D LATENCY_US
# rollback: renice -n OLDVALUE -p PID ; ionice -c 2 -n 4 -p PID
renice -n 10 -p PID
ionice -c 3 -p PID
# rollback: chrt -o -p 0 PID
chrt -b -p 0 PID
# rollback: modprobe -r msr
modprobe msr
```
- **Persistence.** Live changes do not survive a reboot. When a change is proven, persist it: sysctls in `/etc/sysctl.d/`, the clocksource via the `clocksource=tsc` boot parameter, cgroup limits via systemd unit properties. ([Zone examples](https://www.brendangregg.com/zones.html)) ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
- **Use the new capacity.** After raising a limit such as buffers, readahead or I/O size, retune the application so it actually uses the new capacity. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA))

### Validate and roll out
1. Measure before and after with one change at a time. A NUMA change that moved IPC from 0.72 to 0.89 matched the throughput gain. (Systems Performance 2e, ch. 6 CPUs, 6.6.13) ([Linux iosnoop Latency Heat Maps](https://www.brendangregg.com/blog/2014-07-23/linux-iosnoop-latency-heat-maps.html))
2. Confirm the mechanism, not just the result. An improvement can coincide with an unrelated state change, such as ZFS moving to a fresh metaslab. ([DTracing the Cloud (part 2)](https://www.youtube.com/watch?v=xkDqe6rIMa0&t=1503s), 00:25:03)
3. Canary one instance behind the load balancer and compare it with the fleet. Then roll out gradually and shift traffic back on regression. Microbenchmarks alone are error-prone. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=164s), 00:02:44) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
4. Layer the deployment by scope. ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1217s), 00:20:17) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA))
   - Generic tuning goes in the base image.
   - Experimental tuning goes in an optional package.
   - Workload-specific tuning goes in application images.
5. Record each change, its reason and its previous default under version control. Tie the set to the distro, kernel and instance generation. (Systems Performance 2e, ch. 2 Methodologies, 2.3.7) ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html))
6. When you compare platforms, tune every candidate for the workload with its best software stack first. Defaults on one side against tuning on the other is invalid. ([Third Stage Engineering](https://www.brendangregg.com/blog/2025-11-17/third-stage-engineering.html)) (Systems Performance 2e, ch. 3 Operating Systems, 3.6)

### Detect unexplained changes (auto-tuners, agents)
Snapshot the configuration and diff it before and after a tool runs, or against a known-good host. Expect noise from volatile sysctl entries. Record the boot ID with each snapshot so a reboot between them is not mistaken for drift (lab check pending). To watch an agent, prefer BCC `opensnoop -p PID` and `execsnoop` over high-overhead strace. ([On "AI Brendans" or "Virtual Brendans"](https://www.brendangregg.com/blog/2025-11-28/ai-virtual-brendans.html)) ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0)) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
```sh
# group 3
# writes snapshot files into the current scratch directory; rollback: rm sysctl.before sysctl.after sums.before
# overhead: sha256sum reads every file under /etc and /usr (seconds to minutes of disk I/O)
sysctl -a > sysctl.before
find /etc /usr -xdev -type f -exec sha256sum {} + > sums.before
sysctl -a > sysctl.after
diff sysctl.before sysctl.after
```

## Diagnostic patterns

| Symptom | Static check | Likely cause | Source |
|---|---|---|---|
| Throughput poor, utilization low | NIC speed and duplex, `ip route get`, fs fullness, bandwidth caps, PCIe slot | Renegotiated link, wrong gateway, cap | ([Linux Performance Tools 2014](https://www.brendangregg.com/blog/2014-11-22/linux-perf-tools-2014.html)) (Systems Performance 2e, ch. 10 Network, 10.5.8) |
| Uniform slowdown, or CPU speed varies without a load change | turbostat, governor, throttling in the kernel log | Low MHz, turbo differences, thermal limits. Doubt the system before the tool. | ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1591s), 00:26:31) ([Linux Performance Tools](https://www.youtube.com/watch?v=FJW8nGV4jxY)) (BPF Performance Tools, ch. 6 CPUs, 6.3.7) |
| Sporadic wakeup latency on an idle host | `cpupower idle-info` | Deep C-state exit latency | (Systems Performance 2e, ch. 6 CPUs, 6.6.21) |
| CPU and latency rise after an OS or kernel upgrade | Clocksource, THP mode, mitigations, PCID | Slow clocksource, compaction, KPTI | ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA)) ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo&t=2309s), 00:38:29) (Systems Performance 2e, ch. 3 Operating Systems, 3.4.3) |
| Time functions heavy in profiles; kernel entered above `[vdso]` | `current_clocksource` | The clocksource is not vDSO-capable | ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) |
| Latency spikes despite ample memory | vmstat si/so, `compact_*` in /proc/vmstat | Swappiness or THP compaction | ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)) |
| NUMA host | `kernel.numa_balancing` | Netflix disabled automatic NUMA balancing (`numa_balancing=0`) | ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)) |
| Writeback tuned away from defaults | `vm.dirty_*` vs their prior defaults | Changed writeback thresholds | ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) |
| Array writes suddenly slow | Controller battery | Fallback to write-through | (Systems Performance 2e, ch. 9 Disks, 9.4.3) |
| Random I/O behaves like a single disk | RAID layout and stripe width | Wide parity RAID | (Systems Performance 2e, ch. 9 Disks, 9.5.6) |
| Back-end reads exceed the request size | recordsize, rsize, `read_ahead_kb` vs `iostat -x` request size | Size mismatch or read-ahead amplification | ([Performance Testing the 7000 series, part 2 of 3](https://www.brendangregg.com/blog/2009-04-02/performance-testing-the-7000-series2.html)) ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)) |
| Connection drops, SYN retries, EADDRNOTAVAIL | `nstat -as` listen overflows, `ss -lnt` Recv-Q vs Send-Q, TIME_WAIT count | Backlog or port range | ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)) |
| Container slow while the host is idle | `cpu.stat` throttling, memory and I/O limits, including parent cgroups | A cgroup limit is the configured bottleneck | (Systems Performance 2e, ch. 6 CPUs, 6.5.2) (Systems Performance 2e, ch. 9 Disks, 9.5.3) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab)) |
| Gain or loss after a platform move | CPU model, LLC size, neighbors | Different hardware, not the platform itself | (Systems Performance 2e, ch. 16 Case Study, 16.1.4) |
| Behavior changed and nobody knows why | Auto-tuners, BPF programs, config diff | Hidden actor | ([On "AI Brendans" or "Virtual Brendans"](https://www.brendangregg.com/blog/2025-11-28/ai-virtual-brendans.html)) |
| Heavy interrupt or I/O overhead on a Xen guest | xvd and vif devices, callback vector line | Emulated devices or interrupts | ([Xen Feature Detection](https://www.brendangregg.com/blog/2014-05-09/xen-feature-detection.html)) |

## Field cases (lessons)
- **Clocksource (2014).** Cassandra moved to Ubuntu on Xen showed more than 30% higher CPU, with about a third of CPU in `os::javaTimeMillis`, which went through `gettimeofday`, syscall tracing and `pvclock_clocksource_read`. Switching to tsc made time reads more than 20x faster and cut write latency by 43%; flipping a live tunable was a cheap experiment. ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
- **Queue depth (2014).** Reads around 70 ms queued behind write batches. Lowering `nr_requests` from 128 to 4 shrank them; compare latency heat maps and weigh the throughput loss ([Linux iosnoop Latency Heat Maps](https://www.brendangregg.com/blog/2014-07-23/linux-iosnoop-latency-heat-maps.html)). Under blk-mq the scheduler is often the better lever. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Kyber.** It cut p99 by up to 300x at Netflix, for reads stuck behind writeback, but it is not the default scheduler. ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo&t=2855s), 00:47:35) ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=2001s), 00:33:21)
- **BBR.** About 3x CUBIC's throughput at 1% loss and no gain at 0% loss, so testing on a lossless lab network misleads. ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo&t=2767s), 00:46:07) ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=1469s), 00:24:29)
- **KPTI.** MySQL at saturation lost 27%. Measure mitigation cost at saturation, because one published figure does not transfer to your workload. ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo&t=2149s), 00:35:49) ([KPTI/KAISER Meltdown Initial Performance Regressions](https://www.brendangregg.com/blog/2018-02-09/kpti-kaiser-meltdown-performance.html))
- **Counterintuitive tunings** can genuinely help, but verify each one by experiment. Examples are fewer CPUs to relieve scaling limits, and a lower clock for memory-bound work. ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM))

## Netflix tunables over time (reference only; do not copy)
These are point-in-time snapshots from EC2, mostly Xen: Trusty (2014/2015), 2016, Xenial (2017) and Bionic (2019). Use them to learn what can be tuned, not which values to set. ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=2330s), 00:38:50) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=2657s), 00:44:17)

| Area | Setting then | Status now | Source |
|---|---|---|---|
| Scheduler | SCHED_BATCH for throughput work; higher `sched_migration_cost_ns` | That sysctl moved to debugfs in kernel 5.13 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) | ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA)) |
| VM | `swappiness=0`, often no swap | Near-OOM swapping only; many people use 1 | ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA)) |
| THP | `never` (2014, 2016), then `madvise` (2017, 2019) | The default is madvise on the lab's Ubuntu 24.04 (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). Effect ranged from about -5% to +25% CPU. (not from Gregg's material: a note on later Linux changes, still to be confirmed) | ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=2696s), 00:44:56) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1751s), 00:29:11) |
| NUMA | `numa_balancing=0` | Much improved since ~3.13; re-evaluate | ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1846s), 00:30:46) |
| Writeback | `dirty_ratio=80`, `dirty_background_ratio=5`, `dirty_expire_centisecs=12000` | Risk: long flush stalls and more data lost on a crash | ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)) |
| Mounts | `noatime`, `discard`, `nobarrier` | nobarrier only with a protected cache; XFS removed it in 4.19; fstrim often preferred | ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0)) |
| Block | noop (2014 to 2017), kyber (2019); `rq_affinity=2`; `nr_requests=256`; readahead 256 then 128 KB | noop is now `none`; NVMe often defaults to none | ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=2343s), 00:39:03) |
| Backlogs | `somaxconn` ~1024, `tcp_max_syn_backlog` ~8K, `netdev_max_backlog=5000` | Default somaxconn is 4096 since 5.4, so 1024 now lowers it (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) | ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0)) |
| TCP | 16 MB buffer max, `tcp_slow_start_after_idle=0`, `tcp_tw_reuse=1`, port range 10240-65535 | The tw_reuse default is now 2 (loopback only) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) | ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) |
| TCP, 2019 | `default_qdisc=fq`, `bbr`, `tcp_syn_retries=2`; `tcp_abort_on_overflow=1` marked "maybe" | abort_on_overflow sends resets to clients | ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0)) ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)) |
| Clocksource | `tsc` on Xen | Nitro uses kvm-clock or tsc. kvm-clock was ~20% slower in 2019, but switching needs a reason. | ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html)) |
| Other | `bpf_jit_enable=1`, `perf_event_max_stack=1000` | Many distros force the JIT on (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) | ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0)) |

## Pitfalls and anti-methods
- **Copying tunables** from the internet or another company is like taking someone else's medicine, and old lists are expired medicine. Use lists only to discover which tunables exist. (Systems Performance 2e, ch. 2 Methodologies, 2.3.7) ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=2326s), 00:38:46)
- **Drunk-man tuning.** Random changes until the symptom goes away leave unexplained settings behind, and they can fail at peak load. (Systems Performance 2e, ch. 2 Methodologies, 2.5.2) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=1065s), 00:17:45) ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=723s), 00:12:03)
- **Obscure tunables.** If you need obscure kernel tunables, suspect a defect instead. Prefer a short list of well-understood settings. ([Performance Testing the 7000 series, part 2 of 3](https://www.brendangregg.com/blog/2009-04-02/performance-testing-the-7000-series2.html))
- **Taking configured for active.** Kernel config options or host capabilities do not prove a feature is in use. ([Xen Feature Detection](https://www.brendangregg.com/blog/2014-05-09/xen-feature-detection.html))
- **Changing tunables through gdb on a production process.** It pauses the target and is usually ineffective. ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1645s), 00:27:25)
- **Prompt-only guardrails for agents.** Rules like "never drop caches" are unreliable. List commands before running them and require approval for new ones. Kernel settings such as the perf access level should never be changed automatically. ([Performance Tools and Prompts - Brendan Gregg, OpenAI](https://www.youtube.com/watch?v=RyO7vdjpfes&t=1381s), 00:23:01) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- **Unacknowledged trade-offs.** Accept each speed-for-safety trade consciously: nobarrier, huge dirty ratios, `swappiness=0`, `tcp_abort_on_overflow`, and TSC drift. ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html))
- **Disabling turbo outside benchmarks.** Do it only for repeatable benchmarks, never in production. (Systems Performance 2e, ch. 6 CPUs, 6.9.10) ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o))
- **Exclusive cpusets and CPU binding.** They take CPUs from everything else, can clash with IRQ affinity, and become stale after hardware changes. (Systems Performance 2e, ch. 6 CPUs, 6.9.7) (Systems Performance 2e, ch. 5 Applications, 5.2.7)
- **Shipping a diagnostic workaround** such as taskset pinning in place of the root-cause fix. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA))
- **Tuning TIME_WAIT** for what is usually a single-client benchmark artifact: the slowdown appears only when one client host connects to one port, while production connections are spread across many clients ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=2243s), 00:37:23). `tcp_tw_recycle` is absent on kernel 6.8. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Tuning the wrong side.** In storage tests, the server gets tuned while the clients are the bottleneck. ([Performance Testing the 7000 series, part 2 of 3](https://www.brendangregg.com/blog/2009-04-02/performance-testing-the-7000-series2.html))
- **Blanket TCP changes.** IW10 can be too aggressive on slow links, and blanket TCP_NODELAY sends more packets. (Systems Performance 2e, ch. 10 Network, 10.4.1)
- **Stale platform fixes.** Hypervisor-specific fixes go stale across generations such as Xen to Nitro. A single legacy tunable can make an upgrade look "slower", so diff settings. ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)) ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=977s), 00:16:17)
- **Missing new kernel features.** Features like BBR, Kyber and PSI arrive quietly, so skim the KernelNewbies summary for each release. ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo&t=2000s), 00:33:20) ([#Linux Performance 2018 - Brendan Gregg - #Percona Live 2018](https://www.youtube.com/watch?v=3jhl0v8MuDg&t=1176s), 00:19:36)
- **Stopping at static tuning.** It is one step; Netflix paired it with profiling and observability. For workload questions see methods/workload-characterization, and for the full agenda see methods/fast-by-friday. ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html))

## Conflicts and changes
- **When to run static tuning.** The books place it last in the CPU and file system method orders (SP2e 2020), although the disk chapter asks for configuration at the start. The talks (2023, 2025) run it on Monday, before dynamic analysis. This file follows the talks, since practice is a talk-led topic. (Systems Performance 2e, ch. 6 CPUs, 6.5) (Systems Performance 2e, ch. 8 File Systems, 8.5) (Systems Performance 2e, ch. 9 Disks, 9.5.6) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=969s), 00:16:09) ([Fast by Friday: Why Kernel Superpowers are Essential](https://www.youtube.com/watch?v=XudHNF4k_x0&t=736s), 00:12:16)
- **Load or no load.** Older sources say "without load" (2014 talk, undated keynote). SREcon26 says "with or without load". This file says it works either way. ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=2018s), 00:33:38) ([SREcon26 Europe/Middle East/Africa - Performance Prompts](https://www.youtube.com/watch?v=LWxB7kdc89k&t=1218s), 00:20:18)
- **Trusting defaults.** SP2e (2020) says disk defaults are normally sensible. The 2021 and 2022 talks warn that stock defaults may degrade untested. This file says: inspect defaults, but change one only with evidence. (Systems Performance 2e, ch. 9 Disks, 9.9) ([Computing Performance: On the Horizon](https://www.youtube.com/watch?v=5nN1wjA_S30&t=1897s), 00:31:37) ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=2681s), 00:44:41)
- **Size of kernel tuning wins.** 2 to 20% (2013); 5 to 25% on throughput and about 10x on outliers (2014); the 2015 post's best case, the clocksource fix, cut CPU usage by 30% and average app latency by 43%. This file gives a range rather than one figure. ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=207s), 00:03:27) ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1168s), 00:19:28) ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html))
- **Size of application wins.** Removing unnecessary work is put at 2 to 2000x (2013) but 2 to 10x (2015/2017). This file says "multiples, 2 to 10x and beyond". ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM)) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1376s), 00:22:56)
- **KPTI cost.** SP2e (2020) reports 0.1 to 6% on Netflix workloads. The 2018 talk measured 27% for MySQL at saturation. Both stand, because cost depends on syscall rate; newer unaffected CPUs skip KPTI. (Systems Performance 2e, ch. 3 Operating Systems, 3.4.3) ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo&t=2149s), 00:35:49)
- **Fullness threshold.** BPF (2019) gives roughly 90%. SP2e (2020) says ZFS switches to a slower free-block-finding algorithm past a pool threshold, originally 80% and later 99%. The 2014 talks give about 99%, and 2012 notes a metaslab threshold. This file says: check per file system. (BPF Performance Tools, ch. 8 File Systems, 8.2.1) (Systems Performance 2e, ch. 8 File Systems, 8.3.16) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=2018s), 00:33:38) ([DTracing the Cloud (part 2)](https://www.youtube.com/watch?v=xkDqe6rIMa0&t=1336s), 00:22:16)
- **dirty_ratio default.** SP2e lists 20 (kernel 5.3), while Netflix 2015 lists the prior value as 40. This file says: read the current value. (Systems Performance 2e, ch. 7 Memory, 7.6.1) ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html))
- **THP.** Netflix used `never` (2014, 2016) and later `madvise` (2017, 2019). The newer choice wins as a starting point, measured per workload. ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1622s), 00:27:02) ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html))
- **numa_balancing.** Netflix disabled it (2017), while SP2e (2020) shows default 1 and notes improvements since. This file says: re-evaluate, do not disable by habit. ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA&t=1846s), 00:30:46) (Systems Performance 2e, ch. 7 Memory, 7.6.1)
- **I/O schedulers.** The 2014 talk suggested noop for SSDs. The classic schedulers (noop, deadline, cfq) were removed at 5.0, replaced by none, mq-deadline, bfq and kyber. Netflix moved from noop to kyber (2019). This file uses current names. ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1804s), 00:30:04) (Systems Performance 2e, ch. 9 Disks, 9.4.4) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=2343s), 00:39:03)
- **somaxconn.** Legacy (SmartOS): the 2012 talk showed a per-process max_q of 128 as the backlog setting in effect on that platform, and it does not apply to current Linux ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38)). On Linux the default is 4096 (confirmed on 6.8) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8), and Netflix's ~1024 now lowers it. The 5.4 version is unconfirmed. (not from Gregg's material: a note on later Linux changes, still to be confirmed) This file uses the current default. ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html))
- **TIME_WAIT settings.** `tcp_tw_reuse` defaults to 2 now. `tcp_tw_recycle` was removed in 4.12. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Jumbo frame gain.** About 20% (2009 blog) vs about 30%, driver-specific (2009 talk). This file says: measure, since modern offloads change the gain. ([Performance Testing the 7000 series, part 2 of 3](https://www.brendangregg.com/blog/2009-04-02/performance-testing-the-7000-series2.html)) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=1504s), 00:25:04)
- **Clocksource.** Xen guidance from 2014 to 2017 is legacy on Nitro. The 2021 post notes kvm-clock was ~20% slower than tsc but needs a reason to switch. ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1939s), 00:32:19) ([The Speed of Time](https://www.brendangregg.com/blog/2021-09-26/the-speed-of-time.html))
- **Xen feature detection** (2014) is largely superseded by Nitro/KVM drivers. "PV beats HVM" was replaced (2017). (not from Gregg's material: a note on later Linux changes, still to be confirmed) ([How Netflix Tunes EC2 Instances for Performance](https://www.youtube.com/watch?v=89fYOo1V2pA))
- **ZFS.** LZJB (2009) gave way to lz4/zstd. OpenZFS reworked the write throttle and metaslab allocation after 2012, so old tunable names may not map. ([Performance Testing the 7000 series, part 2 of 3](https://www.brendangregg.com/blog/2009-04-02/performance-testing-the-7000-series2.html)) (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Kernel moves and defaults.** On 6.8, migration_cost_ns is in debugfs, delay accounting is off (task_delayacct = 0), swappiness 200 is accepted, and SLUB is the only allocator (no SLAB or SLOB). (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) The kernel versions of these changes (5.13, 5.14, 5.8, 6.x) are unconfirmed. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Frame pointers.** The 2014 talk assumes they are missing ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=2668s), 00:44:28). Fedora 38+ and Ubuntu 24.04+ re-enabled them. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
