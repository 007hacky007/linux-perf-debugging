systemctl stop event-ingest 2>/dev/null
cs=$(cat /opt/event-ingest/.cs-saved 2>/dev/null)
[ -n "$cs" ] && [ "$cs" != acpi_pm ] || cs=kvm-clock
echo "$cs" > /sys/devices/system/clocksource/clocksource0/current_clocksource
rm -rf /opt/event-ingest
systemctl reset-failed 2>/dev/null
true
