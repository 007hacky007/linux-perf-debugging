#!/bin/sh
# Tests for the command guard. Nothing in the cases is executed: the guard only reads commands as text.
#
#   sh tests/guard.sh            with the system's awk
#   AWK=mawk sh tests/guard.sh   with another awk ("busybox awk" works too)
set -u
cd "$(dirname "$0")/.." || exit 1
guard=skills/linux-perf-debugging/guard/guard.sh
lite=lite/skills/linux-perf-debugging-lite/guard/guard.sh
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
pass=0; fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); printf 'FAIL %s\n' "$1"; }
same() { if [ "$2" = "$3" ]; then ok; else bad "$1: expected [$2], got [$3]"; fi; }
has() { case "$3" in *"$2"*) ok ;; *) bad "$1: expected [$2] in [$3]" ;; esac; }

# An awk to test with goes first in PATH, so the guard picks it up unchanged.
if [ -n "${AWK:-}" ]; then
    [ "$(printf x | $AWK '{ print }' 2>/dev/null)" = x ] || { echo "cannot run awk: $AWK" >&2; exit 1; }
    mkdir "$tmp/bin"
    printf '#!/bin/sh\nexec %s "$@"\n' "$AWK" > "$tmp/bin/awk"
    chmod +x "$tmp/bin/awk"
    PATH="$tmp/bin:$PATH"; export PATH
fi
unset LPD_MAX_TRACE_SECONDS LPD_LOG LPD_LOG_MAX_BYTES 2>/dev/null

# 1. The table of commands and verdicts.
while IFS= read -r line; do
    case "$line" in ''|'#'*) continue ;; esac
    want=${line%%|*}; want=${want%% *}
    text=${line#*| }
    case "$text" in *'\n'*) text="${text%%\\n*}
${text#*\\n}" ;; esac
    got=$(sh "$guard" check "$text")
    same "$text" "$want" "${got%%:*}"
done < tests/guard-cases.txt

# 2. The limit can be changed, and a bad value falls back to 10 seconds.
got=$(LPD_MAX_TRACE_SECONDS=30 sh "$guard" check 'timeout 20 strace -c -p 1'); same 'limit 30' allow "${got%%:*}"
got=$(LPD_MAX_TRACE_SECONDS=x sh "$guard" check 'timeout 20 strace -c -p 1'); same 'bad limit' deny "${got%%:*}"

# 3. Hook mode: the verdict as Claude Code's JSON, silent when the command may run.
LPD_GUARD_STATE="$tmp/state"; LPD_LOG_DIR="$tmp/logs"; export LPD_GUARD_STATE LPD_LOG_DIR
json() { printf '{"session_id":"%s","tool_name":"Bash","tool_input":{"command":"%s","description":"test"}}' "$1" "$2"; }
same 'hook: allowed command' '' "$(json s1 uptime | sh "$guard" hook)"
has 'hook: deny' '"permissionDecision":"deny"' "$(json s1 'strace -p 1' | sh "$guard" hook)"
has 'hook: ask' '"permissionDecision":"ask"' "$(json s1 reboot | sh "$guard" hook)"
has 'hook: ask becomes deny' '"permissionDecision":"deny"' "$(json s1 reboot | sh "$guard" hook-deny-only)"
same 'hook: another tool' '' "$(printf '{"tool_name":"Read","tool_input":{"file_path":"/etc/passwd"}}' | sh "$guard" hook)"
has 'hook: escaped quotes' '"permissionDecision":"deny"' "$(json s1 'sh -c \"strace -p 1\"' | sh "$guard" hook)"

# 4. If the check itself breaks, the command is not let through.
mkdir "$tmp/noawk"
printf '#!/bin/sh\ncase "$*" in *limit=*) exit 1 ;; esac\nPATH=%s exec awk "$@"\n' "'$PATH'" > "$tmp/noawk/awk"
chmod +x "$tmp/noawk/awk"
has 'broken check asks' '"permissionDecision":"ask"' "$(json s1 uptime | PATH="$tmp/noawk:$PATH" sh "$guard" hook)"

# 5. The guard is silent until the skill is used in a session, and only there.
same 'inactive session' '' "$(json s1 reboot | sh "$guard" hook-if-active)"
printf '{"session_id":"s1","tool_name":"Skill","tool_input":{"skill":"other"}}' | sh "$guard" mark
same 'another skill does not switch it on' '' "$(json s1 reboot | sh "$guard" hook-if-active)"
printf '{"session_id":"s1","tool_name":"Skill","tool_input":{"skill":"linux-perf-debugging"}}' | sh "$guard" mark
has 'active session' '"permissionDecision":"ask"' "$(json s1 reboot | sh "$guard" hook-if-active)"
same 'other sessions stay silent' '' "$(json s2 reboot | sh "$guard" hook-if-active)"
printf '{"session_id":"../x","tool_name":"Skill","tool_input":{"skill":"linux-perf-debugging"}}' | sh "$guard" mark
if [ -e "$tmp/state/x" ]; then bad 'a session id with a path wrote outside its directory'; else ok; fi

# 6. The log keeps what ran, and what was stopped.
printf '{"session_id":"s1","tool_input":{"command":"uptime","description":"load"},"tool_response":{"stdout":"up 3 days","stderr":""}}' | sh "$guard" log-if-active
log=$(cat "$tmp"/logs/*-s1.log 2>/dev/null)
has 'log: command' '$ uptime' "$log"
has 'log: output' 'up 3 days' "$log"
has 'log: asked' 'the guard asked for approval' "$log"
has 'log: summary' 'commands logged' "$(printf '{"session_id":"s1"}' | sh "$guard" log-summary)"
printf '{"session_id":"s1"}' | sh "$guard" unmark
same 'unmark switches it off' '' "$(json s1 reboot | sh "$guard" hook-if-active)"

# 7. The lite edition ships the same guard.
if cmp -s "$guard" "$lite"; then ok; else bad "the two copies of guard.sh differ"; fi

printf '%s passed, %s failed (awk: %s)\n' "$pass" "$fail" "${AWK:-system}"
[ "$fail" = 0 ]
