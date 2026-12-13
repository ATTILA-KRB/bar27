# Bar27 (`Bartender/` folder)

Menu bar manager for macOS 27 only (Swift 6, SwiftUI/AppKit), GPLv3, not on the Mac App Store. XcodeGen project (`project.yml`); logic lives in `Packages/Bar27Core`.

## Anchor docs
- Read `docs/PLAN.md` (goal, technical reality of macOS 27, architecture) and `docs/SPIKES.md` (phase 0 results) before any non-trivial task.

## Commands (verified in `scripts/`)
- Full suite: `scripts/test.sh` = `swift test` in `Packages/Bar27Core` + `scripts/check-localization.py` + `scripts/build.sh` + `--dump-items` inventory (must be > 0).
- Build: `scripts/build.sh` (xcodegen + xcodebuild, Debug by default, `CONFIG=Release` for Release) → `build/Bar27.app`, signed with Developer ID.
- Install: `scripts/install.sh [--no-build]`; notarization + install: `scripts/deploy-local.sh`, DMG: `scripts/make-dmg.sh`.
- Release: `scripts/release.sh [--dry-run]` on `main` after the "Release x.y.z" PR (tests, notarization, appcast, tag, GitHub release); then the cask in `ATTILA-KRB/homebrew-tap` and the website.
- Manual bar checks (open desktop required): `scripts/verify-{native,toggle,hover,conceal,click-bridge}.sh`.

## Pitfalls
- Hiding relies on a private API ("assessment mode" assertion), honored only for a Developer ID–signed app: an ad hoc build hides nothing.
- Items are read through Accessibility (permission required); icon order is managed by macOS 27, granularity = one app.
- Everything versioned is in English (comments, logs, script output, docs, commits, PR titles); only `README.fr.md` is French. The String Catalog source language is English: the key is the English text, French is a translation.
- The localization catalog is checked by `scripts/check-localization.py` (run by `scripts/test.sh`).
- The `verify-*` scripts filter the app log by message text: change a log message and its script together.
- `scripts/notarize.local.env` is git-ignored (notarization credentials): never commit or print it.
- Public repo (GPLv3): no secrets in versioned files.
- The Sparkle private key is in `~/.config/bar27/sparkle_ed25519.key` (outside the repo): never print or commit it. `appcast.xml` must be attached to every release, and `CFBundleVersion` must grow.
- Screenshots and scripted launches of the demo (`-demo`, `BAR27_SNAPSHOT=1`) are safe; anything that sends keystrokes or drives the real bar is not, do it with the user.
