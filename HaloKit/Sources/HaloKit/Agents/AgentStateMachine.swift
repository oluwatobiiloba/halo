import Foundation
import HaloShared

/// Tracks coding-agent sessions from their hook events and boils them down to one state.
@MainActor
public final class AgentStateMachine {
    public enum State: Int, Comparable, Sendable {
        case waiting, working, needsYou
        public static func < (a: State, b: State) -> Bool { a.rawValue < b.rawValue }
    }

    enum NeedsReason { case permission, finishedWhileAway, idlePrompt }

    struct Session {
        var agent: AgentSignal.Agent
        var state: State
        var reason: NeedsReason?
        var lastEvent: TimeInterval
    }

    /// A finished turn counts as "needs you" when the user has been away at least this long.
    public var awayThreshold: TimeInterval = 30
    /// Sessions with no events for this long are forgotten (the terminal was probably closed).
    public var sessionTimeout: TimeInterval = 600

    private var sessions: [String: Session] = [:]
    private let userIdleSeconds: () -> TimeInterval
    public private(set) var stateChangedAt: TimeInterval = 0
    private var lastAggregate: State?

    public init(userIdleSeconds: @escaping () -> TimeInterval) {
        self.userIdleSeconds = userIdleSeconds
    }

    public var sessionCount: Int { sessions.count }

    public func handle(_ signal: AgentSignal, now: TimeInterval) {
        let key = "\(signal.agent.rawValue):\(signal.sessionID)"
        var session = sessions[key] ?? Session(agent: signal.agent, state: .waiting, reason: nil, lastEvent: now)
        session.lastEvent = now
        switch signal.event {
        case .sessionStart:
            session.state = .waiting; session.reason = nil
        case .promptSubmitted, .toolStarted, .toolFinished:
            session.state = .working; session.reason = nil
        case .permissionRequest, .attentionNeeded:
            session.state = .needsYou; session.reason = .permission
        case .idlePrompt:
            session.state = .needsYou; session.reason = .idlePrompt
        case .stopped:
            if userIdleSeconds() >= awayThreshold {
                session.state = .needsYou; session.reason = .finishedWhileAway
            } else {
                session.state = .waiting; session.reason = nil
            }
        case .sessionEnd:
            sessions[key] = nil
            _ = aggregate(now: now)
            return
        case .other:
            break
        }
        sessions[key] = session
        _ = aggregate(now: now)
    }

    /// The combined state (needs you > working > waiting), or nil when no session is alive.
    public func aggregate(now: TimeInterval) -> State? {
        sessions = sessions.filter { now - $0.value.lastEvent < sessionTimeout }
        // Once the user is back, "finished while you were away" has done its job.
        if userIdleSeconds() < 2 {
            for (key, s) in sessions where s.reason == .finishedWhileAway || s.reason == .idlePrompt {
                sessions[key]?.state = .waiting
                sessions[key]?.reason = nil
            }
        }
        let result = sessions.values.map(\.state).max()
        if result != lastAggregate {
            lastAggregate = result
            stateChangedAt = now
        }
        return result
    }
}

/// Shows the agents' combined state on the logo.
@MainActor
public final class AgentSource: LightSource {
    public let machine: AgentStateMachine
    public init(machine: AgentStateMachine) { self.machine = machine }

    public func target(in context: LightContext) -> LightTarget? {
        switch machine.aggregate(now: context.now) {
        case nil:
            return context.steady()
        case .waiting:
            return context.steady(context.level * 0.45)
        case .working:
            return BreatheSource.breath(at: context.now - machine.stateChangedAt, period: 1.4, floorFraction: 0.5,
                                        level: context.level, matchScreen: context.matchScreen)
        case .needsYou:
            var loop = Pattern.doubleBlink
            loop.repeats = 0
            return PatternPlayback(pattern: loop, start: machine.stateChangedAt).target(in: context)
        }
    }
}
