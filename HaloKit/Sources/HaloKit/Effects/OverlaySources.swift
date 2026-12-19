import Foundation
import HaloShared

/// Pomodoro-style focus timer: the logo dims across the session, blinks when it's over, then
/// breathes slowly through the break.
@MainActor
public final class FocusTimer: LightSource {
    public enum Phase: Equatable, Sendable {
        case idle
        case focus(start: Date, length: TimeInterval)
        case rest(start: Date, length: TimeInterval)
    }

    public var focusLength: TimeInterval = 25 * 60
    public var breakLength: TimeInterval = 5 * 60
    public private(set) var phase: Phase = .idle
    public var onAlert: ((Pattern) -> Void)?
    public var onChange: (() -> Void)?
    private var timer: Timer?
    private let now: () -> Date

    public init(now: @escaping () -> Date = Date.init) { self.now = now }

    public var isRunning: Bool { phase != .idle }

    public var remaining: TimeInterval? {
        switch phase {
        case .idle: return nil
        case let .focus(start, length), let .rest(start, length): return max(0, length - now().timeIntervalSince(start))
        }
    }

    public func startFocus() {
        phase = .focus(start: now(), length: focusLength)
        schedule()
        onChange?()
    }

    public func stop() {
        phase = .idle
        timer?.invalidate()
        timer = nil
        onChange?()
    }

    /// Moves to the next phase now. Public for tests and for "skip" in the menu.
    public func advance() {
        switch phase {
        case .idle: return
        case .focus:
            onAlert?(.focusDone)
            phase = .rest(start: now(), length: breakLength)
            schedule()
        case .rest:
            onAlert?(.doubleBlink)
            phase = .idle
            timer?.invalidate()
            timer = nil
        }
        onChange?()
    }

    private func schedule() {
        timer?.invalidate()
        guard let remaining else { return }
        let t = Timer(timeInterval: max(0.1, remaining), repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.advance() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    public func target(in context: LightContext) -> LightTarget? {
        switch phase {
        case .idle:
            return nil
        case let .focus(start, length):
            let progress = min(1, max(0, now().timeIntervalSince(start) / max(length, 1)))
            return context.steady(context.level * (1 - 0.85 * progress), fade: 0.5)
        case let .rest(start, _):
            return BreatheSource.breath(at: now().timeIntervalSince(start), period: 8, floorFraction: 0.35,
                                        level: context.level * 0.6, matchScreen: context.matchScreen)
        }
    }
}

/// Charging light: breathes while charging and holds steady once full, like the old MagSafe LED.
/// Only shows while the charger is connected.
@MainActor
public final class ChargingSource: LightSource {
    private let power: PowerMonitor
    public init(power: PowerMonitor) { self.power = power }

    public func target(in context: LightContext) -> LightTarget? {
        let s = power.state
        guard s.hasBattery, s.isPluggedIn else { return nil }
        if s.isCharging && !s.isCharged {
            return BreatheSource.breath(at: context.now, period: 4, floorFraction: 0.45, level: context.level, matchScreen: context.matchScreen)
        }
        return context.steady()
    }
}

/// Sleep light: a slow, dim breath while the lid is closed.
@MainActor
public final class SleepLightSource: LightSource {
    public var lidClosed = false
    public var enabled = false
    private var closedAt: TimeInterval?

    public init() {}

    public func target(in context: LightContext) -> LightTarget? {
        guard enabled, lidClosed else { closedAt = nil; return nil }
        let start = closedAt ?? context.now
        closedAt = start
        return BreatheSource.breath(at: context.now - start, period: 8, floorFraction: 0.15,
                                    level: max(0.15, context.level * 0.4), matchScreen: false)
    }
}

/// On Air: steady and bright while the mic or camera is in use.
@MainActor
public final class OnAirSource: LightSource {
    private let monitor: OnAirMonitor
    public var level = 0.85
    public init(monitor: OnAirMonitor) { self.monitor = monitor }

    public func target(in context: LightContext) -> LightTarget? {
        monitor.isOnAir ? context.steady(max(level, context.level)) : nil
    }
}
