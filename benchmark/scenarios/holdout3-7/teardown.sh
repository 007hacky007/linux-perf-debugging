systemctl stop edge-gateway access-logd 2>/dev/null
rm -rf /opt/edge-gateway /opt/access-logd /run/edge-gateway /var/log/edge-gateway /etc/access-logd.conf \
  /usr/local/bin/edge-gateway /usr/local/bin/access-logd
systemctl reset-failed 2>/dev/null
true
