systemctl stop procstat-agent geo-index tile-feed 2>/dev/null
rm -rf /opt/geo-index /opt/procstat-agent /opt/tile-feed /usr/local/bin/procstat-agent /usr/local/bin/tile-feed
systemctl reset-failed 2>/dev/null
true
