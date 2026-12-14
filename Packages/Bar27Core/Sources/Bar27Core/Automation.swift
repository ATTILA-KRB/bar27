import Foundation

/// What the triggers and the automatic profiles look at.
public struct Environment: Equatable, Sendable {
    /// Running on the battery. `false` on a Mac without one.
    public var onBattery: Bool
    /// Charge in percent, `nil` on a Mac without a battery.
    public var batteryLevel: Int?
    public var externalDisplay: Bool
    public var runningBundleIDs: Set<String>

    public init(onBattery: Bool = false, batteryLevel: Int? = nil, externalDisplay: Bool = false, runningBundleIDs: Set<String> = []) {
        self.onBattery = onBattery
        self.batteryLevel = batteryLevel
        self.externalDisplay = externalDisplay
        self.runningBundleIDs = runningBundleIDs
    }
}

/// "Show this app while this condition holds", whatever its section.
public struct Trigger: Codable, Identifiable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case onBattery, batteryBelow, pluggedIn, externalDisplay, appRunning
    }

    public var id: UUID
    /// The app whose icons are shown.
    public var bundleID: String
    public var kind: Kind
    /// `batteryBelow` only: percent, strictly below.
    public var threshold: Int
    /// `appRunning` only: the app whose presence is the condition.
    public var watchedBundleID: String?
    public var isEnabled: Bool

    public init(id: UUID = UUID(), bundleID: String, kind: Kind, threshold: Int = 20, watchedBundleID: String? = nil, isEnabled: Bool = true) {
        self.id = id
        self.bundleID = bundleID
        self.kind = kind
        self.threshold = threshold
        self.watchedBundleID = watchedBundleID
        self.isEnabled = isEnabled
    }

    public func isSatisfied(in environment: Environment) -> Bool {
        switch kind {
        case .onBattery: environment.onBattery
        // A Mac without a battery is neither "below" nor "plugged in" in the sense of a laptop: only
        // `pluggedIn` holds, it is on mains power.
        case .batteryBelow: environment.batteryLevel.map { environment.onBattery && $0 < threshold } ?? false
        case .pluggedIn: !environment.onBattery
        case .externalDisplay: environment.externalDisplay
        case .appRunning: watchedBundleID.map(environment.runningBundleIDs.contains) ?? false
        }
    }
}

public enum Triggers {
    /// Apps that the enabled triggers currently force into view.
    public static func shownBundleIDs(_ triggers: [Trigger], in environment: Environment) -> Set<String> {
        Set(triggers.filter { $0.isEnabled && !$0.bundleID.isEmpty && $0.isSatisfied(in: environment) }.map(\.bundleID))
    }
}

/// A named layout. `activation` lets Bar27 switch to it by itself.
public struct Profile: Codable, Identifiable, Equatable, Sendable {
    public enum Activation: String, Codable, CaseIterable, Sendable {
        case manual
        /// When at least one external display is connected.
        case externalDisplay
        /// When the built-in display is the only one.
        case builtInOnly
    }

    public var id: UUID
    public var name: String
    public var layout: Layout
    public var activation: Activation

    public init(id: UUID = UUID(), name: String, layout: Layout = Layout(), activation: Activation = .manual) {
        self.id = id
        self.name = name
        self.layout = layout
        self.activation = activation
    }
}

/// Everything Bar27 persists: the profiles, which one is active, the triggers.
public struct Configuration: Codable, Equatable, Sendable {
    public var version = 1
    /// Never empty.
    public private(set) var profiles: [Profile]
    public private(set) var activeProfileID: UUID
    public var triggers: [Trigger]

    public init(profile: Profile, triggers: [Trigger] = []) {
        profiles = [profile]
        activeProfileID = profile.id
        self.triggers = triggers
    }

    public var activeProfile: Profile {
        get { profiles.first { $0.id == activeProfileID } ?? profiles[0] }
        set { if let index = profiles.firstIndex(where: { $0.id == activeProfileID }) { profiles[index] = newValue } }
    }

    /// `false` if no profile has this identifier.
    @discardableResult
    public mutating func activate(_ id: UUID) -> Bool {
        guard profiles.contains(where: { $0.id == id }) else { return false }
        activeProfileID = id
        return true
    }

    /// Adds a profile that starts as a copy of the active layout.
    @discardableResult
    public mutating func addProfile(named name: String) -> Profile {
        let profile = Profile(name: name, layout: activeProfile.layout)
        profiles.append(profile)
        return profile
    }

    /// The last profile cannot be removed. Removing the active one activates the first remaining.
    @discardableResult
    public mutating func removeProfile(_ id: UUID) -> Bool {
        guard profiles.count > 1, let index = profiles.firstIndex(where: { $0.id == id }) else { return false }
        profiles.remove(at: index)
        if activeProfileID == id { activeProfileID = profiles[0].id }
        return true
    }

    /// `true` if the activation rule changed: only then may the active profile have to change
    /// (a rename must not switch profile under the user).
    @discardableResult
    public mutating func updateProfile(_ id: UUID, _ change: (inout Profile) -> Void) -> Bool {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return false }
        let activation = profiles[index].activation
        change(&profiles[index])
        profiles[index].id = id
        return profiles[index].activation != activation
    }

    /// Profile to switch to for this environment: the first one whose activation matches, `nil`
    /// when none asks for it (the user's manual choice then stands).
    public func automaticProfileID(in environment: Environment) -> UUID? {
        let wanted: Profile.Activation = environment.externalDisplay ? .externalDisplay : .builtInOnly
        return profiles.first { $0.activation == wanted }?.id
    }

    /// A file edited by hand, or written by a future version, may be inconsistent.
    fileprivate var repaired: Configuration? {
        guard let first = profiles.first else { return nil }
        var copy = self
        if !profiles.contains(where: { $0.id == activeProfileID }) { copy.activeProfileID = first.id }
        return copy
    }
}

/// Atomic read/write of the configuration as JSON, next to the `layout.json` of versions up to 0.4.
public struct ConfigurationStore: Sendable {
    public let url: URL
    /// File of versions up to 0.4: a single layout. Read once to migrate, never written again.
    public let legacy: LayoutStore

    public init(url: URL, legacy: LayoutStore) {
        self.url = url
        self.legacy = legacy
    }

    public static func applicationSupport(bundleID: String) -> ConfigurationStore {
        let legacy = LayoutStore.applicationSupport(bundleID: bundleID)
        return ConfigurationStore(url: legacy.url.deletingLastPathComponent().appending(path: "configuration.json"), legacy: legacy)
    }

    /// Where an unreadable file is set aside, so that the next save does not destroy it.
    public var unreadableURL: URL { url.deletingPathExtension().appendingPathExtension("unreadable.json") }

    /// Missing or unreadable file: the layout of the previous versions becomes the first profile.
    /// An unreadable file (damaged, or written by a later version with a trigger kind this one
    /// does not know) is moved to `unreadableURL` first: profiles and triggers are not lost.
    public func load(defaultProfileName: String) -> Configuration {
        if let data = try? Data(contentsOf: url) {
            if let configuration = try? JSONDecoder().decode(Configuration.self, from: data),
               let repaired = configuration.repaired {
                return repaired
            }
            try? FileManager.default.removeItem(at: unreadableURL)
            try? FileManager.default.moveItem(at: url, to: unreadableURL)
        }
        return Configuration(profile: Profile(name: defaultProfileName, layout: legacy.load()))
    }

    public func save(_ configuration: Configuration) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(configuration).write(to: url, options: .atomic)
    }
}
