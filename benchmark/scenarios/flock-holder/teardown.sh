systemctl stop invoice-api backup-agent 2>/dev/null
rm -rf /var/lib/invoice /opt/invoice-api /opt/backup-agent /usr/local/bin/invoice-api /usr/local/bin/backup-agent
systemctl reset-failed 2>/dev/null
true
