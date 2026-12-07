systemctl stop image-resizer 2>/dev/null
systemctl reset-failed image-resizer 2>/dev/null
rm -f /etc/image-resizer.conf
systemctl reset-failed 2>/dev/null
true
