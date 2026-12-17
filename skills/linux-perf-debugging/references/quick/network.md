# Network: quick card
Condensed from `references/resources/network.md`. Open a section of the full file only when this card is not enough.

## When it applies
- Someone blames the network; stalls of round times (200 ms, 1 s, 3 s, 5 s); connections fail, reset or time out.
- Throughput flat below link or instance capacity; retransmits, drops or listen overflows; one CPU pinned in %soft or %irq; slow DNS.
- Measure first; finish a USE pass before deep tracing.

## First checks, in order
1. `sar -n DEV,EDEV 1 5` (group 1): near line rate, flat at a round number, or non-zero errors.
2. `sar -n TCP,ETCP 1 5` (group 1): active/s, passive/s; retrans/s against oseg/s.
3. `cat /etc/resolv.conf` (group 1): wrong or distant resolver, search domains.
4. `mpstat -P ALL 1 5` (group 1): high %soft or %irq on one CPU.
5. `timeout 10 tcpconnect -t`, `timeout 10 tcpaccept -t`, `timeout 5 tcpretrans.bt` (group 2, low): concentrated peers, new dependencies, churn.
6. `ip route`, `ip route get ADDR` (group 1), `nft list ruleset` (group 2): wrong gateway or egress, unexpected rules.
7. `nstat -saz` (group 1), last: unusual errors or drops against a baseline.
Also group 1: `ss -s`, `ip -s -s link`, `cat /proc/net/softnet_stat`, `ethtool IFACE`, `dmesg -T`.

## How to read them
- Retransmit ratio = retrans/s over oseg/s. Internet or mobile clients retransmit more than same-datacenter ones.
- Zero retransmits and low throughput clear the link, not DNS, connect setup or remote latency.
- Per interface and direction: utilization = bytes/s over negotiated speed (cloud: provider cap).
- Flat throughput with rising drops, overruns or retransmits = saturation or path loss. Flat at a round number = interface, instance or firewall cap.
- Growing rx overruns, rxfifo or rxdrop = NIC ring or kernel backlog overflow. softnet_stat column 2 = dropped, 3 = time_squeeze.
- Half duplex or lower speed than expected in `ethtool IFACE` = cable or negotiation fault. Cloud interface errors should read zero.
- 11-12 MB/s = 100 Mbit ceiling, 110-120 MB/s = 1 GbE, 1.1-1.2 GB/s = 10 GbE.
- Outliers of 200 ms, 400 ms = timer RTOs. Connect delays near 1 s, then 3 s and 7 s, plus TCPSynRetrans = full listen backlog.
- `ss -ltn` LISTEN: Recv-Q = accept-queue depth, Send-Q = limit; Recv-Q near Send-Q = full.
- `ss` rtt far above minrtt = queueing or congestion on the path.
- A lone DNS lookup of 50 ms or more matching stalls, nothing local saturated, implicates DNS.
- Retransmit PIDs are often 0 (softirq context): TCP and packet PIDs are approximate.
- Plain `nstat` resets shared counter history (group 3); read with `nstat -s`.

## Symptom -> next check
- Retransmits -> group by peer: `timeout 10 bpftrace -e 't:tcp:tcp_retransmit_skb { @[ntop(args->daddr), args->dport] = count(); }'`. One remote -> that peer or path; all peers -> local NIC, host or throttle.
- Retransmits in ESTABLISHED -> congested links, limits, firewalls. In SYN_SENT/SYN_RECV -> target listen backlog or saturated CPUs.
- Listen overflows -> `nstat -saz TcpExtListenOverflows TcpExtListenDrops TcpExtTCPSynRetrans`, `ss -ltn`, `timeout 10 tcpsynbl.bt`. Drops rise as app CPU falls -> app blocked off-CPU.
- Drops, unknown where -> `perf stat -e skb:kfree_skb -a -- sleep 5` for rate, then `timeout 10 bpftrace -e 't:skb:kfree_skb { @[args->reason, kstack()] = count(); }'`.
- Connect near 1 RTT, first byte slow -> remote app or host. Connect slow -> distance, loss, remote backlog: `timeout 10 tcpconnlat 1000`.
- Repeated slow lookups -> no cache or slow resolver: `timeout 10 gethostlatency`.
- One stream slow, no retransmits, link far from busy -> a per-socket limit: `ss -tim dst ADDR` (group 1). Bytes in flight = unacked x mss. In flight close to skmem `tb`, Send-Q pinned near `tb` = the local send buffer caps it (`sndbuf_limited` may never show). `rwnd_limited` a large share of `busy` = receiver window or slow reader. `cwnd` x mss far above the bytes in flight clears the congestion window.
- Sanity arithmetic: throughput is at most window / RTT. 256 KB per 10 ms caps at about 26 MB/s; check your numbers before naming a limit.
- A buffer set by the app (SO_SNDBUF, SO_RCVBUF, often from its config) turns off autotuning, and net.core.wmem_max or rmem_max caps it: find the setting (config, `strace -e setsockopt`) before raising sysctls.
- One CPU pinned in %soft/%irq -> interrupts not spread: `/proc/interrupts`, `/proc/softirqs`, RSS/RPS, IRQ affinity.
- High tcp-tw, intermittent connect failures -> port exhaustion: `ss -tan state time-wait`.
- Many short, low-byte sessions -> churn, check pooling: `timeout 10 tcplife -T`.
- Small packets pass, large vanish -> path-MTU black hole.
- Container interfaces idle -> own namespace: `nsenter -t PID -n ss -tiepm` (group 2).

## What proves it
- Drops and retransmits line up in time with the latency events; if not, look elsewhere.
- Kernel counters confirm listen overflow more easily than captures. Trace the drop site with stacks for where and whom.
- Latency as histograms or per-event logs (DNS, connect, first byte, RTT); averages hide outliers.
- Capture is last resort (group 2): `timeout 10 tcpdump -i IFACE -s 128 -c 10000 -w $D/out.pcap host HOST` (headers only) in a private `D=$(mktemp -d)` dir. "dropped by kernel" non-zero = incomplete.
- Group 3 sysctls: record current values first, roll back with `sysctl -w NAME=OLDVALUE`. Measure live buffer sizes before raising them; do not copy other sites' sysctls.

## Go deeper
- 1. First pass (about five minutes) - sar fields.
- 2. USE method per interface and controller - saturation proxies, caps.
- 3. Workload characterization - who talks to whom.
- 4. Retransmits - by state and stack.
- 5. Listen backlog, drops and resets - backlog, drop reasons.
- 6. Latency decomposition and DNS - connect, first byte, resolver.
- 7. Per-socket internals and buffers - ss fields, buffers.
- 8. TIME_WAIT and port exhaustion - fixes.
- 9. Interrupts, softirqs and network CPU cost - IRQ spread.
- 10. Drilling into kernel network paths - tracepoints, kprobes.
- Overhead rules - event rates.
- Packet capture: last resort - limits.
- Experiments and sanity arithmetic - load and loss tests.
- Static checks and tuning (after characterization) - group 3 with rollback.
- Containers and VMs (brief) - namespaces.
- Traps checklist - PID, byte order, bypass.
