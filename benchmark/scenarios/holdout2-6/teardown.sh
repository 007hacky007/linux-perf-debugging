systemctl stop quote-api 2>/dev/null
rm -rf /opt/quote-api /usr/local/bin/quote-api
systemctl reset-failed 2>/dev/null
true
