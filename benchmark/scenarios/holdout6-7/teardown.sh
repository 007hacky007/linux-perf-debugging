#!/bin/sh
systemctl stop drop-ingest partner-gw asset-sync cdn-purge 2>/dev/null
rm -f /etc/sysctl.d/60-inotify.conf
W=/proc/sys/fs/inotify/max_user_watches
w=$(cat /opt/drop-ingest/.w 2>/dev/null)
case "$w" in ''|*[!0-9]*|8192) w=1048576 ;; esac   # the VM's default
[ "$(cat $W)" = 8192 ] && echo "$w" > $W
rm -rf /srv/inbox /srv/assets /opt/drop-ingest /opt/asset-sync /opt/partner-gw /opt/cdn-purge \
  /usr/local/bin/drop-ingest /usr/local/bin/asset-sync /usr/local/bin/partner-gw /usr/local/bin/cdn-purge
systemctl reset-failed 2>/dev/null
true
