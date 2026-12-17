#!/bin/sh
systemctl stop loyalty-api points-db reward-mailer shop-sessions 2>/dev/null
nft delete table inet host-guard 2>/dev/null
rm -f /etc/sysctl.d/62-conntrack-hardening.conf
if [ -f /var/lib/host-guard/sysctl.saved ]; then
    sysctl -q -w net.netfilter.nf_conntrack_tcp_timeout_established="$(cat /var/lib/host-guard/est.saved)"
    sysctl -q -w net.netfilter.nf_conntrack_tcp_loose="$(cat /var/lib/host-guard/loose.saved)"
fi
rm -rf /var/lib/host-guard /opt/loyalty-api /opt/points-db /opt/reward-mailer /opt/shop-sessions
for s in loyalty-api points-db reward-mailer shop-sessions; do
    rm -f /usr/local/bin/$s
done
systemctl reset-failed 2>/dev/null
true
