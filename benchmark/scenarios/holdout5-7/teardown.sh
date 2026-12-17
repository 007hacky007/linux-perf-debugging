#!/bin/sh
systemctl stop beacon-ingest cart-svc search-svc auth-svc media-svc promo-svc review-svc 2>/dev/null
rm -f /etc/sysctl.d/70-socket-buffers.conf
rmem=$(cat /opt/beacon-ingest/.rmem 2>/dev/null)
case "$rmem" in ''|*[!0-9]*|16384) rmem=212992 ;; esac
[ "$(cat /proc/sys/net/core/rmem_default)" = 16384 ] && echo "$rmem" > /proc/sys/net/core/rmem_default
rm -rf /opt/beacon-ingest /opt/app-metrics /usr/local/bin/beacon-ingest
for app in cart-svc search-svc auth-svc media-svc promo-svc review-svc; do
    rm -f /usr/local/bin/$app
done
systemctl reset-failed 2>/dev/null
true
