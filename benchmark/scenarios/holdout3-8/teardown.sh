systemctl stop catalog-sync price-cache geoblock-sync 2>/dev/null
nft list table inet geoblock >/dev/null 2>&1 && nft delete table inet geoblock
rm -rf /opt/price-cache /opt/catalog-sync /var/lib/geoblock /usr/local/sbin/geoblock-sync \
  /usr/local/bin/price-cache /usr/local/bin/catalog-sync
systemctl reset-failed 2>/dev/null
true
