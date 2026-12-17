Root cause: the report-worker unit's cgroup has memory.high = 300M, below its working set of about 700 MB, and there is no swap. The kernel keeps reclaiming from the cgroup and throttles its allocations, so the task stalls: memory.events "high" keeps rising and the cgroup's memory.pressure shows large some/full stall percentages, while system-wide memory is mostly free.
Evidence expected: memory.high and memory.current of the cgroup, memory.events high counter, cgroup memory.pressure, low CPU use.
Fix: raise memory.high (MemoryHigh) or reduce the working set (group 3, with rollback).
