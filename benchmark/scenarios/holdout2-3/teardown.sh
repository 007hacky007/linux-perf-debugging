systemctl stop backup-replicator dr-receiver 2>/dev/null
ip netns del drsite 2>/dev/null
ip link del rep0 2>/dev/null
[ -z "$(ls -A /run/netns 2>/dev/null)" ] && umount /run/netns 2>/dev/null && rmdir /run/netns 2>/dev/null
rm -rf /opt/backup-replicator /opt/dr-receiver /etc/backup-replicator.conf /usr/local/bin/backup-replicator \
  /usr/local/bin/dr-receiver
systemctl reset-failed 2>/dev/null
true
