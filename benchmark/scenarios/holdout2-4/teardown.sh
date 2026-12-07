systemctl stop order-intake dispatch-worker 2>/dev/null
rm -rf /opt/dispatch-worker /opt/order-intake /run/dispatch-worker /etc/dispatch-worker.conf /usr/local/bin/order-intake
systemctl reset-failed 2>/dev/null
true
