#!/bin/sh
# proc-check.sh - one process: where its threads spend the time (on CPU, waiting for a CPU, blocked, asleep) and
# which of its limits (CPU quota, memory, pids, open files) it runs into.
# Safety group 1: read-only (/proc/PID, cgroup files), about 1.2 x SECONDS + 1 s (default 5 s).
# Usage: sh proc-check.sh PID [seconds]      (2 to 30)
# Reads every thread's stat, schedstat, status and wchan twice, thread states 20 times a second (the wchan of each
# thread caught in D state, and as root the kernel stacks of the first few), the process's fds and I/O counters
# (another user's need root) once a second, its cgroup's cpu.max, cpu.stat, memory, pids and io.max, the file locks
# of /proc/locks held by other processes (matched to its open files by device and inode), and twice a second (and
# when a thread is caught in D) the fd links of all processes, to list other processes that have its /proc files
# open (a reader of /proc/PID/smaps holds its memory-map lock while it walks the page tables). Also: whether its
# cgroup is frozen (cgroup.events, 20 times a second), its I/O class (ionice -p, a read), the accept queues of its
# listening sockets (ss -ltn) and the host's rates of new TCP connections and listen-queue overflows.
# Ends with === verdict ===: SUSPECT, CONFIRM, EXCLUDED, NEXT (bounded off-CPU and syscall summaries).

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
PID="${1:-}"
case "$PID" in ''|*[!0-9]*) echo "usage: sh proc-check.sh PID [seconds]" >&2; exit 2 ;; esac
SECS="${2:-5}"
case "$SECS" in ''|*[!0-9]*) echo "seconds must be a number" >&2; exit 2 ;; esac
[ "$SECS" -lt 2 ] && SECS=2
[ "$SECS" -gt 30 ] && SECS=30
P="${EVIDENCE_PROC:-/proc}"
CGR="${EVIDENCE_CGROUP:-/sys/fs/cgroup}"
D="$P/$PID"
[ -r "$D/stat" ] || { echo "no process $PID (it may have exited)"; exit 1; }
HZ=$(getconf CLK_TCK 2>/dev/null)
case "$HZ" in ''|*[!0-9]*) HZ=100 ;; esac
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
# Every thread of the process: "T tid state ut st majflt minflt comm", "W tid run wait", "Z tid vol|non count".
threads() {
    grep -H '' "$D"/task/[0-9]*/stat 2>/dev/null | awk -v p="$D/task/" '
index($0, p) == 1 { s = substr($0, length(p) + 1); if (!match(s, /^[0-9]+\/stat:/)) next
    tid = substr(s, 1, RLENGTH - 6); line = substr(s, RLENGTH + 1); i = length(line)
    while (0 < i && substr(line, i, 1) != ")") i--
    if (i == 0 || split(substr(line, i + 2), f, " ") < 20) next
    c = substr(line, index(line, "(") + 1, i - index(line, "(") - 1); gsub(/ /, "_", c)
    print "T", tid, f[1], f[12], f[13], f[10], f[8], c }'
    grep -H '' "$D"/task/[0-9]*/schedstat 2>/dev/null | awk -v p="$D/task/" '
index($0, p) == 1 { s = substr($0, length(p) + 1); split(s, a, "/"); split(substr(s, index(s, ":") + 1), f, " "); print "W", a[1], f[1], f[2] }'
    grep -H -E '^(voluntary|nonvoluntary)_ctxt_switches:' "$D"/task/[0-9]*/status 2>/dev/null | awk -v p="$D/task/" '
index($0, p) == 1 { s = substr($0, length(p) + 1); split(s, a, "/"); print "Z", a[1], (index(s, ":nonvol") ? "non" : "vol"), $2 }'
    grep -H -E '^(read|write)_bytes:' "$D/io" 2>/dev/null | awk '{ print "I", (index($0, "read_bytes") ? "r" : "w"), $2 }'
}
cg=$(sed -n 's/^0:://p' "$D/cgroup" 2>/dev/null)
CGD="$CGR$cg"
[ "$cg" = "/" ] && CGD="$CGR"
cgstat() {
    for f in cpu.stat memory.events; do [ -r "$CGD/$f" ] && awk -v f="$f" '{ print "G", f, $1, $2 }' "$CGD/$f"; done
    a="$cg"
    while [ -n "$a" ] && [ "$a" != "/" ]; do
        a="${a%/*}"
        [ -r "$CGR$a/cpu.stat" ] && awk -v g="${a:-/}" '{ print "A", g, $1, $2 }' "$CGR$a/cpu.stat"
    done
}
# One letter per thread: its state now (R, S, D ...), then ":" and the TIDs in D state, if any.
tstates() {
    grep -h '' "$D"/task/[0-9]*/stat 2>/dev/null | awk '{ i = length($0); while (0 < i && substr($0, i, 1) != ")") i--; if (!i) next; c = substr($0, i + 2, 1); printf "%s", c; if (c == "D" && $1 ~ /^[0-9]+$/) d = d " " $1 } END { if (d != "") printf ":%s", d }'
}
# Threads caught in D state (sample n, then their TIDs): "DW n tid wchan" for each, "DK k tid frame" for the kernel
# stack of the first 6 (2 per sample; root only), and one scan for readers of its /proc files (at most 2 a second).
dcatch() {
    n=$1; shift; k=0
    for t in "$@"; do
        w="?"
        [ -r "$D/task/$t/wchan" ] && read -r w 2>/dev/null < "$D/task/$t/wchan"
        DW="$DW
DW $n $t ${w:-?}"
        if [ "$NK" -lt 6 ] && [ "$k" -lt 2 ] && [ -r "$D/task/$t/stack" ]; then
            NK=$((NK + 1)); k=$((k + 1))
            DK="$DK
$(awk -v k="$NK" -v t="$t" 'NR <= 12 { print "DK", k, t, $0 }' "$D/task/$t/stack" 2>/dev/null)"
        fi
    done
    if [ "$NDS" -lt $((2 * SECS)) ]; then NDS=$((NDS + 1)); rscan d; fi
}
# Other processes with a file under /proc/PID/ open, from the fd links of all processes: "RO scan kind pid path"
# (kind d: taken right after a thread was caught in D).
rscan() {
    NSC=$((NSC + 1))
    RO="$RO
$(ls -l "$P"/[0-9]*/fd 2>/dev/null | awk -v p="$P/" -v me="$PID" -v n="$NSC" -v kind="$1" -v t1="/proc/$PID/" -v t2="$P/$PID/" -v ar=" -> " '
index($0, p) == 1 && substr($0, length($0)) == ":" { r = substr($0, length(p) + 1); sub(/\/.*/, "", r); next }
index($0, ar) { g = substr($0, index($0, ar) + 4); if (r ~ /^[0-9]+$/ && r != me && (index(g, t1) == 1 || index(g, t2) == 1)) print "RO", n, kind, r, g }')"
}
# Files a process has open: "I pid fd mnt_id inode" from fdinfo, "M pid mnt_id major:minor" from mountinfo,
# "N pid fd path" from the fd links.
fdids() {
    grep -H -E '^(mnt_id|ino):' "$P/$1"/fdinfo/[0-9]* 2>/dev/null | awk -v p="$P/$1/fdinfo/" -v pid="$1" '
index($0, p) == 1 { s = substr($0, length(p) + 1); split(s, a, ":"); v = s; sub(/^[^:]*:[^:]*:[ \t]*/, "", v); if (a[2] == "mnt_id") m[a[1]] = v; else ino[a[1]] = v }
END { for (f in ino) print "I", pid, f, m[f], ino[f] }'
    awk -v pid="$1" '{ print "M", pid, $1, $3 }' "$P/$1/mountinfo" 2>/dev/null
    ls -l "$P/$1/fd" 2>/dev/null | awk -v pid="$1" -v ar=" -> " 'index($0, ar) { a = substr($0, 1, index($0, ar) - 1); n = split(a, f, " "); print "N", pid, f[n], substr($0, index($0, ar) + 4) }'
}
lockread() { [ -r "$P/locks" ] && sed 's/^/K /' "$P/locks"; }
# Its child processes: "CH scan pid comm" (scan 0 is before the sample), to see whether it forks while it is large.
childs() {
    for c in $(cat "$D"/task/[0-9]*/children 2>/dev/null); do
        case "$c" in *[!0-9]*) continue ;; esac
        [ -r "$P/$c/comm" ] && printf 'CH %s %s %s\n' "$1" "$c" "$(head -n 1 "$P/$c/comm")"
    done
}
# Host TCP counters: "NT name value" for new connections and listen-queue overflows.
tcpc() {
    for f in net/snmp net/netstat; do
        [ -r "$P/$f" ] && awk '($1 == "Tcp:" || $1 == "TcpExt:") { if (!($1 in h)) { h[$1] = 1; for (i = 2; i <= NF; i++) k[$1, i] = $i } else for (i = 2; i <= NF; i++) if (k[$1, i] == "ActiveOpens" || k[$1, i] == "PassiveOpens" || k[$1, i] == "ListenOverflows" || k[$1, i] == "ListenDrops") print "NT", k[$1, i], $i }' "$P/$f"
    done
}
# Its listening sockets: "LS accept-queue backlog local-address" (ss shows the owner of other users' sockets to root).
listens() { command -v ss >/dev/null 2>&1 && ss -ltnH -p 2>/dev/null | awk -v pat="pid=$PID," '$2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ { if (index($0, pat)) { print "LS", $2, $3, $4; mine[$4] = 1 } else { n++; oa[n] = $4; oq[n] = $2; op[n] = "-"; if (match($0, /pid=[0-9]+/)) op[n] = substr($0, RSTART + 4, RLENGTH - 4) } }
    END { for (i = 1; i <= n; i++) if (oa[i] in mine) print "LO", oq[i], oa[i], op[i] }'; }
FZF=""; NFZ=0
[ "$cg" != "/" ] && [ -r "$CGD/cgroup.events" ] && FZF="$CGD/cgroup.events"
S0=$(threads; cgstat; tcpc)
LS=$(listens)
ST=""; DW=""; DK=""; RO=""; NK=0; NSC=0; NDS=0; NS=20; ns=0
TF=$(fdids "$PID"); LK=$(lockread); CH=$(childs 0)
i=0
while [ "$i" -lt "$SECS" ]; do
    j=0
    while [ "$j" -lt "$NS" ]; do
        # 20 samples a second; a sleep without fractions falls back to one a second
        if [ "$NS" -gt 1 ]; then sleep 0.05 2>/dev/null || { NS=1; sleep 1; }; else sleep 1; fi
        x=$(tstates); ns=$((ns + 1))
        [ -n "$FZF" ] && while read -r fk fv; do [ "$fk" = frozen ] && [ "$fv" = 1 ] && NFZ=$((NFZ + 1)); done < "$FZF" 2>/dev/null
        ST="$ST ${x%%:*}"
        case "$x" in *:*) dcatch "$ns" ${x#*:} ;; esac
        [ $((j % 10)) -eq 0 ] && rscan p
        j=$((j + 1))
    done
    TF="$TF
$(fdids "$PID")"
    LK="$LK
$(lockread)"
    i=$((i + 1))
    CH="$CH
$(childs "$i")"
done
S1=$(threads; cgstat; tcpc)
LS="$LS
$(listens)"
IOC=""
if command -v ionice >/dev/null 2>&1; then
    IOC=$(ionice -p "$PID" 2>/dev/null | head -n 1); IOC="${IOC%%:*}"
    case "$IOC" in idle|none|best-effort|realtime) ;; *) IOC="" ;; esac
fi
# the names of the readers found (at most 6)
rcomm() {
    for r in $(printf '%s\n' "$RO" | awk '$1 == "RO" && $4 ~ /^[0-9]+$/ && !($4 in s) { s[$4] = 1; if (n++ < 6) print $4 }'); do
        [ -r "$P/$r/comm" ] && printf 'RC %s %s\n' "$r" "$(head -n 1 "$P/$r/comm")"
    done
}
RC=$(rcomm)
[ -r "$D/stat" ] || { echo "process $PID exited during the measurement"; exit 1; }
WCH=$(grep -H '' "$D"/task/[0-9]*/wchan 2>/dev/null | awk -v p="$D/task/" 'index($0, p) == 1 { s = substr($0, length(p) + 1); split(s, a, "/"); print "C", a[1], substr(s, index(s, ":") + 1) }')
NFD=$(ls "$D/fd" 2>/dev/null | wc -l)
NSOCK=$(ls -l "$D/fd" 2>/dev/null | grep -c 'socket:')
FDLIM=$(awk '/^Max open files/ { print $4 }' "$D/limits" 2>/dev/null)
NCPU=$(grep -c '^cpu[0-9]' "$P/stat" 2>/dev/null)
ppid_of() {
    awk '{ i = length($0); while (0 < i && substr($0, i, 1) != ")") i--; split(substr($0, i + 2), f, " "); print f[2] }' "$D/stat"
}
info() {
    up=$(awk '{ print int($1) }' "$P/uptime" 2>/dev/null)
    awk -v up="${up:-0}" -v hz="$HZ" '{ i = length($0); while (0 < i && substr($0, i, 1) != ")") i--; split(substr($0, i + 2), f, " ")
        print "P", f[1], f[2], f[17], f[18], int(up - f[20] / hz), substr($0, index($0, "(") + 1, i - index($0, "(") - 1) }' "$D/stat"
    awk '$1 == "Cpus_allowed_list:" { print "L", $2 } $1 == "VmRSS:" { print "R", $2 } $1 == "VmPTE:" { print "E", $2 } $1 == "Uid:" { print "U", $2 }' "$D/status" 2>/dev/null
    ppid=$(ppid_of)
    [ -r "$P/$ppid/comm" ] && echo "Q $(cat "$P/$ppid/comm")"
    for f in cpu.max memory.max memory.high memory.current pids.max pids.current io.max; do
        [ -r "$CGD/$f" ] && echo "K $f $(head -n 3 "$CGD/$f" | tr '\n' ' ')"
    done
    [ -r "$CGD/memory.stat" ] && awk '$1 == "anon" || $1 == "file" || $1 == "shmem" { print "MS", $1, $2 }' "$CGD/memory.stat"
    a="$cg"
    while [ -n "$a" ] && [ "$a" != "/" ]; do
        a="${a%/*}"
        for f in cpu.max memory.max; do [ -r "$CGR$a/$f" ] && echo "B ${a:-/} $f $(cat "$CGR$a/$f")"; done
    done
    echo "F ${NFD:-0} ${NSOCK:-0} ${FDLIM:-?}"
    echo "N ${NCPU:-1}"
    echo "M$ST"
    echo "SN $ns $NSC $NDS"
    echo "FZ $NFZ"
    [ -n "$IOC" ] && echo "J $IOC"
    printf '%s\n' "$LS"
    printf '%s\n' "$CH"
}
# File locks: the holders other than this process (at most 8, those on inodes it has open first), then the report.
HOLD=$(printf '%s\n%s\n' "$TF" "$LK" | awk -v me="$PID" '
$1 == "I" { ti[$5] = 1; next }
$1 == "K" { o = ($3 == "->") ? 1 : 0; h = $(6 + o); split($(7 + o), d, ":"); if (h == me || h !~ /^[0-9]+$/ || (h in seen)) next; seen[h] = 1; n++; hp[n] = h; pr[n] = (d[3] in ti) ? 0 : 1 }
END { k = 0; for (r = 0; r  < 2; r++) for (i = 1; i  <= n; i++) if (pr[i] == r && k  < 8) { printf "%s ", hp[i]; k++ } }')
holders() {
    for h in $HOLD; do
        [ -r "$P/$h/comm" ] && echo "C $h $(cat "$P/$h/comm")"
        [ -r "$P/$h/cgroup" ] && awk -v h="$h" '/^0::/ { u = substr($0, 4); sub(/.*[\/]/, "", u); print "G", h, u }' "$P/$h/cgroup"
        fdids "$h"
    done
}
lockreport() {
    { printf '%s\n%s\n' "$TF" "$LK"; holders; } | awk -v me="$PID" -v uid="$(id -u 2>/dev/null)" \
        -v c_st="sudo timeout 5 strace -f -tt -p PID -e trace=flock,fcntl,openat,nanosleep,clock_nanosleep 2>&1 | tail -n 30" -v okre='^[A-Za-z0-9._@:/+=-]+$' '
function okv(v) { return v != "" && v ~ okre && v !~ /^-/ && !index("/" v "/", "/../") }
function sname(v, ph) { return okv(v) ? v : ph }
function hexval(t,   i, c, v) { t = tolower(t); v = 0; for (i = 1; i  <= length(t); i++) { c = index("0123456789abcdef", substr(t, i, 1)); if (!c) return -1; v = v * 16 + c - 1 } return v }
$1 == "M" { mdev[$2, $3] = $4; next }
$1 == "I" { fino[$2, $3] = $5; fmnt[$2, $3] = $4; if ($2 == me) { tseen[$5] = 1; tfd[$5] = $3; tmnt[$5] = $4 } next }
$1 == "N" { fpath[$2, $3] = substr($0, length($1 " " $2 " " $3 " ") + 1); next }
$1 == "C" { cm[$2] = $3; next }
$1 == "G" { un[$2] = $3; next }
$1 == "K" { o = ($3 == "->") ? 1 : 0; line = o " " $(3 + o) " " $(5 + o) " " $(6 + o) " " $(7 + o); if (line in kseen) next; kseen[line] = 1
    split($(7 + o), d, ":"); nk++; kw[nk] = o; kty[nk] = $(3 + o); kmo[nk] = $(5 + o); kpid[nk] = $(6 + o)
    kdev[nk] = hexval(d[1]) ":" hexval(d[2]); kino[nk] = d[3]; next }
END {
    print "\n=== file locks held by other processes (/proc/locks) ==="
    if (!nk) { print "none: no process holds a file lock now"; exit }
    shown = 0
    for (k = 1; k  <= nk; k++) { h = kpid[k]
        if (kw[k] && h == me) { waits = k; continue }
        if (h == me || kw[k]) continue
        # the path and the match: the holder fd on this device and inode, and the same inode among the target fds
        path = ""; for (q in fino) { split(q, z, SUBSEP); if (z[1] == h && fino[q] == kino[k] && mdev[h, fmnt[q]] == kdev[k]) path = fpath[q] }
        mine = ((kino[k] in tseen) && (mdev[me, tmnt[kino[k]]] == kdev[k] || mdev[me, tmnt[kino[k]]] == ""))
        if (!(h in cm) && !mine) continue
        if (shown  < 8) printf "%s %s by %s (PID %s%s) on %s:%s %s%s\n", kty[k], kmo[k], (h in cm ? cm[h] : "?"), h, (un[h] == "" ? "" : ", " un[h]), kdev[k], kino[k], (path == "" ? (uid == "0" ? "(path not open in the holder)" : "(path: needs root)") : path), (mine ? "; PID " me " has this file open (fd " tfd[kino[k]] ")" : "")
        shown++
        if (mine && hit == "") { hit = k; hpath = (path != "" ? path : fpath[me, tfd[kino[k]]]) }
    }
    if (8  < shown) printf "(and %d more)\n", shown - 8
    if (!shown) print "none held by another process"
    cst = c_st; gsub(/PID/, me, cst)
    if (waits) { k = waits; printf "#V S\tit waits for a file lock: PID %s is queued in /proc/locks for a %s %s lock on %s:%s, so it sleeps until the holder releases it. Wrong if the queue entry disappears while it stays slow.\t%s\n", me, sname(kty[waits], "VALUE"), sname(kmo[waits], "VALUE"), kdev[k], sname(kino[k], "VALUE"), cst; print "#Y lock" }
    else if (hit != "") { k = hit; h = kpid[k]
        printf "#V S\ta file lock held by another process: %s (PID %s%s) holds a %s %s lock on %s, a file PID %s has open (fd %s). A process that retries the lock and sleeps between tries shows only sleep (hrtimer_nanosleep, S state) and no CPU. The holder is the cause. Wrong if strace shows its flock or fcntl calls succeed.\t%s\n", (h in cm ? sname(cm[h], "COMM") : "?"), sname(h, "PID"), (un[h] == "" ? "" : ", " sname(un[h], "UNIT")), sname(kty[k], "VALUE"), sname(kmo[k], "VALUE"), (hpath == "" ? kdev[k] ":" sname(kino[k], "VALUE") : sname(hpath, "FILEPATH")), me, sname(tfd[kino[k]], "VALUE"), cst
        print "#Y lock" }
}'
}
LOCKOUT=$(lockreport)
report() {
    { printf '%s\n' "$S0" | sed 's/^/0 /'; printf '%s\n' "$S1" | sed 's/^/1 /'; printf '%s\n' "$WCH" "$DW" "$DK" "$RO" "$RC"; info; } | awk -v secs="$SECS" -v hz="$HZ" -v pid="$PID" -v uid="$(id -u 2>/dev/null)" -v flock="$(printf '%s\n' "$LOCKOUT" | grep -c '^#Y lock')" -v cg="${cg:-?}" -v cgd="$CGD" \
        -v c_prof="sudo perf record -F 99 -g -p PID -o - -- sleep 8 2>/dev/null | sudo perf report -i - -n --stdio --sort comm,symbol | head -n 50" \
        -v c_ipc="sudo perf stat -e cycles,instructions -p PID -- sleep 5 2>&1 | grep -E 'cycles|instructions'" \
        -v c_thread="sudo perf record -F 99 -g -t TID -o - -- sleep 8 2>/dev/null | sudo perf report -i - -n --stdio | head -n 40" \
        -v c_stack="for t in TIDS; do echo \"== \$t\"; sudo head -n 8 /proc/PID/task/\$t/stack; done" \
        -v c_offcpu="run scripts/offcpu-check.sh PID (run_skill_script, sudo: true)" \
        -v c_strace="sudo timeout 6 strace -f -tt -T -e trace=openat,read -p READER 2>&1 | grep -E 'FILE|<0[.]0[1-9]|<0[.][1-9]|<[1-9]' | tail -n 20" \
        -v c_walk="sudo perf record -a -F 199 -o - -- sleep 6 2>/dev/null | sudo perf report -i - --stdio --sort comm,sym 2>/dev/null | grep -E 'smaps|show_map|walk_page|pagemap|access_remote_vm|ptrace' | head -n 20" \
        -v c_time="time sudo cat FILE > /dev/null" \
        -v c_fork="sudo timeout 60 bpftrace -e 'tracepoint:syscalls:sys_enter_clone,tracepoint:syscalls:sys_enter_clone3 /pid == PID/ { @s[tid] = nsecs; } tracepoint:syscalls:sys_exit_clone,tracepoint:syscalls:sys_exit_clone3 /@s[tid]/ { @fork_ms = hist((nsecs - @s[tid]) / 1000000); delete(@s[tid]); }'" \
        -v mmw='vm_mmap_pgoff|vm_munmap|do_vmi_munmap|do_munmap|mprotect|do_sys_brk|madvise|mremap|do_user_addr_fault|exc_page_fault|lock_mm_and_find_vma|mmap_lock|mmap_read_lock|mmap_write_lock|mm_populate|mmap_pgoff' \
        -v rww='rwsem_down|down_read|down_write' \
        -v fsre='vfs_|ext4_|xfs_|btrfs_|inode_lock|do_truncate|path_openat|filename_create|lookup_slow|do_renameat|do_unlinkat|iterate_dir|_file_write_iter|fsync|fdget_pos|do_mkdirat' \
        -v walkre='^(smaps|smaps_rollup|numa_maps|pagemap|maps|mem|clear_refs)$' \
        -v c_st="sudo timeout 5 strace -f -tt -p PID -e trace=flock,fcntl,openat,nanosleep,clock_nanosleep 2>&1 | tail -n 30" -v c_sys="sudo syscount-bpfcc -p PID -d 8" -v c_rq="sudo runqlat-bpfcc -p PID -m 8 1" \
        -v c_fd="ls /proc/PID/fd | wc -l; grep files /proc/PID/limits" -v qt="'" \
        -v c_lq="ss -ltn 'sport = :PORT'; ss -tan 'sport = :PORT' | awk 'NR > 1 { print \$1 }' | sort | uniq -c" \
        -v c_fz="for i in \$(seq 40); do echo \"\$(date +%T) \$(grep frozen FILE)\"; sleep 1; done | uniq -c -f 1" \
        -v c_who="sudo docker events --since 120s --until 0s 2>/dev/null | grep -E ' (un)?pause ' | tail -n 6; ps -eo pid,etimes,unit,args | grep -E 'pause|freez|thaw|criu|snapshot|backup' | grep -v grep | head -n 10" \
        -v t_frz="docker pause, systemctl freeze, or a backup, snapshot or checkpoint job that writes cgroup.freeze" \
        -v c_ioc="ionice -p PID; ps -o pid,ni,cls,unit,comm -p PID; grep -H . /sys/block/*/queue/scheduler" -v okre='^[A-Za-z0-9._@:/+=-]+$' '
function okv(v) { return v != "" && v ~ okre && v !~ /^-/ && !index("/" v "/", "/../") }
function qv(v, ph) { return okv(v) ? qt v qt : ph }
function sname(v, ph) { return okv(v) ? v : ph }
function pnum(v) { return (v ~ /^[0-9]+$/) ? v : "PID" }
# a numeric socket address from ss -n ([::]:80, *:80, 127.0.0.53%lo:53): shown in text, never put into a command
function saddr(v) { return (v ~ /^[][A-Za-z0-9.:*%_-]+$/ && length(v) < 64) ? v : "ADDRESS" }
function swords(v, ph,   a, n, i, r) { n = split(v, a, " "); r = ""; for (i = 1; i <= n; i++) r = r (i  > 1 ? " " : "") sname(a[i], ph); return r }
function sub_all(text, word, val,   t) { t = text; gsub(word, val, t); return t }
function ncpus(list,   n, parts, i, r) { n = 0; split(list, parts, ","); for (i = 1; i in parts; i++) { if (split(parts[i], r, "-") == 2) n += r[2] - r[1] + 1; else n++ } return n }
($1 == "0" || $1 == "1") && $2 == "T" { t = $1; ut[t, $3] = $5 + $6; sy[t, $3] = $6; mj[t, $3] = $7; mn[t, $3] = $8; if (t == "1") { th[$3] = 1; tn[$3] = $9; tst[$3] = $4 } next }
($1 == "0" || $1 == "1") && $2 == "W" { run[$1, $3] = $4; wt[$1, $3] = $5; next }
($1 == "0" || $1 == "1") && $2 == "Z" { cs[$1, $3, $4] = $5; next }
($1 == "0" || $1 == "1") && $2 == "I" { io[$1, $3] = $4; hasio = 1; next }
($1 == "0" || $1 == "1") && $2 == "G" { gs[$1, $3, $4] = $5; next }
($1 == "0" || $1 == "1") && $2 == "A" { as[$1, $3, $4] = $5; anc[$3] = 1; next }
$1 == "C" { wc[$2] = $3; next }
$1 == "P" { pst = $2; ppid = $3; nice = $4; nth = $5; age = $6; comm = $7; next }
$1 == "Q" { pcomm = $2; next }
$1 == "L" { allowed = $2; next }
$1 == "R" { rsskb = $2; next }
$1 == "MS" { mst[$2] = $3; next }
$1 == "K" { k = $2; $1 = ""; $2 = ""; sub(/^ */, ""); sub(/ *$/, ""); lim[k] = $0; next }
$1 == "B" { if ($4 != "max") plim[$2, $3] = $4 " " $5; next }
$1 == "F" { nfd = $2; nsock = $3; fdlim = $4; next }
$1 == "N" { ncpu = $2; next }
$1 == "DW" { nd++; dwc[$4]++; next }
$1 == "DK" { f = ($4 ~ /^\[/) ? $5 : $4; sub(/\+0x.*/, "", f); if (f == "" || f == "__schedule" || f == "schedule") next; nf[$2]++; fr[$2, nf[$2]] = f; ftid[$2] = $3; next }
$1 == "RO" { if (($2, $4, $5) in rs) next; rs[$2, $4, $5] = 1; ro[$4, $5]++; if ($3 == "d") rod[$4, $5]++; next }
$1 == "RC" { rcm[$2] = substr($0, length($1 " " $2 " ") + 1); next }
$1 == "E" { ptekb = $2; next }
$1 == "SN" { nsamp = $2; nscan = $3; ndscan = $4; next }
($1 == "0" || $1 == "1") && $2 == "NT" { nt[$1, $3] = $4; next }
$1 == "LS" { if (!($4 in lq)) { nls++; lso[nls] = $4 } if (lq[$4] + 0 < $2 + 0) lq[$4] = $2 + 0; lb[$4] = $3 + 0; next }
$1 == "LO" { if (($3, $4) in slo) next; slo[$3, $4] = 1; nlo[$3]++; if ($2 + 0 == 0) elo[$3]++; next }
$1 == "FZ" { nfz = $2 + 0; next }
$1 == "CH" { if ($2 == "0") { ch0[$3] = 1; next } if (($3 in ch0) || ($3 in chn)) next; chn[$3] = 1; nnew++; if (nnew  <= 3) chl = chl (chl == "" ? "" : ", ") sname(substr($0, length($1 " " $2 " " $3 " ") + 1), "COMM") " (PID " pnum($3) ")"; next }
$1 == "J" { iocl = $2; next }
$1 == "M" { for (i = 2; i <= NF; i++) { n = length($i); for (j = 1; j <= n; j++) { c = substr($i, j, 1); sc[c]++; tsamp++ } } next }
END {
    for (t in th) { d = (ut[1, t] - ut[0, t]) / hz / secs * 100; if (!((0, t) in ut)) d = 0; tc[t] = d; cpu += d; scpu += (sy[1, t] - sy[0, t]) / hz / secs * 100
        w = ((0, t) in wt) ? (wt[1, t] - wt[0, t]) / 1000000 / secs : 0; tw[t] = w; wait += w; r = ((0, t) in run) ? (run[1, t] - run[0, t]) / 1000000 / secs : 0; runms += r
        tv[t] = (cs[1, t, "vol"] - cs[0, t, "vol"]) / secs; tnv[t] = (cs[1, t, "non"] - cs[0, t, "non"]) / secs; vol += tv[t]; nvol += tnv[t]
        majr += (mj[1, t] - mj[0, t]) / secs; minr += (mn[1, t] - mn[0, t]) / secs }
    print "=== process " pid " (" comm ") over " secs " s ==="
    printf "state %s, threads %d, started %d s ago, parent %s (%s), nice %s, cpus allowed %s, RSS %d MB, cgroup %s\n", pst, nth, age, ppid, pcomm, nice (iocl == "" ? "" : ", I/O class " iocl), (allowed == "" ? "?" : allowed), rsskb / 1024, cg
    printf "CPU %.0f%% (sys %.0f%%; 100%% = one CPU); waits for a CPU %.0f ms/s while running %.0f ms/s; context switches voluntary %.0f/s, nonvoluntary %.0f/s; faults major %.0f/s, minor %.0f/s\n", cpu, scpu, wait, runms, vol, nvol, majr, minr
    dsh = tsamp ? 100 * sc["D"] / tsamp : 0
    if (tsamp) printf "thread states over %d samples in %d s (%d thread-samples): running R %.0f%%, sleeping S %.0f%%, blocked D %s%%, other %.0f%%\n", nsamp, secs, tsamp, 100 * sc["R"] / tsamp, 100 * sc["S"] / tsamp, ((dsh == 0 || 10 <= dsh) ? sprintf("%.0f", dsh) : sprintf("%.1f", dsh)), 100 * (tsamp - sc["R"] - sc["S"] - sc["D"]) / tsamp
    if (hasio) printf "I/O: read %.2f MB/s, write %.2f MB/s\n", (io[1, "r"] - io[0, "r"]) / secs / 1000000, (io[1, "w"] - io[0, "w"]) / secs / 1000000
    else if (uid == "0") print "I/O: no counters (the process exited during the sample)"
    else print "I/O: needs sudo (/proc/PID/io of another user is unreadable)"
    if (nfd + 0) printf "open fds %d of limit %s (sockets %d)\n", nfd, fdlim, nsock; else if (uid == "0") print "open fds: none readable (the process exited during the sample); limit " fdlim; else print "open fds: needs sudo (/proc/PID/fd of another user is unreadable); limit " fdlim
    if (nls) {
        for (i = 1; i <= nls && i <= 3; i++) { a = lso[i]; printf "listens on %s: accept queue %d of %d (ss -ltn Recv-Q of Send-Q)\n", saddr(a), lq[a], lb[a]
            if (fl == "" || lq[fl] / (lb[fl] + 1) < lq[a] / (lb[a] + 1)) fl = a }
        act = (nt[1, "ActiveOpens"] - nt[0, "ActiveOpens"]) / secs; pas = (nt[1, "PassiveOpens"] - nt[0, "PassiveOpens"]) / secs
        ovf = (nt[1, "ListenOverflows"] - nt[0, "ListenOverflows"]) / secs
        if ((1, "ActiveOpens") in nt) printf "host TCP over %d s: %.1f connections/s opened by local clients (TcpActiveOpens), %.1f/s established to listeners (TcpPassiveOpens), %.1f/s refused at a full accept queue (ListenOverflows)\n", secs, act, pas, ovf
    }
    print "\n=== threads by CPU (wait = runnable, not running) ==="
    nw = 0; for (t in wc) if (wc[t] != "" && wc[t] != "0") nw++
    for (n = 0; n < 8; n++) { b = ""; for (t in th) if (!(t in sh) && (b == "" || tc[b] + 0 < tc[t] + 0)) b = t
        if (b == "") break; sh[b] = 1; if (!n) { ht = b; htc = tc[b] }
        printf "%s %s %.0f%%, wait %.0f ms/s, state %s, switches vol %.0f/s non %.0f/s, wchan %s\n", b, tn[b], tc[b], tw[b], tst[b], tv[b], tnv[b], (wc[b] == "" ? "?" : wc[b]) }
    print "\n=== where the threads wait (wchan, grouped) ==="
    if (nw) { for (t in wc) if (wc[t] != "" && wc[t] != "0") g[wc[t]]++
        for (n = 0; n < 6; n++) { b = ""; for (w in g) if (!(w in gsh) && (b == "" || g[b] + 0 < g[w] + 0)) b = w; if (b == "") break; gsh[b] = 1; printf "%d %s\n", g[b], b } }
    else if (uid == "0") print "wchan reads 0 for every thread: this kernel hides it; read /proc/PID/task/TID/stack instead"
    else print "needs sudo: wchan reads 0 for a process of another user (the verdict below gives sudo commands that read stacks)"
    # threads caught in D state, by wchan; waits in the memory-map path (or rwsem waits whose stacks show no file
    # code) are waits for its memory-map lock (mmap_lock)
    if (nd) {
        printf "\n=== threads caught in D state: %d of %d thread-samples (%.1f%%), by wchan ===\n", nd, tsamp, 100 * nd / tsamp
        for (n = 0; n < 5; n++) { b = ""; for (w in dwc) if (!(w in dgs) && (b == "" || dwc[b] + 0 < dwc[w] + 0)) b = w; if (b == "") break; dgs[b] = 1
            printf "%d %s\n", dwc[b], ((b == "0" || b == "?") ? "(wchan unreadable: needs root)" : b) }
        for (k = 1; k in nf; k++) { s = ""; for (i = 1; i <= nf[k]; i++) s = s ";" fr[k, i]
            if (s ~ mmw) smm++; else if (s ~ fsre) sfs++
            if (!(s in stseen) && nst < 2) { stseen[s] = 1; nst++; t = ""; for (i = 1; i <= nf[k] && i <= 7; i++) t = t (1 < i ? " <- " : "") fr[k, i]; printf "kernel stack of thread %s: %s\n", ftid[k], t } }
        for (w in dwc) { if (w == "0" || w == "?") continue
            if (w ~ mmw || (w ~ rww && !(sfs && !smm))) { nmm += dwc[w]; if (mw == "" || dwc[mw] < dwc[w]) mw = w }
            else if (ow == "" || dwc[ow] < dwc[w]) ow = w }
        if (!nmm && smm && !sfs) { nmm = nd; mw = "?" }
    }
    mm = (3 <= nmm || (2 <= nmm && tsamp <= 100 * nmm))
    # other processes that had its /proc files open; the likeliest holder reads a file whose read walks its memory
    printf "\n=== other processes with files of /proc/%s open (%d scans, %d right after a D catch) ===\n", pid, nscan, ndscan
    for (n = 0; n < 6; n++) { b = ""; for (rq in ro) if (!(rq in rsh) && (b == "" || ro[b] + rod[b] * 1000 < ro[rq] + rod[rq] * 1000)) b = rq; if (b == "") break; rsh[b] = 1
        split(b, z, SUBSEP); f = z[2]; sub(/.*[\/]/, "", f)
        dn = ((z[1] in rcm) ? rcm[z[1]] : "?"); gsub(/[ \t]/, "_", dn)
        printf "%s (PID %s) %s: in %d of %d scans, %d of %d right after a D catch\n", dn, z[1], z[2], ro[b], nscan, rod[b] + 0, ndscan
        if (bk == "" && f ~ walkre) bk = b }
    if (!n) print "none seen" (uid == "0" ? "" : " (needs sudo: the fd lists of other users are unreadable)")
    print "\n=== cgroup limits (" cg ") ==="
    printf "cpu.max %s; memory.max %s, memory.high %s, memory.current %s; pids %s of %s; io.max %s\n", (("cpu.max") in lim ? lim["cpu.max"] : "-"), (("memory.max") in lim ? lim["memory.max"] : "-"), (("memory.high") in lim ? lim["memory.high"] : "-"), (("memory.current") in lim ? lim["memory.current"] : "-"), (("pids.current") in lim ? lim["pids.current"] : "-"), (("pids.max") in lim ? lim["pids.max"] : "-"), (("io.max") in lim && lim["io.max"] != "" ? lim["io.max"] : "none")
    for (k in plim) { split(k, kk, SUBSEP); printf "parent %s sets %s %s\n", kk[1], kk[2], plim[k] }
    # throttling of the cgroup itself or a parent
    dp = gs[1, "cpu.stat", "nr_periods"] - gs[0, "cpu.stat", "nr_periods"]; dt = gs[1, "cpu.stat", "nr_throttled"] - gs[0, "cpu.stat", "nr_throttled"]
    du = (gs[1, "cpu.stat", "throttled_usec"] - gs[0, "cpu.stat", "throttled_usec"]) / 1000 / secs; tg = cg; tq = lim["cpu.max"]
    for (a in anc) { ap = as[1, a, "nr_periods"] - as[0, a, "nr_periods"]; at = as[1, a, "nr_throttled"] - as[0, a, "nr_throttled"]
        if (5 <= ap && (dp  < 5 || dt / dp  < at / ap)) { dp = ap; dt = at; du = (as[1, a, "throttled_usec"] - as[0, a, "throttled_usec"]) / 1000 / secs; tg = a; tq = plim[a, "cpu.max"] } }
    if (5 <= dp) printf "CPU throttling (%s): %d of %d periods throttled, %.0f ms/s\n", tg, dt, dp, du
    if (nfz) printf "cgroup frozen (cgroup.events frozen 1) in %d of %d samples\n", nfz, nsamp
    p = pid
    if (nfz) { printf "#V S\tits cgroup was frozen in %d of %d samples (about %.1f s of %d s; cgroup.events frozen 1): the cgroup freezer stops every thread in it (they look asleep, state S), so whatever talks to it waits until the thaw. Something freezes it: %s. Name that job and line its runs up with the stalls. Wrong if the frozen seconds do not match the slow requests.\t%s\n", nfz, nsamp, nfz * secs / (nsamp ? nsamp : 1), secs, t_frz, sub_all(c_fz, "FILE", qv(cgd "/cgroup.events", "CGROUP"))
        printf "#V N\twho freezes it: %s\n", c_who }
    hotq = (ht != "" && 90 <= htc && !(5 <= dp && 0.1 <= dt / dp)); mrg = 0
    if (hotq && fl != "" && 8 <= lb[fl] && (0.9 * lb[fl] <= lq[fl] || (0 < ovf && 0.5 * lb[fl] <= lq[fl]))) { mrg = 1
        printf "#V S\tone thread is saturated, and its accept queue is full: thread %s (%s) uses %.0f%% of one CPU (the process %.0f%% with %d threads), and %d of %d connections wait on %s%s.%s A bigger backlog would only make the queue longer. Two causes fit: the thread is stuck on or slowed by its own work (the CONFIRM shows what it runs; strace -p on it for 5 s without accept() calls means it is stuck), or more connections arrive than its clients have requests, because they time out and retry (local clients opened %.1f connections/s, TcpActiveOpens over %d s: compare with their request rate and their timeout and retry settings). Wrong if the thread is idle while the queue stays full.\t%s\n", pnum(ht), sname(tn[ht], "COMM"), htc, cpu, nth, lq[fl], lb[fl], saddr(fl), (0 < ovf ? sprintf(" (%.1f attempts/s refused at the full queue, ListenOverflows)", ovf) : ""), (nlo[fl] ? sprintf(" %d other sockets listen on %s too (SO_REUSEPORT), %d of them with an empty queue: the kernel hashes a share of new connections to each socket whether or not its process accepts, so the share of this socket waits here while the others are served.", nlo[fl], saddr(fl), elo[fl]) : ""), act, secs, sub_all(c_thread, "TID", pnum(ht)) }
    else if (fl != "" && 8 <= lb[fl] && (0.9 * lb[fl] <= lq[fl] || (0 < ovf && 0.5 * lb[fl] <= lq[fl]))) { port = fl; sub(/.*:/, "", port); if (port !~ /^[0-9]+$/) port = "PORT"
        printf "#V S\tits accept queue is full: %d of %d connections wait on %s%s. Connections arrive faster than it accepts them: local clients opened %.1f connections/s (TcpActiveOpens) and %.1f/s were established to listeners (TcpPassiveOpens), host-wide over %d s. A connection at the back waits for the whole queue, so its client may time out first and retry: the server then works on requests nobody waits for, and each retry adds a connection. Compare connections/s with the request rate of its clients and their timeout and retry settings.%s Wrong if the queue is empty while it is slow.\t%s\n", lq[fl], lb[fl], saddr(fl), (0 < ovf ? sprintf(", and %.1f attempts/s are refused at the full queue (ListenOverflows)", ovf) : ""), act, pas, secs, (nlo[fl] ? sprintf(" %d other sockets listen on %s too (SO_REUSEPORT), %d of them with an empty queue: the kernel hashes a share of new connections to each socket whether or not its process accepts, so a process that stops accepting strands its share here.", nlo[fl], saddr(fl), elo[fl]) : ""), sub_all(c_lq, "PORT", port) }
    else if (nls) printf "#V X\tfull accept queue - %d of %d connections wait on %s\n", lq[fl], lb[fl], saddr(fl)
    if (5 <= dp && 0.1 <= dt / dp) { thr = 1; printf "#V S\tthe CPU quota of cgroup %s (cpu.max %s) throttles it: %d of %d periods throttled (%.0f%%), %.0f ms of stall per second, while the process uses %.0f%% CPU. Wrong if nr_throttled stops rising while it is slow.\tcat %s/cpu.stat; sleep 5; cat %s/cpu.stat\n", sname(tg, "CGROUP"), swords(tq, "VALUE"), dt, dp, 100 * dt / dp, du, cpu, qv(tg == cg ? cgd : "/sys/fs/cgroup" tg, "CGROUP"), qv(tg == cg ? cgd : "/sys/fs/cgroup" tg, "CGROUP") }
    else if (5 <= dp) printf "#V X\tCPU quota - %s throttled in %d of %d periods\n", sname(tg, "CGROUP"), dt, dp
    else printf "#V X\tCPU quota - no active cpu.max on %s or its parents\n", sname(cg, "CGROUP")
    if (mrg) ;
    else if (ht != "" && 90 <= htc && !thr) printf "#V S\tone thread does the work: thread %s (%s) uses %.0f%% of one CPU while the process uses %.0f%% with %d threads; work serialized on that thread (often the lock holder others wait for). Wrong if the other threads are idle by design.\t%s\n", pnum(ht), sname(tn[ht], "COMM"), htc, cpu, nth, sub_all(c_thread, "TID", pnum(ht))
    else if (ht != "") printf "#V X\tsingle hot thread - the busiest thread, %s, uses %.0f%% of one CPU\n", pnum(ht), htc
    cap = ncpu; if (allowed != "") cap = ncpus(allowed); if (tq ~ /^[0-9]/) { split(tq, q, " "); if (q[1] / q[2] < cap) cap = q[1] / q[2] }
    if (!thr && 1.5 <= cap && 90 * cap <= cpu) printf "#V S\tit uses all the CPU it may: %.0f%% of %.1f CPUs allowed; the time goes into its own code. Busy is not the same as working: instructions per cycle (IPC) under about 0.5 in a hot loop mean the CPUs mostly wait for memory or for cache lines that other threads hold. Wrong if the profile shows mostly spinning or idle loops.\t%s; %s\n", cpu, cap, sub_all(c_prof, "PID", p), sub_all(c_ipc, "PID", p)
    if (100 <= wait && runms * 0.25 <= wait && !thr) printf "#V S\tit waits for a CPU: %.0f ms/s runnable but not running, against %.0f ms/s running (schedstat); other work competes for its CPUs. Wrong if run-queue latency for the PID stays under 1 ms.\t%s\n", wait, runms, sub_all(c_rq, "PID", p)
    else printf "#V X\twaiting for a CPU - %.0f ms/s runnable against %.0f ms/s running\n", wait, runms
    # user-space lock: several busy threads that together use about one CPU while most of them sleep in futex wait
    nb = 0; bsum = 0; nfx = 0; bvol = 0; for (t in th) if (2 <= tc[t]) { nb++; bsum += tc[t]; bvol += tv[t]; if (wc[t] ~ /futex/) nfx++ }
    ssh = tsamp ? sc["S"] / tsamp : 0
    if (!thr && 3 <= nb && 60 <= bsum && bsum <= 150 && 2 <= cap && nb * 0.75 <= cap && 0.6 <= ssh && wait  < 100 && (nb <= 2 * nfx || (nw == 0 && 20 * nb <= bvol))) {
        lock = 1
        printf "#V S\tits threads serialize on a user-space lock: %d threads together use %.0f%% CPU, about one CPU, although %.0f CPUs are allowed; %s, each switches about %.0f times/s voluntarily, and none waits for a CPU (%.0f ms/s). Adding threads adds no throughput: one lock (or one shared resource) lets one thread run at a time. Wrong if the off-CPU stacks show the threads idle, waiting for work.\t%s\n", nb, bsum, cap, (nw ? nfx " of them sleep in futex wait" : "they sleep " sprintf("%.0f", 100 * ssh) "% of the time (wchan unreadable)"), bvol / nb, wait, sub_all(c_offcpu, "PID", p)
    }
    if (mm) { stk = ""; for (k = 1; k in nf; k++) { s = ""; for (i = 1; i <= nf[k]; i++) s = s ";" fr[k, i]
            if (s ~ mmw) { for (i = 1; i <= nf[k] && i <= 4; i++) stk = stk (1 < i ? " <- " : "") sname(fr[k, i], "VALUE"); break } }
        sz = sprintf("RSS %d MB", rsskb / 1024); if (ptekb != "") sz = sz sprintf(", page tables %d MB, about %.1f million entries", ptekb / 1024, ptekb * 128 / 1000000)
        what = sprintf("its threads wait for their own memory-map lock (mmap_lock): %d of %d thread-samples (%.1f%%) caught in D in %s%s; a short stall repeated is enough for a bad p99.", nmm, tsamp, 100 * nmm / tsamp, sname(mw, "VALUE"), (stk == "" ? "" : " (stack " stk ")"))
        if (bk != "") { split(bk, z, SUBSEP); fp = (okv(z[2]) ? z[2] : "/proc/" p "/")
            c = sub_all(c_strace, "READER", pnum(z[1])); c = sub_all(c, "FILE", fp)
            printf "#V S\t%s Likely holder: %s (PID %s) had %s open in %d of %d scans (%d of %d right after a D catch); producing it walks the page tables of PID %s (%s) while holding that lock for reading, so its mmap, munmap and page faults wait until the walk ends. Wrong if strace shows its reads of that file take under 1 ms or do not repeat with the stalls.\t%s\n", what, sname(rcm[z[1]], "COMM"), pnum(z[1]), sname(z[2], "FILEPATH"), ro[bk], nscan, rod[bk] + 0, ndscan, p, sz, c
            printf "#V N\tone read of that file takes about as long as one stall: %s\n", sub_all(c_time, "FILE", (okv(z[2]) ? z[2] : "/proc/" p "/smaps")) }
        else {
            printf "#V S\t%s The holder is its own threads (mmap, munmap, mprotect, brk, page faults) or another process walking its memory: a reader of /proc/%s/smaps, numa_maps, pagemap or maps, or a debugger or profiler (ptrace, process_vm_readv); with %s one smaps walk takes long. No other process had its /proc files open in %d scans. Wrong if the profile shows no page-table walk (smaps, walk_page, pagemap) in another process.\t%s\n", what, p, sz, nscan, c_walk
            printf "#V N\thow long its own mmap, munmap and page faults wait in total: %s\n", sub_all(c_offcpu, "PID", p) } }
    else if (bk != "") { split(bk, z, SUBSEP)
        printf "#V N\t%s (PID %s) reads %s (%d of %d scans): producing it holds the memory-map lock of PID %s while it walks the page tables (RSS %d MB); if its p99 has bursts, time one read: %s\n", sname(rcm[z[1]], "COMM"), pnum(z[1]), sname(z[2], "FILEPATH"), ro[bk], nscan, p, rsskb / 1024, sub_all(c_time, "FILE", (okv(z[2]) ? z[2] : "/proc/" p "/smaps")) }
    if (iocl == "idle" && (3 <= nd || (hasio && 0 < io[1, "r"] - io[0, "r"] + io[1, "w"] - io[0, "w"]))) printf "#V S\tit runs in the idle I/O class (ionice): the mq-deadline and bfq schedulers dispatch an idle-class request only while no other request is queued, so its I/O stalls whenever another process uses the same disk, however fast the disk is (threads in D state in %s%% of samples). The class comes from its unit (IOSchedulingClass=idle) or its launcher (ionice -c 3). Wrong if no other process does I/O on its disk (scripts/disk-check.sh) or the scheduler of its disk is none or kyber.\t%s\n", ((dsh == 0 || 10 <= dsh) ? sprintf("%.0f", dsh) : sprintf("%.1f", dsh)), sub_all(c_ioc, "PID", p)
    else if (iocl != "") printf "#V X\tidle I/O class - its I/O class is %s (ionice -p)%s\n", iocl, (iocl == "idle" ? ", but it did no I/O in the sample" : "")
    if (20 <= dsh) { tids = ""; k = 0; for (t in th) if (tst[t] == "D" && k  < 4) { tids = tids (k ? " " : "") t; k++ }
        if (tids == "") for (t in th) if (k  < 2) { tids = tids (k ? " " : "") t; k++ }
        c = sub_all(c_stack, "TIDS", tids); c = sub_all(c, "PID", p)
        printf "#V S\tits threads are blocked in D state %.0f%% of the time: they wait on I/O or a kernel lock, not on CPU. Wrong if the stacks show short waits on a fast disk.\t%s\n", dsh, c
        print "#V N\tscripts/blocked-check.sh (who holds what these threads wait for)" }
    else if (!mm && 3 <= nd) printf "#V N\tits threads block briefly in D state: %d of %d thread-samples (%.1f%%), most in %s; short kernel waits that repeat can explain a bad p99 with a low median: measure them with %s\n", nd, tsamp, 100 * nd / tsamp, (ow == "" ? "an unreadable wchan (run it as root)" : sname(ow, "VALUE")), sub_all(c_offcpu, "PID", p)
    else if (!mm) printf "#V X\tblocked I/O or kernel locks - threads in D state in %.0f%% of samples\n", dsh
    if (("memory.max") in lim && lim["memory.max"] ~ /^[0-9]/) { pm = 100 * lim["memory.current"] / lim["memory.max"]; de = gs[1, "memory.events", "max"] - gs[0, "memory.events", "max"]; dk = gs[1, "memory.events", "oom_kill"] - gs[0, "memory.events", "oom_kill"]
        msb = ("anon" in mst) ? sprintf("; it holds anon %d MB, page cache %d MB, of which shmem/tmpfs %d MB, against an RSS of %d MB for this process", mst["anon"] / 1048576, mst["file"] / 1048576, mst["shmem"] / 1048576, rsskb / 1024) : ""
        if (90 <= pm && lim["memory.current"] <= 2 * mst["shmem"] && 4096 * rsskb <= mst["shmem"]) printf "#V S\tits cgroup is at memory.max (%.0f%% used, memory.events max +%d in %d s), and most of it is shared memory, not process memory: shmem/tmpfs %d MB of %d MB, while the RSS of this process is %d MB. Files in /dev/shm or another tmpfs inside the container count against memory.max and stay until someone deletes them, even after the process that wrote them exits; the kernel then evicts the page cache of the service, which re-reads from disk. Look inside the container (its /dev/shm, not the host one), name the files and what left them, and remove them or fix the cleanup. Wrong if shmem is small next to memory.current.\tgrep -w -e anon -e file -e shmem %s/memory.stat; ls -la /proc/%s/root/dev/shm; nsenter -t %s -m df -h -t tmpfs\n", pm, de, secs, mst["shmem"] / 1048576, lim["memory.current"] / 1048576, rsskb / 1024, qv(cgd, "CGROUP"), p, p
        else if (90 <= pm && 0 < de + dk) printf "#V S\tits cgroup is at memory.max: %.0f%% used, memory.events max +%d, oom_kill +%d in %d s%s; the kernel reclaims or kills inside it. Wrong if the events stop while it is slow.\tcat %s/memory.events; sleep 5; cat %s/memory.events\n", pm, de, dk, secs, msb, qv(cgd, "CGROUP"), qv(cgd, "CGROUP")
        else printf "#V X\tcgroup memory limit - %.0f%% of memory.max used, events max +%d\n", pm, de }
    if (("pids.max") in lim && lim["pids.max"] ~ /^[0-9]/ && 90 * lim["pids.max"] <= 100 * lim["pids.current"]) printf "#V S\tits cgroup is at pids.max: %s of %s tasks; new threads and processes fail to start. Wrong if pids.current drops below the limit while it is slow.\tcat %s/pids.max %s/pids.current %s/pids.events\n", lim["pids.current"], lim["pids.max"], qv(cgd, "CGROUP"), qv(cgd, "CGROUP"), qv(cgd, "CGROUP")
    if (nfd + 0 && fdlim ~ /^[0-9]/ && 90 * fdlim <= 100 * nfd) printf "#V S\tit is out of file descriptors: %d open of the limit %d; new connections and files fail (EMFILE). Wrong if the count stays below the limit.\t%s\n", nfd, fdlim, sub_all(c_fd, "PID", p)
    else if (nfd + 0) printf "#V X\tfd limit - %d open of %s\n", nfd, fdlim
    if (2097152 <= rsskb) { fsz = sprintf("RSS %d MB", rsskb / 1024); if (ptekb != "") fsz = fsz sprintf(", page tables %d MB, about %.1f million entries", ptekb / 1024, ptekb * 128 / 1000000)
        if (nnew) printf "#V S\tit forks while it is large (%s): %d new child process(es) in %d s: %s. fork() copies the page tables of the whole process and marks its memory copy-on-write while the forking thread stops, so each fork stalls it (tens to hundreds of ms at this size), and copy-on-write faults slow it while the child lives. A periodic snapshot or save that forks gives a periodic stall. Wrong if the timed forks take under 5 ms (the timer traces clone for 60 s: low overhead).\t%s\n", fsz, nnew, secs, chl, sub_all(c_fork, "PID", p)
        else printf "#V N\tit is large (%s): if it forks (a periodic snapshot, save or helper), each fork stops it while its page tables are copied; time its forks: %s\n", fsz, sub_all(c_fork, "PID", p) }
    if (!lock && !flock && tsamp && 90 * tsamp <= 100 * sc["S"] && cpu  < 2) printf "#V N\tit sleeps (S %.0f%%) and uses no CPU: if it retries a lock or polls, strace shows the failing calls (EAGAIN) and the sleeps between them: %s\n", 100 * sc["S"] / tsamp, sub_all(c_st, "PID", p)
    if (!lock && !flock && !mm && cpu  < 50 && dsh  < 20 && !thr && wait  < 100) printf "#V N\tits threads are mostly asleep (S %.0f%%): measure where they wait: %s, then playbooks/threads-and-locks.md; syscall mix: %s\n", (tsamp ? 100 * sc["S"] / tsamp : 0), sub_all(c_offcpu, "PID", p), sub_all(c_sys, "PID", p)
}'
}
OUT=$(report; printf '%s\n' "$LOCKOUT" | grep -v '^#Y ')
case "$OUT" in *"#V "*) ;; *) echo "proc-check: the analysis failed (see the error above); nothing is concluded"; exit 1 ;; esac
printf '%s\n' "$OUT" | grep -v '^#V '
verdict "$(printf '%s\n' "$OUT" | sed -n 's/^#V //p')" "no CPU, wait, blocking or limit check passed its threshold for PID $PID over $SECS s."
}
{ (main "$@"); echo "$TOK EXIT $?"; } | inert
