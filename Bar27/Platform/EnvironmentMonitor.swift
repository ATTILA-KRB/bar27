import AppKit
import Bar27Core
import IOKit.ps

/// Watches what the triggers and the automatic profiles depend on: power source, battery charge,
/// displays, running apps. Calls `onChange` on the main actor, once at start and then on each change.
@MainActor
final class EnvironmentMonitor {
    private let onChange: (Bar27Core.Environment) -> Void
    private var last: Bar27Core.Environment?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var powerSource: CFRunLoopSource?

    init(onChange: @escaping (Bar27Core.Environment) -> Void) {
        self.onChange = onChange
    }

    func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.didLaunchApplicationNotification)
        observe(workspace, NSWorkspace.didTerminateApplicationNotification)
        observe(.default, NSApplication.didChangeScreenParametersNotification)
        let context = Unmanaged.passUnretained(self).toOpaque()
        // The callback runs on the run loop the source is added to: the main one.
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<EnvironmentMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.refresh() }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            powerSource = source
        }
        refresh()
    }

    func stop() {
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        if let powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .defaultMode) }
        powerSource = nil
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        observers.append((center, token))
    }

    private func refresh() {
        let current = Self.read()
        guard current != last else { return }
        last = current
        onChange(current)
    }

    static func read() -> Bar27Core.Environment {
        let (onBattery, level) = battery()
        return Bar27Core.Environment(
            onBattery: onBattery,
            batteryLevel: level,
            externalDisplay: NSScreen.screens.contains { screen in
                guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return false }
                return CGDisplayIsBuiltin(id) == 0
            },
            runningBundleIDs: Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        )
    }

    /// Internal battery only: a UPS or a Bluetooth accessory also shows up as a power source.
    private static func battery() -> (onBattery: Bool, level: Int?) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return (false, nil) }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
            else { continue }
            let onBattery = description[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue
            guard let current = description[kIOPSCurrentCapacityKey] as? Int, let max = description[kIOPSMaxCapacityKey] as? Int, max > 0 else {
                return (onBattery, nil)
            }
            return (onBattery, current * 100 / max)
        }
        return (false, nil)
    }
}
