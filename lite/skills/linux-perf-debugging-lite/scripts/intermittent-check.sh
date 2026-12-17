#!/bin/sh
# intermittent-check.sh - samples the host once a second and prints the seconds that stood out, with what ran then.
# Safety group 1: read-only (/proc), about SECONDS s (default 60; 5 to 100, so one run stays under a 120 s tool limit).
# Usage: sh intermittent-check.sh [seconds]
# Each second: CPU busy and iowait, runnable and blocked tasks, load, the busiest disk's util, PSI stall time of cpu,
# memory and io, new processes, and the processes that used the most CPU in that second (and any new ones).
# Also each second: the cgroups whose cgroup.events says frozen 1 (docker pause and other freezers stop a service
# without any CPU, disk or memory signal).
# A spike is a second far above the run's median. Ends with === verdict ===: SUSPECT, CONFIRM, EXCLUDED, NEXT.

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
SECS="${1:-60}"
case "$SECS" in ''|*[!0-9]*) echo "seconds must be a number" >&2; exit 2 ;; esac
[ "$SECS" -lt 5 ] && SECS=5
[ "$SECS" -gt 100 ] && SECS=100
P="${EVIDENCE_PROC:-/proc}"
CGR="${EVIDENCE_CGROUP:-/sys/fs/cgroup}"
# the cgroup.events files (down to 5 levels, at most 400; names with spaces or shell characters are left out)
FZL=$(find "$CGR" -maxdepth 6 -name cgroup.events 2>/dev/null | grep -E '^[A-Za-z0-9._@:/+=-]+$' | head -n 400)
HZ=$(getconf CLK_TCK 2>/dev/null)
case "$HZ" in ''|*[!0-9]*) HZ=100 ;; esac
NCPU=$(grep -c '^cpu[0-9]' "$P/stat" 2>/dev/null)
case "$NCPU" in ''|0) NCPU=1 ;; esac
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
# One second's readings.
sample() {
    printf 'T %s\n' "$(date +%H:%M:%S)"
    awk '$1 == "cpu" { t = 0; for (i = 2; i <= 9; i++) t += $i; print "C", t, $5, $6 } $1 == "procs_running" { print "R", $2 } $1 == "procs_blocked" { print "B", $2 } $1 == "processes" { print "F", $2 }' "$P/stat" 2>/dev/null
    awk '{ print "L", $1 }' "$P/loadavg" 2>/dev/null
    awk '{ d = $3; if (d ~ /^z?ram/ || d ~ /^loop/ || d ~ /^dm-/ || d ~ /^md/) next; if (d ~ /[0-9]$/ && d !~ /^nvme[0-9]+n[0-9]+$/ && d !~ /^mmcblk[0-9]+$/) next; print "K", d, $13 }' "$P/diskstats" 2>/dev/null
    for r in cpu memory io; do
        [ -r "$P/pressure/$r" ] && awk -v r="$r" '$1 == "some" { split($5, a, "="); print "Q", r, a[2] }' "$P/pressure/$r"
    done
    grep -h '' "$P"/[0-9]*/stat 2>/dev/null | awk '{ i = length($0); while (0 < i && substr($0, i, 1) != ")") i--
        if (i == 0 || split(substr($0, i + 2), f, " ") < 20) next
        c = substr($0, index($0, "(") + 1, i - index($0, "(") - 1); gsub(/ /, "_", c); print "P", $1, f[12] + f[13], f[1], f[2], c }'
    grep -H -E '^(read|write)_bytes:' "$P"/[0-9]*/io 2>/dev/null | awk -v p="$P/" 'index($0, p) == 1 { s = substr($0, length(p) + 1); split(s, a, "/"); split(s, b, " "); t[a[1]] += b[2] } END { for (k in t) print "O", k, t[k] }'
    # shellcheck disable=SC2086  (the list is split on purpose: one file name per word)
    [ -n "$FZL" ] && grep -l '^frozen 1' $FZL 2>/dev/null | awk -v c="$CGR" '{ z = $0; sub(/[\/]cgroup[.]events$/, "", z); if (index(z, c) == 1) z = substr(z, length(c) + 1); print "Z", z }'
}
collect() {
    i=0
    while [ "$i" -lt "$SECS" ]; do
        sample
        sleep 1
        i=$((i + 1))
    done
    sample
}
analyze() {
    collect | awk -v ncpu="$NCPU" -v hz="$HZ" -v secs="$SECS" -v me="$$" \
        -v c_jour="journalctl --no-pager -q -S FROM -U TO | tail -n 25; systemctl list-timers --all --no-pager | head -n 12" \
        -v c_exec="sudo timeout 10 execsnoop-bpfcc -T" -v c_bio="sudo timeout 10 biotop-bpfcc -C 5 1" \
        -v c_io="sudo pidstat -d 1 5 | grep -E 'Average|kB_rd'" -v qt="'" -v cgr="$CGR" \
        -v c_fz="for i in \$(seq 40); do echo \"\$(date +%T) \$(grep frozen FILE)\"; sleep 1; done | uniq -c -f 1" \
        -v c_who="sudo docker events --since 120s --until 0s 2>/dev/null | grep -E ' (un)?pause ' | tail -n 6; ps -eo pid,etimes,unit,args | grep -E 'pause|freez|thaw|criu|snapshot|backup' | grep -v grep | head -n 10" \
        -v t_frz="docker pause, systemctl freeze, or a backup, snapshot or checkpoint job that writes cgroup.freeze" -v okre='^[A-Za-z0-9._@:/+=-]+$' '
function okv(v) { return v != "" && v ~ okre && v !~ /^-/ && !index("/" v "/", "/../") }
function qv(v, ph) { return okv(v) ? qt v qt : ph }
function pnum(v) { return (v ~ /^[0-9]+$/) ? v : "PID" }
function sname(v, ph) { return okv(v) ? v : ph }
function c_fzq(z,   c) { c = c_fz; gsub(/FILE/, qv(cgr z "/cgroup.events", "CGROUP"), c); return c }
function mine(p,   k) { for (k = 0; k  < 5 && p != "" && p != "0"; k++) { if (p == me) return 1; p = pp[p] } return 0 }
function closeproc(   p, d, k, j, b, used, nn) {
    if (1 < n) {
        el = (tot[n] - tot[n - 1]) / ncpu / hz; if (el  <= 0) el = 1
        for (p in cur) { if (mine(p) || pp[p] == 2 || p == 2) continue
            if (p in prev) { d = (cur[p] - prev[p]) / hz / el * 100; if (0 < d) pc[p] = d } else nw[n] = nw[n] (nn++ ? " " : "") nm[p] }
        for (k = 1; k <= 3; k++) { b = ""; for (p in pc) if (!(p in used) && (b == "" || pc[b] + 0 < pc[p] + 0)) b = p
            if (b == "") break; used[b] = 1; tp[n, k] = b; tpc[n, k] = pc[b]; tpn[n, k] = nm[b] }
        for (p in st) if (st[p] == "D" && !mine(p)) dn[n] = dn[n] (dn[n] == "" ? "" : " ") nm[p]
        for (p in cio) if ((p in pio) && !mine(p)) { d = (cio[p] - pio[p]) / el; if (102400 <= d) iob[p] = d }
        for (k = 1; k <= 2; k++) { b = ""; for (p in iob) if (!(p in iused) && (b == "" || iob[b] + 0 < iob[p] + 0)) b = p
            if (b == "") break; iused[b] = 1; ti[n, k] = b; tib[n, k] = iob[b]; tin[n, k] = nm[b] }
        # who was active this second (top CPU or top I/O), for the spike owner
        for (k = 1; k <= 3; k++) if (((n, k) in tp) && 0.5 <= tpc[n, k] && !index(prl[n], " " tpn[n, k] " ")) { prl[n] = prl[n] " " tpn[n, k] " "; lastpid[tpn[n, k]] = tp[n, k] }
        for (k = 1; k <= 2; k++) if (((n, k) in ti) && !index(prl[n], " " tin[n, k] " ")) { prl[n] = prl[n] " " tin[n, k] " "; lastpid[tin[n, k]] = ti[n, k] }
    }
    split("", prev); for (p in cur) prev[p] = cur[p]; split("", cur); split("", pc); split("", st); split("", pp)
    split("", pio); for (p in cio) pio[p] = cio[p]; split("", cio); split("", iob); split("", iused)
}
$1 == "T" { closeproc(); n++; tm[n] = $2; next }
$1 == "C" { tot[n] = $2; idle[n] = $3; iow[n] = $4; next }
$1 == "R" { rq[n] = $2 - 1; if (rq[n]  < 0) rq[n] = 0; next }
$1 == "B" { bl[n] = $2; next }
$1 == "F" { fk[n] = $2; next }
$1 == "L" { ld[n] = $2; next }
$1 == "K" { dk[n, $2] = $3; if (!($2 in devs)) ndev++; devs[$2] = 1; next }
$1 == "Q" { q[n, $2] = $3; hasq[$2] = 1; next }
$1 == "O" { cio[$2] = $3; next }
$1 == "Z" { z = $2; if (!(z in fzn)) fzf[z] = tm[n]; fzn[z]++; fzl[z] = tm[n]; if (!(z in fzi) || fzi[z] != n - 1) fze[z]++; fzi[z] = n; next }
$1 == "P" { cur[$2] = $3; st[$2] = $4; pp[$2] = $5; nm[$2] = $6; next }
function med(name,   i, j, a, m, t) { m = 0; for (i = 2; i <= n; i++) a[++m] = V[name, i]
    for (i = 2; i <= m; i++) { t = a[i]; for (j = i - 1; 0 < j && t + 0 < a[j] + 0; j--) a[j + 1] = a[j]; a[j + 1] = t }
    return m ? a[int((m + 1) / 2)] : 0 }
function spike(name, v, md) {
    if (name == "busy") return 80 <= v && md + 30 <= v
    if (name == "iowait") return 20 <= v && md + 15 <= v
    if (name == "runnable") return 2 * ncpu <= v && md + ncpu <= v
    if (name == "blocked") return 3 <= v && md + 3 <= v
    if (name == "disk") return 80 <= v && md + 40 <= v
    if (name == "newproc") return 50 <= v && 3 * md + 20 <= v
    return 20 <= v && md + 15 <= v
}
function fmt(name, v) { if (name == "runnable" || name == "blocked") return sprintf("%d", v); if (name == "newproc") return sprintf("%.0f/s", v); return sprintf("%.0f%%", v) }
function hms(t, d,   a, s) { split(t, a, ":"); s = a[1] * 3600 + a[2] * 60 + a[3] + d; if (s  < 0) s += 86400; return sprintf("%02d:%02d:%02d", int(s / 3600) % 24, int(s / 60) % 60, s % 60) }
END {
    closeproc()
    nm_n = split("busy iowait runnable blocked disk psi-cpu psi-memory psi-io newproc", M, " ")
    for (i = 2; i <= n; i++) {
        dt = tot[i] - tot[i - 1]; if (dt  <= 0) dt = 1; el = dt / ncpu / hz
        V["busy", i] = 100 * (dt - (idle[i] - idle[i - 1]) - (iow[i] - iow[i - 1])) / dt; V["iowait", i] = 100 * (iow[i] - iow[i - 1]) / dt
        V["runnable", i] = rq[i]; V["blocked", i] = bl[i]; V["newproc", i] = (fk[i] - fk[i - 1]) / el
        bu = 0; bd = ""; for (d in devs) { u = (dk[i, d] - dk[i - 1, d]) / (el * 10); if (100 < u) u = 100; if (bd == "" || bu + 0 < u + 0) { bu = u; bd = d } }
        V["disk", i] = bu; DD[i] = bd
        for (r in hasq) V["psi-" r, i] = (q[i, r] - q[i - 1, r]) / (el * 10000)
    }
    print "=== " n - 1 " one-second samples (" tm[1] " to " tm[n] "): median and maximum ==="
    for (k = 1; k <= nm_n; k++) { name = M[k]; if (name ~ /^psi-/ && !(substr(name, 5) in hasq)) continue; if (name == "disk" && !ndev) continue
        md = med(name); mx = ""; mi = 0; for (i = 2; i <= n; i++) if (mx == "" || mx + 0 < V[name, i] + 0) { mx = V[name, i]; mi = i }
        MD[name] = md; MX[name] = mx; MI[name] = mi; on[name] = 1
        ns = 0; for (i = 2; i <= n; i++) if (spike(name, V[name, i], md)) { ns++; SP[i] = SP[i] " " name; spk[i] = 1; cnt[name]++ }
        printf "%s: median %s, max %s at %s%s\n", name, fmt(name, md), fmt(name, mx), tm[mi], (ns ? ", spikes in " ns " s" : "")
    }
    if (!("disk" in on)) print "disk: no whole-disk counters"
    lmin = ""; lmax = ""; for (i = 1; i <= n; i++) { if (lmin == "" || ld[i] + 0 < lmin + 0) lmin = ld[i]; if (lmax == "" || lmax + 0 < ld[i] + 0) lmax = ld[i] }
    printf "load1: %s to %s (%d CPUs; load also counts tasks in D state)\n", lmin, lmax, ncpu
    nsp = 0; for (i = 2; i <= n; i++) if (spk[i]) nsp++
    print "\n=== seconds that stood out (" nsp " of " n - 1 "; at most 8 shown) ==="
    shown = 0
    for (i = 2; i <= n; i++) { if (!spk[i]) continue
        if (shown  < 8) { line = tm[i] ":"; split(SP[i], a, " "); for (k = 1; k in a; k++) line = line " " a[k] " " fmt(a[k], V[a[k], i]) " (median " fmt(a[k], MD[a[k]]) ")" (a[k] == "disk" ? " on " DD[i] : "")
            line = line "; top CPU:"; for (k = 1; k <= 3; k++) if ((i, k) in tp) line = line " " tpn[i, k] " (" tp[i, k] ") " sprintf("%.0f%%", tpc[i, k])
            if (!((i, 1) in tp)) line = line " none"
            if ((i, 1) in ti) { line = line "; top I/O:"; for (k = 1; k <= 2; k++) if ((i, k) in ti) line = line " " tin[i, k] " (" ti[i, k] ") " sprintf("%.1f MB/s", tib[i, k] / 1000000) }
            if (nw[i] != "") line = line "; new: " substr(nw[i], 1, 50)
            if (dn[i] != "") line = line "; in D: " substr(dn[i], 1, 50)
            print line }
        shown++ }
    if (!nsp) print "none"
    # episodes: runs of spike seconds; their period if they repeat
    ne = 0; for (i = 2; i <= n; i++) if (spk[i] && !spk[i - 1]) { ne++; es[ne] = i }
    per = 0; if (3 <= ne) { dmin = ""; dmax = ""; for (e = 2; e <= ne; e++) { d = es[e] - es[e - 1]; if (dmin == "" || d  < dmin) dmin = d; if (dmax == "" || dmax  < d) dmax = d }
        if (dmax - dmin <= 3) per = (es[ne] - es[1]) / (ne - 1) }
    if (ne) printf "episodes: %d, starting at:\n", ne
    for (e = 1; e <= ne && e <= 8; e++) printf "  %s\n", tm[es[e]]
    if (per) printf "they repeat about every %.0f s\n", per
    # which process owns the spikes: top CPU in spike seconds, rare in quiet ones
    for (i = 2; i <= n; i++) { split(prl[i], a, " "); for (k = 1; k in a; k++) { c = a[k]; if (spk[i]) inS[c]++; else inQ[c]++ } }
    for (i = 2; i <= n; i++) if (spk[i] && nw[i] != "") { split(nw[i], a, " "); for (k = 1; k in a; k++) newS[a[k]]++ }
    nq = n - 1 - nsp
    best = ""; for (c in inS) if (nsp * 0.5 <= inS[c] && inQ[c] + 0 <= 0.3 * nq && (!nq || 2 * (inQ[c] + 0) / nq <= inS[c] / nsp) && (best == "" || inS[best] + 0 < inS[c] + 0)) best = c
    # the resource that spiked most
    top = ""; for (name in cnt) if (top == "" || cnt[top] + 0 < cnt[name] + 0) top = name
    # a resource that is high all the time is a finding of its own, not only its spikes
    for (i = 2; i <= n; i++) if (DD[i] != "") dcount[DD[i]]++
    dd = ""; for (d in dcount) if (dd == "" || dcount[dd] + 0 < dcount[d] + 0) dd = d
    if (("disk" in on) && 50 <= MD["disk"]) { steady["disk"] = 1
        sline = sprintf("#V S\tthe disk is busy all the time, not only at spikes: %s has a median util of %.0f%% (max %.0f%%) over %d s. A steady load on it leaves no headroom for bursts. Wrong if its await stays low and the issuer is the service itself doing its normal work.\t%s", sname(dd, "DEVICE"), MD["disk"], MX["disk"], n - 1, c_io) }
    if (80 <= MD["busy"] && !("busy" in cnt)) { steady["busy"] = 1; printf "#V U\tCPU spikes - the CPUs are busy all the time (median %.0f%%): spikes cannot stand out; run scripts/cpu-check.sh\n", MD["busy"] }
    for (r in hasq) if (30 <= MD["psi-" r] && !(("psi-" r) in cnt)) { steady["psi-" r] = 1; printf "#V U\tpsi-%s spikes - %s pressure is high all the time (median %.0f%%): spikes are judged against a high base\n", r, r, MD["psi-" r] }
    for (k = 1; k <= nm_n; k++) { name = M[k]; if (!(name in on) || (name in cnt) || (name in steady)) continue
        printf "#V X\t%s spikes - %s stayed between its median %s and max %s over %d s\n", name, name, fmt(name, MD[name]), fmt(name, MX[name]), n - 1 }
    # a cgroup that was frozen for part of the run: its processes were stopped, whatever the host counters say
    fz = ""; for (z in fzn) if (fz == "" || fzn[fz] < fzn[z]) fz = z
    if (fz != "") {
        printf "\n=== cgroups frozen during the run (cgroup.events frozen 1) ===\n"
        for (z in fzn) if (nfzs++ < 4) printf "%s: frozen in %d of %d samples, %d time(s), first at %s, last at %s\n", z, fzn[z], n, fze[z], fzf[z], fzl[z]
        printf "#V S\tcgroup %s was frozen in %d of %d one-second samples, %d time(s) (first at %s, last at %s): the cgroup freezer stopped every process in it, and whatever talks to them waited until the thaw. No CPU, disk or memory counter shows that. Something freezes it: %s. Name that job and line its runs up with the stalls in the service log. Wrong if the frozen seconds do not match the slow requests.\t%s\n", sname(fz, "CGROUP"), fzn[fz], n, fze[fz], fzf[fz], fzl[fz], t_frz, c_fzq(fz)
        printf "#V N\twho freezes it: %s\n", c_who
    }
    if (top == "") { if (sline != "") print sline; print "#V N\trun it again while the problem happens, or scripts/proc-check.sh PID of the slow process during a slow moment (the stall may be inside the application)"; exit }
    first = ""; for (i = 2; i <= n; i++) if (spk[i] && index(SP[i] " ", " " top " ")) { if (first == "") first = i; last = i }
    owner = (best != "")
    nxt = per ? " The next one is due near " hms(tm[es[ne]], per) "." : ""
    txt = top " spikes: " cnt[top] " of " n - 1 " seconds (first " tm[first] ", last " tm[last] ") reached " fmt(top, MX[top]) " against a median of " fmt(top, MD[top]) (per ? ", repeating about every " sprintf("%.0f", per) " s" : "") "."
    if (owner) {
        c = c_jour; gsub(/FROM/, hms(tm[first], -3), c); gsub(/TO/, hms(tm[first], 3), c)
        printf "#V S\t%s %s (PID %s) was among the top CPU or I/O users in %d of %d spike seconds and in %d of %d quiet seconds: it runs at the spikes. Find what starts it (a timer, cron job or script) and whether its work causes the stall.%s Wrong if the stall times in the service log do not match these seconds.\tps -o pid,ppid,etimes,args -p %s; cat /proc/%s/cgroup; %s\n", txt, sname(best, "COMM"), pnum(lastpid[best]), inS[best], nsp, inQ[best] + 0, nq, nxt, pnum(lastpid[best]), pnum(lastpid[best]), c
    } else {
        nb = ""; for (c in newS) if (nb == "" || newS[nb] + 0 < newS[c] + 0) nb = c
        c = (top == "disk" || top == "psi-io" || top == "iowait" || top == "blocked") ? c_bio : c_exec
        printf "#V S\t%s No single process owns them in the CPU and I/O samples%s. Catch the source at the next spike with the CONFIRM tracer.%s Wrong if the stall times in the service log do not match these seconds.\t%s\n", txt, (nb != "" ? " (new processes at the spikes: " sname(nb, "COMM") " in " newS[nb] " of them)" : ""), nxt, c
    }
    if (sline != "") print sline
    if (top == "blocked" || top == "disk" || top == "iowait" || top == "psi-io") print "#V N\tscripts/blocked-check.sh or scripts/disk-check.sh during a spike (who holds or issues the I/O)"
    else if (top == "psi-memory") print "#V N\tscripts/mem-check.sh during a spike"
    else print "#V N\tscripts/cpu-check.sh during a spike"
}'
}
echo "sampling $SECS s, once a second ..."
OUT=$(analyze)
case "$OUT" in *"#V "*) ;; *) echo "intermittent-check: the analysis failed (see the error above); nothing is concluded"; exit 1 ;; esac
printf '%s\n' "$OUT" | grep -v '^#V '
verdict "$(printf '%s\n' "$OUT" | sed -n 's/^#V //p')" "no second stood out over $SECS s: the problem did not happen in this window, or it is inside the application."
}
{ (main "$@"); echo "$TOK EXIT $?"; } | inert
