#!/bin/bash
# Only use with a pristine, verified Raspberry Pi OS Lite root and boot partition.
set -euo pipefail
root=$(realpath "$1")
project=$(dirname "$0")
[[ $EUID == 0 && $root != / && -f $root/etc/rpi-issue ]]
mountpoint -q "$root"
mountpoint -q "$root/boot/firmware"
[[ $(chroot "$root" dpkg --print-architecture) == arm64 ]]
[[ ! -e $root/usr/sbin/policy-rc.d && ! -L $root/usr/sbin/policy-rc.d ]]
[[ ! -e $root/var/lib/whatssip && ! -e $root/etc/whatssip-appliance ]]
bash "$project/payload.sh" "$2" "$root/opt/whatssip-image" pi
printf '#!/bin/sh\nexit 101\n' > "$root/usr/sbin/policy-rc.d"
chmod 755 "$root/usr/sbin/policy-rc.d"
if [[ -e $root/etc/resolv.conf || -L $root/etc/resolv.conf ]]; then
    mv "$root/etc/resolv.conf" "$root/etc/resolv.conf.image"
fi
cp -L /etc/resolv.conf "$root/etc/resolv.conf"
export DEBIAN_FRONTEND=noninteractive
chroot "$root" apt-get update
chroot "$root" apt-get install -y --no-install-recommends adduser ca-certificates curl init-system-helpers openssl python3 sudo ufw openssh-server plymouth plymouth-themes librsvg2-bin
chroot "$root" apt-get clean
sed -i '1s/$/ quiet splash/' "$root/boot/firmware/cmdline.txt"
rm "$root/usr/sbin/policy-rc.d" "$root/etc/resolv.conf"
if [[ -e $root/etc/resolv.conf.image || -L $root/etc/resolv.conf.image ]]; then
    mv "$root/etc/resolv.conf.image" "$root/etc/resolv.conf"
fi
printf '%s\n' 'WhatsSIP-Setup!' | openssl passwd -6 -stdin | chroot "$root" sh /opt/whatssip-image/provision.sh
rm -r "$root/opt/whatssip-image"
