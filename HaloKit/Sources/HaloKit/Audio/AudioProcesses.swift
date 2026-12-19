import Foundation
import CoreAudio

/// Which apps are using audio right now, from Core Audio's per-process objects. Needs no
/// permission. Halo's own process is always left out.
public enum AudioProcesses {
    /// Whether another app is recording from an input. nil if macOS doesn't report processes.
    public static func otherProcessIsRecording() -> Bool? { anyOther(kAudioProcessPropertyIsRunningInput) }

    /// Whether another app is playing audio. nil if macOS doesn't report processes.
    public static func otherProcessIsPlaying() -> Bool? { anyOther(kAudioProcessPropertyIsRunningOutput) }

    private static func anyOther(_ selector: AudioObjectPropertySelector) -> Bool? {
        let processes = objectList(kAudioHardwarePropertyProcessObjectList)
        guard !processes.isEmpty else { return nil }
        let me = getpid()
        return processes.contains { uint32(selector, of: $0) == 1 && int32(kAudioProcessPropertyPID, of: $0) != me }
    }

    static func objectList(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &objects) == noErr else { return [] }
        return objects
    }

    static func uint32(_ selector: AudioObjectPropertySelector, of object: AudioObjectID) -> UInt32? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    static func int32(_ selector: AudioObjectPropertySelector, of object: AudioObjectID) -> Int32? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Int32 = 0
        var size = UInt32(MemoryLayout<Int32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }
}
