systemctl stop log-shipper 2>/dev/null
rm -rf /opt/log-shipper /srv/logship
systemctl reset-failed 2>/dev/null
true
