systemctl stop catalog-search ml-train 2>/dev/null
rm -rf /opt/catalog /opt/ml /srv/catalog
systemctl reset-failed 2>/dev/null
true
