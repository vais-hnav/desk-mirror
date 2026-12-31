#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$PWD/.build/qr"
mkdir -p "$work"
# Reuse the Android build's ZXing, including in an offline checkout.
cache="${GRADLE_USER_HOME:-$HOME/.gradle}/caches/modules-2/files-2.1"
jars=("$cache"/com.google.zxing/core/3.6.0/*/core-3.6.0.jar)
jar="${ZXING_JAR:-${jars[0]}}"
if [[ ! -s "$jar" ]]; then
    echo "Build the Android app first or set ZXING_JAR to its core jar." >&2
    exit 1
fi
swiftc -parse-as-library -swift-version 6 -module-cache-path "$work/modules" \
    mac/Sources/DeskMirror/Invitation.swift tools/QRRender.swift -o "$work/render"
"$work/render" "$work/invitation.png"
javac -cp "$jar" -d "$work" tools/QRProbe.java \
    android/app/src/main/java/io/github/vaishnav/deskmirror/{Endpoint,InvitationScanner}.java
java -Djava.awt.headless=true -cp "$work:$jar" io.github.vaishnav.deskmirror.QRProbe "$work/invitation.png"
