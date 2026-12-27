//  Concealment via macOS 27's native "Allow in the menu bar" switch.
//  Adapted from Ice's NativeAllowListConcealer27.swift (PR #995), GPLv3.
//
//  MenuBarAgent keeps the switch in the `trackedApplications` preference of the
//  `group.com.apple.controlcenter` container. Writing must go through the CoreFoundation
//  "with container" calls (private): a `defaults write` does not wake MenuBarAgent.
//  Advantage over the assertion: system items keep their clicks, nothing to replay.

import AppKit
import Bar27Core
import OSLog
import Security

@MainActor
enum NativeAllowListBackend {
    enum Failure: Error, CustomStringConvertible {
        case unavailable, unreadable, notSynchronized
        var description: String {
            switch self {
            case .unavailable: String(localized: "CoreFoundation container calls unavailable")
            case .unreadable: String(localized: "trackedApplications preference unreadable (Control Center container access denied?)")
            case .notSynchronized: String(localized: "trackedApplications preference not synchronized")
            }
        }
    }

    private static let logger = Logger(category: "NativeAllowListBackend")
    /// Apps turned off by Bar27 and not yet turned back on; survives a crash (turned back on at launch).
    private static let recordedKey = "NativeDisallowed"

    static var recorded: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: recordedKey) ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: recordedKey) }
    }

    static var isAvailable: Bool { (try? read()) != nil }

    /// Switches as stored in the file, read without cfprefsd. `nil` if unreadable. Diagnostic only (`--native`).
    static func fileStates() -> [String: Bool]? {
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let value = plist[key as String] as? Data, let array = TrackedApplications.decode(value)
        else { return nil }
        return TrackedApplications.allowedStates(in: array)
    }

    static var plistURL: URL {
        URL(fileURLWithPath: NSHomeDirectory() + "/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist")
    }

    /// A direct read of the file (unlike cfprefsd) triggers the system prompt
    /// "Bar27 would like to access data from other apps".
    static func requestAccess() {
        _ = try? Data(contentsOf: plistURL)
    }

    static func states() throws -> [String: Bool] {
        TrackedApplications.allowedStates(in: try read())
    }

    /// One line per stored entry, key and value. Diagnostic only (`--native <file> --raw`).
    static func rawEntries() throws -> [String] {
        let array = try read()
        return stride(from: 0, to: array.count - 1, by: 2).map { i in
            "RAW \(array[i]) => \(array[i + 1])".split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
    }

    /// Turns off `concealed` (bundleID of the icon's owner, as stored in the layout),
    /// turns back on what Bar27 had turned off and should no longer be.
    /// Returns the apps that MenuBarAgent does not track (system element, icon not yet created).
    @discardableResult
    static func apply(concealed: Set<String>) throws -> Set<String> {
        var array = try read()
        let states = TrackedApplications.allowedStates(in: array)
        var keys = Set<String>(), untracked = Set<String>()
        var locations = [String: Set<TrackedApplications.Location>]()
        for id in concealed {
            if let key = TrackedApplications.trackedKey(for: id, states: states, containers: containingBundleIDs(of: id)) {
                keys.insert(key)
                if !TrackedApplications.hasLocation(.bundle(id), for: key, in: array), let location = location(of: id) {
                    locations[key, default: []].insert(location)
                }
            } else {
                untracked.insert(id)
            }
        }
        let concealed = keys
        let plan = NativeTogglePlan.make(concealed: concealed, states: states, recorded: recorded)
        // Recorded BEFORE the write: a crash between the two leaves enough to turn everything back on.
        recorded = recorded.union(plan.toDisallow)
        let off = TrackedApplications.settingAllowed(false, for: plan.toDisallow, in: array)
        let on = TrackedApplications.settingAllowed(true, for: plan.toAllow, in: off.array)
        let moved = TrackedApplications.addingLocations(locations, in: on.array)
        array = moved.array
        if !off.changed.isEmpty || !on.changed.isEmpty || !moved.changed.isEmpty {
            try write(array)
            if !moved.changed.isEmpty { logger.notice("Location updated: \(moved.changed.sorted().joined(separator: " "), privacy: .public)") }
            if !off.changed.isEmpty { logger.notice("Turned off: \(off.changed.sorted().joined(separator: " "), privacy: .public)") }
            if !on.changed.isEmpty { logger.notice("Turned back on: \(on.changed.sorted().joined(separator: " "), privacy: .public)") }
        }
        let final = TrackedApplications.allowedStates(in: array)
        recorded = recorded.intersection(concealed).filter { final[$0] == false }
        return untracked
    }

    /// Where MenuBarAgent will see the icon of a running app: its bundle ID if a team signed it, otherwise
    /// its executable. `nil` if it is not running: which copy will be launched is unknown.
    private static func location(of bundleID: String) -> TrackedApplications.Location? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
              let url = app.bundleURL, let executable = app.executableURL
        else { return nil }
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] != nil
        else { return .adhocBinary(executable) }
        return .bundle(bundleID)
    }

    /// Bundle IDs of the apps that contain `bundleID` (`…/Main.app/Contents/Helpers/Helper.app`),
    /// from nearest to farthest. Also works for an app that is not running.
    static func containingBundleIDs(of bundleID: String) -> [String] {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.bundleURL
        guard var url = running ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return [] }
        var result = [String]()
        while url.pathComponents.count > 1 {
            url.deleteLastPathComponent()
            if url.pathExtension == "app", let id = Bundle(url: url)?.bundleIdentifier { result.append(id) }
        }
        return result
    }

    /// Turns back on everything Bar27 turned off (launch, quit, "Show All").
    static func releaseAll() {
        guard !recorded.isEmpty else { return }
        do { try apply(concealed: []) } catch { logger.error("releaseAll: \(String(describing: error), privacy: .public)") }
    }

    // MARK: Container preferences

    private typealias Copy = @convention(c) (CFString, CFString, CFString, CFString, CFString) -> Unmanaged<CFPropertyList>?
    private typealias SetValue = @convention(c) (CFString, CFPropertyList?, CFString, CFString, CFString, CFString) -> Void
    private typealias Synchronize = @convention(c) (CFString, CFString, CFString, CFString) -> Bool

    private static let calls: (copy: Copy, set: SetValue, sync: Synchronize)? = {
        guard let handle = dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", RTLD_NOW),
              let copy = dlsym(handle, "_CFPreferencesCopyValueWithContainer"),
              let set = dlsym(handle, "_CFPreferencesSetValueWithContainer"),
              let sync = dlsym(handle, "_CFPreferencesSynchronizeWithContainer")
        else { return nil }
        return (unsafeBitCast(copy, to: Copy.self), unsafeBitCast(set, to: SetValue.self), unsafeBitCast(sync, to: Synchronize.self))
    }()

    private static let key = "trackedApplications" as CFString
    private static let applicationID = "group.com.apple.controlcenter" as CFString
    private static var container: CFString { (NSHomeDirectory() + "/Library/Group Containers/group.com.apple.controlcenter") as CFString }

    private static func read() throws -> [Any] {
        guard let calls else { throw Failure.unavailable }
        guard let value = calls.copy(key, applicationID, kCFPreferencesCurrentUser, kCFPreferencesAnyHost, container)?.takeRetainedValue(),
              let data = value as? Data, let array = TrackedApplications.decode(data)
        else { throw Failure.unreadable }
        return array
    }

    private static func write(_ array: [Any]) throws {
        guard let calls else { throw Failure.unavailable }
        calls.set(key, try TrackedApplications.encode(array) as CFData, applicationID, kCFPreferencesCurrentUser, kCFPreferencesAnyHost, container)
        guard calls.sync(applicationID, kCFPreferencesCurrentUser, kCFPreferencesAnyHost, container) else { throw Failure.notSynchronized }
    }
}
