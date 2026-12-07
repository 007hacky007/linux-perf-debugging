# Examples

Real runs from [the benchmark](../docs/benchmark.md): a broken lab system, the complaint the agent got, every command
it ran with the output, its final answer, and the judge's scores. Long outputs are cut and the lab's host name is
replaced; nothing else is edited. Each page also has the full prompt the agent got, what the judge's scores mean, and the
judge's own notes on each run.

| Example | What broke | What it shows |
|---|---|---|
| [Load average 32 on idle CPUs](01-load-32-on-idle-cpus.md) | A suspended device-mapper volume held every read sent to it | Without the skill, the agent stopped at "blocked on I/O" and blamed a busy disk; with it, the agent followed the blocked readers down to the suspended device and proposed `dmsetup resume`. The run is from before the skill was tuned for this case. |
| [Latency spikes from a 10 GB process that forks](02-fork-stall-in-a-cache.md) | A cache forked its 10 GB process every 5 seconds to save a snapshot | Both found the cause. With the skill, the answer measured the stall with a low-overhead tracer, ruled out four alternatives with numbers, and ranked the fixes with rollback steps. |
| [The command guard stops a command](03-the-guard-at-work.md) | 500,000 stale files in a spool directory | One of the guard's two stops in 132 runs, and a harmless one. The agent worked around it and still got full marks; the guard has since been changed to allow that form. |

All three use Claude Haiku 5.5. Each run costs under one cent.
