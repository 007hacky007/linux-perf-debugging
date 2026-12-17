#!/bin/sh
systemctl stop tick-engine feed-handler log-compress 2>/dev/null
rm -f /dev/shm/tick-ring /etc/tick-engine.conf
rm -rf /opt/tick-engine /opt/log-compress /usr/local/bin/log-compress
systemctl reset-failed 2>/dev/null
true
