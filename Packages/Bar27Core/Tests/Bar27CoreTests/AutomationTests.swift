import Foundation
import Testing
@testable import Bar27Core

@Test func batteryTriggers() {
    let low = Environment(onBattery: true, batteryLevel: 15)
    let high = Environment(onBattery: true, batteryLevel: 80)
    let charging = Environment(onBattery: false, batteryLevel: 15)
    let desktop = Environment()
    let below = Trigger(bundleID: "a", kind: .batteryBelow, threshold: 20)
    #expect(below.isSatisfied(in: low))
    #expect(!below.isSatisfied(in: high))
    #expect(!below.isSatisfied(in: charging), "Charging: the alert is over")
    #expect(!below.isSatisfied(in: desktop))
    #expect(!Trigger(bundleID: "a", kind: .batteryBelow, threshold: 15).isSatisfied(in: low), "Strictly below")
    #expect(Trigger(bundleID: "a", kind: .onBattery).isSatisfied(in: high))
    #expect(!Trigger(bundleID: "a", kind: .onBattery).isSatisfied(in: desktop))
    #expect(Trigger(bundleID: "a", kind: .pluggedIn).isSatisfied(in: charging))
    #expect(Trigger(bundleID: "a", kind: .pluggedIn).isSatisfied(in: desktop))
    #expect(!Trigger(bundleID: "a", kind: .pluggedIn).isSatisfied(in: low))
}

@Test func displayAndAppTriggers() {
    let environment = Environment(externalDisplay: true, runningBundleIDs: ["us.zoom.xos"])
    #expect(Trigger(bundleID: "a", kind: .externalDisplay).isSatisfied(in: environment))
    #expect(!Trigger(bundleID: "a", kind: .externalDisplay).isSatisfied(in: Environment()))
    #expect(Trigger(bundleID: "a", kind: .appRunning, watchedBundleID: "us.zoom.xos").isSatisfied(in: environment))
    #expect(!Trigger(bundleID: "a", kind: .appRunning, watchedBundleID: "other").isSatisfied(in: environment))
    #expect(!Trigger(bundleID: "a", kind: .appRunning).isSatisfied(in: environment), "No watched app: never")
}

@Test func shownAppsIgnoreDisabledAndIncompleteTriggers() {
    let environment = Environment(onBattery: true, batteryLevel: 50, externalDisplay: true)
    let triggers = [
        Trigger(bundleID: "vpn", kind: .onBattery),
        Trigger(bundleID: "display", kind: .externalDisplay, isEnabled: false),
        Trigger(bundleID: "", kind: .onBattery),
        Trigger(bundleID: "charger", kind: .pluggedIn),
        Trigger(bundleID: "vpn", kind: .externalDisplay),
    ]
    #expect(Triggers.shownBundleIDs(triggers, in: environment) == ["vpn"])
    #expect(Triggers.shownBundleIDs([], in: environment).isEmpty)
}

@Test func exemptingShowsAppsWithoutTouchingTheRest() {
    let layout = Layout(sections: ["a": .hidden, "b": .alwaysHidden, "c": .hidden])
    #expect(layout.exempting(["a", "b", "z"]).sections == ["c": .hidden])
    #expect(layout.exempting([]) == layout)
    let plan = ConcealmentPlanner.plan(layout: layout.exempting(["a"]), state: .collapsed, runningBundleIDs: ["a", "b", "c"], selfBundleID: "self")
    #expect(plan?.concealedBundleIDs == ["b", "c"])
}

@Test func profilesAddActivateRemove() {
    var configuration = Configuration(profile: Profile(name: "Default", layout: Layout(sections: ["a": .hidden])))
    let first = configuration.activeProfileID
    let work = configuration.addProfile(named: "Work")
    #expect(work.layout.sections == ["a": .hidden], "A new profile starts as a copy")
    #expect(configuration.activeProfileID == first, "Adding does not switch")
    let activated = configuration.activate(work.id), unknown = configuration.activate(UUID())
    #expect(activated)
    #expect(!unknown)
    configuration.activeProfile.layout.assign("b", to: .alwaysHidden)
    #expect(configuration.profiles[0].layout.sections == ["a": .hidden], "Profiles do not share their layout")
    #expect(configuration.profiles[1].layout.sections == ["a": .hidden, "b": .alwaysHidden])
    let removed = configuration.removeProfile(work.id)
    #expect(removed)
    #expect(configuration.activeProfileID == first, "Removing the active profile falls back to the first one")
    let removedLast = configuration.removeProfile(first)
    #expect(!removedLast, "The last profile stays")
    #expect(configuration.profiles.count == 1)
}

@Test func automaticProfileFollowsTheDisplays() {
    var configuration = Configuration(profile: Profile(name: "Default"))
    #expect(configuration.automaticProfileID(in: Environment(externalDisplay: true)) == nil)
    let desk = configuration.addProfile(named: "Desk")
    configuration.updateProfile(desk.id) { $0.activation = .externalDisplay }
    #expect(configuration.automaticProfileID(in: Environment(externalDisplay: true)) == desk.id)
    #expect(configuration.automaticProfileID(in: Environment(externalDisplay: false)) == nil, "Nobody asked for the built-in display")
    let travel = configuration.addProfile(named: "Travel")
    configuration.updateProfile(travel.id) { $0.activation = .builtInOnly; $0.id = UUID() }
    #expect(configuration.automaticProfileID(in: Environment(externalDisplay: false)) == travel.id, "An update cannot change the identifier")
}

@Test func storeMigratesTheLegacyLayoutThenRoundTrips() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "bar27-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    let legacy = LayoutStore(url: directory.appending(path: "layout.json"))
    try legacy.save(Layout(sections: ["a": .hidden]))
    let store = ConfigurationStore(url: directory.appending(path: "configuration.json"), legacy: legacy)

    var configuration = store.load(defaultProfileName: "Default")
    #expect(configuration.profiles.map(\.name) == ["Default"])
    #expect(configuration.activeProfile.layout.sections == ["a": .hidden])

    configuration.triggers = [Trigger(bundleID: "a", kind: .batteryBelow, threshold: 30)]
    let work = configuration.addProfile(named: "Work")
    configuration.activate(work.id)
    try store.save(configuration)
    #expect(store.load(defaultProfileName: "Other") == configuration)
    #expect(legacy.load().sections == ["a": .hidden], "The legacy file is left alone")
}

@Test func storeRepairsAnUnknownActiveProfileAndRejectsGarbage() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "bar27-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = ConfigurationStore(url: directory.appending(path: "configuration.json"), legacy: LayoutStore(url: directory.appending(path: "layout.json")))
    let configuration = Configuration(profile: Profile(name: "Only"))
    try store.save(configuration)
    let text = try String(contentsOf: store.url, encoding: .utf8).replacingOccurrences(of: configuration.activeProfileID.uuidString, with: UUID().uuidString, options: [], range: nil)
    // Both the profile id and activeProfileID were replaced by the same new id: still consistent.
    try text.write(to: store.url, atomically: true, encoding: .utf8)
    #expect(store.load(defaultProfileName: "x").profiles.count == 1)

    try #"{"version":1,"profiles":[],"activeProfileID":"\#(UUID().uuidString)","triggers":[]}"#.write(to: store.url, atomically: true, encoding: .utf8)
    #expect(store.load(defaultProfileName: "Fresh").profiles.map(\.name) == ["Fresh"], "No profile: start over")
    try "not json".write(to: store.url, atomically: true, encoding: .utf8)
    #expect(store.load(defaultProfileName: "Fresh").activeProfile.layout == Layout())
}
