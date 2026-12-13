import AppKit
import Bar27Core
import Observation
import SwiftUI

/// State of the settings window, shared with the menu (which opens a given tab).
@MainActor
@Observable
final class SettingsModel {
    enum Tab: String, Hashable {
        case apps, general, automation, about

        /// Tab named by a launch argument; the app list when absent or unknown.
        init(argument: String?) { self = argument.flatMap(Tab.init(rawValue:)) ?? .apps }
    }

    var tab: Tab = .apps
    /// First launch: explains the per-app model before the list.
    var showWelcome = false
    /// Permissions are granted in System Settings, outside the app: their state is polled.
    private(set) var accessibility = Permissions.accessibility
    private(set) var fullDiskAccess = Permissions.fullDiskAccess

    func refreshPermissions() {
        accessibility = Permissions.accessibility
        fullDiskAccess = Permissions.fullDiskAccess
    }
}

/// Bar27 window: apps and their section, general settings, about.
struct SettingsView: View {
    let controller: ConcealmentController
    let updater: Updater
    @Bindable var model: SettingsModel

    var body: some View {
        TabView(selection: $model.tab) {
            Tab("Apps", systemImage: "menubar.rectangle", value: SettingsModel.Tab.apps) {
                AppsPane(controller: controller, model: model)
            }
            Tab("General", systemImage: "gearshape", value: SettingsModel.Tab.general) {
                GeneralPane(controller: controller)
            }
            Tab("Automation", systemImage: "bolt", value: SettingsModel.Tab.automation) {
                AutomationPane(controller: controller)
            }
            Tab("About", systemImage: "info.circle", value: SettingsModel.Tab.about) {
                AboutPane(updater: updater)
            }
        }
        .frame(minWidth: 660, minHeight: 600)
        .task {
            while !Task.isCancelled {
                model.refreshPermissions()
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .sheet(isPresented: $model.showWelcome) {
            WelcomeView(model: model)
        }
    }
}

/// Orange banner for a missing permission, with the button that leads to it.
struct PermissionRow: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let button: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).bold()
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Button(button, action: action)
        }
    }
}

extension PermissionRow {
    static func accessibility() -> PermissionRow {
        PermissionRow(
            title: "Accessibility (required)",
            detail: "To read the menu bar icons and relay clicks.",
            button: "Allow…"
        ) {
            Permissions.requestAccessibility()
            Permissions.openSettings(.accessibility)
        }
    }

    @MainActor static func fullDiskAccess() -> PermissionRow {
        PermissionRow(
            title: "Full Disk Access (recommended)",
            detail: "To hide icons with macOS's native switch: the Bar27 icon and clicks on the clock, Wi‑Fi and battery stay normal. Without it, Bar27 uses the fallback method. Add Bar27 to the list (“+” or drag and drop); Bar27 switches automatically.",
            button: "Open System Settings"
        ) {
            PermissionGuide.shared.show(.fullDiskAccess) { Permissions.fullDiskAccess }
        }
    }
}
