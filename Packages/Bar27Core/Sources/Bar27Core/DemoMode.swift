import CoreGraphics
import Foundation

/// Demo mode: fictitious, neutral data for screenshots, without touching the real apps.
/// Enabled by `BAR27_DEMO=1` or the `-demo` launch argument, never otherwise.
public enum DemoMode {
    public struct App: Sendable {
        public let bundleID: String
        public let name: String
        public let symbol: String
        public let section: Section
        public let itemCount: Int
    }

    public static func isEnabled(arguments: [String], environment: [String: String]) -> Bool {
        arguments.contains("-demo") || environment["BAR27_DEMO"] == "1" || isSnapshot(environment: environment)
    }

    /// Snapshot mode (`BAR27_SNAPSHOT=1`, implies demo): removes the demo markers and simulates
    /// the native switch for public screenshots. Inactive without this variable.
    public static func isSnapshot(environment: [String: String]) -> Bool {
        environment["BAR27_SNAPSHOT"] == "1"
    }

    public static let snapshot = isSnapshot(environment: ProcessInfo.processInfo.environment)

    /// Two profiles and two triggers, so that the Automation tab has something to show.
    public static func configuration(defaultProfileName: String, secondProfileName: String = "Presentation") -> Configuration {
        var configuration = Configuration(profile: Profile(name: defaultProfileName, layout: layout))
        let second = configuration.addProfile(named: secondProfileName)
        configuration.updateProfile(second.id) { $0.activation = .externalDisplay }
        configuration.triggers = [
            Trigger(bundleID: "com.apple.Music", kind: .appRunning, watchedBundleID: "com.apple.iCal"),
            Trigger(bundleID: "com.apple.weather", kind: .batteryBelow, threshold: 20),
        ]
        return configuration
    }

    public static let apps: [App] = [
        App(bundleID: "com.apple.clock", name: "Clock", symbol: "clock", section: .visible, itemCount: 1),
        App(bundleID: "com.apple.menuextra.wifi", name: "Wi‑Fi", symbol: "wifi", section: .visible, itemCount: 1),
        App(bundleID: "com.apple.menuextra.battery", name: "Battery", symbol: "battery.100", section: .visible, itemCount: 1),
        App(bundleID: "com.apple.Spotlight", name: "Spotlight", symbol: "magnifyingglass", section: .visible, itemCount: 1),
        App(bundleID: "com.apple.iCal", name: "Calendar", symbol: "calendar", section: .hidden, itemCount: 1),
        App(bundleID: "com.apple.Music", name: "Music", symbol: "music.note", section: .hidden, itemCount: 2),
        App(bundleID: "com.apple.Notes", name: "Notes", symbol: "note.text", section: .alwaysHidden, itemCount: 1),
        App(bundleID: "com.apple.weather", name: "Weather", symbol: "cloud.sun", section: .alwaysHidden, itemCount: 1),
    ]

    public static var layout: Layout {
        Layout(sections: Dictionary(uniqueKeysWithValues: apps.filter { $0.section != .visible }.map { ($0.bundleID, $0.section) }))
    }

    public static var items: [MenuBarItem] {
        var x = 600.0
        return apps.flatMap { app in
            (0..<app.itemCount).map { index -> MenuBarItem in
                defer { x += 28 }
                return MenuBarItem(
                    id: ItemID(bundleID: app.bundleID, index: index), pid: 0, appName: app.name, title: app.name,
                    frame: CGRect(x: x, y: 0, width: 24, height: 24)
                )
            }
        }
    }

    public static func symbol(for bundleID: String) -> String? {
        apps.first { $0.bundleID == bundleID }?.symbol
    }

    public static func name(for bundleID: String) -> String? {
        apps.first { $0.bundleID == bundleID }?.name
    }

    /// Apps the concealment plan hides when the bar is collapsed: in demo nothing is
    /// actually hidden, but the window footer must reflect the displayed sections.
    public static func concealedBundleIDs(layout: Layout) -> [String] {
        ConcealmentPlanner.plan(
            layout: layout, state: .collapsed, runningBundleIDs: Set(apps.map(\.bundleID)), selfBundleID: ""
        )?.concealedBundleIDs ?? []
    }
}
