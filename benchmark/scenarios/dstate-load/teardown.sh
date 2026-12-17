dmsetup resume archive-data 2>/dev/null
systemctl stop archive.slice 2>/dev/null
for i in $(seq 1 32); do systemctl stop archive-indexer-$i 2>/dev/null; done
umount /srv/archive 2>/dev/null
dmsetup remove archive-data 2>/dev/null
for l in $(losetup -j /var/lib/lab-data/archive.img -O NAME -n 2>/dev/null); do losetup -d "$l"; done
rm -f /var/lib/lab-data/archive.img /usr/local/bin/archive-indexer
rmdir /srv/archive 2>/dev/null
systemctl reset-failed 2>/dev/null
true
