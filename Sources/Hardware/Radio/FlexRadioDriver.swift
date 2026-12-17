import Foundation
import os

/// FlexRadio Signature (6000/8000 series) driver over the SmartSDR TCP API
/// (default port 4992). Unlike the K3's poll loop, Flex status is push-based:
/// subscribe once at start, then parse `S<handle>|…` status lines as they
/// arrive. CW is keyed through CWX, the radio's built-in macro keyer.
///
/// Wire format (SmartSDR TCP/IP API):
///   → `C<seq>|<command>`            command
///   ← `R<seq>|<code>|<message>`     response (0 = OK)
///   ← `S<handle>|<status text>`     subscribed status update
///   ← `V…` / `H…` / `M…`            version / handle / message on connect
///
/// Phone messages recorded on the Mac go to the radio over its own network
/// link — `AudioStreamTransmitCapable` — as DAX transmit audio: VITA-49
/// packets to UDP 4991, one every 128/24000 s, after the client has
/// registered its UDP port, claimed the DAX transmit source and created a
/// `dax_tx` stream; `transmit set dax=1` and `xmit 1` around the clip. Every
/// command is from the SmartSDR TCP/IP API wiki and the packet from FlexLib
/// 3.2.37, both banked — see `docs/research/voice_transports.md`, which also
/// names what a bench has not yet confirmed. Nothing network-side happens
/// until the first play or receive stream (Article 11: never key, or open, on
/// connect).
///
/// A linked program that brings its own audio — WSJT-X, playing into the
/// radio's DAX transmit channel through FlexRadio's own DAX program — is
/// keyed with `xmit 1` and unkeyed with `xmit 0` alone
/// (`ProgramTransmitCapable`): no stream, no socket, and the transmit audio
/// source left as the operator set it. The wiki's `xmit` page gives the
/// command and the interlock states that follow it; a refusal is the
/// command's own reply code, and a radio that leaves transmit under the key
/// says so in its interlock status.
///
/// Receive audio for the built-in RTTY modem comes over the same network
/// link — `ReceiveAudioCapable` — as a DAX receive stream: `stream create
/// type=dax_rx dax_channel=<n>` (SmartSDR TCP/IP API wiki, TCPIP-stream), on
/// the active slice's own DAX channel, or on the lowest channel nothing shows
/// in use, assigned to the slice with `slice set <n> dax=<ch>` and given back
/// when the stream stops — unless the transmit claim has named that channel
/// meanwhile, which makes it the transmit side's, left set as a transmit
/// claim's channel always has been. The packets arrive at the port registered with
/// `client udpport`, as FlexLib 3.2.37 parses them
/// (`docs/research/flexlib_dax_rx_excerpts.txt`), 24 ksps. A receive stream
/// keys nothing, and it opens only when the app asks (Article 11, "RTTY", as
/// amended 2026-12-09). The driver has one UDP socket per session, shared by
/// both directions, and so one `client udpport`: the wiki calls changing the
/// port once streaming has begun undefined.
///
/// The mode word `RTTY` is the radio's own `rtty` mode, "Special DIGU mode for
/// ASFK RTTY" (amended 2026-12-10, on the operator's instruction; FlexRadio
/// staff state the slice's indicated frequency in it is the mark —
/// `docs/research/flex_rtty_mode.md`). The app's own tones go to it over DAX
/// as before, and `rttyDialRelation` says the mark is the dial, with the
/// audio taken as lower sideband — **verified: partial**, the tone sense to be
/// confirmed on the air. Until then the mode word was the lower data mode,
/// `digl`, never `rtty`, because that sense was unconfirmed; `digl` picked by
/// hand still has the mark 2125 Hz below the dial. `DIGI` (FT8, FT4, PSK31, a
/// linked program) is `digu`.
final class FlexRadioDriver: InternalKeyerDriver, AudioStreamTransmitCapable, ProgramTransmitCapable,
                             ReceiveAudioCapable, RTTYTonesCapable, @unchecked Sendable {

    static let defaultPort: UInt16 = 4992
    /// The port the radio takes VITA-49 packets on (FlexLib: `VitaSocket(4991, …, IP, 4991)`).
    static let daxUDPPort: UInt16 = 4991
    /// Silence streamed before the clip, so the first syllable is not lost in
    /// the interlock's PTT_REQUESTED → TRANSMITTING transition, and after it,
    /// so the last is not cut by `xmit 0`.
    static let leadSeconds: TimeInterval = 0.12
    static let tailSeconds: TimeInterval = 0.10

    private let lock = NSLock()
    private var transport: (any SerialTransport)?
    private var rxBuffer = ""
    private var seq = 0
    private var slices: [Int: SliceState] = [:]
    private var transmitting = false
    private var lastPublished: RadioState?
    private var lastWPM: Int?
    private var pingTimer: (any DispatchSourceTimer)?
    private let timerQueue = DispatchQueue(label: "org.b5n.QSOPartyLogger.flexping")

    var onStateChange: (@Sendable (RadioState) -> Void)?
    var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
    var onTransmitAudioEvent: (@Sendable (_ play: Int, TransmitAudioEvent) -> Void)?
    var onProgramTransmitLost: (@Sendable (String) -> Void)?

    /// The key held for a linked program (under `lock`). `seq` is its
    /// `xmit 1`, so the radio's reply to that command can be told from any
    /// other; `confirmed` is set by the first `TRANSMITTING` after it.
    private struct ProgramKey {
        let seq: Int
        var confirmed = false
    }
    private var programKey: ProgramKey?

    // MARK: Transmit-audio state (all under `lock`)

    /// Our own client handle from the `H<handle>` prologue — the way to tell
    /// our `dax_tx` stream's status from another client's.
    private var clientHandle: UInt32?
    /// `transmit … dax=<0|1>`: whether DAX is the transmit audio source right
    /// now, so it can be put back after a message. Nil until reported.
    private var transmitDAXOn: Bool?
    /// The session's one UDP socket, both directions: opened by whichever of
    /// a play or a receive stream needs it first, registered once.
    private var udp: (any UDPReceiving)?
    /// `dax audio set … tx=1` has been sent this session.
    private var daxTXSourceClaimed = false
    /// The slice and DAX channel that claim named. While it stands, that
    /// channel is the transmit side's: receive never gives it back.
    private var daxTXClaimedSlice: (slice: Int, channel: Int)?
    /// Counts connections; `stop()` moves it on, so work begun under one
    /// session (a start still opening its socket) cannot land in the next.
    private var session = 0
    private var daxStreamID: UInt32?
    /// The radio's `tx=1` on our stream — the confirmation that packets we
    /// send are the ones it will modulate. Never key without it.
    private var daxStreamTX = false
    /// Whether `stream set <id> tx=1` has been sent for the current stream.
    /// The radio modulates only the dax_tx stream that has claimed transmit
    /// and drops packets from every other one — "PTT keys with silence" is
    /// what a stream that never claimed looks like.
    private var daxStreamTXClaimed = false
    private var pendingStreamCreateSeq: Int?
    /// The path's own log, most recent last, capped — see `transmitAudioTranscript`.
    private var transcript: [String] = []
    private static let transcriptCap = 120
    /// The clip waiting for the stream to be confirmed, or in flight.
    private var pendingClip: VoiceAudio?
    /// The caller's number for the latest play, carried out with every event
    /// about it.
    private var playNumber = 0
    private var streamer: FlexDAXStreamer?
    private var isStreaming = false
    private var restoreDAXOffAfterPlay = false
    /// The sequence numbers of the play's own `xmit 1` and `xmit 0`, so the
    /// radio's replies are noted, and a refused key-down ends the play.
    /// Each belongs to the play in progress: when a play stops, or the next
    /// one begins, they move to `earlierPlayReplies`, whose replies are only
    /// noted — a late refusal never ends a later play.
    private var playKeySeq: Int?
    private var playUnkeySeq: Int?
    private var earlierPlayReplies: [Int: String] = [:]
    /// The last verbatim status line noted per kind (`transmit`, `interlock`,
    /// `profile …`): each is noted once per change.
    private var lastVerbatim: [String: String] = [:]
    /// A slice's wanted keys (see `verbatimKind`) as last noted, per slice:
    /// only those keys are compared and noted, so a frequency change beside
    /// them does not note the line again.
    private var lastSliceNoted: [String: [String: String]] = [:]
    private var packetSequence = 0
    private var confirmTimer: (any DispatchSourceTimer)?
    /// Injected in tests; the app opens a real socket to the transport's host.
    var makeUDPSocket: (String, UInt16) throws -> any UDPReceiving = { try UDPReceiver(host: $0, port: $1) }

    // MARK: Receive-audio state (all under `lock`)

    private enum ReceiveStream {
        case idle
        /// `startReceiveAudio` is choosing a channel and sending the create.
        case opening
        /// The create is sent; its reply, or the status line naming our
        /// stream, gives the id.
        case creating(seq: Int, channel: Int)
        case running(id: UInt32, channel: Int)
    }
    private var receive: ReceiveStream = .idle
    /// A slice whose `dax=` this driver set, to be given back as 0.
    private var receiveAssignedSlice: Int?
    /// Creates stopped before the radio answered: the stream each makes is
    /// removed as soon as it is named.
    private var abandonedReceiveCreates: [(seq: Int, channel: Int)] = []
    /// Every `dax_rx` stream the radio reports, any client's: id → channel.
    private var daxRXStreams: [UInt32: Int] = [:]
    private var receivePackets = 0
    private var receiveSamples = 0
    private var receiveDropped = 0
    private var receiveStatsTimer: (any DispatchSourceTimer)?

    private var receiveAudioHandler: (@Sendable ([Float]) -> Void)?
    private var receiveAudioEventHandler: (@Sendable (ReceiveAudioEvent) -> Void)?

    /// Set and cleared on the main actor, read on the socket's read thread:
    /// both sides go through the lock. Never read while holding it.
    var onReceiveAudio: (@Sendable ([Float]) -> Void)? {
        get { lock.withLock { receiveAudioHandler } }
        set { lock.withLock { receiveAudioHandler = newValue } }
    }
    var onReceiveAudioEvent: (@Sendable (ReceiveAudioEvent) -> Void)? {
        get { lock.withLock { receiveAudioEventHandler } }
        set { lock.withLock { receiveAudioEventHandler = newValue } }
    }

    /// The receive path's diagnostics, at notice level so they outlast the
    /// half hour info lines last: `log show --predicate 'category == "rtty"'`.
    private static let rttyLog = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "rtty")
    /// Every transcript line, so a trial is read with `log show … category
    /// == "voice"`. The lines are commands, replies, stream ids, the client
    /// handle and local addresses — nothing secret — so they are public.
    private static let voiceLog = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "voice")
    /// How long the first play waits for the radio to confirm the stream and
    /// mark it the transmit source before refusing.
    var streamConfirmTimeout: TimeInterval = 2

    private struct SliceState {
        var frequencyHz: Int?
        var rawMode: String?
        var dataSideband: DataSideband?
        /// The radio's own RTTY mode, where the slice shows the mark.
        var isRTTYMode = false
        var rttyMarkHz: Int?
        var rttyShiftHz: Int?
        var active: Bool?
        var tx: Bool?
        var daxChannel: Int?
        /// The last mode the radio is known to be in — from its status line
        /// or an accepted mode command — and the sequence number that made it
        /// so; a refusal puts this back however many commands are out.
        var confirmed: ModeFacts?
        var confirmedSeq = 0
        /// Mode commands sent and not yet answered, by sequence number. While
        /// any is out no RTTY relation is stated: a key pressed in that round
        /// trip would reach the radio before its answer.
        var pending: [Int: ModeFacts] = [:]
        /// The radio refused the RTTY mode with this code; cleared by its next
        /// status line carrying a mode, or the next mode command.
        var refusedRTTYCode: UInt32?

        mutating func show(_ facts: ModeFacts?) {
            rawMode = facts?.rawMode
            dataSideband = facts?.dataSideband
            isRTTYMode = facts?.isRTTYMode ?? false
        }

        /// What the slice is shown in once a command is answered: the latest
        /// command still out, else the mode the radio is known to be in.
        mutating func showAfterAnswer() {
            if let latest = pending.keys.max() { show(pending[latest]) } else { show(confirmed) }
        }
    }

    /// A slice's mode, as the app shows it.
    private struct ModeFacts: Equatable {
        var rawMode: String?
        var dataSideband: DataSideband?
        var isRTTYMode: Bool
    }

    /// Parsed fields of one slice status delta (nil = key absent, keep old).
    struct SliceUpdate: Equatable {
        var index: Int
        var frequencyHz: Int?
        var rawMode: String?
        /// The data sideband that goes with `rawMode`; meaningful only when
        /// `rawMode` is non-nil (nil there = not a data mode).
        var dataSideband: DataSideband?
        /// Whether `rawMode` came from the radio's own RTTY mode; meaningful
        /// only when `rawMode` is non-nil.
        var isRTTYMode = false
        /// `rtty_mark=<Hz>` / `rtty_shift=<Hz>` — the names the TCPIP-slice
        /// page gives for setting them; read here if the radio reports them
        /// under the same names (not confirmed: docs/research/flex_rtty_mode.md).
        var rttyMarkHz: Int?
        var rttyShiftHz: Int?
        var active: Bool?
        /// `tx=<0|1>` — this slice is the transmitter.
        var tx: Bool?
        /// `dax=<n>` — the DAX channel assigned to the slice, 0 for none.
        var daxChannel: Int?
    }

    // MARK: Lifecycle

    func start(transport: any SerialTransport) {
        lock.withLock { self.transport = transport }
        transport.onReceive = { [weak self] data in
            self?.ingest(data)
        }
        // No `client program` handshake: the radio rejects unregistered
        // program names ("unknown client program"), and nothing needs it.
        sendCommand("sub slice all")
        sendCommand("sub tx all")
        sendCommand("sub cwx all")
        // Stream status for the DAX transmit path — the `tx=1` that says our
        // packets are the ones the radio will modulate. Subscribed here, not
        // at first play, so it is in place before the stream exists.
        sendCommand("sub dax all")

        // Heartbeat: keeps NAT/idle timeouts away on quiet receivers.
        let timer = DispatchSource.makeTimerSource(queue: timerQueue)
        timer.schedule(deadline: .now() + 15, repeating: 15)
        timer.setEventHandler { [weak self] in
            self?.sendCommand("ping")
        }
        timer.resume()
        lock.withLock { pingTimer = timer }
    }

    func stop() {
        // A message still streaming comes down first — `xmit 0` while the
        // transport is still there to carry it. So does a key still held for
        // a linked program.
        stopTransmitAudio()
        releaseProgramKey()
        // A receive stream too: its remove, and the channel given back.
        stopReceiveAudio()
        lock.lock()
        abandonedReceiveCreates = []
        daxRXStreams = [:]
        daxTXSourceClaimed = false
        daxTXClaimedSlice = nil
        // Whatever a start racing this disconnect had reached, the next
        // session begins from nothing.
        session += 1
        receive = .idle
        receiveAssignedSlice = nil
        receiveStatsTimer?.cancel()
        receiveStatsTimer = nil
        pingTimer?.cancel()
        pingTimer = nil
        confirmTimer?.cancel()
        confirmTimer = nil
        let streamID = daxStreamID
        let socket = udp
        daxStreamID = nil
        daxStreamTX = false
        daxStreamTXClaimed = false
        pendingStreamCreateSeq = nil
        pendingClip = nil
        udp = nil
        clientHandle = nil
        transmitDAXOn = nil
        playKeySeq = nil
        playUnkeySeq = nil
        earlierPlayReplies = [:]
        lastVerbatim = [:]
        lastSliceNoted = [:]
        packetSequence = 0
        lock.unlock()
        if let streamID { sendCommand(Self.cmdStreamRemove(streamID)) }
        socket?.close()
        lock.lock()
        transport = nil
        rxBuffer = ""
        slices = [:]
        transmitting = false
        lastPublished = nil
        publishedRelation = nil
        publishedTones = .lowerSideband
        publishedUnreadyReason = nil
        lastWPM = nil
        lock.unlock()
    }

    /// Writes `C<seq>|<body>` and returns the sequence number, so a reply can
    /// be matched to the command that provoked it.
    @discardableResult
    private func sendCommand(_ body: String, registering register: ((Int) -> Void)? = nil) -> Int {
        let n: Int = lock.withLock {
            seq += 1
            // Under the lock and before the write, so a reply cannot arrive
            // before the driver knows which command it answers.
            register?(seq)
            return seq
        }
        currentTransport()?.write("C\(n)|\(body)\n")
        return n
    }

    private func currentTransport() -> (any SerialTransport)? {
        lock.withLock { transport }
    }

    // MARK: RadioDriver commands

    func setFrequency(hz: Int) {
        let idx = activeSliceIndexOrDefault()
        sendCommand(Self.cmdTune(sliceIndex: idx, hz: hz))
        // SmartSDR broadcasts status for changes made elsewhere (VFO knob,
        // other clients) but does NOT echo back to the commanding client —
        // like FlexLib, we apply our own commands to our model directly.
        applyLocal(index: idx) { $0.frequencyHz = hz }
    }

    func setMode(rawMode: String) {
        // The active slice's own frequency, known before its mode is (and so
        // before anything is published), then the last published one.
        let freq: Int = lock.withLock {
            slices.values.first(where: { $0.active == true })?.frequencyHz
                ?? lastPublished?.frequencyHz ?? 14_000_000
        }
        guard let flexMode = Self.flexMode(forAppMode: rawMode, frequencyHz: freq) else { return }
        let idx = activeSliceIndexOrDefault()
        // Shown at once, as every command is (the radio does not echo its
        // own client's changes), so the mode field does not flicker; but kept
        // as unanswered: no RTTY relation until the radio accepts it or says
        // its mode, and a refusal puts back the mode the radio is known to be
        // in. The mode word's spelling is not confirmed for every mode.
        lock.lock()
        var slice = slices[idx] ?? SliceState()
        seq += 1
        let n = seq
        let commanded = ModeFacts(rawMode: Self.appRawMode(flexMode: flexMode),
                                  dataSideband: Self.dataSideband(flexMode: flexMode),
                                  isRTTYMode: Self.isRTTYMode(flexMode: flexMode))
        slice.pending[n] = commanded
        slice.refusedRTTYCode = nil
        slice.show(commanded)
        slices[idx] = slice
        let state = publishableStateLocked()
        let transport = self.transport
        lock.unlock()
        transport?.write("C\(n)|\(Self.cmdSetMode(sliceIndex: idx, flexMode: flexMode))\n")
        if let state { onStateChange?(state) }
    }

    /// The reply to a mode command still out. Accepted: that mode is the one
    /// the radio is known to be in (unless a later command was already
    /// accepted — replies are matched by sequence number, in any order).
    /// Refused: logged, and for the RTTY mode the operator is told. Either
    /// way the slice then shows the latest command still out, else the mode
    /// the radio is known to be in, and the state is republished so the RTTY
    /// relation follows. True when the reply was a mode command's.
    private func handleModeReply(_ reply: (seq: Int, code: UInt32, message: String)) -> Bool {
        lock.lock()
        guard let index = slices.first(where: { $0.value.pending[reply.seq] != nil })?.key,
              var slice = slices[index], let commanded = slice.pending.removeValue(forKey: reply.seq) else {
            lock.unlock()
            return false
        }
        if reply.code == 0 {
            if reply.seq > slice.confirmedSeq {
                slice.confirmed = commanded
                slice.confirmedSeq = reply.seq
                // The radio took its RTTY mode after all (replies out of
                // order): an earlier-read refusal no longer stands.
                if commanded.isRTTYMode { slice.refusedRTTYCode = nil }
            }
        } else if commanded.isRTTYMode, !slice.pending.keys.contains(where: { $0 > reply.seq }) {
            slice.refusedRTTYCode = reply.code
        }
        slice.showAfterAnswer()
        slices[index] = slice
        let shown = slice.rawMode ?? "none"
        let state = publishableStateLocked()
        lock.unlock()
        if reply.code != 0 {
            Self.rttyLog.notice("mode command refused (R\(reply.seq, privacy: .public)|\(String(format: "%08X", reply.code), privacy: .public)|\(reply.message, privacy: .public)); slice \(index, privacy: .public) shown as \(shown, privacy: .public)")
        }
        if let state { onStateChange?(state) }
        return true
    }

    /// Apply a self-commanded change to the local slice model and publish —
    /// a later radio echo (if any) dedupes against `lastPublished`.
    private func applyLocal(index: Int, _ mutate: (inout SliceState) -> Void) {
        lock.lock()
        var slice = slices[index] ?? SliceState()
        mutate(&slice)
        slices[index] = slice
        let state = publishableStateLocked()
        lock.unlock()
        if let state { onStateChange?(state) }
    }

    func setKeyerSpeed(wpm: Int) {
        sendCommand(Self.cmdKeyerSpeed(wpm: wpm))
    }

    func sendInternalKeyerText(_ text: String) {
        sendCommand(Self.cmdSendCW(text))
    }

    func stopInternalKeyer() {
        sendCommand("cwx clear")
    }

    private func activeSliceIndexOrDefault() -> Int {
        lock.withLock { slices.first(where: { $0.value.active == true })?.key ?? 0 }
    }

    // MARK: Command builders (pure — unit tested)

    static func cmdTune(sliceIndex: Int, hz: Int) -> String {
        String(format: "slice tune %d %.6f", sliceIndex, Double(hz) / 1_000_000)
    }

    static func cmdSetMode(sliceIndex: Int, flexMode: String) -> String {
        "slice set \(sliceIndex) mode=\(flexMode)"
    }

    /// `cw wpm`, **not** `cwx wpm`. Every other verb the CWX page documents is
    /// `cwx <verb>`; WPM alone is not, and it is printed the same way on the
    /// `cw` page — see `docs/research/flex_smartsdr_tcpip_api_cw.txt`. The
    /// radio answers an unknown command with an error rather than a complaint
    /// the app would notice, so the `cwx wpm` this used to send simply meant
    /// speed never changed at all.
    static func cmdKeyerSpeed(wpm: Int) -> String {
        "cw wpm \(min(50, max(8, wpm)))"
    }

    /// CWX rejects embedded quotes — strip rather than escape.
    static func cmdSendCW(_ text: String) -> String {
        "cwx send \"\(text.replacingOccurrences(of: "\"", with: ""))\""
    }

    // MARK: Command builders — transmit audio (SmartSDR TCP/IP API wiki, banked)

    /// `client udpport <port>` — "the UDP port that should be used on the
    /// client to receive streaming VITA-49 UDP data … entered once at the
    /// start of a session". Ours is the port our packets leave from.
    static func cmdClientUDPPort(_ port: UInt16) -> String { "client udpport \(port)" }

    /// `dax audio set <channel> [slice=<slice>] tx=1` — "enable … the client
    /// as transmit source for DAX channel … It uses the client ID for the
    /// sender of this command". `slice=` only when the channel is being
    /// assigned to a slice that had none.
    static func cmdDAXAudioSetTX(channel: Int, slice: Int?) -> String {
        "dax audio set \(channel)" + (slice.map { " slice=\($0)" } ?? "") + " tx=1"
    }

    static let cmdStreamCreateDAXTX = "stream create type=dax_tx"

    static func hexID(_ streamID: UInt32) -> String {
        "0x\(String(streamID, radix: 16, uppercase: true))"
    }

    static func cmdStreamRemove(_ streamID: UInt32) -> String {
        "stream remove \(hexID(streamID))"
    }

    /// `stream set <stream_id> tx=1` — claims transmit for our dax_tx stream.
    /// The wiki documents the command; two working clients (and FlexLib's
    /// later `RequestTX`) show it is what makes the radio modulate *this*
    /// stream rather than another client's.
    static func cmdStreamSetTX(_ streamID: UInt32) -> String {
        "stream set \(hexID(streamID)) tx=1"
    }

    /// `transmit set dax=<0|1>` — "enable (dax=1) or disable (dax=0) DAX as
    /// the primary transmit audio source".
    static func cmdTransmitDAX(_ on: Bool) -> String { "transmit set dax=\(on ? 1 : 0)" }

    /// `xmit <state>` — "Instructs the radio to start or stop transmitting".
    static func cmdXmit(_ on: Bool) -> String { "xmit \(on ? 1 : 0)" }

    /// The wiki's meanings for the reply codes this path can meet, so the
    /// operator reads "no UDP port registered" and not only a hex number.
    static func replyMeaning(_ code: UInt32) -> String? {
        switch code {
        case 0x50000025: "client stream id not found"
        case 0x5000002C: "incorrect number of parameters"
        case 0x5000003D: "transmit not supported in this radio"
        case 0x50000042: "not ready to transmit"
        case 0x50000043: "no transmitter"
        case 0x50000059: "invalid stream id"
        case 0x50000064: "no UDP port registered"
        case 0x50000065: "invalid DAX channel"
        default: nil
        }
    }

    static func streamRefusedText(code: UInt32) -> String {
        let meaning = replyMeaning(code).map { " — \($0)" } ?? ""
        return String(format: "The radio refused the transmit audio stream (0x%08X%@).", code, meaning)
    }

    // MARK: Command builders — receive audio (SmartSDR TCP/IP API wiki, banked)

    /// `stream create type=dax_rx dax_channel=<num>` — the wiki's TCPIP-stream
    /// page; FlexLib's `RequestDAXRXAudioStream` sends the same.
    static func cmdStreamCreateDAXRX(channel: Int) -> String { "stream create type=dax_rx dax_channel=\(channel)" }

    /// `slice set <n> dax=<ch>` — "dax channel to be used by the specified
    /// slice receiver" (TCPIP-slice); 0 gives it back.
    static func cmdSliceDAX(slice: Int, channel: Int) -> String { "slice set \(slice) dax=\(channel)" }

    static func receiveRefusedText(code: UInt32) -> String {
        let meaning = replyMeaning(code).map { " — \($0)" } ?? ""
        return String(format: "The radio refused the receive audio stream (0x%08X%@).", code, meaning)
    }

    // MARK: Mode mapping

    /// Flex mode → ADIF-style app mode, from the banked list
    /// (docs/research/flex_smartsdr_supported_modes.txt). The phone modes
    /// become the app's voice modes: `nfm` "Narrow band frequency modulation
    /// (3kHz)" is FM as `fm` (5 kHz) is, and `sam` "Synchronous Amplitude
    /// Modulation" is AM — so a recording keys in them as it does over TCI,
    /// and a contact logs as FM or AM. `dfm` "Digital frequency modulation",
    /// the data modes, CW and the `fdv` waveform stay what they are, and so
    /// does any name the list does not have (DSB among them).
    static func appRawMode(flexMode: String) -> String {
        switch flexMode.uppercased() {
        case "DIGU", "DIGL", "RTTY": "RTTY"
        case "FM", "NFM": "FM"
        case "AM", "SAM": "AM"
        default: flexMode.uppercased()
        }
    }

    /// The sideband of a Flex data mode — `digl`, `digu` ("Digital Lower /
    /// Upper sideband", docs/research/flex_smartsdr_supported_modes.txt);
    /// nil for every other mode, including the radio's own `rtty`, whose
    /// sense is stated by `rttyDialRelation` instead.
    static func dataSideband(flexMode: String) -> DataSideband? {
        switch flexMode.uppercased() {
        case "DIGU": .upper
        case "DIGL": .lower
        default: nil
        }
    }

    /// The radio's own RTTY mode — "Special DIGU mode for ASFK RTTY"
    /// (SmartSDR-Supported-Modes), where the slice's indicated frequency is
    /// the mark (docs/research/flex_rtty_mode.md).
    static func isRTTYMode(flexMode: String) -> Bool { flexMode.uppercased() == "RTTY" }

    /// App mode → Flex mode; "SSB" resolves to the conventional sideband for
    /// the frequency (USB at/above 10 MHz, LSB below). "RTTY" is the radio's
    /// own RTTY mode, where the slice shows the mark (amended 2026-12-10 on
    /// the operator's instruction, and FlexRadio staff's statement that the
    /// indicated frequency is the mark — docs/research/flex_rtty_mode.md; it
    /// was the lower data mode, `DIGL`, which still works when picked by
    /// hand). "DIGI" (FT8, FT4, PSK31, a linked program's data mode) stays
    /// on the upper data mode. Sent upper case like every other mode.
    static func flexMode(forAppMode mode: String, frequencyHz: Int) -> String? {
        switch mode.uppercased() {
        case "CW": "CW"
        case "USB": "USB"
        case "LSB": "LSB"
        case "SSB": frequencyHz >= 10_000_000 ? "USB" : "LSB"
        case "RTTY": "RTTY"
        case "DIGI": "DIGU"
        case "AM": "AM"
        case "FM": "FM"
        default: nil
        }
    }

    // MARK: Status parsing (pure — unit tested)

    /// `slice <n> key=value …` → delta of the fields the app cares about.
    static func parseSlice(_ status: String) -> SliceUpdate? {
        let tokens = status.split(separator: " ")
        guard tokens.count >= 2, tokens[0] == "slice", let index = Int(tokens[1]) else { return nil }
        var update = SliceUpdate(index: index)
        for token in tokens.dropFirst(2) {
            let kv = token.split(separator: "=", maxSplits: 1)
            guard kv.count == 2 else { continue }
            switch kv[0] {
            case "RF_frequency":
                if let mhz = Double(kv[1]) {
                    update.frequencyHz = Int((mhz * 1_000_000).rounded())
                }
            case "mode":
                update.rawMode = appRawMode(flexMode: String(kv[1]))
                update.dataSideband = dataSideband(flexMode: String(kv[1]))
                update.isRTTYMode = isRTTYMode(flexMode: String(kv[1]))
            case "rtty_mark":
                update.rttyMarkHz = Int(kv[1])
            case "rtty_shift":
                update.rttyShiftHz = Int(kv[1])
            case "active":
                update.active = kv[1] == "1"
            case "tx":
                update.tx = kv[1] == "1"
            case "dax":
                update.daxChannel = Int(kv[1])
            default:
                break
            }
        }
        return update
    }

    /// `H<handle>` from the connection prologue → our client handle.
    static func parseHandle(_ line: String) -> UInt32? {
        guard line.hasPrefix("H"), line.count > 1 else { return nil }
        return UInt32(line.dropFirst(), radix: 16)
    }

    /// `R<seq>|<hex code>|<message>[|debug]` → the pieces the driver acts on.
    static func parseReply(_ line: String) -> (seq: Int, code: UInt32, message: String)? {
        guard line.hasPrefix("R") else { return nil }
        let parts = line.dropFirst().split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count >= 2, let seq = Int(parts[0]), let code = UInt32(parts[1], radix: 16) else { return nil }
        let message = parts.count >= 3 ? String(parts[2]) : ""
        return (seq, code, message)
    }

    /// One `stream <id> …` status line, as the driver reads it.
    struct StreamUpdate: Equatable {
        var id: UInt32
        var type: String?
        var clientHandle: UInt32?
        var tx: Bool?
        /// `dax_channel=<n>` on a `dax_rx` stream (FlexLib DAXRXAudioStream.cs 134).
        var daxChannel: Int?
        var removed: Bool
    }

    /// `stream 0x84000001 type=dax_tx client_handle=0x1A2B3C4 tx=1`,
    /// `stream 0x04000009 type=dax_rx dax_channel=1 slice=0 client_handle=…`, or
    /// `stream 0x84000001 removed`. Ids and handles are hex with or without
    /// the `0x` — FlexLib's `TryParseInteger` accepts both.
    static func parseStreamStatus(_ status: String) -> StreamUpdate? {
        let tokens = status.split(separator: " ")
        guard tokens.count >= 2, tokens[0] == "stream", let id = parseHex(tokens[1]) else { return nil }
        var update = StreamUpdate(id: id, removed: false)
        for token in tokens.dropFirst(2) {
            if token == "removed" { update.removed = true; continue }
            let kv = token.split(separator: "=", maxSplits: 1)
            guard kv.count == 2 else { continue }
            switch kv[0] {
            case "type": update.type = String(kv[1])
            case "client_handle": update.clientHandle = parseHex(kv[1])
            case "tx": update.tx = kv[1] == "1"
            case "dax_channel": update.daxChannel = Int(kv[1])
            default: break
            }
        }
        return update
    }

    /// `transmit … dax=<0|1> …` → whether DAX is the transmit audio source;
    /// nil when the line is not a transmit status or carries no `dax`.
    static func parseTransmitDAX(_ status: String) -> Bool? {
        guard status == "transmit" || status.hasPrefix("transmit ") else { return nil }
        guard let token = status.split(separator: " ").first(where: { $0.hasPrefix("dax=") }) else { return nil }
        return token.dropFirst("dax=".count) == "1"
    }

    private static func parseHex(_ text: Substring) -> UInt32? {
        let body = text.hasPrefix("0x") || text.hasPrefix("0X") ? text.dropFirst(2) : text
        return UInt32(body, radix: 16)
    }

    /// `interlock … state=<STATE> …` → is the radio transmitting?
    static func parseInterlockTransmitting(_ status: String) -> Bool? {
        guard status == "interlock" || status.hasPrefix("interlock ") else { return nil }
        guard let stateToken = status.split(separator: " ").first(where: { $0.hasPrefix("state=") }) else {
            return nil
        }
        return stateToken.dropFirst("state=".count) == "TRANSMITTING"
    }

    /// `interlock state=<STATE> [reason=<REASON>] …` → the state's name and,
    /// where the radio gives one, why it cannot transmit.
    static func parseInterlock(_ status: String) -> (state: String, reason: String?)? {
        guard status == "interlock" || status.hasPrefix("interlock ") else { return nil }
        let tokens = status.split(separator: " ")
        guard let state = tokens.first(where: { $0.hasPrefix("state=") })?.dropFirst("state=".count),
              !state.isEmpty else { return nil }
        let reason = tokens.first(where: { $0.hasPrefix("reason=") })?.dropFirst("reason=".count)
        return (String(state), reason.flatMap { $0.isEmpty ? nil : String($0) })
    }

    /// Does this interlock state mean a key held for a linked program is
    /// gone? The states are the `xmit` page's. A fault, a timeout, a stuck
    /// input or "not ready" always does. A state the radio passes through on
    /// its way back to receive does only once `TRANSMITTING` has been seen
    /// under this key — before that it is the tail of an earlier unkey, which
    /// arrives after a key sent close behind it.
    static func interlockEndsProgramKey(state: String, confirmed: Bool) -> Bool {
        switch state {
        case "TRANSMITTING", "PTT_REQUESTED": false
        case "TX_FAULT", "TIMEOUT", "NOT_READY", "STUCK_INPUT": true
        default: confirmed
        }
    }

    static func programKeyRefusedText(code: UInt32) -> String {
        let meaning = replyMeaning(code).map { " — \($0)" } ?? ""
        return String(format: "The radio refused to transmit (0x%08X%@).", code, meaning)
    }

    static func programKeyLostText(state: String, reason: String?) -> String {
        "The radio is not transmitting (interlock state \(state)" + (reason.map { ", reason \($0)" } ?? "") + ")."
    }

    /// `cwx … wpm=<n> …` → keyer speed (radio-side changes sync the app).
    static func parseCWXSpeed(_ status: String) -> Int? {
        guard status == "cwx" || status.hasPrefix("cwx ") else { return nil }
        guard let wpmToken = status.split(separator: " ").first(where: { $0.hasPrefix("wpm=") }) else {
            return nil
        }
        return Int(wpmToken.dropFirst("wpm=".count))
    }

    // MARK: RX plumbing

    private func ingest(_ data: Data) {
        guard let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1) else { return }
        lock.lock()
        rxBuffer += text
        var lines: [String] = []
        while let nl = rxBuffer.firstIndex(of: "\n") {
            lines.append(String(rxBuffer[..<nl]).trimmingCharacters(in: .whitespacesAndNewlines))
            rxBuffer = String(rxBuffer[rxBuffer.index(after: nl)...])
        }
        if rxBuffer.count > 8192 { rxBuffer = "" }
        lock.unlock()

        for line in lines where !line.isEmpty {
            handle(line: line)
        }
    }

    /// The kind of status line noted verbatim for a trial, or nil: every
    /// `transmit` and `interlock` line, every `profile` line that arrives
    /// (none is subscribed to here), and a slice's line when it carries its
    /// mode, filter, DAX channel or any key with `rtty` in it — the radio's
    /// names for its Mark and Shift are not confirmed.
    static func verbatimKind(_ status: String) -> String? {
        let tokens = status.split(separator: " ")
        guard let first = tokens.first else { return nil }
        switch first {
        case "transmit": return "transmit"
        case "interlock": return "interlock"
        case "profile": return tokens.count > 1 ? "profile \(tokens[1])" : "profile"
        case "slice":
            guard tokens.count > 1 else { return nil }
            return wantedSliceKeys(status).isEmpty ? nil : "slice \(tokens[1])"
        default: return nil
        }
    }

    /// A slice line's wanted keys, in the line's order: mode, filter, DAX
    /// channel, and any key with `rtty` in it.
    static func wantedSliceKeys(_ status: String) -> [(key: String, value: String)] {
        status.split(separator: " ").dropFirst(2).compactMap { token in
            let kv = token.split(separator: "=", maxSplits: 1)
            let key = String(kv[0])
            guard ["mode", "filter_lo", "filter_hi", "dax"].contains(key) || key.contains("rtty") else { return nil }
            return (key, kv.count > 1 ? String(kv[1]) : "")
        }
    }

    private func noteVerbatimIfChanged(_ status: String) {
        guard let kind = Self.verbatimKind(status) else { return }
        if kind.hasPrefix("slice ") {
            // Compared and noted on the wanted keys only: the line's other
            // keys (frequency above all) change far more often.
            let wanted = Self.wantedSliceKeys(status)
            let changed: Bool = lock.withLock {
                var last = lastSliceNoted[kind] ?? [:]
                guard wanted.contains(where: { last[$0.key] != $0.value }) else { return false }
                for pair in wanted { last[pair.key] = pair.value }
                lastSliceNoted[kind] = last
                return true
            }
            if changed { note("← \(kind) " + wanted.map { "\($0.key)=\($0.value)" }.joined(separator: " ")) }
            return
        }
        let changed: Bool = lock.withLock {
            guard lastVerbatim[kind] != status else { return false }
            lastVerbatim[kind] = status
            return true
        }
        if changed { note("← \(status)") }
    }

    /// The slice's mode as the radio's own word for it.
    private static func radioModeName(_ facts: ModeFacts?) -> String {
        guard let facts else { return "not reported" }
        if facts.isRTTYMode { return "RTTY" }
        switch facts.dataSideband {
        case .lower: return "DIGL"
        case .upper: return "DIGU"
        case nil: return facts.rawMode ?? "not reported"
        }
    }

    /// One line, at each play: the transmit slice as the driver knows it.
    private func transmitSliceSummary() -> String {
        lock.withLock {
            guard let (index, slice) = slices.first(where: { $0.value.tx == true })
                    ?? slices.first(where: { $0.value.active == true }) else {
                return "transmit slice: none reported"
            }
            let tx = slice.tx.map { $0 ? "1" : "0" } ?? "?"
            var line = "transmit slice \(index) tx=\(tx), mode reported \(Self.radioModeName(slice.confirmed))"
            if let latest = slice.pending.keys.max() {
                line += " (commanded \(Self.radioModeName(slice.pending[latest])), unanswered)"
            }
            if let hz = slice.frequencyHz { line += String(format: ", %.6f MHz", Double(hz) / 1_000_000) }
            line += ", DAX channel \(slice.daxChannel.map(String.init) ?? "not reported")"
            if slice.isRTTYMode {
                line += ", RTTY mark \(slice.rttyMarkHz.map { "\($0) Hz" } ?? "not reported")"
                line += ", shift \(slice.rttyShiftHz.map { "\($0) Hz" } ?? "not reported")"
            }
            return line
        }
    }

    private func handle(line: String) {
        // The prologue's handle and the replies matter to the transmit-audio
        // path; V and M lines do not.
        if let handle = Self.parseHandle(line) {
            lock.withLock { clientHandle = handle }
            return
        }
        if let reply = Self.parseReply(line) {
            handleReply(reply)
            return
        }
        guard line.hasPrefix("S"), let bar = line.firstIndex(of: "|") else { return }
        let status = String(line[line.index(after: bar)...])
        noteVerbatimIfChanged(status)

        if let update = Self.parseSlice(status) {
            apply(update: update)
        } else if let tx = Self.parseInterlockTransmitting(status) {
            lock.lock()
            transmitting = tx
            let state = publishableStateLocked()
            lock.unlock()
            if let state { onStateChange?(state) }
            if let interlock = Self.parseInterlock(status) { programKeySaw(interlock) }
        } else if let wpm = Self.parseCWXSpeed(status) {
            lock.lock()
            let changed = wpm != lastWPM
            lastWPM = wpm
            lock.unlock()
            if changed { onKeyerSpeedChange?(wpm) }
        } else if let dax = Self.parseTransmitDAX(status) {
            lock.withLock { transmitDAXOn = dax }
        } else if let stream = Self.parseStreamStatus(status) {
            handleReceiveStreamStatus(stream)
            handleStreamStatus(stream)
        }
    }

    private func apply(update: SliceUpdate) {
        lock.lock()
        var slice = slices[update.index] ?? SliceState()
        if let f = update.frequencyHz { slice.frequencyHz = f }
        if let m = update.rawMode {
            let facts = ModeFacts(rawMode: m, dataSideband: update.dataSideband, isRTTYMode: update.isRTTYMode)
            if let latest = slice.pending.keys.max(), slice.pending[latest] != facts {
                // A mode other than the latest command's while it is still
                // out may be the radio before it took the command: kept as
                // the mode the radio is known to be in, so a refusal puts it
                // back, but the outstanding reply still decides — and the
                // relation stays withheld until it does.
                slice.confirmed = facts
            } else {
                // The radio says the commanded mode (or nothing is out): it
                // settles every command not yet answered, whose late answers
                // then change nothing, and the RTTY relation is stated.
                slice.show(facts)
                slice.confirmed = facts
                slice.confirmedSeq = seq
                slice.pending.removeAll()
                slice.refusedRTTYCode = nil
            }
        }
        if let mark = update.rttyMarkHz { slice.rttyMarkHz = mark }
        if let shift = update.rttyShiftHz { slice.rttyShiftHz = shift }
        if let a = update.active { slice.active = a }
        if let t = update.tx { slice.tx = t }
        if let d = update.daxChannel { slice.daxChannel = d }
        slices[update.index] = slice
        let before = (publishedRelation, publishedTones, lastPublished?.rawMode)
        let state = publishableStateLocked()
        let changed = state != nil && (before.0 != publishedRelation || before.1 != publishedTones
                                       || before.2 != lastPublished?.rawMode)
        let refused = changed ? publishedUnreadyReason : nil
        lock.unlock()
        if let refused {
            Self.rttyLog.notice("no RTTY relation stated: \(refused, privacy: .public)")
        }
        if let state { onStateChange?(state) }
    }

    /// Build the app-facing state from the active slice; nil when nothing
    /// changed, no slice is active yet, or the active slice has no frequency
    /// or no mode yet. A slice is never published in a mode the radio has
    /// not said (review G1: it was published as USB, which let a recording
    /// through the app's voice gate on a guess) — the TCI driver's rule.
    /// A change in the RTTY relation alone — the mark or shift set on the
    /// radio — counts as a change, so the app reads the relation again.
    /// Caller must hold the lock.
    private func publishableStateLocked() -> RadioState? {
        guard let active = slices.values.first(where: { $0.active == true }),
              let freq = active.frequencyHz else { return nil }
        guard let mode = active.rawMode else {
            // Nothing known of its mode: no relation stated either.
            publishedRelation = nil
            publishedUnreadyReason = nil
            return nil
        }
        let state = RadioState(
            frequencyHz: freq,
            rawMode: mode,
            isTransmitting: transmitting,
            dataSideband: active.dataSideband
        )
        let relation = Self.relation(for: active)
        let tones = Self.tones(for: active)
        let reason = Self.unreadyReason(for: active, relation: relation)
        guard state != lastPublished || relation != publishedRelation || tones != publishedTones
                || reason != publishedUnreadyReason else { return nil }
        lastPublished = state
        publishedRelation = relation
        publishedTones = tones
        publishedUnreadyReason = reason
        return state
    }

    // MARK: RTTY tones (RTTYTonesCapable)

    /// The relation and tones as last published with the state, so what the
    /// app reads with a state report matches that report.
    private var publishedRelation: RTTYDialRelation?
    private var publishedTones: RTTYTones = .lowerSideband
    private var publishedUnreadyReason: String?

    /// In the radio's RTTY mode with a mark or shift the app's modem does not
    /// make, what to set on the radio, from the values it reported.
    var rttyUnreadyReason: String? {
        lock.withLock { publishedUnreadyReason }
    }

    /// The refused RTTY mode first; then, with no command out, a mark or
    /// shift the modem does not make. A command out is no one's to fix.
    private static func unreadyReason(for slice: SliceState, relation: RTTYDialRelation?) -> String? {
        if let code = slice.refusedRTTYCode { return refusedRTTYReason(code: code) }
        guard slice.pending.isEmpty, slice.isRTTYMode, relation == nil else { return nil }
        return unreadyReason(tones: tones(for: slice))
    }

    static func refusedRTTYReason(code: UInt32) -> String {
        String(format: "The radio refused its RTTY mode (0x%08X). Select RTTY or DIGL on the radio.", code)
    }

    static func unreadyReason(tones: RTTYTones) -> String {
        let mark = Int(tones.mark), shift = Int(tones.space - tones.mark)
        let needMark = Int(RTTYTones.lowerSideband.mark)
        let needShift = Int(RTTYTones.lowerSideband.space - RTTYTones.lowerSideband.mark)
        return "The radio's RTTY Mark is \(mark) Hz and Shift \(shift) Hz; this app's modem needs Mark \(needMark) and Shift \(needShift) — set them on the radio."
    }

    /// In the radio's RTTY mode the slice shows the mark ("The RTTY Mark is
    /// an IF shift of the Slice Receiver indicated frequency", FlexRadio
    /// staff, docs/research/flex_rtty_mode.md), and the audio is taken as
    /// lower sideband — mark the lower tone, a signal higher in the audio
    /// lower on the band. That sense is **verified: partial**: no FlexRadio
    /// statement read gives it; if copy is inverted on the air, this is the
    /// line to change. Stated only while the radio's mark and shift are the
    /// tones the app makes (2125 / 170 Hz, the radio's stated defaults): the
    /// receive pipeline takes its tones when the pane opens and does not
    /// follow a change, so a different setting states no relation rather
    /// than decode and send on tones the radio is not set for.
    ///
    /// In the lower data mode, picked by hand, the mark is 2125 Hz below the
    /// dial as before. The upper data mode (FT8, a linked program) and every
    /// other mode have no RTTY relation.
    var rttyDialRelation: RTTYDialRelation? {
        lock.withLock { publishedRelation }
    }

    /// In the radio's RTTY mode, the slice's mark and mark + shift as the
    /// radio reports them, else its stated defaults (2125 / 170 Hz); in every
    /// other mode the app's own lower-sideband tones, 2125 / 2295 Hz. Never
    /// written to the radio: the mark and shift are the operator's settings.
    var rttyTones: RTTYTones {
        lock.withLock { publishedTones }
    }

    private static let markBelowDialHz = Int(RTTYTones.lowerSideband.mark)
    /// The radio's stated defaults for its RTTY mode — "These values default
    /// to 2125 and 170 Hz respectively" (docs/research/flex_rtty_mode.md).
    private static let defaultRTTYMarkHz = 2125
    private static let defaultRTTYShiftHz = 170

    private static func tones(for slice: SliceState) -> RTTYTones {
        guard slice.isRTTYMode else { return .lowerSideband }
        let mark = slice.rttyMarkHz ?? defaultRTTYMarkHz
        let shift = slice.rttyShiftHz ?? defaultRTTYShiftHz
        return RTTYTones(mark: Double(mark), space: Double(mark + shift))
    }

    private static func relation(for slice: SliceState) -> RTTYDialRelation? {
        guard slice.pending.isEmpty else { return nil }
        if slice.isRTTYMode {
            return tones(for: slice) == .lowerSideband ? .markIsDial(audio: .lower) : nil
        }
        return slice.dataSideband == .lower ? .markBelowDial(hz: markBelowDialHz) : nil
    }

    // MARK: Transmit audio over DAX (AudioStreamTransmitCapable)

    var transmitSampleRate: Double { FlexDAXPacketizer.sampleRate }

    var transmitAudioTranscript: [String] { lock.withLock { transcript } }

    /// One line in the path's own log — timestamped, capped, readable from the
    /// Phone tab. Called with the lock *not* held.
    private func note(_ line: String) {
        Self.voiceLog.notice("\(line, privacy: .public)")
        let stamp = Self.transcriptClock.string(from: Date())
        lock.withLock {
            transcript.append("\(stamp)  \(line)")
            if transcript.count > Self.transcriptCap { transcript.removeFirst(transcript.count - Self.transcriptCap) }
        }
    }

    private static let transcriptClock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    /// A command on the voice path: sent and noted.
    @discardableResult
    private func sendVoiceCommand(_ body: String, registering register: ((Int) -> Void)? = nil) -> Int {
        let seq = sendCommand(body, registering: register)
        note("→ C\(seq)|\(body)")
        return seq
    }

    /// Under the lock: the ending play's key commands become an earlier
    /// play's, whose replies are noted and act on nothing.
    private func retirePlayRepliesLocked() {
        if let key = playKeySeq { earlierPlayReplies[key] = "xmit 1" }
        if let unkey = playUnkeySeq { earlierPlayReplies[unkey] = "xmit 0" }
        playKeySeq = nil
        playUnkeySeq = nil
    }

    /// The play's own key-down: its reply is watched.
    private func sendPlayKey() {
        sendVoiceCommand(Self.cmdXmit(true), registering: { self.playKeySeq = $0 })
    }

    /// The play's own key-up: its reply is noted.
    private func sendPlayUnkey() {
        sendVoiceCommand(Self.cmdXmit(false), registering: { self.playUnkeySeq = $0 })
    }

    /// Key the radio, stream `audio`, unkey. The first play of a session
    /// sets the stream up — socket, `client udpport`, the transmit-source
    /// claim, `stream create` — and waits for the radio to confirm the
    /// stream is ours and marked `tx=1` before anything is keyed. A second
    /// call while one is in flight replaces it.
    func transmitAudio(_ audio: VoiceAudio, play number: Int) {
        stopTransmitAudio()
        let (needsSocket, needsClaim, needsStream): (Bool, Bool, Bool) = lock.withLock {
            pendingClip = audio
            playNumber = number
            return (udp == nil, !daxTXSourceClaimed, daxStreamID == nil)
        }
        note(String(format: "play requested: %.2f s of audio at %.0f Hz", audio.duration, audio.sampleRate))

        if needsSocket {
            switch openSessionSocket() {
            case .failure(let reason):
                fail(reason.text)
                return
            case .success(let opened):
                if opened.isNew {
                    note("udp: from \(opened.socket.localDescription) → \(opened.host):\(Self.daxUDPPort)")
                    sendVoiceCommand(Self.cmdClientUDPPort(opened.socket.localPort))
                }
            }
        }
        if needsClaim {
            let (channel, sliceToAssign): (Int, Int?) = lock.withLock {
                daxTXSourceClaimed = true
                // The transmit slice's own DAX channel, or channel 1 assigned
                // to it when it has none — nothing is reassigned when a
                // channel is already there.
                let tx = slices.first(where: { $0.value.tx == true })
                if let tx, let dax = tx.value.daxChannel, dax > 0 {
                    daxTXClaimedSlice = (tx.key, dax)
                    return (dax, nil)
                }
                if let tx {
                    // The radio does not echo our own change; the model
                    // records it, so receive sees the slice's channel.
                    slices[tx.key]?.daxChannel = 1
                    daxTXClaimedSlice = (tx.key, 1)
                }
                return (1, tx?.key)
            }
            sendVoiceCommand(Self.cmdDAXAudioSetTX(channel: channel, slice: sliceToAssign))
        }
        if needsSocket || needsStream {
            // First play, or the radio removed our stream since: create (again).
            let created = sendVoiceCommand(Self.cmdStreamCreateDAXTX)
            lock.withLock {
                pendingStreamCreateSeq = created
                daxStreamTXClaimed = false
            }
        }
        // Armed before the readiness check, which cancels it the moment it
        // starts streaming — so a stream the radio never confirms fails
        // rather than leaving a clip pending forever.
        armConfirmTimer()
        claimTransmitIfNeeded()
        beginStreamingIfReady()
    }

    func stopTransmitAudio() {
        lock.lock()
        confirmTimer?.cancel()
        confirmTimer = nil
        let wasStreaming = isStreaming
        let hadPending = pendingClip != nil
        let restore = restoreDAXOffAfterPlay
        let running = streamer
        let stopped = playNumber
        // The stopped play's key-down reply, if still out, is its own.
        if let key = playKeySeq { earlierPlayReplies[key] = "xmit 1" }
        playKeySeq = nil
        isStreaming = false
        pendingClip = nil
        streamer = nil
        restoreDAXOffAfterPlay = false
        lock.unlock()
        running?.stop()
        guard wasStreaming || hadPending else { return }
        if wasStreaming {
            sendPlayUnkey()
            if restore { sendVoiceCommand(Self.cmdTransmitDAX(false)) }
        }
        note("stopped by the operator")
        onTransmitAudioEvent?(stopped, .stopped)
    }

    // MARK: A key for a linked program (ProgramTransmitCapable)

    /// `xmit 1` to key, `xmit 0` to unkey — once each: keying while keyed and
    /// unkeying with nothing held send nothing. Nothing else is sent: the
    /// program's audio is its own, and whether DAX is the transmit source is
    /// the operator's setting, not this key's.
    func setProgramTransmit(_ on: Bool) {
        guard on else { return releaseProgramKey() }
        enum Outcome { case noConnection, held, key(Int) }
        let outcome: Outcome = lock.withLock {
            guard transport != nil else { return .noConnection }
            guard programKey == nil else { return .held }
            // Numbered under the same lock that records it, so the radio's
            // reply cannot arrive before the driver knows which command it
            // answers.
            seq += 1
            programKey = ProgramKey(seq: seq)
            return .key(seq)
        }
        switch outcome {
        case .noConnection: onProgramTransmitLost?("Not connected to the radio.")
        case .held: break
        case .key(let n):
            let body = Self.cmdXmit(true)
            currentTransport()?.write("C\(n)|\(body)\n")
            note("→ C\(n)|\(body)  (for a linked program)")
        }
    }

    private func releaseProgramKey() {
        let held: Bool = lock.withLock {
            defer { programKey = nil }
            return programKey != nil
        }
        guard held else { return }
        sendVoiceCommand(Self.cmdXmit(false))
    }

    /// An interlock status while a key may be held. The radio leaving
    /// transmit under it — or saying it cannot transmit — ends the key: the
    /// request is withdrawn, so the radio is not left asked to transmit for a
    /// program that has been told it is not, and the reason is reported.
    private func programKeySaw(_ interlock: (state: String, reason: String?)) {
        let lost: Bool = lock.withLock {
            guard var held = programKey else { return false }
            if interlock.state == "TRANSMITTING" {
                held.confirmed = true
                programKey = held
                return false
            }
            guard Self.interlockEndsProgramKey(state: interlock.state, confirmed: held.confirmed) else { return false }
            programKey = nil
            return true
        }
        guard lost else { return }
        note("← interlock state=\(interlock.state) while keyed for a linked program")
        sendVoiceCommand(Self.cmdXmit(false))
        onProgramTransmitLost?(Self.programKeyLostText(state: interlock.state, reason: interlock.reason))
    }

    // MARK: Setup replies and confirmations

    /// The radio's reply to the play's own `xmit 1` or `xmit 0`: noted, with
    /// its meaning when not zero. A refused key-down ends the play: nothing
    /// was keyed, so the clip stops, DAX is put back where the play turned it
    /// on, and the play fails with the radio's reason. True when it was one.
    private func handlePlayKeyReply(_ reply: (seq: Int, code: UInt32, message: String)) -> Bool {
        enum Which { case key, unkey, earlier(String) }
        let which: Which? = lock.withLock {
            if reply.seq == playKeySeq { playKeySeq = nil; return .key }
            if reply.seq == playUnkeySeq { playUnkeySeq = nil; return .unkey }
            if let body = earlierPlayReplies.removeValue(forKey: reply.seq) { return .earlier(body) }
            return nil
        }
        guard let which else { return false }
        if case .earlier(let body) = which {
            // An earlier play's reply, late: noted, and nothing done — the
            // play in progress, if any, is not the one it answers.
            let meaning = reply.code == 0 ? "" : Self.replyMeaning(reply.code).map { " — \($0)" } ?? ""
            note(String(format: "← R%d|%08X|%@  (%@, an earlier play)%@", reply.seq, reply.code, reply.message,
                        body, meaning))
            return true
        }
        let isKey: Bool = { if case .key = which { return true } else { return false } }()
        let meaning = reply.code == 0 ? "" : Self.replyMeaning(reply.code).map { " — \($0)" } ?? ""
        note(String(format: "← R%d|%08X|%@  (%@)%@", reply.seq, reply.code, reply.message,
                    isKey ? "xmit 1" : "xmit 0", meaning))
        guard isKey, reply.code != 0 else { return true }
        struct Ended { let running: FlexDAXStreamer?; let restore: Bool; let number: Int }
        let ended: Ended? = lock.withLock {
            guard isStreaming else { return nil }
            defer {
                isStreaming = false
                pendingClip = nil
                streamer = nil
                restoreDAXOffAfterPlay = false
            }
            return Ended(running: streamer, restore: restoreDAXOffAfterPlay, number: playNumber)
        }
        // The play already ended (finished or stopped): nothing to stop.
        guard let ended else { return true }
        ended.running?.stop()
        if ended.restore { sendVoiceCommand(Self.cmdTransmitDAX(false)) }
        let text = Self.programKeyRefusedText(code: reply.code)
        note("failed: \(text)")
        onTransmitAudioEvent?(ended.number, .failed(text))
        return true
    }

    private func handleReply(_ reply: (seq: Int, code: UInt32, message: String)) {
        if handlePlayKeyReply(reply) { return }
        // The reply to a linked program's `xmit 1`. Refused: nothing was
        // keyed, so nothing is withdrawn — the key is forgotten and reported.
        let refusedKey: Bool = lock.withLock {
            guard reply.seq == programKey?.seq, reply.code != 0 else { return false }
            programKey = nil
            return true
        }
        if refusedKey {
            note(String(format: "← R%d|%08X|%@", reply.seq, reply.code, reply.message))
            onProgramTransmitLost?(Self.programKeyRefusedText(code: reply.code))
            return
        }
        if handleModeReply(reply) { return }
        if handleReceiveReply(reply) { return }
        let isStreamCreate: Bool = lock.withLock { reply.seq == pendingStreamCreateSeq }
        guard isStreamCreate else { return }
        note(String(format: "← R%d|%08X|%@", reply.seq, reply.code, reply.message))
        lock.withLock { pendingStreamCreateSeq = nil }
        guard reply.code == 0 else {
            lock.withLock { confirmTimer?.cancel(); confirmTimer = nil }
            fail(Self.streamRefusedText(code: reply.code))
            return
        }
        // The reply carries the id in its message field; the status line
        // that follows carries it too, and `tx=`. Take whichever lands first.
        if let id = Self.parseHex(Substring(reply.message.trimmingCharacters(in: .whitespaces))) {
            lock.withLock { if daxStreamID == nil { daxStreamID = id } }
        }
        claimTransmitIfNeeded()
        beginStreamingIfReady()
    }

    private func handleStreamStatus(_ update: StreamUpdate) {
        lock.lock()
        let mine: Bool
        if update.removed {
            mine = update.id == daxStreamID
            if mine {
                daxStreamID = nil
                daxStreamTX = false
                daxStreamTXClaimed = false
            }
            lock.unlock()
            if mine { note("← stream \(Self.hexID(update.id)) removed by the radio") }
            return
        }
        // Ours if it names our handle, or if it is the id our create returned.
        let handleMatches = update.clientHandle != nil && update.clientHandle == clientHandle
        mine = update.type == "dax_tx" && (update.id == daxStreamID || (daxStreamID == nil && handleMatches))
        if mine {
            if daxStreamID == nil { daxStreamID = update.id }
            if let tx = update.tx { daxStreamTX = tx }
        }
        lock.unlock()
        if update.type == "dax_tx" {
            note("← stream \(Self.hexID(update.id)) type=dax_tx"
                 + (update.clientHandle.map { " client_handle=\(Self.hexID($0))" } ?? "")
                 + (update.tx.map { " tx=\($0 ? 1 : 0)" } ?? "")
                 + (mine ? "  (ours)" : "  (another client's)"))
        }
        if mine {
            claimTransmitIfNeeded()
            beginStreamingIfReady()
        }
    }

    /// Once the stream id is known, claim transmit for it — once per stream,
    /// and whatever the status line said: the bench showed the radio
    /// reporting `tx=1` on a fresh stream by itself and still modulating
    /// nothing, and the clients that work send the claim unconditionally.
    /// The radio modulates only the dax_tx stream that has *called* this and
    /// drops packets from every other; without it a message keys the radio
    /// and puts silence on it.
    private func claimTransmitIfNeeded() {
        let claim: UInt32? = lock.withLock {
            guard let id = daxStreamID, !daxStreamTXClaimed, pendingClip != nil else { return nil }
            daxStreamTXClaimed = true
            return id
        }
        guard let claim else { return }
        sendVoiceCommand(Self.cmdStreamSetTX(claim))
    }

    /// The window a first play waits for the radio to answer the create and
    /// mark the stream as ours to transmit on. Nothing is keyed meanwhile.
    private func armConfirmTimer() {
        let timer = DispatchSource.makeTimerSource(queue: timerQueue)
        timer.schedule(deadline: .now() + streamConfirmTimeout)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let stillWaiting: Bool = self.lock.withLock {
                guard self.pendingClip != nil, !self.isStreaming else { return false }
                self.confirmTimer = nil
                return true
            }
            guard stillWaiting else { return }
            self.fail("The radio did not confirm the transmit audio stream in time. If another program on "
                      + "the network holds the radio's transmit audio (its transmit channel enabled), turn "
                      + "that off and try again.")
        }
        timer.resume()
        lock.withLock {
            confirmTimer?.cancel()
            confirmTimer = timer
        }
    }

    /// Stream id known, `tx=1` seen, a clip waiting: key and go.
    private func beginStreamingIfReady() {
        lock.lock()
        guard !isStreaming, let clip = pendingClip, let streamID = daxStreamID, daxStreamTX,
              let socket = udp else {
            lock.unlock()
            return
        }
        confirmTimer?.cancel()
        confirmTimer = nil
        isStreaming = true
        let number = playNumber
        retirePlayRepliesLocked()
        let daxReported = transmitDAXOn
        let daxWasOn = daxReported == true
        restoreDAXOffAfterPlay = !daxWasOn
        let start = packetSequence
        // Registered under the lock, so a stop that lands before the first
        // packet finds it and ends it — the streamer is single-use.
        let streamer = FlexDAXStreamer(sender: socket, intervalSeconds: FlexDAXPacketizer.packetInterval)
        self.streamer = streamer
        lock.unlock()

        let rate = FlexDAXPacketizer.sampleRate
        var samples = VoiceAudio.silence(seconds: Self.leadSeconds, sampleRate: rate).samples
        samples += clip.samples
        samples += VoiceAudio.silence(seconds: Self.tailSeconds, sampleRate: rate).samples
        let packets = FlexDAXPacketizer.packets(for: VoiceAudio(sampleRate: rate, samples: samples),
                                                streamID: streamID, startingSequence: start)
        lock.withLock { packetSequence = FlexDAXPacketizer.nextSequence(after: start, packetCount: packets.count) }
        note(String(format: "stream %@ confirmed tx=1; %d packets to send (peak %.2f)",
                    Self.hexID(streamID), packets.count, clip.peak))
        note(transmitSliceSummary())
        note(daxReported == nil
             ? "transmit source dax not reported; selected before keying"
             : daxWasOn ? "transmit source dax reported on; selected again before keying"
                        : "transmit source dax reported off; selected before keying")

        // Every play selects DAX, whatever was reported: the command is
        // idempotent and a report is from the past. It is put back after only
        // where the radio last reported it off (or never reported it) — so if
        // the radio had turned DAX off without saying so, it is left on.
        sendVoiceCommand(Self.cmdTransmitDAX(true))
        sendPlayKey()
        // A stop from another thread since the lock was let go has already
        // written its `xmit 0` — possibly before the `xmit 1` above reached
        // the wire — and stopped this streamer, which will now send nothing
        // and report nothing. Take the key back down unless another play has
        // since keyed it for itself.
        enum AfterKeyDown { case stream, unkey, leaveToTheNewPlay }
        let after: AfterKeyDown = lock.withLock {
            guard self.streamer !== streamer else { return .stream }
            return isStreaming ? .leaveToTheNewPlay : .unkey
        }
        switch after {
        case .stream:
            break
        case .unkey:
            sendPlayUnkey()
            if !daxWasOn { sendVoiceCommand(Self.cmdTransmitDAX(false)) }
            note("stopped before the key-down landed; unkeyed again")
            return
        case .leaveToTheNewPlay:
            return
        }
        streamer.stream(
            packets,
            onFirstPacket: { [weak self] in
                self?.note("first packet sent")
                self?.onTransmitAudioEvent?(number, .started)
            },
            onFinished: { [weak self] in
                guard let self else { return }
                // Nil when a stop already unkeyed and reported this play —
                // then there is nothing left to send or say.
                let restore: Bool? = self.lock.withLock {
                    guard self.isStreaming, self.streamer === streamer else { return nil }
                    self.isStreaming = false
                    self.pendingClip = nil
                    self.streamer = nil
                    defer { self.restoreDAXOffAfterPlay = false }
                    return self.restoreDAXOffAfterPlay
                }
                guard let restore else { return }
                let failures = socket.sendFailures
                if failures.count == 0 {
                    self.note("all \(packets.count) packets handed to the kernel from \(socket.localDescription), no send errors")
                } else {
                    let reason = failures.lastErrno.map { String(cString: strerror($0)) } ?? "?"
                    self.note("\(failures.count) of \(packets.count) sends failed — last error: \(reason)")
                }
                self.sendPlayUnkey()
                if restore { self.sendVoiceCommand(Self.cmdTransmitDAX(false)) }
                self.onTransmitAudioEvent?(number, .finished)
            }
        )
    }

    /// Nothing was keyed, or it has already been unkeyed: report and clear.
    /// Reported under the latest play's number — the one waiting to stream.
    private func fail(_ reason: String) {
        let number: Int = lock.withLock {
            pendingClip = nil
            pendingStreamCreateSeq = nil
            confirmTimer?.cancel()
            confirmTimer = nil
            return playNumber
        }
        note("failed: \(reason)")
        onTransmitAudioEvent?(number, .failed(reason))
    }

    // MARK: The session's UDP socket (both directions)

    struct SocketFailure: Error { let text: String }

    /// The session's socket, opened on first need. `isNew` says the caller
    /// must register its port (`client udpport`) — once per session, whichever
    /// direction got here first. Datagrams it hears go to the receive path.
    private func openSessionSocket() -> Result<(socket: any UDPReceiving, host: String, isNew: Bool), SocketFailure> {
        guard let host = (currentTransport() as? any NetworkTransport)?.hostName else {
            return .failure(SocketFailure(text: "This radio was not reached over the network, so it cannot "
                                          + "exchange audio with the Mac."))
        }
        let (existing, opening): ((any UDPReceiving)?, Int) = lock.withLock { (udp, session) }
        if let existing { return .success((existing, host, false)) }
        let socket: any UDPReceiving
        do {
            socket = try makeUDPSocket(host, Self.daxUDPPort)
        } catch {
            return .failure(SocketFailure(text: error.localizedDescription))
        }
        socket.onDatagram = { [weak self] data in self?.receiveDatagram(data) }
        socket.onReadFailure = { [weak self] reason in self?.sessionSocketFailed(reason) }
        enum Outcome { case mine, theirs(any UDPReceiving), sessionEnded }
        let outcome: Outcome = lock.withLock {
            guard session == opening else { return .sessionEnded }
            if let udp { return .theirs(udp) }
            udp = socket
            return .mine
        }
        // The radio disconnected while the socket was opening: it belongs to
        // no session, so it is closed rather than left for the next one.
        if case .sessionEnded = outcome {
            socket.close()
            return .failure(SocketFailure(text: "Disconnected from the radio."))
        }
        let winner: (any UDPReceiving)? = if case .theirs(let other) = outcome { other } else { nil }
        // Two callers raced and the other one won: keep its socket.
        if let winner {
            socket.close()
            return .success((winner, host, false))
        }
        return .success((socket, host, true))
    }

    // MARK: Receive audio over DAX (ReceiveAudioCapable)

    var receiveSampleRate: Double { FlexDAXPacketizer.sampleRate }

    /// Opens a `dax_rx` stream on the active slice's DAX channel: the
    /// slice's own when it has one, otherwise the lowest channel that no
    /// `dax_rx` stream status and no other slice shows in use, assigned to the
    /// slice. Sends, in order: `client udpport <p>` (first socket of the
    /// session only), `slice set <n> dax=<ch>` (only when the slice had 0),
    /// `stream create type=dax_rx dax_channel=<ch>`. Nothing that keys.
    func startReceiveAudio() {
        let starting: Int? = lock.withLock {
            guard case .idle = receive else { return nil }
            receive = .opening
            return session
        }
        guard let starting else { return }
        /// A disconnect (`stop()`) since this start began: it has already
        /// reset the receive state, so this start ends here, reported as a
        /// stream that ended because the radio went away.
        func sessionEnded() -> Bool {
            guard lock.withLock({ session != starting }) else { return false }
            Self.rttyLog.notice("dax_rx: disconnected while starting")
            onReceiveAudioEvent?(.stopped)
            return true
        }

        let opened: (socket: any UDPReceiving, host: String, isNew: Bool)
        switch openSessionSocket() {
        case .failure(let reason):
            if sessionEnded() { return }
            lock.withLock { receive = .idle }
            receiveFailed(reason.text)
            return
        case .success(let result):
            opened = result
        }
        if opened.isNew {
            Self.rttyLog.notice("udp: listening on \(opened.socket.localDescription, privacy: .public) for \(opened.host, privacy: .public)")
            sendReceiveCommand(Self.cmdClientUDPPort(opened.socket.localPort))
        }

        enum Choice { case sessionEnded, noSlice, channel(slice: Int, channel: Int, assign: Bool, why: String) }
        let choice: Choice = lock.withLock {
            guard session == starting else { return .sessionEnded }
            guard let active = slices.first(where: { $0.value.active == true }) else { return .noSlice }
            if let own = active.value.daxChannel, own > 0 {
                return .channel(slice: active.key, channel: own, assign: false,
                                why: "slice \(active.key)'s own channel")
            }
            let inUse = Set(daxRXStreams.values).union(
                slices.filter { $0.key != active.key }.compactMap { $0.value.daxChannel }.filter { $0 > 0 })
            var channel = 1
            while inUse.contains(channel) { channel += 1 }
            let shown = inUse.sorted().map(String.init).joined(separator: ",")
            return .channel(slice: active.key, channel: channel, assign: true,
                            why: "slice \(active.key) had none; lowest free (in use: \(shown.isEmpty ? "none" : shown))")
        }
        if case .sessionEnded = choice, sessionEnded() { return }
        guard case let .channel(slice, channel, assign, why) = choice else {
            lock.withLock { receive = .idle }
            receiveFailed("The radio has not reported an active slice yet, so there is nothing to listen to.")
            return
        }
        Self.rttyLog.notice("dax_rx: channel \(channel) — \(why, privacy: .public)")
        if assign {
            sendReceiveCommand(Self.cmdSliceDAX(slice: slice, channel: channel))
            lock.withLock {
                guard session == starting else { return }
                receiveAssignedSlice = slice
                slices[slice]?.daxChannel = channel
            }
        }
        // Numbered under the lock that records it, so the reply cannot land
        // before the driver knows which command it answers.
        let body = Self.cmdStreamCreateDAXRX(channel: channel)
        let n: Int? = lock.withLock {
            guard session == starting else { return nil }
            seq += 1
            receive = .creating(seq: seq, channel: channel)
            return seq
        }
        guard let n else {
            _ = sessionEnded()
            return
        }
        currentTransport()?.write("C\(n)|\(body)\n")
        Self.rttyLog.notice("→ C\(n)|\(body, privacy: .public)")
    }

    /// Removes the stream (or, before the radio has named it, removes it
    /// when it does), gives back a channel this driver assigned, reports
    /// `.stopped`. Nothing when no stream is open or being opened.
    func stopReceiveAudio() {
        guard let stats = endReceiveStream() else { return }
        Self.rttyLog.notice("dax_rx: stopped (\(stats.0) packets, \(stats.1) samples, \(stats.2) dropped since the last count)")
        onReceiveAudioEvent?(.stopped)
    }

    /// Ends the receive stream from this side: removes it (or marks its
    /// create abandoned), gives back a channel this driver assigned, and
    /// returns the counts not yet logged. Nil when none was open or opening.
    private func endReceiveStream() -> (Int, Int, Int)? {
        let stopped: (streamID: UInt32?, giveBack: Int?, stats: (Int, Int, Int))? = lock.withLock {
            let id: UInt32?
            switch receive {
            case .idle, .opening: return nil
            case .creating(let seq, let channel):
                abandonedReceiveCreates.append((seq, channel))
                id = nil
            case .running(let running, _):
                id = running
            }
            receive = .idle
            defer { receiveAssignedSlice = nil }
            return (id, receiveAssignedSlice, takeReceiveStatsLocked())
        }
        guard let stopped else { return nil }
        let (streamID, giveBack, stats) = stopped
        if let streamID { sendReceiveCommand(Self.cmdStreamRemove(streamID)) }
        if let giveBack { giveBackChannel(slice: giveBack) }
        return stats
    }

    /// The session socket stopped reading by itself: receive audio can no
    /// longer arrive, so a receive stream ends as a failure with the reason
    /// — the pane says why rather than going quiet.
    private func sessionSocketFailed(_ reason: String) {
        Self.rttyLog.notice("udp: the session socket stopped reading — \(reason, privacy: .public)")
        guard endReceiveStream() != nil else { return }
        receiveFailed("The Mac's audio socket for the radio stopped working (\(reason)), so receive audio stopped.")
    }

    /// Gives back the channel receive assigned to `slice` — unless the
    /// transmit claim has since named that slice's channel, which makes it
    /// the transmit side's. A transmit claim's channel is left set for the
    /// rest of the session and after it, as it always was before receive
    /// existed.
    private func giveBackChannel(slice: Int) {
        let heldBy: Int? = lock.withLock {
            guard let claim = daxTXClaimedSlice, claim.slice == slice,
                  claim.channel == slices[slice]?.daxChannel else { return nil }
            return claim.channel
        }
        if let heldBy {
            Self.rttyLog.notice("dax_rx: slice \(slice) keeps channel \(heldBy) — the transmit claim uses it")
            return
        }
        sendReceiveCommand(Self.cmdSliceDAX(slice: slice, channel: 0))
        lock.withLock { slices[slice]?.daxChannel = 0 }
    }

    @discardableResult
    private func sendReceiveCommand(_ body: String) -> Int {
        let n = sendCommand(body)
        Self.rttyLog.notice("→ C\(n)|\(body, privacy: .public)")
        return n
    }

    /// The reply to a `dax_rx` create, if `reply` is one. True when it was.
    private func handleReceiveReply(_ reply: (seq: Int, code: UInt32, message: String)) -> Bool {
        let id = Self.parseHex(Substring(reply.message.trimmingCharacters(in: .whitespaces)))
        enum Outcome { case notOurs, waiting, started(UInt32, Int), refused(Int?), abandoned(UInt32?) }
        let outcome: Outcome = lock.withLock {
            if case .creating(let seq, let channel) = receive, seq == reply.seq {
                guard reply.code == 0 else {
                    receive = .idle
                    defer { receiveAssignedSlice = nil }
                    return .refused(receiveAssignedSlice)
                }
                guard let id else { return .waiting }
                receive = .running(id: id, channel: channel)
                return .started(id, channel)
            }
            if let index = abandonedReceiveCreates.firstIndex(where: { $0.seq == reply.seq }) {
                // Without an id the status line names it; the entry stays.
                guard reply.code != 0 || id != nil else { return .abandoned(nil) }
                abandonedReceiveCreates.remove(at: index)
                return .abandoned(reply.code == 0 ? id : nil)
            }
            return .notOurs
        }
        switch outcome {
        case .notOurs:
            return false
        case .waiting:
            Self.rttyLog.notice("← R\(reply.seq)|0|\(reply.message, privacy: .public) — no id; waiting for the stream status")
        case .started(let id, let channel):
            Self.rttyLog.notice("← R\(reply.seq)|0|\(reply.message, privacy: .public)")
            receiveStarted(id: id, channel: channel)
        case .refused(let giveBack):
            Self.rttyLog.notice("← R\(reply.seq)|\(String(format: "%08X", reply.code), privacy: .public)|\(reply.message, privacy: .public)")
            if let giveBack { giveBackChannel(slice: giveBack) }
            receiveFailed(Self.receiveRefusedText(code: reply.code))
        case .abandoned(let id):
            Self.rttyLog.notice("← R\(reply.seq)|\(String(format: "%08X", reply.code), privacy: .public)|\(reply.message, privacy: .public) — stopped before the answer")
            if let id { sendReceiveCommand(Self.cmdStreamRemove(id)) }
        }
        return true
    }

    /// A `dax_rx` status line: the channel bookkeeping every such line feeds,
    /// and, for ours, the id when the reply did not carry it, or its removal.
    private func handleReceiveStreamStatus(_ update: StreamUpdate) {
        enum Outcome { case none, started(UInt32, Int), lost, removeAbandoned(UInt32) }
        let (outcome, mine): (Outcome, Bool) = lock.withLock {
            if update.removed {
                daxRXStreams[update.id] = nil
                if case .running(let id, _) = receive, id == update.id {
                    receive = .idle
                    return (.lost, true)
                }
                return (.none, false)
            }
            guard update.type == "dax_rx" else { return (.none, false) }
            if let channel = update.daxChannel { daxRXStreams[update.id] = channel }
            let ourHandle = update.clientHandle != nil && update.clientHandle == clientHandle
            switch receive {
            case .running(let id, _) where id == update.id:
                return (.none, true)
            case .creating(_, let channel) where ourHandle && update.daxChannel == channel:
                receive = .running(id: update.id, channel: channel)
                return (.started(update.id, channel), true)
            default:
                if ourHandle, let index = abandonedReceiveCreates.firstIndex(where: { $0.channel == update.daxChannel }) {
                    abandonedReceiveCreates.remove(at: index)
                    return (.removeAbandoned(update.id), true)
                }
                return (.none, false)
            }
        }
        if update.type == "dax_rx" || mine {
            Self.rttyLog.notice("← stream \(Self.hexID(update.id), privacy: .public)\(update.removed ? " removed" : "", privacy: .public) type=\(update.type ?? "?", privacy: .public) dax_channel=\(update.daxChannel.map(String.init) ?? "?", privacy: .public) client_handle=\(update.clientHandle.map(Self.hexID) ?? "?", privacy: .public)\(mine ? "  (ours)" : "  (another client's)", privacy: .public)")
        }
        switch outcome {
        case .none: break
        case .started(let id, let channel): receiveStarted(id: id, channel: channel)
        case .removeAbandoned(let id): sendReceiveCommand(Self.cmdStreamRemove(id))
        case .lost:
            let giveBack: Int? = lock.withLock {
                defer { receiveAssignedSlice = nil }
                _ = takeReceiveStatsLocked()
                return receiveAssignedSlice
            }
            if let giveBack { giveBackChannel(slice: giveBack) }
            receiveFailed("The radio closed the receive audio stream.")
        }
    }

    private func receiveStarted(id: UInt32, channel: Int) {
        Self.rttyLog.notice("dax_rx: stream \(Self.hexID(id), privacy: .public) on channel \(channel) is ours; listening")
        let timer = DispatchSource.makeTimerSource(queue: timerQueue)
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in self?.logReceiveStats() }
        lock.withLock {
            receiveStatsTimer?.cancel()
            receiveStatsTimer = timer
            receivePackets = 0
            receiveSamples = 0
            receiveDropped = 0
        }
        timer.resume()
        onReceiveAudioEvent?(.started)
    }

    /// Once a second while the stream runs — never per packet.
    private func logReceiveStats() {
        let stats: (Int, Int, Int)? = lock.withLock {
            guard case .running = receive else { return nil }
            defer { receivePackets = 0; receiveSamples = 0; receiveDropped = 0 }
            return (receivePackets, receiveSamples, receiveDropped)
        }
        guard let stats else { return }
        Self.rttyLog.notice("dax_rx: \(stats.0) packets, \(stats.1) samples delivered, \(stats.2) dropped in the last second")
    }

    /// Cancels the once-a-second count and returns what it had not yet
    /// logged. Caller holds the lock.
    private func takeReceiveStatsLocked() -> (Int, Int, Int) {
        receiveStatsTimer?.cancel()
        receiveStatsTimer = nil
        defer { receivePackets = 0; receiveSamples = 0; receiveDropped = 0 }
        return (receivePackets, receiveSamples, receiveDropped)
    }

    /// The once-a-second counts as they stand: packets for our running
    /// `dax_rx` stream's id, samples delivered from them, and those of them
    /// the parser refused. What the next count line will say.
    var receiveCounts: (packets: Int, samples: Int, dropped: Int) {
        lock.withLock { (receivePackets, receiveSamples, receiveDropped) }
    }

    /// A datagram on the session socket, on its read thread. Delivered when
    /// it is a packet of our running `dax_rx` stream. A datagram that names
    /// another stream's id, or none, is not this stream's and is not counted;
    /// one that names ours and does not parse is counted as dropped — the
    /// bench's signal that the radio sends a packet class the parser refuses.
    private func receiveDatagram(_ data: Data) {
        let running: UInt32? = lock.withLock {
            guard case .running(let id, _) = receive else { return nil }
            return id
        }
        guard let streamID = running, FlexDAXPacketizer.claimedStreamID(of: data) == streamID else { return }
        lock.withLock { receivePackets += 1 }
        guard let samples = FlexDAXPacketizer.receivedSamples(from: data, streamID: streamID) else {
            lock.withLock { receiveDropped += 1 }
            return
        }
        guard !samples.isEmpty else { return }
        lock.withLock { receiveSamples += samples.count }
        onReceiveAudio?(samples)
    }

    private func receiveFailed(_ reason: String) {
        Self.rttyLog.notice("dax_rx: failed — \(reason, privacy: .public)")
        onReceiveAudioEvent?(.failed(reason))
    }
}
