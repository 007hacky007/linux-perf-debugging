systemctl stop kv-cache 2>/dev/null
rm -rf /opt/kv-cache /var/lib/kv-cache
systemctl reset-failed 2>/dev/null
true
