import AppKit
import Bar27Core
import SwiftUI

/// Profiles (named layouts) and triggers (show an app while a condition holds).
struct AutomationPane: View {
    let controller: ConcealmentController

    @State private var newProfileName = ""
    @State private var profileToRemove: Profile?
    /// Without it the first name field takes the focus, and shows selected, when the tab opens.
    @FocusState private var focusedProfile: UUID?

    /// Apps a trigger can show or watch: the ones filed in the layout, then everything running
    /// that has a regular bundle. Sorted by name.
    private var apps: [(id: String, name: String)] {
        var ids = Set(controller.configuration.profiles.flatMap(\.layout.sections.keys))
        ids.formUnion(controller.triggers.flatMap { [$0.bundleID, $0.watchedBundleID ?? ""] })
        if controller.isDemo {
            ids.formUnion(DemoMode.apps.map(\.bundleID))
        } else {
            ids.formUnion((controller.lastScan?.items ?? []).map(\.bundleID))
            ids.formUnion(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier))
        }
        ids.subtract(["", menuBarAgentBundleID, Bundle.main.bundleIdentifier ?? ""])
        return ids.map { (id: $0, name: AppInfo.displayName(for: $0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        Form {
            profiles
            triggers
        }
        .formStyle(.grouped)
        .onAppear { DispatchQueue.main.async { focusedProfile = nil } }
        .confirmationDialog(
            "Delete the profile “\(profileToRemove?.name ?? "")”?",
            isPresented: Binding(get: { profileToRemove != nil }, set: { if !$0 { profileToRemove = nil } })
        ) {
            Button("Delete", role: .destructive) {
                if let profileToRemove { controller.removeProfile(profileToRemove.id) }
                profileToRemove = nil
            }
        }
    }

    // MARK: Profiles

    private static func activationName(_ activation: Profile.Activation) -> String {
        switch activation {
        case .manual: String(localized: "Manually")
        case .externalDisplay: String(localized: "With an external display")
        case .builtInOnly: String(localized: "On the built-in display only")
        }
    }

    private var profiles: some View {
        Section {
            ForEach(controller.configuration.profiles) { profile in
                let active = profile.id == controller.configuration.activeProfileID
                HStack {
                    Button {
                        controller.activateProfile(profile.id)
                    } label: {
                        Image(systemName: active ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(active ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(active ? Text("\(profile.name), active profile") : Text("Activate \(profile.name)"))
                    TextField("Name", text: Binding(
                        get: { profile.name },
                        set: { name in controller.updateProfile(profile.id) { $0.name = name } }
                    ))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .focused($focusedProfile, equals: profile.id)
                    Spacer()
                    Picker("Activate", selection: Binding(
                        get: { profile.activation },
                        set: { activation in controller.updateProfile(profile.id) { $0.activation = activation } }
                    )) {
                        ForEach(Profile.Activation.allCases, id: \.self) { Text(Self.activationName($0)).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .accessibilityLabel(Text("Activation of \(profile.name)"))
                    Button(role: .destructive) { profileToRemove = profile } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                        .disabled(controller.configuration.profiles.count < 2)
                        .accessibilityLabel(Text("Delete \(profile.name)"))
                }
            }
            HStack {
                TextField("New profile", text: $newProfileName, prompt: Text("New profile name"))
                    .labelsHidden()
                    .onSubmit(addProfile)
                Button("Add", action: addProfile)
                    .disabled(newProfileName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: {
            Text("Profiles")
        } footer: {
            Text("A profile is a layout of its own: the sections chosen in the Apps tab belong to the active profile. A new profile starts as a copy of the active one. Bar27 can switch by itself when a display is connected or removed.")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func addProfile() {
        let name = newProfileName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        controller.addProfile(named: name)
        newProfileName = ""
    }

    // MARK: Triggers

    private static func kindName(_ kind: Trigger.Kind) -> String {
        switch kind {
        case .onBattery: String(localized: "on battery power")
        case .batteryBelow: String(localized: "the battery is below")
        case .pluggedIn: String(localized: "plugged in")
        case .externalDisplay: String(localized: "an external display is connected")
        case .appRunning: String(localized: "this app is running:")
        }
    }

    private func binding(_ trigger: Trigger) -> Binding<Trigger> {
        Binding(
            get: { controller.triggers.first { $0.id == trigger.id } ?? trigger },
            set: { new in controller.triggers = controller.triggers.map { $0.id == new.id ? new : $0 } }
        )
    }

    private func appPicker(_ title: Text, selection: Binding<String>, apps: [(id: String, name: String)]) -> some View {
        Picker(selection: selection) {
            Text("Choose an app").tag("")
            ForEach(apps, id: \.id) { Text($0.name).tag($0.id) }
        } label: {
            title
        }
        .labelsHidden()
        .fixedSize()
        .accessibilityLabel(title)
    }

    private var triggers: some View {
        let apps = apps
        return Section {
            ForEach(controller.triggers) { trigger in
                let trigger = binding(trigger)
                // Two lines: the whole sentence does not fit the width of the window.
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Toggle("Enabled", isOn: trigger.isEnabled).labelsHidden().toggleStyle(.switch).controlSize(.mini)
                        Text("Show")
                        appPicker(Text("App to show"), selection: trigger.bundleID, apps: apps)
                        Spacer()
                        Button(role: .destructive) {
                            controller.triggers.removeAll { $0.id == trigger.wrappedValue.id }
                        } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(Text("Delete this trigger"))
                    }
                    HStack {
                        Text("when")
                        Picker("Condition", selection: trigger.kind) {
                            ForEach(Trigger.Kind.allCases, id: \.self) { Text(Self.kindName($0)).tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                        if trigger.wrappedValue.kind == .batteryBelow {
                            // A menu, not a stepper: in a grouped form a stepper takes the whole row.
                            Picker("Battery level", selection: trigger.threshold) {
                                ForEach(Array(stride(from: 5, through: 95, by: 5)), id: \.self) {
                                    Text($0, format: .percent).tag($0)
                                }
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                        if trigger.wrappedValue.kind == .appRunning {
                            appPicker(Text("App to watch"), selection: Binding(
                                get: { trigger.wrappedValue.watchedBundleID ?? "" },
                                set: { trigger.wrappedValue.watchedBundleID = $0.isEmpty ? nil : $0 }
                            ), apps: apps)
                        }
                    }
                }
            }
            Button("Add a Trigger") {
                controller.triggers.append(Trigger(bundleID: "", kind: .onBattery))
            }
        } header: {
            Text("Triggers")
        } footer: {
            Text("A trigger shows an app for as long as its condition holds, whatever its section, then lets it hide again.")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
