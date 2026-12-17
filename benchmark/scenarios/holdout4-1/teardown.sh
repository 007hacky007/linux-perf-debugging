systemctl stop doc-search report-cache 2>/dev/null
hp=$(cat /opt/doc-search/.hp 2>/dev/null)
case "$hp" in ''|*[!0-9]*|6144) hp=0 ;; esac
echo "$hp" > /proc/sys/vm/nr_hugepages
rm -f /etc/sysctl.d/60-pgsql-hugepages.conf
rm -rf /srv/docsearch /opt/doc-search /opt/report-cache /usr/local/bin/doc-search /usr/local/bin/report-cache
systemctl reset-failed 2>/dev/null
true
