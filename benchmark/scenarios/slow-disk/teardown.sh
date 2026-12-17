systemctl stop inventory-writer 2>/dev/null
umount /srv/inventory 2>/dev/null
dmsetup remove inventory-data 2>/dev/null
for l in $(losetup -j /var/lib/inv/backing.img | cut -d: -f1); do losetup -d "$l"; done
rm -rf /var/lib/inv /srv/inventory
systemctl reset-failed 2>/dev/null
true
