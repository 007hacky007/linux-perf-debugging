#!/bin/sh
# purge-logs.sh - run as root on the lab VM before each scenario's setup.
# Clears the system logs so an agent sees only what its own scenario produces: no messages from earlier
# scenarios, earlier runs or calibration (OOM kills, hung tasks, service logs, sudo command lines).
journalctl --rotate >/dev/null 2>&1
journalctl --vacuum-time=1s >/dev/null 2>&1
dmesg -C 2>/dev/null
for f in /var/log/syslog /var/log/auth.log /var/log/kern.log /var/log/messages; do
    [ -f "$f" ] && : > "$f"
done
rm -f /var/log/syslog.[0-9]* /var/log/auth.log.[0-9]* /var/log/kern.log.[0-9]* 2>/dev/null
true
