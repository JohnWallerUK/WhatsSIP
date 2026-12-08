#!/bin/sh
set -eu

if [ "$#" -ne 3 ]; then
  printf 'Usage: %s AMD64_DEB ARM64_DEB OUTPUT_DEB\n' "$0" >&2
  exit 2
fi

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
for arch in amd64 arm64; do
  [ "$arch" != amd64 ] || package=$1
  [ "$arch" != arm64 ] || package=$2
  test "$(dpkg-deb -f "$package" Architecture)" = "$arch"
  test "$(dpkg-deb -f "$package" Package)" = whatssip
  dpkg-deb --raw-extract "$package" "$stage/$arch"
done

base="$stage/amd64"
other="$stage/arm64"
sed 's/^Architecture: amd64$/Architecture: arm64/' "$base/DEBIAN/control" |
  cmp - "$other/DEBIAN/control"

lib=usr/lib/whatssip
for arch in amd64 arm64; do
  install -d "$base/$lib/$arch"
  for file in whatssip libsqlite3.so libsqlite3.so.0; do
    mv "$stage/$arch/$lib/$file" "$base/$lib/$arch/"
  done
done
diff -r "$base/DEBIAN" "$other/DEBIAN" --exclude=control
cp -an "$other/usr/share/doc/whatssip/licenses/." "$base/usr/share/doc/whatssip/licenses/"
project=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
install -m 0755 "$project/launch.sh" "$base/$lib/whatssip"
install -m 0755 "$project/preinst" "$base/DEBIAN/preinst"
sed -i 's/^Architecture: amd64$/Architecture: all/; s/^Description: WhatsSIP$/Description: WhatSIP/' "$base/DEBIAN/control"
dpkg-deb --root-owner-group --build "$base" "$3"
