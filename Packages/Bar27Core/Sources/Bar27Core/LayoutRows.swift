import Foundation

/// Row of the "Arrange the Bar…" window.
public struct LayoutRow: Equatable, Sendable, Identifiable {
    public let bundleID: String
    public let name: String
    /// Icons seen in the bar (0 if the app is not running).
    public let itemCount: Int
    public let isRunning: Bool
    public let section: Section
    public var id: String { bundleID }
    /// Sort key of the "Section" column: visible, hidden, always hidden.
    public var sectionRank: Int { Section.allCases.firstIndex(of: section) ?? 0 }

    public init(bundleID: String, name: String, itemCount: Int, isRunning: Bool, section: Section) {
        self.bundleID = bundleID
        self.name = name
        self.itemCount = itemCount
        self.isRunning = isRunning
        self.section = section
    }
}

public enum LayoutRows {
    /// Apps seen in the bar + apps already filed but absent (not running, or hidden and
    /// thus invisible to AX under assertion): without them, they could not be shown again.
    public static func make(
        scanned: [(bundleID: String, name: String?)],
        layout: Layout,
        running: Set<String>,
        selfBundleID: String,
        displayName: (String) -> String?
    ) -> [LayoutRow] {
        var counts = [String: Int]()
        var names = [String: String]()
        for item in scanned where item.bundleID != selfBundleID && item.bundleID != menuBarAgentBundleID {
            counts[item.bundleID, default: 0] += 1
            if names[item.bundleID] == nil, let name = item.name, !name.isEmpty { names[item.bundleID] = name }
        }
        let ids = Set(counts.keys).union(layout.sections.keys).subtracting([selfBundleID, menuBarAgentBundleID])
        return ids.map { id in
            LayoutRow(
                bundleID: id,
                name: names[id] ?? displayName(id) ?? id,
                itemCount: counts[id] ?? 0,
                isRunning: running.contains(id),
                section: layout.section(for: id)
            )
        }
        .sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.bundleID < $1.bundleID : order == .orderedAscending
        }
    }

    /// Rows whose name or bundle ID contains every word of `query`, ignoring case and accents.
    /// An empty query keeps everything.
    public static func filter(_ rows: [LayoutRow], query: String) -> [LayoutRow] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return rows }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return rows.filter { row in
            words.allSatisfy { row.name.range(of: $0, options: options) != nil || row.bundleID.range(of: $0, options: options) != nil }
        }
    }
}

/// Hover over an empty area of the bar: reveals after a dwell time, once per hover.
public struct DwellTrigger: Sendable {
    public let threshold: TimeInterval
    private var since: Date?
    private var fired = false

    public init(threshold: TimeInterval) {
        self.threshold = threshold
    }

    /// Returns `true` when the dwell time is reached; leaving the area re-arms it.
    public mutating func update(hovering: Bool, now: Date) -> Bool {
        guard hovering else {
            since = nil
            fired = false
            return false
        }
        let start = since ?? now
        since = start
        guard !fired, now.timeIntervalSince(start) >= threshold else { return false }
        fired = true
        return true
    }
}
