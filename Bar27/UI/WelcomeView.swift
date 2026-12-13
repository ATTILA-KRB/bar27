import SwiftUI

/// First-launch sheet: macOS 27 hides per app, which is not what users of older tools expect.
struct WelcomeView: View {
    let model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Welcome to Bar27").font(.title2).bold()
                    Text("What to know before you start.").foregroundStyle(.secondary)
                }
            }
            WelcomeRow(
                symbol: "square.grid.2x2",
                title: "macOS 27 hides icons per app",
                detail: "Bar27 does not move icons one by one. For each app, you choose whether its icons stay in the menu bar."
            )
            WelcomeRow(
                symbol: "eye.slash",
                title: "Three sections",
                detail: "**Visible** stays in the menu bar. **Hidden** comes back with a click on the Bar27 icon, a hover over an empty area of the menu bar, or the keyboard shortcut. **Always hidden** only comes back with **Show All**."
            )
            WelcomeRow(
                symbol: "lock.shield",
                title: "Two permissions",
                detail: "Accessibility is required to read the menu bar. Full Disk Access is recommended: Bar27 then uses macOS's own switch, which is cleaner."
            )
            if !model.accessibility || !model.fullDiskAccess {
                VStack(alignment: .leading, spacing: 8) {
                    if !model.accessibility { PermissionRow.accessibility() }
                    if !model.fullDiskAccess { PermissionRow.fullDiskAccess() }
                }
                .padding(10)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }
            HStack {
                Spacer()
                Button("Get Started") { model.showWelcome = false }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520)
    }
}

private struct WelcomeRow: View {
    let symbol: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.tint).frame(width: 32).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
