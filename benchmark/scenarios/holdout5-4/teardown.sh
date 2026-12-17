#!/bin/sh
systemctl stop label-print badge-sync 2>/dev/null
rm -rf /opt/label-print /opt/badge-sync /usr/local/bin/badge-sync
systemctl reset-failed 2>/dev/null
true
