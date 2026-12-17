#!/bin/sh
# A 2-vCPU guest (pricing-vm) whose vCPU threads share host CPUs 6-7 with four busy host processes, so the guest
# sees steal time. Its pricing-batch job is CPU-bound. The agent works inside the guest (see target).
set -e
G=/var/lib/lab-data/guest
cd $G
rm -f run.qcow2 run.pid
qemu-img create -q -f qcow2 -b base.qcow2 -F qcow2 run.qcow2
qemu-system-x86_64 -enable-kvm -cpu host -smp 2 -m 2048 -display none -daemonize -pidfile $G/run.pid \
  -drive file=run.qcow2,if=virtio -drive file=seed.iso,if=virtio,format=raw \
  -nic user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:10022-:22
taskset -a -cp 6,7 "$(cat run.pid)" >/dev/null
SSH="ssh -p 10022 -i $G/key -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5 ubuntu@127.0.0.1"
for i in $(seq 60); do $SSH true 2>/dev/null && break; sleep 3; done
$SSH true
$SSH "sudo systemd-run --quiet --unit=pricing-batch python3 -c 'while True: sum(i * i for i in range(100000))'"
systemd-run --quiet --unit=hv-neighbours taskset -c 6,7 /bin/sh -c \
  'for i in 1 2 3 4; do python3 -c "while True: pass" & done; wait'
