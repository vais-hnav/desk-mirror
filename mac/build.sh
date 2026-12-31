#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release --product DeskMirror "$@"
bin="$(swift build -c release --show-bin-path "$@")"
bundle="../dist/DeskMirror.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
mkdir -p .build/DeskMirror.iconset
swift -module-cache-path .build/modules Artwork.swift .build/DeskMirror.iconset
iconutil -c icns .build/DeskMirror.iconset -o "$bundle/Contents/Resources/DeskMirror.icns"
install -m 755 "$bin/DeskMirror" "$bundle/Contents/MacOS/DeskMirror"
install -m 644 Info.plist "$bundle/Contents/Info.plist"
plutil -lint "$bundle/Contents/Info.plist"
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
printf 'Built %s\n' "$bundle"
