import AppKit
import Bar27Core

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

    /// Pointer in the menu bar of the screen it is on (each screen has its own bar when displays
    /// have separate Spaces).
    static var isPointerInMenuBar: Bool {
        let screens = NSScreen.screens.map { MenuBarGeometry.Screen(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        return MenuBarGeometry.isInMenuBar(NSEvent.mouseLocation, screens: screens)
    }
}
