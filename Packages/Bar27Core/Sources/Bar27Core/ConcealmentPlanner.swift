import CoreGraphics
import Foundation

/// Allowlist to pass to the "assessment mode" assertion: MenuBarAgent hides every app
/// not on it. `nil` means "no assertion" (nothing to hide).
public struct ConcealmentPlan: Equatable, Sendable {
    public let allowedBundleIDs: [String]
    public let concealedBundleIDs: [String]
}

public enum ConcealmentPlanner {
    /// - Parameters:
    ///   - runningBundleIDs: all running apps. Since the assertion is an
    ///     allowlist, an app launched afterwards would be hidden by mistake: replan
    ///     on every app launch (see `ConcealmentController`).
    ///   - selfBundleID: Bar27 always stays visible (otherwise it could not reveal anything).
    public static func plan(
        layout: Layout,
        state: RevealState,
        runningBundleIDs: Set<String>,
        selfBundleID: String
    ) -> ConcealmentPlan? {
        let concealedSections: Set<Section> = switch state {
        case .collapsed: [.hidden, .alwaysHidden]
        case .revealed: [.alwaysHidden]
        case .revealedAll: []
        }
        let candidates = runningBundleIDs.subtracting([selfBundleID, menuBarAgentBundleID])
        let concealed = candidates.filter { concealedSections.contains(layout.section(for: $0)) }
        guard !concealed.isEmpty else { return nil }
        let allowed = runningBundleIDs.subtracting(concealed).union([selfBundleID])
        return ConcealmentPlan(allowedBundleIDs: allowed.sorted(), concealedBundleIDs: concealed.sorted())
    }
}

/// System item (MenuBarAgent) as read via Accessibility: stable identifier
/// (`com.apple.menuextra.battery`…) and screen frame.
public struct SystemItem: Sendable, Equatable {
    public var identifier: String?
    public var frame: CGRect
    public init(identifier: String?, frame: CGRect) {
        self.identifier = identifier
        self.frame = frame
    }
}

/// Relays clicks to system items under assertion: MenuBarAgent then ignores mouse clicks
/// on the clock, battery, Wi‑Fi…
///
/// Two paths (measured on macOS 27.0.1, 2026-11-17):
/// - **AXPress** on the item: honored despite the assertion, nothing is lifted, the bar does not move.
///   Works for Wi‑Fi, battery, sound, Control Center; the clock ignores it (returns success without
///   opening anything), hence `pressIgnored`.
/// - **Lift + replay** (clock, unknown items): lifting the assertion re-shows what it hides
///   (Spotlight, "Now Playing"…) and shifts **and renumbers** the items. So the item is found
///   by identifier, never by rank or coordinates.
public enum ClickBridgeRule {
    /// Items for which AXPress opens nothing: go through the lift.
    public static let pressIgnored: Set<String> = ["com.apple.menuextra.clock"]

    public static func shouldBridge(click: CGPoint, systemItems: [SystemItem], assertionActive: Bool) -> Bool {
        assertionActive && target(click: click, systemItems: systemItems) != nil
    }

    /// System item under the click. Empty frames (item with no AX position) are ignored:
    /// an expanded `.zero` would contain the screen corner.
    public static func target(click: CGPoint, systemItems: [SystemItem]) -> SystemItem? {
        systemItems.first { !$0.frame.isEmpty && $0.frame.insetBy(dx: -1, dy: -1).contains(click) }
    }

    /// Is AXPress possible without lifting the assertion?
    public static func canPress(_ item: SystemItem) -> Bool {
        guard let id = item.identifier, !id.isEmpty else { return false }
        return !pressIgnored.contains(id)
    }

    /// Current frame of the targeted item, found by identifier (nil if it disappeared or has no identifier).
    public static func relocate(_ item: SystemItem, in items: [SystemItem]) -> CGRect? {
        guard let id = item.identifier, !id.isEmpty else { return nil }
        return items.first { $0.identifier == id && !$0.frame.isEmpty }?.frame
    }

    /// Replay point: same relative click position within the item's new frame.
    public static func replayPoint(click: CGPoint, from old: CGRect, to new: CGRect) -> CGPoint {
        guard !new.isEmpty, old != new else { return click }
        func ratio(_ v: CGFloat, _ min: CGFloat, _ length: CGFloat) -> CGFloat {
            length > 0 ? Swift.min(Swift.max((v - min) / length, 0.1), 0.9) : 0.5
        }
        return CGPoint(x: new.minX + ratio(click.x, old.minX, old.width) * new.width,
                       y: new.minY + ratio(click.y, old.minY, old.height) * new.height)
    }
}

/// Automatic re-hiding: wait until no menu is open.
public enum AutoRehideRule {
    public static func shouldRehide(state: RevealState, elapsed: TimeInterval, delay: TimeInterval, menuOpen: Bool, pointerInMenuBar: Bool) -> Bool {
        state == .revealed && delay > 0 && elapsed >= delay && !menuOpen && !pointerInMenuBar
    }
}
