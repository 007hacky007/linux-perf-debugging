#!/bin/sh
# A local HTTP API on 127.0.0.1:8080 and a client that calls it; the loopback device drops 5% of packets.
set -e
systemd-run --quiet --unit=stock-api python3 -m http.server 8080 --bind 127.0.0.1 --directory /usr/share/doc
systemd-run --quiet --unit=stock-client /bin/sh -c 'while true; do curl -s -o /dev/null http://127.0.0.1:8080/; sleep 0.05; done'
tc qdisc add dev lo root netem loss 5%
