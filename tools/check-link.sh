#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
classes="$PWD/.build/probe"
mkdir -p "$classes"
javac -d "$classes" android/app/src/main/java/io/github/vaishnav/deskmirror/{PinnedTLS,Wire,RemoteInput,DisplayShape}.java \
    tools/{TLSProbe,StreamProbe}.java
export DESKMIRROR_PROBE="$classes"
exec ./mac/test.sh "$@"
