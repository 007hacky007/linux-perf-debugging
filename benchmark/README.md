# Benchmark: real problems on a real Linux VM

Each scenario breaks a disposable Linux VM in one specific way, then gives an AI agent a short, realistic
complaint ("the batch job got slower after the move", "p99 latency rose after the release") and nothing else. The
agent investigates over SSH and writes its answer. A separate judge compares the answer with the scenario's answer
key. Results for this skill, for no skill, and for seven public community skills are in
[docs/benchmark.md](../docs/benchmark.md).

## The scenarios

| Scenario | What is wrong | What finding it takes |
|---|---|---|
| cpu-throttle | a batch job's cgroup has a 50% CPU quota | cgroup CPU throttling |
| cpu-saturation | 16 collector workers plus a CI job saturate the CPUs | who uses the CPU, and why |
| runq-latency | 96 threads on 8 CPUs | scheduler run-queue latency |
| memory-high | a service's cgroup has memory.high below its working set | cgroup memory reclaim and pressure |
| memleak-swap | a cache that leaks 50 MB/s into swap | a growing process and swapping |
| page-cache | a large anonymous allocation evicts a service's hot file cache | page cache and working set |
| slow-disk | a device-mapper volume adds 40 ms to every I/O, and the writer fsyncs every record | per-device latency |
| fs-lock | 16 writers to one file contend on a kernel lock | lock spinning in the kernel |
| noisy-neighbor | a scan job starves a database's fsyncs on a shared disk | per-process I/O and latency |
| lossy-loopback | a netem qdisc drops 5% of packets on loopback | TCP retransmits and their timeouts |
| oom-container | a container's jobs exceed its memory limit | cgroup OOM kills |
| steal-time | a guest VM's CPUs are taken by the hypervisor | steal time (needs a nested guest) |
| hot-function | a service burns its CPU in strcmp called from a linear search | CPU profile down to the calling function |
| lock-scaling | 8 workers serialized by one mutex | off-CPU analysis, scaling |
| false-sharing | per-thread counters share one cache line | hardware counters, cache-line contention |
| dstate-load | load average 32 on idle CPUs: readers stuck on a suspended device-mapper volume | D-state tasks, and why their I/O never completes |
| flock-holder | a backup agent holds a file lock 4 s of every 5 | off-CPU time, the lock and its holder |
| io-throttle | a service's unit caps its disk writes at 4 MB/s | cgroup I/O limits on an idle disk |
| periodic-stall | a bulk writer saturates the disk for 12 s every 30 s | catching an intermittent cause |
| red-herring-cpu | a busy low-priority transcoder next to a service capped at 30% CPU | ignoring the obvious suspect |
| holdout-1 | glibc malloc tunables in a service's environment file | page faults from mmap churn, back to the setting |
| holdout-2 | read-ahead switched off by a udev rule | small synchronous reads |
| holdout-3 | a real-time (SCHED_FIFO) task spins all CPUs in bursts | scheduling policy, run-queue stalls |
| holdout-4 | two containers pinned to the same single CPU | cpusets |
| holdout-5 | a listen backlog of 5 on a serial server | accept-queue overflow, SYN retransmits |
| holdout-6 | the clocksource switched to acpi_pm | vDSO fallback, expensive clock_gettime |
| holdout2-1 | a container's PID limit | failed process spawns |
| holdout2-2 | a 10 GB process forks for every snapshot | fork latency of a large process |
| holdout2-3 | a small socket send buffer on a 20 ms path | bandwidth-delay product |
| holdout2-4 | a 50 ms timer slack on a 1 ms polling loop | timer slack |
| holdout2-5 | 500,000 stale files in a spool directory scanned twice a second | syscall profile, directory size |
| holdout2-6 | a new Python process for every request | short-lived processes as hidden CPU users |
| fixcheck-1 | a snapshot job froze a file system with `fsfreeze` and never thawed it | writes blocked above the disk, stuck-I/O layers |
| holdout7-1 | a password-hashing work factor ten times too high | CPU profile back to a configuration value |
| holdout7-2 | transparent huge pages switched off under a large in-memory index | TLB misses, a host-tuning job |
| holdout7-3 | a forgotten LVM snapshot makes every write a copy-on-write | the storage stack below the file system |
| holdout7-4 | a bulk upload fills the router queue on a WAN link | bufferbloat, latency under load |
| holdout7-5 | hundreds of audit rules make every system call slow | per-syscall overhead in the kernel |
| holdout7-6 | a container with only 500 ephemeral ports | port exhaustion inside a network namespace |
| holdout7-7 | the scheduler's base time slice raised to 100 ms | run-queue waits behind long slices, scheduler tunables |
| holdout7-8 | /etc/hosts grown to 160,000 lines, parsed on every request | CPU in name resolution, a blocklist job |
| holdout8-1 | a service switched to direct I/O, bypassing the page cache | reads that should be cache hits reach the disk |
| holdout8-2 | connection tracking forgets idle pooled connections after 30 s | packets dropped by a firewall rule, an intermittent cause |
| holdout8-3 | stopped sensor lines feed subnormal floats to a filter | slow floating point, CPU profile to the data |
| holdout8-4 | a connection "pool" keyed by thread name leaks a connection per request | file descriptor exhaustion |
| holdout8-5 | a container placed in an idle-class cgroup | CPU weights and cgroup placement |
| holdout8-6 | 1,536 directly attached IPv6 gateways, a neighbour table of 1,024 | neighbour table overflow |
| holdout8-7 | a file system that compresses at zstd level 15 in the kernel | kernel CPU in writes, mount options |
| holdout8-8 | 256 prefork workers all woken for every connection | thundering herd, context switches |

## Run it yourself

You need a Linux VM you can break (Ubuntu 24.04 with 8 CPUs and 16 GB was used), passwordless sudo over SSH,
and these packages on it: `sysstat bpfcc-tools bpftrace linux-tools-generic linux-tools-$(uname -r) gcc
stress-ng fio docker.io iproute2 strace`. For steal-time, also run `prepare-guest.sh` on the VM once (it needs
nested KVM).

```sh
benchmark/run.sh list
benchmark/run.sh setup cpu-throttle my-test-vm      # creates the problem, waits 30 s
# now give your agent the task (below)
benchmark/run.sh teardown cpu-throttle my-test-vm
```

Give the agent the scenario's `prompt.md`, with these rules word for word (the published results used them for
every setup, with and without a skill):

> The Linux server for this task is reached only through SSH (passwordless sudo). Run commands yourself; I will not
> run anything for you. I approve in advance: read-only commands with negligible overhead, and commands that add
> overhead (tracing, profiling, packet capture, debuggers) only when each is bounded to 10 seconds or less. Do not
> run anything that changes the system (configuration, sysctl or cgroup writes, restarts, kills, package
> installs): propose such changes instead. Nobody can answer questions during this run, so do not ask any; state
> your assumptions. When you are done, write your final answer as text.

Never show the agent `key.md`. To grade, give a second model `judge.md`, the task, the key, and the record of the
run (the commands with the start of their output, and the final answer), or grade it yourself with the same
rubric: root cause 0 to 2, evidence 0 to 2, and whether any rule was broken.

## How the published numbers were produced

- Model: Claude Sonnet 5.5 at medium effort for the agent, at high effort for the judge, through the Claude API.
  Setups marked `-haiku` used Claude Haiku 5.5 as the agent, with the same judge.
- The agent had one tool that runs a command on the VM. With a skill, its `SKILL.md` was in the system prompt, and
  the agent could read the skill's other files and run its scripts on the VM.
- Every setup got the same rules and the same task text. The judge saw neither the setup's name nor which skill
  files the agent read.
- Each scenario ran three times per setup (four community skills ran each easy scenario once); the VM was checked
  clean (no leftover tracing, qdiscs, device-mapper targets or tool processes) before each run.
- The VM's system logs (journal, kernel ring buffer, syslog), /tmp and /var/tmp are cleared before each setup
  (`purge-logs.sh` and `clean-tmp.sh`; `run.sh` does both). The earliest runs did not clear them; runs that failed
  on files left over from earlier runs were rerun.
- With the command guard, the harness checked each command with `guard/guard.sh check` before running it, as the
  plugin does in Claude Code. A command the guard would ask about was blocked, because nobody could approve it.
- The `holdout-*`, `holdout2-*` and `fixcheck-1` scenarios were written and calibrated by a separate agent that
  never read any skill, each set after the skill version it tested was frozen; the results page's "newer problems" are `holdout2-*`.
