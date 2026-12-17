#!/bin/sh
# tcp-latency-check.sh - why each request/response call over TCP is slow when the bytes are small: the network
# round trip, loss and retransmit timeouts, a zero window, or Nagle's algorithm meeting delayed ACKs.
# Safety group 1: read-only (ss, /proc/net counters, /proc/sys reads), about 5 s (or SECONDS).
# Usage: sh tcp-latency-check.sh [SECONDS] [ss filter]   e.g.  sh tcp-latency-check.sh dport = :7000   or   60 dst 10.0.0.5
# SECONDS (5 to 90, default 5) is the window of the host counters: make it span a slow moment when the slow calls come in bursts.
# Two ss -tinop samples 2 s apart: per connection the exchanges per second and the time per exchange against rtt,
# segments per exchange and their size, ato, rto, unacked, Send-Q, retransmits, timers; plus the host's delayed-ACK
# and retransmit counters over 5 s (loss and timeouts come in bursts). TCP_NODELAY is not visible without tracing; segments per exchange are its readable trace.
# Also the connection-tracking table: nf_conntrack_count against nf_conntrack_max and "table full" lines of the kernel
# log (root): a full table drops the first packet of new connections.
# For one bulk transfer that is slow (throughput, not per-call latency) use tcp-check.sh instead.
# Ends with === verdict ===: SUSPECT, CONFIRM, EXCLUDED, NEXT.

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
P="${EVIDENCE_PROC:-/proc}"
command -v ss >/dev/null 2>&1 || { echo "ss not installed (package iproute2)"; exit 1; }
CS=5
case "$1" in ''|*[!0-9]*) ;; *) CS=$1; shift ;; esac
[ "$CS" -lt 5 ] && CS=5
[ "$CS" -gt 90 ] && CS=90
section() { printf '\n=== %s ===\n' "$1"; }
verdict() {
    printf '\n%s === verdict ===\n' "$TOK"
    printf '%s\n' "$1" | awk -F '\t' -v none="$2" -v tok="$TOK" '
function phn(c,   w, n, i, r) { n = split("CGROUP DEVICE MOUNTPOINT ADDRESS COMM UNIT VALUE FILEPATH", w, " "); r = ""
    for (i = 1; i <= n; i++) if (("." c ".") ~ ("[^A-Za-z_]" w[i] "[^A-Za-z_]")) r = r (r == "" ? "" : ", ") w[i]
    return (r == "" ? c : c " (" r ": its name has unusual characters: read it yourself before using it)") }
function txt(a, b,   i, s) { s = $a; for (i = a + 1; i <= b; i++) s = s " " $i; return s }
$1 == "S" { n++; printf "%s SUSPECT %d: %s\n%s CONFIRM %d: %s\n", tok, n, phn(NF  < 3 ? $2 : txt(2, NF - 1)), tok, n, (NF  < 3 ? "-" : phn($NF)) }
$1 == "X" { x = x tok " EXCLUDED: " phn(txt(2, NF)) "\n" }
$1 == "N" { nx = nx tok " NEXT: " phn(txt(2, NF)) "\n" }
$1 == "U" { x = x tok " NOT CHECKED: " phn(txt(2, NF)) "\n" }
$1 == "Z" { none = txt(2, NF) }
END { if (!n) print tok " No suspect: " none; printf "%s%s", x, nx }'
}
# Host TCP counters: "C name value" from /proc/net/netstat (TcpExt) and /proc/net/snmp (Tcp).
counters() {
    for f in "$P/net/netstat" "$P/net/snmp"; do
        [ -r "$f" ] && awk '$1 == "TcpExt:" || $1 == "Tcp:" { if (!(($1) in h)) { h[$1] = 1; for (i = 2; i <= NF; i++) n[$1, i] = $i } else for (i = 2; i <= NF; i++) print "C", n[$1, i], $i }' "$f"
    done
    # packets sent on loopback and on the other interfaces: loss on loopback-only traffic is injected, never natural
    [ -r "$P/net/dev" ] && awk 'index($0, ":") { sub(/:/, ": "); if ($1 == "lo:") lo += $11; else ot += $11; n++ } END { if (n) print "C LoTx", lo + 0; if (n) print "C OtherTx", ot + 0 }' "$P/net/dev"
}
F1=$(ss -tinop state established "$@" 2>&1) || { echo "ss rejected the filter: $F1"; exit 2; }
C0=$(counters)
sleep 2
F2=$(ss -tinop state established "$@" 2>/dev/null)
sleep $((CS - 2))
C1=$(counters)
LISTEN=$(ss -ltnH 2>/dev/null | awk '{ n = split($4, a, ":"); print "L", a[n] }')
sysc() {
    for f in tcp_autocorking tcp_slow_start_after_idle; do [ -r "$P/sys/net/ipv4/$f" ] && echo "Y $f $(cat "$P/sys/net/ipv4/$f")"; done
    [ -r "$P/net/sockstat" ] && awk '$1 == "TCP:" { for (i = 2; i  < NF; i += 2) if ($i == "tw") print "Y tw", $(i + 1) }' "$P/net/sockstat"
    # connection tracking: entries against the limit, and "table full" lines in the kernel log with the age of the last
    for f in nf_conntrack_count nf_conntrack_max nf_conntrack_tcp_timeout_time_wait; do
        [ -r "$P/sys/net/netfilter/$f" ] && echo "Y $f $(head -n 1 "$P/sys/net/netfilter/$f")"
    done
    if command -v dmesg >/dev/null 2>&1; then
        dmesg 2>/dev/null | grep -F 'nf_conntrack: table full' | awk -v up="$(awk '{ print int($1) }' "$P/uptime" 2>/dev/null)" '{ n++; t = ""; if (match($0, /^\[ *[0-9]+[.][0-9]+\]/)) { t = substr($0, RSTART, RLENGTH); gsub(/[^0-9.]/, "", t) } } END { if (n) { print "Y ct_full", n; if (0 < t + 0 && 0 < up + 0) print "Y ct_age", int(up - t) } }'
    fi
}
SYSC=$(sysc)

report() {
    { printf '%s\n%s\n' "$LISTEN" "$SYSC"; printf '%s\n' "$C0" | sed 's/^/0 /'; printf '%s\n' "$C1" | sed 's/^/1 /'
      echo "SAMPLE 0"; printf '%s\n' "$F1"; echo "SAMPLE 1"; printf '%s\n' "$F2"; } | awk -v secs=2 -v csecs="$CS" \
        -v c_dump="sudo timeout 5 tcpdump -i any -nn -s 128 -c 40 -ttt FILTER" \
        -v c_rtt="tc -s qdisc show; ping -c 5 -i 0.2 HOST" \
        -v c_loss="tc -s qdisc show; ip -s link; nstat -az TcpRetransSegs TcpExtTCPTimeouts TcpExtTCPLostRetransmit; sudo nft list ruleset 2>/dev/null | grep -n -i -e drop -e reject | head -n 20; sudo iptables -L -v -n 2>/dev/null | grep -e DROP -e REJECT | head -n 20" \
        -v c_lolo="tc -s qdisc show; ip -s link show lo; nstat -az TcpRetransSegs TcpExtTCPTimeouts TcpExtTCPLostRetransmit; sudo nft list ruleset 2>/dev/null | grep -n -i -e drop -e reject | head -n 20; sudo iptables -L -v -n 2>/dev/null | grep -e DROP -e REJECT | head -n 20" \
        -v c_strace="sudo timeout 5 strace -f -tt -e trace=setsockopt,write,writev,sendto,sendmsg -p PID 2>&1 | head -n 40" \
        -v c_ct="cat /proc/sys/net/netfilter/nf_conntrack_count /proc/sys/net/netfilter/nf_conntrack_max; sudo dmesg | grep -c 'table full'; sleep 10; cat /proc/sys/net/netfilter/nf_conntrack_count; sudo dmesg | grep -c 'table full'" \
        -v c_zero="nstat -saz TcpExtTCPToZeroWindowAdv TcpExtTCPFromZeroWindowAdv TcpExtTCPWantZeroWindowAdv; ss -tino dst HOST" -v qt="'" -v okre='^[A-Za-z0-9._@:/+=-]+$' '
function okv(v) { return v != "" && v ~ okre && v !~ /^-/ && !index("/" v "/", "/../") }
function qv(v, ph) { return okv(v) ? qt v qt : ph }
function pnum(v) { return (v ~ /^[0-9]+$/) ? v : "PID" }
function sname(v, ph) { return okv(v) ? v : ph }
function skey(k,   a) { split(k, a, " to "); return sname(a[1], "ADDRESS") " to " sname(a[2], "ADDRESS") }
function pdesc(v,   c, d) { c = v; sub(/,.*/, "", c); gsub(/"/, "", c); d = ""; if (match(v, /pid=[0-9]+/)) d = " PID " substr(v, RSTART + 4, RLENGTH - 4); return sname(c, "COMM") d }
function num(tok, name,   v) { v = tok; sub("^" name, "", v); return v + 0 }
function host(a,   n) { n = a; sub(/:[^:]*$/, "", n); gsub(/[\[\]]/, "", n); sub(/^::ffff:/, "", n); return n }
function port(a,   n) { n = a; sub(/^.*:/, "", n); return n }
function sub_all(text, word, val,   t) { t = text; gsub(word, val, t); return t }
$1 == "L" && !insample { lis[$2] = 1; next }
$1 == "Y" && !insample { sc[$2] = $3; next }
($1 == "0" || $1 == "1") && $2 == "C" && !insample { cn[$1, $3] = $4; next }
$1 == "SAMPLE" { s = $2; insample = 1; key = ""; next }
!insample { next }
$1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && 4 <= NF {
    key = $3 " to " $4; seen[s, key] = 1; keys[key] = 1; rq[s, key] = $1; sq[s, key] = $2; lp[key] = port($3); rh[key] = host($4); rp[key] = port($4)
    for (i = 5; i <= NF; i++) { t = $i
        if (t ~ /^timer:/) { v = t; sub(/^timer:[(]/, "", v); sub(/,.*/, "", v); tm[s, key] = v }
        if (t ~ /^users:/) { v = substr($0, index($0, "users:")); sub(/^users:[(][(]/, "", v); sub(/[)][)].*/, "", v); gsub(/"/, "", v); pr[key] = v } }
    next
}
key != "" {
    for (i = 1; i <= NF; i++) { t = $i
        if (t ~ /^rtt:/) { v = t; sub(/^rtt:/, "", v); sub(/[\/].*/, "", v); rtt[s, key] = v + 0 }
        else if (t ~ /^minrtt:/) minrtt[s, key] = num(t, "minrtt:")
        else if (t ~ /^ato:/) ato[s, key] = num(t, "ato:")
        else if (t ~ /^rto:/) rto[s, key] = num(t, "rto:")
        else if (t ~ /^mss:/) mss[s, key] = num(t, "mss:")
        else if (t ~ /^unacked:/) un[s, key] = num(t, "unacked:")
        else if (t ~ /^notsent:/) ns[s, key] = num(t, "notsent:")
        else if (t ~ /^retrans:/) { v = t; sub(/^retrans:[0-9]+[\/]/, "", v); rtx[s, key] = v + 0 }
        else if (t ~ /^bytes_acked:/) ba[s, key] = num(t, "bytes_acked:")
        else if (t ~ /^bytes_received:/) br[s, key] = num(t, "bytes_received:")
        else if (t ~ /^data_segs_out:/) dso[s, key] = num(t, "data_segs_out:")
        else if (t ~ /^data_segs_in:/) dsi[s, key] = num(t, "data_segs_in:")
        else if (t ~ /^segs_out:/) so[s, key] = num(t, "segs_out:")
        else if (t ~ /^segs_in:/) si[s, key] = num(t, "segs_in:")
    }
}
END {
    da = (cn[1, "DelayedACKs"] - cn[0, "DelayedACKs"]) / csecs; dl = (cn[1, "DelayedACKLocked"] - cn[0, "DelayedACKLocked"]) / csecs
    dr = cn[1, "RetransSegs"] - cn[0, "RetransSegs"]; dto = cn[1, "TCPTimeouts"] - cn[0, "TCPTimeouts"]; dout = cn[1, "OutSegs"] - cn[0, "OutSegs"]
    pct = dout ? 100 * dr / dout : 0; opens = (cn[1, "ActiveOpens"] - cn[0, "ActiveOpens"] + cn[1, "PassiveOpens"] - cn[0, "PassiveOpens"]) / csecs
    dlo = cn[1, "LoTx"] - cn[0, "LoTx"]; dot = cn[1, "OtherTx"] - cn[0, "OtherTx"]
    lonly = (("1", "LoTx") in cn) && 0  < dout && dout * 0.8 <= dlo && dot  < dout * 0.2
    print "=== host TCP counters over " csecs " s (/proc/net/netstat, snmp, sockstat, dev) ==="
    printf "retransmitted %d of %d segments sent (%.1f%%), retransmit timeouts %d; delayed ACKs sent %.1f/s (locked socket %.1f/s)\n", dr, dout, pct, dto, da, dl
    if (("1", "LoTx") in cn) printf "packets sent on loopback %d, on other interfaces %d%s\n", dlo, dot, (lonly ? ": the TCP traffic runs on loopback" : "")
    printf "new connections %.1f/s (opened and accepted), in TIME-WAIT %s; net.ipv4.tcp_autocorking %s\n", opens, (("tw") in sc ? sc["tw"] : "-"), (("tcp_autocorking") in sc ? sc["tcp_autocorking"] : "-")
    ctc = sc["nf_conntrack_count"] + 0; ctm = sc["nf_conntrack_max"] + 0; ctf = sc["ct_full"] + 0; cta = (("ct_age") in sc) ? sc["ct_age"] + 0 : -1
    if (ctm) printf "connection tracking: %d of %d entries (nf_conntrack_count of nf_conntrack_max, %.0f%%); kernel log: table full %d times%s\n", ctc, ctm, 100 * ctc / ctm, ctf, (ctf && 0 <= cta ? ", the last " cta " s ago" : "")
    if (5 <= opens) printf "calls open a new connection each (%.1f/s): such connections rarely show in both ss samples below; the host counters above cover them\n", opens
    # connections with request/response traffic: data segments both ways in the 2 s
    nk = 0
    for (k in keys) { if (!seen[0, k] || !seen[1, k]) continue
        exact = ((1, k) in dsi) ? 1 : 0
        din = exact ? dsi[1, k] - dsi[0, k] : si[1, k] - si[0, k]; dou = exact ? dso[1, k] - dso[0, k] : so[1, k] - so[0, k]
        ex = (din  < dou) ? din : dou
        if (ex  < 2) continue
        nk++; ok[nk] = k; E[k] = ex; DI[k] = din; DO[k] = dou; EX[k] = exact
        BO[k] = ba[1, k] - ba[0, k]; BI[k] = br[1, k] - br[0, k]; RTX[k] = rtx[1, k] - rtx[0, k]
        m = mss[1, k]; if (!m) m = 1448
        SO[k] = (1.5 <= DO[k] / ex && BO[k] / DO[k]  < m / 2); SI[k] = (1.5 <= DI[k] / ex && DI[k] && BI[k] / DI[k]  < m / 2)
        HELD[k] = ((0  < ns[1, k] && 0  < un[1, k]) || (0  < ns[0, k] && 0  < un[0, k]))
        INF[k] = (2 <= rtt[1, k] && 10 * minrtt[1, k] <= rtt[1, k]) }
    for (i = 1; i <= nk; i++) for (j = i + 1; j <= nk; j++) if (E[ok[i]] + 0 < E[ok[j]] + 0) { t = ok[i]; ok[i] = ok[j]; ok[j] = t }
    print "\n=== request/response connections over " secs " s (busiest first) ==="
    if (!nk) print "no established connection exchanged data both ways in the 2 s"
    for (i = 1; i <= nk && i <= 6; i++) { k = ok[i]; ex = E[k]
        side = (lp[k] in lis) ? "server" : ((rp[k] in lis) ? "client (peer is local)" : "client")
        printf "\n%s (this side: %s) process %s\n", k, side, (pr[k] == "" ? "? (run as root to see it)" : pr[k])
        printf "  %d exchanges in %d s (one every %.1f ms: the call rate, not the latency); segments out %d (%.1f per exchange, %.0f B each), in %d (%.1f per exchange, %.0f B each)%s\n", ex, secs, secs * 1000 / ex, DO[k], DO[k] / ex, (DO[k] ? BO[k] / DO[k] : 0), DI[k], DI[k] / ex, (DI[k] ? BI[k] / DI[k] : 0), (EX[k] ? "" : " (all segments: this ss has no data_segs counters)")
        printf "  srtt %.3f ms, minrtt %.3f ms, ato %s ms, rto %s ms, mss %d B, unacked %d, Send-Q %d B, notsent %d B, retransmits in 2 s %d, timer %s\n", rtt[1, k], minrtt[1, k], (ato[1, k] == "" ? "-" : ato[1, k]), rto[1, k], mss[1, k], un[1, k], sq[1, k], ns[1, k], RTX[k], (tm[1, k] == "" ? "-" : tm[1, k])
    }
    # a full connection-tracking table drops the first packet of new connections: judged before loss, which it causes
    if (ctm && (0.9 * ctm <= ctc || (ctf && 0 <= cta && cta <= 600))) {
        printf "#V S\tthe connection-tracking table is full or nearly full: %d of %d entries (nf_conntrack_count of nf_conntrack_max)%s. With no free entry the kernel drops the first packet of a new connection (the SYN); connect() then waits for the retransmit after 1 s, and again after 3 s: a fast median with a tail at 1 s and 3 s. What fills it: %.1f connections/s opened here and %.1f/s accepted here (TcpActiveOpens, TcpPassiveOpens), each keeping its entry after it closes (%s sockets in TIME-WAIT; nf_conntrack_tcp_timeout_time_wait %s s). The limit, not the network or the server, drops the packets. Wrong if the count stays well below the limit while requests are slow.\t%s\n", ctc, ctm, (ctf ? "; the kernel log says table full, dropping packet " ctf " times" (0 <= cta ? ", the last " cta " s ago" : "") : ""), (cn[1, "ActiveOpens"] - cn[0, "ActiveOpens"]) / csecs, (cn[1, "PassiveOpens"] - cn[0, "PassiveOpens"]) / csecs, (("tw") in sc ? sc["tw"] : "?"), (("nf_conntrack_tcp_timeout_time_wait") in sc ? sc["nf_conntrack_tcp_timeout_time_wait"] : "?"), c_ct
        print "#V N\tplaybooks/network.md (connection tracking: the fix and its rollback)"; hit = 1; cts = 1
    } else if (ctm) printf "#V X\tfull connection-tracking table - %d of %d entries (%.0f%%)%s\n", ctc, ctm, 100 * ctc / ctm, (ctf ? "; table full in the kernel log " ctf " times, none in the last 10 minutes" : ", no table full line in the kernel log")
    # loss: judged from the host counters, which also cover short-lived connections
    lc = 0; for (i = 1; i <= nk; i++) lc += RTX[ok[i]]
    if (1 <= dto || (1 <= dr && 1 <= pct && 200 <= dout) || (1 <= dr && lonly) || 1 <= lc) {
        printf "#V S\tloss: the host retransmitted %d of %d segments in %d s (%.1f%%) with %d retransmit timeouts%s%s; each timeout stalls a call for at least the rto (200 ms or more), each fast retransmit for about one rtt. Wrong if the retransmits stop while calls stay slow.\t%s\n", dr, dout, csecs, pct, dto, (lc ? ", " lc " of them on the connections below" : ""), (cts ? ". A full connection-tracking table produces exactly this (the dropped first packets are sent again): settle the suspect above first" : (lonly ? ". The traffic runs on loopback, which never drops on its own: a qdisc (netem loss) or a firewall rule (a drop or reject, including one for connection-tracking state) drops the packets" : "")), (lonly ? c_lolo : c_loss)
        print "#V N\tplaybooks/network.md (find where packets drop: qdisc, interface, firewall rule, peer)"; hit = 1
    } else if (dr == 0 && dto == 0) printf "#V X\tloss and retransmit timeouts - the host retransmitted 0 of %d segments and had 0 timeouts in %d s (this window only: if the slow calls come and go, run the script again with SECONDS that span a slow moment)\n", dout, csecs
    else printf "#V U\tloss - the host retransmitted %d of %d segments (%.1f%%) with %d timeouts in %d s: too few to decide; run this script again\n", dr, dout, pct, dto, csecs
    if (!nk) { if (!hit) print "#V Z\tno established connection exchanged data both ways in 2 s (filter too narrow, idle now, or one connection per call) and the host counters show no loss."; exit }
    # Nagle meeting delayed ACK: a message split into small segments, plus a held segment, inflated srtt or delayed ACKs
    nn = 0; best = ""
    for (i = 1; i <= nk; i++) { k = ok[i]; if (!(SO[k] || SI[k])) continue
        if (HELD[k] || INF[k] || 0.5 * E[k] / secs <= da) { nn++; sc2 = 2 * SO[k] + HELD[k] + INF[k]; if (best == "" || bsc + 0 < sc2) { best = k; bsc = sc2 } } }
    maxseg = 0; for (i = 1; i <= nk; i++) { k = ok[i]; if (maxseg + 0 < DO[k] / E[k]) maxseg = DO[k] / E[k]; if (maxseg + 0 < DI[k] / E[k]) maxseg = DI[k] / E[k] }
    if (best != "") { k = best; ex = E[k]
        w = SO[k] ? "this side (" (pr[k] == "" ? "the local process" : pdesc(pr[k])) ") sends each message in " sprintf("%.1f", DO[k] / ex) " segments of about " sprintf("%.0f", BO[k] / DO[k]) " B" : "the peer sends each message in " sprintf("%.1f", DI[k] / ex) " segments of about " sprintf("%.0f", BI[k] / DI[k]) " B"
        wpid = ""; wk = SO[k] ? k : rp[k] ":" lp[k]
        if (SO[k] && match(pr[k], /pid=[0-9]+/)) wpid = substr(pr[k], RSTART + 4, RLENGTH - 4)
        if (!SO[k]) for (q in pr) { split(q, qq, " to "); if (port(qq[1]) == rp[k] && port(qq[2]) == lp[k] && match(pr[q], /pid=[0-9]+/)) wpid = substr(pr[q], RSTART + 4, RLENGTH - 4) }
        ev = ""; if (HELD[k]) ev = ev "; " (0  < ns[1, k] ? ns[1, k] : ns[0, k]) " B wait unsent (notsent) behind " (0  < un[1, k] ? un[1, k] : un[0, k]) " unacked segment: Nagle holds them"
        if (INF[k]) ev = ev "; srtt " sprintf("%.3f", rtt[1, k]) " ms against minrtt " sprintf("%.3f", minrtt[1, k]) " ms: ACKs come late"
        ev = ev "; this host sent " sprintf("%.1f", da) " delayed ACKs/s (ato " (ato[1, k] == "" ? "-" : ato[1, k]) " ms)"
        cmd = (wpid != "") ? sub_all(c_strace, "PID", pnum(wpid)) : sub_all(c_dump, "FILTER", (okv(rh[k]) && rp[k] ~ /^[0-9]+$/ && lp[k] ~ /^[0-9]+$/) ? qt "host " rh[k] " and port " rp[k] " and port " lp[k] qt : "ADDRESS")
        printf "#V S\tNagle meets delayed ACK on %s (%d of %d busy connections show it): %s (several small writes per message)%s. Nagle holds the second small write until the first is ACKed, and the receiver delays that ACK up to its delayed-ACK timer (about 40 ms), so each call waits for it. The writer of the split messages is the culprit. Wrong if the writer sets TCP_NODELAY or writes each message with one call.\t%s\n", skey(k), nn, nk, w, ev, cmd
        hit = 1
    } else if (maxseg  <= 1.2) printf "#V X\tNagle with delayed ACK - every message fits one segment (at most %.1f segments per exchange either way), so Nagle has nothing to hold\n", maxseg
    else printf "#V U\tNagle with delayed ACK - messages leave in up to %.1f segments per exchange, but no data is held, srtt is not inflated and delayed ACKs are few: not decided\n", maxseg
    # the path: the smallest round trip any call can have
    mr = ""; for (i = 1; i <= nk; i++) { k = ok[i]; if (mr == "" || minrtt[1, mr] + 0 < minrtt[1, k] + 0) mr = k }
    if (2 <= minrtt[1, mr]) { printf "#V S\tthe network path: every round trip on %s takes at least minrtt %.1f ms (srtt %.1f ms), a long path or an added delay (a netem qdisc). Wrong if ping to the peer shows a much smaller round trip.\t%s\n", skey(mr), minrtt[1, mr], rtt[1, mr], sub_all(c_rtt, "HOST", qv(rh[mr], "ADDRESS")); print "#V N\tplaybooks/network.md (round trip, qdisc, path)"; hit = 1 }
    else printf "#V X\tnetwork path delay - the largest minrtt of the busy connections is %.3f ms (%s)\n", minrtt[1, mr], skey(mr)
    q = ""; for (i = 1; i <= nk; i++) if (INF[ok[i]] && ok[i] != best) { q = ok[i]; break }
    if (q != "" && best == "") printf "#V U\tqueueing or late ACKs - srtt %.3f ms far above minrtt %.3f ms on %s, without a Nagle pattern: not decided here\n", rtt[1, q], minrtt[1, q], skey(q)
    for (k in keys) if (tm[1, k] == "persist") { printf "#V S\ta zero window on %s: the persist timer runs, so the receiver advertises no space and the sender waits. The slow reader is the receiving process. Wrong if the zero-window counters do not rise.\t%s\n", skey(k), sub_all(c_zero, "HOST", qv(rh[k], "ADDRESS")); hit = 1; break }
    if (!hit) { printf "#V N\tif these %d s held slow calls, the time per call is spent in the applications, not the network (slow calls that come in bursts: first run this script again with SECONDS that span one): run scripts/proc-check.sh PID on the side that answers (the server of %s) and read playbooks/threads-and-locks.md\n", csecs, skey(ok[1])
        print "#V Z\tthe connections exchange data, but no network check passed its threshold." }
}'
}
OUT=$(report)
case "$OUT" in *"#V "*) ;; *) echo "tcp-latency-check: the analysis failed (see the error above); nothing is concluded"; exit 1 ;; esac
printf '%s\n' "$OUT" | grep -v '^#V '
verdict "$(printf '%s\n' "$OUT" | sed -n 's/^#V //p')" "no established connection exchanged data both ways in 2 s (filter too narrow, or idle now); run it while the slow calls happen."
}
{ (main "$@"); echo "$TOK EXIT $?"; } | inert
