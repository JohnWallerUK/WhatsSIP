#!/bin/sh
set -eu
govulncheck -tags libsqlite3 ./...
if [ "$#" -gt 0 ]; then
    trivy image --exit-code 1 --severity HIGH,CRITICAL "$1"
fi
