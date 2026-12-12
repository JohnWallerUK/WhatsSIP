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
[ ! -e /var/lib/whatssip-appliance/configured ] || exit 0
bootstrap=/usr/local/lib/whatssip-bootstrap
if [ -f /etc/rpi-issue ]; then
    echo "Verifying WhatsSIP for first boot. Check network and DNS if this step retries."
    python3 -I "$bootstrap/bootstrap.py"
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
systemctl enable --now whatssip-update.timer
if [ -f /etc/rpi-issue ]; then
    python3 -I "$bootstrap/bootstrap.py" --health
fi
install -d -m 0700 /var/lib/whatssip-appliance
touch /var/lib/whatssip-appliance/configured
systemctl disable whatssip-appliance-firstboot.service whatssip-appliance-access.service
rm -f "$bootstrap/gh" "$bootstrap/updater.py" "$bootstrap/test-digest" "$bootstrap/bootstrap.py"
