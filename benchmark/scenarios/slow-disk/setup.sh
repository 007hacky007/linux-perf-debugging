#!/bin/sh
# /srv/inventory on a device with about 40 ms added latency per I/O (device-mapper delay over a loop file),
# and a writer that fsyncs small records to it.
set -e
mkdir -p /var/lib/inv /srv/inventory
truncate -s 1G /var/lib/inv/backing.img
LOOP=$(losetup --find --show /var/lib/inv/backing.img)
SECTORS=$(blockdev --getsz "$LOOP")
echo "0 $SECTORS delay $LOOP 0 40" | dmsetup create inventory-data
mkfs.ext4 -q /dev/mapper/inventory-data
mount /dev/mapper/inventory-data /srv/inventory
systemd-run --quiet --unit=inventory-writer python3 -c "
import os, time
fd = os.open('/srv/inventory/journal.dat', os.O_WRONLY | os.O_CREAT | os.O_APPEND)
while True:
    os.write(fd, b'x' * 4096)
    os.fsync(fd)
"
