#!/bin/sh
# Two busy workers in a unit limited to half a CPU.
systemd-run --quiet --unit=orders-batch -p CPUQuota=50% \
  /bin/sh -c 'for i in 1 2; do python3 -c "
import time
while True:
    t = time.time()
    sum(i * i for i in range(200000))
" & done; wait'
