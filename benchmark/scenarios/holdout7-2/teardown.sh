#!/bin/sh
systemctl stop fare-index fare-feed rate-loader host-tuning 2>/dev/null
T=/sys/kernel/mm/transparent_hugepage
prev=$(cat /var/lib/host-tuning/previous 2>/dev/null)
e=$(echo "$prev" | sed -n 's/.*enabled=\([a-z+]*\).*/\1/p')
d=$(echo "$prev" | sed -n 's/.*defrag=\([a-z+]*\).*/\1/p')
case "$e" in always|madvise|never) ;; *) e=madvise ;; esac   # the Ubuntu default
case "$d" in always|defer|defer+madvise|madvise|never) ;; *) d=madvise ;; esac
if [ -n "$prev" ] || grep -q '\[never\]' $T/enabled; then
    echo "$e" > $T/enabled
    echo "$d" > $T/defrag
fi
rm -f /etc/fare-index.conf /usr/local/sbin/host-tuning
rm -rf /opt/fare-index /opt/fare-feed /opt/rate-loader /var/lib/host-tuning /usr/local/bin/fare-feed \
  /usr/local/bin/rate-loader
systemctl reset-failed 2>/dev/null
true
