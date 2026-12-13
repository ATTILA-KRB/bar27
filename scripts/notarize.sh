#!/bin/bash
# Release build, Apple notarization (App Store Connect API key), stapling, then Gatekeeper check.
# Variables: ASC_KEY_PATH (.p8), ASC_KEY_ID, ASC_ISSUER_ID. Output: stapled build/Bar27.app + build/Bar27-<version>.zip + build/Bar27-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")/.."
# Local values kept out of the repository: scripts/notarize.local.env (ignored by git).
[ -f scripts/notarize.local.env ] && source scripts/notarize.local.env
: "${ASC_KEY_PATH:?ASC_KEY_PATH is not set}" "${ASC_KEY_ID:?ASC_KEY_ID is not set}" "${ASC_ISSUER_ID:?ASC_ISSUER_ID is not set}"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
CONFIG=Release scripts/build.sh
APP=build/Bar27.app
if codesign -d --entitlements - "$APP" 2>/dev/null | rg -q get-task-allow; then echo "ERROR: get-task-allow entitlement present"; exit 1; fi
codesign -dvv "$APP" 2>&1 | rg -q '^Timestamp=' || { echo "ERROR: signature has no secure timestamp"; exit 1; }
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")
ZIP=build/Bar27-$VERSION.zip
rm -f "$ZIP"; ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --key "$ASC_KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" --wait --timeout 30m | tee build/notary.log
ID=$(awk '/^  id:/{print $2; exit}' build/notary.log)
if ! rg -q 'status: Accepted' build/notary.log; then
    xcrun notarytool log "$ID" --key "$ASC_KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID"
    exit 1
fi
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
rm -f "$ZIP"; ditto -c -k --keepParent "$APP" "$ZIP"   # distribution zip, stapled app
spctl --assess --type execute -vv "$APP"
echo "Notarized: $APP ($ZIP)"
scripts/make-dmg.sh   # distribution DMG (notarized, stapled)
