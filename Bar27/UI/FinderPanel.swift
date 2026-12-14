import AppKit
import Bar27Core
import OSLog
import SwiftUI

/// Floating panel that lists the hidden apps: type to filter, Return to bring one back.
///
/// macOS 27 does not draw the icons of an app that is turned off, so there is nothing to show in a
/// second bar: the panel lists the apps instead, and shows the chosen one in the real menu bar.
@MainActor
final class FinderPanel {
    private let controller: ConcealmentController
    private var panel: KeyPanel?
    private let model = FinderModel()
    private var pressTask: Task<Void, Never>?
    private let logger = Logger(category: "Finder")

    init(controller: ConcealmentController) {
        self.controller = controller
    }

    func toggle() {
        if let panel, panel.isVisible { close() } else { show() }
    }

    private func show() {
        pressTask?.cancel()
        model.reset()
        let panel = panel ?? makePanel()
        self.panel = panel
        // Under the menu bar of the screen the pointer is on.
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let size = panel.frame.size
            panel.setFrameOrigin(CGPoint(x: visible.midX - size.width / 2, y: visible.maxY - size.height - 8))
        }
        // A non-activating panel takes the keyboard without bringing Bar27 to the front.
        panel.makeKeyAndOrderFront(nil)
        logger.info("Panel shown (key: \(panel.isKeyWindow, privacy: .public))")
    }

    private func close() {
        panel?.orderOut(nil)
    }

    private func makePanel() -> KeyPanel {
        let root = FinderView(controller: controller, model: model) { [weak self] bundleID in
            self?.close()
            if let bundleID { self?.choose(bundleID) }
        }
        let panel = KeyPanel(
            contentRect: CGRect(x: 0, y: 0, width: 420, height: 340),
            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentViewController = NSHostingController(rootView: root)
        panel.setContentSize(CGSize(width: 420, height: 340))
        // Clicking elsewhere dismisses it, like Spotlight.
        panel.onResignKey = { [weak self] in self?.close() }
        return panel
    }

    private func choose(_ bundleID: String) {
        controller.peek(bundleID)
        guard !controller.isDemo else { return }
        // The icon comes back a moment after the switch: try to open its menu, give up quietly.
        // One attempt at a time: two loops pressing the same icon would open then close its menu.
        pressTask?.cancel()
        pressTask = Task {
            for _ in 0..<8 {
                try? await Task.sleep(for: .milliseconds(250))
                if Task.isCancelled { return }
                if await ItemProvider.pressFirstItem(of: bundleID) { return }
            }
        }
    }
}

/// A borderless-looking panel still has to take the keyboard for the search field.
final class KeyPanel: NSPanel {
    var onResignKey: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }
    override func cancelOperation(_ sender: Any?) { onResignKey?() }
}

@MainActor
@Observable
final class FinderModel {
    var query = ""
    var selection: String?
    /// Bumped each time the panel opens, to put the focus back in the field.
    var generation = 0

    func reset() {
        query = ""
        selection = nil
        generation += 1
    }
}

private struct FinderView: View {
    let controller: ConcealmentController
    @Bindable var model: FinderModel
    /// `nil`: dismissed without a choice.
    let onDone: (String?) -> Void
    @FocusState private var focused: Bool

    private var rows: [LayoutRow] {
        let hidden: [String]
        let running: Set<String>
        if controller.isDemo {
            hidden = DemoMode.concealedBundleIDs(layout: controller.layout)
            running = Set(DemoMode.apps.map(\.bundleID))
        } else {
            hidden = controller.peekCandidates
            running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        }
        // An app that is not running has no icon to bring back.
        let all = hidden.filter(running.contains).map {
            LayoutRow(bundleID: $0, name: AppInfo.displayName(for: $0), itemCount: 0, isRunning: true, section: controller.layout.section(for: $0))
        }
        return LayoutRows.filter(all, query: model.query).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        let rows = rows
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Find a hidden app", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focused)
                    .onSubmit { onDone(model.selection ?? rows.first?.bundleID) }
                    .onKeyPress(.downArrow) { move(1, in: rows) }
                    .onKeyPress(.upArrow) { move(-1, in: rows) }
                    .onKeyPress(.escape) { onDone(nil); return .handled }
            }
            .padding(12)
            Divider()
            if rows.isEmpty {
                Group {
                    if model.query.isEmpty {
                        ContentUnavailableView("No hidden app is running", systemImage: "eye")
                    } else {
                        ContentUnavailableView("No match", systemImage: "magnifyingglass")
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                List(rows, selection: $model.selection) { row in
                    HStack(spacing: 8) {
                        Image(nsImage: AppInfo.icon(for: row.bundleID)).resizable().frame(width: 22, height: 22).accessibilityHidden(true)
                        Text(row.name)
                        Spacer()
                        if row.section == .alwaysHidden {
                            Text("Always hidden").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { onDone(row.bundleID) }
                    .tag(row.bundleID)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            Divider()
            Text("Return shows the app in the menu bar and opens its menu · Esc closes")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.vertical, 6)
        }
        .frame(width: 420, height: 340)
        .background(.regularMaterial)
        .onChange(of: model.generation, initial: true) {
            focused = true
            model.selection = self.rows.first?.bundleID
        }
        .onChange(of: model.query) { model.selection = self.rows.first?.bundleID }
    }

    private func move(_ offset: Int, in rows: [LayoutRow]) -> KeyPress.Result {
        guard !rows.isEmpty else { return .handled }
        let current = rows.firstIndex { $0.bundleID == model.selection } ?? (offset > 0 ? -1 : rows.count)
        model.selection = rows[min(max(current + offset, 0), rows.count - 1)].bundleID
        return .handled
    }
}
