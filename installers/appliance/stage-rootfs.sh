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
