#!/bin/sh
docker rm -f rate-engine rate-engine-build >/dev/null 2>&1
docker rmi rate-engine:3.8.2 >/dev/null 2>&1
rm -rf /opt/rate-engine
systemctl reset-failed 2>/dev/null
true
