#!/bin/sh
# offcpu-check.sh - one process: where its threads wait while off CPU, from their kernel and user stacks, grouped by
# what they wait for: its memory-map lock (mmap_lock), another kernel lock, a user lock (futex), the disk, a socket,
# a CPU (preempted), or nothing (idle by design: sleep, epoll, poll, accept, pipe reads).
# Safety group 2: one bounded BPF trace (BCC offcputime, this PID only) for SECONDS (default 8) plus its start-up;
# overhead grows with the process's context-switch rate. Needs root. It is never wrapped in a timeout of the same
# length (that kills it before it prints): a timeout, if present, is only a backstop that sends SIGINT after 60 s.
# Usage: sh offcpu-check.sh PID [seconds]      (2 to 10)
# Ends with === verdict ===: SUSPECT, CONFIRM, EXCLUDED, NOT CHECKED, NEXT.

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
case "$PID" in ''|*[!0-9]*) echo "usage: sh offcpu-check.sh PID [seconds]" >&2; exit 2 ;; esac
SECS="${2:-8}"
case "$SECS" in ''|*[!0-9]*) echo "seconds must be a number" >&2; exit 2 ;; esac
[ "$SECS" -lt 2 ] && SECS=2
[ "$SECS" -gt 10 ] && SECS=10
P="${EVIDENCE_PROC:-/proc}"
BCC=/usr/share/bcc/tools
D="$P/$PID"
[ -r "$D/stat" ] || { echo "no process $PID (it may have exited)"; exit 1; }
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
COMM=$(head -n 1 "$D/comm" 2>/dev/null | tr ' \t' '__')
NTH=$(awk '$1 == "Threads:" { print $2 }' "$D/status" 2>/dev/null)
case "$NTH" in ''|*[!0-9]*|0) NTH=1 ;; esac
HZ=$(getconf CLK_TCK 2>/dev/null)
case "$HZ" in ''|*[!0-9]*) HZ=100 ;; esac
# CPU ticks the process has used (user + system) and the voluntary switches of its threads, read before and after
# the trace: threads that sleep on futexes and wake many times a second while the process is busy are queued behind
# a lock; an idle pool uses no CPU and stays asleep.
vsw() { cat "$D"/task/*/status 2>/dev/null | awk '$1 == "voluntary_ctxt_switches:" { n += $2 } END { printf "%d", n }'; }
# each thread's time runnable but not running (schedstat, ns): the average over all threads hides one starved thread
rqw() { awk '{ n = split(FILENAME, a, "/"); print a[n - 1], $2 }' "$D"/task/*/schedstat 2>/dev/null; }
ticks() { awk '{ i = length($0); while (0 < i && substr($0, i, 1) != ")") i--; split(substr($0, i + 2), f, " "); print f[12] + f[13] }' "$D/stat" 2>/dev/null; }
FALLBACK="scripts/proc-check.sh $PID (run_skill_script, sudo: true) samples its thread states 20 times a second and reads the kernel stacks of threads caught in D state"
have() { command -v "$1" >/dev/null 2>&1; }
T=""
if have offcputime-bpfcc; then T=offcputime-bpfcc
elif have offcputime; then T=offcputime
elif [ -x /usr/share/bcc/tools/offcputime ]; then T=/usr/share/bcc/tools/offcputime
fi
if [ -z "$T" ]; then
    printf '=== off-CPU stacks of PID %s (%s) ===\nno offcputime tool: not offcputime-bpfcc, offcputime or %s/offcputime (package bpfcc-tools or bcc-tools)\n' "$PID" "$COMM" "$BCC"
    verdict "U	off-CPU stacks - no BPF tool (offcputime) is installed; installing bpfcc-tools is a change (group 3): propose it
N	$FALLBACK" "nothing was traced."
    exit 0
fi
if [ "$(id -u 2>/dev/null)" != "0" ]; then
    printf '=== off-CPU stacks of PID %s (%s) ===\nneeds root: BPF tracing needs root\n' "$PID" "$COMM"
    verdict "U	off-CPU stacks - it ran without root: run it as root (run_skill_script with sudo: true)
N	$FALLBACK" "nothing was traced."
    exit 0
fi
# offcputime prints when its duration ends (or on SIGINT): an outer timeout is only a backstop well after that
# (each tool is named in full: a command is never taken from a variable)
K0=$(ticks); W0=$(vsw); Q0=$(rqw)
if have timeout; then
    case "$T" in
        offcputime-bpfcc) RAW=$(timeout -s INT -k 10 60 offcputime-bpfcc -f -d -p "$PID" "$SECS" 2>&1) ;;
        offcputime) RAW=$(timeout -s INT -k 10 60 offcputime -f -d -p "$PID" "$SECS" 2>&1) ;;
        *) RAW=$(timeout -s INT -k 10 60 /usr/share/bcc/tools/offcputime -f -d -p "$PID" "$SECS" 2>&1) ;;
    esac
else
    case "$T" in
        offcputime-bpfcc) RAW=$(offcputime-bpfcc -f -d -p "$PID" "$SECS" 2>&1) ;;
        offcputime) RAW=$(offcputime -f -d -p "$PID" "$SECS" 2>&1) ;;
        *) RAW=$(/usr/share/bcc/tools/offcputime -f -d -p "$PID" "$SECS" 2>&1) ;;
    esac
fi
K1=$(ticks); W1=$(vsw); Q1=$(rqw)
WPS=$(awk -v a="${W0:-0}" -v b="${W1:-0}" -v n="$NTH" -v s="$SECS" 'BEGIN { printf "%.0f", (b - a) / n / s }')
TW=$({ printf '%s\n' "$Q0" | sed 's/^/0 /'; printf '%s\n' "$Q1" | sed 's/^/1 /'; } | awk -v s="$SECS" '$1 == "0" { a[$2] = $3; next } $1 == "1" && ($2 in a) { d = ($3 - a[$2]) / 1000000 / s; if (m == "" || m + 0 < d) { m = d; t = $2 } } END { if (m == "") print "0 -"; else printf "%.0f %s\n", m, t }')
PCPU=$(awk -v a="${K0:-0}" -v b="${K1:-0}" -v hz="$HZ" -v s="$SECS" 'BEGIN { printf "%.0f", (b - a) / hz / s * 100 }')
OUT=$(printf '%s\n' "$RAW" | awk -v pid="$PID" -v comm="$COMM" -v secs="$SECS" -v nth="$NTH" -v tool="${T##*/}" -v pcpu="$PCPU" -v wps="$WPS" -v tww="${TW%% *}" -v twt="${TW##* }" \
    -v re_mmw='rwsem_down|down_read|down_write|lock_mm_and_find_vma|mmap_lock|mmap_read_lock|mmap_write_lock' \
    -v re_mmp='mmap|munmap|mprotect|_brk|madvise|mremap|do_user_addr_fault|exc_page_fault|do_page_fault|lock_mm_and_find_vma|mm_populate' \
    -v re_klock='rwsem_|mutex_lock|__mutex|down_read|down_write|__down|rt_mutex|percpu_rwsem|osq_lock' \
    -v re_io='io_schedule|blk_|folio_wait|wait_on_page|__lock_page|bit_wait_io|jbd2|wait_on_buffer' \
    -v re_futex='futex_wait|futex_q_lock' \
    -v re_ulock='pthread_mutex_lock|lll_lock_wait|pthread_rwlock|pthread_spin|sem_wait|mutex_lock|Mutex|lock_slow' \
    -v re_cpu='preempt_schedule|irqentry_exit|exit_to_user_mode|_cond_resched|schedule_user|retint_kernel' \
    -v re_idle='nanosleep|epoll_wait|ep_poll|do_sys_poll|do_poll|do_select|core_sys_select|sys_poll|sys_ppoll|pselect|accept|pipe_read|pipe_wait|eventfd_read|do_wait|kernel_wait4|sigsuspend|sigtimedwait|sys_pause|n_tty_read|inotify_read|signalfd_read|timerfd_read|io_getevents|wait_for_completion_interruptible' \
    -v re_net='sk_wait_data|sk_stream_wait|sk_wait_event|tcp_recvmsg|tcp_sendmsg|inet_recvmsg|unix_stream_read|udp_recvmsg|skb_recv|sock_recvmsg|sock_sendmsg|inet_wait_for_connect|unix_wait_for_peer|__sys_recv|__sys_send' \
    -v re_sched='^(finish_task_switch|__schedule|schedule)([.].*)?$' -v okre='^[A-Za-z0-9._@:/+=-]+$' \
    -v c_walk="sudo perf record -a -F 199 -o - -- sleep 6 2>/dev/null | sudo perf report -i - --stdio --sort comm,sym 2>/dev/null | grep -E 'smaps|show_map|walk_page|pagemap|access_remote_vm|ptrace' | head -n 20" \
    -v c_stack="for i in \$(seq 40); do for t in /proc/PID/task/*; do grep -q 'State:.D' \$t/status && sudo head -n 5 \$t/stack; done; sleep 0.05; done 2>/dev/null | sort | uniq -c | sort -rn | head -n 12" \
    -v c_prof="sudo perf record -F 99 -g -p PID -o - -- sleep 8 2>/dev/null | sudo perf report -i - -n --stdio --no-children --sort symbol 2>/dev/null | head -n 40" \
    -v c_tq="chrt -p TID; grep Cpus_allowed_list /proc/TID/status; ps -L -o tid,cls,rtprio,psr,pcpu,comm -p PID; cat /proc/sys/kernel/sched_rt_runtime_us" -v c_bio="sudo biolatency-bpfcc -D 8 1" -v c_rq="sudo runqlat-bpfcc -p PID -m 8 1" '
function okv(v) { return v != "" && v ~ okre && v !~ /^-/ && !index("/" v "/", "/../") }
function sname(v, ph) { return okv(v) ? v : ph }
function sub_all(text, word, val,   t) { t = text; gsub(word, val, t); return t }
# the stack without the scheduler frames at its end, as "thread: last user frames / last kernel frames"
function short(st, dl,   n, a, i, k, u, kk, kb) { n = split(st, a, ";"); k = n
    while (1 < k && a[k] ~ re_sched) k--
    u = ""; if (dl) for (i = (dl - 2 < 2 ? 2 : dl - 2); i < dl; i++) u = u (u == "" ? "" : ";") a[i]
    kb = dl ? dl + 1 : 2; kk = ""; for (i = (k - 2 < kb ? kb : k - 2); i <= k; i++) kk = kk (kk == "" ? "" : ";") a[i]
    return a[1] ": " (u == "" ? "" : u " / ") kk }
# a folded stack: "thread;user frames;-;kernel frames MICROSECONDS"
NF  < 2 || $NF !~ /^[0-9]+$/ || !index($0, ";") { if (nmsg  < 3 && $0 != "") msg[++nmsg] = $0; next }
{ us = $NF; st = substr($0, 1, length($0) - length($NF) - 1); n = split(st, a, ";"); dl = 0
    for (i = 2; i <= n; i++) if (a[i] == "-") dl = i
    ku = ""; kn = ""; for (i = 2; i <= n; i++) if (i != dl) { if (dl && i  < dl) ku = ku ";" a[i]; else kn = kn ";" a[i] }
    if (!dl) ku = kn
    if (kn ~ re_mmw && kn ~ re_mmp) c = "mmap"
    else if (kn ~ re_klock) c = "klock"
    else if (kn ~ re_io) c = "io"
    else if (kn ~ re_futex) c = (ku ~ re_ulock) ? "ulock" : "futex"
    else if (kn ~ re_cpu) c = "cpu"
    else if (kn ~ re_idle) c = "idle"
    else if (kn ~ re_net) c = "net"
    else c = "other"
    tot[c] += us; ns[c]++; all += us; nst++
    if (c == "mmap" && mtop  < us) { mtop = us; mfr = ""; for (i = n; (dl ? dl : 1)  < i && mfr == ""; i--) if (a[i] ~ re_mmp) mfr = a[i] }
    if (c == "klock" && ktop  < us) { ktop = us; kfr = ""; kcl = ""; for (i = n; (dl ? dl : 1)  < i; i--) if (a[i] ~ re_klock) { kfr = a[i]; kcl = a[i - 1] } }
    if (c == "other" && otop  < us) { otop = us; ofr = ""; for (i = n; 1  < i && ofr == ""; i--) if (a[i] !~ re_sched) ofr = a[i] }
    if (c != "idle") { nb++; bus[nb] = us; bst[nb] = short(st, dl); bcl[nb] = c } }
END {
    split("mmap klock ulock futex io cpu net other idle", order, " ")
    lab["mmap"] = "memory-map lock (mmap_lock)"; lab["klock"] = "other kernel lock (rwsem, mutex)"; lab["ulock"] = "user lock (futex under a mutex)"
    lab["futex"] = "futex wait (condition variable, join, park)"; lab["io"] = "disk I/O"; lab["cpu"] = "waiting for a CPU (preempted)"
    lab["net"] = "socket or network"; lab["other"] = "other"; lab["idle"] = "idle by design (sleep, epoll, poll, accept, pipe)"
    ts = nth * secs
    printf "=== off-CPU time of PID %s (%s), %d threads, %d s (%s -f -d -p %s %d) ===\n", pid, comm, nth, secs, tool, pid, secs
    if (!nst) { print "no stacks recorded"; for (i = 1; i <= nmsg; i++) print "tool said: " msg[i]
        printf "#V U\toff-CPU stacks - %s printed no stacks (see what it said above); not retried\n", tool; exit }
    printf "off CPU %.0f ms in total = %.0f ms per thread-second (1000 = always off CPU); %d distinct stacks; meanwhile the process used %d%% CPU (100%% = one CPU) and each thread went to sleep about %d times/s\n", all / 1000, all / 1000 / ts, nst, pcpu, wps
    print "\n=== by wait type: ms in total, ms per thread-second, stacks ==="
    for (i = 1; i in order; i++) { c = order[i]; printf "%s: %.0f ms, %.1f ms/s, %d\n", lab[c], tot[c] / 1000, tot[c] / 1000 / ts, ns[c] }
    print "\n=== top non-idle stacks: ms, thread: last user frames / last kernel frames ==="
    for (k = 0; k  < 5; k++) { b = 0; for (i = 1; i <= nb; i++) if (!(i in sh) && (!b || bus[b]  < bus[i])) b = i; if (!b) break; sh[b] = 1
        printf "%.0f ms %s [%s]\n", bus[b] / 1000, bst[b], bcl[b] }
    if (!k) print "none: every stack is idle by design"
    for (i = 1; i <= nmsg; i++) print "tool said: " msg[i]
    p = pid; mms = tot["mmap"] / 1000; kms = tot["klock"] / 1000
    if (20 <= mms && ts <= mms) printf "#V S\tits threads wait for their own memory-map lock (mmap_lock): %.0f ms in %d s, %.1f ms per thread-second, in %d stacks (the longest under %s); a short stall repeated is enough for a bad p99. The holder is its own threads (mmap, munmap, mprotect, brk, page faults) or another process walking its memory: a reader of /proc/%s/smaps, numa_maps, pagemap or maps, or a debugger or profiler (ptrace, process_vm_readv); scripts/proc-check.sh %s lists other processes with its /proc files open. Wrong if the profile shows no page-table walk in another process and its own mmap calls are rare.\t%s\n", mms, secs, mms / ts, ns["mmap"], sname(mfr, "VALUE"), p, p, c_walk
    else printf "#V X\tmemory-map lock (mmap_lock) waits - %.0f ms in %d s\n", mms, secs
    if (20 <= kms && ts <= kms) { printf "#V S\tits threads wait for a kernel lock: %.0f ms in %d s, %.1f ms per thread-second, in %d stacks (the longest in %s under %s); short waits that repeat can explain a bad p99. Wrong if the stacks of its blocked threads show no lock.\t%s\n", kms, secs, kms / ts, ns["klock"], sname(kfr, "VALUE"), sname(kcl, "VALUE"), sub_all(c_stack, "PID", p)
        print "#V N\tscripts/blocked-check.sh (who holds what these threads wait for)" }
    else printf "#V X\tother kernel locks - %.0f ms in %d s\n", kms, secs
    fms = tot["futex"] / 1000 / ts
    if (20 <= tot["ulock"] / 1000 / ts) printf "#V S\tits threads wait for a user-space lock: %.0f ms per thread-second in futex waits under a mutex or rwlock; a holder that keeps the lock long stalls the rest. Wrong if the profile shows the holder does little work inside the lock.\t%s\n", tot["ulock"] / 1000 / ts, sub_all(c_prof, "PID", p)
    else if (100 <= fms && 50 <= pcpu && 10 <= wps) printf "#V S\tits threads queue behind a user-space lock: they sleep on futexes %.0f ms per thread-second and wake about %d times/s each, while the process uses %d%% CPU. Threads that have work but keep going back to sleep take turns on one lock or one shared resource (the stacks carry no lock symbol, so the lock is not named here); an idle pool would stay asleep and use no CPU. The profile shows what the running thread does while the others wait. Wrong if the threads hand work to each other by design (a queue between stages).\t%s\n", fms, wps, pcpu, sub_all(c_prof, "PID", p)
    else if (100 <= fms) printf "#V U\tuser locks - %.0f ms per thread-second in futex waits without a lock symbol (the process uses %d%% CPU, each thread sleeps about %d times/s): an idle pool, a condition variable or a lock, not decided from these stacks\n", fms, pcpu, wps
    else printf "#V X\tuser locks - %.1f ms per thread-second in futex waits under a mutex, %.1f in other futex waits\n", tot["ulock"] / 1000 / ts, fms
    if (100 <= fms && !(50 <= pcpu && 10 <= wps && tot["ulock"] / 1000 / ts < 20)) printf "#V N\tits threads wait on futexes %.0f ms per thread-second (condition variables, joins or locks without symbols; idle pools wait here too): playbooks/threads-and-locks.md tells a lock from an idle pool\n", fms
    if (50 <= tot["io"] / 1000 / ts) { printf "#V S\tits threads wait for disk I/O: %.0f ms per thread-second (io_schedule, page or buffer waits). Wrong if the disk latency histogram stays under a few ms.\t%s\n", tot["io"] / 1000 / ts, c_bio
        print "#V N\tscripts/disk-check.sh (which disk, and who else uses it)" }
    else printf "#V X\tdisk I/O waits - %.1f ms per thread-second\n", tot["io"] / 1000 / ts
    if (50 <= tot["cpu"] / 1000 / ts) printf "#V S\tits threads wait for a CPU: preempted %.0f ms per thread-second. Wrong if its run-queue latency stays under 1 ms.\t%s\n", tot["cpu"] / 1000 / ts, sub_all(c_rq, "PID", p)
    else if (50 <= tww && twt ~ /^[0-9]+$/) printf "#V S\tone of its threads waits for a CPU: thread %s waits %.0f ms/s runnable but not running (schedstat), while the average over its %d threads is %.1f ms per thread-second. Look at that thread alone: its scheduling class (a real-time thread can be throttled), its CPU affinity and what else runs on its CPU. Wrong if the run-queue latency of the thread stays under 1 ms.\t%s\n", twt, tww, nth, tot["cpu"] / 1000 / ts, sub_all(sub_all(c_tq, "TID", twt), "PID", p)
    else printf "#V X\twaiting for a CPU - preempted %.1f ms per thread-second, at most %.0f ms/s in any one thread\n", tot["cpu"] / 1000 / ts, tww
    if (100 <= tot["net"] / 1000 / ts) printf "#V N\tits threads wait on sockets %.0f ms per thread-second (a peer, or the network): scripts/tcp-latency-check.sh\n", tot["net"] / 1000 / ts
    if (50 <= otop / 1000 / ts) printf "#V N\tthe longest unclassified wait is in %s (%.0f ms in %d s): read its stack above\n", sname(ofr, "VALUE"), otop / 1000, secs
    printf "#V X\tidle by design - %.0f ms per thread-second in sleep, epoll, poll, accept or pipe reads: waiting for work, not for a resource\n", tot["idle"] / 1000 / ts
}')
case "$OUT" in *"#V "*) ;; *) echo "offcpu-check: the analysis failed (see the error above); nothing is concluded"; exit 1 ;; esac
printf '%s\n' "$OUT" | grep -v '^#V '
verdict "$(printf '%s\n' "$OUT" | sed -n 's/^#V //p')" "no wait type passed its threshold for PID $PID over $SECS s."
}
{ (main "$@"); echo "$TOK EXIT $?"; } | inert
