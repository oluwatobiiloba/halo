import Foundation
import QuartzCore
import HaloShared

/// Shared inputs every source sees on each frame.
public struct LightContext: Sendable {
    /// The user's brightness, 0...1.
    public var level: Double
    /// "Match screen brightness": levels scale Apple's screen-following curve.
    public var matchScreen: Bool
    public var now: TimeInterval

    public init(level: Double, matchScreen: Bool, now: TimeInterval) {
        self.level = level
        self.matchScreen = matchScreen
        self.now = now
    }

    /// A steady target at `level` (defaults to the user's level).
    public func steady(_ level: Double? = nil, fade: Double = 0.3) -> LightTarget {
        LightTarget(on: true, level: level ?? self.level, fade: fade, followsScreen: matchScreen)
    }
}

/// Anything that can drive the light. Return nil to let the layer below show through.
@MainActor
public protocol LightSource: AnyObject {
    func target(in context: LightContext) -> LightTarget?
    /// Called when the source becomes (in)visible, so audio and monitors only run when needed.
    func activate()
    func deactivate()
}

public extension LightSource {
    func activate() {}
    func deactivate() {}
}

/// Mixes the layers and drives the logo at 30 frames a second.
@MainActor
public final class LightEngine {
    /// Highest priority first. Off (the user's switch) beats all of them.
    public enum Layer: Int, CaseIterable, Comparable, Sendable {
        case call, alert, onAir, focus, lid, charging, base
        public static func < (a: Layer, b: Layer) -> Bool { a.rawValue < b.rawValue }
    }

    public let driver: LogoDriver
    public let alerts = AlertQueue()

    public var level: Double = 0.6
    public var matchScreen = false
    /// The user's Off switch. Persisted by macOS too, so it survives quitting Halo.
    public var userOff = false
    /// Display asleep, screen locked or Low Power Mode: effects pause and the base layer holds steady.
    public var paused = false { didSet { if paused != oldValue { refreshActivation() } } }

    public var base: LightSource { didSet { if base !== oldValue { refreshActivation() } } }
    private var overlays: [Layer: LightSource] = [:]
    private let steady = SteadySource()
    /// Sources that have been activated and not yet deactivated.
    private var active: [ObjectIdentifier: LightSource] = [:]

    public private(set) var visibleLayer: Layer?
    public var onFrame: ((LightTarget?, Layer?) -> Void)?

    private var timer: Timer?
    private let clock: () -> TimeInterval

    public init(driver: LogoDriver, base: LightSource? = nil, clock: @escaping () -> TimeInterval = { CACurrentMediaTime() }) {
        self.driver = driver
        self.base = base ?? SteadySource()
        self.clock = clock
        overlays[.alert] = alerts
    }

    public func setOverlay(_ source: LightSource?, for layer: Layer) {
        precondition(layer != .base && layer != .alert, "use `base` and `alerts`")
        if overlays[layer] === source { return }
        overlays[layer] = source
        refreshActivation()
    }

    public func start() {
        refreshActivation()
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        for source in active.values { source.deactivate() }
        active.removeAll()
    }

    /// Computes and applies one frame. Public for tests.
    public func tick() {
        let context = LightContext(level: level, matchScreen: matchScreen, now: clock())
        let (target, layer) = resolve(context)
        visibleLayer = layer
        if let target { driver.apply(target, now: context.now) }
        onFrame?(target, layer)
    }

    public func resolve(_ context: LightContext) -> (LightTarget?, Layer?) {
        if userOff { return (.off, nil) }
        for layer in Layer.allCases where layer != .base {
            if let source = overlays[layer], let t = source.target(in: context) { return (t, layer) }
        }
        let baseSource = paused ? steady : base
        return (baseSource.target(in: context) ?? context.steady(), .base)
    }

    /// Overlays run all the time (they're cheap and event-driven); the base mode runs unless paused.
    private func refreshActivation() {
        var wanted: [ObjectIdentifier: LightSource] = [:]
        for source in overlays.values { wanted[ObjectIdentifier(source)] = source }
        let baseSource = paused ? steady : base
        wanted[ObjectIdentifier(baseSource)] = baseSource
        for (id, source) in active where wanted[id] == nil {
            source.deactivate()
            active[id] = nil
        }
        for (id, source) in wanted where active[id] == nil {
            source.activate()
            active[id] = source
        }
    }
}

// MARK: - Patterns

/// Plays a pattern from a start time.
public struct PatternPlayback: Sendable {
    public let pattern: Pattern
    public let start: TimeInterval

    public init(pattern: Pattern, start: TimeInterval) {
        self.pattern = pattern
        self.start = start
    }

    public func target(in context: LightContext) -> LightTarget? {
        guard let step = pattern.step(at: context.now - start) else { return nil }
        return LightTarget(on: step.on, level: step.level ?? context.level, fade: step.fade,
                           followsScreen: step.level == nil && context.matchScreen)
    }

    public func isFinished(at now: TimeInterval) -> Bool {
        guard let total = pattern.totalDuration else { return false }
        return now - start >= total
    }
}

/// One-off alerts (notifications, meetings, finished commands, `halo flash`), played one at a time.
@MainActor
public final class AlertQueue: LightSource {
    private var queue: [Pattern] = []
    private var playing: PatternPlayback?
    public var maxQueued = 4

    public init() {}

    public func enqueue(_ pattern: Pattern) {
        guard pattern.totalDuration != nil else { return } // looping patterns belong to a layer, not the queue
        if queue.count >= maxQueued { queue.removeFirst() }
        queue.append(pattern)
    }

    public func clear() {
        queue.removeAll()
        playing = nil
    }

    public var isBusy: Bool { playing != nil || !queue.isEmpty }

    public func target(in context: LightContext) -> LightTarget? {
        if let p = playing, p.isFinished(at: context.now) { playing = nil }
        if playing == nil, !queue.isEmpty {
            playing = PatternPlayback(pattern: queue.removeFirst(), start: context.now)
        }
        return playing?.target(in: context)
    }
}

/// A layer that loops a pattern while `isActive` is true (incoming calls, for example).
@MainActor
public final class LoopingPatternSource: LightSource {
    public var pattern: Pattern
    /// Stop after this many seconds even if nobody switches it off.
    public var maxDuration: TimeInterval
    private var playback: PatternPlayback?
    private var pendingStart = false

    public init(pattern: Pattern, maxDuration: TimeInterval = 45) {
        self.pattern = pattern
        self.maxDuration = maxDuration
    }

    public var isActive: Bool { playback != nil || pendingStart }

    public func start() { pendingStart = true }
    public func stop() { pendingStart = false; playback = nil }

    public func target(in context: LightContext) -> LightTarget? {
        if pendingStart {
            playback = PatternPlayback(pattern: pattern, start: context.now)
            pendingStart = false
        }
        guard let p = playback else { return nil }
        if context.now - p.start > maxDuration || p.isFinished(at: context.now) {
            playback = nil
            return nil
        }
        return p.target(in: context)
    }
}
