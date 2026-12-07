systemctl stop media-ingest 2>/dev/null
rm -rf /srv/media /opt/media-ingest /usr/local/bin/media-ingest
systemctl reset-failed 2>/dev/null
true
