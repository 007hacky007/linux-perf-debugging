systemctl stop order-router 2>/dev/null
rm -f /etc/order-router.conf
systemctl reset-failed 2>/dev/null
true
