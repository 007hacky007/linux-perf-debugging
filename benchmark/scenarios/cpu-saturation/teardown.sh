systemctl stop metrics-agent ci-runner 2>/dev/null
rm -f /usr/local/bin/metrics-collector /usr/local/bin/ci-build
systemctl reset-failed 2>/dev/null
true
