import AppKit
import Bar27Core
import SwiftUI

/// "Apps" tab: permissions still missing, section of each app, what is hidden right now.
struct AppsPane: View {
    let controller: ConcealmentController
    let model: SettingsModel

    @State private var query = ""
    @State private var selection = Set<String>()
    @State private var sortOrder = [KeyPathComparator(\LayoutRow.name, comparator: .localizedStandard)]
    @State private var confirmReset = false

    private var allRows: [LayoutRow] {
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

    private var rows: [LayoutRow] {
        LayoutRows.filter(allRows, query: query).sorted(using: sortOrder)
    }

    /// In demo mode nothing is actually hidden: we show what the layout would hide.
    private var concealedIDs: [String] {
        controller.isDemo ? DemoMode.concealedBundleIDs(layout: controller.layout) : controller.concealed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            permissions
            Text("Choose which apps stay visible. “Hidden”: shown with a click on Bar27, by hovering an empty area of the menu bar, or with the keyboard shortcut. “Always hidden”: only with “Show All”.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if controller.configuration.profiles.count > 1 {
                Picker("Profile", selection: Binding(
                    get: { controller.configuration.activeProfileID },
                    set: { controller.activateProfile($0) }
                )) {
                    ForEach(controller.configuration.profiles) { Text($0.name).tag($0.id) }
                }
                .fixedSize()
            }
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Search apps", text: $query)
                    .textFieldStyle(.plain)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text("Clear search"))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7))
            table
                .frame(minHeight: 220)
                .overlay {
                    if rows.isEmpty, !query.isEmpty {
                        ContentUnavailableView.search(text: query)
                    }
                }
            bulkActions
            diagnostics
        }
        .padding()
        .task { await controller.refreshItems() }
        .confirmationDialog("Make everything visible again?", isPresented: $confirmReset) {
            Button("Make everything visible again", role: .destructive) { controller.resetLayout() }
        }
    }

    // MARK: Permissions

    @ViewBuilder private var permissions: some View {
        if !controller.isDemo, !model.accessibility || !model.fullDiskAccess {
            VStack(alignment: .leading, spacing: 8) {
                if !model.accessibility { PermissionRow.accessibility() }
                if !model.fullDiskAccess { PermissionRow.fullDiskAccess() }
            }
            .padding(10)
            .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    // MARK: Apps

    /// System items (Spotlight…) are not in the native switch; a third-party app
    /// only appears there after creating its icon.
    private static func unconcealableHint(_ bundleID: String) -> String {
        bundleID.hasPrefix("com.apple.")
            ? String(localized: "System item: turn on “Also hide Spotlight and system items” in General, or remove it in System Settings > Control Center")
            : String(localized: "Not tracked by macOS yet: will retry on the next change")
    }

    private static func sectionName(_ section: Bar27Core.Section) -> String {
        switch section {
        case .visible: String(localized: "Visible")
        case .hidden: String(localized: "Hidden")
        case .alwaysHidden: String(localized: "Always hidden")
        }
    }

    private var table: some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("App", value: \.name) { row in
                HStack(spacing: 8) {
                    Image(nsImage: AppInfo.icon(for: row.bundleID))
                        .resizable()
                        .frame(width: 20, height: 20)
                        .accessibilityHidden(true)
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
                .accessibilityElement(children: .combine)
            }
            TableColumn("Icons", value: \.itemCount) { row in
                Text(row.itemCount > 0 ? "\(row.itemCount)" : "–")
                    .accessibilityLabel(Text("\(row.itemCount) icons"))
            }
            .width(50)
            TableColumn("Section", value: \.sectionRank) { row in
                Picker("", selection: Binding(
                    get: { controller.layout.section(for: row.bundleID) },
                    set: { controller.assign([row.bundleID], to: $0) }
                )) {
                    ForEach(Bar27Core.Section.allCases, id: \.self) { Text(Self.sectionName($0)).tag($0) }
                }
                .labelsHidden()
                .accessibilityLabel(Text("Section for \(row.name)"))
            }
            .width(170)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if !ids.isEmpty {
                ForEach(Bar27Core.Section.allCases, id: \.self) { section in
                    Button(Self.sectionName(section)) { controller.assign(ids, to: section) }
                }
            }
        }
    }

    /// Shown when several rows are selected: files them all at once.
    @ViewBuilder private var bulkActions: some View {
        if selection.count > 1 {
            HStack {
                Text("\(selection.count) selected").foregroundStyle(.secondary)
                Spacer()
                Text("Move to:").foregroundStyle(.secondary)
                ForEach(Bar27Core.Section.allCases, id: \.self) { section in
                    Button(Self.sectionName(section)) { controller.assign(selection, to: section) }
                }
            }
            .font(.callout)
        }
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
