import Foundation
import Testing
@testable import Bar27Core

@Test func rowsIncludeAssignedAppsThatAreNotInTheBar() {
    let layout = Layout(sections: ["gone": .hidden, "b": .alwaysHidden])
    let rows = LayoutRows.make(
        scanned: [("b", "Bravo"), ("b", nil), ("a", "Alpha"), ("self", "Bar27"), (menuBarAgentBundleID, nil)],
        layout: layout, running: ["a", "b", "self"], selfBundleID: "self",
        displayName: { $0 == "gone" ? "Zulu" : nil }
    )
    #expect(rows.map(\.bundleID) == ["a", "b", "gone"])
    #expect(rows[1] == LayoutRow(bundleID: "b", name: "Bravo", itemCount: 2, isRunning: true, section: .alwaysHidden))
    #expect(rows[2] == LayoutRow(bundleID: "gone", name: "Zulu", itemCount: 0, isRunning: false, section: .hidden))
}

@Test func rowsFallBackToBundleIDAndSortStably() {
    let rows = LayoutRows.make(scanned: [("x.two", nil), ("x.one", nil)], layout: Layout(), running: [], selfBundleID: "s", displayName: { _ in "Same" })
    #expect(rows.map(\.bundleID) == ["x.one", "x.two"])
    let bare = LayoutRows.make(scanned: [("x.id", nil)], layout: Layout(), running: [], selfBundleID: "s", displayName: { _ in nil })
    #expect(bare.first?.name == "x.id")
}

@Test func dwellFiresOncePerHover() {
    var trigger = DwellTrigger(threshold: 0.4)
    let t0 = Date(timeIntervalSinceReferenceDate: 0)
    let steps: [(Bool, TimeInterval)] = [(true, 0), (true, 0.3), (true, 0.45), (true, 2), (false, 2.1), (true, 2.2), (true, 2.7)]
    let fired = steps.map { trigger.update(hovering: $0.0, now: t0 + $0.1) }
    // Fires at 0.45 s, once per hover; leaving the area re-arms and recounts.
    #expect(fired == [false, false, true, false, false, false, true])
}

@Test func demoModeIsOptInAndSelfContained() {
    #expect(!DemoMode.isEnabled(arguments: ["Bar27"], environment: [:]))
    #expect(!DemoMode.isEnabled(arguments: [], environment: ["BAR27_DEMO": "0"]))
    #expect(DemoMode.isEnabled(arguments: ["Bar27", "-demo"], environment: [:]))
    #expect(DemoMode.isEnabled(arguments: [], environment: ["BAR27_DEMO": "1"]))
    // No real app: all identifiers are fake, each has an SF Symbols icon.
    #expect(DemoMode.apps.allSatisfy { $0.bundleID.hasPrefix("com.apple.") && DemoMode.symbol(for: $0.bundleID) != nil })
    let rows = LayoutRows.make(
        scanned: DemoMode.items.map { ($0.bundleID, $0.appName) }, layout: DemoMode.layout,
        running: Set(DemoMode.apps.map(\.bundleID)), selfBundleID: "self", displayName: { _ in nil }
    )
    #expect(rows.count == DemoMode.apps.count)
    #expect(rows.first { $0.name == "Music" }?.itemCount == 2)
    #expect(rows.first { $0.name == "Notes" }?.section == .alwaysHidden)
}

@Test func demoFooterListsConcealedApps() {
    // Fixed defect: the footer showed "none" while some apps are "Hidden".
    let ids = DemoMode.concealedBundleIDs(layout: DemoMode.layout)
    let names = ids.compactMap(DemoMode.name(for:))
    #expect(Set(names) == ["Calendar", "Music", "Notes", "Weather"])
    #expect(DemoMode.concealedBundleIDs(layout: Layout()).isEmpty)
}

@Test func filterMatchesEveryWordInNameOrBundleID() {
    let rows = [
        LayoutRow(bundleID: "com.apple.weather", name: "Météo", itemCount: 1, isRunning: true, section: .hidden),
        LayoutRow(bundleID: "com.apple.Music", name: "Music", itemCount: 2, isRunning: true, section: .visible),
        LayoutRow(bundleID: "ch.protonvpn.mac", name: "Proton VPN", itemCount: 0, isRunning: false, section: .alwaysHidden),
    ]
    #expect(LayoutRows.filter(rows, query: "") == rows)
    #expect(LayoutRows.filter(rows, query: "  ") == rows)
    #expect(LayoutRows.filter(rows, query: "meteo").map(\.bundleID) == ["com.apple.weather"])
    #expect(LayoutRows.filter(rows, query: "APPLE").count == 2)
    #expect(LayoutRows.filter(rows, query: "vpn proton").map(\.name) == ["Proton VPN"])
    #expect(LayoutRows.filter(rows, query: "apple vpn").isEmpty)
}

@Test func sectionRankOrdersVisibleHiddenAlwaysHidden() {
    let rank = { (s: Section) in LayoutRow(bundleID: "a", name: "A", itemCount: 0, isRunning: false, section: s).sectionRank }
    #expect(rank(.visible) < rank(.hidden))
    #expect(rank(.hidden) < rank(.alwaysHidden))
}

@Test func assignSeveralAppsAtOnce() {
    var layout = Layout(sections: ["a": .hidden])
    layout.assign(["a", "b", "c"], to: .alwaysHidden)
    #expect(layout.sections == ["a": .alwaysHidden, "b": .alwaysHidden, "c": .alwaysHidden])
    layout.assign(["a", "c"], to: .visible)
    #expect(layout.sections == ["b": .alwaysHidden])
}
