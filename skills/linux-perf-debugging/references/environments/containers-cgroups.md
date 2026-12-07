# Containers and cgroups

## When to load this file
Load this file when a workload in a container, Kubernetes pod or systemd cgroup is slow, stalls, swaps, is OOM-killed or is throttled while the host looks idle. Load it too when tools run inside a container give numbers that do not match the workload. It also covers attributing host load to one tenant, profiling one container from the host, and proving or ruling out a noisy neighbor. (BPF Performance Tools, ch. 15 Containers, 15.1) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3)

## Mental model
- A container is namespaces plus cgroups. Namespaces (pid, mnt, net, uts, ipc, user, cgroup) limit what a process can see. Cgroups (cpu, memory, io, pids) limit what it can consume. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.1) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- All containers on a host share one kernel. Kata and Firecracker run their own kernel, so analyze them as VMs (see environments/cloud-and-vms). (BPF Performance Tools, ch. 15 Containers, 15.1)
- The kernel has no container ID. Infer membership from cgroup paths, cgroup IDs or namespace inodes. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.1) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac))
- CPUs, file systems and disks behave the same inside a container. What is new is cgroup software limits, which can bind before any hardware limit and which older tools do not show. (BPF Performance Tools, ch. 15 Containers, 15.1) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4)
- Containers add no inherent CPU or memory overhead. The real risk is contention between tenants for physical resources (CPU caches, TLB, interrupts) and shared kernel structures (locks, caches, queues). (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.2)
- The host operator sees every tenant, while tenants usually cannot run kernel tracing, so analysis normally happens on the host. (Systems Performance 2e, ch. 11 Cloud Computing, 11.6) ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=510s), 00:08:30)
- Kernel milestones: cgroup v2 arrived in 4.5, CFS bandwidth control in 3.2 and the v2 CPU controller in 4.15. Intel CAT (4.10) can reserve LLC space for a container. (Systems Performance 2e, ch. 3 Operating Systems, 3.2.16) (Systems Performance 2e, ch. 3 Operating Systems, 3.4.1)

## Order of work
1. Establish your position: VM host, VM guest, container host or container guest. Each position sees different data. ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=374s), 00:06:14)
2. If you start inside the container, first see the problem as the user does, then move to the host for system-wide and kernel tools. Ask for host access, because some problems cannot realistically be solved from inside. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) (Systems Performance 2e, ch. 16 Case Study, 16.1.2)
3. Rule out the host and the application first. Run the 60-second checklist on the host (methods/60s-triage) and take a CPU flame graph (techniques/flame-graphs), because most container complaints are ordinary application or hardware problems. (BPF Performance Tools, ch. 15 Containers, 15.1.3) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=748s), 00:12:28)
4. Map the container to its cgroup, PIDs and namespaces (Step 1). (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
5. Apply USE to every cgroup control (Step 2). Judge usage against soft and hard limits, not only against hardware. (BPF Performance Tools, ch. 15 Containers, 15.1) (Systems Performance 2e, appendix A USE Method: Linux) (Systems Performance 2e, ch. 2 Methodologies, 2.5.9)
6. Run per-resource tools with a per-container breakdown: runqlat --pidnss, perf --cgroup, or bpftrace keyed by cgroup. (BPF Performance Tools, ch. 15 Containers, 15.1.2)
7. If every control shows low use, no throttling and no errors, move to application latency, off-CPU and lock analysis (methods/off-cpu, resources/scheduler-and-locks) and kernel tracing from the host. ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([Container Performance Analysis at DockerCon 2017](https://www.brendangregg.com/blog/2017-05-15/container-performance-analysis-dockercon-2017.html))

## Step 1: Map the container to its cgroup, PIDs and namespaces

```sh
# group 2
# read-only queries; root is needed to list other users' namespaces; negligible overhead
grep cgroup /proc/mounts
cat /proc/PID/cgroup
grep NSpid /proc/PID/status
sudo ls -l /proc/PID/ns/ /proc/1/ns/
ls /proc/PID/root/tmp
ps -eo pid,ppid,cgroup:64,pcpu,rss,comm --sort=-pcpu
ps -eo pidns,ppid,pid,rss,pcpu,comm
lsns
awk '$1 == "NSpid:" && $3 == CONTAINERPID { print $2 }' /proc/*/status
```

```sh
# group 2
# one-shot queries to the runtime and systemd; negligible overhead, needs host access
docker inspect -f '{{.State.Pid}}' CONTAINERID
systemd-cgls --no-pager
# host binaries run inside the target's namespaces; one-shot, needs root
nsenter -t PID -u hostname
nsenter -t PID -n ip -s link
nsenter -t PID -m -p df -h
nsenter -t PID -m -p top -b -n 1
```

How to read the output:
- A single `cgroup2` mount in `/proc/mounts` means pure v2. Per-controller mounts such as `cpu,cpuacct` mean v1, where `cpuacct.*` and `throttled_time` apply. (BPF Performance Tools, ch. 15 Containers, 15.2.6) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.1)
- On v2, `/proc/PID/cgroup` is one `0::` line such as `system.slice/docker-ID.scope`. A docker or kubepods path confirms membership. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) ([Solaris to Linux Migration 2017](https://www.brendangregg.com/blog/2017-09-05/solaris-to-linux-2017.html))
- Take the cgroup path from the host. Under a private cgroup namespace the path seen inside is relative to the container's root and may be absent from the host mount (lab check pending). (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- `NSpid` lists the host PID, then the PID inside; host PID 28321 was PID 301 in the talk's example. An inner PID of 1 marks the container's init. ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=1680s), 00:28:00) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- The awk line maps a container PID to host PIDs. If several match, compare the `ns/pid` inode seen inside and outside. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- A `/proc/PID/ns` inode equal to PID 1's means that namespace is shared with the host; containers can also share with each other. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1041s), 00:17:21) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=1405s), 00:23:25)
- `ls -l /proc/PID/ns/pid` prints `pid:[inode]`, the number `runqlat --pidnss` reports. (BPF Performance Tools, ch. 15 Containers, 15.3.1)
- Pod containers usually share a network namespace, so a netns ID names a pod, not one container. (BPF Performance Tools, ch. 15 Containers, 15.1.2)
- Legacy (Solaris): `ps -Z` is zone aware; on Linux, use the ps cgroup column. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Note the storage driver and network mode (bridge, host, overlay); overlay networks have historically cost noticeably more. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=854s), 00:14:14)
- nsenter skips the container's cgroup limits and seccomp profile, so be careful what you launch; `docker exec` enters more completely. Under nsenter, top lists container processes but its header may stay host-wide. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1203s), 00:20:03) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- If the container may be compromised, inspect it with host binaries through nsenter or `/proc/PID/root`. ([Virtualization: Zones](https://www.brendangregg.com/Slides/Sun2007_Zones_Intro.pdf))

## Step 2: USE on every cgroup control

Treat each control as its own software resource, and skip any U, S or E question that makes no sense for it. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=614s), 00:10:14) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=917s), 00:15:17) ([The USE Method](https://www.brendangregg.com/usemethod.html))

| Control | v2 files (current default) | v1 files (books, 2017 talks) | Utilization / Saturation / Errors |
|---|---|---|---|
| CPU cap | `cpu.max`; `cpu.stat`: `usage_usec`, `nr_periods`, `nr_throttled`, `throttled_usec` | `cpu.cfs_quota_us`, `cpu.cfs_period_us`; `cpu.stat` `throttled_time` (ns); `cpuacct.usage` | U is usage over the cap (1 CPU of a 2-CPU cap is 50%). S is rising throttle counters and `cpu.pressure`. (BPF Performance Tools, ch. 15 Containers, 15.2.6) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=614s), 00:10:14) (Systems Performance 2e, ch. 6 CPUs, 6.6.1) |
| CPU weight | `cpu.weight` (default 100) | `cpu.shares` | U is usage against the guaranteed floor; above 100% means bursting. S is run-queue latency from busy neighbors; no direct counter. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) |
| cpuset | `cpuset.cpus.effective` | `cpuset.cpus` | S: assigned CPUs at 100% while CPUs outside the set idle. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) |
| Memory | `memory.current`, `memory.max`, `memory.high`, `memory.stat`, `memory.events`, `memory.pressure` | `memory.limit_in_bytes` (includes page cache), `memory.memsw.limit_in_bytes`, `memory.oom_control` | U is usage over the cap. S is memcg reclaim, swapping and pressure. E is oom, oom_kill and failed allocations. (Systems Performance 2e, ch. 7 Memory, 7.6.5) (Systems Performance 2e, ch. 7 Memory, 7.4.2) ([Zone examples](https://www.brendangregg.com/zones.html)) |
| Block I/O | `io.max`, `io.weight`, `io.latency`, `io.stat`, `io.pressure` | `blkio.throttle.io_serviced`, `blkio.throttle.io_service_bytes` | U is the `io.stat` rate against `io.max`. S is throttled bios and `io.pressure`. (Systems Performance 2e, ch. 9 Disks, 9.9) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.3) |
| Tasks | `pids.current`, `pids.max` | pids controller | U is `pids.current` against `pids.max`. E is fork failures. ([The USE Method](https://www.brendangregg.com/usemethod.html)) (Systems Performance 2e, appendix A USE Method: Linux) |
| Network rate | tc qdiscs, `net_cls`, `net_prio`, cgroup or tc BPF | same | S is latency rising at flat throughput, possibly visible only from the host. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.3) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4) |
| FS capacity | `df`, project quotas | same | Compare capacity with the quota. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4) |

Reading rules:
- Hard caps have direct throttle counters. Soft, work-conserving controls (CPU weight, I/O weight) bind only under host contention, so they depend on neighbor activity. ([Container Performance Analysis at DockerCon 2017](https://www.brendangregg.com/blog/2017-05-15/container-performance-analysis-dockercon-2017.html)) ([Zone examples](https://www.brendangregg.com/zones.html))
- Throttle counters are cumulative: read them at least twice and use the difference. ([Container Performance Analysis at DockerCon 2017](https://www.brendangregg.com/blog/2017-05-15/container-performance-analysis-dockercon-2017.html)) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- Per-cgroup PSI files give a direct saturation signal per container. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) Their read cost is said to be far below that of scheduler tracing. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Count OOM kills, failed allocations, fork failures and "too many open files" as Errors. ([The USE Method](https://www.brendangregg.com/usemethod.html)) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=1776s), 00:29:36)
- Global metrics miss a control engaging, so monitor each one against its limit. Alerting on a throttle rate that stays above zero for minutes is one option (lab check pending). ([Performance Analysis: new tools and concepts from the cloud 3](https://www.youtube.com/watch?v=KpHATWgSUcQ&t=482s), 00:08:02) (Systems Performance 2e, ch. 6 CPUs, 6.5.6) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))

### Hierarchy and counter hygiene
- A limit on an ancestor (pod, slice) can bind while the leaf shows no throttling. Read `cpu.max`, `memory.max` and `cpuset.cpus.effective` at every level up to the root (lab check pending). ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill)) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- A v2 cgroup directory holds `cgroup.controllers`; if it is missing, the path is wrong or the host is v1 (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- A container restart recreates its directory and resets counters. Compare the directory inode across reads and discard the interval if it changed (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- CPUs used equals the `usage_usec` delta ÷ 1,000,000 ÷ elapsed seconds, children included; compare it with quota ÷ period from `cpu.max` (lab check pending). (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- `nr_throttled/nr_periods` is the share of periods that hit the quota, not the share of CPU time lost. Do not read throttled time as a fraction of wall time (lab check pending). (BPF Performance Tools, ch. 15 Containers, 15.2.6) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- Low average CPU with many throttled periods suggests bursts hitting the quota. Confirm latency impact before changing limits. (Systems Performance 2e, ch. 6 CPUs, 6.6.16) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=1239s), 00:20:39) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))

cgroup v2 (CGROUP is the path under the mount; PARENT is the level above):

```sh
# group 1
cat /sys/fs/cgroup/CGROUP/cpu.stat
stat -c %i /sys/fs/cgroup/CGROUP
sleep 5
cat /sys/fs/cgroup/CGROUP/cpu.stat
stat -c %i /sys/fs/cgroup/CGROUP
ls /sys/fs/cgroup/CGROUP/cgroup.controllers
cat /sys/fs/cgroup/CGROUP/cpu.max /sys/fs/cgroup/CGROUP/cpu.weight
cat /sys/fs/cgroup/CGROUP/cpuset.cpus.effective
cat /sys/fs/cgroup/PARENT/cpu.max /sys/fs/cgroup/PARENT/memory.max /sys/fs/cgroup/PARENT/cpuset.cpus.effective
cat /sys/fs/cgroup/CGROUP/cpu.pressure /sys/fs/cgroup/CGROUP/memory.pressure /sys/fs/cgroup/CGROUP/io.pressure
cat /sys/fs/cgroup/CGROUP/pids.current /sys/fs/cgroup/CGROUP/pids.max
```

cgroup v1 hosts:

```sh
# group 1
cat /sys/fs/cgroup/cpu,cpuacct/CGROUP/cpu.stat
cat /sys/fs/cgroup/cpu,cpuacct/CGROUP/cpuacct.usage
cat /sys/fs/cgroup/cpu,cpuacct/CGROUP/cpuacct.usage_percpu
cat /sys/fs/cgroup/memory/CGROUP/memory.limit_in_bytes
cat /sys/fs/cgroup/blkio/CGROUP/blkio.throttle.io_serviced
```

Per-container overview from the host:

```sh
# group 2
# poll cgroup stats or the metrics server; light overhead, one or three snapshots
systemd-cgtop -b -n 3
docker stats --no-stream
crictl stats
kubectl top nodes
kubectl top pods
```

- systemd-cgtop and docker stats sum %CPU across CPUs, so over 100% is normal. docker stats also shows each container's memory usage against its limit. (BPF Performance Tools, ch. 15 Containers, 15.2.3) (BPF Performance Tools, ch. 15 Containers, 15.2.5)
- `crictl stats` serves nodes without Docker, and current kubectl reports CPU in millicores. (not from Gregg's material: a note on later Linux changes, still to be confirmed) `kubectl top` needs a metrics server; the 2019 book describes its CPU column as cumulative CPU milliseconds (see Conflicts). (BPF Performance Tools, ch. 15 Containers, 15.2.4)

## CPU: caps, shares and cpusets

### Throttling decision tree (reverse diagnosis)
List every outcome, work back to the metric that identifies each, order checks from cheapest and least ambiguous, then confirm with an experiment. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1705s), 00:28:25) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=2044s), 00:34:04)

1. Is `throttled_usec` (v2) or `throttled_time` (v1) in `cpu.stat` rising? Then the CPU cap is throttling. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac))
2. If not, is `nonvoluntary_ctxt_switches` in `/proc/PID/status` (or `pidstat -w`) rising? If not, it is not CPU-throttled: profile the application or study off-CPU time. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) ([Container Performance Analysis at DockerCon 2017](https://www.brendangregg.com/blog/2017-05-15/container-performance-analysis-dockercon-2017.html))
3. If switches rise and mpstat shows idle host CPU: cpuset CPUs at 100% mean the cpuset limits it; otherwise check affinity and interrupts preempting the tasks. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=2135s), 00:35:35)
4. If the host has no idle CPU: idle neighbors mean this container alone saturates the host; busy neighbors mean it is share-limited. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac))

Interpreting the tree:
- Share limiting has no counter; confirm it with run-queue latency per PID namespace. With idle host CPU latency stayed in low microseconds; under share contention a mode near 8-65 ms appeared. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=2165s), 00:36:05) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=2479s), 00:41:19)
- Throttled time ÷ `nr_throttled` gives the average stall per throttle event, about 52 ms in the talk. ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=1868s), 00:31:08)
- `nr_throttled/nr_periods` shows how often the quota was hit; the book's example had 74 of 507 periods throttled, totaling 3.8 s. (BPF Performance Tools, ch. 15 Containers, 15.2.6)
- Usage exactly at the cap proves nothing, since as many hot threads give the same figure. Check the throttle counter, or raise the cap and see whether usage grows. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1630s), 00:27:10)
- Throttling appears as scheduler wait, not busy CPU. Waits of 65-131 ms at about 15% CPU on a 2-CPU instance were put down to hypervisor CPU throttling: check cpu.stat and %steal. (Systems Performance 2e, ch. 3 Operating Systems, 3.4.1) (Systems Performance 2e, ch. 6 CPUs, 6.6.16)
- A tenant at its quota waits while host CPUs idle, and host vmstat r may not show it. ([Performance Analysis: new tools and concepts from the cloud 2](https://www.youtube.com/watch?v=x3bHyctjg9A&t=376s), 00:06:16)
- In thread state analysis, Runnable near 50% at moderate host CPU suggests a quota. Remove Runnable above about 10% before studying other states (methods/tsa). ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) (Systems Performance 2e, ch. 5 Applications, 5.4.5)
- Per-thread run-queue wait appears as the second field of `/proc/PID/task/TID/schedstat`, in ns; compare its rate with wall time (lab check pending). ([Virtualization Performance: Zones, KVM, Xen](https://www.brendangregg.com/blog/2013-01-11/virtualization-performance-zones-kvm-xen.html)) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
- Throttling can cut throughput as threads are added: TCP fell from 4.54 Gbit/s at 4 threads to 1.96 Gbit/s at 8. ([Virtualization Performance: Zones, KVM, Xen](https://www.brendangregg.com/blog/2013-01-11/virtualization-performance-zones-kvm-xen.html))

Example (community postmortem, lab check pending): host tools looked fine (vmstat r=3 on 8 CPUs, 48% us+sy), yet threads waited about 61% of wall time at a 150% CPU ceiling. `cpu.max` held `150000 100000`, throttling was climbing, and raising it to `400000 100000` ended the throttling. ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))

### Shares and bursting
- Ceiling: all CPUs × your shares ÷ summed shares of busy cgroups. Floor: all CPUs × your shares ÷ all shares on the system. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.3) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=350s), 00:05:50)
- Example: A has 10 shares, B has 30. With only those busy, A gets 25%; with all 100 shares busy, 10%; alone, up to 100%. A 20% cap narrows A to 10-20%. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.3)
- A container measured while borrowing idle neighbor CPU can later run much slower by design; in the book's example, a container with 10 of 100 shares drops from 100% to 10% CPU. A regression with no code change may be lost headroom. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.3) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac))
- Falling utilization with worse performance can mean a neighbor took your headroom, so show share or burst context next to utilization. ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=679s), 00:11:19)
- If a tenant's observed fraction matches its weight against the busy cgroups, that is policy, not a fault. ([Virtualization: Zones](https://www.brendangregg.com/Slides/Sun2007_Zones_Intro.pdf))

### cpusets, pinning, other limits
- Exclusive cpusets aid cache warmth and NUMA locality but take CPU from everyone else, and interrupts can still land there via irqbalance or smp_affinity. (Systems Performance 2e, ch. 6 CPUs, 6.5.10)
- On shared hosts, tenants can pin to the same CPUs while others idle, and pins can clash with IRQ affinity. Check balance with `mpstat -P ALL` or `runqlen -C`. (Systems Performance 2e, ch. 5 Applications, 5.2.7) (BPF Performance Tools, ch. 6 CPUs, 6.2.1)
- Fixed CPU sets give predictability but waste idle capacity; weights are work-conserving and suit tenants outnumbering CPUs. ([Zone examples](https://www.brendangregg.com/zones.html)) ([Virtualization: Zones](https://www.brendangregg.com/Slides/Sun2007_Zones_Intro.pdf))
- Give the admin or system slice enough weight, or shells and monitoring starve when tenants saturate the host. ([Zone examples](https://www.brendangregg.com/zones.html))
- Repeated KILL-signal deaths of one process can mean the provider enforces a CPU-time limit, like an OOM killer for CPU, not throttling. ([A New, Static, Blog](https://www.brendangregg.com/blog/2014-04-20/a-new-static-blog.html))
- If taskset is refused or confined inside a container, profile on one core using the workload's own single-thread option and note it (lab check pending). ([intel/intel-performance-skills](https://github.com/intel/intel-performance-skills))

```sh
# group 1
grep ctxt_switches /proc/PID/status
cat /proc/PID/task/TID/schedstat
mpstat -P ALL 1 5
pidstat -w 1 5
taskset -cp PID
cat /proc/PID/limits
```

On Ubuntu, BCC tools carry a -bpfcc suffix (runqlat-bpfcc).

```sh
# group 2
# runqlat traces every wakeup and switch: noticeable overhead on busy hosts; one 10 s interval
runqlat --pidnss -m 10 1
runqlat -p PID 10 1
# runqlen samples at 99 Hz: fixed, negligible overhead
runqlen -C 10 1
# per-second context switch counts for one PID; low overhead
perf stat -e cs -p PID -I 1000 -- sleep 10
```

- runqlat cost grows with scheduler event rate, which can pass 1M and reach about 10M events/s. Keep runs short and fall back to runqlen if events are lost. (BPF Performance Tools, ch. 6 CPUs, 6.3.3) ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2376s), 00:39:36)

## Memory limits
- Inside a container, `free` and `/proc/meminfo` show the host. The real ceiling is `memory.max`/`memory.high` (v2) or `limit_in_bytes` and memsw (v1). (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4)
- A container can swap or be OOM-killed while the host has free RAM, and cap-forced paging can leave global scan and swap metrics quiet. (Systems Performance 2e, ch. 7 Memory, 7.4.2) ([Performance Analysis: new tools and concepts from the cloud 3](https://www.youtube.com/watch?v=KpHATWgSUcQ&t=394s), 00:06:34)
- On v2, reaching `memory.max` without enough reclaimable memory ends in an OOM kill; `memory.high` throttles instead. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- On v1, `memory.limit_in_bytes` includes page cache, so cached file data is charged to the container. (Systems Performance 2e, ch. 7 Memory, 7.6.5)
- Read `memory.events` (high, max, oom, oom_kill), `memory.stat` (pgscan, pgsteal, pgmajfault, workingset_refault), `memory.pressure` and the kernel log. ([Zone examples](https://www.brendangregg.com/zones.html)) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- RSS pinned at the cap while VSZ grows means the cap evicts pages, adding swap-in latency. ([Zone examples](https://www.brendangregg.com/zones.html))
- A heap sized above the limit causes anonymous paging; fix the setting and re-measure first. Runtimes sizing heaps from host resources oversize them; JDK 10+ and 8u191+ detect limits. ([The TSA Method](https://www.brendangregg.com/tsamethod.html)) (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- In book tool vmscan, M-RECLAIMms above zero means a cgroup is at its limit and its tasks stall in reclaim. (BPF Performance Tools, ch. 7 Memory, 7.3.8)
- Per-cgroup working set can be estimated with `/proc/kpagecgroup` and page_idle (4.3+); it is experimental with about 5% latency cost, so lab-test it (resources/memory). ([How To Measure the Working Set Size on Linux](https://www.brendangregg.com/blog/2018-01-17/measure-working-set-size.html)) ([Working Set Size Estimation](https://www.brendangregg.com/wss.html))

```sh
# group 1
cat /sys/fs/cgroup/CGROUP/memory.current /sys/fs/cgroup/CGROUP/memory.max /sys/fs/cgroup/CGROUP/memory.high
cat /sys/fs/cgroup/CGROUP/memory.events
cat /sys/fs/cgroup/CGROUP/memory.stat
cat /sys/fs/cgroup/CGROUP/memory.swap.current
journalctl -k -g oom --since "1 hour ago"
grep mem_cgroup_swapout /proc/kallsyms
```

```sh
# group 2
# memcg swap-outs by cgroup via mem_cgroup_swapout(); low overhead unless swapping is heavy; stops after 10 s
bpftrace -e 'kprobe:mem_cgroup_swapout { @[cgroup, comm] = count(); } interval:s:10 { exit(); }'
```

## Disk I/O limits and overlayfs
- Inside a container, `iostat` shows host devices, and 100% `%util` may be entirely other tenants. Read `io.stat` (v1: `blkio.throttle.io_serviced`) twice for a rate. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.3)
- Cgroup I/O counters plateauing at the configured throttle rate, often a suspiciously round number, mean throttle-limited I/O. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4)
- Throttling latency is invisible in device metrics. (not from Gregg's material: a note on later Linux changes, still to be confirmed) With slow file system calls on healthy disks, check `io.max`, `io.stat` and `io.pressure`; all three files are present in cgroups on kernel 6.8. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Measure latency at the file system layer: if `ext4slower 1` shows few slow operations over minutes, the storage stack is cleared. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=906s), 00:15:06) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=1359s), 00:22:39)
- Book tool `blkthrot.bt` counts throttled and unthrottled bios per blk cgroup ID at minimal cost; throttled counts mean io.max or blkio delays. (BPF Performance Tools, ch. 15 Containers, 15.3.3)
- Book tool `overlayfs.bt PIDNS` (4.19+, which added `ovl_read_iter` and `ovl_write_iter`) gives overlay read and write latency for one PID namespace; the book's example shows reads mostly at 16-64 microseconds. (BPF Performance Tools, ch. 15 Containers, 15.3.4)
- For overlayfs internals, count active `ovl_*` functions, then put a stack-traced kprobe on one, such as `ovl_fill_merge`. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=2411s), 00:40:11)
- Overlayfs and bridge cost is negligible below about 1000 IOPS, and tenants on one image share page cache for lower layers. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.2) ([Virtualization: Zones](https://www.brendangregg.com/Slides/Sun2007_Zones_Intro.pdf))
- CPU shares do not isolate disk or interrupt contention: check `iostat -x` and mpstat %irq and %soft. ([Zone examples](https://www.brendangregg.com/zones.html))
- As of the 2020 book, Kubernetes did not limit block I/O, so look for noisy neighbors on node disks. (Systems Performance 2e, ch. 11 Cloud Computing, 11.1.6)
- Book tools pidnss.bt, blkthrot.bt and overlayfs.bt use kprobes, and the ovl functions that overlayfs.bt traces appeared only in 4.19. (BPF Performance Tools, ch. 15 Containers, 15.3)

```sh
# group 1
cat /sys/fs/cgroup/CGROUP/io.max /sys/fs/cgroup/CGROUP/io.stat /sys/fs/cgroup/CGROUP/io.pressure
cat /proc/pressure/io
iostat -xz 1 5
```

```sh
# group 2
# ext4 ops over 1 ms; overhead scales with file system op rate
timeout -s INT 10 ext4slower 1
# throttled vs unthrottled bios per blk cgroup; minimal overhead (book tool)
timeout -s INT 10 bpftrace blkthrot.bt
# overlay latency for one PID namespace; overhead scales with I/O rate (book tool)
timeout -s INT 10 bpftrace overlayfs.bt PIDNS
# in-kernel function counts (perf-tools), then one stack-traced kprobe; keep short at high rates
funccount -d 10 'ovl_*'
kprobe -s -d 5 p:ovl_fill_merge
```

For general disk analysis, see resources/disk-and-fs.

## Network controls
- Interface and TCP counters in a network namespace belong to the container, and `sar -n DEV,TCP` and tcpdump there are scoped to it; neighbor traffic needs the host. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.1)
- Rate controls include tc qdiscs such as tbf (used by the CNI bandwidth plugin), net_cls, net_prio, and BPF on cgroups, XDP or tc, as in Cilium. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.3)
- Latency rising at steady throughput suggests a rate limit queueing packets; apply USE to the cap, not only the NIC. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=1724s), 00:28:44)
- Containers add no intrinsic I/O overhead, but optional extras such as a firewall on network I/O or mounting file systems via lofs can add cost. ([Virtualization Performance: Zones, KVM, Xen](https://www.brendangregg.com/blog/2013-01-11/virtualization-performance-zones-kvm-xen.html)) ([AWS EC2 Virtualization 2017: Introducing Nitro](https://www.brendangregg.com/blog/2017-11-29/aws-ec2-virtualization-2017.html))

```sh
# group 1
tc -s qdisc show
```

```sh
# group 2
# packet capture in the container netns; per-packet cost; stops after 100 packets or 10 s, whichever comes first
sudo timeout 10 nsenter -t PID -n tcpdump -i eth0 -c 100
```

For deeper network analysis, see resources/network.

## Profiling and tracing one container from the host

### Privileges
- BPF tracing needs root or CAP_SYS_ADMIN, and containers and Kubernetes may need extra settings before eBPF and tracing work. CAP_BPF and CAP_PERFMON exist since 5.8, but unprivileged BPF is often off and portable tools need BTF, so trace from the host. (BPF Performance Tools, ch. 15 Containers, 15.1.2) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70)) ([Computing Performance 2021: What's on the Horizon](https://www.brendangregg.com/Slides/YOW2021_ComputingPerformance.pdf))
- Confirm before any incident that eBPF tracing is allowed in your environment, and prebuild a privileged debug image with perf, BCC, bpftrace and sysstat that can join a target's namespaces. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=734s), 00:12:14) (Systems Performance 2e, ch. 4 Observability Tools, 4.1.2)
- Tenants usually cannot trace kernel internals, so if tracing fails in a tenant, have the host operator run the kernel tracing on its behalf. ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38))
- In 2017, Docker's default seccomp profile blocked `perf_event_open`; `strace -fp` from the host showed it, and lowering perf_event_paranoid did not help. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=2334s), 00:38:54)
- Even working perf inside a container sees all CPUs and other tenants, which is a security problem and wrong data for the tenant. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac))
- Tenants can still trace their own processes and syscalls, and can view heat maps the operator provides. ([DTracing the Cloud (part 2)](https://www.youtube.com/watch?v=xkDqe6rIMa0)) Without tracing rights, tenants can use application metrics, uprobes or USDT on their own processes, or costly `strace -T`. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

```sh
# group 1
cat /proc/sys/kernel/perf_event_paranoid
cat /proc/sys/kernel/kptr_restrict
cat /proc/sys/kernel/unprivileged_bpf_disabled
grep Cap /proc/PID/status
ls /sys/kernel/btf/vmlinux
```

### perf
- `perf record` and `perf stat` take `-G`/`--cgroup` with `-a`; the path is relative to the cgroup mount, unlike the book's v1 `perf_event` path. (Systems Performance 2e, ch. 13 perf, 13.9.1) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=1830s), 00:30:30) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=1372s), 00:22:52)
- `-G` was unreliable in 2017; on shared hosts cross-check with `-p` to keep other containers out. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) (Systems Performance 2e, ch. 16 Case Study, 16.1.6)
- Since about 4.14 perf is namespace-aware and usually resolves container binaries from the host. (not from Gregg's material: a note on later Linux changes, still to be confirmed) ([Visualizing Performance: The Developers' Guide to Flame Graphs](https://www.youtube.com/watch?v=VMpTU15rIZY))
- JIT runtimes write `/tmp/perf-PID.map` inside the container under the container PID. Copy it via `/proc/PID/root` and rename it to the host PID, or use namespace-aware perf. Java also needs `-XX:+PreserveFramePointer`. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=1699s), 00:28:19)
- A statically linked perf can be copied into containers (techniques/perf). ([Linux perf Examples](https://www.brendangregg.com/perf.html))

```sh
# group 2
# 99 Hz sampling of one cgroup, low overhead; writes $D/perf.data
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -F 99 -g -e cpu-clock --cgroup=CGROUP -a -- sleep 10
perf stat -a -e task-clock,cycles -G CGROUP -- sleep 10
# fallback when -G misbehaves
perf record -o $D/perf.data -F 99 -g -p PID -- sleep 10
rm -r "$D"
```

### bpftrace and BCC
- BCC and bpftrace see the whole host, so filter by PID or cgroup; many BCC tools take `--cgroupmap`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- In bpftrace, key by the `cgroup` builtin or filter with `cgroupid("/sys/fs/cgroup/PATH")` on pure v2 hosts. (BPF Performance Tools, ch. 15 Containers, 15.4) (BPF Performance Tools, appendix B bpftrace Cheat Sheet)
- A single-PID filter, like kubectl-trace's `$container_pid`, misses the children of an init process or forking server; map PIDs to their parent PIDs. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.4.2)
- An expensive program run through kubectl-trace slows the whole node and every pod on it. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.4.1)

```sh
# group 2
# 99 Hz on-CPU samples by cgroup and process; low overhead
bpftrace -e 'profile:hz:99 { @[cgroup, comm] = count(); } interval:s:10 { exit(); }'
# syscall counts for one cgroup; overhead scales with syscall rate
bpftrace -e 'tracepoint:raw_syscalls:sys_enter /cgroup == cgroupid("/sys/fs/cgroup/CGROUP")/ { @[comm] = count(); } interval:s:10 { exit(); }'
# files opened by one cgroup; older bpftrace needs args->filename
bpftrace -e 'tracepoint:syscalls:sys_enter_openat /cgroup == cgroupid("/sys/fs/cgroup/CGROUP")/ { printf("%s\n", str(args.filename)); } interval:s:10 { exit(); }'
# clone calls by UTS nodename (often the container name); low overhead
bpftrace -e 'tracepoint:syscalls:sys_enter_clone { @[((struct task_struct *)curtask)->nsproxy->uts_ns->name.nodename] = count(); } interval:s:10 { exit(); }'
```

### Attribution proxies

| Proxy | How to get it | Caveat |
|---|---|---|
| cgroup ID | bpftrace `cgroup`, `bpf_get_current_cgroup_id()` (4.18+), `blkcg->css.id` | Sturdiest choice on v2 hosts. (BPF Performance Tools, ch. 15 Containers, 15.3.3) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) |
| PID namespace | `curtask->nsproxy->pid_ns_for_children->ns.inum`; `bpf_get_ns_current_pid_tgid()` (5.7+) | Differs after setns or unshare. (not from Gregg's material: a note on later Linux changes, still to be confirmed) On 6.8 bpftrace printed the inode as -268435460; read as unsigned it is 4026531836, equal to `pid:[4026531836]` of PID 1, so compare as unsigned. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |
| UTS nodename | `curtask->nsproxy->uts_ns->name.nodename` | Valid only if the runtime sets it. (BPF Performance Tools, ch. 15 Containers, 15.1.2) |
| Network namespace | netns inode | Identifies a pod. (BPF Performance Tools, ch. 15 Containers, 15.1.2) |

curtask proxies hold only in process context; in IRQ or softirq context, such as packet receive or disk completion, curtask is an unrelated task. (BPF Performance Tools, ch. 15 Containers, 15.1.2) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)

### Container-specific BPF tools
- Book tool `pidnss.bt` counts switches between different PID namespaces: high counts involving the victim confirm CPU sharing, low counts rule it out. (BPF Performance Tools, ch. 15 Containers, 15.3.2)
- Book tool pidnss.bt uses a kprobe on `finish_task_switch`, and the book expects its overhead to be significant for busy I/O workloads. (BPF Performance Tools, ch. 15 Containers, 15.3.2)
- execsnoop and exitsnoop expose slow container startup, crash-looping start scripts and short-lived processes from co-tenants. (BPF Performance Tools, ch. 6 CPUs, 6.3.1) ([Colony Graphs: Process Execution](https://www.brendangregg.com/ColonyGraphs/execution.html)) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=1799s), 00:29:59)
- Tracepoints `cgroup:cgroup_setup_root` and `cgroup:cgroup_attach_task` help debug container startup. (BPF Performance Tools, ch. 15 Containers, 15.1.1)
- If an app fails only in a restricted container, run `capable -p PID -v -K` over the failing step. Check the audit flag and stack first, since `security_vm_enough_memory_mm` checks are heuristics. (BPF Performance Tools, ch. 11 Security, 11.2.11) ([Linux bcc Tracing Security Capabilities](https://www.brendangregg.com/blog/2016-10-01/linux-bcc-security-capabilities.html)) ([iovisor/bcc](https://github.com/iovisor/bcc), man/man8/capable.8)
- To gauge container overhead, zoom into cgroup, overlayfs and network frames of a host flame graph; at Netflix it was well under 0.1%. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=1849s), 00:30:49)

```sh
# group 2
# cross-namespace context switches; per-switch cost, short runs only (book tool)
timeout -s INT 10 bpftrace pidnss.bt
# exec and exit tracing; cheap because exec rates are low
timeout -s INT 10 execsnoop -t
timeout -s INT 10 exitsnoop
# capability checks with kernel stacks; negligible overhead
timeout -s INT 10 capable -p PID -v -K
```

## Noisy neighbors and shared-kernel contention
- Blaming what you cannot see is an anti-method: one customer spent months blaming neighbors while the cause was CPU time in table joins (methods/anti-methods). ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=2358s), 00:39:18) ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg))
- Measure your own file system latency and CPU profile first, and bring latency evidence or provider metrics. ([Performance Analysis: new tools and concepts from the cloud 3](https://www.youtube.com/watch?v=KpHATWgSUcQ&t=840s), 00:14:00) (Systems Performance 2e, ch. 11 Cloud Computing, 11.2.4.3)
- To prove CPU competition, combine `runqlat --pidnss`, pidnss.bt switch counts and cpu.stat throttle counters. (BPF Performance Tools, ch. 15 Containers, 15.1.1)
- Containers load the shared kernel much harder; book examples are dcache effects on lstat latency and posix_fadvise becoming a bottleneck. If slowdowns track certain neighbors, trace syscall latency from the host. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.2)
- A neighbor or management daemon can stall a workload through a shared kernel lock using little CPU. Look in offcputime for mmap, munmap or page-fault stacks. ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=810s), 00:13:30) The mmap_lock tracepoints are present on kernel 6.8. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- One-second CPU averages hide 10-100 ms bursts and gaps; sample at 99 Hz and bucket by sub-second offset before declaring a starved tenant had idle CPU. ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=1239s), 00:20:39) ([Visualizations](https://www.youtube.com/watch?v=XD5hdaWnQM4&t=696s), 00:11:36)
- Take one `ps` snapshot per physical host with a cgroup or pidns column to map every process back to its container. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Stuck chains, such as cron jobs blocked on an unreachable LDAP server, can pile up until `pids.max` is hit. ([Colony Graphs: Visualizing the Cloud](https://www.brendangregg.com/ColonyGraphs/cloud.html))

```sh
# group 2
# blocked stacks for one PID; traces context switches, can be costly on busy hosts
offcputime -p PID 10
# sub-second on-CPU offsets by process (10 ms buckets) at 99 Hz; cheap; stops after 10 s
bpftrace -e 'profile:hz:99 { @[comm, (nsecs % 1000000000) / 10000000] = count(); } interval:s:1 { print(@); clear(@); } interval:s:10 { exit(); }'
```

## In-container tools: what they really measure

| Tool inside a container | Reports | Use instead |
|---|---|---|
| `uptime`, load average | Host | `cpu.stat`, `cpu.pressure`. (BPF Performance Tools, ch. 15 Containers, 15.2.2) ([Zone examples](https://www.brendangregg.com/zones.html)) |
| `top` | Host header, container processes | docker stats or systemd-cgtop on the host. (BPF Performance Tools, ch. 15 Containers, 15.2.2) |
| `mpstat`, `vmstat` | Host CPUs and memory | cgroup CPU files. (BPF Performance Tools, ch. 15 Containers, 15.2.2) |
| `free`, `/proc/meminfo` | Host memory | `memory.current` against `memory.max`. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4) |
| `iostat` | Host devices | `io.stat`, `pidstat -d`. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.3) |
| `ps`, `pidstat`, `sar -n DEV,TCP`, `tcpdump` | Container | Fine as is. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.1) |
| `dmesg`, `perf` | dmesg fails; perf fails or sees other tenants | Run them on the host. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.1) |

LXCFS can supply container-scoped /proc files; a kernel metrics namespace was proposed but never merged. (not from Gregg's material: a note on later Linux changes, still to be confirmed) (BPF Performance Tools, ch. 15 Containers, 15.2.2)

If you can only collect from inside, label each number as host-wide or container-scoped and request host access for the rest. (Systems Performance 2e, ch. 16 Case Study, 16.1.2) (Systems Performance 2e, appendix D Solutions to Selected Exercises)

## Diagnostic patterns

| Symptom | Check | Conclusion |
|---|---|---|
| Container slow, host CPUs not saturated | `cpu.stat` read twice | Rising throttle counters mean the quota binds; raise it or fix the flame-graph hot spot. (BPF Performance Tools, ch. 15 Containers, 15.2.6) (Systems Performance 2e, ch. 6 CPUs, 6.6.16) |
| One container slow, others fine | `runqlat --pidnss -m` | A high-latency mode means it waits for CPU, via its quota or neighbors. (BPF Performance Tools, ch. 15 Containers, 15.3.1) |
| Leaf `cpu.stat` clean, yet threads wait | Parent `cpu.max`, `cpuset.cpus.effective` | An ancestor limit binds (lab check pending). ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill)) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab)) |
| High load in uptime, nothing busy in pidstat | Host view, systemd-cgtop | The load belongs to neighbors. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) |
| free shows gigabytes, yet processes are killed | `memory.max`, `memory.events`, kernel log | The cgroup limit is exhausted, not the host. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) (Systems Performance 2e, ch. 7 Memory, 7.3.2) |
| iostat shows traffic, pidstat -d none | Host `io.stat` per cgroup | Neighbor I/O on host-wide device stats. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) |
| Disk I/O slow, device latency normal | `io.max`, `io.stat`, blkthrot.bt | Cgroup I/O throttling. (BPF Performance Tools, ch. 15 Containers, 15.3.3) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4) |
| Utilization down, performance worse, no code change | Neighbor activity, share math | Lost bursting headroom; policy. ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=679s), 00:11:19) |
| Benchmark flat or capped at a round number | Throttle counters during the run | It measures a software control. ([Active Benchmarking](https://www.brendangregg.com/activebenchmarking.html)) ([Active Benchmarking: bonnie++](https://www.brendangregg.com/ActiveBenchmarking/bonnie++.html)) |
| Fork failures, many sleeping processes | `pids.current` against `pids.max` | The pids limit is reached. ([Colony Graphs: Visualizing the Cloud](https://www.brendangregg.com/ColonyGraphs/cloud.html)) |

## Changing limits and verifying controls
1. Read the live value, since a config file proves nothing, and confirm membership in `/proc/PID/cgroup`. ([Zone examples](https://www.brendangregg.com/zones.html))
2. To prove a cap binds, raise it and see whether usage grows. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac&t=1630s), 00:27:10)
3. Load all tenants at once and compare the split with the intended ratio. Legacy (Solaris): a Zones test gave about 59/30/10% for 30/15/5 shares. ([Zone examples](https://www.brendangregg.com/zones.html))
4. Stop the other tenants and confirm the busy one absorbs idle capacity, showing the control is work-conserving. ([Zone examples](https://www.brendangregg.com/zones.html))
5. Recheck membership after systemd or orchestrator changes. Raw cgroupfs writes vanish at reboot; attach controls to the service unit, not a user. ([Zone examples](https://www.brendangregg.com/zones.html))

In the book, the CFQ scheduler is what lets ionice set I/O classes and priorities. (Systems Performance 2e, ch. 9 Disks, 9.4.4)

```sh
# group 3
# Experiment: lift the v2 CPU cap. Save first: cat /sys/fs/cgroup/CGROUP/cpu.max
echo "max 100000" > /sys/fs/cgroup/CGROUP/cpu.max
# Rollback: echo "OLDQUOTA OLDPERIOD" > /sys/fs/cgroup/CGROUP/cpu.max
```

```sh
# group 3
# Unit-scoped and persistent. Save first: systemctl show UNIT -p CPUWeight -p MemoryHigh
systemctl set-property UNIT CPUWeight=200
systemctl set-property UNIT MemoryHigh=4G
# Rollback: systemctl set-property UNIT CPUWeight=OLDVALUE MemoryHigh=OLDVALUE
```

```sh
# group 3
# Lower a batch job's I/O priority. Save first: ionice -p PID
ionice -c 3 -p PID
# Rollback: ionice -c OLDCLASS -n OLDLEVEL -p PID
```

```sh
# group 3
# Load for control verification; adds real CPU load on a shared host; use an approved window
stress-ng --cpu 4 --timeout 60
# Rollback: ends after 60 s; stop early with Ctrl-C
```

## Traps
- Blaming the container layer first, when most issues are application or hardware problems. (BPF Performance Tools, ch. 15 Containers, 15.1.3)
- Comparing usage only with hardware, when quotas saturate far below 100% physical use. (Systems Performance 2e, ch. 6 CPUs, 6.5.2) ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2194s), 00:36:34)
- Treating shares as hard caps, or measuring while the container bursts into idle neighbor CPU. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.3)
- Checking only the leaf cgroup and missing a parent limit (lab check pending). ([neomody77/brendan-gregg-performance-skill](https://github.com/neomody77/brendan-gregg-performance-skill))
- Trusting a host with no neighbors: a 3x Netflix "container win" came from an underloaded host, with IPC 1.52 vs 0.57 and LLC hits near 90% vs 30%. (Systems Performance 2e, ch. 16 Case Study, 16.1.8) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=270s), 00:04:30)
- Using v1 names (`cpuacct.*`, `throttled_time`, `cpu,cpuacct` paths) on v2-only hosts. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.1)
- Leaving runqlat or pidnss running, or heavy bpftrace on shared nodes via kubectl-trace. (BPF Performance Tools, ch. 15 Containers, 15.3.2) (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.4.1)

## Conflicts and changes
- **cgroup v1 vs v2.** The 2019 BPF book and 2017 talks use v1 names (`cpuacct.usage`, `throttled_time` in ns, `cpu.shares`, `cfs_quota_us`, blkio, `memory.limit_in_bytes`). Current hosts default to v2 (`usage_usec`, `throttled_usec`, `cpu.max`, `cpu.weight`, `memory.max`, `io.max`). This file leads with v2, v1 as fallback. (BPF Performance Tools, ch. 15 Containers, 15.2.6) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.1) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac))
- **BPF book paths (2019).** The book writes `/sys/fs/cgroups` and uses the hybrid `/sys/fs/cgroup/unified/...` path for cgroupid(); this file uses pure v2 paths under `/sys/fs/cgroup`. (BPF Performance Tools, ch. 15 Containers, 15.2.6) (BPF Performance Tools, ch. 15 Containers, 15.4)
- **kubectl top CPU.** The 2019 and 2020 books describe cumulative CPU milliseconds; current kubectl reports recent usage in millicores, which this file follows. (BPF Performance Tools, ch. 15 Containers, 15.2.4) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- **perf -G.** The 2017 talk calls it unreliable; the 2020 book and Netflix perf talk present it as working. This file uses -G with a PID cross-check. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) (Systems Performance 2e, ch. 13 perf, 13.9.1) ([Using Linux perf at Netflix](https://www.youtube.com/watch?v=UVM3WX8Lq2k&t=1372s), 00:22:52)
- **Container symbols.** The 2017 container talks needed copy-and-rename workarounds; later talks say perf is namespace-aware since about 4.14, and the 2020 book likewise says perf has since gained namespace support, so the newer view wins. ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=1699s), 00:28:19) ([Visualizing Performance with Flame Graphs](https://www.youtube.com/watch?v=D53T1Ejig1Q&t=2416s), 00:40:16) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- **Tracing privileges.** The 2019 book says BPF tracing requires root, so its tools run from the host; the 2017 workaround was `--cap-add sys_admin` plus `kptr_restrict=0`; a 2025 talk notes containers and Kubernetes may need extra settings for eBPF and tracing. This file traces from the host. (BPF Performance Tools, ch. 15 Containers, 15.1.2) ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70))
- **Decision tree step 3.** The 2020 book adds a cpuset-limited outcome; the 2017 talk names only preemption such as interrupts. This file follows the book and keeps the interrupt case. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=2135s), 00:35:35)
- **USE for shares.** A 2017 talk takes shares U as usage against the guaranteed minimum share (over 100% means bursting) and S as run-queue latency while other tenants are busy; the 2020 book infers share limiting via the tree. This file uses both. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- **Container overhead.** The 2020 book calls it negligible below about 1000 IOPS; the 2013 post says there is no intrinsic I/O overhead, only some from optional choices such as a firewall on network I/O. This file assumes negligible but says to check hot paths. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.2) ([Virtualization Performance: Zones, KVM, Xen](https://www.brendangregg.com/blog/2013-01-11/virtualization-performance-zones-kvm-xen.html))
- **Kubernetes block I/O.** The 2020 book says it was not limited; verify on current versions. (Systems Performance 2e, ch. 11 Cloud Computing, 11.1.6)
- **Kernel memory limits.** The 2017 and 2020 sources describe `memory.kmem.*` and Docker `--kernel-memory`. ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=535s), 00:08:55) On cgroup v2 with kernel 6.8, no `memory.kmem*` files exist. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) The Docker `--kernel-memory` flag is deprecated or removed. (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **Dashboards.** The 2017 sources used Netflix Vector; the 2019 book says Netflix was investigating whether Grafana could also provide this capability. ([Container Performance Analysis at DockerCon 2017](https://www.brendangregg.com/blog/2017-05-15/container-performance-analysis-dockercon-2017.html)) (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.1.9)
- **bpftrace argument syntax.** bpftrace 0.20.2 accepts both `args->` and `args.`; this file writes `args.`. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- **Book tool probes (2019).** `finish_task_switch` may carry a compiler suffix and `blk_throtl_bio` may be inlined after the throttling rework; check the running kernel. (BPF Performance Tools, ch. 15 Containers, 15.3.2) (BPF Performance Tools, ch. 15 Containers, 15.3.3)
- **Netflix container case figures.** The 2020 book gives IPC 1.52 vs 0.57; the 2019 talk rounds to 1.5 vs 0.56. This file uses the book. (Systems Performance 2e, ch. 16 Case Study, 16.1.5) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=174s), 00:02:54)
- **capable stack option.** The reference ran `capable -p PID -v` yet told the reader to check the stack, for example for `security_vm_enough_memory_mm`. (BPF Performance Tools, ch. 11 Security, 11.2.11) ([Linux bcc Tracing Security Capabilities](https://www.brendangregg.com/blog/2016-10-01/linux-bcc-security-capabilities.html)) Per the current man page, `-v` only adds non-audit checks, and kernel stack traces need `-K` (`-U` gives user stacks). Both the prose and the group 2 command now read `capable -p PID -v -K`. ([iovisor/bcc](https://github.com/iovisor/bcc), man/man8/capable.8)
