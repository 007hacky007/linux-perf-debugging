systemctl stop volume-backup login-api 2>/dev/null
docker unpause session-store >/dev/null 2>&1
docker rm -f session-store >/dev/null 2>&1
rm -rf /srv/session-store /var/backups/session-store /opt/login-api /opt/session-store /opt/volume-backup \
  /usr/local/bin/login-api
systemctl reset-failed 2>/dev/null
true
