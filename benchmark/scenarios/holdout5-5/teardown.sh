#!/bin/sh
systemctl stop pos-hub store-backend 2>/dev/null
ip route del 10.88.0.0/24 2>/dev/null
ip netns del store 2>/dev/null
ip netns del vpngw 2>/dev/null
ip link del posv0 2>/dev/null
[ -z "$(ls -A /run/netns 2>/dev/null)" ] && umount /run/netns 2>/dev/null && rmdir /run/netns 2>/dev/null
rm -rf /opt/pos-hub /opt/store-backend /usr/local/bin/pos-hub /usr/local/bin/store-backend
systemctl reset-failed 2>/dev/null
true
