#!/bin/sh
set -eu

directory=$(mktemp -d)
trap 'rm -f -- "$directory/install.sh"; rmdir -- "$directory"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 \
  -o "$directory/install.sh" \
  https://raw.githubusercontent.com/JohnWallerUK/WhatsSIP/refs/heads/installer/install.sh
sh "$directory/install.sh" "$@"
