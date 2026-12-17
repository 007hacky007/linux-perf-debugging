#!/bin/sh
systemctl stop bid-router render-farm bid-stats sched-tune 2>/dev/null
S=/sys/kernel/debug/sched/base_slice_ns
v=$(cat /var/lib/sched-tune/previous 2>/dev/null)
case "$v" in ''|*[!0-9]*|100000000) v=2800000 ;; esac   # the default on 8 CPUs
if [ -w $S ] && { [ -f /var/lib/sched-tune/previous ] || [ "$(cat $S)" = 100000000 ]; }; then
    echo "$v" > $S
fi
rm -f /usr/local/sbin/sched-tune
rm -rf /opt/render-farm /opt/bid-router /opt/bid-stats /var/lib/sched-tune /usr/local/bin/bid-stats
systemctl reset-failed 2>/dev/null
true
