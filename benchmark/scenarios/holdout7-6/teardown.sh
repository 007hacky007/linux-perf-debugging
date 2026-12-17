#!/bin/sh
docker rm -f order-export erp-api stock-feed >/dev/null 2>&1
docker network rm erp-net >/dev/null 2>&1
systemctl stop edi-poller 2>/dev/null
rm -rf /opt/order-export /opt/erp-api /opt/stock-feed /opt/edi-poller /usr/local/bin/edi-poller
systemctl reset-failed 2>/dev/null
true
