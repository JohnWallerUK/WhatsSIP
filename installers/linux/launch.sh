#!/bin/sh
set -eu

arch=$(dpkg --print-architecture)
case "$arch" in
  amd64|arm64) exec "/usr/lib/whatssip/$arch/whatssip" "$@" ;;
  *) printf 'WhatsSIP requires Debian amd64 or arm64 (detected %s).\n' "$arch" >&2; exit 1 ;;
esac
