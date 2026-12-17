import Foundation

/// A radio reached through a TCI server — the Transceiver Control Interface
/// an SDR program offers other programs on a WebSocket. The server this was
/// written for is AetherSDR's, which is how a FlexRadio connected over
/// SmartLink is reached at all: the radio's own network API does not cross
/// SmartLink, the SDR program's TCI port does not care how the radio is
/// reached.
///
/// Sources (Article 12), both banked or cited in `docs/research/tci_sources.md`:
///   - *TCI Protocol 2.1*, Expert Electronics, September 2026
///     (github.com/ExpertSDR3/TCI at commit 6cbccdd7) — the command grammar.
///   - AetherSDR's own server, `src/core/TciProtocol.cpp` and `TciServer.cpp`
///     at commit 0bd3a8f373 (release 26.12.1) — where it differs from the
///     document, and `active_slice`, which is its own extension.
///
/// How it works:
///   - `start` writes the WebSocket upgrade request and nothing else. Nothing
///     is sent, asked or keyed until the server has switched protocols.
///   - The server then speaks first: its whole state, unasked, ending in
///     `ready;`, and every change after that as it happens. There is no
///     polling for frequency, mode or transmit.
///   - The one thing asked for is the CW speed. The document says a server
///     sends it "on connection and on every change"; AetherSDR at this commit
///     does neither but answers a read, so the driver reads once after
///     `ready;` and once a second after that — and still takes a push from a
///     server that sends one.
///   - The receiver followed is the one AetherSDR says has focus
///     (`active_slice:<trx>,<letter>;`), as the direct driver follows the
///     active slice; a server that never says is followed on receiver 0.
///     Always channel 0 — VFO A.
///   - CW goes to the server's own macro keyer (`cw_macros`). There is no key
///     line to assert over a WebSocket, so this is an `InternalKeyerDriver`
///     (Article 11).
///   - Phone messages recorded on the Mac go out over the same connection —
///     `AudioStreamTransmitCapable`. On a play, and not before: the audio
///     stream is started and the receiver keyed with `tci` as its audio
///     source. The server then *asks* for audio, one `TX_CHRONO` block header
///     at a time, and each is answered with one block of exactly the samples
///     it asked for, in the layout it stated. The server sets the pace; the
///     driver has no clock of its own on this path, only a watchdog.
///   - A program linked to the app that makes its own audio — WSJT-X playing
///     into the SDR program's audio device — is keyed with the same `trx`
///     command and no audio source (`ProgramTransmitCapable`): `trx:<n>,true;`
///     and `trx:<n>,false;`, the document's own examples. No stream is
///     started and a request for audio that arrives meanwhile is not
///     answered. Only on that program's request, never on connect.
///   - Receive audio for the built-in RTTY modem (`ReceiveAudioCapable`):
///     when the pane asks, and not before, `audio_samplerate:48000;` and
///     `audio_start:<followed>;` (TCI 2.1, 4.3) — the same stream a play
///     starts, so a play that ends while the pane shows unkeys and leaves it
///     running. Its `RX_AUDIO_STREAM` blocks (3.4) for the followed receiver
///     are delivered as mono; any other receiver's are dropped. The stream
///     follows the focus, except out from under a keyed play: then after it.
///     A receive stream keys nothing (Article 11, "RTTY").
///   - The mode word `RTTY`. Through AetherSDR (`device:AetherSDR;`) it is
///     the server's own `rtty`, which is the FlexRadio's RTTY mode: the
///     frequency reported is the mark, and `rttyDialRelation` says so —
///     taking the radio's mark and shift as its defaults, 2125 and 170 Hz,
///     which TCI cannot read. Through any other server it is the lower data
///     mode, `digl`, where the app's own tones put the mark 2125 Hz below
///     the dial; there the relation is stated only while the server has
///     reported no `digl_offset` or 0 (TCI 2.1 4.2 has the setting and does
///     not say how it moves the reported frequency), and such a server's own
///     `rtty` states none and tells the operator to type `RTTY`. AetherSDR
///     reports the slice's frequency whatever the offset, so `digl` picked
///     by hand there states the mark 2125 Hz below the dial at any offset.
///     `DIGI` (FT8, a linked program) is `digu`, with no relation.
final class TCIRadioDriver: InternalKeyerDriver, AudioStreamTransmitCapable, ProgramTransmitCapable,
                            ReceiveAudioCapable, RTTYTonesCapable, @unchecked Sendable {

    static let defaultPort: UInt16 = 50001
    /// The server is a program, and normally one on this Mac.
    static let defaultHost = "localhost"
    /// What a link that opens and then shows no frequency usually means
    /// here: the port is some other program's, the server is switched off,
    /// or the SDR program is up but has no radio of its own yet — in which
    /// case the frequency appears by itself once it does.
    static let notAnsweringHint = "This radio is reached through a TCI server: check that the server is turned on "
        + "in the SDR program (in AetherSDR, the TCI applet's Enabled button), that the port matches, and that "
        + "the SDR program itself is connected to a radio."

    /// No server has more receivers than this; a number beyond it is not a
    /// receiver, and is not given a place in the table.
    static let maxReceivers = 64

    /// Silence sent before the clip, so the first syllable is not lost while
    /// the radio comes up to transmit, and after it, so the last is not cut
    /// by the unkey — the server plays what it is sent a little behind.
    static let leadSeconds: TimeInterval = 0.12
    static let tailSeconds: TimeInterval = 0.10

    var onStateChange: (@Sendable (RadioState) -> Void)?
    var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
    var onTransmitAudioEvent: (@Sendable (_ play: Int, TransmitAudioEvent) -> Void)?
    var onProgramTransmitLost: (@Sendable (String) -> Void)?

    /// What the operator is told when the server answers a key held for a
    /// linked program with receive. AetherSDR refuses a key, among other
    /// reasons, when its DAX transmit stream is not permitted, when another
    /// client holds transmit, when transmit is inhibited, and when the radio
    /// has not confirmed transmit within 1.25 s (`TciServer.cpp` at
    /// 0bd3a8f373, `refuse`).
    static let programKeyLostReason = "The radio did not stay in transmit. In the SDR program, check that "
        + "transmit is allowed on this receiver, that its transmit audio stream is enabled (in AetherSDR, the "
        + "TX stream Selected in DAX Audio), and that nothing else is transmitting."

    /// How long a play waits for the server's first request for audio, and
    /// how long a play already streaming may go without another, before the
    /// radio is unkeyed and the play fails.
    var keyConfirmTimeout: TimeInterval = 2
    /// How long a new play waits for the server to confirm the unkey of the
    /// one before it, before it is keyed regardless.
    var unkeySettleTimeout: TimeInterval = 1

    // MARK: Injected in tests

    var makeHandshakeKey: () -> String = { TCIWebSocket.randomKey() }
    var makeMaskKey: () -> [UInt8] = { TCIWebSocket.randomMask() }
    var now: () -> Date = { Date() }
    /// How often the CW speed is read once the server is ready.
    var speedReadInterval: TimeInterval = 1
    /// How long after the app's own speed set a reported speed is ignored.
    /// AetherSDR applies a set on its next event-loop turn, so a read that
    /// crosses it comes back with the old number — which would otherwise put
    /// the app straight back on the speed it just left.
    var speedEchoGuard: TimeInterval = 1

    // MARK: State (all under `lock`)

    private enum Link: Equatable {
        /// Not started, stopped, refused, closed by the server, or failed.
        /// Nothing is written and nothing read is believed.
        case down
        /// The upgrade request is out; the reply is being collected.
        case upgrading(key: String)
        case up
    }

    private struct Receiver {
        var frequencyHz: Int?
        var rawMode: String?
        /// The server's own name for the mode, lower-cased — `digl`, `digu`
        /// and `rtty` are all `RTTY` in `rawMode`. Set with `rawMode`.
        var tciMode: String?
    }

    private let lock = NSLock()
    private var transport: (any SerialTransport)?
    private var link = Link.down
    private var handshake = Data()
    private var decoder = TCIWebSocket.Decoder()
    private var receivers: [Int: Receiver] = [:]
    /// One transmitter behind every receiver, so one flag: the last `trx`
    /// line, whichever receiver it named. A flag per receiver sticks on when
    /// the server reports transmit under one number and receive under
    /// another, which AetherSDR can (`TciServer.cpp` 2992–2995, 5784).
    private var transmitting = false
    /// The receiver the server last named in `active_slice`.
    private var focused: Int?
    /// The server's `modulations_list`, lower-cased. Empty until it arrives.
    private var offered: Set<String> = []
    private var lastPublished: RadioState?
    /// `digl_offset:<hz>;` as the server last reported it; nil until it does.
    private var diglOffsetHz: Int?
    /// Whether the server named itself AetherSDR (`device:AetherSDR;`, the
    /// first lines of its initial state). Decides what `rtty` and a
    /// `digl_offset` mean: both are read from that program's source.
    private var serverIsAetherSDR = false
    /// The relation and the reason as last published with the state, so
    /// what the app reads with a state report matches that report.
    private var publishedRelation: RTTYDialRelation?
    private var publishedUnreadyReason: String?
    private var lastWPM: Int?
    private var lastSpeedSet: Date?
    private var speedTimer: (any DispatchSourceTimer)?
    private let timerQueue = DispatchQueue(label: "org.b5n.QSOPartyLogger.tcispeed")

    /// A phone message on its way out.
    private struct Play {
        let id: Int
        /// The caller's number for this play, carried out with every event.
        let number: Int
        /// The receiver that was keyed — held for the whole play, so the one
        /// unkeyed is the one keyed wherever the focus goes meanwhile.
        let receiver: Int
        /// Lead silence, the clip, tail silence: mono, 48 kHz.
        let samples: [Float]
        var cursor = 0
        /// Audio blocks sent so far; also the next block's counter.
        var blocks: UInt32 = 0
        /// `blocks` when the watchdog last looked.
        var watchedBlocks: UInt32 = 0
        /// Whether the key request has gone out. False while the play waits
        /// for the server to confirm the unkey of the one before it.
        var keySent: Bool
    }

    private var play: Play?

    /// A key held for a linked program (`ProgramTransmitCapable`).
    private struct ProgramKey {
        /// Which key this is, so the end of one key's wait cannot act on the
        /// next.
        let id: Int
        /// The receiver that was keyed — the one unkeyed, wherever the focus
        /// goes meanwhile.
        let receiver: Int
        /// False while the key waits for the server to confirm the unkey
        /// before it, exactly as a play does.
        var keySent: Bool
    }

    private var programKey: ProgramKey?
    private var programKeySerial = 0
    /// When the driver last wrote an unkey the server has not yet confirmed.
    /// AetherSDR answers a client's own `trx:<n>,false;` with the same line
    /// once the radio is in receive (`TciServer.cpp` 3011–3034, 6063–6078),
    /// and until then answers a new key `trx:<n>,true;` without acting on it
    /// (3051–3061). A play asked for in that window is held, not keyed, so
    /// that confirmation is never read as the new play being refused.
    private var unkeyPendingSince: DispatchTime?
    private var playSerial = 0
    private var playTimer: (any DispatchSourceTimer)?
    /// The path's own log, most recent last, capped — see `transmitAudioTranscript`.
    private var transcript: [String] = []
    private static let transcriptCap = 120

    /// The receive audio the pane asked for. Nil when it has not, or has
    /// stopped it, or the stream ended on the server's side.
    private struct ReceiveStream {
        /// The receiver whose audio was asked for — the one followed, unless
        /// the focus moved while a keyed play held this one.
        var receiver: Int
        /// Whether `.started` has been said: on the first block delivered.
        var started = false
        /// Whether a block for another receiver has been noted in the
        /// transcript — once per stream, not once per block.
        var notedOtherReceiver = false
        /// Blocks for other receivers since the stream started or last
        /// moved, and whether one for `receiver` has come in that time.
        var otherReceiverBlocks = 0
        var heardFollowed = false
    }

    /// Blocks for other receivers, with none for the one followed, after
    /// which the stream is ended with words: about a second of 48 kHz audio
    /// in AetherSDR-sized blocks (2048 samples, 4.3's default), and the
    /// driver's own number.
    static let otherReceiverBlockLimit = 50

    private var receive: ReceiveStream?
    private var receiveAudioHandler: (@Sendable ([Float]) -> Void)?
    private var receiveAudioEventHandler: (@Sendable (ReceiveAudioEvent) -> Void)?

    /// Set and cleared on the main actor, read on the transport's read
    /// thread: both sides go through the lock. Never read while holding it.
    var onReceiveAudio: (@Sendable ([Float]) -> Void)? {
        get { lock.withLock { receiveAudioHandler } }
        set { lock.withLock { receiveAudioHandler = newValue } }
    }
    var onReceiveAudioEvent: (@Sendable (ReceiveAudioEvent) -> Void)? {
        get { lock.withLock { receiveAudioEventHandler } }
        set { lock.withLock { receiveAudioEventHandler = newValue } }
    }

    // MARK: Lifecycle

    func start(transport: any SerialTransport) {
        let key = makeHandshakeKey()
        lock.withLock {
            self.transport = transport
            link = .upgrading(key: key)
            handshake = Data()
            decoder = TCIWebSocket.Decoder()
        }
        transport.onReceive = { [weak self] data in
            self?.ingest(data)
        }
        let network = transport as? any NetworkTransport
        // The upgrade request, and only that (Article 11): no command, no
        // read, no stream until the server has answered and something asks.
        transport.write(TCIWebSocket.upgradeRequest(
            host: network?.hostName ?? Self.defaultHost,
            port: network?.port ?? Self.defaultPort,
            key: key
        ))
    }

    func stop() {
        // A message still going out, or a key held for a linked program,
        // comes down first — unkeyed while the link is still there to carry
        // it.
        stopTransmitAudio()
        setProgramTransmit(false)
        // The receive stream too, while the link can still carry its stop.
        stopReceiveAudio()
        closeLink()
        lock.withLock {
            transport = nil
            programKey = nil
            receive = nil
            handshake = Data()
            decoder = TCIWebSocket.Decoder()
            receivers = [:]
            transmitting = false
            unkeyPendingSince = nil
            focused = nil
            offered = []
            lastPublished = nil
            diglOffsetHz = nil
            serverIsAetherSDR = false
            publishedRelation = nil
            publishedUnreadyReason = nil
            lastWPM = nil
            lastSpeedSet = nil
        }
    }

    /// Takes the link down, saying so to the server if it was up. Safe to
    /// call in any state, any number of times.
    private func closeLink() {
        let open: (any SerialTransport)? = lock.withLock {
            speedTimer?.cancel()
            speedTimer = nil
            // Nothing read before is believed once the link is down.
            publishedRelation = nil
            publishedUnreadyReason = nil
            defer { link = .down }
            return link == .up ? transport : nil
        }
        open?.write(TCIWebSocket.frame(.close, payload: Data(), maskKey: makeMaskKey()))
    }

    // MARK: Sending

    /// The receiver commands are addressed to.
    var followedReceiver: Int { lock.withLock { focused ?? 0 } }

    /// One command, as one masked text frame. Dropped unless the server has
    /// switched protocols and the link is still up.
    func sendCommand(_ text: String) {
        send(.text, Data(text.utf8))
    }

    private func send(_ opcode: TCIWebSocket.Opcode, _ payload: Data) {
        let open: (any SerialTransport)? = lock.withLock { link == .up ? transport : nil }
        open?.write(TCIWebSocket.frame(opcode, payload: payload, maskKey: makeMaskKey()))
    }

    // MARK: RadioDriver commands

    func setFrequency(hz: Int) {
        sendCommand(TCIProtocol.vfo(trx: followedReceiver, hz: hz))
    }

    func setMode(rawMode: String) {
        let (trx, frequency, offered, ownRTTY): (Int, Int, Set<String>, Bool) = lock.withLock {
            let trx = focused ?? 0
            return (trx, receivers[trx]?.frequencyHz ?? 14_000_000, self.offered, serverIsAetherSDR)
        }
        guard let name = TCIProtocol.tciName(forAppMode: rawMode, frequencyHz: frequency, offered: offered,
                                             serversOwnRTTY: ownRTTY) else {
            return
        }
        sendCommand(TCIProtocol.modulation(trx: trx, name: name))
    }

    /// Both speeds, at once. The document keeps the macro speed and the
    /// paddle keyer's speed as two settings; AetherSDR maps both to the
    /// radio's one.
    func setKeyerSpeed(wpm: Int) {
        let clamped = min(50, max(8, wpm))
        let time = now()
        lock.withLock {
            lastWPM = clamped
            lastSpeedSet = time
        }
        sendCommand(TCIProtocol.macroSpeed(clamped))
        sendCommand(TCIProtocol.keyerSpeed(clamped))
    }

    func sendInternalKeyerText(_ text: String) {
        guard let command = TCIProtocol.cwMacro(trx: followedReceiver, text: text) else { return }
        sendCommand(command)
    }

    func stopInternalKeyer() {
        sendCommand(TCIProtocol.cwStop)
    }

    /// Asks the server its macro speed. The timer calls this; the answer
    /// arrives like any other command.
    func readSpeedNow() {
        sendCommand(TCIProtocol.readMacroSpeed)
    }

    /// What the once-a-second timer does: the speed, and whichever of the
    /// followed receiver's frequency and mode the server has not said yet.
    func timedRead() {
        readSpeedNow()
        askForMissingState()
    }

    /// A server started before its radio is connected sends an initial state
    /// with no receiver in it, and afterwards announces only what changes —
    /// AetherSDR broadcasts a frequency or a mode when it moves
    /// (`TciServer.cpp` 3573–3587, 3665–3668), so a receiver can turn up with
    /// one and not the other and never be published. Both have a read form
    /// (TCI 2.1, 4.2), and a read keys nothing.
    private func askForMissingState() {
        let (trx, needsFrequency, needsMode): (Int, Bool, Bool) = lock.withLock {
            let trx = focused ?? 0
            let receiver = receivers[trx]
            return (trx, receiver?.frequencyHz == nil, receiver?.rawMode == nil)
        }
        if needsFrequency { sendCommand(TCIProtocol.readVFO(trx: trx)) }
        if needsMode { sendCommand(TCIProtocol.readModulation(trx: trx)) }
    }

    // MARK: Receiving

    private func ingest(_ data: Data) {
        lock.lock()
        var frames = data
        switch link {
        case .down:
            lock.unlock()
            return
        case .upgrading(let key):
            handshake.append(data)
            switch TCIWebSocket.parseUpgradeResponse(handshake, key: key) {
            case nil:
                lock.unlock()
                return
            case .rejected:
                // Not a TCI server, or not our connection. Say nothing more:
                // the controller's validation reports a radio that connects
                // and never answers, with this radio's own hint.
                link = .down
                handshake = Data()
                lock.unlock()
                return
            case .accepted(let remainder):
                link = .up
                handshake = Data()
                // A TCI server speaks first, so its state can share a read
                // with the 101.
                frames = remainder
            }
        case .up:
            break
        }
        let messages = decoder.feed(frames)
        var broken: (play: Play, transport: any SerialTransport)?
        var brokenKey: (key: ProgramKey, transport: any SerialTransport)?
        var brokenReceive = false
        if decoder.failed {
            // A frame that cannot be valid: nothing after it can be trusted
            // to start where a frame starts.
            link = .down
            speedTimer?.cancel()
            speedTimer = nil
            publishedRelation = nil
            publishedUnreadyReason = nil
            if let ended = takePlayLocked(), let transport {
                broken = (ended, transport)
            }
            if let held = programKey, let transport {
                brokenKey = (held, transport)
            }
            programKey = nil
            unkeyPendingSince = nil
            brokenReceive = receive != nil
            receive = nil
        }
        lock.unlock()

        for message in messages {
            handle(message)
        }
        if brokenReceive {
            receiveEnded("The connection to the TCI server was lost.")
        }
        if let brokenKey {
            // The same last word for a key held for a linked program.
            if brokenKey.key.keySent {
                sendVoice(TCIProtocol.programKey(trx: brokenKey.key.receiver, on: false), via: brokenKey.transport)
            }
            note("key for a linked program lost: the connection to the TCI server was lost")
            onProgramTransmitLost?("The connection to the TCI server was lost.")
        }
        if let broken {
            // What the server sends can no longer be read, but what we send
            // is still well-formed: unkey on the way out rather than leave
            // the radio transmitting silence.
            if broken.play.keySent {
                sendVoice(TCIProtocol.key(trx: broken.play.receiver, on: false), via: broken.transport)
                sendVoice(TCIProtocol.audioStop(trx: broken.play.receiver), via: broken.transport)
            }
            fail("The connection to the TCI server was lost.", play: broken.play.number)
        }
    }

    private func handle(_ message: TCIWebSocket.Message) {
        switch message {
        case .text(let text):
            for command in TCIProtocol.parse(text) {
                handle(command)
            }
        case .ping(let payload):
            // RFC 6455 §5.5.3: a pong carries the ping's own payload. The
            // server pings a client that has been quiet and drops one that
            // does not answer.
            send(.pong, payload)
        case .close:
            let (ended, held, listening): (Play?, ProgramKey?, Bool) = lock.withLock {
                defer { programKey = nil; receive = nil }
                return (takePlayLocked(), programKey, receive != nil)
            }
            closeLink()
            if let ended { fail("The TCI server closed the connection.", play: ended.number) }
            if listening { receiveEnded("The TCI server closed the connection.") }
            if held != nil {
                note("key for a linked program lost: the TCI server closed the connection")
                onProgramTransmitLost?("The TCI server closed the connection.")
            }
        case .binary(let data):
            handleBinary(data)
        case .pong:
            break
        }
    }

    private func handle(_ command: TCIProtocol.Command) {
        let args = command.args
        switch command.name {
        case "vfo":
            // Receiver, channel, Hz. Channel 1 is VFO B, which the app does
            // not follow.
            guard args.count >= 3, let trx = receiverNumber(args[0]), Int(args[1]) == 0,
                  let hz = Int(args[2]), hz > 0 else { return }
            update { $0[trx, default: Receiver()].frequencyHz = hz }
        case "modulation":
            guard args.count >= 2, let trx = receiverNumber(args[0]) else { return }
            update {
                $0[trx, default: Receiver()].rawMode = TCIProtocol.appRawMode(tciName: args[1])
                $0[trx, default: Receiver()].tciMode = args[1].lowercased()
            }
        case "device":
            // `device:AetherSDR;` — the program's own name for itself.
            guard let name = args.first else { return }
            lock.lock()
            serverIsAetherSDR = name.lowercased() == "aethersdr"
            let state = publishableStateLocked()
            lock.unlock()
            if let state { onStateChange?(state) }
        case "digl_offset":
            // 4.2: `DIGL_OFFSET:arg1;`, Hz — one setting for the server.
            guard args.count == 1, let hz = Int(args[0]) else { return }
            lock.lock()
            diglOffsetHz = hz
            let state = publishableStateLocked()
            lock.unlock()
            if let state { onStateChange?(state) }
        case "trx":
            guard args.count >= 2, let trx = receiverNumber(args[0]) else { return }
            let on = TCIProtocol.bool(args[1])
            lock.lock()
            transmitting = on
            let state = publishableStateLocked()
            lock.unlock()
            if let state { onStateChange?(state) }
            if !on { sawReceive(on: trx) }
        case "active_slice":
            guard let first = args.first, let trx = receiverNumber(first) else { return }
            lock.lock()
            focused = trx
            let state = publishableStateLocked()
            lock.unlock()
            if let state { onStateChange?(state) }
            receiveFollowsFocus()
        case "modulations_list":
            lock.withLock { offered = Set(args.map { $0.lowercased() }) }
        case "ready":
            // The initial state is complete. Now, and not before, ask what
            // this server does not volunteer: the speed, and once, the
            // lower data mode's offset (4.2), which decides whether the
            // mark can be stated. Reads key nothing.
            readSpeedNow()
            sendCommand(TCIProtocol.readDIGLOffset)
            startSpeedTimer()
        case "cw_macros_speed", "cw_keyer_speed":
            guard args.count == 1, let wpm = Int(args[0]), (1...60).contains(wpm) else { return }
            reportSpeed(wpm)
        default:
            break
        }
    }

    private func receiverNumber(_ text: String) -> Int? {
        guard let number = Int(text), (0..<Self.maxReceivers).contains(number) else { return nil }
        return number
    }

    /// Changes the receiver table and publishes if the app-facing state moved.
    private func update(_ mutate: (inout [Int: Receiver]) -> Void) {
        lock.lock()
        mutate(&receivers)
        let state = publishableStateLocked()
        lock.unlock()
        if let state { onStateChange?(state) }
    }

    /// The followed receiver as the app sees it; nil until it has both a
    /// frequency and a mode, and nil when nothing changed. A change in the
    /// RTTY relation or its reason alone counts as a change, so the app
    /// reads them again. Caller holds the lock.
    private func publishableStateLocked() -> RadioState? {
        guard let followed = receivers[focused ?? 0], let frequency = followed.frequencyHz,
              let mode = followed.rawMode else {
            // A receiver nothing is known of yet states no relation — not
            // the one the focus left.
            publishedRelation = nil
            publishedUnreadyReason = nil
            return nil
        }
        let state = RadioState(
            frequencyHz: frequency,
            rawMode: mode,
            isTransmitting: transmitting,
            dataSideband: followed.tciMode.flatMap(TCIProtocol.dataSideband(tciName:))
        )
        let (relation, reason) = Self.rtty(tciMode: followed.tciMode, diglOffsetHz: diglOffsetHz,
                                           aetherSDR: serverIsAetherSDR)
        guard state != lastPublished || relation != publishedRelation || reason != publishedUnreadyReason
        else { return nil }
        lastPublished = state
        publishedRelation = relation
        publishedUnreadyReason = reason
        return state
    }

    // MARK: RTTY tones (RTTYTonesCapable)

    /// In the lower data mode the app's tones put the mark 2125 Hz below the
    /// dial (design 2026-12-09, "The mark frequency"); in AetherSDR's `rtty`
    /// the frequency reported is the mark. Stated only for the followed
    /// receiver, as last published with the state.
    var rttyDialRelation: RTTYDialRelation? { lock.withLock { publishedRelation } }

    /// Always the app's own lower-sideband tones, 2125 / 2295 Hz: nothing on
    /// this path sets others.
    var rttyTones: RTTYTones { .lowerSideband }

    var rttyUnreadyReason: String? { lock.withLock { publishedUnreadyReason } }

    static let serversRTTYModeReason = "Over TCI this app's RTTY uses the lower data mode. Type RTTY in the "
        + "call field to select it."

    static func diglOffsetReason(hz: Int) -> String {
        "The TCI server reports a DIGL offset of \(hz) Hz. The TCI document does not say how that offset moves "
            + "the frequency it reports, so this app places the RTTY mark only with the offset at 0 — set it to 0 "
            + "in the SDR program."
    }

    private static let markBelowDialHz = Int(RTTYTones.lowerSideband.mark)

    /// The relation, or why there is none although the receiver is in an
    /// RTTY mode. What AetherSDR does is read from its source
    /// (`docs/research/tci_sources.md`, "The server's own RTTY mode"):
    ///   - AetherSDR's `rtty` is the FlexRadio's RTTY mode, and the `vfo` it
    ///     reports is the slice's frequency — there, the mark. The audio is
    ///     the radio's lower-sideband pair at its `rtty_mark` and
    ///     `rtty_shift`, which TCI has no command to read: taken as the
    ///     radio's defaults, 2125 and 170 Hz (`verified: partial`).
    ///   - `digl`: the mark 2125 Hz below the dial. AetherSDR reports the
    ///     slice's frequency with no offset applied, so its `digl_offset`
    ///     (the FlexRadio's, 2210 Hz by default) changes nothing. For any
    ///     other server TCI 2.1 4.2 gives the setting ("Adjust the frequency
    ///     offset for DIGL mode", 0–4 kHz) and does not say whether it moves
    ///     the `VFO` reported, so the relation is stated only with no offset
    ///     reported, or 0.
    ///   - another server's own `rtty`: no source says where the mark is.
    ///   - `digu` (FT8's) and every other mode: nothing.
    private static func rtty(tciMode: String?, diglOffsetHz: Int?,
                             aetherSDR: Bool) -> (RTTYDialRelation?, String?) {
        switch tciMode {
        case "digl":
            if !aetherSDR, let offset = diglOffsetHz, offset != 0 { return (nil, diglOffsetReason(hz: offset)) }
            return (.markBelowDial(hz: markBelowDialHz), nil)
        case "rtty":
            return aetherSDR ? (.markIsDial(audio: .lower), nil) : (nil, serversRTTYModeReason)
        default:
            return (nil, nil)
        }
    }

    // MARK: Speed sync

    private func reportSpeed(_ wpm: Int) {
        let time = now()
        let changed: Bool = lock.withLock {
            if let set = lastSpeedSet {
                let elapsed = time.timeIntervalSince(set)
                // A clock that stepped backwards is not "inside the guard".
                if elapsed >= 0, elapsed < speedEchoGuard { return false }
            }
            guard wpm != lastWPM else { return false }
            lastWPM = wpm
            return true
        }
        if changed { onKeyerSpeedChange?(wpm) }
    }

    private func startSpeedTimer() {
        lock.lock()
        defer { lock.unlock() }
        // Created only while the link is up, and resumed where it is stored,
        // so a stop that lands in between leaves no timer running.
        guard link == .up else { return }
        speedTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: timerQueue)
        timer.schedule(deadline: .now() + speedReadInterval, repeating: speedReadInterval)
        timer.setEventHandler { [weak self] in
            self?.timedRead()
        }
        speedTimer = timer
        timer.resume()
    }

    // MARK: A key for a linked program (ProgramTransmitCapable)

    /// Key the receiver that has focus, or unkey the one that was keyed.
    /// Nothing but the `trx` line goes out: no audio stream is started, and
    /// the program's audio reaches the radio by its own road. A key asked
    /// for while the server has yet to confirm an unkey is held until it
    /// does, as a play is — AetherSDR answers a key made in that window and
    /// does not act on it.
    func setProgramTransmit(_ on: Bool) {
        guard on else { return releaseProgramKey() }
        enum Outcome {
            case down
            case held
            case key(Int)
            case wait(Int)
        }
        let outcome: Outcome = lock.withLock {
            guard link == .up else { return .down }
            guard programKey == nil else { return .held }
            programKeySerial += 1
            let new = ProgramKey(id: programKeySerial, receiver: focused ?? 0, keySent: !unkeyIsPendingLocked())
            programKey = new
            return new.keySent ? .key(new.receiver) : .wait(new.id)
        }
        switch outcome {
        case .down:
            note("key for a linked program not sent: not connected to the TCI server")
            onProgramTransmitLost?("Not connected to the TCI server.")
        case .held:
            break
        case .key(let receiver):
            sendVoice(TCIProtocol.programKey(trx: receiver, on: true))
        case .wait(let id):
            note("key for a linked program: waiting for the server to confirm receive")
            timerQueue.asyncAfter(deadline: .now() + unkeySettleTimeout) { [weak self] in
                self?.programKeyWaitEnded(id: id)
            }
        }
    }

    /// The unkey before this key was never confirmed. Key anyway rather than
    /// hold the program's transmission for good.
    private func programKeyWaitEnded(id: Int) {
        let receiver: Int? = lock.withLock {
            guard var waiting = programKey, waiting.id == id, !waiting.keySent else { return nil }
            unkeyPendingSince = nil
            waiting.keySent = true
            programKey = waiting
            return waiting.receiver
        }
        guard let receiver else { return }
        note("no confirmation of receive from the server; keying")
        sendVoice(TCIProtocol.programKey(trx: receiver, on: true))
    }

    /// Unkeys the receiver that was keyed, and remembers that the server has
    /// yet to confirm it. A key still waiting to go out has keyed nothing.
    private func releaseProgramKey() {
        let held: ProgramKey? = lock.withLock {
            defer { programKey = nil }
            guard let held = programKey, held.keySent else { return nil }
            unkeyPendingSince = .now()
            return held
        }
        guard let held else { return }
        sendVoice(TCIProtocol.programKey(trx: held.receiver, on: false))
    }

    // MARK: Receive audio (ReceiveAudioCapable)

    /// TCI 2.1, 4.3: `AUDIO_SAMPLERATE` takes 8, 12, 24 or 48 kHz and
    /// "applies to the receiver and the transmitter audio streams of this
    /// client"; the driver always asks for 48 kHz, as a play does.
    var receiveSampleRate: Double { 48_000 }

    /// Asks for the followed receiver's audio: `audio_samplerate:48000;`,
    /// `audio_start:<n>;` (4.3 — unidirectional commands, "parameters unique
    /// to each client", 3.3). Nothing keys. A second start while the stream
    /// is wanted writes nothing; on a link that is down, the operator is
    /// told.
    func startReceiveAudio() {
        enum Outcome {
            case down
            case already
            case start(Int)
        }
        let outcome: Outcome = lock.withLock {
            guard link == .up else { return .down }
            guard receive == nil else { return .already }
            let receiver = focused ?? 0
            receive = ReceiveStream(receiver: receiver)
            return .start(receiver)
        }
        switch outcome {
        case .down:
            receiveEnded("Not connected to the TCI server.")
        case .already:
            break
        case .start(let receiver):
            note("receive audio asked for on receiver \(receiver)")
            sendVoice(TCIProtocol.audioRate48k)
            sendVoice(TCIProtocol.audioStart(trx: receiver))
        }
    }

    /// Stops the stream and says `.stopped`. A keyed play on the same
    /// receiver keeps the stream until it ends — its own unkey stops it
    /// then. Nothing when the stream was not wanted.
    func stopReceiveAudio() {
        let stopped: (receiver: Int, held: Bool)? = lock.withLock {
            guard let stream = receive else { return nil }
            receive = nil
            return (stream.receiver, keyedPlayHoldsLocked(stream.receiver))
        }
        guard let stopped else { return }
        if stopped.held {
            note("receive audio no longer wanted; the stream stops when the message on receiver "
                 + "\(stopped.receiver) ends")
        } else {
            sendVoice(TCIProtocol.audioStop(trx: stopped.receiver))
        }
        onReceiveAudioEvent?(.stopped)
    }

    /// Whether a play that has keyed is holding this receiver. Caller holds
    /// the lock.
    private func keyedPlayHoldsLocked(_ receiver: Int) -> Bool {
        guard let play else { return false }
        return play.keySent && play.receiver == receiver
    }

    /// Moves the stream to the followed receiver if the focus has gone
    /// elsewhere — but not out from under a keyed play on the receiver it
    /// is on; the play's unkey calls this again.
    private func receiveFollowsFocus() {
        let move: (from: Int, to: Int)? = lock.withLock {
            guard link == .up, var stream = receive else { return nil }
            let target = focused ?? 0
            guard stream.receiver != target, !keyedPlayHoldsLocked(stream.receiver) else { return nil }
            let from = stream.receiver
            stream.receiver = target
            stream.notedOtherReceiver = false
            stream.otherReceiverBlocks = 0
            stream.heardFollowed = false
            receive = stream
            return (from, target)
        }
        guard let move else { return }
        note("receive audio follows the focus from receiver \(move.from) to \(move.to)")
        sendVoice(TCIProtocol.audioStop(trx: move.from))
        sendVoice(TCIProtocol.audioStart(trx: move.to))
    }

    /// An `RX_AUDIO_STREAM` block (3.4). Delivered as mono when the pane
    /// wants audio and the block is the followed receiver's; the first one
    /// delivered says `.started`. One the app cannot read ends the stream
    /// with words, once. Blocks for another receiver are dropped; if
    /// `otherReceiverBlockLimit` of them come and none for the receiver
    /// followed, the stream is ended with words too, once.
    ///
    /// The block is read before the lock is taken — the decode is the
    /// costly part, and pure; only the bookkeeping is done under it.
    private func receiveBlock(_ data: Data, header: TCIAudioFrame.Header) {
        enum Outcome {
            case drop
            case otherReceiver(following: Int)
            case onlyOtherReceiver(following: Int, stop: Int?)
            case deliver([Float], first: Bool)
            case unusable(stop: Int?)
        }
        let decoded = TCIAudioFrame.rxMono(data, header: header)
        let outcome: Outcome = lock.withLock {
            guard var stream = receive else { return .drop }
            guard header.receiver == UInt32(stream.receiver) else {
                stream.otherReceiverBlocks += 1
                if !stream.heardFollowed, stream.otherReceiverBlocks >= Self.otherReceiverBlockLimit {
                    receive = nil
                    return .onlyOtherReceiver(following: stream.receiver,
                                              stop: keyedPlayHoldsLocked(stream.receiver) ? nil : stream.receiver)
                }
                let first = !stream.notedOtherReceiver
                stream.notedOtherReceiver = true
                receive = stream
                return first ? .otherReceiver(following: stream.receiver) : .drop
            }
            guard let mono = decoded else {
                receive = nil
                return .unusable(stop: keyedPlayHoldsLocked(stream.receiver) ? nil : stream.receiver)
            }
            let first = !stream.started
            stream.started = true
            stream.heardFollowed = true
            receive = stream
            return .deliver(mono, first: first)
        }
        switch outcome {
        case .drop:
            break
        case .onlyOtherReceiver(let following, let stop):
            if let stop { sendVoice(TCIProtocol.audioStop(trx: stop)) }
            receiveEnded("The TCI server is sending receive audio for receiver \(header.receiver), not receiver "
                         + "\(following) which this app follows.")
        case .otherReceiver(let following):
            note("← receive audio for receiver \(header.receiver) while following \(following): dropped")
        case .deliver(let mono, let first):
            if first {
                note("← first receive audio: \(header.length) samples, \(header.channels) channels")
                onReceiveAudioEvent?(.started)
            }
            onReceiveAudio?(mono)
        case .unusable(let stop):
            if let stop { sendVoice(TCIProtocol.audioStop(trx: stop)) }
            receiveEnded(Self.unreadableReceiveAudio(header))
        }
    }

    /// What the operator is told when receive audio arrives in a layout the
    /// decoder cannot take.
    static func unreadableReceiveAudio(_ header: TCIAudioFrame.Header) -> String {
        // 3.4, `enum SampleType`.
        let format: String
        switch header.format {
        case 0: format = "int16"
        case 1: format = "int24"
        case 2: format = "int32"
        case TCIAudioFrame.float32: format = "float32"
        default: format = "sample format \(header.format)"
        }
        let channels = header.channels == 1 ? "1 channel" : "\(header.channels) channels"
        return "The TCI server sent receive audio in a form this app cannot read: \(header.sampleRate) Hz, "
            + "\(format), \(channels), \(header.length) samples. The app reads 48000 Hz float32."
    }

    /// The stream is over on the server's side, or could not start: say why.
    private func receiveEnded(_ reason: String) {
        note("receive audio failed: \(reason)")
        onReceiveAudioEvent?(.failed(reason))
    }

    // MARK: Transmit audio (AudioStreamTransmitCapable)

    var transmitSampleRate: Double { 48_000 }

    var transmitAudioTranscript: [String] { lock.withLock { transcript } }

    /// Start the audio stream, key the receiver that has focus with this
    /// connection as its audio source, and wait to be asked for audio.
    /// Nothing is streamed until the server asks. A second call while one is
    /// in flight replaces it.
    func transmitAudio(_ audio: VoiceAudio, play number: Int) {
        stopTransmitAudio()
        note(String(format: "play requested: %.2f s of audio at %.0f Hz", audio.duration, audio.sampleRate))

        let rate = transmitSampleRate
        let samples = VoiceAudio.silence(seconds: Self.leadSeconds, sampleRate: rate).samples
            + audio.samples
            + VoiceAudio.silence(seconds: Self.tailSeconds, sampleRate: rate).samples
        let started: Play? = lock.withLock {
            guard link == .up else { return nil }
            playSerial += 1
            let new = Play(id: playSerial, number: number, receiver: focused ?? 0, samples: samples,
                           keySent: !unkeyIsPendingLocked())
            play = new
            return new
        }
        guard let started else {
            fail("Not connected to the TCI server.", play: number)
            return
        }
        if started.keySent {
            sendKey(for: started)
        } else {
            // The message before this one was unkeyed a moment ago and the
            // server has not yet said the radio is in receive. Keyed when it
            // does, or when the wait runs out.
            note("waiting for the server to confirm receive before keying")
            armPlayTimer(for: started.id, interval: unkeySettleTimeout)
        }
    }

    /// The three commands that start a play, and the timer that watches it.
    private func sendKey(for play: Play) {
        sendVoice(TCIProtocol.audioRate48k)
        sendVoice(TCIProtocol.audioStart(trx: play.receiver))
        sendVoice(TCIProtocol.key(trx: play.receiver, on: true))
        armPlayTimer(for: play.id, interval: keyConfirmTimeout)
    }

    func stopTransmitAudio() {
        guard let ended = lock.withLock({ takePlayLocked() }) else { return }
        // A play still waiting to key has keyed nothing.
        if ended.keySent { unkey(ended.receiver) }
        note("stopped by the operator")
        onTransmitAudioEvent?(ended.number, .stopped)
    }

    /// Whether an unkey the driver wrote is still unconfirmed and recent
    /// enough to wait for. Caller holds the lock.
    private func unkeyIsPendingLocked() -> Bool {
        guard let since = unkeyPendingSince else { return false }
        if DispatchTime.now() < since + unkeySettleTimeout { return true }
        unkeyPendingSince = nil
        return false
    }

    /// Ends whatever play is in flight and its timer. Whoever takes the play
    /// reports its one terminal event. Caller holds the lock.
    private func takePlayLocked() -> Play? {
        playTimer?.cancel()
        playTimer = nil
        defer { play = nil }
        return play
    }

    /// A binary frame from the server: receive audio, or a request for
    /// transmit audio. Receive audio is delivered only while the pane wants
    /// it (`audio_start` for a play brings it too, and then it is dropped);
    /// a request is answered only while a play is in flight.
    private func handleBinary(_ data: Data) {
        guard let header = TCIAudioFrame.parseHeader(data) else { return }
        if header.type == TCIAudioFrame.StreamType.rxAudio.rawValue {
            receiveBlock(data, header: header)
            return
        }
        guard header.type == TCIAudioFrame.StreamType.txChrono.rawValue else { return }
        lock.lock()
        // Whichever receiver number the request carries: the server routes
        // the key itself, there is one transmitter, and this is the only
        // play. The answer carries the request's own number back.
        // A play whose key has not gone out is not what this request is for:
        // it is the stream of the play before it, still winding down.
        guard var current = play, current.keySent else {
            lock.unlock()
            return
        }
        guard TCIAudioFrame.canAnswer(header) else {
            _ = takePlayLocked()
            lock.unlock()
            note("← audio request: \(header.sampleRate) Hz, format \(header.format), "
                 + "\(header.length) samples, \(header.channels) channels")
            unkey(current.receiver)
            fail("The TCI server asked for audio this app does not send (\(header.sampleRate) Hz, "
                 + "format \(header.format), \(header.channels) channels).", play: current.number)
            return
        }
        let frames = Int(header.length / header.channels)
        let block = TCIAudioFrame.txAudio(
            answering: header,
            mono: current.samples[min(current.cursor, current.samples.count)...],
            count: current.blocks
        )
        current.cursor += frames
        current.blocks += 1
        let isFirst = current.blocks == 1
        let isLast = current.cursor >= current.samples.count
        if isLast {
            _ = takePlayLocked()
        } else {
            play = current
        }
        lock.unlock()

        send(.binary, block)
        if isFirst {
            note("← first audio request: \(header.sampleRate) Hz, float32, \(header.length) samples, "
                 + "\(header.channels) channels — streaming")
            onTransmitAudioEvent?(current.number, .started)
        }
        if isLast {
            unkey(current.receiver)
            note("sent \(current.blocks) audio blocks; unkeyed")
            onTransmitAudioEvent?(current.number, .finished)
        }
    }

    /// The server says a receiver is not transmitting. Three things that can
    /// mean, in the order they are tried:
    ///   - the confirmation of an unkey the driver itself wrote — never a
    ///     loss, and the cue to key a play that was waiting for it;
    ///   - for the receiver a keyed play holds, before any audio was asked
    ///     for: the server refusing the key;
    ///   - the same after audio has gone out: the radio dropped out of
    ///     transmit under the message.
    private func sawReceive(on trx: Int) {
        enum Outcome {
            case nothing
            case key(Play)
            case lost(Play)
            case programKey(Int)
            case programLost(Int)
        }
        let outcome: Outcome = lock.withLock {
            if unkeyIsPendingLocked() {
                // Whichever receiver it names: there is one transmitter, and
                // it is in receive.
                unkeyPendingSince = nil
                if var waiting = play, !waiting.keySent {
                    waiting.keySent = true
                    play = waiting
                    return .key(waiting)
                }
                if var waiting = programKey, !waiting.keySent {
                    waiting.keySent = true
                    programKey = waiting
                    return .programKey(waiting.receiver)
                }
                return .nothing
            }
            if let current = play, current.keySent, current.receiver == trx, let ended = takePlayLocked() {
                return .lost(ended)
            }
            // A key held for a linked program, and the server says receive:
            // refused, or the radio dropped out. Under any receiver's number
            // — there is one transmitter.
            if let held = programKey, held.keySent {
                programKey = nil
                unkeyPendingSince = .now()
                return .programLost(held.receiver)
            }
            return .nothing
        }
        switch outcome {
        case .nothing:
            break
        case .programKey(let receiver):
            note("← trx:\(trx),false; — receive confirmed")
            sendVoice(TCIProtocol.programKey(trx: receiver, on: true))
        case .programLost(let receiver):
            note("← trx:\(trx),false; while keyed for a linked program")
            // Withdraw the request, as for a play: a server that had not
            // acted on it yet must not key for a program that has been told
            // the key is gone.
            sendVoice(TCIProtocol.programKey(trx: receiver, on: false))
            onProgramTransmitLost?(Self.programKeyLostReason)
        case .key(let waiting):
            note("← trx:\(trx),false; — receive confirmed")
            sendKey(for: waiting)
        case .lost(let ended):
            note("← trx:\(trx),false;")
            // Withdraw the key request as well as stopping the stream: a
            // server that had not acted on it yet must not key for a play
            // that has been given up. A release by a client that does not
            // hold transmit changes nothing (`TciServer.cpp` 2984–2996).
            unkey(ended.receiver)
            fail(ended.blocks == 0
                 ? "The TCI server refused to key. In AetherSDR, check that the TX stream is Selected in DAX "
                    + "Audio and that nothing else is transmitting."
                 : "Transmit ended at the radio before the message finished.", play: ended.number)
        }
    }

    /// One timer for the life of a play. Its first firing with no audio
    /// asked for means the server never started the stream — which is also
    /// what a key request made while something else is transmitting looks
    /// like, since AetherSDR does not answer that at all. A later firing
    /// with no block sent since the one before means the server stopped
    /// asking. Either way the radio is unkeyed rather than left up.
    ///
    /// For a play that is waiting to key, the same timer at the shorter
    /// interval is the end of that wait.
    private func armPlayTimer(for id: Int, interval: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        guard play?.id == id else { return }
        playTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: timerQueue)
        timer.schedule(deadline: .now() + interval, repeating: interval)
        timer.setEventHandler { [weak self] in
            self?.playTimerFired(for: id)
        }
        playTimer = timer
        timer.resume()
    }

    private func playTimerFired(for id: Int) {
        enum Outcome {
            case nothing
            case key(Play)
            case ended(Play)
        }
        let outcome: Outcome = lock.withLock {
            guard var current = play, current.id == id else { return .nothing }
            if !current.keySent {
                // The unkey before this play was never confirmed. Key anyway
                // rather than hold the message for good.
                unkeyPendingSince = nil
                current.keySent = true
                play = current
                return .key(current)
            }
            if current.blocks != current.watchedBlocks {
                current.watchedBlocks = current.blocks
                play = current
                return .nothing
            }
            guard let ended = takePlayLocked() else { return .nothing }
            return .ended(ended)
        }
        switch outcome {
        case .nothing:
            break
        case .key(let waiting):
            note("no confirmation of receive from the server; keying")
            sendKey(for: waiting)
        case .ended(let ended):
            unkey(ended.receiver)
            fail(ended.blocks == 0
                 ? "The TCI server did not start the transmit audio stream."
                 : "The TCI server stopped asking for audio before the message finished.", play: ended.number)
        }
    }

    /// Unkeys and stops the audio stream, and remembers that the server has
    /// yet to confirm it. The stream is left running when the pane is
    /// listening to that receiver — and if the focus moved while the play
    /// held it, the pane's audio moves now.
    private func unkey(_ receiver: Int) {
        let listening: Bool = lock.withLock {
            unkeyPendingSince = .now()
            return receive?.receiver == receiver
        }
        sendVoice(TCIProtocol.key(trx: receiver, on: false))
        if listening {
            note("receive audio kept running on receiver \(receiver)")
        } else {
            sendVoice(TCIProtocol.audioStop(trx: receiver))
        }
        receiveFollowsFocus()
    }

    /// A command on the voice path: sent and noted. `transport` is given
    /// only where the link has just been taken down and one last word must
    /// still go out on it.
    private func sendVoice(_ text: String, via transport: (any SerialTransport)? = nil) {
        if let transport {
            transport.write(TCIWebSocket.frame(.text, payload: Data(text.utf8), maskKey: makeMaskKey()))
        } else {
            sendCommand(text)
        }
        note("→ \(text)")
    }

    /// The play numbered `play` is over and the radio is not keyed by it:
    /// say why.
    private func fail(_ reason: String, play: Int) {
        note("failed: \(reason)")
        onTransmitAudioEvent?(play, .failed(reason))
    }

    /// One line in the path's own log — timestamped, capped, readable from
    /// the Phone tab. Called with the lock *not* held.
    private func note(_ line: String) {
        let stamp = Self.transcriptClock.string(from: Date())
        lock.withLock {
            transcript.append("\(stamp)  \(line)")
            if transcript.count > Self.transcriptCap {
                transcript.removeFirst(transcript.count - Self.transcriptCap)
            }
        }
    }

    private static let transcriptClock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()
}
