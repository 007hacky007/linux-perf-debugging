systemctl stop backup-verify 2>/dev/null
rm -f /etc/udev/rules.d/60-db-readahead.rules
ra=$(cat /opt/backup-verify/.ra-saved 2>/dev/null)
[ -n "$ra" ] && [ "$ra" != 0 ] || ra=128
echo "$ra" > /sys/block/sda/queue/read_ahead_kb
rm -rf /srv/backups /opt/backup-verify /usr/local/bin/backup-verify
systemctl reset-failed 2>/dev/null
true
