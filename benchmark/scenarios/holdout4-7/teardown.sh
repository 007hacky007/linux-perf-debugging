systemctl stop tile-render geo-cache cpu-park 2>/dev/null
for f in /sys/devices/system/cpu/cpu[0-9]*/online; do
    [ -w "$f" ] && [ "$(cat "$f")" = 0 ] && echo 1 > "$f"
done
rm -rf /opt/tile-render /opt/geo-cache /usr/local/sbin/cpu-park /usr/local/bin/tile-render /usr/local/bin/geo-cache
systemctl reset-failed 2>/dev/null
true
