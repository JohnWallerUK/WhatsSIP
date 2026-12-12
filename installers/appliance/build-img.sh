#!/bin/bash
# Run on a disposable ARM64 Linux builder with loop-device support.
set -euo pipefail
[[ $# == 4 ]] || { echo "Usage: $0 BASE.img BASE_SHA256 WhatsSIP.deb OUTPUT.img" >&2; exit 2; }
[[ $(id -u) == 0 && $(uname -m) == aarch64 ]]
base=$(realpath "$1")
deb=$(realpath "$3")
output=$(realpath -m "$4")
[[ ! -e "$output" ]]
[[ $2 =~ ^[0-9a-fA-F]{64}$ ]]
printf '%s  %s\n' "$2" "$base" | sha256sum -c -
project=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
loop=
cleanup() {
  if mountpoint -q "$work/root"; then umount -R "$work/root" || return; fi
  if [[ -n $loop ]]; then losetup -d "$loop" || return; fi
  rm -rf "$work"
}
trap cleanup EXIT
mkdir "$work/root"
cp --sparse=always "$base" "$work/appliance.img"
truncate -s +1536M "$work/appliance.img"
loop=$(losetup --find --show --partscan "$work/appliance.img")
growpart "$loop" 2
partprobe "$loop"
udevadm settle
test -b "${loop}p2"
e2fsck -pf "${loop}p2" || [[ $? == 1 ]]
resize2fs "${loop}p2"
mount "${loop}p2" "$work/root"
mount "${loop}p1" "$work/root/boot/firmware"
for dir in dev dev/pts proc sys; do
  mount --bind "/$dir" "$work/root/$dir"
  mount --make-private "$work/root/$dir"
done

bash "$project/stage-rootfs.sh" "$work/root" "$deb"
sync
umount -R "$work/root"
losetup -d "$loop"
loop=
mv "$work/appliance.img" "$output"
(cd "$(dirname "$output")" && sha256sum "$(basename "$output")") > "$output.sha256"
