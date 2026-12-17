#!/bin/sh
# thaw first: frozen writers cannot be killed until the file system is thawed
if mountpoint -q /srv/claims 2>/dev/null; then fsfreeze --unfreeze /srv/claims 2>/dev/null; fi
systemctl stop vol-snapshot claims-ingest 2>/dev/null
if mountpoint -q /srv/claims 2>/dev/null; then
    fsfreeze --unfreeze /srv/claims 2>/dev/null
    umount /srv/claims 2>/dev/null || umount -l /srv/claims 2>/dev/null
fi
for l in $(losetup -j /var/lib/claims/claims.img -O NAME -n 2>/dev/null); do losetup -d "$l"; done
rm -rf /var/lib/claims /srv/claims /opt/claims-ingest /run/vol-snapshot
rm -f /usr/local/bin/claims-ingest /usr/local/bin/vol-snapshot
systemctl reset-failed 2>/dev/null
true
