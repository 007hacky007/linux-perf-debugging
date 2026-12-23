#!/bin/sh
# guard.sh - checks a shell command before an agent runs it, for the linux-perf-debugging skill.
# It only reads the command as text; it never runs it.
#
#   sh guard.sh check 'COMMAND'   prints "allow", "deny: REASON" or "ask: REASON"
#   sh guard.sh hook              Claude Code PreToolUse hook: reads the hook JSON on stdin
#   sh guard.sh hook-deny-only    the same for agents without an "ask" decision (Codex): ask becomes deny
#   sh guard.sh mark              hook on Skill calls and prompts: switches the guard on for the session when the
#                                 linux-perf-debugging skill is used
#   sh guard.sh hook-if-active    the hook, only in sessions switched on (deny-only: hook-if-active deny-only)
#   sh guard.sh unmark            switches it off for the session (by hand; markers expire after 7 days unused)
#   sh guard.sh log-if-active     PostToolUse hook: in sessions switched on, logs each command and its output
#   sh guard.sh log-summary       Stop hook: tells the user how many commands were logged and where
#
# Rules:
#   1. A tracing or profiling command (perf record/top/trace/stat, bpftrace, BCC tools, strace, ltrace, tcpdump,
#      trace-cmd record, perf-tools) must stop within LPD_MAX_TRACE_SECONDS (default 10): `timeout N`, a final
#      `sleep N` for perf and trace-cmd, or the tool's own duration (`runqlat 10 1`, `offcputime 10`, `-d 10`,
#      bpftrace `interval:s:10 { exit(); }`). Otherwise: deny.
#   2. When a command traces, everything it writes goes to a pipe, /tmp, /var/tmp, /dev/null or a directory made
#      with mktemp in the same command; perf record and trace-cmd record need -o. Otherwise: deny.
#   3. Commands that change a system (sysctl -w, writes under /proc/sys, /sys, /etc or /boot, systemctl start/
#      stop/restart/set-property, kill, tc/ip/nft/iptables changes, package installs, kubectl and docker changes
#      or exec, mount, dmsetup changes, perf probe, reboot) need the user's explicit approval: ask.
# Commands given to ssh, sh -c, su -c, eval, xargs, nsenter, setsid, chroot, flock, watch and find -exec are checked
# too; an outer timeout bounds the command inside, except across ssh (it stops only the local ssh) and around watch.
# Heuristic, not a sandbox: it reads the usual forms, and the skill's rules still apply to everything else.

LIMIT="${LPD_MAX_TRACE_SECONDS:-10}"
case "$LIMIT" in ''|*[!0-9]*) LIMIT=10 ;; esac

check() {
    printf '%s\n' "$1" | awk -v limit="$LIMIT" '
function base(w) { sub(/.*\//, "", w); return w }
function secs(d,   n, u) {
    if (d !~ /^[0-9]+([.][0-9]+)?[smhd]?$/) return -1
    n = d; u = d; sub(/[smhd]$/, "", n); sub(/^[0-9.]+/, "", u)
    if (u == "m") n = n * 60; else if (u == "h") n = n * 3600; else if (u == "d") n = n * 86400
    return n + 0
}
function verdict(kind, why) { if (!(kind in out)) out[kind] = why; else if (index(out[kind], why) == 0 && length(out[kind]) < 600) out[kind] = out[kind] "; also, " why }
function pathlike(p) { return p ~ /^[A-Za-z0-9_~.\/$]/ && p != "/" && p !~ /[,:;<>|{}()*?!]/ && p !~ /[[]/ }
# An absolute path with // . and .. resolved; a relative one is taken from the directory of the last cd, if known.
function resolve(p,   n, A, B, i, m, r) {
    if (p !~ /^\//) { if (cwd == "") return p; p = cwd "/" p }
    n = split(p, A, "/"); m = 0
    for (i = 1; i <= n; i++) {
        if (A[i] == "" || A[i] == ".") continue
        if (A[i] == "..") { if (m > 0) m--; continue }
        m++; B[m] = A[i]
    }
    r = ""; for (i = 1; i <= m; i++) r = r "/" B[i]
    return r == "" ? "/" : r
}
function cwd_tmp() { return cwd ~ /^\/(var\/)?tmp(\/|$)/ || (cwdv != "" && (cwdv in tmpvar)) }
function setcwd(d, has) {
    if (!has || d == "" || d == "-" || d ~ /^~/) { cwd = ""; cwdv = ""; cdunk = has; return }
    if (d ~ /^[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?\/?$/) { cwdv = d; sub(/^[$][{]?/, "", cwdv); sub(/[}]?\/?$/, "", cwdv); cwd = ""; cdunk = 1; return }
    if (d ~ /^\// || cwd != "") { cwd = resolve(d); cwdv = ""; return }
    cwd = ""; cwdv = ""; cdunk = 1
}
# A value that makes a temporary path: exactly $(mktemp ...) with options and at most a /tmp or /var/tmp template, or
# a /tmp or /var/tmp path in plain characters (a $(date +FORMAT) in a name is fine), optionally in double quotes.
function safe_assign(val,   w, q) {
    w = val; q = sub(/^"/, "", w)
    if (match(w, /^[$][(] *(sudo +)?mktemp( +-[a-zA-Z]+)*( +\/(var\/)?tmp(\/[A-Za-z0-9._-]*XXX[A-Za-z0-9._-]*)?)? *[)]/)) w = substr(w, RLENGTH + 1)
    else if (match(w, /^\/(var\/)?tmp\/([A-Za-z0-9._,+@%\/-]|[$][(]date [+][%A-Za-z0-9_.:-]*[)])*/)) {
        if (substr(w, 1, RLENGTH) ~ /[.][.]/) return 0
        w = substr(w, RLENGTH + 1)
    } else return 0
    if (q && sub(/^"/, "", w) != 1) return 0  # a quoted value ends right after the accepted text
    return w == "" || w ~ /^[ \t;&|\n)]/
}
function safe_path(p,   v, r) {
    if (p == "-" || p == "/dev/null" || p == "/dev/stdout" || p == "/dev/stderr") return 1
    if (p ~ /^[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?(\/|$)/) {
        if (p ~ /[.][.]/) return 0
        v = p; sub(/^[$][{]?/, "", v); sub(/[}]?(\/.*)?$/, "", v)
        r = p; sub(/^[$][{]?[A-Za-z_][A-Za-z0-9_]*[}]?/, "", r)
        # the rest is plain, and stays harmless even if the variable is empty (unset, or mktemp failed)
        return (v in tmpvar) && r !~ /[$`\\"*?[]/ && !system_path(r == "" ? "/" : r)
    }
    if (p ~ /[$`]/) return 0
    if (p ~ /^~/) return 0
    if (p !~ /^\// && cwd == "") return cwdv != "" && (cwdv in tmpvar) && p !~ /[.][.]/  # relative, after cd $D
    r = resolve(p)
    return r ~ /^\/(var\/)?tmp\//
}
function system_path(p,   r) {
    if (p ~ /^[$~]/ || (p !~ /^\// && cwd == "")) return 0
    r = resolve(p)
    return r ~ /^\/proc\/sys(\/|$)/ || r ~ /^\/sys\// || r ~ /^\/etc\// || r ~ /^\/boot\//
}
# A write target (a redirect or tee): a system path needs approval, also behind a glob or special character (its
# literal prefix decides), behind a variable that is not a temporary directory, or relative after a cd to an unknown
# directory; a tracing command writes only to /tmp or a mktemp directory.
function check_write(p,   lp) {
    if (p == "" || safe_path(p)) return
    lp = p; sub(/[*?[{(!,;<>|].*$/, "", lp)
    # a glob or brace may only fill in a name inside a temporary directory, never a directory or a .. step
    if (!pathlike(p) && (!safe_path(lp) || p ~ /[.][.]/ || substr(p, length(lp) + 1) ~ /\//)) { verdict("ask", "writes to " p ", a path with glob, brace or special characters the guard cannot follow: write to a plain path"); return }
    if (system_path(pathlike(p) ? p : lp)) { verdict("ask", "writes to " p ", which changes the system: propose it with its rollback and get the user'"'"'s approval"); return }
    if (anytrace && pathlike(p)) { verdict("deny", "a tracing command writes to " p ": use /tmp or a mktemp directory, or no file"); return }
    if (p ~ /[$`]/) { verdict("ask", "writes to " p ", a path the guard cannot read: write to a mktemp directory ($D) or to a pipe"); return }
    if (p !~ /^[\/~]/ && cwd == "" && cdunk) verdict("ask", "writes to " p " after a cd to a directory the guard cannot read: use an absolute path")
}
# A redirect word (>, >>, >|, <>, >&, &>, &>>, with an optional fd or {name}): its target, or "" for none or an fd copy.
function redir_target(T, Q, L, q, z,   t, op) {
    if (!match(T[q], REDIR)) return ""
    op = substr(T[q], RSTART, RLENGTH); t = substr(T[q], RLENGTH + 1)
    if (Q[q] && substr(L[q], 1, length(op)) != op) return ""  # the operator itself was quoted: an argument, not a redirect
    if (t == "" && q < z) t = T[q + 1]
    if (op ~ />&$/ && t ~ /^([0-9]+-?|-)$/) return ""
    return t
}
# Words from..to as one command line again, each quoted, for commands that run their arguments without a shell.
function rejoin(T, from, to,   q, r, w) {
    r = ""
    for (q = from; q <= to; q++) { w = T[q]; gsub(/\047/, "\047\\\047\047", w); r = r (r == "" ? "" : " ") "\047" w "\047" }
    return r
}
function join(T, from, to,   q, r) { r = ""; for (q = from; q <= to; q++) r = r (r == "" ? "" : " ") T[q]; return r }
# Split a command line into words, keeping quoted text in one word; separators (; & | ( ) newline) are words of
# their own, flagged in S. Q marks words that were quoted.
# L[n]: the part of word n before its first quote, to tell a redirect with a quoted target from a quoted argument.
function tokenize(str, T, Q, S, L,   n, i, c, w, q, inw, d, len, e, ch, lq, lead) {
    n = 0; w = ""; inw = 0; q = 0; lq = 0; len = length(str)
    for (i = 1; i <= len; i++) {
        c = substr(str, i, 1)
        if (c == "\047") {
            if (!lq) { lead = w; lq = 1 }
            d = index(substr(str, i + 1), "\047")
            if (d == 0) d = len - i + 1
            w = w substr(str, i + 1, d - 1); i += d; inw = 1; q = 1; continue
        }
        if (c == "$" && substr(str, i + 1, 1) == "\047") {  # $'...': escapes the guard cannot read
            if (!lq) { lead = w; lq = 1 }
            for (e = i + 2; e <= len && substr(str, e, 1) != "\047"; e++) if (substr(str, e, 1) == "\\") e++
            w = w substr(str, i + 2, e - i - 2); i = e; inw = 1; q = 2; continue
        }
        if (c == "\"") {
            if (!lq) { lead = w; lq = 1 }
            i++
            while (i <= len && (ch = substr(str, i, 1)) != "\"") {
                if (ch == "\\" && i < len) { w = w substr(str, i + 1, 1); i += 2; continue }
                if (ch == "$" && substr(str, i + 1, 1) == "(") {  # a command substitution inside double quotes
                    d = 0
                    for (e = i + 2; e <= len; e++) { ch = substr(str, e, 1); if (ch == "(") d++; else if (ch == ")") { if (d == 0) break; d-- } }
                    nsub++; subs[nsub] = substr(str, i + 2, e - i - 2); w = w substr(str, i, e - i + 1); i = e + 1; continue
                }
                if (ch == "`") {
                    e = index(substr(str, i + 1), "`"); e = (e ? i + e : len)
                    nsub++; subs[nsub] = substr(str, i + 1, e - i - 1); w = w substr(str, i, e - i + 1); i = e + 1; continue
                }
                w = w ch; i++
            }
            inw = 1; if (!q) q = 1; continue
        }
        if (c == "\\" && i < len) { if (!lq) { lead = w; lq = 1 }; w = w substr(str, i + 1, 1); i++; inw = 1; continue }
        if (c == "#" && !inw) { d = index(substr(str, i), "\n"); if (d == 0) break; i += d - 2; continue }
        if (c == " " || c == "\t") { if (inw) { n++; T[n] = w; Q[n] = q; S[n] = 0; L[n] = (lq ? lead : w) } w = ""; inw = 0; q = 0; lq = 0; continue }
        if (c == "&" && substr(str, i + 1, 1) == ">") { w = w "&>"; i++; inw = 1; continue }
        if (c == "&" && inw && w ~ /^[0-9]*>$/) { w = w "&"; continue }
        if (c == "|" && inw && w ~ />$/) { w = w "|"; continue }  # >| is a redirect, not a pipe
        if (c == "$" && substr(str, i + 1, 1) == "(" || c == "`") {
            # a command substitution stays part of the word; its content is checked as a command of its own
            d = 0; e = i + (c == "`" ? 1 : 2)
            if (c == "`") { e = index(substr(str, i + 1), "`"); e = (e ? i + e : len); nsub++; subs[nsub] = substr(str, i + 1, e - i - 1) }
            else {
                for (e = i + 2; e <= len; e++) { ch = substr(str, e, 1); if (ch == "(") d++; else if (ch == ")") { if (d == 0) break; d-- } }
                nsub++; subs[nsub] = substr(str, i + 2, e - i - 2)
            }
            w = w substr(str, i, e - i + 1); i = e; inw = 1; continue
        }
        if (c == ";" || c == "&" || c == "|" || c == "(" || c == ")" || c == "\n") {
            if (inw) { n++; T[n] = w; Q[n] = q; S[n] = 0; L[n] = (lq ? lead : w) }
            w = ""; inw = 0; q = 0; lq = 0
            n++; T[n] = c; Q[n] = 0; S[n] = 1; L[n] = c; continue
        }
        w = w c; inw = 1
    }
    if (inw) { n++; T[n] = w; Q[n] = q; S[n] = 0; L[n] = (lq ? lead : w) }
    return n
}
function tracer(w, nxt, nxt2,   b) {
    b = base(w)
    if (b == "perf") {
        if (nxt == "record" || nxt == "top" || nxt == "trace" || nxt == "stat" || nxt == "ftrace") return 1
        if ((nxt == "sched" || nxt == "c2c" || nxt == "mem" || nxt == "kmem" || nxt == "kvm" || nxt == "lock") && (nxt2 == "record" || nxt2 == "live" || nxt2 == "top")) return 1
        if (nxt == "lock" && nxt2 == "contention") return 2
        return 0
    }
    if (b == "bpftrace") return (nxt ~ /^-[a-zA-Z]*l/ || nxt == "-V" || nxt == "--version" || nxt == "--info" || nxt == "-h" || nxt == "--help") ? 0 : 1
    if (b ~ /-bpfcc$/ || w ~ /\/bcc\/tools\//) return (nxt == "-h" || nxt == "--help") ? 0 : 1
    if (b in bcc) return (nxt == "-h" || nxt == "--help" || nxt == "-l") ? 0 : 1
    if (b == "strace" || b == "ltrace") return (nxt == "-V" || nxt == "-h") ? 0 : 1
    if (b == "tcpdump") return (nxt == "-r" || nxt == "-D" || nxt == "--version" || nxt == "-h" || nxt == "--list-interfaces") ? 0 : 1
    if (b == "trace-cmd") return (nxt == "record" || nxt == "stream" || nxt == "profile") ? 1 : 0
    if (b ~ /[.]bt$/) return (nxt == "-h" || nxt == "--help") ? 0 : 1  # bpftrace tool scripts run as programs
    if (b == "cat" && nxt ~ /(^|\/)trace_pipe$/) return 1  # reading trace_pipe streams ftrace events until stopped
    return 0
}
# How long a tracer runs by its own arguments, in seconds (-1: until stopped). BCC tools with [interval [count]]
# stop after interval x count, those with a duration argument after it, -d N or -D N means N seconds, and a bpftrace
# program stops at interval:s:N { exit(); }.
function selfbound(T, Q, k, z,   b, n, A, q, m, u) {
    b = base(T[k]); sub(/-bpfcc$/, "", b)
    if (b == "bpftrace") {
        for (q = k + 1; q <= z; q++) if (T[q] ~ /^ *BEGIN *[{][^}]*exit[(][)]/) return 0
        for (q = k + 1; q <= z; q++) if (match(T[q], /interval:(s|ms):[0-9]+ *[{] *exit[(][)]/)) {
            m = substr(T[q], RSTART, RLENGTH); u = (m ~ /^interval:ms/) ? 1000 : 1
            sub(/^interval:(s|ms):/, "", m); sub(/[^0-9].*/, "", m); return m / u
        }
        return -1
    }
    n = 0
    for (q = k + 1; q <= z; q++) {
        if (!Q[q] && match(T[q], REDIR)) { if (RLENGTH == length(T[q])) q++; continue }
        n++; A[n] = T[q]
    }
    if (b == "argdist") { for (q = 1; q < n; q++) if (A[q] == "-d" && A[q + 1] ~ /^[0-9]+$/) return A[q + 1] + 0; m = -1; u = -1; for (q = 1; q < n; q++) { if (A[q] == "-i" && A[q + 1] ~ /^[0-9]+$/) m = A[q + 1]; if (A[q] == "-n" && A[q + 1] ~ /^[0-9]+$/) u = A[q + 1] } return (m >= 0 && u >= 0) ? m * u : -1 }
    if (b in by_option) { for (q = 1; q < n; q++) if ((A[q] == "-d" || A[q] == "-D" || A[q] == "--duration") && A[q + 1] ~ /^[0-9]+$/) return A[q + 1] + 0; return -1 }
    if (b in by_interval) { if (n >= 2 && A[n] ~ /^[0-9]+$/ && A[n - 1] ~ /^[0-9]+$/ && !(A[n - 2] in valopt)) return A[n] * A[n - 1]; return -1 }
    if (b in by_duration) { if (n >= 1 && A[n] ~ /^[0-9]+$/ && !(A[n - 1] in valopt)) return A[n] + 0; return -1 }
    return -1
}
# Check one command line. bound: the time limit an enclosing command already put on it (-1: none).
function analyze(str, bound, depth,   T, Q, S, L, n, i, j, s0, s1, c) {
    if (depth > 4) return
    s0 = nsub
    n = tokenize(str, T, Q, S, L)
    s1 = nsub
    for (i = s0 + 1; i <= s1; i++) {
        # $(( )) is arithmetic only in its own shape: no ; and never two words in a row; anything else is a command
        c = subs[i]
        if (c ~ /^[(].*[)]$/ && c !~ /;/ && substr(c, 2, length(c) - 2) !~ /[A-Za-z0-9_}\]][ \t]+([A-Za-z_\/.]|-[A-Za-z])/) continue
        analyze(c, -1, depth + 1)
    }
    i = 1
    while (i <= n) {
        j = i
        while (j <= n && !S[j]) j++
        # a command sent to the background (cmd &) outlives the shell an outer timeout watches: no inherited limit
        if (i < j) segment(T, Q, L, i, j - 1, (j <= n && T[j] == "&" && T[j + 1] != "&" && (i == 1 || T[i - 1] != "&")) ? -1 : bound, depth)
        i = j + 1
    }
}
function segment(T, Q, L, a, z, bound, depth,   k, b, d, k2, first, trace, tname, badto, zeroto, own, q, p, na, rest, cn, pp, x, e, longto, fg) {
    own = bound; badto = 0; zeroto = 0; longto = 0; fg = 0  # own: the shortest time limit found so far (-1: none)
    k = a
    # wrappers before the command itself
    while (k <= z) {
        b = base(T[k])
        # shell keywords and grouping in front of the command: if, then, do, { ... and ! (case is not read: see below)
        if (!Q[k] && T[k] ~ /^([{]|!|if|then|do|else|elif|while|until)$/) { k++; continue }
        if (T[k] ~ /^[A-Za-z_][A-Za-z0-9_]*=/ && !Q[k]) { k++; continue }
        if (b == "busybox") { k++; continue }  # busybox APPLET: the applet is the command
        if (b == "pkexec") { k++; while (k <= z && T[k] ~ /^-/) { if (T[k] == "--user") k++; k++ } continue }
        if (b == "sudo" || b == "doas") { k++; while (k <= z && T[k] ~ /^-/) { if (T[k] ~ /^-[ugpCDhrt]$/) k++; k++ } continue }
        if (b == "env") {
            k++; while (k <= z && (T[k] ~ /^-/ || T[k] ~ /=/)) {
                if (T[k] ~ /^-/ && T[k] !~ /^(-|-i|-0|-u.*|-i0|-0i|--ignore-environment|--null|--unset(=.*)?)$/)
                    verdict("ask", "env " T[k] " is an env option the guard does not follow (it can run another command line or change directory): write the command out instead")
                if (T[k] == "-u" || T[k] == "--unset") k++; k++
            }
            continue
        }
        if (b == "nice" || b == "ionice" || b == "stdbuf" || b == "chrt" || b == "taskset") {
            # a wrapper only when it starts a command; with -p it acts on a running process (checked below)
            # only its own options count: in "nice -n 19 strace -p 1" the -p belongs to strace
            pp = 0; for (k2 = k + 1; k2 <= z && (T[k2] ~ /^-/ || T[k2] ~ /^[0-9][0-9,x.-]*$/); k2++) {
                if (T[k2] ~ /^-[a-zA-Z]*p[a-zA-Z]*$/ || T[k2] ~ /^--pid/) pp = 1
                if (T[k2] ~ /^-[nNcCt]$/) k2++
            }
            if (pp) break
            k++; while (k <= z && (T[k] ~ /^-/ || T[k] ~ /^[0-9][0-9,x.-]*$/)) { if (T[k] ~ /^-[nNcCt]$/) k++; k++ } continue
        }
        if (b == "time") { k++; while (k <= z && T[k] ~ /^-/) { if (T[k] == "-o" || T[k] == "-f" || T[k] == "--output" || T[k] == "--format") k++; k++ }; continue }
        if (b == "command" || b == "exec" || b == "nohup" || b == "builtin") { k++; continue }
        if (b == "setsid") { own = -1; k++; while (k <= z && T[k] ~ /^-/) k++; continue }  # a new session escapes an outer timeout
        if (b == "unshare") { k++; while (k <= z && T[k] ~ /^-/) k++; continue }
        if (b == "nsenter") { k++; while (k <= z && T[k] ~ /^-/) { if (T[k] ~ /^(-[tSG]|--target|--setuid|--setgid)$/) k++; k++ } continue }
        if (b == "chroot") { k++; while (k <= z && T[k] ~ /^-/) k++; k++; continue }
        if (b == "xargs") { k++; while (k <= z && T[k] ~ /^-/) { if (T[k] ~ /^(-[InPLsdEa]|--(max-args|max-procs|max-lines|delimiter|arg-file|eof|replace|max-chars))$/) k++; k++ } continue }
        if (b == "flock") {
            k++; while (k <= z && T[k] ~ /^-/ && T[k] != "-c") { if (T[k] ~ /^(-[wE]|--timeout|--conflict-exit-code)$/) k++; k++ }
            k++  # the lock file
            if (k <= z && (T[k] == "-c" || T[k] == "--command")) { if (k < z) analyze(T[k + 1], fg ? -1 : own, depth + 1); return }
            continue
        }
        if (b == "eval") { if (k < z) analyze(join(T, k + 1, z), fg ? -1 : own, depth + 1); return }
        if (b == "watch") {  # repeats the command until stopped: only a limit outside watch counts
            k++; while (k <= z && T[k] ~ /^-/) { if (T[k] ~ /^(-n|--interval|-q|--equexit)$/) k++; k++ }
            if (k <= z) { x = rep; rep = 1; analyze(join(T, k, z), own, depth + 1); rep = x }
            return
        }
        if (b == "timeout") {
            k2 = k + 1
            while (k2 <= z && T[k2] ~ /^-/) { if (T[k2] == "--foreground") fg = 1; if (T[k2] == "-s" || T[k2] == "-k" || T[k2] == "--signal" || T[k2] == "--kill-after") k2++; k2++ }
            d = (k2 <= z) ? secs(T[k2]) : -1
            if (d < 0) badto = 1; else if (d == 0) zeroto = 1; else if (own < 0 || d < own) own = d
            if (d > longto) longto = d
            k = k2 + 1; continue
        }
        break
    }
    if (k > z) return
    first = base(T[k])
    if (first == "cd" || first == "pushd") { q = k + 1; while (q <= z && T[q] ~ /^-./) q++; setcwd(T[q], q <= z); return }
    if (first ~ /^(systemd-run|runuser|setpriv|capsh|chpst|start-stop-daemon|machinectl)$/) { verdict("ask", first " starts a command or service the guard does not read: propose it, or run the command directly"); return }
    if (Q[k] == 2 || T[k] ~ /^[$][{]?[A-Za-z_]/) { verdict("ask", "the command name comes from a variable or $\047...\047 quoting, which the guard cannot read: write the command out"); return }
    # a command other than a tracer kept running past the limit (a polling loop, a long sample) also needs approval;
    # tracers have their own rule below, and a timeout around ssh stops only the local ssh
    if (longto > limit && first !~ /^(ssh|vmstat|iostat|mpstat|pidstat|sar|top|free|nstat|turbostat|iotop)$/ && !tracer(T[k], T[k + 1], T[k + 2]) \
        && !(first == "perf" && (T[k + 1] ~ /^(report|script|annotate|diff|evlist)$/ || T[k + 2] ~ /^(report|script|annotate)$/))) verdict("ask", "timeout " longto " keeps " first " running for " longto " s, over the approved limit of " limit " s: shorten it, or propose it")
    # commands that run another command line
    if (first == "ssh") {
        k2 = k + 1
        while (k2 <= z && T[k2] ~ /^-/) { if (T[k2] ~ /^-[bcDEeFIiJLlmOoPpQRSWw]$/) k2++; k2++ }
        rest = ""; for (q = k2 + 1; q <= z; q++) rest = rest (rest == "" ? "" : " ") T[q]
        if (rest != "") analyze(rest, -1, depth + 1)  # a timeout here stops only the local ssh
        return
    }
    if (first == "sh" || first == "bash" || first == "dash" || first == "zsh" || first == "ksh" || first == "su") {
        for (k2 = k + 1; k2 < z; k2++) if (T[k2] ~ /^-[a-z]*c$/ || T[k2] == "--command") { if (T[k2 + 1] == "--") k2++; if (k2 < z) analyze(T[k2 + 1], fg ? -1 : own, depth + 1); return }
        # no -c and no script: it runs the commands it reads from a pipe
        x = 0; for (q = k + 1; q <= z; q++) if ((T[q] !~ /^-/ && !match(T[q], REDIR)) || T[q] ~ /^</) x = 1
        if (!x && a > 1 && T[a - 1] == "|") verdict("ask", first " runs commands from a pipe, which the guard cannot check: run them directly")
    }
    if (first == "find") for (q = k + 1; q <= z; q++) if (T[q] ~ /^-(exec|execdir|ok|okdir)$/) {
        for (e = q + 1; e <= z && T[e] != ";" && T[e] != "+"; e++) ;
        if (e > q + 1) analyze(rejoin(T, q + 1, e - 1), fg ? -1 : own, depth + 1)
        q = e
    }
    # tracing and profiling
    trace = tracer(T[k], T[k + 1], T[k + 2])
    if (trace == 2) { for (q = k; q <= z; q++) if (T[q] == "-i" || T[q] ~ /^--input/) trace = 0 }
    if (trace) {
        anytrace = 1
        tname = first (first == "perf" ? " " T[k + 1] : "")
        d = selfbound(T, Q, k, z)
        if (d >= 0 && (own < 0 || d < own)) own = d
        if (first == "perf" || first == "trace-cmd") for (q = k + 2; q < z; q++) if (base(T[q]) == "sleep") { d = secs(T[q + 1]); if (d >= 0 && (own < 0 || d < own)) own = d }
        # -o names the output file of perf, strace, ltrace, bpftrace and trace-cmd; tcpdump writes with -w
        if (first ~ /^(perf|strace|ltrace|bpftrace|trace-cmd|tcpdump)$/) for (q = k + 1; q < z; q++) if ((T[q] == "-o" || (T[q] == "-w" && first == "tcpdump") || T[q] == "--output") && !Q[q] && !safe_path(T[q + 1]))
            verdict("deny", tname " writes its output to " T[q + 1] ": write to a pipe (-o -), or to /tmp or a mktemp directory, and delete it afterwards")
        if ((first == "perf" && (T[k + 1] == "record" || T[k + 2] == "record")) || (first == "trace-cmd" && T[k + 1] == "record")) {
            x = 0; for (q = k + 1; q <= z; q++) if (T[q] == "-o" || T[q] ~ /^--output/ || T[q] ~ /^-o./) x = 1
            if (!x && !cwd_tmp()) verdict("deny", tname " writes " (first == "perf" ? "perf.data" : "trace.dat") " in the current directory: add -o - and pipe it to the report (perf report -i -), or -o /tmp/... and delete it afterwards")
        }
        # the command stops at its shortest limit; only that one counts (under watch, only a limit outside it)
        if (rep) own = bound
        if (own < 0 && zeroto) verdict("deny", tname " is bounded by timeout 0, which means no limit: use timeout N with 1 <= N <= " limit)
        else if (own < 0 && badto) verdict("deny", tname " is bounded by a timeout that is not a plain number of seconds: use timeout N with N <= " limit)
        else if (own < 0) verdict("deny", tname " has no time bound: prefix it with timeout N (N <= " limit " s), for example: sudo timeout " limit " " tname " ...")
        else if (limit < own) verdict("deny", tname " runs for " own " s, over the approved limit of " limit " s: shorten it, repeat short runs, or watch longer with read-only counters (iostat, pidstat, PSI)")
    }
    # writes: redirects and tee
    for (q = k; q <= z; q++) check_write(redir_target(T, Q, L, q, z))
    if (first == "tee") for (q = k + 1; q <= z; q++) if (T[q] !~ /^-/) check_write(T[q])
    # changes to the system
    na = 0; for (q = k + 1; q <= z; q++) if (T[q] !~ /^-/ && !(!Q[q] && match(T[q], REDIR))) na++
    if (first == "sysctl") { for (q = k + 1; q <= z; q++) if (T[q] == "-w" || (T[q] !~ /^-/ && T[q] ~ /=/) || T[q] == "-p" || T[q] == "--system" || T[q] == "--load") verdict("ask", "sysctl changes a kernel setting") }
    if (first == "systemctl" || first == "service") { for (q = k + 1; q <= z; q++) if (T[q] ~ /^(start|stop|restart|reload|try-restart|reload-or-restart|kill|set-property|mask|unmask|enable|disable|daemon-reload|isolate|edit|revert)$/) verdict("ask", first " " T[q] " changes a running service") }
    if (first == "kill") {  # kill %N and kill $! only signal background jobs of this same command line
        q = k + 1
        if (T[q] == "-s" || T[q] == "-n") q += 2; else if (T[q] ~ /^-/ && T[q] != "--") q++  # the signal
        if (T[q] == "--") q++
        x = (q > z); for (; q <= z; q++) if (T[q] !~ /^%[0-9]+$/ && T[q] != "$!") x = 1
        if (x) verdict("ask", "kill stops or signals processes")
    }
    if (first == "pkill" || first == "killall") verdict("ask", first " stops or signals processes")
    if (first == "tc" || first == "ip" || first == "nft" || first == "iptables" || first == "ip6tables") { for (q = k + 1; q <= z; q++) if (T[q] ~ /^(add|del|delete|change|replace|set|flush|-A|-I|-D|-F|-R|-X|-P)$/) verdict("ask", first " changes network configuration") }
    if (first == "ethtool") { for (q = k + 1; q <= z; q++) if (T[q] ~ /^(-s|-K|-G|-C|-L|-A|-X|--change|--features|--set-ring|--coalesce|--set-channels|--pause)$/) verdict("ask", "ethtool changes a network device setting") }
    if (first ~ /^(swapoff|umount|reboot|shutdown|halt|poweroff|renice|mkfs|fstrim|wipefs)$/ || first ~ /^mkfs[.]/) verdict("ask", first " changes the system")
    if (first == "swapon") { x = 0; for (q = k + 1; q <= z; q++) if (T[q] ~ /^(--show|-s|--summary|--help|-h|--version)/) x = 1; if (!x) verdict("ask", "swapon changes the system") }
    if (first == "mount") { for (q = k + 1; q <= z; q++) if (T[q] ~ /remount/) na = 2; if (2 <= na) verdict("ask", "mount changes the mounted file systems") }
    if (first == "losetup") { for (q = k + 1; q <= z; q++) if (T[q] ~ /^(-d|-D|-c|-f|--detach|--detach-all|--set-capacity|--find)$/) na = 2; if (2 <= na) verdict("ask", "losetup changes loop devices") }
    if (first == "blockdev" || first == "hdparm" || first == "cpupower") { for (q = k + 1; q <= z; q++) if (T[q] ~ /^--(set|flush|rereadpt)/ || T[q] ~ /^-[a-zA-Z]*[SWBMAa][0-9]/ || T[q] == "frequency-set" || T[q] == "set" || T[q] == "idle-set") verdict("ask", first " changes a device or CPU setting") }
    if ((first == "chrt" || first == "taskset") && 2 <= na) verdict("ask", first " changes a running process")
    if (first == "ionice") { cn = 0; pp = 0; for (q = k + 1; q <= z; q++) { if (T[q] ~ /^-[cn]/ || T[q] ~ /^--(class|classdata)/) cn = 1; if (T[q] == "-p" || T[q] ~ /^--pid/) pp = 1 } if (cn && pp) verdict("ask", "ionice changes a running process") }
    if (first == "dmsetup") { for (q = k + 1; q <= z; q++) if (T[q] ~ /^(suspend|resume|remove|remove_all|create|reload|message|load|rename|wipe_table|mknodes)$/) verdict("ask", "dmsetup " T[q] " changes a block device") }
    if (first ~ /^(apt|apt-get|dnf|yum|zypper|snap|pip|pip3|rpm|dpkg)$/) { for (q = k + 1; q <= z; q++) if (T[q] ~ /^(install|remove|purge|upgrade|erase|uninstall|autoremove|dist-upgrade|update|-i|-e|-U|--install|--remove|--purge)$/) verdict("ask", first " " T[q] " changes installed software") }
    if (first == "kubectl" || first == "oc") { for (q = k + 1; q <= z; q++) if (T[q] ~ /^(delete|apply|create|edit|patch|replace|scale|set|rollout|drain|cordon|uncordon|taint|label|annotate|exec|debug|cp|run|expose|autoscale)$/) { verdict("ask", first " " T[q] " changes the cluster or runs inside it"); break } }
    if (first == "docker" || first == "podman" || first == "crictl" || first == "nerdctl") { for (q = k + 1; q <= z; q++) if (T[q] ~ /^(kill|stop|rm|rmi|restart|update|exec|run|pause|unpause|start|create)$/) { verdict("ask", first " " T[q] " changes containers or runs inside them"); break } }
    # load generators: benchmarks and write or read tests add load, and the skill needs approval for that
    if (first ~ /^(dd|fio|stress-ng|stress|sysbench|iperf|iperf3|ab|wrk|hey)$/ || (first == "perf" && T[k + 1] == "bench")) {
        x = 1; for (q = k + 1; q <= z; q++) if (T[q] ~ /^(--?help|--?version|-h|-V)$/) x = 0
        if (x) verdict("ask", first (first == "perf" ? " bench" : "") " generates load (a benchmark or an I/O test), which needs the user'"'"'s approval: propose it instead")
    }
    if (first == "reset-trace") verdict("ask", "reset-trace resets the kernel tracing state")
    if (first == "inject" || first == "inject-bpfcc") verdict("ask", "inject injects faults into the kernel")
    if (first == "perf" && T[k + 1] == "probe") verdict("ask", "perf probe adds or removes kernel probes")
    if (first == "trace-cmd") { for (q = k + 1; q <= z; q++) if (T[q] ~ /^(start|reset|set|clear)$/) verdict("ask", "trace-cmd " T[q] " changes the tracing configuration") }
}
BEGIN {
    REDIR = "^([0-9]*|[{][A-Za-z_][A-Za-z0-9_]*[}])(>>|>[|]|>&|&>>|&>|<>|>)"
    n = split("biolatency biosnoop biotop bitesize btrfsslower cachestat cachetop capable cpudist cpuunclaimed criticalstat dbslower drsnoop execsnoop ext4slower ext4dist filelife fileslower filetop funccount funclatency funcslower funcgraph gethostlatency hardirqs iolatency iosnoop killsnoop klockstat kprobe llcstat memleak mountsnoop nfsslower offcputime offwaketime oomkill opensnoop profile runqlat runqlen runqslower softirqs solisten stackcount statsnoop swapin syncsnoop syscount tcpaccept tcpconnect tcplife tcpretrans tcpsubnet tcptop tpoint uprobe vfscount vfsstat wakeuptime xfsslower xfsdist zfsslower argdist tcpconnlat tcpdrop tcpstates tcpsynbl tcprtt tcpcong dcsnoop dcstat mdflush pidpersec shmsnoop sofdsnoop compactsnoop readahead threadsnoop exitsnoop bindsnoop netqtop slabratetop wqlat biopattern bitehist stacksnoop trace ttysnoop sslsniff deadlock lockstat cpufreq numasched virtiostat f2fsslower biolatpcts ppchcalls perf-stat-hist mmapsnoop mysqld_qslower bashreadline", t, " ")
    for (i = 1; i <= n; i++) bcc[t[i]] = 1
    n = split("biolatency runqlat runqlen cpudist softirqs hardirqs cachestat vfsstat ext4dist xfsdist btrfsdist zfsdist nfsdist biotop filetop tcptop cachetop memleak cpuunclaimed iolatency dcstat slabratetop", t, " ")
    for (i = 1; i <= n; i++) by_interval[t[i]] = 1
    n = split("offcputime offwaketime wakeuptime profile llcstat iosnoop", t, " ")
    for (i = 1; i <= n; i++) by_duration[t[i]] = 1
    n = split("funccount funclatency funcslower funcgraph syscount opensnoop kprobe uprobe stackcount tpoint klockstat execsnoop", t, " ")
    for (i = 1; i <= n; i++) by_option[t[i]] = 1
    n = split("-p --pid -t --tid -L -c -F -i -n -e -M", t, " ")
    for (i = 1; i <= n; i++) valopt[t[i]] = 1
}
{ text = text $0 "\n" }
END {
    # variables that hold a temporary directory or file, trusted fail-closed: every mention of the name is an
    # assignment that safe_assign accepts, or a read ($D, ${D}); anything else (D+=, for D, read D, ${D:=...}, a
    # quoted "D", an inner sh -c) drops it. eval, source, . or a function named mktemp drops them all.
    split("", tmpvar); split("", cand); m = text
    while (match(m, /[A-Za-z_][A-Za-z0-9_]*="?([$][(] *(sudo +)?mktemp|\/(var\/)?tmp\/)/)) {
        v = substr(m, RSTART, RLENGTH); sub(/=.*/, "", v); cand[v] = 1; m = substr(m, RSTART + RLENGTH)
    }
    for (v in cand) {
        ok = 1; m = " " text
        while (ok && match(m, "[^A-Za-z0-9_]" v "([^A-Za-z0-9_]|$)")) {
            before = substr(m, RSTART, 1); after = substr(m, RSTART + 1 + length(v))
            if (before == "$") ok = after !~ /^[[]/
            else if (before == "{" && RSTART > 1 && substr(m, RSTART - 1, 1) == "$") ok = after ~ /^[}]/
            else if (after ~ /^=/ && before ~ /[ \t;&|(\n]/) ok = safe_assign(substr(after, 2))
            else ok = before ~ /[-\/.:,@%+]/  # an option (-D) or a path part cannot set it
            if (before == "-" && substr(m, RSTART - 1, 1) == "v") ok = 0  # but printf -vD can
            m = substr(m, RSTART + 1 + length(v))
        }
        if (ok && text !~ ("-[a-zA-Z]*v" v "([^A-Za-z0-9_]|$)")) tmpvar[v] = 1
    }
    if (text ~ /(^|[^A-Za-z0-9_])(declare|typeset|local|export|readonly)[ \t][^;&|\n]*-[a-zA-Z]*n/ || text ~ /[$][{]!/ \
        || text ~ /(^|[^A-Za-z0-9_])(printf[^;&|\n]*-[a-zA-Z]*v|read|mapfile|readarray)[ \t][^;&|\n]*[$]/)
        split("", tmpvar)
    if (text ~ /(^|[^A-Za-z0-9_])(eval|source)([ \t]|$)/ || text ~ /(^|[;&|(\n][ \t]*)[.][ \t]/ || text ~ /mktemp[ \t]*[(][ \t]*[)]/ || text ~ /function[ \t]+mktemp/)
        split("", tmpvar)
    # the first pass finds whether anything traces (writes are judged by that); the second gives the verdict
    analyze(text, -1, 0)
    seen = anytrace
    split("", out)
    anytrace = seen; cwd = ""; cwdv = ""; cdunk = 0; nsub = 0; rep = 0
    analyze(text, -1, 0)
    if ("deny" in out) print "deny: " out["deny"]
    else if ("ask" in out) print "ask: " out["ask"]
    else print "allow"
}'
}

json_escape() { printf '%s' "$1" | awk '{ gsub(/\\/, "\\\\"); gsub(/"/, "\\\""); gsub(/\t/, "\\t"); printf "%s%s", (NR > 1 ? "\\n" : ""), $0 }'; }

# The hook JSON on stdin, read with shell builtins only.
read_input() { input=""; while IFS= read -r line || [ -n "$line" ]; do input="$input$line
"; done; }

# json_get KEY: the string value of the first KEY in $input, at any depth, with escapes decoded. Keys are only
# taken outside strings, so text inside a value (a prompt quoting "skill") never matches.
json_get() {
    printf '%s\n' "$input" | awk -v want="$1" '
        { buf = buf $0 "\n" }
        function str(   out, c, e) {  # the JSON string starting at pos (after its opening quote)
            out = ""
            while (pos <= n) {
                c = substr(buf, pos, 1); pos++
                if (c == "\"") return out
                if (c == "\\") {
                    e = substr(buf, pos, 1); pos++
                    if (e == "n") out = out "\n"; else if (e == "t") out = out "\t"
                    else if (e == "u") { out = out "?"; pos += 4 } else out = out e
                    continue
                }
                out = out c
            }
            return out
        }
        END {
            n = length(buf); pos = 1
            while (pos <= n) {
                c = substr(buf, pos, 1); pos++
                if (c != "\"") continue
                k = str()
                while (pos <= n && substr(buf, pos, 1) ~ /[ \t\n]/) pos++
                if (substr(buf, pos, 1) != ":") continue  # a value, not a key
                pos++
                while (pos <= n && substr(buf, pos, 1) ~ /[ \t\n]/) pos++
                if (k == want && substr(buf, pos, 1) == "\"") { pos++; printf "%s", str(); exit }
            }
        }'
}

# Where the "skill in use" markers live, one file per session.
state_base() { printf '%s' "${LPD_GUARD_STATE:-${CLAUDE_PLUGIN_DATA:-$HOME/.claude/linux-perf-debugging-guard}}"; }
state_dir() { printf '%s/active' "$(state_base)"; }

# The session's marker file, or nothing if the session id is not a plain name.
marker() {
    sid=$(json_get session_id 2>/dev/null)
    case "$sid" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac
    printf '%s/%s' "$(state_dir)" "$sid"
}

# mark: switch the guard on for this session when the skill is used: a Skill tool call naming it, or a prompt that
# starts with its slash command. Never blocks and never prints.
mark() {
    read_input
    on=0
    skill=$(json_get skill 2>/dev/null)
    case "$skill" in linux-perf-debugging|*:linux-perf-debugging|linux-perf-debugging-lite|*:linux-perf-debugging-lite) on=1 ;; esac
    p=$(json_get prompt 2>/dev/null)
    tab=$(printf '\t')
    case "$p" in /linux-perf-debugging|/linux-perf-debugging[\ :"$tab"]*|"/linux-perf-debugging
"*|/linux-perf-debugging-lite|/linux-perf-debugging-lite[\ :"$tab"]*|"/linux-perf-debugging-lite
"*) on=1 ;; esac
    [ "$on" = 1 ] || exit 0
    m=$(marker) || exit 0
    mkdir -p "$(state_dir)" 2>/dev/null && : > "$m" 2>/dev/null
    find "$(state_dir)" "$(state_base)/logged" -type f -mtime +7 -exec rm -f {} + 2>/dev/null  # old sessions
    exit 0
}

unmark() { read_input; m=$(marker) && rm -f "$m" 2>/dev/null; exit 0; }

# The command log: one file per session under LPD_LOG_DIR. LPD_LOG=full (default: command, output and the agent's
# one-line description of the command), commands (no description) or off. Output is cut at LPD_LOG_MAX_BYTES.
log_level() { case "${LPD_LOG:-full}" in off|commands|full) printf '%s' "${LPD_LOG:-full}" ;; *) printf full ;; esac; }
trim_output() {
    awk -v max="$1" '{ n += length($0) + 1; if (n <= max) print; else cut += length($0) + 1 }
        END { if (cut) printf "[... %d more bytes trimmed; LPD_LOG_MAX_BYTES=%d]\n", cut, max }'
}
# The session's log file, if it exists (a session that runs past midnight keeps its first file).
log_file() { for x in "$1"/*-"$2".log; do [ -f "$x" ] && { printf '%s' "$x"; return 0; }; done; return 1; }
# log_entry HEADER COMMAND DESCRIPTION OUTPUT (needs $input read)
log_entry() {
    level=$(log_level); [ "$level" = off ] && return 0
    sid=$(json_get session_id 2>/dev/null)
    case "$sid" in ''|*[!A-Za-z0-9_-]*) return 0 ;; esac
    dir="${LPD_LOG_DIR:-$HOME/.claude/linux-perf-debugging/logs}"
    (umask 077; mkdir -p "$dir") 2>/dev/null || return 0
    f=$(log_file "$dir" "$sid") || f="$dir/$(date +%Y-%m-%d)-$sid.log"
    max=${LPD_LOG_MAX_BYTES:-20000}; case "$max" in ''|*[!0-9]*) max=20000 ;; esac
    new=1; [ -f "$f" ] && new=0  # before the redirect below creates the file
    (
        umask 077
        {
            [ "$new" = 0 ] || printf '# linux-perf-debugging command log, session %s\n' "$sid"
            printf '\n### %s  %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1"
            [ -n "$3" ] && [ "$level" = full ] && printf 'why: %s\n' "$3"
            printf '$ %s\n' "$2"
            [ -z "$4" ] || printf '%s\n' "$4" | trim_output "$max"
        } >> "$f"
    ) 2>/dev/null
    return 0
}

# log-if-active: after a shell command ran (PostToolUse) or failed (PostToolUseFailure), in a session switched on.
log_if_active() {
    read_input
    m=$(marker) || exit 0
    [ -f "$m" ] || exit 0
    cmd=$(json_get command); [ -n "$cmd" ] || exit 0
    err=$(json_get error)
    if [ -n "$err" ]; then
        code=$(printf '%s\n' "$err" | awk 'NR == 1 && /^Exit code [0-9]+/ { print $3 } { exit }')
        out=$(printf '%s\n' "$err" | awk 'NR == 1 && /^Exit code [0-9]+$/ { next } { print }')
        head="exit ${code:-?}"
    else
        out=$(json_get stdout); e2=$(json_get stderr)
        [ -z "$e2" ] || out="$out
[stderr]
$e2"
        head="exit 0"
    fi
    log_entry "$head" "$cmd" "$(json_get description)" "$out"
    exit 0
}

# log-summary: Stop hook. After a turn that logged commands, one line for the user (systemMessage: not shown to the
# model and does not keep Claude working) with the number of new entries and where the log is.
log_summary() {
    read_input
    m=$(marker) || exit 0
    [ -f "$m" ] || exit 0
    [ "$(log_level)" = off ] && exit 0
    sid=$(json_get session_id 2>/dev/null)
    f=$(log_file "${LPD_LOG_DIR:-$HOME/.claude/linux-perf-debugging/logs}" "$sid") || exit 0
    total=$(grep -c '^### ' "$f" 2>/dev/null); case "$total" in ''|*[!0-9]*) exit 0 ;; esac
    c="$(state_base)/logged"; last=$(cat "$c/$sid" 2>/dev/null); case "$last" in ''|*[!0-9]*) last=0 ;; esac
    new=$((total - last)); [ "$new" -gt 0 ] || exit 0
    mkdir -p "$c" 2>/dev/null && printf '%s\n' "$total" > "$c/$sid" 2>/dev/null
    shown=$f; case "$f" in "$HOME"/*) [ -n "$HOME" ] && shown="~${f#"$HOME"}" ;; esac
    w=commands; [ "$new" = 1 ] && w=command
    printf '{"systemMessage":"%s"}\n' "$(json_escape "linux-perf-debugging: $new $w logged ($total in this session): $shown")"
}

hook() {
    # PreToolUse input: {"tool_name":"Bash","tool_input":{"command":"..."},...} on stdin (already read if $2 = read)
    [ "${2:-}" = read ] || read_input
    cmd=$(json_get command)
    if [ -z "$cmd" ]; then
        case "$input" in *'"command"'*) ;; *) exit 0 ;; esac  # not a shell command
    fi
    v=""; [ -z "$cmd" ] || v=$(check "$cmd") || v=""
    # the guard itself failed (no awk, a crash): do not let the command through unchecked
    [ -n "$v" ] || v="ask: the guard could not check this command"
    case "$v" in
        deny:*) d=deny ;;
        ask:*) d=ask; [ "$1" = deny-only ] && d=deny ;;
        *) exit 0 ;;
    esac
    if [ "${LOG_DECISIONS:-}" = 1 ]; then
        if [ "$d" = deny ] && [ "${v%%:*}" = deny ]; then h="blocked by the guard (deny): ${v#*: }"
        elif [ "$d" = deny ]; then h="blocked by the guard (needs approval, deny-only mode): ${v#*: }"
        else h="the guard asked for approval: ${v#*: }"; fi
        log_entry "$h" "$cmd" "$(json_get description)" ""
    fi
    r=$(json_escape "linux-perf-debugging guard: ${v#*: }")
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"%s","permissionDecisionReason":"%s"}}\n' "$d" "$r"
}

# hook-if-active: the hook, but only in a session where the skill was used; elsewhere silent at once. If the session
# cannot be read (no awk), it stays silent too: failing closed would block every command in every session.
hook_if_active() {
    read_input
    m=$(marker) || exit 0
    [ -f "$m" ] || exit 0
    touch "$m" 2>/dev/null  # in use: keep it from the 7-day cleanup
    LOG_DECISIONS=1
    hook "${1:-ask}" read
}

case "${1:-}" in
    check)
        [ $# -ge 2 ] || { echo "usage: sh guard.sh check 'COMMAND'" >&2; exit 64; }
        check "$2"
        ;;
    hook) hook ask ;;
    hook-deny-only) hook deny-only ;;
    hook-if-active) hook_if_active "${2:-ask}" ;;
    log-if-active) log_if_active ;;
    log-summary) log_summary ;;
    mark) mark ;;
    unmark) unmark ;;
    *)
        sed -n '2,13p' "$0"
        exit 64
        ;;
esac
