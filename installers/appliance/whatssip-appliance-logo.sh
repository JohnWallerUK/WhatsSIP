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
test "$#" = 1
art=/usr/share/whatssip-appliance
theme=/usr/share/plymouth/themes/whatssip
install -d -m 0755 "$art" "$theme"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
rsvg-convert -a -w 440 -h 240 "$1" -o "$tmp/splash.png"
install -m 0644 "$tmp/splash.png" "$theme/splash.png"
cat > "$theme/whatssip.plymouth" <<'THEME'
[Plymouth Theme]
Name=WhatsSIP
Description=WhatsSIP appliance
ModuleName=script
[script]
ImageDir=/usr/share/plymouth/themes/whatssip
ScriptFile=/usr/share/plymouth/themes/whatssip/whatssip.script
THEME
cat > "$theme/whatssip.script" <<'SCRIPT'
image = Image("splash.png");
sprite = Sprite(image);
sprite.SetX((Window.GetWidth() - image.GetWidth()) / 2);
sprite.SetY((Window.GetHeight() - image.GetHeight()) / 2);
SCRIPT
chmod 0644 "$theme/whatssip.plymouth" "$theme/whatssip.script"
umask 022
plymouth-set-default-theme -R whatssip
install -m0644 "$1" "$art/logo.svg"
