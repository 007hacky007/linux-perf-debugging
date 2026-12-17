systemctl stop fraud-gateway risk-scorer 2>/dev/null
rm -rf /opt/fraud-gateway /opt/risk-scorer /usr/local/bin/fraud-gateway /usr/local/bin/risk-scorer
systemctl reset-failed 2>/dev/null
true
