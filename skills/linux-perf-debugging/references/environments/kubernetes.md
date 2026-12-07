# Kubernetes: analyzing pods on shared nodes

## When to load this file
Load this file when a pod or service on Kubernetes is slow, throttled, OOM-killed or shows intermittent latency. It also applies when you need to attribute node activity to a particular pod, or when you run perf, BCC or bpftrace against pods from the node or across a cluster. Load it as well when tools inside a container (top, free, iostat) report numbers that do not fit what the pod is doing. For generic namespace and cgroup mechanics, see environments/containers-cgroups. (BPF Performance Tools, ch. 15 Containers, 15.1) (Systems Performance 2e, ch. 11 Cloud Computing, 11.1.6)

## What Kubernetes changes for analysis

- Pods are OS-virtualized containers, and all pods on a node share one kernel. Namespaces limit what a process can see and cgroups limit what it can consume, so the normal per-resource methods still apply on the node. (BPF Performance Tools, ch. 15 Containers, 15.1) (Systems Performance 2e, ch. 11 Cloud Computing, 11.1.6)
- Compared with plain containers, Kubernetes adds three tasks: mapping pods to kernel identifiers, accounting for software limits set by requests and limits, and running tools on many nodes. (BPF Performance Tools, ch. 15 Containers, 15.1.2) (Systems Performance 2e, ch. 11 Cloud Computing, 11.1.6)
- The scheduler decides where Pods run using their CPU and memory requests and limits. Services and the Horizontal Pod Autoscaler are built on top of that placement. (Systems Performance 2e, ch. 11 Cloud Computing, 11.1.6)
- In the 2020 source, Kubernetes applied no block I/O limits to pods, so pods on the same node could compete for its disks. Verify this on your version. (Systems Performance 2e, ch. 11 Cloud Computing, 11.1.6)
- Any BPF trace on a node observes every workload running on that host. Unless you filter, its numbers describe the node rather than one pod. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.4.1)
- Field lesson: in the author's experience, container problems were mostly application or hardware issues, not container configuration. Profile the application first, for example with a CPU flame graph, and only then suspect pod limits. (BPF Performance Tools, ch. 15 Containers, 15.1.3)

## Before an incident: preparation checklist

- [ ] Verify early that eBPF and tracing are allowed in your container or Kubernetes setup. If you only learn during an incident that tools are blocked, fixing that can take weeks. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=734s), 00:12:14)
- [ ] Include the crisis tools in node and base images now: procps, sysstat, perf, bcc-tools and bpftrace. Set up root SSH access to hosts before an incident happens. ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70&t=734s), 00:12:14)
- [ ] Expect to trace from the node. BPF tracing usually requires root on the host, which means it runs on the node and observes all pods. (BPF Performance Tools, ch. 15 Containers, 15.1.2)
- [ ] Do not plan on tracing from inside a pod. CAP_BPF and CAP_PERFMON arrived in kernel 5.8, but containers and Kubernetes may still need various settings before eBPF and tracing work. (BPF Performance Tools, ch. 15 Containers, 15.1.2) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70)) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=3284s), 00:54:44)
- [ ] On FaaS-style platforms, end users typically cannot reach the host, so BPF analysis is left to the operator. Know who that operator is. (BPF Performance Tools, ch. 15 Containers, 15.1.2) (Systems Performance 2e, ch. 11 Cloud Computing, 11.5)
- [ ] Choose how you will reach many nodes: kubectl-trace, the fleet command execution you already have, or a BPF metrics dashboard (see below). (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.4.1) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=3579s), 00:59:39)
- [ ] Find out in advance which kubectl context, namespaces and RBAC permissions you hold for read-only API access, and whether a Metrics API is installed, so API reads do not surprise you mid-incident (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), scripts/collect.py)

## First checks: investigating a slow pod

Work through these in order.

1. **Start inside the container.** See the problem as the user sees it, then switch to the node for system-wide and kernel tools, translating PIDs between namespaces along the way. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
2. **Rule out hardware bottlenecks on the node** using the usual per-resource checks (see methods/use and methods/60s-triage). Also build CPU flame graphs of the pod's applications (see techniques/flame-graphs). (BPF Performance Tools, ch. 15 Containers, 15.1.3)
3. **Inspect software limits.** They typically bind well before the hardware does, and classic tools do not show them: CPU quota, memory cgroup limit, io/blkio throttles, and network caps such as an annotation-driven tbf qdisc. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4) (BPF Performance Tools, ch. 15 Containers, 15.1.3)
4. **Split per-resource BPF tool output by container,** using the PID namespace, nodename, network namespace or cgroup as the key. (BPF Performance Tools, ch. 15 Containers, 15.1.2)
5. **Place container metrics next to node metrics.** Viewing container-level and host-level utilization at the same time shows how the two correlate. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.1)

### Before the node: what the Kubernetes API shows

If the API server is reachable but the node is not yet, a handful of narrowly scoped API reads tells you which pods, containers and nodes deserve attention. Gregg's sources do not cover this step; it is taken from a community skill (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), scripts/collect.py) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), skills/perf-collect/SKILL.md)

```sh
# group 2
# Overhead: small API server reads; nothing changes in the cluster. Each call gives up after 10 s.
# kubectl top needs a metrics server; the events field selector needs the pod UID from the pod YAML.
kubectl get pod POD -n NAMESPACE --context CONTEXT --request-timeout=10s -o wide
kubectl get pod POD -n NAMESPACE --context CONTEXT --request-timeout=10s -o yaml
kubectl get pods -l SELECTOR -n NAMESPACE --context CONTEXT --request-timeout=10s -o wide
kubectl get service SERVICE -n NAMESPACE --context CONTEXT --request-timeout=10s -o yaml
kubectl get endpointslices -l kubernetes.io/service-name=SERVICE -n NAMESPACE --context CONTEXT --request-timeout=10s -o yaml
kubectl get events --field-selector involvedObject.uid=UID -n NAMESPACE --context CONTEXT --request-timeout=10s
kubectl top pod POD --containers -n NAMESPACE --context CONTEXT --request-timeout=10s
kubectl get node NODE --context CONTEXT --request-timeout=10s -o yaml
```

- Give the context and namespace explicitly on each call, and aim at a single target: one pod, one label selector or one Service. Only read every pod in a namespace when someone asks for it, and put a ceiling on the pod count (the community tool stops at 100) (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), scripts/collect.py)
- For a Service, go from its selector to its EndpointSlices and from there to the pods behind it. When a Service has no selector, end the lookup rather than falling back to the entire namespace (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), scripts/collect.py)
- Useful pod status fields are phase, QoS class and conditions. Per container, note requests and limits, readiness, restart count, and the current and previous state with its reason, exit code and signal (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), scripts/collect.py)
- A previous termination reason indicating an OOM kill says the memory cgroup limit was reached. Confirm on the node from memory.events, since `free` only shows node memory (lab check pending for the API field). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), scripts/collect.py) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4)
- Restart counters accumulate for the life of a container and begin from zero in a replacement pod. Check whether pod UIDs changed before crediting a rollout with fewer restarts (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), skills/perf-analyze/references/interpretation.md) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), tests/behavioral-cases.md)
- Pod readiness, a matching Service selector and EndpointSlice conditions are independent signals. Verify each on its own instead of deducing one from another (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), skills/perf-analyze/references/interpretation.md)
- Treat event reasons as clues, not verdicts, and remember that events age out. No event on record does not mean nothing occurred (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), skills/perf-analyze/references/interpretation.md)
- Requests and limits belong to individual containers. Because of init containers, native sidecars and pod-level resources, a simple sum of container values may misstate what the pod is entitled to (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), skills/perf-analyze/references/interpretation.md)
- A request is not a ceiling. Requests and limits guide placement, requests act as a CPU floor that busy pods can exceed when neighbors are idle, and limits cap usage. (Systems Performance 2e, ch. 11 Cloud Computing, 11.1.6) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.3)
- Restrict node checks of capacity, allocatable resources and pressure conditions to the nodes actually running the pods you selected (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), skills/perf-analyze/references/interpretation.md)
- When an API read fails, distinguish an RBAC denial, an unauthorized response, a not-found object and an absent API from a generic error. In every case the data is unknown rather than zero (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), scripts/collect.py) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), skills/perf-analyze/references/interpretation.md)
- A pod name cannot be passed where a PID is needed. Resolve the host PID on the node first (Step 0 below), and work through access you already hold rather than opening exec sessions or debug containers unprompted (lab check pending for the policy). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), skills/perf-collect/SKILL.md) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)

### Step 0 on the node: find the pod's processes and cgroup

```sh
# group 2
kubectl top nodes
kubectl top pods
crictl ps
lsns
cat /proc/PID/cgroup
grep NSpid /proc/PID/status
sudo ls -l /proc/PID/ns/pid /proc/PID/ns/net
```

- `kubectl top` reports per-node or per-pod CPU and memory. It only returns data when the cluster runs a metrics server. (BPF Performance Tools, ch. 15 Containers, 15.2.4) Current versions report the CPU column in millicores. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- The 2019 and 2020 books treat the CPU column as accumulated CPU milliseconds, whereas current Kubernetes shows a recent usage rate in millicores. Read it as a rate and confirm on your version. (BPF Performance Tools, ch. 15 Containers, 15.2.4) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- The community skill interprets Metrics API memory as the working set and uses each sample's timestamp to detect stale or repeated samples (lab check pending). None of these numbers are latency, throttling, RSS or percentiles; take throttling from cpu.stat. ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), skills/perf-analyze/references/interpretation.md) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) (BPF Performance Tools, ch. 15 Containers, 15.2.6)
- When the Metrics API is missing or access is refused, record usage as unknown, reason from pod states and restart counts, and leave unmeasured containers out of Service totals rather than adding them as zero (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), skills/perf-analyze/references/interpretation.md) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), tests/behavioral-cases.md)
- A process has one PID on the host and another inside the container; the `NSpid` line in its status file lists both. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- To turn a container PID into a host PID, search all /proc/*/status files. When several match, choose the one whose PID namespace inode equals the container's. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)

```sh
# group 1
grep -H NSpid /proc/[0-9]*/status 2>/dev/null
```

## Pod limits: commands and how to read them

```sh
# group 1
cat /sys/fs/cgroup/CGROUP/cpu.stat
cat /sys/fs/cgroup/CGROUP/cpu.max
cat /sys/fs/cgroup/CGROUP/memory.max
cat /sys/fs/cgroup/CGROUP/memory.high
cat /sys/fs/cgroup/CGROUP/memory.events
cat /sys/fs/cgroup/CGROUP/io.max
cat /sys/fs/cgroup/CGROUP/io.stat
grep ctxt_switches /proc/PID/status
tc -s qdisc show dev DEV
```

```sh
# group 2
# Overhead: low; both read cgroup counters and trace nothing.
# crictl stats prints one snapshot; systemd-cgtop is limited to 5 iterations of 1 s.
crictl stats
systemd-cgtop -b -n 5 -d 1
```

| File or field | Meaning and how to read it | Source |
|---|---|---|
| cpu.stat `nr_throttled / nr_periods` | Share of periods where the pod's CPU limit (CFS quota) was reached; a growing ratio means quota throttling | (BPF Performance Tools, ch. 15 Containers, 15.2.6) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) |
| cpu.stat `throttled_usec` (v2), `throttled_time` in ns (v1) | Total throttled time; if it keeps growing, the CPU limit is binding | (BPF Performance Tools, ch. 15 Containers, 15.2.6) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) |
| memory.max, memory.high, memory.events | The pod's actual memory ceiling and the events where it was hit; check here when OOMs occur but `free` looks fine | (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4) |
| io.max, io.stat | cgroup v2 block I/O throttles and usage, replacing v1 blkio.throttle.*; pods may have none set, so disks can be shared | (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.1) (Systems Performance 2e, ch. 11 Cloud Computing, 11.1.6) |
| tbf qdisc on the pod's interface | Bandwidth cap from ingress/egress-bandwidth annotations; latency rising with flat throughput signals the cap | (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.3) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4) |

- Worked example from the books: the cgroup was throttled in 74 of 507 periods, for 3.8 s of throttled time in total. (BPF Performance Tools, ch. 15 Containers, 15.2.6) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- When the throttle ratio keeps climbing but node CPUs still have spare capacity, the quota is the constraint, not the hardware. Either increase the limit or identify the CPU consumer with a flame graph. (BPF Performance Tools, ch. 15 Containers, 15.2.6)
- Most distributions now default to cgroup v2, and Kubernetes supports it. Nodes running only v2 lack the v1 files cpuacct.*, blkio.throttle.* and throttled_time. (BPF Performance Tools, ch. 15 Containers, 15.2.6) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- With dockershim gone, `crictl stats` commonly takes the place of `docker stats` on CRI-based nodes (check on current versions). (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- In per-container stats of the docker-stats kind, CPU% over 100 means several CPUs are busy, and memory usage is shown against its limit. Network I/O, block I/O and PID counts also appear. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) (BPF Performance Tools, ch. 15 Containers, 15.2.5)
- `systemd-cgtop` adds %CPU across all CPUs, so one cgroup can read several hundred percent. Set that against the pod's CPU limit and the node's CPU count. (BPF Performance Tools, ch. 15 Containers, 15.2.3)

### Decision procedure: is the pod CPU-limited?

| Step | Check | Outcome | Source |
|---|---|---|---|
| 1 | Is throttled_usec or throttled_time in cpu.stat growing? | Yes: CFS quota throttling, so raise the limit or cut bursty parallelism. No: go to step 2 | (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) |
| 2 | Are `nonvoluntary_ctxt_switches` increasing for the pod's processes? | Yes: go to step 3. No: CPU is not what limits the pod, so examine other resources | (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) |
| 3 | Does the node have idle CPU? | Yes: inspect the cpuset; its CPUs at 100% means a cpuset limit, otherwise dig deeper. No: go to step 4 | (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) |
| 4 | Are other tenants busy? | Yes: the pod is share-limited, which no counter shows, so infer it. No: the pod alone is saturating the physical CPUs | (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) |

How requests and limits behave:
- CPU shares (requests) act as a floor. With every pod busy, a pod receives the node's CPUs times its shares divided by total shares; with idle neighbors it may burst far higher. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.3)
- Results measured during a burst can fall sharply once the node is full; in the book's example, a container with 10 of 100 shares drops from 100% to 10%. Shares are designed to behave this way, so it is not a regression. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.3)
- A CPU limit (bandwidth cap) shrinks the range of outcomes, trading peak performance for steadier performance. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.3)
- Adding busy pods to a node reduces the share each one gets while its demand stays the same. If throughput dropped after neighbors or replicas arrived, walk through step 4 above. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.3) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)

### After the incident: sizing requests and limits

- Profile the application before touching limits; then derive requests and limits from observed usage and add a quota review to the deployment template (lab check pending). (BPF Performance Tools, ch. 15 Containers, 15.1.3) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill), examples/example-postmortem.md)
- As a follow-up, compare `cpu.max` with p95 usage, and recheck the throttle counters in cpu.stat after each change (lab check pending for the p95 rule). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill), examples/example-postmortem.md) (BPF Performance Tools, ch. 15 Containers, 15.2.6)

## Going deeper: per-pod tracing from the node

### Kernel identifiers for a pod

| Key | How to obtain it, and caveat | Source |
|---|---|---|
| PID namespace inode | `curtask->nsproxy->pid_ns_for_children->ns.inum`; it matches the /proc/PID/ns/pid_for_children symlink | (BPF Performance Tools, ch. 15 Containers, 15.1.2) |
| UTS nodename | Runtimes often set it to the container or pod name; useless if the runtime does not | (BPF Performance Tools, ch. 15 Containers, 15.1.2) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) |
| Network namespace | Containers in a pod usually share it, so it identifies the pod but cannot separate its containers | (BPF Performance Tools, ch. 15 Containers, 15.1.2) |
| cgroup ID | bpftrace `cgroup` builtin, or `cgroupid()` on a cgroup path; both work with cgroup v2 only | (BPF Performance Tools, ch. 15 Containers, 15.4) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4) ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), docs/stdlib.md) |

- The kernel has no notion of a container ID, so every approach here depends on one of these stand-ins. (BPF Performance Tools, ch. 15 Containers, 15.1.2)
- Each key is only correct when the probe runs in process context. In interrupt or softirq context, such as network receive or block I/O completion, curtask is an unrelated task and attribution is wrong. (BPF Performance Tools, ch. 15 Containers, 15.1.2) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- bpftrace can show namespace inodes as negative values because it handles them as signed. Convert to unsigned before comparing them with /proc. (BPF Performance Tools, ch. 15 Containers, 15.3.2)

### Per-pod one-liners and profiling

```sh
# group 2
# Overhead: 99 Hz sampling is low; the openat and clone tracepoints are low to moderate and grow with syscall rate.
# Each run stops after 10 s; SIGINT makes bpftrace print its maps.
timeout -s INT 10 bpftrace -e 'profile:hz:99 { @[cgroup] = count(); }'
timeout -s INT 10 bpftrace -e 't:syscalls:sys_enter_openat /cgroup == cgroupid("/sys/fs/cgroup/CGROUP")/ { printf("%s %s\n", comm, str(args->filename)); }'
timeout -s INT 10 bpftrace -e 't:syscalls:sys_enter_clone { @[((struct task_struct *)curtask)->nsproxy->uts_ns->name.nodename] = count(); }'
```

```sh
# group 2
# Overhead: low (99 Hz on all CPUs for 10 s). Writes $D/perf.data; delete it afterwards.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf record -o $D/perf.data -F 99 -e cpu-clock --cgroup=CGROUP -a -- sleep 10
rm -r "$D"
```

```sh
# group 2
# Overhead: scheduler tracing, noticeable on busy nodes. One 10 s interval only.
runqlat --pidnss -m 10 1
```

- These one-liners execute on the node and group activity by cgroup or nodename. On pure cgroup v2 nodes the cgroupid path is directly below /sys/fs/cgroup, unlike the hybrid `/sys/fs/cgroup/unified/...` path in the 2019 book. (BPF Performance Tools, ch. 15 Containers, 15.4) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- perf's `--cgroup` option (`-G`) restricts any process-context event to the given cgroup, and it works only in per-CPU mode (as with `-a` here). More than one cgroup can be listed, but each applies to the event in the same position on the command line, not all to one event. More perf usage is in techniques/perf. (BPF Performance Tools, ch. 15 Containers, 15.2.7) ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-record.txt)
- `runqlat --pidnss` emits a separate run queue latency histogram for each PID namespace. In the book, one namespace kept its largest bucket at 0-1 ms but had a secondary cluster at 16-63 ms, while the other stayed mostly at 0-1 ms; that namespace suffered much higher run queue latency. (BPF Performance Tools, ch. 15 Containers, 15.3.1)
- runqlat is as expensive as other scheduler tracing, so use it only when needed and for brief intervals. (BPF Performance Tools, ch. 15 Containers, 15.1.1)

```text
pidns = 4026532382
     msecs               : count     distribution
         0 -> 1          : 646      |****************************************|
        16 -> 31         : 150      |*********                               |
        32 -> 63         : 134      |********                                |
pidns = 4026532870
     msecs               : count     distribution
         0 -> 1          : 37       |****************************************|
         2 -> 3          : 12       |*************                           |
```
Illustrative shape: the first namespace is the affected pod, with a secondary cluster at 16-63 ms. (BPF Performance Tools, ch. 15 Containers, 15.3.1)

### Running node tools inside a pod's namespaces

```sh
# group 2
# Overhead: low. tcpdump stops after 100 packets; top prints one batch snapshot.
sudo timeout 10 nsenter -t PID -n tcpdump -i eth0 -c 100
nsenter -t PID -m -p top -b -n 1
```

- nsenter lets a node binary run within a pod's namespaces. Joining only the network namespace suffices for ping or tcpdump; joining mount and PID namespaces shows the container's processes, though header statistics may remain node-wide. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)

### JIT symbols for pods profiled from the node

- A JIT runtime places `/tmp/perf-PID.map` in the container's /tmp, named after its in-container PID. Access it via `/proc/PID/root/tmp/`, copy and rename it, or use a namespace-aware perf (check on current versions). (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)

```sh
# group 1
ls -l /proc/PID/root/tmp/
```

```sh
# group 3
# Creates a file in the node's /tmp so perf report can resolve JIT symbols.
# NSPID is the PID inside the container (from NSpid); PID is the host PID.
cp /proc/PID/root/tmp/perf-NSPID.map /tmp/perf-PID.map
# Rollback:
rm /tmp/perf-PID.map
```

## kubectl-trace: bpftrace on nodes and pods

kubectl-trace is a kubectl plugin that launches a bpftrace program as a job on a cluster node, and it is the Kubernetes-native way to trace across hosts. If you lack it, fall back to your existing fleet command execution, just as for a fleet of VMs. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.4.1) (BPF Performance Tools, ch. 15 Containers, 15.1.2) ([A thorough introduction to bpftrace](https://www.brendangregg.com/blog/2019-08-19/bpftrace.html)) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=3579s), 00:59:39)

```sh
# group 3
# Creates a trace Job in the cluster. Overhead: whatever the bpftrace program costs, borne by the whole node.
# vfsstat is low overhead; avoid high-frequency probes on shared nodes.
kubectl trace run node/NODE -f /usr/share/bpftrace/tools/vfsstat.bt
kubectl trace run pod/POD -f SCRIPT.bt
kubectl trace get
kubectl trace logs -f TRACEID
# Rollback (always do this when finished):
kubectl trace delete TRACEID
```

- Sequence: launch the trace, list it, stream its output, and delete the job once finished. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.4.1) (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.4.2)
- A node target covers every process on that host. A pod target locates the pod's node and supplies `$container_pid`, the host PID of the container's root process; add `/pid == $container_pid/` as a probe filter. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.4.2) (BPF Performance Tools, ch. 15 Containers, 15.1.2)
- Sending one SIGINT (Ctrl-C) dumps the maps, and a second one aborts the trace. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.4.2)
- `$container_pid` names just one process. If the container has an init process or a forking server, its children escape the filter; map child PIDs yourself or filter on cgroup. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.4.2)
- The project has seen little development since 2019, so test it on your cluster before relying on it (check on current versions). (not from Gregg's material: a note on later Linux changes, still to be confirmed) (BPF Performance Tools, ch. 15 Containers, 15.1.2)
- For writing the scripts themselves, see techniques/bpftrace.

## Fleet dashboards for BPF metrics

- With a large fleet, logging into nodes one by one should not be the default. BPF output is mainly viewed through GUIs that wrap the same BCC and bpftrace tools. ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=3476s), 00:57:56) (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17)
- Cloudflare's ebpf_exporter serves BPF histograms to Prometheus on port 9435; in Kubernetes, relabel node scrape targets to use that port. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.3.1) (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.3.2)
- For a Grafana heat map, chart `rate(ebpf_exporter_run_queue_latency_seconds_bucket[20s])` in a heatmap panel with legend `{{le}}`. Spikes show up when runnable threads outnumber the node's CPUs. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.3.3)
- Since 2019, ebpf_exporter has switched its config format and build to libbpf/CO-RE (check on current versions). (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- Continuous collection, whether Prometheus or archived PCP, costs resources constantly, while live polling costs nothing when no one is watching. Make the choice consciously. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.2.1)

```sh
# group 3
# Starts a long-running exporter that traces the scheduler continuously: ongoing overhead on the node.
# Check the config against the current ebpf_exporter version first.
ebpf_exporter --config.file=examples/runqlat.yaml
# Rollback: stop the process (Ctrl-C), or remove the DaemonSet or unit used to deploy it.
```

## Kubernetes networking issues

```sh
# group 2
# Overhead: low; libc uprobes fire only on name lookups. Limited to 30 s.
timeout -s INT 10 gethostlatency -p PID
```

- When request latency in Kubernetes or cloud is intermittent, suspect DNS early and run gethostlatency. (BPF Performance Tools, ch. 10 Networking, 10.3.21)
- If latency follows the count of concurrent lookups rather than any specific name or server, look for a resolver or platform limit. In the book, a per-host limit on open UDP sessions was responsible, and increasing it resolved the issue. (BPF Performance Tools, ch. 10 Networking, 10.3.21)
- gethostlatency relies on libc uprobes, so it cannot see static binaries, custom resolvers, or libc at a non-standard path, all frequent in container images. (BPF Performance Tools, ch. 10 Networking, 10.3.21)
- In clusters with thousands of services, slow initial packets may stem from kube-proxy's huge iptables rule sets. BPF-based CNIs like Cilium avoid that cost, in contrast to Calico's iptables design. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.2)
- The CNI bandwidth plugin implements the ingress-bandwidth and egress-bandwidth annotations with a tbf qdisc. Inspect it from the node using `tc -s qdisc show dev DEV`. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.3) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4)
- To attribute network work to pods, trace at the socket or syscall layer. TCP and packet events frequently run in softirq with an unrelated curtask, so key by network namespace. (BPF Performance Tools, ch. 10 Networking, 10.1.4) (BPF Performance Tools, ch. 15 Containers, 15.1.2)
- When a Service appears partially unavailable, examine readiness, selector matching and EndpointSlice conditions one by one before capturing packets (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), skills/perf-analyze/references/interpretation.md)
- General network analysis is in resources/network.

## Autoscaling

- Confirm each Horizontal Pod Autoscaler scale-up has a real cause. DoS traffic or a performance regression will also trigger scaling and silently increase cost, so compare scaling events with request rate and cost per request. (Systems Performance 2e, ch. 11 Cloud Computing, 11.1.3)

## Interpreting results

| Observation | Likely meaning and next step | Source |
|---|---|---|
| Throttle ratio climbing while node CPUs sit idle | The CPU limit binds first; raise it or flame-graph the pod | (BPF Performance Tools, ch. 15 Containers, 15.2.6) |
| One pidns shows high runqlat, others low | That pod is saturated or throttled; check its cpu.stat and cpuset | (BPF Performance Tools, ch. 15 Containers, 15.3.1) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2) |
| OOM or memory pressure although `free` shows plenty | The cgroup limit is the ceiling; read memory.max, memory.high, memory.events | (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4) |
| iostat 100% busy inside an idle container | Other tenants' disk I/O; measure per cgroup from the node | (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.3) |
| Node-wide VFS counts far beyond what one pod could do | Normal node-level output; rerun targeting the pod with `$container_pid` | (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.4.2) |
| A pod-filtered trace shows far fewer VFS operations than the node trace | Expected for a mostly idle server; for a forking server, map child PIDs to their parent PIDs | (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.4.2) |
| Network latency rising while throughput stays flat | A bandwidth cap such as a tbf qdisc; inspect the pod interface qdisc from the node | (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4) |
| Latency grows with concurrent DNS lookups | A resolver or platform UDP session limit; raise it and measure again | (BPF Performance Tools, ch. 10 Networking, 10.3.21) |
| Syscall latency (lstat, posix_fadvise) up after denser packing | Contention on shared kernel locks, caches or queues; trace syscall latency from the node | (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.2) |
| Restart count dropped just after a rollout | Replacement pods have new UIDs and fresh counters, so this proves nothing (lab check pending) | ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), tests/behavioral-cases.md) |
| Metrics API refused or absent, pod status still readable | Treat usage as unknown; reason from states and restarts, then measure on the node (lab check pending) | ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), tests/behavioral-cases.md) |

## Traps

- **Node-wide tools inside pods.** In a typical container, uptime, mpstat, vmstat, free and iostat report the whole node, and top's summary heading mixes host and container statistics. ps, pidstat, `sar -n DEV,TCP` and tcpdump are container-scoped, and dmesg fails. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.1) (BPF Performance Tools, ch. 15 Containers, 15.2.2)
- **Monitoring against hardware only.** Comparing usage only with hardware capacity overlooks pod limits, which bind sooner, and can blame your pod for neighbors' load. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.4) (BPF Performance Tools, ch. 15 Containers, 15.1)
- **kubectl top as throttling evidence.** It shows a recent usage rate, which says nothing about throttling or latency (not tested in the lab). (not from Gregg's material: a note on later Linux changes, still to be confirmed) Check cpu.stat before recommending any quota change, because its throttling counters are hidden by a usage rate. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) (BPF Performance Tools, ch. 15 Containers, 15.2.6)
- **Blaming noisy neighbors without proof.** Gather evidence first: runqlat --pidnss, cross-namespace context switch counts and cpu.stat. (Systems Performance 2e, ch. 11 Cloud Computing, 11.1.5) (BPF Performance Tools, ch. 15 Containers, 15.1)
- **Suspecting limits before profiling.** Problems are usually in the application or hardware, so flame-graph the app before anything else. (BPF Performance Tools, ch. 15 Containers, 15.1.3)
- **Softirq attribution.** Probes on network receive or block completion carry an unrelated curtask, so any pod key derived there is wrong. (BPF Performance Tools, ch. 15 Containers, 15.1.2) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- **Reading node output as pod output.** Node traces cover all tenants, and running costly scripts on shared nodes slows every one of them. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.4.1)
- **Signed namespace inodes.** Negative inode numbers from bpftrace will not match /proc until you convert them to unsigned. (BPF Performance Tools, ch. 15 Containers, 15.3.2)
- **Burst baselines.** Benchmarks run while neighbors were quiet can overstate capacity; in the book's example, a container with 10 of 100 shares drops from 100% to 10%. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.3)
- **v1 paths on v2 nodes.** cpuacct.*, blkio.throttle.* and throttled_time are absent on cgroup v2, so read the v2 files listed above. (BPF Performance Tools, ch. 15 Containers, 15.2.6) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.1)
- **Gaps counted as zero.** RBAC denials, an absent Metrics API or aged-out events leave holes in the data. Report those holes as unknown, never as zero usage or as a quiet event log (lab check pending). ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), skills/perf-analyze/references/interpretation.md)

## Conflicts and changes

- **kubectl top CPU meaning.** BPF Performance Tools (2019) and Systems Performance 2e (2020) describe the CPU column as accumulated CPU milliseconds; current Kubernetes shows a recent rate in millicores. This file uses the rate reading, to be checked per version; no newer Gregg source covers it. (BPF Performance Tools, ch. 15 Containers, 15.2.4) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- **Per-container stats tool.** The 2019 and 2020 books rely on `docker stats`; since dockershim was removed, `crictl stats` serves that purpose on many CRI nodes. This file uses crictl with a check-on-current-versions note. (BPF Performance Tools, ch. 15 Containers, 15.2.5) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- **cgroup v1 vs v2.** The 2019 and 2020 books document v1 files, and the 2019 book uses the hybrid `/sys/fs/cgroup/unified/` path. v2 is the default now, so this file uses v2 files and paths and names the v1 equivalents. (BPF Performance Tools, ch. 15 Containers, 15.2.6) (BPF Performance Tools, ch. 15 Containers, 15.4) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.1)
- **BPF privileges.** In 2019 BPF required root or CAP_SYS_ADMIN; Linux 5.8 introduced CAP_BPF and CAP_PERFMON; the 2025 talk says only that Kubernetes and containers may need various settings for eBPF and tracing to work. This file traces from the node. ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=3199s), 00:53:19) (BPF Performance Tools, ch. 15 Containers, 15.1.2) ([Fast by Friday: Making Performance Analysis Fast and Easy](https://www.youtube.com/watch?v=s1t5GxiNS70))
- **Pod block I/O limits.** The 2020 book states Kubernetes set none; this file keeps that with a note to verify on current versions. (Systems Performance 2e, ch. 11 Cloud Computing, 11.1.6)
- **kubectl-trace status.** The 2019 sources present it as the Kubernetes tracing tool. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.4.1) ([A thorough introduction to bpftrace](https://www.brendangregg.com/blog/2019-08-19/bpftrace.html)) ([eBPF Perf Tools](https://www.youtube.com/watch?v=P2hbiWTB2w4&t=3579s), 00:59:39) Development has slowed since, so this file keeps it, advises testing it on your cluster, and offers fleet command execution as the fallback. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.4.1) (not from Gregg's material: a note on later Linux changes, still to be confirmed)
- **ebpf_exporter config and build.** The 2019 book shows the older format, which has since moved to libbpf/CO-RE. This file keeps the book's example and says to validate configs against the current version. (BPF Performance Tools, ch. 17 Other BPF Performance Tools, 17.3.1)
- **Kubernetes API reads and limit sizing.** Gregg's sources cover neither the API-level pod status step nor percentile-based limit sizing. Both come from community skills here and are marked lab check pending. ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab), scripts/collect.py) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill), examples/example-postmortem.md)
- **perf record `--cgroup` semantics.** The reference said `--cgroup` (`-G`) restricts events to the given cgroups and that several can be listed, implying they all apply together. Current perf-record docs say the option works only in per-CPU mode, and that each listed cgroup pairs with the event in the same position (first cgroup with first event, and so on). The bullet now states both points; the command already uses `-a`, so it is unchanged. (BPF Performance Tools, ch. 15 Containers, 15.2.7) ([torvalds/linux](https://github.com/torvalds/linux), tools/perf/Documentation/perf-record.txt)
- **bpftrace `cgroup` builtin and cgroup v2.** The reference's identifier table attached the v2 requirement only to `cgroupid()`, leaving the `cgroup` builtin unqualified. Current bpftrace stdlib docs say the `cgroup` builtin only works with cgroup v2, and that `cgroupid()` returns a cgroup v2 ID. The table row now marks both as v2-only. (BPF Performance Tools, ch. 15 Containers, 15.4) (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4) ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), docs/stdlib.md)
