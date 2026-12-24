#!/usr/bin/env bash
# Builds a release Myna.app and installs it to ~/Applications, the copy you grant permissions to.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/scripts/bundle.sh" release
pkill -x Myna 2>/dev/null || true
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Myna.app"
cp -R "$ROOT/build/Myna.app" "$HOME/Applications/Myna.app"
open "$HOME/Applications/Myna.app"
echo "Installed to ~/Applications/Myna.app"
