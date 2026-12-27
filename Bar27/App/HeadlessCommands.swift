import AppKit
import Bar27Core

/// Headless commands for automated verification (scripts/verify-*.sh).
///   --dump-items                     JSON inventory of items, then exit
///   --conceal <bundleID> <seconds>   hides an app via the assertion, then releases and exits
///   --permission-guide <seconds>     Full Disk Access guide, simulated grant after <seconds>
@MainActor
enum HeadlessCommands {
    static func run(arguments: [String], selfBundleID: String) -> Bool {
        // --native <file> [off|on <bundleID>] [--raw]: reads/toggles the native switch, writes the result to <file>
        // (launched via `open` to get the app's TCC identity, not the terminal's).
        if let i = arguments.firstIndex(of: "--native"), arguments.count > i + 1 {
            let out = URL(fileURLWithPath: arguments[i + 1])
            var text = ""
            if !NativeAllowListBackend.isAvailable {
                NativeAllowListBackend.requestAccess()
                for _ in 0..<6 where !NativeAllowListBackend.isAvailable { Thread.sleep(forTimeInterval: 0.5) }
            }
            do {
                if arguments.count > i + 3 {
                    let target = arguments[i + 3]
                    try NativeAllowListBackend.apply(concealed: arguments[i + 2] == "off" ? [target] : [])
                    text += "APPLIED \(arguments[i + 2]) \(target)\n"
                }
                for (id, allowed) in try NativeAllowListBackend.states().sorted(by: { $0.key < $1.key }) { text += "\(id) \(allowed)\n" }
                text += "recorded=\(NativeAllowListBackend.recorded.sorted())\n"
                text += "agent=\(MenuBarAgentHost.isDeaf ? "deaf (older than cfprefsd)" : "listening")\n"
                text += "drawn=\(MenuBarAgentHost.drawnAppsSync().map { "\($0.sorted())" } ?? "unreadable")\n"
                // Entries as MenuBarAgent stores them: several per app, or keyed by something else than a bundle ID.
                if arguments.contains("--raw") { text += try NativeAllowListBackend.rawEntries().joined(separator: "\n") + "\n" }
                // The file, read without cfprefsd: a difference means the writes did not reach the disk.
                if let file = NativeAllowListBackend.fileStates() {
                    let stale = try NativeAllowListBackend.states().filter { file[$0.key] != $0.value }.keys.sorted()
                    text += "file=\(stale.isEmpty ? "in sync" : "differs for \(stale)")\n"
                } else {
                    text += "file=unreadable\n"
                }
            } catch {
                text += "ERROR \(error)\n"
                // Diagnostic: direct file read (is FDA effective? key present?).
                do {
                    let data = try Data(contentsOf: NativeAllowListBackend.plistURL)
                    let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] ?? [:]
                    text += "FILE readable, keys: \(plist.keys.sorted())\n"
                } catch {
                    text += "FILE unreadable: \(error.localizedDescription)\n"
                }
            }
            try? text.write(to: out, atomically: true, encoding: .utf8)
            exit(0)
        }
        // --login-item on|off|status: launch at login (SMAppService), output on stdout.
        if let i = arguments.firstIndex(of: "--login-item") {
            let action = arguments.count > i + 1 ? arguments[i + 1] : "status"
            do {
                if action != "status" { try LoginItem.set(action == "on") }
                print("LOGIN \(LoginItem.isEnabled ? "on" : "off")")
            } catch {
                print("ERROR \(error.localizedDescription)")
            }
            exit(0)
        }
        if arguments.contains("--dump-items") {
            let scan = ItemProvider.scanSync()
            let rows = scan.items.map { ["id": $0.id.description, "app": $0.appName ?? "", "title": $0.title ?? "", "x": "\(Int($0.frame.minX))", "w": "\(Int($0.frame.width))"] }
            let payload: [String: Any] = ["durationMs": Int(scan.duration * 1000), "count": scan.items.count, "unresponsive": scan.unresponsive, "items": rows]
            let data = try! JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
            FileHandle.standardOutput.write(data)
            print()
            exit(0)
        }
        if let i = arguments.firstIndex(of: "--conceal"), arguments.count > i + 2, let seconds = Double(arguments[i + 2]) {
            let target = arguments[i + 1]
            let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
            let layout = Layout(sections: [target: .hidden])
            guard let plan = ConcealmentPlanner.plan(layout: layout, state: .collapsed, runningBundleIDs: running, selfBundleID: selfBundleID) else {
                print("NOTHING TO HIDE (\(target) not running?)"); exit(3)
            }
            Task {
                do {
                    let token = try await AssessmentBackend.activate(allowedBundleIDs: plan.allowedBundleIDs)
                    print("CONCEALED \(plan.concealedBundleIDs)"); fflush(stdout)
                    try await Task.sleep(for: .seconds(seconds))
                    AssessmentBackend.invalidate(token)
                    print("RELEASED"); fflush(stdout)
                    try await Task.sleep(for: .milliseconds(300))
                    exit(0)
                } catch {
                    print("ERROR \(error)"); exit(4)
                }
            }
            return true
        }
        // --permission-guide <seconds>: shows the Full Disk Access guide, simulates the grant
        // after <seconds> (real access may already be granted) then exits.
        if let i = arguments.firstIndex(of: "--permission-guide"), arguments.count > i + 1, let seconds = Double(arguments[i + 1]) {
            let grantedAt = Date().addingTimeInterval(seconds)
            PermissionGuide.shared.show(.fullDiskAccess) { Date() > grantedAt }
            print("GUIDE shown"); fflush(stdout)
            Task {
                try? await Task.sleep(for: .seconds(seconds + 2.5))
                print("GUIDE done"); fflush(stdout)
                exit(0)
            }
            return true
        }
        return false
    }
}
