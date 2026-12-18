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
/// RTTY has two roads, and the operator picks (`selectTextModem`); one is
/// never used in the other's place. The radio's own modem
/// (`TextModemCapable`), the road until told otherwise: DATA, sub-mode
/// FSK D, text handed over as `KY` packets through the queue CW uses, the
/// decode read with `TB` while the pane shows. And this app's modem
/// (`RTTYTonesCapable`, Article 11 as amended 2026-12-09): DATA, sub-mode
/// AFSK A, heard through the PHONES jack and sent as tones into the MIC
/// jack, keyed by the same `TX;`/`RX;` a recording is. What is still open
/// on either is in `docs/research/kx_rtty.md`.
final class ElecraftKXDriver: RadioDriver, InternalKeyerDriver, VoiceMessageCapable,
                              TransmitControlCapable, RTTYTonesCapable, TextModemCapable, @unchecked Sendable {

    static let baudRates = ElecraftProtocol.baudRates

    /// `IF`/`KS`/`IC` as everywhere, plus `KY` — the CW buffer's state, which
    /// is what lets a message stalled on a full buffer start moving again
    /// without the driver spinning on the port. See `pump()`.
    static let pollCommands = ElecraftProtocol.pollCommands + cmdPollBuffer

    private let lock = NSLock()
    /// Held across every decision about the text queue and its writes and
    /// reports — the radio's replies, a send, Esc, a timer — so a packet
    /// cannot be written after the stop that dropped its queue, two packets
    /// cannot be written out of order, and a message's events arrive in
    /// order and end exactly once. Recursive, because a reply that ends a
    /// message may pump the queue. Taken before `lock`, never inside it.
    private let sequence = NSRecursiveLock()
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

    /// The session polls the family's `IF;KS;IC;` and this driver adds the
    /// rest (`updateExtraPoll`): `KY;` always, so that outside DATA the poll
    /// is `pollCommands` byte for byte, and in DATA `DT;` *before* it — the
    /// buffer's "room" then always follows a fresh mode and sub-mode.
    func start(transport: any SerialTransport) {
        updateExtraPoll()
        session.start(
            transport: transport,
            setup: ElecraftProtocol.setupCommands,
            pollCommands: ElecraftProtocol.pollCommands,
            polls: polls
        ) { [weak self] reply in
            self?.handle(reply: reply)
        }
    }

    /// Write the poll now, as the timer does (tests built with `polls:
    /// false` say when the radio is asked).
    func pollNow() {
        session.pollNow()
    }

    func stop() {
        session.stop()
        sequence.lock()
        defer { sequence.unlock() }
        lock.lock()
        lastState = nil
        lastModeDigit = nil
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
        discardNextText = false
        keyed = false
        textPlay = nil
        ifSincePacket = false
        freshModeRead = false
        packetPlace = 0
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

    /// Why CW is not handed over in DATA, for the operator — the guard in
    /// `sendInternalKeyerText` said aloud (final review Minor 10).
    static let cwInDataRefusal = "The radio is in DATA, where its keyer sends text as data, not CW. Change its mode to CW."

    /// In DATA a `KY` packet goes out as data ("use with CW-to-DATA", G5),
    /// so CW is refused there; nil before the radio has said its mode, as
    /// the guard below has it.
    var internalKeyerSendRefusal: String? {
        lock.withLock { isDataLocked ? Self.cwInDataRefusal : nil }
    }

    func sendInternalKeyerText(_ text: String) {
        let chunks = Self.chunks(for: text)
        guard !chunks.isEmpty else { return }
        sequence.lock()
        defer { sequence.unlock() }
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
        sequence.lock()
        defer { sequence.unlock() }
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
    ///
    /// A modem packet also waits for a mode read *newer than the packet
    /// before it*: an `IF`, then a `DT` after it, then the `KY0;` — each the
    /// answer to a query written after that packet (`ElecraftReply`, the
    /// session's count of queries in the order written; the radio answers
    /// in the order asked). Each modem packet that has another behind it
    /// ends `IF;DT;KY;`, and in DATA the poll asks `DT;` before `KY;`. A
    /// reply to a query written before the last packet — a poll already on
    /// its way — releases nothing, however late it arrives. So when the
    /// operator changes mode mid-message the app hands over nothing more.
    /// What the radio already holds — its `KY` buffer's size is not banked,
    /// nor whether `RX;` or the mode change purges it — is open (kx_rtty.md).
    private func pump() {
        sequence.lock()
        defer { sequence.unlock() }
        lock.lock()
        guard !pendingChunks.isEmpty else {
            awaitingBuffer = false
            lock.unlock()
            return
        }
        let modem = queueOwner == .modem
        let allowed = modem ? (textPlay != nil && inFSKDLocked) : !isDataLocked
        guard allowed else {
            lock.unlock()
            checkTextAgainstMode()
            return
        }
        if modem, !freshModeRead {
            lock.unlock()
            return
        }
        let chunk = pendingChunks.removeFirst()
        let more = !pendingChunks.isEmpty
        awaitingBuffer = more
        var bound: (generation: Int, arm: Int, delay: TimeInterval)?
        var firstPacket = false
        if modem, var current = textPlay {
            ifSincePacket = false
            freshModeRead = false
            firstPacket = current.handedOver.isEmpty
            current.handedOver += chunk
            current.radioHolds += chunk.count
            current.boundArm += 1
            textPlay = current
            bound = (current.generation, current.boundArm, boundLocked(current))
        }
        lock.unlock()
        let after = more ? (modem ? Self.cmdFreshModeThenRoom : Self.cmdPollBuffer) : ""
        let place = session.write(Self.cmdSendText(chunk) + after)
        // Under `sequence`, so no reply is read before the place is known.
        if modem { lock.withLock { packetPlace = place } }
        if let bound { armBound(generation: bound.generation, arm: bound.arm, delay: bound.delay) }
        // "Never started" counts from the first packet the radio took.
        if firstPacket, let generation = bound?.generation {
            self.after(Self.textStartDeadline) { [weak self] in self?.startDeadlinePassed(generation: generation) }
        }
    }

    /// What follows a modem packet with more behind it: the mode, then the
    /// sub-mode, then the buffer — answered in that order.
    static let cmdFreshModeThenRoom =
        ElecraftProtocol.cmdPollIF + ElecraftProtocol.cmdPollDataSubMode + ElecraftProtocol.cmdPollBuffer

    // MARK: Frequency, mode, speed

    func setFrequency(hz: Int) {
        session.write(ElecraftProtocol.cmdSetFrequency(hz: hz))
    }

    func setMode(rawMode: String) {
        let (freq, model, radioModem) = lock.withLock {
            (lastState?.frequencyHz ?? 14_000_000, self.model, onTextModem)
        }
        guard let cmd = ElecraftProtocol.cmdSetMode(rawMode: rawMode, frequencyHz: freq, model: model)
        else { return }
        // RTTY is DATA, then the sub-mode of the road the operator chose:
        // FSK D for the radio's own modem, AFSK A for this app's tones ("MD6"
        // then `DT2` or `DT1`, "Use DT only when the transceiver is in DATA
        // mode", G5). `DIGI` — a linked program's data mode — stays `MD6;`
        // alone: its sub-mode is the operator's.
        let rtty = rawMode.uppercased() == "RTTY"
        session.write(cmd + (rtty ? ElecraftProtocol.cmdSetDataSubMode(radioModem ? .fskD : .afskA) : ""))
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

    // MARK: RTTY — heard and sent through a sound card (RTTYTonesCapable)
    //
    // DATA, sub-mode AFSK A: "For audio-based RTTY, you can also use AFSK A
    // mode. Like FSK D, AFSK A provides a dual-passband RTTY filter and text
    // decode. The VFO is tuned to the mark frequency. Lower sideband is the
    // default." (KX2 B2, KX3 C5, Audio Data Modes.) The audio: "Connect your
    // computer's line-audio output to the MIC jack. Connect the KX2's PHONES
    // jack to your computer's line-audio input." Keyed by `setTransmit`
    // above — `TX;` "Applies to all modes except direct data, i.e. FSK-D and
    // PSK-D" (G5). This is the whole of the app's-modem road on this radio;
    // `selectTextModem(false)` is what makes `RTTY` select it.

    /// The tones for AFSK A: the mark at 915 Hz and the space the manual's
    /// 170 Hz shift ("The KX2 uses a 170 Hz shift") above it in the audio —
    /// on the lower sideband the lower audio tone is the higher radio
    /// frequency, which is the mark.
    ///
    /// **Inference (`kx_rtty.md`, question 13; `verified: partial`).** The
    /// manual gives the mark tone for FSK D alone: "In FSK-D mode (RTTY),
    /// the mark tone is 915 Hz (fixed)" (KX2 B2, MENU:PITCH). Of AFSK A it
    /// says only "Like FSK D, AFSK A provides a dual-passband RTTY filter",
    /// so the same filter, and so the same tones, are taken; tones anywhere
    /// else would fall outside it. The radio itself can say: "Mark or center
    /// pitch is shown in some data modes" (KX3 C5, PITCH).
    static let afskATones = RTTYTones(mark: 915, space: 1085)

    var rttyTones: RTTYTones { Self.afskATones }

    /// AFSK A: "The VFO is tuned to the mark frequency. Lower sideband is
    /// the default."
    var rttyDialRelation: RTTYDialRelation? {
        lock.withLock { inAFSKALocked } ? .markIsDial(audio: .lower) : nil
    }

    /// Said in DATA with any sub-mode but AFSK A, or before `DT` has said
    /// one. In FSK D and PSK D the radio ignores `TX;` (G5), so tones would
    /// be played into a radio in receive; in DATA A "Upper sideband is the
    /// default" and nothing says the dial is the mark.
    static let rttyNeedsAFSKAReason =
        "This app's RTTY tones need the radio's AFSK A data mode. Type RTTY in the call field to select it."

    /// Said in DATA-REV (`MD` "9 (DATA-REV)", G5): "AFSK A and FSK D use
    /// LSB. ALT selects the other sideband (data reverse) for the current
    /// data submode" (KX2 B2, MENU:ALT MD), which turns the tones over.
    static let rttyDataReverseReason =
        "The radio is in DATA REV, which turns the tones over. Type RTTY in the call field to select DATA again, or set MENU:ALT MD back to normal on the radio."

    var rttyUnreadyReason: String? {
        lock.withLock {
            switch lastModeDigit {
            case K3Mode.dataReverse.rawValue: Self.rttyDataReverseReason
            case K3Mode.data.rawValue: subMode == .afskA ? nil : Self.rttyNeedsAFSKAReason
            default: nil
            }
        }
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
    /// text and did not key. Four polls, armed when the first packet goes
    /// (the K3 review's K2). In FSK D "VOX is always ON" (KX2 B2), so a
    /// packet keys the radio at once. The same length from the key, for a
    /// first packet that never goes: the reason then says what the radio
    /// did say.
    static let textStartDeadline: TimeInterval = 4 * ElecraftSession.pollInterval

    /// What a message may run past its characters' own time: the KX's
    /// "4-second 'idle time' … each time you stop sending" (KX2 B2), the
    /// start deadline, and the polls that see it end.
    static let textEndMargin: TimeInterval = 10

    /// The keyer speed the bound assumes until the radio has reported one:
    /// the slowest `KS` takes — "nnn is 008-050" (G5) — so an unknown speed
    /// never cuts a message short.
    static let slowestKeyerSpeed = 8

    /// How long `remaining` — the text not yet known to be on the air — may
    /// keep the radio keyed, from now, plus `textEndMargin`.
    ///
    /// The larger of two times, because which one the radio keeps is open
    /// (`kx_rtty.md`, question 9). G5 calls `KY` "CW or CW-to-DATA Keying
    /// from Text", and the manual's CW-to-Data is "When you send CW, the
    /// KX2 will convert it to RTTY" — so the text may leave at the keyer
    /// speed (`wpm`, the radio's last `KS`). Or it may leave as fast as the
    /// code allows: 45.45 baud, 7.5 bits a character ("170 Hz shift … 45
    /// baud", KX2 B2), counting every FIGS and LTRS shift the text needs
    /// (`Baudot.encode`, which also unshifts on a space).
    static func textBound(remaining: String, wpm: Int?) -> TimeInterval {
        let baudot = Double(Baudot.encode(remaining).count) * RTTYTiming.bitsPerCharacter / RTTYTiming.baud
        let keyer = KeyerTiming.totalDurationMs(text: remaining, wpm: wpm ?? slowestKeyerSpeed) / 1000
        return max(baudot, keyer) + textEndMargin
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

    /// The reason it is withheld in DATA-REV — `MD` "9 (DATA-REV)" (G5),
    /// read from `IF`'s mode digit. The reversed pair is AFSK A/FSK D (G5
    /// `MD`, note 2), so FSK D there sends and reads turned over. `MD6`
    /// selects DATA normal; on the radio the sideband is reversed in
    /// `MENU:ALT MD` ("The sideband can be reversed", KX2 B2).
    static let textModemReversed =
        "The radio is in DATA REV, which turns FSK D over. Type RTTY in the call field to select DATA again, or set MENU:ALT MD back to normal on the radio."

    typealias After = @Sendable (TimeInterval, @escaping @Sendable () -> Void) -> Void

    private let after: After
    /// Whether the session polls on its timer; off only in tests.
    private let polls: Bool

    /// `after` runs work later; tests hold it and run it themselves, and
    /// pass `polls: false` to write each poll themselves (`pollNow`).
    init(after: @escaping After = { delay, work in
        DispatchQueue.global().asyncAfter(deadline: .now() + delay, execute: work)
    }, polls: Bool = true) {
        self.after = after
        self.polls = polls
    }

    var onTextReceived: (@Sendable (String) -> Void)?
    var onTextSendEvent: (@Sendable (_ play: Int, TransmitAudioEvent) -> Void)?

    /// Whose text `pendingChunks` holds.
    private enum QueueOwner { case cw, modem }
    private var queueOwner: QueueOwner = .cw
    /// `DT`'s last answer; nil outside DATA, and until `DT` answers in it.
    private var subMode: ElecraftDataSubMode?
    /// `IF`'s mode digit (G5 `MD`): `6` DATA, `9` DATA-REV, which the
    /// state's `rawMode` does not tell apart.
    private var lastModeDigit: Character?
    private var readingText = false
    /// The first `TB` after the decode is asked for holds what the radio
    /// decoded before — G5 `TB`: "After the K3 responds to a TB command, it
    /// clears the RX count", and offers no other way to empty it — so it is
    /// read and dropped, never shown as new.
    private var discardNextText = false
    /// `TQ`'s last answer while a message is out; cleared when it ends,
    /// since `TQ;` then leaves the poll.
    private var keyed = false
    /// An `IF` has been read since the last modem packet went.
    private var ifSincePacket = false
    /// …and a `DT` after that `IF`: the mode the next packet is gated on is
    /// newer than the packet before it.
    private var freshModeRead = false
    /// The session's place of the last modem packet's write (or of the
    /// first mode read a message asks for): a reply is about the radio as
    /// it is now only if it answers a query written after it.
    private var packetPlace = 0
    /// Counts accepted messages, so a timer of one never ends another.
    private var textGeneration = 0

    private struct TextPlay {
        let play: Int
        let generation: Int
        var started = false
        /// A `TB` has shown the radio's buffer empty since it started, with
        /// every packet handed over.
        var emptySeen = false
        /// Every character handed to the radio so far, in order.
        var handedOver = ""
        /// How many of them the radio may still hold: `TB`'s `t` when it is
        /// below 9 — "if there are more than 9 characters remaining to be
        /// sent, then t will be 9" (G5) — otherwise what was handed over and
        /// not yet seen to leave.
        var radioHolds = 0
        /// Which arming of the bound is current; an older one does nothing.
        var boundArm = 0
        /// The last `KY` asked after the key, before the first packet could
        /// go, said full: the reason if none ever does.
        var fullBeforeFirstPacket = false
    }
    private var textPlay: TextPlay?

    /// What the timer writes now (the tests read it).
    var pollString: String { session.pollString }

    private var isDataLocked: Bool { lastState?.rawMode == "RTTY" }
    private var isDataReverseLocked: Bool { lastModeDigit == K3Mode.dataReverse.rawValue }
    private var inFSKDLocked: Bool { lastModeDigit == K3Mode.data.rawValue && subMode == .fskD }
    private var inAFSKALocked: Bool { lastModeDigit == K3Mode.data.rawValue && subMode == .afskA }
    private var handedOverLocked: Bool { pendingChunks.isEmpty && !awaitingBuffer }

    /// The road the operator chose: the radio's own modem until told
    /// otherwise, as on the K3. Decides only what `setMode(rawMode: "RTTY")`
    /// selects; the relations follow the sub-mode the radio reports, which
    /// never states both (AFSK A states the tones', FSK D the modem's). The
    /// operator's, so it outlives a connection (`stop` leaves it).
    private var onTextModem = true

    func selectTextModem(_ on: Bool) {
        lock.withLock { onTextModem = on }
    }

    var textModemDialRelation: RTTYDialRelation? {
        // **Open (kx_rtty.md):** the manuals say "The VFO is tuned to the
        // mark frequency" of AFSK A and say nothing of FSK D. The mark is
        // taken as the dial there too; the bench settles it.
        lock.withLock { inFSKDLocked } ? .markIsDial(audio: nil) : nil
    }

    var textModemUnreadyReason: String? {
        lock.withLock {
            inFSKDLocked ? nil : isDataReverseLocked ? Self.textModemReversed : Self.textModemNotInFSKD
        }
    }

    func startTextReceive() {
        lock.withLock {
            if !readingText { discardNextText = true }
            readingText = true
        }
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
        sequence.lock()
        defer { sequence.unlock() }
        lock.lock()
        let refusal: String? =
            if textPlay != nil { "A message is already going out on the radio's modem." }
            else if isDataReverseLocked { "The radio is in DATA REV; its modem would send the text turned over." }
            else if !inFSKDLocked { "The radio is not in the mode its modem sends in." }
            else if !pendingChunks.isEmpty { "CW is still going out." }
            else if chunks.isEmpty { "Nothing in the message is a character the radio's modem is handed." }
            else { nil }
        var accepted = 0
        var bound: TimeInterval = 0
        if refusal == nil {
            textGeneration += 1
            accepted = textGeneration
            let current = TextPlay(play: play, generation: accepted)
            textPlay = current
            queueOwner = .modem
            pendingChunks = chunks
            // The first packet waits for a mode read made after this, as
            // every later one does (`pump`): what the radio said before
            // the key was pressed is not evidence.
            awaitingBuffer = true
            ifSincePacket = false
            freshModeRead = false
            bound = boundLocked(current)
        }
        lock.unlock()
        if let refusal {
            onTextSendEvent?(play, .failed(refusal))
            return
        }
        let generation = accepted
        updateExtraPoll()
        let place = session.write(Self.cmdFreshModeThenRoom)
        lock.withLock { packetPlace = place }
        after(Self.textStartDeadline) { [weak self] in self?.firstPacketDeadlinePassed(generation: generation) }
        armBound(generation: generation, arm: 0, delay: bound)
    }

    /// Esc: the queue dropped, then `^D` — "Quickly terminates transmission;
    /// use with CW-to-DATA" — and `RX;`, "Terminates transmit in all modes"
    /// (G5). Reported once, under the play's own number.
    func stopText() {
        endText(write: ElecraftProtocol.cmdEndOfText + ElecraftProtocol.cmdReceive) { _ in .stopped }
    }

    /// The one way a message ends. Under `sequence`, the play is checked
    /// (`generation`, when given, must still be the one in flight, and `due`
    /// must hold of it), dropped with its queue, `bytes` written and the
    /// event reported — so a play ends exactly once, a timer of an earlier
    /// play can never end a later one, and nothing of the play is reported
    /// after its end. `keyed` is cleared with it: `TQ;` leaves the poll, so
    /// the last `TQ1;` would otherwise hold back every decode after (the
    /// received text is still not taken while `IF` says transmit).
    @discardableResult
    private func endText(generation: Int? = nil, write bytes: String?,
                         if due: (TextPlay) -> Bool = { _ in true },
                         report: (TextPlay) -> TransmitAudioEvent) -> Bool {
        sequence.lock()
        defer { sequence.unlock() }
        lock.lock()
        guard let current = textPlay, generation == nil || current.generation == generation, due(current) else {
            lock.unlock()
            return false
        }
        textPlay = nil
        keyed = false
        if queueOwner == .modem {
            pendingChunks.removeAll()
            awaitingBuffer = false
        }
        queueOwner = .cw
        lock.unlock()
        updateExtraPoll()
        if let bytes { session.write(bytes) }
        onTextSendEvent?(current.play, report(current))
        return true
    }

    /// The bound for `play` from now, over what it has not yet been seen
    /// to send. Precondition: `lock` is held.
    private func boundLocked(_ play: TextPlay) -> TimeInterval {
        let inRadio = String(play.handedOver.suffix(play.radioHolds))
        return Self.textBound(remaining: inRadio + pendingChunks.joined(), wpm: lastWPM)
    }

    private func armBound(generation: Int, arm: Int, delay: TimeInterval) {
        after(delay) { [weak self] in self?.boundPassed(generation: generation, arm: arm) }
    }

    /// Four polls after the first packet went, and still not keyed.
    private func startDeadlinePassed(generation: Int) {
        endText(generation: generation, write: ElecraftProtocol.cmdReceive, if: { !$0.started }) { _ in
            .failed("The radio took the text and did not transmit.")
        }
    }

    /// Four polls after the key, and no packet has gone: what the radio
    /// said since — its buffer full, FSK D (an `IF` and a `DT` after it)
    /// with no room said, or no fresh mode read at all. A packet that has
    /// gone leaves this to the deadline armed with it.
    private func firstPacketDeadlinePassed(generation: Int) {
        let confirmed = lock.withLock { freshModeRead }
        endText(generation: generation, write: ElecraftProtocol.cmdReceive,
                if: { !$0.started && $0.handedOver.isEmpty }) { play in
            .failed(play.fullBeforeFirstPacket ? "The radio's text buffer stayed full; nothing was sent."
                : confirmed ? "The radio was in FSK D but did not say it had room for the text; nothing was sent."
                : "The radio did not confirm it was in FSK D; nothing was sent.")
        }
    }

    /// Review Focus 5: still on the air past its characters' time — the
    /// bound armed last, which progress keeps pushing on (`pump`,
    /// `handleTB`).
    private func boundPassed(generation: Int, arm: Int) {
        endText(generation: generation, write: ElecraftProtocol.cmdEndOfText + ElecraftProtocol.cmdReceive,
                if: { $0.boundArm == arm }) { _ in
            .failed("The radio was still sending long after the message should have ended; it was told to stop.")
        }
    }

    /// `KY;` always; `DT;` before it while in DATA; `TB;` while the text is
    /// read or a message is out; `TQ;` while a message is out. Nothing else
    /// is ever added. Outside DATA this is the poll the driver always had.
    private func updateExtraPoll() {
        let extra = lock.withLock {
            (isDataLocked ? ElecraftProtocol.cmdPollDataSubMode : "")
                + ElecraftProtocol.cmdPollBuffer
                + (readingText || textPlay != nil ? ElecraftProtocol.cmdPollText : "")
                + (textPlay != nil ? ElecraftProtocol.cmdPollTransmit : "")
        }
        session.setExtraPoll(extra)
    }

    /// After the mode or the sub-mode changed. A modem message out of FSK D
    /// fails, and what is left of it here is dropped — it would otherwise go
    /// out in whatever the radio is in now. CW left queued in DATA is
    /// dropped — it would otherwise go out as data. Either way the radio is
    /// told to receive: `RX;` alone, which "Terminates transmit in all
    /// modes" (G5). Not the `KY ^D;` Esc writes first: the radio is no
    /// longer in FSK D, modem `KY` is written only there, and G5 says of
    /// `^D` only "Quickly terminates transmission; use with CW-to-DATA" —
    /// not what a `KY` holding it does in CW, where a KX keys `KY` text as
    /// CW. Whether the radio still sends text it already holds is open
    /// (kx_rtty.md), so the words claim only what the app did.
    private func checkTextAgainstMode() {
        sequence.lock()
        defer { sequence.unlock() }
        lock.lock()
        let reversed = isDataReverseLocked
        let cwOut = textPlay == nil && queueOwner == .cw && !pendingChunks.isEmpty && isDataLocked
        if cwOut {
            pendingChunks.removeAll()
            awaitingBuffer = false
        }
        lock.unlock()
        let modemOut = endText(write: ElecraftProtocol.cmdReceive, if: { _ in !self.inFSKDLocked }) { _ in
            .failed(reversed
                ? "The radio went to DATA REV mid-message, which turns FSK D over; nothing more was handed to it."
                : "The radio left the mode its modem sends in (FSK D) mid-message; nothing more was handed to it.")
        }
        if !modemOut, cwOut {
            session.write(ElecraftProtocol.cmdReceive)
        }
    }

    /// `afterPacket`: the `TQ;` was written after the last packet. One asked
    /// before it may start a message, never end one — the packet may still
    /// be in the radio.
    private func handleTQ(_ isKeyed: Bool, afterPacket: Bool) {
        sequence.lock()
        defer { sequence.unlock() }
        lock.lock()
        keyed = isKeyed
        var started: Int?
        if var current = textPlay, isKeyed, !current.started {
            current.started = true
            textPlay = current
            started = current.play
        }
        lock.unlock()
        if let started { onTextSendEvent?(started, .started) }
        if !isKeyed, afterPacket {
            endText(write: nil, if: { $0.started && $0.emptySeen && self.handedOverLocked }) { _ in .finished }
        }
    }

    /// `afterPacket`: the `TB;` was written after the last packet. A count
    /// the radio gave before that packet reached it says nothing of the
    /// packet, so it may keep or raise what the radio is taken to hold,
    /// never lower it, and an empty buffer then is not the end.
    private func handleTB(pending: Int, text: String, afterPacket: Bool) {
        sequence.lock()
        defer { sequence.unlock() }
        lock.lock()
        var started: Int?
        var bound: (generation: Int, arm: Int, delay: TimeInterval)?
        if var current = textPlay {
            if pending > 0 {
                if !current.started {
                    current.started = true
                    started = current.play
                }
                current.emptySeen = false
            } else if current.started, handedOverLocked, afterPacket {
                current.emptySeen = true
            }
            // Progress: the radio holds fewer (or, from a reply that was in
            // flight, more) characters than last thought. The bound is armed
            // again from now, over what is left.
            let reported = pending < 9 ? pending : max(current.radioHolds, 9)
            let holds = afterPacket ? reported : max(current.radioHolds, reported)
            if holds != current.radioHolds {
                current.radioHolds = holds
                current.boundArm += 1
                bound = (current.generation, current.boundArm, boundLocked(current))
            }
            textPlay = current
        }
        // Whether `TB` returns this station's own text while it sends is
        // open: nothing read while keyed, or while a message of ours is out,
        // is taken as received. Nor is anything read outside FSK D — in CW,
        // `TB` is the CW decode. The first reply after the pane asks is
        // what the radio held from before it, and is dropped.
        let stale = readingText && discardNextText
        if stale { discardNextText = false }
        let deliver = readingText && !stale && inFSKDLocked && !text.isEmpty && textPlay == nil
            && !keyed && !(lastState?.isTransmitting ?? false)
        lock.unlock()
        if let started { onTextSendEvent?(started, .started) }
        if let bound { armBound(generation: bound.generation, arm: bound.arm, delay: bound.delay) }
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

    private func handle(reply: ElecraftReply) {
        // One reply at a time, against sends, Esc and the timers.
        sequence.lock()
        defer { sequence.unlock() }
        let response = reply.text
        // Whether the radio said this after the last modem packet reached
        // it — the query it answers was written after that packet.
        let afterPacket = lock.withLock { reply.isAfter(packetPlace) }
        if let state = ElecraftProtocol.parseIF(response) {
            // `parseIF` read the mode digit at [29]; DATA and DATA-REV both
            // map to RTTY there, so the digit is kept to tell them apart.
            let digit = Array(response)[29]
            lock.lock()
            let changed = state != lastState || digit != lastModeDigit
            let wasData = isDataLocked
            lastState = state
            lastModeDigit = digit
            let isData = isDataLocked
            // Out of DATA the sub-mode is unknown; back in, `DT` says again.
            if !isData || !wasData { subMode = nil }
            // A new mode read, asked after the last packet: the sub-mode
            // read after it completes it. One asked before the packet is
            // still the mode (above), but releases nothing.
            if afterPacket {
                ifSincePacket = true
                freshModeRead = false
            }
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
            handleTB(pending: pair.pending, text: pair.text, afterPacket: afterPacket)
            return
        }
        if let isKeyed = ElecraftProtocol.parseTQ(response) {
            handleTQ(isKeyed, afterPacket: afterPacket)
            return
        }
        if let dt = ElecraftProtocol.parseDT(response) {
            lock.lock()
            // "Use DT only when the transceiver is in DATA mode; otherwise,
            // the returned value may not be valid" (G5): read only there.
            let valid = isDataLocked
            let changed = valid && dt != subMode
            if valid { subMode = dt }
            if valid, ifSincePacket, afterPacket { freshModeRead = true }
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
            // For the modem, room asked about before the last packet says
            // nothing of the room after it; CW's queue is as it always was.
            // Before any modem packet went, the last answer is kept: full is
            // the reason a message that never starts gives.
            let cw = lock.withLock {
                if afterPacket, queueOwner == .modem, textPlay?.handedOver.isEmpty == true {
                    textPlay?.fullBeforeFirstPacket = full
                }
                return queueOwner == .cw
            }
            if !full, afterPacket || cw { pump() }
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
