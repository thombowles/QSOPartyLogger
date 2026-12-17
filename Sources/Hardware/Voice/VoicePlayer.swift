import Foundation
import AVFAudio
import CoreAudio
import os

/// The audio half of the sound-card player, behind a protocol so the keying
/// sequence is tested with a fake and the engine adapter stays thin.
protocol AudioOutput: AnyObject {
    /// Start playing to `deviceUID` (nil = system default). `completion` is
    /// called once: `true` when the last sample has left the device, `false`
    /// after `stop()`.
    func start(_ audio: VoiceAudio, deviceUID: String?, gain: Float,
               completion: @escaping @Sendable (Bool) -> Void) throws
    func stop()
    /// How far behind the samples are heard, in ms, once `start` has
    /// returned — Bluetooth or AirPlay can be a second or two. The last
    /// sample's word comes that much later, so the watchdog waits it too.
    var presentationLatencyMs: Int { get }
}

extension AudioOutput {
    var presentationLatencyMs: Int { 0 }
}

/// Lead → play → tail → unkey, with abort at every point. `keyRadio(false)`
/// always precedes the terminal event, so Esc is never waiting on a callback,
/// and a timer or completion that wakes up after a stop finds its play gone
/// and does nothing. A play the output never ends is ended by a watchdog
/// (`armWatchdog`). Phone recordings and RTTY tones through a sound card
/// both play here, so both have it.
final class VoicePlayer: VoicePlaying, @unchecked Sendable {
    typealias Schedule = @Sendable (_ delayMs: Int, _ block: @escaping @Sendable () -> Void) -> Void

    private typealias Active = (keyRadio: (@Sendable (Bool) -> Void)?,
                                onEvent: @Sendable (TransmitAudioEvent) -> Void)

    /// What a play that never heard its last sample leave says.
    static let outputLostReason = "The radio's audio output went away."
    /// How long past the clip and its tail the watchdog waits.
    static let watchdogMarginMs = 1000

    private let output: any AudioOutput
    private let schedule: Schedule
    private let watchdog: Schedule
    private let lock = NSLock()
    /// Incremented on every play and every finish; a block that wakes up with
    /// a stale generation belongs to a play that is over.
    private var generation = 0
    private var active: Active?
    /// The play whose last sample the output said had left — its tail is
    /// running, so the watchdog has nothing to do.
    private var playedOut: Int?

    init(output: any AudioOutput,
         schedule: @escaping Schedule = VoicePlayer.dispatch,
         watchdog: @escaping Schedule = VoicePlayer.dispatch) {
        self.output = output
        self.schedule = schedule
        self.watchdog = watchdog
    }

    static let dispatch: Schedule = { ms, block in
        DispatchQueue.global(qos: .userInteractive)
            .asyncAfter(deadline: .now() + .milliseconds(ms), execute: block)
    }

    func play(_ audio: VoiceAudio, deviceUID: String?, gain: Float,
              keyRadio: (@Sendable (Bool) -> Void)?, leadMs: Int, tailMs: Int,
              onEvent: @escaping @Sendable (TransmitAudioEvent) -> Void) {
        stop()
        let gen: Int = lock.withLock {
            generation += 1
            active = (keyRadio, onEvent)
            return generation
        }
        keyRadio?(true)

        let begin: @Sendable () -> Void = { [weak self] in
            guard let self, self.isCurrent(gen) else { return }
            do {
                try self.output.start(audio, deviceUID: deviceUID, gain: gain) { [weak self] playedToEnd in
                    guard let self, playedToEnd, self.isCurrent(gen) else { return }
                    self.lock.withLock { self.playedOut = gen }
                    let end: @Sendable () -> Void = { [weak self] in
                        guard let self, let done = self.finish(gen) else { return }
                        done.keyRadio?(false)
                        done.onEvent(.finished)
                    }
                    if keyRadio != nil, tailMs > 0 { self.schedule(tailMs, end) } else { end() }
                }
                onEvent(.started)
                self.armWatchdog(gen, audio: audio, tailMs: keyRadio != nil ? tailMs : 0)
            } catch {
                guard let done = self.finish(gen) else { return }
                done.keyRadio?(false)
                done.onEvent(.failed(error.localizedDescription))
            }
        }
        if keyRadio != nil, leadMs > 0 { schedule(leadMs, begin) } else { begin() }
    }

    func stop() {
        guard let done = finish(nil) else { return }
        output.stop()
        done.keyRadio?(false)
        done.onEvent(.stopped)
    }

    /// An output that loses its device mid-clip (a USB codec pulled) may
    /// never say its last sample left, and then nothing would end the play:
    /// the radio stays keyed, and whoever waits — the queue, repeat CQ —
    /// waits for ever. So once the clip, its tail and `watchdogMarginMs` have
    /// passed with no word — and the output's own latency, so a slow device
    /// is not cut short — the play is ended here: the output stopped, the
    /// radio unkeyed, and `.failed` with a fixed sentence. A play whose last
    /// sample did leave, or that ended any other way, is left alone.
    private func armWatchdog(_ gen: Int, audio: VoiceAudio, tailMs: Int) {
        let clipMs = Int((Double(audio.samples.count) / audio.sampleRate * 1000).rounded(.up))
        let latencyMs = max(0, output.presentationLatencyMs)
        let deadline = clipMs + tailMs + Self.watchdogMarginMs + latencyMs
        watchdog(deadline) { [weak self] in
            guard let self else { return }
            let heardTheEnd = self.lock.withLock { self.playedOut == gen }
            guard !heardTheEnd, let done = self.finish(gen) else { return }
            Self.log.notice("play \(gen, privacy: .public): no end from the output \(deadline, privacy: .public) ms after it started — stopped and unkeyed")
            self.output.stop()
            done.keyRadio?(false)
            done.onEvent(.failed(Self.outputLostReason))
        }
    }

    private static let log = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "voice")

    private func isCurrent(_ gen: Int) -> Bool {
        lock.withLock { generation == gen && active != nil }
    }

    /// Takes the active play if `gen` is current (or whatever is active, when
    /// nil), bumping the generation so nothing stale can fire afterwards.
    private func finish(_ gen: Int?) -> Active? {
        lock.withLock {
            guard let current = active, gen == nil || gen == generation else { return nil }
            active = nil
            generation += 1
            return current
        }
    }
}

/// `AVAudioEngine` → the chosen output device. Thin on purpose: everything
/// decidable is decided in `VoicePlayer`, and this only turns a buffer into
/// sound on one device and says when the last sample has gone.
final class EngineAudioOutput: AudioOutput, @unchecked Sendable {
    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var latencyMs = 0

    /// The running engine's output latency, read when it started.
    var presentationLatencyMs: Int { lock.withLock { latencyMs } }

    /// The words reach the radio bar, so they never carry the device's UID;
    /// the UID goes to the log.
    enum OutputError: Error, LocalizedError {
        case deviceNotFound(String)
        case format

        var errorDescription: String? {
            switch self {
            case .deviceNotFound:
                "The radio's audio output device is not connected."
            case .format:
                "Could not build an audio buffer for the device."
            }
        }
    }

    private static let log = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "voice")

    func start(_ audio: VoiceAudio, deviceUID: String?, gain: Float,
               completion: @escaping @Sendable (Bool) -> Void) throws {
        stop()
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        if let uid = deviceUID {
            guard let deviceID = AudioDevices.deviceID(uid: uid),
                  let unit = engine.outputNode.audioUnit else {
                Self.log.notice("output device \(uid, privacy: .public) is not listed")
                throw OutputError.deviceNotFound(uid)
            }
            var id = deviceID
            let status = AudioUnitSetProperty(
                unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                &id, UInt32(MemoryLayout<AudioDeviceID>.size))
            guard status == noErr else {
                Self.log.notice("output device \(uid, privacy: .public) refused to be the output (OSStatus \(status, privacy: .public))")
                throw OutputError.deviceNotFound(uid)
            }
        }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: audio.sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format,
                                            frameCapacity: AVAudioFrameCount(max(1, audio.samples.count))),
              let channel = buffer.floatChannelData?[0]
        else { throw OutputError.format }
        buffer.frameLength = AVAudioFrameCount(audio.samples.count)
        for (i, s) in audio.samples.enumerated() { channel[i] = max(-1, min(1, s * gain)) }

        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        try engine.start()
        let latency = Int((max(0, engine.outputNode.presentationLatency) * 1000).rounded(.up))
        lock.withLock { self.engine = engine; self.player = player; self.latencyMs = latency }
        player.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { type in
            completion(type == .dataPlayedBack)
        }
        player.play()
    }

    func stop() {
        let (e, p): (AVAudioEngine?, AVAudioPlayerNode?) = lock.withLock {
            defer { engine = nil; player = nil }
            return (engine, player)
        }
        p?.stop()
        e?.stop()
    }
}
