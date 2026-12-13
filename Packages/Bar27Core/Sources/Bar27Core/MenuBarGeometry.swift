import CoreGraphics

/// Where the menu bar is, with one or several screens. AppKit coordinates (origin at the bottom left).
public enum MenuBarGeometry {
    public struct Screen: Sendable, Equatable {
        public let frame: CGRect
        /// Frame minus the menu bar and the Dock.
        public let visibleFrame: CGRect

        public init(frame: CGRect, visibleFrame: CGRect) {
            self.frame = frame
            self.visibleFrame = visibleFrame
        }

        /// 0 on a screen that shows no menu bar (secondary screen when displays share one Space,
        /// or a full-screen Space).
        public var menuBarHeight: CGFloat { max(0, frame.maxY - visibleFrame.maxY) }
    }

    /// `true` when `point` is in the menu bar of the screen it is on. Each screen is tested with its
    /// own bar: with "Displays have separate Spaces", every screen has one.
    public static func isInMenuBar(_ point: CGPoint, screens: [Screen]) -> Bool {
        // A pointer pushed against the top edge reports y == maxY, which `contains` excludes.
        let screen = screens.first { $0.frame.contains(point) }
            ?? screens.first { point.x >= $0.frame.minX && point.x < $0.frame.maxX && point.y == $0.frame.maxY }
        guard let screen, screen.menuBarHeight > 0 else { return false }
        return point.y >= screen.visibleFrame.maxY
    }
}
