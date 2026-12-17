#!/bin/sh
systemctl stop booking-api seat-inventory fare-sync 2>/dev/null
rm -rf /opt/booking-api /opt/seat-inventory /opt/fare-sync /etc/booking-api.conf /usr/local/bin/booking-api \
  /usr/local/bin/seat-inventory /usr/local/bin/fare-sync
systemctl reset-failed 2>/dev/null
true
