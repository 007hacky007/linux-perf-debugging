#!/bin/sh
# mem-check.sh - is memory short, for the host or one cgroup, who holds or grows it, and were processes OOM-killed.
# Safety group 1: read-only (/proc, cgroup files, dmesg or journalctl), about SECONDS + 1 s (default 5 s).
# Usage: sh mem-check.sh [seconds]      (2 to 30)
# Two readings SECONDS apart of meminfo, vmstat (swap, reclaim, major faults, OOM kills), every process's RSS and
# swap, every cgroup's memory.current, memory.max, memory.high and memory.events, and PSI memory.
# Low "free" with plenty "available" is the page cache working, not a shortage.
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
SECS="${1:-5}"
case "$SECS" in ''|*[!0-9]*) echo "seconds must be a number" >&2; exit 2 ;; esac
[ "$SECS" -lt 2 ] && SECS=2
[ "$SECS" -gt 30 ] && SECS=30
P="${EVIDENCE_PROC:-/proc}"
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
cgcat() {
    f="$1"; set --
    for d in "$CGR"/*/ "$CGR"/*/*/ "$CGR"/*/*/*/ "$CGR"/*/*/*/*/; do [ -r "$d$f" ] && set -- "$@" "$d$f"; done
    [ $# -gt 0 ] && grep -H '' "$@" 2>/dev/null
}
# Every process: "N pid majflt comm" from stat and "R pid kind kB" for VmRSS and VmSwap.
procmem() {
    grep -H '' "$P"/[0-9]*/stat 2>/dev/null | awk -v p="$P/" '
index($0, p) == 1 { s = substr($0, length(p) + 1); if (!match(s, /^[0-9]+\/stat:/)) next
    pid = substr(s, 1, RLENGTH - 6); line = substr(s, RLENGTH + 1); i = length(line)
    while (0 < i && substr(line, i, 1) != ")") i--
    if (i == 0 || split(substr(line, i + 2), f, " ") < 20) next
    c = substr(line, index(line, "(") + 1, i - index(line, "(") - 1); gsub(/ /, "_", c); print "N", pid, f[10], c }'
    grep -H -E '^(VmRSS|VmSwap):' "$P"/[0-9]*/status 2>/dev/null | awk -v p="$P/" '
index($0, p) == 1 { s = substr($0, length(p) + 1); split(s, a, "/"); k = (index(s, "VmRSS") ? "rss" : "swap"); print "R", a[1], k, $2 }'
}
snap() {
    [ -r "$P/meminfo" ] && awk '{ print "M", $1, $2 }' "$P/meminfo"
    [ -r "$P/vmstat" ] && grep -E '^(pswpin|pswpout|pgmajfault|pgscan_|pgsteal_|allocstall|oom_kill|workingset_refault)' "$P/vmstat" | awk '{ print "V", $1, $2 }'
    procmem
    cgcat memory.events | awk '{ print "E", $0 }'
    cgcat memory.current | awk '{ print "C", $0 }'
}
S0=$(snap)
sleep "$SECS"
S1=$(snap)
extra() {
    cgcat memory.max | awk '{ print "X", $0 }'
    cgcat memory.high | awk '{ print "H", $0 }'
    cgcat memory.pressure | awk '/^[^:]*:some/ { print "Q", $0 }'
    [ -r "$P/pressure/memory" ] && awk '{ split($2, a, "="); print "QH", $1, a[2] }' "$P/pressure/memory"
    grep -H '^0::' "$P"/[0-9]*/cgroup 2>/dev/null | awk -v p="$P/" 'index($0, p) == 1 { s = substr($0, length(p) + 1); split(s, a, "/"); i = index(s, ":0::"); print "U", a[1], substr(s, i + 4) }'
}
# Kernel log lines about OOM kills (dmesg may need root; journalctl -k is the fallback).
KLOG=""
KSRC=""
if KLOG=$(dmesg 2>/dev/null); then KSRC=dmesg
elif KLOG=$(journalctl -k -n 2000 --no-pager -q 2>/dev/null) && [ -n "$KLOG" ]; then KSRC=journalctl
elif [ "$(id -u 2>/dev/null)" = 0 ]; then KSRC=empty
fi
OOMLINES=$(printf '%s\n' "$KLOG" | grep -iE 'out of memory|killed process|oom-kill|invoked oom-killer' | tail -n 4 | cut -c 1-170)

report() {
    { printf '%s\n' "$S0" | sed 's/^/0 /'; printf '%s\n' "$S1" | sed 's/^/1 /'; extra; } | awk -v secs="$SECS" -v cgr="$CGR/" \
        -v c_host="vmstat -w 1 5; ps -eo pid,rss,vsz,comm --sort=-rss | head -n 8" \
        -v c_kmem="grep -E '^(MemTotal|MemAvailable|AnonPages|Shmem|SUnreclaim|PageTables|HugePages_|Hugepagesize|Hugetlb)' /proc/meminfo; cat /proc/sys/vm/nr_hugepages; df -h -t tmpfs" \
        -v c_grow="for i in 1 2 3 4 5; do grep VmRSS /proc/PID/status; sleep 2; done" \
        -v c_oom="sudo dmesg -T | grep -iE -A 3 'out of memory' | tail -n 30" -v qt="'" -v okre='^[A-Za-z0-9._@:/+=-]+$' '
function okv(v) { return v != "" && v ~ okre && v !~ /^-/ && !index("/" v "/", "/../") }
function qv(v, ph) { return okv(v) ? qt v qt : ph }
function pnum(v) { return (v ~ /^[0-9]+$/) ? v : "PID" }
function sname(v, ph) { return okv(v) ? v : ph }
function rel(path,   r) { r = path; if (index(r, cgr) == 1) r = substr(r, length(cgr)); return r }
function mbk(k) { return sprintf("%.0f", k / 1024) }
function mbb(b) { return sprintf("%.0f", b / 1048576) }
function pname(p) { return (p in nm) ? sname(nm[p], "COMM") : "pid " pnum(p) }
function unit(p,   u) { u = ucg[p]; sub(/.*[\/]/, "", u); return u }
function pwho(p) { if (!(p in nm)) return "a process that exited (PID " pnum(p); return sname(nm[p], "COMM") " (PID " pnum(p) (unit(p) == "" ? "" : ", " sname(unit(p), "UNIT")) }
function cgsplit(line,   i, j, k) {
    k = 0; i = 0; while (j = index(substr(line, k + 1), "/memory.")) { k += j; i = k }
    if (!i) { CG = ""; return "" }
    j = index(substr(line, i), ":"); CG = rel(substr(line, 1, i - 1)); if (CG == "") CG = "/"
    return substr(line, i + j)
}
($1 == "0" || $1 == "1") && $2 == "M" { m[$1, $3] = $4; next }
($1 == "0" || $1 == "1") && $2 == "V" { k = $3; if (k ~ /^pgscan_kswapd/) k = "scank"; else if (k ~ /^pgscan_direct/) k = "scand"; else if (k ~ /^allocstall/) k = "stall"; else if (k ~ /^workingset_refault/) k = "refault"; else if (k ~ /^pgsteal/) k = "steal"
    v[$1, k] += $4; next }
($1 == "0" || $1 == "1") && $2 == "N" { mf[$1, $3] = $4; if ($1 == "1") nm[$3] = $5; next }
($1 == "0" || $1 == "1") && $2 == "R" { pm[$1, $3, $4] = $5; if ($1 == "1" && $4 == "rss") rssp[$3] = 1; next }
($1 == "0" || $1 == "1") && $2 == "E" { val = cgsplit(substr($0, 5)); split(val, a, " "); ev[$1, CG, a[1]] = a[2]; next }
($1 == "0" || $1 == "1") && $2 == "C" { val = cgsplit(substr($0, 5)); cur[$1, CG] = val; next }
$1 == "X" { val = cgsplit(substr($0, 3)); if (val != "max" && CG != "") mx[CG] = val; next }
$1 == "H" { val = cgsplit(substr($0, 3)); if (val != "max" && CG != "") hi[CG] = val; next }
$1 == "Q" { val = cgsplit(substr($0, 3)); split(val, a, " "); split(a[2], kv, "="); qp[CG] = kv[2]; next }
$1 == "QH" { hp[$2] = $3; next }
$1 == "U" { ucg[$2] = $3; next }
END {
    tot = m[1, "MemTotal:"]; av = m[1, "MemAvailable:"]; if (!tot) tot = 1
    si = (v[1, "pswpin"] - v[0, "pswpin"]) / secs; so = (v[1, "pswpout"] - v[0, "pswpout"]) / secs
    mj = (v[1, "pgmajfault"] - v[0, "pgmajfault"]) / secs; sd = (v[1, "scand"] - v[0, "scand"]) / secs; sk = (v[1, "scank"] - v[0, "scank"]) / secs
    rf = (v[1, "refault"] - v[0, "refault"]) / secs; ook = v[1, "oom_kill"] - v[0, "oom_kill"]; oomt = v[1, "oom_kill"]
    print "=== host memory over " secs " s ==="
    printf "total %s MB, available %s MB (%.0f%%), free %s MB, cache %s MB, anon %s MB, shmem %s MB, slab unreclaimable %s MB\n", mbk(tot), mbk(av), 100 * av / tot, mbk(m[1, "MemFree:"]), mbk(m[1, "Cached:"]), mbk(m[1, "AnonPages:"]), mbk(m[1, "Shmem:"]), mbk(m[1, "SUnreclaim:"])
    # memory held outside any process RSS: reserved hugepages, shmem and tmpfs, unreclaimable slab, page tables
    hpk = (0 < m[1, "Hugetlb:"] + 0) ? m[1, "Hugetlb:"] : m[1, "HugePages_Total:"] * m[1, "Hugepagesize:"]; hfk = m[1, "HugePages_Free:"] * m[1, "Hugepagesize:"]
    shk = m[1, "Shmem:"]; suk = m[1, "SUnreclaim:"]; ptk = m[1, "PageTables:"]; rsum = 0; for (p in rssp) rsum += pm[1, p, "rss"]
    kx = hpk; kxn = sprintf("reserved hugepages: %s MB (%d pages of %d kB, %s MB of them free)", mbk(hpk), m[1, "HugePages_Total:"], m[1, "Hugepagesize:"], mbk(hfk))
    if (kx + 0 < shk + 0) { kx = shk; kxn = "shared memory and tmpfs (Shmem): " mbk(shk) " MB" }
    if (kx + 0 < suk + 0) { kx = suk; kxn = "unreclaimable kernel slab: " mbk(suk) " MB" }
    printf "outside process RSS: hugepages %s MB reserved (%s MB free), shmem/tmpfs %s MB, slab unreclaimable %s MB, page tables %s MB; all processes together RSS %s MB\n", mbk(hpk), mbk(hfk), mbk(shk), mbk(suk), mbk(ptk), mbk(rsum)
    printf "swap: %s of %s MB used; swap in %.1f, out %.1f pages/s\n", mbk(m[1, "SwapTotal:"] - m[1, "SwapFree:"]), mbk(m[1, "SwapTotal:"]), si, so
    printf "reclaim: kswapd scan %.0f, direct scan %.0f pages/s; refaults %.0f/s; major faults %.0f/s; OOM kills %d in %d s (%d since boot)\n", sk, sd, rf, mj, ook, secs, oomt
    printf "PSI memory avg10: some %s, full %s\n", ("some" in hp ? hp["some"] : "-"), ("full" in hp ? hp["full"] : "-")
    print "\n=== processes by RSS (and growth over the interval) ==="
    for (p in rssp) { g[p] = (pm[1, p, "rss"] - pm[0, p, "rss"]) / secs; mjp[p] = (mf[1, p] - mf[0, p]) / secs; if (!((0, p, "rss") in pm)) g[p] = 0 }
    for (n = 0; n < 6; n++) { b = ""; for (p in rssp) if (!(p in sh) && (b == "" || pm[1, b, "rss"] + 0 < pm[1, p, "rss"] + 0)) b = p
        if (b == "") break; sh[b] = 1; if (!n) big = b
        printf "%s %s RSS %s MB (%.1f%% of RAM), growth %+.1f MB/s, swap %s MB, major faults %.0f/s, cgroup %s\n", b, nm[b], mbk(pm[1, b, "rss"]), 100 * pm[1, b, "rss"] / tot, g[b] / 1024, mbk(pm[1, b, "swap"]), mjp[b], (b in ucg ? ucg[b] : "?") }
    gr = ""; for (p in g) if (gr == "" || g[gr] + 0 < g[p] + 0) gr = p
    if (gr != "" && !(gr in sh) && 1024 <= g[gr]) printf "fastest growing: %s %s RSS %s MB, growth %+.1f MB/s\n", gr, nm[gr], mbk(pm[1, gr, "rss"]), g[gr] / 1024
    print "\n=== cgroup memory limits ==="
    nl = 0
    for (c in mx) { nl++; cu = cur[1, c] + 0; pc = 100 * cu / mx[c]
        dm = ev[1, c, "max"] - ev[0, c, "max"]; dk = ev[1, c, "oom_kill"] - ev[0, c, "oom_kill"]; dh = ev[1, c, "high"] - ev[0, c, "high"]
        if ((70 <= pc || 0 < dm + dk || 0 < ev[1, c, "oom_kill"] + 0 || nl  < 4) && shm++  < 8) printf "%s: memory.current %s MB of memory.max %s MB (%.0f%%); events max +%d, oom_kill +%d (total %d); memory.pressure some %s\n", c, mbb(cu), mbb(mx[c]), pc, dm, dk, ev[1, c, "oom_kill"], (c in qp ? qp[c] : "-")
        if ((90 <= pc && 0 < dm) || 0 < dk || (95 <= pc && 10 <= qp[c] + 0)) { nlim++; atl[c] = 1; LP[c] = pc; LM[c] = dm; LK[c] = dk
            if (wl == "" || LK[wl] + 0 < dk || (LK[wl] == dk && LM[wl] + 0 < dm)) wl = c }
        else if (80 <= pc) near = near " " sname(c, "CGROUP") " " sprintf("%.0f", pc) "%"
    }
    if (wl != "") { c = wl; cu = cur[1, c] + 0; pc = LP[c]; dm = LM[c]; dk = LK[c]
        who = ""; wb = 0; for (p in ucg) if ((ucg[p] == c || index(ucg[p], c "/") == 1) && wb + 0 < pm[1, p, "rss"] + 0) { wb = pm[1, p, "rss"]; who = sname(nm[p], "COMM") " (PID " pnum(p) ", RSS " mbk(wb) " MB)" }
        more = ""; k = 0; for (h in atl) if (h != c) { k++; if (k  <= 3) more = more (k == 1 ? "" : ", ") sname(h, "CGROUP") }
        mo = k ? "; " k " more cgroups are at their limit too (" more (3 < k ? ", ..." : "") ")" : ""
        printf "#V S\tcgroup %s is at its memory limit: memory.current %s MB of memory.max %s MB (%.0f%%), memory.events max +%d and oom_kill +%d in %d s (oom_kill total %d)%s. The limit or the growth of what runs in it is the cause, even when the host has free memory (available %s MB). Wrong if the counters stop rising while the problem goes on.\tcat %s/memory.max %s/memory.current %s/memory.events; sleep 5; cat %s/memory.events\n", sname(c, "CGROUP"), mbb(cu), mbb(mx[c]), pc, dm, dk, secs, ev[1, c, "oom_kill"], (who == "" ? "" : "; biggest process in it: " who) mo, mbk(av), qv(cgr substr(c, 2), "CGROUP"), qv(cgr substr(c, 2), "CGROUP"), qv(cgr substr(c, 2), "CGROUP"), qv(cgr substr(c, 2), "CGROUP")
    }
    for (c in hi) { cu = cur[1, c] + 0; dh = ev[1, c, "high"] - ev[0, c, "high"]
        printf "%s: memory.current %s MB of memory.high %s MB; high events +%d\n", c, mbb(cu), mbb(hi[c]), dh
        if (0 < dh && 95 * hi[c] <= 100 * cu) { nlim++; printf "#V S\tcgroup %s is held at memory.high: memory.current %s MB against memory.high %s MB, %d high events in %d s: the kernel throttles and reclaims its tasks. Wrong if high events stop while it is slow.\tcat %s/memory.high %s/memory.events; sleep 5; cat %s/memory.events\n", sname(c, "CGROUP"), mbb(cu), mbb(hi[c]), dh, secs, qv(cgr substr(c, 2), "CGROUP"), qv(cgr substr(c, 2), "CGROUP"), qv(cgr substr(c, 2), "CGROUP") } }
    if (!nl) print "no cgroup sets memory.max"
    # verdict: host
    psi = hp["some"] + 0; psis = ("some" in hp) ? hp["some"] : "-"
    # a host shortage needs low available memory, swap-ins or direct reclaim; PSI alone may come from one limited cgroup
    if (av * 10  < tot || 10 <= si || 100 <= sd || (10 <= psi && av * 5  < tot)) {
        txt = "available " mbk(av) " of " mbk(tot) " MB (" sprintf("%.0f", 100 * av / tot) "%), swap in " sprintf("%.1f", si) " out " sprintf("%.1f", so) " pages/s, direct reclaim scans " sprintf("%.0f", sd) "/s, PSI memory some " psis
        if (tot <= 5 * kx && pm[1, big, "rss"] + 0 < kx + 0) printf "#V S\thost memory is short, and most of it is held outside any process: %s, %.0f%% of RAM, while the biggest process, %s, has RSS %s MB (%.0f%% of RAM) and all processes together %s MB. Memory held there is not reclaimed for page cache or programs: whatever reserved it (vm.nr_hugepages, a tmpfs or shared memory segment that keeps growing, a kernel leak) is the cause, not the biggest process. Measured: %s. Wrong if this memory is in use by the slow service itself.\t%s\n", kxn, 100 * kx / tot, pwho(big) ")", mbk(pm[1, big, "rss"]), 100 * pm[1, big, "rss"] / tot, mbk(rsum), txt, c_kmem
        else printf "#V S\thost memory is short: %s. The biggest consumer is %s, RSS %s MB, %.0f%% of RAM)%s. Wrong if swap-ins and direct reclaim stay at 0 while the app is slow.\t%s\n", txt, pwho(big), mbk(pm[1, big, "rss"]), 100 * pm[1, big, "rss"] / tot, (gr != "" && 1024 <= g[gr] ? "; fastest growing: " pwho(gr) ", " sprintf("%+.1f", g[gr] / 1024) " MB/s)" : ""), c_host
        hostp = 1
    } else {
        printf "#V X\thost memory shortage - available %s of %s MB (%.0f%%), swap in %.1f out %.1f pages/s, direct reclaim %.0f/s\n", mbk(av), mbk(tot), 100 * av / tot, si, so, sd
        if (10 <= psi && nlim) printf "#V N\tthe host PSI memory (some %s) comes from the limited cgroup above, not from a host shortage: prove the cgroup suspect\n", psis
        else if (10 <= psi) printf "#V U\tmemory stalls - PSI memory some %s with %.0f%% available and no limited cgroup found at its limit: the source is not decided here\n", psis, 100 * av / tot
    }
    if (gr != "" && (5120 <= g[gr] || tot  < 100 * g[gr] * secs)) { c = c_grow; gsub(/PID/, pnum(gr), c)
        printf "#V S\tprocess %s) grows fast: RSS +%.1f MB/s over %d s, now %s MB. Growth that does not level off is a leak or an unbounded cache or queue. Wrong if RSS levels off in the next readings.\t%s\n", pwho(gr), g[gr] / 1024, secs, mbk(pm[1, gr, "rss"]), c }
    else if (gr == "") print "#V U\tfast memory growth - no process RSS was readable in both samples"
    else printf "#V X\tfast memory growth - the fastest grower, %s, changed %+.1f MB/s\n", pwho(gr) ")", g[gr] / 1024
    if (0 < ook && !nlim && !hostp) printf "#V S\tOOM kills now: the kernel killed %d processes in %d s although the host and cgroup limits look fine now (memory was short for a moment). The killed process is the victim; the one that grew is the cause. Wrong if the kernel log names no OOM kill.\t%s\n", ook, secs, c_oom
    if (oomt == 0) print "#V X\tOOM kills - vmstat oom_kill is 0 since boot"
    if (!nl) print "#V X\tcgroup memory limit - no cgroup sets memory.max"
    else if (!nlim) printf "#V X\tcgroup memory limit - no cgroup near its memory.max with rising events (%d with a limit;%s)\n", nl, (near == "" ? " none above 80%" : " above 80%:" near)
}'
}
OUT=$(report)
case "$OUT" in *"#V "*) ;; *) echo "mem-check: the analysis failed (see the error above); nothing is concluded"; exit 1 ;; esac
printf '%s\n' "$OUT" | grep -v '^#V '
section "kernel log: OOM kills (last 4)"
if [ "$KSRC" = empty ] || { [ "$KSRC" = dmesg ] && [ -z "$KLOG" ]; }; then echo "the kernel log is empty (cleared since boot)"
elif [ -n "$KSRC" ]; then printf '%s\n' "${OOMLINES:-none in the $KSRC output}"; else echo "needs sudo: dmesg and journalctl -k are not readable here (or not installed)"; fi
verdict "$(printf '%s\n' "$OUT" | sed -n 's/^#V //p')" "memory is not short for the host or any limited cgroup over $SECS s, and nothing grows fast."
}
{ (main "$@"); echo "$TOK EXIT $?"; } | inert
