#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
developer="$(xcode-select -p)"
plugins="$developer/usr/lib/swift/host/plugins/testing"
args=(--disable-xctest)
# The standalone command line tools keep TestingMacros in a subdirectory.
if [[ -f "$plugins/libTestingMacros.dylib" ]]; then
    args+=(-Xswiftc -plugin-path -Xswiftc "$plugins"
           -Xlinker -rpath -Xlinker "$developer/Library/Developer/Frameworks")
fi
exec swift test "${args[@]}" "$@"
