#!/bin/sh
systemctl stop crm-sync scan-archiver crm-core archive-gw print-relay stock-cache 2>/dev/null
ip route del 10.44.0.0/24 2>/dev/null
ip netns del branch-rtr 2>/dev/null
ip netns del hq 2>/dev/null
ip link del wan-uplink 2>/dev/null
rm -rf /opt/crm-sync /opt/crm-core /opt/scan-archiver /opt/archive-gw /opt/print-relay /opt/stock-cache
for s in crm-sync crm-core scan-archiver archive-gw print-relay stock-cache; do
    rm -f /usr/local/bin/$s
done
systemctl reset-failed 2>/dev/null
true
