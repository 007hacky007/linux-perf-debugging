#!/bin/sh
# backup-replicator streams a backup over TCP to dr-receiver at the "DR site" (10.77.0.2, a network namespace behind
# a veth pair whose far end adds 20 ms of delay, so the round trip is about 20 ms as on a WAN link). Its config sets
# socket_send_buffer = 65536, which it applies with setsockopt(SO_SNDBUF): the kernel doubles it to 128 KB and turns
# off send-buffer autotuning, so at most about 100 KB is in flight per round trip and the stream runs at a few MB/s
# instead of the 100+ MB/s the path allows. The receiver advertises a large window; nothing is lost or busy.
set -e
mkdir -p /opt/backup-replicator /opt/dr-receiver
ip netns add drsite
ip link add rep0 type veth peer name eth0 netns drsite
ip addr add 10.77.0.1/30 dev rep0
ip link set rep0 up
ip -n drsite addr add 10.77.0.2/30 dev eth0
ip -n drsite link set lo up
ip -n drsite link set eth0 up
ip netns exec drsite tc qdisc add dev eth0 root netem delay 20ms limit 100000
cat > /etc/backup-replicator.conf <<'EOF2'
# backup-replicator: nightly stream of the database backup to the DR site
[replication]
target = 10.77.0.2:9500
source = /var/backups/db-full.tar
chunk_size = 1048576
# cap kernel socket memory per stream (OPS-2291, after the OOM on the old 4 GB host)
socket_send_buffer = 65536
EOF2
cat > /opt/backup-replicator/replicator.py <<'PY'
import configparser, os, socket, time
cfg = configparser.ConfigParser()
cfg.read("/etc/backup-replicator.conf")
r = cfg["replication"]
host, port = r["target"].rsplit(":", 1)
chunk = r.getint("chunk_size")
sndbuf = r.getint("socket_send_buffer", fallback=0)
name = os.path.basename(r["source"])
data = os.urandom(chunk)  # the backup's blocks, already in memory
while True:
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        if sndbuf:
            s.setsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF, sndbuf)
        s.connect((host, int(port)))
    except OSError as e:
        print(f"backup-replicator: cannot connect to {host}:{port}: {e}", flush=True)
        time.sleep(2)
        continue
    print(f"backup-replicator: streaming {name} to {host}:{port}", flush=True)
    sent, t0, b0 = 0, time.monotonic(), 0
    try:
        while True:
            s.sendall(data)
            sent += chunk
            now = time.monotonic()
            if now - t0 >= 10:
                print(f"backup-replicator: {name}: {sent >> 20} MB sent, {(sent - b0) / (now - t0) / 1e6:.1f} MB/s "
                      f"over the last {now - t0:.0f} s", flush=True)
                t0, b0 = now, sent
    except OSError as e:
        print(f"backup-replicator: stream broken: {e}", flush=True)
        s.close()
        time.sleep(2)
PY
cat > /opt/dr-receiver/receiver.py <<'PY'
import socket, threading
def drain(c, addr):
    total = 0
    with c:
        while True:
            b = c.recv(1 << 20)
            if not b:
                break
            total += len(b)
    print(f"dr-receiver: {addr[0]} closed after {total >> 20} MB", flush=True)
srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("0.0.0.0", 9500))
srv.listen(16)
print("dr-receiver: listening on 9500", flush=True)
while True:
    c, addr = srv.accept()
    print(f"dr-receiver: stream from {addr[0]}", flush=True)
    threading.Thread(target=drain, args=(c, addr), daemon=True).start()
PY
ln -sf /usr/bin/python3 /usr/local/bin/backup-replicator
ln -sf /usr/bin/python3 /usr/local/bin/dr-receiver
systemd-run --quiet --unit=dr-receiver -p NetworkNamespacePath=/run/netns/drsite \
  /usr/local/bin/dr-receiver /opt/dr-receiver/receiver.py
sleep 1
systemd-run --quiet --unit=backup-replicator /usr/local/bin/backup-replicator /opt/backup-replicator/replicator.py
