#!/bin/bash
# End to end: Bar27 hides an app (assertion) and clicks on the clock still open
# Notification Center. Usage: scripts/verify-click-bridge.sh [bundleID] [attempts]
set -uo pipefail
cd "$(dirname "$0")/.."
TARGET=${1:-com.openai.codex}; N=${2:-8}
# Layout outside ~/Documents: otherwise Bar27 launched on its own stays stuck on the "Documents" TCC prompt.
mkdir -p build/verify; VDIR="${TMPDIR:-/tmp}/bar27-verify"; mkdir -p "$VDIR"; LAYOUT="$VDIR/layout.json"
printf '{"sections":{"%s":"hidden"},"version":1}' "$TARGET" > "$LAYOUT"
[ -x build/click-probe ] || swiftc -O -o build/click-probe Spikes/click-probe.swift 2>/dev/null
[ -x build/mba-capture ] || swiftc -O -o build/mba-capture Spikes/mba-capture.swift 2>/dev/null
clock() { build/Bar27.app/Contents/MacOS/Bar27 --dump-items | python3 -c 'import json,sys;i=[i for i in json.load(sys.stdin)["items"] if i["id"].startswith("com.apple.MenuBarAgent")];c=max(i,key=lambda i:int(i["x"]));print(int(c["x"])+int(c["w"])//2)'; }

echo "--- without Bar27"
X=$(clock); build/click-probe "$X" 12
build/Bar27.app/Contents/MacOS/Bar27 -LayoutPath "$LAYOUT" -HidingBackend assessment -AutoRehideDelay 0 ${EXTRA_ARGS:-} &
APP=$!
sleep 3
build/mba-capture build/verify/bridge-hidden >/dev/null
X=$(clock); echo "--- Bar27 running ($TARGET hidden), clock x=$X"
OK=0
for i in $(seq 1 "$N"); do R=$(build/click-probe "$X" 12); echo "  attempt $i: $R"; [[ $R == OPENED* ]] && OK=$((OK+1)); sleep 0.5; done
kill $APP; wait $APP 2>/dev/null
sleep 1; build/mba-capture build/verify/bridge-after >/dev/null
echo "RESULT: $OK/$N clicks relayed"
log show --last 2m --style compact --info --predicate 'subsystem == "com.attila-krb.Bar27"' 2>/dev/null | rg -o 'Backend.*|Plan applied.*|Click relayed.*|Event tap.*' | sort | uniq -c | head
[ "$OK" -eq "$N" ]
