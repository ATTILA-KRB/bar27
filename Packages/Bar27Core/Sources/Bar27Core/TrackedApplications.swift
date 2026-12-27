//  Pure rules on MenuBarAgent's `trackedApplications` list (native switch
//  "Allow in the menu bar", Settings > Control Center, macOS 27).
//  Format taken from Ice (PR #995, TrackedApplications27.swift), GPLv3: flat array
//  alternating key, value; key `{"bundle": {"_0": id}}`; value `{location, menuItemLocations, isAllowed}`.
//  Only `isAllowed` of the bundle keys is modified, and a missing icon location is added
//  (`addingLocations`); everything else is returned as is.

import Foundation

public enum TrackedApplications {
    public struct Entry: Equatable, Sendable {
        public let bundleID: String?
        public let isAllowed: Bool?
        public let valueIndex: Int
    }

    public static func entries(in array: [Any]) -> [Entry] {
        stride(from: 0, to: array.count - 1, by: 2).map { keyIndex in
            Entry(
                bundleID: bundleID(ofKey: array[keyIndex]),
                isAllowed: (array[keyIndex + 1] as? [String: Any])?["isAllowed"] as? Bool,
                valueIndex: keyIndex + 1
            )
        }
    }

    public static func bundleID(ofKey key: Any) -> String? {
        guard let key = key as? [String: Any], key.count == 1, let bundle = key["bundle"] as? [String: Any] else { return nil }
        return bundle["_0"] as? String
    }

    /// `isAllowed` of each bundle. Duplicate: allowed if any entry is.
    public static func allowedStates(in array: [Any]) -> [String: Bool] {
        var states = [String: Bool]()
        for entry in entries(in: array) {
            guard let id = entry.bundleID, let allowed = entry.isAllowed else { continue }
            states[id] = (states[id] ?? false) || allowed
        }
        return states
    }

    /// Key under which MenuBarAgent tracks the app that owns the icon: itself, otherwise the first app
    /// that contains it (`containers`, nearest to farthest). A helper
    /// (`Gemini.app/Contents/Helpers/GeminiAppLauncher.app`) carries the icon, but the switch
    /// is filed under the main app. `nil`: untracked app (system element, icon never created).
    public static func trackedKey(for bundleID: String, states: [String: Bool], containers: [String]) -> String? {
        if states[bundleID] != nil { return bundleID }
        return containers.first { states[$0] != nil }
    }

    public static func settingAllowed(_ allowed: Bool, for bundleIDs: Set<String>, in array: [Any]) -> (array: [Any], changed: Set<String>) {
        guard !bundleIDs.isEmpty else { return (array, []) }
        var result = array
        var changed = Set<String>()
        for entry in entries(in: array) {
            guard let id = entry.bundleID, bundleIDs.contains(id),
                  let current = entry.isAllowed, current != allowed,
                  var value = array[entry.valueIndex] as? [String: Any]
            else { continue }
            value["isAllowed"] = allowed
            result[entry.valueIndex] = value
            changed.insert(id)
        }
        return (result, changed)
    }

    /// How MenuBarAgent names the program that owns an icon (`menuItemLocations`).
    public enum Location: Hashable, Sendable {
        /// Signed by a team.
        case bundle(String)
        /// Unsigned or ad hoc: the executable.
        case adhocBinary(URL)

        var plist: [String: Any] {
            switch self {
            case .bundle(let id): ["bundle": ["_0": id]]
            case .adhocBinary(let url): ["adhocBinary": ["_0": ["relative": url.absoluteString]]]
            }
        }
    }

    public static func hasLocation(_ location: Location, for bundleID: String, in array: [Any]) -> Bool {
        entries(in: array).contains { entry in
            entry.bundleID == bundleID && locations(of: entry, in: array).contains { ($0 as? NSDictionary)?.isEqual(to: location.plist) == true }
        }
    }

    /// Adds the current location of an app's icon to its entry. MenuBarAgent ignores `isAllowed` when the
    /// entry only lists a former location (app moved, or signed since): the icon would stay visible.
    /// Known locations are kept.
    public static func addingLocations(_ wanted: [String: Set<Location>], in array: [Any]) -> (array: [Any], changed: Set<String>) {
        var result = array
        var changed = Set<String>()
        for entry in entries(in: array) {
            guard let id = entry.bundleID, let missing = wanted[id]?.filter({ !hasLocation($0, for: id, in: array) }), !missing.isEmpty,
                  var value = array[entry.valueIndex] as? [String: Any]
            else { continue }
            value["menuItemLocations"] = locations(of: entry, in: array) + missing.map(\.plist)
            result[entry.valueIndex] = value
            changed.insert(id)
        }
        return (result, changed)
    }

    private static func locations(of entry: Entry, in array: [Any]) -> [Any] {
        (array[entry.valueIndex] as? [String: Any])?["menuItemLocations"] as? [Any] ?? []
    }

    public static func decode(_ data: Data) -> [Any]? {
        try? PropertyListSerialization.propertyList(from: data, format: nil) as? [Any]
    }

    public static func encode(_ array: [Any]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: array, format: .binary, options: 0)
    }
}

/// Computes what to toggle, without ever overriding a choice made by the user:
/// only turn off what is on, and only turn back on what Bar27 turned off (`recorded`).
public struct NativeTogglePlan: Equatable, Sendable {
    public let toDisallow: Set<String>
    public let toAllow: Set<String>
    /// Apps to hide that MenuBarAgent does not track yet (no icon created): retry later.
    public let untracked: Set<String>

    public static func make(concealed: Set<String>, states: [String: Bool], recorded: Set<String>) -> NativeTogglePlan {
        NativeTogglePlan(
            toDisallow: concealed.filter { states[$0] == true },
            toAllow: recorded.subtracting(concealed),
            untracked: concealed.filter { states[$0] == nil }
        )
    }
}
