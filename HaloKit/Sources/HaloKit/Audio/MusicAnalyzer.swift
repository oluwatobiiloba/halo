import Foundation
import Accelerate

/// Finds beats, build-ups and drops in a mono audio stream. Pure computation, no I/O, so it can
/// be tested with synthetic signals. Feed it samples in any chunk size.
///
/// - Beats: onsets in the bass band (spectral flux above an adaptive median + MAD threshold).
/// - Build-up ("tension", 0...1): the bass has dropped out relative to the last ~8 s while the
///   highs keep or gain energy, the classic riser before a drop.
/// - Drop: after sustained tension, the bass comes back at well over its recent level.
public final class MusicAnalyzer {
    public struct Frame: Sendable, Equatable {
        public var time: TimeInterval
        /// Loudness relative to the recent peak, 0...1.
        public var energy: Double
        public var tension: Double
        public var beat: Bool
        public var beatStrength: Double
        public var drop: Bool
    }

    public let sampleRate: Double
    public let fftSize = 1024
    public let hopSize = 512

    // Tuning
    public var beatThreshold = 2.0          // MADs above the median flux
    public var relativeBeatFloor = 0.35     // fraction of the strongest onset in the last 1.5 s
    public var minBeatInterval = 0.24       // seconds (250 BPM)
    public var dropCooldown = 6.0
    public var tensionForDrop = 0.35

    private let fft: vDSP.FFT<DSPSplitComplex>
    private let window: [Float]
    private var pending: [Float] = []
    private var previousBass: [Float] = []
    private var fluxHistory: [Float] = []
    private var samplesSeen = 0

    private var bassShort = 0.0, bassLong = 0.0, bassFast = 0.0
    private var highShort = 0.0, highLong = 0.0
    private var loudPeak = 1e-6
    private var tension = 0.0
    private var tensionSustain = 0.0
    private var bassDuringTension = 0.0
    private var lastBeat = -Double.infinity
    private var lastDrop = -Double.infinity
    private var lastFluxes: [Float] = [0, 0]

    private let bassBins: Range<Int>
    private let highBins: Range<Int>

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
        let log2n = vDSP_Length(log2(Double(fftSize)))
        fft = vDSP.FFT(log2n: log2n, radix: .radix2, ofType: DSPSplitComplex.self)!
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: fftSize, isHalfWindow: false)
        let binHz = sampleRate / Double(fftSize)
        bassBins = max(1, Int(30 / binHz))..<max(2, Int(160 / binHz) + 1)
        highBins = Int(2500 / binHz)..<min(fftSize / 2, Int(12000 / binHz))
    }

    /// Analyses `samples` and returns one frame per hop (about every 10 ms at 48 kHz).
    public func process(_ samples: UnsafeBufferPointer<Float>) -> [Frame] {
        pending.append(contentsOf: samples)
        var frames: [Frame] = []
        while pending.count >= fftSize {
            frames.append(analyse(Array(pending[0..<fftSize])))
            pending.removeFirst(hopSize)
            samplesSeen += hopSize
        }
        return frames
    }

    public func process(_ samples: [Float]) -> [Frame] {
        samples.withUnsafeBufferPointer { process($0) }
    }

    private func analyse(_ block: [Float]) -> Frame {
        let time = Double(samplesSeen + fftSize / 2) / sampleRate
        let dt = Double(hopSize) / sampleRate

        // Magnitude spectrum.
        let windowed = vDSP.multiply(block, window)
        var real = [Float](repeating: 0, count: fftSize / 2)
        var imag = [Float](repeating: 0, count: fftSize / 2)
        var magnitudes = [Float](repeating: 0, count: fftSize / 2)
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                windowed.withUnsafeBufferPointer { wp in
                    wp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: fftSize / 2) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(fftSize / 2))
                    }
                }
                fft.forward(input: split, output: &split)
                vDSP.absolute(split, result: &magnitudes)
            }
        }
        let scale = 1 / Float(fftSize)
        magnitudes = vDSP.multiply(scale, magnitudes)

        let bass = Array(magnitudes[bassBins])
        let bassEnergy = Double(vDSP.sumOfSquares(bass))
        let highEnergy = Double(vDSP.sumOfSquares(Array(magnitudes[highBins])))
        let totalEnergy = Double(vDSP.sumOfSquares(magnitudes))

        // Spectral flux in the bass band (log-compressed so quiet tracks still register).
        let logBass = bass.map { log1p(1000 * $0) }
        var flux: Float = 0
        if previousBass.count == logBass.count {
            for (a, b) in zip(logBass, previousBass) where a > b { flux += a - b }
        }
        previousBass = logBass

        // Envelopes (exponential moving averages with different time constants).
        func ema(_ old: Double, _ new: Double, _ tau: Double) -> Double { old + (new - old) * min(1, dt / tau) }
        bassFast = ema(bassFast, bassEnergy, 0.15)
        bassShort = ema(bassShort, bassEnergy, 1.0)
        bassLong = ema(bassLong, bassEnergy, 8.0)
        highShort = ema(highShort, highEnergy, 1.5)
        highLong = ema(highLong, highEnergy, 8.0)
        let loudness = sqrt(totalEnergy)
        loudPeak = max(loudness, loudPeak * exp(-dt / 20))
        let energy = min(1, loudness / max(loudPeak, 1e-9))

        // Beat: flux peak above an adaptive threshold over the last ~1.5 s.
        fluxHistory.append(flux)
        let historyLength = Int(1.5 / dt)
        if fluxHistory.count > historyLength { fluxHistory.removeFirst(fluxHistory.count - historyLength) }
        let sorted = fluxHistory.sorted()
        let median = sorted[sorted.count / 2]
        let mad = sorted.map { abs($0 - median) }.sorted()[sorted.count / 2]
        // Most frames have no bass flux, so median and MAD collapse to ~0; the floor relative to
        // the loudest recent onset keeps hi-hat leakage into the bass bins from counting.
        let recentMax = sorted.last ?? 0
        let threshold = max(median + Float(beatThreshold) * max(mad, 1e-3), Float(relativeBeatFloor) * recentMax)
        // Peak-pick on the previous frame so a rising edge counts once.
        let previous = lastFluxes[1]
        let isPeak = previous > lastFluxes[0] && previous >= flux
        lastFluxes = [lastFluxes[1], flux]
        var beat = false
        var strength = 0.0
        if isPeak, previous > threshold, time - lastBeat >= minBeatInterval, fluxHistory.count > 20 {
            beat = true
            strength = min(1, Double((previous - median) / max(threshold - median, 1e-3)) / 4)
            lastBeat = time
        }

        // Build-up: bass well below its 8 s average while highs hold up or rise.
        let bassRatio = bassShort / max(bassLong, 1e-12)
        let highRatio = highShort / max(highLong, 1e-12)
        let target = bassLong > 1e-10
            ? min(1, max(0, (1 - bassRatio) * 0.8 + max(0, highRatio - 0.8) * 0.6))
            : 0
        tension = ema(tension, target, target > tension ? 1.5 : 0.8)
        tensionSustain = tension > tensionForDrop ? tensionSustain + dt : max(0, tensionSustain - dt * 2)
        if tension > tensionForDrop { bassDuringTension = ema(bassDuringTension, bassShort, 2) } else { bassDuringTension = bassShort }

        // Drop: after at least 2 s of build-up, the bass slams back in.
        var drop = false
        if tensionSustain >= 2, time - lastDrop > dropCooldown,
           bassFast > 2 * max(bassDuringTension, 1e-12), bassFast > 0.5 * bassLong {
            drop = true
            lastDrop = time
            tension = 0
            tensionSustain = 0
        }

        return Frame(time: time, energy: energy, tension: tension, beat: beat, beatStrength: strength, drop: drop)
    }
}
