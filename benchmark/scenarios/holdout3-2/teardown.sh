tmux kill-session -t case-41872 2>/dev/null
pkill -f 'case-41872' 2>/dev/null
sleep 1
tmux ls >/dev/null 2>&1 || rm -rf /tmp/tmux-0
systemctl stop search-indexer 2>/dev/null
rm -rf /opt/search-indexer /var/lib/search-indexer /root/case-41872
systemctl reset-failed 2>/dev/null
true
