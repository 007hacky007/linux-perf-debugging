systemctl stop metrics-agg 2>/dev/null
systemctl reset-failed metrics-agg 2>/dev/null
rm -f /etc/metrics-agg.conf
systemctl reset-failed 2>/dev/null
true
