#!/bin/sh
set -eu

usage() {
  printf 'Usage: %s install [PACKAGE.deb] | uninstall\n' "$0" >&2
  exit 2
}

run_as_root() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  else
    sudo "$@"
  fi
}

case "${1:-}" in
  install)
    [ "$#" -le 2 ] || usage
    script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
    package=${2:-"$script_dir/whatssip-personal_0.1.11_amd64.deb"}
    if [ ! -f "$package" ]; then
      printf 'Package not found: %s\n' "$package" >&2
      exit 1
    fi
    package=$(realpath -- "$package")
    if [ "$(dpkg-deb -f "$package" Package)" != whatssip-personal ]; then
      printf 'Expected a WhatsSIP Debian package.\n' >&2
      exit 1
    fi
    run_as_root apt-get install -y -- "$package"
    printf '\nDashboard: http://127.0.0.1:8443/ (default settings)\n'
    if run_as_root test -s /var/lib/whatssip/secrets/admin-password; then
      printf 'For a new installation, read the initial admin password on the server with:\n'
      printf '  sudo cat /var/lib/whatssip/secrets/admin-password\n'
    fi
    printf 'To open the default Dashboard remotely, run this on your own computer:\n'
    printf '  ssh -L 8443:127.0.0.1:8443 USER@SERVER\n'
    ;;
  uninstall)
    [ "$#" -eq 1 ] || usage
    run_as_root apt-get remove -y -- whatssip-personal
    printf 'WhatsSIP data is kept in /var/lib/whatssip.\n'
    ;;
  *) usage ;;
esac
