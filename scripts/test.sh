#!/bin/bash
# Core tests (no menu bar needed) + localization catalog + signed build + AX inventory.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
(cd Packages/Bar27Core && swift test 2>&1 | tail -1)
python3 scripts/check-localization.py
scripts/build.sh
build/Bar27.app/Contents/MacOS/Bar27 --dump-items | python3 -c 'import json,sys;d=json.load(sys.stdin);print("inventory:", d["count"], "items in", d["durationMs"], "ms");assert d["count"]>0'
