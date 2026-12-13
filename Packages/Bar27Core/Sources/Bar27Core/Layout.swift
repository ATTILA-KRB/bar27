import Foundation

/// Persisted bundleID → section assignment. An absent app is `visible`.
public struct Layout: Codable, Equatable, Sendable {
    public var version = 1
    public var sections: [String: Section]

    public init(sections: [String: Section] = [:]) {
        self.sections = sections
    }

    public func section(for bundleID: String) -> Section {
        sections[bundleID] ?? .visible
    }

    public mutating func assign(_ bundleID: String, to section: Section) {
        if section == .visible { sections.removeValue(forKey: bundleID) } else { sections[bundleID] = section }
    }

    public mutating func assign(_ bundleIDs: some Sequence<String>, to section: Section) {
        for bundleID in bundleIDs { assign(bundleID, to: section) }
    }

    /// The same layout with these apps visible: a peek or a trigger shows them without
    /// changing what is saved.
    public func exempting(_ bundleIDs: Set<String>) -> Layout {
        guard !bundleIDs.isEmpty else { return self }
        var copy = self
        copy.sections = sections.filter { !bundleIDs.contains($0.key) }
        return copy
    }
}

/// Atomic read/write of the layout as JSON.
public struct LayoutStore: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public static func applicationSupport(bundleID: String) -> LayoutStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return LayoutStore(url: base.appending(path: bundleID).appending(path: "layout.json"))
    }

    /// A missing or unreadable file yields an empty layout: hide nothing rather than crash.
    public func load() -> Layout {
        guard let data = try? Data(contentsOf: url), let layout = try? JSONDecoder().decode(Layout.self, from: data) else {
            return Layout()
        }
        return layout
    }

    public func save(_ layout: Layout) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(layout).write(to: url, options: .atomic)
    }
}
