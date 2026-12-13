import AppKit
import Bar27Core

/// Icône de Bar27. Clic : masquer/révéler. Clic droit ou ⌥‑clic : menu.
@MainActor
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let controller: ConcealmentController
    private let openDiagnostic: () -> Void

    init(controller: ConcealmentController, openDiagnostic: @escaping () -> Void) {
        self.controller = controller
        self.openDiagnostic = openDiagnostic
        super.init()
        statusItem.autosaveName = "Bar27.Main"
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.setAccessibilityLabel("Bar27")
        }
        updateIcon()
    }

    func updateIcon() {
        // Pas de double chevron : c'est le glyphe du bouton de débordement natif de macOS 27
        // (« Afficher les éléments masqués »), les deux se confondaient.
        let collapsed = controller.state == .collapsed
        let symbol = collapsed ? "menubar.arrow.down.rectangle" : "menubar.arrow.up.rectangle"
        statusItem.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Bar27")
        statusItem.button?.toolTip = collapsed ? String(localized: "Bar27 — show hidden icons (⌃⌥⌘B)") : String(localized: "Bar27 — hide icons (⌃⌥⌘B)")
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
        menu.addItem(.separator())
        let login = menu.addItem(withTitle: String(localized: "Open at Login"), action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = LoginItem.isEnabled ? .on : (LoginItem.needsApproval ? .mixed : .off)
        menu.addItem(withTitle: String(localized: "Arrange the Bar…"), action: #selector(diagnostic), keyEquivalent: ",").target = self
        if !Permissions.accessibility {
            menu.addItem(withTitle: String(localized: "Allow Accessibility…"), action: #selector(requestAX), keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Quit Bar27"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func toggleFromMenu() { controller.toggle(); updateIcon() }
    @objc private func revealAll() { controller.set(.revealedAll); updateIcon() }
    @objc private func diagnostic() { openDiagnostic() }
    @objc private func toggleLogin() { LoginItem.toggleReportingProblems() }
    @objc private func requestAX() { Permissions.requestAccessibility() }
}
