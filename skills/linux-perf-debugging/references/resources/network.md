# Network: interfaces, TCP, sockets and DNS

## When to load this file
Load this file when any of these come up: someone blames the network; requests stall for round-number times such as 200 ms, 1 s, 3 s or 5 s; connections fail, reset or time out; throughput flattens below what the link or instance should carry; counters show retransmits, drops or listen overflows; one CPU is pinned in %soft or %irq; DNS may be slow; or you need to know which process talks to which peer.

## Stance before you start
- People blame the network because they cannot see inside it, which is the streetlight anti-method. Measure first, and expect the data either to implicate the network or to clear it. (Systems Performance 2e, ch. 10 Network) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=1406s), 00:23:26)
- In one case the network was blamed for multi-second database latency. A USE pass found the network lightly used; memory paging and disk bursts were the real cause. Finish a USE pass before deep network tracing. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=340s), 00:05:40) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=651s), 00:10:51)
- Write down negative results. Zero retransmits plus low NIC throughput clears the link, but not DNS, connection setup or remote latency; in one demo a steady active/s rate became the next lead. ([Linux Performance Analysis in 60s (video)](https://www.brendangregg.com/blog/2015-12-03/linux-perf-60s-video.html)) ([qzmi4meister/perf-lab](https://github.com/qzmi4meister/perf-lab))
- When many unrelated applications slow down together, check shared parts such as the network, DNS and storage, but still require evidence. ([Keynote 3: System Performance Analysis Methodologies - Brendan Gregg](https://www.youtube.com/watch?v=ZNkFDHLQnrA&t=470s), 00:07:50)
- Line up drops and retransmits in time with the latency events. If they do not match, look elsewhere. ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=890s), 00:14:50)

## 1. First pass (about five minutes)

| # | Check | Tool | Signal |
|---|---|---|---|
| 1 | Interface throughput and errors against limits, including cloud and firewall caps | `sar -n DEV,EDEV 1`, nicstat | Near line rate, flat at a round number, or non-zero errors ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2719s), 00:45:19) ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) |
| 2 | TCP connection and retransmit rates | `sar -n TCP,ETCP 1` | active/s and passive/s; retrans/s judged against oseg/s ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2719s), 00:45:19) (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.9) |
| 3 | DNS configuration | `/etc/resolv.conf` | Wrong or distant resolver, search domains ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) |
| 4 | One CPU hot in softirq or irq | `mpstat -P ALL 1` | High %soft or %irq on one CPU ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) |
| 5 | Retransmit detail, unexpected connects and accepts | tcpretrans, tcpconnect, tcpaccept | Concentrated peers, new dependencies, churn ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2719s), 00:45:19) (BPF Performance Tools, ch. 3 Performance Analysis, 3.4) |
| 6 | Routes and firewall rules | `ip route`, `ip route get ADDR`, `nft list ruleset` | Wrong gateway or egress interface, unexpected rules ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) ([Linux Performance Tools, Brendan Gregg, part 2 of 2](https://www.youtube.com/watch?v=zrr2nUln9Kk&t=850s), 00:14:10) |
| 7 | All protocol counters, last | `nstat` (Legacy (net-tools): `netstat -s`; use `nstat` on current Linux) | Unusual errors or drops against a baseline (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |

The SP2e order is similar: monitoring, then USE, then static tuning checks, then workload characterization. (Systems Performance 2e, ch. 10 Network, 10.5)

```sh
# group 1
sar -n DEV,EDEV 1 5
sar -n TCP,ETCP 1 5
sar -n SOCK 1 5
mpstat -P ALL 1 5
cat /etc/resolv.conf
ip route
ip route get ADDR
ip -br addr
ip -s -s link
ss -s
nstat -saz
cat /proc/net/sockstat
dmesg -T
```

`dmesg` may show SYN-flood or drop warnings; follow up with the SNMP counters. (BPF Performance Tools, ch. 3 Performance Analysis, 3.3.2) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA))

| sar group | Key fields | How to read |
|---|---|---|
| DEV | rxkB/s, txkB/s, rxpck/s, txpck/s, %ifutil | %ifutil reports the busier direction and needs a known link speed (Systems Performance 2e, ch. 10 Network, 10.6.6) ([Linux Systems Performance 2016](https://www.youtube.com/watch?v=CbmEDXq7es0&t=1255s), 00:20:55) |
| EDEV | rxerr/s, txerr/s, rxdrop/s, fifo/s, carrier | Errors and saturation proxies (Systems Performance 2e, appendix B sar Summary) |
| TCP | active/s, passive/s, iseg/s, oseg/s | Outbound connects, inbound accepts, segments ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g)) |
| ETCP | retrans/s, atmptf/s, estres/s, orsts/s | retrans/s points at the network or remote host; compare with oseg/s ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g)) ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html)) |
| SOCK | tcpsck, tcp-tw | TIME_WAIT build-up (Systems Performance 2e, appendix B sar Summary) |

- What counts as a high retransmit rate depends on the clients. Internet-facing or mobile clients retransmit more than clients in the same datacenter. (Systems Performance 2e, ch. 10 Network, 10.5.1) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=1246s), 00:20:46)
- Retransmit ratio is retrans/s over oseg/s, or TcpRetransSegs over TcpOutSegs. Connection rate is active/s plus passive/s. (BPF Performance Tools, ch. 10 Networking, 10.2.5) (Systems Performance 2e, ch. 10 Network, 10.6.4)

## 2. USE method per interface and controller
Treat every interface, and each direction of it, as its own resource, because full-duplex RX and TX have separate capacity. (Systems Performance 2e, ch. 10 Network, 10.5.2) (Systems Performance 2e, appendix A USE Method: Linux) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=3805s), 01:03:25)

| Metric | Where to get it | Notes |
|---|---|---|
| Errors (quickest, check first) | `ip -s link`, `sar -n EDEV`, `/sys/class/net/IFACE/statistics/`, `ethtool -S IFACE` | RX errors cover bad checksums, runt or oversize frames and collisions; a TX late collision hints at wiring. Cloud instances should show zero. (Systems Performance 2e, ch. 10 Network, 10.5.2) (BPF Performance Tools, ch. 10 Networking, 10.2.5) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) |
| Utilization | Bytes/s including headers divided by negotiated speed, per direction | In cloud, also divide by the provider's bandwidth cap. Packet counts cannot replace bytes because sizes vary widely. (Systems Performance 2e, ch. 10 Network, 10.3.10) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1803s), 00:30:03) ([CEC2006 DTrace TCP Provider Demo](https://www.brendangregg.com/DTrace/CEC2006_demo.html)) |
| Saturation (proxies only) | Overruns and drops in `ip -s link`, EDEV rxdrop/s and fifo/s, `tc -s qdisc` backlog, softnet_stat column 2 (dropped) and 3 (time_squeeze), nicstat Sat, TcpRetransSegs | Retransmits can come from any hop on the path; BQL bounds the NIC queue depth. (Systems Performance 2e, ch. 10 Network, 10.5.2) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1917s), 00:31:57) ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=2388s), 00:39:48) |
| Controller and bus | Sum port throughput; compare with controller maximum and PCIe slot (`lspci -vv` LnkCap against LnkSta) | A dual-port 10 GbE card in a PCIe Gen1 x8 slot (2.0 GB/s theoretical) delivered about 1.4-1.5 GB/s, below the 2.32 GB/s both ports need (Systems Performance 2e, ch. 10 Network, 10.4.2) (Systems Performance 2e, appendix A USE Method: Linux) ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html)) |
| Imposed limits | Provider quotas, tc tbf qdiscs, Kubernetes bandwidth annotations (tbf via CNI) | Hitting a cap looks like rising latency with flat throughput, and may be visible only from the host (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.3) (Systems Performance 2e, appendix A USE Method: Linux) ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=1680s), 00:28:00) |

- A drop counts as both saturation and an error, so check both readings. (Systems Performance 2e, appendix A USE Method: Linux) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html))
- Growing rx overruns, rxfifo or rxdrop mean the NIC ring or kernel backlog overflows. Enlarge the ring or netdev_max_backlog and spread receive work. (Systems Performance 2e, ch. 10 Network, 10.8.1) (Systems Performance 2e, appendix B sar Summary)
- Flat throughput with rising drops, overruns or retransmits means saturation or path loss. Flat at a round number means an interface, instance or firewall cap. ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2761s), 00:46:01)
- A summed network figure above 100% means several NICs are busy, so split it per interface. ([How much CPU does a down interface chew?](https://www.brendangregg.com/blog/2006-08-11/how-much-cpu-does-a-down-interface-chew.html))

```sh
# group 1
cat /proc/net/dev
cat /proc/net/softnet_stat
cat /sys/class/net/IFACE/speed
cat /sys/class/net/IFACE/duplex
cat /sys/class/net/IFACE/carrier
ethtool IFACE
ethtool -S IFACE
ethtool -i IFACE
ethtool -k IFACE
ethtool -g IFACE
ethtool -c IFACE
tc -s qdisc
cat /proc/net/bonding/bond0
```

```sh
# group 2
# nicstat polls /proc, low overhead; often not installed; first line is since boot
nicstat -z 1 5
nicstat -U 1 5
```

- `ethtool IFACE` shows speed, duplex, auto-negotiation and link state. Half duplex or a lower speed than expected is a classic cable or negotiation fault. ([DTrace workshop](https://www.brendangregg.com/Slides/CS2006_dtrace_workshop_slides.pdf)) ([K9Toolkit](https://www.brendangregg.com/k9toolkit.html)) (Systems Performance 2e, ch. 10 Network, 10.3.8)
- An unplugged cable shows as link down, which `ethtool IFACE` reports. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- `ethtool -S` counter names vary by driver (per-queue counts, queue stop/wake, timeouts). In `-k` output, "[fixed]" marks an offload you cannot change; `-c` shows coalescing. (BPF Performance Tools, ch. 10 Networking, 10.2.7) (Systems Performance 2e, ch. 10 Network, 10.6.8)
- `ip` counters run from link-up and `ip` has no interval mode, so take rates from sar. (Systems Performance 2e, ch. 10 Network, 10.6.2)
- nicstat gives average packet size (rAvs/wAvs), %Util and Sat; `-U` splits utilization by direction. (BPF Performance Tools, ch. 10 Networking, 10.2.6) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=910s), 00:15:10)
- Driver counters can be wrong: one 10 GbE driver reported about half the real bytes. Calibrate with a transfer of known size. ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=770s), 00:12:50)
- Cross-check the same bytes at the client, the switch port and the server; any mismatch is itself a finding. ([Performance Testing the 7000 series, part 1 of 3](https://www.brendangregg.com/blog/2009-03-23/performance-testing-the-7000-series1.html))
- Switch port counters can be read over SNMP with snmpget, and lldptool can name the switch port a NIC is cabled to (lab check pending). ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))
- Rate tools must divide by the time actually elapsed. Under heavy load a 1 s sleep can stretch to 2-3 s. ([How much CPU does a down interface chew?](https://www.brendangregg.com/blog/2006-08-11/how-much-cpu-does-a-down-interface-chew.html))
- One slow client running near 11 MB/s had negotiated 100 Mbit, which the yellow port light also showed; a new cable fixed it. Legacy (Solaris): the source found the speed with `dladm show-linkprop -p speed`. ([Networking Analytics Example](https://www.brendangregg.com/blog/2009-02-23/networking-analytics-example.html)) On Linux, `ethtool IFACE` reports negotiated speed on real NICs; a virtual NIC shows Unknown. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

## 3. Workload characterization
- Basic attributes, per interface where possible: RX/TX bytes/s, RX/TX packets/s, and TCP active and passive opens per second. (Systems Performance 2e, ch. 10 Network, 10.5.3)
- Advanced attributes: average packet size per direction, protocol mix, busy ports with bytes/s and connections/s, broadcast and multicast rates, and the processes involved. (Systems Performance 2e, ch. 10 Network, 10.5.3)
- Summarize in one line, for example TX-heavy at 200 MB/s and 210k pkt/s with 3000 inbound connections/s. Characterization can find unnecessary work, which can bring some of the largest gains. (Systems Performance 2e, ch. 10 Network, 10.5.3)
- Ask: who opens sockets; who connects where and how often (tcpconnect, tcpaccept); session length and bytes (tcplife); throughput per PID and address (tcptop); socket I/O counts per process, direction, protocol and port (socketio); I/O sizes (socksize). (BPF Performance Tools, ch. 10 Networking)
- Compare requested and returned receive sizes: a large gap means oversized buffers, and a flood of tiny sends suggests coalescing writes. (Systems Performance 2e, ch. 5 Applications, 5.5.7)
- Without BPF, `ss` lists sockets so you can count connections per dependency; counting `/proc/PID/fd` is lighter than lsof. (BPF Performance Tools, ch. 10 Networking, 10.2.1) ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=1013s), 00:16:53)
- When off-CPU stacks block in socket calls, map the fds to peers with `ss -tunap` and `/proc/PID/fd`, then time those peers with tcplife or tcpconnlat. ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html)) ([thecsdoctor/brendangregg-use-tsa-skill](https://github.com/thecsdoctor/brendangregg-use-tsa-skill))

```sh
# group 1
ss -tunap
ss -tlnp
ls -l /proc/PID/fd
```

```sh
# group 2
# Session-level BPF tools: cost scales with connection rate, not packet rate (normally negligible).
# Debian/Ubuntu may name them tcplife-bpfcc, tcptop-bpfcc, and so on.
timeout 10 tcpconnect -t
timeout 10 tcpaccept -t
timeout 10 tcplife -T
timeout 10 tcplife -L 80,443
tcptop -C 1 10
```

**tcplife** prints one line per closed session: PID, COMM, LADDR, LPORT, RADDR, RPORT, TX_KB, RX_KB, MS. ([Linux bcc/BPF tcplife: TCP Lifespans](https://www.brendangregg.com/blog/2016-11-30/linux-bcc-tcplife.html)) (Systems Performance 2e, ch. 10 Network, 10.6.9)
- Options: `-t`/`-T` timestamps, `-w` wide for IPv6, `-s` CSV, `-p PID`, `-L` local ports, `-D` remote ports. ([Extended BPF: A New Type of Software](https://www.youtube.com/watch?v=7pmXdG8-7WU)) ([Linux bcc/BPF tcplife: TCP Lifespans](https://www.brendangregg.com/blog/2016-11-30/linux-bcc-tcplife.html))
- It hooks only state changes, so it can run continuously; Netflix used it for fleet-wide flow logs. ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2702s), 00:45:02) ([eBPF: Fueling New Flame Graphs & more • Brendan Gregg • YOW! 2022](https://www.youtube.com/watch?v=HKQR7wVapgk&t=2479s), 00:41:19)
- Many short sessions moving few bytes mean churn, so check keep-alive and pooling. Many sub-ms localhost sessions mean connect-per-request. ([Linux bcc/BPF tcplife: TCP Lifespans](https://www.brendangregg.com/blog/2016-11-30/linux-bcc-tcplife.html)) ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf))
- MS starts at an early state, not always the first SYN, so treat it as approximate. ([Linux bcc/BPF tcplife: TCP Lifespans](https://www.brendangregg.com/blog/2016-11-30/linux-bcc-tcplife.html))

**tcpconnect/tcpaccept:** repeated short connects to one destination mean missing pooling; unexpected peers mean misconfiguration or a retry storm. ([tcpconnect and tcpaccept for Linux (bcc)](https://www.brendangregg.com/blog/2015-10-31/tcpconnect-tcpaccept-bcc.html)) ([SREcon: Performance Checklists for SREs 2016](https://www.brendangregg.com/blog/2016-05-04/srecon2016-perf-checklists-for-sres.html))

**tcptop** shows RX_KB and TX_KB per PID and address pair, so it names who carries a throughput spike. It misses sendfile traffic. ([BPF Observability](https://www.brendangregg.com/Slides/NetConf_BPF_observability.pdf)) (BPF Performance Tools, ch. 10 Networking, 10.3.14) ([Linux bcc tcptop](https://www.brendangregg.com/blog/2016-10-15/linux-bcc-tcptop.html))

## 4. Retransmits
1. Contrast fast retransmits with timer-based retransmits; the protocol counters list fast, forward and slow-start retransmits. ([Linux ftrace TCP Retransmit Tracing](https://www.brendangregg.com/blog/2014-09-06/linux-ftrace-tcp-retransmit-tracing.html))
2. Trace only the retransmit event, which costs per retransmit rather than per packet. ([Linux ftrace TCP Retransmit Tracing](https://www.brendangregg.com/blog/2014-09-06/linux-ftrace-tcp-retransmit-tracing.html))
3. Group by remote host, port and TCP state. ([Linux ftrace TCP Retransmit Tracing](https://www.brendangregg.com/blog/2014-09-06/linux-ftrace-tcp-retransmit-tracing.html))
4. Read rtt and cwnd for those flows with `ss -ti`. ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=1174s), 00:19:34)

```sh
# group 1
nstat -saz TcpRetransSegs TcpOutSegs TcpExtTCPFastRetrans TcpExtTCPSynRetrans TcpExtTCPTimeouts TcpExtTCPLossProbes
ss -ti
```

```sh
# group 2
# Fires only on retransmits: normally negligible overhead.
timeout 5 tcpretrans.bt
timeout 10 bpftrace -e 't:tcp:tcp_retransmit_skb { @[ntop(args->daddr), args->dport] = count(); }'
timeout 10 bpftrace -e 't:tcp:tcp_retransmit_skb { @[kstack()] = count(); }'
```

The BCC tcpretrans fails to compile on Ubuntu 24.04 (bcc 0.29.1 against 6.8 headers), so use the bpftrace tool `tcpretrans.bt`, which has no `-l` or `-c` options. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)

| Pattern | Meaning |
|---|---|
| ESTABLISHED | Loss on a live flow: congested links, exceeded limits, firewalls dropping under load (BPF Performance Tools, ch. 3 Performance Analysis, 3.4.9) (BPF Performance Tools, ch. 10 Networking, 10.3.16) |
| SYN_SENT / SYN_RECV | Target host trouble: listen backlog shedding SYNs, or saturated target CPUs (BPF Performance Tools, ch. 3 Performance Analysis, 3.4.9) (BPF Performance Tools, ch. 10 Networking, 10.3.16) ([Linux 4.x Tracing: Performance Analysis with bcc/BPF](https://www.youtube.com/watch?v=w8nFRoFJ6EQ&t=2362s), 00:39:22) |
| FIN states | Teardown retransmits rarely matter ([Linux 4.x Tracing Tools: Using BPF Superpowers (youtube talk)](https://www.youtube.com/watch?v=UmOU3I36T2U&t=2096s), 00:34:56) |
| One remote | That peer or its path (Systems Performance 2e, appendix C bpftrace One-Liners) |
| All peers | Local NIC or host, network-wide trouble, or a throttle ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2719s), 00:45:19) |
| Stack via `tcp_write_timer_handler` | Timer RTO: the application sits out the timeout ([Linux ftrace TCP Retransmit Tracing](https://www.brendangregg.com/blog/2014-09-06/linux-ftrace-tcp-retransmit-tracing.html)) ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=1413s), 00:23:33) |
| Stack via `tcp_ack` → `tcp_fastretrans_alert` | Fast retransmit, about one RTT; partial loss or reordering ([Linux ftrace TCP Retransmit Tracing](https://www.brendangregg.com/blog/2014-09-06/linux-ftrace-tcp-retransmit-tracing.html)) ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=1413s), 00:23:33) |

- A timer retransmit waits at least the 200 ms minimum RTO and doubles each backoff, so outliers of 200 ms and higher, such as 400 ms, point to RTOs. (BPF Performance Tools, ch. 10 Networking) (Systems Performance 2e, ch. 10 Network, 10.4.1)
- The PID column shows whatever was on-CPU, often 0, because retransmits run in softirq or timer context. ([Linux ftrace TCP Retransmit Tracing](https://www.brendangregg.com/blog/2014-09-06/linux-ftrace-tcp-retransmit-tracing.html)) ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html))
- On lossy external paths check congestion control: Netflix saw BBR at about 3x CUBIC with 1% loss and equal at 0%. ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo&t=2767s), 00:46:07) ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=2113s), 00:35:13)
- BBR can hurt some paths, and testing it on a lossless lab network shows nothing useful. ([Linux Performance 2018](https://www.youtube.com/watch?v=sV3XfrfjrPo&t=2785s), 00:46:25)

```sh
# group 2
# sysctl reads only here; labelled group 2 because the command can also write.
sysctl net.ipv4.tcp_congestion_control net.ipv4.tcp_available_congestion_control net.core.default_qdisc
```

## 5. Listen backlog, drops and resets

### Listen backlog overflow
Connect delays clustering near 1 s (then 3 s and 7 s with backoff) plus TCPSynRetrans mean the server's listen backlog is full: overload or slow accept(). (Systems Performance 2e, ch. 10 Network, 10.3.7) ([Performance Tuning Linux Instances on EC2](https://www.youtube.com/watch?v=7Cyd22kOqWc&t=1868s), 00:31:08) ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1050s), 00:17:30)

Kernel counters confirm this far more easily than packet captures do. ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1283s), 00:21:23)

```sh
# group 1
nstat -saz TcpExtListenOverflows TcpExtListenDrops TcpExtTCPSynRetrans
ss -ltn
```

```sh
# group 2
# sysctl reads only
sysctl net.core.somaxconn net.ipv4.tcp_max_syn_backlog net.ipv4.tcp_abort_on_overflow
```

- On LISTEN sockets in `ss -ltn`, Recv-Q is the current accept-queue depth and Send-Q the effective limit. Recv-Q near Send-Q means full. ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1521s), 00:25:21) ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html))
- The effective backlog is the smaller of the listen() argument and somaxconn; tcp_max_syn_backlog bounds the half-open queue. ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1135s), 00:18:55) ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg))

```sh
# group 2
# Fires per SYN or handshake: low overhead. Needs BTF or kernel headers.
timeout 10 tcpsynbl.bt
timeout 10 bpftrace -e 'kprobe:tcp_v4_syn_recv_sock { $sk = (struct sock *)arg0; @[$sk->sk_max_ack_backlog] = hist($sk->sk_ack_backlog); }'
```

| Histogram shape | Meaning and action |
|---|---|
| Mass at 0 | Healthy ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1525s), 00:25:25) |
| Tail touching the limit, no drops yet | Drops are near; use it as capacity-planning warning ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg)) (BPF Performance Tools, ch. 10 Networking, 10.3.17) |
| Mostly empty, spikes to the limit | Bursts: raise the backlog ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1094s), 00:18:14) |
| Pinned at the limit | Application cannot drain the queue under sustained load: add CPU resources ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1094s), 00:18:14) |

- Bursts of tens of ms vanish in 1 s averages, so watch the per-interval maximum. ([Stop the Guessing: Performance Methodologies for Production Systems](https://www.youtube.com/watch?v=_EOvKUAwf8E&t=2663s), 00:44:23)
- If drops continue after raising the sysctl, the application passes a small listen() value (8 in one case) or has not restarted. Check Send-Q. ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1135s), 00:18:55) ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1525s), 00:25:25)
- If listen drops rise while the application's CPU falls, it is blocked off-CPU and not calling accept(); confirm with offcputime (see methods/off-cpu). ([Subsecond Offset Heat Maps](https://www.brendangregg.com/HeatMaps/subsecondoffset.html))
- Inspect dropped source IPs. Many random unknown sources suggest a SYN flood; known client ranges mean real load. Don't buy capacity for an attack. ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1371s), 00:22:51)

### Per-drop tracing
Counters say drops happened but not where or for whom, and capture cannot see a kernel drop reason. Trace the drop site with stacks. ([BPF Observability](https://www.brendangregg.com/Slides/NetConf_BPF_observability.pdf)) ([Linux bcc/eBPF tcpdrop](https://www.brendangregg.com/blog/2018-05-31/linux-tcpdrop.html)) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=622s), 00:10:22)

```sh
# group 2
# Measure the event rate first; on busy hosts kfree_skb can fire often.
perf stat -e skb:kfree_skb -a -- sleep 5
timeout 10 bpftrace -e 't:skb:kfree_skb { @[args->reason, kstack()] = count(); }'
timeout 10 tcpdrop
```

- On kernels around 5.17 and later, use `skb:kfree_skb` and its reason field. Old BCC tcpdrop kprobed `tcp_drop()`, which is gone. ([Linux bcc/eBPF tcpdrop](https://www.brendangregg.com/blog/2018-05-31/linux-tcpdrop.html)) ([BPF Observability](https://www.brendangregg.com/Slides/NetConf_BPF_observability.pdf))
- For drop stacks through `tcp_v4_rcv` → `tcp_rcv_established` on ESTABLISHED packets, read the kernel code behind those functions to find the cause. ([Linux bcc/eBPF tcpdrop](https://www.brendangregg.com/blog/2018-05-31/linux-tcpdrop.html))
- Never trace `__kfree_skb()` for drops, because normal frees swamp it. ([Linux bcc/eBPF tcpdrop](https://www.brendangregg.com/blog/2018-05-31/linux-tcpdrop.html))

### Resets
- tcp:tcp_send_reset traces RSTs sent during a valid socket; tcp:tcp_receive_reset traces RSTs received. ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html))
- Tracing connects with address, port, latency and result exposes port scans. ([The DTrace Book](https://www.youtube.com/watch?v=kmP-jqP2VHk&t=518s), 00:08:38) ([DTrace TCP Provider](https://www.brendangregg.com/DTrace/DTrace_Network_Providers.html))

```sh
# group 2
timeout 10 bpftrace -e 't:tcp:tcp_send_reset { @[ntop(args->daddr), args->dport] = count(); }'
timeout 10 bpftrace -e 't:syscalls:sys_exit_connect /args->ret < 0/ { @[comm, -args->ret] = count(); }'
```

## 6. Latency decomposition and DNS
Measure several latency types (DNS, connect, first byte, retransmits, lifespan, RTT) as histograms or per-event logs, since averages hide outliers. (Systems Performance 2e, ch. 10 Network, 10.5.4) (BPF Performance Tools, ch. 10 Networking, 10.1.1)

| Observation | Points to |
|---|---|
| Connect near 1 RTT, first byte slow | Remote application or host load (BPF Performance Tools, ch. 10 Networking, 10.1.1) (Systems Performance 2e, ch. 10 Network, 10.5.4) ([CEC2006 DTrace TCP Provider Demo](https://www.brendangregg.com/DTrace/CEC2006_demo.html)) |
| Connect slow | Distance, loss, remote kernel or remote listen backlog ([DTrace TCP Provider](https://www.brendangregg.com/DTrace/DTrace_Network_Providers.html)) ([The DTrace Book](https://www.youtube.com/watch?v=kmP-jqP2VHk&t=539s), 00:08:59) |
| Worse under load than idle | Bufferbloat or queueing; measure both states (BPF Performance Tools, ch. 10 Networking, 10.1.3) (Systems Performance 2e, ch. 10 Network, 10.5.4) |
| `ss` rtt far above minrtt | Queueing or congestion on the path (Systems Performance 2e, ch. 10 Network, 10.6.1) |
| Latency up, service time flat | Queueing on too few workers or connections ([USENIX/LISA 2013 Metrics Workshop](https://www.brendangregg.com/blog/2014-05-16/usenix-lisa-2013-metrics-workshop.html)) |

```sh
# group 2
# Session-level events: low overhead.
timeout 10 tcpconnlat 1000
timeout 10 tcpstates
```

- Set the tcpconnlat threshold from the complaint, for example 3000 ms when users report 3.5 s connects. ([Solving Problems with DTrace on Any Platform](https://www.youtube.com/watch?v=7mjG3UXCZxQ&t=2570s), 00:42:50)
- tcpstates prints the duration of each state in its MS column. ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html))
- A non-blocking connect() returns "in progress" almost instantly, so syscall timing understates latency. ([Top 10 DTrace scripts for Mac OS X](https://www.brendangregg.com/blog/2011-10-10/top-10-dtrace-scripts-for-mac-os-x.html)) (BPF Performance Tools, ch. 10 Networking, 10.3.9)
- For first-byte latency the BPF book has so1stbyte; otherwise script established-to-first-receive per socket. (BPF Performance Tools, ch. 10 Networking, 10.3.10) ([The DTrace Book](https://www.youtube.com/watch?v=kmP-jqP2VHk&t=529s), 00:08:49)
- ping uses ICMP, which routers may treat differently from TCP, so prefer TCP-based tests. (Systems Performance 2e, ch. 10 Network, 10.7.1) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=999s), 00:16:39)
- ping that timestamps in user space can add over 0.1 ms of scheduler delay; superping times ICMP in the kernel, so a large gap is host wakeup delay. (BPF Performance Tools, ch. 10 Networking, 10.3.23) ([BPF Observability](https://www.brendangregg.com/Slides/LSFMM2019_BPF_Observability.pdf))
- Traceroute loss is not proof, because routers rate-limit ICMP; retry `* * *` hops with `-T`. ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=347s), 00:05:47) (Systems Performance 2e, ch. 10 Network, 10.7.2)

### DNS
```sh
# group 1
cat /etc/nsswitch.conf
cat /etc/hosts
cat /etc/gai.conf
```

```sh
# group 2
# Uprobes on libc resolver calls: negligible overhead at normal lookup rates.
resolvectl status
timeout 10 gethostlatency
funccount -i 1 -d 10 c:getaddrinfo
getent ahosts HOST
getent ahostsv6 HOST
```

- gethostlatency prints TIME, PID, COMM, LATms and HOST per lookup. ([Linux eBPF/bcc uprobes](https://www.brendangregg.com/blog/2016-02-08/linux-ebpf-bcc-uprobes.html)) (BPF Performance Tools, ch. 10 Networking, 10.3.21)
- A slow first lookup then near-zero repeats means caching works; repeated slow lookups mean no cache or a slow resolver. ([DTrace for Linux 2016](https://www.brendangregg.com/blog/2016-10-27/dtrace-for-linux-2016.html)) ([Linux eBPF Tracing Tools](https://www.brendangregg.com/ebpf.html))
- A lone lookup of 50 ms or more that matches application stalls, with nothing local saturated, implicates DNS. ([BPF Observability](https://www.brendangregg.com/Slides/NetConf_BPF_observability.pdf)) ([Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=oc9000dM9-k&t=1199s), 00:19:59)
- It misses static binaries, Go's pure resolver, musl, direct DNS clients and libc at unexpected paths. ([Linux eBPF/bcc uprobes](https://www.brendangregg.com/blog/2016-02-08/linux-ebpf-bcc-uprobes.html)) (BPF Performance Tools, ch. 10 Networking, 10.3.21)
- In one cloud case, latency spikes tracked concurrent lookups; a per-host cap on open UDP sessions was raised to fix it. (BPF Performance Tools, ch. 10 Networking, 10.3.21)
- A 20 s startup with idle CPUs had off-CPU stacks in getaddrinfo, waiting on port 53, because the host name lacked an entry for the requested address family. ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html))
- A long stall can sit in a resolver daemon such as nscd waiting on a DNS socket to port 53; trace off-CPU time and wakeups. ([DTracing Off-CPU Time](https://www.brendangregg.com/blog/2007-07-29/dtracing-off-cpu-time.html)) On Linux, use offcputime and offwaketime for this. (not from Gregg's material: a note on later Linux changes, still to be confirmed)

## 7. Per-socket internals and buffers
```sh
# group 1
ss -tiepm
ss -nti
```

| Field | Meaning |
|---|---|
| users | Owning comm, pid and fd (Systems Performance 2e, ch. 10 Network, 10.6.1) |
| rtt, minrtt, rto | Path latency; high values mark slow sessions (BPF Performance Tools, ch. 10 Networking, 10.2.1) ([Linux bcc tcptop](https://www.brendangregg.com/blog/2016-10-15/linux-bcc-tcptop.html)) |
| cwnd, ssthresh | Congestion window and slow-start threshold; trace changes with tcp:tcp_probe ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html)) |
| lastsnd, lastrcv | Fields shown in `ss -nti` output ([Linux bcc tcptop](https://www.brendangregg.com/blog/2016-10-15/linux-bcc-tcptop.html)) |
| app_limited | The application does not fill cwnd (Systems Performance 2e, ch. 10 Network, 10.6.1) |
| rwnd_limited | Peer's receive window limits; check its reader and rmem (Systems Performance 2e, ch. 10 Network, 10.6.1) |
| sndbuf_limited | Local send buffer too small (Systems Performance 2e, ch. 10 Network, 10.6.1) |
| skmem | Queue memory against limits, plus drops (BPF Performance Tools, ch. 10 Networking, 10.2.1) |

- One slow stream with no retransmits and an idle link points to a per-socket limit. In `ss -tim`, bytes in flight are unacked x mss and skmem `tb` is the send buffer: in flight equal to `tb`, Send-Q pinned near it and a `cwnd` far larger mean the send buffer caps throughput, at about `tb` / RTT; `rwnd_limited` taking a large share of `busy` points to the receiver instead. In the lab a stream capped this way never showed `sndbuf_limited`, so do not wait for that field. (Systems Performance 2e, ch. 10 Network, 10.6.1) (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- An application that sets SO_SNDBUF or SO_RCVBUF turns off buffer autotuning for that socket, and net.core.wmem_max or rmem_max caps the value it asks for. Find where it is set before raising sysctls. (not from Gregg's material: tcp(7) and socket(7) man pages) (lab check pending)
- ss lacks connection age; stat `/proc/PID/fd/FD` and read its change time. (Systems Performance 2e, ch. 10 Network, 10.6.1)
- Walking over 15k sockets cost more than 100 ms of CPU, and polling misses short sessions; trace events for those. ([Linux bcc tcptop](https://www.brendangregg.com/blog/2016-10-15/linux-bcc-tcptop.html))
- Pruned or collapsed receive-queue counters and `sock_rcvqueue_full` mean small buffers or a slow reader. (BPF Performance Tools, ch. 10 Networking, 10.3.8) (Systems Performance 2e, ch. 10 Network, 10.6.5)
- Raise only the tcp_rmem maximum; bigger min or default values waste memory per connection. (Systems Performance 2e, ch. 10 Network, 10.8.1) (BPF Performance Tools, ch. 10 Networking, 10.3.8)
- Measure live buffer sizes first: in one case they were already about 12 MB, so a 16 MB change was pointless. ([Velocity 2017: Performance Analysis Superpowers with Linux eBPF](https://www.youtube.com/watch?v=bj3qdEDbCD4&t=2020s), 00:33:40)
- Zero-window advertisements mean the receiver is not draining its socket; a big 0 bucket from `__tcp_select_window` shows it. (BPF Performance Tools, ch. 4 BCC, 4.8) (Systems Performance 2e, ch. 10 Network, 10.6.5)
- Netflix's tuning list sets tcp_slow_start_after_idle=0. ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html))
- Check Nagle with tcpnagle, which traces nagle flags and transmit delays, before setting TCP_NODELAY, which trades more packets for lower latency. (BPF Performance Tools, ch. 10 Networking) (Systems Performance 2e, ch. 10 Network, 10.8.2)

```sh
# group 2
# Per-call kprobes on receive paths: measurable cost on busy hosts; 10 s runs.
argdist -d 10 -H 'r::__tcp_select_window():int:$retval'
argdist -d 10 -H 'p::tcp_cleanup_rbuf(struct sock *sk, int copied):int:copied'
```

A spike at 0-1 bytes plus a separate cluster means distinct workload modes; split them with ustack or PID keys. ([Performance Analysis Superpowers with Linux BPF](https://www.brendangregg.com/Slides/OSS2017_BPF_superpowers.pdf)) (BPF Performance Tools, ch. 10 Networking, 10.3.7)

## 8. TIME_WAIT and port exhaustion
- Over about 65k short connections to one destination IP and port within a 60 s TIME_WAIT window can collide: high tcp-tw and intermittent connect failures. (Systems Performance 2e, ch. 10 Network, 10.5.7) (Systems Performance 2e, appendix B sar Summary)
- A 2015 Netflix tuning list set ip_local_port_range to 10240 65535 and tcp_tw_reuse to 1. ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html))
- In one case a 5x connection-rate drop came from one client host hitting one port; spread clients or ports. ([What Linux can learn from Solaris perf. and vice-versa](https://www.youtube.com/watch?v=6TYC5h4yz1o&t=2210s), 00:36:50)
- Fixes: built-in reuse logic (usually enough), tcp_tw_reuse, a wider port range, more server IPs, short SO_LINGER, or pooling and keep-alive. (Systems Performance 2e, ch. 10 Network, 10.5.7)

```sh
# group 1
ss -tan state time-wait
ss -s
```

## 9. Interrupts, softirqs and network CPU cost
- One CPU pinned in %soft or %irq on a high packet-rate host means NIC interrupts are not spread. Use RSS, RPS, RFS, XPS, IRQ affinity or irqbalance, plus coalescing. (BPF Performance Tools, ch. 10 Networking, 10.1.1) (Systems Performance 2e, ch. 10 Network, 10.4.3) ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA)) (Systems Performance 2e, appendix B sar Summary)
- NET_TX in /proc/softirqs is often low or lopsided, since many transmits skip the softirq. (BPF Performance Tools, ch. 10 Networking, 10.2.9)
- Interrupt and softirq CPU is charged to no process; attribute it with hardirqs, softirqs and kernel stack profiles. ([How much CPU does a down interface chew?](https://www.brendangregg.com/blog/2006-08-11/how-much-cpu-does-a-down-interface-chew.html)) (BPF Performance Tools, ch. 10 Networking, 10.1.3)

```sh
# group 1
cat /proc/interrupts
cat /proc/softirqs
mpstat -I ALL 1 5
cat /sys/class/net/IFACE/device/numa_node
```

```sh
# group 2
# hardirqs is noticeable at high interrupt rates: keep to ~10 s. perf at 99 Hz: low overhead.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
softirqs 1 10
hardirqs 1 10
timeout 10 bpftrace -e 't:net:netif_receive_skb { @[str(args->name)] = lhist(cpu, 0, 128, 1); }'
perf record -o $D/perf.data -F 99 -a -g -- sleep 10
numactl --hardware
rm -r "$D"
```

- System-wide CPU flame graphs show kernel TCP/IP and epoll time that language profilers miss. Rendering: see techniques/flame-graphs. ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=2441s), 00:40:41) ([Performance Analysis for BSD](https://www.youtube.com/watch?v=uvKMptfXtdo&t=2043s), 00:34:03)
- Search frames such as `tcp_send`, `copy` or `xen` to get a subsystem's CPU share; removing X% saves at most about X%. ([Flame Graph Search](https://www.brendangregg.com/blog/2015-08-11/flame-graph-search.html))
- A thread shown RUNNABLE in `epoll_wait` is asleep on network I/O, not spending CPU on events; use off-CPU analysis (see methods/off-cpu). ([From Clouds to Roots](https://www.youtube.com/watch?v=H-E0MQTID0g&t=2189s), 00:36:29)
- CPU above 95% with throughput far below NIC capacity can be memory or interconnect stalls (see techniques/pmcs); a faster interconnect gave 25-75%. ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html)) ([USE Method for Performance Tuning](https://www.youtube.com/watch?v=W6rtXaf2gBU&t=1959s), 00:32:39)
- On multi-socket hosts, binding network driver threads to specific CPUs raised cache hit rates and cut remote memory traffic; moving I/O cards relieved a hot interconnect link. ([7410 hardware update, and analyzing the HyperTransport](https://www.brendangregg.com/blog/2009-09-22/analyzing-the-hypertransport.html))

## 10. Drilling into kernel network paths
| Layer | Probe type |
|---|---|
| Sockets | Syscall tracepoints |
| TCP | tcp tracepoints, then kprobes |
| UDP, IP, ICMP | kprobes |
| Packets, queues | skb, net and qdisc tracepoints |
| Drivers | Driver tracepoints, then kprobes (Systems Performance 2e, ch. 10 Network, 10.6.12) |

Kprobes on TCP internals break across kernels, and tracepoint fields also change, so list them before use. ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html)) ([Linux Monitoring at Scale with eBPF](https://www.youtube.com/watch?v=44nV6Mj11uw&t=1419s), 00:23:39)

| Tracepoint (4.16 set) | Use |
|---|---|
| tcp:tcp_retransmit_skb | Loss and congestion ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html)) |
| tcp:tcp_retransmit_synack | SYN floods or clients not completing handshakes ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html)) |
| tcp:tcp_probe | cwnd, ssthresh, windows and srtt for slow long flows ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html)) |
| sock:inet_sock_set_state | All state changes for every protocol; filter protocol 6 for TCP ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html)) (BPF Performance Tools, ch. 10 Networking, 10.3.13) |
| sock:sock_rcvqueue_full | Receive-buffer pressure (Systems Performance 2e, ch. 10 Network, 10.6.12) |
| net:net_dev_xmit, net:netif_receive_skb | Show the lower-level kernel path down to the network driver (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8) |

Raw state numbers: 1 ESTABLISHED, 2 SYN_SENT, 3 SYN_RECV, 6 TIME_WAIT, 8 CLOSE_WAIT. ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html))

```sh
# group 2
# State changes and connects are rare: low overhead. Per-packet probes (net_dev_xmit, tcp_sendmsg): check rate first.
bpftrace -lv t:sock:inet_sock_set_state
timeout 10 bpftrace -e 't:sock:inet_sock_set_state /args->protocol == 6/ { @[args->oldstate, args->newstate] = count(); }'
timeout 10 bpftrace -e 't:syscalls:sys_enter_connect { @[ustack(), comm] = count(); }'
funccount -i 1 -d 5 'tcp_send*'
timeout 10 bpftrace -e 't:net:net_dev_xmit { @bytes = hist(args->len); }'
timeout 10 bpftrace -e 'k:tcp_sendmsg { @size = hist(arg2); }'
timeout 10 bpftrace -e 'k:tcp_sendmsg { @[kstack(), ustack()] = count(); }'
funclatency -u -d 10 tcp_sendmsg
```

- In one funclatency histogram, most `tcp_sendmsg` calls took 0-3 microseconds, with a small tail. ([bcc: Taming Linux 4.3+ Tracing Superpowers](https://www.brendangregg.com/blog/2015-09-22/bcc-linux-4.3-tracing.html))
- A hot `tcp_sendmsg` does not by itself mean many small sends; histogram its size argument before batching or moving to zero-copy. (BPF Performance Tools, ch. 4 BCC, 4.8.2) ([Linux Performance Analysis and Tools](https://www.youtube.com/watch?v=0yyorhl6IjM&t=2701s), 00:45:01)
- Transmit sizes far above MTU mean TSO or GSO is active; normal, but it can hit driver limits. ([Kernel Line Tracing: Linux perf Rides the Rocket](https://www.brendangregg.com/blog/2014-09-11/perf-kernel-line-tracing.html)) (BPF Performance Tools, ch. 10 Networking, 10.3.26)
- TCP receive is asynchronous, so its stacks lack the consuming application; trace socket reads instead. ([Java Performance Analysis on Linux with Flame Graphs](https://www.brendangregg.com/Slides/JavaOne2016_JavaFlameGraphs.pdf)) ([Java Mixed-Mode Flame Graphs at Netflix, JavaOne 2015](https://www.brendangregg.com/blog/2015-11-06/java-mixed-mode-flame-graphs.html))
- Sends can appear inside the receive path (ACKs, queued frames), sometimes on the idle thread. (BPF Performance Tools, ch. 10 Networking, 10.4.3) ([Flame Graph Search](https://www.brendangregg.com/blog/2015-08-11/flame-graph-search.html))
- For a logged drop message, grep your kernel version's source for it, then trace the inputs to that branch. ([Kernel Line Tracing: Linux perf Rides the Rocket](https://www.brendangregg.com/blog/2014-09-11/perf-kernel-line-tracing.html))

```sh
# group 3
# Adds a dynamic probe (perf record here is ~1 s, costly at high packet rates). Rollback: perf probe -d tcp_sendmsg
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
perf probe --add tcp_sendmsg
perf record -o $D/perf.data -e probe:tcp_sendmsg -a -g -- sleep 1
perf probe -d tcp_sendmsg
rm -r "$D"
```

Without BPF, see environments/no-bpf-fallback and techniques/ftrace.

## Overhead rules
Event rates fall from packets (about 1M/s on 10 GbE), to TCP send/receive (about 3x fewer), to syscalls, to state changes (about 100x rarer than packets). Trace the rarest event that answers the question. ([Designing Tracing Tools](https://www.youtube.com/watch?v=uibLwoVKjec&t=1452s), 00:24:12) (BPF Performance Tools, ch. 10 Networking, 10.1.2)

- Count `tcp_sendmsg` first. In 2016, 4k-15k events/s cost about 0.5-2% of one CPU. ([Linux bcc tcptop](https://www.brendangregg.com/blog/2016-10-15/linux-bcc-tcptop.html))
- At around 10M packets/s and roughly 100 ns per event, per-packet tracing costs measurably; prefer state changes or sampling. ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2294s), 00:38:14)
- Keep always-on monitors under about 1% CPU; tcplife met a 0.1% budget at Netflix. ([Linux Monitoring at Scale with eBPF](https://www.youtube.com/watch?v=44nV6Mj11uw&t=1390s), 00:23:10) ([BPF Performance Analysis at Netflix](https://www.youtube.com/watch?v=16slh29iN1g&t=2702s), 00:45:02)
- Wildcards like `k:tcp_*` or driver-wide probes load the network path heavily; check driver tracepoints first. (Systems Performance 2e, ch. 10 Network, 10.6.12) (BPF Performance Tools, ch. 10 Networking, 10.4)
- tcptop, socketio, sormem, tcpnagle, netsize and qdisc-fq may cost measurably on busy hosts; skblife may cost significantly. (BPF Performance Tools, ch. 10 Networking)
- Tracing network paths while printing over SSH loops back on itself; write to a file or exclude your sshd. ([USENIX/LISA 2014 New Tools and Old Secrets (perf-tools)](https://www.brendangregg.com/blog/2015-03-17/usenix-lisa-2014-linux-ftrace-perf-tools.html))

## Packet capture: last resort
Capture costs CPU per packet even for filtered-out packets, plus copying, writes and post-processing, and shows no PIDs, stacks or TCP state. (BPF Performance Tools, ch. 10 Networking, 10.2.8) (Systems Performance 2e, ch. 10 Network, 10.6.13) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf))

Catching a once-per-10-minutes event on 10 GbE could need about 1 TB; trace the retransmit or drop path instead. ([The USE Method](https://www.youtube.com/watch?v=K9w2cipqfvc&t=437s), 00:07:17)

```sh
# group 2
# Significant CPU and disk cost at high packet rates: short, filtered, bounded by -c.
D=$(mktemp -d)  # private directory: run this block as one command, so $D stays set
timeout 10 tcpdump -i IFACE -c 10000 -w $D/out.pcap host HOST
timeout 10 tcpdump -ttt -nr $D/out.pcap
rm -r "$D"
```

- A non-zero "dropped by kernel" line means the capture is incomplete, and the busiest period is the least seen. (Systems Performance 2e, ch. 10 Network, 10.6.13) ([eBPF Observability Tools Are Not Security Tools](https://www.brendangregg.com/blog/2023-04-28/ebpf-security-issues.html))
- A short snap length such as `-s 128` keeps headers while cutting copy and disk cost; confirm it holds the headers you need (lab check pending). ([simple-tec/linux-performance-annlysis-skill](https://github.com/simple-tec/linux-performance-annlysis-skill))
- Capture on both ends to learn whether a packet arrived or was resent. ([Linux Performance Tools](https://www.youtube.com/watch?v=SN7Z0eCn0VY&t=843s), 00:14:03)

## Experiments and sanity arithmetic
- About 11-12 MB/s is a 100 Mbit ceiling, 110-120 MB/s is 1 GbE, and 1.1-1.2 GB/s is 10 GbE. ([Networking Analytics Example](https://www.brendangregg.com/blog/2009-02-23/networking-analytics-example.html)) (Systems Performance 2e, ch. 12 Benchmarking, 12.3.8)
- Bytes per op times ops/s times 8 must not exceed link speed; if it does, suspect a client cache, loopback or counting error. ([Evaluating the Evaluation: A Benchmarking Checklist](https://www.brendangregg.com/blog/2018-06-30/benchmarking-checklist.html)) ([Performance Analysis for BSD](https://www.youtube.com/watch?v=uvKMptfXtdo&t=1507s), 00:25:07)
- Before chasing a complex application, confirm the network reaches expected throughput; 100 GbE usually needs several client threads. (Systems Performance 2e, ch. 10 Network, 10.5.10) (Systems Performance 2e, ch. 10 Network, 10.7.4)
- Watch `sar -n DEV 1` during benchmarks: a saturated or slow link limited the result, not the server. ([Active Benchmarking](https://www.brendangregg.com/activebenchmarking.html)) ([Evaluating the Evaluation: A Benchmarking Checklist](https://www.brendangregg.com/blog/2018-06-30/benchmarking-checklist.html))
- A plateau with idle server CPUs points at client CPU, client NICs, switch ports or port balance; one switch capped near 11 Gbit/s. ([Performance Testing the 7000 series, part 2 of 3](https://www.brendangregg.com/blog/2009-04-02/performance-testing-the-7000-series2.html)) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM))
- ab is single-threaded and can be the limiter, so prefer wrk, and check error rates because HTTP 500s return fast. ([Broken Linux Performance Tools](https://www.youtube.com/watch?v=OPio8V-z03c)) ([Broken Performance Tools](https://www.brendangregg.com/Slides/QCon2015_Broken_Performance_Tools.pdf))
- Load generators and netem can disrupt production; agree firewall changes with the security team. (BPF Performance Tools, ch. 10 Networking, 10.1.3) (Systems Performance 2e, ch. 10 Network, 10.4.2)

```sh
# group 2
ping -c 10 HOST
traceroute -T HOST
mtr -r -c 10 HOST
```

```sh
# group 3
# Traffic generation consumes link capacity: agreed hosts and windows only. Stop with Ctrl-C.
iperf -s -l 128k
iperf -c HOST -l 128k -P 2 -i 1 -t 60
netperf -H HOST -t TCP_RR -p 7001
# Loss injection. Rollback: tc qdisc del dev IFACE root
tc qdisc add dev IFACE root netem loss 1%
```

Read iperf's [SUM] line and the variation between intervals; iperf3 uses different options. (Systems Performance 2e, ch. 10 Network, 10.7.4) ([Virtualization Performance: Zones, KVM, Xen](https://www.brendangregg.com/blog/2013-01-11/virtualization-performance-zones-kvm-xen.html))

## Static checks and tuning (after characterization)
Check interface count, negotiated speed and duplex, MTU and path MTU, trunking, changed tunables, routes, path capacity, forwarding, DNS, firewalls and imposed limits. (Systems Performance 2e, ch. 10 Network, 10.5.8)

- Small packets pass but large ones vanish: suspect a path-MTU black hole from blocked ICMP. Jumbo frames also cause issues when not every switch has them enabled. (Systems Performance 2e, ch. 10 Network, 10.3.4) ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=1486s), 00:24:46)
- A 4 x 1 GbE trunk carrying about 1 Gbit/s hashes flows onto one link; check per-slave counters and xmit_hash_policy. ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=1865s), 00:31:05) ([Performance Testing the 7000 series, part 2 of 3](https://www.brendangregg.com/blog/2009-04-02/performance-testing-the-7000-series2.html))
- An offload once caused a 1000x regression; inspect offloads with `ethtool -k` and test each one. ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=915s), 00:15:15)
- For each send-path feature (BQL, TSQ, qdisc, GSO), ask which metric proves it works; without one it is unverified. ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=2166s), 00:36:06)
- XDP, tc and cgroup BPF programs are invisible to ps; run `bpftool prog show` when behavior is unexplained. ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=2480s), 00:41:20)
- kube-proxy iptables rules get costly with thousands of services, and stateful firewall connection tracking can cause excessive memory load with many connections. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.2) (Systems Performance 2e, ch. 10 Network, 10.4.2)
- Copying another site's sysctls is like taking someone else's medication: observe, change one thing, measure before and after. ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) (Systems Performance 2e, ch. 10 Network, 10.8.1)
- Netflix lists set somaxconn to 1000-1024 ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0)) ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)), which lowers today's 4096 default. (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8)
- Netflix's tuning list gives tcp_abort_on_overflow=1 only as a "maybe", with no reason stated. ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html))

```sh
# group 2
# Read-only listings; large rulesets take noticeable CPU. ip monitor runs until Ctrl-C.
sysctl net.core.somaxconn net.core.netdev_max_backlog net.core.rmem_max net.ipv4.tcp_rmem net.ipv4.tcp_slow_start_after_idle net.ipv4.ip_local_port_range net.ipv4.tcp_tw_reuse
bpftool prog show
nft list ruleset
ip monitor route
```

```sh
# group 3
# Record current values first; roll back with sysctl -w NAME=OLDVALUE.
sysctl -w net.core.somaxconn=8192
sysctl -w net.ipv4.tcp_rmem='4096 131072 16777216'
sysctl -w net.ipv4.ip_local_port_range="10240 65535"
sysctl -w net.ipv4.tcp_slow_start_after_idle=0
sysctl -w net.ipv4.tcp_congestion_control=bbr
# Rollback: ethtool -K IFACE tso on
ethtool -K IFACE tso off
# Plain nstat resets the shared counter history for every user; no rollback, use nstat -s afterwards.
nstat
```

Reset with plain nstat, reproduce, then read deltas; `-s` reads without resetting and `-rs` gives since-boot totals. (Systems Performance 2e, ch. 10 Network, 10.6.4) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0&t=1508s), 00:25:08)

## Containers and VMs (brief)
- Inside a container, network counters belong to its namespace, so interfaces may look idle while the host is busy. ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)) ([Linux Container Performance Analysis](https://www.youtube.com/watch?v=NYLXZ58EboM&t=2304s), 00:38:24)
- From the host, `nsenter -t PID -n` runs network tools in the container's namespace. (Systems Performance 2e, ch. 11 Cloud Computing, 11.3.4.2)
- A cloud plateau below line rate suggests the instance bandwidth cap; interface errors should read zero. (Systems Performance 2e, ch. 10 Network, 10.5.3) (BPF Performance Tools, ch. 10 Networking, 10.2.5)
- EC2 SR-IOV enhanced networking used the ixgbe driver first, then the ena driver. ([AWS EC2 Virtualization 2017: Introducing Nitro](https://www.brendangregg.com/blog/2017-11-29/aws-ec2-virtualization-2017.html))
- One KVM network performance problem took weeks to debug by tracing both the host and the guests; the cause was interaction between guest and host schedulers. ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38))
- More: environments/containers-cgroups, environments/kubernetes, environments/cloud-and-vms.

```sh
# group 2
nsenter -t PID -n ss -tiepm
nsenter -t PID -n ip -s link
```

## Traps checklist
- TCP- and packet-level PIDs are approximate because work runs in softirq; trust syscall tracepoints or tools that cache the PID. (BPF Performance Tools, ch. 10 Networking, 10.1.4) ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html))
- Socket ports are in network byte order, so port 53 reads as 13568; `ntop(2, ...)` assumes IPv4. (BPF Performance Tools, ch. 4 BCC, 4.7.4) (Systems Performance 2e, ch. 10 Network, 10.6.12)
- In 2019-2020 bpftrace, cast retval to int32 before comparing with zero. (Systems Performance 2e, appendix C bpftrace One-Liners) (BPF Performance Tools, ch. 10 Networking, 10.4.2)
- Inlined functions such as tcp_data_snd_check are absent from stacks and cannot be kprobed. (BPF Performance Tools, ch. 10 Networking, 10.4.3)
- Kernel bypass such as DPDK, and NIC or DPU offloads, hide work from kernel counters and tracing. (BPF Performance Tools, ch. 10 Networking, 10.1.1) ([Computing Performance: What's on the Horizon](https://www.youtube.com/watch?v=zGSQdN2X_k0&t=2234s), 00:37:14)
- netstat and ifconfig are legacy and netstat's text drifts; prefer ss, ip and nstat or read /proc/net/snmp. (BPF Performance Tools, ch. 10 Networking, 10.2.4) (Systems Performance 2e, ch. 10 Network, 10.6.5)
- Preinstall iproute2, nicstat, ethtool and tcpdump before a crisis. ([Linux Crisis Tools](https://www.brendangregg.com/blog/2024-03-24/linux-crisis-tools.html))

## Conflicts and changes
- somaxconn default: 2012 talks call 128 typical ([Performance Analysis: new tools and concepts from the cloud](https://www.youtube.com/watch?v=RoTSNVuBpqg)) ([DTracing the Cloud](https://www.youtube.com/watch?v=uZTMuXXFG38&t=1511s), 00:25:11); Netflix lists (2015, 2019) set 1000-1024 ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) ([Linux Systems Performance](https://www.youtube.com/watch?v=fhBHvsi0Ql0)). The default is 4096 since kernel 5.4; this file uses 4096 and warns that 1000-1024 now lowers it.
- Retransmit tracepoint version: 4.15 (not from Gregg's material: a note on later Linux changes, still to be confirmed). This file uses 4.15+.
- State tracepoint: `tcp:tcp_set_state` existed only in 4.15 and became `sock:inet_sock_set_state` in 4.16 ([TCP Tracepoints](https://www.brendangregg.com/blog/2018-03-22/tcp-tracepoints.html)); the 2016 tcplife post used a kprobe ([Linux bcc/BPF tcplife: TCP Lifespans](https://www.brendangregg.com/blog/2016-11-30/linux-bcc-tcplife.html)). This file uses the 4.16 tracepoint.
- tcp_drop() removal: dated variously about 5.17 and about 5.19/6.0 (not from Gregg's material: a note on later Linux changes, still to be confirmed); the 2018 tcpdrop post predates it ([Linux bcc/eBPF tcpdrop](https://www.brendangregg.com/blog/2018-05-31/linux-tcpdrop.html)). This file uses kfree_skb reasons on new kernels and tcpdrop only on old ones.
- SYN timeout: 2012 talks cite 1 s or 3 s stalls ([Surge 2012 ~ Bryan Cantrill & Brendan Gregg ~ The Real-Time Web in the Real World](https://www.youtube.com/watch?v=IQkPoIXJsEo&t=1072s), 00:17:52) ([Performance Analysis Methodology](https://www.youtube.com/watch?v=abLan0aXJkw&t=360s), 00:06:00); modern Linux starts at 1 s with backoff. This file uses 1, 3 and 7 s.
- Data RTO: a 2014 post says about 1000 ms ([Linux ftrace TCP Retransmit Tracing](https://www.brendangregg.com/blog/2014-09-06/linux-ftrace-tcp-retransmit-tracing.html)); the 2019-2020 books give a 200 ms minimum with doubling (Systems Performance 2e, ch. 10 Network, 10.4.1) (BPF Performance Tools, ch. 10 Networking, 10.1.1). This file uses the books.
- SYN_SENT retransmit cause: BPF book ch. 3 (2019) points to target kernel CPU saturation or kernel packet drops (BPF Performance Tools, ch. 3 Performance Analysis, 3.4.9); ch. 10 (2019) blames a full backlog from slow accept (BPF Performance Tools, ch. 10 Networking, 10.3.16). This file lists both.
- tcp_tw_reuse: Netflix lists (2015, 2017) set it to 1 ([Performance Tuning Linux Instances on EC2](https://www.brendangregg.com/blog/2015-03-03/performance-tuning-linux-instances-on-ec2.html)) ([AWS re:Invent 2017: How Netflix Tunes EC2](https://www.brendangregg.com/blog/2017-12-31/reinvent-netflix-ec2-tuning.html)); newer kernels default to 2, loopback only (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). This file treats it as an option to evaluate.
- First-byte tool: the 2019 BPF book has so1stbyte (BPF Performance Tools, ch. 10 Networking, 10.3.10). This file names so1stbyte as a book tool.
- Load generation: 2009 advice was 10-20+ clients for 10 GbE ([Little Shop of Performance Horrors](https://www.youtube.com/watch?v=cklPFJysUYM&t=3086s), 00:51:26); SP2e (2020) says multiple client threads can be necessary to drive a network to its limit, and 100 Gbit/s interfaces may require them (Systems Performance 2e, ch. 10 Network, 10.7.4). This file uses SP2e.
- Legacy (illumos): virtualization overhead: 2013 tests found KVM far behind Zones, which do not apply to current Linux ([Virtualization Performance: Zones, KVM, Xen](https://www.brendangregg.com/blog/2013-01-11/virtualization-performance-zones-kvm-xen.html)); a 2017 post says SR-IOV and Nitro narrowed the gap ([AWS EC2 Virtualization 2017: Introducing Nitro](https://www.brendangregg.com/blog/2017-11-29/aws-ec2-virtualization-2017.html)). This file treats 2013 numbers as historical.
- netstat and ifconfig: a 2013 talk names netstat as a traditional network tool ([Open Source Systems Performance](https://www.youtube.com/watch?v=VsQWSJgb1AE&t=1283s), 00:21:23), and both are still used in a 2017 talk ([Container Performance Analysis](https://www.youtube.com/watch?v=bK9A5ODIgac)); SP2e (2020) calls them legacy (Systems Performance 2e, ch. 10 Network, 10.6), and the BPF book (2019) calls netstat traditionally used and says software should read /proc/net/snmp or use nstat instead of parsing its output (BPF Performance Tools, ch. 10 Networking, 10.2.4). This file prefers ss, ip and nstat.
- bpftrace syntax: the 2019-2020 books use `args->` and int32 casts (Systems Performance 2e, appendix C bpftrace One-Liners) (BPF Performance Tools, ch. 10 Networking); newer bpftrace also accepts `args.field` (not from Gregg's material: checked in the lab on Ubuntu 24.04, kernel 6.8). This file uses the older syntax, which still works.
- Counter order: the SP2e tools method starts with `nstat` (Systems Performance 2e, ch. 10 Network, 10.5.1); the 2016 SRE checklist scans full protocol counters last ([Performance Checklists for SREs](https://www.youtube.com/watch?v=zxCWXNigDpA&t=2826s), 00:47:06). This file reads targeted retransmit counters early (sar, nstat deltas) and the full dump last. Legacy (net-tools): SP2e also names `netstat -s`; on current Linux use `nstat`.
- Retransmits in USE: SP2e and the Linux USE checklist treat them as a saturation proxy (Systems Performance 2e, ch. 10 Network, 10.5.2) ([USE Method: Linux Performance Checklist](https://www.brendangregg.com/USEmethod/use-linux.html)); a 2014 talk modelling TCP as a resource lists them under errors ([Analyzing OS X Systems Performance with the USE Method](https://www.brendangregg.com/Slides/MacIT2014_Analyzing_OSX_Perf_USE_Method.pdf)). This file files them under saturation and, as with drops, checks both readings.
- bpftrace stack builtins in the retransmit stack one-liner (section 4): the reference used bare `kstack` as a map key, the form SP2e uses in its net_dev_xmit transmit one-liner (Systems Performance 2e, ch. 10 Network, 10.6.12). Current bpftrace stdlib documents kstack only as a function call, `kstack([mode,] [limit])`, unlike comm and cpu, which keep a bare form ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), docs/stdlib.md). Changed to `kstack()`.
- bpftrace stack builtin in the kfree_skb drop one-liner (section 5): the current stdlib lists only the function-call form of kstack ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), docs/stdlib.md), so this file uses `kstack()`.
- bpftrace stack builtins in the connect and tcp_sendmsg stack one-liners (section 10): the reference used bare `ustack` and `kstack` (Systems Performance 2e, ch. 10 Network, 10.6.12) (BPF Performance Tools, ch. 10 Networking, 10.4.2). The current stdlib documents `ustack([mode,] [limit])` and `kstack([mode,] [limit])` as function calls only ([bpftrace/bpftrace](https://github.com/bpftrace/bpftrace), docs/stdlib.md). Changed to `ustack()` and `kstack()`; `comm` and `cpu` stay bare because the stdlib still lists that form.
