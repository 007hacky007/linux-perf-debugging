#!/bin/sh
docker rm -f parcel-track depot-sync >/dev/null 2>&1
rm -rf /srv/parcel-track /opt/parcel-track /opt/depot-sync
systemctl reset-failed 2>/dev/null
true
