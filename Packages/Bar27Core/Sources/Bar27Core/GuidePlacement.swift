import CoreGraphics

/// Placement of the permission guide next to the System Settings window.
/// Cocoa coordinates (origin at bottom left), like `NSScreen.visibleFrame`.
public enum GuidePlacement: Equatable, Sendable {
    case left, right, inside

    /// Left side if there is enough room (the list is to the right of the sidebar: the arrow
    /// points at it), otherwise right side, otherwise at the bottom, inside the window. Vertically centered
    /// on the window, always clamped to the screen.
    public static func frame(panel size: CGSize, beside window: CGRect, in screen: CGRect, gap: CGFloat = 12) -> (CGRect, GuidePlacement) {
        let placement: GuidePlacement
        var origin: CGPoint
        if window.minX - gap - size.width >= screen.minX {
            placement = .left
            origin = CGPoint(x: window.minX - gap - size.width, y: window.midY - size.height / 2)
        } else if window.maxX + gap + size.width <= screen.maxX {
            placement = .right
            origin = CGPoint(x: window.maxX + gap, y: window.midY - size.height / 2)
        } else {
            placement = .inside
            origin = CGPoint(x: window.midX - size.width / 2, y: window.minY + gap)
        }
        origin.x = min(max(origin.x, screen.minX), screen.maxX - size.width)
        origin.y = min(max(origin.y, screen.minY), screen.maxY - size.height)
        return (CGRect(origin: origin, size: size), placement)
    }

    /// AX gives a frame with a top-left origin (main screen); Cocoa uses bottom-left.
    public static func cocoaRect(fromAX rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }
}
