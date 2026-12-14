#!/bin/bash
# Publishes the version in project.yml as a GitHub release: tests, Release build, notarization (app
# and DMG), Sparkle appcast, then `gh release create` with the DMG, the zip and appcast.xml.
# Run on main, after the "Release x.y.z" pull request is merged. Usage: scripts/release.sh [--dry-run]
#   --dry-run: everything except the GitHub release.
set -euo pipefail
cd "$(dirname "$0")/.."
DRY=${1:-}
[ -z "$(git status --porcelain)" ] || { echo "ERROR: the working tree is not clean"; exit 1; }
[ "$(git rev-parse --abbrev-ref HEAD)" == "main" ] || { echo "ERROR: not on main"; exit 1; }
git fetch -q origin main
[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ] || { echo "ERROR: main differs from origin/main"; exit 1; }

VERSION=$(awk -F'"' '/CFBundleShortVersionString:/{print $2; exit}' project.yml)
BUILD=$(awk -F'"' '/CFBundleVersion:/{print $2; exit}' project.yml)
rg -q "^## \[$VERSION\] - [0-9]{4}-[0-9]{2}-[0-9]{2}$" CHANGELOG.md || { echo "ERROR: CHANGELOG.md has no dated section for $VERSION"; exit 1; }
if gh release view "v$VERSION" >/dev/null 2>&1; then echo "ERROR: release v$VERSION already exists"; exit 1; fi
# Sparkle compares CFBundleVersion: a release whose build number did not grow is never offered.
LAST=$(gh release view --json tagName -q .tagName 2>/dev/null || true)
if [ -n "$LAST" ]; then
    LAST_BUILD=$(git show "$LAST:project.yml" | awk -F'"' '/CFBundleVersion:/{print $2; exit}')
    [ "$BUILD" -gt "$LAST_BUILD" ] || { echo "ERROR: build $BUILD is not greater than $LAST_BUILD ($LAST)"; exit 1; }
fi

scripts/test.sh
scripts/notarize.sh
scripts/make-appcast.py

NOTES=$(mktemp)
trap 'rm -f "$NOTES"' EXIT
awk -v v="$VERSION" '$0 ~ "^## \\[" v "\\]" {on=1; next} /^## \[/ {on=0} on' CHANGELOG.md > "$NOTES"
cat >> "$NOTES" <<NOTES_END

---
Requires macOS 27. Download \`Bar27-$VERSION.dmg\`, open it and drag Bar27 to Applications, or run \`brew trust attila-krb/tap\` then \`brew install --cask attila-krb/tap/bar27\`. Notarized by Apple.
NOTES_END

if [ "$DRY" == "--dry-run" ]; then
    echo "Dry run: build/Bar27-$VERSION.dmg, build/Bar27-$VERSION.zip and build/appcast.xml are ready; nothing published."
    exit 0
fi
# The tag is pushed first: this is the path used for 0.4.0 and 0.5.0.
# Safe to run again after a failed `gh release create`: an existing tag is reused if it is on HEAD.
if git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null; then
    [ "$(git rev-parse "v$VERSION^{commit}")" == "$(git rev-parse HEAD)" ] || { echo "ERROR: tag v$VERSION exists on another commit"; exit 1; }
else
    git tag "v$VERSION" "$(git rev-parse HEAD)"
fi
git push -q origin "v$VERSION"
gh release create "v$VERSION" "build/Bar27-$VERSION.dmg" "build/Bar27-$VERSION.zip" build/appcast.xml \
    --verify-tag --title "Bar27 $VERSION" --notes-file "$NOTES"
echo "Published: v$VERSION. Next: scripts/install.sh --no-build, the Homebrew cask and the website."
