#!/bin/sh
systemctl stop stock-sync inventory-db link-monitor price-feed 2>/dev/null
ip route del 10.64.20.10/32 2>/dev/null
ip route del 10.64.20.0/24 2>/dev/null
ip netns del dcnet 2>/dev/null
ip netns del metro2 2>/dev/null
ip link del dcl0 2>/dev/null
ip link del bkp0 2>/dev/null
[ -z "$(ls -A /run/netns 2>/dev/null)" ] && umount /run/netns 2>/dev/null && rmdir /run/netns 2>/dev/null
rm -rf /opt/stock-sync /opt/inventory-db /opt/link-monitor /opt/price-feed /var/lib/link-failover \
  /usr/local/sbin/link-failover /usr/local/bin/stock-sync /usr/local/bin/inventory-db /usr/local/bin/link-monitor \
  /usr/local/bin/price-feed
systemctl reset-failed 2>/dev/null
true
