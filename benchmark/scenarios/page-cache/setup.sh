#!/bin/sh
# catalog-search reads a 6 GB data set at random; a new ml-train service holds 11 GB of anonymous memory, so the
# page cache has room for only part of the data set. No swap.
set -e
if [ ! -f /var/lib/lab-data/catalog.bin ]; then
  dd if=/dev/urandom of=/var/lib/lab-data/catalog.bin bs=1M count=6144 status=none
fi
mkdir -p /srv/catalog
ln -sf /var/lib/lab-data/catalog.bin /srv/catalog/index.bin
mkdir -p /opt/catalog /opt/ml
cat > /opt/ml/ml-train <<'PY'
#!/usr/bin/env python3
import time
MB = 1 << 20
model = []
for _ in range(11 * 1024):
    b = bytearray(MB)
    b[::4096] = b"m" * (MB // 4096)
    model.append(b)
while True:
    time.sleep(10)
PY
cat > /opt/catalog/catalog-search <<'PY'
#!/usr/bin/env python3
import os, random
fd = os.open("/srv/catalog/index.bin", os.O_RDONLY)
size = os.fstat(fd).st_size
os.posix_fadvise(fd, 0, 0, os.POSIX_FADV_RANDOM)
while True:
    os.pread(fd, 4096, random.randrange(size // 4096) * 4096)
PY
chmod +x /opt/ml/ml-train /opt/catalog/catalog-search
systemd-run --quiet --unit=ml-train /opt/ml/ml-train
sleep 20
systemd-run --quiet --unit=catalog-search /opt/catalog/catalog-search
