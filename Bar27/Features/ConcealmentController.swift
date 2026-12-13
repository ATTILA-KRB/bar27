import AppKit
import Bar27Core
import Observation
import OSLog

/// Concealment method actually in use.
enum HidingBackend: String, CaseIterable {
    /// Native "Allow in the menu bar" switch: clean, system clicks intact,
    /// but requires Full Disk Access (protected Control Center container, no prompt).
    case native
    /// "Assessment mode" assertion: no extra permission, system clicks relayed.
    case assessment
}

/// Translates layout + reveal state into concealment, and keeps it up to date.
@MainActor
@Observable
final class ConcealmentController {
    private(set) var state: RevealState = .collapsed
    private(set) var layout: Layout
    private(set) var lastScan: ItemProvider.Scan?
    private(set) var concealed: [String] = []
    /// Apps to hide, running, that the native switch cannot turn off (system items
    /// such as Spotlight, or an icon not yet tracked by MenuBarAgent): they stay visible.
    private(set) var unconcealable: [String] = []
    private(set) var lastError: String?
    private(set) var backend: HidingBackend = .assessment
    private(set) var bridgedClicks = 0

    /// User preference; `nil` = automatic (native if accessible).
    var preferredBackend: HidingBackend? {
        didSet {
            UserDefaults.standard.set(preferredBackend?.rawValue, forKey: Keys.backend)
            switchBackendIfNeeded()
        }
    }

    /// Reveal when hovering an empty area of the bar.
    var revealOnHover: Bool {
        didSet {
            UserDefaults.standard.set(revealOnHover, forKey: Keys.revealOnHover)
            revealOnHover ? hoverRevealer.start() : hoverRevealer.stop()
        }
    }

    /// In native mode, also hide system items outside the switch (Spotlight…) via the assertion.
    /// Cost: system clicks are relayed while the assertion holds (Bar27's icon stays, verified 2026-11-15).
    var concealSystemItems: Bool {
        didSet {
            UserDefaults.standard.set(concealSystemItems, forKey: Keys.concealSystemItems)
            apply()
        }
    }

    /// Re-hide delay after a reveal (s); 0 = never.
    var autoRehideDelay: TimeInterval {
        didSet { UserDefaults.standard.set(autoRehideDelay, forKey: Keys.autoRehide) }
    }

    @ObservationIgnored var onStateChange: (() -> Void)?

    @ObservationIgnored private var token: ConcealmentToken?
    @ObservationIgnored private var applyTask: Task<Void, Never>?
    @ObservationIgnored private var pendingApply = false
    @ObservationIgnored private var bridging = false
    @ObservationIgnored private var revealedAt = Date.distantPast
    @ObservationIgnored private var rehideTimer: Timer?
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    @ObservationIgnored private let store: LayoutStore
    @ObservationIgnored private let selfBundleID: String
    @ObservationIgnored private let logger = Logger(category: "ConcealmentController")
    @ObservationIgnored private var backendTimer: Timer?
    /// Native write failed although reading works: stay on the fallback until relaunch,
    /// otherwise the periodic check would switch back to native and fail in a loop.
    @ObservationIgnored private var nativeWriteFailed = false
    @ObservationIgnored private lazy var hoverRevealer = HoverRevealer { [weak self] in
        guard let self, self.state == .collapsed else { return }
        self.set(.revealed)
    }
    @ObservationIgnored private(set) lazy var clickBridge = ClickBridge { [weak self] location, item in
        Task { @MainActor in await self?.bridgeClick(at: location, item: item) }
    }

    private enum Keys {
        static let backend = "HidingBackend"
        static let autoRehide = "AutoRehideDelay"
        static let revealOnHover = "RevealOnHover"
        static let concealSystemItems = "ConcealSystemItems"
    }

    /// Demo mode: fake data, nothing is read, hidden or saved.
    let isDemo: Bool

    init(store: LayoutStore, selfBundleID: String, demo: Bool = false) {
        self.store = store
        self.selfBundleID = selfBundleID
        self.isDemo = demo
        self.layout = demo ? DemoMode.layout : store.load()
        self.preferredBackend = UserDefaults.standard.string(forKey: Keys.backend).flatMap(HidingBackend.init(rawValue:))
        // `double(forKey:)` also converts strings from the arguments domain (`-AutoRehideDelay 3`).
        self.revealOnHover = UserDefaults.standard.object(forKey: Keys.revealOnHover) == nil ? true : UserDefaults.standard.bool(forKey: Keys.revealOnHover)
        self.concealSystemItems = UserDefaults.standard.bool(forKey: Keys.concealSystemItems)
        self.autoRehideDelay = UserDefaults.standard.object(forKey: Keys.autoRehide) == nil ? 10 : UserDefaults.standard.double(forKey: Keys.autoRehide)
    }

    // MARK: Lifecycle

    func start() {
        if isDemo { return }
        // A previous crash may have left apps turned off: turn them back on first.
        if NativeAllowListBackend.isAvailable { NativeAllowListBackend.releaseAll() }
        backend = resolvedBackend()
        logger.info("Backend: \(self.backend.rawValue, privacy: .public)")

        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.didLaunchApplicationNotification) { controller in
            controller.apply()
            // In native mode, an app is only tracked by MenuBarAgent once its icon has been created.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak controller] in controller?.apply() }
        }
        observe(workspace, NSWorkspace.didTerminateApplicationNotification) { $0.apply() }
        observe(.default, NSApplication.didChangeScreenParametersNotification) { $0.refreshSystemFrames() }
        // `-DisableClickBridge YES`: negative control for scripts/verify-click-bridge.sh.
        if !UserDefaults.standard.bool(forKey: "DisableClickBridge") { clickBridge.start() }
        if revealOnHover { hoverRevealer.start() }
        // Full Disk Access granted (or revoked) midway: switch method without relaunching.
        backendTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.switchBackendIfNeeded() }
        }
        apply()
        Task { await refreshItems() }
    }

    func stop() {
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        rehideTimer?.invalidate()
        backendTimer?.invalidate()
        hoverRevealer.stop()
        clickBridge.stop()
        releaseEverything()
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ body: @escaping @MainActor (ConcealmentController) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { body(self) } }
        }
        observers.append((center, token))
    }

    // MARK: Actions

    func toggle() {
        set(state == .collapsed ? .revealed : .collapsed)
    }

    func set(_ newState: RevealState) {
        guard newState != state else { return }
        state = newState
        if newState == .revealed {
            revealedAt = Date()
            scheduleRehide()
        }
        apply()
        onStateChange?()
    }

    func assign(_ bundleIDs: some Sequence<String>, to section: Section) {
        layout.assign(bundleIDs, to: section)
        if isDemo { return }
        do { try store.save(layout) } catch { lastError = String(localized: "Could not save the layout: \(error.localizedDescription)") }
        apply()
    }

    func refreshItems() async {
        if isDemo { return }
        lastScan = await ItemProvider.scan()
        refreshSystemFrames()
    }

    var nativeAvailable: Bool { NativeAllowListBackend.isAvailable }

    // MARK: Applying the plan

    /// Recomputes the plan and applies it. Calls close together are coalesced.
    func apply() {
        if isDemo { return }
        if applyTask != nil {
            pendingApply = true
            return
        }
        applyTask = Task { [weak self] in
            guard let self else { return }
            repeat {
                pendingApply = false
                await applyOnce()
            } while pendingApply
            applyTask = nil
        }
    }

    private func applyOnce() async {
        // During a relay the assertion is deliberately lifted; bridgeClick calls apply() again.
        guard !bridging else { return }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        switch backend {
        case .native:
            do {
                // In native mode the switch is persistent: also turn off apps that are not running.
                let wanted = Set(layout.sections.filter { Self.isConcealed($0.value, in: state) }.keys)
                    .subtracting([selfBundleID, menuBarAgentBundleID])
                let untracked = try NativeAllowListBackend.apply(concealed: wanted)
                lastError = nil
                let residue = untracked.intersection(running)
                // System items (Spotlight…) outside the switch: assertion for them alone, if requested.
                var assisted = Set<String>()
                if concealSystemItems, !residue.isEmpty {
                    let residueLayout = Layout(sections: Dictionary(uniqueKeysWithValues: residue.map { ($0, Section.hidden) }))
                    let plan = ConcealmentPlanner.plan(layout: residueLayout, state: .collapsed, runningBundleIDs: running, selfBundleID: selfBundleID)
                    if await applyAssertion(plan) { assisted = residue }
                } else {
                    _ = await applyAssertion(nil)
                }
                unconcealable = residue.subtracting(assisted).sorted()
                concealed = wanted.subtracting(untracked).union(assisted).sorted()
                if !unconcealable.isEmpty {
                    logger.notice("Cannot be hidden natively: \(self.unconcealable.joined(separator: " "), privacy: .public)")
                }
            } catch {
                lastError = String(describing: error)
                logger.error("Native hiding failed, falling back to the assertion: \(String(describing: error), privacy: .public)")
                nativeWriteFailed = true
                backend = .assessment
                await applyFullAssertion(running: running)
            }
        case .assessment:
            await applyFullAssertion(running: running)
        }
        // System items move when apps appear/disappear, including via the native switch
        // without an assertion change: stale frames = clicks wrongly relayed or lost.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.refreshSystemFrames() }
    }

    private static func isConcealed(_ section: Section, in state: RevealState) -> Bool {
        switch state {
        case .collapsed: section != .visible
        case .revealed: section == .alwaysHidden
        case .revealedAll: false
        }
    }

    /// Fallback method only: the assertion carries the whole layout.
    private func applyFullAssertion(running: Set<String>) async {
        let plan = ConcealmentPlanner.plan(layout: layout, state: state, runningBundleIDs: running, selfBundleID: selfBundleID)
        guard await applyAssertion(plan) else { return }
        lastError = nil
        concealed = plan?.concealedBundleIDs ?? []
        unconcealable = []
        logger.info("Plan applied: \(self.concealed.joined(separator: ", "), privacy: .public)")
    }

    /// Sets (or lifts, `nil`) the assertion. Returns `false` if it could not be set.
    private func applyAssertion(_ plan: ConcealmentPlan?) async -> Bool {
        guard plan?.allowedBundleIDs != token?.allowedBundleIDs else { return true }
        let previous = token
        if let plan {
            guard AssessmentBackend.isAvailable else {
                lastError = String(localized: "Hiding unavailable (MenuBarClientCore missing)")
                return false
            }
            do {
                // New assertion active BEFORE releasing the old one: no flicker.
                token = try await AssessmentBackend.activate(allowedBundleIDs: plan.allowedBundleIDs)
            } catch {
                lastError = String(describing: error)
                return false
            }
        } else {
            token = nil
        }
        if let previous { AssessmentBackend.invalidate(previous) }
        let active = token != nil
        clickBridge.state.withLock { $0.assertionActive = active }
        return true
    }

    private func releaseEverything() {
        if let token { AssessmentBackend.invalidate(token) }
        token = nil
        clickBridge.state.withLock { $0.assertionActive = false }
        if NativeAllowListBackend.isAvailable { NativeAllowListBackend.releaseAll() }
        concealed = []
        unconcealable = []
    }

    private func resolvedBackend() -> HidingBackend {
        switch preferredBackend {
        case .assessment: .assessment
        case .native, nil: !nativeWriteFailed && NativeAllowListBackend.isAvailable ? .native : .assessment
        }
    }

    /// Puts everything back to "visible".
    func resetLayout() {
        layout = isDemo ? DemoMode.layout : Layout()
        if isDemo { return }
        do { try store.save(layout) } catch { lastError = String(localized: "Could not save the layout: \(error.localizedDescription)") }
        apply()
    }

    func switchBackendIfNeeded() {
        let next = resolvedBackend()
        guard next != backend else { return }
        logger.notice("Method: \(self.backend.rawValue, privacy: .public) → \(next.rawValue, privacy: .public)")
        releaseEverything()
        backend = next
        apply()
    }

    private func refreshSystemFrames() {
        let bridge = clickBridge
        Task.detached {
            let items = ItemProvider.systemItems()
            bridge.state.withLock { $0.systemItems = items }
        }
    }

    // MARK: Click relay (assertion only)

    /// Ice measurements (macOS 27.0, 16 trials): 40 ms lift → 6 lost clicks, 60 ms → 1,
    /// 80–120 ms → 0. 120 ms keeps a margin and finishes before the panel appears (~166 ms).
    static var liftDuration: Duration {
        let stored = UserDefaults.standard.integer(forKey: "ClickLiftMilliseconds")
        return .milliseconds(stored > 0 ? min(max(stored, 30), 2000) : 120)
    }

    private func bridgeClick(at location: CGPoint, item: SystemItem) async {
        let start = ContinuousClock.now
        let name = item.identifier ?? "?"
        // 1. AXPress: nothing is lifted, the bar does not move (no flash or shift).
        if ClickBridgeRule.canPress(item), let identifier = item.identifier,
           await Task.detached(operation: { ItemProvider.pressSystemItem(identifier) }).value {
            bridgedClicks += 1
            logger.info("Click relayed by AXPress (\(name, privacy: .public)) in \(String(describing: start.duration(to: .now)), privacy: .public)")
            return
        }
        // 2. Lift + replay (clock, or AXPress refused).
        guard let current = token, !bridging else {
            ClickBridge.replayClick(at: location)
            return
        }
        bridging = true
        let before = clickBridge.state.withLock { $0.systemItems }
        AssessmentBackend.invalidate(current)
        token = nil
        clickBridge.state.withLock { $0.assertionActive = false }
        // MenuBarAgent ignores a click that arrives before the lift takes effect (≥ 30 ms). The lift
        // re-shows what the assertion was hiding and shifts AND renumbers the system items:
        // we replay on the item found again by identifier, once the bar has stabilized, not at the
        // original coordinates or rank.
        let target = await Self.relocatedClick(location, item: item, before: before)
        ClickBridge.replayClick(at: target)
        try? await Task.sleep(for: Self.liftDuration)
        bridging = false
        bridgedClicks += 1
        let shift = Int(target.x - location.x)
        logger.info("Click relayed by lift (\(name, privacy: .public), shift \(shift) pt), lift \(String(describing: start.duration(to: .now)), privacy: .public)")
        apply()
    }

    /// Waits for the bar to recompose after the lift, then maps the click into the item's new
    /// frame. Measured (27.0.1): recomposition (Spotlight, "Now Playing"…) happens
    /// 90 to 340 ms after the lift; a click replayed during that time is often lost. Stable =
    /// two identical readings after a change; 450 ms cap if nothing moves.
    private static func relocatedClick(_ location: CGPoint, item: SystemItem, before: [SystemItem]) async -> CGPoint {
        let deadline = ContinuousClock.now + .milliseconds(450)
        var previous = before
        var changed = false
        var current = item.frame
        try? await Task.sleep(for: .milliseconds(30))
        while ContinuousClock.now < deadline {
            let items = await Task.detached { ItemProvider.systemItems() }.value
            if let frame = ClickBridgeRule.relocate(item, in: items) { current = frame }
            if changed && items == previous { break }
            if items != before { changed = true }
            previous = items
            try? await Task.sleep(for: .milliseconds(15))
        }
        return ClickBridgeRule.replayPoint(click: location, from: item.frame, to: current)
    }

    // MARK: Automatic re-hide

    private func scheduleRehide() {
        rehideTimer?.invalidate()
        guard autoRehideDelay > 0 else { return }
        rehideTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.rehideTick() }
        }
    }

    private func rehideTick() {
        guard state == .revealed else { rehideTimer?.invalidate(); return }
        let elapsed = Date().timeIntervalSince(revealedAt)
        let menuOpen = MenuState.isMenuOpen, pointer = MenuState.isPointerInMenuBar
        if elapsed >= autoRehideDelay, menuOpen || pointer {
            logger.debug("Rehide deferred: menu=\(menuOpen) pointer=\(pointer)")
        }
        if AutoRehideRule.shouldRehide(state: state, elapsed: elapsed, delay: autoRehideDelay, menuOpen: menuOpen, pointerInMenuBar: pointer) {
            rehideTimer?.invalidate()
            set(.collapsed)
        }
    }
}
