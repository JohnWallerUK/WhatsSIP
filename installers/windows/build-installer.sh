#!/bin/sh
set -eu

if [ "$#" -ne 3 ]; then
  printf 'Usage: %s SQLCIPHER_SOURCE OPENSSL_BUILD OUTPUT_EXE\n' "$0" >&2
  exit 2
fi

project=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
sqlcipher=$(realpath "$1")
openssl_build=$(realpath "$2")
output=$(realpath -m "$3")
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

export GOOS=windows GOARCH=amd64 CGO_ENABLED=1
export CC=x86_64-w64-mingw32-gcc
export CGO_CFLAGS="-I$sqlcipher"
export CGO_LDFLAGS="-L$stage -L$openssl_build -lcrypto -lws2_32 -lcrypt32 -ladvapi32 -lbcrypt -static"

"$CC" -O2 -DSQLITE_HAS_CODEC -DSQLITE_TEMP_STORE=2 \
  -DSQLITE_EXTRA_INIT=sqlcipher_extra_init \
  -DSQLITE_EXTRA_INIT_MUTEXED=sqlcipher_extra_init \
  -DSQLITE_EXTRA_SHUTDOWN=sqlcipher_extra_shutdown \
  -I"$openssl_build/include" -c "$sqlcipher/sqlite3.c" -o "$stage/sqlite3.o"
x86_64-w64-mingw32-ar rcs "$stage/libsqlite3.a" "$stage/sqlite3.o"

cd "$project"
version=$(cat VERSION)
go build -buildvcs=false -tags libsqlite3 -mod=readonly -trimpath -ldflags="-X=main.appVersion=$version" -o "$stage/whatssip.exe" .

mkdir "$stage/licenses"
install -m 0644 "$sqlcipher/LICENSE.md" "$stage/licenses/sqlcipher.md"
install -m 0644 "$openssl_build/LICENSE.txt" "$stage/licenses/openssl.txt"
install -m 0644 "$(go env GOROOT)/LICENSE" "$stage/licenses/go"
go list -buildvcs=false -tags libsqlite3 -mod=readonly -deps -f '{{with .Module}}{{if not .Main}}{{.Path}} {{.Version}} {{.Dir}}{{end}}{{end}}' . > "$stage/modules-raw"
sort -u "$stage/modules-raw" > "$stage/modules"
while read -r module revision source; do
  [ -n "$module" ] || continue
  label=$(printf '%s@%s' "$module" "$revision" | tr / _)
  for license in "$source"/LICENSE* "$source"/COPYING* "$source"/NOTICE*; do
    [ -f "$license" ] || continue
    install -m 0644 "$license" "$stage/licenses/$label-$(basename "$license")"
  done
done < "$stage/modules"

mkdir -p "$(dirname "$output")"
makensis -V3 "-DAppVersion=$version" "-DRuntimeDir=$stage" "-DOutputFile=$output" \
  "-DSourceLicense=$project/LICENSE" installers/windows/WhatsSIP.nsi
