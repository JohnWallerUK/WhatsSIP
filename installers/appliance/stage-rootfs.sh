#!/bin/sh
# Stage an offline, freshly prepared ARM64 Raspberry Pi OS root filesystem.
# Run only in a disposable ARM64 image-build environment.
set -eu
[ "$#" -eq 2 ] || { echo "Usage: $0 MOUNTED_ROOT VERIFIED_DEB" >&2; exit 2; }
[ "$(id -u)" = 0 ]
root=$(realpath "$1")
package=$(realpath "$2")
project=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
[ "$root" != / ]
mountpoint -q "$root"
[ -f "$root/etc/rpi-issue" ]
[ "$(dpkg-deb -f "$package" Package)" = whatssip ]
[ "$(dpkg-deb -f "$package" Architecture)" = all ]
[ ! -e "$root/var/lib/whatssip/secrets/session-key" ]
[ ! -e "$root/etc/whatssip-appliance" ]
[ "$(chroot "$root" dpkg --print-architecture)" = arm64 ]
# Dependencies must already be installed in the base image.
# Never ship inherited host identity or SSH host keys.
test -x "$root/usr/bin/ssh-keygen"
test -x "$root/usr/sbin/sshd"
rm -f "$root"/etc/ssh/ssh_host_*_key "$root"/etc/ssh/ssh_host_*_key.pub
truncate -s 0 "$root/etc/machine-id"
rm -f "$root/var/lib/dbus/machine-id" "$root/var/lib/systemd/random-seed"
ln -s /etc/machine-id "$root/var/lib/dbus/machine-id"
# The build operator supplies a unique initial password hash, not a shared
# public password. Never embed a plaintext password in source or logs.
: "${WHATSSIP_INITIAL_PASSWORD_HASH:?Provide a unique initial password hash}"
case "$WHATSSIP_INITIAL_PASSWORD_HASH" in
    '$6
install -Dm0644 "$package" "$root/tmp/whatssip-appliance.deb"
chroot "$root" dpkg --unpack /tmp/whatssip-appliance.deb
rm "$root/tmp/whatssip-appliance.deb"
install -Dm0755 "$project/installers/appliance/whatssip-appliance-setup.sh" "$root/usr/local/sbin/whatssip-appliance-setup"
install -Dm0644 "$project/installers/appliance/whatssip-appliance-firstboot.service" "$root/etc/systemd/system/whatssip-appliance-firstboot.service"
install -Dm0644 "$project/admin_assets/whatssip-logo.svg" "$root/usr/share/whatssip-appliance/logo.svg"
printf '%s\n' whatssip-appliance-v1 > "$root/etc/whatssip-appliance"
chmod 0644 "$root/etc/whatssip-appliance"
chown root:root "$root/etc/whatssip-appliance"
systemctl --root="$root" enable whatssip-appliance-firstboot.service
*|'$y
install -Dm0644 "$package" "$root/tmp/whatssip-appliance.deb"
chroot "$root" dpkg --unpack /tmp/whatssip-appliance.deb
rm "$root/tmp/whatssip-appliance.deb"
install -Dm0755 "$project/installers/appliance/whatssip-appliance-setup.sh" "$root/usr/local/sbin/whatssip-appliance-setup"
install -Dm0644 "$project/installers/appliance/whatssip-appliance-firstboot.service" "$root/etc/systemd/system/whatssip-appliance-firstboot.service"
install -Dm0644 "$project/admin_assets/whatssip-logo.svg" "$root/usr/share/whatssip-appliance/logo.svg"
printf '%s\n' whatssip-appliance-v1 > "$root/etc/whatssip-appliance"
chmod 0644 "$root/etc/whatssip-appliance"
chown root:root "$root/etc/whatssip-appliance"
systemctl --root="$root" enable whatssip-appliance-firstboot.service
*) ;;
    *) echo 'Expected a SHA-512 or yescrypt password hash' >&2; exit 1 ;;
esac
if chroot "$root" getent passwd administrator >/dev/null; then
    echo 'Refusing to reuse an existing administrator account' >&2; exit 1
fi
chroot "$root" useradd -m -s /bin/bash -G sudo administrator
printf 'administrator:%s\n' "$WHATSSIP_INITIAL_PASSWORD_HASH" | chroot "$root" chpasswd -e
chroot "$root" chage -d 0 administrator
install -d "$root/etc/ssh/sshd_config.d"
printf '%s\n' 'PermitRootLogin no' 'PasswordAuthentication yes' > "$root/etc/ssh/sshd_config.d/00-whatssip-appliance.conf"
install -d "$root/etc/systemd/system/ssh.service.d"
printf '%s\n' '[Unit]' 'Requires=whatssip-appliance-firstboot.service' 'After=whatssip-appliance-firstboot.service' > "$root/etc/systemd/system/ssh.service.d/whatssip-firstboot.conf"
systemctl --root="$root" enable ssh.service
install -Dm0644 "$package" "$root/tmp/whatssip-appliance.deb"
chroot "$root" dpkg --unpack /tmp/whatssip-appliance.deb
rm "$root/tmp/whatssip-appliance.deb"
install -Dm0755 "$project/installers/appliance/whatssip-appliance-setup.sh" "$root/usr/local/sbin/whatssip-appliance-setup"
install -Dm0644 "$project/installers/appliance/whatssip-appliance-firstboot.service" "$root/etc/systemd/system/whatssip-appliance-firstboot.service"
install -Dm0644 "$project/admin_assets/whatssip-logo.svg" "$root/usr/share/whatssip-appliance/logo.svg"
printf '%s\n' whatssip-appliance-v1 > "$root/etc/whatssip-appliance"
chmod 0644 "$root/etc/whatssip-appliance"
chown root:root "$root/etc/whatssip-appliance"
systemctl --root="$root" enable whatssip-appliance-firstboot.service
