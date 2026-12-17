systemctl stop ledger-writer report-export 2>/dev/null
rm -rf /srv/ledger /srv/export /opt/ledger-writer /usr/local/bin/ledger-writer /usr/local/bin/report-export /usr/local/bin/report-export-io
systemctl reset-failed 2>/dev/null
true
