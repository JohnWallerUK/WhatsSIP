#!/bin/bash
# Remaster a verified Debian amd64 netinst, preserving interactive partitioning.
set -euo pipefail
[[ $# == 4 && $2 =~ ^[a-f0-9]{64}$ && ! -e $4 ]]
base=$(realpath "$1")
printf '%s  %s\n' "$2" "$base" | sha256sum -c -
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
tree=$work/tree
xorriso -osirrox on -indev "$base" -extract / "$tree"
chmod -R u+w "$tree"
bash "$(dirname "$0")/payload.sh" "$3" "$tree/whatssip"
cat > "$work/preseed.cfg" <<'SEED'
d-i passwd/root-login boolean false
d-i passwd/username string administrator
d-i passwd/user-fullname string WhatsSIP Administrator
d-i pkgsel/include string sudo ufw openssh-server curl ca-certificates python3 openssl
d-i preseed/late_command string mkdir -p /target/opt && cp -r /cdrom/whatssip /target/opt/whatssip-image && in-target sh /opt/whatssip-image/provision.sh && rm -r /target/opt/whatssip-image
SEED
(
  cd "$work"
  for initrd in tree/install.amd/initrd.gz tree/install.amd/gtk/initrd.gz; do
    gzip -dc "$initrd" > archive.cpio
    echo preseed.cfg | cpio -o -A -H newc -F archive.cpio
    gzip -n -c archive.cpio > "$initrd"
  done
  cd tree
  cp whatssip/splash.png isolinux/splash.png
  if [[ -f boot/grub/splash.png ]]; then cp whatssip/splash.png boot/grub/splash.png; fi
  find . -type f ! -path ./md5sum.txt ! -path ./isolinux/isolinux.bin ! -name boot.cat -print0 |
    LC_ALL=C sort -z | xargs -0 md5sum > md5sum.txt
)
xorriso -indev "$base" -outdev "$4" -update_r "$tree" / -boot_image any replay
xorriso -osirrox on -indev "$4" -extract /whatssip "$work/check"
(cd "$work/check" && sha256sum -c SHA256SUMS)
(cd "$(dirname "$4")" && sha256sum "$(basename "$4")") > "$4.sha256"
