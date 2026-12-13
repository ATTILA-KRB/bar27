import AppKit
import Bar27Core
import SwiftUI

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: ConcealmentController!
    private var statusItem: StatusItemController?
    private var updater: Updater!
    private let settings = SettingsModel()
    private var settingsWindow: NSWindow?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.attila-krb.Bar27"
        if HeadlessCommands.run(arguments: CommandLine.arguments, selfBundleID: bundleID) { return }

        // `-LayoutPath <file>`: test layout (scripts/verify-*.sh), without touching the real one.
        let store = UserDefaults.standard.string(forKey: "LayoutPath").map { LayoutStore(url: URL(fileURLWithPath: $0)) }
            ?? .applicationSupport(bundleID: bundleID)
        let demo = DemoMode.isEnabled(arguments: CommandLine.arguments, environment: ProcessInfo.processInfo.environment)
        controller = ConcealmentController(store: store, selfBundleID: bundleID, demo: demo)
        // Demo mode never reaches the network.
        updater = Updater(enabled: !demo)
        statusItem = StatusItemController(controller: controller, updater: updater) { [weak self] tab in self?.showSettings(tab) } quit: { [weak self] in self?.quit() }
        controller.onStateChange = { [weak self] in self?.statusItem?.updateIcon() }
        Shortcut.install { [weak self] in self?.controller.toggle() }
        if !demo, !Permissions.accessibility { Permissions.requestAccessibility() }
        installTerminationSignals()
        controller.start()
        // First launch (nothing is arranged, the icon may end up behind the notch) or test: open the window.
        let defaults = UserDefaults.standard
        if demo || !defaults.bool(forKey: "Onboarded") || defaults.bool(forKey: "OpenLayout") {
            if !demo, !defaults.bool(forKey: "Onboarded") {
                defaults.set(true, forKey: "Onboarded")
                settings.showWelcome = true
            }
            // `-OpenTab general|about` and `-ShowWelcome YES`: screenshots and tests.
            if defaults.bool(forKey: "ShowWelcome") { settings.showWelcome = true }
            showSettings(SettingsModel.Tab(argument: defaults.string(forKey: "OpenTab")))
        }
    }

    /// Double-click on Bar27 in the Finder while it is running: only guaranteed access if the icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings(.apps)
        return false
    }

    /// In native mode, the switch outlives the process: SIGTERM/SIGINT go through
    /// `terminate` to turn everything back on. (SIGKILL/crash: turned back on at next launch.)
    private var signalSources: [DispatchSourceSignal] = []

    private func installTerminationSignals() {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.quit() } }
            source.resume()
            signalSources.append(source)
        }
    }

    /// AppKit refuses `terminate` while a sheet is attached (the welcome sheet on first launch):
    /// the sheet is dismissed first, otherwise SIGTERM and "Quit Bar27" would do nothing.
    private func quit() {
        settings.showWelcome = false
        if let window = settingsWindow, let sheet = window.attachedSheet { window.endSheet(sheet) }
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.stop()
    }

    private func showSettings(_ tab: SettingsModel.Tab) {
        settings.tab = tab
        if settingsWindow == nil {
            let root = SettingsView(controller: controller, updater: updater, model: settings)
            let window = NSWindow(contentViewController: NSHostingController(rootView: root))
            window.title = "Bar27"
            window.styleMask.insert(.resizable)
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
