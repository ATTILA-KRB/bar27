import Foundation
import Testing
@testable import Bar27Core

private func key(_ id: String) -> [String: Any] { ["bundle": ["_0": id]] }
private func value(_ id: String, _ allowed: Bool) -> [String: Any] { ["location": key(id), "menuItemLocations": [key(id)], "isAllowed": allowed] }
nonisolated(unsafe) private let adhoc: [String: Any] = ["adhocBinary": ["_0": ["relative": "file:///tmp/x"]]]
nonisolated(unsafe) private let sample: [Any] = [key("a"), value("a", true), adhoc, ["isAllowed": true], key("b"), value("b", false), key("c"), value("c", true)]

@Test func readsStatesIgnoringNonBundleKeys() {
    #expect(TrackedApplications.allowedStates(in: sample) == ["a": true, "b": false, "c": true])
}

@Test func togglesOnlyIsAllowedAndKeepsTheRest() throws {
    let (result, changed) = TrackedApplications.settingAllowed(false, for: ["a", "b", "zz"], in: sample)
    #expect(changed == ["a"], "b already off, zz absent")
    #expect(TrackedApplications.allowedStates(in: result) == ["a": false, "b": false, "c": true])
    #expect(result.count == sample.count)
    let a = try #require(result[1] as? [String: Any])
    #expect(a["menuItemLocations"] != nil && a["location"] != nil)
    #expect((result[3] as? [String: Any])?["isAllowed"] as? Bool == true, "ad hoc entry untouched")
}

@Test func roundTripsBinaryPlist() throws {
    let data = try TrackedApplications.encode(sample)
    let back = try #require(TrackedApplications.decode(data))
    #expect(TrackedApplications.allowedStates(in: back) == TrackedApplications.allowedStates(in: sample))
}

@Test func resolvesHelperToContainingTrackedApp() {
    let states = ["com.google.GeminiMacOS": true, "a": false]
    #expect(TrackedApplications.trackedKey(for: "a", states: states, containers: ["com.google.GeminiMacOS"]) == "a", "tracked itself")
    #expect(TrackedApplications.trackedKey(for: "com.google.GeminiMacOS.launcher", states: states, containers: ["com.google.GeminiMacOS"]) == "com.google.GeminiMacOS")
    #expect(TrackedApplications.trackedKey(for: "com.apple.campo", states: states, containers: []) == nil, "system item not tracked")
}

@Test func planNeverTouchesUserChoices() {
    // b was turned off by the user (not recorded): never turned back on.
    let plan = NativeTogglePlan.make(concealed: ["a", "new"], states: ["a": true, "b": false, "c": false], recorded: ["c"])
    #expect(plan.toDisallow == ["a"])
    #expect(plan.toAllow == ["c"], "c turned off by Bar27 and no longer hidden → turned back on")
    #expect(plan.untracked == ["new"])
}

@Test func addsTheCurrentLocationToAStaleEntry() throws {
    let old: [String: Any] = ["adhocBinary": ["_0": ["relative": "file:///old/Namer.app/Contents/MacOS/Namer"]]]
    let list: [Any] = [key("namer"), ["location": key("namer"), "menuItemLocations": [old], "isAllowed": true] as [String: Any], key("a"), value("a", true)]
    #expect(!TrackedApplications.hasLocation(.bundle("namer"), for: "namer", in: list))
    let (result, changed) = TrackedApplications.addingLocations(["namer": [.bundle("namer")], "a": [.bundle("a")]], in: list)
    #expect(changed == ["namer"], "a already lists its location")
    #expect(TrackedApplications.hasLocation(.bundle("namer"), for: "namer", in: result))
    let entry = try #require(result[1] as? [String: Any])
    #expect((entry["menuItemLocations"] as? [Any])?.count == 2, "former location kept")
    #expect(entry["isAllowed"] as? Bool == true, "switch untouched")
}

@Test func adhocLocationUsesTheFormatOfMenuBarAgent() {
    let list: [Any] = [key("m"), ["location": key("m"), "menuItemLocations": [["adhocBinary": ["_0": ["relative": "file:///Apps/My%20App"]]]], "isAllowed": true] as [String: Any]]
    #expect(TrackedApplications.hasLocation(.adhocBinary(URL(fileURLWithPath: "/Apps/My App", isDirectory: false)), for: "m", in: list))
}
