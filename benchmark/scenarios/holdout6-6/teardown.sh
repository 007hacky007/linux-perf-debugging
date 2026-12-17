#!/bin/sh
systemctl stop route-optimizer fleet-api geo-cache 2>/dev/null
rm -rf /opt/route-optimizer /opt/fleet-api /opt/geo-cache /usr/local/bin/fleet-api /usr/local/bin/geo-cache
systemctl reset-failed 2>/dev/null
true
