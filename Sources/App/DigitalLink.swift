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
/// Several WSJT-X may report to the one UDP port, each on its own slice or
/// receiver (design 2026-12-29, several slices). Each is known by the id its
/// messages carry — `WSJT-X`, or `WSJT-X - <rig name>` for one started with a
/// rig name — and answers go back to the one that heard the station. The plain
/// one is the first: only it is launched, switched to a configuration, closed,
/// or keyed for through the radio link.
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
        /// How many slices are to be monitored, one WSJT-X each. The link
        /// takes any number whatever this says; it is what lets the link say
        /// that one is missing.
        var slices: Int = 1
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
        /// The WSJT-X that heard it, and the band it was heard on.
        var source = DigitalLink.plainID
        var band: Band? = nil
        /// The list's entry to answer: the call's newest CQ.
        let entryID: UUID
        let call: String
        /// "new state TX"; nil for a plain new multiplier.
        let need: String?
        let snr: Int32
        let timeMs: UInt32
        var id: UUID { entryID }
    }

    /// One WSJT-X reporting to this app, as the panel shows it.
    struct Instance: Identifiable, Equatable, Sendable {
        let id: String
        fileprivate(set) var status: WSJTXStatus?
        /// Nothing heard from it for `silenceLimit`.
        fileprivate(set) var isLost = false
        /// What stations last sent to this station's call, one per sender,
        /// newest last — the contact line's "heard" (`DigitalProgress`).
        fileprivate(set) var addressedToMe: [DigitalProgress.Heard] = []
        /// The last contact it reported logging, until it moves on from it.
        fileprivate(set) var loggedNote: DigitalProgress.Logged?

        var band: Band? { status.flatMap { DigitalContact.band(forHz: $0.dialFrequencyHz) } }
        /// `SliceB` for `WSJT-X - SliceB`; the plain one is `WSJT-X`.
        var name: String { DigitalLink.shortName(id) }
    }

    /// The id of a WSJT-X started with no rig name (`NetworkMessage.hpp`).
    nonisolated static let plainID = "WSJT-X"

    nonisolated static func shortName(_ id: String) -> String {
        let prefix = plainID + " - "
        let name = id.hasPrefix(prefix) ? String(id.dropFirst(prefix.count)) : id
        return name.isEmpty ? id : String(name.prefix(24))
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
    @ObservationIgnored var runningPrograms: () -> Int = {
        NSRunningApplication.runningApplications(withBundleIdentifier: DigitalLink.bundleIdentifier).count
    }
    /// Set in `init` to `launchInstalledProgram`, which needs `self`.
    @ObservationIgnored var launchProgram: () -> Void = {}
    /// The same while another WSJT-X runs: a new instance, with no rig name.
    @ObservationIgnored var launchPlainProgram: () -> Void = {}
    /// Starts a WSJT-X with this rig name; set in `init` to `runStarter`.
    @ObservationIgnored var launchNamedProgram: (String) -> Void = { _ in }
    /// Whether the operator has put the script that does so in place.
    @ObservationIgnored var canLaunchNamed: () -> Bool = {
        DigitalLink.starterIsInstalled(in: DigitalLink.starterFolder)
    }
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
    /// Every WSJT-X heard this session: the plain one first, the rest in the
    /// order they were first heard.
    private(set) var instances: [Instance] = []
    /// The first one's, which is the only one unless several are running.
    var status: WSJTXStatus? { instances.first?.status }
    var addressedToMe: [DigitalProgress.Heard] { instances.first?.addressedToMe ?? [] }
    var loggedNote: DigitalProgress.Logged? { instances.first?.loggedNote }
    private(set) var list = DecodeList()
    private(set) var notice: String?
    /// Why a radio request was not carried out: split asked for, a radio that
    /// cannot be keyed, no radio, no heartbeat, the radio-link port taken.
    var radioNote: String?
    private(set) var unlogged: [Unlogged] = []
    /// WSJT-X past `instanceLimit`, named and otherwise ignored.
    private(set) var ignoredInstances: Set<String> = []
    /// Stations the open log needs that are calling CQ on a WSJT-X's band now,
    /// in the order they were first heard. The first is the one the Answer
    /// button and ⌥⌘Return mean, so a later caller never slides in under
    /// a finger already on its way down.
    private(set) var needed: [NeededCaller] = []

    /// `Config.slices` and `Config.udpPort` of the running session, for what is said of a
    /// WSJT-X that is missing (`DigitalLink+Slices.swift`).
    private(set) var slices = 1
    private(set) var listeningPort = 0
    /// How many WSJT-X run on this Mac but have not been heard from this
    /// session. Counted at each `tick` and as each is first heard or quits.
    private(set) var unheardPrograms = 0
    /// Whether some have gone unheard for `reportingGrace`.
    private(set) var unheardIsSettled = false
    /// Slices whose WSJT-X this app has just been asked to start, until it is
    /// heard, fails, or `reportingGrace` is over.
    private(set) var starting: [Int: Date] = [:]
    /// The last slice's WSJT-X that could not be started, and why; forgotten
    /// once it is heard or asked for again.
    private var failedStart: (rigName: String, reason: String)?
    var startNote: String? { failedStart.map { "\($0.rigName)'s WSJT-X did not start: \($0.reason)" } }

    // MARK: The session

    @ObservationIgnored private var unheardSince: Date?
    @ObservationIgnored private var openedAt = Date.distantPast
    /// Slices whose WSJT-X has been heard, or launched, since the link started.
    /// Once is enough: one the operator then quits stays quit.
    @ObservationIgnored private var settledSlices: Set<Int> = []
    @ObservationIgnored private var config: Config?
    /// Non-nil while listening; every callback carries the one it was wired in.
    @ObservationIgnored private(set) var session: UUID?
    @ObservationIgnored private var udp: (any UDPListening)?
    @ObservationIgnored private var cancelTimer: (() -> Void)?
    /// What talking to one WSJT-X needs, kept apart from `instances` because
    /// it changes with every datagram and the panel shows none of it.
    private struct Wire {
        /// Where its datagrams last came from, and so where replies go.
        var peer: UDPPeer
        var lastHeard: Date
        var schema: UInt32 = WSJTXMessage.highestSchema
        /// What it has been asked to show for each call, as far as this app
        /// knows. Only listed callers, so never more than the list holds.
        var highlighted: [String: SpotStatus] = [:]
        /// Set by any highlight sent; `CLEARALL!` goes out on letting go only then.
        var highlightsSent = false
        /// Whether the limit being hit has been logged since the list last fell under it.
        var highlightLimitLogged = false
    }
    @ObservationIgnored private var wires: [String: Wire] = [:]
    @ObservationIgnored private var switchSentThisSession = false
    /// Datagrams dropped as unreadable — counted, never acted on.
    @ObservationIgnored private(set) var droppedDatagrams = 0

    // Kept until `stop`, across a restart: what to put back on letting go.
    /// The WSJT-X this app started, by id: the ones it closes.
    @ObservationIgnored private var launchedPrograms: Set<String> = []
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
    /// More than any radio has receivers for; the port takes datagrams from
    /// any program on this Mac, so the table has an end.
    nonisolated static let instanceLimit = 8
    nonisolated static let ignoredInstanceLimit = 8

    /// A caller as one WSJT-X hears it.
    private struct CallerKey: Hashable {
        let source: String
        let call: String
    }

    /// When each listed caller was heard calling CQ live, and on which band.
    private struct CQHeard {
        var first: Date
        var last: Date
        var band: Band
    }
    @ObservationIgnored private var heardCQ: [CallerKey: CQHeard] = [:]
    /// Needed callers already rung for, until they go quiet.
    @ObservationIgnored private var rung: Set<CallerKey> = []

    // MARK: Highlights in WSJT-X's Band Activity pane

    /// `NetworkMessage.hpp`: "limit the number of active highlighting requests
    /// to no more than 100".
    nonisolated static let highlightLimit = 100
    /// The header's limit; a test lowers it to watch the oldest go first.
    @ObservationIgnored var highlightLimit = DigitalLink.highlightLimit
    /// When each listed caller was last decoded: the newest are the ones
    /// highlighted when there are more than the limit. Pruned to the list.
    @ObservationIgnored private var lastDecoded: [CallerKey: UInt64] = [:]
    @ObservationIgnored private var decodeSequence: UInt64 = 0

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
        launchPlainProgram = { [weak self] in self?.launchInstalledProgram(another: true) }
        launchNamedProgram = { [weak self] in self?.runStarter($0) }
    }

    // MARK: Starting and stopping

    /// Listen with `newConfig`. Idempotent; a changed config restarts the
    /// listeners (unkeying first), except for the number of slices, which no
    /// listener depends on. From off, also launches WSJT-X — not activated, so
    /// the keyboard stays here — unless it is already running, and with it each
    /// other slice's, once the operator has put the script for that in place.
    func start(_ newConfig: Config) {
        if session != nil {
            guard newConfig != config else { return }
            // One added in Setup while linked has a Start button there; it
            // does not open a program with each press of the stepper.
            if newConfig.slices > slices { settledSlices.formUnion(max(slices, 1)..<newConfig.slices) }
            config?.slices = newConfig.slices
            slices = newConfig.slices
            guard newConfig != config else { return }
            Self.digitalLog.notice("link restarting: settings changed")
            tearDown()
            open(newConfig)
            return
        }
        open(newConfig)
        guard session != nil else { return }
        if runningPrograms() == 0 {
            launch(slice: 0, with: launchProgram)
            if slices > 1, canLaunchNamed() {
                for index in 1..<min(slices, Self.instanceLimit) { launchNamed(slice: index) }
            }
        } else {
            Self.digitalLog.notice("WSJT-X is already running; not launched")
        }
    }

    /// Let go: unkey if holding, clear the highlights put in WSJT-X's Band
    /// Activity pane, switch WSJT-X back to the configuration it was found in,
    /// send `Close` to each this app launched, and close both listeners.
    /// Harmless before `start` and when repeated.
    /// `reason` is for the log only: disconnect, window closed, quit.
    func stop(because reason: String = "not given") {
        let wasListening = session != nil
        releaseKey(cause: "stop")
        if session != nil {
            clearHighlights()
            if let original = switchedFrom {
                if send(.switchConfiguration(id: Self.plainID, name: original), to: Self.plainID) {
                    Self.digitalLog.notice("WSJT-X switched back to configuration \(original, privacy: .public)")
                }
            }
            for id in launchedPrograms.sorted() where send(.close(id: id), to: id) {
                Self.digitalLog.notice("Close sent to WSJT-X \(id, privacy: .public) (this app launched it)")
            }
        }
        tearDown()
        launchedPrograms = []
        settledSlices = []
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
        slices = newConfig.slices
        listeningPort = newConfig.udpPort
        openedAt = now()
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
        wires = [:]
        switchSentThisSession = false
        instances = []
        list.clear()
        ignoredInstances = []
        unheardPrograms = 0
        unheardIsSettled = false
        unheardSince = nil
        starting = [:]
        failedStart = nil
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

    /// `another`: beside one that is running. A new instance takes no
    /// arguments from this app — macOS ignores them from a sandboxed one
    /// (`NSWorkspace.h`) — so it can only be the plain WSJT-X. The others are
    /// started by the operator's script (`DigitalLink+Starter.swift`).
    private func launchInstalledProgram(another: Bool = false) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleIdentifier) else {
            programLaunchFailed("WSJT-X is not installed")
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.createsNewApplicationInstance = another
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
        launchedPrograms.remove(Self.plainID)
        starting[0] = nil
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

    /// The heartbeat watchdog. A WSJT-X is lost after `silenceLimit` with
    /// nothing heard from it, the link once every one is; and the key is let
    /// go at once when the lost one is the one it is held for.
    func tick() {
        countPrograms()
        launchMissing()
        guard session != nil, phase == .linked else { return refreshNeeded() }
        for i in instances.indices where !instances[i].isLost {
            let id = instances[i].id
            guard let heard = wires[id]?.lastHeard, now().timeIntervalSince(heard) >= Self.silenceLimit else { continue }
            instances[i].isLost = true
            Self.digitalLog.notice("heartbeat lost: nothing heard from \(id, privacy: .public) for \(Int(Self.silenceLimit), privacy: .public) s")
            if i == 0 { releaseKey(cause: "heartbeat lost") }
        }
        if instances.allSatisfy(\.isLost) { phase = .lost }
        refreshNeeded()
    }

    /// WSJT-X sends a heartbeat as it starts and every 15 s after
    /// (`NetworkMessage.hpp`): this long with none, and it is not sending here.
    nonisolated static let reportingGrace: TimeInterval = 20

    private func countPrograms() {
        guard session != nil else { return }
        let time = now()
        let stillStarting = starting.filter { time.timeIntervalSince($0.value) < Self.reportingGrace }
        if stillStarting.count != starting.count { starting = stillStarting }
        let unheard = max(0, runningPrograms() - instances.count)
        if unheard == 0 { unheardSince = nil } else if unheardSince == nil { unheardSince = time }
        let settled = unheardSince.map { time.timeIntervalSince($0) >= Self.reportingGrace } ?? false
        if unheardPrograms != unheard { unheardPrograms = unheard }
        if unheardIsSettled != settled {
            unheardIsSettled = settled
            if settled { Self.digitalLog.notice("\(unheard, privacy: .public) WSJT-X running but not reporting to UDP port \(self.listeningPort, privacy: .public)") }
        }
    }

    /// Several slices, and some WSJT-X were running when the link started: the
    /// second slice's left open from last time, say, or only the plain one. The
    /// rest are then started as they would have been with none running. Only
    /// when every running one has been heard, so that none missing can be
    /// running unseen.
    private func launchMissing() {
        guard session != nil, slices > 1, !instances.isEmpty, unheardPrograms == 0,
              !instances.contains(where: \.isLost),
              now().timeIntervalSince(openedAt) >= Self.reportingGrace else { return }
        let missing = sliceSetup(count: slices).filter { $0.report == .notRunning && !settledSlices.contains($0.index) }
        guard !missing.isEmpty else { return }
        for slice in missing where slice.index == 0 { launch(slice: 0, with: launchPlainProgram) }
        let named = missing.filter { $0.index > 0 }
        guard !named.isEmpty, canLaunchNamed() else { return }
        for slice in named { launchNamed(slice: slice.index) }
    }

    /// Setup's Start button: one slice's WSJT-X, when it is not running.
    func startSlice(_ index: Int) {
        guard session != nil, index > 0, canLaunchNamed() else { return }
        countPrograms()
        guard sliceSetup(count: slices).first(where: { $0.index == index })?.report == .notRunning else { return }
        launchNamed(slice: index)
    }

    private func launchNamed(slice index: Int) {
        guard let name = Self.rigName(slice: index) else { return }
        launch(slice: index) { launchNamedProgram(name) }
    }

    /// Noted before it is asked for: a launch that fails at once undoes it.
    private func launch(slice index: Int, with launch: () -> Void) {
        let id = Self.programID(slice: index)
        settledSlices.insert(index)
        launchedPrograms.insert(id)
        starting[index] = now()
        forgetFailedStart(of: index)
        Self.digitalLog.notice("launch of \(id, privacy: .public) asked")
        launch()
    }

    /// The link itself is well: the other slices go on. As for the plain one,
    /// one the operator then starts by hand is not this app's to close.
    func namedLaunchFailed(_ rigName: String, reason: String) {
        launchedPrograms.remove(Self.plainID + " - " + rigName)
        starting = starting.filter { Self.rigName(slice: $0.key) != rigName }
        failedStart = (rigName, reason)
        Self.digitalLog.notice("launch of \(rigName, privacy: .public) failed: \(reason, privacy: .public)")
    }

    /// Slices now heard need no starting, now or later.
    private func settleHeardSlices() {
        for slice in sliceSetup(count: slices) where slice.report == .reporting || slice.report == .silent {
            settledSlices.insert(slice.index)
            starting[slice.index] = nil
            forgetFailedStart(of: slice.index)
        }
    }

    private func forgetFailedStart(of index: Int) {
        if let failedStart, failedStart.rigName == Self.rigName(slice: index) { self.failedStart = nil }
    }

    /// Whether the WSJT-X the radio link keys for is being heard. The link
    /// carries no name, so it is taken for the first one, which is the plain
    /// one whenever that is running; the others are to have a CAT port each.
    var keyedInstanceIsHeard: Bool { phase == .linked && instances.first?.isLost == false }

    // MARK: Two slices through one radio link

    nonisolated static let sameSliceNote = "Two WSJT-X are on the same frequency, and one uses this app as its radio, "
        + "which follows the slice picked in the SDR program. Pick that WSJT-X's own slice, or give it a CAT port of its own"
    nonisolated static let twoEnabledNote = "Tx is enabled in more than one WSJT-X, and the radio has one transmitter"
    /// Two decoders this close hear the same stations, which nobody sets up on
    /// purpose. More than Fake It moves a dial, and less than the 4 kHz between
    /// the FT8 and FT4 frequencies on 30, 17 and 12 m, which two slices may well be on.
    nonisolated static let sameDialHz = 2_500

    /// Whether another WSJT-X's dial is where the radio link's radio is. Then
    /// the app's radio has moved to that one's slice, and keying it for the
    /// first WSJT-X would transmit there.
    func anotherIsOn(_ hz: Int) -> Bool {
        instances.dropFirst().contains { other in
            guard !other.isLost, let dial = other.status.flatMap({ Int(exactly: $0.dialFrequencyHz) }) else { return false }
            let (gap, overflow) = dial.subtractingReportingOverflow(hz)
            return !overflow && gap.magnitude < UInt(Self.sameDialHz)
        }
    }

    /// What is wrong with how several WSJT-X share the radio, if anything.
    var sharingNote: String? {
        guard instances.count > 1 else { return nil }
        if radioPath == .throughApp, let dial = status.flatMap({ Int(exactly: $0.dialFrequencyHz) }), anotherIsOn(dial) {
            return Self.sameSliceNote
        }
        return instances.count(where: { !$0.isLost && $0.status?.txEnabled == true }) > 1 ? Self.twoEnabledNote : nil
    }

    // MARK: Datagrams in

    private func receive(_ data: Data, from peer: UDPPeer) {
        guard let message = WSJTXMessage.parse(data) else {
            droppedDatagrams &+= 1
            return
        }
        let id = message.instanceID
        let isNew = wires[id] == nil
        guard !isNew || wires.count < Self.instanceLimit else {
            if ignoredInstances.count < Self.ignoredInstanceLimit {
                let ignoredID = String(id.prefix(64))
                if ignoredInstances.insert(ignoredID).inserted {
                    Self.digitalLog.notice("WSJT-X \(ignoredID, privacy: .public) ignored: \(Self.instanceLimit, privacy: .public) are linked already")
                }
            }
            return
        }
        if isNew {
            wires[id] = Wire(peer: peer, lastHeard: now())
            instances.insert(Instance(id: id), at: id == Self.plainID ? 0 : instances.count)
            settleHeardSlices()
            countPrograms()
        } else {
            wires[id]?.peer = peer
            wires[id]?.lastHeard = now()
        }
        guard let index = instances.firstIndex(where: { $0.id == id }) else { return }
        switch phase {
        case .listening, .lost, .failed: phase = .linked
        case .off, .linked: break
        }
        if instances[index].isLost {
            instances[index].isLost = false
            Self.digitalLog.notice("heartbeat back: WSJT-X \(id, privacy: .public) is being heard again")
        }
        if isNew {
            if case .heartbeat(_, let maxSchema, let version, let revision) = message {
                Self.digitalLog.notice("linked to WSJT-X \(id, privacy: .public), version \(version, privacy: .public) \(revision, privacy: .public), schema \(min(WSJTXMessage.highestSchema, max(2, maxSchema)), privacy: .public)")
            } else {
                Self.digitalLog.notice("linked to WSJT-X \(id, privacy: .public) (first heard from a message other than a heartbeat), schema \(WSJTXMessage.highestSchema, privacy: .public)")
            }
        }
        switch message {
        case .heartbeat(_, let maxSchema, _, _):
            wires[id]?.schema = min(WSJTXMessage.highestSchema, max(2, maxSchema))
        case .status(let s):
            let old = instances[index].status
            let bandOrModeChanged = s.dialFrequencyHz != old?.dialFrequencyHz || s.mode != old?.mode
            if let note = instances[index].loggedNote, DigitalProgress.endsLoggedNote(note, from: old, to: s) {
                instances[index].loggedNote = nil
            }
            instances[index].status = s
            adoptConfiguration(of: s)
            if bandOrModeChanged { refreshVerdicts() } else { refreshNeeded() }
        case .decode(let d):
            let verdicts = Verdicts(self)
            let caller = DecodeList.caller(in: d.message)
            let verdict = caller.map { verdicts.verdict(call: $0.call, grid: $0.grid, source: id) } ?? .unworked
            let band = instances[index].band
            list.add(d, status: verdict.status, need: verdict.need, band: band)
            if let caller, list.entries.contains(where: { $0.call == caller.call && $0.decode == d }) {
                decodeSequence &+= 1
                let key = CallerKey(source: id, call: caller.call)
                lastDecoded[key] = decodeSequence
                noteCQ(d, from: key, band: band)
            }
            syncHighlights(of: id, judged: verdicts.canJudge(id))
            if let me = instances[index].status?.deCall, let heard = DigitalProgress.heard(d, myCall: me) {
                var kept = instances[index].addressedToMe.filter { $0.from != heard.from }
                kept.append(heard)
                instances[index].addressedToMe = Array(kept.suffix(DigitalProgress.heardLimit))
            }
        case .clear:
            list.clear(source: id)
            instances[index].addressedToMe = []
            refreshNeeded()
            syncHighlights(of: id, judged: false)
        case .qsoLogged(let qso):
            log(qso)
        case .close:
            programClosed(id)
        case .other:
            break
        }
    }

    /// One WSJT-X quit. Nothing of it is left to talk to, and it is not ours to close.
    private func programClosed(_ id: String) {
        Self.digitalLog.notice("WSJT-X \(id, privacy: .public) sent Close: it is quitting")
        if instances.first?.id == id { releaseKey(cause: "WSJT-X closed") }
        launchedPrograms.remove(id)
        instances.removeAll { $0.id == id }
        wires[id] = nil   // its highlights with it: the program showing them is gone
        list.clear(source: id)
        if instances.isEmpty { phase = .listening }
        refreshVerdicts()
    }

    /// On the plain WSJT-X's first Status of a session: switch to the configured
    /// configuration once if it differs, remembering the one it was in. One
    /// started with a rig name has settings of its own and is left alone.
    private func adoptConfiguration(of s: WSJTXStatus) {
        guard !switchSentThisSession, s.id == Self.plainID else { return }
        let wanted = (config?.configuration ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty, s.configurationName != wanted else { return }
        switchSentThisSession = true
        if switchedFrom == nil, !s.configurationName.isEmpty { switchedFrom = s.configurationName }
        if send(.switchConfiguration(id: s.id, name: wanted), to: s.id) {
            Self.digitalLog.notice("WSJT-X asked to switch configuration \(s.configurationName, privacy: .public) -> \(wanted, privacy: .public)")
        }
    }

    // MARK: Commands out

    /// Whether the datagram went out: false when that WSJT-X has not been heard.
    @discardableResult
    private func send(_ command: WSJTXCommand, to id: String) -> Bool {
        guard let udp, let wire = wires[id] else { return false }
        udp.send(command.encoded(schema: wire.schema), to: wire.peer)
        return true
    }

    func moveSelection(by delta: Int) {
        list.moveSelection(by: delta)
    }

    func answerSelected() {
        guard let id = list.selectedID else { return }
        answer(id)
    }

    /// WSJT-X `Reply`, to the one that heard the station, echoing the decode's
    /// own fields exactly. Any other WSJT-X is told to stop transmitting
    /// first: the radio has one transmitter, and two sequences running would
    /// take it from each other every period.
    func answer(_ id: UUID) {
        guard let entry = list.entries.first(where: { $0.id == id }), wires[entry.source] != nil else { return }
        for other in instances where other.id != entry.source {
            if send(.haltTx(id: other.id, autoTxOnly: false), to: other.id) {
                Self.digitalLog.notice("HaltTx sent to \(other.id, privacy: .public): answering from \(entry.source, privacy: .public)")
            }
        }
        if instances.first?.id != entry.source { releaseKey(cause: "answering from another WSJT-X") }
        if send(.reply(to: entry.decode, modifiers: 0), to: entry.source) {
            Self.digitalLog.notice("Reply sent to \(entry.call, privacy: .public) from \(entry.source, privacy: .public) (decode time \(entry.decode.timeMs, privacy: .public) ms, SNR \(entry.decode.snr, privacy: .public))")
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

    /// `HaltTx` to every WSJT-X, and unkey if the app holds the key for one.
    func haltTransmit() {
        for instance in instances where send(.haltTx(id: instance.id, autoTxOnly: false), to: instance.id) {
            Self.digitalLog.notice("HaltTx sent to \(instance.id, privacy: .public)")
        }
        releaseKey(cause: "halt")
    }

    /// "FT8" / "FT4" → `Configure`, every other field "no change"; any other
    /// mode is not WSJT-X's business. The first WSJT-X only: the others stay
    /// where they were set to listen.
    func setMode(_ rawMode: String) {
        let mode = rawMode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard mode == "FT8" || mode == "FT4", let status, let first = instances.first else { return }
        if send(.configureMode(id: first.id, mode: mode, keeping: status), to: first.id) {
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
        /// Each WSJT-X's own band and mode, by its id.
        let places: [String: (band: Band, rawMode: String)]
        let multiplierKeys: Set<ScoreEngine.MultKey>
        let states: DigitalContact.StateChase?
        let now: Date

        @MainActor init(_ link: DigitalLink) {
            sink = link.sink
            contest = link.sink?.contest()
            // WSJT-X's own dial, never the app's radio: the two arrangements
            // can then never disagree about a band.
            places = link.instances.reduce(into: [:]) { places, instance in
                if let band = instance.band { places[instance.id] = (band, instance.status?.mode ?? "") }
            }
            now = link.now()
            multiplierKeys = contest == nil ? [] : (link.sink?.multiplierKeys() ?? [])
            if let contest, let log = link.sink?.document?.log {
                states = DigitalContact.StateChase(log: log, contest: contest)
            } else {
                states = nil
            }
        }

        /// A log, its rules and that WSJT-X's band are all known, so a status
        /// is a verdict and not the list's default.
        func canJudge(_ source: String) -> Bool {
            sink?.document != nil && contest != nil && places[source] != nil
        }

        @MainActor func verdict(call: String, grid: String?, source: String) -> DigitalContact.Verdict {
            guard let sink, let document = sink.document, let contest, let place = places[source] else { return .unworked }
            return DigitalContact.verdict(call: call, grid: grid, theirPark: sink.recentPark(call, now, now),
                                          band: place.band, rawMode: place.rawMode,
                                          log: document.log, contest: contest,
                                          multiplierKeys: multiplierKeys, states: states, now: now,
                                          worked: sink.worked)
        }
    }

    /// The whole list re-coloured and the notice re-worded: on a new log, a
    /// log change, and a band or mode change in WSJT-X.
    private func refreshVerdicts() {
        let verdicts = Verdicts(self)
        list.rejudge { verdicts.verdict(call: $0.call, grid: $0.grid, source: $0.source) }
        refreshNeeded()
        for instance in instances { syncHighlights(of: instance.id, judged: verdicts.canJudge(instance.id)) }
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
    private func noteCQ(_ d: WSJTXDecode, from key: CallerKey, band: Band?) {
        guard d.isNew, !d.offAir, !d.lowConfidence, let band else { return }
        let time = now()
        if let known = heardCQ[key], known.band == band, isFresh(known, at: time) {
            heardCQ[key]?.last = time
        } else {
            heardCQ[key] = CQHeard(first: time, last: time, band: band)
            rung.remove(key)
        }
        refreshNeeded()
        // Once as a station starts calling, not at every CQ it sends.
        guard needed.contains(where: { $0.call == key.call && $0.source == key.source }),
              rung.insert(key).inserted else { return }
        Self.digitalLog.notice("needed station calling CQ: \(key.call, privacy: .public) on \(band.rawValue, privacy: .public)")
        ring()
    }

    private func isFresh(_ heard: CQHeard, at time: Date) -> Bool {
        time.timeIntervalSince(heard.last) <= Self.callerFreshness
    }

    /// Who is put forward: needed by the log, calling CQ lately on the band
    /// the WSJT-X that heard it is on, and not a station being called already
    /// — by any WSJT-X, on any band.
    private func refreshNeeded() {
        let time = now()
        let listed = Set(list.entries.map { CallerKey(source: $0.source, call: $0.call) })
        heardCQ = heardCQ.filter { listed.contains($0.key) && isFresh($0.value, at: time) }
        rung.formIntersection(heardCQ.keys)

        let heard = instances.filter { !$0.isLost }
        let bands = Dictionary(heard.map { ($0.id, $0.band) }, uniquingKeysWith: { first, _ in first })
        let calling = Set(heard.compactMap(\.status).filter(\.txEnabled)
            .map { $0.dxCall.trimmingCharacters(in: .whitespaces).uppercased() })
        let waiting = phase != .linked ? [] : list.entries
            .compactMap { entry in
                heardCQ[CallerKey(source: entry.source, call: entry.call)].map { (entry: entry, heard: $0) }
            }
            .filter { bands[$0.entry.source] == $0.heard.band && $0.entry.status == .neededMultiplier
                && !calling.contains($0.entry.call) }
            .sorted { ($0.heard.first, $0.entry.call) < ($1.heard.first, $1.entry.call) }
            .map { NeededCaller(source: $0.entry.source, band: $0.heard.band, entryID: $0.entry.id, call: $0.entry.call, need: $0.entry.need,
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
    /// Each WSJT-X is told only of the callers it decoded itself.
    private func syncHighlights(of id: String, judged: Bool) {
        guard var wire = wires[id] else { return }
        let listed = Set(list.entries.map { CallerKey(source: $0.source, call: $0.call) })
        lastDecoded = lastDecoded.filter { listed.contains($0.key) }
        let entries = list.entries.filter { $0.source == id }
        func isNewer(_ a: String, than b: String) -> Bool { self.isNewer(a, than: b, in: id) }
        var wanted: [String: SpotStatus] = [:]
        if judged {
            for entry in entries.sorted(by: { isNewer($0.call, than: $1.call) }).prefix(max(0, highlightLimit)) {
                wanted[entry.call] = entry.status
            }
        }
        if judged, entries.count > highlightLimit {
            if !wire.highlightLimitLogged {
                wire.highlightLimitLogged = true
                Self.digitalLog.notice("highlight limit of \(self.highlightLimit, privacy: .public) reached: \(entries.count, privacy: .public) callers listed, the oldest are not coloured in WSJT-X")
            }
        } else {
            wire.highlightLimitLogged = false
        }
        for call in wire.highlighted.keys.sorted(by: { isNewer($1, than: $0) }) where wanted[call] == nil {
            wire.highlighted[call] = nil
            send(.highlight(id: id, call: call, background: nil, foreground: nil, lastOnly: false), to: id)
        }
        for (call, status) in wanted.sorted(by: { isNewer($1.key, than: $0.key) }) where wire.highlighted[call] != status {
            wire.highlighted[call] = status
            let colours = status.highlight
            send(.highlight(id: id, call: call, background: colours.background, foreground: colours.foreground,
                            lastOnly: false), to: id)
            wire.highlightsSent = true
        }
        wires[id] = wire
    }

    /// Decoded more recently; ties (never decoded) by call, so the order is fixed.
    private func isNewer(_ a: String, than b: String, in source: String) -> Bool {
        let x = lastDecoded[CallerKey(source: source, call: a)] ?? 0
        let y = lastDecoded[CallerKey(source: source, call: b)] ?? 0
        return x != y ? x > y : a > b
    }

    /// Every held highlight cleared, then `CLEARALL!` for anything this app
    /// lost track of — the header says it empties WSJT-X's list but leaves
    /// the screen, which is why each call is cleared first. Bounded by the
    /// limit. Sent only while the session can still reach WSJT-X.
    private func clearHighlights() {
        for id in instances.map(\.id) {
            guard let wire = wires[id] else { continue }
            for call in wire.highlighted.keys.sorted(by: { isNewer($1, than: $0, in: id) }) {
                send(.highlight(id: id, call: call, background: nil, foreground: nil, lastOnly: false), to: id)
            }
            if wire.highlightsSent {
                send(.highlight(id: id, call: WSJTXCommand.clearAllCallsign, background: nil, foreground: nil,
                                lastOnly: false), to: id)
            }
            wires[id]?.highlighted = [:]
            wires[id]?.highlightsSent = false
        }
        lastDecoded = [:]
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
        guard let sink, let document = sink.document else { return keepUnlogged(call, Self.noLogReason, from: qso.id) }
        guard let contest = sink.contest() else { return keepUnlogged(call, Self.noContestReason, from: qso.id) }
        let park = sink.recentPark(key.call, qso.timeOn, qso.timeOff)
        switch DigitalContact.rows(for: qso, log: document.log, contest: contest, theirPark: park) {
        case .success(let rows):
            document.append(qsos: rows, undoManager: sink.undoManager())
            let band = DigitalContact.band(forHz: qso.txFrequencyHz)?.rawValue ?? "unknown band"
            let logName = sink.contestName()
            Self.digitalLog.notice("\(call, privacy: .public) appended: \(rows.count, privacy: .public) row(s) to \(logName, privacy: .public), \(band, privacy: .public), park \(park ?? "none", privacy: .public)")
            sink.keep()
            Self.digitalLog.notice("\(call, privacy: .public) kept: the window was asked to save the log")
            noteLogged(call, inLog: true, park: park, from: qso.id)
        case .failure(let refusal):
            keepUnlogged(call, refusal.reason, from: qso.id)
        }
    }

    /// The contact line says so until WSJT-X moves on; what that station sent
    /// during the contact is behind it.
    private func noteLogged(_ call: String, inLog: Bool, park: String? = nil, from source: String) {
        guard let index = instances.firstIndex(where: { $0.id == source }) else { return }
        instances[index].loggedNote = DigitalProgress.Logged(call: call, inLog: inLog, park: park)
        instances[index].addressedToMe.removeAll { $0.from == call }
    }

    private func keepUnlogged(_ call: String, _ reason: String, from source: String) {
        noteLogged(call, inLog: false, from: source)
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
    /// The preferences as the link takes them, in one place so the
    /// setup popover and the panel cannot drift over which key drives what.
    var digitalLink: DigitalLink.Config {
        DigitalLink.Config(udpPort: digitalLinkUDPPort, radioPort: digitalLinkRadioPort,
                           configuration: digitalLinkConfiguration, slices: digitalLinkSlices)
    }
}
