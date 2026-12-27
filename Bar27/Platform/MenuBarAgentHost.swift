//  MenuBarAgent, the process that draws the menu bar: what it draws, whether it still hears
//  preference changes, and how to restart it. Approach taken from Tuck
//  (github.com/beaugunderson/tuck, AgentBar.swift), GPLv3.

import AppKit
import ApplicationServices
import Bar27Core

enum MenuBarAgentHost {
    static var pid: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: menuBarAgentBundleID).first?.processIdentifier
    }

    static var isDeaf: Bool {
        NativeOutcomeRule.isDeaf(
            agentStart: pid.flatMap(startDate(of:)),
            daemonStart: pids(named: "cfprefsd").compactMap(startDate(of:)).max()
        )
    }

    /// Apps with an icon laid out in the bar, all displays together. Unlike an app's own
    /// `AXExtrasMenuBar`, which keeps its items when they are hidden, this is what is drawn.
    /// `nil` if the bar cannot be read (Accessibility missing, session locked).
    static func drawnApps() async -> Set<String>? {
        await Task.detached(priority: .userInitiated) { drawnAppsSync() }.value
    }

    static func drawnAppsSync() -> Set<String>? {
        guard AXIsProcessTrusted(), let agent = pid else { return nil }
        let app = AXUIElementCreateApplication(agent)
        AXUIElementSetMessagingTimeout(app, 0.25)
        let containers = children(of: app).flatMap(children(of:))
        guard !containers.isEmpty else { return nil }
        // A third-party icon is a container whose child belongs to the app's process.
        let owners = containers.flatMap(children(of:)).compactMap { element -> pid_t? in
            var owner: pid_t = 0
            return AXUIElementGetPid(element, &owner) == .success && owner != agent ? owner : nil
        }
        return Set(Set(owners).compactMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier })
    }

    /// Asks MenuBarAgent to quit; launchd starts a new one, which reads the switches again.
    /// The bar redraws (~1 s). Returns `false` if no new agent showed up.
    static func restart() async -> Bool {
        guard let old = pid, kill(old, SIGTERM) == 0 else { return false }
        for _ in 0..<50 {
            try? await Task.sleep(for: .milliseconds(100))
            if let new = pid, new != old { return true }
        }
        return false
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    // MARK: Process table

    private static func startDate(of pid: pid_t) -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let start = info.kp_proc.p_starttime
        return Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000)
    }

    /// Processes of this user only: `cfprefsd` also runs for root and for system accounts.
    private static func pids(named name: String) -> [pid_t] {
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(bitPattern: getuid())]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0 else { return [] }
        let stride = MemoryLayout<kinfo_proc>.stride
        var list = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 16)
        size = list.count * stride
        guard sysctl(&mib, 4, &list, &size, nil, 0) == 0 else { return [] }
        return list.prefix(size / stride).compactMap { process in
            let command = withUnsafeBytes(of: process.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            return command == name ? process.kp_proc.p_pid : nil
        }
    }
}
