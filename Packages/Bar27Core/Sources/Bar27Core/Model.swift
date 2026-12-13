import CoreGraphics
import Foundation

/// Bundle identifier of the process that draws system items on macOS 27.
public let menuBarAgentBundleID = "com.apple.MenuBarAgent"

/// Stable identity of an item: macOS 27 provides neither `AXIdentifier` nor a reliable title,
/// so we combine the owning bundle and the item's rank within that process.
public struct ItemID: Hashable, Codable, Sendable, CustomStringConvertible {
    public let bundleID: String
    public let index: Int
    public init(bundleID: String, index: Int) {
        self.bundleID = bundleID
        self.index = index
    }
    public var description: String { "\(bundleID)#\(index)" }
}

public struct MenuBarItem: Hashable, Sendable, Identifiable {
    public let id: ItemID
    public let pid: Int32
    public let appName: String?
    public let title: String?
    public let frame: CGRect

    public init(id: ItemID, pid: Int32, appName: String?, title: String?, frame: CGRect) {
        self.id = id
        self.pid = pid
        self.appName = appName
        self.title = title
        self.frame = frame
    }

    public var bundleID: String { id.bundleID }
    /// Clock, battery, Wi‑Fi, Control Center, overflow: never hidden by Bar27.
    public var isSystem: Bool { bundleID == menuBarAgentBundleID }
}

/// Section of an app. macOS 27 hides per application, not per icon.
public enum Section: String, Codable, CaseIterable, Sendable {
    case visible
    case hidden
    case alwaysHidden
}

/// What the user asks to see.
public enum RevealState: Sendable, Equatable {
    /// Only the `visible` section is shown.
    case collapsed
    /// `visible` + `hidden` shown, `alwaysHidden` stays hidden.
    case revealed
    /// Everything is shown (no assertion).
    case revealedAll
}
