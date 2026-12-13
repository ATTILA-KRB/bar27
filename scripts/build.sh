#!/bin/bash
# Generates the project and builds build/Bar27.app (Debug, signed with Developer ID).
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
/opt/homebrew/bin/xcodegen generate --quiet
xcodebuild -project Bar27.xcodeproj -scheme Bar27 -configuration "${CONFIG:-Debug}" -derivedDataPath build/DerivedData -quiet build
rm -rf build/Bar27.app && ditto "build/DerivedData/Build/Products/${CONFIG:-Debug}/Bar27.app" build/Bar27.app
# Sparkle ships its helpers ad hoc signed, and Xcode only signs the framework itself. Notarization
# wants every executable signed with Developer ID: sign inside out, then seal the app again.
# Certificate hash: two "Developer ID Application" certificates with the same name coexist in the keychain.
IDENTITY="${BAR27_SIGN_IDENTITY:-D0F93EE12C167056F3206C7CB7D208C0952E9728}"
[ "${CONFIG:-Debug}" == "Release" ] && STAMP=--timestamp || STAMP=--timestamp=none
SPARKLE=build/Bar27.app/Contents/Frameworks/Sparkle.framework
sign() { codesign --force --options runtime "$STAMP" --sign "$IDENTITY" "$@"; }
sign "$SPARKLE/Versions/B/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$SPARKLE/Versions/B/XPCServices/Downloader.xpc"
sign "$SPARKLE/Versions/B/Autoupdate"
sign "$SPARKLE/Versions/B/Updater.app"
sign "$SPARKLE"
sign --preserve-metadata=entitlements build/Bar27.app
codesign --verify --deep --strict build/Bar27.app && codesign -dvv build/Bar27.app 2>&1 | rg '^Authority=Developer ID|^TeamIdentifier'
