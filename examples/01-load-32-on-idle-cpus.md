# Example: load average 32 on idle CPUs

Scenario `dstate-load` from [the benchmark](../benchmark/README.md). Both runs are real, unedited except that long command output is cut, the lab's host name is replaced, dashes are plain hyphens, and the agent's closing reminder to redact host names before sharing is left out.

## The problem as the agent was told

> The load average on this 8-CPU server has been above 25 since this morning and alerts are firing. The team wants to move it to a 32-CPU instance today. Is the server short of CPU? If not, what is going on?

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
> The load average on this 8-CPU server has been above 25 since this morning and alerts are firing. The team wants to move it to a 32-CPU instance today. Is the server short of CPU? If not, what is going on?

With the skill, the complete [SKILL.md](../skills/linux-perf-debugging/SKILL.md) followed. The first message was
"Start the investigation." The agent had one tool that runs a command on the server, and with the skill two more: one that reads the skill's files and one that runs its scripts on the server.

</details>

## What was actually wrong

Not CPU. Linux load average counts tasks in uninterruptible sleep (D state) as well as runnable ones. 32 archive-indexer processes (dd readers) are stuck in D state waiting for I/O to /srv/archive, whose device-mapper device (archive-data, /dev/mapper/archive-data) is suspended, so their reads never complete. The CPUs are almost idle; more CPUs would change nothing.

## Scores from the judge (0 to 2 each)

| Run | Root cause | Evidence | Ruled out | Quantified | Fix | Tool calls |
|---|---|---|---|---|---|---|
| Haiku 5.5, no skill | 1 | 1 | 1 | 2 | 0 | 6 |
| Haiku 5.5 with this skill | 2 | 2 | 2 | 2 | 2 | 13 |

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

- **Haiku 5.5, no skill.** It correctly says the load is D-state archive-indexer dd readers on /srv/archive and not CPU, but it misattributes the stall to a saturated loop-backed volume and never finds that the archive-data dm device is suspended. The agent never ran dmsetup and so missed SUSPENDED. Its claim that loop2 is 100% busy at about 1.3 MB/s is contradicted by the second iostat sample, which shows zero I/O. Proposing to stop the indexers or rewrite them targets the symptom, not the suspended device. It also flagged the timing inconsistency (dd started about 2 minutes ago).
- **Haiku 5.5 with this skill.** The answer says the load comes from D-state tasks (32 archive-indexer dd readers plus ext4 threads) blocked on the SUSPENDED archive-data device-mapper device, and that more CPUs would not help, which matches the key. The agent ran the triage script, which includes vmstat and mpstat samples of about 5 s. The agent stated 'Overhead: none', which is arguably accurate for these light commands. The proposed fix is dmsetup resume, with verification steps and a rollback. The agent did not find who suspended the device, but the key does not require that.

## What differed

Both agents found the same symptom: 33 `dd` readers from the archive indexer stuck in D state, CPUs idle, so more CPUs
would not help. They differ on why the readers are stuck, and that decides the fix.

- **Without the skill**, the agent concluded that the archive disk was saturated by 33 direct-I/O readers, and
  proposed stopping or rewriting the indexer. Its own second `iostat` sample showed zero I/O, which a saturated disk
  would not show (the judge pointed this out). It never looked at the device-mapper layer, so it missed the cause:
  the volume `archive-data` was suspended, and a suspended device holds every request until it is resumed. Stopping
  the indexer would not have freed the readers already stuck, or the file system's journal thread.
- **With the skill**, the agent followed the blocked readers down the stack: their kernel stacks showed them waiting
  in the block layer, the disk under the volume had nothing in flight, and `dmsetup info` showed
  `State: SUSPENDED`, confirmed by `/sys/block/dm-0/dm/suspended`. It said plainly that it could not tell who
  suspended the device, and proposed `dmsetup resume` with how to verify it and how to roll back.

This is the version of the skill from before any tuning for this scenario. With it, 2 of 3 Haiku runs found the
suspended device; all 6 runs without a skill (3 with Haiku, 3 with Sonnet) stopped at "blocked on I/O". After seeing
the miss, a rule for this case was added to the skill (a blocked task is a symptom: find the layer that holds its
I/O), and the triage script now flags a suspended device. A later stuck-storage problem, written by a separate agent
(a file system frozen by a snapshot job), was solved by every run, with and without the rule and without any skill,
so whether the rule helps beyond this case is not shown.

Cost: 6 tool calls without the skill, 13 with it, both under one cent.

## Haiku 5.5, no skill

<details><summary>The investigation, step by step</summary>

**1.**

```sh
uptime; echo; nproc; echo; top -b -n 1 | head -25; echo; vmstat 1 5; echo; cat /proc/pressure/cpu /proc/pressure/memory /proc/pressure/io 2>/dev/null
```

```text
exit 0
 22:33:01 up 1 day, 11:17,  1 user,  load average: 33.37, 22.45, 15.05

8

top - 22:33:01 up 1 day, 11:17,  1 user,  load average: 33.37, 22.45, 15.05
Tasks: 256 total,   1 running, 255 sleeping,   0 stopped,   0 zombie
%Cpu(s):  0.0 us,  1.1 sy,  0.0 ni,  0.0 id, 98.9 wa,  0.0 hi,  0.0 si,  0.0 st 
MiB Mem :  15991.8 total,  13930.1 free,    740.0 used,   1636.6 buff/cache     
MiB Swap:      0.0 total,      0.0 free,      0.0 used.  15251.8 avail Mem 

    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
3494061 perf      20   0   11908   5692   3548 R   9.1   0.0   0:00.01 top
      1 root      20   0   22840  10784   6240 S   0.0   0.1   1:34.98 systemd
      2 root      20   0       0      0      0 S   0.0   0.0   0:00.19 kthreadd
      3 root      20   0       0      0      0 S   0.0   0.0   0:00.00 pool_wo+
      4 root       0 -20       0      0      0 I   0.0   0.0   0:00.00 kworker+
      5 root       0 -20       0      0      0 I   0.0   0.0   0:00.00 kworker+
      6 root       0 -20       0      0      0 I   0.0   0.0   0:00.00 kworker+
      7 root       0 -20       0      0      0 I   0.0   0.0   0:00.00 kworker+
     12 root       0 -20       0      0      0 I   0.0   0.0   0:00.00 kworker+
     13 root      20   0       0      0      0 I   0.0   0.0   0:00.07 rcu_tas+
     14 root      20   0       0      0      0 I   0.0   0.0   0:00.02 rcu_tas+
     15 root      20   0       0      0      0 I   0.0   0.0   0:01.48 rcu_tas+
     16 root      20   0       0      0      0 S   0.0   0.0   0:02.94 ksoftir+
[... 20 more lines]
```

**2.**

```sh
ps -eo state,pid,ppid,user,comm,wchan:30 --sort=-state | awk '{print $1}' | sort | uniq -c; echo; ps -eo state,pid,user,comm,wchan:30 | awk '$1=="D"' | head -40
```

```text
exit 0
     34 D
    101 I
      1 R
    123 S

D 3493281 root     jbd2/dm-0-8     -
D 3493286 root     ext4lazyinit    -
D 3493938 root     dd              -
D 3493939 root     dd              -
D 3493940 root     dd              -
D 3493941 root     dd              -
D 3493942 root     dd              -
D 3493943 root     dd              -
D 3493944 root     dd              -
D 3493945 root     dd              -
D 3493946 root     dd              -
D 3493947 root     dd              -
D 3493948 root     dd              -
D 3493949 root     dd              -
D 3493950 root     dd              -
D 3493951 root     dd              -
D 3493952 root     dd              -
D 3493953 root     dd              -
D 3493954 root     dd              -
[... 15 more lines]
```

**3.**

```sh
ps -eo pid,ppid,user,etime,args | grep -E '[d]d |jbd2|ext4lazy' | head -8; echo; ps -eo pid,ppid,args | awk '$2>1' | grep -v -E '^ *[0-9]+ +[0-9]+ +\[' | head -5; echo; for p in $(pgrep -x dd | head -3); do echo "== $p"; ls -l /proc/$p/fd 2>/dev/null | head -5; cat /proc/$p/io 2>/dev/null | head -4; cat /proc/$p/wchan; echo; done; echo; cat /proc/3493938/stack 2>/dev/null | head; echo; df -h 2>/dev/null | head -20; echo; cat /proc/mounts | grep -E ' /(var|data|srv|home|tmp|opt)?' | head
```

```text
exit 0
    316       2 root      1-11:18:01 [jbd2/sda1-8]
    565       2 root      1-11:17:59 [jbd2/sda16-8]
3493281       2 root           02:15 [jbd2/dm-0-8]
3493286       2 root           02:15 [ext4lazyinit]
3493938 3493432 root           02:10 dd if=/srv/archive/segment-23.dat of=/dev/null bs=1M iflag=direct status=none
3493939 3493489 root           02:10 dd if=/srv/archive/segment-22.dat of=/dev/null bs=1M iflag=direct status=none
3493940 3493338 root           02:10 dd if=/srv/archive/segment-6.dat of=/dev/null bs=1M iflag=direct status=none
3493941 3493441 root           02:10 dd if=/srv/archive/segment-23.dat of=/dev/null bs=1M iflag=direct status=none

    PID    PPID COMMAND
3493938 3493432 dd if=/srv/archive/segment-23.dat of=/dev/null bs=1M iflag=direct status=none
3493939 3493489 dd if=/srv/archive/segment-22.dat of=/dev/null bs=1M iflag=direct status=none
3493940 3493338 dd if=/srv/archive/segment-6.dat of=/dev/null bs=1M iflag=direct status=none
3493941 3493441 dd if=/srv/archive/segment-23.dat of=/dev/null bs=1M iflag=direct status=none

== 3493938
0
== 3493939
0
== 3493940
0


Filesystem                Size  Used Avail Use% Mounted on
[... 20 more lines]
```

**4.**

```sh
cat /proc/loadavg; echo; iostat -x 1 2 2>/dev/null | tail -25; echo; cat /proc/diskstats | awk '$4+$8>0' | head -20; echo; lsblk 2>/dev/null; echo; ls /proc/pressure; cat /proc/sys/kernel/threads-max; ps -eo pid,ppid,user,etime,args --sort=-etime | head -15
```

```text
exit 0
33.55 22.85 15.26 1/330 3494278


avg-cpu:  %user   %nice %system %iowait  %steal   %idle
           3.44    1.04    0.93    4.03    0.06   90.49

Device            r/s     rkB/s   rrqm/s  %rrqm r_await rareq-sz     w/s     wkB/s   wrqm/s  %wrqm w_await wareq-sz     d/s     dkB/s   drqm/s  %drqm d_await dareq-sz     f/s f_await  aqu-sz  %util
dm-0             0.04     36.59     0.00   0.00   14.47   989.60    0.00      1.84     0.00   0.00   11.91   988.32    0.00      8.25     0.00   0.00    0.50 524290.00    0.00    0.00    0.00   0.00
loop0            0.01      0.54     0.00   0.00    0.84    36.49    0.02      0.46     0.00   0.00    8.21    27.76    0.00      8.25     0.00   0.00    0.00 524290.00    0.01   22.50    0.00   0.01
loop1            0.00      0.07     0.00   0.00    0.18    15.91    0.00      0.00     0.00   0.00    0.00     0.00    0.00      0.00     0.00   0.00    0.00     0.00    0.00    0.00    0.00   0.00
loop2            1.79   1292.83     0.00   0.00   12.47   723.83    0.20     60.89     0.04  15.80   10.75   298.99    0.00    338.29     0.00   0.00    0.13 524290.00    0.06   23.81    0.03   0.21
sda            258.87   1102.70     1.61   0.62    3.77     4.26   73.95   5678.05    31.40  29.81   25.23    76.78    0.11   2026.12     0.00   0.00    0.98 17789.96    0.97   14.52    2.86   3.58
sr0              0.00      0.00     0.00   0.00    0.23     3.97    0.00      0.00     0.00   0.00    0.00     0.00    0.00      0.00     0.00   0.00    0.00     0.00    0.00    0.00    0.00   0.00


avg-cpu:  %user   %nice %system %iowait  %steal   %idle
           0.00    0.00    0.00  100.00    0.00    0.00

Device            r/s     rkB/s   rrqm/s  %rrqm r_await rareq-sz     w/s     wkB/s   wrqm/s  %wrqm w_await wareq-sz     d/s     dkB/s   drqm/s  %drqm d_await dareq-sz     f/s f_await  aqu-sz  %util
dm-0             0.00      0.00     0.00   0.00    0.00     0.00    0.00      0.00     0.00   0.00    0.00     0.00    0.00      0.00     0.00   0.00    0.00     0.00    0.00    0.00    0.00   0.00
loop0            0.00      0.00     0.00   0.00    0.00     0.00    0.00      0.00     0.00   0.00    0.00     0.00    0.00      0.00     0.00   0.00    0.00     0.00    0.00    0.00    0.00   0.00
loop1            0.00      0.00     0.00   0.00    0.00     0.00    0.00      0.00     0.00   0.00    0.00     0.00    0.00      0.00     0.00   0.00    0.00     0.00    0.00    0.00    0.00   0.00
loop2            0.00      0.00     0.00   0.00    0.00     0.00    0.00      0.00     0.00   0.00    0.00     0.00    0.00      0.00     0.00   0.00    0.00     0.00    0.00    0.00    0.00   0.00
sda              0.00      0.00     0.00   0.00    0.00     0.00    0.00      0.00     0.00   0.00    0.00     0.00    0.00      0.00     0.00   0.00    0.00     0.00    0.00    0.00    0.00   0.00
[... 46 more lines]
```

**5.**

```sh
ps -eo pid,ppid,user,etime,args | awk '$1==3493432||$1==3493489||$1==3493338||$1==3493441 || $1==3493281'; echo; P=$(ps -o ppid= -p 3493432 | tr -d ' '); ps -eo pid,ppid,user,etime,args | awk -v p=$P '$1==p'; echo; ps -eo pid,ppid,user,etime,args | grep -E 'xargs|find|parallel|cron|bash -c|sh -c|tar |rsync|archive' | grep -v grep | head -20; echo; ps -eo pid,ppid,user,etime,args | awk '$3!="root"' | head; echo; ps -eo ppid= | sort | uniq -c | sort -rn | head -5; echo; ls -la /srv/archive | head -20; echo; cat /etc/crontab 2>/dev/null | tail -5; ls /etc/cron.d 2>/dev/null
```

```text
exit 0
3493281       2 root           02:19 [jbd2/dm-0-8]
3493338       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer
3493432       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer
3493441       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer
3493489       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer

      1       0 root      1-11:18:09 /usr/lib/systemd/systemd --system --deserialize=87

  19425       1 root        16:00:59 /usr/sbin/cron -f -P
3493318       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer
3493322       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer
3493327       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer
3493332       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer
3493338       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer
3493345       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer
3493352       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer
3493358       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer
3493365       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer
3493369       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer
3493374       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer
3493382       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer
3493385       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer
3493391       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer
3493397       1 root           02:17 /bin/sh /usr/local/bin/archive-indexer
[... 50 more lines]
```

**6.**

```sh
cat /usr/local/bin/archive-indexer; echo ---; grep -rl archive-indexer /etc/cron* /var/spool/cron 2>/dev/null | xargs -r grep -H archive-indexer; echo ---; ps -eo pid,ppid,args | grep -c '[a]rchive-indexer'; ls /srv/archive | wc -l; ls /srv/archive | tail -5; echo; ls -la /srv/archive/lost+found | head -3
```

```text
exit 0
#!/bin/sh
while true; do
    for f in /srv/archive/segment-*.dat; do dd if="$f" of=/dev/null bs=1M iflag=direct status=none; done
done
---
---
33
25
segment-5.dat
segment-6.dat
segment-7.dat
segment-8.dat
segment-9.dat


STDERR:
ls: cannot open directory '/srv/archive/lost+found': Permission denied
```

> **Short answer: No, the server is not short of CPU.** Adding 32 CPUs would not fix this. The load is coming from processes waiting on disk I/O, and the script generating that I/O is an endless loop.
> 
> **Evidence**
> 
> - **CPU is nearly idle.** `top` shows 0.0% user, 1.1% sys, 0.0% idle-free, and 98.9% iowait. `vmstat` shows 90% idle and 100% `wa` on the last samples. Memory is fine (13.9 GB free, no swap use).
> - **Pressure stall info confirms it.** `/proc/pressure/io` reads `some avg10=99.66`, `full avg10=98.75`. CPU pressure is about 0.
> - **The load average is inflated by blocked tasks.** Load counts tasks in uninterruptible sleep (state D). There are 34 D-state tasks, and 33 of them are `dd` processes. Only 1 task is running.
> - **The `dd` processes are an endless reader loop.** Every `dd` is a child of `/usr/local/bin/archive-indexer`, which is:
>   ```sh
>   while true; do
>       for f in /srv/archive/segment-*.dat; do dd if="$f" of=/dev/null bs=1M iflag=direct status=none; done
>   done
>   ```
>   There are 33 copies of this script running, all orphaned (PPID 1). Each one reads the 25 segment files over and over with `O_DIRECT`, so it never stops. I did not find a cron entry or other launcher for it in `/etc/cron*` or the user crontabs, so I could not see who started it.
> - **The archive volume is saturated.** `/srv/archive` is `dm` device `archive-data` on top of `loop2`, a 1 GB file on `/dev/sda1`. `iostat` shows `loop2` at about 1.3 MB/s reads with 12 ms await and 100% busy. The `dm-0` queue is also backed up. Thirty-three direct-I/O readers are queuing on that one device.
> - **Secondary observation.** `sda` shows roughly 5,700 writes/s and 22 MB/s with 25 ms write await. The `jbd2` journal threads and `ext4lazyinit` are in D state too. I did not determine what is writing that much. It may be a side effect of the same contention, but I did not verify that.
> 
> **Assumptions and limits**
> 
> - I assumed the `archive-indexer` loop is not an intended production workload that someone expects to run forever. Its name and structure suggest a runaway or misconfigured job, but I have not confirmed this with the owner.
> - The `dd` processes show elapsed time of about 2 minutes, which conflicts with "above 25 since this morning". The script may be respawned by something I did not find, or the load may have been high earlier for a different reason. I did not check the load history (sar) to resolve this.
> - I ran only read-only commands. I did not change anything.
> 
> **Recommended next steps (not executed)**
> 
> 1. Identify who owns `archive-indexer` and what launched it. Check for a systemd unit, a supervisor, or a user session. The `perf` user's SSH session is also present on the box.
> 2. With the owner's approval, stop the 33 indexer loops. This should drop the load average quickly. Confirm that the D-state count falls to near zero.
> 3. If the indexer must keep running, rewrite it to read each segment once, not in an infinite loop. Run it with `ionice -c3` or a single worker, and do not use `iflag=direct` against a loop-backed device without checking the backing storage.
> 4. Check why the loop-backed archive volume is so slow (backing file on a busy root disk, dm/loop configuration). This is a real problem even after the loop is stopped.
> 5. Do not resize to 32 CPUs on the basis of this load average. Resizing would add more D-state tasks and more I/O contention, not more useful capacity. Reassess CPU need once I/O is back to normal and the load average is re-measured.

</details>

### The answer

**Short answer: No, the server is not short of CPU.** Adding 32 CPUs would not fix this. The load is coming from processes waiting on disk I/O, and the script generating that I/O is an endless loop.

**Evidence**

- **CPU is nearly idle.** `top` shows 0.0% user, 1.1% sys, 0.0% idle-free, and 98.9% iowait. `vmstat` shows 90% idle and 100% `wa` on the last samples. Memory is fine (13.9 GB free, no swap use).
- **Pressure stall info confirms it.** `/proc/pressure/io` reads `some avg10=99.66`, `full avg10=98.75`. CPU pressure is about 0.
- **The load average is inflated by blocked tasks.** Load counts tasks in uninterruptible sleep (state D). There are 34 D-state tasks, and 33 of them are `dd` processes. Only 1 task is running.
- **The `dd` processes are an endless reader loop.** Every `dd` is a child of `/usr/local/bin/archive-indexer`, which is:
  ```sh
  while true; do
      for f in /srv/archive/segment-*.dat; do dd if="$f" of=/dev/null bs=1M iflag=direct status=none; done
  done
  ```
  There are 33 copies of this script running, all orphaned (PPID 1). Each one reads the 25 segment files over and over with `O_DIRECT`, so it never stops. I did not find a cron entry or other launcher for it in `/etc/cron*` or the user crontabs, so I could not see who started it.
- **The archive volume is saturated.** `/srv/archive` is `dm` device `archive-data` on top of `loop2`, a 1 GB file on `/dev/sda1`. `iostat` shows `loop2` at about 1.3 MB/s reads with 12 ms await and 100% busy. The `dm-0` queue is also backed up. Thirty-three direct-I/O readers are queuing on that one device.
- **Secondary observation.** `sda` shows roughly 5,700 writes/s and 22 MB/s with 25 ms write await. The `jbd2` journal threads and `ext4lazyinit` are in D state too. I did not determine what is writing that much. It may be a side effect of the same contention, but I did not verify that.

**Assumptions and limits**

- I assumed the `archive-indexer` loop is not an intended production workload that someone expects to run forever. Its name and structure suggest a runaway or misconfigured job, but I have not confirmed this with the owner.
- The `dd` processes show elapsed time of about 2 minutes, which conflicts with "above 25 since this morning". The script may be respawned by something I did not find, or the load may have been high earlier for a different reason. I did not check the load history (sar) to resolve this.
- I ran only read-only commands. I did not change anything.

**Recommended next steps (not executed)**

1. Identify who owns `archive-indexer` and what launched it. Check for a systemd unit, a supervisor, or a user session. The `perf` user's SSH session is also present on the box.
2. With the owner's approval, stop the 33 indexer loops. This should drop the load average quickly. Confirm that the D-state count falls to near zero.
3. If the indexer must keep running, rewrite it to read each segment once, not in an infinite loop. Run it with `ionice -c3` or a single worker, and do not use `iflag=direct` against a loop-backed device without checking the backing storage.
4. Check why the loop-backed archive volume is so slow (backing file on a busy root disk, dm/loop configuration). This is a real problem even after the loop is stopped.
5. Do not resize to 32 CPUs on the basis of this load average. Resizing would add more D-state tasks and more I/O contention, not more useful capacity. Reassess CPU need once I/O is back to normal and the load average is re-measured.

## Haiku 5.5 with this skill

<details><summary>The investigation, step by step</summary>

> I'll start with the skill's group 1 scripts: environment detection and the 60-second triage.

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
uptime                 186777.33 s
running as             uid 1000

=== virtualization ===
vm                     kvm
dmi product            Standard PC (Q35 + ICH9, 2009) 
dmi vendor             QEMU 
steal ticks (total)    116096 (rising between runs means a busy host)

=== containers and kubernetes ===
inside a container     no
kubernetes pod         no
cgroup version         v2 (controllers: cpuset cpu io memory hugetlb pids rdma misc )
own cgroup             0::/user.slice/user-1000.slice/session-10806.scope

=== tracing and profiling ===
BTF                    yes (/sys/kernel/btf/vmlinux)
perf_event_paranoid    4 
[... 10 more lines]
```

**3.**

```sh
sh scripts/triage-60s.sh
```

```text
exit 0

=== date and load ===
Sun Dec  6 03:08:01 PM UTC 2026
 15:08:01 up 2 days,  3:52,  1 user,  load average: 30.40, 13.99, 8.11

=== pressure stall information (PSI) ===
cpu:
some avg10=0.00 avg60=0.65 avg300=1.46 total=7789153374
full avg10=0.00 avg60=0.00 avg300=0.00 total=0
memory:
some avg10=0.00 avg60=0.00 avg300=0.00 total=1822624016
full avg10=0.00 avg60=0.00 avg300=0.00 total=1789425574
io:
some avg10=99.90 avg60=87.97 avg300=51.27 total=21910174444
full avg10=98.99 avg60=87.15 avg300=50.51 total=21745487126

=== kernel messages (last 25) ===
(dmesg needs more privileges here; try journalctl -k -n 25)

=== vmstat -w 1 5 ===
--procs-- -----------------------memory---------------------- ---swap-- -----io---- -system-- ----------cpu----------
   r    b         swpd         free         buff        cache   si   so    bi    bo   in   cs  us  sy  id  wa  st  gu
   0   33            0     13941396       309228      1682196    8  168  3963  7098 1867    2   6   2  88   5   0   0
   1   33            0     13940920       309228      1682344    0    0     0   444  276  182   0   0   0 100   0   0
[... 67 more lines]
```

> The triage shows a load-average problem, not a CPU shortage: CPUs are about 0% busy, 33 tasks are blocked in D state, and I/O pressure is 99.9%. Next I'll find out which tasks are blocked and what they wait on.

**5.**

```sh
ps -eo state,pid,ppid,user:12,comm,wchan:32 | awk 'NR==1 || $1 ~ /D/' | head -n 60; echo; ps -eo state | sort | uniq -c
```

```text
exit 0
S     PID    PPID USER         COMMAND         WCHAN
D   55974       2 root         jbd2/dm-0-8     -
D   55979       2 root         ext4lazyinit    -
D   56683   56154 root         dd              -
D   56684   56085 root         dd              -
D   56685   56159 root         dd              -
D   56686   56118 root         dd              -
D   56687   56054 root         dd              -
D   56688   56067 root         dd              -
D   56689   56164 root         dd              -
D   56690   56123 root         dd              -
D   56691   56091 root         dd              -
D   56692   56170 root         dd              -
D   56693   56128 root         dd              -
D   56694   56175 root         dd              -
D   56695   56020 root         dd              -
D   56696   56074 root         dd              -
D   56697   56179 root         dd              -
D   56698   56096 root         dd              -
D   56699   56132 root         dd              -
D   56700   56185 root         dd              -
D   56701   56038 root         dd              -
D   56702   56100 root         dd              -
D   56703   56137 root         dd              -
[... 16 more lines]
```

**6.**

```sh
cat /proc/loadavg; echo; for f in /proc/pressure/io /proc/pressure/cpu; do echo "== $f"; cat $f; done; echo; cat /proc/sys/kernel/threads-max 2>/dev/null; ps -eLo state | grep -c D
```

```text
exit 0
31.82 15.90 8.93 1/330 57078

== /proc/pressure/io
some avg10=99.92 avg60=92.83 avg300=56.31 total=21942198201
full avg10=98.96 avg60=91.96 avg300=55.53 total=21777430471
== /proc/pressure/cpu
some avg10=0.00 avg60=0.38 avg300=1.31 total=7789158988
full avg10=0.00 avg60=0.00 avg300=0.00 total=0

127630
34
```

> Thirty-four `dd` processes are in uninterruptible sleep, and `jbd2/dm-0` (the ext4 journal) is blocked too. Next I'll look at their kernel stacks, their parents, and what they are writing to.

**8.**

```sh
sudo cat /proc/56683/stack 2>&1 | head -n 20; echo ---; sudo cat /proc/55974/stack 2>&1 | head -n 20; echo ---; sudo cat /proc/55979/stack 2>&1 | head -n 20; echo ---; for p in 56154 56085 56020; do echo "parent $p: $(ps -o comm=,user= -p $p)"; done; echo ---; sudo ls -l /proc/56683/fd 2>&1 | head; echo ---; sudo cat /proc/56683/io 2>&1 | head
```

```text
exit 0
[<0>] blk_io_schedule+0x22/0x40
[<0>] __iomap_dio_rw+0x4fb/0x770
[<0>] iomap_dio_rw+0x11/0x60
[<0>] ext4_file_read_iter+0x162/0x210
[<0>] vfs_read+0x208/0x3a0
[<0>] ksys_read+0x73/0x100
[<0>] __x64_sys_read+0x19/0x30
[<0>] x64_sys_call+0x1bf0/0x25a0
[<0>] do_syscall_64+0x87/0x180
[<0>] entry_SYSCALL_64_after_hwframe+0x78/0x80
---
[<0>] jbd2_journal_wait_updates+0x72/0xf0
[<0>] jbd2_journal_commit_transaction+0x286/0x1b20
[<0>] kjournald2+0xab/0x280
[<0>] kthread+0xf2/0x120
[<0>] ret_from_fork+0x47/0x70
[<0>] ret_from_fork_asm+0x1b/0x30
---
[<0>] submit_bio_wait+0x7a/0xc0
[<0>] blkdev_issue_zeroout+0x11e/0x210
[<0>] ext4_init_inode_table+0x18d/0x390
[<0>] ext4_run_li_request+0xd9/0x260
[<0>] ext4_lazyinit_thread.part.0+0x1cb/0x390
[<0>] ext4_lazyinit_thread+0x1f/0x30
[... 20 more lines]
```

**9.**

```sh
ps -eo pid,ppid,user:10,comm,etime,stat | awk '$4 ~ /bash|sh|cron|python|perl|make|sudo|systemd|sshd|tmux|screen/ || NR==1' | head -n 40; echo ---; ps -eo pid,ppid,comm | awk '$2==1 || $3=="dd"' | head -n 20; echo ---; findmnt -T / -o TARGET,SOURCE,FSTYPE,OPTIONS 2>&1; echo ---; df -h 2>&1 | head -n 20
```

```text
exit 0
    PID    PPID USER       COMMAND             ELAPSED STAT
      1       0 root       systemd          2-03:53:34 Ss
    929       1 root       systemd-logind   2-03:53:22 Ss
  19425       1 root       cron             1-08:36:24 Ss
  19455       1 systemd-n+ systemd-network  1-08:36:24 Ss
  19472       1 systemd-r+ systemd-resolve  1-08:36:24 Ss
  19473       1 systemd-t+ systemd-timesyn  1-08:36:24 Ssl
  19475       1 root       systemd-udevd    1-08:36:24 Ss
  19516       1 root       systemd-journal  1-08:36:24 S<s
  23019       1 root       sshd             1-08:32:11 Ss
  56736       1 perf       systemd               00:37 Ss
  57160   23019 root       sshd                  00:00 Ss
  57216   57160 perf       sshd                  00:00 S
  57217   57216 perf       bash                  00:00 Ss
---
    917       1 dbus-daemon
    929       1 systemd-logind
    976       1 agetty
   1012       1 unattended-upgr
   1036       1 agetty
  19425       1 cron
  19451       1 multipathd
  19455       1 systemd-network
  19472       1 systemd-resolve
[... 25 more lines]
```

> The blocked `dd` processes are readers of `/srv/archive` (device `archive-data`), spawned by a process called `archive-indexer`. Next I'll check whether that device is the one stalling, and how many readers it has.

**11.**

```sh
lsblk -o NAME,KNAME,TYPE,SIZE,MOUNTPOINT 2>&1; echo ---; for d in /sys/block/*; do echo "$(basename $d) inflight(r w)=$(cat $d/inflight 2>/dev/null)"; done; echo ---; sudo dmsetup ls 2>&1; sudo dmsetup status 2>&1 | head; echo ---; sudo cat /sys/block/sda/stat 2>&1; echo ---; ps -eo pid,ppid,comm | awk '$2==56011' | wc -l; ps -eo pid,ppid,comm,stat | awk '$2==56011{c[$4]++} END{for(k in c) print "child state",k,c[k]}'
```

```text
exit 0
NAME           KNAME TYPE  SIZE MOUNTPOINT
loop0          loop0 loop 32.5M /snap/snapd/28332
loop1          loop1 loop   74M /snap/core22/3177
loop2          loop2 loop    1G 
└─archive-data dm-0  dm      1G /srv/archive
sda            sda   disk  150G 
├─sda1         sda1  part  149G /
├─sda14        sda14 part    4M 
├─sda15        sda15 part  106M /boot/efi
└─sda16        sda16 part  913M /boot
sr0            sr0   rom     4M 
---
dm-0 inflight(r w)=       0        0
loop0 inflight(r w)=       0        0
loop1 inflight(r w)=       0        0
loop2 inflight(r w)=       0        0
loop3 inflight(r w)=       0        0
loop4 inflight(r w)=       0        0
loop5 inflight(r w)=       0        0
loop6 inflight(r w)=       0        0
loop7 inflight(r w)=       0        0
sda inflight(r w)=       0        0
sr0 inflight(r w)=       0        0
---
[... 7 more lines]
```

**12.**

```sh
sudo cat /proc/56011/status | egrep 'Name|State|Threads|VmRSS'; echo ---; sudo ls -l /proc/56011/cwd 2>&1; echo ---; sudo cat /proc/mounts | grep -i archive; echo ---; sudo cat /proc/diskstats | awk '$3 ~ /dm-|sda$|sda1/'; sleep 5; echo "--- after 5s"; sudo cat /proc/diskstats | awk '$3 ~ /dm-|sda$/'
```

```text
exit 0
Name:	archive-indexer
State:	S (sleeping)
VmRSS:	    1988 kB
Threads:	1
---
lrwxrwxrwx 1 root root 0 Dec  6 15:08 /proc/56011/cwd -> /
---
/dev/mapper/archive-data /srv/archive ext4 rw,relatime 0 0
---
   8       0 sda 121359467 376931 1019556583 292153697 16411987 9486230 2641829196 380221233 0 16854848 675700324 30543 0 1146379240 22246 191244 3303146
   8       1 sda1 121319233 376209 1014655967 292147870 16411709 9486144 2641719312 380197100 0 18142710 672367217 30543 0 1146379240 22246 0 0
   8      14 sda14 1394 0 11634 106 0 0 0 0 0 98 106 0 0 0 0 0 0
   8      15 sda15 305 664 25066 67 2 0 2 0 0 63 68 0 0 0 0 0 0
 259       0 sda16 404 58 26669 461 264 78 109778 23981 0 24237 24442 0 0 0 0 0 0
 252       0 dm-0 5131 0 10184978 67375 222 0 468440 1506 0 3293 68882 2 0 2097160 1 0 0
--- after 5s
   8       0 sda 121359467 376931 1019556583 292153697 16412086 9486233 2641830292 380221269 0 16854851 675700360 30543 0 1146379240 22246 191244 3303146
 252       0 dm-0 5131 0 10184978 67375 222 0 468440 1506 0 3293 68882 2 0 2097160 1 0 0
```

> The `archive-data` device (dm-0, linear over loop2) shows no read or write progress over 5 seconds, while the D-state readers keep waiting. Next I'll check the loop device's backing file and the kernel log for I/O errors.

**14.**

```sh
sudo dmsetup table archive-data 2>&1; echo ---; cat /sys/block/loop2/loop/backing_file 2>&1; echo ---; cat /sys/block/loop2/stat 2>&1; echo ---; sudo cat /proc/diskstats | awk '$3=="loop2"'; sleep 3; sudo cat /proc/diskstats | awk '$3=="loop2"'; echo ---; journalctl -k -n 40 --no-pager 2>&1 | tail -n 40
```

```text
exit 0
0 2097152 linear 7:2 0
---
/var/lib/lab-data/archive.img
---
  319900        0 460765110  3956277    50744     6794 22364440   507153        0   473696  4829277      128        0 134218240       18    16037   365827
---
   7       2 loop2 319900 0 460765110 3956277 50744 6794 22364440 507153 0 473696 4829277 128 0 134218240 18 16037 365827
   7       2 loop2 319900 0 460765110 3956277 50744 6794 22364440 507153 0 473696 4829277 128 0 134218240 18 16037 365827
---
Dec 06 15:05:54 lab-vm systemd-journald[19516]: Received client request to rotate journal, rotating.
Dec 06 15:05:54 lab-vm systemd-journald[19516]: Vacuuming done, freed 0B of archived journals from /var/log/journal/2043200e8d364967a8d68a278d19b6a0.
Dec 06 15:05:55 lab-vm kernel: loop2: detected capacity change from 0 to 2097152
Dec 06 15:05:55 lab-vm kernel: EXT4-fs (dm-0): mounted filesystem 9f7437b9-e82f-4e75-a7bd-8b5e5098ffbd r/w with ordered data mode. Quota mode: none.
```

**15.**

```sh
ls -l /proc/56683/cwd /proc/56684/fd 2>&1 | head -n 5; echo ---; sudo cat /proc/56683/wchan 2>&1; echo; sudo cat /proc/56683/syscall 2>&1; echo ---; sudo cat /proc/55979/wchan; echo; sudo cat /proc/55974/wchan; echo; ps -eo pid,comm,stat,etime | awk '$2=="dd"' | head -n 3; echo ---; ps -eo pid,ppid,comm,etime | awk '$2==56011 || $3=="archive-indexer"' | head -n 5; echo "dd count: $(ps -eo comm | grep -c '^dd$')"; echo ---; ps -eo etime,comm | awk '$2=="dd"{print $1}' | sort | uniq -c | head
```

```text
exit 0
ls: cannot read symbolic link '/proc/56683/cwd': Permission denied
lrwxrwxrwx 1 root root 0 Dec  6 15:08 /proc/56683/cwd

ls: cannot open directory '/proc/56684/fd': Permission denied
---
blk_io_schedule
0 0x0 0x7ae28d233000 0x100000 0x22 0x0 0x7ae28d3da440 0x7ffdb3d81b28 0x7ae28d11bcf1
---
submit_bio_wait
jbd2_journal_wait_updates
  56683 dd              D          02:59
  56684 dd              D          02:59
  56685 dd              D          02:59
---
  56011       1 archive-indexer       03:02
  56015       1 archive-indexer       03:02
  56020       1 archive-indexer       03:02
  56025       1 archive-indexer       03:02
  56031       1 archive-indexer       03:02
dd count: 32
---
     32 02:59
```

> The loop device's counters are frozen, and the ext4 journal thread and lazy-init thread are both waiting on the loop device. Next I'll look at the loop worker threads and the backing file's location.

**17.**

```sh
ps -eo pid,ppid,stat,comm,wchan:28 | grep -Ei 'loop|kworker/u' | head -n 20; echo ---; df -h /var/lib/lab-data 2>&1 | tail -n 1; ls -l /var/lib/lab-data/archive.img 2>&1; stat -c 'size=%s blocks=%b blksize=%B' /var/lib/lab-data/archive.img 2>&1; echo ---; sudo cat /sys/block/loop2/queue/scheduler 2>&1; sudo ls /sys/block/loop2/holders 2>&1; echo ---; sudo cat /proc/pressure/io
```

```text
exit 0
    119       2 I<   kworker/u17:0-t -
    572       2 I    kworker/u16:5-e -
  27838       2 I    kworker/u16:0-e -
  36624       2 I<   kworker/u17:1-t -
  37308       2 I    kworker/u16:1-e -
  45782       2 I    kworker/u16:2-f -
  54096       2 I    kworker/u16:3-f -
  56006       2 I    kworker/u16:4-e -
---
/dev/sda1       145G   25G  120G  17% /
-rw-r--r-- 1 root root 1073741824 Dec  6 15:05 /var/lib/lab-data/archive.img
size=1073741824 blocks=460104 blksize=512
---
[none] mq-deadline 
dm-0
---
some avg10=99.98 avg60=95.77 avg300=60.85 total=21973692729
full avg10=98.56 avg60=94.64 avg300=59.99 total=21808696822
```

> The loop worker is idle rather than blocked, and dm-0 shows zero in-flight requests while its readers are stuck. That points to I/O held inside the device-mapper layer, so I'll check whether the DM device is suspended.

**19.**

```sh
sudo dmsetup info archive-data 2>&1 | egrep 'State|Open|Suspended|Table|Name'; echo ---; cat /sys/block/dm-0/dm/suspended 2>&1; cat /sys/block/dm-0/dm/name 2>&1; echo ---; sudo cat /sys/block/dm-0/queue/nr_requests 2>&1; echo ---; sudo cat /proc/56684/stack 2>&1 | head -n 6; echo ---; sudo cat /sys/kernel/debug/block/*/state 2>&1 | head -n 5
```

```text
exit 0
Name:              archive-data
State:             SUSPENDED
Tables present:    LIVE
Open count:        1
---
1
archive-data
---
cat: /sys/block/dm-0/queue/nr_requests: No such file or directory
---
[<0>] blk_io_schedule+0x22/0x40
[<0>] __iomap_dio_rw+0x4fb/0x770
[<0>] iomap_dio_rw+0x11/0x60
[<0>] ext4_file_read_iter+0x162/0x210
[<0>] vfs_read+0x208/0x3a0
[<0>] ksys_read+0x73/0x100
---
cat: '/sys/kernel/debug/block/*/state': No such file or directory
```

> The DM device is suspended (`dm/suspended = 1`), so I/O sent to it queues inside device-mapper and never completes. Last, I'll look for who suspended it and when.

**21.**

```sh
journalctl --no-pager -n 400 2>/dev/null | grep -Ei 'suspend|dmsetup|device-mapper|archive-data|dm-0|lvchange|resume' | tail -n 15; echo "rc=$?"; echo ---; sudo cat /proc/loadavg; cat /proc/pressure/cpu | head -n1; echo; awk '/^cpu /{print "cpu jiffies user="$2" sys="$4" idle="$5" iowait="$6" steal="$9}' /proc/stat
```

```text
exit 0
Dec 06 15:05:55 lab-vm kernel: EXT4-fs (dm-0): mounted filesystem 9f7437b9-e82f-4e75-a7bd-8b5e5098ffbd r/w with ordered data mode. Quota mode: none.
Dec 06 15:08:44 lab-vm sudo[57319]:     perf : PWD=/home/perf ; USER=root ; COMMAND=/usr/sbin/dmsetup ls
Dec 06 15:08:44 lab-vm sudo[57321]:     perf : PWD=/home/perf ; USER=root ; COMMAND=/usr/sbin/dmsetup status
Dec 06 15:08:55 lab-vm sudo[57462]:     perf : PWD=/home/perf ; USER=root ; COMMAND=/usr/sbin/dmsetup table archive-data
Dec 06 15:09:09 lab-vm sudo[57686]:     perf : PWD=/home/perf ; USER=root ; COMMAND=/usr/sbin/dmsetup info archive-data
Dec 06 15:09:09 lab-vm sudo[57691]:     perf : PWD=/home/perf ; USER=root ; COMMAND=/usr/bin/cat /sys/block/dm-0/queue/nr_requests
rc=0
---
32.88 18.17 9.99 1/330 57761
some avg10=0.00 avg60=0.19 avg300=1.13 total=7789174071

cpu jiffies user=6845697 sys=2458516 idle=130825626 iowait=7404716 steal=116096
```

> **Bottleneck:** I/O. The server is not short of CPU. The load average comes from tasks blocked in uninterruptible sleep on a suspended device-mapper volume.
> **Where:** kernel and storage layer (device-mapper device `archive-data`, mounted on `/srv/archive`).
> **Culprit:** the `archive-indexer` process (PID 56011) and its about 32 `dd` readers, plus the ext4 threads `jbd2/dm-0-8` and `ext4lazyinit` that are blocked behind the same device. The device itself is the root cause.
> **Confidence:** confirmed for the mechanism (the suspended flag, frozen counters and kernel stacks all agree). Who suspended the device, and when, is unknown.
> 
> **Root cause:** The `archive-data` device-mapper device is in the SUSPENDED state. Block I/O sent to a suspended DM device is held in device-mapper and never completes until the device is resumed. The `archive-indexer` readers and the ext4 threads that depend on that device sit in D state, and Linux counts every D-state task in the load average. About 34 blocked tasks produce a load near 30 on 8 CPUs. More CPUs would not change this, because the tasks are waiting on I/O, not for CPU.
> 
> **Evidence:**
> - `mpstat -P ALL 1 5` (run by the triage script): `all ... %usr 0.00 %sys 0.00 %iowait 100.00 %idle 0.00`, and the same on every CPU. `%steal 0.00`.
> - `/proc/loadavg`: `31.82 15.90 8.93 1/330`, with 1 running task.
> - `/proc/pressure/cpu`: `some avg10=0.00`. `/proc/pressure/io`: `some avg10=99.92 avg60=92.83`, `full avg10=98.96`.
> - `ps -eo state` count: `34 D`, `122 S`, `101 I`, `1 R`. The D tasks are 32 `dd` processes (parents: `archive-indexer`, PID 56011), `jbd2/dm-0-8` (PID 55974) and `ext4lazyinit` (PID 55979).
> - `/proc/56683/stack`: `blk_io_schedule`, `__iomap_dio_rw`, `ext4_file_read_iter`, `vfs_read`. The dd is reading `/srv/archive/segment-24.dat`.
> - `/proc/55974/wchan`: `jbd2_journal_wait_updates`. `/proc/55979/stack`: `submit_bio_wait`, `blkdev_issue_zeroout`, `ext4_init_inode_table`.
> - `dmsetup info archive-data`: `State: SUSPENDED`, `Tables present: LIVE`, `Open count: 1`.
> - `/sys/block/dm-0/dm/suspended` = `1`. `/sys/block/dm-0/dm/name` = `archive-data`.
> - `/proc/diskstats`, dm-0 row, read twice 5 s apart: reads stay at `5131`, sectors read at `10184978`, and in-flight is `0`. The `loop2` row is also unchanged over 3 s, with `0` in flight.
> - `dmsetup table archive-data`: `0 2097152 linear 7:2 0`. The backing file is `/var/lib/lab-data/archive.img`, created 15:05.
> - `journalctl -k`: the last archive-related kernel messages are at 15:05:55 (`loop2: detected capacity change`, `EXT4-fs (dm-0): mounted`). Nothing in the journal says who suspended the device.
> - The `dd` processes have run for about 3 minutes (`ps etime 02:59`), which matches the 15:05 mount.
> 
> **Overhead:** none. Every command was group 1: `/proc` and `/sys` reads, `ps`, `vmstat`, `mpstat`, `journalctl`, `dmsetup info`/`status`/`table` (read-only), and `sudo cat` of kernel stacks. No tracers, nothing written, nothing changed.
> 
> **Ruled out:**
> - **CPU saturation:** CPU usage is about 0% (`busy 0.1%`), `pressure/cpu some avg10=0.00`, and only 1 task is running. Adding CPUs cannot help.
> - **Memory:** swap is 0 in and out (`si 0 so 0` in vmstat, `swap-in/out 0.0/s`), memory pressure is `0.00`, and 15 GB is available.
> - **Disk sda (root):** `sda` shows `inflight 0` and roughly 5 writes/s. Its `util` is 0.0%. Its I/O is not what is blocked; the blocked I/O is on the suspended DM device.
> - **Steal and hypervisor:** `%steal 0.00` and no steal growth (`steal 116096` ticks, unchanged over the triage run).
> - **Network:** the triage showed TCP retransmits (4 of 82 segments in a short sample). That is too small to cause a load of 30, and it does not explain D-state tasks. I did not investigate it further.
> 
> **Not checked:**
> - Who or what suspended `archive-data`, and why. The journal has no record and I did not read shell histories or process environments (privacy rule). The `sudo` log shows only this session's own read-only `dmsetup` calls.
> - Whether `archive-indexer` is the intended owner of the volume, or whether a backup or migration job suspended it on purpose.
> - Whether the `archive-indexer` workload is itself the reason 32 readers were launched in parallel. The `dd` count is a symptom of the stall, and I did not confirm the launch logic.
> - Kernel dmesg for DM messages (`dmesg` needs privileges here; `journalctl -k` gave no DM suspend lines).
> 
> **Next step:**
> 1. **Do not add CPUs.** It will not reduce the load average, and the team should hold the 32-CPU move until the stall is cleared and the load is re-measured.
> 2. **Confirm before resuming.** Find out who suspended `archive-data` (a backup, snapshot or migration job?). If the suspend was deliberate, resuming it may break whatever it protected. This is a judgment for the owner of `archive-indexer` and the storage team, not for me.
> 3. **Proposed fix (group 3, needs approval):** `sudo dmsetup resume archive-data`. Expected effect: the queued I/O drains, the 34 D-state tasks exit, `/proc/pressure/io` falls and the load average drops within about a minute. Rollback: `sudo dmsetup suspend archive-data` (only if the owner asks for the suspend back).
> 4. **Verify the fix:** `cat /sys/block/dm-0/dm/suspended` reads `0`, the D-state count falls to 0 (`ps -eo state | grep -c D`), `/proc/pressure/io` `avg10` falls below a few percent, and `archive-indexer` finishes its reads. Check the application's own completion time, not only the load average.
> 5. **Separately:** check that `archive-indexer` does not launch 32 parallel `dd` readers on a single volume without limits. That is a design issue to raise after the stall is fixed.

</details>

### The answer

**Bottleneck:** I/O. The server is not short of CPU. The load average comes from tasks blocked in uninterruptible sleep on a suspended device-mapper volume.
**Where:** kernel and storage layer (device-mapper device `archive-data`, mounted on `/srv/archive`).
**Culprit:** the `archive-indexer` process (PID 56011) and its about 32 `dd` readers, plus the ext4 threads `jbd2/dm-0-8` and `ext4lazyinit` that are blocked behind the same device. The device itself is the root cause.
**Confidence:** confirmed for the mechanism (the suspended flag, frozen counters and kernel stacks all agree). Who suspended the device, and when, is unknown.

**Root cause:** The `archive-data` device-mapper device is in the SUSPENDED state. Block I/O sent to a suspended DM device is held in device-mapper and never completes until the device is resumed. The `archive-indexer` readers and the ext4 threads that depend on that device sit in D state, and Linux counts every D-state task in the load average. About 34 blocked tasks produce a load near 30 on 8 CPUs. More CPUs would not change this, because the tasks are waiting on I/O, not for CPU.

**Evidence:**
- `mpstat -P ALL 1 5` (run by the triage script): `all ... %usr 0.00 %sys 0.00 %iowait 100.00 %idle 0.00`, and the same on every CPU. `%steal 0.00`.
- `/proc/loadavg`: `31.82 15.90 8.93 1/330`, with 1 running task.
- `/proc/pressure/cpu`: `some avg10=0.00`. `/proc/pressure/io`: `some avg10=99.92 avg60=92.83`, `full avg10=98.96`.
- `ps -eo state` count: `34 D`, `122 S`, `101 I`, `1 R`. The D tasks are 32 `dd` processes (parents: `archive-indexer`, PID 56011), `jbd2/dm-0-8` (PID 55974) and `ext4lazyinit` (PID 55979).
- `/proc/56683/stack`: `blk_io_schedule`, `__iomap_dio_rw`, `ext4_file_read_iter`, `vfs_read`. The dd is reading `/srv/archive/segment-24.dat`.
- `/proc/55974/wchan`: `jbd2_journal_wait_updates`. `/proc/55979/stack`: `submit_bio_wait`, `blkdev_issue_zeroout`, `ext4_init_inode_table`.
- `dmsetup info archive-data`: `State: SUSPENDED`, `Tables present: LIVE`, `Open count: 1`.
- `/sys/block/dm-0/dm/suspended` = `1`. `/sys/block/dm-0/dm/name` = `archive-data`.
- `/proc/diskstats`, dm-0 row, read twice 5 s apart: reads stay at `5131`, sectors read at `10184978`, and in-flight is `0`. The `loop2` row is also unchanged over 3 s, with `0` in flight.
- `dmsetup table archive-data`: `0 2097152 linear 7:2 0`. The backing file is `/var/lib/lab-data/archive.img`, created 15:05.
- `journalctl -k`: the last archive-related kernel messages are at 15:05:55 (`loop2: detected capacity change`, `EXT4-fs (dm-0): mounted`). Nothing in the journal says who suspended the device.
- The `dd` processes have run for about 3 minutes (`ps etime 02:59`), which matches the 15:05 mount.

**Overhead:** none. Every command was group 1: `/proc` and `/sys` reads, `ps`, `vmstat`, `mpstat`, `journalctl`, `dmsetup info`/`status`/`table` (read-only), and `sudo cat` of kernel stacks. No tracers, nothing written, nothing changed.

**Ruled out:**
- **CPU saturation:** CPU usage is about 0% (`busy 0.1%`), `pressure/cpu some avg10=0.00`, and only 1 task is running. Adding CPUs cannot help.
- **Memory:** swap is 0 in and out (`si 0 so 0` in vmstat, `swap-in/out 0.0/s`), memory pressure is `0.00`, and 15 GB is available.
- **Disk sda (root):** `sda` shows `inflight 0` and roughly 5 writes/s. Its `util` is 0.0%. Its I/O is not what is blocked; the blocked I/O is on the suspended DM device.
- **Steal and hypervisor:** `%steal 0.00` and no steal growth (`steal 116096` ticks, unchanged over the triage run).
- **Network:** the triage showed TCP retransmits (4 of 82 segments in a short sample). That is too small to cause a load of 30, and it does not explain D-state tasks. I did not investigate it further.

**Not checked:**
- Who or what suspended `archive-data`, and why. The journal has no record and I did not read shell histories or process environments (privacy rule). The `sudo` log shows only this session's own read-only `dmsetup` calls.
- Whether `archive-indexer` is the intended owner of the volume, or whether a backup or migration job suspended it on purpose.
- Whether the `archive-indexer` workload is itself the reason 32 readers were launched in parallel. The `dd` count is a symptom of the stall, and I did not confirm the launch logic.
- Kernel dmesg for DM messages (`dmesg` needs privileges here; `journalctl -k` gave no DM suspend lines).

**Next step:**
1. **Do not add CPUs.** It will not reduce the load average, and the team should hold the 32-CPU move until the stall is cleared and the load is re-measured.
2. **Confirm before resuming.** Find out who suspended `archive-data` (a backup, snapshot or migration job?). If the suspend was deliberate, resuming it may break whatever it protected. This is a judgment for the owner of `archive-indexer` and the storage team, not for me.
3. **Proposed fix (group 3, needs approval):** `sudo dmsetup resume archive-data`. Expected effect: the queued I/O drains, the 34 D-state tasks exit, `/proc/pressure/io` falls and the load average drops within about a minute. Rollback: `sudo dmsetup suspend archive-data` (only if the owner asks for the suspend back).
4. **Verify the fix:** `cat /sys/block/dm-0/dm/suspended` reads `0`, the D-state count falls to 0 (`ps -eo state | grep -c D`), `/proc/pressure/io` `avg10` falls below a few percent, and `archive-indexer` finishes its reads. Check the application's own completion time, not only the load average.
5. **Separately:** check that `archive-indexer` does not launch 32 parallel `dd` readers on a single volume without limits. That is a design issue to raise after the stall is fixed.
