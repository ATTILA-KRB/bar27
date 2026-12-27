import Foundation
import Testing
@testable import Bar27Core

private func judge(_ expected: Set<String>, onBar: Set<String>, known: Set<String> = ["a", "b"], assisted: Set<String> = [], canRestart: Bool = true) -> NativeOutcome {
    NativeOutcomeRule.judge(expected: expected, onBar: onBar, known: known, assisted: assisted, canRestart: canRestart)
}

@Test func agentOlderThanTheDaemonIsDeaf() {
    let early = Date(timeIntervalSince1970: 100), late = Date(timeIntervalSince1970: 1000)
    #expect(NativeOutcomeRule.isDeaf(agentStart: early, daemonStart: late))
    #expect(!NativeOutcomeRule.isDeaf(agentStart: late, daemonStart: early))
    #expect(!NativeOutcomeRule.isDeaf(agentStart: early, daemonStart: nil), "no daemon running: nothing to conclude")
    #expect(!NativeOutcomeRule.isDeaf(agentStart: nil, daemonStart: late))
}

@Test func everythingHiddenIsSettled() {
    #expect(judge(["a", "b"], onBar: ["other"]) == .settled(stillVisible: []))
    #expect(judge([], onBar: ["other"]) == .settled(stillVisible: []))
}

@Test func nothingMovedRestartsTheAgent() {
    #expect(judge(["a", "b"], onBar: ["a", "b", "other"]) == .restartAgent)
    #expect(judge(["a", "b", "noIcon"], onBar: ["a", "b"]) == .restartAgent, "an app without an icon proves nothing")
}

@Test func oneStubbornAppIsAssistedWithoutRestart() {
    #expect(judge(["a", "b"], onBar: ["a"]) == .assist(["a"]))
}

@Test func neverRestartsTwiceInARow() {
    #expect(judge(["a", "b"], onBar: ["a", "b"], canRestart: false) == .assist(["a", "b"]))
}

@Test func assistedAppStillThereIsReportedNotRetried() {
    #expect(judge(["a", "b"], onBar: ["a"], assisted: ["a"]) == .settled(stillVisible: ["a"]))
    #expect(judge(["a"], onBar: ["a"], assisted: ["a"]) == .settled(stillVisible: ["a"]))
}
