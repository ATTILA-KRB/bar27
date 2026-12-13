#!/bin/bash
# Checks end to end that Bar27 hides an app, then shows it again (MenuBarAgent captures).
# Usage: scripts/verify-conceal.sh <bundleID>; then inspect build/verify/{before,during,after}-0.png
set -euo pipefail
cd "$(dirname "$0")/.."
TARGET=${1:-com.openai.codex}
CAP=build/mba-capture; [ -x "$CAP" ] || swiftc -O -o "$CAP" Spikes/mba-capture.swift 2>/dev/null
rm -rf build/verify; mkdir -p build/verify
"$CAP" build/verify/before >/dev/null
build/Bar27.app/Contents/MacOS/Bar27 --conceal "$TARGET" 3 > build/verify/out.txt 2>&1 &
PID=$!
for i in $(seq 1 30); do rg -q 'CONCEALED|ERROR|NOTHING' build/verify/out.txt && break; sleep 0.1; done
sleep 0.5; "$CAP" build/verify/during >/dev/null
wait $PID; sleep 0.5; "$CAP" build/verify/after >/dev/null
cat build/verify/out.txt
