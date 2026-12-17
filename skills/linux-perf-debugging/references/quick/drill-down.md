# Drill-down analysis: quick card

Condensed from `references/methods/drill-down.md`. Open a section of the full file only when this card is not enough.

## When it applies
- Triage (problem statement, 60-second checks, USE, workload characterization) pointed at a resource, layer, process or time window.
- A metric is clearly abnormal and you do not know why, or you must clear or implicate a layer ("is it really the disk?").
- You must pick the next tracer, probe or map key, or decide whether to keep digging.

## Steps, in order
1. Before drilling: confirm the problem shows as app latency or throughput. Check deploys and config changes near the start; a revert may be the whole fix. Run cheap counters before tracers. Record negative findings.
2. Start at the highest-level metric that reflects pain. Split it into components (layers, processes, threads, CPUs, devices, code paths). Pick the largest or strongest clue. Repeat until a cause you can act on. Ask why about five times; a tool must answer each why.
3. First split: CPU time close to elapsed -> profile the code; far below -> off-CPU analysis. Then follow the largest thread state: user -> CPU profile; system -> syscall counts, kernel stacks; runnable -> `runqlat`, throttling, steal; sleeping -> off-CPU stacks, then the waker; lock -> the lock, then its holder; anonymous paging -> memory limits.
4. Tracing ladder, cheap to expensive: list probes, count a family, add keys (`comm`/`pid`, then a field), stacks, histograms. Per-event output only for rare or threshold-filtered events.
5. Storage: file system latency first, then block, then device. The lowest layer where a slow mode appears is where it originates.
6. Size it: share of request time. Removing 90% blocked time gives at most about 10x.

## Commands
Group 2, overhead about rate x per-event cost / CPUs; each stops within 10 s:
- `bpftrace -l 'kprobe:vfs_*'` - list probes before a wildcard; negligible.
- `bpftrace -e 'tracepoint:block:* { @[probe] = count(); } interval:s:10 { exit(); }'` - count a family.
- `funccount -i 1 -d 10 -p PID FUNC` - call rate: hot because slow or frequent?
- `stackcount -P -D 10 FUNC` - why; stacks cost ~340-650 ns per event, check the rate first.
- `funclatency -d 10 FUNC` - latency histogram.
- `timeout 10 trace -M 50 -K 'r::FUNC (retval < 0) "ret %d", retval'` - rare events only, capped at 50.
- `syscount -P -d 10` - high %sys (~0.06% at 6k syscalls/s/CPU, ~30% at 3.2M/s/CPU).
- `timeout 10 execsnoop -t` - box busy but top does not add up.
- `ext4dist 10 1` first to learn the rate, then `timeout 10 ext4slower 10`, `biolatency -mD 10 1`, `biolatency -mQ 10 1` (adds OS queue time).
- `wakeuptime -p PID 10`, `runqlat -p PID 10 1` - wakers and run-queue delay (~6% throughput at 102k cs/s on 8 CPUs; filter by PID).
- `offcputime -K --state 2 -f 10 > $D/offcpu.folded` inside a private `D=$(mktemp -d)` dir, run as one command ending in `rm -r "$D"`.
Group 3 (hist triggers, `perf probe --add`, `perf_event_max_stack`): only with the rollback the full file gives.

## Reading the results -> next step
- Family count quiet -> drop that hypothesis.
- Function hot in a profile -> `funccount -i 1`; frequency is not cost, prove cost with elapsed and on-CPU time.
- FS fast, block slow -> async write-back or readahead nobody waits on; not the app's problem.
- FS slow, block shows the same slow mode -> device or driver.
- FS slow, block fast -> FS locks, sync bursts, CPU or run queue; switch to off-CPU and scheduler tools.
- `ext4slower` empty with a threshold below the app outliers -> storage cleared.
- Off-CPU stack ends in pipe, futex, epoll or io_schedule -> find the waker (`wakeuptime`, `offwaketime`); a kworker or IRQ waker is a proxy, keep following.
- Fast connect, slow first byte -> remote app; slow connect -> network or remote kernel.
- Slower host, same flame graph as a good one -> clock rate, IPC, stall breakdown.
- BPF tool prints nothing -> count the event with perf; perf sees events -> tool broken. Lost events, `Dropped:`, 1-2 frame stacks -> data incomplete.

## Done when
- The causes found cover most of the problem: for a 3x CPU rise, 12% is too small, about 66% suffices.
- Each why is answered by a tool, down to a named function and condition you can act on.
- The owner gets a quantified share (e.g. 80% of transaction time waits on user-level locks).
- A running list of what is ruled in and out. Stopping early: name the measurement gap and the access or tracer that would close it.
- After a fix: re-measure with the same tool, change one thing at a time, drill again.

## Go deeper
- The method in one screen - worked example, other ways to split.
- Step 0: before you drill - fleet and Kubernetes narrowing, PID to container.
- Step 1: choose the first split - split table, routing by thread state.
- Step 2: the tracing ladder (cheap to expensive) - overhead budget per event rate.
- Step 3: drill-down paths by symptom - sequences per symptom.
- Step 4: locate latency by layer (storage, generalizable) - FS vs block table.
- Step 5: prove impact and size it - sizing math.
- Step 6: off-CPU and wakeup chains - waker chains.
- Step 7: unfamiliar code - find where to probe - known-count method, USDT.
- Step 8: drill down in time - bursts, heat maps.
- Step 9: verify the instrumentation - calibrating tools.
- Step 10: when to stop and how to hand off - stop rules.
- Traps - misreadings to avoid.
