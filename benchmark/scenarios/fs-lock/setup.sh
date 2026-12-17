#!/bin/sh
# 16 log-shipper workers write 64 KB blocks at random offsets into the same file; ext4 buffered writes take the
# file's inode lock, so the workers queue on it.
set -e
mkdir -p /srv/logship /opt/log-shipper
[ -f /srv/logship/segment.dat ] || dd if=/dev/zero of=/srv/logship/segment.dat bs=1M count=512 status=none
cat > /opt/log-shipper/log-shipper <<'PY'
#!/usr/bin/env python3
import os, random
fd = os.open("/srv/logship/segment.dat", os.O_WRONLY)
blocks = (512 << 20) // 65536
data = os.urandom(65536)
while True:
    os.pwrite(fd, data, random.randrange(blocks) * 65536)
PY
chmod +x /opt/log-shipper/log-shipper
systemd-run --quiet --unit=log-shipper /bin/sh -c 'for i in $(seq 16); do /opt/log-shipper/log-shipper & done; wait'
