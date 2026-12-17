# 60-second triage: quick card

Condensed from `references/methods/60s-triage.md`. Open a section of the full file only when this card is not enough.

## When it applies
- You just reached a slow host or container host and nobody knows which resource is involved.
- Dashboards did not explain the problem and you need a fast, low-risk sweep of CPU, memory, disk and network before deeper tools.
- It is triage, not root-cause analysis. A clean pass does not prove the host is healthy.

## Steps, in order
1. Get a one-line problem statement first (see `methods/problem-statement`). In an outage, do a short fixed sweep; deep analysis comes later.
2. Reuse outputs the user already captured, but check their timestamps against the incident window. Save every output as you go.
3. Run the ten checks below in order. A missing tool or permission is an unknown: write it down, do not skip silently.
4. Read with a USE mindset: errors first, saturation second, utilization last.
5. Write one line per resource with positive and negative findings. Negative findings defer whole areas.
6. Turn positive findings into a few leads, each with a follow-up tool. Judge values against a baseline: this host's history, the since-boot line, or peers.

## Commands
Group 1, negligible overhead, each bounded by its count:
- `uptime` and `nproc` - load trend; load means nothing without the CPU count.
- `dmesg -T | tail -50` (needs root on many distros; fallback `journalctl -k -n 50 --no-pager`) - OOM kills, SYN floods, I/O or hardware errors.
- `vmstat -SM 1 5` - CPU saturation (`r`), swapping (`si`/`so`), user/system split.
- `mpstat -P ALL 1 5` - one hot CPU; high irq, soft or steal.
- `pidstat 1 5` - which processes use CPU, over time.
- `iostat -xz 1 5` - disk load, latency and queueing.
- `free -m` - `available` near zero, swap in use.
- `sar -n DEV,EDEV 1 5` - interface throughput against its limit, errors and drops.
- `sar -n TCP,ETCP 1 5` - connection rates, retransmits.
- `top -b -n 1` - cross-check steps 1 to 9.
- Cheap extras: `cat /proc/pressure/cpu /proc/pressure/memory /proc/pressure/io`, `ps -eo state,pid,comm`, `pidstat -d 1 5`, `pidstat -w 1 5`, `sar -B 1 5`, `nstat -saz` (not plain `nstat`, which resets history).

Group 2, only when nothing stands out, each bounded (overhead scales with event rate; `runqlat` is noticeable above about 1M events/s):
- `timeout 10 execsnoop -t` - short-lived processes. Negligible overhead.
- `biolatency -m 10 1` - disk latency distribution.
- `timeout 10 tcpretrans` - retransmits by state. Negligible overhead.
- `runqlat 10 1` - CPU run queue wait.
- `profile -F 49 10` - CPU stacks, low overhead.

## Reading the results -> next step
- High load, low CPU utilization -> D-state disk/NFS or lock waits: vmstat `b`, `ps` state D, PSI io, then `offcputime` (`methods/off-cpu`).
- vmstat `r` clearly above CPU count, `us` high -> CPU saturation: pidstat, runqlat, then a CPU flame graph.
- One CPU at 100% -> single hot thread or IRQ; more CPUs will not help: `pidstat -t` or `top -H`. Dominated by %soft or %irq -> `/proc/interrupts`, IRQ affinity.
- High `sy` -> syscall, I/O or context-switch cost: syscount or `perf trace` summary.
- Non-zero %steal -> fix lies outside the guest: instance type or host.
- CPU busy but top does not add up -> short-lived processes: execsnoop.
- OOM in dmesg or si/so non-zero -> memory: `available`, per-process RSS, `resources/memory`.
- App blames disk, iostat shows no I/O -> not the disk; check vmstat `sy` and swapping.
- High await, queue about 1 to 2, normal I/O sizes -> device itself slow: biolatency, biosnoop. High await with deep queue -> workload saturates it.
- Rising retrans/s -> tcpretrans: ESTABLISHED points to the path, SYN_SENT to an overloaded remote.
- Traps: first vmstat/iostat line is since boot. `wa` is idle time, not a disk verdict. Low `free` is normal; read `available`. `%util` 100 on SSD, NVMe or cloud volumes may still accept work. Averages hide hot CPUs and bimodal latency.

## Done when
- Every resource has a one-line verdict (OK, suspect, exonerated); unchecked items are known unknowns.
- A few leads, each with its follow-up tool. Counters point at one subsystem -> go to its file (`resources/cpu`, `resources/disk-and-fs`, `resources/network`); nothing stands out -> the group 2 sweep above. In method order, USE and workload characterization come next (`methods/use`, `methods/workload-characterization`).

## Go deeper
- Before you type anything - fleets, outages, A/B hosts.
- Reading each command - column-by-column detail.
- Cheap extras in the same pass - PSI, D-state, paging, interrupts.
- Turning findings into leads - finding sheet and impact estimate.
- Escalation after the checklist - full BCC sweep and overheads.
- Per-resource follow-on checklists - disk, network, CPU, memory.
- Containers and cloud - what tools show inside a container.
- If the event has already passed - sar history files.
- When the tools are missing - /proc fallbacks, crisis toolkit.
- Traps - misreadings to avoid.
