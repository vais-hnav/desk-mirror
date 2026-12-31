#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
classes="$PWD/.build/probe"
mkdir -p "$classes"
javac -d "$classes" android/app/src/main/java/io/github/vaishnav/deskmirror/{PinnedTLS,Wire}.java tools/TLSProbe.java
export DESKMIRROR_PROBE="$classes"
exec ./mac/test.sh "$@"
