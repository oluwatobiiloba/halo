import Foundation
import Testing
import HaloShared
@testable import HaloKit

/// Records what Halo would write to the logo.
@MainActor
final class FakeLogo: LogoHardware {
    var isSupported = true
    var on = true
    var fade = 0.0
    var curves: [LogoCurve.Kind: LogoCurve] = LogoCurve.appleDefaults
    var onWrites: [Bool] = []
    var curveWrites = 0
    var applyCount = 0
    var clamshell: Bool?

    func setOn(_ on: Bool) { self.on = on; onWrites.append(on) }
    func setFadeDuration(_ seconds: Double) { fade = seconds }
    func setCurve(_ curve: LogoCurve, kind: LogoCurve.Kind) { curves[kind] = curve; curveWrites += 1 }
    func applyCurvesNow() { applyCount += 1 }
    func readState() -> LogoReadout? { LogoReadout(appliedNits: 100, finalNits: 100, displayNits: 100, lux: 0, minNits: 12.5, maxNits: 180) }
    func readCurve(_ kind: LogoCurve.Kind) -> LogoCurve? { curves[kind] }
    func readMode() -> Int? { on ? 2 : 0 }
    func reportClamshell(closed: Bool) { clamshell = closed }

    var brightnessNits: Double { curves[.brightness]!.value(at: 100) }
}

@MainActor
final class CountingSource: LightSource {
    var activations = 0
    var deactivations = 0
    func target(in context: LightContext) -> LightTarget? { context.steady() }
    func activate() { activations += 1 }
    func deactivate() { deactivations += 1 }
}

@MainActor
func makeEngine(base: LightSource? = nil) -> (LightEngine, FakeLogo, () -> Void, (TimeInterval) -> Void) {
    let logo = FakeLogo()
    let defaults = UserDefaults(suiteName: "halo.tests.\(UUID().uuidString)")!
    let driver = LogoDriver(hardware: logo, curves: CurveStore(defaults: defaults))
    var now: TimeInterval = 1000
    let engine = LightEngine(driver: driver, base: base, clock: { now })
    return (engine, logo, { engine.tick() }, { now += $0 })
}

@MainActor
@Suite struct LogoDriverTests {
    @Test func onOffIsImmediateWithFade() {
        let (engine, logo, tick, _) = makeEngine()
        engine.userOff = true
        tick()
        #expect(logo.on == false)
        #expect(logo.fade == LightTarget.off.fade)
        engine.userOff = false
        tick()
        #expect(logo.on == true)
    }

    @Test func brightnessWritesAreRateLimited() {
        let (engine, logo, tick, advance) = makeEngine()
        engine.level = 0.5
        tick()
        let writes = logo.curveWrites
        for i in 0..<10 { engine.level = 0.5 + Double(i) * 0.04; advance(1.0 / 30); tick() }
        #expect(logo.curveWrites == writes, "no write inside the 0.5 s window")
        advance(0.6)
        tick()
        #expect(logo.curveWrites == writes + 1)
        #expect(abs(logo.brightnessNits - LogoScale.nits(forLevel: engine.level)) < 0.01)
    }

    @Test func smallChangesAreIgnored() {
        let (engine, logo, tick, advance) = makeEngine()
        engine.level = 0.5
        tick()
        let writes = logo.curveWrites
        engine.level = 0.505
        advance(1); tick()
        #expect(logo.curveWrites == writes)
    }

    @Test func matchScreenScalesAppleCurve() {
        let (engine, logo, tick, _) = makeEngine()
        engine.matchScreen = true
        engine.level = 0.5
        tick()
        #expect(logo.curves[.brightness] == LogoCurve.appleDefaults[.brightness])
    }

    @Test func restoreWritesAppleCurvesAndOn() {
        let (engine, logo, tick, _) = makeEngine()
        engine.level = 0.2
        tick()
        #expect(logo.curves[.brightness]!.isFlat)
        engine.driver.restoreAppleDefaults(keepOff: false)
        #expect(logo.curves[.brightness] == LogoCurve.appleDefaults[.brightness])
        #expect(logo.on)
        #expect(logo.fade == 0)
        engine.driver.restoreAppleDefaults(keepOff: true)
        #expect(!logo.on)
    }

    @Test func levelScaleRoundTrips() {
        for l in stride(from: 0.0, through: 1.0, by: 0.1) {
            #expect(abs(LogoScale.level(forNits: LogoScale.nits(forLevel: l)) - l) < 1e-9)
        }
        #expect(LogoScale.screenFollowingGain(forLevel: 0.5) == 1)
    }
}

@MainActor
@Suite struct EnginePriorityTests {
    @Test func overlaysBeatBaseAndOffBeatsAll() {
        let (engine, _, _, advance) = makeEngine()
        let call = LoopingPatternSource(pattern: .callFlicker)
        engine.setOverlay(call, for: .call)
        let ctx = { LightContext(level: 0.6, matchScreen: false, now: 0) }

        #expect(engine.resolve(ctx()).1 == .base)
        engine.alerts.enqueue(.notification)
        #expect(engine.resolve(ctx()).1 == .alert)
        call.start()
        #expect(engine.resolve(ctx()).1 == .call)
        engine.userOff = true
        #expect(engine.resolve(ctx()).0 == .off)
        advance(0)
    }

    @Test func alertPlaysThenHandsBack() {
        let (engine, _, tick, advance) = makeEngine()
        engine.alerts.enqueue(.doubleBlink)
        tick()
        #expect(engine.visibleLayer == .alert)
        advance(Pattern.doubleBlink.totalDuration! + 0.05)
        tick()
        #expect(engine.visibleLayer == .base)
    }

    @Test func pausedHoldsSteady() {
        let breathe = BreatheSource()
        let (engine, _, _, _) = makeEngine(base: breathe)
        engine.paused = true
        let (target, layer) = engine.resolve(LightContext(level: 0.6, matchScreen: false, now: 1.0))
        #expect(layer == .base)
        #expect(target?.on == true)
    }

    @Test func switchingModesBackReactivatesThem() {
        let music = CountingSource()
        let steadyMode = CountingSource()
        let (engine, _, _, _) = makeEngine(base: music)
        engine.start()
        #expect(music.activations == 1)
        engine.base = steadyMode
        #expect(music.deactivations == 1)
        #expect(steadyMode.activations == 1)
        engine.base = music
        #expect(music.activations == 2, "returning to a mode must start it again")
        engine.paused = true
        #expect(music.deactivations == 2)
        engine.paused = false
        #expect(music.activations == 3)
        engine.stop()
        #expect(music.deactivations == 3)
        #expect(steadyMode.deactivations == 1)
    }

    @Test func settingSameOverlayTwiceKeepsItActive() {
        let overlay = CountingSource()
        let (engine, _, _, _) = makeEngine()
        engine.start()
        engine.setOverlay(overlay, for: .onAir)
        engine.setOverlay(overlay, for: .onAir)
        #expect(overlay.activations == 1)
        #expect(overlay.deactivations == 0)
        engine.setOverlay(nil, for: .onAir)
        #expect(overlay.deactivations == 1)
        engine.stop()
    }

    @Test func callStopsAfterMaxDuration() {
        let call = LoopingPatternSource(pattern: .callFlicker, maxDuration: 10)
        call.start()
        let ctx = { (t: Double) in LightContext(level: 0.5, matchScreen: false, now: t) }
        #expect(call.target(in: ctx(0)) != nil)
        #expect(call.target(in: ctx(5)) != nil)
        #expect(call.target(in: ctx(11)) == nil)
        #expect(!call.isActive)
    }
}

@MainActor
@Suite struct EffectTests {
    @Test func breathePeriodAndFloor() {
        // Count off→on transitions over 50 s: should be 10 for a 5 s period.
        var transitions: [Double] = []
        var last: Bool?
        for i in 0..<5000 {
            let t = Double(i) * 0.01
            let target = BreatheSource.breath(at: t, period: 5, floorFraction: 0.3, level: 0.6, matchScreen: false)
            if let last, !last, target.on { transitions.append(t) }
            last = target.on
        }
        let gaps = zip(transitions, transitions.dropFirst()).map { $1 - $0 }
        #expect(!gaps.isEmpty)
        #expect(gaps.allSatisfy { abs($0 - 5) <= 0.1 })
        // Never fully dark: it turns back on before the fade-out completes.
        let fade = 5 * 0.45
        let offHold = fade * 0.7
        #expect(offHold < fade)
        #expect(BreatheSource.breath(at: 0, period: 5, floorFraction: 0.3, level: 0.6, matchScreen: false).fade == fade)
    }

    @Test func batteryMapping() {
        var charge = 1.0
        let source = ValueSource(floor: 0.1) { charge }
        let ctx = LightContext(level: 0.8, matchScreen: false, now: 0)
        #expect(abs(source.target(in: ctx)!.level - 0.8) < 1e-9)
        charge = 0.5
        #expect(abs(source.target(in: ctx)!.level - 0.45) < 1e-9)
        charge = 0
        #expect(abs(source.target(in: ctx)!.level - 0.1) < 1e-9)
    }

    @Test func focusTimerPhases() {
        var clock = Date(timeIntervalSince1970: 0)
        let timer = FocusTimer(now: { clock })
        var alerts: [String] = []
        timer.onAlert = { alerts.append($0.name) }
        timer.focusLength = 100
        timer.breakLength = 20
        timer.startFocus()
        let ctx = LightContext(level: 1, matchScreen: false, now: 0)
        #expect(abs(timer.target(in: ctx)!.level - 1) < 1e-9)
        clock += 50
        #expect(abs(timer.target(in: ctx)!.level - 0.575) < 1e-9)
        timer.advance()
        #expect(alerts == [Pattern.focusDone.name])
        if case .rest = timer.phase {} else { Issue.record("expected rest") }
        timer.advance()
        #expect(timer.phase == .idle)
        #expect(timer.target(in: ctx) == nil)
        timer.stop()
    }
}

@MainActor
@Suite struct AgentStateMachineTests {
    func signal(_ e: AgentSignal.Event, _ id: String = "a", _ agent: AgentSignal.Agent = .claude) -> AgentSignal {
        AgentSignal(agent: agent, sessionID: id, event: e)
    }

    @Test func lifecycle() {
        var idle: TimeInterval = 0
        let m = AgentStateMachine(userIdleSeconds: { idle })
        #expect(m.aggregate(now: 0) == nil)
        m.handle(signal(.sessionStart), now: 1)
        #expect(m.aggregate(now: 1) == .waiting)
        m.handle(signal(.promptSubmitted), now: 2)
        #expect(m.aggregate(now: 2) == .working)
        m.handle(signal(.permissionRequest), now: 3)
        #expect(m.aggregate(now: 3) == .needsYou)
        m.handle(signal(.toolFinished), now: 4)
        #expect(m.aggregate(now: 4) == .working)
        idle = 5
        m.handle(signal(.stopped), now: 5)
        #expect(m.aggregate(now: 5) == .waiting, "user is at the keyboard")
        m.handle(signal(.sessionEnd), now: 6)
        #expect(m.aggregate(now: 6) == nil)
    }

    @Test func finishedWhileAwayNeedsYouUntilUserReturns() {
        var idle: TimeInterval = 120
        let m = AgentStateMachine(userIdleSeconds: { idle })
        m.handle(signal(.promptSubmitted), now: 0)
        m.handle(signal(.stopped), now: 10)
        #expect(m.aggregate(now: 10) == .needsYou)
        idle = 0.5
        #expect(m.aggregate(now: 11) == .waiting)
    }

    @Test func priorityAcrossSessionsAndAgents() {
        let m = AgentStateMachine(userIdleSeconds: { 0 })
        m.handle(signal(.sessionStart, "a"), now: 0)
        m.handle(signal(.promptSubmitted, "b", .codex), now: 0)
        #expect(m.aggregate(now: 0) == .working)
        m.handle(signal(.permissionRequest, "a"), now: 1)
        #expect(m.aggregate(now: 1) == .needsYou)
        #expect(m.sessionCount == 2)
    }

    @Test func sessionsExpire() {
        let m = AgentStateMachine(userIdleSeconds: { 0 })
        m.sessionTimeout = 60
        m.handle(signal(.promptSubmitted), now: 0)
        #expect(m.aggregate(now: 30) == .working)
        #expect(m.aggregate(now: 61) == nil)
    }
}

@Suite struct SettingsTests {
    @Test func missingKeysGetDefaults() throws {
        let partial = #"{"mode":"music","level":0.3,"unknownFutureKey":1}"#
        let s = try #require(HaloSettings.decodeMergingDefaults(Data(partial.utf8)))
        #expect(s.mode == .music)
        #expect(s.level == 0.3)
        #expect(s.breathePeriod == 5)
    }

    @Test func badValueKeepsTheRest() throws {
        let bad = #"{"mode":"not-a-mode","level":0.9}"#
        let s = try #require(HaloSettings.decodeMergingDefaults(Data(bad.utf8)))
        #expect(s.mode == .steady)
        #expect(s.level == 0.9)
    }

    @Test func customPatternsWinByName() {
        var s = HaloSettings()
        var mine = Pattern.doubleBlink
        mine.steps = [.init(on: true, hold: 1)]
        s.customPatterns = [mine]
        #expect(s.pattern(named: "Double blink") == mine)
        #expect(s.pattern(named: "Failure") == .failure)
    }
}

@MainActor
@Suite struct CurveStoreTests {
    @Test func ignoresFlatSnapshot() {
        let defaults = UserDefaults(suiteName: "halo.tests.\(UUID().uuidString)")!
        let logo = FakeLogo()
        logo.curves[.brightness] = .flat(40) // Halo's own leftover, not Apple's curve
        let store = CurveStore(defaults: defaults)
        store.captureIfNeeded(from: logo)
        #expect(!store.hasSnapshot)
        #expect(store.appleCurve(.brightness) == LogoCurve.appleDefaults[.brightness])

        logo.curves[.brightness] = LogoCurve(points: [[0, 0], [100, 120], [1000, 900]])
        store.captureIfNeeded(from: logo)
        #expect(store.hasSnapshot)
        #expect(CurveStore(defaults: defaults).appleCurve(.brightness) == logo.curves[.brightness])
    }

    @Test func curveInterpolation() {
        let c = LogoCurve(points: [[0, 0], [10, 100]])
        #expect(c.value(at: 5) == 50)
        #expect(c.value(at: -1) == 0)
        #expect(c.value(at: 20) == 100)
    }
}
