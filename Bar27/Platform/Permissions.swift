import AppKit
import ApplicationServices
import CoreGraphics

/// Accessibility: required (reading items, system clicks).
/// Full Disk Access: optional but recommended (native switch, see NativeAllowListBackend).
/// Screen Recording: optional (real images of items, phase 3).
enum Permissions {
    static var accessibility: Bool { AXIsProcessTrusted() }
    static var screenRecording: Bool { CGPreflightScreenCaptureAccess() }

    /// Shows the system prompt that points to Settings > Privacy > Accessibility.
    static func requestAccessibility() {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// No query or prompt API: we measure by reading the protected preference.
    @MainActor static var fullDiskAccess: Bool { NativeAllowListBackend.isAvailable }

    enum Pane: String {
        case accessibility = "Privacy_Accessibility"
        case fullDiskAccess = "Privacy_AllFiles"
    }

    static func openSettings(_ pane: Pane) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane.rawValue)") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Shows the app in the Finder, to drag into the "Full Disk Access" list.
    static func revealAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    static func requestScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
    }
}
