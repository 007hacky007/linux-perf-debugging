systemctl stop session-cache 2>/dev/null
swapoff /var/lib/lab-data/swapfile 2>/dev/null
rm -rf /opt/session-cache
systemctl reset-failed 2>/dev/null
true
