systemctl stop pricing-web quote-engine fx-feed 2>/dev/null
rm -rf /opt/quote-engine /opt/pricing-web /opt/fx-feed /etc/pricing-web.conf /usr/local/bin/quote-engine \
  /usr/local/bin/pricing-web /usr/local/bin/fx-feed
systemctl reset-failed 2>/dev/null
true
