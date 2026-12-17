systemctl stop tenant-b-analytics tenant-a-db 2>/dev/null
rm -rf /srv/tenant-a /srv/tenant-b /usr/local/bin/tenant-a-db /usr/local/bin/warehouse-scan
systemctl reset-failed 2>/dev/null
true
