#!/bin/sh
systemctl stop report-api catalog-indexer mail-digest 2>/dev/null
saved=$(cat /opt/report-api/.overcommit 2>/dev/null)
mode=$(echo "$saved" | awk '{ print $1 }')
ratio=$(echo "$saved" | awk '{ print $2 }')
kbytes=$(echo "$saved" | awk '{ print $3 }')
case "$mode" in 0|1) ;; *) mode=1 ;; esac   # the lab VM runs with 1
case "$ratio" in ''|*[!0-9]*) ratio=50 ;; esac
case "$kbytes" in ''|*[!0-9]*) kbytes=0 ;; esac
if [ "$kbytes" -gt 0 ]; then
    echo "$kbytes" > /proc/sys/vm/overcommit_kbytes
else
    echo "$ratio" > /proc/sys/vm/overcommit_ratio
fi
echo "$mode" > /proc/sys/vm/overcommit_memory
rm -f /etc/sysctl.d/60-strict-overcommit.conf /etc/catalog-indexer.conf
rm -rf /opt/report-api /opt/catalog-indexer /opt/mail-digest /usr/local/bin/mail-digest
systemctl reset-failed 2>/dev/null
true
