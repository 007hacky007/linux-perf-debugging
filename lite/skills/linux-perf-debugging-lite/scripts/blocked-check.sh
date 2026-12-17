#!/bin/sh
# blocked-check.sh - threads stuck in D state: how many, on which layer, and which processes could hold that layer.
# Safety group 1: read-only (/proc, /sys, cgroup files, dmesg or journalctl), about 6 s.
# Usage: sh blocked-check.sh
# Two samples 5 s apart. Kernel stacks and other users' I/O counters need root: without it the layer comes from
# sysfs (device-mapper state, disk completions, NFS mounts) and CONFIRM gives the sudo command that reads the stacks.
# Blocked threads are victims; the holder (who froze, suspended, saturates or locks the layer) is the cause.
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
P="${EVIDENCE_PROC:-/proc}"
SYS="${EVIDENCE_SYS:-/sys}"
CGR="${EVIDENCE_CGROUP:-/sys/fs/cgroup}"
SECS=5
HZ=$(getconf CLK_TCK 2>/dev/null)
case "$HZ" in ''|*[!0-9]*) HZ=100 ;; esac
section() { printf '\n=== %s ===\n' "$1"; }
V=""
# A value read from the system goes into a printed command only when it is plain (letters, digits and ._@:/+=-, no
# leading dash, no .. component), and then single-quoted; otherwise a placeholder word stands in for it.
okv() { case "$1" in ''|-*|*[!A-Za-z0-9._@:/+=-]*) return 1 ;; esac; case "/$1/" in */../*) return 1 ;; esac; return 0; }
qv() { if okv "$1"; then printf "'%s'" "$1"; else printf '%s' "$2"; fi; }
sv() { if okv "$1"; then printf '%s' "$1"; else printf '%s' "$2"; fi; }
lead() { V="$V$(printf 'S\t%s\t%s' "$1" "$2" | tr -d '\n')
"; }
excl() { V="$V$(printf 'X\t%s' "$1" | tr -d '\n')
"; }
unchk() { V="$V$(printf 'U\t%s' "$1" | tr -d '\n')
"; }
nxt() { V="$V$(printf 'N\t%s' "$1" | tr -d '\n')
"; }
vprint() {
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
verdict() { vprint "$V" "$1"; }

# The layer a kernel stack (or wchan) waits on: prints "name:hint".
ISROOT=0; [ "$(id -u 2>/dev/null)" = 0 ] && ISROOT=1
layer() {
    # /proc/PID/stack hides the scheduler frames (rwsem_down_write_slowpath and the like): a thread whose top frame is
    # the entry of a file write sleeps on that file's inode lock (i_rwsem) inside it.
    case "${1%% < *}" in
        *_file_write_iter|*_buffered_write_iter|generic_perform_write|__generic_file_write_iter|*_file_buffered_write|generic_file_write_iter)
            echo "inode:the inode lock of one file (i_rwsem): writers to the same file wait for each other"; return ;;
    esac
    case "$1" in
        *refrigerator*|*freezer_trap*|*do_freezer*) echo "cgfrozen:a frozen cgroup (cgroup.freeze 1)" ;;
        *percpu_rwsem*|*sb_start_write*|*sb_start_pagefault*) echo "frozen:a frozen file system (fsfreeze, a snapshot or backup tool)" ;;
        *rpc_*|*nfs*) echo "nfs:an NFS server that does not answer" ;;
        *rq_qos*|*throtl*) echo "throttle:an I/O throttle (io.max) or the block queue" ;;
        *jbd2*) echo "journal:the ext4 journal: its commit waits on the device or a held layer below" ;;
        *balance_dirty*) echo "dirty:dirty-page throttling: writers wait for writeback to the device" ;;
        *mutex*|*rwsem*|*down_read*|*down_write*) echo "lock:a kernel lock: the holder is another task" ;;
        *io_schedule*|*blk_mq*|*submit_bio*) echo "block:the block device: slow, saturated or held below" ;;
        *folio*|*page*|*writeback*) echo "page:page I/O: reads or writeback to the device" ;;
        ''|0) if [ "$ISROOT" = 1 ]; then echo "unknown:no kernel stack (the thread left D or exited)"
              else echo "unknown:needs sudo: kernel stack unreadable (the verdict below gives the stack command)"; fi ;;
        *) echo "other:" ;;
    esac
}
stacks() {
    printf '%s\n' "$GRP" | while read -r cnt pid tid comm; do
        fr=$(head -n 5 "$P/$pid/task/$tid/stack" 2>/dev/null | awk '{ sub(/^[^ ]* /, ""); sub(/[+].*/, ""); printf "%s%s", s, $0; s = " < " }')
        [ -n "$fr" ] || fr=$(cat "$P/$pid/task/$tid/wchan" 2>/dev/null)
        lh=$(layer "$fr"); l=${lh%%:*}; h=${lh#*:}
        echo "L $cnt $l $pid/task/$tid ${fr%% <*}"
        printf '%s %s (%s/%s): %s\n' "$cnt" "$comm" "$pid" "$tid" "${fr:-?}"
        [ -n "$h" ] && printf '    layer: %s\n' "$h"
    done
}
# Threads in D state now: "pid tid comm" (comm last: it may hold spaces).
dthreads() {
    grep -H '' "$P"/[0-9]*/task/[0-9]*/stat 2>/dev/null | awk -v p="$P/" '
index($0, p) == 1 {
    s = substr($0, length(p) + 1)
    if (!match(s, /^[0-9]+\/task\/[0-9]+\/stat:/)) next
    split(substr(s, 1, RLENGTH), id, "/"); line = substr(s, RLENGTH + 1)
    i = length(line); while (0 < i && substr(line, i, 1) != ")") i--
    if (i == 0 || split(substr(line, i + 2), f, " ") < 20) next
    if (f[1] == "D") print id[1], id[3], substr(line, index(line, "(") + 1, i - index(line, "(") - 1)
}'
}
# Every process: "P pid ppid state age_s comm".
procs() {
    up=$(awk '{ print int($1) }' "$P/uptime" 2>/dev/null)
    grep -H '' "$P"/[0-9]*/stat 2>/dev/null | awk -v p="$P/" -v up="${up:-0}" -v hz="$HZ" '
index($0, p) == 1 {
    s = substr($0, length(p) + 1)
    if (!match(s, /^[0-9]+\/stat:/)) next
    pid = substr(s, 1, RLENGTH - 6); line = substr(s, RLENGTH + 1)
    i = length(line); while (0 < i && substr(line, i, 1) != ")") i--
    if (i == 0 || split(substr(line, i + 2), f, " ") < 20) next
    print "P", pid, f[2], f[1], int(up - f[20] / hz), substr(line, index(line, "(") + 1, i - index(line, "(") - 1)
}'
}
# Bytes read plus written per process, where readable: "I pid bytes".
iobytes() {
    grep -H -E '^(read|write)_bytes:' "$P"/[0-9]*/io 2>/dev/null | awk -v p="$P/" '
index($0, p) == 1 { s = substr($0, length(p) + 1); split(s, a, "/"); split(s, b, " "); t[a[1]] += b[2] }
END { for (k in t) print "I", k, t[k] }'
}
# Whole disks, device-mapper, md and loop devices: "K dev completed inflight io_ticks_ms io_ms".
diskio() {
    [ -r "$P/diskstats" ] && awk '{ print "K", $3, $4 + $8, $12, $13, $7 + $11 }' "$P/diskstats"
}

D0=$(dthreads); K0=$(diskio); IO0=$(iobytes)
sleep "$SECS"
D1=$(dthreads); K1=$(diskio); IO1=$(iobytes); PR=$(procs)
N0=$(printf '%s' "$D0" | grep -c .)
N1=$(printf '%s' "$D1" | grep -c .)
# Stuck: the same thread in D state in both samples.
STUCK=$( { printf '%s\n' "$D0" | sed 's/^/A /'; printf '%s\n' "$D1" | sed 's/^/B /'; } | awk '$1 == "A" { a[$3] = 1; next } $1 == "B" && ($3 in a) { $1 = ""; print substr($0, 2) }')
NS=$(printf '%s' "$STUCK" | grep -c .)

section "threads in D state (two samples $SECS s apart)"
echo "first sample $N0, second sample $N1, the same thread in both (stuck): $NS"
GRP=""
if [ "$NS" -gt 0 ]; then
    GRP=$(printf '%s\n' "$STUCK" | awk '{ c = $0; sub(/^[0-9]+ [0-9]+ /, "", c); n[c]++; if (!(c in t)) t[c] = $1 " " $2 }
END { for (c in n) print n[c], t[c], c }' | sort -rn | head -n 5)
    echo "count, command, one pid/tid:"
    printf '%s\n' "$GRP" | awk '{ c = $0; sub(/^[0-9]+ [0-9]+ [0-9]+ /, "", c); printf "  %d %s %s/%s\n", $1, c, $2, $3 }'
fi

# The kernel stack names the layer each group waits on (root only; wchan reads 0 without it).
STK=""
if [ -n "$GRP" ]; then
    section "where they wait (top kernel frames of one thread per command)"
    STK=$(stacks)
    printf '%s\n' "$STK" | grep -v '^L '
fi
LAYERS=$(printf '%s\n' "$STK" | sed -n 's/^L //p')
SAMPLE=$(printf '%s\n' "$LAYERS" | awk 'NF && $3 ~ /^[0-9]+[\/]task[\/][0-9]+$/ { printf " %s", $3 }')
case "$LAYERS" in *unknown*) NOSTACK=1 ;; *) NOSTACK="" ;; esac
TOPLAYER=$(printf '%s\n' "$LAYERS" | awk '$2 != "unknown" && $2 != "other" { n[$2] += $1 } END { for (l in n) if (b < n[l]) { b = n[l]; w = l }; print w }')

section "storage layers"
SUSP=""; NDM=0
for d in "$SYS"/block/dm-*; do
    [ -r "$d/dm/name" ] || continue
    NDM=$((NDM + 1))
    nm=$(cat "$d/dm/name" 2>/dev/null); s=$(cat "$d/dm/suspended" 2>/dev/null)
    printf '%s (%s): suspended %s, in flight (reads writes) %s\n' "${d##*/}" "$nm" "${s:-?}" "$(cat "$d/inflight" 2>/dev/null)"
    [ "$s" = 1 ] && SUSP="$SUSP $(sv "$nm" DEVICE)(${d##*/})"
done
[ "$NDM" -eq 0 ] && echo "device-mapper: none"
MDBAD=""
if [ -r "$P/mdstat" ] && grep -q '^md' "$P/mdstat"; then
    grep -E '^md|blocks' "$P/mdstat" | head -n 8
    MDBAD=$(awk '/^md/ { d = $1 } /\[U*_[U_]*\]/ { print d; exit }' "$P/mdstat")
fi
NNFS=$(awk '$3 ~ /^nfs/ { n++; print "nfs mount:", $2, "from", $1 } END { if (!n) print "nfs mounts: none" }' "$P/mounts" 2>/dev/null)
printf '%s\n' "${NNFS:-nfs mounts: unknown (no $P/mounts)}"
case "$NNFS" in *"nfs mount:"*) HASNFS=1 ;; *) HASNFS="" ;; esac
IOMAX=""; IODIRS=""; CGFROZEN=""; CGFQ=""; CGFT=""; IOQ=""
for d in "$CGR"/*/ "$CGR"/*/*/ "$CGR"/*/*/*/ "$CGR"/*/*/*/*/; do
    [ "$(cat "${d}cgroup.freeze" 2>/dev/null)" = 1 ] && CGFROZEN="$CGFROZEN ${d%/}" && CGFQ="$CGFQ $(qv "${d%/}" CGROUP)" && CGFT="$CGFT $(sv "${d%/}" CGROUP)"
    [ -s "${d}io.max" ] || continue
    l=$(head -n 3 "${d}io.max" 2>/dev/null | tr '\n' ' ')
    [ -n "$l" ] && IOMAX="$IOMAX  ${d%/}: $l
" && IODIRS="$IODIRS ${d%/}" && IOQ="$IOQ $(qv "${d%/}" CGROUP)"
done
if [ -n "$IOMAX" ]; then echo "io.max limits:"; printf '%s' "$IOMAX" | head -n 6; else echo "io.max limits: none"; fi
[ -n "$CGFROZEN" ] && echo "frozen cgroups (cgroup.freeze 1):$CGFROZEN"

section "disks over $SECS s (completed I/O, in flight, util, await)"
DSUM=$(printf '%s\n%s\n' "$K0" "$K1" | awk -v secs="$SECS" -v susp="$SUSP" -v okre='^[A-Za-z0-9._@:/+=-]+$' '
$1 != "K" { next }
{ d = $2; if (d ~ /^z?ram/) next
  whole = d !~ /[0-9]$/ || d ~ /^nvme[0-9]+n[0-9]+$/ || d ~ /^dm-[0-9]+$/ || d ~ /^md[0-9]+$/ || d ~ /^mmcblk[0-9]+$/ || d ~ /^loop[0-9]+$/
  if (!whole) next
  if (d in c0) { c1[d] = $3; f1[d] = $4; u1[d] = $5; m1[d] = $6 } else { c0[d] = $3; f0[d] = $4; u0[d] = $5; m0[d] = $6; o[++n] = d } }
END {
    for (k = 1; k <= n; k++) {
        d = o[k]; if (!(d in c1)) continue
        dc = c1[d] - c0[d]; util = 100 * (u1[d] - u0[d]) / (secs * 1000); aw = dc ? (m1[d] - m0[d]) / dc : 0
        if (d ~ /^loop/ && dc == 0 && f1[d] == 0) continue
        printf "%s: completed %d (%.1f/s), in flight %d, util %.1f%%, await %.1f ms\n", d, dc, dc / secs, f1[d], util, aw
        if (d !~ /^loop/ && d !~ /^dm-/ && d !~ /^md/) tot += dc
        if (mu == "" || mu + 0 < util) { mu = util; md = d }; if (ma + 0 < aw) ma = aw
        if (0 < f0[d] && 0 < f1[d] && dc == 0 && !index(susp, "(" d ")")) stuck = stuck " " (d ~ okre ? d : "DEVICE") "(" f1[d] " in flight)"
    }
    printf "SUM %d %.1f %s %.1f%s\n", tot, mu, (md == "" ? "-" : md), ma, stuck
}')
printf '%s\n' "$DSUM" | grep -v '^SUM '
DTOT=$(printf '%s\n' "$DSUM" | awk '$1 == "SUM" { print $2 + 0 }'); DTOT=${DTOT:-0}
DUTIL=$(printf '%s\n' "$DSUM" | awk '$1 == "SUM" { print $3 + 0 }')
DDEV=$(printf '%s\n' "$DSUM" | awk '$1 == "SUM" { print $4 }'); DDEV=${DDEV:--}
DAWAIT=$(printf '%s\n' "$DSUM" | awk '$1 == "SUM" { print $5 + 0 }')
DSTUCKDEV=$(printf '%s\n' "$DSUM" | awk '$1 == "SUM" { $1 = $2 = $3 = $4 = $5 = ""; sub(/^ */, ""); print }')
[ "$DDEV" = "-" ] && echo "(no disk counters in $P/diskstats)"

# Who could hold the layer: tools that freeze, suspend or snapshot, their children, and the heaviest I/O issuers.
# Processes in D state are victims, not holders; our own process tree and its ancestors are left out.
section "candidate holders"
CAND=$(printf '%s\n%s\n%s\n' "$PR" "$(printf '%s\n' "$IO0" | sed 's/^I /J /')" "$IO1" | awk -v me="$$" -v secs="$SECS" '
$1 == "P" { np++; pp[$2] = $3; st[$2] = $4; age[$2] = $5; c = $0; sub(/^P [0-9]+ [0-9]+ [^ ]+ -?[0-9]+ /, "", c); cm[$2] = c; next }
$1 == "J" { b0[$2] = $3; next }
$1 == "I" { if ($2 in b0) { r = ($3 - b0[$2]) / secs; if (0 < r) io[$2] = r }; nio++; next }
function hold(c) {
    c = tolower(c)
    if (c == "") return 0
    if (index(c, "backup") || index(c, "snapshot") || index(c, "freeze")) return 1
    return index(" fsfreeze xfs_freeze dmsetup lvm lvcreate lvremove lvconvert lvextend lvresize lvreduce lvchange vgchange pvmove cryptsetup snapper timeshift borg restic rsync rsnapshot duplicity xfsdump partclone dd tar veeamagent bacula-fd bareos-fd mysqldump mariadb-dump pg_dump pg_basebackup mongodump xtrabackup mariabackup ", " " c " ")
}
END {
    for (p in pp) { a = p; for (k = 0; k < 12 && a != "" && a != "0"; k++) { if (a == me) mine[p] = 1; a = pp[a] } }
    a = me; for (k = 0; k < 12 && a != "" && a != "0"; k++) { mine[a] = 1; a = pp[a] }
    for (p in pp) {
        if ((p in mine) || pp[p] == 2 || p == 2 || st[p] == "D") continue
        why = ""
        if (hold(cm[p])) why = "name"
        else if (hold(cm[pp[p]])) why = "child of " cm[pp[p]] " (" pp[p] ")"
        else if (hold(cm[pp[pp[p]]])) why = "grandchild of " cm[pp[pp[p]]] " (" pp[pp[p]] ")"
        if (why != "") { printf "C %s %s state %s, started %d s ago, parent %s (%s); why: %s\n", p, cm[p], st[p], age[p], cm[pp[p]], pp[p], why; nc++ }
    }
    if (!nc) print "C - none by name that is not blocked itself (fsfreeze, dmsetup, lvm, snapshot or backup tools)"
    for (k = 1; k <= 3; k++) { bp = ""; for (p in io) if (bp == "" || io[bp] + 0 < io[p] + 0) bp = p
        if (bp == "") break; printf "O %s %s %.1f MB/s read+write\n", bp, cm[bp], io[bp] / 1000000; delete io[bp] }
    printf "R %d %d\n", nio, np
}')
CALL=$(printf '%s\n' "$CAND" | grep '^C ' | sort -k 2,2n)
NCAND=$(printf '%s\n' "$CALL" | grep -c '^C [0-9]')
CLIST=$(printf '%s\n' "$CALL" | head -n 8)
printf '%s\n' "$CLIST" | sed -n 's/^C - /  by name: /p; s/^C \([0-9]*\) /  by name: \1 /p'
[ "$NCAND" -gt 8 ] && echo "  (and $((NCAND - 8)) more by name)"
set -- $(printf '%s\n' "$CAND" | sed -n 's/^R //p')
NIO=${1:-0}; NPROC=${2:-0}
echo "heaviest I/O issuers over $SECS s (from /proc/PID/io):"
printf '%s\n' "$CAND" | sed -n 's/^O /  /p' | grep . || echo "  none moved data, or none readable"
if [ "$NIO" -lt "$NPROC" ]; then
    if [ "$ISROOT" = 1 ]; then echo "  ($((NPROC - NIO)) of $NPROC processes started or exited during the sample: no I/O counters for them)"
    else echo "  needs sudo: I/O counters of $((NPROC - NIO)) of $NPROC processes are unreadable without root"; fi
fi
CPIDS=$(printf '%s\n' "$CLIST" | awk '$1 == "C" && $2 ~ /^[0-9]+$/ { printf "%s%s", s, $2; s = "," }')
CNAMES=$(printf '%s\n' "$CLIST" | awk -v okre='^[A-Za-z0-9._@:/+=-]+$' '$1 == "C" && $2 ~ /^[0-9]+$/ { printf "%s%s (%s)", s, ($3 ~ okre && $3 !~ /^-/ ? $3 : "COMM"), $2; s = ", " }')
TOPIO=$(printf '%s\n' "$CAND" | awk -v okre='^[A-Za-z0-9._@:/+=-]+$' '$1 == "O" && $2 ~ /^[0-9]+$/ { print ($3 ~ okre && $3 !~ /^-/ ? $3 : "COMM") " (" $2 ", " $4 " MB/s)"; exit }')

section "kernel messages (hung tasks, NFS, I/O errors, freeze)"
# dmesg that succeeds but prints nothing means an empty (cleared) ring buffer, not missing rights.
KMSG=""; KSRC=""
if KMSG=$(dmesg 2>/dev/null); then KSRC=dmesg
elif KMSG=$(journalctl -k -n 400 --no-pager -q 2>/dev/null) && [ -n "$KMSG" ]; then KSRC=journalctl
fi
if [ -n "$KMSG" ]; then
    printf '%s\n' "$KMSG" | grep -iE 'blocked for more than|not responding|hung_task|I/O error|timed out|freez|thaw|suspend' | tail -n 6 | cut -c 1-160 | grep . || echo "none of these in the kernel log ($KSRC)"
elif [ -n "$KSRC" ] || [ "$ISROOT" = 1 ]; then
    echo "the kernel log is empty (cleared since boot): nothing to read"
else
    echo "needs sudo: dmesg and journalctl -k are not readable here (or not installed)"
fi
case "$KMSG" in *"not responding"*) NFSMSG=1 ;; *) NFSMSG="" ;; esac

DDEVS=$(sv "$DDEV" DEVICE)
# Verdict: blocked threads are a symptom; each SUSPECT names the layer and who could hold it.
STACKCMD="for t in$SAMPLE; do echo \"== \$t\"; sudo head -n 8 /proc/\$t/stack; done"
PSCMD="${CPIDS:+ps -o pid,ppid,etimes,stat,args -p $CPIDS}"
WHO="${CNAMES:+candidates by name: $CNAMES}"
[ "$NCAND" -gt 8 ] && WHO="$WHO and $((NCAND - 8)) more"
WHO="${WHO:-no freeze, snapshot or backup tool runs by name (the tool may have exited, as fsfreeze -f does at once): find the job or unit that started it near the onset}"
if [ "$NS" -eq 0 ]; then
    if [ "$N0" -eq 0 ] && [ "$N1" -eq 0 ]; then
        excl "blocked tasks - 0 threads in D state in two samples $SECS s apart"
        nxt "nothing is blocked now; if it comes and goes run scripts/intermittent-check.sh"
        verdict "no thread is in D state; this class does not apply right now."
    else
        excl "stuck tasks - no thread stayed in D state for $SECS s ($N0 then $N1 threads, short I/O waits)"
        nxt "scripts/disk-check.sh (short D waits come with disk load)"
        verdict "threads enter D state only briefly ($N0 then $N1, none in both samples): normal I/O waits, nothing held."
    fi
    exit 0
fi
if [ -n "$SUSP" ]; then
    lead "device-mapper:$SUSP is suspended (dm/suspended = 1) while $NS threads stay in D state: I/O to it waits until it is resumed. The cause is whoever suspended it (dmsetup suspend, LVM snapshot, a backup job); $WHO. Wrong if dmsetup info shows State ACTIVE." \
        "sudo dmsetup info${PSCMD:+; $PSCMD}"
else
    [ "$NDM" -gt 0 ] && excl "suspended device-mapper device - none of $NDM is suspended (dm/suspended 0)"
    [ "$NDM" -eq 0 ] && excl "suspended device-mapper device - no device-mapper devices"
fi
if [ -n "$CGFROZEN" ]; then
    lead "a frozen cgroup:$CGFT has cgroup.freeze 1, so its tasks stop until it is thawed. The cause is whoever froze it (a container runtime pause, systemd freeze, a job). Wrong if the stuck threads are not in that cgroup." \
        "cat$(for g in $CGFQ; do printf ' %s/cgroup.freeze %s/cgroup.procs' "$g" "$g"; done)"
fi
if [ "$TOPLAYER" = frozen ]; then
    lead "a frozen file system: the stuck threads wait in percpu_rwsem / sb_start_write, which is where writes park while a file system is frozen. The cause is the process or job that froze it (fsfreeze -f, a snapshot or backup tool) and has not thawed it; $WHO. Wrong if the stacks show io_schedule on a busy disk instead." \
        "${PSCMD:-$STACKCMD}"
elif [ "$TOPLAYER" = nfs ] || { [ -n "$HASNFS" ] && [ -n "$NFSMSG" ]; }; then
    lead "an NFS server that does not answer: the stuck threads wait in rpc/nfs frames or the kernel log says 'not responding'. Wrong if the server answers (rpcinfo or a ping to it) and the stacks show no nfs frames." \
        "sudo dmesg -T | grep -iE 'nfs|not responding' | tail -n 10; grep nfs /proc/mounts"
elif [ "$TOPLAYER" = throttle ] && [ -n "$IOMAX" ]; then
    lead "an io.max limit: the stuck threads wait in the block throttle (rq_qos or blk-throttle) and a cgroup sets io.max. Wrong if that cgroup's io.stat grows well below its io.max." \
        "for g in$IOQ; do echo \"== \$g\"; cat \"\$g\"/io.max \"\$g\"/io.stat; done"
elif [ "$TOPLAYER" = inode ]; then
    IPIDS=$(printf '%s\n' "$STUCK" | awk '$1 ~ /^[0-9]+$/ { if (!($1 in s)) { s[$1] = 1; n++; if (n  <= 8) printf "%s%s", c, $1; c = " " } }')
    lead "an inode lock: $NS threads stay blocked at the entry of a file write ($(sv "$(printf '%s\n' "$LAYERS" | awk '$2 == "inode" { print $4; exit }')" VALUE)), above the disk, which is not busy ($DDEVS util $DUTIL%, await $DAWAIT ms). That is where a writer sleeps on the inode lock (i_rwsem) of the file it writes: writers to one file serialize behind the one holding it. The cause is many writers, or one slow writer, on one file. Wrong if the threads write to different files." \
        "for p in $IPIDS; do sudo ls -l /proc/\$p/fd; done | awk '/ -> \// { print \$NF }' | sort | uniq -c | sort -rn | head -n 5"
elif [ "$TOPLAYER" = lock ]; then
    p1=$(printf '%s\n' "$GRP" | awk 'NR == 1 { print ($2 ~ /^[0-9]+$/) ? $2 : "PID" }')
    lead "a kernel lock: the stuck threads wait in a mutex or rwsem, so another task holds it. The holder is a task that is running or itself waiting on I/O. Wrong if the waker stacks show no single holder." \
        "sudo timeout 10 offwaketime-bpfcc -f -p $p1 8 | tail -n 20"
fi
[ -z "$HASNFS" ] && excl "NFS - no NFS mounts"
if [ -n "$DSTUCKDEV" ]; then
    lead "I/O stuck in a device or driver: $DSTUCKDEV, and it completed 0 I/Os in $SECS s. Requests reach the device and never come back (multipath with no path, a hung disk or controller). Wrong if the kernel log shows no errors, timeouts or resets." \
        "sudo dmesg -T | grep -iE 'error|timeout|reset|multipath' | tail -n 20"
elif awk -v u="$DUTIL" -v a="$DAWAIT" -v t="$DTOT" 'BEGIN { exit !(80 <= u + 0 || (50 <= a + 0 && 5 <= t + 0)) }'; then
    lead "the disk under them is saturated or slow: $DDEVS util $DUTIL%, await up to $DAWAIT ms over $SECS s. The cause is whoever issues that I/O${TOPIO:+ (heaviest readable issuer: $TOPIO)}, or a slow device. Wrong if the stuck threads' stacks show a freeze or a lock instead." \
        "sudo pidstat -d 1 5 | grep -E 'Average|kB_rd'"
    nxt "scripts/disk-check.sh (the disk is busy: name the issuer)"
elif [ "$DTOT" -le "$SECS" ] && [ -z "$SUSP$CGFROZEN" ] && case "$TOPLAYER" in frozen|nfs|lock|throttle|cgfrozen|inode) false ;; *) true ;; esac; then
    lead "the I/O is held above the disks: $NS threads stayed in D state for $SECS s while the disks completed $DTOT I/Os (util $DUTIL%) with nothing stuck in flight, so no disk is slow; a layer above them holds the writes (a frozen file system, a held lock or a queued layer). $WHO. Wrong if the stacks show io_schedule on a busy disk." \
        "$STACKCMD${PSCMD:+; $PSCMD}"
    excl "slow or saturated disk - busiest $DDEVS util $DUTIL%, await $DAWAIT ms, $DTOT I/Os completed in $SECS s"
elif awk -v u="$DUTIL" -v a="$DAWAIT" 'BEGIN { exit !(u + 0  < 50 && a + 0  < 20) }'; then
    excl "slow or saturated disk - busiest $DDEVS util $DUTIL%, await $DAWAIT ms over $SECS s (every device, dm and md included)"
else
    unchk "slow or saturated disk - busiest $DDEVS util $DUTIL%, await up to $DAWAIT ms over $SECS s: between the thresholds; run scripts/disk-check.sh"
fi
[ -z "$IOMAX" ] && excl "io.max throttle - no cgroup sets io.max"
[ -n "$MDBAD" ] && lead "a degraded md array: $(sv "$MDBAD" DEVICE) in /proc/mdstat shows a missing member ([U_]). Wrong if the stuck threads do not use that array." "cat /proc/mdstat; sudo mdadm --detail $(qv "/dev/$MDBAD" DEVICE)"
if [ -n "$NOSTACK" ] && [ "$TOPLAYER" = "" ]; then
    nxt "read the kernel stacks (they name the layer): $STACKCMD"
fi
verdict "$NS threads stay in D state, but no layer check passed its threshold: read their kernel stacks with sudo to name the layer."
}
{ (main "$@"); echo "$TOK EXIT $?"; } | inert
