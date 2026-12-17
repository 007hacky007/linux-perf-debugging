systemctl stop upload-gw spool-audit 2>/dev/null
if mountpoint -q /srv/spool 2>/dev/null; then
    umount /srv/spool 2>/dev/null || umount -l /srv/spool 2>/dev/null
fi
for l in $(losetup -j /var/lib/spool/spool.img -O NAME -n 2>/dev/null); do losetup -d "$l"; done
rm -rf /var/lib/spool /srv/spool /opt/upload-gw /opt/spool-audit /etc/logrotate.d/spool-audit \
  /usr/local/bin/upload-gw /usr/local/bin/spool-audit
systemctl reset-failed 2>/dev/null
true
