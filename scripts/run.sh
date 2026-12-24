#!/usr/bin/env bash
# Rebuilds Myna.app, quits any running copy, and launches the new one.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/scripts/bundle.sh" "${1:-debug}"
pkill -x Myna 2>/dev/null || true
open "$ROOT/build/Myna.app"
