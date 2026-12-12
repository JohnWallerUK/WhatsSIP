#!/bin/sh
# Appliance-only first boot package configuration.
set -eu
umask 077
marker=/etc/whatssip-appliance
if [ "$(id -u)" != 0 ] || [ -L "$marker" ] || [ ! -f "$marker" ] ||
   [ "$(stat -c '%u:%a' "$marker")" != 0:644 ] ||
   [ "$(cat "$marker")" != whatssip-appliance-v1 ]; then
    echo 'Refusing setup: valid root-owned appliance marker required.' >&2
    exit 1
fi
# Generate missing host keys on the actual appliance, never overwrite existing keys.
ssh-keygen -A
# Reserve SSH before UFW is enabled, without enabling a firewall here.
if [ -x /usr/sbin/ufw ]; then
    /usr/sbin/ufw allow 22/tcp
fi
# The image builder must unpack, not configure, the package.
# Configuration on the target generates device-specific keys.
status=$(dpkg-query -W -f='${db:Status-Status}' whatssip)
case "$status" in
    unpacked|half-configured) dpkg --configure whatssip ;;
    installed) ;;
    *) echo "Unexpected WhatsSIP package status: $status" >&2; exit 1 ;;
esac
systemctl enable whatssip.service
systemctl start whatssip.service
systemctl is-active --quiet whatssip.service
