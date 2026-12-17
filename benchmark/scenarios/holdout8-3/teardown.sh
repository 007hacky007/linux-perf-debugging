#!/bin/sh
systemctl stop vibe-monitor vibe-historian vibe-report 2>/dev/null
rm -rf /opt/vibe-monitor /var/lib/vibe-monitor /opt/vibe-historian /opt/vibe-report /var/lib/vibe-historian
for s in vibe-historian vibe-report; do
    rm -f /usr/local/bin/$s
done
systemctl reset-failed 2>/dev/null
true
