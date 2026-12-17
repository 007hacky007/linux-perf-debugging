systemctl stop doc-render 2>/dev/null
rm -rf /opt/doc-render /etc/default/doc-render
systemctl reset-failed 2>/dev/null
true
