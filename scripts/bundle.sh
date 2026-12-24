#!/usr/bin/env bash
# Builds Myna.app from the Swift package. No Xcode required (Command Line Tools is enough).
# Usage: scripts/bundle.sh [debug|release]   (default: release)
set -euo pipefail

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Myna.app"

cd "$ROOT"
swift build -c "$CONFIG" --product Myna
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Myna"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Myna"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

# Sign with the stable local identity when it exists (scripts/make-signing-identity.sh), so Microphone and
# Accessibility grants survive rebuilds. Otherwise fall back to an ad-hoc signature, which changes every build.
# Hardened runtime, with only the microphone entitlement. Not sandboxed.
IDENTITY="Myna Local Signing"
KEYCHAIN="$HOME/Library/Keychains/myna-signing.keychain-db"
ENTITLEMENTS="$ROOT/Resources/Myna.entitlements"
[ -f "$KEYCHAIN" ] && security unlock-keychain -p "" "$KEYCHAIN" 2>/dev/null || true
if security find-certificate -c "$IDENTITY" >/dev/null 2>&1; then
  codesign --force --options runtime --entitlements "$ENTITLEMENTS" --sign "$IDENTITY" "$APP" >/dev/null
  echo "Signed with \"$IDENTITY\""
else
  codesign --force --options runtime --entitlements "$ENTITLEMENTS" --sign - "$APP" >/dev/null
  echo "Ad-hoc signed (run scripts/make-signing-identity.sh for a stable signature)"
fi

echo "Built $APP"
