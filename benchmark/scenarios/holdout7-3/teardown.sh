#!/bin/sh
systemctl stop settle-db settle-api recon-report 2>/dev/null
mountpoint -q /srv/settle && umount /srv/settle
if vgs vg_settle >/dev/null 2>&1; then
    lvremove -q -y -f vg_settle >/dev/null 2>&1
    vgremove -q -y -f vg_settle >/dev/null 2>&1
fi
for i in 1 2 3; do
    for d in $(dmsetup ls 2>/dev/null | awk '$1 ~ /^vg_settle-/ { print $1 }' | sort -r); do
        dmsetup remove "$d" 2>/dev/null
    done
done
for L in $(losetup -n -O NAME -j /var/lib/settle-pv/pv0.img 2>/dev/null); do
    pvremove -q -y -ff "$L" >/dev/null 2>&1
    losetup -d "$L"
done
rm -f /etc/lvm/backup/vg_settle /etc/lvm/archive/vg_settle_*
rm -rf /var/lib/settle-pv /opt/settle-db /opt/settle-api /opt/recon-report /usr/local/bin/settle-db \
  /usr/local/bin/settle-api /usr/local/bin/recon-report
rmdir /srv/settle 2>/dev/null
systemctl reset-failed 2>/dev/null
true
