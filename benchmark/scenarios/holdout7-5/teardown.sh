#!/bin/sh
systemctl stop md-feed msg-bridge pricer risk-report 2>/dev/null
rm -f /etc/audit/rules.d/60-contractor-activity.rules
if command -v auditctl >/dev/null; then
    auditctl -D >/dev/null 2>&1
    auditctl -e 0 >/dev/null 2>&1
fi
systemctl stop auditd 2>/dev/null
command -v augenrules >/dev/null && augenrules >/dev/null 2>&1
rm -f /var/log/audit/audit.log*
rm -rf /opt/msg-bridge /opt/md-feed /opt/pricer /opt/risk-report /run/msg-bridge /run/pricer \
  /usr/local/bin/risk-report
systemctl reset-failed 2>/dev/null
true
