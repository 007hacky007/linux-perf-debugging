#!/bin/sh
# Build the nested guest the steal-time scenario needs (run once on the test VM, as root).
# Needs: KVM inside the test VM (nested virtualization), qemu-system-x86, qemu-utils, cloud-image-utils, wget.
# Makes /var/lib/lab-data/guest with base.qcow2 (Ubuntu 24.04 with sysstat, BCC, bpftrace, perf), seed.iso and an
# SSH key; the guest is reached at 127.0.0.1:10022 while the scenario runs.
set -eu
G=/var/lib/lab-data/guest
mkdir -p "$G"
cd "$G"
[ -f key ] || ssh-keygen -q -t ed25519 -N '' -f key
[ -f noble.img ] || wget -q -O noble.img https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img
PUB=$(cat key.pub)
cat > user-data <<CFG
#cloud-config
users:
  - name: ubuntu
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    ssh_authorized_keys: [$PUB]
package_update: true
packages: [sysstat, bpfcc-tools, bpftrace, procps, strace]
runcmd:
  - apt-get install -y linux-tools-\$(uname -r) linux-tools-generic || true
  - systemctl disable --now unattended-upgrades apt-daily.timer apt-daily-upgrade.timer || true
power_state: {mode: poweroff, timeout: 600}
CFG
printf 'instance-id: lab-guest\nlocal-hostname: pricing-vm\n' > meta-data
cloud-localds seed.iso user-data meta-data
cp noble.img base.qcow2
qemu-img resize -q base.qcow2 12G
timeout 900 qemu-system-x86_64 -enable-kvm -cpu host -smp 2 -m 2048 -nographic \
    -drive file=base.qcow2,if=virtio -drive file=seed.iso,if=virtio,format=raw \
    -nic user,model=virtio-net-pci > firstboot.log 2>&1
echo "guest image ready in $G"
