//  Did the native switch take effect? Writing `trackedApplications` succeeds even when
//  MenuBarAgent ignores it, so the bar itself is the only evidence.
//  The two failure modes were first documented by Tuck (github.com/beaugunderson/tuck), GPLv3.

import Foundation

public enum NativeOutcome: Equatable, Sendable {
    /// Nothing more to try. `stillVisible` holds the apps that stay in the bar anyway.
    case settled(stillVisible: Set<String>)
    /// MenuBarAgent ignored the whole write: restart it, it reads the list again at launch.
    case restartAgent
    /// MenuBarAgent works but ignores the switch of these apps: hide them with the assertion.
    case assist(Set<String>)
}

public enum NativeOutcomeRule {
    /// MenuBarAgent hears about writes from the user's `cfprefsd`. If that daemon was replaced after
    /// the agent started, the agent stays subscribed to the old one and hears nothing.
    public static func isDeaf(agentStart: Date?, daemonStart: Date?) -> Bool {
        guard let agentStart, let daemonStart else { return false }
        return agentStart < daemonStart
    }

    /// - Parameters:
    ///   - expected: running apps whose switch is off.
    ///   - onBar: apps with an icon in the bar right now.
    ///   - known: apps that had an icon in the bar at some point (an app without one proves nothing).
    ///   - assisted: apps already handed to the assertion.
    ///   - canRestart: `false` shortly after a restart, so that one failure never becomes a loop.
    public static func judge(expected: Set<String>, onBar: Set<String>, known: Set<String>, assisted: Set<String>, canRestart: Bool) -> NativeOutcome {
        let left = expected.intersection(onBar)
        if left.isSubset(of: assisted) { return .settled(stillVisible: left) }
        // If even one app left the bar, the agent heard the write: restarting it would change nothing.
        if canRestart, left == expected.intersection(known.union(onBar)) { return .restartAgent }
        return .assist(left)
    }
}
