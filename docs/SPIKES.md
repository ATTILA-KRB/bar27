# Phase 0 — probes (macOS 27.0.1, build 26A434, MacBook Pro Mac17,7 with notch, 1512 pt wide)

## A. AX inventory — `swift Spikes/ax-dump.swift` ✅

- Every process exposes its items under the `AXExtrasMenuBar` attribute; the system items (clock, battery, Wi‑Fi, Control Center, overflow button) belong to `com.apple.MenuBarAgent` (single pid).
- Result: 20 items, 13 owning apps. `AXIdentifier` is empty for all of them; titles are often empty → identity = bundleID + rank, not title.
- macOS 27 has its **own overflow** at the notch: a MenuBarAgent item "Afficher les éléments masqués de la barre des menus" (Show hidden menu bar items); the items collapsed behind it all report x ≈ 856–868 (stacked frames) → do not infer visibility from the frame.
- **Cost: 1.9 s** when sweeping the 129 apps sequentially (AX timeout 250 ms). To do in phase 1: sweep only the apps known to have items + parallel sweep + short cache (Ice: 120 ms).

## B. Assessment mode assertion — `Spikes/assertion/run.sh` ✅

- `MenuBarClientCore` loads, and the classes `MBAssessmentModeConfiguration` / `MBAssessmentModeAssertion` respond to the 3 selectors.
- Developer ID–signed `.app` (team 5FMH389VS7): activation **accepted without error in 71 ms**, `invalidate` OK, process exited cleanly.
- **Visual effect verified**: during the assertion, only Claude (allowlisted) and the system items remain; everything reappears after `invalidate`.
- Capture: `screencapture` returns black when an app is full screen (menu bar hidden). ScreenCaptureKit, however, captures the MenuBarAgent windows (layer 24, 1512×33, `onScreen=false`) even in full screen → `Spikes/mba-capture.swift`. Initialize `NSApplication.shared` first, otherwise `CGS_REQUIRE_INIT` aborts the binary.

## C. Spacer — not run

Fallback only. Ice 2 caps it at ½ screen on macOS 27 and reserves it for notched configurations. Probe only if B fails.

## D. System click during an assertion — taken from Ice's measurements (PR #995), to re-verify in phase 2

Clicks on the clock, battery or Wi‑Fi are ignored while the assertion is active. The click has to be held back, the assertion lifted, then the click replayed. A lift of 80 ms or more lets 16 clicks out of 16 through; at 60 ms, 1 in 16 is lost. Control Center opens through `AXPress` without a lift. Applying an assertion blocks MenuBarAgent for 100 to 150 ms.

## Verdict: GO (2026-11-04)

## Phase 1 — foundation ✅

- `swift test`: 7 scheduler and storage tests (Bar27Core).
- `scripts/build.sh`: Developer ID–signed app (Debug included: `ENABLE_DEBUG_DYLIB=NO`).
- Parallel AX read: **588 ms** versus 1.9 s sequentially.
- `scripts/verify-conceal.sh com.openai.codex`: only Codex disappears (the icons collapsed at the notch take its place), then everything comes back.
- Once launched, the app publishes its icon (`com.attila-krb.Bar27`)… **collapsed behind the notch overflow** (x = 869), like any new icon. To handle in phase 2: the Bar27 icon must stay reachable.

## Phase 2 — findings (2026-11-04)

- **Click relay (assertion)**: `scripts/verify-click-bridge.sh` gives 6/6 and 8/8 clock clicks that open "Centre de notifications" (Notification Center), in 190–245 ms versus 150 ms without Bar27. The negative control (`EXTRA_ARGS="-DisableClickBridge YES"`) gives 0/4: the relay is indeed necessary and effective.
- **Shortcut ⌃⌥⌘B (Carbon)**: it works. A synthetic keyboard `CGEvent` does not reach it, while an `osascript`/System Events keystroke does. So this is a limit of the test injector, not of the app.
- **Auto re-hide**: it is deferred if a menu is open or if the pointer is in the bar. The hidden → revealed → hidden again cycle in 3 s is validated (`scripts/verify-toggle.sh`). Pitfall: `-Key 3` passed as an argument arrives as a string, so it has to be read with `double(forKey:)`.
- **Bar27 icon under assertion**: MenuBarAgent removes it too (in AX, x = 7; on screen, it is not drawn), even when it is in the allowlist. Ice makes the same observation (`Concealer27.swift`). So the shortcut is the only way left to reveal. Once revealed with no "always hidden" section, the assertion is lifted and the icon comes back.
- **Native switch** (`trackedApplications`, `group.com.apple.controlcenter`): without Full Disk Access, sandboxd denies `kTCCServiceSystemPolicyAppDataDetailed`, with "user interaction not allowed" and no prompt. Once access is granted to Bar27.app (launched with `open`), `scripts/verify-native.sh` passes completely:
  - hiding takes effect, confirmed by capture;
  - the Bar27 icon stays visible;
  - 4/4 system clicks without a relay;
  - the shortcut turns items back on, then off;
  - after a SIGTERM, everything is turned back on;
  - after a SIGKILL, the app stays off, then turns back on at the next launch.

  The AX element of the turned-off app stays present: its presence does not prove it is visible.
- **Test pitfall**: Bar27 launched alone and reading a file in `~/Documents` stays blocked on the "Documents" TCC prompt. The test layouts are therefore placed in `$TMPDIR/bar27-verify`.

## Phase 3 — real use (2026-11-04)

- Reveal on hovering an empty area (fallback: the only access without the icon, which is removed under assertion). Empty area = `AXUIElementCopyElementAtPosition` returns `AXMenuBar` (not `AXMenuBarItem`); test done off the main thread, only with the pointer in the bar, 0.35 s pause, once per hover. `scripts/verify-hover.sh` + negatives (`HOVER=NO`, `HOVER_X=clock`).
- Test pitfall: the empty area depends on the menus of the frontmost app (Dia up to x = 620) and the icons shift under assertion → x measured on every run (`Spikes/empty-x.swift`, `--dump-items`), never hard-coded.
- "Arrange" window: lists the stored apps even when they are absent from the bar (not running, or hidden and therefore invisible to AX), permission tracking every 2 s, method switch without relaunch (check every 5 s, except on native write failure), settings, reset. Opened on first launch and on Finder double-click (`applicationShouldHandleReopen`).

## Apps not hidden natively (2026-11-15)

- **Helper app carrying the icon**: the Gemini icon belongs to `com.google.GeminiMacOS.launcher` (`Gemini.app/Contents/Helpers/GeminiAppLauncher.app`), but `trackedApplications` files it under `com.google.GeminiMacOS`. Invariant: the layout keeps the bundleID of the AX owner; the native switch resolves the tracked key by walking up the enclosing `.app` bundles (`TrackedApplications.trackedKey`, `NativeAllowListBackend.containingBundleIDs`).
- **System items outside the switch**: Spotlight (`com.apple.campo`, "Siri AI.app") is not in `trackedApplications`; its preference `NSStatusItem VisibleCC Item-0` (domain `com.apple.campo`) is not re-read live (verified: written to false, the item stays). In native mode it therefore stays visible; Bar27 flags it (`unconcealable`, Arrange window) instead of silently ignoring it. Only the assertion hides it: option "Also hide Spotlight and system items" (`ConcealSystemItems`), assertion limited to the untracked remainder, native switch for the rest. Verified by capture: Spotlight hidden, Bar27 icon **still visible** (unlike the assertion alone in phase 2), log `VisibilityRestrictionAssertion session activated`.

## Click relay: AXPress first, lift only for the clock (2026-11-17)

- **Symptom**: with "Also hide Spotlight" (residual assertion), a click on the battery makes the whole bar slide and then come back, and sometimes opens the wrong panel (Wi‑Fi → battery, battery → Spotlight, clock → Control Center). It is intermittent.
- **Cause**: under assertion, MenuBarAgent ignores mouse clicks. The old relay therefore lifted the assertion and replayed the click. But the lift shows again what the assertion hides: Spotlight, and "**À l'écoute**" (Now Playing) if media played recently (hence the intermittence). The bar slides (−32 pt) **and the items change rank**: "À l'écoute" (Now Playing) is inserted before Wi‑Fi. Replaying at the original coordinates, as in 0.2.0, or at the original rank, as in 0.2.1, hit the neighbor. The recomposition arrives 90 to 340 ms after the lift; a click replayed before that is often lost.
- **Measured facts** (macOS 27.0.1):
  - Each system item is an `AXHostingView`; its `AXMenuBarItem` child carries `AXIdentifier` (`com.apple.menuextra.{sound,now-playing,wifi,battery,controlcenter,clock}`) and the `AXPress` action.
  - **`AXPress` is honored under assertion** for sound, Wi‑Fi, battery and Control Center (16/16), in about 25 ms and without lifting anything.
  - The clock returns success to `AXPress` without opening anything. `postToPid` and `cgSessionEventTap` are ignored as well.
- **Invariants** (`ClickBridgeRule`):
  1. An item is identified by `AXIdentifier`, never by rank or coordinates.
  2. Try `AXPress` first, without a lift (`canPress`). Only the clock (`pressIgnored`) or a refused `AXPress` goes through the lift.
  3. After a lift, wait for the bar to be stable (two identical reads after a change, 450 ms cap), then replay in the new frame of the item found again by identifier.
  4. System items are re-read after **every** apply, including in native mode.
- **Verified** on the installed binary:
  - AXPress: 16/16 (sound, Wi‑Fi, battery, Control Center), and the bar stays still during the battery click.
  - Clock: 12/12. The `nctrace` probe follows "Centre de notifications" (Notification Center); `which` gets it wrong when a panel stays open from one trial to the next.
- **Assertions do not stack**: the last one set wins. A `--conceal` launched while Bar27 is running shows Spotlight again.

## "Full Disk Access" guide (2026-11-18)

- **Finding**: Full Disk Access has no query API and no prompt; the app has to be added to the list ("+" or drag and drop). On macOS 27.0.1, `x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles` and `…com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles` both open the pane; the System Settings window is read through AX (`AXMainWindow`, position and size; title "Accès complet au disque" (Full Disk Access)).
- **Guide** (`PermissionGuide`): non-activating `NSPanel`, floating level, placed to the left of the System Settings window (otherwise to the right, otherwise at the bottom, inside; `GuidePlacement`, tested), with the Bar27 icon to drag (bundle URL, like a drag from the Finder). It follows the window every 0.25 s, hides when another app comes to the front, closes if System Settings closes, and shows "Access granted" for 1.5 s before closing. Without Accessibility or without a System Settings window after 5 s: fallback to the Finder (old behavior).
- **Invariants**:
  1. The AX frame (top-left origin) is converted using the height of the **main** screen (`GuidePlacement.cocoaRect`).
  2. System Settings may open on another space: during the animation, the windows have a negative x (CGWindowList); the panel is shown again on the active space (`isOnActiveSpace`), never placed from a single capture.
  3. The icon comes from `NSApp.applicationIconImage` (copy at 64 pt): `NSWorkspace.icon(forFile:)` returns the generic icon for a fresh build, and an `NSImageView` without a fixed intrinsic size overflows its SwiftUI frame.
- **Verified** (`--permission-guide <s>`, simulated grant): panel at x 243→503 versus System Settings at x 515, vertically centered, arrow pointing to the list, text not clipped (capture + vision); closes after the grant; hidden when Dia is in front. **Not verified**: the actual drop into the list (Bar27 is already in it on this Mac).

## English as the source language (2026-12-13)

- **Finding**: the String Catalog had French as its source language and `developmentLanguage: fr`. A Mac whose preferred languages include neither English nor French then falls back to the development language, so it would have shown French. Comments, log messages, CLI output and these docs were in French too, in a public repository.
- **Invariants**:
  1. `Localizable.xcstrings` has `sourceLanguage: en`; each key is its own English text (for a plural, the "other" form). French is a translation. `project.yml` sets `developmentLanguage: en` and `CFBundleLocalizations: [en, fr]`.
  2. `scripts/check-localization.py` (run by `scripts/test.sh`) fails if the source language is not `en`, if an English value differs from its key, if a translation is missing, or if a translation changes the format specifiers or their order.
  3. Log messages are English and are not localized. The `verify-*` scripts filter the log by message text (`Plan applied`, `Click relayed`, `Turned off`…): change a message and its script together.
  4. Everything versioned is written in English: code comments, script output, docs, changelog, commit and PR titles. The one exception is `README.fr.md` and its screenshot.
  5. Strings observed on the French test Mac (window owner "Centre de notifications", item title "À l'écoute") are measurements: they stay as observed, with the English name next to them.
- **Verified**: demo window launched with `-AppleLanguages "(de)"`, `"(fr)"` and `"(en)"` (capture + vision): German falls back to English, French is fully French, English is fully English. `scripts/test.sh` passes.

## Releases 0.4.0 and 0.5.0 (2026-12-14)

- **Invariants**:
  1. **Quitting**: AppKit refuses `terminate` while a sheet is attached. `AppDelegate.quit()` ends the welcome sheet first; SIGTERM and "Quit Bar27" both go through it. Without this, every install left a live instance behind.
  2. **Sparkle**: the helpers ship ad hoc signed and notarization refuses them, so `scripts/build.sh` re-signs them from the inside out (`Installer.xpc`, `Downloader.xpc`, `Autoupdate`, `Updater.app`, the framework), then the app. The feed is `releases/latest/download/appcast.xml`: `appcast.xml` must be attached to **every** release, or the feed returns 404. Sparkle compares `CFBundleVersion`: `scripts/release.sh` refuses a build number that did not grow.
  3. **Signing key**: `sign_update` run from a script waits on a keychain prompt nobody sees. `scripts/make-appcast.py` reads the key from `BAR27_SPARKLE_KEY` (default `~/.config/bar27/sparkle_ed25519.key`, outside the repository, mode 600). Never print or commit it.
  4. **Peek** (hidden apps panel): `peeked` and `triggered` are exemptions applied on top of the layout, never written to it. A peek ends after the re-hide delay (10 s when the delay is "Never"), and like a reveal it waits until no menu is open and the pointer has left the menu bar.
  5. **Configuration**: `configuration.json` (profiles, triggers) is read first; `layout.json` of 0.4 and earlier is the fallback and becomes the first profile. The last profile cannot be deleted.
  6. **Homebrew**: a cask from a third-party tap is refused until `brew trust attila-krb/tap`. The install instructions give both commands.
  7. **Profiles**: only a change of the activation rule or of the displays switches profile, never a rename (`Configuration.updateProfile` returns whether the rule changed). An unreadable `configuration.json` is moved to `configuration.unreadable.json` before the fallback: a save must never destroy profiles and triggers.
- **Verified**: Sparkle update from the published 0.4.0 to 0.5.0 on the real Mac (offer, EdDSA check, install, relaunch, Gatekeeper accepts the result); `edverify` of the zip against `SUPublicEDKey`; DMG downloaded back with the same SHA-256; the panel on the real bar (the app's icon returns and its menu opens); a "plugged in" trigger keeps its app out of the hidden set.
- **Open finding**: once, on 2026-12-14, MenuBarAgent stopped applying `trackedApplications` changes: Bar27 logged its writes, `--native` reported `file=in sync` (the file on disk did change), yet the bar stayed the same in both states. `killall MenuBarAgent` restored the behavior. Cause unknown; it happened during a session with several installs, `kill -9` and both backends in a row. Bar27 does not detect this state.
- **Not verified**: the `verify-*` scripts since the logs were translated; two real displays; a VoiceOver pass.

## Switches ignored by MenuBarAgent (2026-12-27, macOS 27.3.1)

- **Symptom**: after the update from 27.0.1 to 27.3.1, Bar27 logs its writes, the file on disk changes, and the bar never moves. Same state as the open finding of 2026-12-14.
- **Observed**: MenuBarAgent had started at 21:47:30 and the user's `cfprefsd` at 22:02:28 the same evening. After `killall MenuBarAgent` and a launch of Bar27, the bar went from 16 to 7 items.
- **Cause, reproduced**: MenuBarAgent hears about writes from `cfprefsd`; when that daemon is replaced, the agent hears nothing more. After `pkill -x cfprefsd`, turning every switch back on changed the file and not the bar. Bar27 then restarted the agent at its next `apply` (0.1 s) and the outcome check passed. What replaced `cfprefsd` on the evening of the update is not known. Mechanism first documented by Tuck (github.com/beaugunderson/tuck).
- **Second case, fixed**: Namer stayed visible with its switch off, even after the restart. Its entry only listed a former build (`menuItemLocations` = `adhocBinary` of an old path) while the installed app is signed by a team. Adding the current location hid it, without restart or assertion.
- **Inventory**: for a while `AXExtrasMenuBar` had no value for any third-party app, although MenuBarAgent drew them; it came back by itself, also for 0.5.1. Cause unknown. `appsWithIcon` completes the sweep with the apps drawn.
- **Limit**: a deaf agent is only noticed at the next `apply` (app launched or quit, reveal, layout change), not while nothing happens.
- **Invariants**:
  1. A successful write proves nothing. The evidence is what MenuBarAgent draws (`MenuBarAgentHost.drawnApps`), not the app's own `AXExtrasMenuBar`, which keeps hidden items.
  2. At most one automatic restart per minute (`canRestartAgent`), and only if the agent is older than `cfprefsd` or if **no** expected app left the bar.
  3. An app that ignores its switch goes to the assertion (`assistedApps`); if it is still there, it is reported in `unconcealable`, not retried.
  4. An assertion dies with the MenuBarAgent process that holds it: compare the pid before reusing the token.
- **To watch**: Thaw users report that the assertion hides nothing on the macOS 27.4 beta. The native switch stays the main path.
