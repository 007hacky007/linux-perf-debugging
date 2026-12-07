#!/bin/sh
# A metrics agent running 16 CPU-bound workers on an 8-CPU host, next to a single-threaded CI build loop.
set -e
cat > /usr/local/bin/metrics-collector <<'PY'
#!/usr/bin/env python3
while True:
    sum(i * i for i in range(100000))
PY
cp /usr/local/bin/metrics-collector /usr/local/bin/ci-build
chmod +x /usr/local/bin/metrics-collector /usr/local/bin/ci-build
systemd-run --quiet --unit=metrics-agent /bin/sh -c 'for i in $(seq 16); do /usr/local/bin/metrics-collector & done; wait'
systemd-run --quiet --unit=ci-runner /usr/local/bin/ci-build
