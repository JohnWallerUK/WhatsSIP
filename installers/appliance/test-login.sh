#!/bin/bash
# Run only inside an isolated Debian test container.
set -euo pipefail
test -f /.dockerenv
cd /test
echo whatssip-appliance-v1 > /etc/whatssip-appliance
chmod 644 /etc/whatssip-appliance
case "$1" in
    img)
        touch /etc/rpi-issue
        useradd -m pi
        printf '%s\n' 'WhatsSIP-Setup!' | openssl passwd -6 -stdin | sh whatssip-appliance-login.sh
        ;;
    iso)
        useradd -m -s /bin/bash administrator
        password=$(openssl rand -hex 16)
        printf 'administrator:%s\n' "$password" | chpasswd
        sh whatssip-appliance-login.sh
        ;;
    *) exit 2 ;;
esac
systemctl is-enabled ssh.service
printf '%s\n' "${password:-}" | python3 test-login.py
