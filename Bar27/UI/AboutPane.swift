import SwiftUI

/// Version, updates and links to the project.
struct AboutPane: View {
    @Bindable var updater: Updater

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: "Bar27").font(.title2).bold()
                        Text("Version \(AppInfo.version) (\(AppInfo.build))").foregroundStyle(.secondary).textSelection(.enabled)
                        Text("A menu bar manager for macOS 27. Free software under the GPLv3.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 4)
            }
            Section("Updates") {
                Toggle("Check for updates automatically", isOn: $updater.automaticallyChecks)
                    .disabled(!updater.isEnabled)
                LabeledContent {
                    Button("Check for Updates…") { updater.checkForUpdates() }
                        .disabled(!updater.isEnabled)
                } label: {
                    if let date = updater.lastCheck {
                        Text("Last checked: \(date.formatted(date: .abbreviated, time: .shortened))")
                    } else {
                        Text("Never checked")
                    }
                }
                Text("No telemetry. The update check is the only network request Bar27 makes; it goes to GitHub.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Project") {
                Link("Source code on GitHub", destination: Links.repository)
                Link("Release notes", destination: Links.releases)
                Link("Report a problem", destination: Links.newIssue)
                Link("License (GPLv3)", destination: Links.license)
            }
        }
        .formStyle(.grouped)
    }
}
