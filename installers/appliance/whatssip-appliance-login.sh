#!/bin/sh
# Appliance-only login provisioning during image assembly.
set -eu
umask 077
marker=/etc/whatssip-appliance
if [ "$(id -u)" != 0 ] || [ -L "$marker" ] || [ ! -f "$marker" ] ||
   [ "$(stat -c '%u:%a' "$marker")" != 0:644 ] ||
   [ "$(cat "$marker")" != whatssip-appliance-v1 ]; then
    echo 'Refusing setup: valid root-owned appliance marker required.' >&2
    exit 1
fi

# Only the image builder calls this with a freshly staged filesystem.
# Never replace a user's password on a repeat invocation.
if [ -f /etc/rpi-issue ]; then
    if getent passwd administrator >/dev/null; then
        echo 'Refusing to reset an existing administrator.' >&2
        exit 1
    fi
    install -d /etc/cloud
    touch /etc/cloud/cloud-init.disabled
    systemctl mask userconfig.service
    rm -f /etc/ssh/sshd_config.d/rename_user.conf /etc/sudoers.d/010_pi-nopasswd
    rm -f /etc/systemd/system/getty@tty1.service.d/autologin.conf
    if getent passwd pi >/dev/null; then
        usermod -L -s /usr/sbin/nologin pi
    fi
    systemctl enable getty@tty1.service
    useradd -m -c Administrator -s /bin/bash -G sudo administrator
    # Read the public bootstrap hash from the Pi builder, never the ISO.
    IFS= read -r initial
    case "$initial" in '$6$'*) ;; *) exit 1 ;; esac
    printf 'administrator:%s\n' "$initial" | chpasswd -e
    chage -d 0 administrator
    test "$(getent shadow administrator | cut -d: -f3)" = 0
else
    # Debian Installer must have already created an unlocked account.
    getent shadow administrator | awk -F: '$2 ~ /^\$/ && $3 > 0 {ok=1} END {exit !ok}'
    usermod -aG sudo administrator
fi
install -d /etc/ssh/sshd_config.d
printf '%s\n' 'PermitRootLogin no' 'PasswordAuthentication yes' 'UsePAM yes' > /etc/ssh/sshd_config.d/00-whatssip.conf
chmod 0644 /etc/ssh/sshd_config.d/00-whatssip.conf
systemctl enable ssh.service
