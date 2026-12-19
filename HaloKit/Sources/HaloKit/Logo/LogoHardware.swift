import Foundation

/// The lid logo as the rest of Halo sees it. `CoreBrightnessLogo` is the real one; tests use a fake.
@MainActor
public protocol LogoHardware: AnyObject {
    var isSupported: Bool { get }
    /// On (Apple's mode 2) or off (mode 0). Takes effect at once, fading over `setFadeDuration`.
    func setOn(_ on: Bool)
    /// Seconds for the next on/off transition. 0 = Apple's default. Kept in memory by macOS only.
    func setFadeDuration(_ seconds: Double)
    /// Replaces the display-nits → logo-nits curve. Persisted by macOS until changed back.
    func setCurve(_ curve: LogoCurve, kind: LogoCurve.Kind)
    /// Makes macOS re-apply the curves now (otherwise they apply on the next display or light change).
    func applyCurvesNow()
    func readState() -> LogoReadout?
    func readCurve(_ kind: LogoCurve.Kind) -> LogoCurve?
    /// Apple's mode value: 0 = off, 2 = default. nil if unreadable.
    func readMode() -> Int?
    /// Tells CoreBrightness the lid is closed or open. macOS darkens the logo when the lid closes;
    /// reporting "open" keeps it lit. Experimental: verify on each macOS release.
    func reportClamshell(closed: Bool)
}

/// What CoreBrightness reports in `LEPWMState`.
public struct LogoReadout: Sendable, Equatable {
    public var appliedNits: Double
    public var finalNits: Double
    public var displayNits: Double
    public var lux: Double
    public var minNits: Double
    public var maxNits: Double

    public init(appliedNits: Double, finalNits: Double, displayNits: Double, lux: Double, minNits: Double, maxNits: Double) {
        self.appliedNits = appliedNits
        self.finalNits = finalNits
        self.displayNits = displayNits
        self.lux = lux
        self.minNits = minNits
        self.maxNits = maxNits
    }
}

/// A piecewise-linear table of (input, output) points, as CoreBrightness stores it.
public struct LogoCurve: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        /// display nits → logo nits
        case brightness = "LEPWMBrightnessNitsMapping"
        /// ambient lux → highest allowed logo nits
        case maxRestriction = "LEPWMLuxToMaxNitsRestrictionMapping"
        /// ambient lux → lowest allowed logo nits
        case minRestriction = "LEPWMLuxToMinNitsRestrictionMapping"
    }

    public var points: [[Double]]

    public init(points: [[Double]]) { self.points = points }

    /// Same output for every input.
    public static func flat(_ nits: Double) -> LogoCurve { LogoCurve(points: [[0, nits], [3.4e38, nits]]) }

    /// Every output multiplied by `gain` (used to keep Apple's screen-following shape).
    public func scaled(by gain: Double) -> LogoCurve {
        LogoCurve(points: points.map { [$0[0], $0[1] * gain] })
    }

    /// A curve is "flat" when every output is the same, which is what Halo writes for a fixed level.
    /// A flat brightness curve found at launch means Halo didn't get to restore it last time.
    public var isFlat: Bool {
        guard let first = points.first?.last else { return true }
        return points.allSatisfy { ($0.last ?? first) == first }
    }

    public var isWellFormed: Bool { points.count >= 2 && points.allSatisfy { $0.count == 2 } }

    public func value(at x: Double) -> Double {
        guard let first = points.first, first.count == 2 else { return 0 }
        if x <= first[0] { return first[1] }
        for (a, b) in zip(points, points.dropFirst()) where x <= b[0] {
            let span = b[0] - a[0]
            return span <= 0 ? b[1] : a[1] + (b[1] - a[1]) * (x - a[0]) / span
        }
        return points.last?[1] ?? 0
    }

    /// Apple's curves as read from a MacBook Pro (M5 Pro, PROLED XDR, macOS 27.4) before Halo
    /// touched anything. Used only when no snapshot of this Mac's own curves exists.
    public static let appleDefaults: [Kind: LogoCurve] = [
        .brightness: LogoCurve(points: [
            [0, 0], [0.1000000014901161, 12.5], [16.84000015258789, 12.5], [34.11999893188477, 28.6200008392334],
            [50, 45.36999893188477], [69.11000061035156, 65.51999664306641], [140, 150], [300, 300],
            [600, 1000], [3.402823466385289e38, 1000],
        ]),
        .maxRestriction: LogoCurve(points: [[0, 180], [190, 1000], [3.402823e38, 1000]]),
        .minRestriction: LogoCurve(points: [[0, 12.5], [190, 150], [560, 300], [1350, 1000], [3.402823e38, 1000]]),
    ]
}

/// How a 0...1 brightness maps to logo nits. Perceptual (logarithmic) between the dimmest level
/// the hardware shows in the dark and its maximum; macOS still clamps by ambient light.
public enum LogoScale {
    public static let minNits = 12.5
    public static let maxNits = 1000.0

    public static func nits(forLevel level: Double) -> Double {
        let l = min(1, max(0, level))
        return minNits * pow(maxNits / minNits, l)
    }

    public static func level(forNits nits: Double) -> Double {
        guard nits > minNits else { return 0 }
        return min(1, log(nits / minNits) / log(maxNits / minNits))
    }

    /// Gain applied to Apple's curve when "Match screen brightness" is on: 0.5 = Apple's own level,
    /// 0 = a quarter of it, 1 = four times it.
    public static func screenFollowingGain(forLevel level: Double) -> Double {
        pow(2, (min(1, max(0, level)) - 0.5) * 4)
    }
}
