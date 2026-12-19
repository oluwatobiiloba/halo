import Foundation
import Testing
@testable import HaloKit

/// Synthetic music: kicks (decaying 55 Hz bursts), hi-hats (short noise bursts) and a riser.
struct SyntheticTrack {
    let sampleRate = 48_000.0
    var samples: [Float] = []
    var rng = SystemRandomNumberGenerator()

    mutating func silence(_ seconds: Double) {
        samples.append(contentsOf: [Float](repeating: 0, count: Int(seconds * sampleRate)))
    }

    /// Bars of four-on-the-floor kicks with off-beat hats. Returns kick times.
    @discardableResult
    mutating func groove(seconds: Double, bpm: Double, kickGain: Float, hatGain: Float) -> [Double] {
        let start = samples.count
        let n = Int(seconds * sampleRate)
        var block = [Float](repeating: 0, count: n)
        let beat = 60 / bpm
        var kicks: [Double] = []
        var t = 0.0
        while t < seconds - 0.2 {
            kicks.append(Double(start) / sampleRate + t)
            addKick(into: &block, at: Int(t * sampleRate), gain: kickGain)
            addHat(into: &block, at: Int((t + beat / 2) * sampleRate), gain: hatGain)
            t += beat
        }
        samples.append(contentsOf: block)
        return kicks
    }

    /// A riser: hats getting denser and louder, no bass.
    mutating func buildUp(seconds: Double, bpm: Double) {
        let n = Int(seconds * sampleRate)
        var block = [Float](repeating: 0, count: n)
        var t = 0.0
        while t < seconds {
            let progress = t / seconds
            let step = (60 / bpm) / (progress < 0.5 ? 2 : 4)
            addHat(into: &block, at: Int(t * sampleRate), gain: Float(0.15 + 0.5 * progress))
            t += step
        }
        samples.append(contentsOf: block)
    }

    mutating func addKick(into block: inout [Float], at index: Int, gain: Float) {
        let length = Int(0.18 * sampleRate)
        for i in 0..<length where index + i < block.count {
            let time = Double(i) / sampleRate
            let env = Float(exp(-time * 18))
            block[index + i] += gain * env * Float(sin(2 * .pi * 55 * time))
        }
    }

    mutating func addHat(into block: inout [Float], at index: Int, gain: Float) {
        let length = Int(0.03 * sampleRate)
        var previous: Float = 0
        for i in 0..<length where index + i < block.count {
            let noise = Float.random(in: -1...1, using: &rng)
            let highPassed = noise - previous // crude high-pass so hats live in the highs
            previous = noise
            let env = Float(exp(-Double(i) / sampleRate * 120))
            block[index + i] += gain * env * highPassed * 0.5
        }
    }
}

@Suite struct MusicAnalyzerTests {
    @Test func detectsKicksAt128BPM() {
        var track = SyntheticTrack()
        let kicks = track.groove(seconds: 12, bpm: 128, kickGain: 0.8, hatGain: 0.15)
        let analyzer = MusicAnalyzer(sampleRate: track.sampleRate)
        let frames = analyzer.process(track.samples)
        let beats = frames.filter(\.beat).map(\.time)

        // Ignore the first 1.5 s while the adaptive threshold fills.
        let expected = kicks.filter { $0 > 1.5 && $0 < 11.5 }
        var matched = 0
        for kick in expected where beats.contains(where: { abs($0 - kick) <= 0.03 }) { matched += 1 }
        #expect(Double(matched) / Double(expected.count) >= 0.9, "matched \(matched) of \(expected.count)")
        // Hats on the off-beats must not count as beats.
        let falseBeats = beats.filter { b in b > 1.5 && b < 11.5 && !expected.contains { abs($0 - b) <= 0.03 } }
        #expect(falseBeats.count <= 2, "false beats: \(falseBeats)")
    }

    @Test func beatTimingWithin20ms() {
        var track = SyntheticTrack()
        let kicks = track.groove(seconds: 8, bpm: 128, kickGain: 0.8, hatGain: 0.1)
        let frames = MusicAnalyzer(sampleRate: track.sampleRate).process(track.samples)
        let beats = frames.filter(\.beat).map(\.time).filter { $0 > 1.5 }
        let errors = beats.compactMap { b in kicks.map { abs($0 - b) }.min() }
        #expect(!errors.isEmpty)
        let sortedErrors = errors.sorted()
        let p90 = sortedErrors[Int(Double(sortedErrors.count - 1) * 0.9)]
        #expect(p90 <= 0.02, "90th percentile timing error \(p90)s")
    }

    @Test func buildUpThenDropFiresExactlyOnce() {
        var track = SyntheticTrack()
        track.groove(seconds: 10, bpm: 128, kickGain: 0.6, hatGain: 0.15)
        track.buildUp(seconds: 8, bpm: 128)
        track.silence(0.3)
        let dropStart = Double(track.samples.count) / track.sampleRate
        track.groove(seconds: 8, bpm: 128, kickGain: 1.0, hatGain: 0.2)

        let frames = MusicAnalyzer(sampleRate: track.sampleRate).process(track.samples)
        let drops = frames.filter(\.drop).map(\.time)
        #expect(drops.count == 1, "drops at \(drops)")
        if let drop = drops.first { #expect(drop >= dropStart - 0.1 && drop <= dropStart + 1.5, "drop at \(drop), expected near \(dropStart)") }

        let tensionNearEnd = frames.filter { $0.time > dropStart - 1 && $0.time < dropStart - 0.4 }.map(\.tension).max() ?? 0
        #expect(tensionNearEnd > 0.35, "tension before the drop \(tensionNearEnd)")
    }

    @Test func steadyGrooveHasNoDrop() {
        var track = SyntheticTrack()
        track.groove(seconds: 30, bpm: 124, kickGain: 0.7, hatGain: 0.15)
        let frames = MusicAnalyzer(sampleRate: track.sampleRate).process(track.samples)
        #expect(frames.filter(\.drop).isEmpty)
    }

    @Test func silenceIsQuiet() {
        var track = SyntheticTrack()
        track.silence(5)
        let frames = MusicAnalyzer(sampleRate: track.sampleRate).process(track.samples)
        #expect(frames.allSatisfy { !$0.beat && !$0.drop })
    }
}
