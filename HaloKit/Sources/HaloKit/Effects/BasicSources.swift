import Foundation

/// Holds the user's brightness.
@MainActor
public final class SteadySource: LightSource {
    public init() {}
    public func target(in context: LightContext) -> LightTarget? { context.steady() }
}

/// Slow fade in and out using the daemon's own on/off fade, which is smooth at any speed.
///
/// The light turns "off" for less time than the fade takes, so it turns back before reaching
/// dark: `floorFraction` of the way down is where it reverses.
@MainActor
public final class BreatheSource: LightSource {
    public var period: TimeInterval
    /// 0 = goes fully dark, 0.5 = reverses halfway down.
    public var floorFraction: Double
    /// Brightness at the top of each breath, as a fraction of the user's level (nil = user's level).
    public var peak: Double?
    private var start: TimeInterval?

    public init(period: TimeInterval = 5, floorFraction: Double = 0.3, peak: Double? = nil) {
        self.period = period
        self.floorFraction = floorFraction
        self.peak = peak
    }

    public func activate() { start = nil }

    public func target(in context: LightContext) -> LightTarget? {
        let t0 = start ?? context.now
        start = t0
        return Self.breath(at: context.now - t0, period: period, floorFraction: floorFraction,
                           level: peak.map { $0 * context.level } ?? context.level, matchScreen: context.matchScreen)
    }

    /// The breath at `elapsed` seconds. Exposed for tests and other sources that pulse.
    public static func breath(at elapsed: TimeInterval, period: TimeInterval, floorFraction: Double,
                              level: Double, matchScreen: Bool) -> LightTarget {
        let fade = period * 0.45
        let offHold = fade * (1 - min(0.9, max(0, floorFraction)))
        let phase = elapsed.truncatingRemainder(dividingBy: period)
        let on = phase >= offHold
        return LightTarget(on: on, level: level, fade: fade, followsScreen: matchScreen)
    }
}

/// Brightness follows a value from 0 to 1 (battery charge, CPU load, loudness),
/// between `floor` and the user's level.
@MainActor
public final class ValueSource: LightSource {
    public var value: () -> Double?
    public var floor: Double
    private let onActivate: () -> Void
    private let onDeactivate: () -> Void

    public init(floor: Double = 0.08, value: @escaping () -> Double?, activate: @escaping () -> Void = {}, deactivate: @escaping () -> Void = {}) {
        self.value = value
        self.floor = floor
        self.onActivate = activate
        self.onDeactivate = deactivate
    }

    public func activate() { onActivate() }
    public func deactivate() { onDeactivate() }

    public func target(in context: LightContext) -> LightTarget? {
        guard let v = value() else { return context.steady() }
        let level = floor + (context.level - floor) * min(1, max(0, v))
        return context.steady(max(floor, level))
    }
}
