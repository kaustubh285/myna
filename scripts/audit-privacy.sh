#!/usr/bin/env bash
# Checks the privacy rules from the spec: no networking code, no third-party packages, and nothing
# that logs audio or transcript text. Run before each release. Exits non-zero on a finding.
set -uo pipefail
cd "$(dirname "$0")/.."
fail=0
APP='Sources/DictationCore Sources/AudioCapture Sources/AppleSpeechEngine Sources/MacIntegration Sources/MynaApp'

echo "Networking APIs in the app:"
if grep -rnE 'URLSession|URLRequest|NWConnection|NWPathMonitor|CFNetwork|import Network|WebKit|socket\(|Process\(\)' $APP; then fail=1; else echo "  none"; fi

echo "Logging in the app:"
if grep -rnE '\bprint\(|debugPrint|NSLog|os_log|Logger\(|import OSLog|dump\(' $APP; then fail=1; else echo "  none"; fi

echo "Third-party packages:"
if grep -nE '\.package\(' Package.swift; then fail=1; else echo "  none"; fi

echo "Entitlements (should be only audio-input, and no network entitlements):"
grep -E 'com.apple' Resources/Myna.entitlements | sed 's/^ */  /'
if grep -qE 'network|app-sandbox' Resources/Myna.entitlements; then fail=1; fi

if [ -d build/Myna.app ]; then
  echo "Linked frameworks that could reach the network:"
  if otool -L build/Myna.app/Contents/MacOS/Myna | grep -E 'Network\.framework|CFNetwork|WebKit'; then fail=1; else echo "  none"; fi
fi

[ $fail -eq 0 ] && echo "OK" || echo "FINDINGS ABOVE"
exit $fail
