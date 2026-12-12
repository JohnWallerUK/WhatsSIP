#!/bin/sh
# Runs as the service account before the first database is opened.
set -eu
umask 077
cd /var/lib/whatssip
[ ! -e state/session.db ] || exit 0
code=secrets/admin-setup-code
if [ ! -e "$code" ]; then
    tmp=$(mktemp secrets/.setup-XXXXXXXX)
    trap 'rm -f "$tmp"' EXIT
    openssl rand -hex 32 > "$tmp"
    ln "$tmp" "$code"
fi
grep -Eq '^[a-f0-9]{64}$' "$code"
