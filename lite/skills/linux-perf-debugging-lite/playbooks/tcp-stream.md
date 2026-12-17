# Playbook: one slow TCP stream

Run `scripts/tcp-check.sh FILTER` first (run_skill_script; step 1 below): its SUSPECT line names the per-socket limit with the cap it implies. Use the steps below to name who set that limit, and for the fix. When each call is slow but the bytes are small, use `scripts/tcp-latency-check.sh` and `playbooks/network.md` instead.

Use when one transfer or connection is slow, triage shows no retransmits, and the link is far from busy. That points to a per-socket limit: the send buffer, the receiver window, the congestion window, or the application itself.

## Step 1 (group 1): the socket's internals, twice
Run `scripts/tcp-check.sh dst ADDR` (or `dport = :PORT`; no filter lists every busy connection). It samples ss twice, 2 s apart, and prints for each busy socket the numbers below, the caps (window / RTT) and a SUSPECT line. Without the script:
```
ss -tim dst ADDR; sleep 2; echo "== after 2 s"; ss -tim dst ADDR
```
(Run it on the sending host; use `ss -tiepm` to find the socket if the address is unknown.)
Fields: `rtt:AVG/VAR` (ms), `minrtt`, `mss` (bytes), `cwnd` (segments), `unacked` (segments), `retrans`, `skmem:(...,tb...)` (send buffer, bytes), `busy`, `rwnd_limited`, `sndbuf_limited`, `app_limited`, Send-Q.
Compute, writing each formula with units:
- Bytes in flight = unacked x mss.
- Congestion window bytes = cwnd x mss.
- Throughput cap = window / RTT. Example: 262144 B / 0.010 s = 26.2 MB/s. Convert ms to s before dividing.
Read:
- In flight close to `tb`, Send-Q pinned near `tb`, and cwnd x mss far above in flight -> the local send buffer caps the stream at about tb / RTT. `sndbuf_limited` may never show; do not wait for it.
- `rwnd_limited` a large share of `busy` -> the receiver's window or a slow reader: check the receiving process.
- cwnd x mss close to in flight and `retrans` growing -> congestion or loss: switch to `playbooks/network.md`.
- `app_limited` -> the application does not write fast enough: check its CPU and threads.

## Step 2 (group 1): who set the buffer
```
sysctl net.ipv4.tcp_rmem net.ipv4.tcp_wmem net.core.rmem_max net.core.wmem_max; ps -o pid,args -p PID
```
(Read only: no `-w`.)
- An application that sets SO_SNDBUF or SO_RCVBUF turns off autotuning for that socket, and net.core.wmem_max or rmem_max caps the value. `tb` far below the tcp_wmem maximum while the stream is buffer-capped -> the application set it: find the option in its arguments or config file.
- Last resort, group 2 (slows the target, sees only new sockets): `sudo timeout 10 strace -f -e setsockopt -p PID`.

## Step 3 (group 1): rule out the rest in one command
```
P=PID; pidstat -u -p $P 1 5 | tail -n 2; nstat -saz TcpRetransSegs; ethtool IFACE | grep -i speed
```
- Sender CPU low, no retransmits, link speed far above the throughput -> the per-socket limit is the cause.

## Proof (all needed)
The ss fields (in flight, tb, Send-Q, cwnd, rtt) from two samples, the cap computed with the formula matching the observed rate, and the setting that sets the limit.

## Rule out (measure each)
- Retransmits or loss: `retrans` in ss, TcpRetransSegs.
- Link saturation: throughput against link speed.
- Congestion window: cwnd x mss far above in flight.
- Receiver: rwnd_limited small; sender CPU: pidstat.

## Fix (group 3, propose only)
- Remove the application's fixed buffer so autotuning works, or set it to at least the bandwidth x RTT; rollback by restoring the old config value.
- If the system maximum caps it, raise only the maximum: `sysctl -w net.ipv4.tcp_wmem='MIN DEFAULT MAX'` keeping MIN and DEFAULT as read; rollback `sysctl -w net.ipv4.tcp_wmem='OLDMIN OLDDEFAULT OLDMAX'`.
- Verify: ss in flight rises above the old tb, throughput rises to the new window / RTT.
