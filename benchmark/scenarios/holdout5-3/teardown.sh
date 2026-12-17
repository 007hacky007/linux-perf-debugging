#!/bin/sh
systemctl stop profile-store 2>/dev/null
rm -f /etc/udev/rules.d/61-array-queue-depth.rules
QD=/sys/block/sda/device/queue_depth
qd=$(cat /opt/profile-store/.qd 2>/dev/null)
case "$qd" in ''|*[!0-9]*|0|1) qd=128 ;; esac   # the lab VM default
[ "$(cat "$QD" 2>/dev/null)" = 1 ] && echo "$qd" > "$QD"
rm -rf /srv/profile-store /opt/profile-store
systemctl reset-failed 2>/dev/null
true
