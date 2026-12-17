#!/bin/sh
systemctl stop pricebook-api promo-sync price-audit 2>/dev/null
rm -f /etc/pricebook-api.conf
rm -rf /srv/pricebook /opt/pricebook-api /opt/promo-sync /opt/price-audit /var/lib/promo-sync
for s in pricebook-api promo-sync price-audit; do
    rm -f /usr/local/bin/$s
done
systemctl reset-failed 2>/dev/null
true
