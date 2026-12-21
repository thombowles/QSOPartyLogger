import Foundation
import Observation
import os

/// One line of the RTTY pane: a transmission heard, or one this station sent.
struct RTTYLine: Identifiable, Equatable {
    /// A heard line's id is its burst's, so a burst rewritten while it is
    /// open replaces its line instead of adding another.
    let id: UUID
    var time: Date
    var characters: [RTTYCharacter]
    var isOwn: Bool

    var text: String { String(characters.map(\.character)) }
}

/// What the call finder may consult (design 2026-12-09, "Calls", test 4):
/// super check partial, the contest's call history, the log, cluster spots —
/// and this station's call, which is never a call heard, and the contest's
/// CQ word. Values, so a list is read off the main actor without a copy.
struct RTTYCallLists: Equatable, Sendable {
    var myCall = ""
    var cqWord: String?
    var superCheck: Set<String> = []
    var callHistory: Set<String> = []
    var log: Set<String> = []
    var spots: Set<String> = []

    /// The longest listed call worth looking for inside garbage.
    static let longestCall = 12

    func isListed(_ call: String) -> Bool {
        superCheck.contains(call) || callHistory.contains(call) || log.contains(call) || spots.contains(call)
    }

    /// The listed calls of four or more characters inside `word`, first
    /// found first.
    func listedCalls(in word: String) -> [String] {
        let characters = Array(word)
        guard characters.count >= 4 else { return [] }
        var found: [String] = []
        for start in characters.indices {
            let last = min(characters.count, start + Self.longestCall)
            guard start + 4 <= last else { break }
            for end in (start + 4)...last {
                let candidate = String(characters[start..<end])
                if !found.contains(candidate), isListed(candidate) { found.append(candidate) }
            }
        }
        return found
    }

    /// The call finder over these lists and the country file. The one place
    /// the app builds one.
    func finder() -> RTTYCallFinder {
        let lists = self
        var cqWords: Set<String> = ["CQ", "DE", "TEST"]
        if let cqWord, !cqWord.isEmpty { cqWords.insert(cqWord.uppercased()) }
        return RTTYCallFinder(
            myCall: myCall,
            entity: { CTYTable.shared?.match(callsign: $0) != nil },
            isListed: { lists.isListed($0) },
            listedCalls: { lists.listedCalls(in: $0) },
            cqWords: cqWords
        )
    }
}

/// The RTTY pane's model (design 2026-12-09, "Receive audio"): owns the
/// receiver, takes the connected radio's receive audio, decodes it off the
/// main actor, and publishes the lines, the calls heard and the tuning
/// display a few times a second.
///
/// One for the app, like the radio it listens to: a radio hands over one
/// receive stream, and every log window shows the same pane. Built by the
/// first log window; tests build their own.
///
/// Receive audio starts when the pane shows and stops when it goes or the
/// radio goes. It is not a transmission and keys nothing (Article 11, "RTTY",
/// as amended 2026-12-09). On a radio whose own modem reads RTTY the source
/// is that modem's text instead (`Source.text`), gathered into the same
/// bursts and lines; there is no tuning display there, and no character is
/// dimmed, because per-bit confidence does not exist on that path.
@MainActor
@Observable
final class RTTYStore {

    enum Status: Equatable {
        /// Not in RTTY: no pane, no stream.
        case hidden
        /// Samples are arriving and being decoded.
        case receiving
        /// The pane shows, but nothing is being decoded — the reason, for the
        /// operator.
        case notReady(String)
    }

    static let shared = RTTYStore()

    /// `/usr/bin/log show --predicate 'category == "rtty"'`. Notice level,
    /// so the lines outlast the quick purge of info lines.
    nonisolated static let log = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "rtty")

    nonisolated static let lineLimit = 2000
    nonisolated static let heardLimit = 10
    /// The tuning display's resolution: bins across four times the shift.
    nonisolated static let spectrumBins = 48
    /// Within this of the tones, both peaks sit on the markers.
    nonisolated static let onTuneHz = 10.0
    /// How often, in seconds of audio, the decoder's progress reaches the
    /// main actor — a completed transmission goes at once.
    nonisolated static let publishInterval: TimeInterval = 0.25
    /// How many transmissions' calls are remembered, so a burst rewritten
    /// while open can take back a call it no longer holds.
    nonisolated static let rememberedBursts = 20

    nonisolated static let waitingReason = "Waiting for the radio's receive audio"
    nonisolated static let stoppedReason = "The radio stopped sending receive audio"
    nonisolated static let noReceiveAudioReason = "This radio does not hand its receive audio to the app"

    private(set) var status: Status = .hidden
    private(set) var lines: [RTTYLine] = []
    /// One entry per call, newest first, at most `heardLimit`.
    private(set) var heard: [RTTYHeardCall] = []
    /// The tuning display: `spectrumBins` levels in dB around the tones.
    private(set) var spectrum: [Float] = []
    /// The tuning error, in Hz — meaningful only while `isSquelchOpen`.
    private(set) var offsetHz: Double = 0
    private(set) var isSquelchOpen = false
    /// The tones the decoder listens for, from the radio's driver.
    private(set) var tones: RTTYTones = .lowerSideband
    private(set) var isTransmitting = false
    /// Whether there is a tuning display to draw: false while the text comes
    /// from a radio's own modem, which hands over characters and no audio —
    /// no spectrum, no markers, no "On tune" (Align is refused there by the
    /// relation, `RadioController.alignUnknownSenseReason`).
    private(set) var hasTuning = true

    // MARK: The whole passband (a radio with wide audio and no panadapter)

    /// The columns of `passbandLevels`.
    nonisolated static let passbandBins = 240
    /// What the radio passes, in audio Hz, as its driver states it; nil for
    /// a radio that states none — no wide strip, no signals found.
    private(set) var passband: ClosedRange<Double>?
    /// The whole passband, `passbandBins` levels in dB, low audio first;
    /// empty with no passband, and just after a QSY.
    private(set) var passbandLevels: [Float] = []
    /// The RTTY signals found in the passband, lowest in the audio first.
    private(set) var signals: [RTTYPassbandSignal] = []

    // MARK: The receive audio, heard on this Mac

    /// Whether the receive audio is being played on this Mac, or why not.
    enum Monitor: Equatable {
        case off
        case on
        /// Asked for, and not playing: the words say why.
        case unavailable(String)
    }

    nonisolated static let monitorSameDeviceReason = "The Mac's sound output is the device the radio's transmit "
        + "audio goes out on, so the receive audio is not played there — it would go back into the radio. "
        + "Choose the Mac's speakers as its output in System Settings › Sound."
    nonisolated static let monitorNoOutputReason = "This Mac has no sound output to play the receive audio on."
    nonisolated static let monitorNoAudioReason = "There is no receive audio to play: the radio's own modem hands "
        + "over text, not audio."
    nonisolated static let monitorWaitingReason = "Nothing to play until the radio's receive audio is coming in."
    nonisolated static let monitorFailedReason = "The Mac's sound output could not be opened to play the receive audio."
    /// More reopens than this after the Mac's output changed, in one asking,
    /// is an output that will not settle.
    nonisolated static let monitorReopenLimit = 5

    /// The receive audio on this Mac's own output (⇧⌘H): off until asked
    /// for, every run. It plays what the source delivers, transmissions
    /// included, and keys nothing.
    private(set) var monitor: Monitor = .off
    /// Where it is played. Set by tests before the pane shows.
    @ObservationIgnored var monitorOutput: any ReceiveAudioMonitoring = EngineReceiveMonitor()
    /// The device the radio's transmit audio goes out on, nil when none is
    /// chosen: the monitor never plays there.
    @ObservationIgnored var radioOutputUID: String? {
        didSet { if radioOutputUID != oldValue { refreshMonitor() } }
    }
    @ObservationIgnored private var monitorWanted = false
    @ObservationIgnored private var monitorOpen = false
    @ObservationIgnored private var monitorOpens = 0
    @ObservationIgnored private var monitorReopens = 0

    /// ⇧⌘H, or the pane's speaker button.
    func toggleMonitor() {
        monitorWanted.toggle()
        monitorReopens = 0
        Self.log.notice("receive monitor \(self.monitorWanted ? "asked for" : "turned off", privacy: .public)")
        refreshMonitor()
    }

    /// Put the monitor where it should be: playing while it is wanted, there
    /// is receive audio, and the Mac's output is not the radio's.
    private func refreshMonitor() {
        closeMonitor()
        guard monitorWanted else {
            setMonitor(.off)
            return
        }
        guard let source else {
            setMonitor(.unavailable(textModem != nil ? Self.monitorNoAudioReason : Self.monitorWaitingReason))
            return
        }
        guard let output = monitorOutput.outputDeviceUID else {
            setMonitor(.unavailable(Self.monitorNoOutputReason))
            return
        }
        guard output != radioOutputUID else {
            setMonitor(.unavailable(Self.monitorSameDeviceReason))
            return
        }
        monitorOpens += 1
        let id = monitorOpens
        do {
            try monitorOutput.start(sampleRate: source.receiveSampleRate) { [weak self] in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.monitorStopped(id) }
                }
            }
        } catch {
            Self.log.notice("receive monitor not opened: \(error.localizedDescription, privacy: .public)")
            setMonitor(.unavailable(Self.monitorFailedReason))
            return
        }
        monitorOpen = true
        setMonitor(.on)
    }

    /// The output stopped by itself — the Mac's output changed. Looked at
    /// again: the new output may be the radio's.
    private func monitorStopped(_ id: Int) {
        guard monitorOpen, id == monitorOpens else { return }
        monitorOpen = false
        monitorReopens += 1
        guard monitorReopens <= Self.monitorReopenLimit else {
            Self.log.notice("receive monitor: the Mac's output will not settle; not opened again")
            setMonitor(.unavailable(Self.monitorFailedReason))
            return
        }
        refreshMonitor()
    }

    private func closeMonitor() {
        guard monitorOpen else { return }
        monitorOpen = false
        monitorOutput.stop()
    }

    private func setMonitor(_ new: Monitor) {
        guard new != monitor else { return }
        monitor = new
        switch new {
        case .off: Self.log.notice("receive monitor off")
        case .on: Self.log.notice("receive monitor playing on the Mac's output")
        case .unavailable(let why): Self.log.notice("receive monitor not playing: \(why, privacy: .public)")
        }
    }

    // MARK: The calls heard, picked (design "Keys"; ruling R20)

    /// The call ⇧⌘↑ / ⇧⌘↓ have selected in the row, nil when none. While
    /// one is selected the text holds still (`shownLines`).
    private(set) var selectedCall: String?
    /// The lines as they stood when the selection began — decoding goes on
    /// in `lines` underneath; nil while nothing is selected.
    private(set) var heldLines: [RTTYLine]?
    /// What the pane's text shows: held while a call is selected, so the
    /// selection does not scroll away; every line since appears, in order,
    /// on release (bounded by `lineLimit`, as `lines` is).
    var shownLines: [RTTYLine] { heldLines ?? lines }
    /// When this station's last transmission ended — in Run the ghost is a
    /// call heard since then (ruling R19). Nil before the first.
    private(set) var transmissionEndedAt: Date?
    /// The newest state of the latest transmission heard — what the offered
    /// exchange reads as it arrives.
    private(set) var latestHeardLine: RTTYLine?
    /// Turns once a second while there are calls heard, so the ghost is
    /// chosen again as a heard call ages past `RTTYGhost.outranksSpotSeconds`.
    private(set) var clockTick = 0

    /// Both peaks on the markers, with a signal there to say so.
    var isOnTune: Bool { isSquelchOpen && abs(offsetHz) <= Self.onTuneHz }

    /// What the call finder consults — set by the log window.
    @ObservationIgnored var callLists = RTTYCallLists() {
        didSet { if callLists != oldValue { finder = nil } }
    }
    @ObservationIgnored var now: () -> Date = { Date() }

    @ObservationIgnored private var finder: RTTYCallFinder?
    @ObservationIgnored private var source: (any ReceiveAudioSource)?
    /// The key of the source attached (`Source.key`): the same key again
    /// changes nothing.
    @ObservationIgnored private var sourceKey: AnyHashable?
    /// The source whose stream last failed, while the pane has stayed shown
    /// on it: not started again until the pane goes or the source changes,
    /// so a source that always fails is not asked again on every update.
    @ObservationIgnored private var failedSource: AnyHashable?
    @ObservationIgnored private var pipeline: RTTYReceivePipeline?
    /// The radio's own modem being read, nil when the source is audio or
    /// there is none.
    @ObservationIgnored private var textModem: (any TextModemCapable)?
    @ObservationIgnored private var burster = RTTYTextBurster()
    /// Counts the streams started; each one's callbacks carry its number, so
    /// a late word from a stream let go is recognised and dropped.
    @ObservationIgnored private var streamCount = 0
    /// The calls each recent burst contributed, oldest burst first.
    @ObservationIgnored private var contributions: [(burst: UUID, calls: [String])] = []
    /// Bursts open when the row was cleared: what they still print adds no
    /// call. Oldest first, at most `rememberedBursts`, like `contributions`.
    @ObservationIgnored private var spentBursts: [UUID] = []
    /// Where the calls heard were heard, for clearing them on a QSY.
    @ObservationIgnored private var heardAtHz: Int?
    /// The stall check: when samples were last seen arriving, by the
    /// pipeline's count.
    @ObservationIgnored private var stallTimer: Timer?
    @ObservationIgnored private var lastArrivalAt: Date?
    @ObservationIgnored private var seenArrivals = 0
    /// The dial last reported, and how many times it has moved: a passband
    /// reading carries the count it was made under.
    @ObservationIgnored private var lastDialHz: Int?
    @ObservationIgnored private var scopeEpoch = 0

    init() {}

    // MARK: Showing and the stream

    /// Where the pane's text comes from, as the caller offers it.
    enum Source {
        /// Receive audio — a radio's own stream or a sound card — and the
        /// tones to listen for, which the caller states: the store does not
        /// ask its source for them. `passband` is what the radio passes,
        /// where its driver states it: the whole of it is then shown and
        /// searched for signals.
        case audio(any ReceiveAudioSource, tones: RTTYTones, passband: ClosedRange<Double>? = nil)
        /// Text the radio's own modem decodes and hands over (Article 11,
        /// "RTTY"): no audio, no tones, no tuning.
        case text(any TextModemCapable)

        /// The object's identity and the tones: the same object offered
        /// with other tones is another receiver. The key holds the object,
        /// so while any key to it is kept (the store keeps a failed one's)
        /// no new source can be built at its address and taken for it. A
        /// radio's modem is keyed by its identity alone, never equal to an
        /// audio key.
        var key: AnyHashable {
            switch self {
            case .audio(let source, let tones, let passband):
                AnyHashable(AudioKey(object: source, mark: tones.mark, space: tones.space, passband: passband))
            case .text(let modem):
                AnyHashable(TextKey(object: modem))
            }
        }

        private struct TextKey: Hashable {
            let object: AnyObject

            static func == (a: TextKey, b: TextKey) -> Bool { a.object === b.object }

            func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(object)) }
        }

        private struct AudioKey: Hashable {
            let object: AnyObject
            let mark: Double
            let space: Double
            let passband: ClosedRange<Double>?

            static func == (a: AudioKey, b: AudioKey) -> Bool {
                a.object === b.object && a.mark == b.mark && a.space == b.space && a.passband == b.passband
            }

            func hash(into hasher: inout Hasher) {
                hasher.combine(ObjectIdentifier(object))
                hasher.combine(mark)
                hasher.combine(space)
                hasher.combine(passband?.lowerBound)
                hasher.combine(passband?.upperBound)
            }
        }
    }

    /// Follow the pane. `showing` false stops the stream and empties the
    /// calls heard; true with a source starts it (once — the same source,
    /// by `Source.key`, again changes nothing); true without one shows
    /// `reason`. A source whose stream failed is not started again while
    /// the pane stays shown on it: its words stay on show until the pane
    /// goes and comes back, or the source changes. Keys nothing.
    func update(showing: Bool, source offered: Source?, reason: String?) {
        guard showing else {
            if status != .hidden {
                Self.log.notice("pane hidden: \(reason ?? "not in RTTY", privacy: .public)")
            }
            detach()
            failedSource = nil
            status = .hidden
            clearHeard()
            heardAtHz = nil
            return
        }
        if let failed = failedSource {
            if let offered, offered.key == failed { return }
            failedSource = nil
        }
        guard let offered else {
            detach()
            let text = reason ?? Self.noReceiveAudioReason
            if status != .notReady(text) {
                Self.log.notice("pane shown, not ready: \(text, privacy: .public)")
                status = .notReady(text)
            }
            return
        }
        if sourceKey == offered.key, pipeline != nil || textModem != nil { return }
        detach()
        switch offered {
        case .audio(let audio, let tones, let passband):
            attach(audio, tones: tones, passband: passband, key: offered.key)
        case .text(let modem):
            attach(modem, key: offered.key)
        }
    }

    /// Read the radio's own modem: its text in, gathered into bursts as the
    /// decoder's are (`RTTYTextBurster`). Receiving from the moment the poll
    /// starts — there is no audio to wait for and no stall to measure — and
    /// no tuning. Keys nothing.
    private func attach(_ modem: any TextModemCapable, key: AnyHashable) {
        streamCount += 1
        let id = streamCount
        burster = RTTYTextBurster()
        modem.onTextReceived = { [weak self] text in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.textArrived(text, from: id) }
            }
        }
        textModem = modem
        sourceKey = key
        if hasTuning { hasTuning = false }
        status = .receiving
        Self.log.notice("pane shown; reading the radio's own modem")
        modem.startTextReceive()
        startStallTimer()
        refreshMonitor()
    }

    private func textArrived(_ text: String, from id: Int) {
        guard textModem != nil, id == streamCount else { return }
        // This station's own transmission, read back or not, is not heard.
        guard !isTransmitting else { return }
        for burst in burster.add(text, at: now()) { receive(burst) }
    }

    /// The radio's modem gone quiet for the hang time completes the line
    /// open. Run by the store's once-a-second timer; tests call it with
    /// `now` turned by hand.
    func checkTextForQuiet() {
        guard textModem != nil else { return }
        for burst in burster.tick(at: now()) { receive(burst) }
    }

    private func attach(_ audio: any ReceiveAudioSource, tones: RTTYTones, passband: ClosedRange<Double>?,
                        key: AnyHashable) {
        self.tones = tones
        let rate = audio.receiveSampleRate
        let pipeline = RTTYReceivePipeline(sampleRate: rate, tones: tones, bins: Self.spectrumBins,
                                           publishInterval: Self.publishInterval,
                                           passband: passband, passbandBins: Self.passbandBins)
        // The scope may have clamped it to what the sample rate carries.
        self.passband = pipeline.passband
        streamCount += 1
        let id = streamCount
        pipeline.deliver = { [weak self] update in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.apply(update, from: id) }
            }
        }
        audio.onReceiveAudio = { [pipeline, monitorOutput] samples in
            pipeline.feed(samples)
            monitorOutput.play(samples)
        }
        audio.onReceiveAudioEvent = { [weak self] event in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.receiveAudioDidReport(event, from: id) }
            }
        }
        pipeline.setPaused(isTransmitting)
        pipeline.resetScope(epoch: scopeEpoch)
        source = audio
        sourceKey = key
        self.pipeline = pipeline
        status = .notReady(Self.waitingReason)
        Self.log.notice("pane shown; receive audio starting at \(rate, privacy: .public) Hz, mark \(tones.mark, privacy: .public) Hz, space \(tones.space, privacy: .public) Hz")
        audio.startReceiveAudio()
        startStallTimer()
        refreshMonitor()
    }

    /// Stop the stream this store started, if any. Its callbacks go first,
    /// so nothing it says afterwards reaches here.
    private func detach() {
        pipeline?.stop()
        pipeline = nil
        if let source {
            source.onReceiveAudio = nil
            source.onReceiveAudioEvent = nil
            source.stopReceiveAudio()
            Self.log.notice("receive audio stopped by the app")
        }
        source = nil
        if let textModem {
            textModem.onTextReceived = nil
            textModem.stopTextReceive()
            Self.log.notice("the radio's own modem no longer read")
        }
        textModem = nil
        burster = RTTYTextBurster()
        if !hasTuning { hasTuning = true }
        sourceKey = nil
        stopStallTimer()
        resetTuning()
        refreshMonitor()
    }

    /// The stream ended or failed on the radio's side. A start cut off by a
    /// disconnect reports `.stopped` with no `.started` before it.
    private func receiveAudioDidReport(_ event: ReceiveAudioEvent, from id: Int) {
        guard pipeline != nil, id == streamCount else { return }
        switch event {
        case .started:
            Self.log.notice("receive audio started")
        case .stopped:
            Self.log.notice("receive audio stopped by the radio")
            release(status: Self.stoppedReason)
        case .failed(let reason):
            Self.log.notice("receive audio failed: \(reason, privacy: .public) — not started again until the pane is shown again or the radio changes")
            failedSource = sourceKey
            release(status: reason)
        }
    }

    /// Let go of a stream the radio has already ended: nothing is sent to it.
    private func release(status reason: String) {
        pipeline?.stop()
        pipeline = nil
        if let source {
            source.onReceiveAudio = nil
            source.onReceiveAudioEvent = nil
        }
        source = nil
        sourceKey = nil
        stopStallTimer()
        resetTuning()
        clearHeard()
        status = .notReady(reason)
        refreshMonitor()
    }

    private func resetTuning() {
        if !spectrum.isEmpty { spectrum = [] }
        if isSquelchOpen { isSquelchOpen = false }
        if offsetHz != 0 { offsetHz = 0 }
        if passband != nil { passband = nil }
        forgetPassband()
    }

    /// The radio was just told to move — a jump, a click on the strip, an
    /// Align: the signals found are where they were, not where they will
    /// be, so a second press before the radio reports its new dial finds
    /// none to act on, instead of jumping again by the same distance.
    func passbandMoved() {
        scopeEpoch &+= 1
        pipeline?.resetScope(epoch: scopeEpoch)
        forgetPassband()
    }

    private func forgetPassband() {
        if !passbandLevels.isEmpty { passbandLevels = [] }
        if !signals.isEmpty { signals = [] }
    }

    // MARK: Decoded text in

    private func apply(_ update: RTTYReceivePipeline.Update, from id: Int) {
        guard pipeline != nil, id == streamCount else { return }
        if status != .receiving {
            Self.log.notice("receiving")
            status = .receiving
        }
        if spectrum != update.spectrum { spectrum = update.spectrum }
        // A reading made before the transmission, delivered after its pause
        // began, is not taken: the tuning stays shut until after it.
        if !isTransmitting {
            if isSquelchOpen != update.isSquelchOpen { isSquelchOpen = update.isSquelchOpen }
            if update.isSquelchOpen, offsetHz != update.offsetHz { offsetHz = update.offsetHz }
        }
        // A reading of the passband made before the last QSY is of another
        // stretch of the band: not taken.
        if update.scopeEpoch == scopeEpoch, !isTransmitting {
            if passbandLevels != update.passbandLevels { passbandLevels = update.passbandLevels }
            if signals != update.signals { signals = update.signals }
        }
        for burst in update.bursts { receive(burst) }
    }

    /// One transmission heard, new or rewritten — the pipeline's path in;
    /// tests hand bursts here directly. Nothing is taken while this station
    /// transmits.
    func receive(_ burst: RTTYBurst) {
        guard !isTransmitting, !burst.characters.isEmpty else { return }
        let at = now()
        if let i = lines.lastIndex(where: { $0.id == burst.id }) {
            lines[i].characters = burst.characters
            latestHeardLine = lines[i]
        } else {
            let line = RTTYLine(id: burst.id, time: at, characters: burst.characters, isOwn: false)
            append(line)
            latestHeardLine = line
        }
        guard !spentBursts.contains(burst.id) else { return }
        if finder == nil { finder = callLists.finder() }
        guard let finder else { return }
        let found = finder.calls(in: burst, at: at)
        remember(found, from: burst.id)
        if burst.isComplete {
            let calls = found.map(\.call).joined(separator: " ")
            Self.log.notice("burst complete: \(burst.characters.count, privacy: .public) characters; calls: \(calls.isEmpty ? "none" : calls, privacy: .public)")
        }
    }

    /// Take the calls a burst now holds: one it held before and no longer
    /// does leaves the row (unless another burst holds it); one new to it
    /// goes to the front.
    private func remember(_ found: [RTTYHeardCall], from burst: UUID) {
        let calls = found.map(\.call)
        let previous: [String]
        if let i = contributions.firstIndex(where: { $0.burst == burst }) {
            previous = contributions[i].calls
            contributions[i].calls = calls
        } else {
            previous = []
            contributions.append((burst, calls))
            if contributions.count > Self.rememberedBursts {
                contributions.removeFirst(contributions.count - Self.rememberedBursts)
            }
        }
        for gone in previous where !calls.contains(gone)
            && !contributions.contains(where: { $0.calls.contains(gone) }) {
            heard.removeAll { $0.call == gone }
        }
        for call in found {
            // Already taken from this burst: it keeps its place — or stays
            // out, if newer calls have pushed it off the end.
            if previous.contains(call.call) {
                if let i = heard.firstIndex(where: { $0.call == call.call }), heard[i].isListed != call.isListed {
                    heard[i].isListed = call.isListed
                }
                continue
            }
            heard.removeAll { $0.call == call.call }
            heard.insert(call, at: 0)
        }
        if heard.count > Self.heardLimit { heard.removeLast(heard.count - Self.heardLimit) }
        releaseIfTheSelectionLeft()
    }

    private func append(_ line: RTTYLine) {
        lines.append(line)
        if lines.count > Self.lineLimit { lines.removeFirst(lines.count - Self.lineLimit) }
    }

    // MARK: The operator's side

    /// What this station sent, as a line of its own.
    func noteSent(_ text: String, at date: Date) {
        let characters = text.map { RTTYCharacter(character: $0, confidence: 1, time: 0) }
        append(RTTYLine(id: UUID(), time: date, characters: characters, isOwn: true))
    }

    /// While this station transmits, nothing is decoded and no call is taken.
    func setTransmitting(_ on: Bool) {
        guard on != isTransmitting else { return }
        isTransmitting = on
        if !on { transmissionEndedAt = now() }
        // The squelch and offset heard before the transmission are not the
        // signal after it: Align is refused until a fresh reading arrives.
        if on {
            if isSquelchOpen { isSquelchOpen = false }
            if offsetHz != 0 { offsetHz = 0 }
            forgetPassband()
        }
        pipeline?.setPaused(on)
        // As the decoder forgets the transmission open, so does the modem's
        // reader: what the radio prints after this station's own message is
        // a transmission of its own.
        if on, textModem != nil { burster = RTTYTextBurster() }
        // The quiet the stall check measures starts again when the pause ends.
        if !on, let pipeline {
            seenArrivals = pipeline.arrivals
            lastArrivalAt = now()
        }
    }

    /// Empty the whole row of calls heard — on a QSY beyond the tuning
    /// tolerance, and when the stream goes. Not on a logged contact: there
    /// the design takes only the logged call out of the row and leaves the
    /// rest, which is not this. What the transmissions open now still print
    /// adds no call, across any number of clears.
    func clearHeard() {
        for burst in contributions.map(\.burst) where !spentBursts.contains(burst) {
            spentBursts.append(burst)
        }
        if spentBursts.count > Self.rememberedBursts {
            spentBursts.removeFirst(spentBursts.count - Self.rememberedBursts)
        }
        contributions = []
        if !heard.isEmpty { heard = [] }
        releaseIfTheSelectionLeft()
    }

    // MARK: Picking a call heard (design "Keys"; ruling R20)

    /// ⇧⌘↓ / ⇧⌘↑, as the decode list moves: the first press selects the
    /// newest call; after that the selection moves and clamps at either end
    /// of the row (`DecodeList.moveSelection`). Selecting holds the text.
    func moveSelection(by delta: Int) {
        guard !heard.isEmpty else { return }
        let target: String
        if let selectedCall, let current = heard.firstIndex(where: { $0.call == selectedCall }) {
            let (sum, overflow) = current.addingReportingOverflow(delta)
            let index = overflow ? (delta < 0 ? 0 : heard.count - 1) : sum
            target = heard[min(max(index, 0), heard.count - 1)].call
        } else {
            target = heard[0].call
        }
        select(target)
    }

    /// Select `call`, which must be in the row; the text holds from now.
    func select(_ call: String) {
        guard heard.contains(where: { $0.call == call }), selectedCall != call else { return }
        if heldLines == nil { heldLines = lines }
        selectedCall = call
    }

    /// Let go of the selection, if there is one: the lines decoded while it
    /// was held appear, in order. `why` is for the log.
    func releaseSelection(because why: String) {
        guard selectedCall != nil || heldLines != nil else { return }
        let held = lines.count - (heldLines?.count ?? lines.count)
        Self.log.notice("calls heard: selection \(self.selectedCall ?? "-", privacy: .public) released (\(why, privacy: .public)); \(max(0, held), privacy: .public) held lines shown")
        selectedCall = nil
        heldLines = nil
    }

    /// A contact was logged: its call leaves the row — that one call, not
    /// the row (design: "A call leaves the row when it is logged") — and a
    /// selection is let go.
    func contactLogged(_ call: String) {
        let call = call.trimmingCharacters(in: .whitespaces).uppercased()
        if heard.contains(where: { $0.call == call }) {
            heard.removeAll { $0.call == call }
            Self.log.notice("calls heard: \(call, privacy: .public) logged, out of the row")
        }
        releaseSelection(because: "a contact logged")
    }

    private func releaseIfTheSelectionLeft() {
        guard let selectedCall, !heard.contains(where: { $0.call == selectedCall }) else { return }
        releaseSelection(because: "\(selectedCall) left the row")
    }

    /// The ghost from the calls heard (`RTTYGhost.best`), judged by
    /// `status` — the band map's verdict — in Run or not.
    func ghost(status: (String) -> SpotStatus, running: Bool) -> RTTYHeardCall? {
        RTTYGhost.best(in: heard, status: status, myCall: callLists.myCall, running: running,
                       transmissionEndedAt: transmissionEndedAt, isTransmitting: isTransmitting)
    }

    /// The radio's dial as it reports it — never the shown mark, which jumps
    /// when the pane comes or the relation changes with the radio still. A
    /// move beyond `toleranceHz` from where the calls were heard empties the
    /// row.
    func tuned(toHz hz: Int?, toleranceHz: Int) {
        // Any move at all, and what was heard across the passband is
        // somewhere else in it: the scope starts again, and a jump key
        // pressed now waits for a reading made here.
        if hz != lastDialHz {
            lastDialHz = hz
            passbandMoved()
        }
        guard let hz, status != .hidden else {
            heardAtHz = nil
            return
        }
        guard let anchor = heardAtHz else {
            heardAtHz = hz
            return
        }
        guard abs(hz - anchor) > toleranceHz else { return }
        heardAtHz = hz
        if !heard.isEmpty {
            Self.log.notice("QSY of \(hz - anchor, privacy: .public) Hz: calls heard cleared")
        }
        clearHeard()
    }

    // MARK: Receive audio going quiet

    /// Receiving with nothing arriving for longer than this is said.
    nonisolated static let stallSeconds: TimeInterval = 2
    /// How often the store looks.
    nonisolated static let stallCheckInterval: TimeInterval = 1
    nonisolated static let stallReason = "No receive audio from the radio for \(Int(stallSeconds)) s"

    /// Measured from samples arriving at the pipeline — paused or not, so a
    /// radio still sending while this station transmits is not quiet — never
    /// from text published. Run by the stall timer once a second; tests call
    /// it with `now` turned by hand.
    func checkForStall() {
        guard let pipeline else { return }
        let at = now()
        let arrivals = pipeline.arrivals
        if arrivals != seenArrivals {
            seenArrivals = arrivals
            lastArrivalAt = at
            if status == .notReady(Self.stallReason) {
                Self.log.notice("receive audio arriving again: receiving")
                status = .receiving
            }
        }
        // A pause the app made is not the radio going quiet.
        guard status == .receiving, !isTransmitting else { return }
        guard let last = lastArrivalAt else {
            lastArrivalAt = at
            return
        }
        let quiet = at.timeIntervalSince(last)
        guard quiet > Self.stallSeconds else { return }
        Self.log.notice("no receive audio for \(quiet, format: .fixed(precision: 1), privacy: .public) s: not ready")
        status = .notReady(Self.stallReason)
    }

    private func startStallTimer() {
        stallTimer?.invalidate()
        let timer = Timer(timeInterval: Self.stallCheckInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkForStall()
                self?.checkTextForQuiet()
                if let self, !self.heard.isEmpty { self.clockTick &+= 1 }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        stallTimer = timer
    }

    private func stopStallTimer() {
        stallTimer?.invalidate()
        stallTimer = nil
        lastArrivalAt = nil
        seenArrivals = 0
    }

    // MARK: Tests

    /// Waits until everything fed so far is decoded and published here.
    func settle() async {
        guard let pipeline else { return }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            pipeline.flush {
                DispatchQueue.main.async { done.resume() }
            }
        }
    }
}

/// The receiver behind the pane, on its own queue: samples in from the
/// driver's thread, coalesced updates out. Touches nothing on the main actor.
final class RTTYReceivePipeline: @unchecked Sendable {

    struct Update: Sendable {
        /// Each burst changed since the last update, in its latest state,
        /// oldest first.
        var bursts: [RTTYBurst]
        var spectrum: [Float]
        var offsetHz: Double
        var isSquelchOpen: Bool
        /// The whole passband and the signals in it; empty with no scope.
        var passbandLevels: [Float] = []
        var signals: [RTTYPassbandSignal] = []
        /// The count `resetScope` last handed in.
        var scopeEpoch = 0
    }

    /// Set once, before the first sample.
    var deliver: (@Sendable (Update) -> Void)?

    private let queue = DispatchQueue(label: "org.b5n.QSOPartyLogger.rtty-receive", qos: .userInitiated)
    private let lock = NSLock()
    private var paused = false
    private var stopped = false

    // Touched only on `queue`.
    private let receiver: RTTYMultiReceiver
    private let scope: RTTYPassbandScope?
    private let passbandBins: Int
    private var scopeEpoch = 0
    private let bins: Int
    private let publishEvery: Int
    private var pending: [RTTYBurst] = []
    private var sincePublished = 0
    private var published = false

    /// The passband the scope looks across, nil with none.
    var passband: ClosedRange<Double>? { scope?.passband }

    init(sampleRate: Double, tones: RTTYTones, bins: Int, publishInterval: TimeInterval,
         passband: ClosedRange<Double>? = nil, passbandBins: Int = 0) {
        let receiver = RTTYMultiReceiver(sampleRate: sampleRate, tones: tones)
        self.receiver = receiver
        scope = passband.map {
            RTTYPassbandScope(sampleRate: receiver.sampleRate, passband: $0, shiftHz: abs(tones.space - tones.mark))
        }
        self.passbandBins = passbandBins
        self.bins = bins
        publishEvery = max(1, Int((publishInterval * sampleRate).rounded()))
    }

    /// Counts the packets handed in, paused or not — how the store tells the
    /// radio still sending from the radio gone quiet.
    private var packetsArrived = 0

    private var isIdle: Bool { lock.withLock { paused || stopped } }

    /// The packets handed in so far, from any thread.
    var arrivals: Int { lock.withLock { packetsArrived } }

    /// From any thread.
    func feed(_ samples: [Float]) {
        lock.withLock { packetsArrived &+= 1 }
        guard !isIdle else { return }
        queue.async { [self] in
            guard !isIdle else { return }
            let changed = receiver.process(samples)
            scope?.process(samples)
            for burst in changed {
                if let i = pending.firstIndex(where: { $0.id == burst.id }) {
                    pending[i] = burst
                } else {
                    pending.append(burst)
                }
            }
            sincePublished += samples.count
            if !published || sincePublished >= publishEvery || changed.contains(where: \.isComplete) {
                publish()
            }
        }
    }

    private func publish() {
        var update = Update(bursts: pending, spectrum: receiver.spectrum(bins: bins),
                            offsetHz: receiver.offsetHz, isSquelchOpen: receiver.isSquelchOpen)
        if let scope {
            update.passbandLevels = scope.levels(bins: passbandBins)
            update.signals = scope.signals()
            update.scopeEpoch = scopeEpoch
        }
        pending = []
        sincePublished = 0
        published = true
        deliver?(update)
    }

    /// While paused, samples are dropped; pausing forgets the transmission
    /// open, so this station's own signal starts nothing.
    func setPaused(_ on: Bool) {
        lock.withLock { paused = on }
        if on {
            queue.async { [self] in
                receiver.reset()
                scope?.reset()
                pending = []
            }
        }
    }

    /// The radio moved: the scope forgets what it averaged, and what it
    /// publishes from now carries `epoch`.
    func resetScope(epoch: Int) {
        queue.async { [self] in
            scope?.reset()
            scopeEpoch = epoch
        }
    }

    func stop() {
        lock.withLock { stopped = true }
    }

    /// Publishes what is pending, then calls `done`, on the queue.
    func flush(_ done: @escaping @Sendable () -> Void) {
        queue.async { [self] in
            if !isIdle, !pending.isEmpty { publish() }
            done()
        }
    }
}
