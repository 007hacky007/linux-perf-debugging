systemctl stop sensor-collector 2>/dev/null
if mountpoint -q /srv/telemetry 2>/dev/null; then
    umount /srv/telemetry 2>/dev/null || umount -l /srv/telemetry 2>/dev/null
fi
for l in $(losetup -j /var/lib/telemetry/telemetry.img -O NAME -n 2>/dev/null); do losetup -d "$l"; done
rm -rf /var/lib/telemetry /srv/telemetry /opt/sensor-collector /usr/local/bin/sensor-collector
systemctl reset-failed 2>/dev/null
true
