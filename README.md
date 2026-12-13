<p align="center"><img src="docs/logo.png" width="160" alt="Bar27"></p>

<h1 align="center">Bar27</h1>

<p align="center">
  An open-source menu bar manager for <b>macOS 27</b>.<br>
  Hide the icons you don't need, bring them back in one click.
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: GPLv3" src="https://img.shields.io/badge/license-GPLv3-blue"></a>
  <img alt="macOS 27" src="https://img.shields.io/badge/macOS-27-black">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-6-orange">
  <a href="https://github.com/ATTILA-KRB/bar27/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/ATTILA-KRB/bar27/actions/workflows/ci.yml/badge.svg"></a>
  <a href="https://github.com/ATTILA-KRB/bar27/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/ATTILA-KRB/bar27"></a>
</p>

🇫🇷 [Version française](README.fr.md)

## Why Bar27?

macOS 27 hides menu bar items **per application** and lays out the icons itself, so the
classic "drag icons around" approach no longer works. Bar27 is built for that model: it
decides, app by app, what stays visible and what gets tucked away, and it doesn't fight the
system's own ordering.

## Features

- **One-click toggle**: click the Bar27 icon to hide or show every app filed under *Hidden*.
- **Three sections per app**: *Visible*, *Hidden* or *Always hidden*, with search, sorting and bulk moves.
- **Reveal on demand**: click the icon, hover an empty area of the menu bar, or press a shortcut you choose (<kbd>⌃⌥⌘B</kbd> by default).
- **Auto re-hide** after the delay you set.
- **Find a hidden app from the keyboard**: <kbd>⌃⌥⌘F</kbd>, a few letters, Return. That one app comes back and its menu opens.
- **Triggers**: show an app while a condition holds (on battery, battery low, plugged in, external display, another app running).
- **Profiles**: several layouts, switched by hand or when an external display comes and goes.
- **Native hiding first**: uses the system's own per-app switch when Full Disk Access is granted, and falls back to the "assessment mode" assertion otherwise.
- **Automatic updates**, signed and notarized.
- **English and French**, following the system language.
- Open source, no telemetry. The update check is the only network request.

![The Apps tab of the Bar27 window, shown with demo data](docs/screenshots/arrange-window.png)

## Installation

Requires **macOS 27**.

**Download**: get `Bar27-x.y.z.dmg` from the [latest release](https://github.com/ATTILA-KRB/bar27/releases/latest), open it and drag Bar27 to Applications. The app is signed with Developer ID and notarized by Apple.

**Homebrew**:

```sh
brew trust attila-krb/tap
brew install --cask attila-krb/tap/bar27
```

Homebrew asks you to trust a tap that is not its own before it installs from it.

Then open Bar27. A welcome sheet asks for two permissions:

- **Accessibility** (required), to read the menu bar icons and relay clicks.
- **Full Disk Access** (recommended), so Bar27 can use macOS's native switch. Without it, Bar27 uses the fallback method.

Bar27 keeps itself up to date: it checks the latest release once a day and offers to install it. You can turn that off in the About tab.

## Usage

1. On first launch the Bar27 window opens on the **Apps** tab. File each app as Visible, Hidden or Always hidden.
2. Click the Bar27 icon to reveal or hide the Hidden section. Right-click it for the menu: Show All, Arrange the Bar…, Settings…, Check for Updates…
3. The **General** tab holds the shortcut, the hover option, the re-hide delay and Open at Login.
4. Lost the icon? Double-click Bar27 in `/Applications`; the window reopens.

![The General tab: shortcut, hover, delay, hiding method, Open at Login](docs/screenshots/general.png)

![The Automation tab: profiles and triggers](docs/screenshots/automation.png)

## FAQ

**Does Bar27 reorder my icons?**
No. macOS 27 manages the order itself; Bar27 only chooses what is hidden.

**Why does it ask for Full Disk Access?**
macOS stores its per-app menu bar switch in a protected preferences file. With Full Disk Access, Bar27 flips that switch, exactly as System Settings would. Bar27 reads and writes nothing else with it.

**Can I hide Spotlight or other system items?**
Yes, with the option in the General tab. The native switch does not track them, so the fallback method is used for these only.

**Does it work on macOS 26 or earlier?**
No, it targets macOS 27 and its per-app model.

**Does it send anything over the network?**
Only the update check, a request to GitHub for the release feed. No telemetry, no account.

**How do I report a bug?**
Bar27 menu > About Bar27 > Report a problem, or [open an issue](https://github.com/ATTILA-KRB/bar27/issues/new/choose).

## Building from source

```sh
brew install xcodegen
git clone https://github.com/ATTILA-KRB/bar27.git
cd bar27
scripts/install.sh   # Release build, signed with your Developer ID, copied to /Applications
```

You need Xcode with the macOS 27 SDK, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and a **Developer ID** certificate (put your team in `project.yml` and your identity in `BAR27_SIGN_IDENTITY`): the system agent that manages the menu bar only honours the fallback assertion for apps signed with Developer ID.

## Development

```sh
scripts/test.sh                 # core tests + signed build + accessibility inventory
scripts/build.sh                # build/Bar27.app (Debug, Developer ID signed)
scripts/verify-conceal.sh <id>  # hide an app for 3 s, screenshots in build/verify/
swift scripts/make-icon.swift   # regenerate the icon (AppIcon.appiconset + docs/logo.png)
```

Release: `scripts/release.sh` runs the tests, notarizes the app and the DMG (App Store Connect API key via `ASC_KEY_PATH`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, in the environment or in the git-ignored `scripts/notarize.local.env`), writes the Sparkle appcast and publishes the GitHub release. `scripts/deploy-local.sh` notarizes, then installs on this Mac.

More: [`docs/PLAN.md`](docs/PLAN.md) (plan), [`docs/SPIKES.md`](docs/SPIKES.md) (measurements). Contributions are welcome.

## Credits

The "assessment mode" hiding assertion is adapted from [Ice](https://github.com/jordanbaird/Ice) (PR #995), [Barometer](https://github.com/mackid1993/Barometer) and [Thaw](https://github.com/thaw-app/Thaw), all GPLv3.

## License

[GPLv3](LICENSE)
