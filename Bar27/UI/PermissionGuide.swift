import AppKit
import ApplicationServices
import Bar27Core
import OSLog
import SwiftUI

/// Permission guide: opens the System Settings pane and docks next to its window
/// a panel with the Bar27 icon to drag into the list. Useful for "Full Disk Access",
/// which has no request API or prompt: the app must be added by hand.
/// It doesn't touch permissions: it tracks their state and closes once access is granted.
@MainActor
final class PermissionGuide {
    static let shared = PermissionGuide()

    private static let logger = Logger(category: "PermissionGuide")
    private static let settingsBundleID = "com.apple.systempreferences"
    /// Delay for System Settings to open; beyond it, fall back to Finder.
    private static let launchTimeout: TimeInterval = 5

    private let model = GuideModel()
    private var panel: NSPanel?
    private var timer: Timer?
    private var isGranted: @MainActor () -> Bool = { false }
    private var startedAt = Date()
    private var sawSettingsWindow = false
    private var grantedAt: Date?

    func show(_ pane: Permissions.Pane, isGranted: @escaping @MainActor () -> Bool) {
        Permissions.openSettings(pane)
        // Without Accessibility, the System Settings window is unreadable: keep the old fallback.
        guard Permissions.accessibility else {
            Permissions.revealAppInFinder()
            return
        }
        self.isGranted = isGranted
        startedAt = Date()
        sawSettingsWindow = false
        grantedAt = nil
        model.granted = false
        if panel == nil { panel = makePanel() }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            MainActor.assumeIsolated { PermissionGuide.shared.tick() }
        }
        tick()
    }

    func close() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
    }

    private func tick() {
        guard let panel else { return }
        if grantedAt == nil, isGranted() {
            grantedAt = Date()
            model.granted = true
            Self.logger.notice("Access granted, closing the guide")
        }
        if let grantedAt, Date().timeIntervalSince(grantedAt) > 1.5 { return close() }

        guard let axFrame = Self.settingsWindowFrame() else {
            if sawSettingsWindow {
                close() // System Settings closed by the user.
            } else if Date().timeIntervalSince(startedAt) > Self.launchTimeout {
                Self.logger.error("System Settings window not found, falling back to the Finder")
                Permissions.revealAppInFinder()
                close()
            }
            return
        }
        sawSettingsWindow = true

        // The panel floats above everything: hide it when the user switches to another app.
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard front == Self.settingsBundleID || front == Bundle.main.bundleIdentifier || grantedAt != nil else {
            panel.orderOut(nil)
            return
        }

        guard let primary = NSScreen.screens.first else { return }
        let window = GuidePlacement.cocoaRect(fromAX: axFrame, primaryScreenHeight: primary.frame.height)
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: window.midX, y: window.midY)) } ?? primary
        let size = panel.contentView?.fittingSize ?? CGSize(width: 260, height: 220)
        let (frame, placement) = GuidePlacement.frame(panel: size, beside: window, in: screen.visibleFrame)
        if model.placement != placement { model.placement = placement }
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        // System Settings may open on another space: `.moveToActiveSpace` brings the panel back when shown.
        if !panel.isVisible || !panel.isOnActiveSpace { panel.orderFrontRegardless() }
    }

    /// AX frame (top-left origin) of the main System Settings window.
    private static func settingsWindowFrame() -> CGRect? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: settingsBundleID).first else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.2)
        var value: CFTypeRef?
        var window: AXUIElement?
        if AXUIElementCopyAttributeValue(element, kAXMainWindowAttribute as CFString, &value) == .success, let value {
            window = (value as! AXUIElement)
        } else if AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success {
            window = (value as? [AXUIElement])?.first
        }
        guard let window else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &raw) == .success, let raw,
              AXValueGetValue(raw as! AXValue, .cgPoint, &position) else { return nil }
        var rawSize: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &rawSize) == .success, let rawSize,
              AXValueGetValue(rawSize as! AXValue, .cgSize, &size), size.width > 0 else { return nil }
        return CGRect(origin: position, size: size)
    }

    private func makePanel() -> NSPanel {
        let panel = GuidePanel(
            contentRect: CGRect(x: 0, y: 0, width: 260, height: 220),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: true
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: GuideView(model: model, onClose: { PermissionGuide.shared.close() }))
        return panel
    }
}

/// Borderless panel that can become key (Close button) without activating Bar27.
private final class GuidePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor @Observable
private final class GuideModel {
    var granted = false
    var placement: GuidePlacement = .left
}

private struct GuideView: View {
    let model: GuideModel
    let onClose: () -> Void

    private var arrow: String {
        switch model.placement {
        case .left: "arrow.right"
        case .right: "arrow.left"
        case .inside: "arrow.up"
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("Close"))
            }
            if model.granted {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 44)).foregroundStyle(.green)
                Text("Access granted").font(.headline)
            } else {
                Text("Drag Bar27 into the list").font(.headline)
                HStack(spacing: 14) {
                    AppDragSource().frame(width: 64, height: 64)
                    Image(systemName: arrow).font(.title).foregroundStyle(.tint)
                }
                Text("Or click “+” below the list and choose Bar27. Confirm if macOS asks; Bar27 switches over on its own.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(width: 260)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Draggable Bar27 icon: drops the bundle URL, like a drag from Finder.
private struct AppDragSource: NSViewRepresentable {
    func makeNSView(context: Context) -> AppDragSourceView { AppDragSourceView() }
    func updateNSView(_ view: AppDragSourceView, context: Context) {}
}

final class AppDragSourceView: NSImageView, NSDraggingSource {
    private let appURL = Bundle.main.bundleURL

    init() {
        super.init(frame: .zero)
        let icon = NSApp.applicationIconImage.copy() as? NSImage ?? NSImage()
        icon.size = CGSize(width: 64, height: 64)
        image = icon
        imageScaling = .scaleProportionallyUpOrDown
        isEditable = false
        setAccessibilityLabel(String(localized: "Drag Bar27 into the list"))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: 64, height: 64) }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func mouseDown(with event: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: appURL as NSURL)
        item.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .link, .generic] : []
    }
}
