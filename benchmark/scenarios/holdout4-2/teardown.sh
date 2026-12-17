systemctl stop shop-frontend stock-sync price-svc 2>/dev/null
nft list table inet host-firewall >/dev/null 2>&1 && nft delete table inet host-firewall
m=$(cat /opt/shop-frontend/.ctm 2>/dev/null)
case "$m" in ''|*[!0-9]*|8192) m=262144 ;; esac
[ -w /proc/sys/net/netfilter/nf_conntrack_max ] && echo "$m" > /proc/sys/net/netfilter/nf_conntrack_max
rm -f /etc/sysctl.d/70-conntrack.conf
rm -rf /opt/shop-frontend /opt/price-svc /opt/stock-sync /usr/local/bin/shop-frontend /usr/local/bin/price-svc \
  /usr/local/bin/stock-sync
systemctl reset-failed 2>/dev/null
true
