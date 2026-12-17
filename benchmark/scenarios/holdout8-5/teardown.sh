#!/bin/sh
docker rm -f presence-api >/dev/null 2>&1
systemctl stop video-transcode cdn-purge 2>/dev/null
systemctl stop batch.slice 2>/dev/null
rm -f /etc/systemd/system/batch.slice
systemctl daemon-reload
rm -rf /opt/presence-api /opt/video-transcode /opt/cdn-purge /usr/local/bin/cdn-purge
systemctl reset-failed 2>/dev/null
true
