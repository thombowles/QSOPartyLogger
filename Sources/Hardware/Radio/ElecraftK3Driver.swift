import Foundation

/// Elecraft K3/K3S/KX3/KX2 CAT driver. Speaks `ElecraftProtocol` over an
/// `ElecraftSession`; everything below is what this radio *does* with it.
///
/// The K3 has a perfectly good keyer of its own, and this driver deliberately
/// does not use it: a K3 exposes key lines — `CONFIG:PTT-KEY` (menu 103) routes
/// its own serial port's DTR/RTS to the key line inside the radio — so the app
/// keys it directly and only directly (Article 11), which is what makes Esc
/// abort mid-character and makes CW speed changeable mid-message without
/// depending on firmware. `KS` remains, because the radio's own keyer speed
/// still drives the paddles and the front-panel display.
///
/// Voice has two paths on this family, and the app picks (Article 11 as
/// amended 2026-08-15). Recordings made on the Mac play through a sound card
/// into the radio's line input, and this driver keys the radio around them
/// over CAT — `TransmitControlCapable`, `TX;`/`RX;` (Programmer's Reference
/// G5: "Same as activating PTT or using the XMIT switch"). The radio's own
/// recorder remains the option: `VoiceMessageCapable` plays its memories.
///
/// RTTY with this app's modem (`RTTYTonesCapable`, Article 11 as amended
/// 2026-12-09): the radio in DATA, sub-mode AFSK A, heard through LINE OUT
/// and sent as tones into LINE IN, keyed by the same `TX;`/`RX;`. In AFSK A
/// "The VFO displays the RTTY mark frequency, and LSB is “normal”" (Owner's
/// Manual D10, Data Modes), so the dial is the mark. The sub-mode is `IF`'s
/// field `d` under `K31` (G5).
///
/// RTTY with the radio's own modem (`TextModemCapable`): DATA, sub-mode
/// FSK D, the text handed over as `KY` packets and the decode read with `TB`.
/// A road beside the app's, chosen by the operator (`selectTextModem`) and
/// never fallen back to; it is the road until the operator chooses the
/// other. What is open is in `docs/research/k3_rtty.md`.
final class ElecraftK3Driver: RadioDriver, VoiceMessageCapable, TransmitControlCapable, RTTYTonesCapable,
    TextModemCapable, @unchecked Sendable {

    static let baudRates = ElecraftProtocol.baudRates

    private let lock = NSLock()
    private let session = ElecraftSession(queueLabel: "org.b5n.QSOPartyLogger.k3poll")

    var onStateChange: (@Sendable (RadioState) -> Void)?
    /// Fired when the radio reports a keyer speed different from the last
    /// one seen — turning the K3's front-panel speed knob updates the app.
    var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
    var onVoiceKeyerStatusChange: (@Sendable (VoiceKeyerStatus) -> Void)?
    var onVoicePlaybackChange: (@Sendable (Bool) -> Void)?
    var onVoiceMessageDropped: (@Sendable (Int, VoiceMessageDropReason) -> Void)?
    var onVoiceBankChange: (@Sendable (Int) -> Void)?

    private var lastState: RadioState?
    private var lastWPM: Int?

    private var model: ElecraftModel = .k3
    private var voiceStatus: VoiceKeyerStatus = .unsupported
    private var lastVoicePlaying: Bool?
    /// The bank the radio has actually been *observed* in, not the one we hope
    /// it is in. Nil until an `IC` has been seen.
    ///
    /// **The rule the whole voice path rests on: this is nil whenever a toggle
    /// may have executed unobserved.** A tap is only ever issued against a
    /// non-nil reading, so anything that could have moved the bank behind our
    /// back — an abort mid-window, a play dropped without confirmation — clears
    /// it, and the next play asks before it assumes.
    private var confirmedBank: Int?
    /// A memory waiting for the bank to confirm before it is tapped.
    private var pendingVoiceMemory: Int?
    /// `IC` responses evaluated since the bank change was requested.
    private var bankConfirmAttempts = 0
    /// Whether the bank change for `pendingVoiceMemory` has already been asked
    /// for. An unobserved bank is asked about (`IC;`) before it is ever toggled
    /// — a toggle is a guess, and guessing which bank the radio is in is how
    /// the wrong recording reaches the air.
    private var bankToggleRequested = false
    /// Whether the options query has been repeated after the radio first
    /// answered. The query at `start` can arrive before the radio is listening,
    /// in which case it is simply lost and the radio reads as having no voice
    /// recorder for the rest of the session; the first `IF` is the moment it
    /// proves otherwise, so that is when to ask again.
    ///
    /// **Nothing retries beyond that.** If the second query is lost too, the
    /// session runs with no voice keyer until the operator reconnects. The
    /// window is far narrower than the first — the link has already answered by
    /// then — so a third attempt buys little for the polling it costs.
    private var askedOptionsAfterFirstIF = false
    /// `IF`'s mode digit as the radio sent it. `parseIF` maps DATA (6) and
    /// DATA-REV (9) to the same RTTY, so the digit is kept to tell them apart.
    private var lastModeDigit: Character?
    /// `IF`'s field `d`; nil before an `IF` long enough to carry it.
    private var lastSubMode: DataSubMode?

    // MARK: Lifecycle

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
        // The road chosen is the operator's and outlives a connection; the
        // modem's state does not.
        pendingChunks.removeAll()
        awaitingBuffer = false
        readingText = false
        discardNextText = false
        keyed = false
        ifSincePacket = false
        packetPlace = 0
        textPlay = nil
        lastState = nil
        lastWPM = nil
        voiceStatus = .unsupported
        model = .k3
        lastVoicePlaying = nil
        confirmedBank = nil
        pendingVoiceMemory = nil
        bankConfirmAttempts = 0
        bankToggleRequested = false
        askedOptionsAfterFirstIF = false
        lastModeDigit = nil
        lastSubMode = nil
        subModeAsk = nil
        subModeDoubt = nil
        lock.unlock()
    }

    // MARK: Commands this radio owns (the rest live in `ElecraftProtocol`)

    /// K3 M1–M4 tap (Table 7). Memories 5–8 are bank 2's M1–M4.
    static let cmdPlayK3Memory: [Int: String] = [1: "SWT21;", 2: "SWT31;", 3: "SWT35;", 4: "SWT39;"]
    /// K3 REC hold — selects voice bank 1 or 2. The bank is stored separately
    /// per mode group, so this cannot disturb the operator's CW memory bank.
    static let cmdSelectBank = "SWH37;"
    /// `RX` stops a memory playing, and unkeys after a recording from the Mac.
    static let cmdStopVoiceMessage = ElecraftProtocol.cmdReceive

    func setFrequency(hz: Int) {
        session.write(ElecraftProtocol.cmdSetFrequency(hz: hz))
    }

    func setMode(rawMode: String) {
        let (freq, radioModem) = lock.withLock { (lastState?.frequencyHz ?? 14_000_000, onTextModem) }
        guard let cmd = Self.cmdSetMode(rawMode: rawMode, frequencyHz: freq, radioModem: radioModem) else { return }
        // Under `sequence`, so no reply is read before the ask is recorded.
        sequence.lock()
        defer { sequence.unlock() }
        let place = session.write(cmd)
        // RTTY asks for a sub-mode `d` reads as other than 0; anything else
        // asks for none that `d` could show missing.
        let wanted: DataSubMode? = rawMode.uppercased() == "RTTY" ? (radioModem ? .fskD : .afskA) : nil
        lock.withLock {
            subModeAsk = wanted.map { SubModeAsk(wanted: $0, place: place) }
            subModeDoubt = nil
        }
    }

    /// A sub-mode `setMode` wrote, the session's place of that write (or of
    /// the last `K31;` written again for it), and how often `K31;` has been
    /// written again since.
    private struct SubModeAsk {
        let wanted: DataSubMode
        var place: Int
        var resends = 0
    }
    private var subModeAsk: SubModeAsk?

    /// What an `IF` asked after the ask said, while it read DATA with `d`
    /// 0 or unread: `K31;` written again (`.askedAgain`), or written again
    /// as often as it will be (`.stillUnsaid`).
    private enum SubModeDoubt: Equatable { case askedAgain(DataSubMode), stillUnsaid(DataSubMode) }
    private var subModeDoubt: SubModeDoubt?

    /// How often `K31;` is written again for one ask: a format switch keys
    /// nothing, but a radio that ignores it twice is not asked for ever.
    static let extendedModeResends = 2

    /// Review Minor 1. G5 `IF` field `d`: "Basic RSP format: always 0; K3
    /// Extended RSP format (K31): DATA sub-mode". An `IF` asked after RTTY
    /// wrote `MD6;DT1;` (or `DT2;`) that still reads DATA with `d` 0 may be
    /// a radio in that sub-mode whose `K31;` was lost, so `K31;` is written
    /// again — never more than `extendedModeResends` times for one ask, and
    /// only after a mode was asked for, never on connect. Returns whether to
    /// write it, and records the doubt the reasons say. Precondition: `lock`
    /// is held.
    private func judgeSubModeLocked(_ reply: ElecraftReply, digit: Character, subMode: DataSubMode?) -> Bool {
        guard var ask = subModeAsk, reply.isAfter(ask.place) else { return false }
        if digit == K3Mode.dataReverse.rawValue { return false }   // the DATA REV reason says it
        guard digit == K3Mode.data.rawValue, subMode == nil || subMode == .dataA else {
            // Out of DATA, or a sub-mode said: `d` is being reported.
            subModeAsk = nil
            subModeDoubt = nil
            return false
        }
        guard ask.resends < Self.extendedModeResends else {
            subModeDoubt = .stillUnsaid(ask.wanted)
            return false
        }
        ask.resends += 1
        subModeAsk = ask
        subModeDoubt = .askedAgain(ask.wanted)
        return true
    }

    /// The name the K3 gives the sub-mode RTTY asked for.
    private static func name(_ subMode: DataSubMode) -> String {
        switch subMode {
        case .dataA: "DATA A"
        case .afskA: "AFSK A"
        case .fskD: "FSK D"
        case .pskD: "PSK D"
        }
    }

    /// Said while `K31;` has just been written again. The doubt follows an
    /// `IF` that read DATA with `d` 0 or with no `d` at all (too short), so
    /// the words claim only what holds for both: the radio has not said the
    /// sub-mode asked for — never that it "reads DATA A" (fix 6 review,
    /// Minor 2).
    static func subModeAskedAgainReason(_ wanted: DataSubMode) -> String {
        "The K3 has not said it is in \(name(wanted)) since RTTY asked for it. Its replies may have stopped "
            + "saying the sub-mode, so the app has asked for them again."
    }

    /// Said once `K31;` has been written again as often as it will be.
    static func subModeStillUnsaidReason(_ wanted: DataSubMode) -> String {
        "The K3 has not said it is in \(name(wanted)) since RTTY asked for it. If the radio shows \(name(wanted)), "
            + "its replies are not saying the sub-mode: disconnect and connect the radio. "
            + "If it shows DATA A, type RTTY in the call field."
    }

    /// The doubt's words, while the radio still reads DATA. Precondition:
    /// `lock` is held.
    private var subModeDoubtReasonLocked: String? {
        guard lastModeDigit == K3Mode.data.rawValue else { return nil }
        switch subModeDoubt {
        case .askedAgain(let wanted): return Self.subModeAskedAgainReason(wanted)
        case .stillUnsaid(let wanted): return Self.subModeStillUnsaidReason(wanted)
        case nil: return nil
        }
    }

    /// The family's mode bytes, with the data sub-mode after `MD6;` for the
    /// two modes that need one — "Use DT only when the transceiver is in
    /// DATA mode" (G5 `DT`), so the mode goes first; for `RTTY`, `MD6;`
    /// once more after the sub-mode, so its own pair is in the normal sense. `RTTY` is the sub-mode
    /// of the road the operator chose (`selectTextModem`): AFSK A for this
    /// app's tones, FSK D for the radio's own modem. `DIGI` (a linked
    /// program, WSJT-X) is DATA A, "used in most cases" (D10), so FT8 after
    /// RTTY is not left in an RTTY sub-mode. Every other mode is the
    /// family's, byte for byte. `radioModem` defaults to false so this reads
    /// as it did before the radio's modem was a road; the driver itself
    /// starts on the radio's modem. `DIGI` ends with `MD6;` again too, on
    /// the same grounds (below).
    static func cmdSetMode(rawMode: String, frequencyHz: Int, radioModem: Bool = false) -> String? {
        guard let cmd = ElecraftProtocol.cmdSetMode(rawMode: rawMode, frequencyHz: frequencyHz) else {
            return nil
        }
        switch rawMode.uppercased() {
        case "RTTY":
            // Then DATA again. G5 `MD`, note 2: "DATA and DATA-REV select the
            // data sub-mode that was last in effect on the present band …
            // The norm/rev conditions for the K3's data sub-modes are handled
            // in two pairs at present: DATA A/PSK D, and AFSK A/FSK D. E.g.,
            // if the radio is set up for DATA A mode, alternating between MD6
            // and MD9 will cause both DATA A and PSK D to be set to the same
            // normal/reverse condition." The first `MD6;` sets normal the
            // pair of whatever the band was last in (DATA A after FT8); after
            // the sub-mode, the second sets RTTY's own pair normal (review
            // Minor 2). Whether a reversed AFSK A/FSK D reads 9 is still open
            // (k3_rtty.md, question 3); if one does, it is refused with the
            // DATA REV reason as before.
            return cmd + ElecraftProtocol.cmdSetDataSubMode(radioModem ? .fskD : .afskA) + cmd
        case "DIGI":
            // DATA again, on the same G5 grounds as RTTY (fix 6 review,
            // Minor 3). After RTTY the first `MD6;` sets normal the AFSK
            // A/FSK D pair, the band's last; `DT0;` then brings DATA A up
            // in whatever sense the operator last left the DATA A/PSK D
            // pair — reversed, FT8 would go out and be heard inverted. The
            // second `MD6;` sets that pair normal.
            return cmd + ElecraftProtocol.cmdSetDataSubMode(.dataA) + cmd
        default: return cmd
        }
    }

    /// Sets the radio's own keyer speed — the paddles and the front-panel
    /// display, not the app's keying, which is done on the key line. Sent the
    /// moment the operator asks so the two never disagree (Article 11).
    func setKeyerSpeed(wpm: Int) {
        session.write(ElecraftProtocol.cmdSetKeyerSpeed(wpm: wpm))
    }

    // MARK: Transmit control (recordings played through a sound card)

    /// Key or unkey the radio around a recording the Mac is playing into its
    /// line input. Nothing else here changes: the recorder's own state
    /// machine below is untouched, and `RX;` is the same byte string that
    /// stops a memory, so an abort needs no second command.
    func setTransmit(_ on: Bool) {
        session.write(on ? ElecraftProtocol.cmdTransmit : ElecraftProtocol.cmdReceive)
    }

    // MARK: RTTY — heard and sent through a sound card (RTTYTonesCapable)
    //
    // This is the whole of the app's-modem road on this radio. The radio's
    // own modem is chosen beside it (`selectTextModem`), and
    // `selectTextModem(false)` is exactly this.

    /// The data sub-modes, as `DT` and `IF`'s `d` name them — "0 (DATA A),
    /// 1 (AFSK A), 2 (FSK D), or 3 (PSK D)" (G5). The family's one enum.
    typealias DataSubMode = ElecraftDataSubMode

    /// `IF`'s field `d`, at index 34: "K3 Extended RSP format (K31): DATA
    /// sub-mode, if applicable (0=DATA A, 1=AFSK A, 2= FSK D, 3=PSK D)" (G5).
    /// nil for a reply too short to carry it, or a digit G5 does not name.
    static func dataSubMode(inIF response: String) -> DataSubMode? {
        let chars = Array(response)
        guard chars.count >= 35, chars[0] == "I", chars[1] == "F",
              let digit = chars[34].wholeNumberValue else { return nil }
        return DataSubMode(rawValue: digit)
    }

    /// The tones for AFSK A, whose "LSB is “normal”" (D10): on the lower
    /// sideband the lower audio tone is the higher radio frequency, so the
    /// mark is 2125 Hz and the space 2295 Hz. The radio's mark/shift setting
    /// ("Hold PITCH to view and change the received mark tone and shift",
    /// D10) cannot be read over CAT, so the README asks for 2125 / 170
    /// (`docs/research/k3_rtty.md`, `verified: partial`).
    var rttyTones: RTTYTones { .lowerSideband }

    /// AFSK A: "The VFO displays the RTTY mark frequency" (D10).
    var rttyDialRelation: RTTYDialRelation? {
        lock.withLock {
            lastModeDigit == K3Mode.data.rawValue && lastSubMode == .afskA ? .markIsDial(audio: .lower) : nil
        }
    }

    /// Said in DATA with any sub-mode but AFSK A. In FSK D and PSK D the
    /// radio ignores `TX;` — "Applies to all modes except direct data, i.e.
    /// FSK-D and PSK-D" (G5) — so tones would be played into a radio in
    /// receive; in DATA A the dial is "the suppressed-carrier frequency"
    /// (D10), not the mark.
    static let rttyNeedsAFSKAReason =
        "This app's RTTY tones need the radio's AFSK A data mode. Type RTTY in the call field to select it."

    /// Said in DATA-REV (`MD` "9 (DATA-REV)", G5), which in AFSK A is the
    /// upper sideband: the tones would go out turned over. Typing RTTY sends
    /// `MD6;DT1;MD6;`: DATA after the sub-mode sets its pair normal.
    static let rttyDataReverseReason =
        "The radio is in DATA REV, which turns the tones over. Type RTTY in the call field to select the normal sense."

    /// Said in DATA before an `IF` long enough to carry its sub-mode.
    static let rttySubModeUnknownReason =
        "The K3 has not said which data sub-mode it is in, so the RTTY mark is not known. "
        + "Type RTTY in the call field to select AFSK A."

    var rttyUnreadyReason: String? {
        lock.withLock {
            if let doubt = subModeDoubtReasonLocked { return doubt }
            return switch lastModeDigit {
            case K3Mode.dataReverse.rawValue: Self.rttyDataReverseReason
            case K3Mode.data.rawValue:
                switch lastSubMode {
                case .afskA: nil
                case nil: Self.rttySubModeUnknownReason
                default: Self.rttyNeedsAFSKAReason
                }
            default: nil
            }
        }
    }

    // MARK: RTTY — the radio's own modem (TextModemCapable)
    //
    // DATA, sub-mode FSK D: "FSK D is identical to AFSK A, except that
    // Direct modulation is used, via FSK IN, ASCII, or the keyer paddle …
    // text decoder can be used in this mode" (D10, Data Modes). The text goes
    // out as `KY` packets — G5 `TT`: "see the KY <text>; command for sending
    // ASCII data as CW, RTTY, or PSK31" — and the decode is read with `TB`,
    // never `TT1;`: "TB must be used rather than TT if a P3 panadapter is
    // attached" (G5). What G5 and the manuals leave open is in
    // `docs/research/k3_rtty.md`; each is taken on its conservative side.
    //
    // **Duplicated from `ElecraftKXDriver`** — the sequence lock, the play,
    // its one end, the bound and the fresh-mode gate — because that file is
    // not this radio's to edit in this commit. What differs: the sub-mode is
    // `IF`'s field `d`, so an `IF` alone is a fresh mode read (no `DT;`), and
    // the K3's CW is keyed on a line, so the packet queue is the modem's
    // alone. A later `elecraft:` commit may fold the two into one. Both
    // read each reply against the query it answers (`ElecraftReply`), so a
    // reply the radio gave before the last packet reached it releases,
    // shortens and ends nothing; a fix to either belongs in both.

    /// Held across every decision about the text queue and its writes and
    /// reports — a reply, a send, Esc, a timer — so a packet is never written
    /// after the stop that dropped its queue, and a message's events arrive
    /// in order and end exactly once. Recursive, because a reply that ends a
    /// message may pump the queue. Taken before `lock`, never inside it.
    private let sequence = NSRecursiveLock()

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

    /// Never started this long after the first packet: the radio took the
    /// text and did not key. Four polls, armed when the first packet goes
    /// (review K2). In FSK D a `KY` packet is itself the transmit — "just
    /// hit the paddle, send a message, or use a KY<text> packet" (G5 `TX`).
    /// The same length from the key, for a first packet that never goes:
    /// the reason then says what the radio did say.
    static let textStartDeadline: TimeInterval = 4 * ElecraftSession.pollInterval

    /// What a message may run past its characters' own time: the K3's data
    /// idle — "Whenever you pause, the K3 will remain in a data idle state
    /// for about 4 seconds before dropping" (D10) — the start deadline, and
    /// the polls that see it end.
    static let textEndMargin: TimeInterval = 10

    /// The keyer speed the bound assumes until the radio has reported one:
    /// the slowest `KS` takes — "nnn is 008-050" (G5).
    static let slowestKeyerSpeed = 8

    /// How long `remaining` may keep the radio keyed, from now, plus
    /// `textEndMargin`: the larger of the code's own time — 45.45 baud, 7.5
    /// bits a character, every FIGS and LTRS shift counted — and the keyer's
    /// time at `wpm`, since G5 calls `KY` "CW or CW-to-DATA Keying from Text"
    /// and which of the two the radio keeps is open (k3_rtty.md). The data
    /// rate is the operator's ("Use VFO A to choose a data rate for AFSK
    /// A/FSK D (45/75 bps)", K3S A1); 45 is the slower and is assumed.
    static func textBound(remaining: String, wpm: Int?) -> TimeInterval {
        let baudot = Double(Baudot.encode(remaining).count) * RTTYTiming.bitsPerCharacter / RTTYTiming.baud
        let keyer = KeyerTiming.totalDurationMs(text: remaining, wpm: wpm ?? slowestKeyerSpeed) / 1000
        return max(baudot, keyer) + textEndMargin
    }

    /// The marks handed over besides letters, figures and the space: each is
    /// a CW character and a Baudot figure, and none is one of G5's `KY`
    /// prosign or command characters (`( + = % * !`, `< > @`, `^D`). Which
    /// characters `KY` sends in RTTY is open; until the bench says, nothing
    /// else is handed over.
    static let textModemMarks: Set<Character> = ["/", "?", ".", ",", "-"]

    static func isCertainlySendable(_ character: Character) -> Bool {
        if character.isWhitespace { return true }
        guard character.isASCII else { return false }
        return character.isUppercase || character.isNumber || textModemMarks.contains(character)
    }

    /// Said outside FSK D. On this road typing RTTY sends `MD6;DT2;MD6;`.
    static let textModemNeedsFSKDReason =
        "The radio's own modem sends RTTY in FSK D. Type RTTY in the call field to select it."

    /// Said in DATA-REV — `MD` "9 (DATA-REV)" (G5), whose reversed pair is
    /// "AFSK A/FSK D" (G5 `MD`, note 2): FSK D there sends turned over.
    /// Typing RTTY ends `MD6;` after `DT2;`, which sets this pair normal.
    static let textModemDataReverseReason =
        "The radio is in DATA REV, which turns FSK D over. Type RTTY in the call field to select the normal sense."

    var onTextReceived: (@Sendable (String) -> Void)?
    var onTextSendEvent: (@Sendable (_ play: Int, TransmitAudioEvent) -> Void)?

    /// The road the operator chose: the radio's own modem until told
    /// otherwise (design call 9; `AppSettings.rttyModemChoice` defaults to
    /// it too). Decides only what `setMode(rawMode: "RTTY")` selects; the
    /// relations follow the sub-mode the radio reports, which never states
    /// both (AFSK A states the tones', FSK D the modem's).
    private var onTextModem = true
    /// Text still to be handed to the radio, already cut to packet size.
    private var pendingChunks: [String] = []
    /// A `KY;` is outstanding for a packet waiting on room or a mode read.
    private var awaitingBuffer = false
    private var readingText = false
    /// The first `TB` after the decode is asked for holds what the radio
    /// decoded before — "After the K3 responds to a TB command, it clears the
    /// RX count to zero" (G5) — so it is read and dropped, never shown as new.
    private var discardNextText = false
    /// `TQ`'s last answer while a message is out; cleared when it ends.
    private var keyed = false
    /// An `IF` — mode and sub-mode both — has been read since the last
    /// packet went: the mode the next packet is gated on is newer than it.
    private var ifSincePacket = false
    /// The session's place of the last packet's write (or of the first mode
    /// read a message asks for): a reply is about the radio as it is now
    /// only if it answers a query written after it.
    private var packetPlace = 0
    /// Counts accepted messages, so a timer of one never ends another.
    private var textGeneration = 0

    private struct TextPlay {
        let play: Int
        let generation: Int
        var started = false
        /// A `TB` has shown the buffer empty since the start, with every
        /// packet handed over.
        var emptySeen = false
        /// Every character handed to the radio so far, in order.
        var handedOver = ""
        /// How many of them the radio may still hold: `TB`'s `t` below 9 —
        /// "if there are more than 9 characters remaining to be sent, then t
        /// will be 9" (G5) — otherwise what was handed over and not yet seen
        /// to leave.
        var radioHolds = 0
        /// Which arming of the bound is current; an older one does nothing.
        var boundArm = 0
        /// A `KY1;` asked after the key — the radio's buffer full — has come
        /// before the first packet could go: the reason if none ever does.
        var fullBeforeFirstPacket = false
    }
    private var textPlay: TextPlay?

    /// What the timer writes now (the tests read it).
    var pollString: String { session.pollString }

    private var isDataReverseLocked: Bool { lastModeDigit == K3Mode.dataReverse.rawValue }
    private var inFSKDLocked: Bool { lastModeDigit == K3Mode.data.rawValue && lastSubMode == .fskD }
    private var handedOverLocked: Bool { pendingChunks.isEmpty && !awaitingBuffer }

    /// What each packet with more behind it is followed by: the mode (with
    /// its sub-mode, under `K31`), then the room — answered in that order.
    static let cmdFreshModeThenRoom = ElecraftProtocol.cmdPollIF + ElecraftProtocol.cmdPollBuffer

    func selectTextModem(_ on: Bool) {
        lock.withLock { onTextModem = on }
    }

    /// FSK D "is identical to AFSK A, except that Direct modulation is used"
    /// (D10), and in AFSK A "The VFO displays the RTTY mark frequency".
    var textModemDialRelation: RTTYDialRelation? {
        lock.withLock { inFSKDLocked } ? .markIsDial(audio: nil) : nil
    }

    var textModemUnreadyReason: String? {
        lock.withLock {
            if let doubt = subModeDoubtReasonLocked { return doubt }
            return inFSKDLocked ? nil
                : isDataReverseLocked ? Self.textModemDataReverseReason : Self.textModemNeedsFSKDReason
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
        let chunks = ElecraftProtocol.kyChunks(for: words)
        sequence.lock()
        defer { sequence.unlock() }
        lock.lock()
        let refusal: String? =
            if textPlay != nil { "A message is already going out on the radio's modem." }
            else if isDataReverseLocked { "The radio is in DATA REV; its modem would send the text turned over." }
            else if !inFSKDLocked { "The radio is not in FSK D, the mode its modem sends in." }
            else if chunks.isEmpty { "Nothing in the message is a character the radio's modem is handed." }
            else { nil }
        var accepted = 0
        var bound: TimeInterval = 0
        if refusal == nil {
            textGeneration += 1
            accepted = textGeneration
            let current = TextPlay(play: play, generation: accepted)
            textPlay = current
            pendingChunks = chunks
            // The first packet waits for a mode read made after this, as
            // every later one does: what the radio said before the key was
            // pressed is not evidence.
            awaitingBuffer = true
            ifSincePacket = false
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

    /// Hand the next packet over — only in FSK D, and only after an `IF`
    /// and a `KY0;` newer than the packet before it: each the answer to a
    /// query written after that packet (`ElecraftReply`; the radio answers
    /// in the order asked). A poll already on its way when a packet went
    /// releases nothing, however late it is answered — so when the operator
    /// changes mode mid-message the app hands over nothing more. What the
    /// radio already holds — its `KY` buffer's size is not banked, nor
    /// whether `RX;` or the mode change purges it — is open (k3_rtty.md,
    /// question 13).
    private func pump() {
        sequence.lock()
        defer { sequence.unlock() }
        lock.lock()
        guard var current = textPlay, !pendingChunks.isEmpty else {
            awaitingBuffer = false
            lock.unlock()
            return
        }
        guard inFSKDLocked else {
            lock.unlock()
            checkTextAgainstMode()
            return
        }
        guard ifSincePacket else {
            lock.unlock()
            return
        }
        let chunk = pendingChunks.removeFirst()
        let more = !pendingChunks.isEmpty
        awaitingBuffer = more
        ifSincePacket = false
        let first = current.handedOver.isEmpty
        current.handedOver += chunk
        current.radioHolds += chunk.count
        current.boundArm += 1
        textPlay = current
        let bound = (current.generation, current.boundArm, boundLocked(current))
        lock.unlock()
        let place = session.write(ElecraftProtocol.cmdSendText(chunk) + (more ? Self.cmdFreshModeThenRoom : ""))
        // Under `sequence`, so no reply is read before the place is known.
        lock.withLock { packetPlace = place }
        armBound(generation: bound.0, arm: bound.1, delay: bound.2)
        // "Never started" counts from the first packet the radio took.
        if first {
            let generation = bound.0
            after(Self.textStartDeadline) { [weak self] in self?.startDeadlinePassed(generation: generation) }
        }
    }

    /// The one way a message ends. Under `sequence`, the play is checked
    /// (`generation`, when given, must still be the one in flight, and `due`
    /// must hold of it), dropped with its queue, `bytes` written and the
    /// event reported — so a play ends exactly once, a timer of an earlier
    /// play never ends a later one, and nothing of it is reported after.
    /// `keyed` is cleared with it, since `TQ;` leaves the poll and the last
    /// `TQ1;` would otherwise hold back every decode after.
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
        pendingChunks.removeAll()
        awaitingBuffer = false
        lock.unlock()
        updateExtraPoll()
        if let bytes { session.write(bytes) }
        onTextSendEvent?(current.play, report(current))
        return true
    }

    /// The bound for `play` from now, over what it has not yet been seen to
    /// send. Precondition: `lock` is held.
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
    /// said since — its buffer full, FSK D with no room said, or no fresh
    /// mode read at all. A packet that has gone leaves this to the deadline
    /// armed with it.
    private func firstPacketDeadlinePassed(generation: Int) {
        let confirmed = lock.withLock { ifSincePacket }
        endText(generation: generation, write: ElecraftProtocol.cmdReceive,
                if: { !$0.started && $0.handedOver.isEmpty }) { play in
            .failed(play.fullBeforeFirstPacket ? "The radio's text buffer stayed full; nothing was sent."
                : confirmed ? "The radio was in FSK D but did not say it had room for the text; nothing was sent."
                : "The radio did not confirm it was in FSK D; nothing was sent.")
        }
    }

    /// Still on the air past its characters' time — the bound armed last,
    /// which progress keeps pushing on (`pump`, `handleTB`).
    private func boundPassed(generation: Int, arm: Int) {
        endText(generation: generation, write: ElecraftProtocol.cmdEndOfText + ElecraftProtocol.cmdReceive,
                if: { $0.boundArm == arm }) { _ in
            .failed("The radio was still sending long after the message should have ended; it was told to stop.")
        }
    }

    /// `KY;TB;TQ;` while a message is out, `TB;` while the decode is read,
    /// nothing otherwise: outside those the poll is the family's, byte for
    /// byte, and a K3 that never sends text never sees a `KY`.
    private func updateExtraPoll() {
        let extra = lock.withLock {
            (textPlay != nil ? ElecraftProtocol.cmdPollBuffer : "")
                + (readingText || textPlay != nil ? ElecraftProtocol.cmdPollText : "")
                + (textPlay != nil ? ElecraftProtocol.cmdPollTransmit : "")
        }
        session.setExtraPoll(extra)
    }

    /// After an `IF`: a message out of FSK D fails, and what is left of it
    /// here is dropped — it would otherwise go out in whatever the radio is
    /// in now — and the radio is told to receive: `RX;` alone, which
    /// "Terminates transmit in all modes" (G5). Not the `KY ^D;` Esc writes
    /// first: the radio is no longer in FSK D, `KY` is written only there,
    /// and G5 says of `^D` only "Quickly terminates transmission; use with
    /// CW-to-DATA" — not what a `KY` holding it does in CW, where `KY` text
    /// is keyed as CW. Whether the radio still sends text it already holds
    /// is open (k3_rtty.md, question 13), so the words claim only what the
    /// app did.
    private func checkTextAgainstMode() {
        let reversed = lock.withLock { isDataReverseLocked }
        endText(write: ElecraftProtocol.cmdReceive, if: { _ in !self.inFSKDLocked }) { _ in
            .failed(reversed
                ? "The radio went to DATA REV mid-message, which turns FSK D over; nothing more was handed to it."
                : "The radio left FSK D, the mode its modem sends in, mid-message; nothing more was handed to it.")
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
            // Progress: the radio holds fewer (or, from a reply in flight,
            // more) characters than last thought — armed again from now.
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
        // is taken as heard. Nor anything outside FSK D — in CW, `TB` is the
        // CW decode. The first reply after the pane asks is dropped.
        let stale = readingText && discardNextText
        if stale { discardNextText = false }
        let deliver = readingText && !stale && inFSKDLocked && !text.isEmpty && textPlay == nil
            && !keyed && !(lastState?.isTransmitting ?? false)
        lock.unlock()
        if let started { onTextSendEvent?(started, .started) }
        if let bound { armBound(generation: bound.generation, arm: bound.arm, delay: bound.delay) }
        if deliver { onTextReceived?(text) }
    }

    // MARK: Voice memories

    func playVoiceMessage(memory: Int) {
        // One coherent snapshot: `confirmedBank` and `pendingVoiceMemory` must
        // describe the same instant, or the refusal below could be decided
        // against a bank reading from either side of an `IC`.
        lock.lock()
        let status = voiceStatus
        let model = self.model
        let confirmed = confirmedBank
        let alreadyPending = pendingVoiceMemory != nil
        lock.unlock()

        // Not `(1...status.memoryCount).contains` — a count of zero (no
        // recorder, or no `OM` answered yet) would form `1...0` and trap.
        guard memory >= 1, memory <= status.memoryCount else { return }

        // One play at a time. While a bank change this driver requested is
        // still unconfirmed, the observed bank does not describe the bank a tap
        // would land in — writes are FIFO, so a tap issued now arrives *after*
        // the toggle. Rather than reason about that, refuse: a refused press
        // that says so beats a press that plays the wrong recording
        // (Article 11).
        if alreadyPending {
            onVoiceMessageDropped?(memory, .busy)
            return
        }

        // This driver serves the K3/K3S. A portable answering here has its own
        // descriptor and its own driver, and its memories are reached by a
        // different switch sequence entirely — so nothing is tapped.
        guard model == .k3 else { return }

        let wantedBank = memory <= 4 ? 1 : 2
        guard let tap = Self.cmdPlayK3Memory[memory <= 4 ? memory : memory - 4] else { return }
        if confirmed == wantedBank {
            session.write(tap)
            return
        }
        // The cached bank is up to one poll old, so it is not evidence.
        // Hold the tap until an `IC` confirms the bank — wrong audio on the
        // air is worse than silence (Article 11). A bank we have never
        // observed is asked about; only a bank observed to be *wrong* is
        // toggled.
        lock.lock()
        pendingVoiceMemory = memory
        bankConfirmAttempts = 0
        bankToggleRequested = confirmed != nil
        lock.unlock()
        session.write(
            confirmed == nil
                ? ElecraftProtocol.cmdPollIcons
                : Self.cmdSelectBank + ElecraftProtocol.cmdPollIcons
        )
    }

    func stopVoiceMessage() {
        lock.lock()
        // An abort can land between a toggle and its confirmation, and `RX;`
        // stops audio without undoing a bank change — so the toggle may well
        // have taken effect and the last `IC` no longer describes the radio.
        // Forget it: the next play then asks rather than tapping on a reading
        // this abort invalidated.
        if bankToggleRequested { confirmedBank = nil }
        pendingVoiceMemory = nil
        bankToggleRequested = false
        lock.unlock()
        session.write(Self.cmdStopVoiceMessage)
    }

    // MARK: RX plumbing

    private func handle(reply: ElecraftReply) {
        // One reply at a time, against sends, Esc and the timers.
        sequence.lock()
        defer { sequence.unlock() }
        let response = reply.text
        // Whether the radio said this after the last packet reached it —
        // the query it answers was written after that packet.
        let afterPacket = lock.withLock { reply.isAfter(packetPlace) }
        if let state = ElecraftProtocol.parseIF(response) {
            // `parseIF` read the mode digit at [29]; the sub-mode is [34].
            // A change in either changes what `rttyDialRelation` states, so
            // it is reported as a state change though `RadioState` is equal.
            let digit = Array(response)[29]
            let subMode = Self.dataSubMode(inIF: response)
            lock.lock()
            let doubtBefore = subModeDoubt
            let askAgain = judgeSubModeLocked(reply, digit: digit, subMode: subMode)
            let changed = state != lastState || digit != lastModeDigit || subMode != lastSubMode
                || subModeDoubt != doubtBefore
            lastState = state
            lastModeDigit = digit
            lastSubMode = subMode
            // A new mode read, sub-mode and all, asked after the last packet:
            // the next packet may go on it. One asked before the packet is
            // still the mode (above), but releases nothing.
            if afterPacket { ifSincePacket = true }
            lock.unlock()
            // A message out of FSK D ends here, before anything else is said.
            checkTextAgainstMode()
            if changed {
                onStateChange?(state)
            }
            lock.lock()
            let needsOptions = !askedOptionsAfterFirstIF
            askedOptionsAfterFirstIF = true
            lock.unlock()
            // The setup at `start` can arrive before the radio is listening.
            // A lost `K31;` leaves `d` "always 0" (G5, Basic RSP format) for
            // the session, so it is asked again with `OM;`, once.
            if needsOptions { session.write(ElecraftProtocol.cmdExtendedMode + ElecraftProtocol.cmdPollOptions) }
            // The sub-mode asked for and still unsaid: `K31;` again, and the
            // next `IF` judged is one asked after it.
            if askAgain {
                let place = session.write(ElecraftProtocol.cmdExtendedMode)
                lock.withLock { subModeAsk?.place = place }
            }
            return
        }
        if let om = ElecraftProtocol.parseOM(response) {
            // A portable answering on this descriptor is not claimed: its
            // memories are played by a different switch sequence, so reporting
            // a count here would offer phone keys that could only tap the
            // wrong switches. Reporting none leaves them inert, and the
            // operator's fix is the KX entry in the radio picker.
            let status = om.model == .k3 ? om.voice : .unsupported
            lock.lock()
            let changed = status != voiceStatus
            model = om.model
            voiceStatus = status
            lock.unlock()
            if changed { onVoiceKeyerStatusChange?(status) }
            return
        }
        if let ic = ElecraftProtocol.parseIC(response) {
            handleIcons(ic)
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
        if let full = ElecraftProtocol.parseKY(response) {
            // Room: hand over the next packet. Full: wait — `KY;` rides on
            // the poll while a message is out, so a wait always ends. Room
            // asked about before the last packet says nothing of the room
            // after it. Before any packet went, the last answer is kept: full
            // is the reason a message that never starts gives.
            if afterPacket {
                lock.withLock {
                    if textPlay?.handedOver.isEmpty == true { textPlay?.fullBeforeFirstPacket = full }
                }
            }
            if !full, afterPacket { pump() }
            return
        }
        if let wpm = ElecraftProtocol.parseKS(response) {
            lock.lock()
            let changed = wpm != lastWPM
            lastWPM = wpm
            lock.unlock()
            if changed {
                onKeyerSpeedChange?(wpm)
            }
        }
    }

    /// What one `IC` response resolved a pending play into. The decision is
    /// made inside a single locked section and acted on after the lock is
    /// released, so no state can shift between deciding and committing.
    private enum PendingVoiceOutcome {
        /// Keep waiting — nothing to send.
        case wait
        /// The bank is confirmed. Tap this.
        case tap(String)
        /// The bank is now *observed* to be wrong. Ask for the other one.
        case requestBank
        /// The window closed with no confirmation. Nothing was transmitted.
        case dropped(Int)
    }

    /// One `IC` response: the real playback signal, and the bank confirmation
    /// a pending bank-2 memory is waiting on.
    private func handleIcons(_ ic: (playing: Bool, bank: Int)) {
        lock.lock()
        // `lastVoicePlaying` starts nil (nothing observed yet, not "was
        // playing"), so comparing straight against it would make the very
        // first `IC` of a session read as a change whenever it reports "not
        // playing" — `false != nil` — even though nothing has actually
        // transitioned. Falling back to `false` treats "nothing observed" the
        // same as "not playing" for this comparison, so that first `IC` is
        // silent when it agrees. A first observation of *true* still reports:
        // that really is new information the app never asked for.
        let playbackChanged = ic.playing != (lastVoicePlaying ?? false)
        let bankChanged = ic.bank != confirmedBank
        let hasBanks = model == .k3
        lastVoicePlaying = ic.playing
        confirmedBank = ic.bank
        let outcome = resolvePendingVoice(bank: ic.bank)
        lock.unlock()

        // The transport write comes first, before the observers below. An abort
        // landing between the decision and the write emits `RX;` ahead of a tap
        // that is already committed to; keeping the observers after it makes
        // that window a few instructions instead of however long arbitrary
        // app-layer work takes.
        switch outcome {
        case .wait:
            break
        case .tap(let tap):
            session.write(tap)
        case .requestBank:
            session.write(Self.cmdSelectBank + ElecraftProtocol.cmdPollIcons)
        case .dropped(let memory):
            // The only producer of `.dropped` is the exhausted confirmation
            // window, so this is always the reportable kind.
            onVoiceMessageDropped?(memory, .unconfirmed)
        }

        if playbackChanged { onVoicePlaybackChange?(ic.playing) }
        // Only the banked model reports a bank; a KX has none to report.
        if bankChanged, hasBanks { onVoiceBankChange?(ic.bank) }
    }

    /// Advance the pending play by one observation, reading *and* committing in
    /// one pass while the lock is held.
    ///
    /// Guaranteed: the decision is atomic against `stopVoiceMessage`, so a play
    /// already aborted when this runs can never be tapped, and no two
    /// observations can both resolve the same pending memory.
    ///
    /// **Not** guaranteed: the resulting write is outside the critical section,
    /// so an abort landing between the decision and the write still emits `RX;`
    /// ahead of a tap already committed to. `handleIcons` keeps that window to a
    /// few instructions; closing it needs the write serialised behind the lock
    /// or a generation counter, neither of which is worth the risk here.
    ///
    /// - Precondition: `lock` is held.
    private func resolvePendingVoice(bank: Int) -> PendingVoiceOutcome {
        guard let pending = pendingVoiceMemory else { return .wait }
        let wantedBank = pending <= 4 ? 1 : 2

        if bank == wantedBank {
            pendingVoiceMemory = nil
            bankToggleRequested = false
            guard let tap = Self.cmdPlayK3Memory[pending <= 4 ? pending : pending - 4] else {
                return .wait
            }
            return .tap(tap)
        }

        // First evidence that a change is needed at all: the bank was never
        // observed, only asked about. Now it has been seen to be wrong, so
        // toggling is a correction rather than a guess. The confirmation
        // window starts here, with the toggle.
        if !bankToggleRequested {
            bankToggleRequested = true
            bankConfirmAttempts = 0
            return .requestBank
        }

        // Never toggle twice: a second `SWH37;` would land back where we
        // started. The window exists only to absorb a poll response that was
        // already in flight when the change was requested.
        bankConfirmAttempts += 1
        guard bankConfirmAttempts >= 2 else { return .wait }
        pendingVoiceMemory = nil
        bankToggleRequested = false
        // Deliberate insurance, not a known failure — do not optimise away.
        // By FIFO the `IC;` appended to the toggle is answered after it, so two
        // samples agreeing on the old bank really should mean the toggle never
        // took. But that is a *timing* argument, and timing arguments are what
        // break first behind a USB-serial adapter doing its own buffering. The
        // cost of being wrong is the one outcome Article 11 forbids; the cost
        // of this line is one extra `IC;` on a path that has already failed.
        confirmedBank = nil
        return .dropped(pending)
    }
}
