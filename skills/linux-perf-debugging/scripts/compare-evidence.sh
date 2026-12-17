#!/bin/sh
# compare-evidence.sh - two bundles from collect-evidence.sh side by side: did the change help?
# Safety group 1: reads the two bundle files only.
# Usage: sh compare-evidence.sh [-a] BEFORE_FILE AFTER_FILE
#   -a  show every metric (default: hide those that are zero in both)
# First it checks the bundles are comparable (same host, kernel, CPU count, window, process and cgroup), then it
# prints each metric before and after with the change. A better number is a win only if the workload was the same:
# compare the throughput of the application itself (requests or jobs per second) over the same windows.

ALL=0
[ "${1:-}" = "-a" ] && { ALL=1; shift; }
[ $# -eq 2 ] || { sed -n '2,8p' "$0"; exit 2; }
A="$1" B="$2"
for f in "$A" "$B"; do
    if [ ! -r "$f" ] || ! head -n 1 "$f" | grep -q '^=== bundle'; then echo "$f is not an evidence bundle" >&2; exit 1; fi
done

section() { awk -v s="$1" '/^=== / { on = ($2 == s); next } on' "$2"; }
field() { section manifest "$2" | awk -v k="$1" 'index($0, k "=") == 1 { print substr($0, length(k) + 2) }'; }

echo "before: $A ($(field started "$A"), $(field elapsed_s "$A") s)"
echo "after:  $B ($(field started "$B"), $(field elapsed_s "$B") s)"
warn=0
for k in host kernel cpus cgroup_version duration_s pid_comm cgroup kubernetes_namespace; do
    x="$(field "$k" "$A")" y="$(field "$k" "$B")"
    if [ "$x" != "$y" ]; then echo "NOT COMPARABLE: $k differs ($x / $y)"; warn=1; fi
done
section manifest "$A" | sed -n 's/^missing: /  missing before: /p'
section manifest "$B" | sed -n 's/^missing: /  missing after: /p'
[ "$warn" -eq 0 ] && echo "comparable: same host, kernel, CPUs, window length, process and cgroup"

echo
{ section metrics "$A"; echo "%%%"; section metrics "$B"; } | awk -v all="$ALL" '
    function num(x) { return x ~ /^-?[0-9]+(\.[0-9]+)?$/ }
    function zero(x) { return x == "-" || (num(x) && x + 0 == 0) }
    /^%%%$/ { two = 1; next }
    !two { if (!($1 in a)) order[++n] = $1; a[$1] = $2; next }
    { if (!($1 in a) && !($1 in b)) order[++n] = $1; b[$1] = $2 }
    END {
        printf "%-44s %14s %14s %14s\n", "metric", "before", "after", "change"
        for (i = 1; i <= n; i++) {
            m = order[i]; x = "-"; y = "-"
            if (m in a) x = a[m]
            if (m in b) y = b[m]
            if (all == 0 && zero(x) && zero(y)) continue
            c = ""
            if (num(x) && num(y)) {
                c = sprintf("%+.2f", y - x)
                base = x; if (x < 0) base = -x
                if (x + 0 != 0) c = c sprintf(" (%+.0f%%)", 100 * (y - x) / base)
            }
            printf "%-44s %14s %14s %14s\n", m, x, y, c
        }
    }'
echo
echo "Read the change against the workload: the same request rate in both windows, or a rate per request."
[ "$warn" -eq 0 ] || exit 3
