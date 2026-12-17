systemctl stop memory-tuner.timer memory-tuner.service parts-lookup 2>/dev/null
rm -rf /srv/parts /opt/parts-lookup /usr/local/bin/parts-lookup /usr/local/sbin/memory-tuner
systemctl reset-failed 2>/dev/null
true
