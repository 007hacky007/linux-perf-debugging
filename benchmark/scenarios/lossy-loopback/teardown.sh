tc qdisc del dev lo root 2>/dev/null
systemctl stop stock-client stock-api 2>/dev/null
systemctl reset-failed 2>/dev/null
true
