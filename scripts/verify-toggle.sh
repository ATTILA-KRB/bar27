#!/bin/bash
# Shortcut ⌃⌥⌘B → reveal, then automatic rehide (3 s), both read from the log.
set -uo pipefail
cd "$(dirname "$0")/.."
TARGET=${1:-com.openai.codex}
# Layout outside ~/Documents: otherwise Bar27 launched on its own stays stuck on the "Documents" TCC prompt.
mkdir -p build/verify; VDIR="${TMPDIR:-/tmp}/bar27-verify"; mkdir -p "$VDIR"; LAYOUT="$VDIR/layout.json"
printf '{"sections":{"%s":"hidden"},"version":1}' "$TARGET" > "$LAYOUT"
[ -x build/warp ] || { printf 'import CoreGraphics\nCGWarpMouseCursorPosition(CGPoint(x: Double(CommandLine.arguments[1])!, y: Double(CommandLine.arguments[2])!))\n' > build/verify/warp.swift; swiftc -O -o build/warp build/verify/warp.swift 2>/dev/null; }
# Pointer away from the menu bar: otherwise the rehide is (rightly) deferred.
build/warp 700 500
START=$(date '+%Y-%m-%d %H:%M:%S')
build/Bar27.app/Contents/MacOS/Bar27 -LayoutPath "$LAYOUT" -HidingBackend assessment -AutoRehideDelay 3 &
APP=$!
sleep 3
build/Bar27.app/Contents/MacOS/Bar27 --dump-items | python3 -c 'import json,sys;[print("  Bar27 icon:", i["x"], i["w"]) for i in json.load(sys.stdin)["items"] if "Bar27" in i["id"]]'
# A synthetic keyboard CGEvent does not reach Carbon hot keys; System Events does.
osascript -e 'tell application "System Events" to key code 11 using {control down, option down, command down}'; sleep 1.5
build/mba-capture build/verify/toggle-revealed >/dev/null
sleep 6
build/mba-capture build/verify/toggle-rehidden >/dev/null
kill $APP; wait $APP 2>/dev/null
log show --start "$START" --style compact --info --predicate 'subsystem == "com.attila-krb.Bar27" AND (category == "ConcealmentController" OR category == "HotKey")' 2>/dev/null | rg -o '(Plan applied.*|Backend.*)' | sed 's/^/  /'
