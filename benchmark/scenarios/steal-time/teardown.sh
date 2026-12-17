G=/var/lib/lab-data/guest
systemctl stop hv-neighbours 2>/dev/null
[ -f $G/run.pid ] && kill "$(cat $G/run.pid)" 2>/dev/null
sleep 2
pkill -f "file=run.qcow2" 2>/dev/null
rm -f $G/run.qcow2 $G/run.pid
systemctl reset-failed 2>/dev/null
true
