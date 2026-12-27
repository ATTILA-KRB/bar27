import AppKit
import Bar27Core

/// Bar27 icon. Click: hide/reveal. Right-click or ⌥-click: menu.
@MainActor
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let controller: ConcealmentController
    private let updater: Updater
    private let openSettings: (SettingsModel.Tab) -> Void
    private let quitApp: () -> Void
    private let openFinder: () -> Void

    init(controller: ConcealmentController, updater: Updater, openSettings: @escaping (SettingsModel.Tab) -> Void, find: @escaping () -> Void, quit: @escaping () -> Void) {
        self.controller = controller
        self.updater = updater
        self.openSettings = openSettings
        self.quitApp = quit
        self.openFinder = find
        super.init()
        statusItem.autosaveName = "Bar27.Main"
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        updateIcon()
    }

    func updateIcon() {
        // No double chevron: it is the glyph of macOS 27's native overflow button
        // ("Show Hidden Items"), the two were confused.
        let collapsed = controller.state == .collapsed
        let symbol = collapsed ? "menubar.arrow.down.rectangle" : "menubar.arrow.up.rectangle"
        statusItem.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Bar27")
        let action = collapsed ? String(localized: "Bar27 — show hidden icons") : String(localized: "Bar27 — hide icons")
        // VoiceOver reads the action, not just the app name.
        statusItem.button?.setAccessibilityLabel(action)
        statusItem.button?.toolTip = Shortcut.label.map { "\(action) (\($0))" } ?? action
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.option) == true {
            showMenu()
        } else {
            controller.toggle()
            updateIcon()
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        let toggleTitle = controller.state == .collapsed ? String(localized: "Show Hidden Items") : String(localized: "Hide Items")
        menu.addItem(withTitle: toggleTitle, action: #selector(toggleFromMenu), keyEquivalent: "").target = self
        menu.addItem(withTitle: String(localized: "Show All"), action: #selector(revealAll), keyEquivalent: "").target = self
        menu.addItem(withTitle: String(localized: "Find a Hidden App…"), action: #selector(find), keyEquivalent: "").target = self
        let profiles = controller.configuration.profiles
        if profiles.count > 1 {
            let submenu = NSMenu()
            for profile in profiles {
                let item = submenu.addItem(withTitle: profile.name, action: #selector(selectProfile(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = profile.id
                item.state = profile.id == controller.configuration.activeProfileID ? .on : .off
            }
            menu.addItem(withTitle: String(localized: "Profile"), action: nil, keyEquivalent: "").submenu = submenu
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Arrange the Bar…"), action: #selector(arrange), keyEquivalent: "").target = self
        menu.addItem(withTitle: String(localized: "Settings…"), action: #selector(settings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: String(localized: "Repair the Menu Bar"), action: #selector(repair), keyEquivalent: "").target = self
        if !Permissions.accessibility {
            menu.addItem(withTitle: String(localized: "Allow Accessibility…"), action: #selector(requestAX), keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        if updater.isEnabled {
            let title = updater.updateAvailable ? String(localized: "Update Available…") : String(localized: "Check for Updates…")
            menu.addItem(withTitle: title, action: #selector(checkForUpdates), keyEquivalent: "").target = self
        }
        menu.addItem(withTitle: String(localized: "About Bar27"), action: #selector(about), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Quit Bar27"), action: #selector(quit), keyEquivalent: "q").target = self
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func toggleFromMenu() { controller.toggle(); updateIcon() }
    @objc private func revealAll() { controller.set(.revealedAll); updateIcon() }
    @objc private func quit() { quitApp() }
    @objc private func repair() { controller.repair() }
    @objc private func find() { openFinder() }
    @objc private func selectProfile(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { controller.activateProfile(id) }
    }
    @objc private func arrange() { openSettings(.apps) }
    @objc private func settings() { openSettings(.general) }
    @objc private func about() { openSettings(.about) }
    @objc private func checkForUpdates() { updater.checkForUpdates() }
    @objc private func requestAX() { Permissions.requestAccessibility() }
}
