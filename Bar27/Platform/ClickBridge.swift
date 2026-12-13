//  Relays clicks to system items while an assertion is active (macOS 27).
//  Logic adapted from HIDEventManager (Ice PR #995, GPLv3): MenuBarAgent ignores clicks
//  on clock/battery/Wi‑Fi as long as the assertion holds. The tap holds the click; the app
//  presses the item via Accessibility (lifting nothing) or, for the clock, lifts the assertion,
//  replays the click on the item found again by identifier, then re-hides (`ClickBridgeRule`).
//
//  The tap runs on its own thread: on the main thread, every system click would wait for
//  the app, macOS would disable the tap for slowness, and a held press would become a drag.
//  The callback only reads lock-protected state.

import AppKit
import Bar27Core
import os

final class ClickBridge: @unchecked Sendable {
    struct Shared {
        var assertionActive = false
        var systemItems: [SystemItem] = []
        var heldPressNumber: Int64?
        var heldUntil: ContinuousClock.Instant?
    }

    /// Marks our replayed clicks so the tap lets them through.
    static let replayMarker: Int64 = 0xB427_C11C
    private static let logger = Logger(category: "ClickBridge")

    let state = OSAllocatedUnfairLock(initialState: Shared())
    /// Held click and targeted system item (identifier + frame at the time of the click).
    private let onBridge: @Sendable (CGPoint, SystemItem) -> Void
    private var tap: CFMachPort?
    private var thread: Thread?
    private var runLoop: CFRunLoop?

    init(onBridge: @escaping @Sendable (CGPoint, SystemItem) -> Void) {
        self.onBridge = onBridge
    }

    var isRunning: Bool { tap != nil }

    func start() {
        guard tap == nil else { return }
        let mask = (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.leftMouseUp.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: CGEventMask(mask), callback: { _, type, event, refcon in
            let bridge = Unmanaged<ClickBridge>.fromOpaque(refcon!).takeUnretainedValue()
            return bridge.handle(type: type, event: event)
        }, userInfo: refcon) else {
            Self.logger.error("Event tap unavailable (Accessibility denied?)")
            return
        }
        tap = port
        let thread = Thread { [weak self] in
            guard let self, let port = self.tap else { return }
            self.runLoop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            CFRunLoopRun()
        }
        thread.name = "Bar27.ClickBridge"
        thread.qualityOfService = .userInteractive
        thread.start()
        self.thread = thread
        Self.logger.info("Event tap active")
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let runLoop { CFRunLoopStop(runLoop) }
        tap = nil
        runLoop = nil
        thread = nil
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // macOS disables a tap that is too slow or on secure input: we turn it back on.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            Self.logger.notice("Event tap re-enabled after \(type == .tapDisabledByTimeout ? "timeout" : "user input", privacy: .public)")
            return Unmanaged.passUnretained(event)
        }
        guard event.getIntegerValueField(.eventSourceUserData) != Self.replayMarker else { return Unmanaged.passUnretained(event) }
        let number = event.getIntegerValueField(.mouseEventNumber)

        if type == .leftMouseUp {
            // We hold ONLY the release of the held press; swallowing any other release
            // would leave the button "pressed" and turn the next movement into a drag.
            let swallow = state.withLock { s -> Bool in
                guard let until = s.heldUntil, ContinuousClock.now < until, s.heldPressNumber == number else {
                    if let until = s.heldUntil, ContinuousClock.now >= until { s.heldUntil = nil; s.heldPressNumber = nil }
                    return false
                }
                s.heldUntil = nil
                s.heldPressNumber = nil
                return true
            }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }

        let location = event.location
        let target = state.withLock { s -> SystemItem? in
            guard s.assertionActive, let item = ClickBridgeRule.target(click: location, systemItems: s.systemItems) else { return nil }
            s.heldPressNumber = number
            s.heldUntil = .now + .seconds(1)
            return item
        }
        guard let target else { return Unmanaged.passUnretained(event) }
        onBridge(location, target)
        return nil
    }

    static func replayClick(at location: CGPoint) {
        let source = CGEventSource(stateID: .hidSystemState)
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: location, mouseButton: .left) else { continue }
            event.setIntegerValueField(.eventSourceUserData, value: replayMarker)
            event.post(tap: .cghidEventTap)
        }
    }
}
