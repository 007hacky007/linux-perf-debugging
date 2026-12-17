docker rm -f payout-worker >/dev/null 2>&1
docker rmi -f payout-worker:2.3 >/dev/null 2>&1
systemctl stop ledger-api corp-dns 2>/dev/null
ip netns del corp 2>/dev/null
ip link del corp0 2>/dev/null
[ -z "$(ls -A /run/netns 2>/dev/null)" ] && umount /run/netns 2>/dev/null && rmdir /run/netns 2>/dev/null
rm -rf /opt/payout-worker /opt/ledger-api /opt/corp-dns /usr/local/bin/ledger-api /usr/local/bin/corp-dns
systemctl reset-failed 2>/dev/null
true
