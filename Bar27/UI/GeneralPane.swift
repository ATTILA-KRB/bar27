import Bar27Core
import KeyboardShortcuts
import SwiftUI

/// How icons are revealed and hidden, and how Bar27 starts.
struct GeneralPane: View {
    @Bindable var controller: ConcealmentController

    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var loginError: String?
    @State private var customDelay = false

    /// Delays offered in the menu (s); any other value goes through "Custom…".
    private static let presets: [Double] = [3, 5, 10, 15, 30, 60]
    private static let customTag = -1.0

    private var delaySelection: Binding<Double> {
        Binding(
            get: { customDelay ? Self.customTag : controller.autoRehideDelay },
            set: { value in
                if value == Self.customTag {
                    customDelay = true
                    if controller.autoRehideDelay == 0 { controller.autoRehideDelay = 10 }
                } else {
                    customDelay = false
                    controller.autoRehideDelay = value
                }
            }
        )
    }

    var body: some View {
        Form {
            Section("Reveal") {
                Toggle("Show when hovering an empty area of the menu bar", isOn: $controller.revealOnHover)
                KeyboardShortcuts.Recorder("Shortcut", name: .toggle)
                KeyboardShortcuts.Recorder("Find a hidden app", name: .find)
                Picker("Hide again after", selection: delaySelection) {
                    Text("Never").tag(0.0)
                    ForEach(Self.presets, id: \.self) { Text("\(Int($0)) s").tag($0) }
                    Text("Custom…").tag(Self.customTag)
                }
                if customDelay {
                    Stepper(value: $controller.autoRehideDelay, in: 1...600, step: 1) {
                        LabeledContent("Delay") { Text("\(Int(controller.autoRehideDelay)) s") }
                    }
                }
            }
            Section("Hiding") {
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
            }
            Section("Startup") {
                Toggle("Open at Login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        guard enabled != LoginItem.isEnabled else { return }
                        do { try LoginItem.set(enabled); loginError = nil } catch { loginError = error.localizedDescription; launchAtLogin = LoginItem.isEnabled }
                    }
                if LoginItem.needsApproval {
                    Text("Allow Bar27 in System Settings > General > Login Items & Extensions so it opens at login.")
                        .font(.caption).foregroundStyle(.orange)
                }
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            launchAtLogin = LoginItem.isEnabled
            customDelay = controller.autoRehideDelay != 0 && !Self.presets.contains(controller.autoRehideDelay)
        }
    }
}
