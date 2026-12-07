#!/bin/sh
# Two tenants on one disk: tenant-a's database commits small synced writes; tenant-b's analytics scan runs random
# direct reads at a high queue depth over a large file and saturates the disk.
set -e
mkdir -p /srv/tenant-a /srv/tenant-b
if [ ! -f /var/lib/lab-data/tenant-b-warehouse.dat ]; then
  dd if=/dev/zero of=/var/lib/lab-data/tenant-b-warehouse.dat bs=1M count=8192 status=none
fi
ln -sf /var/lib/lab-data/tenant-b-warehouse.dat /srv/tenant-b/warehouse.dat
ln -sf /usr/bin/fio /usr/local/bin/warehouse-scan
cat > /usr/local/bin/tenant-a-db <<'PY'
#!/usr/bin/env python3
import os
fd = os.open("/srv/tenant-a/wal.log", os.O_WRONLY | os.O_CREAT | os.O_TRUNC)
n = 0
while True:
    os.write(fd, b"c" * 4096)
    os.fsync(fd)
    n += 1
    if n % 25000 == 0:
        os.ftruncate(fd, 0)
        os.lseek(fd, 0, 0)
PY
chmod +x /usr/local/bin/tenant-a-db
systemd-run --quiet --unit=tenant-a-db --slice=tenant-a /usr/local/bin/tenant-a-db
systemd-run --quiet --unit=tenant-b-analytics --slice=tenant-b /usr/local/bin/warehouse-scan --name=scan \
  --filename=/srv/tenant-b/warehouse.dat --readonly --rw=randread --bs=4k --direct=1 --ioengine=libaio \
  --iodepth=64 --numjobs=4 --time_based --runtime=86400 --group_reporting --output=/dev/null
