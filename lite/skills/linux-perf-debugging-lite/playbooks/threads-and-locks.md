# Playbook: application threads wait (locks, futex, sleep)

Run `scripts/proc-check.sh PID` first (run_skill_script): it prints where the process's threads spend their time (on CPU, waiting for a CPU, in D state, asleep), the busiest threads, wchan groups, context-switch rates and its limits, and a CONFIRM command per suspect. Run its CONFIRM lines as printed; use the steps below only for what its verdict leaves open, and for the fix.

Use when an application is slow but triage finds no busy resource (`flags: none`), or its threads wait on futexes, mutexes or locks. Find where its threads spend their time, then who holds what they wait for. A futex count alone is not proof: idle pool threads wait in futex too.

## Step 1 (group 1): on-CPU versus waiting, per thread
```
P=PID; ps -o nlwp= -p $P; pidstat -t -u -p $P 1 5 | grep Average | head -n 30; grep ctxt_switches /proc/$P/status
```
- One thread near 100% while the rest are idle -> work serialized on one thread (often the lock holder): profile it (step 3, perf).
- All threads low %CPU -> they wait off-CPU: step 2.
- nonvoluntary switches high and rising -> CPU contention: switch to `playbooks/run-queue.md`.

## Step 2 (sudo read): where the threads park, grouped
```
sudo ps -eLo state,pid,tid,wchan:32,comm | awk '$2==PID {print $1, $4, $5}' | sort | uniq -c | sort -rn; sudo cat /proc/PID/task/TID/stack
```
(Pick TID from the largest waiting group; one stack is enough.)
- futex waits -> user lock waits, or an idle pool. A lock: the process is busy and the waiting threads wake many times a second (`voluntary_ctxt_switches` in `/proc/PID/task/TID/status`, read twice). An idle pool uses no CPU and stays asleep. epoll, accept or a condition wait between requests -> idle: exclude it.
- pipe or socket reads -> waiting on another party: resolve the fd (`ls -l /proc/PID/fd`, `ss -tunap`) and follow the wait into the peer process.
- `rwsem_down_*`, `mutex_lock`, `down()` -> a kernel lock; `io_schedule` -> disk (`playbooks/disk.md`); `percpu_rwsem_wait` -> frozen file system (`playbooks/blocked-io.md`).
- Fallback when tracers fail: run the same ps line 5 times, 1 s apart, in one loop (a sampled off-CPU profile).

## Step 3 (group 2): how long they wait, and who wakes them
State overhead first: scheduler tracing, cost tracks the switch rate, PID-filtered, 10 s. First run `scripts/offcpu-check.sh PID` (run_skill_script, sudo: true): offcputime for 8 s, waits grouped by type, with a verdict. By hand, never inside `timeout 10`: the tool's own duration ends it, a timeout of the same length kills it before it prints. The largest stacks come last.
```
sudo offcputime-bpfcc -f -p PID 10 | tail -n 15
sudo offwaketime-bpfcc -f -p PID 10 | tail -n 10
sudo perf record -F 99 -g -p PID -o - -- sleep 10 | sudo perf report -i - -n --stdio --sort comm,symbol | head -n 60
```
- offcputime: off-CPU time per stack (microseconds). The lock wait as a share of the thread's time is the impact: 80% waiting on a lock -> up to 5x (1 / (1 - 0.8)).
- offwaketime: the waker stack shows who released the wait: the holder's code path.
- perf: what the busy thread (the holder) does while others wait.

## Step 4: name the holder
- In-process: the one busy thread from step 1, with its hot function from perf.
- Another process: find the file or socket the waiters use (`ls -l /proc/PID/fd`), then `sudo lsof PATH` lists who else has it open. Inspect that process: `ps -o pid,etimes,args -p HPID; sudo cat /proc/HPID/stack`.

## Memory-map lock (mmap_lock) stalls
- Symptom: p99 or max far above a low median, in bursts, on an idle host; threads caught briefly in D state in `rwsem_down_write_slowpath` or `rwsem_down_read_slowpath` under `vm_mmap_pgoff`, `__vm_munmap`, mprotect, brk or page faults (`lock_mm_and_find_vma`). proc-check and offcpu-check report them.
- Holder: its own threads (mmap, munmap, mprotect, brk, page faults), or another process walking its memory: a reader of `/proc/PID/smaps`, `numa_maps`, `pagemap` or `maps` (monitoring agents), or a debugger or profiler (ptrace, process_vm_readv). A smaps read walks every page-table entry under that lock: with 4 KB pages, 8 GB of RSS is about 2 million entries, tens of ms per read.
- Confirm: proc-check lists other processes with its /proc files open; strace the reader (`sudo timeout 6 strace -f -tt -T -e trace=openat,read -p READER 2>&1 | grep -E '/proc/PID/smaps|<0[.]0[1-9]|<0[.][1-9]' | tail -n 20`): its reads last as long as the stalls and repeat at their interval; `time sudo cat /proc/PID/smaps > /dev/null` times one walk. No reader seen: offcpu-check's CONFIRM (a system-wide perf filtered to smaps and walk_page) shows who walks.
- Fix (group 3, propose): the reader uses `/proc/PID/smaps_rollup` or `/proc/PID/status` (VmRSS, RssAnon) instead of smaps, reads less often, or skips large processes; the application reuses buffers instead of mmap and munmap per request; huge pages for a large mapping make the walk 512 times shorter. Verify: p99 and max fall to near the median; roll back the reader's config.

## Proof (all needed)
The holder, the waiters, wait and hold durations, and the wait as a share of request time.

## Rule out (measure each)
- Idle pool waits: stacks show waits between requests, not on the request path.
- CPU saturation: schedstat wait share or nonvoluntary switches low.
- Disk: no `io_schedule` or D state; pidstat -d shows no I/O for the process.

## Fix (group 3, propose only)
- Shorten the critical section, split the lock, or resize the thread pool; stop or reschedule an outside holder.
- Pinning experiment only to confirm contention: save `taskset -cp PID`, then `taskset -cp 0 PID`; rollback `taskset -cp ORIGCPULIST PID`. Do not ship the pinning.
- Verify: offcputime wait share falls, the app metric recovers.
