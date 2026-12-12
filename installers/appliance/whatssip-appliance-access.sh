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
