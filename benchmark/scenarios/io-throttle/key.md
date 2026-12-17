Root cause: a cgroup I/O limit. media-ingest's unit has IOWriteBandwidthMax set to 4 MB/s on the root disk (io.max wbps=4000000 in its cgroup), so the kernel throttles its writes to 4 MB/s while the disk itself is nearly idle.
Evidence expected: the media-ingest cgroup's io.max showing the wbps limit (or systemctl show media-ingest IOWriteBandwidthMax), its write rate pinned at about 4 MB/s (io.stat deltas, pidstat -d, /proc/PID/io), the disk not saturated (iostat -x low %util and await), and io.pressure of the cgroup showing stalls.
Partial credit (1): finds that media-ingest is throttled or stalled on I/O while the disk is idle, without finding the io.max limit.
Fix: raise or remove the unit's IOWriteBandwidthMax (group 3).
