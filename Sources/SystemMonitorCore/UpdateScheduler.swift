import Foundation

extension UpdateLogic {
    /// True when updates are switched off for the whole app, whatever the setting says: the environment variable
    /// LANES_DISABLE_UPDATES (1, true or yes) or the Info.plist key LanesDisableUpdates (true or 1).
    public static func isHardDisabled(environment: [String: String], infoValue: Any?) -> Bool {
        func truthy(_ s: String) -> Bool { ["1", "true", "yes"].contains(s.lowercased()) }
        if let e = environment["LANES_DISABLE_UPDATES"], truthy(e) { return true }
        if let b = infoValue as? Bool { return b }
        if let s = infoValue as? String { return truthy(s) }
        return false
    }
}

/// Decides when the updater may ask for a check. It owns the timers and nothing else: when `isAllowed`
/// is false it holds no timer and never calls `perform`, so nothing can start a request.
/// `refresh()` must be called whenever the setting changes: it starts the timers when allowed and removes them when not.
@MainActor
public final class UpdateScheduler {
    private let isAllowed: () -> Bool
    private let panelOpen: () -> Bool
    private let lastCheck: () -> Date?
    private let perform: () -> Void
    private let firstDelay: TimeInterval
    private let repeatEvery: TimeInterval
    private var timer: Timer?
    private var first: DispatchWorkItem?

    /// True while any timer or delayed first check exists.
    public var isScheduled: Bool { timer != nil || first != nil }

    public init(firstDelay: TimeInterval = 60, repeatEvery: TimeInterval = 6 * 3600,
                isAllowed: @escaping () -> Bool, panelOpen: @escaping () -> Bool,
                lastCheck: @escaping () -> Date?, perform: @escaping () -> Void) {
        self.firstDelay = firstDelay
        self.repeatEvery = repeatEvery
        self.isAllowed = isAllowed
        self.panelOpen = panelOpen
        self.lastCheck = lastCheck
        self.perform = perform
    }

    /// Start the timers if checks are allowed, remove them if not.
    public func refresh() {
        guard isAllowed() else { stop(); return }
        guard !isScheduled else { return }
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.first = nil; _ = self?.tick() }
        }
        first = item
        DispatchQueue.main.asyncAfter(deadline: .now() + firstDelay, execute: item)
        let t = Timer(timeInterval: repeatEvery, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.tick() }
        }
        t.tolerance = min(3600, repeatEvery / 2)   // lets macOS batch the wake-up
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    public func stop() {
        first?.cancel(); first = nil
        timer?.invalidate(); timer = nil
    }

    /// Asks for a check when one is due. Looks at the setting again itself, so a stale timer cannot start a request.
    @discardableResult
    public func tick(now: Date = Date()) -> Bool {
        guard isAllowed() else { stop(); return false }
        guard UpdateLogic.shouldCheck(now: now, lastCheck: lastCheck(), enabled: true, panelOpen: panelOpen()) else { return false }
        perform()
        return true
    }
}
