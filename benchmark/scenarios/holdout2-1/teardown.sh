docker rm -f statement-gen >/dev/null 2>&1
rm -rf /opt/statement-gen
systemctl reset-failed 2>/dev/null
true
