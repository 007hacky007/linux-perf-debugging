systemctl stop checkout-api video-transcode 2>/dev/null
rm -rf /opt/checkout-api /usr/local/bin/checkout-api
systemctl reset-failed 2>/dev/null
true
