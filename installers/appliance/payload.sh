#!/bin/bash
set -euo pipefail
project=$(cd "$(dirname "$0")/../.." && pwd)
dest=$2
mkdir "$dest"
install -m0644 "$1" "$dest/WhatsSIP.deb"
install -m0644 "$project"/installers/appliance/{provision.sh,whatssip-appliance-*} "$dest/"
install -m0644 "$project/admin_assets/whatssip-logo.svg" "$dest/logo.svg"
cd "$dest"
rsvg-convert -w 440 -h 240 -a logo.svg -o logo.png
convert -size 640x480 xc:'#101923' logo.png -gravity center -composite PNG24:splash.png
rm logo.png
sha256sum -- WhatsSIP.deb *.sh *.service logo.svg splash.png > SHA256SUMS
