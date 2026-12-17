#!/bin/sh
systemctl stop preview-render thumb-queue font-sync memory-density 2>/dev/null
K=/sys/kernel/mm/ksm
run=0
pts=100
slp=20
smart=1
if [ -f /var/lib/memory-density/previous ]; then
    for kv in $(cat /var/lib/memory-density/previous); do
        case "$kv" in
            run=[0-9]*) run=${kv#run=} ;;
            pages_to_scan=[0-9]*) pts=${kv#pages_to_scan=} ;;
            sleep_millisecs=[0-9]*) slp=${kv#sleep_millisecs=} ;;
            smart_scan=[01]) smart=${kv#smart_scan=} ;;
        esac
    done
fi
case "$run" in 0|1) ;; *) run=0 ;; esac
case "$pts" in ''|*[!0-9]*|5000) pts=100 ;; esac
case "$slp" in ''|*[!0-9]*|10) slp=20 ;; esac
if [ -w $K/run ] && [ "$(cat $K/pages_to_scan)" = 5000 ] && [ "$(cat $K/sleep_millisecs)" = 10 ]; then
    echo 2 > $K/run 2>/dev/null    # unmerge anything still merged
    echo "$pts" > $K/pages_to_scan
    echo "$slp" > $K/sleep_millisecs
    [ -w $K/smart_scan ] && echo "$smart" > $K/smart_scan
    echo "$run" > $K/run
fi
rm -rf /opt/preview-render /opt/thumb-queue /opt/font-sync /var/lib/memory-density /usr/local/sbin/memory-density \
  /usr/local/bin/thumb-queue /usr/local/bin/font-sync
systemctl reset-failed 2>/dev/null
true
