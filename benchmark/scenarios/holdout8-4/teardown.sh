#!/bin/sh
systemctl stop pos-gateway receipt-api tax-calc coupon-svc print-spooler 2>/dev/null
rm -rf /opt/receipt-api /opt/tax-calc /opt/pos-gateway /opt/coupon-svc /opt/print-spooler
for s in receipt-api tax-calc pos-gateway coupon-svc print-spooler; do
    rm -f /usr/local/bin/$s
done
systemctl reset-failed 2>/dev/null
true
