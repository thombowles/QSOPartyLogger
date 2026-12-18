import Foundation

/// QRP Labs QMX+ / QMX CAT driver. ASCII commands terminated with `;`, over the
/// radio's USB Virtual COM port. Written against the QRP Labs **QMX CAT
/// programming manual, firmware 1_04_004** (revision history entry
/// "1_04_004 23-Jul-2026"; the page footers still read 1_04_003), with the
/// keying and serial-port behaviour from the **QMX operating manual, firmware
/// 1_04_004**. One driver serves the whole series — the CAT manual's own
/// subtitle is "For ALL QMX-series transceivers", and nothing below depends on
/// which bands a given unit was built for.
///
/// The command set is "a subset of the Kenwood TS-480/TS-440 CAT command set",
/// so `IF` carries the same field layout the K3 driver parses. Four things
/// about *this* radio shape the code, and each is why a line here differs from
/// the obvious one:
///
/// - **Never send a carriage return.** The CAT manual: QMX "interprets an
///   incoming carriage return character as a trigger to switch the serial port
///   to terminal mode". A stray CR does not fail a command, it takes the port
///   out of CAT for the rest of the session. Every command below ends in `;`
///   and nothing else.
/// - **`MD8;` is a transmission, not a mode.** The MD list runs 1/2/3/5/6/7/8/9
///   and 8 "activates SWR Tune mode", so no app mode may resolve to it — and an
///   `IF` that reports 8 is not an operating mode to stamp on a QSO either.
///   There is no 4: a QMX has no FM.
/// - **This driver never sends `KY`.** A QMX keys from DTR on its own USB port
///   — operating manual, CW menu, "Key from USB DTR" — and a radio with key
///   lines is keyed directly and only directly (Article 11). `KS` remains,
///   because the radio's own keyer speed still drives the paddles and the
///   front-panel display.
/// - **`TX;` and `RX;` key the radio around audio from the Mac** — the CAT
///   manual: "Command TX; immediately puts the radio into transmit mode",
///   "Command RX; immediately puts the radio into receive mode"
///   (`TransmitControlCapable`). One key serves three things played into the
///   radio's USB sound card: this app's RTTY tones, a phone recording made on
///   this Mac (the operator, 2026-12-17: "both for QMX"), and a linked
///   program's own audio — WSJT-X, which reaches the transmitter through
///   this app or not at all, since a QMX has one CAT port and this app holds
///   it. A radio keyed over CAT is keyed for a linked program through that
///   key (Article 11), so it has no separate key for one. CW is keyed on DTR
///   and never by these.
///
/// **RTTY** (`RTTYTonesCapable`). In Digi mode on the upper sideband the app
/// hears the radio through its USB sound card, chosen as the RTTY tab's
/// "Radio audio in", the mark is 2295 Hz above the dial, and the tones go
/// back the way a recording goes. Sending — tones and recordings alike — is
/// **untried on the air** (verified: partial); the bench that settles it is
/// in `docs/research/qmx_rtty.md`.
final class QRPLabsQMXDriver: RadioDriver, TransmitControlCapable, RTTYTonesCapable, @unchecked Sendable {

    /// The CAT link is a USB Virtual COM port, where the rate is decoration:
    /// "the baud rate 9600 is unimportant because it is irrelevant to the USB
    /// Virtual COM Port which is a virtual port over USB, not a real physical
    /// serial port" (operating manual, WSJT-X setup). The picker still has to
    /// offer something, so it offers rates from the radio's *own* documented
    /// list (the "Serial 1 baud" menu), defaulting to that menu's own default.
    static let baudRates = [4800, 9600, 19200, 38400, 115200]

    private let lock = NSLock()
    private var transport: (any SerialTransport)?
    private var pollTimer: (any DispatchSourceTimer)?
    private var rxBuffer = ""
    private let pollQueue = DispatchQueue(label: "org.b5n.QSOPartyLogger.qmxpoll", qos: .userInitiated)

    var onStateChange: (@Sendable (RadioState) -> Void)?
    /// Fired when the radio reports a keyer speed different from the last one
    /// seen — clicking Select and turning the encoder updates the app.
    var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
    private var lastState: RadioState?
    private var lastWPM: Int?
    /// The mode digit of the last `IF`, and the sideband the last `Q1` read —
    /// both nil until the radio has said, and forgotten on `stop()`.
    private var lastMode: QMXMode?
    private var lastSideband: DataSideband?

    /// A `TX;` this driver sent has not been answered with its own `RX;`
    /// yet. This driver does not report a radio that leaves transmit under
    /// the key: the one sign of it is the `IF` status digit, and the CAT
    /// manual does not say whether that digit reads 1 between `TX;` and the
    /// first audio in Digi mode — a wrong guess would end every transmission.
    private var keyed = false

    // MARK: Lifecycle

    func start(transport: any SerialTransport) {
        lock.lock()
        self.transport = transport
        lock.unlock()

        transport.onReceive = { [weak self] data in
            self?.ingest(data)
        }
        // AI0 = auto-info off, so every IF we see is one we asked for. The
        // radio's other AI modes push an unsolicited IF every 1.5 s, which
        // would race the poll loop's own answers through one buffer.
        transport.write(Self.cmdAutoInfoOff)

        // 0.5 s matches the other serial driver and is what the band map's VFO
        // marker needs. The operating manual suggests a 10 s poll for WSJT-X
        // and calls the default "rather chatty with QMX which probably is not
        // a problem" — a logger has to be chatty to track a knob.
        let timer = DispatchSource.makeTimerSource(queue: pollQueue)
        timer.schedule(deadline: .now() + 0.2, repeating: 0.5)
        timer.setEventHandler { [weak self] in
            self?.poll()
        }
        timer.resume()
        lock.lock()
        pollTimer = timer
        lock.unlock()
    }

    func stop() {
        lock.lock()
        // A key still held — a message whose player has not unkeyed yet, a
        // linked program — is let go before the port is: nothing may leave a
        // radio transmitting with no one holding it.
        let keyedPort = keyed ? transport : nil
        keyed = false
        pollTimer?.cancel()
        pollTimer = nil
        transport = nil
        lastState = nil
        lastWPM = nil
        lastMode = nil
        lastSideband = nil
        rxBuffer = ""
        lock.unlock()
        keyedPort?.write(Self.cmdReceive)
    }

    private func poll() {
        // IF = freq/mode/TX; KS = keyer speed (bidirectional speed sync);
        // Q1 = the sideband Digi mode is on, which decides where the RTTY
        // mark is.
        currentTransport()?.write(Self.cmdPollIF + Self.cmdPollKS + Self.cmdPollSideband)
    }

    private func currentTransport() -> (any SerialTransport)? {
        lock.withLock { transport }
    }

    // MARK: Commands (pure builders — unit tested)

    static let cmdPollIF = "IF;"
    static let cmdPollKS = "KS;"
    static let cmdAutoInfoOff = "AI0;"
    /// "Q1: Get/Set Sideband … Get: Get sideband; 0 = USB, 1 = LSB" (CAT
    /// manual). Only ever asked, never set: "Q1" with a value would change
    /// the radio's setting for the session.
    static let cmdPollSideband = "Q1;"
    /// "Command TX; immediately puts the radio into transmit mode. It is
    /// equivalent to TQ1;" (CAT manual, `TX`).
    static let cmdTransmit = "TX;"
    /// "Command RX; immediately puts the radio into receive mode. It is
    /// equivalent to TQ0;" (CAT manual, `RX`).
    static let cmdReceive = "RX;"

    static func cmdSetFrequency(hz: Int) -> String {
        String(format: "FA%011d;", max(0, hz))
    }

    /// The CAT manual gives `KS` no field width, only "the specified number of
    /// words per minute". Its own opening section names the spec it subsets —
    /// the Kenwood TS-480, whose PC control reference prints `KS` as three
    /// digits (`KSP1P1P1;`) — so three digits it is, zero-padded.
    static func cmdSetKeyerSpeed(wpm: Int) -> String {
        String(format: "KS%03d;", min(50, max(8, wpm)))
    }

    /// MD command for an app mode; "SSB" resolves to the conventional sideband
    /// for the frequency (USB at/above 10 MHz, LSB below). Returns nil for
    /// anything a QMX cannot do — notably FM, which has no MD digit at all —
    /// and never returns MD8, which would key the radio into SWR Tune.
    static func cmdSetMode(rawMode: String, frequencyHz: Int) -> String? {
        let digit: Character? = switch rawMode.uppercased() {
        case "CW": "3"
        case "USB": "2"
        case "LSB": "1"
        case "SSB": frequencyHz >= 10_000_000 ? "2" : "1"
        case "RTTY", "DIGI": "6"
        case "AM": "5"
        default: nil
        }
        return digit.map { "MD\($0);" }
    }

    func setFrequency(hz: Int) {
        // FA is VFO A. IF reports whichever VFO is in use, so a radio left on
        // VFO B reads back the frequency it is really on rather than this one.
        currentTransport()?.write(Self.cmdSetFrequency(hz: hz))
    }

    func setMode(rawMode: String) {
        let freq = lock.withLock { lastState?.frequencyHz ?? 14_000_000 }
        guard let cmd = Self.cmdSetMode(rawMode: rawMode, frequencyHz: freq) else { return }
        currentTransport()?.write(cmd)
    }

    /// Sets the radio's own keyer speed — the paddles and the front-panel
    /// display, not the app's keying, which is done on the DTR line. Sent the
    /// moment the operator asks so the two never disagree (Article 11).
    func setKeyerSpeed(wpm: Int) {
        currentTransport()?.write(Self.cmdSetKeyerSpeed(wpm: wpm))
    }

    // MARK: The CAT key (TransmitControlCapable)

    /// `TX;` to key, `RX;` to unkey — once each: keying while keyed and
    /// unkeying with nothing held send nothing, so every caller that wants
    /// the radio in receive can say so freely. With no port, nothing is
    /// written and nothing held.
    ///
    /// The audio is played into the radio's USB sound card — by this app's
    /// player around a recording or RTTY tones (lead, play, tail, then this
    /// unkey, on every way the message ends), or by a linked program. The
    /// CAT manual's shaped key-up (`TA0;`, a 5 ms wait, then `RX;`) belongs
    /// to tones a host sets with `TA`, which this app never sends; the audio
    /// has stopped, after the player's tail, before the unkey is asked for.
    func setTransmit(_ on: Bool) {
        let port: (any SerialTransport)? = lock.withLock {
            guard on != keyed, let transport else { return nil }
            keyed = on
            return transport
        }
        port?.write(on ? Self.cmdTransmit : Self.cmdReceive)
    }

    // MARK: Response parsing (pure — unit tested)

    /// `IF[f]*****+yyyyrx*00tmvspbd ;` — the TS-480 layout, field by field from
    /// the CAT manual's own list: 11-digit frequency [2..12], five spaces
    /// [13..17], RIT offset [18..22], RIT [23], XIT [24], memory bank [25],
    /// memory channel [26..27], **TX flag [28]**, **mode [29]**, receive VFO
    /// [30], scan [31], split [32], tone [33], tone number [34], a trailing
    /// space [35], terminator [36].
    ///
    /// Only the first 30 characters are required: a radio that truncates a line
    /// after the mode digit still yields everything the app logs, and one that
    /// truncates before it yields nothing rather than a guess.
    static func parseIF(_ response: String) -> RadioState? {
        let chars = Array(response)
        guard chars.count >= 30, chars[0] == "I", chars[1] == "F" else { return nil }
        guard let freq = Int(String(chars[2..<13])) else { return nil }
        // A mode of 8 is SWR Tune. It classifies as digital if allowed through,
        // which would put "SWR" in the mode column of whatever QSO was being
        // typed while the operator tuned up.
        guard let mode = QMXMode(rawValue: chars[29]), let rawMode = mode.rawMode else { return nil }
        return RadioState(
            frequencyHz: freq,
            rawMode: rawMode,
            isTransmitting: chars[28] == "1"
        )
    }

    /// An `IF` that reads mode 8, SWR Tune ("activates SWR Tune mode") —
    /// which `parseIF` refuses as a state.
    static func isSWRTuneIF(_ response: String) -> Bool {
        let chars = Array(response)
        return chars.count >= 30 && chars[0] == "I" && chars[1] == "F" && chars[29] == QMXMode.swrTune.rawValue
    }

    /// `FAnnnnnnnnnnn;` → Hz.
    static func parseFA(_ response: String) -> Int? {
        guard response.hasPrefix("FA"), response.count >= 13 else { return nil }
        return Int(String(Array(response)[2..<13]))
    }

    /// `MDn;` → mode.
    static func parseMD(_ response: String) -> QMXMode? {
        guard response.hasPrefix("MD"), response.count >= 3 else { return nil }
        return QMXMode(rawValue: Array(response)[2])
    }

    /// `KSnnn;` → WPM. Read as one to three digits rather than a fixed field:
    /// the CAT manual documents the value and not its width, so a firmware that
    /// answers `KS28;` has not broken its own spec.
    static func parseKS(_ response: String) -> Int? {
        guard response.hasPrefix("KS") else { return nil }
        let digits = response.dropFirst(2).prefix { $0.isNumber }
        guard !digits.isEmpty, digits.count <= 3 else { return nil }
        return Int(digits)
    }

    /// `Q10;` → upper, `Q11;` → lower: "Get sideband; 0 = USB, 1 = LSB".
    /// Anything else — an empty or longer value, another Q command's reply,
    /// an error — is not a sideband, and changes nothing.
    static func parseQ1(_ response: String) -> DataSideband? {
        switch response {
        case "Q10;": .upper
        case "Q11;": .lower
        default: nil
        }
    }

    /// The state to report: in Digi mode (`MD` "6 (FSK)") it carries the
    /// sideband last read, so a change of sideband alone is a change of
    /// state; in every other mode, none.
    static func withSideband(_ state: RadioState, mode: QMXMode?, sideband: DataSideband?) -> RadioState {
        var state = state
        state.dataSideband = mode == .fsk ? sideband : nil
        return state
    }

    // MARK: RTTY — heard and sent through the radio's sound card (RTTYTonesCapable)

    /// The amateur convention puts the mark on the higher radio frequency
    /// (design 2026-12-09). On the upper sideband the higher audio tone is
    /// the higher frequency — "The actual transmission RF frequency is the
    /// USB Dial frequency plus the specified audio frequency" (CAT manual,
    /// `TA`) — so the mark is the higher tone of the standard pair.
    static let rttyUpperTones = RTTYTones(mark: 2295, space: 2125)

    /// Said while Digi mode is on the lower sideband, or the radio is in FSK
    /// Reverse. The menu and setting are the operating manual's own words
    /// (Digi menu, "Sideband": "Normally Upper Sideband (USB) is used for
    /// all digital modes, and is the default setting").
    static let rttyUpperSidebandReason =
        "This app's RTTY uses the radio's Digi mode on the upper sideband. "
        + "On the QMX set Digi menu › Sideband to USB, and use Digi mode, not FSK Reverse."

    /// Said in Digi mode before the radio has answered `Q1;`.
    static let rttySidebandUnknownReason =
        "The QMX has not said which sideband its Digi mode is on, so the RTTY mark is not known."

    var rttyTones: RTTYTones { Self.rttyUpperTones }

    /// In Digi mode the QMX keys on the level of the audio from the PC and
    /// reads only its frequency: operating manual 1_04_004, Digi menu, "Rise
    /// threshold … 80 … a percentage signal level of maximum, above which the
    /// transmitter will be keyed down", and the display's flashing 'E' "in
    /// digital mode, that the PC volume is insufficient". Tones at the
    /// operator's level — half of full scale at most — flashed that 'E' and
    /// keyed nothing on the bench, 2026-12-17. One tone at a time, so 95 %
    /// of full scale clips nothing; the RF level is the radio's, not this.
    static let rttyToneLevel = 0.95
    var rttyToneLevel: Double? { Self.rttyToneLevel }

    /// In Digi mode the QMX's receive filter is fixed and wide — operating
    /// manual 1_04_004: "the default 150-3200Hz wide filter used for Digital
    /// modes" — its narrow filters are CW's alone, and it has no panadapter.
    /// On the bench, 2026-12-18: "It's hard to dial in on a signal."
    static let rttyReceivePassbandHz = 150.0...3200.0
    var rttyReceivePassbandHz: ClosedRange<Double>? { Self.rttyReceivePassbandHz }

    var rttyDialRelation: RTTYDialRelation? {
        lock.withLock {
            lastMode == .fsk && lastSideband == .upper
                ? .markAboveDial(hz: Int(Self.rttyUpperTones.mark)) : nil
        }
    }

    var rttyUnreadyReason: String? {
        lock.withLock {
            switch lastMode {
            case .fskReverse: Self.rttyUpperSidebandReason
            case .fsk:
                switch lastSideband {
                case .upper: nil
                case .lower: Self.rttyUpperSidebandReason
                case nil: Self.rttySidebandUnknownReason
                }
            default: nil
            }
        }
    }

    // MARK: RX plumbing

    private func ingest(_ data: Data) {
        guard let text = String(data: data, encoding: .isoLatin1) else { return }
        lock.lock()
        rxBuffer += text
        var responses: [String] = []
        while let sep = rxBuffer.firstIndex(of: ";") {
            responses.append(String(rxBuffer[..<sep]) + ";")
            rxBuffer = String(rxBuffer[rxBuffer.index(after: sep)...])
        }
        // Guard against garbage floods with no terminator.
        if rxBuffer.count > 4096 { rxBuffer = "" }
        lock.unlock()

        for response in responses {
            handle(response: response)
        }
    }

    private func handle(response: String) {
        if let parsed = Self.parseIF(response) {
            // parseIF read the mode digit at [29], so it is there.
            let mode = QMXMode(rawValue: Array(response)[29])
            lock.lock()
            lastMode = mode
            let state = Self.withSideband(parsed, mode: mode, sideband: lastSideband)
            let changed = state != lastState
            lastState = state
            lock.unlock()
            if changed {
                onStateChange?(state)
            }
            return
        }
        if Self.isSWRTuneIF(response) {
            // SWR Tune is no mode to log, but it is not Digi mode either: the
            // RTTY relation goes now. The last loggable state is reported
            // again without its sideband, so the app reads the relation.
            lock.lock()
            lastMode = .swrTune
            var report: RadioState?
            if let last = lastState {
                let state = Self.withSideband(last, mode: .swrTune, sideband: lastSideband)
                if state != last {
                    lastState = state
                    report = state
                }
            }
            lock.unlock()
            if let report { onStateChange?(report) }
            return
        }
        if let sideband = Self.parseQ1(response) {
            // The sideband alone can move the mark without the IF changing,
            // so a change in it is a new state for the app to read.
            lock.lock()
            lastSideband = sideband
            var report: RadioState?
            if let last = lastState {
                let state = Self.withSideband(last, mode: lastMode, sideband: sideband)
                if state != last {
                    lastState = state
                    report = state
                }
            }
            lock.unlock()
            if let report { onStateChange?(report) }
            return
        }
        if let wpm = Self.parseKS(response) {
            lock.lock()
            let changed = wpm != lastWPM
            lastWPM = wpm
            lock.unlock()
            if changed {
                onKeyerSpeedChange?(wpm)
            }
        }
    }
}

/// QMX mode digits (MD command). Raw values are the CAT protocol digits — note
/// there is no 4: a QMX has no FM.
enum QMXMode: Character, Sendable {
    case lsb = "1"
    case usb = "2"
    case cw = "3"
    case am = "5"
    case fsk = "6"
    case cwReverse = "7"
    /// Not an operating mode: MD8 "activates SWR Tune mode", i.e. transmits.
    case swrTune = "8"
    case fskReverse = "9"

    /// ADIF-style mode string for logging, or nil where the digit names
    /// something that is not a mode a QSO can be made on.
    var rawMode: String? {
        switch self {
        case .lsb: "LSB"
        case .usb: "USB"
        case .cw, .cwReverse: "CW"
        case .am: "AM"
        case .fsk, .fskReverse: "RTTY"
        case .swrTune: nil
        }
    }

    var modeClass: ModeClass? {
        rawMode.map { ModeClass.classify(rawMode: $0) }
    }
}
