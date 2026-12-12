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
if [ "$arch" = arm64 ]; then
    bootstrap=/usr/local/lib/whatssip-bootstrap
    install -d -m 0700 "$bootstrap"
    install -m0755 gh "$bootstrap/"
    install -m0644 bootstrap.py updater.py test-digest "$bootstrap/"
else
    test "$(dpkg-deb -f WhatsSIP.deb Package)" = whatssip
    test "$(dpkg-deb -f WhatsSIP.deb Architecture)" = all
    # Check dependencies against the installed target without fetching or configuring.
    apt-get -s --no-download --no-remove install ./WhatsSIP.deb > simulation
    test "$(grep -c '^Inst ' simulation)" = 1
    grep -q '^Inst whatssip ' simulation
    dpkg --unpack ./WhatsSIP.deb
    test -x "/usr/lib/whatssip/$arch/whatssip"
fi
install -Dm0755 whatssip-appliance-setup.sh /usr/local/sbin/whatssip-appliance-setup
install -Dm0644 whatssip-appliance-firstboot.service /etc/systemd/system/whatssip-appliance-firstboot.service
install -Dm0644 splash.png /usr/share/whatssip-appliance/splash.png
printf '%s\n' whatssip-appliance-v1 > /etc/whatssip-appliance
chmod 0644 /etc/whatssip-appliance
install -Dm0755 whatssip-appliance-logo.sh /usr/local/sbin/whatssip-refresh-logo
if [ "$arch" = amd64 ]; then
    install -d /etc/default/grub.d
    printf '%s\n' 'GRUB_CMDLINE_LINUX_DEFAULT="$GRUB_CMDLINE_LINUX_DEFAULT quiet splash"' > /etc/default/grub.d/whatssip.cfg
    update-grub
fi
/usr/local/sbin/whatssip-refresh-logo "$PWD/logo.svg"
install -Dm0755 whatssip-appliance-access.sh /usr/local/sbin/whatssip-appliance-access
install -Dm0644 whatssip-appliance-access.service /etc/systemd/system/whatssip-appliance-access.service
systemctl enable whatssip-appliance-access.service whatssip-appliance-firstboot.service
printf "%s\n" "$initial" | sh ./whatssip-appliance-login.sh
rm -f /etc/ssh/ssh_host_*_key /etc/ssh/ssh_host_*_key.pub /var/lib/systemd/random-seed
rm -f /etc/machine-id /var/lib/dbus/machine-id
install -m 0444 /dev/null /etc/machine-id
install -d /var/lib/dbus
ln -s /etc/machine-id /var/lib/dbus/machine-id
