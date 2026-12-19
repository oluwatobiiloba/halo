import Foundation
import Testing
@testable import HaloKit

@Suite struct HookInstallerTests {
    let helper = "/Applications/Halo.app/Contents/Helpers/halo"

    func tempHome() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("halo-home-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        return url
    }

    /// A settings file as Claude Code writes it (JSON.stringify with 2 spaces), with someone
    /// else's hook and non-ASCII text that must survive untouched.
    let claudeFixture = """
    {
      "model": "opus",
      "permissions": {
        "allow": [
          "Bash(git status)",
          "Read(~/notes/café.md)"
        ],
        "deny": []
      },
      "hooks": {
        "Stop": [
          {
            "matcher": "",
            "hooks": [
              {
                "type": "command",
                "command": "say \\"done\\""
              }
            ]
          }
        ]
      },
      "statusLine": {
        "type": "command",
        "command": "~/bin/status.sh",
        "padding": 0
      },
      "cleanupPeriodDays": 30
    }

    """

    @Test func connectThenDisconnectRestoresExactBytes() throws {
        let home = try tempHome()
        let url = home.appendingPathComponent(".claude/settings.json")
        try claudeFixture.write(to: url, atomically: true, encoding: .utf8)
        let installer = HookInstaller(home: home, helperPath: helper)

        try installer.install(.claude)
        let installed = try String(contentsOf: url, encoding: .utf8)
        #expect(installer.status(of: .claude) == .installed)
        #expect(installed.contains(#"say \"done\""#), "someone else's hook stays")
        #expect(installed.contains("café"))
        // Valid JSON for any reader, with every event present.
        let parsed = try JSONSerialization.jsonObject(with: Data(installed.utf8)) as? [String: Any]
        let hooks = parsed?["hooks"] as? [String: Any]
        for event in HookInstaller.Target.claude.events { #expect(hooks?[event] != nil, "\(event)") }
        #expect(FileManager.default.fileExists(atPath: url.path + ".halo-backup"))

        try installer.uninstall(.claude)
        #expect(try String(contentsOf: url, encoding: .utf8) == claudeFixture)
        #expect(installer.status(of: .claude) == .notInstalled)
    }

    @Test func installTwiceDoesNotDuplicate() throws {
        let home = try tempHome()
        let installer = HookInstaller(home: home, helperPath: helper)
        try installer.install(.claude)
        try installer.install(.claude)
        let text = try String(contentsOf: HookInstaller.Target.claude.settingsURL(home: home), encoding: .utf8)
        let count = text.components(separatedBy: "hook --agent claude").count - 1
        #expect(count == HookInstaller.Target.claude.events.count)
    }

    @Test func movedAppIsOutdatedAndReinstallReplaces() throws {
        let home = try tempHome()
        try HookInstaller(home: home, helperPath: "/Users/x/Downloads/Halo.app/Contents/Helpers/halo").install(.claude)
        let installer = HookInstaller(home: home, helperPath: helper)
        #expect(installer.status(of: .claude) == .outdated)
        try installer.install(.claude)
        let text = try String(contentsOf: HookInstaller.Target.claude.settingsURL(home: home), encoding: .utf8)
        #expect(!text.contains("Downloads"))
        #expect(installer.status(of: .claude) == .installed)
    }

    @Test func codexFileIsCreatedAndRemoved() throws {
        let home = try tempHome()
        let installer = HookInstaller(home: home, helperPath: helper)
        let url = HookInstaller.Target.codex.settingsURL(home: home)
        try installer.install(.codex)
        #expect(FileManager.default.fileExists(atPath: url.path))
        let parsed = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let hooks = parsed?["hooks"] as? [String: Any]
        #expect(hooks?["Notification"] == nil, "Codex has no Notification event")
        #expect(hooks?["PermissionRequest"] != nil)
        try installer.uninstall(.codex)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func invalidJSONIsReportedNotOverwritten() throws {
        let home = try tempHome()
        let url = HookInstaller.Target.claude.settingsURL(home: home)
        try "{ not json".write(to: url, atomically: true, encoding: .utf8)
        let installer = HookInstaller(home: home, helperPath: helper)
        if case .unreadable = installer.status(of: .claude) {} else { Issue.record("expected unreadable") }
        #expect(throws: (any Error).self) { try installer.install(.claude) }
        #expect(try String(contentsOf: url, encoding: .utf8) == "{ not json")
    }

    @Test func recognisesHaloCommands() {
        #expect(HookInstaller.isHaloCommand(#""/Applications/Halo.app/Contents/Helpers/halo" hook --agent claude"#))
        #expect(HookInstaller.isHaloCommand("halo hook --agent codex"))
        #expect(!HookInstaller.isHaloCommand("say halo"))
        #expect(!HookInstaller.isHaloCommand("~/bin/notify.sh"))
    }
}

@Suite struct OrderedJSONTests {
    @Test func roundTripsStringifyFormatting() throws {
        let text = """
        {
          "a": 1,
          "z": [
            true,
            null,
            -2.5e3,
            "\\u00e9\\n\\t\\"q\\""
          ],
          "m": {},
          "e": []
        }
        """
        let value = try OrderedJSON.parse(text)
        #expect(value.formatted() == text.replacingOccurrences(of: "\\u00e9", with: "é"))
        #expect(OrderedJSON.detectIndent(in: text) == "  ")
    }

    @Test func keepsKeyOrder() throws {
        let value = try OrderedJSON.parse(#"{"b":1,"a":2,"c":3}"#)
        guard case .object(let pairs) = value else { Issue.record("not an object"); return }
        #expect(pairs.map(\.0) == ["b", "a", "c"])
    }

    @Test func surrogatePairs() throws {
        let value = try OrderedJSON.parse(#""\ud83d\ude00""#)
        #expect(value == .string("😀"))
    }
}
