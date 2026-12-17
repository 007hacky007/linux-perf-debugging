#!/bin/sh
systemctl stop fleet-poller gateway-sim telemetry-db plant-alerts 2>/dev/null
ip netns del plantnet 2>/dev/null
ip link del plnt0 2>/dev/null
ip neigh flush dev plnt0 2>/dev/null
rm -rf /opt/fleet-poller /opt/gateway-sim /opt/telemetry-db /opt/plant-alerts
for s in fleet-poller gateway-sim telemetry-db plant-alerts; do
    rm -f /usr/local/bin/$s
done
systemctl reset-failed 2>/dev/null
true
