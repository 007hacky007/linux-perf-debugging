#!/bin/sh
# tcp-check.sh - what limits each busy TCP connection, from two ss samples 2 seconds apart.
# Safety group 1: read-only (ss), negligible overhead, about 2 s.
# Usage: sh tcp-check.sh [ss filter]   e.g.  sh tcp-check.sh dst 10.0.0.5   or   sh tcp-check.sh dport = :7400
# Run it with sudo to see which process owns each socket. Nothing is changed.
# For each established connection that moved data (or has data queued) it prints the socket's numbers, the caps
# they imply (window / RTT), and a SUSPECT line naming the limit: send buffer, receiver window, congestion or loss,
# or the application itself. NEXT says what to check to name who set that limit.

# Output guard: names read from the system (cgroups, devices, files, processes) are data, and some users can choose
# them. Every byte outside printable ASCII (and tab) becomes "?", and a line that holds a verdict word (SUSPECT,
# CONFIRM, NEXT ...) anywhere is marked "[data]" unless this script printed it as a verdict line: those carry a
# per-run token at the start, removed here.
TOK=$(cat /proc/sys/kernel/random/uuid 2>/dev/null)
[ -n "$TOK" ] || TOK="t$$x$(date +%s 2>/dev/null)"
inert() {
    LC_ALL=C awk -v tok="$TOK" '
function forged(l) { return index(l, "SUSPECT") || index(l, "CONFIRM") || index(l, "EXCLUDED") || index(l, "NEXT") || index(l, "NOT CHECKED") || index(l, "No suspect") || index(l, "=== verdict") || index(l, "#V") || index(l, tok) }
{ l = $0; gsub(/[^\t -~]/, "?", l) }
index(l, tok " ") == 1 { l = substr(l, length(tok) + 2); if (l ~ /^EXIT [0-9]+$/) { code = substr(l, 6) + 0; next } print l; next }
{ if (forged(l)) l = "[data] " l; print l }
END { exit code }'
}
main() {
command -v ss >/dev/null 2>&1 || { echo "ss not installed (package iproute2)"; exit 1; }
F1=$(ss -tinmp state established "$@" 2>&1) || { echo "ss rejected the filter: $F1"; exit 2; }
{ echo "SAMPLE 0"; printf '%s\n' "$F1"; sleep 2; echo "SAMPLE 1"; ss -tinmp state established "$@" 2>/dev/null; } | awk -v secs=2 -v tok="$TOK" '
function num(tok, name,   v) { v = tok; sub("^" name, "", v); return v + 0 }
function mb(b) { return b / 1000000 }
$1 == "SAMPLE" { s = $2; key = ""; next }
$1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && 4 <= NF {
    key = $3 " -> " $4; seen[s, key] = 1; keys[key] = 1
    rq[s, key] = $1; sq[s, key] = $2
    p = ""; if (index($0, "users:")) { p = substr($0, index($0, "users:")); gsub(/users:\(\(/, "", p); gsub(/\)\)/, "", p); gsub(/"/, "", p) }
    proc[key] = (p == "" ? "? (run with sudo to see the process)" : p)
    next
}
key != "" {
    for (i = 1; i <= NF; i++) {
        t = $i
        if (t ~ /^skmem:/) { if (match(t, /tb[0-9]+/)) tb[s, key] = substr(t, RSTART + 2, RLENGTH - 2) + 0 }
        else if (t ~ /^rtt:/) { v = t; sub(/^rtt:/, "", v); sub(/\/.*/, "", v); rtt[s, key] = v + 0 }
        else if (t ~ /^mss:/) mss[s, key] = num(t, "mss:")
        else if (t ~ /^cwnd:/) cwnd[s, key] = num(t, "cwnd:")
        else if (t ~ /^unacked:/) un[s, key] = num(t, "unacked:")
        else if (t ~ /^bytes_acked:/) ack[s, key] = num(t, "bytes_acked:")
        else if (t ~ /^bytes_received:/) rcv[s, key] = num(t, "bytes_received:")
        else if (t ~ /^retrans:/) { v = t; sub(/^retrans:[0-9]+\//, "", v); rtx[s, key] = v + 0 }
        else if (t ~ /^busy:/) busy[s, key] = num(t, "busy:")
        else if (t ~ /^rwnd_limited:/) rwl[s, key] = num(t, "rwnd_limited:")
        else if (t ~ /^sndbuf_limited:/) sbl[s, key] = num(t, "sndbuf_limited:")
        else if (t == "app_limited") apl[s, key] = 1
    }
}
END {
    shown = 0
    for (k in keys) {
        if (!seen[1, k]) continue
        sent = seen[0, k] ? ack[1, k] - ack[0, k] : 0; got = seen[0, k] ? rcv[1, k] - rcv[0, k] : 0
        if (sent < 1000 && got < 1000 && sq[1, k] + 0 < 1000 && rq[1, k] + 0 < 1000) continue
        shown++
        r = rtt[1, k]; rs = r / 1000; m = mss[1, k]; cw = cwnd[1, k] * m; fl = un[1, k] * m; b = tb[1, k]
        printf "\n%s  process %s\n", k, proc[k]
        printf "  moved in 2 s: sent %.2f MB/s, received %.2f MB/s; Send-Q %d B, Recv-Q %d B\n", mb(sent / secs), mb(got / secs), sq[1, k], rq[1, k]
        printf "  rtt %.3f ms, mss %d B, cwnd %d x mss = %d B, in flight %d x mss = %d B, send buffer tb %d B\n", r, m, cwnd[1, k], cw, un[1, k], fl, b
        if (0 < rs) printf "  caps (window / RTT): tb %d B / %.6f s = %.1f MB/s; cwnd %d B / %.6f s = %.1f MB/s\n", b, rs, mb(b / rs), cw, rs, mb(cw / rs)
        bz = busy[1, k]; rw = rwl[1, k]; sb = sbl[1, k]; dr = rtx[1, k] - rtx[0, k]
        printf "  busy %d ms, rwnd_limited %d ms, sndbuf_limited %d ms, app_limited %s, retransmits in the 2 s: %d\n", bz, rw, sb, (apl[1, k] ? "yes" : "no"), dr
        v = ""
        if (0 < dr) v = "congestion or loss: " dr " retransmits in 2 s. Read playbooks/network.md."
        else if (0 < b && (b * 0.5 <= fl || b * 0.5 <= sq[1, k] + 0) && fl * 1.5 <= cw) v = "the send buffer: in flight " fl " B and Send-Q " sq[1, k] " B sit near tb " b " B while cwnd allows " cw " B, so the stream is capped near tb / RTT. Find who set the buffer: SO_SNDBUF set by the application turns off autotuning; else net.ipv4.tcp_wmem or net.core.wmem_max."
        else if (0 < bz && bz * 0.3 <= rw) v = "the receiver window: rwnd_limited is " int(100 * rw / bz) "% of busy time. The receiving process reads too slowly or its buffer (SO_RCVBUF, tcp_rmem) is small: check it on the receiving host."
        else if (m * 4 <= rq[1, k] + 0) v = "a slow reader on this host: " rq[1, k] " B wait unread in Recv-Q. Check the process above (its CPU, threads, what it waits on)."
        else if (apl[1, k] && sq[1, k] + 0 < m) v = "the application: it writes slower than the connection can carry (app_limited, Send-Q near 0). Check the sending process (CPU, threads, what it waits on)."
        else if (0 < cw && cw * 0.8 <= fl) v = "the congestion window: in flight fills cwnd without retransmits now; cwnd grows unless loss or ECN shrinks it."
        else v = "no per-socket limit stands out; compare the rate with the link speed and the peer."
        printf "%s SUSPECT: %s\n", tok, v
    }
    if (!shown) print "No established connection moved data or had data queued in the 2 s (filter too narrow, or the stream is idle now)."
}'
echo
echo "$TOK NEXT: prove the suspect with its setting: sysctl net.ipv4.tcp_wmem net.ipv4.tcp_rmem net.core.wmem_max net.core.rmem_max;"
echo "      the owning process's arguments and config (ps -o pid,args -p PID); then playbooks/tcp-stream.md for the fix."
}
{ (main "$@"); echo "$TOK EXIT $?"; } | inert
