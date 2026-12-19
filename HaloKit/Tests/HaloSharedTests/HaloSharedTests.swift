import Foundation
import Testing
@testable import HaloShared

@Suite struct PatternTests {
    @Test func stepTimingAndEnd() {
        let p = Pattern(name: "t", steps: [.init(on: false, hold: 0.2), .init(on: true, hold: 0.3)], repeats: 2)
        #expect(p.cycleDuration == 0.5)
        #expect(p.totalDuration == 1.0)
        #expect(p.step(at: 0.1)?.on == false)
        #expect(p.step(at: 0.25)?.on == true)
        #expect(p.step(at: 0.6)?.on == false)
        #expect(p.step(at: 1.0) == nil)
    }

    @Test func loopingNeverEnds() {
        var p = Pattern.callFlicker
        p.repeats = 0
        #expect(p.totalDuration == nil)
        #expect(p.step(at: 10_000) != nil)
    }

    @Test func builtInsHaveUniqueNames() {
        let names = Pattern.builtIns.map { $0.name.lowercased() }
        #expect(Set(names).count == names.count)
        #expect(Pattern.builtIn(named: "double BLINK") == .doubleBlink)
    }
}

@Suite struct MorseTests {
    @Test func sos() {
        #expect(Morse.code(for: "SOS") == "... --- ...")
        #expect(Morse.code(for: "hi there") == ".... .. / - .... . .-. .")
    }

    @Test func timing() {
        // "E" = one dot: lead-in gap (3) + dot (1) + tail gap (3) = 7 units.
        let unit = 0.1
        let p = Morse.pattern(for: "e", unit: unit)
        #expect(abs(p.cycleDuration - 7 * unit) < 1e-9)
        #expect(p.steps.filter(\.on).count == 1)
        // "T" = one dash, 3 units on.
        #expect(Morse.pattern(for: "t", unit: unit).steps.first { $0.on }?.hold == 3 * unit)
    }
}

@Suite struct RequestTests {
    @Test func urls() {
        #expect(HaloRequest(url: URL(string: "halo://flash?pattern=Double%20blink")!) == .flash(pattern: "Double blink"))
        #expect(HaloRequest(url: URL(string: "halo://level?value=40")!) == .level(0.4))
        #expect(HaloRequest(url: URL(string: "halo://level?value=0.25")!) == .level(0.25))
        #expect(HaloRequest(url: URL(string: "halo://mode?name=breathe")!) == .mode("breathe"))
        #expect(HaloRequest(url: URL(string: "halo://toggle")!) == .power(.toggle))
        #expect(HaloRequest(url: URL(string: "halo://morse?text=hi")!) == .morse("hi"))
        #expect(HaloRequest(url: URL(string: "halo://nope")!) == nil)
        #expect(HaloRequest(url: URL(string: "https://flash")!) == nil)
    }

    @Test func jsonRoundTrip() throws {
        let requests: [HaloRequest] = [
            .agent(AgentSignal(agent: .codex, sessionID: "abc", event: .working, cwd: "/tmp")),
            .flash(pattern: nil), .play(.doubleBlink), .level(0.3), .power(.off),
            .commandFinished(exitCode: 1, command: "make", seconds: 42), .ping, .morse("sos"),
        ].compactMap { $0 }
        for r in requests {
            let data = try JSONEncoder().encode(r)
            #expect(try JSONDecoder().decode(HaloRequest.self, from: data) == r)
        }
    }
}

private extension AgentSignal.Event { static let working = AgentSignal.Event.toolStarted }

@Suite struct HookPayloadTests {
    func signal(_ json: String, _ agent: AgentSignal.Agent = .claude) -> AgentSignal? {
        AgentSignal.fromHookPayload(Data(json.utf8), agent: agent)
    }

    @Test func claudeEvents() {
        #expect(signal(#"{"session_id":"s","hook_event_name":"UserPromptSubmit","cwd":"/x"}"#)?.event == .promptSubmitted)
        #expect(signal(#"{"session_id":"s","hook_event_name":"PreToolUse","tool_name":"Bash"}"#)?.event == .toolStarted)
        #expect(signal(#"{"session_id":"s","hook_event_name":"Notification","notification_type":"permission_prompt"}"#)?.event == .attentionNeeded)
        #expect(signal(#"{"session_id":"s","hook_event_name":"Notification","notification_type":"idle_prompt"}"#)?.event == .idlePrompt)
        #expect(signal(#"{"session_id":"s","hook_event_name":"Notification","notification_type":"auth_success"}"#)?.event == .other)
        #expect(signal(#"{"session_id":"s","hook_event_name":"Stop"}"#)?.event == .stopped)
        #expect(signal(#"{"session_id":"s","hook_event_name":"SessionEnd"}"#)?.event == .sessionEnd)
        #expect(signal(#"{"session_id":"s","hook_event_name":"Stop"}"#)?.sessionID == "s")
    }

    @Test func codexEvents() {
        let s = signal(#"{"session_id":"c1","hook_event_name":"PermissionRequest","model":"x","turn_id":"t"}"#, .codex)
        #expect(s?.agent == .codex)
        #expect(s?.event == .permissionRequest)
    }

    @Test func garbageIsIgnored() {
        #expect(signal("not json") == nil)
        #expect(signal(#"{"session_id":"s"}"#) == nil)
    }
}
