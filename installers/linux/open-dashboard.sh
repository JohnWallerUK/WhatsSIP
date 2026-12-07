#!/bin/sh
set -eu

port=
if ! { IFS= read -r port < /run/whatssip/dashboard-port; } 2>/dev/null; then
    printf '%s\n' 'The WhatsSIP Dashboard is not running.' >&2
    exit 1
fi
case "$port" in
    ''|*[!0-9]*) printf '%s\n' 'Invalid WhatsSIP Dashboard port.' >&2; exit 1 ;;
esac
if [ "$port" -lt 1024 ] || [ "$port" -gt 65535 ]; then
    printf '%s\n' 'Invalid WhatsSIP Dashboard port.' >&2
    exit 1
fi
exec xdg-open "http://127.0.0.1:$port/"
