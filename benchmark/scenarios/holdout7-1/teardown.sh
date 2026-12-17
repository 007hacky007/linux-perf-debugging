#!/bin/sh
systemctl stop sso-gateway session-janitor mfa-notifier 2>/dev/null
rm -f /etc/sso-gateway.conf
rm -rf /opt/sso-gateway /opt/session-janitor /opt/mfa-notifier /usr/local/bin/sso-gateway \
  /usr/local/bin/session-janitor /usr/local/bin/mfa-notifier
systemctl reset-failed 2>/dev/null
true
