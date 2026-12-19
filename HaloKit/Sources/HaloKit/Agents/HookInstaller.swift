import Foundation
import HaloShared

/// Adds and removes Halo's hooks in Claude Code's and Codex's settings.
///
/// Only entries whose command runs `halo hook --agent …` are touched; everything else in the file,
/// including its key order and indentation, stays as it was. A backup is written before each change.
public struct HookInstaller: Sendable {
    public enum Target: String, CaseIterable, Sendable {
        case claude, codex

        public var displayName: String { self == .claude ? "Claude Code" : "Codex" }

        /// Hook events Halo listens to.
        public var events: [String] {
            switch self {
            case .claude:
                return ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest",
                        "Notification", "Stop", "SessionEnd"]
            case .codex:
                return ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest",
                        "Stop", "SessionEnd"]
            }
        }

        public func settingsURL(home: URL) -> URL {
            switch self {
            case .claude: return home.appendingPathComponent(".claude/settings.json")
            case .codex: return home.appendingPathComponent(".codex/hooks.json")
            }
        }

        var agent: AgentSignal.Agent { self == .claude ? .claude : .codex }
    }

    public let home: URL
    /// Absolute path of the `halo` CLI the hooks should run.
    public let helperPath: String

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, helperPath: String) {
        self.home = home
        self.helperPath = helperPath
    }

    public func command(for target: Target) -> String {
        "\"\(helperPath)\" hook --agent \(target.agent.rawValue)"
    }

    /// True for commands Halo wrote, wherever the app lived when it wrote them.
    public static func isHaloCommand(_ command: String) -> Bool {
        command.range(of: #"halo"?\s+hook\s+--agent\s+(claude|codex)\b"#, options: .regularExpression) != nil
    }

    // MARK: Status

    public enum Status: Equatable, Sendable {
        case notInstalled
        case installed
        /// Hooks exist but point at a different copy of Halo (the app moved).
        case outdated
        case unreadable(String)
    }

    public func status(of target: Target) -> Status {
        let url = target.settingsURL(home: home)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return .notInstalled }
        guard let json = try? OrderedJSON.parse(text) else { return .unreadable("\(url.path) isn't valid JSON") }
        let commands = Self.haloCommands(in: json)
        if commands.isEmpty { return .notInstalled }
        let expected = command(for: target)
        let complete = target.events.allSatisfy { event in
            (json["hooks"]?[event]?.arrayValue ?? []).contains { group in
                (group["hooks"]?.arrayValue ?? []).contains { $0["command"]?.stringValue == expected }
            }
        }
        return complete ? .installed : .outdated
    }

    // MARK: Install / uninstall

    public func install(_ target: Target) throws {
        let url = target.settingsURL(home: home)
        let (original, indent, trailingNewline) = try load(url)
        var json = Self.removingHalo(from: original)
        var hooks = json["hooks"] ?? .object([])
        for event in target.events {
            var groups = hooks[event]?.arrayValue ?? []
            groups.append(.object([
                ("hooks", .array([
                    .object([("type", .string("command")), ("command", .string(command(for: target))), ("timeout", .number("5"))]),
                ])),
            ]))
            hooks[event] = .array(groups)
        }
        json["hooks"] = hooks
        try save(json, to: url, indent: indent, trailingNewline: trailingNewline, original: original)
    }

    public func uninstall(_ target: Target) throws {
        let url = target.settingsURL(home: home)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let (original, indent, trailingNewline) = try load(url)
        let json = Self.removingHalo(from: original)
        guard json != original else { return }
        if target == .codex, json.isEmptyObject {
            // Halo created this file; leave no trace.
            try backup(url)
            try FileManager.default.removeItem(at: url)
            return
        }
        try save(json, to: url, indent: indent, trailingNewline: trailingNewline, original: original)
    }

    // MARK: Helpers

    static func haloCommands(in json: OrderedJSON) -> [String] {
        guard case .object(let events) = json["hooks"] ?? .null else { return [] }
        return events.flatMap { _, groups in
            (groups.arrayValue ?? []).flatMap { group in
                (group["hooks"]?.arrayValue ?? []).compactMap { $0["command"]?.stringValue }.filter(isHaloCommand)
            }
        }
    }

    /// The same document with every Halo hook removed, and any group, event or `hooks` object
    /// that only held Halo hooks removed with it.
    static func removingHalo(from json: OrderedJSON) -> OrderedJSON {
        guard case .object(let events) = json["hooks"] ?? .null else { return json }
        var keptEvents: [(String, OrderedJSON)] = []
        for (event, groupsValue) in events {
            guard let groups = groupsValue.arrayValue else { keptEvents.append((event, groupsValue)); continue }
            var keptGroups: [OrderedJSON] = []
            for group in groups {
                guard let handlers = group["hooks"]?.arrayValue else { keptGroups.append(group); continue }
                let kept = handlers.filter { !isHaloCommand($0["command"]?.stringValue ?? "") }
                if kept.count == handlers.count { keptGroups.append(group); continue }
                if kept.isEmpty { continue }
                var g = group
                g["hooks"] = .array(kept)
                keptGroups.append(g)
            }
            if !keptGroups.isEmpty || groups.isEmpty { keptEvents.append((event, .array(keptGroups))) }
        }
        var out = json
        out["hooks"] = keptEvents.isEmpty ? nil : .object(keptEvents)
        return out
    }

    private func load(_ url: URL) throws -> (OrderedJSON, String, Bool) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return (.object([]), "  ", true) }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return (.object([]), "  ", true) }
        return (try OrderedJSON.parse(text), OrderedJSON.detectIndent(in: text), text.hasSuffix("\n"))
    }

    private func save(_ json: OrderedJSON, to url: URL, indent: String, trailingNewline: Bool, original: OrderedJSON) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) { try backup(url) }
        let text = json.formatted(indent: indent) + (trailingNewline ? "\n" : "")
        try Data(text.utf8).write(to: url, options: .atomic)
    }

    private func backup(_ url: URL) throws {
        let backup = url.appendingPathExtension("halo-backup")
        try? FileManager.default.removeItem(at: backup)
        try FileManager.default.copyItem(at: url, to: backup)
    }
}
