#!/bin/bash
set -euo pipefail
project=$(cd "$(dirname "$0")/../.." && pwd)
dest=$2
mkdir "$dest"
if [[ ${3:-} == pi ]]; then
    # Extract only the pinned verifier. No application or package in the image.
    dpkg-deb --fsys-tarfile "$1" | tar -xOf - ./usr/lib/whatssip/arm64/gh > "$dest/gh"
    sha256sum "$1" | cut -d' ' -f1 > "$dest/test-digest"
    install -m0644 "$project/installers/linux/auto-update.py" "$dest/updater.py"
    install -m0644 "$project/installers/appliance/bootstrap.py" "$dest/bootstrap.py"
else
    install -m0644 "$1" "$dest/WhatsSIP.deb"
fi
install -m0644 "$project"/installers/appliance/{provision.sh,whatssip-appliance-*} "$dest/"
install -m0644 "$project/admin_assets/whatssip-logo.svg" "$dest/logo.svg"
cd "$dest"
rsvg-convert -w 440 -h 240 -a logo.svg -o logo.png
convert -size 640x480 xc:'#101923' logo.png -gravity center -composite PNG24:splash.png
rm logo.png
sha256sum -- * > SHA256SUMS
