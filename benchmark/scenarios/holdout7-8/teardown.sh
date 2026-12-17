#!/bin/sh
systemctl stop webhook-relay orders-hub partner-auth dlq-replayer hosts-blocklist 2>/dev/null
sed -i '/^# BEGIN sec-blocklist/,/^# END sec-blocklist/d; /^# BEGIN internal service names (config-mgmt)/,/^# END internal service names (config-mgmt)/d' /etc/hosts
rm -f /usr/local/sbin/hosts-blocklist
rm -rf /opt/webhook-relay /opt/orders-hub /opt/partner-auth /opt/dlq-replayer /var/lib/hosts-blocklist
for s in webhook-relay orders-hub partner-auth dlq-replayer; do
    rm -f /usr/local/bin/$s
done
systemctl reset-failed 2>/dev/null
true
