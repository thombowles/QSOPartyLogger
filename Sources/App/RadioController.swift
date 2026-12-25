import AppKit
import Foundation
import Observation
import os

/// Where the radio link stands, as one value the radio bar can render.
/// Top-level (not nested in `RadioController`) so nonisolated UI helpers can
/// touch it — a type nested in a `@MainActor` class inherits the isolation.
enum RadioConnectionPhase: Sendable {
    /// No transport. The button reads "Connect".
    case disconnected
    /// Transport is up, nothing heard yet, validation clock still running.
    case waitingForRadio
    /// The validation window elapsed without a word from the radio. The
    /// link stays up — a late answer still promotes to `.connected`.
    case unresponsive
    /// The radio has actually answered — the only state that earns
    /// a "Disconnect" button.
    case connected
}

/// A connection problem, shaped for the radio bar: `summary` fits inline,
/// `detail` feeds the tooltip.
struct RadioConnectionError: Equatable, Sendable {
    var summary: String
    var detail: String
}

/// Whether recordings on this Mac can reach the connected radio, and how.
/// Top-level for the same reason `RadioConnectionPhase` is: the editor's
/// status wording is a nonisolated pure function of it.
enum VoicePathStatus: Equatable, Sendable {
    /// This radio takes no audio from the Mac. Phone keys use its own
    /// memories if it has any, and the editor says so.
    case unsupported
    /// Supported, but not set up — the reason is what the operator must fix.
    case notReady(reason: String)
    /// Ready over the radio's own network connection.
    case readyOverNetwork
    /// Ready through a sound card, to the named output device.
    case readyOverDevice(name: String)

    var isReady: Bool {
        switch self {
        case .readyOverNetwork, .readyOverDevice: true
        case .unsupported, .notReady: false
        }
    }
}

/// Whether the F-keys can send RTTY right now — its own status, not the phone
/// path's (design 2026-12-09, "Transmit"): RTTY needs the radio's own audio
/// stream and the radio in the data mode RTTY uses on it, and never a phone
/// output device, a recording or a PTT choice. Top-level for the same reason
/// `VoicePathStatus` is.
enum RTTYPathStatus: Equatable, Sendable {
    case ready
    /// Nothing is sent; the reason is shown to the operator as it stands.
    case notReady(reason: String)

    var isReady: Bool { self == .ready }

    var reason: String? {
        if case .notReady(let reason) = self { return reason }
        return nil
    }
}

/// How the RTTY on the air ended, for whoever waited on it
/// (`RadioController.waitUntilRTTYIdle`).
enum RTTYSendEnd: Equatable, Sendable {
    /// The radio's own end of the last message.
    case finished
    /// Failed, stopped by the radio or by this side, never started, or the
    /// wait was cancelled.
    case notFinished
}

/// Glue between the hardware layer and SwiftUI: connection lifecycle, live
/// radio state, and CW sending over the selected backend.
@MainActor
@Observable
final class RadioController {

    typealias ConnectionPhase = RadioConnectionPhase
    typealias ConnectionError = RadioConnectionError

    /// The app's one radio. Every log window holds this instance, the way it
    /// holds `AppSettings.shared`: a serial port is one stream of bytes, and
    /// two controllers each polling it split every CAT response between two
    /// parsers (2026-08-22, `lsof`: two descriptors on one
    /// `/dev/cu.usbserial-*`, both mid-read). Lazy, so the first window builds
    /// it and nothing at launch does. Tests build their own with `init()`.
    static let shared = RadioController()

    private(set) var isConnected = false
    /// The radio's state as the app shows, logs, spots and tunes it. While
    /// the RTTY pane shows, `frequencyHz` is the mark, converted from the
    /// dial the driver reported through the one conversion here
    /// (`markHz(dialHz:relation:)`); in every other case it is what the
    /// driver reported.
    var radioState: RadioState? {
        guard var state = reportedState else { return nil }
        if let relation = rttyMarkRelation {
            state.frequencyHz = Self.markHz(dialHz: state.frequencyHz, relation: relation)
        }
        return state
    }
    /// The state exactly as the driver last reported it — the dial.
    private var reportedState: RadioState?
    /// The dial as the driver last reported it, whatever the pane: a
    /// distance measured in it is a distance the radio moved, never a change
    /// in what the shown number means.
    var reportedFrequencyHz: Int? { reportedState?.frequencyHz }
    /// How the connected driver said its dial relates to the mark, read with
    /// its last state report; nil when the radio is not in the data mode
    /// RTTY uses on it, or its driver makes no statement
    /// (`RTTYTonesCapable`).
    private(set) var rttyDialRelation: RTTYDialRelation? {
        didSet {
            reanchorCommandedFrequency()
            stopRTTYIfThePaneWent()
            stopRTTYIfTheRelationChangedKind(from: oldValue)
        }
    }
    /// Whether the link to WSJT-X is running (listening, linked, or lost) —
    /// set by `DigitalLink`. While it runs WSJT-X may hold the radio, so the
    /// RTTY pane does not show and the frequency stays the dial.
    var digitalLinkIsUp = false {
        didSet { reanchorCommandedFrequency(); stopRTTYIfThePaneWent() }
    }
    /// The relation `lastCommandedHz` was written under — what the shown
    /// number meant when it was kept.
    @ObservationIgnored private var commandedUnder: RTTYDialRelation?
    private(set) var lastError: ConnectionError?
    /// The station's digital mode — what a contact is logged as while the radio
    /// reports its one data mode ("RTTY" from every driver: a radio cannot know
    /// what the sound card is sending). It lives here, beside the shared
    /// connection, because it is a fact about the station and not about a log:
    /// two contest tabs on one radio must not log two different modes from it.
    /// Logged as declared in every contest: one that bars it gets a row worth
    /// nothing and the radio bar's standing note (`ModeCatalog.notices`).
    /// Not persisted; "RTTY" until the operator types otherwise.
    var digitalRawMode = "RTTY" {
        didSet { reanchorCommandedFrequency(); stopRTTYIfThePaneWent() }
    }
    /// How long a silent radio gets before `.unresponsive` — app-layer
    /// policy, not a per-radio constant. Tunable so tests need not wait 4 s.
    var validationWindow: TimeInterval = 4
    /// Set by the validation task when the window closes unanswered.
    private var validationExpired = false

    /// The error shown when the validation window closes unanswered —
    /// separated out so the wording is testable without a transport.
    /// `hint` is the connected radio's own advice for a silent link, from its
    /// descriptor — appended as given, so this layer never learns which radio
    /// it is about.
    static func unresponsiveError(target: String, isNetwork: Bool, hint: String? = nil) -> ConnectionError {
        let networkHint = isNetwork
            ? " If macOS asked about finding devices on the local network, allow it (System "
                + "Settings → Privacy & Security → Local Network → KE5CW Contest Logger)."
            : ""
        let radioHint = hint.map { " \($0)" } ?? ""
        return ConnectionError(
            summary: "Radio not answering",
            detail: "Connected to \(target), but the radio isn't answering. "
                + "Check power, cable/network, and settings. The connection stays up — the "
                + "frequency display will light up as soon as the radio responds.\(networkHint)\(radioHint)"
        )
    }

    /// Pure phase derivation — the truth table behind `connectionPhase`.
    /// A radio that has answered is connected even if the validation clock
    /// ran out first: a late answer wins.
    static func phase(
        transportUp: Bool, radioAnswered: Bool, validationExpired: Bool
    ) -> ConnectionPhase {
        guard transportUp else { return .disconnected }
        if radioAnswered { return .connected }
        return validationExpired ? .unresponsive : .waitingForRadio
    }

    var connectionPhase: ConnectionPhase {
        Self.phase(
            transportUp: isConnected,
            radioAnswered: radioState != nil,
            validationExpired: validationExpired
        )
    }
    private(set) var nowSending: String?
    /// Keyer speed the radio last reported (its front-panel speed knob) —
    /// observed by the UI to sync `AppSettings.wpm`.
    private(set) var radioReportedWPM: Int?
    /// What the connected radio can do about voice memories. `.unsupported`
    /// until a driver says otherwise, which is the honest default: a driver
    /// that does not conform never reports, and never claims a capability.
    private(set) var voiceStatus: VoiceKeyerStatus = .unsupported
    /// True while the radio reports a voice message actually playing.
    private(set) var isVoicePlaying = false
    /// The message bank the radio was last observed in, or nil on a radio with
    /// no banks. Shown rather than corrected: the app leaves the bank where the
    /// last play put it, which changes what the front panel's buttons address.
    private(set) var voiceBank: Int?

    /// Whether recordings on this Mac can reach the connected radio, and how.
    /// `.unsupported` until a driver offers a path — the same honest default
    /// as `voiceStatus`.
    private(set) var voicePathStatus: VoicePathStatus = .unsupported
    /// Built per play so a stale engine never survives a device change; tests
    /// hand in a fake.
    var makeVoicePlayer: () -> any VoicePlaying = { VoicePlayer(output: EngineAudioOutput()) }
    /// UID → the device's name if it is present now. Tests inject; the app
    /// asks CoreAudio.
    var resolveOutputDevice: (String) -> String? = { AudioDevices.device(uid: $0)?.name }
    /// Builds the connected radio's driver from its descriptor. Tests hand in
    /// a fake that records what it is told; the app asks the descriptor.
    var makeDriver: (RadioDescriptor) -> any RadioDriver = { $0.makeDriver() }
    /// Builds the transport for a radio reached over the network, from its
    /// host and port. Tests hand in one that records; the app dials TCP.
    var makeNetworkTransport: (String, UInt16) -> any SerialTransport = { TCPTransport(host: $0, port: $1) }
    /// The reason shown while the sound-card path has no device chosen.
    nonisolated static let chooseOutputReason = "Choose the radio's audio output in Messages → Phone."

    // RTTY heard through a sound card — see the RTTY extension.

    /// Builds the receive source for the input device with this UID. Tests
    /// hand in a fake; the app builds a capture that opens nothing until the
    /// pane starts it.
    var makeSoundCardReceive: (String) -> any ReceiveAudioSource = { SoundCardReceiveAudio(deviceUID: $0) }
    /// The number CoreAudio gives the input device with this UID now, nil
    /// when it is absent. A device enumerated again — a replug, a hub reset —
    /// comes back under a new number. Tests inject; the app asks CoreAudio.
    var audioInputDeviceID: (String) -> UInt32? = { AudioDevices.inputDeviceID(uid: $0) }
    /// Runs `settled` on the main actor once the input picker has rested —
    /// ⌥⌘I steps past devices faster than any of them should be opened.
    /// Tests run it by hand.
    var rttyInputSettle: (@escaping @MainActor @Sendable () -> Void) -> Void = { settled in
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(RadioController.rttyInputSettleMs)) {
            MainActor.assumeIsolated { settled() }
        }
    }
    nonisolated static let rttyInputSettleMs = 400
    /// Starts watching the Mac's list of audio devices; `onChange` runs on
    /// the main actor after each change, for as long as the returned token
    /// is held. Tests hand in one they fire by hand.
    var watchAudioDevices: (@escaping @MainActor @Sendable () -> Void) -> AnyObject = {
        AudioDeviceListWatcher(onChange: $0)
    }
    /// The sound-card source for the connected radio, nil when it has none.
    private(set) var soundCardSource: (any ReceiveAudioSource)?
    /// The device it was built for.
    @ObservationIgnored private var soundCardUID: String?
    /// The device's number when the list was last looked at; nil when it
    /// was absent. A return, or a new number, is a new source.
    @ObservationIgnored private var soundCardDeviceID: UInt32?
    @ObservationIgnored private var audioDeviceWatch: AnyObject?
    /// Counts changes to the chosen input; only the latest settles.
    @ObservationIgnored private var rttyInputStep = 0
    @ObservationIgnored private var rttyInputSettings: AppSettings?
    /// The device chosen, as of the last refresh.
    private(set) var rttyInputDeviceChosen = false

    /// The network path's own log — what the driver sent and heard — for
    /// the Phone tab's Details disclosure. Empty on every other path.
    /// Snapshotted after each play and event (the driver's list is not
    /// observable), and on `refreshVoiceLog()` when the disclosure opens.
    private(set) var voiceLog: [String] = []

    func refreshVoiceLog() {
        voiceLog = streamer?.transmitAudioTranscript ?? []
    }

    /// The serial ports on offer. Tests inject; the app asks IOKit.
    var enumeratePorts: () -> [SerialPortInfo] = { SerialPortEnumerator.availablePorts() }
    var availablePorts: [SerialPortInfo] = []

    private var transport: (any SerialTransport)?
    private var driver: (any RadioDriver)?
    private var directKeyer: CWKeyer?
    private var internalKeyer: RadioInternalKeyer?
    private var voiceDriver: (any VoiceMessageCapable)?
    /// The two ways a recording reaches the radio; at most one is non-nil,
    /// and both are nil on a radio that takes no audio from the Mac.
    private var streamer: (any AudioStreamTransmitCapable)?
    private var transmitControl: (any TransmitControlCapable)?
    /// The key for a linked program on a radio with no `transmitControl` —
    /// one whose own recordings go out as a stream. Never used for a
    /// recording: that radio's one path for those is still the stream.
    private var programTransmit: (any ProgramTransmitCapable)?
    private var voicePlayer: (any VoicePlaying)?
    /// True from `playRecording` until its terminal event — the recordings
    /// path's own flag, so an abort can end it without touching the radio's
    /// DVR bookkeeping.
    private var recordingIsPlaying = false
    /// Bumped per play — recordings and RTTY share the one counter. It is the
    /// number the network path is given with each play and names in each
    /// event, so an event from a play that was replaced — a late `.stopped`
    /// or `.finished` from the message before — is ignored.
    private var recordingGeneration = 0
    /// The line said when an event names a play that is not the one in
    /// flight.
    private static let voiceEventLog = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "voice")
    private var sendingClearTask: Task<Void, Never>?
    /// Which path owns `nowSending`, so the CW timer and the radio's real
    /// end-of-playback signal cannot clear each other's badge.
    private var nowSendingIsVoice = false
    /// What `nowSending` (and `nowSendingIsVoice`) held before the most
    /// recent voice claim, so a `.busy` refusal can put it back. The press
    /// that got refused never actually claimed anything — the *previous*
    /// play is still the one pending or on the air. Every other write to the
    /// badge discards this, so a stale slot can never be restored over
    /// newer state.
    private var badgeBeforeVoiceClaim: (text: String?, isVoice: Bool)?

    // RTTY on the air — the same stream and the same events, each naming
    // its play's generation, a recording uses (`recordingDidReport`); see the RTTY extension.

    /// True from `sendRTTY` until the message on the air, and any queued
    /// behind it, has ended — by the radio's own terminal event, or a stop.
    private(set) var rttyIsSending = false
    /// The pane the sent lines go to, and whose decoding pauses while this
    /// station transmits. The log window sets it; nil means the app's one.
    @ObservationIgnored var rttyStore: RTTYStore?
    /// The generation of the RTTY message on the air, nil when none: its
    /// events are the ones `recordingDidReport` hands to RTTY.
    @ObservationIgnored private var rttyGeneration: Int?
    /// The one message waiting for the one on the air to end; a newer one
    /// replaces it. Its level, and on a sound-card radio its output, PTT and
    /// lead, are the ones in force when it was asked for.
    @ObservationIgnored private var rttyQueued: (text: String, level: Double, out: RTTYSoundCardOut)?
    /// The player of the RTTY message on the air through a sound card — its
    /// own handle, so the recordings' bookkeeping never ends an RTTY message.
    @ObservationIgnored private var rttyPlayer: (any VoicePlaying)?
    /// The radio's own modem, while the RTTY message on the air is its: Esc
    /// and every other stop go to it, and to nothing else.
    @ObservationIgnored private var rttyTextOnAir: (any TextModemCapable)?
    /// Which modem sends and reads RTTY on a radio that has both, as the
    /// settings held it at the last refresh (`refreshRTTYPath`).
    private(set) var rttyModemChoice: RTTYModemChoice = .radioModem
    /// The road the connected driver was last told (`selectTextModem`); nil
    /// before it is told, so it is told once at connect and then only on a
    /// change.
    @ObservationIgnored private var toldTextModem: Bool?
    /// Tests only; nil in the app. Every way the path stops being ready
    /// today also stops RTTY and empties the queue first, so the queued
    /// start's own readiness check cannot otherwise be reached in a test.
    @ObservationIgnored var rttyStatusForcedForTesting: RTTYPathStatus?
    /// Callers of `waitUntilRTTYIdle`, resumed when RTTY goes idle.
    @ObservationIgnored private var rttyWaiters: [UUID: CheckedContinuation<RTTYSendEnd, Never>] = [:]
    @ObservationIgnored private var terminationObserver: (any NSObjectProtocol)?

    private var validationTask: Task<Void, Never>?
    private(set) var connectedDescriptor: RadioDescriptor?

    /// True while the radio reports TX, or while the app is sending a macro.
    /// A rig in QSK drops its TX flag between CW elements — first seen on a K3,
    /// but a property of QSK rather than of that model — which made the badge
    /// flicker mid-macro. Holding it for the estimated send duration is
    /// unconditional: no radio is special-cased here, and one that reports TX
    /// continuously is unaffected, since it is transmitting either way.
    var isTransmitting: Bool {
        (radioState?.isTransmitting ?? false) || nowSending != nil
    }

    init() {
        refreshPorts()
    }

    func refreshPorts() {
        availablePorts = enumeratePorts()
    }

    func clearError() {
        lastError = nil
    }

    func connect(settings: AppSettings) {
        disconnect()
        guard let descriptor = RadioRegistry.descriptor(id: settings.radioID) else {
            lastError = ConnectionError(
                summary: "Unknown radio",
                detail: "No radio matches the saved id '\(settings.radioID)'. "
                    + "Pick a radio in the radio bar and connect again."
            )
            return
        }

        let newTransport: any SerialTransport
        switch descriptor.connection {
        case .serial:
            guard !settings.portPath.isEmpty else {
                lastError = ConnectionError(
                    summary: "No serial port selected",
                    detail: "Choose a serial port in the radio bar, then Connect. "
                        + "The ⟳ button rescans if the adapter was just plugged in."
                )
                return
            }
            let newPort = SerialPort(path: settings.portPath)
            do {
                try newPort.open(baudRate: settings.baudRate)
            } catch {
                lastError = ConnectionError(
                    summary: "Couldn't open port",
                    detail: error.localizedDescription
                )
                return
            }
            newTransport = newPort

        case .network(let defaultPort):
            let host = settings.tcpHost.trimmingCharacters(in: .whitespaces)
            guard !host.isEmpty else {
                lastError = ConnectionError(
                    summary: "No radio address",
                    detail: "Enter the radio's IP address or hostname in the radio bar, "
                        + "then Connect."
                )
                return
            }
            let port = (1...65535).contains(settings.tcpPort) ? UInt16(settings.tcpPort) : defaultPort
            let network = makeNetworkTransport(host, port)
            (network as? TCPTransport)?.onDisconnect = { [weak self] reason in
                Task { @MainActor [weak self] in
                    self?.transportDidDisconnect(reason: reason)
                }
            }
            try? network.open(baudRate: 0)  // connects asynchronously; validation reports failures
            newTransport = network
        }

        let newDriver = makeDriver(descriptor)
        newDriver.onStateChange = { [weak self] state in
            Task { @MainActor [weak self] in
                self?.driverDidReportState(state)
            }
        }
        newDriver.onKeyerSpeedChange = { [weak self] wpm in
            Task { @MainActor [weak self] in
                self?.radioReportedWPM = wpm
            }
        }
        // Voice memories are an optional capability: a driver either conforms
        // or the radio has none. Nothing is stubbed (Article 11). Wired
        // before `start()` — like the two callbacks above — because `start`
        // writes `OM;` immediately and the driver only fires on a *change*,
        // so a reply that beat a later assignment would be lost for good.
        if var voice = newDriver as? any VoiceMessageCapable {
            voice.onVoiceKeyerStatusChange = { [weak self] status in
                Task { @MainActor [weak self] in self?.voiceDidChangeStatus(status) }
            }
            voice.onVoicePlaybackChange = { [weak self] playing in
                Task { @MainActor [weak self] in self?.voiceDidChangePlayback(playing) }
            }
            voice.onVoiceMessageDropped = { [weak self] memory, reason in
                Task { @MainActor [weak self] in self?.voiceMessageWasDropped(memory, reason) }
            }
            voice.onVoiceBankChange = { [weak self] bank in
                Task { @MainActor [weak self] in self?.voiceDidChangeBank(bank) }
            }
            voiceDriver = voice
        }
        // The two ways a recording made here can reach the radio. Optional
        // capabilities like the one above: a driver conforms to one, or the
        // radio takes no audio from the Mac and the phone keys say so. Wired
        // before `start()` for the same reason the voice callbacks are.
        transmitControl = newDriver as? any TransmitControlCapable
        if let streaming = newDriver as? any AudioStreamTransmitCapable {
            // Each event names its play: the number this side gave it.
            streaming.onTransmitAudioEvent = { [weak self] play, event in
                Task { @MainActor [weak self] in self?.recordingDidReport(event, generation: play) }
            }
            streamer = streaming
        }
        // The key for a linked program, where the driver has one of its own.
        // A report that it was lost is believed only from the driver that is
        // still the connected one.
        if let keyable = newDriver as? any ProgramTransmitCapable {
            let reporting = ObjectIdentifier(newDriver)
            keyable.onProgramTransmitLost = { [weak self] reason in
                Task { @MainActor [weak self] in
                    guard let self, let driver = self.driver, ObjectIdentifier(driver) == reporting else { return }
                    self.relayedTransmitWasLost(reason)
                }
            }
            programTransmit = keyable
        }
        // The radio's own modem: its events name their play, as the
        // stream's do. Told which road the operator chose before it starts,
        // so its first report is already about that road; told again only
        // when the choice changes (`applyModemChoice`).
        if let modem = newDriver as? any TextModemCapable {
            modem.onTextSendEvent = { [weak self] play, event in
                Task { @MainActor [weak self] in self?.recordingDidReport(event, generation: play) }
            }
            let onModem = !(newDriver is any RTTYTonesCapable) || settings.rttyModemChoice == .radioModem
            rttyModemChoice = settings.rttyModemChoice
            toldTextModem = onModem
            modem.selectTextModem(onModem)
        }

        newDriver.start(transport: newTransport)

        // A radio with key lines is keyed directly and only directly; one
        // without them keys through its own keyer (Article 11). Exactly one of
        // these two is built, and `RadioRegistryTests` proves no descriptor
        // can be registered that would build both or neither.
        if descriptor.supportsDirectKeying {
            let keyer = CWKeyer(transport: newTransport, config: settings.keyerLineConfig, wpm: settings.wpm)
            keyer.onSending = { [weak self] text in
                Task { @MainActor [weak self] in
                    // A chunk from a send a relayed transmit has since
                    // replaced must not paint over the badge of the key held.
                    guard self?.relayedTransmitLabel == nil else { return }
                    self?.nowSending = text
                    // A chunk from a queued CW send may start while the voice
                    // path still (wrongly) thinks it owns the badge — every
                    // writer of `nowSending` must also claim `nowSendingIsVoice`,
                    // or a later voice end-of-playback signal would clear this
                    // chunk's badge instead of leaving it alone.
                    self?.nowSendingIsVoice = false
                    self?.badgeBeforeVoiceClaim = nil
                }
            }
            keyer.onFinished = { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    // A send that began while this hop was in flight owns the
                    // badge now — only the genuinely idle keyer clears it, and
                    // never the badge of a relayed transmit still held.
                    guard self.directKeyer?.isIdle == true, self.relayedTransmitLabel == nil else { return }
                    self.nowSending = nil
                }
            }
            directKeyer = keyer
        }

        transport = newTransport
        driver = newDriver
        internalKeyer = (newDriver as? any InternalKeyerDriver).map {
            RadioInternalKeyer(driver: $0, wpm: settings.wpm)
        }
        connectedDescriptor = descriptor
        isConnected = true
        refreshVoicePath(settings: settings)
        refreshRTTYPath(settings: settings)

        // Every connect gets the response check. A TCP connection to the
        // wrong IP "succeeds" silently, and an opened serial port with a
        // powered-off radio looks identical — the phase (and the bar) must
        // say which link actually proved out.
        startValidation(settings: settings)
    }

    /// Auto-connect on document open. Silently does nothing when the target
    /// isn't configured (or a serial port isn't currently present); otherwise
    /// connects — and `connect` verifies the radio actually answers.
    func autoConnect(settings: AppSettings) {
        guard !isConnected else { return }
        guard let descriptor = RadioRegistry.descriptor(id: settings.radioID) else { return }
        switch descriptor.connection {
        case .serial:
            refreshPorts()
            guard !settings.portPath.isEmpty,
                  availablePorts.contains(where: { $0.path == settings.portPath }) else { return }
        case .network:
            guard !settings.tcpHost.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        }

        connect(settings: settings)
    }

    /// How many log windows are showing this connection. The connection is
    /// the app's, not any one window's: the first window brings it up
    /// (`autoConnect`), and it comes down with the last — never because *a*
    /// window closed while another was still logging on it.
    private(set) var attachedWindows = 0

    /// A log window appeared. Counted before it auto-connects, so a window
    /// that finds the radio already up is counted exactly like the one that
    /// brought it up.
    func windowDidOpen() {
        attachedWindows += 1
    }

    /// A log window went away. The last one out releases the port — a full
    /// `disconnect`, so a message or recording still on the air comes down
    /// with it. Floored at zero: a close with no matching open must not drive
    /// the count negative, or the next real close would leave the port held
    /// with nothing showing it.
    func windowDidClose() {
        // RTTY comes down with any log window: an F-key in one of them may
        // have sent it, and nothing keyed may outlive the window it came from.
        stopRTTY(because: "a log window closed")
        attachedWindows = max(0, attachedWindows - 1)
        if attachedWindows == 0 {
            disconnect()
        }
    }

    /// The transport dropped out from under us (TCP reset, remote close).
    /// Tear down first, then record why: `disconnect()` wipes the slate, and
    /// an involuntary drop is the one story that must survive it. A late
    /// callback after a deliberate disconnect is not news and stays silent.
    func transportDidDisconnect(reason: String) {
        guard isConnected else { return }
        disconnect()
        lastError = ConnectionError(
            summary: "Connection lost",
            detail: "Radio connection lost: \(reason)"
        )
    }

    /// Single funnel for driver state updates. The first word from the radio
    /// is what "connected" means, so it also retires any silence warning.
    /// Updates already in flight when the link went down are dropped — they
    /// must not resurrect the frequency display or wipe a loss error.
    func driverDidReportState(_ state: RadioState) {
        guard isConnected else { return }
        let relation = rttyRelationFromDriver
        if relation != rttyDialRelation { rttyDialRelation = relation }
        reportedState = state
        lastError = nil
        stopRecordingIfTheModeWent()
    }

    private func startValidation(settings: AppSettings) {
        guard isConnected else { return }
        let target: String = switch connectedDescriptor?.connection {
        case .network:
            "\(settings.tcpHost.trimmingCharacters(in: .whitespaces)):\(settings.tcpPort)"
        default:
            (settings.portPath as NSString).lastPathComponent
        }
        let isNetwork = if case .network = connectedDescriptor?.connection { true } else { false }
        let hint = connectedDescriptor?.notAnsweringHint

        validationTask?.cancel()
        // Serial radios: first poll at +0.2 s, repeating 0.5 s. Network
        // radios: status arrives right after the subscribe. The default 4 s
        // window is generous for both.
        let deadline = Date().addingTimeInterval(validationWindow)
        validationTask = Task { [weak self] in
            while Date() < deadline {
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard let self, !Task.isCancelled, self.isConnected else { return }
                if self.radioState != nil { return }  // validated — radio is talking
            }
            guard let self, !Task.isCancelled, self.isConnected, self.radioState == nil else { return }
            self.validationExpired = true
            self.lastError = Self.unresponsiveError(target: target, isNetwork: isNetwork, hint: hint)
        }
    }

    func disconnect() {
        validationTask?.cancel()
        validationTask = nil
        // RTTY on the air comes down first, through the stream that is about
        // to go, with its queue.
        let wasSendingRTTY = rttyGeneration != nil
        stopRTTY(because: "disconnected")
        // A recording still playing comes down before the driver goes: the
        // player unkeys through `transmitControl`, which must still exist.
        stopRecordingPlayback()
        recordingIsPlaying = false
        // A transmit relayed for a linked program unkeys here too, for the
        // same reason: `transmitControl` is about to go.
        let wasRelaying = relayedTransmitLabel != nil
        endRelayedTransmit()
        directKeyer?.shutdown()
        directKeyer = nil
        internalKeyer = nil
        driver?.stop()
        driver = nil
        voiceDriver = nil
        streamer = nil
        transmitControl = nil
        programTransmit = nil
        toldTextModem = nil
        voicePathStatus = .unsupported
        dropSoundCardSource()
        // The unkey just written must not die with the connection — or, at
        // app quit, with the process. A serial port's close runs behind its
        // queued writes; a network transport's does not, so it is given a
        // moment to hand the unkey over. Only when a key was actually held.
        if wasRelaying || wasSendingRTTY {
            (transport as? any DrainableTransport)?.drain(timeout: Self.unkeyDrainTimeout)
        }
        transport?.close()
        transport = nil
        connectedDescriptor = nil
        isConnected = false
        reportedState = nil
        rttyDialRelation = nil
        // A deliberate disconnect is a clean slate — Cancel on a silent radio
        // must not leave its warning behind. Involuntary drops re-set their
        // error *after* calling this (`transportDidDisconnect`).
        lastError = nil
        validationExpired = false
        sendingClearTask?.cancel()
        sendingClearTask = nil
        nowSending = nil
        radioReportedWPM = nil
        voiceStatus = .unsupported
        isVoicePlaying = false
        voiceBank = nil
        nowSendingIsVoice = false
        badgeBeforeVoiceClaim = nil
    }

    /// Estimated on-air duration of a message at the current speed — used to
    /// schedule the next repeat-CQ transmission for either keyer backend.
    func estimatedSendDuration(_ text: String, settings: AppSettings) -> TimeInterval {
        KeyerTiming.totalDurationMs(text: text, wpm: settings.wpm) / 1000.0
    }

    /// The one way this radio sends CW. There is no preference to consult:
    /// `connect` built whichever of the two the radio can use, and never both
    /// (Article 11).
    private func activeSender(_ settings: AppSettings) -> (any CWSender)? {
        directKeyer ?? internalKeyer
    }

    // MARK: Frequency / mode control (spots, typed QSY commands)

    func setFrequency(kHz: Double) {
        guard let driver else { return }
        // A QSY never carries an RTTY message with it.
        stopRTTY(because: "a QSY")
        let hz = Int((kHz * 1000).rounded())
        lastCommandedHz = hz
        lastCommandedAt = Date()
        driver.setFrequency(hz: dialHz(forShownHz: hz))
    }

    /// Where the radio is, preferring a frequency this app commanded within
    /// `nudgeWindow` — the rule a nudge builds on, for a linked program that
    /// sets a frequency and reads it straight back, before the poll can have
    /// caught up. Nil with no radio connected: nothing is invented.
    func reckonedFrequencyHz(now: Date) -> Int? {
        guard isConnected else { return nil }
        return Self.nudgeBase(polledHz: radioState?.frequencyHz, lastTargetHz: lastCommandedHz,
                              lastIssuedAt: lastCommandedAt, now: now)
    }

    // MARK: VFO nudge (⇧⌘← / ⇧⌘→)

    /// How long a commanded target outranks the polled frequency. Long enough
    /// for a burst of presses, shorter than a deliberate turn of the knob.
    static let nudgeWindow: TimeInterval = 1.5

    /// The last frequency this app commanded — a QSY, a spot click, or a
    /// nudge — and when. Inside `nudgeWindow` it is the better answer to
    /// "where is the radio": the poll lags by up to an interval, so a nudge
    /// builds on it and an "SSB" resolves its sideband against it.
    private var lastCommandedHz: Int?
    private var lastCommandedAt: Date?

    /// What a nudge — or a mode resolution — is relative to. The polled
    /// frequency lags the radio by up to a poll interval, so two quick
    /// presses computed from it would set the same target twice and move
    /// once; a target issued within `nudgeWindow` wins. Nil when there is
    /// nothing to reckon from at all.
    static func nudgeBase(polledHz: Int?, lastTargetHz: Int?, lastIssuedAt: Date?, now: Date) -> Int? {
        if let lastTargetHz, let lastIssuedAt, now.timeIntervalSince(lastIssuedAt) < nudgeWindow {
            return lastTargetHz
        }
        return polledHz
    }

    /// Move the VFO by `hz` (signed). Returns the frequency asked for, or nil
    /// when no radio is connected or it has not reported a frequency yet — the
    /// caller then moves whatever cursor it has instead.
    @discardableResult
    func nudgeFrequency(byHz hz: Int, now: Date = Date()) -> Int? {
        guard isConnected, let driver,
              let base = Self.nudgeBase(polledHz: radioState?.frequencyHz, lastTargetHz: lastCommandedHz,
                                        lastIssuedAt: lastCommandedAt, now: now)
        else { return nil }
        stopRTTY(because: "a VFO nudge")
        let target = max(0, base + hz)
        lastCommandedHz = target
        lastCommandedAt = now
        driver.setFrequency(hz: dialHz(forShownHz: target))
        return target
    }

    /// "SSB" goes out as the conventional sideband for the frequency the
    /// radio is about to be on; everything else goes out as asked.
    func setMode(rawMode: String) {
        if driver != nil { stopRTTY(because: "a mode change") }
        driver?.setMode(rawMode: Self.resolvedRawMode(
            rawMode, commandedHz: lastCommandedHz, commandedAt: lastCommandedAt,
            polledHz: radioState?.frequencyHz, now: Date()))
    }

    /// The raw mode actually sent when the operator or the band plan asks for
    /// "SSB": the conventional sideband (`BandPlan.sidebandRawMode`) for the
    /// frequency the radio is *about* to be on. A target this app commanded
    /// inside `nudgeWindow` outranks the polled frequency for the same reason
    /// a nudge builds on one — the poll lags, and a QSY's mode command lands
    /// right behind its FA on the same wire, when the poll still reads the
    /// old band; that is exactly how a QSY to 40 m phone went out as USB.
    /// With no frequency to resolve against at all, "SSB" passes through and
    /// the driver's own fallback owns the guess. Every other mode — "USB",
    /// "LSB", "CW", "AM", and "FM" whether the operator or the band plan chose
    /// it — goes out as asked and is never rewritten.
    /// A digital sub-mode the app offers (FT8, FT4, PSK31) goes out as "DIGI",
    /// the data mode every driver already maps.
    static func resolvedRawMode(_ rawMode: String, commandedHz: Int?, commandedAt: Date?,
                                polledHz: Int?, now: Date) -> String {
        let mode = rawMode.uppercased()
        // A driver's digital vocabulary is "RTTY" and "DIGI". FT8, FT4 and
        // PSK31 are what the sound card sends, not something a radio has a
        // mode for: they all ride its data mode.
        if mode != "RTTY", ModeCatalog.offered.contains(mode), ModeClass.classify(rawMode: mode) == .digital {
            return ModeCatalog.dataModeToken
        }
        guard mode == "SSB",
              let hz = nudgeBase(polledHz: polledHz, lastTargetHz: commandedHz,
                                 lastIssuedAt: commandedAt, now: now)
        else { return rawMode }
        return BandPlan.sidebandRawMode(atKHz: Double(hz) / 1000)
    }

    func sendCW(_ text: String, settings: AppSettings) {
        guard isConnected else { return }
        guard let sender = activeSender(settings) else { return }
        // The radio's own keyer refusing CW now (its keyer text would go out
        // as something else) is said, never swallowed — and nothing else is
        // done: a key held for another stays held (final review Minor 10).
        if sender !== directKeyer,
           let refusal = (driver as? any InternalKeyerDriver)?.internalKeyerSendRefusal {
            lastError = ConnectionError(
                summary: "CW message not sent",
                detail: "The CW message did not go out — nothing went on the air: \(refusal)"
            )
            return
        }
        // The operator's message takes the key from a relayed transmit, and
        // from RTTY.
        endRelayedTransmit()
        stopRTTY(because: "a CW message took the key")
        sender.wpm = settings.wpm
        sender.send(text)

        nowSending = text
        // A CW send after a voice send must reclaim the badge from the voice
        // path — otherwise the radio's next end-of-playback signal clears
        // this CW badge early (`voiceDidChangePlayback`).
        nowSendingIsVoice = false
        badgeBeforeVoiceClaim = nil
        sendingClearTask?.cancel()
        sendingClearTask = nil

        // The direct keyer reports real completion, and must: once speed can
        // change part-way through a message, no duration computed at send time
        // is still true when the message ends. The radio's own keyer offers no
        // completion signal, so there the estimate is the best there is.
        guard sender !== directKeyer else { return }

        let duration = estimatedSendDuration(text, settings: settings) + 0.2
        sendingClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.nowSending = nil
        }
    }

    /// The driver's answer to "what can this radio do about voice memories."
    /// A named handler — like `driverDidReportState` — rather than an inline
    /// assignment on `onVoiceKeyerStatusChange`, so a test can simulate the
    /// driver confirming readiness without a transport that actually talks
    /// back. Dropped once disconnected, for the same reason
    /// `driverDidReportState` is: a report already in flight when the
    /// operator disconnects must not revive state on a controller that has
    /// already been told to forget the radio.
    func voiceDidChangeStatus(_ status: VoiceKeyerStatus) {
        guard isConnected else { return }
        voiceStatus = status
    }

    /// The message bank the radio was last observed in. Named for the same
    /// reason `voiceDidChangeStatus` is: a disconnect guard, and a seam a
    /// test can call directly.
    func voiceDidChangeBank(_ bank: Int) {
        guard isConnected else { return }
        voiceBank = bank
    }

    /// Play one of the radio's recorded voice memories. `memory` is
    /// range-checked here, not just trusted from the caller (`EntryFlow`
    /// range-checks too, but this controller owns the badge it is about to
    /// set, and a memory the driver silently discards — no callback either
    /// way — would otherwise leave that badge stuck forever with nothing to
    /// clear it).
    func playVoiceMessage(memory: Int, caption: String) {
        guard isConnected, voiceStatus.isReady,
              memory >= 1, memory <= voiceStatus.memoryCount else { return }
        // The operator's message takes the key from a relayed transmit —
        // before the snapshot, so a `.busy` restore cannot bring its badge back.
        endRelayedTransmit()
        stopRTTY(because: "a voice memory took the key")
        // Local state commits before the driver call, not after: the driver
        // can refuse synchronously (`.busy`), and that refusal's restore
        // must find a snapshot of what came *before* this claim — not rely
        // on the `Task { @MainActor }` hop to keep the ordering safe.
        badgeBeforeVoiceClaim = (nowSending, nowSendingIsVoice)
        // No timer, unlike CW: the radio reports the end of playback for real,
        // so the badge is cleared by the radio rather than by an estimate.
        sendingClearTask?.cancel()
        sendingClearTask = nil
        nowSending = caption
        nowSendingIsVoice = true
        voiceDriver?.playVoiceMessage(memory: memory)
    }

    func voiceDidChangePlayback(_ playing: Bool) {
        guard isConnected else { return }
        // While a recording from this Mac is on the air, `isVoicePlaying` and
        // the badge belong to that path; the radio's own recorder is idle and
        // its poll must not end them early.
        guard !recordingIsPlaying else { return }
        isVoicePlaying = playing
        if !playing, nowSendingIsVoice {
            nowSending = nil
            nowSendingIsVoice = false
            badgeBeforeVoiceClaim = nil
        }
    }

    /// A requested memory did not go out. Only one of the two reasons is worth
    /// interrupting the operator for. Dropped once disconnected — the same
    /// guard `driverDidReportState` uses — so a late report cannot raise an
    /// error banner, or touch a badge, after the operator has already walked
    /// away: a deliberate disconnect is a clean slate, and this must not
    /// contradict `transportDidDisconnect`'s own "Connection lost" story
    /// with a stale "Voice memory not sent" of its own.
    func voiceMessageWasDropped(_ memory: Int, _ reason: VoiceMessageDropReason) {
        guard isConnected else { return }
        switch reason {
        case .busy:
            // `.busy` is ordinary fast typing — a second press while one is
            // still in flight. The press that got refused never actually
            // claimed anything: put back what it optimistically overwrote,
            // because the *previous* play — still pending, still the one on
            // the air — is what the badge should be showing.
            if let previous = badgeBeforeVoiceClaim {
                nowSending = previous.text
                nowSendingIsVoice = previous.isVoice
            }
        case .unconfirmed:
            // Only clear if the voice path still owns the badge — a CW send
            // that claimed it in the meantime must not be wiped by a bank
            // confirmation that arrives too late to mean anything anymore.
            if nowSendingIsVoice {
                nowSending = nil
                nowSendingIsVoice = false
            }
            lastError = ConnectionError(
                summary: "Voice memory not sent",
                detail: "The radio didn't confirm its message bank in time, so M\(memory) "
                    + "was not transmitted — nothing went on the air. Press again to retry."
            )
        }
        badgeBeforeVoiceClaim = nil
    }

    // MARK: Recordings on this Mac

    /// The truth table behind `voicePathStatus`, testable without a driver.
    /// The network path needs nothing else; the sound-card path needs an
    /// output device and either a driver that keys over CAT or VOX.
    static func voicePath(
        streams: Bool, keysOverCAT: Bool, ptt: VoicePTTMode, outputName: String?
    ) -> VoicePathStatus {
        if streams { return .readyOverNetwork }
        guard keysOverCAT || ptt == .vox else { return .unsupported }
        guard let outputName else { return .notReady(reason: chooseOutputReason) }
        return .readyOverDevice(name: outputName)
    }

    // MARK: Recordings key only in a voice mode (2026-12-17, "Build the gate")

    /// The reason while the connected radio has reported no mode at all.
    nonisolated static let recordingModeNotReportedReason =
        "The radio has not said which mode it is in yet — recordings are sent only in a voice mode."

    /// The one predicate: a recording may key a radio whose last reported
    /// mode is a voice mode in the app's own model (`ModeClass.phone` —
    /// USB, LSB, AM, FM), and no other. Nil when it may; otherwise what to
    /// change. Whatever a radio puts on the air from speech keyed in CW or
    /// in a data mode, it is not a phone message, so nothing is played and
    /// nothing keyed. The operator asked for exactly this.
    nonisolated static func recordingModeReason(rawMode: String?) -> String? {
        guard let mode = rawMode?.uppercased(), !mode.isEmpty else { return recordingModeNotReportedReason }
        guard ModeClass.classify(rawMode: mode) != .phone else { return nil }
        return "The radio is in \(mode) — recordings are sent in a voice mode. "
            + "Type SSB, AM or FM in the call field to select one."
    }

    /// Why a recording may not key the connected radio now, when its road is
    /// otherwise ready: the radio is not in a voice mode, or has not said
    /// which mode it is in. Nil with no radio connected (nothing changes
    /// there), and nil while the road itself is not ready — its own reason
    /// (`voicePathStatus`) comes first, being the one to fix first. Applies
    /// to every road a recording takes — a sound card keyed over CAT or by
    /// VOX, the radio's own audio stream — and to nothing else: the radio's
    /// own voice memories, CW and RTTY have their own gates, and a preview
    /// on this Mac's speakers never reaches the radio.
    var recordingModeUnreadyReason: String? {
        guard isConnected, voicePathStatus.isReady else { return nil }
        return Self.recordingModeReason(rawMode: reportedState?.rawMode)
    }

    /// Whether a recording would go on the air if asked now — the road is
    /// ready and the radio is in a voice mode.
    var recordingsCanKey: Bool {
        voicePathStatus.isReady && recordingModeUnreadyReason == nil
    }

    /// The radio left its voice mode under a recording on the air: the
    /// recording comes off at once, and the radio is unkeyed — by the
    /// player, or by the stream's own stop — once. Mirrors RTTY's
    /// `stopRTTYIfThePaneWent`; the reason is then the keys' own
    /// (`recordingModeUnreadyReason`).
    private func stopRecordingIfTheModeWent() {
        guard recordingIsPlaying, let reason = recordingModeUnreadyReason else { return }
        stopRecordingPlayback()
        endRecordingPlayback()
        Self.voiceEventLog.notice("recording stopped: \(reason, privacy: .public)")
    }

    /// Re-derive after connect and whenever the voice settings change — the
    /// view calls it from `onChange` of the device, PTT and source prefs.
    func refreshVoicePath(settings: AppSettings) {
        guard isConnected else {
            voicePathStatus = .unsupported
            return
        }
        voicePathStatus = Self.voicePath(
            streams: streamer != nil,
            keysOverCAT: transmitControl != nil,
            ptt: settings.voicePTT,
            outputName: settings.voiceOutputDeviceUID.flatMap(resolveOutputDevice)
        )
    }

    /// Play a recording made on this Mac. Replaces one already playing — a
    /// voice keyer interrupts, because the station that answered mid-CQ is
    /// what the next key is for. The flow resolved `audio`; this only chooses
    /// the path and owns the badge.
    ///
    /// Only in a voice mode (`recordingModeUnreadyReason`): otherwise
    /// nothing is played, nothing keyed, and nothing taken off the air — the
    /// press is refused before any of it, and the keys show why.
    func playRecording(_ audio: VoiceAudio, caption: String, settings: AppSettings) {
        guard isConnected, voicePathStatus.isReady else { return }
        if let reason = recordingModeUnreadyReason {
            Self.voiceEventLog.notice("recording refused: \(reason, privacy: .public)")
            return
        }
        // The operator's message takes the key from a relayed transmit, and
        // from RTTY.
        endRelayedTransmit()
        stopRTTY(because: "a recording took the key")
        stopRecordingPlayback()
        recordingGeneration += 1
        let generation = recordingGeneration
        recordingIsPlaying = true
        // The same claim `playVoiceMessage` makes, minus the busy-restore:
        // this path never refuses synchronously.
        badgeBeforeVoiceClaim = nil
        sendingClearTask?.cancel()
        sendingClearTask = nil
        nowSending = caption
        nowSendingIsVoice = true
        isVoicePlaying = true
        let level = Float(settings.voiceLevel)

        if let streamer {
            let forRadio: VoiceAudio
            do {
                forRadio = try AudioResampler.resample(audio, to: streamer.transmitSampleRate).scaled(by: level)
            } catch {
                recordingDidReport(.failed(error.localizedDescription), generation: generation)
                return
            }
            streamer.transmitAudio(forRadio, play: generation)
            refreshVoiceLog()
            return
        }

        let player = makeVoicePlayer()
        voicePlayer = player
        // The player keys from its own thread; the drivers are thread-safe
        // (every one is `@unchecked Sendable` behind a lock) and the protocol
        // says so, which is what lets the closure be `@Sendable`.
        var keyRadio: (@Sendable (Bool) -> Void)?
        if settings.voicePTT == .radioCommand, let control = transmitControl {
            keyRadio = { on in control.setTransmit(on) }
        }
        player.play(audio, deviceUID: settings.voiceOutputDeviceUID, gain: level,
                    keyRadio: keyRadio, leadMs: settings.voicePTTLeadMs, tailMs: 100) { [weak self] event in
            Task { @MainActor [weak self] in self?.recordingDidReport(event, generation: generation) }
        }
    }

    /// One event from whichever path is playing, naming the generation of
    /// the play it belongs to. An event from a play that was since replaced
    /// is ignored, so it cannot clear the badge the new play owns.
    func recordingDidReport(_ event: TransmitAudioEvent, generation: Int) {
        refreshVoiceLog()
        // The same stream carries RTTY: an event naming the RTTY message's
        // generation is that message's.
        if let rtty = rttyGeneration, generation == rtty {
            rttyDidReport(event)
            return
        }
        guard isConnected, recordingIsPlaying, generation == recordingGeneration else {
            let inFlight = rttyGeneration ?? (recordingIsPlaying ? recordingGeneration : nil)
            Self.voiceEventLog.notice("""
                ignored \(String(describing: event), privacy: .public) for play \(generation, privacy: .public): \
                play in flight is \(inFlight.map(String.init) ?? "none", privacy: .public)
                """)
            return
        }
        switch event {
        case .started:
            break
        case .finished, .stopped:
            endRecordingPlayback()
        case .failed(let reason):
            endRecordingPlayback()
            lastError = ConnectionError(
                summary: "Voice message not sent",
                detail: "The recording did not go out: \(reason)"
            )
        }
    }

    private func endRecordingPlayback() {
        recordingIsPlaying = false
        isVoicePlaying = false
        voicePlayer = nil
        if nowSendingIsVoice {
            nowSending = nil
            nowSendingIsVoice = false
        }
        badgeBeforeVoiceClaim = nil
    }

    /// Bring a recording down now: the player unkeys before it reports, and
    /// the streamer likewise. The terminal event they then send is ignored
    /// (`recordingIsPlaying` is false) — the caller decides what happens next.
    private func stopRecordingPlayback() {
        guard recordingIsPlaying || voicePlayer != nil else { return }
        recordingIsPlaying = false
        voicePlayer?.stop()
        voicePlayer = nil
        streamer?.stopTransmitAudio()
    }

    /// Esc. Stops CW, the radio's own voice memory, and a recording playing
    /// from this Mac — `RX;` on a radio with voice memories is documented to
    /// terminate message play as well as a keyed transmission, and the
    /// recording paths unkey before they report. Unconditional: each handle
    /// is already nil on a radio that lacks that path, so gating on a status
    /// on top of that would buy nothing.
    ///
    /// The radio's audio stream is stopped on every Esc, whatever this side's
    /// bookkeeping says. Each event names its play, so a late one from the
    /// play before can no longer end the bookkeeping of the one on the air;
    /// the stop stays unconditional so that Esc never depends on that
    /// bookkeeping being right. The driver's
    /// stop is a no-op when nothing is in flight, and a `.stopped` it reports
    /// for a play nobody here is tracking is ignored (`recordingDidReport`).
    func abortTransmission(settings: AppSettings) {
        // Whether the steps below stop the stream themselves; if neither
        // does, it is stopped once here — never twice for one Esc.
        let streamStopsBelow = rttyGeneration != nil || recordingIsPlaying || voicePlayer != nil
        endRelayedTransmit()
        stopRTTY(because: "Esc")
        activeSender(settings)?.abort()
        voiceDriver?.stopVoiceMessage()
        let wasPlayingRecording = recordingIsPlaying
        stopRecordingPlayback()
        if !streamStopsBelow { streamer?.stopTransmitAudio() }
        if wasPlayingRecording { isVoicePlaying = false }
        sendingClearTask?.cancel()
        sendingClearTask = nil
        nowSending = nil
        nowSendingIsVoice = false
        badgeBeforeVoiceClaim = nil
    }

    // MARK: A transmit relayed for a linked program

    /// True when the connected radio's driver can be keyed for a linked
    /// program: over CAT, or by the driver's own key for one.
    var canRelayTransmit: Bool { transmitControl != nil || programTransmit != nil }

    /// How long a disconnect made while a relayed transmit was held waits
    /// for a network transport to hand over the unkey before closing it.
    nonisolated static let unkeyDrainTimeout: TimeInterval = 0.2

    /// Told when the radio would not key, or left transmit, under a relayed
    /// transmit — with the driver's reason. The key is already gone and the
    /// badge cleared. Only a driver that reports such things calls it.
    @ObservationIgnored var onRelayedTransmitLost: ((String) -> Void)?

    private func keyRelay(_ on: Bool) {
        if let control = transmitControl {
            control.setTransmit(on)
        } else {
            programTransmit?.setProgramTransmit(on)
        }
    }

    /// The driver says the key it held for the linked program is gone. It
    /// has withdrawn it already, so nothing more goes to the radio.
    private func relayedTransmitWasLost(_ reason: String) {
        guard relayedTransmitLabel != nil else { return }
        relayedTransmitLabel = nil
        nowSending = nil
        nowSendingIsVoice = false
        badgeBeforeVoiceClaim = nil
        onRelayedTransmitLost?(reason)
    }

    /// Non-nil while a relayed transmit is held: the label the TX badge shows.
    /// The caller supplies it, so this layer never names the program.
    private(set) var relayedTransmitLabel: String?

    /// Key or unkey for a linked program (Article 11, amended 2026-12-06).
    /// False when there is no radio or it cannot be keyed — nothing is sent
    /// then. Only ever an explicit call: nothing here keys on connect.
    ///
    /// Keying takes the radio from whatever else the app has on the air — a
    /// CW message, a voice memory, a recording — which is stopped first, the
    /// way a second recording replaces the first: one owner of the key at a
    /// time. Keying again while held updates the label and sends nothing
    /// more. Unkeying when nothing is held sends nothing.
    @discardableResult
    func setRelayedTransmit(_ on: Bool, label: String) -> Bool {
        guard isConnected, canRelayTransmit else { return false }
        guard on else {
            endRelayedTransmit()
            return true
        }
        if relayedTransmitLabel == nil {
            stopMessagesOnTheAir()
            keyRelay(true)
        }
        relayedTransmitLabel = label
        sendingClearTask?.cancel()
        sendingClearTask = nil
        nowSending = label
        nowSendingIsVoice = false
        badgeBeforeVoiceClaim = nil
        return true
    }

    /// Unkey a held relayed transmit and clear its badge. Nothing goes to the
    /// radio when none is held. Every other path that puts something on the
    /// air, Esc, and `disconnect` call this first, so a held key never
    /// outlives its owner.
    private func endRelayedTransmit() {
        guard relayedTransmitLabel != nil else { return }
        relayedTransmitLabel = nil
        keyRelay(false)
        nowSending = nil
        nowSendingIsVoice = false
        badgeBeforeVoiceClaim = nil
    }

    /// Bring down what the app's own keys have on the air, and only that: a
    /// path with nothing going out is sent nothing.
    private func stopMessagesOnTheAir() {
        if rttyGeneration != nil || rttyQueued != nil {
            stopRTTY(because: "another transmission took the key")
        } else if recordingIsPlaying || voicePlayer != nil {
            stopRecordingPlayback()
            isVoicePlaying = false
        } else if nowSending != nil, nowSendingIsVoice {
            voiceDriver?.stopVoiceMessage()
        } else if nowSending != nil {
            let sender: (any CWSender)? = directKeyer ?? internalKeyer
            sender?.abort()
        }
    }

    /// Push a speed change out immediately — it has to reach a message already
    /// on the air, not wait for the next one (Article 11).
    ///
    /// Both senders are told, whichever is active, and exactly one of them
    /// carries the change to the radio — so no radio is sent the same speed
    /// twice and none is left unsent.
    func syncWPM(_ wpm: Int, settings: AppSettings) {
        directKeyer?.wpm = wpm
        if let internalKeyer {
            // Its setter forwards to the driver: a radio keying from its own
            // keyer has to hear this while the message is still going out.
            internalKeyer.wpm = wpm
        } else {
            // Nothing keys from the radio's keyer here, but its speed still
            // drives the paddles and the front-panel display — keep them in
            // step so the operator sees one number, not two.
            driver?.setKeyerSpeed(wpm: wpm)
        }
    }

    func updateKeyerConfig(settings: AppSettings) {
        directKeyer?.updateConfig(settings.keyerLineConfig)
    }
}

// MARK: RTTY — the dial and the mark

extension RadioController {

    /// Whether the RTTY pane shows: the station's digital mode is RTTY, the
    /// radio is in the data mode RTTY uses on it (its driver states a
    /// relation to the mark), and the WSJT-X link is not running. While it
    /// shows, the frequency shown, logged, spotted and tuned to is the mark.
    var rttyPaneShows: Bool { rttyMarkRelation != nil }

    /// Why the pane is not showing, in words for the log; nil while it shows.
    var rttyPaneHiddenReason: String? {
        guard isConnected else { return "no radio connected" }
        let mode = digitalRawMode.uppercased()
        guard mode == "RTTY" else { return "the station's digital mode is \(mode)" }
        guard !digitalLinkIsUp else { return "the WSJT-X link is running" }
        guard rttyDialRelation != nil else {
            return rttyDriverUnreadyReason ?? "the radio is not in the data mode RTTY uses on it"
        }
        return nil
    }

    /// The driver's own words for withholding the relation, when it gives
    /// any (`RTTYTonesCapable.rttyUnreadyReason`): a setting on the radio
    /// to change, where "type RTTY" would change nothing.
    var rttyDriverUnreadyReason: String? {
        guard rttyDialRelation == nil else { return nil }
        if rttyUsesRadioModem { return (driver as? any TextModemCapable)?.textModemUnreadyReason }
        return (driver as? any RTTYTonesCapable)?.rttyUnreadyReason
    }

    /// The relation the conversion applies — non-nil exactly while the pane
    /// shows.
    var rttyMarkRelation: RTTYDialRelation? {
        guard digitalRawMode.uppercased() == "RTTY", !digitalLinkIsUp else { return nil }
        return rttyDialRelation
    }

    /// Where the RTTY pane hears from: on the radio's own modem, its text;
    /// else the connected radio's receive audio, when its driver can hand it
    /// over; else the sound card chosen for a radio that states its tones
    /// and has no stream; with the tones the driver states (the
    /// lower-sideband pair when it states none). Nil otherwise.
    var rttyReceiveSource: RTTYStore.Source? {
        if rttyUsesRadioModem, let modem = driver as? any TextModemCapable { return .text(modem) }
        let stated = driver as? any RTTYTonesCapable
        let tones = stated?.rttyTones ?? .lowerSideband
        let passband = stated?.rttyReceivePassbandHz
        if let audio = driver as? any ReceiveAudioCapable { return .audio(audio, tones: tones, passband: passband) }
        if let soundCardSource { return .audio(soundCardSource, tones: tones, passband: passband) }
        return nil
    }

    // MARK: The radio's own modem, or this app's

    /// The connected radio has its own modem (`TextModemCapable`) and takes
    /// tones this app makes (`RTTYTonesCapable`): only then does the
    /// operator's choice apply and the RTTY tab offer it. A radio with one
    /// road has nothing to pick.
    var rttyOffersBothModems: Bool {
        isConnected && driver is any TextModemCapable && driver is any RTTYTonesCapable
    }

    /// RTTY goes by the radio's own modem: it has one and no tones, or both
    /// and the operator chose it. The one switch every RTTY reading goes
    /// through — the relation, the reason, the receive source, the send
    /// road — so the two roads are never mixed, and one is never fallen
    /// back to from the other (Article 11, "RTTY").
    var rttyUsesRadioModem: Bool {
        guard isConnected, driver is any TextModemCapable else { return false }
        guard driver is any RTTYTonesCapable else { return true }
        return rttyModemChoice == .radioModem
    }

    /// On the radio's own modem, the characters of `text` it will not be
    /// handed (`TextModemCapable.textModemUnsendable`) — left out of what is
    /// sent, beside what RTTY cannot carry at all; nil on any other road,
    /// where Baudot alone decides. What the Messages editor's note asks.
    func rttyModemUnsendable(in text: String) -> [Character]? {
        guard rttyUsesRadioModem, let modem = driver as? any TextModemCapable else { return nil }
        return modem.textModemUnsendable(in: text)
    }

    /// What the road in use states about the radio now.
    fileprivate var rttyRelationFromDriver: RTTYDialRelation? {
        if rttyUsesRadioModem { return (driver as? any TextModemCapable)?.textModemDialRelation }
        return (driver as? any RTTYTonesCapable)?.rttyDialRelation
    }

    /// The operator's choice as the settings hold it, put to use: the
    /// driver is told the road (only when it changes), the relation the new
    /// road states replaces the old one's at once, and a message on the air
    /// on the old road comes down. Commands no mode: what the radio is in is
    /// the operator's to change, and the pane says what to change.
    fileprivate func applyModemChoice(_ choice: RTTYModemChoice) {
        let wasOnModem = rttyUsesRadioModem
        if rttyModemChoice != choice { rttyModemChoice = choice }
        guard isConnected, let modem = driver as? any TextModemCapable else { return }
        let onModem = rttyUsesRadioModem
        if onModem != wasOnModem {
            stopRTTY(because: "the RTTY modem choice changed")
            RTTYStore.log.notice("RTTY now by \(onModem ? "the radio's own modem" : "this app's modem", privacy: .public)")
        }
        if toldTextModem != onModem {
            toldTextModem = onModem
            modem.selectTextModem(onModem)
        }
        let relation = rttyRelationFromDriver
        if relation != rttyDialRelation { rttyDialRelation = relation }
    }

    // MARK: Heard through a sound card

    nonisolated static let rttyChooseInputReason =
        "Choose the radio's receive audio device — Messages (⇧⌘Y), RTTY tab."

    /// The connected radio states its RTTY tones and hands over no audio
    /// stream: it is heard through a sound card the operator picks, and its
    /// tones are sent through one. The one predicate for that radio — the
    /// RTTY tab's device rows and the send road (`rttyStatus`, where the
    /// radio takes no transmit stream) both read it, so a radio with a
    /// receive stream never sends through the Mac's sound card, and a radio
    /// that does is always shown its rows.
    var rttyHearsThroughASoundCard: Bool {
        isConnected && !rttyUsesRadioModem && driver is any RTTYTonesCapable && !(driver is any ReceiveAudioCapable)
    }

    /// Why the pane has nothing to hear while it shows: no device chosen for
    /// a radio heard through a sound card. Nil otherwise.
    var rttyReceiveUnreadyReason: String? {
        guard rttyHearsThroughASoundCard, !rttyInputDeviceChosen else { return nil }
        return Self.rttyChooseInputReason
    }

    /// Re-derive the RTTY road — at connect, and from the view when the
    /// modem choice or the chosen device changes. The modem choice first
    /// (`applyModemChoice`): on the radio's own modem there is no sound card
    /// to hear through. Then the sound-card source, built exactly when the
    /// radio is heard through a sound card and a device is chosen; a
    /// different device is a
    /// new source (so the pane follows); the same device again changes
    /// nothing. While there is one, the Mac's device list is watched, so the
    /// device coming back after it went (a replug, a hub reset) builds a new
    /// source the pane starts — with no reconnect, and past the store's
    /// memory of the old one failing. Opens nothing: the pane starts it.
    func refreshRTTYPath(settings: AppSettings) {
        applyModemChoice(settings.rttyModemChoice)
        let uid = settings.rttyInputDeviceUID
        rttyInputDeviceChosen = uid != nil
        guard rttyHearsThroughASoundCard, let uid else {
            dropSoundCardSource()
            return
        }
        if soundCardUID != uid || soundCardSource == nil { buildSoundCardSource(uid) }
        if audioDeviceWatch == nil {
            audioDeviceWatch = watchAudioDevices { [weak self] in self?.audioDevicesDidChange() }
        }
    }

    /// The device list changed. With the chosen device listed, a new source
    /// is built when it was absent at the last look, when it is listed under
    /// a new number (enumerated again — a replug or hub reset whose removal
    /// was never seen), or when the current source's capture has failed.
    /// Recovery never depends on having seen the device gone. Anything else —
    /// another device coming or going with this one working — changes
    /// nothing here (the source says for itself when its own device goes).
    func audioDevicesDidChange() {
        guard let uid = soundCardUID else { return }
        let id = audioInputDeviceID(uid)
        let seen = soundCardDeviceID
        soundCardDeviceID = id
        guard let id else { return }
        let why: String
        if seen == nil {
            why = "is back"
        } else if seen != id {
            why = "is listed under a new number (\(seen ?? 0) → \(id))"
        } else if (soundCardSource as? SoundCardReceiveAudio)?.hasFailed == true {
            why = "is listed and its capture had failed"
        } else {
            return
        }
        RTTYStore.log.notice("sound card \(uid, privacy: .public) \(why, privacy: .public): a new receive source")
        buildSoundCardSource(uid)
    }

    /// The chosen input changed — the picker, or ⌥⌘I stepping through the
    /// list. The path follows once the choice has rested
    /// (`rttyInputSettle`), so a device only stepped past is never built for,
    /// and with the pane showing never opened: the Mac's microphone, passed
    /// on the way to a codec, is not asked for.
    func rttyInputDeviceDidChange(settings: AppSettings) {
        rttyInputStep += 1
        let step = rttyInputStep
        rttyInputSettings = settings
        rttyInputSettle { [weak self] in
            guard let self, self.rttyInputStep == step, let settings = self.rttyInputSettings else { return }
            self.rttyInputSettings = nil
            self.refreshRTTYPath(settings: settings)
        }
    }

    /// The new source is built before the old one is let go. A capture that
    /// gave up after too many reopens says when its window has passed
    /// (`SoundCardReceiveAudio.onMayTryAgain`), and is then looked at as a
    /// device-list change would look at it — a failed source with its device
    /// listed is built again — so a deliberate rate change never leaves the
    /// pane deaf until it is toggled.
    private func buildSoundCardSource(_ uid: String) {
        let source = makeSoundCardReceive(uid)
        (source as? SoundCardReceiveAudio)?.onMayTryAgain = { [weak self] in
            Task { @MainActor [weak self] in self?.audioDevicesDidChange() }
        }
        soundCardSource = source
        soundCardUID = uid
        soundCardDeviceID = audioInputDeviceID(uid)
    }

    fileprivate func dropSoundCardSource() {
        soundCardSource = nil
        soundCardUID = nil
        soundCardDeviceID = nil
        audioDeviceWatch = nil
    }

    /// The mark, from the dial the radio reports.
    nonisolated static func markHz(dialHz: Int, relation: RTTYDialRelation) -> Int {
        switch relation {
        case .markIsDial: dialHz
        case .markBelowDial(let hz): dialHz - hz
        case .markAboveDial(let hz): dialHz + hz
        }
    }

    /// The dial to command, for a mark.
    nonisolated static func dialHz(markHz: Int, relation: RTTYDialRelation) -> Int {
        switch relation {
        case .markIsDial: markHz
        case .markBelowDial(let hz): markHz + hz
        case .markAboveDial(let hz): markHz - hz
        }
    }

    /// The frequency to command for one the operator asked for: the dial for
    /// a mark while the pane shows, else as asked. Every QSY — typed, a spot
    /// or band-map click, ⌘J, a nudge, a linked program — passes here.
    func dialHz(forShownHz hz: Int) -> Int {
        guard let relation = rttyMarkRelation else { return hz }
        let dial = Self.dialHz(markHz: hz, relation: relation)
        if dial != hz {
            RTTYStore.log.notice("QSY: mark \(hz, privacy: .public) Hz is dial \(dial, privacy: .public) Hz")
        }
        return dial
    }

    /// The number shown for a dial the radio reported: the mark while the
    /// pane shows, else the dial itself. Where a remembered place — a CQ
    /// frequency, kept as a dial — is drawn or printed.
    func shownHz(forDialHz hz: Int) -> Int {
        guard let relation = rttyMarkRelation else { return hz }
        return Self.markHz(dialHz: hz, relation: relation)
    }

    /// The pane came or went, so the shown number changed meaning without
    /// the radio moving: the last commanded frequency — a nudge's base inside
    /// its window — is rewritten into the new meaning, so the next nudge
    /// moves the radio by the nudge and not by the relation.
    fileprivate func reanchorCommandedFrequency() {
        let now = rttyMarkRelation
        guard now != commandedUnder else { return }
        let was = commandedUnder
        commandedUnder = now
        guard let shown = lastCommandedHz else { return }
        let dial = was.map { Self.dialHz(markHz: shown, relation: $0) } ?? shown
        let moved = now.map { Self.markHz(dialHz: dial, relation: $0) } ?? dial
        if moved != shown {
            RTTYStore.log.notice("pane \(now == nil ? "gone" : "shown", privacy: .public): last commanded \(shown, privacy: .public) Hz is now \(moved, privacy: .public) Hz")
            lastCommandedHz = moved
        }
    }
}

// MARK: RTTY — sending

/// Where a sound-card RTTY message goes and how it is keyed — the phone
/// recordings' output device, PTT choice and lead, shared with them (design
/// 2026-12-09, "Transmit": the output device is shared with phone and the
/// level is not), as they stood when the message was asked for.
struct RTTYSoundCardOut: Equatable, Sendable {
    let deviceUID: String?
    let ptt: VoicePTTMode
    let leadMs: Int
}

/// An RTTY message is tones this app makes (`RTTYSender`), handed to the
/// radio the road a recording takes (design 2026-12-09, "Transmit"; Article
/// 11 as amended 2026-12-09): the radio's own audio stream, with the
/// driver's own lead, key and unkey; or, on a radio with no stream, a sound
/// card, keyed around the tones as a recording is — over CAT, or by VOX.
/// Or, on a radio with its own modem (`TextModemCapable`) and the operator's
/// choice on it, the text itself, handed to that modem, which keys itself
/// (Article 11 as amended 2026-12-17). All three report the same events
/// under the same play numbers, so the queue, Esc and the pane are one.
/// Chosen, never fallen back to: when the path is not ready nothing is sent
/// at all. Nothing here keys on connect or because the pane opened; only
/// `sendRTTY` puts anything on the air.
///
/// The stops: Esc, leaving RTTY (the digital mode, the WSJT-X link, the
/// radio leaving its data mode — the pane going), a QSY or mode command, a
/// disconnect, a log window closing, the app quitting, and another message
/// taking the key. Each stops the clip through the stream, empties the queue
/// and lets the pane decode again (`stopRTTY`).
extension RadioController {

    nonisolated static let rttyNoRadioReason = "No radio connected."
    nonisolated static let rttyNoStreamReason = "This radio takes no RTTY tones from this Mac."
    /// The radio's own modem is the road and its driver gives no words of its
    /// own for why the radio is not in that modem's mode.
    nonisolated static let rttyModemNotInItsModeReason =
        "The radio is not in the mode its own modem sends RTTY in — type RTTY to put it there."

    /// Whether `sendRTTY` would send — the radio's audio stream, or on a
    /// radio with none that states its tones the recordings' sound-card path
    /// ready; the station in RTTY with the pane showing — and if not, why.
    /// The phone source setting and the microphone are never consulted.
    var rttyStatus: RTTYPathStatus {
        if let forced = rttyStatusForcedForTesting { return forced }
        guard isConnected else { return .notReady(reason: Self.rttyNoRadioReason) }
        // A road not yet proven to send says so, and nothing goes down it —
        // for the tones, by no key, CAT or VOX. Each road's refusal is its
        // own: the tones' never stops the radio's own modem, nor the
        // modem's the tones (review 10-2). A setting the operator can change
        // now (the driver's own reason for withholding the relation) is said
        // first; the refusal once it is otherwise ready.
        let onModem = rttyUsesRadioModem
        let refusal = onModem
            ? (driver as? any TextModemCapable)?.textModemSendRefusal
            : (driver as? any RTTYTonesCapable)?.rttySendRefusal
        if let refusal {
            return .notReady(reason: rttyDriverUnreadyReason ?? refusal)
        }
        // The radio's own modem needs no device, no level and no PTT: the
        // radio keys itself on the text it is handed.
        if !onModem, streamer == nil {
            guard rttyHearsThroughASoundCard else { return .notReady(reason: Self.rttyNoStreamReason) }
            switch voicePathStatus {
            case .readyOverDevice: break
            case .notReady(let reason): return .notReady(reason: reason)
            case .unsupported, .readyOverNetwork: return .notReady(reason: Self.rttyNoStreamReason)
            }
        }
        let mode = digitalRawMode.uppercased()
        guard mode == "RTTY" else {
            return .notReady(reason: "The station's digital mode is \(mode) — type RTTY to send RTTY.")
        }
        guard !digitalLinkIsUp else {
            return .notReady(reason: "The WSJT-X link is running and may hold the radio.")
        }
        if onModem {
            guard rttyDialRelation != nil else {
                return .notReady(reason: rttyDriverUnreadyReason ?? Self.rttyModemNotInItsModeReason)
            }
            return .ready
        }
        guard rttyDialRelation != nil, driver is any RTTYTonesCapable else {
            if let why = rttyDriverUnreadyReason { return .notReady(reason: why) }
            return .notReady(reason: "The radio is not in the data mode RTTY uses on it — type RTTY to put it there.")
        }
        return .ready
    }

    /// Whether a message is waiting behind the one on the air.
    var rttyHasQueued: Bool { rttyQueued != nil }

    /// What the Messages editor's "Send a test" sends.
    nonisolated static func rttyTestText(myCall: String) -> String {
        let call = myCall.trimmingCharacters(in: .whitespaces).uppercased()
        return call.isEmpty ? "RYRYRYRY" : "RYRYRYRY \(call)"
    }

    /// The line the pane shows for `text`: what goes out — upper case, and
    /// without what RTTY cannot carry.
    nonisolated static func rttySentText(_ text: String) -> String {
        String(text.filter { Baudot.unsendable(in: String($0)).isEmpty }).uppercased()
    }

    /// The tones' level the connected radio states for itself
    /// (`RTTYTonesCapable.rttyToneLevel`), which then stands in for the
    /// operator's; nil when the operator's level is the one used.
    var rttyRadioLevel: Double? {
        guard isConnected, let level = (driver as? any RTTYTonesCapable)?.rttyToneLevel,
              level.isFinite else { return nil }
        return min(1, max(0, level))
    }

    /// Send `text` as RTTY. With a message already on the air it waits, and
    /// starts on that message's real end; one message waits at most, and a
    /// newer one replaces it. Not ready, or nothing in `text` RTTY can carry:
    /// nothing is sent, and the log says why.
    func sendRTTY(_ text: String, settings: AppSettings) {
        if case .notReady(let reason) = rttyStatus {
            RTTYStore.log.notice("send refused: \(reason, privacy: .public)")
            return
        }
        guard RTTYSender.hasSendableText(text) else {
            RTTYStore.log.notice("send refused: nothing in it RTTY can carry (\(text.count, privacy: .public) characters)")
            return
        }
        let level = rttyRadioLevel ?? AppSettings.boundedRTTYLevel(settings.rttyLevel)
        let out = RTTYSoundCardOut(deviceUID: settings.voiceOutputDeviceUID, ptt: settings.voicePTT,
                                   leadMs: settings.voicePTTLeadMs)
        observeTerminationIfNeeded()
        if rttyGeneration != nil {
            if let waiting = rttyQueued {
                RTTYStore.log.notice("queued message of \(waiting.text.count, privacy: .public) characters replaced")
            }
            rttyQueued = (text, level, out)
            RTTYStore.log.notice("queued: \(text.count, privacy: .public) characters, behind the message on the air")
            return
        }
        // The operator's message takes the key from whatever else the app
        // has on the air.
        endRelayedTransmit()
        stopMessagesOnTheAir()
        if !startRTTY(text, level: level, out: out) { endRTTY() }
    }

    /// Wait until no RTTY is on the air or waiting, and say how it ended:
    /// `.finished` only for the radio's own end of the last message.
    /// Everything else is `.notFinished` — a failure, the radio's own stop,
    /// any stop from this side, nothing on the air when asked (a send that
    /// was refused), or the waiting task cancelled.
    @discardableResult
    func waitUntilRTTYIdle() async -> RTTYSendEnd {
        guard rttyIsSending else { return .notFinished }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<RTTYSendEnd, Never>) in
                if !rttyIsSending || Task.isCancelled {
                    continuation.resume(returning: .notFinished)
                } else {
                    rttyWaiters[id] = continuation
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.rttyWaiters.removeValue(forKey: id)?.resume(returning: .notFinished)
            }
        }
    }

    /// App quit: the message comes down, and a network transport is given a
    /// moment to hand the radio its unkey before the process goes.
    func applicationWillTerminate() {
        let wasOnAir = rttyGeneration != nil
        stopRTTY(because: "the app is quitting")
        if wasOnAir { (transport as? any DrainableTransport)?.drain(timeout: Self.unkeyDrainTimeout) }
    }

    // MARK: Inside

    /// The store in use: the window's, else the app's one.
    private var rttyStoreInUse: RTTYStore { rttyStore ?? RTTYStore.shared }

    /// Make the clip and hand it to the stream, or on a radio with none to a
    /// sound-card player. The tones are made with the radio's tones at
    /// `level` of full scale, at the stream's own rate (no converter in
    /// between) or at the rate recordings are made at, which the player
    /// plays to `out`'s device at gain 1 — the level is in the clip, never
    /// the phone level — keyed over CAT when `out` says so, with `out`'s lead
    /// and a 100 ms tail. False when there is neither road.
    private func startRTTY(_ text: String, level: Double, out: RTTYSoundCardOut) -> Bool {
        if rttyUsesRadioModem { return startRTTYOnTheRadiosModem(text) }
        guard let tones = (driver as? any RTTYTonesCapable)?.rttyTones else { return false }
        // Bounded where it was chosen (`sendRTTY`): the operator's level to
        // its range, a radio's own to full scale.
        let gain = Float(min(1, max(0, level.isFinite ? level : 0)))
        let clipRate = streamer?.transmitSampleRate ?? AudioFileIO.recordingSampleRate
        let clip = RTTYSender.clip(for: text, sampleRate: clipRate, tones: tones).scaled(by: gain)
        guard !clip.isEmpty else { return false }
        guard streamer != nil || voicePathStatus.isReady else { return false }
        recordingGeneration += 1
        let generation = recordingGeneration
        rttyGeneration = generation
        rttyIsSending = true
        let shown = Self.rttySentText(text)
        sendingClearTask?.cancel()
        sendingClearTask = nil
        nowSending = shown
        nowSendingIsVoice = false
        badgeBeforeVoiceClaim = nil
        let store = rttyStoreInUse
        store.setTransmitting(true)
        store.noteSent(shown, at: store.now())
        let seconds = String(format: "%.2f", clip.duration), rate = Int(clip.sampleRate)
        let levelText = String(format: "%.2f", gain)
        let road = streamer == nil ? "a sound card" : "the radio's stream"
        RTTYStore.log.notice("send: \(text.count, privacy: .public) characters, \(seconds, privacy: .public) s of tones at \(rate, privacy: .public) Hz, level \(levelText, privacy: .public), through \(road, privacy: .public)")
        if let streamer {
            streamer.transmitAudio(clip, play: generation)
            refreshVoiceLog()
            return true
        }
        // The sound card, keyed as `playRecording` keys a recording.
        let player = makeVoicePlayer()
        rttyPlayer = player
        var keyRadio: (@Sendable (Bool) -> Void)?
        if out.ptt == .radioCommand, let control = transmitControl {
            keyRadio = { on in control.setTransmit(on) }
        }
        player.play(clip, deviceUID: out.deviceUID, gain: 1, keyRadio: keyRadio,
                    leadMs: out.leadMs, tailMs: 100) { [weak self] event in
            Task { @MainActor [weak self] in self?.recordingDidReport(event, generation: generation) }
        }
        return true
    }

    /// Hand the text to the radio's own modem, which keys itself, sends it
    /// and reports its own end (`TextModemCapable`): no clip, no device, no
    /// level, no PTT. The text is what RTTY can carry, in upper case, less
    /// what the modem says it will not be handed — and that is the line the
    /// pane shows. False when nothing is left to send.
    private func startRTTYOnTheRadiosModem(_ text: String) -> Bool {
        guard let modem = driver as? any TextModemCapable else { return false }
        let carried = Self.rttySentText(text)
        let refused = Set(modem.textModemUnsendable(in: carried))
        let shown = String(carried.filter { !refused.contains($0) })
        guard shown.contains(where: { !$0.isWhitespace }) else { return false }
        recordingGeneration += 1
        let generation = recordingGeneration
        rttyGeneration = generation
        rttyIsSending = true
        rttyTextOnAir = modem
        sendingClearTask?.cancel()
        sendingClearTask = nil
        nowSending = shown
        nowSendingIsVoice = false
        badgeBeforeVoiceClaim = nil
        let store = rttyStoreInUse
        store.setTransmitting(true)
        store.noteSent(shown, at: store.now())
        let left = refused.isEmpty ? "" : "; left out: \(String(refused.sorted()))"
        RTTYStore.log.notice("send: \(shown.count, privacy: .public) characters to the radio's own modem\(left, privacy: .public)")
        modem.sendText(shown, play: generation)
        return true
    }

    /// One event of the message on the air, from the radio.
    private func rttyDidReport(_ event: TransmitAudioEvent) {
        switch event {
        case .started:
            RTTYStore.log.notice("started")
        case .finished:
            guard let next = rttyQueued else {
                RTTYStore.log.notice("finished")
                endRTTY(.finished)
                return
            }
            // The queued message was sendable when it was asked for; it is
            // sent only if it still is. Otherwise it goes, and whoever waits
            // is told the send did not finish.
            if case .notReady(let reason) = rttyStatus {
                RTTYStore.log.notice("finished; queued message dropped: \(reason, privacy: .public)")
                endRTTY()
                return
            }
            RTTYStore.log.notice("finished; the queued message starts")
            rttyQueued = nil
            rttyGeneration = nil
            rttyPlayer = nil
            rttyTextOnAir = nil
            if !startRTTY(next.text, level: next.level, out: next.out) { endRTTY() }
        case .stopped:
            let dropped = rttyQueued == nil ? "" : "; queued message dropped"
            RTTYStore.log.notice("aborted: the radio stopped it\(dropped, privacy: .public)")
            endRTTY()
        case .failed(let reason):
            let dropped = rttyQueued == nil ? "" : "; queued message dropped"
            RTTYStore.log.notice("failed: \(reason, privacy: .public)\(dropped, privacy: .public)")
            endRTTY()
            lastError = ConnectionError(
                summary: "RTTY message not sent",
                detail: "The RTTY message did not go out, and the radio is unkeyed: \(reason)"
            )
        }
    }

    /// Off the air, nothing waiting: the pane decodes again, the badge goes,
    /// and whoever waits for the end is told how it ended — `.finished` only
    /// from the radio's own end of the last message.
    private func endRTTY(_ end: RTTYSendEnd = .notFinished) {
        rttyGeneration = nil
        rttyPlayer = nil
        rttyTextOnAir = nil
        rttyQueued = nil
        let wasSending = rttyIsSending
        rttyIsSending = false
        if wasSending {
            rttyStoreInUse.setTransmitting(false)
            if relayedTransmitLabel == nil, !nowSendingIsVoice { nowSending = nil }
        }
        let waiters = rttyWaiters.values
        rttyWaiters.removeAll()
        for waiter in waiters { waiter.resume(returning: end) }
    }

    /// Take RTTY off the air now: the stream is stopped (the driver unkeys
    /// before it reports, and that report is stale by then), the queue is
    /// emptied and the pane decodes again. Nothing goes to the radio when
    /// nothing is on the air.
    private func stopRTTY(because reason: String) {
        guard rttyGeneration != nil || rttyQueued != nil || rttyIsSending else { return }
        let wasOnAir = rttyGeneration != nil
        let dropped = rttyQueued != nil
        rttyGeneration = nil
        rttyQueued = nil
        if wasOnAir {
            if let modem = rttyTextOnAir {
                // The radio's own modem: its own stop, and nothing else —
                // no stream or player carried this message.
                modem.stopText()
            } else {
                streamer?.stopTransmitAudio()
                // The player unkeys before it reports, and that report is stale.
                rttyPlayer?.stop()
            }
        }
        endRTTY()
        let droppedText = dropped ? "; queued message dropped" : ""
        RTTYStore.log.notice("aborted: \(reason, privacy: .public)\(droppedText, privacy: .public)")
    }

    /// The pane went — the digital mode, the WSJT-X link, the radio's mode —
    /// so RTTY on the air comes down with it.
    fileprivate func stopRTTYIfThePaneWent() {
        guard rttyMarkRelation == nil else { return }
        stopRTTY(because: "left RTTY (\(rttyPaneHiddenReason ?? "the pane went"))")
    }

    /// The radio changed mode under a message with the pane still showing
    /// — one relation to the mark for another — so the tones on the air
    /// were made for a mode the radio has left: they come down too. The
    /// receive stream carries on; it is the same stream, decoding the same
    /// tones.
    fileprivate func stopRTTYIfTheRelationChangedKind(from old: RTTYDialRelation?) {
        guard let old, let now = rttyDialRelation, old != now else { return }
        stopRTTY(because: "the radio's RTTY relation changed (\(old) → \(now))")
    }

    private func observeTerminationIfNeeded() {
        guard terminationObserver == nil else { return }
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applicationWillTerminate() }
        }
    }
}

// MARK: RTTY — Align

/// What one press of Align did.
enum RTTYAlignOutcome: Equatable {
    /// The radio was asked to move the shown mark from one frequency to the
    /// other, in Hz.
    case tuned(fromHz: Int, toHz: Int)
    /// Nothing was sent to the radio, and why.
    case refused(String)
}

/// Align (design 2026-12-09, "Tuning"): the one key that retunes the radio so
/// the signal heard sits on the markers. The transmit frequency never moves
/// by itself; this is the operator moving it, by a key.
extension RadioController {

    nonisolated static let alignNoSignalReason = "no signal: the squelch is shut"
    nonisolated static let alignSendingReason = "a message is on the air — a QSY would stop it"
    nonisolated static let alignNotRTTYReason = "the RTTY pane is not showing"
    nonisolated static let alignUnknownSenseReason = "the radio shows the mark itself, and which way its tones run is not known"
    nonisolated static let alignOnTuneReason = "already on the markers"
    nonisolated static let jumpNoneUpReason = "no RTTY signal found above this one in the passband"
    nonisolated static let jumpNoneDownReason = "no RTTY signal found below this one in the passband"
    nonisolated static let jumpNoPassbandReason = "this radio's whole passband is not shown"

    /// Whether higher in the audio is higher on the band, nil where the
    /// relation does not say which sideband the audio runs on.
    nonisolated static func audioRunsUp(_ relation: RTTYDialRelation) -> Bool? {
        switch relation {
        case .markBelowDial, .markIsDial(audio: .lower): false
        case .markAboveDial, .markIsDial(audio: .upper): true
        case .markIsDial(audio: nil): nil
        }
    }

    /// The shown mark that puts a signal `offsetHz` off the receiver's tones
    /// on them, rounded to 1 Hz; nil where the relation does not say which
    /// way the audio runs.
    ///
    /// `offsetHz` is positive when the signal is higher in the audio than the
    /// tones (`RTTYReceiver.offsetHz`). On lower sideband the audio runs down
    /// the band from the dial, so that signal's mark is *below* the shown
    /// one: the target is mark − offset. On upper sideband it is mark +
    /// offset. A radio that shows the mark itself follows the same rule for
    /// the sideband it says its audio runs on, and has no target when it
    /// does not say.
    nonisolated static func alignTargetHz(markHz: Int, relation: RTTYDialRelation, offsetHz: Double) -> Int? {
        let offset = Int(offsetHz.rounded())
        switch relation {
        case .markBelowDial, .markIsDial(audio: .lower): return markHz - offset
        case .markAboveDial, .markIsDial(audio: .upper): return markHz + offset
        case .markIsDial(audio: nil): return nil
        }
    }

    /// Align, with the pane's tuning as it stands: only with the squelch
    /// open, never while a message is on the air (every QSY stops one), and
    /// only in RTTY. Each press, and each refusal with its reason, is logged.
    ///
    /// With the squelch shut and `signals` found across the radio's passband
    /// (a radio that states one), Align takes the nearest of them instead —
    /// any distance inside the passband — and the next press, with the
    /// decoder on it, trims.
    @discardableResult
    func alignRTTY(squelchOpen: Bool, offsetHz: Double, signals: [RTTYPassbandSignal] = [],
                   tones: RTTYTones = .lowerSideband) -> RTTYAlignOutcome {
        if !squelchOpen, !signals.isEmpty { return jumpRTTY(.nearest, signals: signals, tones: tones) }
        let outcome = alignOutcome(squelchOpen: squelchOpen, offsetHz: offsetHz)
        switch outcome {
        case .tuned(let from, let to):
            RTTYStore.log.notice("align: mark \(from, privacy: .public) Hz → \(to, privacy: .public) Hz (offset \(offsetHz, format: .fixed(precision: 1), privacy: .public) Hz)")
            setFrequency(kHz: Double(to) / 1000)
        case .refused(let reason):
            RTTYStore.log.notice("align refused: \(reason, privacy: .public)")
        }
        return outcome
    }

    private func alignOutcome(squelchOpen: Bool, offsetHz: Double) -> RTTYAlignOutcome {
        guard isConnected, let relation = rttyMarkRelation, let mark = radioState?.frequencyHz else {
            return .refused(Self.alignNotRTTYReason)
        }
        guard !rttyIsSending else { return .refused(Self.alignSendingReason) }
        guard squelchOpen else { return .refused(Self.alignNoSignalReason) }
        guard let target = Self.alignTargetHz(markHz: mark, relation: relation, offsetHz: offsetHz) else {
            return .refused(Self.alignUnknownSenseReason)
        }
        guard target != mark else { return .refused(Self.alignOnTuneReason) }
        return .tuned(fromHz: mark, toHz: target)
    }

    // MARK: Jumping to a signal found in the passband

    /// Retune so the signal `step` asks for, of those found across the
    /// passband, sits on the markers: the next one up the band or down it,
    /// or the nearest. The operator moving the radio by a key, as Align is —
    /// the transmit frequency goes with it, and nothing moves by itself.
    /// Refused as Align is; each press and each refusal is logged.
    @discardableResult
    func jumpRTTY(_ step: RTTYSignalStep, signals: [RTTYPassbandSignal], tones: RTTYTones) -> RTTYAlignOutcome {
        let outcome = jumpOutcome(tones: tones) { relation in
            guard let runsUp = Self.audioRunsUp(relation) else { return .refused(Self.alignUnknownSenseReason) }
            guard let signal = RTTYPassbandSignal.pick(step, from: signals, tones: tones, audioRunsUp: runsUp) else {
                switch step {
                case .up: return .refused(Self.jumpNoneUpReason)
                case .down: return .refused(Self.jumpNoneDownReason)
                case .nearest: return .refused(Self.alignNoSignalReason)
                }
            }
            return .found(signal.offsetHz(from: tones))
        }
        return carryOut(outcome, what: "jump \(step)")
    }

    /// A click at `audioHz` in the wide strip: the found signal there, if
    /// one is within reach of the click, else that very spot, goes midway
    /// between the markers.
    @discardableResult
    func jumpRTTY(toAudioHz audioHz: Double, signals: [RTTYPassbandSignal], tones: RTTYTones) -> RTTYAlignOutcome {
        let outcome = jumpOutcome(tones: tones) { _ in
            let signal = RTTYPassbandSignal.nearest(to: audioHz, in: signals)
                ?? RTTYPassbandSignal(centreHz: audioHz, strengthDB: 0)
            return .found(signal.offsetHz(from: tones))
        }
        return carryOut(outcome, what: "jump to \(Int(audioHz.rounded())) Hz of audio")
    }

    private enum JumpChoice {
        case found(Double)
        case refused(String)
    }

    private func jumpOutcome(tones: RTTYTones, choose: (RTTYDialRelation) -> JumpChoice) -> RTTYAlignOutcome {
        guard isConnected, let relation = rttyMarkRelation, let mark = radioState?.frequencyHz else {
            return .refused(Self.alignNotRTTYReason)
        }
        guard !rttyIsSending else { return .refused(Self.alignSendingReason) }
        guard (driver as? any RTTYTonesCapable)?.rttyReceivePassbandHz != nil else {
            return .refused(Self.jumpNoPassbandReason)
        }
        switch choose(relation) {
        case .refused(let reason):
            return .refused(reason)
        case .found(let offset):
            guard offset.isFinite,
                  let target = Self.alignTargetHz(markHz: mark, relation: relation, offsetHz: offset) else {
                return .refused(Self.alignUnknownSenseReason)
            }
            guard target != mark else { return .refused(Self.alignOnTuneReason) }
            return .tuned(fromHz: mark, toHz: target)
        }
    }

    private func carryOut(_ outcome: RTTYAlignOutcome, what: String) -> RTTYAlignOutcome {
        switch outcome {
        case .tuned(let from, let to):
            RTTYStore.log.notice("\(what, privacy: .public): mark \(from, privacy: .public) Hz → \(to, privacy: .public) Hz")
            setFrequency(kHz: Double(to) / 1000)
        case .refused(let reason):
            RTTYStore.log.notice("\(what, privacy: .public) refused: \(reason, privacy: .public)")
        }
        return outcome
    }
}
