#!/usr/bin/env bash
# Builds Resources/AppIcon.icns from the SVGs in Resources/Icon (no Xcode, no extra tools).
# Edit scripts/icon/generate-svg.py (or the SVGs), then run this. The .icns is committed, so a
# normal build never needs it.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

python3 scripts/icon/generate-svg.py

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
swiftc -O scripts/render-svg.swift -o "$WORK/render-svg"

SET="$WORK/AppIcon.iconset"; mkdir -p "$SET"
big="Resources/Icon/myna-icon.svg"; small="Resources/Icon/myna-icon-small.svg"

# The simplified artwork is used at 16 and 32 pixels, where fine detail turns to noise.
render() { "$WORK/render-svg" "$1" "$WORK/$2.png" "$2"; }
for px in 1024 512 256 128 64; do render "$big" $px; done
for px in 32 16; do render "$small" $px; done

cp "$WORK/16.png"   "$SET/icon_16x16.png"
cp "$WORK/32.png"   "$SET/icon_16x16@2x.png"
cp "$WORK/32.png"   "$SET/icon_32x32.png"
cp "$WORK/64.png"   "$SET/icon_32x32@2x.png"
cp "$WORK/128.png"  "$SET/icon_128x128.png"
cp "$WORK/256.png"  "$SET/icon_128x128@2x.png"
cp "$WORK/256.png"  "$SET/icon_256x256.png"
cp "$WORK/512.png"  "$SET/icon_256x256@2x.png"
cp "$WORK/512.png"  "$SET/icon_512x512.png"
cp "$WORK/1024.png" "$SET/icon_512x512@2x.png"

iconutil -c icns "$SET" -o Resources/AppIcon.icns
cp "$WORK/1024.png" Resources/Icon/myna-icon-1024.png
echo "Wrote Resources/AppIcon.icns and Resources/Icon/myna-icon-1024.png"
