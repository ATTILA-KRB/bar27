import AppKit
import ApplicationServices
import Bar27Core
import OSLog

/// Reads the menu bar items via Accessibility (macOS 27).
///
/// Each process publishes its items under `AXExtrasMenuBar`; MenuBarAgent publishes the system
/// items. AX calls block: they run outside the Swift pool, in parallel, with a short
/// per-process timeout (a frozen app must not hold up the whole sweep).
/// Phase 0 measurement: 1.9 s sequentially over 129 apps.
enum ItemProvider {
    struct Scan: Sendable {
        let items: [MenuBarItem]
        let duration: TimeInterval
        let unresponsive: [String]
    }

    private static let logger = Logger(category: "ItemProvider")
    private static let queue = DispatchQueue(label: "com.attila-krb.Bar27.ItemProvider", qos: .userInitiated)
    private static let messagingTimeout: Float = 0.25

    static func scan() async -> Scan {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: scanSync()) }
        }
    }

    static func scanSync() -> Scan {
        let start = Date()
        let selfPID = ProcessInfo.processInfo.processIdentifier
        // Our own process is excluded: querying it from another thread would wait on the main thread.
        let apps = NSWorkspace.shared.runningApplications.filter { $0.processIdentifier != selfPID && $0.bundleIdentifier != nil }
        let collector = Collector()
        DispatchQueue.concurrentPerform(iterations: apps.count) { i in
            let app = apps[i]
            let t = Date()
            let found = items(of: app)
            collector.add(found ?? [], slow: Date().timeIntervalSince(t) > Double(messagingTimeout) ? app.bundleIdentifier : nil)
        }

        let (collected, unresponsive) = collector.result
        let items = collected.sorted { $0.frame.minX < $1.frame.minX }
        let duration = Date().timeIntervalSince(start)
        logger.debug("Scan: \(items.count) items, \(apps.count) apps, \(Int(duration * 1000)) ms")
        return Scan(items: items, duration: duration, unresponsive: unresponsive)
    }

    /// System items (a single process, ~a few ms): stable identifier + frame. Used for click
    /// relay. The rank is NOT stable (lifting the assertion inserts "Now Playing",
    /// Spotlight…): an item is identified by `AXIdentifier`, read on the AXMenuBarItem child.
    static func systemItems() -> [SystemItem] {
        systemElements().map { SystemItem(identifier: $0.identifier, frame: $0.frame) }
    }

    /// AXPress on the system item `identifier`. Honored by MenuBarAgent even under assertion
    /// (unlike mouse clicks); `false` if the item is not found or refuses the action.
    static func pressSystemItem(_ identifier: String) -> Bool {
        guard let target = systemElements().first(where: { $0.identifier == identifier }) else { return false }
        return AXUIElementPerformAction(target.element, kAXPressAction as CFString) == .success
    }

    /// AXPress on the first icon of an app, to open its menu once it is back in the menu bar.
    /// `false` if the app has no icon yet (not redrawn, not running) or refuses the action.
    static func pressFirstItem(of bundleID: String) async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async {
                let pressed = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).contains { app in
                    let element = AXUIElementCreateApplication(app.processIdentifier)
                    AXUIElementSetMessagingTimeout(element, messagingTimeout)
                    guard let bar: AXUIElement = attribute(element, "AXExtrasMenuBar"),
                          let first = (attribute(bar, kAXChildrenAttribute) as [AXUIElement]?)?.first,
                          let frame = frame(of: first), !frame.isEmpty
                    else { return false }
                    return AXUIElementPerformAction(first, kAXPressAction as CFString) == .success
                }
                continuation.resume(returning: pressed)
            }
        }
    }

    private static func systemElements() -> [(identifier: String?, frame: CGRect, element: AXUIElement)] {
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: menuBarAgentBundleID).first else { return [] }
        let element = AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        guard let bar: AXUIElement = attribute(element, "AXExtrasMenuBar"),
              let children: [AXUIElement] = attribute(bar, kAXChildrenAttribute)
        else { return [] }
        return children.map { host in
            // Each item is a hosting view (AXHostingView) whose AXMenuBarItem child carries
            // the identifier and the AXPress action.
            let inner = (attribute(host, kAXChildrenAttribute) as [AXUIElement]?)?.first
            let identifier: String? = inner.flatMap { attribute($0, kAXIdentifierAttribute) }
            return (identifier, frame(of: host) ?? .zero, inner ?? host)
        }
    }

    private final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [MenuBarItem] = []
        private var slow: [String] = []

        func add(_ found: [MenuBarItem], slow bundleID: String?) {
            lock.withLock {
                items += found
                if let bundleID { slow.append(bundleID) }
            }
        }

        var result: ([MenuBarItem], [String]) { lock.withLock { (items, slow.sorted()) } }
    }

    private static func items(of app: NSRunningApplication) -> [MenuBarItem]? {
        guard let bundleID = app.bundleIdentifier else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        guard let bar: AXUIElement = attribute(element, "AXExtrasMenuBar"),
              let children: [AXUIElement] = attribute(bar, kAXChildrenAttribute)
        else { return nil }
        return children.enumerated().map { index, child in
            let title: String? = attribute(child, kAXTitleAttribute) ?? attribute(child, kAXDescriptionAttribute)
            return MenuBarItem(
                id: ItemID(bundleID: bundleID, index: index),
                pid: app.processIdentifier,
                appName: app.localizedName,
                title: title.flatMap { $0.isEmpty ? nil : $0 },
                frame: frame(of: child) ?? .zero
            )
        }
    }

    private static func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let position: AXValue = attribute(element, kAXPositionAttribute),
              let size: AXValue = attribute(element, kAXSizeAttribute)
        else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        AXValueGetValue(position, .cgPoint, &origin)
        AXValueGetValue(size, .cgSize, &extent)
        return CGRect(origin: origin, size: extent)
    }
}
