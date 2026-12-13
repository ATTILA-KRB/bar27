#!/bin/bash
# End to end, native backend (requires Full Disk Access for Bar27.app; launched with `open`
# to get the app's TCC identity). Usage: scripts/verify-native.sh [bundleID]
set -uo pipefail
cd "$(dirname "$0")/.."
T=${1:-com.openai.codex}
VDIR="${TMPDIR:-/tmp}/bar27-verify"; mkdir -p "$VDIR" build/verify
L="$VDIR/layout-native.json"; E="$VDIR/layout-empty.json"
printf '{"sections":{"%s":"hidden"},"version":1}' "$T" > "$L"; printf '{"sections":{},"version":1}' > "$E"
[ -x build/click-probe ] || swiftc -O -o build/click-probe Spikes/click-probe.swift 2>/dev/null
[ -x build/mba-capture ] || swiftc -O -o build/mba-capture Spikes/mba-capture.swift 2>/dev/null
BIN=build/Bar27.app/Contents/MacOS/Bar27
FAIL=0
check() { if [ "$2" == "$3" ]; then echo "  OK   $1 ($2)"; else echo "  FAIL $1: got '$2', expected '$3'"; FAIL=1; fi; }
state() { local o="$VDIR/native-state.txt"; rm -f "$o"; open -n build/Bar27.app --args --native "$o"
          for _ in $(seq 1 40); do [ -s "$o" ] && break; sleep 0.25; done
          awk -v t="$T" '$1==t{print $2} /^ERROR/{print "ERROR"}' "$o"; }
running() { pgrep -f "$BIN -LayoutPath" >/dev/null && echo yes || echo no; }
launch() { open -n build/Bar27.app --args -LayoutPath "$1" -HidingBackend native -AutoRehideDelay 0; sleep 3.5; }
hotkey() { osascript -e 'tell application "System Events" to key code 11 using {control down, option down, command down}'; sleep 1.5; }
clockx() { $BIN --dump-items | python3 -c 'import json,sys;i=[i for i in json.load(sys.stdin)["items"] if i["id"].startswith("com.apple.MenuBarAgent")];c=max(i,key=lambda i:int(i["x"]));print(int(c["x"])+int(c["w"])//2)'; }
START=$(date '+%Y-%m-%d %H:%M:%S')

echo "1. Initial state"; check "$T allowed" "$(state)" true
echo "2. Launch, $T hidden"; launch "$L"
check "$T turned off" "$(state)" false
$BIN --dump-items > "$VDIR/dump.json"
# With the native switch, MenuBarAgent keeps the AX element of the app that is turned off (no visibility
# signal): hiding is checked on the capture build/verify/native-hidden-0.png.
echo "     $T item still in the AX tree: $(python3 -c "import json;print(any(i['id'].startswith('$T#') for i in json.load(open('$VDIR/dump.json'))['items']))") (expected with the native switch)"
echo "     Bar27 icon: $(python3 -c "import json;print([(i['x'],i['w']) for i in json.load(open('$VDIR/dump.json'))['items'] if 'Bar27' in i['id']])")"
build/mba-capture build/verify/native-hidden >/dev/null
echo "3. Clock clicks (no relay expected)"
X=$(clockx); OK=0; for i in 1 2 3 4; do R=$(build/click-probe "$X" 12); echo "     $R"; [[ $R == OPENED* ]] && OK=$((OK+1)); sleep 0.4; done
check "system clicks" "$OK/4" "4/4"
echo "4. Shortcut: reveal, then hide again"
hotkey; check "$T turned back on (revealed)" "$(state)" true
hotkey; check "$T turned off (hidden again)" "$(state)" false
echo "5. SIGTERM: turn everything back on"
pkill -TERM -f "$BIN -LayoutPath"; sleep 1.5
check "process stopped" "$(running)" no
check "$T turned back on after SIGTERM" "$(state)" true
echo "6. SIGKILL, then relaunch: recovery"
launch "$L"; check "$T turned off" "$(state)" false
pkill -KILL -f "$BIN -LayoutPath"; sleep 1
check "$T stays off after SIGKILL" "$(state)" false
launch "$E"; check "$T turned back on at the next launch" "$(state)" true
pkill -TERM -f "$BIN -LayoutPath"; sleep 1
echo "Log:"
log show --start "$START" --style compact --info --predicate 'subsystem == "com.attila-krb.Bar27"' 2>/dev/null | rg -o '(Backend: .*|Turned off.*|Turned back on.*|Click relayed.*|Native hiding failed.*)' | sort | uniq -c | sed 's/^/  /'
[ $FAIL -eq 0 ] && echo "RESULT: OK" || echo "RESULT: FAILED"
exit $FAIL
