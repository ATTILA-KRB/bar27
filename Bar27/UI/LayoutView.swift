import AppKit
import Bar27Core
import SwiftUI

/// "Arrange the Bar…" window: permissions, per-app section, settings, diagnostics.
struct LayoutView: View {
    let controller: ConcealmentController

    @State private var accessibility = Permissions.accessibility
    @State private var fullDiskAccess = Permissions.fullDiskAccess
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var loginError: String?
    @State private var confirmReset = false

    private var rows: [LayoutRow] {
        if controller.isDemo {
            return LayoutRows.make(
                scanned: DemoMode.items.map { ($0.bundleID, $0.appName.map(AppInfo.demoName)) }, layout: controller.layout,
                running: Set(DemoMode.apps.map(\.bundleID)), selfBundleID: "", displayName: { _ in nil }
            )
        }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        return LayoutRows.make(
            scanned: (controller.lastScan?.items ?? []).map { ($0.bundleID, $0.appName) },
            layout: controller.layout,
            running: running,
            selfBundleID: Bundle.main.bundleIdentifier ?? "",
            displayName: AppInfo.name(for:)
        )
    }

    /// In demo mode nothing is actually hidden: we show what the layout would hide.
    private var concealedIDs: [String] {
        controller.isDemo ? DemoMode.concealedBundleIDs(layout: controller.layout) : controller.concealed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            permissions
            Text("Choose which apps stay visible. “Hidden”: shown with a click on Bar27, by hovering an empty area of the menu bar, or with ⌃⌥⌘B. “Always hidden”: only with “Show All”.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            table
                .frame(minHeight: 220)
            settings
            diagnostics
        }
        .padding()
        .frame(minWidth: 640, minHeight: 720)
        .task {
            await controller.refreshItems()
            // Permissions are granted in System Settings, outside the app: we track their state.
            while !Task.isCancelled {
                accessibility = Permissions.accessibility
                fullDiskAccess = Permissions.fullDiskAccess
                launchAtLogin = LoginItem.isEnabled
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .confirmationDialog("Make everything visible again?", isPresented: $confirmReset) {
            Button("Make everything visible again", role: .destructive) { controller.resetLayout() }
        }
    }

    // MARK: Permissions

    @ViewBuilder private var permissions: some View {
        if !controller.isDemo, !accessibility || !fullDiskAccess {
            VStack(alignment: .leading, spacing: 8) {
                if !accessibility {
                    permissionRow(
                        title: "Accessibility (required)",
                        detail: "To read the menu bar icons and relay clicks.",
                        action: ("Allow…", { Permissions.requestAccessibility(); Permissions.openSettings(.accessibility) })
                    )
                }
                if !fullDiskAccess {
                    permissionRow(
                        title: "Full Disk Access (recommended)",
                        detail: "To hide icons with macOS's native switch: the Bar27 icon and clicks on the clock, Wi‑Fi and battery stay normal. Without it, Bar27 uses the fallback method. Add Bar27 to the list (“+” or drag and drop); Bar27 switches automatically.",
                        action: ("Open System Settings", { PermissionGuide.shared.show(.fullDiskAccess) { Permissions.fullDiskAccess } })
                    )
                }
            }
            .padding(10)
            .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func permissionRow(title: LocalizedStringKey, detail: LocalizedStringKey, action: (LocalizedStringKey, () -> Void)) -> some View {
        HStack(alignment: .top) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).bold()
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(action.0, action: action.1)
        }
    }

    // MARK: Apps

    /// System items (Spotlight…) are not in the native switch; a third-party app
    /// only appears there after creating its icon.
    private static func unconcealableHint(_ bundleID: String) -> String {
        bundleID.hasPrefix("com.apple.")
            ? String(localized: "System item: turn on “Also hide Spotlight…” below, or remove it in System Settings > Control Center")
            : String(localized: "Not tracked by macOS yet: will retry on the next change")
    }

    private var table: some View {
        Table(rows) {
            TableColumn("App") { row in
                HStack(spacing: 8) {
                    Image(nsImage: AppInfo.icon(for: row.bundleID))
                        .resizable()
                        .frame(width: 20, height: 20)
                    VStack(alignment: .leading) {
                        Text(row.name)
                        Text(row.isRunning ? row.bundleID : String(localized: "\(row.bundleID) · not running"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if controller.unconcealable.contains(row.bundleID) {
                            Label(Self.unconcealableHint(row.bundleID), systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }
                .opacity(row.isRunning ? 1 : 0.6)
            }
            TableColumn("Icons") { row in Text(row.itemCount > 0 ? "\(row.itemCount)" : "–") }.width(50)
            TableColumn("Section") { row in
                Picker("", selection: Binding(
                    get: { controller.layout.section(for: row.bundleID) },
                    set: { controller.assign(row.bundleID, to: $0) }
                )) {
                    Text("Visible").tag(Section.visible)
                    Text("Hidden").tag(Section.hidden)
                    Text("Always hidden").tag(Section.alwaysHidden)
                }
                .labelsHidden()
            }.width(170)
        }
    }

    // MARK: Settings

    private var settings: some View {
        @Bindable var controller = controller
        return Form {
            Toggle("Show when hovering an empty area of the menu bar", isOn: $controller.revealOnHover)
            Picker("Hide again after", selection: $controller.autoRehideDelay) {
                Text("Never").tag(0.0)
                Text("5 s").tag(5.0)
                Text("10 s").tag(10.0)
                Text("30 s").tag(30.0)
            }
            Picker("Hiding method", selection: $controller.preferredBackend) {
                Text("Automatic").tag(HidingBackend?.none)
                Text("Native switch (Full Disk Access)").tag(HidingBackend?.some(.native))
                Text("Fallback method").tag(HidingBackend?.some(.assessment))
            }
            if controller.backend == .native || DemoMode.snapshot {
                Toggle(isOn: $controller.concealSystemItems) {
                    Text("Also hide Spotlight and system items")
                    Text("Out of reach of the native switch: the fallback method is used for these only, and clicks on the clock, Wi‑Fi and battery are relayed.")
                }
            }
            Toggle("Open at Login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, enabled in
                    guard enabled != LoginItem.isEnabled else { return }
                    do { try LoginItem.set(enabled); loginError = nil } catch { loginError = error.localizedDescription; launchAtLogin = LoginItem.isEnabled }
                }
            if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
            LabeledContent("Shortcut", value: "⌃⌥⌘B")
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        // Ideal form height: the app list takes all the rest.
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Diagnostics

    private func scanSummary(_ scan: ItemProvider.Scan) -> String {
        let icons = String(localized: "\(scan.items.count) icons")
        var line = String(localized: "\(icons) · read in \(Int(scan.duration * 1000)) ms")
        if !scan.unresponsive.isEmpty { line += String(localized: " · slow: \(scan.unresponsive.joined(separator: ", "))") }
        return line
    }

    private var diagnostics: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                if controller.isDemo, DemoMode.snapshot {
                    Text("\(DemoMode.items.count) icons")
                } else if controller.isDemo {
                    Text("\(String(localized: "\(DemoMode.items.count) icons")) · demo mode (fictitious data)")
                } else if let scan = controller.lastScan {
                    Text(verbatim: scanSummary(scan))
                }
                Text("Method: \(controller.backend == .native || DemoMode.snapshot ? String(localized: "native switch") : String(localized: "fallback method (system clicks relayed: \(controller.bridgedClicks))"))")
                Text("Hidden: \(concealedIDs.isEmpty ? String(localized: "none") : concealedIDs.map(AppInfo.displayName(for:)).joined(separator: ", "))")
                if !controller.unconcealable.isEmpty {
                    Text("Still visible (out of reach of the native switch): \(controller.unconcealable.map(AppInfo.displayName(for:)).joined(separator: ", "))")
                        .foregroundStyle(.orange)
                }
                if let error = controller.lastError { Text(error).foregroundStyle(.red) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            Spacer()
            Button("Make everything visible again") { confirmReset = true }
                .disabled(controller.layout.sections.isEmpty)
            Button("Refresh") { Task { await controller.refreshItems() } }
        }
    }
}

/// Name and icon of an app, even if not running.
enum AppInfo {
    private static func url(for bundleID: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    static func name(for bundleID: String) -> String? {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first, let name = app.localizedName { return name }
        guard let url = url(for: bundleID) else { return nil }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    static func displayName(for bundleID: String) -> String { DemoMode.name(for: bundleID).map(demoName) ?? name(for: bundleID) ?? bundleID }

    /// Fake names for demo mode: the catalog key is the English name.
    static func demoName(_ name: String) -> String { String(localized: String.LocalizationValue(name)) }

    @MainActor static func icon(for bundleID: String) -> NSImage {
        if let symbol = DemoMode.symbol(for: bundleID), let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) { return image }
        if let url = url(for: bundleID) { return NSWorkspace.shared.icon(forFile: url.path) }
        return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
    }
}
