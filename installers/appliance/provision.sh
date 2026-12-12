#!/bin/sh
# Executed inside a fresh target only, with /opt/whatssip-image staged.
set -eu
cd /opt/whatssip-image
sha256sum -c SHA256SUMS
arch=$(dpkg --print-architecture)
case "$arch" in
    arm64) test -f /etc/rpi-issue; IFS= read -r initial ;;
    amd64) test ! -e /etc/rpi-issue; initial= ;;
    *) exit 1 ;;
esac
for path in /etc/whatssip-appliance /etc/whatssip /var/lib/whatssip /var/lib/whatssip-appliance; do
    [ ! -e "$path" ] && [ ! -L "$path" ] || exit 1
done
test "$(dpkg-deb -f WhatsSIP.deb Package)" = whatssip
test "$(dpkg-deb -f WhatsSIP.deb Architecture)" = all
# Check dependencies against the installed target without fetching or configuring.
apt-get -s --no-download --no-remove install ./WhatsSIP.deb > simulation
test "$(grep -c '^Inst ' simulation)" = 1
grep -q '^Inst whatssip ' simulation
dpkg --unpack ./WhatsSIP.deb
test -x "/usr/lib/whatssip/$arch/whatssip"
install -Dm0755 whatssip-appliance-code.sh /usr/local/lib/whatssip-appliance-code
install -d /etc/systemd/system/whatssip.service.d
printf '%s\n' '[Service]' 'ExecStartPre=/usr/local/lib/whatssip-appliance-code' > /etc/systemd/system/whatssip.service.d/setup.conf
install -Dm0755 whatssip-appliance-setup.sh /usr/local/sbin/whatssip-appliance-setup
install -Dm0644 whatssip-appliance-firstboot.service /etc/systemd/system/whatssip-appliance-firstboot.service
install -Dm0644 logo.svg /usr/share/whatssip-appliance/logo.svg
install -Dm0644 splash.png /usr/share/whatssip-appliance/splash.png
printf '%s\n' whatssip-appliance-v1 > /etc/whatssip-appliance
chmod 0644 /etc/whatssip-appliance
systemctl enable whatssip-appliance-firstboot.service
printf "%s\n" "$initial" | sh ./whatssip-appliance-login.sh
rm -f /etc/ssh/ssh_host_*_key /etc/ssh/ssh_host_*_key.pub /var/lib/systemd/random-seed
rm -f /etc/machine-id /var/lib/dbus/machine-id
install -m 0444 /dev/null /etc/machine-id
install -d /var/lib/dbus
ln -s /etc/machine-id /var/lib/dbus/machine-id
