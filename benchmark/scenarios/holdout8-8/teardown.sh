#!/bin/sh
systemctl stop edge-collector ingest-front metrics-relay 2>/dev/null
rm -f /etc/ingest-front.conf
rm -rf /opt/ingest-front /opt/edge-collector /opt/metrics-relay
for s in ingest-front edge-collector metrics-relay; do
    rm -f /usr/local/bin/$s
done
systemctl reset-failed 2>/dev/null
true
