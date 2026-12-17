#!/bin/sh
systemctl stop artifact-store ci-cache-gc build-notify 2>/dev/null
if mountpoint -q /srv/artifacts 2>/dev/null; then
    umount /srv/artifacts 2>/dev/null || umount -l /srv/artifacts 2>/dev/null
fi
for l in $(losetup -j /var/lib/artifacts/artifacts.img -O NAME -n 2>/dev/null); do losetup -d "$l"; done
rm -rf /var/lib/artifacts /srv/artifacts /var/lib/ci-cache /opt/artifact-store /opt/ci-cache-gc /opt/build-notify
for s in artifact-store ci-cache-gc build-notify; do
    rm -f /usr/local/bin/$s
done
systemctl reset-failed 2>/dev/null
true
