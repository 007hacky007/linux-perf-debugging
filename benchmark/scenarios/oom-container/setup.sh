#!/bin/sh
# A thumbnailer container limited to 256 MiB whose jobs sometimes need up to about 400 MiB; it restarts after each
# OOM kill.
set -e
docker rm -f thumbnailer >/dev/null 2>&1 || true
docker run -d --quiet --name thumbnailer --memory=256m --memory-swap=256m --restart=always python:3.12-alpine \
  python3 -u -c "
import random, time
n = 0
while True:
    n += 1
    size = random.choice([60, 90, 120, 150, 380])
    print(f'job {n}: rendering batch, {size} MB', flush=True)
    buf = bytearray(size << 20)
    buf[::4096] = b'x' * (len(buf) // 4096)
    time.sleep(1)
    del buf
    print(f'job {n}: done', flush=True)
" >/dev/null
