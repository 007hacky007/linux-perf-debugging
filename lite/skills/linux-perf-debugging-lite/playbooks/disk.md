# Playbook: disk busy or slow

Run `scripts/disk-check.sh` first (run_skill_script): it prints iostat-style numbers per device, the processes and cgroups that issue the I/O with their I/O class, each disk's scheduler, dirty memory, io.max limits against the observed rate, sync mounts and loop devices, and a CONFIRM command per suspect. Run its CONFIRM lines as printed; use the steps below only for what its verdict leaves open, and for the fix.

Use when triage flags `disk-DEV-busy`, `disk-DEV-slow`, `io-pressure` or `iowait` and the device does I/O. Apps wait on the file system, not on the disk: a busy disk proves nothing until you show who issues the I/O and that the app waits on it.

## Read triage's iostat first
- `r_await` matters most; sustained above about 10 ms under load suggests a slow or overloaded disk (cloud volumes: about 50 ms). High `w_await` is usually write-back nobody waits on.
- High await with a deep queue (`aqu-sz`) = the workload saturates it. High await with a queue near 1-2 and normal request sizes = the device itself is slow.
- `%util` is a weak signal on SSD, NVMe, RAID and cloud volumes. `%iowait` is CPU idle time, not disk load.

## Step 1 (group 1): who issues the I/O
```
echo "== pidstat -d"; pidstat -d 1 5 | grep Average; echo "== df"; df -h | head -n 20; echo "== mounts"; findmnt -o TARGET,OPTIONS | head -n 30; echo "== dirty"; grep -E 'Dirty|Writeback' /proc/meminfo
```
- The top reader or writer and its share of the device's kB/s from iostat.
- Device busy but no process's kB_wr/s adds up to it -> the kernel writes on someone's behalf: a loop device worker (`loopN`), the ext4 journal (`jbd2`), writeback flushers, or a `sync` or `dirsync` mount option that turns each small write into a flush. Name the real issuer in step 3.
- A file system past about 90% full allocates slowly.

## Step 2 (group 1): how the top writer writes, and any limit
```
P=PID; cat /proc/$P/io; for f in /proc/$P/fdinfo/*; do echo "${f##*/} $(grep flags $f)"; done | head -n 30; ls -l /proc/$P/fd | head -n 30; G=/sys/fs/cgroup$(sed -n 's/^0:://p' /proc/$P/cgroup); echo "== $G"; cat $G/io.max $G/io.pressure; cat $G/io.stat; sleep 5; cat $G/io.stat
```
- `write_bytes` in /proc/PID/io is what the process sent to the block layer.
- fdinfo `flags` is octal: O_DSYNC is 010000, O_SYNC is 04010000 -> every write waits for the device.
- io.stat growing at exactly the io.max rate (a round number) -> I/O throttling: that limit is the cause.

## Step 3 (group 2): confirm the issuer and the latency
State overhead first. `biotop` is low cost; `ext4slower` times every file system operation.
```
sudo biotop-bpfcc -C 5 2
sudo biolatency-bpfcc -m -D 10 1
sudo timeout -s INT 10 ext4slower-bpfcc 10
```
- biotop names the process (or kernel thread) issuing block I/O and its share.
- ext4slower prints nothing over 10 ms -> the app does not wait on storage: storage is cleared.
- Fallback if BCC fails: read `/proc/PID/io` of every candidate twice in one loop, 5 s apart, and compare with iostat.

## One service slow beside a busy neighbour: its own I/O class
- A busy disk with a low await (a few ms) delays a normal reader by a few ms only. When one service waits tens of ms while the heavy issuer does not, compare their I/O classes before blaming the neighbour:
```
ionice -p PID; ionice -p OTHERPID; cat /sys/block/DEV/queue/scheduler; ps -o pid,ni,cls,unit,comm -p PID,OTHERPID
```
- `idle` on the slow one, `none` or `best-effort` on the other, and `[mq-deadline]` or `[bfq]` as the scheduler: the idle class is the cause. Those schedulers dispatch an idle-class request only while no other request is queued (mq-deadline: or after `prio_aging_expire`, 10 s by default), so the service waits for gaps in the other I/O. `[none]` and `[kyber]` ignore I/O classes. (Not from Gregg's material, which ties I/O classes to the old CFQ scheduler: checked in the lab on Ubuntu 24.04, kernel 6.8.)
- Where the class comes from: `systemctl show UNIT -p IOSchedulingClass -p IOSchedulingPriority -p Nice`, or an `ionice -c 3` in the launcher.
- Proof: the two classes, the scheduler, and the wait in the queue (`sudo biolatency-bpfcc -Q -D 10 1`, or `sudo timeout 10 biosnoop-bpfcc -Q | grep COMM | tail -n 20`: queue time far above the device time).
- Fix (group 3, propose): remove `IOSchedulingClass=idle` from the unit and restart it, or at run time `ionice -c 2 -n 4 -p PID` for each of its threads; rollback `ionice -c 3 -p PID`. Throttling the neighbour (io.max, IOReadBandwidthMax) only shortens the wait; it leaves the service behind every other I/O.
- On a VM the `rotational` flag says nothing about the real disk: do not conclude "spinning disk" from it.

## Proof (all needed)
Per-device latency and utilization, the writer and its share, its sync pattern, any I/O limit next to the observed rate, and that the app waits (file system latency, or its threads in `io_schedule`).

## Rule out (measure each)
- Another writer: biotop or pidstat -d shares.
- The slow service's own I/O class or priority: `ionice -p PID` (see above).
- io.max throttle: io.stat rate against io.max.
- Memory: si/so in triage; a disk busy from swapping is a memory problem (`playbooks/memory.md`).
- Full file system: df.

## Fix (group 3, propose only)
- Move or reschedule the batch writer (do it later, do it less). Or lower its I/O priority: save `ionice -p PID`, then `ionice -c 3 -p PID`; rollback `ionice -c OLDCLASS -n OLDLEVEL -p PID`.
- Drop an unneeded sync option or O_SYNC; raise io.max (save the old line, rollback by writing it back).
- Verify: iostat await and the app metric return to normal.
