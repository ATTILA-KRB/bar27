#!/bin/bash
# Builds Bar27 in Release (unless --no-build: installs build/Bar27.app as is, e.g. notarized), stops the
# running instance (SIGTERM: everything is turned back on) and installs into /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "${1:-}" == "--no-build" ] || CONFIG=Release scripts/build.sh
pkill -TERM -x Bar27 2>/dev/null && { for _ in $(seq 1 20); do pgrep -x Bar27 >/dev/null || break; sleep 0.25; done; } || true
rm -rf /Applications/Bar27.app
ditto build/Bar27.app /Applications/Bar27.app
codesign --verify --strict /Applications/Bar27.app
spctl --assess --type execute -vv /Applications/Bar27.app 2>&1 | head -2 || true
xcrun stapler validate /Applications/Bar27.app 2>&1 | tail -1 || true
open /Applications/Bar27.app
echo "Installed: /Applications/Bar27.app"
