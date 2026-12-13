import AppKit
import Observation
import OSLog
import Sparkle

/// Updates through Sparkle. The feed is the `appcast.xml` attached to the latest GitHub release
/// (`SUFeedURL`), each archive is signed with EdDSA (`SUPublicEDKey`). No system profile is sent.
@MainActor
@Observable
final class Updater: NSObject, SPUStandardUserDriverDelegate {
    /// A scheduled check found an update the user has not acted on yet: shown in the Bar27 menu.
    private(set) var updateAvailable = false

    var automaticallyChecks: Bool {
        didSet { controller?.updater.automaticallyChecksForUpdates = automaticallyChecks }
    }

    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private let logger = Logger(category: "Updater")

    /// `enabled == false` (demo mode, tests): nothing is started, nothing is fetched.
    init(enabled: Bool) {
        automaticallyChecks = false
        super.init()
        guard enabled else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
        self.controller = controller
        automaticallyChecks = controller.updater.automaticallyChecksForUpdates
    }

    var isEnabled: Bool { controller != nil }
    var lastCheck: Date? { controller?.updater.lastUpdateCheckDate }

    func checkForUpdates() {
        // Bar27 has no Dock icon: without activation the Sparkle window opens behind the others.
        NSApp.activate()
        controller?.checkForUpdates(nil)
    }

    // MARK: SPUStandardUserDriverDelegate

    /// Bar27 is a background app: Sparkle asks such apps to remind the user themselves.
    /// Sparkle still shows its window; the menu item is the reminder if it went unnoticed.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        let version = update.displayVersionString
        MainActor.assumeIsolated {
            logger.notice("Update available: \(version, privacy: .public)")
            if !state.userInitiated { updateAvailable = true }
        }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        MainActor.assumeIsolated { updateAvailable = false }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { updateAvailable = false }
    }
}
