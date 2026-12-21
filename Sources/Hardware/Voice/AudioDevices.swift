import Foundation
import CoreAudio

/// One CoreAudio device as the pickers need it: the UID (stable across
/// launches and replugs) and the name. UIDs are what the settings store;
/// names are display.
struct AudioDevice: Identifiable, Equatable, Hashable, Sendable {
    let uid: String
    let name: String
    var id: String { uid }
}

/// CoreAudio's device list. Read on demand — the editor refreshes it when it
/// appears — and never cached, because USB audio comes and goes.
enum AudioDevices {
    static func inputDevices() -> [AudioDevice] { devices(input: true) }
    static func outputDevices() -> [AudioDevice] { devices(input: false) }

    /// The device with this UID, if it is present right now.
    static func device(uid: String) -> AudioDevice? {
        (outputDevices() + inputDevices()).first { $0.uid == uid }
    }

    static func deviceID(uid: String) -> AudioDeviceID? {
        allDeviceIDs().first { self.uid(of: $0) == uid }
    }

    /// CoreAudio's number for the input device with this UID, nil when it is
    /// absent or has no input. Re-enumerating a device (a replug) gives it a
    /// new number. Reads properties; opens nothing.
    static func inputDeviceID(uid: String) -> AudioDeviceID? {
        guard let id = deviceID(uid: uid), channelCount(id, input: true) > 0 else { return nil }
        return id
    }

    /// The nominal sample rate of the input device with this UID, nil when it
    /// is absent or has no input. Reads a property; opens nothing.
    static func inputSampleRate(uid: String) -> Double? {
        guard let id = deviceID(uid: uid), channelCount(id, input: true) > 0 else { return nil }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var rate: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &rate) == noErr, rate > 0 else { return nil }
        return rate
    }

    /// The UID of the Mac's default output device as it is now, nil when
    /// there is none. Reads a property; opens nothing.
    static func defaultOutputUID() -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr,
              id != kAudioObjectUnknown else { return nil }
        return uid(of: id)
    }

    // MARK: CoreAudio plumbing

    static let devicesAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDevices,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

    private static func allDeviceIDs() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func devices(input: Bool) -> [AudioDevice] {
        allDeviceIDs().compactMap { id in
            guard channelCount(id, input: input) > 0,
                  let uid = uid(of: id), let name = name(of: id) else { return nil }
            return AudioDevice(uid: uid, name: name)
        }
    }

    private static func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    private static func uid(of id: AudioDeviceID) -> String? { string(id, kAudioDevicePropertyDeviceUID) }
    private static func name(of id: AudioDeviceID) -> String? { string(id, kAudioObjectPropertyName) }

    private static func channelCount(_ id: AudioDeviceID, input: Bool) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }
}

/// Watches the Mac's list of audio devices — one plugged in or unplugged,
/// a hub reset — and calls `onChange` on the main actor after each change,
/// until it is let go. Reads a property list; opens no device. Not
/// unit-tested, like `EngineAudioInput`: it is a thin CoreAudio listener.
final class AudioDeviceListWatcher: @unchecked Sendable {
    private let queue = DispatchQueue(label: "org.b5n.QSOPartyLogger.audio-device-list")
    private let block: AudioObjectPropertyListenerBlock

    init(onChange: @escaping @MainActor @Sendable () -> Void) {
        block = { _, _ in DispatchQueue.main.async { MainActor.assumeIsolated { onChange() } } }
        var address = AudioDevices.devicesAddress
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, block)
    }

    deinit {
        var address = AudioDevices.devicesAddress
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, block)
    }
}
