import Foundation

/// A message to the running Halo app, sent by the `halo` CLI (agent hooks, shell hooks, scripts)
/// or produced from a `halo://` URL. Sent as one line of JSON over a Unix socket.
public enum HaloRequest: Codable, Sendable, Equatable {
    case agent(AgentSignal)
    /// Play a built-in or saved pattern by name; nil = the default notification pattern.
    case flash(pattern: String?)
    case play(Pattern)
    case morse(String)
    /// Base brightness 0...1.
    case level(Double)
    case mode(String)
    case power(Power)
    case commandFinished(exitCode: Int32, command: String?, seconds: Double?)
    case ping

    public enum Power: String, Codable, Sendable { case on, off, toggle }
}

/// One event from a coding agent's hook.
public struct AgentSignal: Codable, Sendable, Equatable {
    public enum Agent: String, Codable, Sendable, CaseIterable { case claude, codex }

    public enum Event: String, Codable, Sendable {
        case sessionStart, promptSubmitted, toolStarted, toolFinished, permissionRequest
        case attentionNeeded, idlePrompt, stopped, sessionEnd, other
    }

    public var agent: Agent
    public var sessionID: String
    public var event: Event
    public var cwd: String?

    public init(agent: Agent, sessionID: String, event: Event, cwd: String? = nil) {
        self.agent = agent
        self.sessionID = sessionID
        self.event = event
        self.cwd = cwd
    }

    /// Maps the JSON a Claude Code or Codex hook receives on stdin to a signal.
    /// Both agents use `session_id`, `hook_event_name` and `cwd`; Claude Code's `Notification`
    /// adds `notification_type`.
    public static func fromHookPayload(_ data: Data, agent: Agent) -> AgentSignal? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = object["hook_event_name"] as? String else { return nil }
        let session = (object["session_id"] as? String) ?? "default"
        let cwd = object["cwd"] as? String
        let event: Event
        switch name {
        case "SessionStart": event = .sessionStart
        case "UserPromptSubmit": event = .promptSubmitted
        case "PreToolUse", "SubagentStart", "PreCompact": event = .toolStarted
        case "PostToolUse", "PostToolUseFailure", "PostToolBatch", "SubagentStop", "PostCompact": event = .toolFinished
        case "PermissionRequest", "Elicitation": event = .permissionRequest
        case "Notification":
            switch object["notification_type"] as? String {
            case "permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input": event = .attentionNeeded
            case "idle_prompt": event = .idlePrompt
            default: event = .other
            }
        case "Stop", "StopFailure", "Interrupt": event = .stopped
        case "SessionEnd": event = .sessionEnd
        default: event = .other
        }
        return AgentSignal(agent: agent, sessionID: session, event: event, cwd: cwd)
    }
}

public extension HaloRequest {
    /// Parses `halo://flash?pattern=…`, `halo://level?value=0.4`, `halo://mode?name=breathe`,
    /// `halo://on`, `halo://off`, `halo://toggle`, `halo://morse?text=…`.
    init?(url: URL) {
        guard url.scheme?.lowercased() == "halo" else { return nil }
        let command = (url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))).lowercased()
        let query = Dictionary(
            (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name.lowercased(), $0.value ?? "") },
            uniquingKeysWith: { _, last in last }
        )
        switch command {
        case "flash": self = .flash(pattern: query["pattern"])
        case "morse": guard let text = query["text"], !text.isEmpty else { return nil }; self = .morse(text)
        case "level", "brightness":
            guard let v = query["value"].flatMap(Double.init) else { return nil }
            self = .level(v > 1 ? v / 100 : v)
        case "mode": guard let name = query["name"] else { return nil }; self = .mode(name)
        case "on": self = .power(.on)
        case "off": self = .power(.off)
        case "toggle": self = .power(.toggle)
        default: return nil
        }
    }
}
