#!/bin/bash
# Distribution DMG: build/Bar27.app (already notarized and stapled) + Applications link, signed with
# Developer ID, notarized, stapled, then checked by Gatekeeper. Output: build/Bar27-<version>.dmg
# Called by scripts/notarize.sh; can run alone once the app has been notarized.
# Variables: ASC_KEY_PATH, ASC_KEY_ID, ASC_ISSUER_ID (scripts/notarize.local.env), BAR27_SIGN_IDENTITY (optional).
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f scripts/notarize.local.env ] && source scripts/notarize.local.env
: "${ASC_KEY_PATH:?ASC_KEY_PATH is not set}" "${ASC_KEY_ID:?ASC_KEY_ID is not set}" "${ASC_ISSUER_ID:?ASC_ISSUER_ID is not set}"
export PATH="/opt/homebrew/bin:$PATH"
command -v create-dmg >/dev/null || { echo "ERROR: create-dmg is missing (brew install create-dmg)"; exit 1; }

APP=build/Bar27.app
xcrun stapler validate "$APP" >/dev/null || { echo "ERROR: $APP is not stapled, run scripts/notarize.sh"; exit 1; }
# Certificate hash: two "Developer ID Application" certificates with the same name coexist in the keychain.
IDENTITY="${BAR27_SIGN_IDENTITY:-D0F93EE12C167056F3206C7CB7D208C0952E9728}"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")
DMG="build/Bar27-$VERSION.dmg"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/Bar27.app"
rm -f "$DMG"
# create-dmg lays the window out through Finder (AppleScript): the first run asks for the Automation permission.
create-dmg --volname "Bar27" --background scripts/assets/dmg-background.png --window-pos 200 120 --window-size 600 360 --icon-size 112 \
  --icon "Bar27.app" 160 170 --hide-extension "Bar27.app" --app-drop-link 440 170 \
  --no-internet-enable "$DMG" "$STAGE"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"
codesign --verify --verbose=2 "$DMG"
xcrun notarytool submit "$DMG" --key "$ASC_KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" \
  --wait --timeout 30m | tee build/notary-dmg.log
rg -q 'status: Accepted' build/notary-dmg.log || { echo "ERROR: DMG notarization rejected"; exit 1; }
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
spctl -a -t open --context context:primary-signature -vv "$DMG"
echo "Notarized DMG: $DMG"
