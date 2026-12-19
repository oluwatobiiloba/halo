import Foundation

/// What the logo should look like right now.
public struct LightTarget: Equatable, Sendable {
    public var on: Bool
    /// 0...1 (see `LogoScale`).
    public var level: Double
    /// Seconds an on/off change takes.
    public var fade: Double
    /// When true, `level` scales Apple's screen-following curve instead of setting a fixed brightness.
    public var followsScreen: Bool

    public init(on: Bool, level: Double, fade: Double = 0.25, followsScreen: Bool = false) {
        self.on = on
        self.level = min(1, max(0, level))
        self.fade = max(0, fade)
        self.followsScreen = followsScreen
    }

    public static let off = LightTarget(on: false, level: 0, fade: 0.3)
}

/// Turns a stream of `LightTarget`s into as few hardware writes as possible.
///
/// On/off changes are written at once; they're the fast path (a fade inside the daemon).
/// Brightness changes rewrite a curve and nudge CoreBrightness to apply it, which takes about
/// 0.5 s to settle, so they're rate-limited and only sent when the level really changed.
@MainActor
public final class LogoDriver {
    public let hardware: LogoHardware
    private let curves: CurveStore

    /// Minimum seconds between brightness (curve) writes.
    public var minCurveInterval: TimeInterval = 0.5
    /// Level changes smaller than this are ignored.
    public var levelTolerance = 0.015

    private var lastOn: Bool?
    private var lastFade: Double?
    private var lastLevel: Double?
    private var lastFollowsScreen: Bool?
    private var lastCurveWrite: TimeInterval = -.infinity
    private var pending: LightTarget?

    public private(set) var current: LightTarget?

    public init(hardware: LogoHardware, curves: CurveStore) {
        self.hardware = hardware
        self.curves = curves
    }

    public func apply(_ target: LightTarget, now: TimeInterval) {
        guard hardware.isSupported else { return }
        current = target

        // Brightness first, so a light turning on fades in at the right level.
        if needsCurveWrite(for: target) {
            if now - lastCurveWrite >= minCurveInterval {
                writeCurve(for: target, now: now)
            } else {
                pending = target
            }
        } else if let p = pending, now - lastCurveWrite >= minCurveInterval, needsCurveWrite(for: p) {
            writeCurve(for: p, now: now)
        }

        if target.on != lastOn {
            if target.fade != lastFade {
                hardware.setFadeDuration(target.fade)
                lastFade = target.fade
            }
            hardware.setOn(target.on)
            lastOn = target.on
        }
    }

    /// Forget what was written, so the next `apply` writes everything again
    /// (after wake, or after something else may have changed the logo).
    public func invalidate() {
        lastOn = nil
        lastFade = nil
        lastLevel = nil
        lastFollowsScreen = nil
        lastCurveWrite = -.infinity
    }

    /// Puts Apple's own behaviour back: original curves, default fade, and on, unless `keepOff`.
    public func restoreAppleDefaults(keepOff: Bool) {
        guard hardware.isSupported else { return }
        for kind in LogoCurve.Kind.allCases {
            hardware.setCurve(curves.appleCurve(kind), kind: kind)
        }
        hardware.setFadeDuration(0)
        hardware.applyCurvesNow()
        hardware.setOn(!keepOff)
        invalidate()
    }

    /// "Full brightness in any room": lift (or restore) the ambient-light ceiling.
    public func setAllowFullBrightness(_ allow: Bool) {
        guard hardware.isSupported else { return }
        let curve = allow ? LogoCurve.flat(LogoScale.maxNits) : curves.appleCurve(.maxRestriction)
        hardware.setCurve(curve, kind: .maxRestriction)
        hardware.applyCurvesNow()
    }

    private func needsCurveWrite(for target: LightTarget) -> Bool {
        guard let lastLevel, let lastFollowsScreen else { return true }
        return lastFollowsScreen != target.followsScreen || abs(lastLevel - target.level) > levelTolerance
    }

    private func writeCurve(for target: LightTarget, now: TimeInterval) {
        let curve = target.followsScreen
            ? curves.appleCurve(.brightness).scaled(by: LogoScale.screenFollowingGain(forLevel: target.level))
            : LogoCurve.flat(LogoScale.nits(forLevel: target.level))
        hardware.setCurve(curve, kind: .brightness)
        hardware.applyCurvesNow()
        lastLevel = target.level
        lastFollowsScreen = target.followsScreen
        lastCurveWrite = now
        pending = nil
    }
}

/// Keeps a snapshot of this Mac's own (Apple) curves so Halo can always put them back.
@MainActor
public final class CurveStore {
    private let defaults: UserDefaults
    private let key = "appleLogoCurves.v1"
    private var snapshot: [LogoCurve.Kind: LogoCurve] = [:]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode([String: LogoCurve].self, from: data) {
            for (raw, curve) in saved { if let kind = LogoCurve.Kind(rawValue: raw) { snapshot[kind] = curve } }
        }
    }

    public var hasSnapshot: Bool { !snapshot.isEmpty }

    /// Records the curves macOS has now, unless a snapshot exists already. A flat brightness curve
    /// means Halo's own change is still in place (it didn't get to clean up), so it's not recorded.
    public func captureIfNeeded(from hardware: LogoHardware) {
        guard snapshot.isEmpty, hardware.isSupported else { return }
        var captured: [LogoCurve.Kind: LogoCurve] = [:]
        for kind in LogoCurve.Kind.allCases {
            guard let curve = hardware.readCurve(kind), !curve.isFlat else { return }
            captured[kind] = curve
        }
        snapshot = captured
        let encodable = Dictionary(uniqueKeysWithValues: captured.map { ($0.key.rawValue, $0.value) })
        if let data = try? JSONEncoder().encode(encodable) { defaults.set(data, forKey: key) }
    }

    public func appleCurve(_ kind: LogoCurve.Kind) -> LogoCurve {
        snapshot[kind] ?? LogoCurve.appleDefaults[kind]!
    }
}
