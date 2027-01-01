import Foundation
import Observation
import os

/// Keeps one open log in step with the same log on the team's other Macs
/// (design 2026-12-24). One for the app: a Mac shares one log at a time.
///
/// Every station holds the whole log and no one is in charge. A change made
/// here goes to everyone connected; on connecting, and whenever two stations'
/// fingerprints differ for two heartbeats running, they compare stamps and
/// each sends what the other lacks. So a message that goes astray, or a Mac
/// that was off the network for an hour, repairs itself, and logging never
/// waits for the network.
///
/// The rules are in `Sources/Core/Team`; the sockets are behind
/// `TeamTransport`. This type is the traffic between them and the document.
@MainActor
@Observable
final class TeamLink {
    static let shared = TeamLink()

    /// This station, as Preferences has it.
    struct Identity: Equatable {
        var stationID: String
        var stationName: String
        var teamCode: String
        var transmitter: Int
        var otherAddress: String
        /// Keep the log in step with N1MM Logger+ stations too.
        var reachesN1MM = false
    }

    /// What this station's radio is doing, for the others' lists.
    struct Activity: Equatable {
        var band = ""
        var mode = ""
        var frequencyKHz: Int?
        var isRunning = false
    }

    /// The window a shared log is open in.
    struct Host {
        /// Save what arrived.
        let keep: @MainActor () -> Void
        /// The log changed under the entry row: look at its call again.
        let changed: @MainActor () -> Void
        let activity: @MainActor () -> Activity
        /// What a contact is worth, which N1MM stations are told.
        var scoring: @MainActor (QSO) -> N1MMContactBroadcast.RowScoring = { _ in .none }
        /// Where this log's file is synced (`TeamFile.syncedPath`), if it is.
        var syncedPath: @MainActor () -> String? = { nil }
        /// The station named has the same file open: go on in a file of this
        /// Mac's own.
        var takeOwnFile: @MainActor (String) -> Void = { _ in }
    }

    /// Another station, as the pane lists it.
    struct Peer: Identifiable, Equatable {
        let id: String
        var name: String
        var status: TeamStatus?
        /// Why its log and this one are not being kept in step.
        var problem: String?
        /// What it sends that this Mac does not, though the logs are one.
        var difference: String?
        var isInStep: Bool
        /// Its clock less this Mac's, in seconds.
        var clockOffset: TimeInterval?
        /// When it was last heard, for a station that dropped out without
        /// saying goodbye. Nil while it is connected.
        var lostAt: Date?
        /// Its Contest Setup, offered to a log with no contacts.
        var setup: TeamSetup?
        /// An N1MM Logger+ station: its count is of its own contacts here, for
        /// it does not say how many it holds in all.
        var isN1MM = false
        var isClockOff: Bool { clockOffset.map { abs($0) > TeamLink.clockTolerance } ?? false }
    }

    /// N1MM's own figure for how closely a network's clocks should agree.
    nonisolated static let clockTolerance: TimeInterval = 2
    static let heartbeat: TimeInterval = 5
    /// Four heartbeats missed.
    static let silenceLimit: TimeInterval = 20
    /// How long before an address a teammate gave is tried again.
    static let introductionInterval: TimeInterval = 30
    /// How long a log just shared waits before it is saved as such: time to
    /// meet a teammate with the same file open, and leave the file to them.
    static let firstKeep: Duration = .seconds(5)
    /// Contacts per message when catching up.
    static let batch = 200

    private struct Connection {
        let isDialed: Bool
        /// Where this Mac reached it, when it was not discovered.
        let address: String?
        let order: Int
        var framer = TeamFramer()
        var hello: TeamHello?
        var refusal: String?
        var difference: String?
        var isJoined = false
        var status: TeamStatus?
        var clockOffset: TimeInterval?
        var isInStep = false
        var mismatches = 0
        var lastHeard: Date
        var unreadable = false
    }

    private static let log = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "team")

    private(set) var isSharing = false
    private(set) var peers: [Peer] = []
    /// The network's own trouble — permission, no route — for the pane.
    private(set) var trouble: String?
    /// Stations with another team code, by name, and when last seen.
    private(set) var otherCodes: [String: Date] = [:]
    /// Typed addresses where nothing answers, and when last tried.
    private(set) var unanswered: [String: Date] = [:]
    /// Which station answered at an address, whichever connection to it was
    /// kept in the end.
    private(set) var stationAt: [String: String] = [:]
    /// Where this Mac listens, once it does.
    private(set) var port: UInt16?
    /// The N1MM Logger+ stations on the network, when they are wanted.
    let n1mm: N1MMLink
    /// Everyone this log is kept with, Macs first.
    var stations: [Peer] { peers + n1mm.stations.map(Peer.init) }

    @ObservationIgnored private weak var document: LogDocument?
    @ObservationIgnored private var host: Host?
    @ObservationIgnored private var transport: (any TeamTransport)?
    @ObservationIgnored private var started: TeamTransportConfiguration?
    @ObservationIgnored private var connections: [TeamConnectionID: Connection] = [:]
    @ObservationIgnored private var nextOrder = 0
    /// Stations that were here and dropped out. A dead laptop battery must
    /// show as a missing station, not as one fewer line.
    @ObservationIgnored private var lost: [String: Peer] = [:]
    /// Addresses heard from teammates, and when last dialed.
    @ObservationIgnored private var introduced: [String: Date] = [:]
    @ObservationIgnored private var heartbeatTask: Task<Void, Never>?
    @ObservationIgnored private var keepTask: Task<Void, Never>?
    @ObservationIgnored private var statusTask: Task<Void, Never>?
    /// When this Mac began sharing the log, and the file it was last asked to
    /// leave to a teammate.
    @ObservationIgnored private var since: Int64 = 0
    @ObservationIgnored private var leftFile: String?
    @ObservationIgnored private var heldSerial: Int?
    @ObservationIgnored private var isSerialInUse = false

    @ObservationIgnored private let makeTransport: () -> any TeamTransport
    @ObservationIgnored private let identity: () -> Identity
    @ObservationIgnored private let localAddresses: () -> [String]
    @ObservationIgnored private let now: () -> Date
    /// Off in tests, which call `beat()` themselves.
    @ObservationIgnored private let beatsByItself: Bool

    /// `identity` is read when it is needed, never here: building the link
    /// touches no settings.
    init(makeTransport: @escaping () -> any TeamTransport = { BonjourTeamTransport() },
         identity: @escaping () -> Identity = { AppSettings.shared.teamIdentity },
         localAddresses: @escaping () -> [String] = LocalAddresses.current,
         now: @escaping () -> Date = Date.init,
         beatsByItself: Bool = true, n1mm: N1MMLink? = nil) {
        self.makeTransport = makeTransport
        self.identity = identity
        self.localAddresses = localAddresses
        self.now = now
        self.beatsByItself = beatsByItself
        self.n1mm = n1mm ?? N1MMLink()
    }

    // MARK: Sharing

    func isSharing(_ document: LogDocument) -> Bool { isSharing && self.document === document }

    /// Another open log has the link.
    func isTaken(from document: LogDocument) -> Bool {
        isSharing && self.document != nil && self.document !== document
    }

    /// Share `document`. Returns why it cannot be, or nil once it is.
    /// `takingOver`: the operator asked for this one, so another that is
    /// shared stops. A log rejoining by itself does not push one out.
    @discardableResult
    func share(_ document: LogDocument, host: Host, takingOver: Bool = false) -> String? {
        if isTaken(from: document), !takingOver { return "Another open log is on the network." }
        let me = identity()
        guard TeamCode.isUsable(me.teamCode) else { return "Type the network code first, or make a new one." }
        // An empty log may join first and take a teammate's Setup.
        if document.log.station.callsign.trimmingCharacters(in: .whitespaces).isEmpty, !document.log.qsos.isEmpty {
            return "This log has no callsign yet. Set it in Contest Setup."
        }
        if isSharing {
            // N1MM stations stay connected: the link moves on with the log.
            isMoving = true
            if let other = self.document, other !== document { unshare(other) } else { stop() }
            isMoving = false
        }
        var ledger = document.teamLedger ?? TeamLedger()
        let wasShared = ledger.isShared
        ledger.isShared = true
        ledger.identify(rows: document.log.qsos)
        ledger.reconcile(rows: document.log.qsos, now: now(), station: me.stationID)
        document.teamLedger = ledger
        document.teamAttribution = { [weak self] row in self?.attributed(row) ?? row }
        self.document = document
        self.host = host
        isSharing = true
        since = TeamStamp.milliseconds(now())
        leftFile = nil
        heldSerial = nil
        startTransport()
        syncN1MM()
        if beatsByItself {
            heartbeatTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(Self.heartbeat))
                    guard !Task.isCancelled else { return }
                    self?.beat()
                }
            }
        }
        if !wasShared { keepSoon(after: Self.firstKeep) }
        Self.log.notice("sharing \(document.log.partyID, privacy: .public), \(document.log.qsos.count) contacts")
        return nil
    }

    /// The operator turned sharing off for this log.
    func unshare(_ document: LogDocument) {
        document.teamLedger?.isShared = false
        let keep = isSharing(document) ? host?.keep : nil
        if keep != nil {
            // The save below is the one still waiting, too.
            keepTask?.cancel()
            keepTask = nil
        }
        detach(document)
        keep?()
    }

    /// The window is closing. The log stays marked shared, and rejoins when
    /// it is next opened.
    func detach(_ document: LogDocument) {
        guard isSharing(document) else { return }
        stop()
    }

    private func stop() {
        // What arrived in the last second is in the log but not on disk yet.
        if keepTask != nil {
            keepTask?.cancel()
            keepTask = nil
            host?.keep()
        }
        for id in connections.keys { send(.goodbye, to: id) }
        if !isMoving { n1mm.stop() }
        n1mmSetup = []
        document?.teamAttribution = nil
        transport?.stop()
        transport?.onEvent = nil
        transport = nil
        started = nil
        connections = [:]
        lost = [:]
        heartbeatTask?.cancel()
        heartbeatTask = nil
        statusTask?.cancel()
        statusTask = nil
        self.document = nil
        host = nil
        isSharing = false
        heldSerial = nil
        isSerialInUse = false
        trouble = nil
        otherCodes = [:]
        unanswered = [:]
        introduced = [:]
        stationAt = [:]
        port = nil
        refreshPeers()
        Self.log.notice("sharing stopped")
    }

    /// The code, name or address was edited, or Contest Setup changed the
    /// contest or the callsign: say who we are again, and look again at who
    /// may join.
    func identityChanged() {
        guard isSharing else { return }
        syncN1MM()
        if started != configuration() {
            startTransport()
            return
        }
        for id in Array(connections.keys) {
            sendHello(to: id)
            review(id)
        }
        refreshPeers()
    }

    /// Somebody signed on or off here: the others see it now, not at the next
    /// heartbeat.
    func operatorChanged(in document: LogDocument) {
        if isSharing(document) { sendStatusSoon() }
    }

    private func configuration() -> TeamTransportConfiguration {
        let me = identity()
        return TeamTransportConfiguration(
            stationID: me.stationID, stationName: me.stationName,
            teamCode: TeamCode.normalized(me.teamCode),
            otherAddress: me.otherAddress.trimmingCharacters(in: .whitespaces))
    }

    private func startTransport() {
        transport?.onEvent = nil
        transport?.stop()
        transport = nil
        started = nil
        connections = [:]
        lost = [:]
        otherCodes = [:]
        unanswered = [:]
        introduced = [:]
        stationAt = [:]
        port = nil
        trouble = nil
        refreshPeers()
        let configuration = configuration()
        guard TeamCode.isUsable(configuration.teamCode) else {
            trouble = "The network code is too short."
            return
        }
        let transport = makeTransport()
        let handle: @MainActor (TeamTransportEvent) -> Void = { [weak self, weak transport] event in
            // An event still on its way from a transport since replaced.
            guard let self, let transport, self.transport === transport else { return }
            self.handle(event)
        }
        transport.onEvent = { event in
            // The main queue, not a Task: pieces of a stream must stay in order.
            if Thread.isMainThread {
                MainActor.assumeIsolated { handle(event) }
            } else {
                DispatchQueue.main.async { MainActor.assumeIsolated { handle(event) } }
            }
        }
        self.transport = transport
        started = configuration
        transport.start(configuration)
    }

    private func attributed(_ row: QSO) -> QSO {
        guard row.loggedBy == nil else { return row }
        let me = identity()
        var row = row
        row.loggedBy = me.stationName
        row.transmitter = me.transmitter == 0 ? nil : me.transmitter
        // Whole seconds, which is what the file and the wire carry: every
        // copy of the log must put its contacts in the same order.
        row.timestampUTC = Date(timeIntervalSince1970: row.timestampUTC.timeIntervalSince1970.rounded(.down))
        return row
    }

    // MARK: N1MM stations

    @ObservationIgnored private var n1mmSetup: [String] = []
    /// Another log takes this one's place on the network.
    @ObservationIgnored private var isMoving = false

    /// Start, stop or restart the link to N1MM stations, as the settings and
    /// this log's Contest Setup now have it.
    private func syncN1MM() {
        let me = identity()
        guard me.reachesN1MM, let document, let host else {
            n1mmSetup = []
            return n1mm.stop()
        }
        let setup = [me.stationName, document.log.partyID, document.log.station.callsign]
        guard !n1mm.isOn || setup != n1mmSetup else { return }
        n1mmSetup = setup
        n1mm.start(N1MMLink.Host(
            log: { [weak document] in document?.log ?? ContestLog(partyID: "") },
            stationID: me.stationID, stationName: { [weak self] in self?.identity().stationName ?? "" },
            teammates: { [weak self] in self?.peers.map(\.name) ?? [] },
            operatorCall: { [weak document] in document?.operatorOnDuty ?? "" },
            activity: host.activity, scoring: host.scoring,
            take: { [weak self] in self?.takeFromN1MM($0) }))
        // One that may have been sent stays; any other is chosen afresh.
        if isSerialInUse, let heldSerial { n1mm.hold(heldSerial) } else { heldSerial = nil }
    }

    /// A change an N1MM station made: into the log, and on to the other Macs,
    /// which may not have heard it. One that did reaches the same contact
    /// under the same id, so the two agree.
    private func takeFromN1MM(_ change: QSOChange) {
        guard let document, document.teamLedger != nil else { return }
        let merge = switch change {
        case .added(let rows): TeamMerge(added: rows)
        case .replaced(let pairs): TeamMerge(updated: pairs.map(\.new))
        case .removed(let rows): TeamMerge(removed: Set(rows.map(\.id)))
        }
        document.apply(merge)
        let operations = document.teamLedger?.record(change, now: now(), station: identity().stationID) ?? []
        for id in joined { send(operations, to: id) }
        host?.changed()
        keepSoon()
        sendStatusSoon()
    }

    // MARK: Changes made here

    /// Every row change of every open log, from `LogDocument.qsoObserver`.
    /// A log that has been shared keeps its stamps up to date even while it
    /// is not, so what is done meanwhile is not lost when it is again.
    func note(_ change: QSOChange, in document: LogDocument) {
        guard document.teamLedger != nil else { return }
        let operations = document.teamLedger?.record(change, now: now(), station: identity().stationID) ?? []
        guard isSharing(document) else { return }
        if case .added(let rows) = change, let heldSerial, rows.contains(where: { $0.serialSent == heldSerial }) {
            self.heldSerial = nil
        }
        for id in joined { send(operations, to: id) }
        n1mm.note(change, isLocal: true)
        sendStatusSoon()
    }

    /// The N1MM station that alone can delete this contact, if one keeps it.
    func keeperElsewhere(of row: QSO, in document: LogDocument) -> String? {
        isSharing(document) ? n1mm.keeperElsewhere(of: row) : nil
    }

    private var joined: [TeamConnectionID] { connections.filter(\.value.isJoined).map(\.key) }

    // MARK: Serial numbers

    /// The number for this station's next contact, or nil when `document` is
    /// not shared. Read by the entry row as it draws, so it follows the
    /// others' numbers as they arrive.
    func serial(logNext: Int, isInUse: Bool, in document: LogDocument) -> Int? {
        guard isSharing(document) else { return nil }
        let others = peers.compactMap { peer -> TeamSerials.Held? in
            guard peer.problem == nil, let number = peer.status?.heldSerial else { return nil }
            // A station that dropped out in mid-contact may have sent its
            // number; one that was idle had not.
            if peer.lostAt != nil, peer.status?.isSerialInUse != true { return nil }
            return .init(number: number, station: peer.id, isInUse: peer.status?.isSerialInUse ?? false)
        } + n1mm.heldSerials
        let number = TeamSerials.number(logNext: logNext, held: heldSerial, isInUse: isInUse,
                                        station: identity().stationID, others: others)
        if number != heldSerial || isInUse != isSerialInUse {
            heldSerial = number
            isSerialInUse = isInUse
            n1mm.hold(number)
            sendStatusSoon()
        }
        return number
    }

    // MARK: From the network

    private func handle(_ event: TeamTransportEvent) {
        switch event {
        case .opened(let id, let isDialed, let address):
            connections[id] = Connection(isDialed: isDialed, address: address, order: nextOrder, lastHeard: now())
            if let address { unanswered[address] = nil }
            nextOrder += 1
            sendHello(to: id)
        case .received(let id, let data):
            receive(data, from: id)
        case .closed(let id):
            if let name = connections[id]?.hello?.stationName { Self.log.notice("lost \(name, privacy: .public)") }
            remember(id)
            connections[id] = nil
        case .codeRefused(let name):
            otherCodes[name ?? ""] = now()
            if let name { unanswered[name] = nil }
        case .unanswered(let address):
            unanswered[address] = now()
        case .listening(let port):
            self.port = port
        case .trouble(let text):
            trouble = text
        }
        refreshPeers()
    }

    private func receive(_ data: Data, from id: TeamConnectionID) {
        guard connections[id] != nil else { return }
        let bodies: [Data]
        do {
            bodies = try connections[id]!.framer.receive(data)
        } catch {
            Self.log.error("dropping a station that is not speaking this protocol")
            drop(id, isDuplicate: false)
            return
        }
        for body in bodies {
            // An earlier message in this batch may have ended the connection.
            guard connections[id] != nil else { return }
            connections[id]!.lastHeard = now()
            do {
                handle(try TeamMessage.decoded(body), from: id)
            } catch {
                // A message a newer build added is skipped. One that carries
                // contacts must not be skipped in silence, and the pane says
                // so: the logs will stay apart.
                Self.log.error("unreadable message: \(String(describing: error), privacy: .public)")
                connections[id]?.unreadable = true
            }
        }
    }

    private func handle(_ message: TeamMessage, from id: TeamConnectionID) {
        switch message {
        case .hello(let hello):
            if let address = connections[id]?.address, stationAt[address] != hello.stationID {
                stationAt[address] = hello.stationID
            }
            guard hello.stationID != identity().stationID else {
                drop(id, isDuplicate: true)
                return
            }
            connections[id]?.hello = hello
            guard !resolveDuplicate(id, hello) else { return }
            review(id)
        case .status(let status):
            take(status, from: id)
        case .digest(let digest):
            guard connections[id]?.isJoined == true, let document, let ledger = document.teamLedger else { return }
            send(ledger.operations(missingFrom: digest, rows: document.log.qsos), to: id)
        case .operations(let operations):
            guard connections[id]?.isJoined == true else { return }
            merge(operations)
        case .goodbye:
            drop(id, isDuplicate: false, isExpected: true)
        }
    }

    /// Two connections to one station: keep the one the lower id dialed. Of
    /// two dialed by the same station, that station drops the newer; the other
    /// end waits to be told. Returns whether `id` is the one that went.
    private func resolveDuplicate(_ id: TeamConnectionID, _ hello: TeamHello) -> Bool {
        let mine = identity().stationID
        func isPreferred(_ c: Connection) -> Bool { c.isDialed == (mine < hello.stationID) }
        guard let this = connections[id],
              let other = connections.first(where: { $0.key != id && $0.value.hello?.stationID == hello.stationID })
        else { return false }
        if isPreferred(this) != isPreferred(other.value) {
            let loser = isPreferred(this) ? other.key : id
            drop(loser, isDuplicate: true)
            return loser == id
        }
        guard this.isDialed else { return false }
        let loser = this.order > other.value.order ? id : other.key
        drop(loser, isDuplicate: true)
        return loser == id
    }

    /// Decide whether a station's log and this one may be one, and start
    /// catching up if they now may.
    private func review(_ id: TeamConnectionID) {
        guard let hello = connections[id]?.hello, let mine = myHello() else { return }
        let refusal = TeamCompatibility.refusal(mine: mine, theirs: hello)
        connections[id]?.refusal = refusal
        connections[id]?.difference = if refusal == nil, let mine = mine.setup, let theirs = hello.setup {
            TeamSetup.difference(mine: mine, theirs: theirs,
                                 isEvent: ContestCatalog.contest(id: mine.contestID)?.eventStation == true)
        } else { nil }
        let wasJoined = connections[id]?.isJoined ?? false
        connections[id]?.isJoined = refusal == nil
        if refusal != nil {
            connections[id]?.isInStep = false
        } else if !wasJoined {
            Self.log.notice("joined \(hello.stationName, privacy: .public)")
            sendDigest(to: id)
            sendStatus(to: id)
        }
        if refusal == nil, TeamFile.yields(mine: mine, to: hello), leftFile != mine.file?.id {
            leftFile = mine.file?.id
            Self.log.notice("the same file is open on \(hello.stationName, privacy: .public)")
            host?.takeOwnFile(hello.stationName)
        }
    }

    private func take(_ status: TeamStatus, from id: TeamConnectionID) {
        guard var connection = connections[id] else { return }
        connection.status = status
        connection.clockOffset = Double(status.clock) / 1000 - now().timeIntervalSince1970
        var isApart = false
        if connection.isJoined, let mine = document?.teamLedger?.fingerprint {
            connection.isInStep = status.fingerprint == mine
            if connection.isInStep {
                connection.mismatches = 0
                connection.unreadable = false
            } else {
                // Once is a change still on its way. Twice is something lost.
                connection.mismatches += 1
                if connection.mismatches >= 2 {
                    connection.mismatches = 0
                    isApart = true
                }
            }
        }
        connections[id] = connection
        if isApart { sendDigest(to: id) }
        if connection.isJoined { introduce(status.known ?? [:]) }
    }

    // MARK: Stations that cannot discover each other

    /// This Mac's addresses, as another station would dial them.
    var ownAddresses: [String] {
        guard let port else { return [] }
        return localAddresses().map { TeamAddress(host: $0, port: port).text }
    }

    /// What came of an address typed by hand, for its row in the pane.
    enum Reach: Equatable {
        case trying, silent, thisMac
        case station(String)
    }

    func reach(_ address: String) -> Reach {
        guard let id = stationAt[address] else { return unanswered[address] == nil ? .trying : .silent }
        if id == identity().stationID { return .thisMac }
        guard let peer = peers.first(where: { $0.id == id }), peer.lostAt == nil else {
            return unanswered[address] == nil ? .trying : .silent
        }
        return .station(peer.name)
    }

    /// The team code with an address of this Mac, to paste on another.
    var invitation: String { TeamInvitation.text(code: identity().teamCode, address: ownAddresses.first) }

    /// The stations joined here and every way known to reach each.
    private func known(besides stationID: String?) -> [String: [String]]? {
        var known: [String: [String]] = [:]
        for connection in connections.values where connection.isJoined {
            guard let hello = connection.hello, hello.stationID != stationID else { continue }
            let addresses = [connection.address].compactMap(\.self) + (hello.addresses ?? [])
            for address in addresses where known[hello.stationID]?.contains(address) != true {
                known[hello.stationID, default: []].append(address)
            }
        }
        return known.isEmpty ? nil : known
    }

    /// A teammate is joined to stations this Mac is not: try them. Both ends
    /// do, since only one of them may be able to reach the other; a second
    /// connection is dropped like any other (`resolveDuplicate`).
    private func introduce(_ known: [String: [String]]) {
        let met = Set(connections.values.compactMap(\.hello?.stationID) + [identity().stationID])
        let own = Set(ownAddresses)
        for (id, addresses) in known where !met.contains(id) {
            for address in addresses where !own.contains(address) {
                if let last = introduced[address], now().timeIntervalSince(last) < Self.introductionInterval { continue }
                introduced[address] = now()
                transport?.dial(address)
            }
        }
    }

    private func merge(_ operations: [TeamOperation]) {
        guard let document, var ledger = document.teamLedger else { return }
        let merge = ledger.merge(operations)
        document.teamLedger = ledger
        guard !merge.isEmpty else { return }
        let before = Dictionary(document.log.qsos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        document.apply(merge)
        n1mm.note(.added(merge.added), isLocal: false)
        n1mm.note(.replaced(merge.updated.compactMap { new in before[new.id].map { .init(old: $0, new: new) } }), isLocal: false)
        n1mm.note(.removed(merge.removed.compactMap { before[$0] }), isLocal: false)
        host?.changed()
        keepSoon()
    }

    /// One save for a burst: catching up arrives in many messages.
    private func keepSoon(after delay: Duration = .seconds(1)) {
        guard keepTask == nil else { return }
        keepTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.keepTask = nil
            self.host?.keep()
        }
    }

    // MARK: To the network

    private func myHello() -> TeamHello? {
        guard let document else { return nil }
        let me = identity(), log = document.log
        let times = log.qsos.map(\.timestampUTC)
        return TeamHello(
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?",
            stationID: me.stationID, stationName: me.stationName,
            contestID: log.partyID,
            contestName: ContestCatalog.contest(id: log.partyID)?.name ?? log.partyID.uppercased(),
            callsign: log.station.callsign,
            firstContact: times.min(), lastContact: times.max(),
            setup: log.station.callsign.isEmpty ? nil : TeamSetup(log),
            addresses: ownAddresses,
            file: TeamFile(logID: document.teamLedger?.logID, path: host?.syncedPath(), since: since))
    }

    private func sendHello(to id: TeamConnectionID) {
        guard let hello = myHello() else { return }
        send(.hello(hello), to: id)
    }

    private func sendDigest(to id: TeamConnectionID) {
        guard let ledger = document?.teamLedger else { return }
        send(.digest(ledger.digest), to: id)
    }

    private func send(_ operations: [TeamOperation], to id: TeamConnectionID) {
        for start in stride(from: 0, to: operations.count, by: Self.batch) {
            send(.operations(Array(operations[start..<min(start + Self.batch, operations.count)])), to: id)
        }
    }

    private func sendStatus(to id: TeamConnectionID) {
        guard let document, let ledger = document.teamLedger else { return }
        let me = identity(), activity = host?.activity() ?? Activity()
        send(.status(TeamStatus(
            stationName: me.stationName,
            operatorCall: document.operatorOnDuty ?? "",
            band: activity.band, mode: activity.mode, frequencyKHz: activity.frequencyKHz,
            isRunning: activity.isRunning, contactCount: document.log.qsos.count,
            fingerprint: ledger.fingerprint, heldSerial: heldSerial, isSerialInUse: isSerialInUse,
            clock: TeamStamp.milliseconds(now()),
            known: known(besides: connections[id]?.hello?.stationID))), to: id)
    }

    /// Now, but once for however many reasons arise in this turn of the main
    /// loop — and never from inside a view's body.
    private func sendStatusSoon() {
        guard statusTask == nil else { return }
        statusTask = Task { [weak self] in
            guard !Task.isCancelled, let self else { return }
            self.statusTask = nil
            self.connections.keys.forEach(self.sendStatus(to:))
        }
    }

    private func send(_ message: TeamMessage, to id: TeamConnectionID) {
        do {
            transport?.send(TeamFramer.frame(try message.encoded()), to: id)
        } catch {
            Self.log.error("could not encode a message: \(String(describing: error), privacy: .public)")
        }
    }

    /// A joined station whose last connection just went is missing, unless it
    /// said goodbye.
    private func remember(_ id: TeamConnectionID) {
        guard let connection = connections[id], connection.isJoined, let hello = connection.hello,
              var peer = peers.first(where: { $0.id == hello.stationID }) else { return }
        peer.lostAt = connection.lastHeard
        peer.isInStep = false
        lost[hello.stationID] = peer
    }

    /// The operator knows a missing station is not coming back.
    func forget(_ peer: Peer) {
        if peer.isN1MM { return n1mm.forget(peer.name) }
        lost[peer.id] = nil
        refreshPeers()
    }

    private func drop(_ id: TeamConnectionID, isDuplicate: Bool, isExpected: Bool = false) {
        if !isDuplicate, !isExpected { remember(id) }
        connections[id] = nil
        transport?.close(id, isDuplicate: isDuplicate)
    }

    /// Every few seconds: say we are here, and let go of anyone who is not.
    func beat() {
        guard isSharing else { return }
        let silent = connections.filter { now().timeIntervalSince($0.value.lastHeard) > Self.silenceLimit }
        for id in silent.keys { drop(id, isDuplicate: false) }
        connections.keys.forEach(sendStatus(to:))
        otherCodes = otherCodes.filter { now().timeIntervalSince($0.value) < 30 }
        unanswered = unanswered.filter { now().timeIntervalSince($0.value) < 30 }
        n1mm.beat()
        refreshPeers()
    }

    private func refreshPeers() {
        var byStation: [String: (order: Int, peer: Peer)] = [:]
        for connection in connections.values {
            guard let hello = connection.hello else { continue }
            if let known = byStation[hello.stationID], known.order > connection.order { continue }
            let problem = connection.refusal
                ?? (connection.unreadable ? "sent something this version cannot read — use one version on every Mac" : nil)
            byStation[hello.stationID] = (connection.order, Peer(
                id: hello.stationID, name: connection.status?.stationName ?? hello.stationName,
                status: connection.status, problem: problem, difference: connection.difference,
                isInStep: connection.isInStep, clockOffset: connection.clockOffset, setup: hello.setup))
            lost[hello.stationID] = nil
        }
        for (id, peer) in lost { byStation[id] = (-1, peer) }
        let list = byStation.values.map(\.peer)
            .sorted { ($0.name.localizedLowercase, $0.id) < ($1.name.localizedLowercase, $1.id) }
        if list != peers { peers = list }
    }
}

extension TeamLink.Peer {
    init(_ station: N1MMLink.Station) {
        self.init(
            id: "n1mm:" + station.id, name: station.name,
            status: TeamStatus(
                stationName: station.name, operatorCall: station.operatorCall, band: station.band,
                mode: station.mode, frequencyKHz: station.frequencyKHz, isRunning: station.isRunning,
                contactCount: station.contactCount, fingerprint: "", heldSerial: station.heldSerial,
                isSerialInUse: station.heldSerial != nil, clock: 0),
            problem: station.problem, isInStep: station.isInStep, clockOffset: station.clockOffset,
            lostAt: station.lostAt, isN1MM: true)
    }
}

extension AppSettings {
    /// This station as the link takes it, in one place.
    var teamIdentity: TeamLink.Identity {
        TeamLink.Identity(
            stationID: teamStationID,
            stationName: teamStationName.trimmingCharacters(in: .whitespaces).isEmpty
                ? "Mac" : teamStationName.trimmingCharacters(in: .whitespaces),
            teamCode: teamCode, transmitter: teamTransmitter, otherAddress: teamOtherAddress,
            reachesN1MM: teamReachesN1MM)
    }
}
