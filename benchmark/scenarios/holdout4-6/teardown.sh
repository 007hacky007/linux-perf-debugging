systemctl stop invoice-archive media-backup 2>/dev/null
s=$(cat /opt/media-backup/.sch 2>/dev/null)
case "$s" in ''|mq-deadline) s=none ;; esac
[ -n "$s" ] && grep -qw "$s" /sys/block/sda/queue/scheduler && echo "$s" > /sys/block/sda/queue/scheduler
rm -f /etc/udev/rules.d/60-io-scheduler.rules
rm -rf /srv/invoices /srv/media /opt/invoice-archive /opt/media-backup /usr/local/bin/invoice-archive \
  /usr/local/bin/media-backup
systemctl reset-failed 2>/dev/null
true
