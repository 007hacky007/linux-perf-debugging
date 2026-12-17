#!/bin/sh
systemctl stop report-publisher share-sync metrics-push 2>/dev/null
rm -rf /srv/exports/partners /var/lib/share-sync /opt/report-publisher /opt/share-sync /opt/metrics-push \
  /usr/local/bin/report-publisher /usr/local/bin/share-sync /usr/local/bin/metrics-push
rmdir /srv/exports 2>/dev/null
systemctl reset-failed 2>/dev/null
true
