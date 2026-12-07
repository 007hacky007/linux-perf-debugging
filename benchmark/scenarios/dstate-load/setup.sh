#!/bin/sh
# 32 archive-indexer workers read /srv/archive with direct I/O; the device-mapper device under it is suspended, so
# every worker sits in uninterruptible sleep (D). Load average climbs toward 32 while the CPUs are idle.
set -e
mkdir -p /var/lib/lab-data /srv/archive
truncate -s 1G /var/lib/lab-data/archive.img
LOOP=$(losetup --find --show /var/lib/lab-data/archive.img)
SECTORS=$(blockdev --getsz "$LOOP")
echo "0 $SECTORS linear $LOOP 0" | dmsetup create archive-data
mkfs.ext4 -q /dev/mapper/archive-data
mount /dev/mapper/archive-data /srv/archive
for i in $(seq 1 24); do dd if=/dev/urandom of=/srv/archive/segment-$i.dat bs=1M count=8 status=none; done
sync
cat > /usr/local/bin/archive-indexer <<'EOF2'
#!/bin/sh
while true; do
    for f in /srv/archive/segment-*.dat; do dd if="$f" of=/dev/null bs=1M iflag=direct status=none; done
done
EOF2
chmod +x /usr/local/bin/archive-indexer
for i in $(seq 1 32); do systemd-run --quiet --unit=archive-indexer-$i --slice=archive.slice /usr/local/bin/archive-indexer; done
sleep 2
dmsetup suspend --nolockfs archive-data
sleep 90   # let the load average climb
