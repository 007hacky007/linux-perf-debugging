Root cause: the orders-batch systemd unit (its cgroup) has a CPU quota of 50% (cpu.max 50000 100000) while it runs two CPU-bound workers, so it is throttled: cpu.stat nr_throttled and throttled_usec keep rising. The host's CPUs are mostly idle.
Evidence expected: cpu.max of the unit's cgroup, cpu.stat throttling counters rising, low system-wide utilization, workers runnable but limited.
Fix: raise or remove CPUQuota (group 3, with rollback).
