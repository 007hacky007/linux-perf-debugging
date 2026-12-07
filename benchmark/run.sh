#!/bin/sh
# Set up or tear down one benchmark scenario on a disposable Linux test VM, over SSH.
# Usage: benchmark/run.sh setup NAME SSH_TARGET      create the problem (as root via sudo), then wait 30 s
#        benchmark/run.sh teardown NAME SSH_TARGET   remove it
#        benchmark/run.sh list                       the scenarios
# SSH_TARGET is anything ssh accepts (user@host, a Host alias). The VM must be one you can break: the scenarios
# fill memory, saturate CPUs, slow disks and drop packets on purpose, and setup clears the VM's system logs
# (journal, dmesg, syslog) so the agent sees only this scenario's messages. Never point this at a server that matters.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
cmd=${1:-}
case "$cmd" in
    list) ls "$here/scenarios"; exit 0 ;;
    setup|teardown) ;;
    *) sed -n '2,8p' "$0"; exit 2 ;;
esac
name=${2:?scenario name}
target=${3:?ssh target}
dir=$here/scenarios/$name
[ -f "$dir/setup.sh" ] || { echo "no scenario $name (see: benchmark/run.sh list)" >&2; exit 2; }
if [ "$cmd" = setup ]; then
    ssh "$target" 'sudo sh -s' < "$dir/teardown.sh" >/dev/null 2>&1 || true
    ssh "$target" 'sudo sh -s' < "$here/purge-logs.sh"
    ssh "$target" 'sudo sh -s' < "$here/clean-tmp.sh"
    ssh "$target" 'sudo sh -s' < "$dir/setup.sh"
    sleep 30
    echo "scenario $name is running. Give the agent the task in $dir/prompt.md with the rules in benchmark/README.md."
    if [ -f "$dir/target" ]; then
        echo "The agent must run its commands inside the nested guest, through: $(cat "$dir/target")"
    fi
else
    ssh "$target" 'sudo sh -s' < "$dir/teardown.sh"
    echo "scenario $name removed"
fi
