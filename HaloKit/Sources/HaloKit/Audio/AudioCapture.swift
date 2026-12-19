import Foundation
import AVFoundation
import CoreAudio
import AudioToolbox
import Accelerate
import os

/// The latest analysis, shared between the audio thread and the main actor.
public final class AudioLevels: @unchecked Sendable {
    public struct Snapshot: Sendable {
        public var energy: Double = 0
        public var tension: Double = 0
        public var beatCount = 0
        public var lastBeatStrength = 0.0
        public var dropCount = 0
        public var updatedAt: TimeInterval = 0
    }

    private let lock = OSAllocatedUnfairLock(initialState: Snapshot())
    public init() {}
    public var snapshot: Snapshot { lock.withLock { $0 } }
    public func update(_ body: @Sendable (inout Snapshot) -> Void) { lock.withLock { body(&$0) } }
}

/// Room loudness from the microphone. Only a loudness number is kept; no audio is stored.
public final class MicMeter: @unchecked Sendable {
    public let levels = AudioLevels()
    private let engine = AVAudioEngine()
    private var running = false
    private var envelope = 0.0

    public init() {}

    public var isRunning: Bool { running }

    public func start() throws {
        guard !running else { return }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let dt = 1024 / max(format.sampleRate, 1)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self, let channel = buffer.floatChannelData?[0] else { return }
            var rms: Float = 0
            vDSP_rmsqv(channel, 1, &rms, vDSP_Length(buffer.frameLength))
            // -60 dBFS (quiet room) ... -12 dBFS (loud) → 0...1
            let db = 20 * log10(max(Double(rms), 1e-7))
            let loudness = min(1, max(0, (db + 60) / 48))
            let tau = loudness > self.envelope ? 0.03 : 0.3
            self.envelope += (loudness - self.envelope) * min(1, dt / tau)
            let e = self.envelope
            self.levels.update { $0.energy = e; $0.updatedAt = CACurrentMediaTime() }
        }
        engine.prepare()
        try engine.start()
        running = true
    }

    public func stop() {
        guard running else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        running = false
        levels.update { $0.energy = 0 }
    }
}

/// Audio the Mac is playing, through a Core Audio process tap (macOS 14.2+).
/// Asks for "System Audio Recording" permission the first time. Nothing is recorded or saved:
/// samples go straight into `MusicAnalyzer` and only its numbers are kept.
public final class SystemAudioTap: @unchecked Sendable {
    public let levels = AudioLevels()
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "halo.audio-tap", qos: .userInteractive)
    private var analyzer: MusicAnalyzer?
    private var mono: [Float] = []

    public init() {}

    public var isRunning: Bool { procID != nil }

    public enum TapError: Error, CustomStringConvertible {
        case coreAudio(String, OSStatus)
        public var description: String {
            switch self { case let .coreAudio(what, status): return "\(what) failed (\(status))" }
        }
    }

    public func start() throws {
        guard procID == nil else { return }
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.uuid = UUID()
        description.name = "Halo"
        description.isPrivate = true
        description.muteBehavior = .unmuted

        var status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr else { throw TapError.coreAudio("Creating the audio tap", status) }

        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        status = AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &format)
        guard status == noErr else { stop(); throw TapError.coreAudio("Reading the tap format", status) }

        let outputUID = try Self.defaultOutputDeviceUID()
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Halo Music",
            kAudioAggregateDeviceUIDKey: "halo.music.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID)
        guard status == noErr else { stop(); throw TapError.coreAudio("Creating the aggregate device", status) }

        let analyzer = MusicAnalyzer(sampleRate: format.mSampleRate > 0 ? format.mSampleRate : 48_000)
        self.analyzer = analyzer
        let channels = max(1, Int(format.mChannelsPerFrame))
        let interleaved = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
        let levels = self.levels

        status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue) { [weak self] _, input, _, _, _ in
            guard let self else { return }
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            self.mixToMono(buffers, channels: channels, interleaved: interleaved)
            let frames = self.mono.withUnsafeBufferPointer { analyzer.process($0) }
            guard let last = frames.last else { return }
            let beats = frames.filter(\.beat)
            let drops = frames.filter(\.drop).count
            levels.update { s in
                s.energy = last.energy
                s.tension = last.tension
                if let b = beats.last { s.beatCount += beats.count; s.lastBeatStrength = b.beatStrength }
                s.dropCount += drops
                s.updatedAt = CACurrentMediaTime()
            }
        }
        guard status == noErr else { stop(); throw TapError.coreAudio("Creating the audio callback", status) }
        status = AudioDeviceStart(aggregateID, procID)
        guard status == noErr else { stop(); throw TapError.coreAudio("Starting the audio device", status) }
    }

    public func stop() {
        if let procID {
            AudioDeviceStop(aggregateID, procID)
            AudioDeviceDestroyIOProcID(aggregateID, procID)
        }
        procID = nil
        if aggregateID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregateID) }
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        tapID = AudioObjectID(kAudioObjectUnknown)
        analyzer = nil
    }

    private func mixToMono(_ buffers: UnsafeMutableAudioBufferListPointer, channels: Int, interleaved: Bool) {
        mono.removeAll(keepingCapacity: true)
        if interleaved, let buffer = buffers.first, let data = buffer.mData {
            let samples = data.assumingMemoryBound(to: Float.self)
            let frameCount = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / channels
            mono.reserveCapacity(frameCount)
            for f in 0..<frameCount {
                var sum: Float = 0
                for c in 0..<channels { sum += samples[f * channels + c] }
                mono.append(sum / Float(channels))
            }
        } else {
            let usable = buffers.filter { $0.mData != nil }
            guard let first = usable.first else { return }
            let frameCount = Int(first.mDataByteSize) / MemoryLayout<Float>.size
            mono = [Float](repeating: 0, count: frameCount)
            for buffer in usable {
                let samples = UnsafeBufferPointer(start: buffer.mData!.assumingMemoryBound(to: Float.self), count: frameCount)
                vDSP.add(mono, samples, result: &mono)
            }
            vDSP.multiply(1 / Float(usable.count), mono, result: &mono)
        }
    }

    private static func defaultOutputDeviceUID() throws -> String {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        guard status == noErr else { throw TapError.coreAudio("Finding the output device", status) }
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        address.mSelector = kAudioDevicePropertyDeviceUID
        status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid)
        guard status == noErr, let uid else { throw TapError.coreAudio("Reading the output device ID", status) }
        return uid.takeRetainedValue() as String
    }
}
