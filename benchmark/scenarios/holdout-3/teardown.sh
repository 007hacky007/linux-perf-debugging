systemctl stop session-api fleet-telemetry 2>/dev/null
rm -rf /opt/session-api /opt/fleet-telemetry
systemctl reset-failed 2>/dev/null
true
