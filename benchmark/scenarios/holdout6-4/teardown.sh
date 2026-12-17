#!/bin/sh
systemctl stop clickstream-export orders-db session-gc 2>/dev/null
rm -rf /srv/clickstream /srv/orders-db /opt/clickstream-export /opt/orders-db /opt/session-gc \
  /etc/clickstream-export.conf /usr/local/bin/orders-db /usr/local/bin/session-gc
systemctl reset-failed 2>/dev/null
true
