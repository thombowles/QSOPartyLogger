import Foundation

/// Elecraft KX3 / KX2 CAT driver — the portables, keyed **through the radio's
/// own keyer** over CAT. Speaks `ElecraftProtocol` over an `ElecraftSession`,
/// exactly as `ElecraftK3Driver` does; the whole difference is CW.
///
/// This is the one serial radio in the app that is not keyed on a control
/// line, and it is not a preference (Article 11 leaves no room for one). A KX's
/// CAT jack is its ACC jack, whose pinout is tip = RX data, ring 1 = TX data,
/// **ring 2 = key *out*** for amplifiers, sleeve = ground — so no key line
/// reaches the app through the cable it opens, and the article's
/// `InternalKeyerDriver` arm is the only one available. (The radio *can* be
/// line-keyed: `MENU:CW KEY1 = HAND` makes the KEY jack "an input for an
/// external keying device (keyer, computer, etc.)" — but that is a second wire
/// on a second port, which this app cannot assume exists. The K3's
/// `CONFIG:PTT-KEY` has no counterpart here.) The reasoning, the sources and
/// the open questions are in `docs/research/kx_cw_keying.md`.
///
/// Written against the **Programmer's Reference, Rev. G5** (Feb. 20 2019),
/// banked as `docs/research/k3_programmers_reference_g5.txt`, plus the **KX2
/// Owner's Manual Rev. B2** and **KX3 Owner's Manual Rev. C5** for the jacks
/// and the front panel.
///
/// Voice is unchanged from the rest of the family: two built-in memories played
/// by tapping MSG then a digit (`VoiceMessageCapable`), and `TX;`/`RX;` around
/// a recording the Mac plays through a sound card (`TransmitControlCapable`).
///
/// RTTY is the radio's own modem (`TextModemCapable`), in DATA, sub-mode
/// FSK D: text handed over as `KY` packets through the queue CW uses, the
/// decode read with `TB` while the pane shows. There is no tones road. What
/// is still open is in `docs/research/kx_rtty.md`.
final class ElecraftKXDriver: RadioDriver, InternalKeyerDriver, VoiceMessageCapable,
                              TransmitControlCapable, TextModemCapable, @unchecked Sendable {

    static let baudRates = ElecraftProtocol.baudRates

    /// `IF`/`KS`/`IC` as everywhere, plus `KY` — the CW buffer's state, which
    /// is what lets a message stalled on a full buffer start moving again
    /// without the driver spinning on the port. See `pump()`.
    static let pollCommands = ElecraftProtocol.pollCommands + cmdPollBuffer

    private let lock = NSLock()
    private let session = ElecraftSession(queueLabel: "org.b5n.QSOPartyLogger.kxpoll")

    var onStateChange: (@Sendable (RadioState) -> Void)?
    var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
    var onVoiceKeyerStatusChange: (@Sendable (VoiceKeyerStatus) -> Void)?
    var onVoicePlaybackChange: (@Sendable (Bool) -> Void)?
    /// Never fired. A KX needs no state confirmed before it plays a memory —
    /// there are no banks to get wrong — so no play is ever refused.
    var onVoiceMessageDropped: (@Sendable (Int, VoiceMessageDropReason) -> Void)?
    /// Never fired: a KX has no message banks, so it has no bank to report.
    var onVoiceBankChange: (@Sendable (Int) -> Void)?

    private var lastState: RadioState?
    private var lastWPM: Int?
    /// Which of the two answered. Only `OM` can say, and until it does the
    /// safe assumption is the model with *more* capability, since the one
    /// difference is a mode a KX2 will simply ignore.
    private var model: ElecraftModel = .kx3
    private var voiceStatus: VoiceKeyerStatus = .unsupported
    private var lastVoicePlaying: Bool?
    private var askedOptionsAfterFirstIF = false

    /// Text still to be handed to the radio, already cut to packet size.
    private var pendingChunks: [String] = []
    /// True while a `KY;` query is outstanding for a chunk that is waiting on
    /// buffer space. Nothing is written while this is set.
    private var awaitingBuffer = false

    // MARK: Lifecycle

    func start(transport: any SerialTransport) {
        session.start(
            transport: transport,
            setup: ElecraftProtocol.setupCommands,
            pollCommands: Self.pollCommands
        ) { [weak self] response in
            self?.handle(response: response)
        }
    }

    func stop() {
        session.stop()
        lock.lock()
        lastState = nil
        lastWPM = nil
        model = .kx3
        voiceStatus = .unsupported
        lastVoicePlaying = nil
        askedOptionsAfterFirstIF = false
        pendingChunks.removeAll()
        awaitingBuffer = false
        queueOwner = .cw
        subMode = nil
        readingText = false
        keyed = false
        textPlay = nil
        lock.unlock()
    }

    // MARK: CW — the radio's own keyer (pure builders, unit tested)

    // The builders, the parser and the packet cutter live in
    // `ElecraftProtocol` now, where the K3's modem reaches them too; these
    // names are the KX's, kept so its tests and its bytes are unchanged.

    static let maxTextCharacters = ElecraftProtocol.maxTextCharacters
    static func cmdSendText(_ chunk: String) -> String { ElecraftProtocol.cmdSendText(chunk) }
    static let cmdPollBuffer = ElecraftProtocol.cmdPollBuffer
    static func parseKY(_ response: String) -> Bool? { ElecraftProtocol.parseKY(response) }
    static func chunks(for text: String) -> [String] { ElecraftProtocol.kyChunks(for: text) }

    func sendInternalKeyerText(_ text: String) {
        let chunks = Self.chunks(for: text)
        guard !chunks.isEmpty else { return }
        lock.lock()
        // In DATA a `KY` packet goes out as data ("use with CW-to-DATA", G5),
        // so CW is never handed over there; nor while the modem's text is
        // on its way, so the two never share the radio's buffer.
        guard !isDataLocked, textPlay == nil, queueOwner == .cw else {
            lock.unlock()
            return
        }
        pendingChunks.append(contentsOf: chunks)
        let idle = !awaitingBuffer
        lock.unlock()
        // A send arriving while an earlier one waits on buffer space simply
        // queues behind it; the `KY0;` that releases the wait will pump it.
        if idle { pump() }
    }

    func stopInternalKeyer() {
        // A modem message in flight is stopped as Esc stops it, and says so.
        if lock.withLock({ textPlay != nil }) {
            stopText()
            return
        }
        lock.lock()
        pendingChunks.removeAll()
        awaitingBuffer = false
        lock.unlock()
        // `RX;` — "Terminates transmit in all modes, including message play and
        // repeating messages" (Pgmrs Ref G5).
        //
        // **Article 3 — what the reference does not say:** it states that RX
        // terminates *transmit*, not that it empties the KY buffer. Dropping
        // our own queue above is what guarantees nothing further of ours
        // reaches the radio; whether a partly-sent packet still inside the
        // radio is discarded is unverified, and is recorded as an open
        // question in docs/research/kx_cw_keying.md.
        session.write(ElecraftProtocol.cmdReceive)
    }

    /// Hand the next packet over, and ask about the buffer only when there is
    /// something waiting behind it.
    ///
    /// Each packet is checked against the mode before it goes (Review Focus
    /// 4): modem text only in FSK D, CW never in DATA.
    private func pump() {
        lock.lock()
        guard !pendingChunks.isEmpty else {
            awaitingBuffer = false
            lock.unlock()
            return
        }
        let allowed = queueOwner == .modem ? (textPlay != nil && inFSKDLocked) : !isDataLocked
        guard allowed else {
            lock.unlock()
            checkTextAgainstMode()
            return
        }
        let chunk = pendingChunks.removeFirst()
        let more = !pendingChunks.isEmpty
        awaitingBuffer = more
        lock.unlock()
        session.write(Self.cmdSendText(chunk) + (more ? Self.cmdPollBuffer : ""))
    }

    // MARK: Frequency, mode, speed

    func setFrequency(hz: Int) {
        session.write(ElecraftProtocol.cmdSetFrequency(hz: hz))
    }

    func setMode(rawMode: String) {
        let (freq, model) = lock.withLock { (lastState?.frequencyHz ?? 14_000_000, self.model) }
        guard let cmd = ElecraftProtocol.cmdSetMode(rawMode: rawMode, frequencyHz: freq, model: model)
        else { return }
        // RTTY is the radio's own modem's: DATA, then FSK D ("MD6" then `DT2`,
        // "Use DT only when the transceiver is in DATA mode", G5). `DIGI` —
        // a linked program's data mode — stays `MD6;` alone: its sub-mode is
        // the operator's.
        let rtty = rawMode.uppercased() == "RTTY"
        session.write(cmd + (rtty ? ElecraftProtocol.cmdSetDataSubMode(.fskD) : ""))
    }

    /// The radio's own keyer speed — which on this radio is also the app's,
    /// since the radio does the element timing. Sent the moment the operator
    /// asks, never queued behind a message in flight (Article 11): the blank
    /// `KY` form is chosen precisely so this is not deferred.
    func setKeyerSpeed(wpm: Int) {
        session.write(ElecraftProtocol.cmdSetKeyerSpeed(wpm: wpm))
    }

    // MARK: Transmit control (recordings played through a sound card)

    func setTransmit(_ on: Bool) {
        session.write(on ? ElecraftProtocol.cmdTransmit : ElecraftProtocol.cmdReceive)
    }

    // MARK: RTTY — the radio's own modem (TextModemCapable)
    //
    // DATA, sub-mode FSK D: "Tap DATA … rotate OFS/B to select the FSK D
    // sub-mode"; "Hold TEXT to turn on text decode" (KX2 B2, KX3 C5). The
    // text goes out as `KY` packets — G5's `TT`: "see the KY <text>; command
    // for sending ASCII data as CW, RTTY, or PSK31" — through the same queue
    // as CW, so the two can never share the radio's buffer. What G5 and the
    // manuals leave open is in `docs/research/kx_rtty.md`; each is taken on
    // its conservative side here.

    /// Never started this long after the first packet: the radio took the
    /// text and did not key. Four polls. In FSK D "VOX is always ON" (KX2
    /// B2), so a packet keys the radio at once.
    static let textStartDeadline: TimeInterval = 4 * ElecraftSession.pollInterval

    /// What a message may run past its characters' own time: the KX's
    /// "4-second 'idle time' … each time you stop sending" (KX2 B2), the
    /// start deadline, and the polls that see it end.
    static let textEndMargin: TimeInterval = 10

    /// How long a message of `characters` may stay on the air: each at
    /// 45.45 baud, 7.5 bits a character ("The KX2 uses a 170 Hz shift … 45
    /// baud"), plus `textEndMargin`.
    static func textBound(characters: Int) -> TimeInterval {
        Double(characters) * RTTYTiming.bitsPerCharacter / RTTYTiming.baud + textEndMargin
    }

    /// The marks the modem is handed besides letters, figures and the space:
    /// each is a CW character and a Baudot figure, and none is one of G5's
    /// `KY` command characters. Which characters `KY` sends in RTTY is open;
    /// until the bench says, nothing else is handed over.
    static let textModemMarks: Set<Character> = ["/", "?", ".", ",", "-"]

    static func isCertainlySendable(_ character: Character) -> Bool {
        if character.isWhitespace { return true }
        guard character.isASCII else { return false }
        return character.isUppercase || character.isNumber || textModemMarks.contains(character)
    }

    /// The reason the modem is withheld outside FSK D.
    static let textModemNotInFSKD = "The radio's own modem sends RTTY in FSK D. Type RTTY in the call field to select it."

    typealias After = @Sendable (TimeInterval, @escaping @Sendable () -> Void) -> Void

    private let after: After

    /// `after` runs work later; tests hold it and run it themselves.
    init(after: @escaping After = { delay, work in
        DispatchQueue.global().asyncAfter(deadline: .now() + delay, execute: work)
    }) {
        self.after = after
    }

    var onTextReceived: (@Sendable (String) -> Void)?
    var onTextSendEvent: (@Sendable (_ play: Int, TransmitAudioEvent) -> Void)?

    /// Whose text `pendingChunks` holds.
    private enum QueueOwner { case cw, modem }
    private var queueOwner: QueueOwner = .cw
    /// `DT`'s last answer; nil outside DATA, and until `DT` answers in it.
    private var subMode: ElecraftDataSubMode?
    private var readingText = false
    /// `TQ`'s last answer.
    private var keyed = false

    private struct TextPlay {
        let play: Int
        var started = false
        /// A `TB` has shown the radio's buffer empty since it started, with
        /// every packet handed over.
        var emptySeen = false
    }
    private var textPlay: TextPlay?

    /// What the timer writes now (the tests read it).
    var pollString: String { session.pollString }

    private var isDataLocked: Bool { lastState?.rawMode == "RTTY" }
    private var inFSKDLocked: Bool { isDataLocked && subMode == .fskD }
    private var handedOverLocked: Bool { pendingChunks.isEmpty && !awaitingBuffer }

    /// This radio has one RTTY road, its own modem: the choice changes
    /// nothing.
    func selectTextModem(_ on: Bool) {}

    var textModemDialRelation: RTTYDialRelation? {
        // **Open (kx_rtty.md):** the manuals say "The VFO is tuned to the
        // mark frequency" of AFSK A and say nothing of FSK D. The mark is
        // taken as the dial there too; the bench settles it.
        lock.withLock { inFSKDLocked } ? .markIsDial(audio: nil) : nil
    }

    var textModemUnreadyReason: String? {
        lock.withLock { inFSKDLocked } ? nil : Self.textModemNotInFSKD
    }

    func startTextReceive() {
        lock.withLock { readingText = true }
        updateExtraPoll()
    }

    func stopTextReceive() {
        lock.withLock { readingText = false }
        updateExtraPoll()
    }

    func textModemUnsendable(in text: String) -> [Character] {
        var seen: [Character] = []
        for character in text.uppercased() where !Self.isCertainlySendable(character) && !seen.contains(character) {
            seen.append(character)
        }
        return seen
    }

    func sendText(_ text: String, play: Int) {
        let words = String(text.uppercased().map { $0.isWhitespace ? " " : $0 }.filter(Self.isCertainlySendable))
        let chunks = Self.chunks(for: words)
        lock.lock()
        let refusal: String? =
            if textPlay != nil { "A message is already going out on the radio's modem." }
            else if !inFSKDLocked { "The radio is not in the mode its modem sends in." }
            else if !pendingChunks.isEmpty { "CW is still going out." }
            else if chunks.isEmpty { "Nothing in the message is a character the radio's modem is handed." }
            else { nil }
        if refusal == nil {
            textPlay = TextPlay(play: play)
            queueOwner = .modem
            pendingChunks = chunks
            awaitingBuffer = false
        }
        lock.unlock()
        if let refusal {
            onTextSendEvent?(play, .failed(refusal))
            return
        }
        updateExtraPoll()
        after(Self.textStartDeadline) { [weak self] in self?.startDeadlinePassed(play: play) }
        after(Self.textBound(characters: chunks.joined().count)) { [weak self] in self?.boundPassed(play: play) }
        pump()
    }

    /// Esc: the queue dropped, then `^D` — "Quickly terminates transmission;
    /// use with CW-to-DATA" — and `RX;`, "Terminates transmit in all modes"
    /// (G5). Reported once, under the play's own number.
    func stopText() {
        guard let play = endTextPlay() else { return }
        session.write(ElecraftProtocol.cmdEndOfText + ElecraftProtocol.cmdReceive)
        onTextSendEvent?(play, .stopped)
    }

    /// Drops the message in flight and its queue; its number, or nil when
    /// none was in flight.
    private func endTextPlay() -> Int? {
        lock.lock()
        guard let play = textPlay?.play else {
            lock.unlock()
            return nil
        }
        textPlay = nil
        if queueOwner == .modem {
            pendingChunks.removeAll()
            awaitingBuffer = false
        }
        queueOwner = .cw
        lock.unlock()
        updateExtraPoll()
        return play
    }

    private func startDeadlinePassed(play: Int) {
        let due = lock.withLock { textPlay?.play == play && textPlay?.started == false }
        guard due, endTextPlay() != nil else { return }
        session.write(ElecraftProtocol.cmdReceive)
        onTextSendEvent?(play, .failed("The radio took the text and did not transmit."))
    }

    /// Review Focus 5: still on the air past its characters' time.
    private func boundPassed(play: Int) {
        let due = lock.withLock { textPlay?.play == play }
        guard due, endTextPlay() != nil else { return }
        session.write(ElecraftProtocol.cmdEndOfText + ElecraftProtocol.cmdReceive)
        onTextSendEvent?(play, .failed(
            "The radio was still sending long after the message should have ended; it was told to stop."))
    }

    /// `DT;` while in DATA; `TB;` while the text is read or a message is out;
    /// `TQ;` while a message is out. Nothing else is ever added.
    private func updateExtraPoll() {
        let extra = lock.withLock {
            (isDataLocked ? ElecraftProtocol.cmdPollDataSubMode : "")
                + (readingText || textPlay != nil ? ElecraftProtocol.cmdPollText : "")
                + (textPlay != nil ? ElecraftProtocol.cmdPollTransmit : "")
        }
        session.setExtraPoll(extra)
    }

    /// After the mode or the sub-mode changed. A modem message out of FSK D
    /// fails, and what is left of it is dropped — it would otherwise go out
    /// in whatever the radio is in now. CW left queued in DATA is dropped —
    /// it would otherwise go out as data. Either way the radio is told to
    /// receive.
    private func checkTextAgainstMode() {
        lock.lock()
        let modemOut = textPlay != nil && !inFSKDLocked
        let cwOut = textPlay == nil && queueOwner == .cw && !pendingChunks.isEmpty && isDataLocked
        if cwOut {
            pendingChunks.removeAll()
            awaitingBuffer = false
        }
        lock.unlock()
        if modemOut, let play = endTextPlay() {
            session.write(ElecraftProtocol.cmdReceive)
            onTextSendEvent?(play, .failed(
                "The radio left the mode its modem sends in (FSK D) mid-message; the rest was not sent."))
        } else if cwOut {
            session.write(ElecraftProtocol.cmdReceive)
        }
    }

    private func handleTQ(_ isKeyed: Bool) {
        lock.lock()
        keyed = isKeyed
        var event: TransmitAudioEvent?
        var play = 0
        if var current = textPlay {
            play = current.play
            if isKeyed, !current.started {
                current.started = true
                event = .started
                textPlay = current
            } else if !isKeyed, current.started, current.emptySeen, handedOverLocked {
                event = .finished
            }
        }
        lock.unlock()
        if event == .finished { _ = endTextPlay() }
        if let event { onTextSendEvent?(play, event) }
    }

    private func handleTB(pending: Int, text: String) {
        lock.lock()
        var started = false
        var play = 0
        if var current = textPlay {
            play = current.play
            if pending > 0 {
                if !current.started {
                    current.started = true
                    started = true
                }
                current.emptySeen = false
            } else if current.started, handedOverLocked {
                current.emptySeen = true
            }
            textPlay = current
        }
        // Whether `TB` returns this station's own text while it sends is
        // open: nothing read while keyed, or while a message of ours is out,
        // is taken as received. Nor is anything read outside FSK D — in CW,
        // `TB` is the CW decode.
        let deliver = readingText && inFSKDLocked && !text.isEmpty && textPlay == nil
            && !keyed && !(lastState?.isTransmitting ?? false)
        lock.unlock()
        if started { onTextSendEvent?(play, .started) }
        if deliver { onTextReceived?(text) }
    }

    // MARK: Voice memories (Tables 8 and 8A)

    /// Tap MSG, then tap the digit. Switch code 11 is MSG on both models, and
    /// 19 and 27 are digits 1 and 2 on both — the KX2's Table 8A and the KX3's
    /// Table 8 agree on every code used here, which is what lets one driver
    /// serve them.
    static let cmdPlayMemory: [Int: String] = [1: "SWT11;SWT19;", 2: "SWT11;SWT27;"]

    func playVoiceMessage(memory: Int) {
        lock.lock()
        let status = voiceStatus
        let isKX = model.isKX
        lock.unlock()
        // Not `(1...status.memoryCount).contains` — a count of zero (no `OM`
        // answered yet) would form `1...0` and trap.
        guard isKX, memory >= 1, memory <= status.memoryCount,
              let command = Self.cmdPlayMemory[memory] else { return }
        session.write(command)
    }

    func stopVoiceMessage() {
        session.write(ElecraftProtocol.cmdReceive)
    }

    // MARK: RX plumbing

    private func handle(response: String) {
        if let state = ElecraftProtocol.parseIF(response) {
            lock.lock()
            let changed = state != lastState
            let wasData = isDataLocked
            lastState = state
            let isData = isDataLocked
            // Out of DATA the sub-mode is unknown; back in, `DT` says again.
            if !isData || !wasData { subMode = nil }
            let needsOptions = !askedOptionsAfterFirstIF
            askedOptionsAfterFirstIF = true
            lock.unlock()
            if isData != wasData { updateExtraPoll() }
            if changed { onStateChange?(state) }
            // The query at `start` can arrive before the radio is listening.
            // The first `IF` is the moment it proves otherwise — ask once more.
            if needsOptions { session.write(ElecraftProtocol.cmdPollOptions) }
            checkTextAgainstMode()
            return
        }
        if let pair = ElecraftProtocol.parseTB(response) {
            handleTB(pending: pair.pending, text: pair.text)
            return
        }
        if let isKeyed = ElecraftProtocol.parseTQ(response) {
            handleTQ(isKeyed)
            return
        }
        if let dt = ElecraftProtocol.parseDT(response) {
            lock.lock()
            // "Use DT only when the transceiver is in DATA mode; otherwise,
            // the returned value may not be valid" (G5): read only there.
            let valid = isDataLocked
            let changed = valid && dt != subMode
            if valid { subMode = dt }
            let state = lastState
            lock.unlock()
            // The relation follows the sub-mode; reported as a state so the
            // app reads it again.
            if changed, let state { onStateChange?(state) }
            checkTextAgainstMode()
            return
        }
        if let om = ElecraftProtocol.parseOM(response) {
            // A K3 answering on this descriptor is *not* claimed: this driver
            // taps the KX switch codes, and a K3's memories are banked and
            // belong to the other driver. Reporting no memories is the honest
            // answer, and it leaves the phone keys inert rather than playing
            // the wrong thing (Article 11).
            let status = om.model.isKX ? om.voice : .unsupported
            lock.lock()
            let changed = status != voiceStatus
            model = om.model
            voiceStatus = status
            lock.unlock()
            if changed { onVoiceKeyerStatusChange?(status) }
            return
        }
        if let ic = ElecraftProtocol.parseIC(response) {
            lock.lock()
            // nil means "nothing observed yet", not "was playing" — so the
            // first `IC` of a session is silent when it reports idle, while a
            // first observation of *playing* is still news.
            let changed = ic.playing != (lastVoicePlaying ?? false)
            lastVoicePlaying = ic.playing
            lock.unlock()
            if changed { onVoicePlaybackChange?(ic.playing) }
            return
        }
        if let full = Self.parseKY(response) {
            // Room in the buffer: hand over the next packet. Full: wait. The
            // poll carries `KY;`, so a wait always ends — at worst one poll
            // interval later — without this driver spinning on the port.
            if !full { pump() }
            return
        }
        if let wpm = ElecraftProtocol.parseKS(response) {
            lock.lock()
            let changed = wpm != lastWPM
            lastWPM = wpm
            lock.unlock()
            if changed { onKeyerSpeedChange?(wpm) }
        }
    }
}
