import Foundation
import QuartzCore

/// Music 2.0 (and Classic): the logo follows what the Mac is playing.
///
/// The fast primitive is on/off, so beats become short dips (or, at high intensity, flashes
/// out of darkness); loudness and build-up tension move the brightness; a drop strobes.
@MainActor
public final class MusicSource: LightSource {
    /// 0...1. Below 0.25: brightness only. Up to 0.66: dips on beats. Above: flashes on beats.
    public var intensity = 0.6
    /// The original mode: brightness follows loudness and every beat dips. No build-ups or drops.
    public var classic = false
    public var onError: ((String) -> Void)?

    private let tap: SystemAudioTap
    private var seenBeats = 0
    private var seenDrops = 0
    private var dipUntil: TimeInterval = 0
    private var flashUntil: TimeInterval = 0
    private var dropAt: TimeInterval?

    public init(tap: SystemAudioTap = SystemAudioTap()) { self.tap = tap }

    public var isCapturing: Bool { tap.isRunning }
    /// How long after the last app stops playing before the tap is stopped.
    public var stopDelay: TimeInterval = 8

    private var gate: Timer?
    private var lastPlaying: Date = .distantPast
    private var reportedError = false

    /// A running tap makes macOS hold an "audio is playing" sleep lock, so the tap only runs
    /// while some other app is actually playing sound. Checked once a second.
    public func activate() {
        reportedError = false
        checkGate()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.checkGate() } }
        RunLoop.main.add(t, forMode: .common)
        gate = t
    }

    public func deactivate() {
        gate?.invalidate()
        gate = nil
        tap.stop()
    }

    private func checkGate() {
        // If macOS can't say who is playing, keep listening as before.
        let playing = AudioProcesses.otherProcessIsPlaying() ?? true
        if playing { lastPlaying = Date() }
        if playing, !tap.isRunning {
            startTap()
        } else if !playing, tap.isRunning, Date().timeIntervalSince(lastPlaying) > stopDelay {
            tap.stop()
        }
    }

    private func startTap() {
        do {
            try tap.start()
            let s = tap.levels.snapshot
            seenBeats = s.beatCount
            seenDrops = s.dropCount
        } catch {
            if !reportedError {
                reportedError = true
                onError?("Music can't listen to your Mac's audio: \(error). Check System Settings → Privacy & Security → Screen & System Audio Recording.")
            }
        }
    }

    public func target(in context: LightContext) -> LightTarget? {
        let now = context.now
        let s = tap.levels.snapshot
        let newBeats = s.beatCount - seenBeats
        seenBeats = s.beatCount

        // Nothing playing (no callbacks, or silence): rest at a soft level.
        if now - s.updatedAt > 1.0 || s.energy < 0.02 { return context.steady(context.level * 0.4) }

        if !classic {
            if s.dropCount > seenDrops { dropAt = now }
            seenDrops = s.dropCount
            if let d = dropAt {
                let t = now - d
                if t < 1.2 { return LightTarget(on: Int(t / 0.07) % 2 == 0, level: 1, fade: 0.02) }
                if t < 3.0 { return LightTarget(on: true, level: 1, fade: 0.05) }
                dropAt = nil
            }
        }

        let energy = min(1, s.energy)
        let level: Double = classic
            ? context.level * (0.25 + 0.75 * energy)
            : context.level * min(1, 0.3 + 0.45 * energy + 0.35 * s.tension)

        let flashes = !classic && intensity >= 0.66
        if newBeats > 0 {
            if flashes {
                flashUntil = now + 0.12
            } else if classic || intensity >= 0.25, s.lastBeatStrength > (classic ? 0 : 0.6 - intensity) {
                dipUntil = now + 0.07
            }
        }
        if flashes { return LightTarget(on: now < flashUntil, level: max(level, context.level), fade: 0.03) }
        return LightTarget(on: now >= dipUntil, level: level, fade: 0.03, followsScreen: false)
    }
}

/// Mic: the logo follows how loud the room is; sudden loud sounds (a clap) make it dip.
@MainActor
public final class MicSource: LightSource {
    public var onError: ((String) -> Void)?
    private let meter: MicMeter
    private var lastEnergy = 0.0
    private var lastSample: TimeInterval = 0
    private var dipUntil: TimeInterval = 0

    public init(meter: MicMeter = MicMeter()) { self.meter = meter }

    public var isListening: Bool { meter.isRunning }

    public func activate() {
        do { try meter.start() } catch {
            onError?("Mic can't hear the room: \(error.localizedDescription). Check System Settings → Privacy & Security → Microphone.")
        }
    }

    public func deactivate() { meter.stop() }

    public func target(in context: LightContext) -> LightTarget? {
        let e = meter.levels.snapshot.energy
        if context.now - lastSample >= 0.1 {
            if e - lastEnergy > 0.25 { dipUntil = context.now + 0.08 }
            lastEnergy = e
            lastSample = context.now
        }
        let level = context.level * (0.15 + 0.85 * e)
        return LightTarget(on: context.now >= dipUntil, level: level, fade: 0.03)
    }
}
