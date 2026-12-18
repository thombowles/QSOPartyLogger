import Foundation
import AVFoundation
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
    /// Whether this app may hear audio inputs, as macOS has it now. Read,
    /// never asked: asking shows the operator a prompt.
    var permission: AudioInputPermission { get }
    /// Ask macOS to ask the operator — the prompt the recorder raises too.
    /// Called only while `permission` is `.notAsked`, and only from a start
    /// (the pane showing with an input chosen). `answer` comes once, on any
    /// thread: true when access was given.
    func requestPermission(_ answer: @escaping @Sendable (Bool) -> Void)
    /// The device's sample rate as it stands, read without opening anything;
    /// nil when the device is absent.
    func sampleRate(deviceUID: String) -> Double?
    /// Open the device and deliver its first channel's samples as they arrive
    /// (any thread). `onChange` says what changed under the open capture
    /// (any thread, never from inside a CoreAudio callback, and only once the
    /// capture is running). Returns the rate the samples really arrive at.
    /// Throws an `AudioInputError` when the device is absent, refuses to be
    /// the capture's device, or has no input; anything else as it comes.
    func start(deviceUID: String, onSamples: @escaping @Sendable ([Float]) -> Void,
               onChange: @escaping @Sendable (AudioInputChange) -> Void) throws -> Double
    /// Close the device, if open. Idempotent.
    func stop()
}

/// macOS's word on this app hearing audio inputs (Privacy & Security ›
/// Microphone — a USB sound card is an audio input like any other).
enum AudioInputPermission: Sendable {
    case allowed
    /// Not asked yet: the first start asks the operator, and opens the
    /// device once access is given.
    case notAsked
    case denied
    /// Set by a profile or Screen Time; the operator may not be able to change it.
    case restricted
}

/// What changed under an open capture.
enum AudioInputChange: Equatable, Sendable {
    /// The device itself says it is gone (`kAudioDevicePropertyDeviceIsAlive`).
    case deviceGone
    /// The device's nominal sample rate moved.
    case sampleRateChanged
    /// The engine stopped itself because some hardware it uses changed — not
    /// necessarily this device (an output appearing does it too).
    case engineReconfigured
}

/// Why a device was not opened. The descriptions are for the log, never the
/// pane: they carry the device's UID.
enum AudioInputError: LocalizedError {
    case deviceNotFound(String)
    /// Present, but it would not be made the capture's device.
    case deviceRefused(String, OSStatus)
    case noInput(String)

    var errorDescription: String? {
        switch self {
        case .deviceNotFound(let uid): "The audio device \(uid) is not connected."
        case .deviceRefused(let uid, let status): "The audio device \(uid) refused to be the input (OSStatus \(status))."
        case .noInput(let uid): "The audio device \(uid) has no input."
        }
    }
}

/// A sound card as a receive source: opened on `startReceiveAudio()`, closed
/// on `stopReceiveAudio()`, and every failure — absent, refusing, no input,
/// access off, gone mid-contest — reported once, in fixed words, with the
/// capture stopped. What the device did is logged with its UID; the words the
/// pane shows never carry it.
///
/// A change that is not the device going is not a failure: the engine
/// stopping for another device's sake, or this device's rate moving, opens
/// the capture again and says nothing; samples arriving at a rate other than
/// the one promised at `init` are converted to it, so the decoder built for
/// that rate goes on decoding. More than `reopenLimit` reopens in
/// `reopenWindow` seconds is a failure. A failed source is not retried here:
/// it says so (`hasFailed`), and the app builds a new one to try again — on
/// a device-list change, or, for a capture that gave up on reopens, once its
/// window has passed (`onMayTryAgain`).
final class SoundCardReceiveAudio: ReceiveAudioSource, @unchecked Sendable {

    static let notConnectedReason = "The audio device for the radio's receive audio is not connected."
    static let wentAwayReason = "The radio's receive audio device went away."
    static let refusedReason = "The radio's receive audio device is connected but would not open for listening."
    static let noInputReason = "The device chosen for the radio's receive audio has no input — choose the one the radio's audio goes into."
    static let couldNotOpenReason = "The radio's receive audio device could not be opened."
    static let accessDeniedReason = "This app may not hear audio inputs. Allow it in System Settings › Privacy & Security › Microphone, then show the pane again."
    static let accessRestrictedReason = "Audio inputs are restricted on this Mac (System Settings › Privacy & Security › Microphone), so the radio's receive audio cannot be heard."

    /// The rate assumed for a device absent when the source is built, so a
    /// pipeline can still be made; the start then fails with words.
    static let absentDeviceRate = 48_000.0

    private static let log = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "rtty")

    let deviceUID: String
    /// The rate samples are delivered at: the device's, read when the source
    /// was built.
    let receiveSampleRate: Double

    private let input: any AudioInput
    private let lock = NSLock()
    private var _onReceiveAudio: (@Sendable ([Float]) -> Void)?
    private var _onReceiveAudioEvent: (@Sendable (ReceiveAudioEvent) -> Void)?

    private enum State { case idle, starting(Int), running(Int) }
    private var state = State.idle
    /// Counts the captures opened; each one's callbacks carry its number,
    /// so a late word from a capture let go is recognised and dropped.
    private var generation = 0
    /// The running capture's conversion to `receiveSampleRate`; nil when the
    /// device delivers at that rate.
    private var resampler: StreamResampler?
    /// A capture still opening when a change was heard: looked at once open.
    private var recheckPending: Int?
    /// The operator is being asked for microphone access; the answer has
    /// not come.
    private var asking = false
    /// The capture the answer opens: the latest started while asking.
    private var waitingForAccess: Int?

    var onReceiveAudio: (@Sendable ([Float]) -> Void)? {
        get { lock.withLock { _onReceiveAudio } }
        set { lock.withLock { _onReceiveAudio = newValue } }
    }

    var onReceiveAudioEvent: (@Sendable (ReceiveAudioEvent) -> Void)? {
        get { lock.withLock { _onReceiveAudioEvent } }
        set { lock.withLock { _onReceiveAudioEvent = newValue } }
    }

    /// More reopens than this within `reopenWindow` seconds is a capture that
    /// cannot settle: it fails, in words, rather than chop the decoding.
    static let reopenLimit = 3
    static let reopenWindow: TimeInterval = 10

    private let clock: @Sendable () -> TimeInterval
    /// When the running capture was reopened, within the last window.
    private var reopenTimes: [TimeInterval] = []
    private var _hasFailed = false

    /// Whether the last capture failed and has not been started again — what
    /// the app asks when the device list changes with this device still on
    /// it, so a source that failed for good is replaced by a new one.
    var hasFailed: Bool { lock.withLock { _hasFailed } }

    typealias After = @Sendable (_ seconds: TimeInterval, _ block: @escaping @Sendable () -> Void) -> Void
    private let after: After
    private var _onMayTryAgain: (@Sendable () -> Void)?
    /// The capture whose giving up the word due at the end of its window is
    /// about; a start since makes the word stale.
    private var gaveUpCapture: Int?

    /// Said once, `reopenWindow` seconds after a capture gave up on too many
    /// reopens, if it has not been started since: the allowance is whole
    /// again, so the app may build a new source on the same device (a
    /// deliberate rate change posts two changes, and two such in ten seconds
    /// use up the allowance — that must not deafen the pane until it is
    /// toggled). Any other failure waits for the device list, as before.
    var onMayTryAgain: (@Sendable () -> Void)? {
        get { lock.withLock { _onMayTryAgain } }
        set { lock.withLock { _onMayTryAgain = newValue } }
    }

    /// Reads the device's rate; opens nothing.
    init(deviceUID: String, input: any AudioInput = EngineAudioInput(),
         clock: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         after: @escaping After = SoundCardReceiveAudio.dispatchAfter) {
        self.deviceUID = deviceUID
        self.input = input
        self.clock = clock
        self.after = after
        receiveSampleRate = input.sampleRate(deviceUID: deviceUID) ?? Self.absentDeviceRate
    }

    static let dispatchAfter: After = { seconds, block in
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + seconds, execute: block)
    }

    /// Let go while open: the device is closed with it.
    deinit {
        if case .idle = state { return }
        input.stop()
    }

    /// Idempotent; keys nothing.
    func startReceiveAudio() {
        let id: Int? = lock.withLock {
            guard case .idle = state else { return nil }
            generation += 1
            state = .starting(generation)
            reopenTimes = []
            _hasFailed = false
            gaveUpCapture = nil
            return generation
        }
        guard let id else { return }
        open(id, reopening: false)
    }

    /// Stopping a capture that is not open does nothing.
    func stopReceiveAudio() {
        let open: Bool = lock.withLock {
            if case .idle = state { return false }
            state = .idle
            resampler = nil
            return true
        }
        guard open else { return }
        input.stop()
        Self.log.notice("sound card \(self.deviceUID, privacy: .public) receive audio stopped")
        report(.stopped)
    }

    // MARK: Inside

    /// Open capture `id`, which is `.starting`. A first open reports
    /// `.started`; a reopen after a change says nothing unless it fails.
    private func open(_ id: Int, reopening: Bool) {
        switch input.permission {
        case .denied:
            fail(id, Self.accessDeniedReason, log: "microphone access is off for this app")
        case .restricted:
            fail(id, Self.accessRestrictedReason, log: "microphone access is restricted on this Mac")
        case .notAsked:
            ask(for: id, reopening: reopening)
        case .allowed:
            openDevice(id, reopening: reopening)
        }
    }

    /// Not yet asked: the operator is asked — once, however many starts
    /// come while the prompt is up — as the recorder asks before it records
    /// (final review Important 3). A start is the operator's own act (the
    /// pane showing with an input chosen), so the prompt never comes from a
    /// connect or from stepping past devices. The answer opens the capture
    /// waiting then, if any; one stopped meanwhile stays closed.
    private func ask(for id: Int, reopening: Bool) {
        let first: Bool = lock.withLock {
            waitingForAccess = id
            defer { asking = true }
            return !asking
        }
        guard first else { return }
        Self.log.notice("sound card \(self.deviceUID, privacy: .public): asking for microphone access")
        input.requestPermission { [weak self] granted in self?.accessAnswered(granted, reopening: reopening) }
    }

    private func accessAnswered(_ granted: Bool, reopening: Bool) {
        let id: Int? = lock.withLock {
            asking = false
            defer { waitingForAccess = nil }
            guard let id = waitingForAccess, case .starting(id) = state else { return nil }
            return id
        }
        Self.log.notice("sound card \(self.deviceUID, privacy: .public): microphone access \(granted ? "given" : "refused", privacy: .public)\(id == nil ? " — no capture waits" : "", privacy: .public)")
        guard let id else { return }
        if granted {
            openDevice(id, reopening: reopening)
        } else {
            fail(id, Self.accessDeniedReason, log: "microphone access was refused at the prompt")
        }
    }

    private func openDevice(_ id: Int, reopening: Bool) {
        let rate: Double
        do {
            rate = try input.start(
                deviceUID: deviceUID,
                onSamples: { [weak self] samples in self?.deliver(samples, from: id) },
                onChange: { [weak self] change in self?.changed(change, from: id) })
        } catch {
            // A reopen that fails because the device is leaving as it is
            // opened: it went away, whatever the engine called it.
            let gone = reopening && input.sampleRate(deviceUID: deviceUID) == nil
            fail(id, gone ? Self.wentAwayReason : Self.words(for: error, reopening: reopening),
                 log: error.localizedDescription + (gone ? " — and the device is no longer listed" : ""))
            return
        }
        let converter = rate == receiveSampleRate ? nil : StreamResampler(from: rate, to: receiveSampleRate)
        let outcome: (open: Bool, closedMeanwhile: Bool, recheck: Bool) = lock.withLock {
            guard case .starting(id) = state else {
                if case .idle = state { return (false, true, false) }
                return (false, false, false)
            }
            state = .running(id)
            resampler = converter
            let recheck = recheckPending == id
            recheckPending = nil
            return (true, false, recheck)
        }
        guard outcome.open else {
            // Stopped or lost while it opened: what was opened is closed.
            if outcome.closedMeanwhile { input.stop() }
            return
        }
        let converted = converter == nil ? "" : ", converted to \(Int(receiveSampleRate)) Hz"
        Self.log.notice("sound card \(self.deviceUID, privacy: .public) receive audio \(reopening ? "reopened" : "started", privacy: .public) at \(rate, privacy: .public) Hz\(converted, privacy: .public)")
        if !reopening { report(.started) }
        if outcome.recheck { changed(.engineReconfigured, from: id) }
    }

    /// The fixed sentence for a failed open. A device that vanished between
    /// a change and the reopen went away; it was not "not connected".
    private static func words(for error: any Error, reopening: Bool) -> String {
        switch error {
        case AudioInputError.deviceNotFound: reopening ? wentAwayReason : notConnectedReason
        case AudioInputError.deviceRefused: refusedReason
        case AudioInputError.noInput: noInputReason
        default: couldNotOpenReason
        }
    }

    /// Capture `id` did not open: back to idle and said once.
    private func fail(_ id: Int, _ words: String, log detail: String) {
        let current: Bool = lock.withLock {
            guard case .starting(id) = state else { return false }
            state = .idle
            _hasFailed = true
            return true
        }
        guard current else { return }
        Self.log.notice("sound card \(self.deviceUID, privacy: .public) not opened: \(detail, privacy: .public)")
        report(.failed(words))
    }

    private func deliver(_ samples: [Float], from id: Int) {
        let (handler, converter): ((@Sendable ([Float]) -> Void)?, StreamResampler?) = lock.withLock {
            guard case .running(id) = state else { return (nil, nil) }
            return (_onReceiveAudio, resampler)
        }
        guard let handler else { return }
        handler(converter?.process(samples) ?? samples)
    }

    /// Something changed under capture `id`. The device going is a loss; any
    /// other change is looked at again: the device absent is a loss too,
    /// present it is opened again.
    private func changed(_ change: AudioInputChange, from id: Int) {
        enum Phase { case running, starting, stale }
        let phase: Phase = lock.withLock {
            switch state {
            case .running(id):
                return .running
            case .starting(id):
                if change != .deviceGone { recheckPending = id }
                return .starting
            default:
                return .stale
            }
        }
        switch (phase, change) {
        case (.stale, _), (.starting, .sampleRateChanged), (.starting, .engineReconfigured):
            return
        case (_, .deviceGone):
            lost("the device says it is gone", from: id)
        case (.running, _):
            guard input.sampleRate(deviceUID: deviceUID) != nil else {
                lost("\(change); the device is no longer listed", from: id)
                return
            }
            reopen(from: id, because: change)
        }
    }

    /// Open the capture again on the same device, under a new number — at
    /// most `reopenLimit` times in `reopenWindow` seconds. One more is a
    /// capture that cannot settle (an engine that reconfigures itself as
    /// soon as it starts): it fails in words, and the log says why, rather
    /// than chop the decoding with restarts the pane never explains.
    private func reopen(from id: Int, because change: AudioInputChange) {
        enum Outcome { case stale, gaveUp(Int), reopen(Int) }
        let now = clock()
        let outcome: Outcome = lock.withLock {
            guard case .running(id) = state else { return .stale }
            reopenTimes.removeAll { now - $0 >= Self.reopenWindow }
            guard reopenTimes.count < Self.reopenLimit else {
                state = .idle
                resampler = nil
                _hasFailed = true
                gaveUpCapture = id
                return .gaveUp(reopenTimes.count)
            }
            reopenTimes.append(now)
            generation += 1
            state = .starting(generation)
            resampler = nil
            return .reopen(generation)
        }
        switch outcome {
        case .stale:
            return
        case .gaveUp(let count):
            input.stop()
            Self.log.notice("sound card \(self.deviceUID, privacy: .public): \(String(describing: change), privacy: .public) after \(count, privacy: .public) reopens in \(Int(Self.reopenWindow), privacy: .public) s — giving up, capture stopped")
            report(.failed(Self.couldNotOpenReason))
            after(Self.reopenWindow) { [weak self] in self?.windowPassed(after: id) }
        case .reopen(let next):
            Self.log.notice("sound card \(self.deviceUID, privacy: .public): \(String(describing: change), privacy: .public) — reopening")
            input.stop()
            open(next, reopening: true)
        }
    }

    /// The window of capture `id`'s giving up has passed: said once, unless
    /// it was started since.
    private func windowPassed(after id: Int) {
        let handler: (@Sendable () -> Void)? = lock.withLock {
            guard gaveUpCapture == id, _hasFailed else { return nil }
            gaveUpCapture = nil
            return _onMayTryAgain
        }
        guard let handler else { return }
        Self.log.notice("sound card \(self.deviceUID, privacy: .public): \(Int(Self.reopenWindow), privacy: .public) s since giving up — it may be tried again")
        handler()
    }

    /// Once per capture: a second word, or one from a capture let go, is
    /// dropped.
    private func lost(_ why: String, from id: Int) {
        let current: Bool = lock.withLock {
            switch state {
            case .running(id), .starting(id):
                state = .idle
                resampler = nil
                _hasFailed = true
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

/// Converts a stream of blocks from one sample rate to another by linear
/// interpolation, carrying its place across blocks, so the blocks a device
/// happens to deliver in change nothing. Enough for RTTY's tones, which sit
/// near 2 kHz, far below either rate's limit. Used from one thread at a time.
///
/// Known limit: there is no anti-alias filter. The app asks a device for no
/// rate — the rate promised is the device's own when the source was built —
/// so conversion happens only when the device opens, or is changed, at
/// another rate afterwards (in Audio MIDI Setup, or by another program).
/// Where that rate is higher (48 kHz raised to 96 kHz, 44.1 kHz to 48 kHz)
/// this converts down, and whatever the device carries above half the
/// promised rate folds into the audio the decoder hears. A radio's receive
/// audio holds little there, but that is unproven on the air.
final class StreamResampler: @unchecked Sendable {
    /// Input samples per output sample.
    private let step: Double
    /// Where the next output sample falls, counted from `carried` (index 0).
    private var position: Double = 0
    /// The last input sample of the block before.
    private var carried: Float?

    init(from: Double, to: Double) {
        step = from / to
    }

    func process(_ input: [Float]) -> [Float] {
        guard !input.isEmpty else { return [] }
        let x = carried.map { [$0] + input } ?? input
        var out: [Float] = []
        out.reserveCapacity(Int(Double(input.count) / step) + 2)
        while true {
            let i = Int(position)
            guard i + 1 < x.count else { break }
            let f = Float(position - Double(i))
            out.append(x[i] + (x[i + 1] - x[i]) * f)
            position += step
        }
        position -= Double(x.count - 1)
        carried = x[x.count - 1]
        return out
    }
}

/// `AVAudioEngine` input tap on the chosen device, the first channel only.
/// Thin on purpose, like `EngineAudioOutput`: not unit-tested, because it is
/// the one place a real device is opened. It listens on the device itself —
/// alive, and its rate — and on the engine stopping itself, and hands each
/// to `onChange` on a queue of its own, never from inside the callback, so
/// the capture may be closed and reopened from there.
final class EngineAudioInput: AudioInput, @unchecked Sendable {
    private static let log = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "rtty")
    /// How often one engine is started again in place before its changes
    /// are told upward.
    private static let restartsInPlace = 2
    /// Counted on the change queue only.
    private final class RestartCount: @unchecked Sendable {
        private var count = 0
        func next() -> Int { count += 1; return count }
    }
    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var observer: (any NSObjectProtocol)?
    private var listener: (device: AudioObjectID, block: AudioObjectPropertyListenerBlock)?
    /// Where CoreAudio calls the listener.
    private let halQueue = DispatchQueue(label: "org.b5n.QSOPartyLogger.sound-card.hal")
    /// Where `onChange` is called.
    private let changeQueue = DispatchQueue(label: "org.b5n.QSOPartyLogger.sound-card.change")

    deinit { stop() }

    var permission: AudioInputPermission {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        case .denied: .denied
        case .restricted: .restricted
        @unknown default: .denied
        }
    }

    /// The same request the recorder makes (`VoiceMessagesPane`).
    func requestPermission(_ answer: @escaping @Sendable (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { granted in answer(granted) }
    }

    func sampleRate(deviceUID: String) -> Double? {
        AudioDevices.inputSampleRate(uid: deviceUID)
    }

    func start(deviceUID: String, onSamples: @escaping @Sendable ([Float]) -> Void,
               onChange: @escaping @Sendable (AudioInputChange) -> Void) throws -> Double {
        stop()
        guard let deviceID = AudioDevices.deviceID(uid: deviceUID) else {
            throw AudioInputError.deviceNotFound(deviceUID)
        }
        let engine = AVAudioEngine()
        guard let unit = engine.inputNode.audioUnit else {
            throw AudioInputError.deviceRefused(deviceUID, -1)
        }
        var id = deviceID
        let status = AudioUnitSetProperty(
            unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
            &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        guard status == noErr else { throw AudioInputError.deviceRefused(deviceUID, status) }
        let format = engine.inputNode.inputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw AudioInputError.noInput(deviceUID) }
        let tap: AVAudioNodeTapBlock = { buffer, _ in
            guard let data = buffer.floatChannelData else { return }
            let n = Int(buffer.frameLength)
            onSamples(Array(UnsafeBufferPointer(start: data[0], count: n)))
        }
        engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: format, block: tap)
        lock.withLock { self.engine = engine }
        do {
            try engine.start()
        } catch {
            stop()
            throw error
        }

        // Listened to only once running, so nothing heard during the start
        // can close an engine that is then started anyway.
        let changeQueue = self.changeQueue
        let tell: @Sendable (AudioInputChange) -> Void = { change in changeQueue.async { onChange(change) } }
        // An engine given a device other than the default one says its
        // configuration changed a moment after it starts, and stops itself:
        // seen on a QMX's sound card, 2026-12-17, 80 ms after every open, so
        // that a new engine on each change never settled. The same engine is
        // started again in place — no device is set, so nothing changes
        // again — while the rate is the one the capture was opened at. A
        // different rate, a start that fails, or a third change in this
        // engine's life is told upward, where the capture is opened afresh.
        let restarts = RestartCount()
        let observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self, weak engine] _ in
            changeQueue.async {
                guard let self, let engine, self.lock.withLock({ self.engine === engine }) else { return }
                let now = engine.inputNode.inputFormat(forBus: 0)
                guard restarts.next() <= Self.restartsInPlace,
                      now.sampleRate == format.sampleRate, now.channelCount > 0 else {
                    onChange(.engineReconfigured)
                    return
                }
                engine.inputNode.removeTap(onBus: 0)
                engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: now, block: tap)
                do {
                    try engine.start()
                    Self.log.notice("sound card \(deviceUID, privacy: .public): the engine reconfigured itself; started again in place at \(now.sampleRate, privacy: .public) Hz")
                } catch {
                    Self.log.notice("sound card \(deviceUID, privacy: .public): the engine reconfigured itself and would not start again: \(error.localizedDescription, privacy: .public)")
                    onChange(.engineReconfigured)
                }
            }
        }
        let block: AudioObjectPropertyListenerBlock = { count, addresses in
            for address in UnsafeBufferPointer(start: addresses, count: Int(count)) {
                switch address.mSelector {
                case kAudioDevicePropertyDeviceIsAlive:
                    if !Self.isAlive(deviceID) { tell(.deviceGone) }
                case kAudioDevicePropertyNominalSampleRate:
                    tell(.sampleRateChanged)
                default:
                    break
                }
            }
        }
        for var address in Self.watched {
            AudioObjectAddPropertyListenerBlock(deviceID, &address, halQueue, block)
        }
        let stillOurs: Bool = lock.withLock {
            guard self.engine === engine else { return false }
            self.observer = observer
            self.listener = (deviceID, block)
            return true
        }
        if !stillOurs {
            // Stopped while the listeners went on: take them off again.
            NotificationCenter.default.removeObserver(observer)
            for var address in Self.watched {
                AudioObjectRemovePropertyListenerBlock(deviceID, &address, halQueue, block)
            }
        }
        return format.sampleRate
    }

    func stop() {
        let (e, o, l) = lock.withLock {
            defer { engine = nil; observer = nil; listener = nil }
            return (engine, observer, listener)
        }
        if let o { NotificationCenter.default.removeObserver(o) }
        if let l {
            for var address in Self.watched {
                AudioObjectRemovePropertyListenerBlock(l.device, &address, halQueue, l.block)
            }
        }
        e?.inputNode.removeTap(onBus: 0)
        e?.stop()
    }

    private static let watched: [AudioObjectPropertyAddress] = [
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsAlive,
                                   mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain),
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate,
                                   mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain),
    ]

    /// A device that cannot be asked is taken as gone.
    private static func isAlive(_ device: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsAlive,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var alive: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &alive) == noErr else { return false }
        return alive != 0
    }
}
