Root cause: packet loss on the loopback device: a netem qdisc on lo drops 5% of packets (tc qdisc show dev lo), so TCP retransmits after a retransmission timeout (200 ms minimum, longer with backoff and SYN retries at 1 s).
Evidence expected: TCP retransmit counters rising (nstat TcpRetransSegs, netstat -s, ss -ti retrans), tcpretrans or similar tracing on 127.0.0.1:8080, and the netem qdisc with drops on lo (tc -s qdisc).
Fix: remove the netem qdisc (group 3, with rollback).
