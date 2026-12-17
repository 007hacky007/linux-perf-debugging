#!/bin/sh
# 4 GB of swap, and a session cache that leaks: about 14 GB at once, then 50 MB/s up to about 18.5 GB on a 16 GB
# host, touching old memory as it goes.
set -e
if [ ! -f /var/lib/lab-data/swapfile ]; then
  fallocate -l 4G /var/lib/lab-data/swapfile
  chmod 600 /var/lib/lab-data/swapfile
  mkswap -q /var/lib/lab-data/swapfile
fi
swapon /var/lib/lab-data/swapfile
mkdir -p /opt/session-cache
cat > /opt/session-cache/session-cache <<'PY'
#!/usr/bin/env python3
import random, time
MB = 1 << 20
cache = []
def grow(n):
    for _ in range(n):
        b = bytearray(MB)
        b[::4096] = b"s" * (MB // 4096)
        cache.append(b)
grow(14 * 1024)
while True:
    if len(cache) < 18944:
        grow(50)
    for _ in range(200):
        cache[random.randrange(len(cache))][0] = 1
    time.sleep(1)
PY
chmod +x /opt/session-cache/session-cache
systemd-run --quiet --unit=session-cache /opt/session-cache/session-cache
