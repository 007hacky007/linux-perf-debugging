#!/bin/sh
systemctl stop billing-run tariff-api archive-verify 2>/dev/null
rm -rf /srv/archive/ledger-2025-q4.tar /opt/tariff-api /opt/billing-run /opt/archive-verify \
  /usr/local/bin/tariff-api /usr/local/bin/billing-run /usr/local/bin/archive-verify
rmdir /srv/archive 2>/dev/null
systemctl reset-failed 2>/dev/null
true
