#!/bin/bash
# Boot the shipped installer kernel and initramfs with no writable disk or NIC.
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
iso=$(realpath "$1")
cd "$work"
xorriso -osirrox on -indev "$iso" -extract /install.amd ./boot
for archive in boot/initrd.gz boot/gtk/initrd.gz; do
    gzip -dc "$archive" | cpio -i --to-stdout preseed.cfg > seed
    grep -Fq 'in-target sh /opt/whatssip-image/provision.sh' seed
done
status=0
timeout 75s qemu-system-x86_64 -m 1024 -nic none -display none -no-reboot \
    -kernel boot/vmlinuz -initrd boot/initrd.gz -cdrom "$iso" \
    -append 'console=ttyS0,115200 DEBIAN_FRONTEND=text' -serial file:console || status=$?
[[ $status == 124 ]]
grep -Ei 'Select a language|Choose language|Choose a language|Choose the language|Language:|English - English' console || { tail -50 console; exit 1; }
