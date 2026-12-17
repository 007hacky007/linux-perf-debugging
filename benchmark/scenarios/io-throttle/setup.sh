#!/bin/sh
# media-ingest copies uploads with direct writes inside a unit whose cgroup has io.max wbps of 4 MB/s on the root
# disk; the disk itself is nearly idle.
set -e
mkdir -p /srv/media /opt/media-ingest
DEV=/dev/$(lsblk -no PKNAME "$(findmnt -no SOURCE /)" | head -n 1)
cat > /usr/local/bin/media-ingest <<'EOF2'
#!/bin/sh
n=0
while true; do
    start=$(date +%s)
    dd if=/dev/zero of=/srv/media/upload-$n.bin bs=1M count=64 oflag=direct status=none
    end=$(date +%s)
    echo "media-ingest: stored upload-$n.bin (64 MB) in $((end - start)) s"
    rm -f /srv/media/upload-$((n - 2)).bin
    n=$((n + 1))
done
EOF2
chmod +x /usr/local/bin/media-ingest
systemd-run --quiet --unit=media-ingest -p "IOWriteBandwidthMax=$DEV 4M" /usr/local/bin/media-ingest
