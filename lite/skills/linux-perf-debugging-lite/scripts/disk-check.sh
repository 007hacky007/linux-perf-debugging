#!/bin/sh
# disk-check.sh - which disk is busy or slow, who issues its I/O, and whether a limit or a mount option is behind it.
# Safety group 1: read-only (/proc, /sys, cgroup files, df), about SECONDS + 1 s (default 5 s).
# Usage: sh disk-check.sh [seconds]      (2 to 30)
# Two readings SECONDS apart of /proc/diskstats (iostat -x numbers), per-process /proc/PID/io (other users' need
# root), per-cgroup io.stat, io.max and io.pressure, dirty and writeback memory, loop devices, sync mounts, df,
# each disk's I/O scheduler and the I/O class (ionice -p, a read) of the five heaviest issuers.
# Ends with === verdict ===: SUSPECT (a lead to prove), CONFIRM (the check for it), EXCLUDED, NEXT.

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
SECS="${1:-5}"
case "$SECS" in ''|*[!0-9]*) echo "seconds must be a number" >&2; exit 2 ;; esac
[ "$SECS" -lt 2 ] && SECS=2
[ "$SECS" -gt 30 ] && SECS=30
P="${EVIDENCE_PROC:-/proc}"
SYS="${EVIDENCE_SYS:-/sys}"
CGR="${EVIDENCE_CGROUP:-/sys/fs/cgroup}"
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
# cgcat FILE: "path/FILE:line" for every cgroup down to 4 levels that has FILE.
cgcat() {
    f="$1"; set --
    for d in "$CGR"/*/ "$CGR"/*/*/ "$CGR"/*/*/*/ "$CGR"/*/*/*/*/; do [ -r "$d$f" ] && set -- "$@" "$d$f"; done
    [ $# -gt 0 ] && grep -H '' "$@" 2>/dev/null
}
# Per-process bytes: "I pid read_bytes write_bytes" (unreadable ones are missing).
procio() {
    grep -H -E '^(read|write)_bytes:' "$P"/[0-9]*/io 2>/dev/null | awk -v p="$P/" '
index($0, p) == 1 { s = substr($0, length(p) + 1); split(s, a, "/"); split(s, b, " ")
    if (index(s, "read_bytes")) r[a[1]] = b[2]; else w[a[1]] = b[2]; seen[a[1]] = 1 }
END { for (k in seen) print "I", k, r[k] + 0, w[k] + 0 }'
}
snap() {
    [ -r "$P/diskstats" ] && awk '{ print "K", $0 }' "$P/diskstats"
    [ -r "$P/vmstat" ] && grep -E '^(pswpin|pswpout|nr_dirtied|nr_written) ' "$P/vmstat" | awk '{ print "V", $1, $2 }'
    cgcat io.stat | awk '{ print "C", $0 }'
    procio
}

S0=$(snap)
sleep "$SECS"
S1=$(snap)
# Names of processes (comm from stat) and the number of processes, for the issuer list.
names() {
    grep -H '' "$P"/[0-9]*/stat 2>/dev/null | awk -v p="$P/" '
index($0, p) == 1 { s = substr($0, length(p) + 1); if (!match(s, /^[0-9]+\/stat:/)) next
    pid = substr(s, 1, RLENGTH - 6); line = substr(s, RLENGTH + 1); i = length(line)
    while (0 < i && substr(line, i, 1) != ")") i--
    if (i == 0) next
    split(substr(line, i + 2), f, " "); c = substr(line, index(line, "(") + 1, i - index(line, "(") - 1); gsub(/ /, "_", c)
    print "N", pid, f[1], f[2], c }'
}
# The I/O class of the five processes that moved the most data: "O pid class" (idle, none, best-effort, realtime).
# ionice -p only reads it. An idle-class process waits for every other request on mq-deadline and bfq.
ioclass() {
    command -v ionice >/dev/null 2>&1 || return 0
    { printf '%s\n' "$S0" | awk '$1 == "I" { print 0, $2, $3 + $4 }'; printf '%s\n' "$S1" | awk '$1 == "I" { print 1, $2, $3 + $4 }'; } \
        | awk '$1 == 0 { a[$2] = $3; next } ($2 in a) && 0 < $3 - a[$2] { print $3 - a[$2], $2 }' | sort -rn | head -n 5 \
        | while read -r _ pid; do
            case "$pid" in ''|*[!0-9]*) continue ;; esac
            c=$(ionice -p "$pid" 2>/dev/null | head -n 1)
            c="${c%%:*}"
            case "$c" in idle|none|best-effort|realtime) echo "O $pid $c" ;; esac
        done
}
extra() {
    for f in Dirty Writeback MemTotal; do awk -v k="$f:" '$1 == k { print "E", $1, $2 }' "$P/meminfo" 2>/dev/null; done
    for f in dirty_ratio dirty_background_ratio dirty_bytes dirty_background_bytes dirty_expire_centisecs; do
        [ -r "$P/sys/vm/$f" ] && echo "Y $f $(cat "$P/sys/vm/$f")"
    done
    awk '$1 == "procs_blocked" { print "B", $2 }' "$P/stat" 2>/dev/null
    cgcat io.max | awk '{ print "M", $0 }'
    cgcat io.pressure | awk '/^[^:]*:some/ { print "Q", $0 }'
    [ -r "$P/pressure/io" ] && awk '$1 == "some" { print "QH", $2 }' "$P/pressure/io"
    for d in "$SYS"/block/loop*; do
        [ -r "$d/loop/backing_file" ] && echo "L ${d##*/} $(cat "$d/loop/backing_file")"
    done
    for d in "$SYS"/block/dm-*; do [ -r "$d/dm/name" ] && echo "D ${d##*/} $(cat "$d/dm/name")"; done
    for d in "$SYS"/block/*; do
        [ -r "$d/queue/rotational" ] && echo "R ${d##*/} $(cat "$d/queue/rotational")"
        [ -r "$d/queue/scheduler" ] && echo "H ${d##*/} $(head -n 1 "$d/queue/scheduler")"
        for x in "$d"/slaves/*; do [ -e "$x" ] && echo "W ${d##*/} ${x##*/}"; done
    done
    grep -q '^flags.* hypervisor' "$P/cpuinfo" 2>/dev/null && echo "VM 1"
    ioclass
    [ -r "$P/mounts" ] && awk '$1 ~ /^\// { print "T", $1, $2, $4 }' "$P/mounts"
    df -P 2>/dev/null | awk 'NR == 1 { next } $1 ~ /^\// { sub(/%/, "", $5); print "F", $6, $5, $3 }'
    # Deleted files still held open (their space returns only at close): "DL pid fd bytes path", at most 200.
    n=0
    for l in "$P"/[0-9]*/fd/*; do
        t=$(readlink "$l" 2>/dev/null) || continue
        case "$t" in /*" (deleted)") ;; *) continue ;; esac
        sz=$(stat -L -c %s "$l" 2>/dev/null) || continue
        f="${l%/fd/*}"; echo "DL ${f##*/} ${l##*/} $sz ${t% (deleted)}"
        n=$((n + 1)); [ "$n" -ge 200 ] && break
    done
}
report() {
    { printf '%s\n' "$S0" | sed 's/^/0 /'; printf '%s\n' "$S1" | sed 's/^/1 /'; names; extra; } | awk -v secs="$SECS" -v cgr="$CGR/" -v uid="$(id -u 2>/dev/null)" -v c_proc="sudo pidstat -d 1 5 | grep -E 'Average|kB_rd'" -v c_slow="sudo dmesg -T | grep -iE 'error|reset|timeout' | tail -n 20" -v qt="'" -v okre='^[A-Za-z0-9._@:/+=-]+$' '
function okv(v) { return v != "" && v ~ okre && v !~ /^-/ && !index("/" v "/", "/../") }
function qv(v, ph) { return okv(v) ? qt v qt : ph }
function pnum(v) { return (v ~ /^[0-9]+$/) ? v : "PID" }
function sname(v, ph) { return okv(v) ? v : ph }
function whole(d) { return d !~ /[0-9]$/ || d ~ /^nvme[0-9]+n[0-9]+$/ || d ~ /^mmcblk[0-9]+$/ }
function rel(path,   r) { r = path; if (index(r, cgr) == 1) r = substr(r, length(cgr)); return r }
function parent(d,   x) { x = d; if (x ~ /^nvme[0-9]+n[0-9]+p[0-9]+$/ || x ~ /^mmcblk[0-9]+p[0-9]+$/) sub(/p[0-9]+$/, "", x); else if (x ~ /^[a-z]+[0-9]+$/ && x !~ /^loop/ && x !~ /^md/ && x !~ /^dm-/ && x !~ /^nvme/ && x !~ /^mmcblk/) sub(/[0-9]+$/, "", x); return x }
function mb(b) { return b / 1000000 }
function dash(x) { return x == "" ? "-" : x }
($1 == "0" || $1 == "1") && $2 == "K" {
    t = $1; d = $5; mm = $3 ":" $4; dev[mm] = d
    for (i = 6; i <= 16; i++) k[t, d, i] = $i
    if (t == "1") seenk[d] = 1
    next
}
($1 == "0" || $1 == "1") && $2 == "V" { v[$1, $3] = $4; next }
($1 == "0" || $1 == "1") && $2 == "I" { io[$1, $3, "r"] = $4; io[$1, $3, "w"] = $5; if ($1 == "1") pio[$3] = 1; next }
($1 == "0" || $1 == "1") && $2 == "C" {
    line = substr($0, 5); i = index(line, "/io.stat:"); if (!i) next
    g = rel(substr(line, 1, i - 1)); rest = substr(line, i + 9); split(rest, a, " ")
    cg[g] = 1; for (j = 2; j in a; j++) { split(a[j], kv, "="); cs[$1, g, a[1], kv[1]] = kv[2] }
    cdev[g, a[1]] = 1
    next
}
$1 == "N" { nm[$2] = $5; st[$2] = $3; np++; next }
$1 == "E" { mem[$2] = $3; next }
$1 == "Y" { vm[$2] = $3; next }
$1 == "B" { blocked = $2; next }
$1 == "M" { line = substr($0, 3); i = index(line, "/io.max:"); if (!i) next; g = rel(substr(line, 1, i - 1)); split(substr(line, i + 8), a, " ")
    for (j = 2; j in a; j++) { split(a[j], kv, "="); if (kv[2] != "max") { lim[g, a[1], kv[1]] = kv[2]; limtxt[g] = limtxt[g] " " a[1] " " a[j]; haslim = 1 } } next }
$1 == "Q" { line = substr($0, 3); i = index(line, "/io.pressure:"); if (!i) next; g = rel(substr(line, 1, i - 1)); split(substr(line, i + 13), a, " "); split(a[2], kv, "="); qp[g] = kv[2]; next }
$1 == "QH" { split($2, kv, "="); hostpsi = kv[2]; next }
$1 == "L" { back[$2] = $3; next }
$1 == "D" { dmname[$2] = $3; byname["/dev/mapper/" $3] = $2; next }
$1 == "R" { rot[$2] = $3; next }
$1 == "H" { if (match($0, /\[[a-z0-9-]+\]/)) sch[$2] = substr($0, RSTART + 1, RLENGTH - 2); next }
$1 == "O" { oc[$2] = $3; noc++; next }
$1 == "VM" { isvm = 1; next }
$1 == "W" { slv[$2, $3] = 1; next }
$1 == "T" { mo = "," $4 ","; if (index(mo, ",sync,") || index(mo, ",dirsync,")) { src = $2; sub(/^\/dev\//, "", src); if ($2 in byname) src = byname[$2]; nsync++; syncm[nsync] = $3; syncd[nsync] = parent(src); synco[nsync] = (index(mo, ",dirsync,") ? "dirsync" : "sync") } next }
$1 == "F" { if (fu == "" || fu + 0 < $3 + 0) { fu = $3; fm = $2; fuk = $4 } next }
$1 == "DL" { p = substr($0, length($1 " " $2 " " $3 " " $4 " ") + 1); ndl++; dlp[ndl] = $2; dlf[ndl] = $3; dls[ndl] = $4; dln[ndl] = p; next }
END {
    print "=== devices over " secs " s (from /proc/diskstats, like iostat -x) ==="
    nd = 0
    for (d in seenk) {
        if (d ~ /^z?ram/) continue
        if (!(whole(d) || d ~ /^dm-/ || d ~ /^md/ || d ~ /^loop/)) continue
        dr = k[1, d, 6] - k[0, d, 6]; dw = k[1, d, 10] - k[0, d, 10]
        rs = (k[1, d, 8] - k[0, d, 8]) * 512; ws = (k[1, d, 12] - k[0, d, 12]) * 512
        util = 100 * (k[1, d, 15] - k[0, d, 15]) / (secs * 1000); if (100 < util) util = 100
        if (dr + dw == 0 && util == 0) continue
        ra = dr ? (k[1, d, 9] - k[0, d, 9]) / dr : 0; wa = dw ? (k[1, d, 13] - k[0, d, 13]) / dw : 0
        q = (k[1, d, 16] - k[0, d, 16]) / (secs * 1000)
        U[d] = util; RA[d] = ra; WA[d] = wa; Q[d] = q; RB[d] = rs / secs; WB[d] = ws / secs; RPS[d] = dr / secs; WPS[d] = dw / secs
        nd++; o[nd] = d
    }
    for (i = 1; i <= nd; i++) for (j = i + 1; j <= nd; j++) if (U[o[i]] + 0 < U[o[j]] + 0) { x = o[i]; o[i] = o[j]; o[j] = x }
    for (i = 1; i <= nd && i <= 8; i++) {
        d = o[i]; nmx = (d in dmname) ? d " (" dmname[d] ")" : d
        printf "%s: util %.0f%%, r/s %.1f, w/s %.1f, read %.2f MB/s, write %.2f MB/s, r_await %.1f ms, w_await %.1f ms, queue (aqu-sz) %.1f%s\n", nmx, U[d], RPS[d], WPS[d], mb(RB[d]), mb(WB[d]), RA[d], WA[d], Q[d], (rot[d] == "1" ? (isvm ? ", rotational flag set (in a VM it says nothing about the real disk)" : ", rotational") : "")
    }
    if (!nd) print "no device did any I/O in the " secs " s"
    # the busiest real disk (not dm, md or loop, which sit on top of one)
    bd = ""; for (d in U) if (whole(d) && d !~ /^loop/ && (bd == "" || U[bd] + 0 < U[d] + 0 || (U[bd] == U[d] && RB[bd] + WB[bd] + 0 < RB[d] + WB[d]))) bd = d
    tot = 0; for (d in U) if (whole(d) && d !~ /^loop/) tot += RB[d] + WB[d]

    print "\n=== who issues the I/O ==="
    for (p in pio) { r = (io[1, p, "r"] - io[0, p, "r"]) / secs; w = (io[1, p, "w"] - io[0, p, "w"]) / secs; if (0 < r + w) { PB[p] = r + w; PS[p] = r + w; PR[p] = r; PW[p] = w }; nread++ }
    printf "processes (from /proc/PID/io, read + write):"
    for (n = 0; n < 5; n++) { b = ""; for (p in PB) if (b == "" || PB[b] + 0 < PB[p] + 0) b = p; if (b == "") break
        printf "%s %s (%s, state %s) %.2f MB/s", (n ? "," : ""), nm[b], b, st[b], mb(PB[b]); if (!n) { tp = b; tpb = PB[b] }; delete PB[b] }
    if (tp == "") printf " none moved data that this user can read"
    print ""
    if (nread + 0 < np + 0 && uid == 0) printf "(%d of %d processes started or exited during the sample: no I/O counters for them)\n", np - nread, np
    else if (nread + 0 < np + 0) printf "needs sudo: the I/O counters of %d of %d processes are unreadable without root\n", np - nread, np
    # leaf cgroups only (a parent repeats its children)
    for (g in cg) for (h in cg) if (h != g && index(h, g "/") == 1) notleaf[g] = 1
    for (g in cg) if (!(g in notleaf)) for (key in cdev) { split(key, kk, SUBSEP); if (kk[1] != g) continue; mm = kk[2]
        b = (cs[1, g, mm, "rbytes"] - cs[0, g, mm, "rbytes"] + cs[1, g, mm, "wbytes"] - cs[0, g, mm, "wbytes"]) / secs
        if (0 < b) { GB[g] += b; GD[g] = GD[g] " " dev[mm]; if (dev[mm] == bd) GBD[g] += b } }
    printf "cgroups (io.stat, read + write):"
    n = 0; for (n = 0; n < 5; n++) { b = ""; for (g in GB) if (b == "" || GB[b] + 0 < GB[g] + 0) b = g; if (b == "") break
        printf "%s %s %.2f MB/s on%s", (n ? "," : ""), b, mb(GB[b]), GD[b]; if (!n) { tg = b; tgb = GBD[b] + 0 }; delete GB[b] }
    if (tg == "") printf " none (no io.stat moved; the io controller may be off)"
    print ""
    if (noc) { printf "I/O class (ionice -p):"; oq = 0
        for (oi = 0; oi < 5; oi++) { b = ""; for (p in oc) if (!(p in osh) && (b == "" || PS[b] + 0 < PS[p] + 0)) b = p; if (b == "") break; osh[b] = 1
            printf "%s %s (%s) %s", (oq++ ? "," : ""), nm[b], b, oc[b]
            if (oc[b] == "idle") { if (idl == "" || PS[idl] + 0 < PS[b] + 0) idl = b } else if (oth == "" || PS[oth] + 0 < PS[b] + 0) oth = b }
        printf "; scheduler of %s: %s\n", (bd == "" ? "-" : bd), (bd != "" && (bd in sch) ? sch[bd] : "unknown") }
    nl = 0; for (d in back) if (d in U) { printf "loop device %s (backing file %s): read %.2f MB/s, write %.2f MB/s\n", d, back[d], mb(RB[d]), mb(WB[d]); if (lb == "" || LB + 0 < RB[d] + WB[d]) { lb = d; LB = RB[d] + WB[d] } }

    print "\n=== dirty memory, limits and mounts ==="
    printf "dirty %d MB, writeback %d MB; dirtied %.0f, written %.0f pages/s; vm.dirty_ratio %s, dirty_background_ratio %s, dirty_bytes %s\n", mem["Dirty:"] / 1024, mem["Writeback:"] / 1024, (v[1, "nr_dirtied"] - v[0, "nr_dirtied"]) / secs, (v[1, "nr_written"] - v[0, "nr_written"]) / secs, dash(vm["dirty_ratio"]), dash(vm["dirty_background_ratio"]), dash(vm["dirty_bytes"])
    si = (v[1, "pswpin"] - v[0, "pswpin"]) / secs; so = (v[1, "pswpout"] - v[0, "pswpout"]) / secs
    printf "swap in %.1f, out %.1f pages/s; blocked tasks (procs_blocked) %d; host io pressure some avg10 %s\n", si, so, blocked, (hostpsi == "" ? "-" : hostpsi)
    for (g in limtxt) if (nlt++  < 6) printf "io.max %s:%s (io.pressure some avg10 %s)\n", g, limtxt[g], (g in qp ? qp[g] : "-")
    if (!haslim) print "io.max: no cgroup sets a limit"
    for (i = 1; i <= nsync; i++) printf "mount %s on %s uses %s: every write waits for the device\n", syncm[i], syncd[i], synco[i]
    if (!nsync) print "sync or dirsync mounts: none"
    if (fm != "") printf "fullest mount (df): %s at %s%%\n", sname(fm, "MOUNTPOINT"), sname(fu, "VALUE")

    # verdict lines, tagged for the shell
    slow = (rot[bd] == "1") ? 50 : 20
    if (bd != "") { bu = U[bd]; ba = (RA[bd] < WA[bd]) ? WA[bd] : RA[bd]; bq = Q[bd] }
    who = ""
    if (tp != "" && tot && 0.5 <= tpb / tot) who = sname(nm[tp], "COMM") " (PID " pnum(tp) ") issues " sprintf("%.1f", mb(tpb)) " of " sprintf("%.1f", mb(tot)) " MB/s"
    else if (tg != "" && tot && 0.5 <= tgb / tot) who = "cgroup " sname(tg, "CGROUP") " issues " sprintf("%.1f", mb(tgb)) " of " sprintf("%.1f", mb(tot)) " MB/s on " sname(bd, "DEVICE")
    else if (lb != "" && tot && 0.5 <= LB / tot) who = "loop device " sname(lb, "DEVICE") " (backing file " sname(back[lb], "FILEPATH") ") carries " sprintf("%.1f", mb(LB)) " of " sprintf("%.1f", mb(tot)) " MB/s: the issuer is whoever writes into files on " sname(lb, "DEVICE")
    # io.max: a cgroup moving at 80% or more of its limit
    for (key in lim) { split(key, kk, SUBSEP); g = kk[1]; mm = kk[2]; kind = kk[3]; l = lim[key] + 0; if (!l) continue
        if (kind == "rbps") r = cs[1, g, mm, "rbytes"] - cs[0, g, mm, "rbytes"]; else if (kind == "wbps") r = cs[1, g, mm, "wbytes"] - cs[0, g, mm, "wbytes"]
        else if (kind == "riops") r = cs[1, g, mm, "rios"] - cs[0, g, mm, "rios"]; else if (kind == "wiops") r = cs[1, g, mm, "wios"] - cs[0, g, mm, "wios"]; else continue
        r = r / secs
        if (0.8 * l <= r) { thr++; hl[g] = 1; if (wg == "" || WR[wg] + 0 < r / l) { wg = g; WR[g] = r / l; WK = kind; WV = r; WL = l; WM = mm } }
        else { nlow++; if (lowr == "" || lowr + 0 < r / l) { lowr = r / l; lowlim = sprintf(" %s %s %.0f/s of %d (%.0f%%)", sname(g, "CGROUP"), kind, r, l, 100 * r / l) } }
    }
    if (wg != "") { g = wg; kind = WK; r = WV; l = WL; mm = WM; nmore = 0; for (h in hl) if (h != g) nmore++
        printf "#V S\tcgroup %s is held at its io.max: %s %.0f/s against the limit %s=%d on %s (%.0f%%), io.pressure some avg10 %s. The limit, not the disk, sets the rate (the disk is at %.0f%% util). Wrong if the rate stays well below the limit while the app is slow.%s\tcat %s/io.max %s/io.stat; sleep 5; cat %s/io.stat\n", sname(g, "CGROUP"), kind, r, kind, l, sname(dev[mm], "DEVICE"), 100 * r / l, (g in qp ? qp[g] : "-"), U[dev[mm]], (nmore ? " " nmore " more cgroups run at their io.max too." : ""), qv(cgr substr(g, 2), "CGROUP"), qv(cgr substr(g, 2), "CGROUP"), qv(cgr substr(g, 2), "CGROUP")
    }
    # a process in the idle I/O class beside another issuer, on a scheduler that honours I/O classes
    if (idl != "" && oth != "" && bd != "" && (sch[bd] == "mq-deadline" || sch[bd] == "bfq")) {
        idle_s = 1
        printf "#V S\t%s (PID %s) runs in the idle I/O class, beside %s (PID %s, class %s) that issues %.1f MB/s. %s uses the %s scheduler, which honours I/O classes: an idle-class request is dispatched only while no other request is queued%s. So its %.2f MB/s of I/O waits for gaps in the other I/O, however fast the disk is. If %s is the slow service, its I/O class is the cause and the busy neighbour only the trigger: the same neighbour delays a best-effort process by a few ms at most. Wrong if it is a batch job that is meant to yield, or its I/O goes to another disk.\tionice -p %s; ionice -p %s; cat %s; ps -o pid,ni,cls,unit,comm -p %s,%s\n", sname(nm[idl], "COMM"), pnum(idl), sname(nm[oth], "COMM"), pnum(oth), oc[oth], mb(PS[oth]), sname(bd, "DEVICE"), sch[bd], (sch[bd] == "mq-deadline" ? " (or after prio_aging_expire, 10 s by default)" : ""), mb(PS[idl]), sname(nm[idl], "COMM"), pnum(idl), pnum(oth), qv("/sys/block/" bd "/queue/scheduler", "DEVICE"), pnum(idl), pnum(oth)
    } else if (noc && idl == "") printf "#V X\tidle I/O class - none of the %d heaviest issuers runs in the idle class (ionice -p)\n", noc
    else if (noc && idl != "") printf "#V U\tidle I/O class - %s (PID %s) runs in the idle I/O class, but %s: not decided here\n", sname(nm[idl], "COMM"), pnum(idl), (oth == "" ? "no other process issued I/O in the sample" : "the scheduler of " sname(bd, "DEVICE") " is " (bd != "" && (bd in sch) ? sch[bd] : "unknown") " (classes act on mq-deadline and bfq)")
    # every device, stacked layers included: await per device, and a layer slower than the devices below it
    for (d in U) { n = RPS[d] + WPS[d]; AW[d] = n ? (RA[d] * RPS[d] + WA[d] * WPS[d]) / n : 0 }
    lay = ""; for (d in U) { if (RPS[d] + WPS[d]  < 5 || AW[d]  < 20) continue
        below = ""; bmax = -1; for (key in slv) { split(key, kk, SUBSEP); if (kk[1] != d) continue; x = kk[2]; below = below (below == "" ? "" : ", ") sname(x, "DEVICE"); if (bmax  < AW[x] + 0) bmax = AW[x] + 0 }
        if (below == "" && (d ~ /^dm-/ || d ~ /^md/)) { bmax = -1; for (x in U) if (whole(x) && x !~ /^loop/ && bmax  < AW[x] + 0) bmax = AW[x] + 0; below = "the disks" }
        if (below != "" && 0 <= bmax && 3 * bmax + 5 <= AW[d] && (lay == "" || AW[lay] + 0 < AW[d])) { lay = d; layb = below; laym = bmax } }
    ba = 0; bad = ""; mu = 0; mud = ""; for (d in U) { if (1 <= RPS[d] + WPS[d] && ba + 0 < AW[d]) { ba = AW[d]; bad = d }; if (mu + 0 < U[d]) { mu = U[d]; mud = d } }
    if (lay != "") {
        nmx = (lay in dmname) ? sname(lay, "DEVICE") " (" sname(dmname[lay], "DEVICE") ")" : sname(lay, "DEVICE")
        printf "#V S\tdelay added in the layer %s: await %.1f ms (util %.0f%%, %.1f I/Os per s) while %s below it answer in %.1f ms or less. The time is spent inside that layer, not on the disk: its device-mapper target (delay, throttle, snapshot, mirror, crypt) or md personality. Wrong if dmsetup table shows a plain linear target and the disks below are busy.\t%s\n", nmx, AW[lay], U[lay], RPS[lay] + WPS[lay], layb, laym, (lay ~ /^md/ ? "cat /proc/mdstat; sudo mdadm --detail " qv("/dev/" lay, "DEVICE") : "sudo dmsetup table; sudo dmsetup status")
        laid = 1
    }
    if (!laid && bd != "" && 80 <= bu) {
        kind = (2 <= bq) ? "saturated: util " sprintf("%.0f", bu) "% with " sprintf("%.1f", bq) " requests queued on average" : "busy: util " sprintf("%.0f", bu) "% (queue " sprintf("%.1f", bq) ")"
        printf "#V S\t%s is %s, await up to %.1f ms. %s Wrong if the app does not wait on this disk (its threads are not in D state or io_schedule).\t%s\n", sname(bd, "DEVICE"), kind, ba, (who != "" ? "The load comes from: " who "." : "No readable process or cgroup accounts for half of it: run CONFIRM to name the issuer (kernel threads such as jbd2, kworker flush or loop count too)."), c_proc
    } else if (!laid && bad != "" && ((rot[bad] == "1" && whole(bad)) ? 50 : 20) <= ba && 5 <= RPS[bad] + WPS[bad] && Q[bad]  < 2) {
        printf "#V S\t%s itself is slow: await %.1f ms with only %.1f requests queued and util %.0f%%, so the time is in the device or below it (cloud volume limit, a failing disk, a slow layer), not in a long queue. Wrong if the kernel log shows nothing and the await falls without a load change.\t%s; cat %s\n", sname(bad, "DEVICE"), ba, Q[bad], U[bad], c_slow, qv("/sys/block/" bad "/queue/scheduler", "DEVICE")
    } else if (!laid && mu  < 50 && ba  < 20) {
        printf "#V X\tbusy or slow disk - every device, dm, md and loop included, stays below 50%% util and 20 ms await: busiest %s util %.0f%%, highest await %.1f ms%s over %d s\n", (mud == "" ? "-" : sname(mud, "DEVICE")), mu, ba, (bad == "" ? "" : " on " sname(bad, "DEVICE")), secs
    } else if (!laid) {
        printf "#V U\tbusy or slow disk - %s util %.0f%%, highest await %.1f ms%s: between the thresholds, so not decided here\n", sname(mud, "DEVICE"), mu, ba, (bad == "" ? "" : " on " sname(bad, "DEVICE"))
    }
    if (bd == "" && mud == "") print "#V X\tbusy or slow disk - no device did any I/O over " secs " s"
    for (i = 1; i <= nsync; i++) if ((syncd[i] in U) && (1 <= WPS[syncd[i]] || syncd[i] == bd && 50 <= bu))
        printf "#V S\tmount %s is mounted %s: each write to it waits for the device; %s does %.1f writes/s, w_await %.1f ms. Wrong if the busy writer writes to another mount.\t%s\n", sname(syncm[i], "MOUNTPOINT"), sname(synco[i], "VALUE"), sname(syncd[i], "DEVICE"), WPS[syncd[i]], WA[syncd[i]], (okv(syncm[i]) ? "grep -F " qt " " syncm[i] " " qt " /proc/mounts" : "grep -F MOUNTPOINT /proc/mounts")
    for (i = 1; i <= nsync; i++) if ((syncd[i] in U) && (1 <= WPS[syncd[i]] || syncd[i] == bd && 50 <= bu)) { printf "#V N\trule out that the writer syncs on its own (fsync or fdatasync after each write gives the same waits on any mount); count its sync calls for 10 s: sudo timeout 10 strace -c -f -e trace=fsync,fdatasync,sync_file_range,msync,sync,syncfs -p %s (%s)\n", pnum(tp), (tp == "" ? "PID: the process that writes to that mount" : sname(nm[tp], "COMM") ", the busiest I/O process; use the PID that writes to that mount if that is another"); break }
    if (!nsync) print "#V X\tsync mount - no mount uses sync or dirsync"
    if (!haslim) print "#V X\tio.max throttle - no cgroup sets io.max"
    else if (!thr) printf "#V X\tio.max throttle - all %d io.max limits run below 80%%; the closest:%s\n", nlow, lowlim
    if (si + so == 0) print "#V X\tswapping - swap in 0, out 0 pages/s"
    else if (bd != "" && 50 <= bu) printf "#V N\tscripts/mem-check.sh (swap in %.1f, out %.1f pages/s while %s is busy: memory, not storage)\n", si, so, sname(bd, "DEVICE")
    if (fm != "" && fu + 0 < 90) printf "#V X\tfull disk space - the fullest mount, %s, is %s%% used\n", sname(fm, "MOUNTPOINT"), sname(fu, "VALUE")
    else if (fm != "") { dlpre = (fm == "/") ? "/" : fm "/"; dltot = 0; dlheld = ""; dlk = 0
        for (i = 1; i <= ndl; i++) if (index(dln[i], dlpre) == 1 || fm == "/") { dltot += dls[i]; if (dlk++  < 3) { dlheld = dlheld (dlheld == "" ? "" : "; ") sprintf("%s (PID %s) fd %s: %s, %.0f MB", (dlp[i] in nm ? sname(nm[dlp[i]], "COMM") : "?"), pnum(dlp[i]), sname(dlf[i], "VALUE"), sname(dln[i], "FILEPATH"), mb(dls[i])); if (dlk == 1) { dlfp = dlp[i]; dlff = dlf[i] } } }
        if (fuk + 0 && 0.05 * fuk * 1024 <= dltot) printf "#V S\tmount %s is %s%% full, and deleted files still held open use %.0f MB of it (%.0f%% of the used space): %s. Their space returns only when the process closes them: restart it, or make it reopen its log after rotation. Writes to the mount fail (ENOSPC) or slow down meanwhile. Note: stat or ls -l on /proc/PID/fd/N shows the link itself (64 bytes); stat -L shows the file. Wrong if df stays as full after that process exits.\tsudo stat -L -c %s /proc/%s/fd/%s; df -h %s; sudo du -xsh %s\n", sname(fm, "MOUNTPOINT"), sname(fu, "VALUE"), mb(dltot), 100 * dltot / (fuk * 1024), dlheld, qt "%s bytes" qt, pnum(dlfp), (dlff ~ /^[0-9]+$/ ? dlff : "FD"), qv(fm, "MOUNTPOINT"), qv(fm, "MOUNTPOINT")
        else printf "#V N\tmount %s is %s%% full: writes to it fail (ENOSPC) or slow down near full. If df shows more used than du -x finds, deleted files still held open use the difference (%s): df -h %s; sudo du -xsh %s; sudo find /proc/[0-9]*/fd -lname %s (then readlink and stat -L, not stat, on each)\n", sname(fm, "MOUNTPOINT"), sname(fu, "VALUE"), (ndl ? sprintf("%d deleted open files seen, none large on this mount", ndl) : (uid == 0 ? "none seen" : "unreadable without root")), qv(fm, "MOUNTPOINT"), qv(fm, "MOUNTPOINT"), qt "*(deleted)" qt }
    if (mu  < 50 && ba  < 20 && !laid && 1 <= blocked) print "#V N\tscripts/blocked-check.sh (" blocked " tasks blocked while the disks are not busy)"
}'
}
OUT=$(report)
case "$OUT" in *"#V "*) ;; *) echo "disk-check: the analysis failed (see the error above); nothing is concluded"; exit 1 ;; esac
printf '%s\n' "$OUT" | grep -v '^#V '
verdict "$(printf '%s\n' "$OUT" | sed -n 's/^#V //p')" "no disk is busy or slow and no I/O limit binds over $SECS s; the slowness is not storage."
}
{ (main "$@"); echo "$TOK EXIT $?"; } | inert
