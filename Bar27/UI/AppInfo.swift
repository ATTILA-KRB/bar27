import AppKit
import Bar27Core

/// Name and icon of an app, even if not running.
enum AppInfo {
    private static func url(for bundleID: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    static func name(for bundleID: String) -> String? {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first, let name = app.localizedName { return name }
        guard let url = url(for: bundleID) else { return nil }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    static func displayName(for bundleID: String) -> String { DemoMode.name(for: bundleID).map(demoName) ?? name(for: bundleID) ?? bundleID }

    /// Fake names for demo mode: the catalog key is the English name.
    static func demoName(_ name: String) -> String { String(localized: String.LocalizationValue(name)) }

    @MainActor static func icon(for bundleID: String) -> NSImage {
        if let symbol = DemoMode.symbol(for: bundleID), let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) { return image }
        if let url = url(for: bundleID) { return NSWorkspace.shared.icon(forFile: url.path) }
        return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
    }

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?" }
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?" }
}

/// Public pages of the project.
enum Links {
    static let repository = URL(string: "https://github.com/ATTILA-KRB/bar27")!
    static let releases = URL(string: "https://github.com/ATTILA-KRB/bar27/releases")!
    static let newIssue = URL(string: "https://github.com/ATTILA-KRB/bar27/issues/new/choose")!
    static let license = URL(string: "https://www.gnu.org/licenses/gpl-3.0.html")!
}
