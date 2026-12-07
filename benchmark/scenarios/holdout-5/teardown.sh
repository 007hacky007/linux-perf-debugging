systemctl stop rates-gateway rates-api 2>/dev/null
rm -rf /opt/rates-api /opt/rates-gateway /usr/local/bin/rates-api /usr/local/bin/rates-gateway
systemctl reset-failed 2>/dev/null
true
