# Playbook: network slow, retransmits, drops

Run `scripts/tcp-latency-check.sh` first (run_skill_script): with an ss filter for the slow connection, it prints per connection the time per exchange against rtt, segments per exchange, retransmits and timers, plus the host's delayed-ACK and retransmit counters, and a CONFIRM command per suspect. Run its CONFIRM lines as printed; use the steps below only for what its verdict leaves open, and for the fix.

Use when triage flags `tcp-retransmits`, interfaces show errors or drops, connects or DNS are slow, or stalls come in round times (200 ms, 1 s, 3 s). For one slow stream with no retransmits use `playbooks/tcp-stream.md`.

## Read triage first
- Retransmit ratio = retrans/s / oseg/s (sar -n TCP,ETCP).
- Interface utilization = bytes/s / link speed. 11-12 MB/s = 100 Mbit ceiling, 110-120 MB/s = 1 GbE, 1.1-1.2 GB/s = 10 GbE. Flat at a round number = an interface, instance or shaping cap.

## Step 1 (group 1): errors, drops, queues, local shaping
```
echo "=== sar -n EDEV"; sar -n EDEV 1 5 | grep Average; echo "=== ss -s"; ss -s; echo "=== nstat"; nstat -saz TcpRetransSegs TcpExtListenOverflows TcpExtListenDrops TcpExtTCPSynRetrans; echo "=== tc -s qdisc"; tc -s qdisc | head -n 40; echo "=== ip -s -s link"; ip -s -s link | head -n 60; echo "=== ss -ltn"; ss -ltn | head -n 30; echo "=== softnet"; cat /proc/net/softnet_stat
```
- Non-zero rxerr, rxdrop or fifo, or growing overruns = NIC ring or kernel backlog overflow. softnet_stat column 2 = dropped, 3 = time_squeeze.
- `tc -s qdisc`: a netem qdisc (delay, loss) or tbf (rate) on an interface imposes delay, loss or a cap locally; drops or backlog there = local queueing.
- ListenOverflows or ListenDrops rising, or `ss -ltn` Recv-Q near Send-Q on a LISTEN socket = a full accept queue. Connect delays near 1 s, 3 s, 7 s with TCPSynRetrans = full listen backlog. `scripts/proc-check.sh PID` of the server prints its accept queue and the measured connections/s. A queue that stays full after a burst: count the states behind it (`ss -tan 'sport = :PORT' | awk 'NR > 1 { print $1 }' | sort | uniq -c`); many CLOSE-WAIT = clients already gave up, so the server works on dead requests while retries add connections. Measured connections/s above the clients' request rate = retries: the client's timeout and retry settings are the cause, and a bigger backlog or machine only adds stale work.
- Do not run plain `nstat`: it resets shared counter history.

## Step 2 (group 2): retransmits by peer and state
State overhead first: fires only on retransmits, negligible, 10 s.
```
sudo timeout 10 bpftrace -e 't:tcp:tcp_retransmit_skb { @[ntop(args->daddr), args->dport] = count(); }'
sudo timeout 10 tcpretrans-bpfcc
```
- One remote -> that peer or the path to it. All peers -> local NIC, host, a local qdisc or a firewall rule.
- ESTABLISHED -> congested link, a limit or a firewall. SYN_SENT or SYN_RECV -> the target's listen backlog or saturated CPUs.
- Fallback: nstat `TcpRetransSegs` read twice, 10 s apart, in one command.

## Step 3 (group 1 or 2): latency parts, only the one that matches
```
cat /etc/resolv.conf; sudo timeout 10 gethostlatency-bpfcc
sudo timeout 10 tcpconnlat-bpfcc 1000
```
- A DNS lookup of 50 ms or more matching the stalls, nothing local saturated -> DNS (resolver in resolv.conf).
- Connect near one RTT but first byte slow -> the remote application. Slow connect -> distance, loss or the remote backlog.
- One CPU pinned in %soft or %irq (triage mpstat) -> interrupts not spread: `cat /proc/interrupts /proc/softirqs`.

## New connections stall for 1 s or 3 s: connection tracking
- `nf_conntrack: table full, dropping packet` in the kernel log, or `nf_conntrack_count` at `nf_conntrack_max`: the firewall's connection-tracking table has no free entry, so the kernel drops the first packet (SYN) of a new connection and connect() waits for the retransmit after 1 s, then 3 s. The median stays fast; the tail sits at 1 s and 3 s, in waves as entries expire.
```
cat /proc/sys/net/netfilter/nf_conntrack_count /proc/sys/net/netfilter/nf_conntrack_max /proc/sys/net/netfilter/nf_conntrack_tcp_timeout_time_wait; sudo dmesg | grep -c 'table full'; ss -s; grep -rs conntrack /etc/sysctl.conf /etc/sysctl.d | head
```
- What fills it: one new connection per request (connections/s from tcp-latency-check, thousands of TIME-WAIT sockets in `ss -s`); each closed connection keeps its entry for the time-wait timeout (120 s by default). Entries needed = new connections/s x seconds an entry lives; compare with the limit.
- Rule out the listen backlog (ListenOverflows not rising, `ss -ltn` Recv-Q 0) and loss on the link (no qdisc, no interface drops): here the drop is the table's.
- Fix (group 3, propose): `sysctl -w net.netfilter.nf_conntrack_max=NEW` and the file under /etc/sysctl.d that sets it; rollback `sysctl -w net.netfilter.nf_conntrack_max=OLD`. Fewer entries: the client reuses connections (keep-alive, a pool), or loopback traffic is exempt from tracking. Verify: the count stays below the limit, no new `table full` lines, the tail at 1 s and 3 s is gone.

## Packets lost on established connections, no qdisc and no interface drops: a firewall rule
- A drop or reject rule in the host firewall discards packets silently; on loopback nothing else drops. Read the rules with their counters twice, across a slow moment, in one command: `sudo nft list ruleset | grep -n -i -e drop -e reject -e counter; sleep 30; sudo nft list ruleset | grep -n -i -e drop -e reject -e counter` (or `sudo iptables -L -v -n`). A counter that rises with the stalls is the dropper.
- A rule that drops by connection-tracking state (`ct state invalid drop`) drops packets of connections that tracking no longer knows: an entry expires after `net.netfilter.nf_conntrack_tcp_timeout_established` seconds of silence, and with `nf_conntrack_tcp_loose = 0` a packet in the middle of a connection does not create a new one. Idle pooled or keep-alive connections then lose their first packet after the pause. Read `sysctl -a 2>/dev/null | grep -e conntrack_tcp_timeout_established -e conntrack_tcp_loose` and `grep -rs conntrack /etc/sysctl.conf /etc/sysctl.d`.
- Fix (group 3, propose): restore the setting or rule that drops (the file under /etc/sysctl.d or the firewall config), or exempt the trusted traffic; rollback: the previous value. Verify: the drop counter stops rising across a slow moment, and the stalls are gone.

## Slow calls, small messages, no loss
- Each call takes about 40 ms (or about 200 ms) while rtt is far smaller, and a message leaves in several small segments: Nagle's algorithm holds a small write until the previous one is ACKed, and the peer delays that ACK (delayed ACK, `ato`). The writer of the split messages is the culprit. Proof: tcp-latency-check's numbers and a capture (`sudo timeout 5 tcpdump -i any -nn -s 128 -c 40 -ttt "host ADDR and port PORT"`) showing the 40 ms gap before each held segment.
- rtt itself close to the time per call -> the round trip (path, a local netem qdisc, queueing when rtt is far above minrtt).
- rtt a small share of the time per call and no Nagle pattern -> the time is in the applications: `scripts/proc-check.sh PID` on the side that answers.

## Proof (all needed)
Drops or retransmits that line up in time with the latency, located (which interface, qdisc, peer or socket), with the ratio or rate. Zero retransmits and an idle link clear the link, not DNS, connect setup or the remote side.

## Rule out (measure each)
- Link saturation: bytes/s against link speed.
- Local NIC or backlog drops: EDEV, softnet_stat.
- Local shaping: tc -s qdisc.
- Remote side: retransmits to one peer only, connect versus first byte.

## Fix (group 3, propose only)
- Remove or correct a local qdisc (record `tc -s qdisc` output first; rollback re-adds the same qdisc).
- Listen backlog: raise the app's backlog and net.core.somaxconn; record current values, rollback `sysctl -w NAME=OLDVALUE`.
- Nagle with delayed ACK: the writer sends each message in one write (or writev), or sets TCP_NODELAY on the socket; rollback: the previous build or config. Verify: time per exchange drops to about rtt plus service time.
- Spread interrupts (IRQ affinity, RPS). Verify: retransmit ratio and the app's latency with the same commands.
