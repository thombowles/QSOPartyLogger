import Foundation
import AVFAudio
import CoreAudio
import os

// Receive audio from a sound card the operator picks, for the built-in RTTY
// modem — the K3, K3S and QMX, which hand the app no audio stream of their own
// (design 2026-12-09, "Receive audio", Sound card bullet; Article 11, "RTTY",
// as amended 2026-12-17). The capture belongs to the app, not to a driver: no
// driver learns about audio devices (Article 10). It opens only when asked —
// the RTTY pane showing — keys nothing, and is only ever on the device it was
// built with: there is no default, because the Mac's microphone is never the
// radio.
//
// Only the device's FIRST channel is taken. verified: partial — a stereo line
// output may carry two receivers, and mixing them would hand the decoder two
// signals, so nothing is mixed; but nothing banked says which channel a radio's
// line output puts its main receiver on (a K3's LINE OUT is banked with the
// K3's own RTTY work). Until it is, the first channel is a choice, not a fact.

/// The capture side of a sound card, behind a protocol so everything worth
/// deciding is decided in `SoundCardReceiveAudio` and tested against a fake.
protocol AudioInput: AnyObject {
    /// The device's sample rate as it stands, read without opening anything;
    /// nil when the device is absent.
    func sampleRate(deviceUID: String) -> Double?
    /// Open the device and deliver its first channel's samples as they arrive
    /// (any thread). `onLost` fires when the device goes away or its
    /// configuration changes under the capture, with what was seen, for the
    /// log. Returns the rate the samples really arrive at. Throws
    /// `AudioInputError.deviceNotFound` when the device is absent.
    func start(deviceUID: String, onSamples: @escaping @Sendable ([Float]) -> Void,
               onLost: @escaping @Sendable (String) -> Void) throws -> Double
    func stop()
}

enum AudioInputError: Error, LocalizedError {
    case deviceNotFound(String)
    case noInput(String)

    var errorDescription: String? {
        switch self {
        case .deviceNotFound(let uid): "The audio device \(uid) is not connected."
        case .noInput(let uid): "The audio device \(uid) has no input."
        }
    }
}

/// A sound card as a receive source: opened on `startReceiveAudio()`, closed
/// on `stopReceiveAudio()`, and every failure — absent, at a rate other than
/// the one promised, gone mid-contest — reported once, in words, with the
/// capture stopped. Nothing is retried here: the app builds a new source to
/// try again (a source that failed is not started again while the pane stays
/// shown on it).
final class SoundCardReceiveAudio: ReceiveAudioSource, @unchecked Sendable {

    static let notConnectedReason = "The audio device for the radio's receive audio is not connected."
    static let wentAwayReason = "The radio's receive audio device went away."
    static func rateChangedReason(now: Double, was: Double) -> String {
        "The radio's receive audio device changed its sample rate (\(Int(now.rounded())) Hz, was \(Int(was.rounded()))). Show the pane again to use it."
    }
    static func couldNotOpenReason(_ error: any Error) -> String {
        "The radio's receive audio device could not be opened: \(error.localizedDescription)"
    }

    /// The rate assumed for a device absent when the source is built, so a
    /// pipeline can still be made; the start then fails with words.
    static let absentDeviceRate = 48_000.0

    private static let log = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "rtty")

    let deviceUID: String
    /// The device's rate, read when the source was built.
    let receiveSampleRate: Double

    private let input: any AudioInput
    private let lock = NSLock()
    private var _onReceiveAudio: (@Sendable ([Float]) -> Void)?
    private var _onReceiveAudioEvent: (@Sendable (ReceiveAudioEvent) -> Void)?

    private enum State { case idle, starting(Int), running(Int) }
    private var state = State.idle
    /// Counts the captures started; each one's callbacks carry its number,
    /// so a late word from a capture let go is recognised and dropped.
    private var generation = 0

    var onReceiveAudio: (@Sendable ([Float]) -> Void)? {
        get { lock.withLock { _onReceiveAudio } }
        set { lock.withLock { _onReceiveAudio = newValue } }
    }

    var onReceiveAudioEvent: (@Sendable (ReceiveAudioEvent) -> Void)? {
        get { lock.withLock { _onReceiveAudioEvent } }
        set { lock.withLock { _onReceiveAudioEvent = newValue } }
    }

    /// Reads the device's rate; opens nothing.
    init(deviceUID: String, input: any AudioInput = EngineAudioInput()) {
        self.deviceUID = deviceUID
        self.input = input
        receiveSampleRate = input.sampleRate(deviceUID: deviceUID) ?? Self.absentDeviceRate
    }

    /// Idempotent; keys nothing.
    func startReceiveAudio() {
        let id: Int? = lock.withLock {
            guard case .idle = state else { return nil }
            generation += 1
            state = .starting(generation)
            return generation
        }
        guard let id else { return }
        let rate: Double
        do {
            rate = try input.start(
                deviceUID: deviceUID,
                onSamples: { [weak self] samples in self?.deliver(samples, from: id) },
                onLost: { [weak self] why in self?.lost(why, from: id) })
        } catch {
            lock.withLock { state = .idle }
            let words: String
            if case AudioInputError.deviceNotFound = error {
                words = Self.notConnectedReason
            } else {
                words = Self.couldNotOpenReason(error)
            }
            Self.log.notice("sound card \(self.deviceUID, privacy: .public) not opened: \(error.localizedDescription, privacy: .public)")
            report(.failed(words))
            return
        }
        guard rate == receiveSampleRate else {
            input.stop()
            lock.withLock { state = .idle }
            Self.log.notice("sound card \(self.deviceUID, privacy: .public) opened at \(rate, privacy: .public) Hz, promised \(self.receiveSampleRate, privacy: .public): stopped")
            report(.failed(Self.rateChangedReason(now: rate, was: receiveSampleRate)))
            return
        }
        let current: Bool = lock.withLock {
            guard case .starting(id) = state else { return false }
            state = .running(id)
            return true
        }
        guard current else { return }
        Self.log.notice("sound card \(self.deviceUID, privacy: .public) receive audio started at \(rate, privacy: .public) Hz")
        report(.started)
    }

    /// Stopping a capture that is not open does nothing.
    func stopReceiveAudio() {
        let open: Bool = lock.withLock {
            if case .idle = state { return false }
            state = .idle
            return true
        }
        guard open else { return }
        input.stop()
        Self.log.notice("sound card \(self.deviceUID, privacy: .public) receive audio stopped")
        report(.stopped)
    }

    private func deliver(_ samples: [Float], from id: Int) {
        let handler: (@Sendable ([Float]) -> Void)? = lock.withLock {
            guard case .running(id) = state else { return nil }
            return _onReceiveAudio
        }
        handler?(samples)
    }

    /// Once per capture: a second word, or one from a capture let go, is
    /// dropped.
    private func lost(_ why: String, from id: Int) {
        let current: Bool = lock.withLock {
            switch state {
            case .running(id), .starting(id):
                state = .idle
                return true
            default:
                return false
            }
        }
        guard current else { return }
        input.stop()
        Self.log.notice("sound card \(self.deviceUID, privacy: .public) went away (\(why, privacy: .public)): capture stopped")
        report(.failed(Self.wentAwayReason))
    }

    private func report(_ event: ReceiveAudioEvent) {
        onReceiveAudioEvent?(event)
    }
}

/// `AVAudioEngine` input tap on the chosen device, the first channel only.
/// Thin on purpose, like `EngineAudioOutput`: not unit-tested, because it is
/// the one place a real device is opened.
final class EngineAudioInput: AudioInput, @unchecked Sendable {
    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var observer: (any NSObjectProtocol)?

    func sampleRate(deviceUID: String) -> Double? {
        AudioDevices.inputSampleRate(uid: deviceUID)
    }

    func start(deviceUID: String, onSamples: @escaping @Sendable ([Float]) -> Void,
               onLost: @escaping @Sendable (String) -> Void) throws -> Double {
        stop()
        let engine = AVAudioEngine()
        guard let deviceID = AudioDevices.deviceID(uid: deviceUID),
              let unit = engine.inputNode.audioUnit else { throw AudioInputError.deviceNotFound(deviceUID) }
        var id = deviceID
        let status = AudioUnitSetProperty(
            unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
            &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        guard status == noErr else { throw AudioInputError.deviceNotFound(deviceUID) }
        let format = engine.inputNode.inputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw AudioInputError.noInput(deviceUID) }
        engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in
            guard let data = buffer.floatChannelData else { return }
            let n = Int(buffer.frameLength)
            onSamples(Array(UnsafeBufferPointer(start: data[0], count: n)))
        }
        // The engine stops itself when its device goes or changes format.
        let observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { _ in
            onLost("the audio engine's configuration changed")
        }
        lock.withLock {
            self.engine = engine
            self.observer = observer
        }
        do {
            try engine.start()
        } catch {
            stop()
            throw error
        }
        return format.sampleRate
    }

    func stop() {
        let (e, o): (AVAudioEngine?, (any NSObjectProtocol)?) = lock.withLock {
            defer { engine = nil; observer = nil }
            return (engine, observer)
        }
        if let o { NotificationCenter.default.removeObserver(o) }
        e?.inputNode.removeTap(onBus: 0)
        e?.stop()
    }
}
