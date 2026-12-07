systemctl stop notify-api notify-mailer 2>/dev/null
rm -rf /var/spool/notify-mailer /opt/notify-mailer /opt/notify-api /usr/local/bin/notify-mailer /usr/local/bin/notify-api
systemctl reset-failed 2>/dev/null
true
