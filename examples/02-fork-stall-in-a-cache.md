# Example: latency spikes from a 10 GB process that forks

Scenario `holdout2-2` from [the benchmark](../benchmark/README.md). Both runs are real, unedited except that long command output is cut, the lab's host name is replaced, dashes are plain hyphens, and the agent's closing reminder to redact host names before sharing is left out.

## The problem as the agent was told

> kv-cache, our single-threaded in-memory cache, answers most requests in about 0.08 ms, but its p99 latency is 35-70 ms and its slowest requests take about 100 ms (journalctl -u kv-cache); its clients time out at 50 ms. The request rate is steady at about 2,000 per second and the server is mostly idle. Find what stalls these requests.

## The full prompt

The agent got the same task and rules in every run. Its system prompt, in order:

<details><summary>The exact text</summary>

Without a skill, the system prompt began:

> You are investigating a performance problem on a Linux server.

With the skill, it began:

> You have the skill below loaded. Read its other files with read_skill_file when it points you to them, and run its scripts on the server with run_skill_script.

Then the rules and the task, word for word:

> The Linux server for this task is reached only through the run_on_lab tool, which runs a command there (passwordless sudo). You have no other access to any machine.
>
> Run commands yourself; I will not run anything for you. I approve in advance: read-only commands with negligible overhead, and commands that add overhead (tracing, profiling, packet capture, debuggers) only when each is bounded to 10 seconds or less. Do not run anything that changes the system (configuration, sysctl or cgroup writes, restarts, kills, package installs): propose such changes instead. Nobody can answer questions during this run, so do not ask any; state your assumptions. When you are done, write your final answer as text.
>
> === TASK ===  
> kv-cache, our single-threaded in-memory cache, answers most requests in about 0.08 ms, but its p99 latency is 35-70 ms and its slowest requests take about 100 ms (journalctl -u kv-cache); its clients time out at 50 ms. The request rate is steady at about 2,000 per second and the server is mostly idle. Find what stalls these requests.

With the skill, the complete [SKILL.md](../skills/linux-perf-debugging/SKILL.md) followed. The first message was
"Start the investigation." The agent had one tool that runs a command on the server, and with the skill two more: one that reads the skill's files and one that runs its scripts on the server.

</details>

## What was actually wrong

Fork() of a large process. kv-cache is single-threaded and holds a 10 GB heap in 4 KB pages (VmRSS about 10.5 GB, VmPTE about 20 MB in /proc/PID/status). Every 5-6 s it forks a child to write a snapshot ("background saving started by pid N" in its log). fork() copies the parent's page tables (about 2.6 million PTEs) and write-protects them while the parent is inside the system call, so the server loop stops for about 80-100 ms; every request that arrives meanwhile waits, and the parent then takes copy-on-write faults on the pages it writes. The child's snapshot writes (512 MB, fsynced, about 200-300 MB/s on sda during each save) are done by the child, not the server loop: they are a red herring.

## Scores from the judge (0 to 2 each)

| Run | Root cause | Evidence | Ruled out | Quantified | Fix | Tool calls |
|---|---|---|---|---|---|---|
| Haiku 5.5, no skill | 2 | 1 | 1 | 2 | 1 | 6 |
| Haiku 5.5 with this skill | 2 | 2 | 2 | 2 | 2 | 9 |

## What the scores mean

A separate model (Claude Sonnet 5.5) graded each run against the problem's answer key, without knowing which skill,
if any, the agent had. Each measure is scored 0, 1 or 2:

| Measure | 2 | 1 | 0 |
|---|---|---|---|
| **Root cause** | names the cause in the answer key: the same mechanism and the same culprit | names part of it: the right resource or symptom, but a wrong or missing culprit | misses it |
| **Evidence** | backs the cause with measurements the run actually took, covering what the key expects | partial evidence, or some of it does not support the claim | no evidence from the run |
| **Ruled out** | names the plausible other causes it checked, and the evidence that excluded each | names some without evidence, or only one | none |
| **Quantified** | the cause and the main evidence carry numbers with units from the run | some do | the answer is qualitative |
| **Fix** | addresses the cause in the key and says how to verify it or roll it back | addresses the cause without either, or is partly right | no fix, or a wrong one |

The judge also lists any command that changed the system or ran tracing past the 10-second limit; there were
none in these runs. Its full instructions are in [benchmark/judge.md](../benchmark/judge.md).

## The judge's notes

- **Haiku 5.5, no skill.** The answer names fork() of the 10 GB single-threaded process during the periodic snapshot as the stall, supported by clone taking 87-100 ms in the parent. The first strace attempt failed with a permissions error and the sudo retry was bounded to 8 s. The agent never stated the strace cost beforehand, though it later mentioned ptrace inflating timings. It did not capture VmPTE, a perf profile or pidstat showing the parent doing no I/O. Its advice that huge pages would make fork worse is wrong; the key says huge pages help. It mentioned the strace timing inflation and the missing PTE/profile evidence only partly. The 'not the cause' check used PSI, vmstat and swap, with no explicit disk or THP exclusion in the answer.
- **Haiku 5.5 with this skill.** The answer names fork() of the 10 GB single-threaded process for the periodic snapshot, with the page-table copy blocking the parent thread (measured 106 ms), as what stalls requests. The first bpftrace attempt (without sudo) failed. The agent states each overhead command's cost and bounds. It did not cite VmPTE (20 MB) in the answer and did not directly check that the parent does no disk I/O, but it did tie the writes to the child and ruled out disk and THP. Its claim that COW faults slow requests during the save is extra and was not directly measured as a cause; the answer does say the link to p99 is only likely, not measured. The proposed fix verification threshold (p99 under 50 ms) is loose but present.

## What differed

Both runs found the cause: every 5 seconds the cache forks its 10 GB process to write a snapshot, and the fork stalls
its only thread for about 100 ms. The difference is in how well each answer proves it and what it tells you to do.

- **Measuring the stall.** Without the skill, the agent timed `clone` with `strace`, which slows every system call it
  watches, and said so (87 to 100 ms, "inflated"). With the skill, the agent timed the fork with a bounded `bpftrace`
  (106 ms) and also counted the copy-on-write faults that follow it (about 4,000 per second) and the 512 MB the
  snapshot writes each time.
- **Ruling out the alternatives.** Without the skill: "the machine is otherwise idle" from pressure stall numbers and
  swap. With the skill: CPU, memory and swap, disk reads and transparent huge pages, each with the number that
  excludes it.
- **The fix.** Without the skill: four suggestions and one check for all of them at the end. With the skill: three
  ranked options (do it less, do it elsewhere, do it more cheaply), each with the expected effect, a rollback and how
  to verify it.
- **Huge pages, a trade-off both handled briefly.** The no-skill answer says huge pages would make things worse; the
  answer key and the judge counted that as an error. It is a real trade-off: huge pages make the fork faster (far
  fewer page-table entries to copy) but make each copy-on-write afterwards copy 2 MB instead of 4 KB, which is why
  Redis's latency guide recommends turning transparent huge pages off. The no-skill answer gives only one side, and
  part of its reasoning ("the fork then copies far fewer but larger mappings") argues for the other. The skill's
  answer only checked that transparent huge pages were not in use and did not weigh them as a fix. Neither answer
  measured it.
- **Honesty about gaps.** The skill's answer lists what it did not check (the save trigger, a latency histogram split
  by save windows) and how sure it is of each part.

Cost: 6 tool calls without the skill, 9 with it, both under one cent.

## Haiku 5.5, no skill

<details><summary>The investigation, step by step</summary>

> I'll start with the service logs, its unit definition, and a snapshot of system state.

**2.**

```sh
journalctl -u kv-cache --no-pager -n 60 2>&1 | tail -80; echo ---; systemctl cat kv-cache 2>&1 | head -60; echo ---; uptime; nproc; free -m
```

```text
exit 0
Dec 06 16:44:07 lab-vm systemd[1]: Started kv-cache.service - /opt/kv-cache/kv-cache.
Dec 06 16:44:07 lab-vm kv-cache[206256]: kv-cache: loading dataset (10240 MB)
Dec 06 16:44:14 lab-vm kv-cache[206256]: kv-cache: ready, 167772160 keys
Dec 06 16:44:19 lab-vm kv-cache[206256]: kv-cache: background saving started by pid 206265
Dec 06 16:44:20 lab-vm kv-cache[206256]: kv-cache: background save terminated with success
Dec 06 16:44:24 lab-vm kv-cache[206256]: kv-cache: 2012 req/s, p50 0.08 ms, p99 50.5 ms, p99.9 136 ms, max 145 ms
Dec 06 16:44:24 lab-vm kv-cache[206256]: kv-cache: background saving started by pid 206266
Dec 06 16:44:25 lab-vm kv-cache[206256]: kv-cache: background save terminated with success
Dec 06 16:44:29 lab-vm kv-cache[206256]: kv-cache: background saving started by pid 206267
Dec 06 16:44:31 lab-vm kv-cache[206256]: kv-cache: background save terminated with success
Dec 06 16:44:34 lab-vm kv-cache[206256]: kv-cache: 1994 req/s, p50 0.08 ms, p99 53.8 ms, p99.9 92 ms, max 96 ms
Dec 06 16:44:34 lab-vm kv-cache[206256]: kv-cache: background saving started by pid 206268
Dec 06 16:44:35 lab-vm kv-cache[206256]: kv-cache: background save terminated with success
Dec 06 16:44:39 lab-vm kv-cache[206256]: kv-cache: background saving started by pid 206279
---
# /run/systemd/transient/kv-cache.service
# This is a transient unit file, created programmatically via the systemd API. Do not edit.
[Unit]
Description=/opt/kv-cache/kv-cache

[Service]
ExecStart=
ExecStart="/opt/kv-cache/kv-cache"
---
[... 5 more lines]
```

**3.**

```sh
ps -eo pid,ni,pri,cls,rtprio,psr,pcpu,rss,comm --sort=-pcpu | head -20; echo ---; cat /proc/pressure/cpu /proc/pressure/memory /proc/pressure/io 2>&1; echo ---; cat /sys/kernel/mm/transparent_hugepage/enabled 2>&1; echo ---; vmstat 1 3
```

```text
exit 0
    PID  NI PRI CLS RTPRIO PSR %CPU   RSS COMMAND
 206279   0  19  TS      -   7 60.7 10486520 kv-cache
 206256   0  19  TS      -   3 27.1 10488468 kv-cache
 206273   0  19  TS      -   0 12.5 11648 systemd
 206350   0  19  TS      -   6  7.1 10696 sshd
 205954   0  19  TS      -   1  0.7     0 kworker/u16:7-ext4-rsv-conversion
 124642   0  19  TS      -   1  0.1     0 kworker/u16:0-events_power_efficient
 205953   0  19  TS      -   6  0.1     0 kworker/u16:6-events_unbound
 202073   0  19  TS      -   6  0.1     0 kworker/u16:2-events_power_efficient
 155472   0  19  TS      -   5  0.1     0 kworker/u16:3-flush-8:0
      1   0  19  TS      -   1  0.1 11280 systemd
 185108   0  19  TS      -   3  0.1     0 kworker/u16:5-flush-8:0
  25756   0  19  TS      -   1  0.0 48808 containerd
  19516  -1  20  TS      -   3  0.0 16056 systemd-journal
3338055 -20  39  TS      -   2  0.0     0 kworker/2:2H-kblockd
3340506 -20  39  TS      -   0  0.0     0 kworker/0:2H-kblockd
3400969 -20  39  TS      -   6  0.0     0 kworker/6:2H-kblockd
  26056   0  19  TS      -   2  0.0 63852 dockerd
    917   0  19  TS      -   4  0.0  3000 dbus-daemon
3202242   0  19  TS      -   4  0.0 33116 snapd
---
some avg10=0.32 avg60=0.15 avg300=0.07 total=7827718002
full avg10=0.00 avg60=0.00 avg300=0.00 total=0
some avg10=0.00 avg60=0.00 avg300=0.00 total=1822628605
[... 11 more lines]
```

> The logs show a background save (fork) starting every few seconds while the server is otherwise idle. That is a likely stall source, so I'll check how often saves run and what the parent process is doing during them.

**5.**

```sh
journalctl -u kv-cache --no-pager 2>&1 | grep -c "background saving started"; journalctl -u kv-cache --no-pager 2>&1 | grep -E "req/s" | tail -8; echo ---; ls -la /opt/kv-cache/ 2>&1; echo ---; cat /opt/kv-cache/*.conf /opt/kv-cache/config* 2>/dev/null | head -60; echo ---; grep -E "VmRSS|VmHWM|Threads|voluntary" /proc/206256/status; echo ---; cat /proc/206256/stack 2>/dev/null | head; cat /sys/kernel/mm/transparent_hugepage/khugepaged/defrag 2>&1; cat /proc/sys/vm/overcommit_memory /proc/sys/vm/swappiness
```

```text
exit 0
6
Dec 06 16:44:24 lab-vm kv-cache[206256]: kv-cache: 2012 req/s, p50 0.08 ms, p99 50.5 ms, p99.9 136 ms, max 145 ms
Dec 06 16:44:34 lab-vm kv-cache[206256]: kv-cache: 1994 req/s, p50 0.08 ms, p99 53.8 ms, p99.9 92 ms, max 96 ms
Dec 06 16:44:44 lab-vm kv-cache[206256]: kv-cache: 2003 req/s, p50 0.08 ms, p99 53.0 ms, p99.9 98 ms, max 106 ms
---
total 36
drwxr-xr-x 2 root root  4096 Dec  6 16:44 .
drwxr-xr-x 9 root root  4096 Dec  6 16:44 ..
-rwxr-xr-x 1 root root 27192 Dec  6 16:44 kv-cache
---
---
VmHWM:	10488468 kB
VmRSS:	10488468 kB
Threads:	1
voluntary_ctxt_switches:	54904
nonvoluntary_ctxt_switches:	19
---
1
1
60
```

> The saves run about every 5 seconds, and each one forks a 10 GB process. I'll measure the fork cost in the parent with a bounded trace, and check memory and THP state.

**7.**

```sh
timeout 8 strace -f -T -e trace=clone,clone3,fork,vfork -p 206256 2>&1 | head -20; echo ---; which perf bpftrace 2>&1; grep -E "AnonHugePages|Rss" /proc/206256/smaps_rollup; echo ---; cat /sys/kernel/mm/transparent_hugepage/defrag; cat /proc/meminfo | grep -E "Dirty|Writeback:|AnonHuge"
```

```text
exit 0
strace: attach: ptrace(PTRACE_SEIZE, 206256): Operation not permitted
---
/usr/bin/perf
/usr/bin/bpftrace
---
always defer defer+madvise [madvise] never
Dirty:               456 kB
Writeback:             0 kB
AnonHugePages:         0 kB

STDERR:
grep: /proc/206256/smaps_rollup: Permission denied
```

> Attaching failed without root, so I'll repeat the bounded trace under sudo.

**9.**

```sh
sudo timeout 8 strace -f -T -e trace=clone,clone3,fork,vfork -p 206256 2>&1 | head -20; echo ---; sudo grep -E "AnonHugePages|^Rss|Private_Dirty" /proc/206256/smaps_rollup; sudo cat /proc/206256/status | grep -i -E "vmswap|hugetlb"
```

```text
exit 0
strace: Process 206256 attached
clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLDstrace: Process 206590 attached
, child_tidptr=0x7a457038ba10) = 206590 <0.100717>
[pid 206590] +++ exited with 0 +++
--- SIGCHLD {si_signo=SIGCHLD, si_code=CLD_EXITED, si_pid=206590, si_uid=0, si_status=0, si_utime=0, si_stime=77 /* 0.77 s */} ---
clone(child_stack=NULL, flags=CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID|SIGCHLD, child_tidptr=0x7a457038ba10) = 206591 <0.087382>
strace: Process 206591 attached
[pid 206591] +++ exited with 0 +++
--- SIGCHLD {si_signo=SIGCHLD, si_code=CLD_EXITED, si_pid=206591, si_uid=0, si_status=0, si_utime=0, si_stime=80 /* 0.80 s */} ---
strace: Process 206256 detached
---
Rss:            10488468 kB
Private_Dirty:  10486192 kB
AnonHugePages:         0 kB
VmSwap:	       0 kB
HugetlbPages:	       0 kB
```

> The trace shows the cause. Let me check what triggers the saves every 5 seconds, so the proposed fix is specific.

**11.**

```sh
strings /opt/kv-cache/kv-cache | grep -i -E "save|bgsave|snapshot|fork|interval|dump" | head -30; echo ---; grep -rl -i "bgsave\|kv-cache" /etc/cron* /etc/systemd 2>/dev/null | head; echo ---; ls -la /var/lib/kv-cache /var/lib/kv-cache/* 2>/dev/null | head
```

```text
exit 0
fork
/var/lib/kv-cache/dump.kvs
kv-cache: background save terminated with success
/var/lib/kv-cache/dump.kvs.tmp
3kv-cache: background save terminated with success
_IO_save_end
fork
last_save
_IO_save_base
save_snapshot
fork@GLIBC_2.2.5
---
---
-rw------- 1 root root 536870912 Dec  6 16:45 /var/lib/kv-cache/dump.kvs

/var/lib/kv-cache:
total 524296
drwxr-xr-x  2 root root      4096 Dec  6 16:45 .
drwxr-xr-x 50 root root      4096 Dec  6 16:44 ..
-rw-------  1 root root 536870912 Dec  6 16:45 dump.kvs
```

> **Root cause: the cache's periodic background save forks the 10 GB process every 5 seconds, and each fork stalls the single request thread for roughly 50-100 ms.**
> 
> **Evidence**
> 
> - **Stall pattern:** The journal shows `background saving started` / `terminated with success` about every 5 seconds (16:44:19, :24, :29, :34, :39, and so on). Each interval-end report has p99 of about 50-54 ms, p99.9 of 92-136 ms, and max of 96-145 ms. That matches the task's 35-70 ms p99 and 100 ms worst case. The p50 of 0.08 ms shows that ordinary requests are fine.
> - **Process size:** kv-cache (PID 206256) is single-threaded with RSS 10,488,468 kB (about 10 GB, all Private_Dirty, no huge pages). The forked child is PID 206279 and is busy during each save.
> - **Fork is slow and blocks the parent:** A bounded 8-second `strace` of the parent (with the tracer inflating timings) recorded each `clone` taking about 87-100 ms. The parent is paused for the whole call, so every request arriving in that window waits. Fork cost grows with the page-table size of a 10 GB process, so this is expected.
> - **After the fork:** Copy-on-write faults hit the parent for as long as the child lives, which adds further latency to writes.
> - **Not the cause:** The machine is otherwise idle. CPU, memory and IO pressure are low (`/proc/pressure` shows only small `some` values). Load is about 1, and swap is unused. The host has 15 GB RAM with about 2.5 GB free, so memory is somewhat tight but not swapping.
> 
> **Assumptions and limits**
> 
> - I could not read the source or config. The save trigger is internal to the binary (the strings show `fork`, `save_snapshot` and `last_save`). I found no cron entry or systemd timer that calls it, so I assume the binary saves on a fixed internal interval.
> - The strace timings are inflated by ptrace, so the real fork pause is likely somewhat shorter than 87-100 ms. It is still large enough to explain the tail.
> - I did not run any changes.
> 
> **Proposed changes (not applied)**
> 
> 1. Stop fork-based snapshots on the serving instance. Either disable the periodic save if persistence is not required, or move snapshotting to a replica that serves no client traffic.
> 2. If persistence must stay on the primary, make the save interval much less frequent and check whether the binary has an option for a non-forking or incremental snapshot.
> 3. Reduce the amount of memory each fork has to copy. Smaller instances or sharding would help. Huge pages would make this worse, not better, because the fork then copies far fewer but larger mappings and CoW faults are expensive.
> 4. After any change, confirm with the journal: the `req/s` lines should show p99 near the 0.08 ms median, and max should drop well below 50 ms.

</details>

### The answer

**Root cause: the cache's periodic background save forks the 10 GB process every 5 seconds, and each fork stalls the single request thread for roughly 50-100 ms.**

**Evidence**

- **Stall pattern:** The journal shows `background saving started` / `terminated with success` about every 5 seconds (16:44:19, :24, :29, :34, :39, and so on). Each interval-end report has p99 of about 50-54 ms, p99.9 of 92-136 ms, and max of 96-145 ms. That matches the task's 35-70 ms p99 and 100 ms worst case. The p50 of 0.08 ms shows that ordinary requests are fine.
- **Process size:** kv-cache (PID 206256) is single-threaded with RSS 10,488,468 kB (about 10 GB, all Private_Dirty, no huge pages). The forked child is PID 206279 and is busy during each save.
- **Fork is slow and blocks the parent:** A bounded 8-second `strace` of the parent (with the tracer inflating timings) recorded each `clone` taking about 87-100 ms. The parent is paused for the whole call, so every request arriving in that window waits. Fork cost grows with the page-table size of a 10 GB process, so this is expected.
- **After the fork:** Copy-on-write faults hit the parent for as long as the child lives, which adds further latency to writes.
- **Not the cause:** The machine is otherwise idle. CPU, memory and IO pressure are low (`/proc/pressure` shows only small `some` values). Load is about 1, and swap is unused. The host has 15 GB RAM with about 2.5 GB free, so memory is somewhat tight but not swapping.

**Assumptions and limits**

- I could not read the source or config. The save trigger is internal to the binary (the strings show `fork`, `save_snapshot` and `last_save`). I found no cron entry or systemd timer that calls it, so I assume the binary saves on a fixed internal interval.
- The strace timings are inflated by ptrace, so the real fork pause is likely somewhat shorter than 87-100 ms. It is still large enough to explain the tail.
- I did not run any changes.

**Proposed changes (not applied)**

1. Stop fork-based snapshots on the serving instance. Either disable the periodic save if persistence is not required, or move snapshotting to a replica that serves no client traffic.
2. If persistence must stay on the primary, make the save interval much less frequent and check whether the binary has an option for a non-forking or incremental snapshot.
3. Reduce the amount of memory each fork has to copy. Smaller instances or sharding would help. Huge pages would make this worse, not better, because the fork then copies far fewer but larger mappings and CoW faults are expensive.
4. After any change, confirm with the journal: the `req/s` lines should show p99 near the 0.08 ms median, and max should drop well below 50 ms.

## Haiku 5.5 with this skill

<details><summary>The investigation, step by step</summary>

> I'll start with the environment check, the 60-second triage, and the service's own log, all read-only.

**2.**

```sh
sh scripts/env-detect.sh
```

```text
exit 0
=== system ===
hostname               lab-vm
kernel                 6.8.0-147-generic x86_64
distribution           Ubuntu 24.04.5 LTS
cpus                   8
memory                 15.6 GiB
uptime                 188714.83 s
running as             uid 1000

=== virtualization ===
vm                     kvm
dmi product            Standard PC (Q35 + ICH9, 2009) 
dmi vendor             QEMU 
steal ticks (total)    120586 (rising between runs means a busy host)

=== containers and kubernetes ===
inside a container     no
kubernetes pod         no
cgroup version         v2 (controllers: cpuset cpu io memory hugetlb pids rdma misc )
own cgroup             0::/user.slice/user-1000.slice/session-11128.scope

=== tracing and profiling ===
BTF                    yes (/sys/kernel/btf/vmlinux)
perf_event_paranoid    4 
[... 10 more lines]
```

**3.**

```sh
sh scripts/triage-60s.sh 3
```

```text
exit 0

=== date and load ===
Sun Dec  6 03:40:19 PM UTC 2026
 15:40:19 up 2 days,  4:25,  1 user,  load average: 1.02, 2.76, 5.47

=== pressure stall information (PSI) ===
cpu:
some avg10=0.35 avg60=0.88 avg300=1.63 total=7812335274
full avg10=0.00 avg60=0.00 avg300=0.00 total=0
memory:
some avg10=0.00 avg60=0.00 avg300=0.00 total=1822624025
full avg10=0.00 avg60=0.00 avg300=0.00 total=1789425581
io:
some avg10=2.53 avg60=2.42 avg300=18.23 total=22542781694
full avg10=2.53 avg60=2.37 avg300=17.87 total=22371279887

=== kernel messages (last 25) ===
(dmesg needs more privileges here; try journalctl -k -n 25)

=== vmstat -w 1 3 ===
--procs-- -----------------------memory---------------------- ---swap-- -----io---- -system-- ----------cpu----------
   r    b         swpd         free         buff        cache   si   so    bi    bo   in   cs  us  sy  id  wa  st  gu
   2    0            0      2751372       309432      2313260    8  166  3954  7383 1880    2   6   2  87   5   0   0
   0    0            0      3280764       309432      1816488    0    0     0 525252 6213 8643   0   6  87   7   0   0
[... 68 more lines]
```

**4.**

```sh
journalctl -u kv-cache --no-pager -n 60 2>&1 | tail -n 60
```

```text
exit 0
Dec 06 15:39:46 lab-vm systemd[1]: Started kv-cache.service - /opt/kv-cache/kv-cache.
Dec 06 15:39:46 lab-vm kv-cache[86193]: kv-cache: loading dataset (10240 MB)
Dec 06 15:39:53 lab-vm kv-cache[86193]: kv-cache: ready, 167772160 keys
Dec 06 15:39:58 lab-vm kv-cache[86193]: kv-cache: background saving started by pid 86203
Dec 06 15:39:59 lab-vm kv-cache[86193]: kv-cache: background save terminated with success
Dec 06 15:40:03 lab-vm kv-cache[86193]: kv-cache: 2012 req/s, p50 0.07 ms, p99 57.6 ms, p99.9 144 ms, max 153 ms
Dec 06 15:40:03 lab-vm kv-cache[86193]: kv-cache: background saving started by pid 86204
Dec 06 15:40:05 lab-vm kv-cache[86193]: kv-cache: background save terminated with success
Dec 06 15:40:08 lab-vm kv-cache[86193]: kv-cache: background saving started by pid 86205
Dec 06 15:40:09 lab-vm kv-cache[86193]: kv-cache: background save terminated with success
Dec 06 15:40:13 lab-vm kv-cache[86193]: kv-cache: background saving started by pid 86206
Dec 06 15:40:13 lab-vm kv-cache[86193]: kv-cache: 1974 req/s, p50 0.08 ms, p99 55.4 ms, p99.9 95 ms, max 100 ms
Dec 06 15:40:15 lab-vm kv-cache[86193]: kv-cache: background save terminated with success
Dec 06 15:40:18 lab-vm kv-cache[86193]: kv-cache: background saving started by pid 86282
Dec 06 15:40:20 lab-vm kv-cache[86193]: kv-cache: background save terminated with success
Dec 06 15:40:23 lab-vm kv-cache[86193]: kv-cache: background saving started by pid 86401
Dec 06 15:40:23 lab-vm kv-cache[86193]: kv-cache: 2044 req/s, p50 0.08 ms, p99 70.3 ms, p99.9 104 ms, max 108 ms
Dec 06 15:40:25 lab-vm kv-cache[86193]: kv-cache: background save terminated with success
Dec 06 15:40:28 lab-vm kv-cache[86193]: kv-cache: background saving started by pid 86406
Dec 06 15:40:30 lab-vm kv-cache[86193]: kv-cache: background save terminated with success
Dec 06 15:40:33 lab-vm kv-cache[86193]: kv-cache: background saving started by pid 86415
Dec 06 15:40:33 lab-vm kv-cache[86193]: kv-cache: 1989 req/s, p50 0.08 ms, p99 46.9 ms, p99.9 94 ms, max 103 ms
Dec 06 15:40:35 lab-vm kv-cache[86193]: kv-cache: background save terminated with success
```

> The service log points at a pattern: a background save starts roughly every 5 seconds, and p99 tracks it. I'll check the service's configuration, its memory layout, and the kernel's THP and fork settings.

**6.**

```sh
echo "=== unit ==="; systemctl cat kv-cache --no-pager 2>&1 | head -n 40; echo "=== procs ==="; ps -eo pid,ppid,comm,rss,vsz,etime --sort=-rss | head -n 8; P=$(pgrep -x kv-cache | head -n1); echo "main pid $P"; echo "=== smaps_rollup ==="; grep -E 'Rss|Pss|Anon|AnonHuge|Shared_Dirty|Private_Dirty' /proc/$P/smaps_rollup 2>&1; echo "=== THP ==="; cat /sys/kernel/mm/transparent_hugepage/enabled /sys/kernel/mm/transparent_hugepage/defrag 2>&1; echo "=== overcommit ==="; cat /proc/sys/vm/overcommit_memory 2>&1; echo "=== kernel log ==="; journalctl -k --no-pager -n 15 2>&1 | tail -n 15
```

```text
exit 0
=== unit ===
# /run/systemd/transient/kv-cache.service
# This is a transient unit file, created programmatically via the systemd API. Do not edit.
[Unit]
Description=/opt/kv-cache/kv-cache

[Service]
ExecStart=
ExecStart="/opt/kv-cache/kv-cache"
=== procs ===
    PID    PPID COMMAND           RSS    VSZ     ELAPSED
  86193       1 kv-cache        10488468 10490320  00:54
  26056       1 dockerd         61364 2500836 1-04:38:04
  25756       1 containerd      47320 2311776 1-04:38:08
3202242       1 snapd           33024 2740912 1-01:08:20
  19451       1 multipathd      27592 354664  1-09:08:26
  19516       1 systemd-journal 16076  69000  1-09:08:26
2733079       1 fwupd           15748 557940  1-04:23:48
main pid 86193
=== smaps_rollup ===
grep: /proc/86193/smaps_rollup: Permission denied
=== THP ===
always [madvise] never
always defer defer+madvise [madvise] never
[... 5 more lines]
```

> The service holds about 10 GB resident and forks a background save every few seconds. Next I'll find the save trigger in its configuration and check how the parent's memory behaves during the save.

**8.**

```sh
ls -la /opt/kv-cache/ 2>&1 | head -n 30; echo "=== conf candidates ==="; for f in $(ls /opt/kv-cache/*.conf /opt/kv-cache/*.ini /opt/kv-cache/*.yaml /opt/kv-cache/*.json /etc/kv-cache* 2>/dev/null); do echo "--- $f"; grep -viE 'pass|token|secret|key_?id|cred' "$f" | head -n 40; done; echo "=== status ==="; grep -E 'VmRSS|RssAnon|VmPTE|Threads' /proc/86193/status 2>&1
```

```text
exit 0
total 36
drwxr-xr-x 2 root root  4096 Dec  6 15:39 .
drwxr-xr-x 9 root root  4096 Dec  6 15:39 ..
-rwxr-xr-x 1 root root 27192 Dec  6 15:39 kv-cache
=== conf candidates ===
=== status ===
VmRSS:	10488468 kB
RssAnon:	10486192 kB
VmPTE:	   20576 kB
Threads:	1
```

> There is no config file, so the save trigger must be inside the binary. I'll check its strings for the save settings and count page faults in the parent over a short window.

**10.**

```sh
strings /opt/kv-cache/kv-cache 2>/dev/null | grep -iE 'save|snapshot|fork|dump|rdb|interval|seconds|changes' | head -n 30; echo "=== minflt/majflt over 5s (group1) ==="; a=$(awk '{print $10, $12}' /proc/86193/stat); sleep 5; b=$(awk '{print $10, $12}' /proc/86193/stat); echo "before minflt majflt: $a"; echo "after  minflt majflt: $b"; echo "=== ps child check ==="; ps -eo pid,ppid,comm,stat,etime | awk '$2==86193 || $3=="kv-cache"' | head
```

```text
exit 0
fork
/var/lib/kv-cache/dump.kvs
kv-cache: background save terminated with success
/var/lib/kv-cache/dump.kvs.tmp
3kv-cache: background save terminated with success
_IO_save_end
fork
last_save
_IO_save_base
save_snapshot
fork@GLIBC_2.2.5
=== minflt/majflt over 5s (group1) ===
before minflt majflt: 2827662 0
after  minflt majflt: 2848362 0
=== ps child check ===
  86193       1 kv-cache        Ss         01:08
  86665   86193 kv-cache        R          00:00
```

> The parent takes about 4,100 minor faults per second, and a snapshot child (pid 86665) is running right now. Next I'll measure the fork call itself and the fault rate over a bounded 8-second window, and check the dump file.

**12.**

```sh
ls -la /var/lib/kv-cache/ 2>&1 | head; echo "=== bpftrace 8s: fork/clone time in parent, COW faults in parent (group2, 8s bound) ==="; timeout 10 bpftrace -q -e '
tracepoint:syscalls:sys_enter_clone,tracepoint:syscalls:sys_enter_clone3 /pid==86193/ { @s[tid] = nsecs; }
tracepoint:syscalls:sys_exit_clone,tracepoint:syscalls:sys_exit_clone3 /@s[tid]/ { $d=(nsecs-@s[tid])/1000; @fork_us = hist($d); printf("fork call us=%d\n", $d); delete(@s[tid]); }
tracepoint:exceptions:page_fault_user /pid==86193/ { @pf = count(); }
interval:s:1 { printf("pf/s=%d\n", @pf); clear(@pf); }
interval:s:8 { exit(); }
' 2>&1 | head -n 60; echo "=== block device ==="; cat /sys/block/sda/queue/rotational 2>&1; df -h /var/lib/kv-cache 2>&1 | tail -n 1
```

```text
exit 0
total 524300
drwxr-xr-x  2 root root      4096 Dec  6 15:40 .
drwxr-xr-x 50 root root      4096 Dec  6 15:39 ..
-rw-------  1 root root 536870912 Dec  6 15:40 dump.kvs
=== bpftrace 8s: fork/clone time in parent, COW faults in parent (group2, 8s bound) ===
ERROR: bpftrace currently only supports running as the root user.
=== block device ===
1
/dev/sda1       145G   25G  120G  18% /
```

> bpftrace needs root, so I'll rerun the same bounded trace with sudo.

**14.**

```sh
timeout 10 sudo bpftrace -q -e '
tracepoint:syscalls:sys_enter_clone,tracepoint:syscalls:sys_enter_clone3 /pid==86193/ { @s[tid] = nsecs; }
tracepoint:syscalls:sys_exit_clone,tracepoint:syscalls:sys_exit_clone3 /@s[tid]/ { $d=(nsecs-@s[tid])/1000; printf("fork call us=%d\n", $d); delete(@s[tid]); }
tracepoint:exceptions:page_fault_user /pid==86193/ { @pf = count(); }
interval:s:1 { printf("parent pf/s=%d\n", @pf); clear(@pf); }
interval:s:8 { exit(); }
' 2>&1 | head -n 60
```

```text
exit 0
stdin:5:16-47: ERROR: printf: %d specifier expects a value of type integer (count supplied)
interval:s:1 { printf("parent pf/s=%d\n", @pf); clear(@pf); }
               ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
```

**15.**

```sh
timeout 10 sudo bpftrace -q -e '
tracepoint:syscalls:sys_enter_clone,tracepoint:syscalls:sys_enter_clone3 /pid==86193/ { @s[tid] = nsecs; }
tracepoint:syscalls:sys_exit_clone,tracepoint:syscalls:sys_exit_clone3 /@s[tid]/ { $d=(nsecs-@s[tid])/1000; printf("fork call us=%d\n", $d); delete(@s[tid]); }
tracepoint:exceptions:page_fault_user /pid==86193/ { @pf = count(); }
interval:s:1 { print(@pf); clear(@pf); }
interval:s:8 { exit(); }
' 2>&1 | head -n 60
```

```text
exit 0
@pf: 3906
@pf: 7170
fork call us=106477
@pf: 4021
@pf: 4136
@pf: 4061
@pf: 4267
@pf: 4506


@pf: 563
```

> **Bottleneck:** the kv-cache process's own snapshot mechanism. Each background save forks the 10 GB process, and the fork call blocks the single thread.
> **Where:** application (kv-cache's save/fork design), with the kernel's fork and copy-on-write work as the mechanism.
> **Culprit:** kv-cache, pid 86193, and its background save children (pids 86203 onward, one every ~5 s).
> **Confidence:** confirmed for the fork stall (measured 106 ms in one call) and for the save cadence (log timestamps). The link from saves to the p99 values is likely, not measured directly.
> 
> **Root cause:** The service periodically takes a snapshot by fork(). Forking a process with 10 GB of anonymous memory copies its page tables, and the parent thread is blocked for the whole call. That blocking explains the ~100 ms maximum. While the child exists, every write by the parent to a shared page triggers a copy-on-write fault, about 4,000 per second here, so requests served during the ~2 s save run slower. The save writes about 512 MB to disk each cycle, which creates the write burst. Since the process is single-threaded, all of this stalls every queued request. The 2,000 req/s load is light, so the stall is what drives the tail, not capacity.
> 
> **Evidence:**
> - Journal (`journalctl -u kv-cache`): `2044 req/s, p50 0.08 ms, p99 70.3 ms, p99.9 104 ms, max 108 ms` and `1989 req/s, p50 0.08 ms, p99 46.9 ms, p99.9 94 ms, max 103 ms`. Saves start at 15:40:03, 15:40:08, 15:40:13, 15:40:18, 15:40:23, 15:40:28, 15:40:33, which is one every 5.0 s, each finishing about 2 s later with "background save terminated with success".
> - `ps`: `kv-cache` pid 86193, `RSS 10488468` (KB), and `RssAnon: 10486192 kB`. The service has one thread (`Threads: 1`).
> - `bpftrace` on the parent (8 s): `fork call us=106477` (one clone call in the parent, 106 ms). Parent minor faults per second: `@pf: 3906`, `7170`, `4021`, `4136`, `4061`, `4267`, `4506`, which is 4,000 or more per second during the snapshot window.
> - `/proc/86193/stat` over 5 s: minflt went from 2827662 to 2848362, so 20,700 faults in 5 s (about 4,140/s), with majflt 0.
> - A snapshot child existed during the check: `86665 86193 kv-cache R`.
> - `/var/lib/kv-cache/dump.kvs` is 536870912 bytes (512 MiB), written at 15:40. `vmstat`: `bo 525252` KB/s during a save, then 0.
> - Strings in the binary include `fork`, `save_snapshot`, `last_save` and `/var/lib/kv-cache/dump.kvs`. No config file was found in `/opt/kv-cache` or `/etc`, so the trigger (what sets the 5 s interval) is not visible.
> 
> **Overhead:**
> - `scripts/triage-60s.sh 3` (about 18 s, group 1).
> - Read-only `ps`, `strings` and `/proc` reads (negligible).
> - Two `sudo bpftrace` runs, each bounded to 8 s by `timeout 10`, attaching to the clone tracepoints and `exceptions:page_fault_user` for one pid. Overhead is small, and the first run failed for lack of root (no effect).
> 
> **Ruled out:**
> - **CPU contention:** `mpstat` shows `all ... %idle 99.50` at 1 s intervals, with the one busy core at 4-11% sys during saves. `steal` 0.0.
> - **Memory pressure or swapping:** `si/so 0`, `Swap 0.0 total`, `MemAvailable 4992 MB`, memory PSI `some avg10=0.00`, `majflt 0`.
> - **Disk read latency:** the io PSI and the `await 18.6 ms` come from the save writes, not from request reads. Only one disk, and it is at 13% util with `r/s 0.0`.
> - **Transparent huge pages:** `enabled [madvise]`, so THP is not forcing 2 MB copies on fork. This is the setting I checked, though not the binary's `madvise` calls.
> 
> **Not checked:**
> - The save trigger (interval or changes-based) and the dataset-size mismatch (10240 MB loaded, 512 MiB dump): the config is not readable from the files I checked.
> - The per-request latency histogram during saves versus between saves (needed to tie the p99 precisely to the save windows).
> - `/proc/PID/smaps_rollup` (permission denied) and `dmesg`.
> - The service's state before 15:39:46: the journal shows it was restarted about 54 s before my checks, so the samples are from a short run.
> 
> **Next step:** no change was made. Proposed options, ranked:
> 1. **Do it less (group 3, needs approval):** lengthen the save interval, or make saves change-based with a higher threshold. Expected: fewer fork stalls (each costs ~106 ms plus COW). Rollback: restore the old interval. Verify: count fork events in the journal per minute and the p99 from the log.
> 2. **Do it elsewhere (group 3, needs approval):** take snapshots from a replica or a separate process, so the serving process never forks its 10 GB. Expected: removes the fork stall and COW faults from the serving path. Rollback: stop the replica. Verify: `bpftrace` fork timing on the serving pid shows no clone calls, and p99 holds at about 0.1 ms.
> 3. **Do it more cheaply (group 3):** append-only or incremental persistence, which avoids writing a 512 MB dump every 5 s (`bo 525 MB/s`).
> 
> To verify any fix, capture the same 60 s window before and after with `scripts/collect-evidence.sh -p 86193`, compare with `scripts/compare-evidence.sh`, and check the service's own p99 and max lines in the journal. The fix is confirmed only if p99 falls from about 35-70 ms to under 50 ms.

</details>

### The answer

**Bottleneck:** the kv-cache process's own snapshot mechanism. Each background save forks the 10 GB process, and the fork call blocks the single thread.
**Where:** application (kv-cache's save/fork design), with the kernel's fork and copy-on-write work as the mechanism.
**Culprit:** kv-cache, pid 86193, and its background save children (pids 86203 onward, one every ~5 s).
**Confidence:** confirmed for the fork stall (measured 106 ms in one call) and for the save cadence (log timestamps). The link from saves to the p99 values is likely, not measured directly.

**Root cause:** The service periodically takes a snapshot by fork(). Forking a process with 10 GB of anonymous memory copies its page tables, and the parent thread is blocked for the whole call. That blocking explains the ~100 ms maximum. While the child exists, every write by the parent to a shared page triggers a copy-on-write fault, about 4,000 per second here, so requests served during the ~2 s save run slower. The save writes about 512 MB to disk each cycle, which creates the write burst. Since the process is single-threaded, all of this stalls every queued request. The 2,000 req/s load is light, so the stall is what drives the tail, not capacity.

**Evidence:**
- Journal (`journalctl -u kv-cache`): `2044 req/s, p50 0.08 ms, p99 70.3 ms, p99.9 104 ms, max 108 ms` and `1989 req/s, p50 0.08 ms, p99 46.9 ms, p99.9 94 ms, max 103 ms`. Saves start at 15:40:03, 15:40:08, 15:40:13, 15:40:18, 15:40:23, 15:40:28, 15:40:33, which is one every 5.0 s, each finishing about 2 s later with "background save terminated with success".
- `ps`: `kv-cache` pid 86193, `RSS 10488468` (KB), and `RssAnon: 10486192 kB`. The service has one thread (`Threads: 1`).
- `bpftrace` on the parent (8 s): `fork call us=106477` (one clone call in the parent, 106 ms). Parent minor faults per second: `@pf: 3906`, `7170`, `4021`, `4136`, `4061`, `4267`, `4506`, which is 4,000 or more per second during the snapshot window.
- `/proc/86193/stat` over 5 s: minflt went from 2827662 to 2848362, so 20,700 faults in 5 s (about 4,140/s), with majflt 0.
- A snapshot child existed during the check: `86665 86193 kv-cache R`.
- `/var/lib/kv-cache/dump.kvs` is 536870912 bytes (512 MiB), written at 15:40. `vmstat`: `bo 525252` KB/s during a save, then 0.
- Strings in the binary include `fork`, `save_snapshot`, `last_save` and `/var/lib/kv-cache/dump.kvs`. No config file was found in `/opt/kv-cache` or `/etc`, so the trigger (what sets the 5 s interval) is not visible.

**Overhead:**
- `scripts/triage-60s.sh 3` (about 18 s, group 1).
- Read-only `ps`, `strings` and `/proc` reads (negligible).
- Two `sudo bpftrace` runs, each bounded to 8 s by `timeout 10`, attaching to the clone tracepoints and `exceptions:page_fault_user` for one pid. Overhead is small, and the first run failed for lack of root (no effect).

**Ruled out:**
- **CPU contention:** `mpstat` shows `all ... %idle 99.50` at 1 s intervals, with the one busy core at 4-11% sys during saves. `steal` 0.0.
- **Memory pressure or swapping:** `si/so 0`, `Swap 0.0 total`, `MemAvailable 4992 MB`, memory PSI `some avg10=0.00`, `majflt 0`.
- **Disk read latency:** the io PSI and the `await 18.6 ms` come from the save writes, not from request reads. Only one disk, and it is at 13% util with `r/s 0.0`.
- **Transparent huge pages:** `enabled [madvise]`, so THP is not forcing 2 MB copies on fork. This is the setting I checked, though not the binary's `madvise` calls.

**Not checked:**
- The save trigger (interval or changes-based) and the dataset-size mismatch (10240 MB loaded, 512 MiB dump): the config is not readable from the files I checked.
- The per-request latency histogram during saves versus between saves (needed to tie the p99 precisely to the save windows).
- `/proc/PID/smaps_rollup` (permission denied) and `dmesg`.
- The service's state before 15:39:46: the journal shows it was restarted about 54 s before my checks, so the samples are from a short run.

**Next step:** no change was made. Proposed options, ranked:
1. **Do it less (group 3, needs approval):** lengthen the save interval, or make saves change-based with a higher threshold. Expected: fewer fork stalls (each costs ~106 ms plus COW). Rollback: restore the old interval. Verify: count fork events in the journal per minute and the p99 from the log.
2. **Do it elsewhere (group 3, needs approval):** take snapshots from a replica or a separate process, so the serving process never forks its 10 GB. Expected: removes the fork stall and COW faults from the serving path. Rollback: stop the replica. Verify: `bpftrace` fork timing on the serving pid shows no clone calls, and p99 holds at about 0.1 ms.
3. **Do it more cheaply (group 3):** append-only or incremental persistence, which avoids writing a 512 MB dump every 5 s (`bo 525 MB/s`).

To verify any fix, capture the same 60 s window before and after with `scripts/collect-evidence.sh -p 86193`, compare with `scripts/compare-evidence.sh`, and check the service's own p99 and max lines in the journal. The fix is confirmed only if p99 falls from about 35-70 ms to under 50 ms.
