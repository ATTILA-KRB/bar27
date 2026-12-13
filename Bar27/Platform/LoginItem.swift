import AppKit
import ServiceManagement

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    /// Enregistré, mais l'utilisateur doit l'autoriser dans Réglages Système.
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    static func set(_ enabled: Bool) throws {
        if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }

    /// Réglage depuis le menu : l'échec ou l'autorisation manquante sont signalés (ils passaient sous silence).
    @MainActor static func toggleReportingProblems() {
        let alert = NSAlert()
        do {
            try set(!isEnabled && !needsApproval)
            guard needsApproval else { return }
            alert.messageText = String(localized: "Approval required")
            alert.informativeText = String(localized: "Allow Bar27 in System Settings > General > Login Items & Extensions so it opens at login.")
            alert.addButton(withTitle: String(localized: "Open System Settings"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            NSApp.activate()
            if alert.runModal() == .alertFirstButtonReturn { SMAppService.openSystemSettingsLoginItems() }
        } catch {
            alert.alertStyle = .warning
            alert.messageText = String(localized: "Can't open at login")
            alert.informativeText = String(localized: "Bar27 couldn't change the open-at-login setting: \(error.localizedDescription)")
            NSApp.activate()
            alert.runModal()
        }
    }
}
