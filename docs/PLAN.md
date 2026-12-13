# Bar27 — menu bar manager for macOS 27

> Name: **Bar27**. License: **GPLv3, open source**. Target: **macOS 27 only**.
> Swift 6 + SwiftUI/AppKit, Developer ID distribution (team 5FMH389VS7) + Sparkle, not on the Mac App Store.
> Decisions of 2026-11-04. Phase 0 results: `docs/SPIKES.md`.

## 1. Goal

Tidy the menu bar icons (third-party status items + system extras):
hide them, reveal them on demand, organize them into sections, show hidden items
in a secondary bar, all without degrading the use of system icons.

## 2. Technical reality (observed, Nov. 2026)

| Fact | Source / evidence |
|---|---|
| macOS 27 draws **all** items in a single `MenuBarAgent` process; there is no longer a window per item, and `CGWindowList` no longer describes them. | local `pgrep`: `/System/Library/CoreServices/MenuBarAgent.app` running; Ice PR #995 |
| Items, frames and owners are read through **Accessibility** on `MenuBarAgent`. | Ice PR #995 (`MenuBarItemProvider27`) |
| Reliable hiding = private **assessment mode** assertion (`MenuBarClientCore`: `MBAssessmentModeConfiguration` / `MBAssessmentModeAssertion`), per-app allowlist, honored only for an app **signed with Developer ID**. | Framework present: `/System/Library/PrivateFrameworks/MenuBarClientCore.framework`; PR #995 |
| During an assertion, `MenuBarAgent` **ignores clicks** on clock/battery/Wi‑Fi (and Globe+N) → the click must be intercepted, the assertion lifted for ~80–120 ms, then the click replayed. Control Center opens through `AXPress` without lifting. | PR #995 measurements |
| macOS 27 **reorders items itself**: no more fine-grained reordering; granularity = **one app** (all its icons together). | PR #995, Ice 2 notes |
| Alternative public method: **spacer** (an `NSStatusItem` of huge length that pushes items off screen), capped at ~½ of the screen width on 27, mostly useful on notched displays. | Ice 2 (`MacOS27HidingMode spacer\|assessment`) |
| Item captures: no more per-window capture; a ScreenCaptureKit capture of the bar is cropped instead (260–290 ms). `CGWindowListCreateImage` is unavailable in the SDK 26+. | PR #995; macos-swiftui skill |
| Bartender 7 works **without Screen Recording** (app icons instead of glyphs). | macbartender.com, Lounge blog |

Product consequences:
- **No Mac App Store** (private API + AX control of other apps, incompatible with the sandbox) → Developer ID + notarization + Sparkle.
- Ice / Thaw / Barometer are **GPLv3**, like Bar27: we **reuse and adapt** their proven building blocks (assertion, AX reading, ClickBroker) while keeping the attribution at the top of each file. Bar27 remains new code limited to macOS 27; we do not fork Ice, which carries the legacy of macOS 13 to 26.
- Fragile code by nature: every macOS beta can break it → architecture with interchangeable backends + diagnostic probes.

## 3. Architecture

```
App (SwiftUI + AppKit, LSUIElement)
├─ Core (pure SwiftPM package, testable without a bar)
│   ├─ Model        : MenuBarItem(id app+title, pid, bundleID, frame), Section(visible|hidden|alwaysHidden), Layout
│   ├─ Planner      : layout → hiding plan (allowlists), reveal rules, overflow/notch detection
│   └─ Persistence  : layout per bundleID (JSON, Application Support), profiles
├─ Platform (adapters, behind protocols)
│   ├─ ItemProvider     : AX `AXExtrasMenuBar` of each process (parallel sweep + cache)
│   ├─ HidingBackend    : AssessmentBackend (private, dlopen + safeguards) | SpacerBackend (public)
│   ├─ ClickBroker      : CGEventTap → hold/lift/replay for system items
│   ├─ ImageProvider    : ScreenCaptureKit (optional) | NSRunningApplication.icon (fallback)
│   └─ Permissions      : AXIsProcessTrusted, CGPreflightScreenCaptureAccess, onboarding
├─ Features
│   ├─ Reveal       : click on the icon, global shortcut, edge hover, scroll
│   ├─ AutoRehide   : delay, menu still open? (menu window detection)
│   ├─ SecondaryBar : NSPanel below the bar listing hidden items (click → AXPress)
│   ├─ Search       : ⌘⇧Space palette over items (name, app)
│   └─ Triggers (v2): battery, Wi‑Fi, frontmost app, schedule → reveal an app
└─ UI : status popover, Settings (General, drag-and-drop Sections, Shortcuts, Appearance, Diagnostic)
```

Principles: `@MainActor` for the UI, captures/AX on dedicated queues (a blocked capture must not freeze the Swift pool — a pitfall measured by Ice); `os.Logger` log + **Diagnostic** screen (responding processes, active assertion, latency) to triage beta regressions.

## 4. Scope by version

**MVP (v0.1)** — useful day to day
1. Permissions onboarding (Accessibility required, Screen Recording optional).
2. Item inventory via AX, grouped by app.
3. Two sections: visible / hidden; assignment by drag-and-drop in Settings.
4. Hiding/revealing (assessment backend; spacer as fallback), global shortcut, auto‑rehide.
5. ClickBroker for clock, battery, Wi‑Fi, Notification Center.
6. Open at Login (`SMAppService`), layout persistence.

**v0.2** — comfort
- Secondary bar (app icons; real glyphs if Screen Recording is granted).
- "Always hidden" section, reveal on hover/scroll, item search.
- Multi‑display (section applied to all displays on 27, a system constraint).

**v1.0** — public release
- Appearance (tint, border, bar corners) if still feasible on 27.
- Triggers, profiles (per display / per location), layout import.
- Notarization, Sparkle, GitHub page + website, FR/EN localization (`.xcstrings`).

Out of scope: macOS ≤ 26, fine-grained icon reordering (macOS 27 forbids it), App Store version, selling the app.

## 5. Phases and acceptance criteria

| Phase | Content | Verifiable output |
|---|---|---|
| **0. Spikes (2–3 d)** | Swift CLI probes: (a) AX dump of `MenuBarAgent` (title, pid, frame); (b) acquire/release an assessment assertion on a Developer ID–signed app; (c) spacer: effective max width on this display; (d) hold/replay of a clock click. | Report `docs/SPIKES.md` with measurements; default backend choice. **Go/no‑go** of the project here. |
| **1. Foundation (3–4 d)** | XcodeGen project, Core package + tests, LSUIElement, permissions, logger, local Developer ID signing. | `xcodebuild test` green; signed app that starts and lists the items. |
| **2. MVP (1–2 wk.)** | MVP items 1–6. | Verification script: hide/reveal 10×, no ghost icon; clock click works in < 250 ms; layout survives a restart. |
| **3. v0.2 (1–2 wk.)** | Secondary bar, search, multi‑display, SCK captures. | Check on 2 displays; no freeze if SCK is denied or blocked. |
| **4. Release (1 wk.)** | Notarization, Sparkle, GitHub Releases, FR/EN. | Notarized DMG installed on a clean Mac; Sparkle update tested. |

Continuous verification: unit tests of the Planner (without a bar) + integration scripts that drive the real bar and assert via AX / `screencapture -R`.

## 6. Risks

| Risk | Mitigation |
|---|---|
| Apple changes `MenuBarClientCore` / closes the assertion | Public spacer backend as fallback; symbol resolution through `dlsym` with clean degradation; test on every beta. |
| System clicks lost while hiding | Measured ClickBroker (lift window ≥ 80 ms), repeated tests 16/16. |
| Freeze caused by captures | Dedicated queues, timeouts, optional Screen Recording. |
| Open source competition (Ice 2, Thaw) | Niche: a lightweight app dedicated to 27, no inherited code, polished UX. |
| GPL license | Bar27 under GPLv3; original attribution kept in every adapted file. |

## 7. Decisions

- 2026-11-04: GPLv3 open source; macOS 27 only; name Bar27; reuse of GPL building blocks from Ice (PR #995), Barometer and Thaw.
- No selling: phase 4 is limited to notarization, Sparkle, GitHub page/website and FR/EN.

## Phase 2 status (2026-11-04)
- Done: two backends (native first, assertion as fallback), system click relay, ⌃⌥⌘B shortcut, auto re-hide, Open at Login, settings in "Arrange the Bar…".
- Validated: native backend (scripts/verify-native.sh), Bar27 icon present in native mode, apps turned back on at SIGTERM and at relaunch after a crash.
- Done (2026-11-18): "Full Disk Access" guide (`PermissionGuide`, see SPIKES.md).
- Remaining: a way to reveal without a shortcut under assertion; phase 3 (arrangement UI).

## Status after 0.5.0 (2026-12-14)
- Done: tabbed settings (Apps, General, Automation, About), welcome sheet, configurable shortcuts, Sparkle updates, CI, Homebrew cask (0.4.0); hidden apps panel with keyboard search, triggers, profiles (0.5.0).
- Differs from section 3: the panel of hidden apps lists apps, not icons, and brings one back in the real bar (macOS 27 hides per app; no screen capture is needed). Triggers and profiles live in `Bar27Core/Automation.swift`.
- Remaining from section 4: appearance of the bar, layout import, triggers on Wi‑Fi or schedule.

