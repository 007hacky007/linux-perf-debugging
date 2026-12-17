#!/bin/sh
# A worker whose working set (about 700 MB) is above its cgroup memory.high (300 MB). No swap.
systemd-run --quiet --unit=report-worker -p MemoryHigh=300M \
  python3 -c "
import time
buf = [bytearray(1024 * 1024) for _ in range(700)]
while True:
    for b in buf:
        b[0] = (b[0] + 1) % 256
    time.sleep(0.01)
"
