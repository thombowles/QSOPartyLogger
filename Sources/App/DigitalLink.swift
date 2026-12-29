import AppKit
import AudioToolbox
import Foundation
import Observation
import os

/// The link to WSJT-X for FT8 and FT4 (design 2026-12-06): decodes in, replies
/// out, contacts logged, and — when WSJT-X uses this app as its radio — the
/// radio relayed (`DigitalLink+Radio.swift`).
///
/// One link for the app, like `RadioController.shared`. It owns two loopback
/// listeners: WSJT-X's UDP messages, where this app is the server and never
/// sends first, and a TCP server speaking DX Lab Commander's protocol, through
/// which WSJT-X may reach the radio. Both are behind factories, and so are the
/// launch, the clock and the watchdog timer, so tests open no socket and start
/// no program (Article 5).
///
/// Every datagram and every TCP read is untrusted input from any process on
/// this Mac: anything that does not parse is dropped, and nothing here traps.
///
/// Listener callbacks arrive on the listener's read thread. Each hops to the
/// main actor carrying the session it was wired in; a hop that lands after
/// `stop()` or a restart finds a different session and does nothing — so a
/// late callback can never re-key the radio, re-link, or log a contact.
@MainActor
@Observable
final class DigitalLink {

    struct Config: Equatable, Sendable {
        var udpPort: Int = 2237
        var radioPort: Int = 52002
        var configuration: String = ""
    }

    enum Phase: Equatable, Sendable { case off, listening, linked, lost, failed(String) }

    /// Whether WSJT-X reaches the radio through this app or on its own
    /// connection. A state, not an error.
    enum RadioPath: Equatable, Sendable { case ownConnection, throughApp }

    /// A contact WSJT-X logged that is not in any log, with the reason.
    struct Unlogged: Identifiable, Equatable, Sendable {
        let id: UUID
        let call: String
        let reason: String
    }

    /// A station the open log still needs, calling CQ now.
    struct NeededCaller: Identifiable, Equatable, Sendable {
        /// The list's entry to answer: the call's newest CQ.
        let entryID: UUID
        let call: String
        /// "new state TX"; nil for a plain new multiplier.
        let need: String?
        let snr: Int32
        let timeMs: UInt32
        var id: String { call }
    }

    /// The window that owns the panel: where contacts go and what colours them.
    struct Sink {
        /// Weak: the window holds its document, the link never does. A log
        /// gone from under the link is a log not open — its contacts are kept
        /// unlogged with that reason, never appended anywhere.
        weak var document: LogDocument?
        let contest: () -> ContestDefinition?
        let contestName: () -> String
        let multiplierKeys: () -> Set<ScoreEngine.MultKey>
        let worked: (QSO) -> Bool
        let undoManager: () -> UndoManager?
        /// Called once after each contact is appended: the window keeps the
        /// change — marks its document edited and writes it through to the
        /// file — the way it keeps a linked copy, because the owning window is
        /// routinely a background tab or a miniaturised window, where the
        /// view's own change observer is not proven to run.
        let keep: () -> Void
        /// The park a station was recently spotted at on pota.app, for a
        /// contact from one time to another; nil when the board does not say.
        var recentPark: (_ call: String, _ start: Date, _ end: Date) -> String? = { _, _, _ in nil }
    }

    /// Lazy, like `RadioController.shared`: the first panel builds it and
    /// nothing at launch does. `start` is handed its settings; only `ring`
    /// reads one, when it rings.
    static let shared = DigitalLink(radio: .shared)

    /// The program's name: the TX badge's label while the relay holds the key.
    nonisolated static let programName = "WSJT-X"
    /// Diagnostics for the bench: `/usr/bin/log show --predicate 'category == "digital"'`.
    /// Notice level, so the lines outlast the quick purge of info lines.
    nonisolated static let digitalLog = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "digital")
    nonisolated static let bundleIdentifier = "org.k1jt.wsjtx"
    /// Three missed 15 s heartbeats.
    nonisolated static let silenceLimit: TimeInterval = 45
    nonisolated static let watchdogInterval: TimeInterval = 5
    /// How long after its last CQ a needed station is still put forward.
    /// Four FT8 CQs of its own: one missed decode does not take it away.
    nonisolated static let callerFreshness: TimeInterval = 120
    nonisolated static let noLogReason = "not logged — no log open"
    nonisolated static let noContestReason = "not logged — this log's contest rules are not installed"

    @ObservationIgnored let radio: RadioController

    // MARK: Injected; the defaults are the real things

    @ObservationIgnored var makeUDP: (UInt16) throws -> any UDPListening = { try UDPListener(port: $0) }
    @ObservationIgnored var makeTCP: (UInt16) throws -> any TCPServing = { try TCPServer(port: $0) }
    @ObservationIgnored var isProgramRunning: () -> Bool = {
        !NSRunningApplication.runningApplications(withBundleIdentifier: DigitalLink.bundleIdentifier).isEmpty
    }
    /// Set in `init` to `launchInstalledProgram`, which needs `self`.
    @ObservationIgnored var launchProgram: () -> Void = {}
    @ObservationIgnored var activateProgram: () -> Void = {
        _ = NSRunningApplication.runningApplications(withBundleIdentifier: DigitalLink.bundleIdentifier)
            .first?.activate()
    }
    @ObservationIgnored var now: () -> Date = { Date() }
    /// The sound for a needed station calling CQ. An alert sound, not a
    /// played file: it goes to the output macOS uses for sound effects, which
    /// can be kept off the one that feeds a transmitter.
    @ObservationIgnored var ring: () -> Void = {
        guard AppSettings.shared.digitalLinkAlertSound else { return }
        AudioServicesPlayAlertSound(DigitalLink.alertSound)
    }
    private nonisolated static let alertSound: SystemSoundID = {
        var id: SystemSoundID = 0
        let file = URL(fileURLWithPath: "/System/Library/Sounds/Glass.aiff")
        let made = AudioServicesCreateSystemSoundID(file as CFURL, &id)
        return made == kAudioServicesNoError ? id : kSystemSoundID_UserPreferredAlert
    }()
    /// Starts a repeating call and returns its cancel. The watchdog's 5 s
    /// timer; tests hand in one that never fires and call `tick()` themselves.
    @ObservationIgnored var startTimer: (TimeInterval, @escaping @MainActor @Sendable () -> Void) -> () -> Void = {
        interval, fire in
        let task = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                if Task.isCancelled { return }
                fire()
            }
        }
        return { task.cancel() }
    }

    // MARK: What the panel shows

    /// The radio is told whether the link runs: while it does, WSJT-X may
    /// hold the radio, so the RTTY pane stays away and the frequency the
    /// relay answers with is always the dial.
    private(set) var phase: Phase = .off {
        didSet {
            let isUp = Self.isUp(phase)
            if radio.digitalLinkIsUp != isUp { radio.digitalLinkIsUp = isUp }
        }
    }

    /// Listening for WSJT-X, linked to it, or lost it but still listening.
    nonisolated static func isUp(_ phase: Phase) -> Bool {
        switch phase {
        case .listening, .linked, .lost: true
        case .off, .failed: false
        }
    }

    /// Set by the radio side too. Swift's `private(set)` does not reach an
    /// extension in another file, so this and `radioNote` have internal
    /// setters; nothing outside `DigitalLink` and its `+Radio` file sets them.
    var radioPath: RadioPath = .ownConnection
    private(set) var status: WSJTXStatus?
    private(set) var list = DecodeList()
    private(set) var notice: String?
    /// Why a radio request was not carried out: split asked for, a radio that
    /// cannot be keyed, no radio, no heartbeat, the radio-link port taken.
    var radioNote: String?
    private(set) var unlogged: [Unlogged] = []
    private(set) var ignoredInstances: Set<String> = []
    /// What stations last sent to this station's call, one per sender, newest
    /// last — the contact line's "heard" (`DigitalProgress`).
    private(set) var addressedToMe: [DigitalProgress.Heard] = []
    /// The last contact WSJT-X reported logging, until WSJT-X moves on from it.
    private(set) var loggedNote: DigitalProgress.Logged?
    /// Stations the open log needs that are calling CQ on WSJT-X's band now,
    /// in the order they were first heard. The first is the one the Answer
    /// button and ⌥⌘Return mean, so a later caller never slides in under
    /// a finger already on its way down.
    private(set) var needed: [NeededCaller] = []

    // MARK: The session

    @ObservationIgnored private var config: Config?
    /// Non-nil while listening; every callback carries the one it was wired in.
    @ObservationIgnored private(set) var session: UUID?
    @ObservationIgnored private var udp: (any UDPListening)?
    @ObservationIgnored private var cancelTimer: (() -> Void)?
    /// The WSJT-X instance this link listens to: the first one heard.
    @ObservationIgnored private var instanceID: String?
    /// Where that instance's datagrams last came from, and so where replies go.
    @ObservationIgnored private var peer: UDPPeer?
    @ObservationIgnored private var schema: UInt32 = WSJTXMessage.highestSchema
    @ObservationIgnored private var lastHeard: Date?
    @ObservationIgnored private var switchSentThisSession = false
    /// Datagrams dropped as unreadable — counted, never acted on.
    @ObservationIgnored private(set) var droppedDatagrams = 0

    // Kept until `stop`, across a restart: what to put back on letting go.
    @ObservationIgnored private var launchedProgram = false
    /// The configuration WSJT-X was found in, set when the link switched it away.
    @ObservationIgnored private var switchedFrom: String?

    @ObservationIgnored private var sink: Sink?
    /// Changes with each `attach`, so an old log's observation dies with it.
    @ObservationIgnored private var sinkToken = UUID()
    /// What has already been logged or kept unlogged: call, mode, time off to
    /// the second, Tx frequency. Bounded; oldest forgotten first.
    @ObservationIgnored private var loggedKeys: [LoggedKey] = []
    nonisolated static let loggedMemory = 200
    nonisolated static let unloggedLimit = 50
    nonisolated static let ignoredInstanceLimit = 8

    /// When each listed caller was heard calling CQ live, and on which band.
    private struct CQHeard {
        var first: Date
        var last: Date
        var band: Band
    }
    @ObservationIgnored private var heardCQ: [String: CQHeard] = [:]
    /// Needed callers already rung for, until they go quiet.
    @ObservationIgnored private var rung: Set<String> = []

    // MARK: Highlights in WSJT-X's Band Activity pane

    /// `NetworkMessage.hpp`: "limit the number of active highlighting requests
    /// to no more than 100".
    nonisolated static let highlightLimit = 100
    /// The header's limit; a test lowers it to watch the oldest go first.
    @ObservationIgnored var highlightLimit = DigitalLink.highlightLimit
    /// What WSJT-X has been asked to show for each call, as far as this app
    /// knows. Only listed callers, so never more than the list holds.
    @ObservationIgnored private var highlighted: [String: SpotStatus] = [:]
    /// When each listed caller was last decoded: the newest are the ones
    /// highlighted when there are more than the limit. Pruned to the list.
    @ObservationIgnored private var lastDecoded: [String: UInt64] = [:]
    @ObservationIgnored private var decodeSequence: UInt64 = 0
    /// Set by any highlight sent; `CLEARALL!` goes out on letting go only then.
    @ObservationIgnored private var highlightsSent = false
    /// Whether the limit being hit has been logged since the list last fell under it.
    @ObservationIgnored private var highlightLimitLogged = false

    // MARK: The radio side's state (DigitalLink+Radio.swift)

    @ObservationIgnored var tcp: (any TCPServing)?
    /// One parser per client connection: a new connection starts empty.
    @ObservationIgnored var commander = CommanderParser()
    @ObservationIgnored var hasClient = false
    /// Set when the server reports a connection while one is already held —
    /// which the real server never does. The link cannot then tell whose bytes
    /// are whose, so it keys nothing until a clean reconnect.
    @ObservationIgnored var clientIsAmbiguous = false
    /// What this connection was last told the radio's frequency and mode are
    /// — for the log only, which says so each time the answer changes.
    @ObservationIgnored var lastAnsweredHz: Int?
    @ObservationIgnored var lastAnsweredMode: String?

    init(radio: RadioController) {
        self.radio = radio
        launchProgram = { [weak self] in self?.launchInstalledProgram() }
    }

    // MARK: Starting and stopping

    /// Listen with `newConfig`. Idempotent; a changed config restarts the
    /// listeners (unkeying first). From off, also launches WSJT-X — not
    /// activated, so the keyboard stays here — unless it is already running.
    func start(_ newConfig: Config) {
        if session != nil {
            guard newConfig != config else { return }
            Self.digitalLog.notice("link restarting: settings changed")
            tearDown()
            open(newConfig)
            return
        }
        open(newConfig)
        guard session != nil else { return }
        if !isProgramRunning() {
            launchedProgram = true
            launchProgram()
            Self.digitalLog.notice("launch of WSJT-X asked")
        } else {
            Self.digitalLog.notice("WSJT-X is already running; not launched")
        }
    }

    /// Let go: unkey if holding, clear the highlights put in WSJT-X's Band
    /// Activity pane, switch WSJT-X back to the configuration it was found in,
    /// send `Close` only if this app launched it, and close both listeners.
    /// Harmless before `start` and when repeated.
    /// `reason` is for the log only: disconnect, window closed, quit.
    func stop(because reason: String = "not given") {
        let wasListening = session != nil
        releaseKey(cause: "stop")
        if session != nil {
            clearHighlights()
            if let original = switchedFrom {
                if send(.switchConfiguration(id: instanceID ?? "", name: original)) {
                    Self.digitalLog.notice("WSJT-X switched back to configuration \(original, privacy: .public)")
                }
            }
            if launchedProgram {
                if send(.close(id: instanceID ?? "")) {
                    Self.digitalLog.notice("Close sent to WSJT-X (this app launched it)")
                }
            }
        }
        tearDown()
        launchedProgram = false
        switchedFrom = nil
        if wasListening { Self.digitalLog.notice("link stopped: \(reason, privacy: .public)") }
    }

    private func open(_ newConfig: Config) {
        guard let port = Self.port(newConfig.udpPort) else {
            phase = .failed("\(newConfig.udpPort) is not a port number. Change the UDP port in Setup.")
            Self.digitalLog.notice("UDP port \(newConfig.udpPort, privacy: .public) is not a port number; link not started")
            return
        }
        let listener: any UDPListening
        do {
            listener = try makeUDP(port)
        } catch {
            phase = .failed(Self.portFailure(error, port: port, setting: "UDP port"))
            Self.digitalLog.notice("UDP port \(port, privacy: .public) could not be opened: \(error.localizedDescription, privacy: .public)")
            return
        }
        let session = UUID()
        self.session = session
        config = newConfig
        udp = listener
        listener.onDatagram = { [weak self] data, peer in
            Task { @MainActor [weak self] in
                guard let self, self.session == session else { return }
                self.receive(data, from: peer)
            }
        }
        phase = .listening
        openRadioLink(newConfig.radioPort, session: session)
        cancelTimer = startTimer(Self.watchdogInterval) { [weak self] in self?.tick() }
        Self.digitalLog.notice("link started: UDP port \(port, privacy: .public), radio-link port \(newConfig.radioPort, privacy: .public), configuration \"\(newConfig.configuration, privacy: .public)\"")
    }

    /// Everything a session holds, let go. Unkeys first; then, while the
    /// listener can still send, clears any highlights (a restart's case —
    /// `stop` has already cleared them).
    private func tearDown() {
        releaseKey(cause: "link closed")
        clearHighlights()
        cancelTimer?()
        cancelTimer = nil
        session = nil
        config = nil
        udp?.onDatagram = nil
        udp?.close()
        udp = nil
        closeRadioLink()
        radioNote = nil
        instanceID = nil
        peer = nil
        lastHeard = nil
        schema = WSJTXMessage.highestSchema
        switchSentThisSession = false
        status = nil
        list.clear()
        addressedToMe = []
        loggedNote = nil
        ignoredInstances = []
        phase = .off
        refreshVerdicts()
    }

    nonisolated static func port(_ value: Int) -> UInt16? {
        (1...65535).contains(value) ? UInt16(value) : nil
    }

    /// "Port 2237 is already in use by another program. Change the UDP port in Setup."
    nonisolated static func portFailure(_ error: Error, port: UInt16, setting: String) -> String {
        let cause = (error as? LocalizedError)?.errorDescription ?? "Could not listen on port \(port)."
        return "\(cause) Change the \(setting) in Setup."
    }

    private func launchInstalledProgram() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleIdentifier) else {
            programLaunchFailed("WSJT-X is not installed")
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        let session = self.session
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [weak self] _, error in
            guard let error else { return }
            let text = error.localizedDescription
            Task { @MainActor [weak self] in
                guard let self, session != nil, self.session == session else { return }
                self.programLaunchFailed(text)
            }
        }
    }

    /// The launch did not happen: say why. This app did not start the
    /// program after all, so letting go must never send `Close` to a WSJT-X
    /// the operator starts by hand. The listeners stay open — that hand-started
    /// WSJT-X still links.
    func programLaunchFailed(_ reason: String) {
        phase = .failed(reason)
        launchedProgram = false
        Self.digitalLog.notice("launch of WSJT-X failed: \(reason, privacy: .public)")
    }

    // MARK: The window

    /// Where contacts go and what colours the list; nil when no log is open.
    func attach(_ sink: Sink?) {
        self.sink = sink
        sinkToken = UUID()
        refreshVerdicts()
        observeLog()
    }

    /// Re-colour the list and re-word the notice whenever the log changes, or
    /// the POTA board does: asking it here is what makes its list observed.
    private func observeLog() {
        guard let document = sink?.document else { return }
        let token = sinkToken
        withObservationTracking {
            _ = document.generation
            _ = sink?.recentPark("", .distantPast, .distantPast)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.sinkToken == token else { return }
                self.refreshVerdicts()
                self.observeLog()
            }
        }
    }

    // MARK: Liveness

    /// The heartbeat watchdog. Lost after `silenceLimit` with nothing heard,
    /// and the key let go at once.
    func tick() {
        refreshNeeded()
        guard session != nil, phase == .linked, let lastHeard,
              now().timeIntervalSince(lastHeard) >= Self.silenceLimit else { return }
        phase = .lost
        refreshNeeded()
        Self.digitalLog.notice("heartbeat lost: nothing heard from WSJT-X for \(Int(Self.silenceLimit), privacy: .public) s")
        releaseKey(cause: "heartbeat lost")
    }

    // MARK: Datagrams in

    private func receive(_ data: Data, from peer: UDPPeer) {
        guard let message = WSJTXMessage.parse(data) else {
            droppedDatagrams &+= 1
            return
        }
        let id = message.instanceID
        if instanceID == nil { instanceID = id }
        guard id == instanceID else {
            if ignoredInstances.count < Self.ignoredInstanceLimit {
                let ignoredID = String(id.prefix(64))
                if !ignoredInstances.contains(ignoredID) {
                    Self.digitalLog.notice("second WSJT-X instance ignored: \(ignoredID, privacy: .public) (linked to \(self.instanceID ?? "", privacy: .public))")
                }
                ignoredInstances.insert(ignoredID)
            }
            return
        }
        self.peer = peer
        lastHeard = now()
        let phaseBefore = phase
        switch phase {
        case .listening, .lost, .failed: phase = .linked
        case .off, .linked: break
        }
        switch phaseBefore {
        case .lost:
            Self.digitalLog.notice("heartbeat back: WSJT-X \(id, privacy: .public) is being heard again")
        case .listening, .failed:
            if case .heartbeat(_, let maxSchema, let version, let revision) = message {
                Self.digitalLog.notice("linked to WSJT-X \(id, privacy: .public), version \(version, privacy: .public) \(revision, privacy: .public), schema \(min(WSJTXMessage.highestSchema, max(2, maxSchema)), privacy: .public)")
            } else {
                Self.digitalLog.notice("linked to WSJT-X \(id, privacy: .public) (first heard from a message other than a heartbeat), schema \(self.schema, privacy: .public)")
            }
        case .off, .linked:
            break
        }
        switch message {
        case .heartbeat(_, let maxSchema, _, _):
            schema = min(WSJTXMessage.highestSchema, max(2, maxSchema))
        case .status(let s):
            let bandOrModeChanged = s.dialFrequencyHz != status?.dialFrequencyHz || s.mode != status?.mode
            if let note = loggedNote, DigitalProgress.endsLoggedNote(note, from: status, to: s) {
                loggedNote = nil
            }
            status = s
            adoptConfiguration(of: s)
            if bandOrModeChanged { refreshVerdicts() } else { refreshNeeded() }
        case .decode(let d):
            let verdicts = Verdicts(self)
            let caller = DecodeList.caller(in: d.message)
            let verdict = caller.map { verdicts.verdict(call: $0.call, grid: $0.grid) } ?? .unworked
            list.add(d, status: verdict.status, need: verdict.need)
            if let caller, list.entries.contains(where: { $0.call == caller.call && $0.decode == d }) {
                decodeSequence &+= 1
                lastDecoded[caller.call] = decodeSequence
                noteCQ(d, from: caller.call, band: verdicts.band)
            }
            syncHighlights(judged: verdicts.canJudge)
            if let me = status?.deCall, let heard = DigitalProgress.heard(d, myCall: me) {
                addressedToMe.removeAll { $0.from == heard.from }
                addressedToMe.append(heard)
                if addressedToMe.count > DigitalProgress.heardLimit {
                    addressedToMe.removeFirst(addressedToMe.count - DigitalProgress.heardLimit)
                }
            }
        case .clear:
            list.clear()
            addressedToMe = []
            refreshNeeded()
            syncHighlights(judged: false)
        case .qsoLogged(let qso):
            log(qso)
        case .close:
            programClosed()
        case .other:
            break
        }
    }

    /// WSJT-X quit. Nothing of it is left to talk to, and it is not ours to close.
    private func programClosed() {
        Self.digitalLog.notice("WSJT-X sent Close: it is quitting")
        releaseKey(cause: "WSJT-X closed")
        instanceID = nil
        peer = nil
        lastHeard = nil
        status = nil
        list.clear()
        addressedToMe = []
        loggedNote = nil
        launchedProgram = false
        phase = .listening
        refreshVerdicts()   // forgets the highlights: the program showing them is gone
        highlightsSent = false
    }

    /// On the first Status of a session: switch to the configured
    /// configuration once if it differs, remembering the one WSJT-X was in.
    private func adoptConfiguration(of s: WSJTXStatus) {
        guard !switchSentThisSession else { return }
        let wanted = (config?.configuration ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty, s.configurationName != wanted else { return }
        switchSentThisSession = true
        if switchedFrom == nil, !s.configurationName.isEmpty { switchedFrom = s.configurationName }
        if send(.switchConfiguration(id: s.id, name: wanted)) {
            Self.digitalLog.notice("WSJT-X asked to switch configuration \(s.configurationName, privacy: .public) -> \(wanted, privacy: .public)")
        }
    }

    // MARK: Commands out

    /// Whether the datagram went out: false when there is no peer to send to.
    @discardableResult
    private func send(_ command: WSJTXCommand) -> Bool {
        guard let udp, let peer, instanceID != nil else { return false }
        udp.send(command.encoded(schema: schema), to: peer)
        return true
    }

    func moveSelection(by delta: Int) {
        list.moveSelection(by: delta)
    }

    func answerSelected() {
        guard let id = list.selectedID else { return }
        answer(id)
    }

    /// WSJT-X `Reply`, echoing the decode's own fields exactly.
    func answer(_ id: UUID) {
        guard let entry = list.entries.first(where: { $0.id == id }) else { return }
        if send(.reply(to: entry.decode, modifiers: 0)) {
            Self.digitalLog.notice("Reply sent to \(entry.call, privacy: .public) (decode time \(entry.decode.timeMs, privacy: .public) ms, SNR \(entry.decode.snr, privacy: .public))")
        }
    }

    /// ⌥⌘Return and the needed line's button: the CQ of the needed station
    /// shown there. Sent only from the operator's own press — never because a
    /// needed station was heard (ARRL WAS rule 3 wants the operator to start
    /// each contact).
    func answerNeeded() {
        refreshNeeded()
        guard let caller = needed.first else { return }
        answer(caller.entryID)
    }

    /// `HaltTx`, and unkey if the app holds the key for WSJT-X.
    func haltTransmit() {
        if let instanceID {
            if send(.haltTx(id: instanceID, autoTxOnly: false)) {
                Self.digitalLog.notice("HaltTx sent")
            }
        }
        releaseKey(cause: "halt")
    }

    /// "FT8" / "FT4" → `Configure`, every other field "no change"; any other
    /// mode is not WSJT-X's business.
    func setMode(_ rawMode: String) {
        let mode = rawMode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard mode == "FT8" || mode == "FT4", let status, let instanceID else { return }
        if send(.configureMode(id: instanceID, mode: mode, keeping: status)) {
            Self.digitalLog.notice("Configure sent: mode \(mode, privacy: .public)")
        }
    }

    /// Bring the WSJT-X window forward.
    func showProgram() {
        activateProgram()
    }

    // MARK: Colouring

    /// One pass's worth of what the sink knows, asked once per pass.
    private struct Verdicts {
        let sink: Sink?
        let contest: ContestDefinition?
        let band: Band?
        let rawMode: String
        let multiplierKeys: Set<ScoreEngine.MultKey>
        let states: DigitalContact.StateChase?
        let now: Date

        @MainActor init(_ link: DigitalLink) {
            sink = link.sink
            contest = link.sink?.contest()
            // WSJT-X's own dial, never the app's radio: the two arrangements
            // can then never disagree about a band.
            band = link.status.flatMap { DigitalContact.band(forHz: $0.dialFrequencyHz) }
            rawMode = link.status?.mode ?? ""
            now = link.now()
            multiplierKeys = contest == nil ? [] : (link.sink?.multiplierKeys() ?? [])
            if let contest, let log = link.sink?.document?.log {
                states = DigitalContact.StateChase(log: log, contest: contest)
            } else {
                states = nil
            }
        }

        /// A log, its rules and WSJT-X's band are all known, so a status is a
        /// verdict and not the list's default.
        var canJudge: Bool { sink?.document != nil && contest != nil && band != nil }

        @MainActor func verdict(call: String, grid: String?) -> DigitalContact.Verdict {
            guard let sink, let document = sink.document, let contest, let band else { return .unworked }
            return DigitalContact.verdict(call: call, grid: grid, theirPark: sink.recentPark(call, now, now),
                                          band: band, rawMode: rawMode,
                                          log: document.log, contest: contest,
                                          multiplierKeys: multiplierKeys, states: states, now: now,
                                          worked: sink.worked)
        }
    }

    /// The whole list re-coloured and the notice re-worded: on a new log, a
    /// log change, and a band or mode change in WSJT-X.
    private func refreshVerdicts() {
        let verdicts = Verdicts(self)
        list.rejudge { verdicts.verdict(call: $0.call, grid: $0.grid) }
        refreshNeeded()
        syncHighlights(judged: verdicts.canJudge)
        if let sink, let document = sink.document, let contest = verdicts.contest, let status {
            notice = DigitalContact.notice(rawMode: status.mode, log: document.log, contest: contest,
                                           contestName: sink.contestName())
        } else {
            notice = nil
        }
    }

    // MARK: Needed stations calling now

    /// A CQ just decoded off the air. A replayed one, one played from a file,
    /// or one WSJT-X itself doubts puts nobody forward.
    private func noteCQ(_ d: WSJTXDecode, from call: String, band: Band?) {
        guard d.isNew, !d.offAir, !d.lowConfidence, let band else { return }
        let time = now()
        if let known = heardCQ[call], known.band == band, isFresh(known, at: time) {
            heardCQ[call]?.last = time
        } else {
            heardCQ[call] = CQHeard(first: time, last: time, band: band)
            rung.remove(call)
        }
        refreshNeeded()
        // Once as a station starts calling, not at every CQ it sends.
        guard needed.contains(where: { $0.call == call }), rung.insert(call).inserted else { return }
        Self.digitalLog.notice("needed station calling CQ: \(call, privacy: .public)")
        ring()
    }

    private func isFresh(_ heard: CQHeard, at time: Date) -> Bool {
        time.timeIntervalSince(heard.last) <= Self.callerFreshness
    }

    /// Who is put forward: needed by the log, calling CQ lately on the band
    /// WSJT-X is on, and not the station it is already calling.
    private func refreshNeeded() {
        let time = now()
        let listed = Set(list.entries.map(\.call))
        heardCQ = heardCQ.filter { listed.contains($0.key) && isFresh($0.value, at: time) }
        rung.formIntersection(heardCQ.keys)

        let band = status.flatMap { DigitalContact.band(forHz: $0.dialFrequencyHz) }
        let calling = status.flatMap { $0.txEnabled ? $0.dxCall.trimmingCharacters(in: .whitespaces).uppercased() : nil }
        let waiting = phase != .linked ? [] : list.entries
            .compactMap { entry in heardCQ[entry.call].map { (entry: entry, heard: $0) } }
            .filter { $0.entry.status == .neededMultiplier && $0.heard.band == band && $0.entry.call != calling }
            .sorted { ($0.heard.first, $0.entry.call) < ($1.heard.first, $1.entry.call) }
            .map { NeededCaller(entryID: $0.entry.id, call: $0.entry.call, need: $0.entry.need,
                                snr: $0.entry.decode.snr, timeMs: $0.entry.decode.timeMs) }
        if waiting != needed { needed = waiting }
    }

    // MARK: Highlighting in WSJT-X

    /// Bring WSJT-X's Band Activity colours into line with the list: each
    /// listed caller in its status's colour (`SpotStatus.highlight`), sent
    /// only when that colour changes or the caller newly enters the list; a
    /// caller gone from the list is cleared. At most `highlightLimit` are
    /// held — the most recently decoded — and room is made, oldest first,
    /// before a new one is sent. Nothing is coloured while no log can judge
    /// (`judged` false): the list's blue is then a default, not a verdict.
    /// "Highlight last" is false: the colour belongs to the call, so every
    /// line of it in the pane shows it.
    private func syncHighlights(judged: Bool) {
        let listed = Set(list.entries.map(\.call))
        lastDecoded = lastDecoded.filter { listed.contains($0.key) }
        var wanted: [String: SpotStatus] = [:]
        if judged {
            for entry in list.entries.sorted(by: { isNewer($0.call, than: $1.call) }).prefix(max(0, highlightLimit)) {
                wanted[entry.call] = entry.status
            }
        }
        if judged, list.entries.count > highlightLimit {
            if !highlightLimitLogged {
                highlightLimitLogged = true
                Self.digitalLog.notice("highlight limit of \(self.highlightLimit, privacy: .public) reached: \(self.list.entries.count, privacy: .public) callers listed, the oldest are not coloured in WSJT-X")
            }
        } else {
            highlightLimitLogged = false
        }
        let id = instanceID ?? ""
        for call in highlighted.keys.sorted(by: { isNewer($1, than: $0) }) where wanted[call] == nil {
            highlighted[call] = nil
            send(.highlight(id: id, call: call, background: nil, foreground: nil, lastOnly: false))
        }
        for (call, status) in wanted.sorted(by: { isNewer($1.key, than: $0.key) }) where highlighted[call] != status {
            highlighted[call] = status
            let colours = status.highlight
            send(.highlight(id: id, call: call, background: colours.background, foreground: colours.foreground,
                            lastOnly: false))
            highlightsSent = true
        }
    }

    /// Decoded more recently; ties (never decoded) by call, so the order is fixed.
    private func isNewer(_ a: String, than b: String) -> Bool {
        let (x, y) = (lastDecoded[a] ?? 0, lastDecoded[b] ?? 0)
        return x != y ? x > y : a > b
    }

    /// Every held highlight cleared, then `CLEARALL!` for anything this app
    /// lost track of — the header says it empties WSJT-X's list but leaves
    /// the screen, which is why each call is cleared first. Bounded by the
    /// limit. Sent only while the session can still reach WSJT-X.
    private func clearHighlights() {
        let id = instanceID ?? ""
        for call in highlighted.keys.sorted(by: { isNewer($1, than: $0) }) {
            send(.highlight(id: id, call: call, background: nil, foreground: nil, lastOnly: false))
        }
        if highlightsSent {
            send(.highlight(id: id, call: WSJTXCommand.clearAllCallsign, background: nil, foreground: nil,
                            lastOnly: false))
        }
        highlighted = [:]
        lastDecoded = [:]
        highlightsSent = false
    }

    // MARK: Logging

    private struct LoggedKey: Equatable {
        let call: String
        let mode: String
        let second: Int64
        let hz: UInt64

        init(_ qso: WSJTXLoggedQSO) {
            call = qso.dxCall.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            mode = qso.mode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            second = Int64(qso.timeOff.timeIntervalSince1970.rounded(.down))
            hz = qso.txFrequencyHz
        }
    }

    /// One row per contact (or per county on a county line) in the attached
    /// log, on its window's undo manager, and then kept by the window
    /// (`Sink.keep`) — once per contact. The same contact again — WSJT-X can
    /// be made to resend — is logged once. What cannot be logged is kept with
    /// its reason, never dropped silently.
    private func log(_ qso: WSJTXLoggedQSO) {
        let key = LoggedKey(qso)
        Self.digitalLog.notice("QSOLogged received: \(key.call, privacy: .public) \(key.mode, privacy: .public) \(qso.txFrequencyHz, privacy: .public) Hz, off \(qso.timeOff.formatted(.iso8601), privacy: .public)")
        guard !loggedKeys.contains(key) else {
            Self.digitalLog.notice("QSOLogged for \(key.call, privacy: .public) is a duplicate datagram; ignored")
            return
        }
        loggedKeys.append(key)
        if loggedKeys.count > Self.loggedMemory { loggedKeys.removeFirst(loggedKeys.count - Self.loggedMemory) }
        let call = String(key.call.prefix(20))
        guard let sink, let document = sink.document else { return keepUnlogged(call, Self.noLogReason) }
        guard let contest = sink.contest() else { return keepUnlogged(call, Self.noContestReason) }
        let park = sink.recentPark(key.call, qso.timeOn, qso.timeOff)
        switch DigitalContact.rows(for: qso, log: document.log, contest: contest, theirPark: park) {
        case .success(let rows):
            document.append(qsos: rows, undoManager: sink.undoManager())
            let band = DigitalContact.band(forHz: qso.txFrequencyHz)?.rawValue ?? "unknown band"
            let logName = sink.contestName()
            Self.digitalLog.notice("\(call, privacy: .public) appended: \(rows.count, privacy: .public) row(s) to \(logName, privacy: .public), \(band, privacy: .public), park \(park ?? "none", privacy: .public)")
            sink.keep()
            Self.digitalLog.notice("\(call, privacy: .public) kept: the window was asked to save the log")
            noteLogged(call, inLog: true, park: park)
        case .failure(let refusal):
            keepUnlogged(call, refusal.reason)
        }
    }

    /// The contact line says so until WSJT-X moves on; what that station sent
    /// during the contact is behind it.
    private func noteLogged(_ call: String, inLog: Bool, park: String? = nil) {
        loggedNote = DigitalProgress.Logged(call: call, inLog: inLog, park: park)
        addressedToMe.removeAll { $0.from == call }
    }

    private func keepUnlogged(_ call: String, _ reason: String) {
        noteLogged(call, inLog: false)
        Self.digitalLog.notice("\(call, privacy: .public) not logged: \(reason, privacy: .public)")
        unlogged.append(Unlogged(id: UUID(), call: call, reason: reason))
        if unlogged.count > Self.unloggedLimit { unlogged.removeFirst(unlogged.count - Self.unloggedLimit) }
    }
}

extension WSJTXMessage {
    /// The sending instance's id, whatever the message.
    var instanceID: String {
        switch self {
        case .heartbeat(let id, _, _, _), .clear(let id), .close(let id), .other(_, let id): id
        case .status(let s): s.id
        case .decode(let d): d.id
        case .qsoLogged(let q): q.id
        }
    }
}

extension AppSettings {
    /// The three preferences as the link takes them, in one place so the
    /// setup popover and the panel cannot drift over which key drives what.
    var digitalLink: DigitalLink.Config {
        DigitalLink.Config(udpPort: digitalLinkUDPPort, radioPort: digitalLinkRadioPort,
                           configuration: digitalLinkConfiguration)
    }
}
