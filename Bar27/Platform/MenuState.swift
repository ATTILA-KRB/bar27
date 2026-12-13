import AppKit

/// Hints for automatic re-hiding (CGWindowList still describes windows on 27).
enum MenuState {
    /// A menu (popUpMenu level) is on screen: do not re-hide under the user.
    static var isMenuOpen: Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
        return windows.contains { ($0[kCGWindowLayer as String] as? Int) == menuLevel }
    }

    /// Windows at menu level (diagnostics).
    static var menuLevelWindowOwners: [String] {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
        return windows.filter { ($0[kCGWindowLayer as String] as? Int) == menuLevel }.compactMap { $0[kCGWindowOwnerName as String] as? String }
    }

    static var isPointerInMenuBar: Bool {
        let point = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else { return false }
        return point.y >= screen.visibleFrame.maxY
    }
}
