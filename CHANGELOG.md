# Changelog

Format based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [0.5.2] - 2026-12-27

### Added
- "Repair the Menu Bar" in the Bar27 menu: restarts the macOS process that draws the menu bar and applies the layout again.
- `--native` also reports whether that process still hears changes and which apps it draws; `--raw` prints the stored entries.

### Fixed
- Hidden apps could stay in the menu bar, typically after a macOS update: the process that draws the bar no longer heard the changes. Bar27 now detects it and restarts that process.
- Bar27 looks at the menu bar after each change. An app that is still there although its switch is off is hidden with the fallback method, and is reported if that fails too.
- An app that was moved, or signed since macOS first saw it, could ignore its switch.
- The Apps tab could miss apps that have an icon in the menu bar.

## [0.5.1] - 2026-12-14

### Fixed
- Renaming a profile no longer switches to another profile while you type.
- A configuration file Bar27 cannot read (damaged, or written by a later version) is set aside as `configuration.unreadable.json` instead of being overwritten.
- At launch the profile follows the displays that are connected, with or without an external one.
- Pressing Return twice in the hidden apps panel no longer opens then closes the app's menu.
- Switching profile ends a peek in progress.
- `scripts/release.sh` can be run again after a failed publication: it reuses the tag when it is on the same commit.

## [0.5.0] - 2026-12-14

### Added
- A panel of the hidden apps: press <kbd>⌃⌥⌘F</kbd> (or "Find a Hidden App…" in the menu), type a few letters and press Return. Bar27 puts that one app back in the menu bar, opens its menu, and hides it again after the delay. The shortcut can be changed in the General tab.
- Triggers, in the new Automation tab: show an app for as long as a condition holds (on battery power, battery below a level, plugged in, an external display is connected, another app is running), whatever its section.
- Profiles: several layouts, switched by hand or by themselves when an external display is connected or removed.
- `--native` also compares the switches with the preference file on disk.

### Fixed
- French: typographic apostrophes everywhere, and a clearer sentence about Full Disk Access.

## [0.4.0] - 2026-12-14

### Added
- Automatic updates through Sparkle: Bar27 checks the latest GitHub release once a day and offers to install it. The menu has "Check for Updates…", and the check can be turned off in the About tab. Archives are verified with an EdDSA signature.
- The keyboard shortcut can be changed or cleared in the General tab; a combination already taken by the system or by a menu is refused with an explanation.
- A welcome sheet on first launch explains the per-app model of macOS 27, the three sections and the two permissions.
- An About tab with the version, the update settings and links to the source code, the release notes and the issue tracker; "About Bar27" in the menu.
- Search in the app list, sortable columns, and multiple selection to move several apps to a section at once (buttons or right-click).
- The delay before hiding again accepts any value from 1 to 600 seconds ("Custom…").
- The disk image has a background with an arrow to the Applications folder.
- Bug report and feature request forms on GitHub, reachable from the About tab.

### Changed
- The "Arrange the Bar" window is now a settings window with three tabs: Apps, General and About. "Open at Login" moved from the menu to the General tab.
- VoiceOver: the Bar27 icon announces what a click does, each section picker names its app, and decorative images are skipped.

### Fixed
- With several screens, hovering the menu bar of a screen placed higher or lower than the main one now reveals the hidden icons; the pointer was compared with the main screen only.

## [0.3.0] - 2026-12-13

### Added
- "Open Settings" for Full Disk Access now shows a small guide next to the System Settings window, with the Bar27 icon to drag into the list. It follows the window and closes on its own once access is granted.

### Changed
- English is now the app's base language: on a Mac set to a language other than English or French, Bar27 shows English instead of French. The String Catalog keys are the English strings; French stays a full translation.
- Log messages, the output of the headless commands (`--conceal`, `--native`, `--login-item`, `--permission-guide`) and the output of the scripts are now in English, so a log attached to a bug report reads the same for everyone.

### Fixed
- Clicking a system icon (battery, Wi‑Fi, sound, Control Center) while Spotlight is hidden no longer makes the whole menu bar slide and come back, and no longer opens the wrong menu when a "Now Playing" item is around. Bar27 now presses the icon through Accessibility without lifting the hiding. The clock still needs a brief lift; its click is replayed once the bar has settled, on the clock itself.

## [0.2.1] - 2026-11-17

### Fixed
- With "Also hide Spotlight" on, clicking Wi‑Fi opened the battery menu and clicking the battery opened Spotlight. Lifting the hiding briefly brings Spotlight back and shifts the system icons; the relayed click is now replayed on the icon you clicked, at its new position.
- System icon positions are refreshed after every hide/reveal, including native hiding, so clicks are no longer relayed (or dropped) based on stale positions.

## [0.2.0] - 2026-11-16

### Added
- English interface: the app now follows the system language (English or French), via a String Catalog (French source language). `scripts/check-localization.py` checks the catalog and runs in `scripts/test.sh`.
- Status menu now reports when "Open at Login" fails or needs approval in System Settings (it used to fail silently).
- English and French screenshots of the arrange window.
- English README, French README (`README.fr.md`), issue forms, PR template, contributing guide.

### Fixed
- Demo mode: the arrange window footer said "none" for hidden apps while some were filed as Hidden.
- The icon count in the footer now reads "1 icon" / "1 icône" instead of "1 icônes".

## [0.1.0] - 2026-11-16

### Added
- Menu bar manager for macOS 27: per-app *Visible*, *Hidden* and *Always hidden* states.
- Click, hover and <kbd>⌃⌥⌘B</kbd> reveal, with adjustable auto re-hide.
- Native per-app hiding when Full Disk Access is granted, assertion fallback otherwise.
- Option to also hide Spotlight and system items not tracked natively.
- App icon, install and notarisation scripts.
