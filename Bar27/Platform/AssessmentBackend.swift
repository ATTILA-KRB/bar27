//  Concealment via MenuBarAgent's private "assessment mode" assertion (macOS 27).
//  Adapted from Ice's MenuBarAssessmentAssertion27.swift (PR #995), itself adapted from
//  Barometer (https://github.com/mackid1993/Barometer) and Thaw
//  (https://github.com/thaw-app/Thaw). GPLv3, like Bar27.

import Foundation
import OSLog

/// An active assertion. Releasing it (`invalidate`) shows everything it was hiding again.
final class ConcealmentToken {
    fileprivate let assertion: AnyObject
    let allowedBundleIDs: [String]

    fileprivate init(assertion: AnyObject, allowedBundleIDs: [String]) {
        self.assertion = assertion
        self.allowedBundleIDs = allowedBundleIDs
    }
}

/// Measured facts (phase 0, macOS 27.0.1): activation accepted in 56–72 ms for an app
/// signed with Developer ID; for an app not signed with Developer ID the call succeeds with no effect.
@MainActor
enum AssessmentBackend {
    enum Failure: Error, CustomStringConvertible {
        case unavailable
        case rejected(String)
        case timedOut

        var description: String {
            switch self {
            case .unavailable: String(localized: "MenuBarClientCore unavailable")
            case .rejected(let reason): String(localized: "MenuBarAgent rejected the assertion: \(reason)")
            case .timedOut: String(localized: "MenuBarAgent did not respond within 3 s")
            }
        }
    }

    private static let logger = Logger(category: "AssessmentBackend")
    private static let frameworkPath = "/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore"
    private static let configureSelector = NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:")
    private static let activateSelector = NSSelectorFromString("activateWithConfiguration:completionHandler:")
    private static let invalidateSelector = NSSelectorFromString("invalidate")

    /// Indices of the system items that are kept. On 27.0: 0 battery, 2 clock, 6 Wi‑Fi,
    /// 8 Control Center; we allow more so as not to hide a future system item.
    private static let systemItems = (0...63).map { NSNumber(value: $0) } as NSArray

    private static let classes: (configuration: AnyClass, assertion: AnyClass)? = {
        guard dlopen(frameworkPath, RTLD_NOW) != nil,
              let configuration = NSClassFromString("MBAssessmentModeConfiguration"),
              let assertion = NSClassFromString("MBAssessmentModeAssertion"),
              configuration.instancesRespond(to: configureSelector),
              assertion.instancesRespond(to: activateSelector),
              assertion.instancesRespond(to: invalidateSelector)
        else { return nil }
        return (configuration, assertion)
    }()

    static var isAvailable: Bool { classes != nil }

    static func activate(allowedBundleIDs: [String]) async throws -> ConcealmentToken {
        guard let classes,
              let configuration = (classes.configuration.alloc() as AnyObject)
                  .perform(configureSelector, with: systemItems, with: allowedBundleIDs as NSArray)?
                  .takeUnretainedValue(),
              let assertion = (classes.assertion.alloc() as AnyObject)
                  .perform(NSSelectorFromString("init"))?
                  .takeUnretainedValue()
        else { throw Failure.unavailable }

        let start = Date()
        do {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let once = OneShot()
                let completion: @convention(block) (Any?) -> Void = { error in
                    guard once.claim() else { return }
                    if let error { continuation.resume(throwing: Failure.rejected(String(describing: error))) } else { continuation.resume() }
                }
                _ = assertion.perform(activateSelector, with: configuration, with: completion)
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    guard once.claim() else { return }
                    continuation.resume(throwing: Failure.timedOut)
                }
            }
        } catch {
            _ = assertion.perform(invalidateSelector)
            logger.error("Activation failed: \(String(describing: error), privacy: .public)")
            throw error
        }
        logger.info("Assertion active (\(allowedBundleIDs.count) apps allowed, \(Int(Date().timeIntervalSince(start) * 1000)) ms)")
        return ConcealmentToken(assertion: assertion, allowedBundleIDs: allowedBundleIDs)
    }

    static func invalidate(_ token: ConcealmentToken) {
        _ = token.assertion.perform(invalidateSelector)
        logger.info("Assertion released")
    }
}

/// Keeps a continuation shared between the completion handler and the timeout.
private final class OneShot: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.withLock {
            defer { claimed = true }
            return !claimed
        }
    }
}
