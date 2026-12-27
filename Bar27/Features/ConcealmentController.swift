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
    /// Layout of the active profile.
    private(set) var layout: Layout
    /// Profiles and triggers, as saved.
    private(set) var configuration: Configuration
    /// Apps shown for a moment from the hidden apps panel, whatever their section.
    private(set) var peeked: Set<String> = []
    /// Apps that a trigger currently forces into view.
    private(set) var triggered: Set<String> = []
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
    /// MenuBarAgent process that holds `token`: an assertion dies with it.
    @ObservationIgnored private var tokenAgent: pid_t?
    @ObservationIgnored private var outcomeTask: Task<Void, Never>?
    /// Apps seen with an icon in the bar since launch.
    @ObservationIgnored private var iconOwners: Set<String> = []
    /// Apps whose native switch has no effect: hidden by the assertion instead.
    @ObservationIgnored private var assistedApps: Set<String> = []
    @ObservationIgnored private var agentRestartedAt = Date.distantPast
    @ObservationIgnored private var applyTask: Task<Void, Never>?
    @ObservationIgnored private var pendingApply = false
    @ObservationIgnored private var bridging = false
    @ObservationIgnored private var revealedAt = Date.distantPast
    @ObservationIgnored private var rehideTimer: Timer?
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    @ObservationIgnored private let store: ConfigurationStore
    @ObservationIgnored private var peekedAt = Date.distantPast
    @ObservationIgnored private var peekTimer: Timer?
    @ObservationIgnored private var environment = Environment()
    @ObservationIgnored private var hasEnvironment = false
    @ObservationIgnored private lazy var environmentMonitor = EnvironmentMonitor { [weak self] in self?.environmentChanged($0) }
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

    init(store: ConfigurationStore, selfBundleID: String, demo: Bool = false) {
        self.store = store
        self.selfBundleID = selfBundleID
        self.isDemo = demo
        let defaultName = String(localized: "Default")
        let configuration = demo ? DemoMode.configuration(defaultProfileName: defaultName, secondProfileName: String(localized: "Presentation")) : store.load(defaultProfileName: defaultName)
        self.configuration = configuration
        self.layout = configuration.activeProfile.layout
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
        environmentMonitor.start()
        apply()
        Task { await refreshItems() }
    }

    func stop() {
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        rehideTimer?.invalidate()
        peekTimer?.invalidate()
        backendTimer?.invalidate()
        environmentMonitor.stop()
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
        persist()
        apply()
    }

    /// Writes the current layout into the active profile and saves everything.
    private func persist() {
        configuration.activeProfile.layout = layout
        if isDemo { return }
        do { try store.save(configuration) } catch { lastError = String(localized: "Could not save the layout: \(error.localizedDescription)") }
    }

    // MARK: Peek

    /// Apps of the "Hidden" and "Always hidden" sections that are hidden right now.
    var peekCandidates: [String] {
        layout.sections.keys.filter { !exempt.contains($0) && Self.isConcealed(layout.section(for: $0), in: state) }
    }

    private var exempt: Set<String> { peeked.union(triggered) }

    /// Shows one app for a moment without revealing the rest; it hides again like a reveal does.
    func peek(_ bundleID: String) {
        peeked.insert(bundleID)
        peekedAt = Date()
        logger.info("Peek: \(bundleID, privacy: .public)")
        apply()
        peekTimer?.invalidate()
        peekTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.peekTick() }
        }
    }

    private func peekTick() {
        // "Never" hides a reveal only on demand; a peek has no icon to click, so it always ends.
        let delay = autoRehideDelay > 0 ? autoRehideDelay : 10
        guard Date().timeIntervalSince(peekedAt) >= delay, !MenuState.isMenuOpen, !MenuState.isPointerInMenuBar else { return }
        peekTimer?.invalidate()
        peeked = []
        apply()
    }

    // MARK: Profiles and triggers

    func activateProfile(_ id: UUID) {
        guard id != configuration.activeProfileID, configuration.activate(id) else { return }
        layout = configuration.activeProfile.layout
        // A peek belongs to the layout it was asked in.
        peekTimer?.invalidate()
        peeked = []
        logger.notice("Profile: \(self.configuration.activeProfile.name, privacy: .public)")
        persist()
        apply()
        onStateChange?()
    }

    func addProfile(named name: String) {
        let profile = configuration.addProfile(named: name)
        activateProfile(profile.id)
    }

    func removeProfile(_ id: UUID) {
        guard configuration.removeProfile(id) else { return }
        layout = configuration.activeProfile.layout
        persist()
        apply()
    }

    func updateProfile(_ id: UUID, _ change: (inout Profile) -> Void) {
        let activationChanged = configuration.updateProfile(id, change)
        persist()
        // Not on a rename: typing a name must not switch away from a profile picked by hand.
        if activationChanged { applyAutomaticProfile() }
    }

    var triggers: [Trigger] {
        get { configuration.triggers }
        set {
            guard newValue != configuration.triggers else { return }
            configuration.triggers = newValue
            persist()
            refreshTriggers()
        }
    }

    private func environmentChanged(_ new: Environment) {
        // The first report counts as a change: at launch the profile follows the displays present,
        // with or without an external one.
        let displaysChanged = !hasEnvironment || new.externalDisplay != environment.externalDisplay
        hasEnvironment = true
        environment = new
        // Only a change of displays switches profile: a profile picked by hand stays until then.
        if displaysChanged { applyAutomaticProfile() }
        refreshTriggers()
    }

    private func applyAutomaticProfile() {
        if let id = configuration.automaticProfileID(in: environment) { activateProfile(id) }
    }

    private func refreshTriggers() {
        let shown = Triggers.shownBundleIDs(configuration.triggers, in: environment)
        guard shown != triggered else { return }
        triggered = shown
        logger.info("Triggers show: \(shown.sorted().joined(separator: " "), privacy: .public)")
        apply()
    }

    func refreshItems() async {
        if isDemo { return }
        if let drawn = await MenuBarAgentHost.drawnApps() { iconOwners.formUnion(drawn) }
        lastScan = await ItemProvider.scan()
        refreshSystemFrames()
    }

    /// Apps with an icon, for the lists of the settings. The sweep of the apps can come back empty for a
    /// while (seen on 27.3.1): the apps MenuBarAgent has drawn since launch complete it.
    var appsWithIcon: [(bundleID: String, name: String?)] {
        let scanned = (lastScan?.items ?? []).map { (bundleID: $0.bundleID, name: $0.appName) }
        return scanned + iconOwners.subtracting(scanned.map(\.bundleID)).map { (bundleID: $0, name: nil) }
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
        outcomeTask?.cancel()
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        switch backend {
        case .native:
            if let drawn = await MenuBarAgentHost.drawnApps() { iconOwners.formUnion(drawn) }
            do {
                // In native mode the switch is persistent: also turn off apps that are not running.
                let wanted = Set(layout.exempting(exempt).sections.filter { Self.isConcealed($0.value, in: state) }.keys)
                    .subtracting([selfBundleID, menuBarAgentBundleID])
                let untracked = try NativeAllowListBackend.apply(concealed: wanted)
                lastError = nil
                assistedApps.formIntersection(running)
                // System items (Spotlight…) outside the switch: assertion for them alone, if requested.
                // Apps whose switch has no effect: always.
                let outside = untracked.intersection(running)
                let residue = (concealSystemItems ? outside : []).union(assistedApps.intersection(wanted))
                var assisted = Set<String>()
                if !residue.isEmpty {
                    let residueLayout = Layout(sections: Dictionary(uniqueKeysWithValues: residue.map { ($0, Section.hidden) }))
                    let plan = ConcealmentPlanner.plan(layout: residueLayout, state: .collapsed, runningBundleIDs: running, selfBundleID: selfBundleID)
                    if await applyAssertion(plan) { assisted = residue }
                } else {
                    _ = await applyAssertion(nil)
                }
                unconcealable = outside.union(residue).subtracting(assisted).sorted()
                concealed = wanted.subtracting(untracked).union(assisted).sorted()
                if !unconcealable.isEmpty {
                    logger.notice("Cannot be hidden natively: \(self.unconcealable.joined(separator: " "), privacy: .public)")
                }
                checkOutcome(expected: wanted.subtracting(untracked).intersection(running))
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

    // MARK: Checking the result

    /// The write succeeds even when MenuBarAgent ignores it: look at the bar once it has settled.
    /// Any later `applyOnce` cancels this look and starts its own.
    private func checkOutcome(expected: Set<String>) {
        outcomeTask = Task { [weak self] in
            // Known cause, no need to wait for the evidence.
            if MenuBarAgentHost.isDeaf, let self, canRestartAgent {
                logger.notice("MenuBarAgent is older than cfprefsd and no longer hears changes")
                await restartAgent()
                return
            }
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled, let onBar = await MenuBarAgentHost.drawnApps(), !Task.isCancelled, let self else { return }
            switch NativeOutcomeRule.judge(expected: expected, onBar: onBar, known: iconOwners, assisted: assistedApps, canRestart: canRestartAgent) {
            case .settled(let left):
                logger.info("Outcome checked: \(expected.count) off, still visible: \(left.sorted().joined(separator: " "), privacy: .public)")
                guard !left.isEmpty else { return }
                unconcealable = Set(unconcealable).union(left).sorted()
                concealed.removeAll(where: left.contains)
            case .restartAgent:
                logger.notice("MenuBarAgent ignored the switches")
                await restartAgent()
            case .assist(let left):
                logger.notice("Switch without effect, using the assertion: \(left.sorted().joined(separator: " "), privacy: .public)")
                assistedApps.formUnion(left)
                apply()
            }
        }
    }

    private var canRestartAgent: Bool { Date().timeIntervalSince(agentRestartedAt) > 60 }

    private func restartAgent() async {
        agentRestartedAt = Date()
        // Detached from the look that asked for it: a cancellation must not cut the wait short.
        let restarted = await Task.detached { await MenuBarAgentHost.restart() }.value
        logger.notice("MenuBarAgent restarted: \(restarted)")
        apply()
    }

    /// "Repair the Menu Bar": restarts MenuBarAgent on request and applies the layout again.
    func repair() {
        if isDemo { return }
        assistedApps = []
        Task { await restartAgent() }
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
        let plan = ConcealmentPlanner.plan(layout: layout.exempting(exempt), state: state, runningBundleIDs: running, selfBundleID: selfBundleID)
        guard await applyAssertion(plan) else { return }
        lastError = nil
        concealed = plan?.concealedBundleIDs ?? []
        unconcealable = []
        logger.info("Plan applied: \(self.concealed.joined(separator: ", "), privacy: .public)")
    }

    /// Sets (or lifts, `nil`) the assertion. Returns `false` if it could not be set.
    private func applyAssertion(_ plan: ConcealmentPlan?) async -> Bool {
        let agent = MenuBarAgentHost.pid
        if token != nil, agent != tokenAgent {
            // The agent that held the assertion is gone: set it again on the new one.
            if let token { AssessmentBackend.invalidate(token) }
            token = nil
        }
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
                tokenAgent = agent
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
        outcomeTask?.cancel()
        assistedApps = []
        if let token { AssessmentBackend.invalidate(token) }
        token = nil
        clickBridge.state.withLock { $0.assertionActive = false }
        if NativeAllowListBackend.isAvailable, !NativeAllowListBackend.recorded.isEmpty {
            NativeAllowListBackend.releaseAll()
            // A deaf agent would keep the icons hidden after Bar27 is gone.
            if MenuBarAgentHost.isDeaf, let agent = MenuBarAgentHost.pid { kill(agent, SIGTERM) }
        }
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
        persist()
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
