#!/bin/bash
# Runs the test suites. With Command Line Tools only (no Xcode), the default
# build backend does not find the swift-testing macro plugin on its own, so
# this script passes its path explicitly when that folder exists.
set -euo pipefail
cd "$(dirname "$0")/.."

plugins="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [ -d "$plugins" ]; then
    exec swift test -Xswiftc -plugin-path -Xswiftc "$plugins" "$@"
else
    exec swift test "$@"
fi
