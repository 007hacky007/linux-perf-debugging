# Playbook: tasks blocked in D state, disks idle

Run `scripts/blocked-check.sh` first (run_skill_script): it samples the D-state threads twice, names the layer they wait on (from kernel stacks with root, else from device-mapper state, disk completions and NFS mounts) and the processes that could hold it, and prints a CONFIRM command per suspect. Run its CONFIRM lines as printed; use the steps below only for what its verdict leaves open, and for the fix.

Use when triage flags `blocked-tasks` or `dm-...-suspended`, or load is high while CPUs idle, and the disks under the blocked tasks do little I/O. Blocked tasks are the symptom. The answer must name the layer that holds the I/O and the process or job that put it there.

## Step 1 (group 1, sudo reads): who is blocked and where
Use a PID/TID from triage's "threads in D state" section.
```
sudo ps -eLo state,pid,tid,wchan:32,comm | awk '$1=="D"' | head -n 30; echo "== stack"; sudo cat /proc/PID/task/TID/stack
```
Read the top kernel frames:
- `percpu_rwsem_wait` directly above `vfs_write` -> a frozen file system (fsfreeze, a snapshot or backup tool). Go to step 3.
- `rpc_` or `nfs_` frames -> an NFS server that does not answer. Look for "not responding" in step 2.
- `jbd2_` frames -> the ext4 journal; its commit waits on the device or on a frozen or held layer.
- `blk_io_schedule`, `io_schedule` or `rq_qos_wait` -> the device or an io.max throttle. If the device is busy, switch to `playbooks/disk.md`.
- `rwsem_down_*`, `mutex_lock` or `down()` -> a kernel lock, not disk: the holder is another task. Go to step 3.

## Step 2 (group 1): is the I/O slow or stuck, and the state of each layer
```
for d in /sys/block/*; do echo "${d##*/} stat: $(cat $d/stat) inflight: $(cat $d/inflight)"; done; sleep 5; echo "== after 5 s"; for d in /sys/block/*; do echo "${d##*/} stat: $(cat $d/stat) inflight: $(cat $d/inflight)"; done; echo "== dm"; grep . /sys/block/dm-*/dm/name /sys/block/dm-*/dm/suspended; echo "== md"; cat /proc/mdstat; echo "== nfs"; grep nfs /proc/mounts; echo "== kernel log"; sudo dmesg -T | tail -n 30
```
- In `stat`, field 1 is reads completed and field 5 writes completed. Look at the device under the blocked tasks' file system: tasks wait but its counts do not move -> the I/O is held in a layer above the disk, not served slowly by it.
- `dm/suspended` 1 -> a suspended device-mapper device (`sudo dmsetup info` shows State SUSPENDED); I/O to it waits until it is resumed.
- A failed md array in /proc/mdstat, NFS "not responding" in the kernel log -> that layer.

## Step 3 (group 1): name the holder
The layer is held by someone. List the newest processes (started near the onset):
```
ps -eo pid,etimes,args --sort=-etimes | tail -n 15
```
Then inspect the suspect (or the parent of a short-lived tool such as fsfreeze or dmsetup) in one command:
```
P=PID; ps -o pid,ppid,etimes,args -p $P; cat /proc/$P/cgroup; sudo cat /proc/$P/stack; ls -l /proc/$P/fd | head -n 20
```
- Its arguments name the mount or device; its cgroup names its unit or job; `etimes` (seconds) matches the onset.
- For a kernel lock or a file: find the file the waiters use (`ls -l /proc/PID/fd` of a waiter), then `sudo lsof PATH` lists every process that has it open. The one that is not waiting is the holder; inspect it as above.

## Proof (all needed)
The blocked tasks and their count, their wait point (stack), the device and the layers under it with the state of each (stat not moving, `suspended 1`), and the holder process with what it did and when.

## Rule out (measure each)
- Slow device: completed I/O moves in step 2 and triage await is normal.
- io.max throttle: no `rq_qos_wait` in the stack; `cat /sys/fs/cgroup/CGROUP/io.max` shows no limit.
- Memory: triage shows no swapping and no memory pressure.

## Fix (group 3, propose only)
- Frozen file system: thaw it, `fsfreeze -u MOUNT`, then fix the job that froze it so it always thaws and holds the freeze briefly. Verify: D-state count 0 in `ps -eLo state | grep -c D`, step 2 completions move, the app metric recovers.
- Suspended device-mapper device: resume it and fix the tool that suspended it. Verify the same way.
- NFS: restore the server or path; kernel lock: stop or fix the holder.
