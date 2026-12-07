#!/bin/sh
set -eu

if [ "$#" -ne 3 ]; then
  printf 'Usage: %s VERSION SQLCIPHER_SOURCE OUTPUT_DIRECTORY\n' "$0" >&2
  exit 2
fi
version=$1
sqlcipher_source=$(realpath "$2")
output=$(realpath -m "$3")
project=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
arch=$(dpkg --print-architecture)
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

: "${SQLCIPHER_PREFIX:?Set SQLCIPHER_PREFIX to the SQLCipher installation directory}"
export CGO_ENABLED=1
export CGO_CFLAGS="-I$SQLCIPHER_PREFIX/include"
export CGO_LDFLAGS="-L$SQLCIPHER_PREFIX/lib -Wl,-rpath,\$ORIGIN"
export LD_LIBRARY_PATH="$SQLCIPHER_PREFIX/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

install -d "$stage/DEBIAN" "$stage/usr/lib/whatssip" "$stage/lib/systemd/system" \
  "$stage/etc/whatssip" "$stage/usr/share/doc/whatssip/licenses"
cd "$project"
go build -buildvcs=false -tags libsqlite3 -mod=readonly -trimpath -ldflags="-s -w -X=main.appVersion=$version" -o "$stage/usr/lib/whatssip/whatssip" .
install -m 0644 "$SQLCIPHER_PREFIX/lib/libsqlite3.so.0" "$stage/usr/lib/whatssip/libsqlite3.so.0"
ln -s libsqlite3.so.0 "$stage/usr/lib/whatssip/libsqlite3.so"
install -m 0755 installers/linux/firewall.py installers/linux/auto-update.py "$stage/usr/lib/whatssip/"
install -Dm0755 installers/linux/allow-setup.py "$stage/usr/bin/whatssip-allow-setup"
install -Dm0755 installers/linux/open-dashboard.sh "$stage/usr/bin/whatssip-dashboard"
install -m 0644 installers/linux/whatssip.service installers/linux/whatssip-update.service installers/linux/whatssip-update.timer "$stage/lib/systemd/system/"
install -m 0644 installers/linux/whatssip.conf "$stage/etc/whatssip/"
install -Dm0644 installers/linux/whatssip-dashboard.conf "$stage/etc/fail2ban/filter.d/whatssip-dashboard.conf"
install -Dm0644 installers/linux/uk.waller.WhatsSIP.desktop "$stage/usr/share/applications/uk.waller.WhatsSIP.desktop"
install -Dm0644 installers/linux/uk.waller.WhatsSIP.metainfo.xml "$stage/usr/share/metainfo/uk.waller.WhatsSIP.metainfo.xml"
install -Dm0644 installers/linux/uk.waller.WhatsSIP.png "$stage/usr/share/icons/hicolor/128x128/apps/uk.waller.WhatsSIP.png"
install -m 0755 installers/linux/postinst installers/linux/prerm installers/linux/postrm "$stage/DEBIAN/"
printf '/etc/whatssip/whatssip.conf\n' > "$stage/DEBIAN/conffiles"

notices="$stage/usr/share/doc/whatssip/licenses"
install -m 0644 LICENSE "$notices/whatssip-gpl-3.0"
install -m 0644 "$sqlcipher_source/LICENSE.md" "$notices/sqlcipher.md"
install -m 0644 "$(go env GOROOT)/LICENSE" "$notices/go"
go list -buildvcs=false -tags libsqlite3 -mod=readonly -deps -f '{{with .Module}}{{if not .Main}}{{.Path}} {{.Version}} {{.Dir}}{{end}}{{end}}' . |
  sort -u > "$stage/modules"
while read -r module revision source; do
  [ -n "$module" ] || continue
  label=$(printf '%s@%s' "$module" "$revision" | tr / _)
  for license in "$source"/LICENSE* "$source"/COPYING* "$source"/NOTICE*; do
    [ -f "$license" ] || continue
    install -m 0644 "$license" "$notices/$label-$(basename "$license")"
  done
done < "$stage/modules"
awk 'NF && !seen[$1]++ { print $1, $2 }' "$stage/modules" > "$notices/linked-modules.txt"
rm "$stage/modules"

cat > "$stage/DEBIAN/control" <<CONTROL
Package: whatssip
Conflicts: whatssip-personal
Replaces: whatssip-personal
Version: $version
Architecture: $arch
Maintainer: Waller.UK
Depends: adduser, ca-certificates, init-system-helpers, libssl3 | libssl3t64, openssl, python3
Suggests: ufw, curl, gh
Section: net
Priority: optional
Description: WhatsSIP
 Runs a local dashboard and bridges incoming WhatsApp voice calls to SIP devices.
CONTROL
mkdir -p "$output"
dpkg-deb --root-owner-group --build "$stage" "$output/whatssip_${version}_${arch}.deb"
