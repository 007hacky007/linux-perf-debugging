systemctl stop secscan-agent 2>/dev/null
systemctl stop asset-cdn 2>/dev/null
rm -rf /srv/assets /opt/asset-cdn /opt/secscan-agent /usr/local/bin/asset-cdn
systemctl reset-failed 2>/dev/null
true
