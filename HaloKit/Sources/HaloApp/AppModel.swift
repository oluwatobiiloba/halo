import SwiftUI
import QuartzCore
import ServiceManagement
import HaloKit
import HaloShared

/// Owns the engine, every monitor and the settings, and keeps them in step.
@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    var settings: HaloSettings {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            apply(previous: oldValue)
        }
    }

    // UI state
    var errorMessage: String?
    var visibleLayer: LightEngine.Layer?
    var agentState: AgentStateMachine.State?
    var agentSessions = 0
    var hookStatus: [HookInstaller.Target: HookInstaller.Status] = [:]
    var accessibilityTrusted = NotificationWatcher.isTrusted
    var calendarAccess = MeetingWatcher.hasAccess
    var onAir = false
    var lidClosed = false
    var focusPhase: FocusTimer.Phase = .idle
    var nextMeeting: (title: String, start: Date)?
    /// Why effects are holding a steady glow, if they are.
    var pauseReason: String?

    /// The Settings page on show; the menu can open Settings at a page.
    var settingsPage: SettingsPage = .modes

    // Hardware and engine
    @ObservationIgnored let live = LivePreview()
    @ObservationIgnored let logo = CoreBrightnessLogo()
    @ObservationIgnored let curves = CurveStore()
    @ObservationIgnored let driver: LogoDriver
    @ObservationIgnored let engine: LightEngine

    // Sources
    @ObservationIgnored let steady = SteadySource()
    @ObservationIgnored let breathe = BreatheSource()
    @ObservationIgnored let music = MusicSource()
    @ObservationIgnored let mic = MicSource()
    @ObservationIgnored let agents = AgentStateMachine(userIdleSeconds: UserIdle.seconds)
    @ObservationIgnored lazy var agentSource = AgentSource(machine: agents)
    @ObservationIgnored lazy var batterySource = ValueSource(floor: 0.06) { [unowned self] in power.state.hasBattery ? power.state.charge : nil }
    @ObservationIgnored lazy var loadSource = ValueSource(floor: 0.1, value: { [unowned self] in load.load },
                                                         activate: { [unowned self] in load.start() },
                                                         deactivate: { [unowned self] in load.stop() })
    @ObservationIgnored let call = LoopingPatternSource(pattern: .callFlicker, maxDuration: 45)
    @ObservationIgnored let focus = FocusTimer()
    @ObservationIgnored let sleepLight = SleepLightSource()
    @ObservationIgnored lazy var charging = ChargingSource(power: power)
    @ObservationIgnored lazy var onAirSource = OnAirSource(monitor: onAirMonitor)

    // Monitors
    @ObservationIgnored let power = PowerMonitor()
    @ObservationIgnored let load = LoadMonitor()
    @ObservationIgnored let screen = ScreenStateMonitor()
    @ObservationIgnored let lid = LidMonitor()
    @ObservationIgnored let onAirMonitor = OnAirMonitor()
    @ObservationIgnored let notifications = NotificationWatcher()
    @ObservationIgnored let meetings = MeetingWatcher()
    @ObservationIgnored let sleepPreventer = SleepPreventer()
    @ObservationIgnored lazy var hotkey = Hotkey { [unowned self] in toggleOff() }
    @ObservationIgnored var server: HaloServer?

    @ObservationIgnored private var started = false
    @ObservationIgnored private var hotkeyRegistered = false
    @ObservationIgnored private var lastLowBatteryAlert: Date?
    @ObservationIgnored private var overridingClamshell = false
    private static let dirtyKey = "sessionDirty"

    var isSupported: Bool { logo.isSupported }

    /// Where the `halo` CLI lives inside the app bundle.
    var helperPath: String {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/halo").path
    }

    var hookInstaller: HookInstaller { HookInstaller(helperPath: helperPath) }

    private init() {
        settings = HaloSettings.load()
        driver = LogoDriver(hardware: logo, curves: curves)
        engine = LightEngine(driver: driver)
    }

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        started = true
        let defaults = UserDefaults.standard

        if isSupported {
            // Halo didn't quit cleanly last time: put Apple's curves back before anything else.
            if defaults.bool(forKey: Self.dirtyKey) { driver.restoreAppleDefaults(keepOff: settings.isOff) }
            curves.captureIfNeeded(from: logo)
            defaults.set(true, forKey: Self.dirtyKey)
            // Someone turned the logo off with Apple's Terminal command: respect it.
            if logo.readMode() == 0, !settings.isOff { settings.isOff = true }
        }

        wireMonitors()
        power.start()
        screen.start()
        lid.start()

        let server = HaloServer { [weak self] request in self?.handle(request) }
        do { try server.start() } catch { errorMessage = "Agents and the halo command can't connect: \(error)" }
        self.server = server

        engine.onFrame = { [weak self] target, layer in
            guard let self else { return }
            if let target { self.live.update(target) }
            if self.visibleLayer != layer { self.visibleLayer = layer }
            let state = self.agents.aggregate(now: CACurrentMediaTime())
            if self.agentState != state { self.agentState = state }
            if self.agentSessions != self.agents.sessionCount { self.agentSessions = self.agents.sessionCount }
        }
        engine.setOverlay(call, for: .call)
        engine.setOverlay(focus, for: .focus)
        engine.setOverlay(sleepLight, for: .lid)
        apply(previous: nil)
        engine.start()

        refreshHookStatus(repairMovedApp: true)
    }

    func shutdown() {
        guard started else { return }
        started = false
        engine.stop()
        sleepPreventer.end()
        server?.stop()
        [notifications.stop, meetings.stop, onAirMonitor.stop, lid.stop, screen.stop, power.stop, load.stop].forEach { $0() }
        if isSupported {
            if overridingClamshell { logo.reportClamshell(closed: LidMonitor.clamshellClosed()) }
            if settings.allowFullBrightness { driver.setAllowFullBrightness(false) }
            driver.restoreAppleDefaults(keepOff: settings.isOff)
        }
        UserDefaults.standard.set(false, forKey: Self.dirtyKey)
    }

    // MARK: Settings → engine

    private func apply(previous: HaloSettings?) {
        let s = settings
        engine.level = s.level
        engine.matchScreen = s.matchScreen && s.mode != .battery
        engine.userOff = s.isOff
        breathe.period = s.breathePeriod
        music.intensity = s.musicIntensity
        music.classic = s.musicClassic
        focus.focusLength = s.focusMinutes * 60
        focus.breakLength = s.breakMinutes * 60
        sleepLight.enabled = s.sleepLight

        engine.base = source(for: s.mode)
        engine.setOverlay(s.onAirEnabled ? onAirSource : nil, for: .onAir)
        engine.setOverlay(s.chargingLight ? charging : nil, for: .charging)
        onAirSource.level = s.onAirLevel

        // Watchers only run when something needs them.
        if s.onAirEnabled { onAirMonitor.start() } else { onAirMonitor.stop() }
        notifications.rules = s.notificationRules.filter { $0.isCall ? s.callsEnabled : s.notificationsEnabled }
        if (s.callsEnabled || s.notificationsEnabled) && NotificationWatcher.isTrusted {
            if previous == nil || !(previous!.callsEnabled || previous!.notificationsEnabled) { notifications.start() }
        } else {
            notifications.stop()
            call.stop()
        }
        if s.meetingsEnabled && MeetingWatcher.hasAccess {
            if previous?.meetingsEnabled != true { meetings.start() }
        } else {
            meetings.stop()
        }

        if s.hotkeyEnabled != hotkeyRegistered {
            if s.hotkeyEnabled { hotkeyRegistered = hotkey.register() } else { hotkey.unregister(); hotkeyRegistered = false }
        }
        if previous?.allowFullBrightness != s.allowFullBrightness, previous != nil || s.allowFullBrightness {
            driver.setAllowFullBrightness(s.allowFullBrightness)
        }
        updateLid()
        updatePause()
    }

    private func source(for mode: BaseMode) -> LightSource {
        switch mode {
        case .steady: steady
        case .breathe: breathe
        case .battery: batterySource
        case .mic: mic
        case .music: music
        case .agents: agentSource
        case .load: loadSource
        }
    }

    private func wireMonitors() {
        music.onError = { [weak self] in self?.errorMessage = $0 }
        mic.onError = { [weak self] in self?.errorMessage = $0 }
        onAirMonitor.ignoreMic = { [weak self] in self?.mic.isListening ?? false }
        onAirMonitor.onChange = { [weak self] in self?.onAir = self?.onAirMonitor.isOnAir ?? false }
        screen.onChange = { [weak self] in self?.updatePause() }
        screen.onWake = { [weak self] in self?.driver.invalidate() }
        lid.onChange = { [weak self] in self?.updateLid() }
        power.onChange = { [weak self] state in self?.powerChanged(state) }
        notifications.onCallChange = { [weak self] active in
            guard let self else { return }
            if active { call.pattern = settings.pattern(named: settings.notificationRules.first { $0.isCall }?.pattern ?? "") ?? .callFlicker; call.start() } else { call.stop() }
        }
        notifications.onNotification = { [weak self] rule, _ in
            guard let self else { return }
            play(settings.pattern(named: rule.pattern) ?? .notification)
        }
        meetings.onReminder = { [weak self] pattern, _ in
            self?.play(pattern)
            self?.nextMeeting = self?.meetings.next
        }
        focus.onAlert = { [weak self] in self?.play($0) }
        focus.onChange = { [weak self] in self?.focusPhase = self?.focus.phase ?? .idle }
    }

    private func powerChanged(_ state: PowerMonitor.State) {
        updatePause()
        guard settings.lowBatteryAlert, state.hasBattery, !state.isPluggedIn, state.charge <= 0.10 else { return }
        if let last = lastLowBatteryAlert, Date().timeIntervalSince(last) < 300 { return }
        lastLowBatteryAlert = Date()
        play(.lowBattery)
    }

    /// Effects hold a steady glow with the display asleep or the screen locked, and Mic and Music
    /// also pause in Low Power Mode. Not while the user asked the logo to glow with the lid closed.
    private func updatePause() {
        let keepGoing = lid.isClosed && (settings.keepGlowingWhenClosed || settings.sleepLight)
        // Mic and Music keep audio analysis running, so Low Power Mode pauses them. The other
        // modes cost next to nothing and keep going.
        let usesAudio = settings.mode == .mic || settings.mode == .music
        let reason: String? = if keepGoing { nil }
            else if screen.displayAsleep { "display asleep" }
            else if screen.locked { "screen locked" }
            else if power.state.lowPowerMode && usesAudio { "Low Power Mode" }
            else { nil }
        engine.paused = reason != nil
        if pauseReason != reason { pauseReason = reason }
    }

    private func updateLid() {
        lidClosed = lid.isClosed
        sleepLight.lidClosed = lid.isClosed
        let wantsGlow = lid.isClosed && (settings.keepGlowingWhenClosed || settings.sleepLight) && !settings.isOff
        if wantsGlow != overridingClamshell {
            if wantsGlow {
                // macOS darkens the logo when the lid closes; tell it the lid is open.
                logo.reportClamshell(closed: false)
                driver.invalidate()
            } else {
                logo.reportClamshell(closed: lid.isClosed)
            }
            overridingClamshell = wantsGlow
        }
        if wantsGlow && !lid.hasExternalDisplay { sleepPreventer.begin() } else { sleepPreventer.end() }
        updatePause()
    }

    // MARK: Actions

    func toggleOff() { settings.isOff.toggle() }

    func play(_ pattern: Pattern) {
        var p = pattern
        if p.repeats == 0 { p.repeats = 3 } // a one-off alert never loops forever
        engine.alerts.enqueue(p)
    }

    func handle(_ request: HaloRequest) {
        switch request {
        case .agent(let signal):
            agents.handle(signal, now: CACurrentMediaTime())
        case .flash(let name):
            play(name.flatMap { settings.pattern(named: $0) } ?? .notification)
        case .play(let pattern):
            play(pattern)
        case .morse(let text):
            play(Morse.pattern(for: text))
        case .level(let value):
            settings.level = min(1, max(0, value))
        case .mode(let name):
            if let mode = BaseMode(rawValue: name) { settings.mode = mode }
        case .power(let power):
            switch power {
            case .on: settings.isOff = false
            case .off: settings.isOff = true
            case .toggle: settings.isOff.toggle()
            }
        case .commandFinished(let code, _, _):
            guard settings.commandAlerts else { return }
            let name = code == 0 ? settings.commandSuccessPattern : settings.commandFailurePattern
            play(settings.pattern(named: name) ?? (code == 0 ? .success : .failure))
        case .ping:
            break
        }
    }

    func restoreAppleDefaults() {
        settings.allowFullBrightness = false
        driver.restoreAppleDefaults(keepOff: settings.isOff)
    }

    // MARK: Agents

    func refreshHookStatus(repairMovedApp: Bool = false) {
        for target in HookInstaller.Target.allCases {
            var status = hookInstaller.status(of: target)
            if repairMovedApp, status == .outdated, (try? hookInstaller.install(target)) != nil {
                status = hookInstaller.status(of: target)
            }
            hookStatus[target] = status
        }
    }

    func connect(_ target: HookInstaller.Target) {
        do { try hookInstaller.install(target); errorMessage = nil } catch {
            errorMessage = "Couldn't connect \(target.displayName): \(error)"
        }
        refreshHookStatus()
    }

    func disconnect(_ target: HookInstaller.Target) {
        do { try hookInstaller.uninstall(target); errorMessage = nil } catch {
            errorMessage = "Couldn't disconnect \(target.displayName): \(error)"
        }
        refreshHookStatus()
    }

    // MARK: Permissions

    func requestAccessibility() {
        NotificationWatcher.requestAccess()
        Task { @MainActor in
            // The user grants it in System Settings; check back for a while.
            for _ in 0..<60 {
                try? await Task.sleep(for: .seconds(2))
                if NotificationWatcher.isTrusted { accessibilityTrusted = true; apply(previous: nil); return }
            }
        }
    }

    func requestCalendar() {
        Task { @MainActor in
            calendarAccess = await meetings.requestAccess()
            apply(previous: nil)
        }
    }

    // MARK: Launch at login

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                errorMessage = "Couldn't change Launch at Login: \(error.localizedDescription)"
            }
        }
    }

    // MARK: Menu bar

    var menuSymbol: String { settings.isOff ? "light.min" : "light.max" }

    /// "Breathe · 60%", "Incoming call", "Off".
    var menuStatus: String {
        guard isSupported, !settings.isOff, visibleLayer == .base || visibleLayer == nil, pauseReason == nil else { return statusText }
        return "\(settings.mode.title) · \(Int((settings.level * 100).rounded()))%"
    }

    /// How many alert types are switched on.
    var alertsOnCount: Int {
        let s = settings
        return [s.callsEnabled, s.notificationsEnabled, s.meetingsEnabled, s.onAirEnabled,
                s.chargingLight, s.lowBatteryAlert, s.commandAlerts].filter { $0 }.count
    }

    var statusText: String {
        if !isSupported { return "This Mac has no controllable logo" }
        if settings.isOff { return "Off" }
        switch visibleLayer {
        case .call: return "Incoming call"
        case .alert: return "Alert"
        case .onAir: return "On Air"
        case .focus: return "Focus timer"
        case .lid: return "Sleep light"
        case .charging: return power.state.isCharging ? "Charging" : "Charged"
        case .base, nil: return pauseReason.map { "\(settings.mode.title) paused: \($0)" } ?? settings.mode.title
        }
    }
}
