#!/bin/sh
# clean-tmp.sh - run as root on the lab VM before each scenario's setup, after purge-logs.sh.
# Removes what earlier runs left in /tmp and /var/tmp (trace data, scripts, nstat history), so a run neither sees
# nor collides with another run's files. Keeps what the system itself keeps there.
for d in ${LAB_TMP_DIRS:-/tmp /var/tmp}; do
    [ -d "$d" ] || continue
    for p in "$d"/* "$d"/.[!.]* "$d"/..?*; do
        [ -e "$p" ] || [ -L "$p" ] || continue
        case "${p##*/}" in
            .*-unix|systemd-private-*|snap-private-tmp|cloud-init) continue ;;
        esac
        rm -rf -- "$p"
    done
done
true
