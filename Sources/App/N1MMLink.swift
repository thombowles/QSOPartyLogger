import Foundation
import Observation
import os

/// This Mac as one more station on an N1MM Logger+ network: the log that is on
/// the Multi-Op Network (`TeamLink`, which owns this) is kept in step with the
/// N1MM stations on the local network too.
///
/// It keeps N1MM's rules. A contact belongs to the station it was logged at,
/// its *keeper*; each station tells every other what it logs, and hands over
/// its own contacts to one that missed some. So each Mac speaks for its own
/// contacts and no others, and a teammate's Mac speaks for its. Anyone may
/// correct any contact, but only its keeper can delete it: an N1MM station
/// takes no notice of anybody else (seen 2026-12-31), so neither may the log
/// here, or the two would differ.
///
/// Catching up takes nothing from this log, and from a station's only copies
/// it is given anew in the same breath. A station that comes back with an
/// empty database, or this Mac with an empty log, must not take contacts away
/// from everybody else; only a deletion somebody makes does that.
///
/// The format is N1MM's and undocumented: everything here follows recordings
/// of real stations (`docs/research/n1mm-station-network.md`).
@MainActor
@Observable
final class N1MMLink {
    /// The log it works for, and how what N1MM stations say gets into it.
    struct Host {
        let log: @MainActor () -> ContestLog
        let stationID: String
        let stationName: @MainActor () -> String
        /// The team's other Macs. They have this log already.
        let teammates: @MainActor () -> [String]
        let operatorCall: @MainActor () -> String
        let activity: @MainActor () -> TeamLink.Activity
        let scoring: @MainActor (QSO) -> N1MMContactBroadcast.RowScoring
        /// A change from an N1MM station.
        let take: @MainActor (QSOChange) -> Void
    }

    /// Another station, as the pane lists it.
    struct Station: Identifiable, Equatable {
        /// Where it is: N1MM tells its stations apart by address too.
        let id: String
        var name: String
        var version: String
        var operatorCall = ""
        var band = ""
        var mode = ""
        var frequencyKHz: Int?
        var isRunning = false
        var heldSerial: Int?
        /// Why its log and this one are not being kept in step.
        var problem: String?
        /// `problem` keeps its contacts out, and this Mac's from it.
        var isKeptOut = false
        /// What its contacts suggest of its entry that is not what Contest Setup
        /// says here. Not proof, so nothing is kept apart for it.
        var difference: String?
        /// What it has not said of its setup, as this Mac has it: for somebody to
        /// look at there. Empty once it has broadcast its exchange and categories.
        var unsaid = ""
        /// Its contacts are all here.
        var isInStep = false
        var contactCount = 0
        /// Its clock less this Mac's, in seconds.
        var clockOffset: TimeInterval?
        /// When it was last heard, for one that has gone quiet.
        var lostAt: Date?
    }

    private struct Peer {
        var name: String
        var version: String
        var isLinked = false
        /// This Mac is keeping a connection to it, or trying to.
        var isSought = false
        var lastHeard: Date
        var isGreeted = false
        var contest: String?
        var subtype = ""
        var status: N1MMFrame?
        /// It has said its categories since the link came up.
        var hasStatus = false
        /// What its contacts and its broadcasts have said of its contest setup.
        var setup = N1MMSetup()
        /// In what its setup is not this Mac's, as far as it has said.
        var difference: String?
        /// What this Mac sent when it was last seen to send the same.
        var agreedOn: [String]?
        /// What it asked before it could be told (`answer`).
        var questions: [N1MMFrame] = []
        var frequency: Int?
        var heldSerial: Int?
        /// The callsign its log is under, when that is not this log's. It says
        /// so before it answers a question, and then answers it all the same.
        var loggingAs: String?
        var isRefused = false
        /// It has answered a question, so its log is under this callsign.
        var isAgreed = false
        /// It has been given this Mac's contacts since the link came up.
        var isGiven = false
        /// Its contacts have been asked for, and have come. Or only its
        /// callsign, by a question about no contacts at all.
        var isAsked = false
        var isOnlyItsCall = false
        var isTaken = false
        /// The start of the stretch it was asked about, and which of its
        /// contacts it has named since.
        var askedFrom = ""
        var askedAt = Date.distantPast
        var named: Set<UUID> = []
        /// Contacts of its that are here and that it no longer names.
        var extra: Set<UUID> = []
        /// When it last answered, or the link came up. A station can drop its
        /// end and leave this one open.
        var lastAnswer = Date.distantPast
        var otherCall: String?
        var isFromAnotherTime = false
        var unreadable = 0
        var clockOffset: TimeInterval?

        /// The same station once either side has opened another log: what was
        /// said about the last one no longer holds.
        var withAnotherLog: Peer {
            var peer = Peer(name: name, version: version, isLinked: isLinked, lastHeard: lastHeard)
            peer.isSought = isSought
            (peer.contest, peer.subtype, peer.status, peer.frequency) = (contest, subtype, status, frequency)
            (peer.lastAnswer, peer.clockOffset, peer.askedFrom) = (lastAnswer, clockOffset, askedFrom)
            (peer.hasStatus, peer.setup, peer.difference) = (hasStatus, setup, difference)
            return peer
        }
    }

    static let silenceLimit: TimeInterval = 20
    /// Three of the broadcasts a station makes every 20 seconds.
    private static let absenceLimit: TimeInterval = 65
    private static let log = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "n1mm")

    private(set) var isOn = false
    private(set) var stations: [Station] = []
    var trouble: String? {
        transportTrouble ?? (isNameTaken ? "An N1MM computer is also called \(name), so neither can tell the other "
            + "apart. Give one of them another name." : nil)
    }
    private var transportTrouble: String?
    /// An N1MM station goes by this Mac's name, as of the last minute.
    private var isNameTaken = false
    @ObservationIgnored private var namesakeAt: Date?

    @ObservationIgnored private var host: Host?
    @ObservationIgnored private var transport: (any N1MMTransport)?
    @ObservationIgnored private var peers: [String: Peer] = [:]
    @ObservationIgnored private var framers: [UUID: N1MMFramer] = [:]
    /// What N1MM stations hold, by contact: this Mac's as it told them, and
    /// theirs as they sent them.
    @ObservationIgnored private var held: [UUID: N1MMContact] = [:]
    /// By station that has been joined and is away: the edits and deletions it
    /// has not been told of, in order, and the contacts it has never had. N1MM
    /// itself forgets the first (recorded 2026-12-31).
    @ObservationIgnored private var missed: [String: (changes: [(command: String, fields: [String], id: UUID)], new: Set<UUID>)] = [:]
    /// What was told lately. A station whose connection breaks may not have it.
    @ObservationIgnored private var told: [(at: Date, command: String, fields: [String], id: UUID)] = []
    /// Corrections to a station's own contacts, told to it on its return and
    /// due to be told to the others again: catching up with each other, N1MM
    /// stations may have put the old contact back (seen 2026-12-31).
    @ObservationIgnored private var repeats: [(since: Date, keeper: String, id: UUID, was: [String])] = []
    @ObservationIgnored private var known: Set<String> = []
    @ObservationIgnored private var toldSerial: Int?
    /// The N1MM version this Mac goes by (`settleVersion`).
    @ObservationIgnored private var version: String?
    /// The name and id the connections were opened under.
    @ObservationIgnored private var openedAs: [String] = []

    @ObservationIgnored private let makeTransport: () -> any N1MMTransport
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let layouts: [String: N1MMLayout]

    init(makeTransport: @escaping () -> any N1MMTransport = { LANN1MMTransport() },
         now: @escaping () -> Date = Date.init, layouts: [String: N1MMLayout] = N1MMLayout.known) {
        self.makeTransport = makeTransport
        self.now = now
        self.layouts = layouts
    }

    // MARK: On and off

    /// Again for another log or contest, or under another name.
    func start(_ host: Host) {
        // As between N1MM stations, the connections stay up while the contest
        // changes. Under another name this Mac is another station to them.
        let me = [N1MMStationName.make(host.stationName()), host.stationID]
        if isOn, transport != nil, me == openedAs, layouts[host.log().partyID] != nil {
            hold(nil)
            self.host = host
            forgetLog()
            peers = peers.mapValues(\.withAnotherLog)
            for host in linked { greet(host) }
            return refresh()
        }
        stop()
        self.host = host
        isOn = true
        guard layout != nil else { return refresh() }
        openedAs = me
        open()
    }

    /// Leaves as N1MM does (recorded 2026-12-31): the connections close, and
    /// nothing is said. DISCONNECT_ME has N1MM close them itself, sometimes
    /// just as it goes to read from one, and then it crashes.
    func stop() {
        hold(nil)
        transport?.stop()
        transport?.onEvent = nil
        transport = nil
        host = nil
        isOn = false
        transportTrouble = nil
        namesakeAt = nil
        peers = [:]
        version = nil
        framers = [:]
        forgetLog()
        refresh()
    }

    private func forgetLog() {
        held = [:]
        missed = [:]
        told = []
        repeats = []
        known = []
        toldSerial = nil
    }

    private func open() {
        let transport = makeTransport()
        let handle: @MainActor (N1MMTransportEvent) -> Void = { [weak self, weak transport] event in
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
        transport.start()
    }

    /// Contest Setup changed the contest or the callsign, or this Mac its name.
    func identityChanged() {
        guard isOn, let host else { return }
        start(host)
    }

    private var layout: N1MMLayout? { host.flatMap { layouts[$0.log().partyID] } }

    /// This Mac's contest is not one whose N1MM form is known.
    var isContestUnknown: Bool { isOn && layout == nil }

    private var name: String { host.map { N1MMStationName.make($0.stationName()) } ?? "" }

    private var teammates: Set<String> { Set(host?.teammates().map(N1MMStationName.make) ?? []) }

    /// Begins the beacon's last field on a Mac, so that Macs know each other
    /// before the team link has introduced them. Each Mac's is its own: N1MM
    /// takes two stations with one name there for one that has moved.
    private static let mark = "KE5CWLOGGER-"

    private var context: N1MMTranslation.Context? {
        guard let host, let layout else { return nil }
        return .init(layout: layout, log: host.log(), stationName: name)
    }

    // MARK: From the network

    private func handle(_ event: N1MMTransportEvent) {
        switch event {
        case .heard(let data, let host) where data.first == UInt8(ascii: "<"):
            guard let message = N1MMSetup.message(data),
                  message.call == self.host?.log().station.callsign.uppercased(),
                  let host = peers[host] != nil ? host : peers.first(where: { $0.value.name.uppercased() == message.station })?.key
            else { return }
            peers[host]?.setup.take(message.setup)
            review(host)
        case .heard(let data, let host):
            guard let beacon = N1MMBeacon(data), !beacon.vpn.hasPrefix(Self.mark) else { return }
            if beacon.station.uppercased() == name {
                namesakeAt = now()
            } else if !teammates.contains(beacon.station) {
                hear(beacon, at: host)
            }
        case .received(let data, let host, let connection):
            let frames = framers[connection, default: N1MMFramer()].receive(data)
            for frame in frames { handle(frame, from: host) }
        case .closed(let connection):
            framers[connection] = nil
        case .linked(let host):
            peers[host]?.isLinked = true
            peers[host]?.lastHeard = now()
            // It answers on a connection of its own, which can take it another
            // 23 seconds to make. The clock starts when it first speaks.
            peers[host]?.lastAnswer = now().addingTimeInterval(Self.silenceLimit)
            greet(host)
        case .unlinked(let host):
            lose(host)
        case .listening:
            break
        case .trouble(let text):
            transportTrouble = text
        }
        refresh()
    }

    private func hear(_ beacon: N1MMBeacon, at host: String) {
        if peers[host] == nil {
            Self.log.notice("heard \(beacon.station, privacy: .public), N1MM \(beacon.version, privacy: .public)")
            peers[host] = Peer(name: beacon.station, version: beacon.version, lastHeard: now())
        }
        peers[host]?.name = beacon.station
        peers[host]?.version = beacon.version
        peers[host]?.lastHeard = now()
        settleVersion()
        announce()
    }

    /// N1MM stations connect only with one of their own version, so this Mac
    /// goes by theirs: the one most of them run, and of two as common the one it
    /// has gone by. One version at a time. Saying each in turn had N1MM warn of this
    /// Mac (2027-01-01). A station with another is not connected.
    private func settleVersion() {
        let here = peers.values.filter { now().timeIntervalSince($0.lastHeard) < Self.absenceLimit }
        let counts = Dictionary(grouping: here, by: \.version).mapValues(\.count)
        let most = counts.values.max() ?? 0
        if counts[version ?? "", default: 0] < most || version == nil {
            version = counts.filter { $0.value == most }.keys.max { $0.compare($1, options: .numeric) == .orderedAscending } ?? version
        }
        for (host, peer) in peers where peer.isSought != (peer.version == version) {
            peers[host]?.isSought.toggle()
            if peer.isSought {
                transport?.unlink(from: host)
                lose(host)
            } else {
                transport?.link(to: host)
            }
        }
    }

    private func announce() {
        guard let host, let version else { return }
        transport?.announce(N1MMBeacon(station: name, address: "", version: version, operatorCall: host.operatorCall(),
                                       vpn: Self.mark + host.stationID))
    }

    private func lose(_ host: String) {
        guard var peer = peers[host] else { return }
        if peer.isLinked, peer.isGiven {
            // Until its last answer it heard everything. The rest again.
            for late in told where late.at > peer.lastAnswer.addingTimeInterval(-5) {
                if late.command == "QSO" {
                    missed[peer.name, default: ([], [])].new.insert(late.id)
                } else {
                    missed[peer.name, default: ([], [])].changes.append((late.command, late.fields, late.id))
                }
            }
        }
        peer.isLinked = false
        (peer.isAgreed, peer.isGiven, peer.isAsked, peer.isTaken) = (false, false, false, false)
        (peer.loggingAs, peer.isRefused) = (nil, false)
        // It has yet to connect to this Mac again: what it is asked before
        // then it does not answer (seen 2026-12-31). It says its contest soon
        // after, and joins by that.
        peer.contest = nil
        peer.hasStatus = false
        peer.questions = []
        peer.extra = []
        peer.isGreeted = false
        peers[host] = peer
    }

    /// The operator knows a station that has gone quiet is not coming back.
    /// It returns to the list if it is heard again.
    func forget(_ name: String) {
        for (host, peer) in peers where peer.name == name {
            transport?.unlink(from: host)
            peers[host] = nil
        }
        refresh()
    }

    private var linked: [String] { peers.filter(\.value.isLinked).map(\.key) }

    /// Stations in the same contest, as far as is known with the same log.
    private var alike: [String] {
        linked.filter { problem(peers[$0]!) == nil && peers[$0]!.contest != nil && peers[$0]!.hasStatus }
    }

    /// Those that have said it is called the same too, and have been brought
    /// up to date: they are told what happens from then on.
    private var joined: [String] { alike.filter { peers[$0]!.isGiven } }

    private func problem(_ peer: Peer) -> String? {
        guard let host, let layout else { return nil }
        if let version, peer.version != version {
            return "runs N1MM \(peer.version), not \(version) — put one version on every N1MM computer"
        }
        // The subtype says which QSO party. In any other contest it is left
        // over from the last one (recorded 2026-12-31).
        if let contest = peer.contest,
           contest.uppercased() != layout.contest.uppercased()
            || !layout.subtype.isEmpty && peer.subtype.uppercased() != layout.subtype.uppercased() {
            let theirs = [contest, peer.subtype].filter { !$0.isEmpty }.joined(separator: " ")
            return "is in \(theirs), not \([layout.contest, layout.subtype].filter { !$0.isEmpty }.joined(separator: " "))"
        }
        if let call = peer.loggingAs ?? peer.otherCall { return "is logging as \(call), not \(host.log().station.callsign.uppercased())" }
        if peer.isFromAnotherTime { return "holds contacts from another time — a different log" }
        return peer.difference
    }

    /// Whether the station is set up as this Mac is, as far as it has said. While
    /// it is not, neither is told of the other's contacts: the link stays open
    /// for what they say of themselves, so that it is seen when they agree, and
    /// then each is given what it missed. Closing it would have N1MM connect
    /// again every few seconds.
    private func review(_ host: String) {
        guard let log = self.host?.log(), let peer = peers[host] else { return }
        let setup = TeamSetup(log), contest = ContestCatalog.contest(id: log.partyID), own = setup.exchange(in: contest)
        // A mobile that has moved on, not a slip that is still there.
        if let agreed = peer.agreedOn, agreed != own {
            peers[host]?.setup.forgetExchange()
            peers[host]?.agreedOn = nil
        }
        let said = peers[host]!.setup, status = peer.hasStatus ? peer.status : nil
        let difference = setup.difference(n1mmOperator: status?[7] ?? "", transmitters: status?[8] ?? "", setup: said, in: contest)
        if said.saysExchange { peers[host]?.agreedOn = difference == nil ? own : nil }
        peers[host]?.difference = difference
        if difference != nil, peer.difference == nil {
            Self.log.notice("\(peer.name, privacy: .public) is kept out: \(difference!, privacy: .public)")
            (peers[host]!.isAgreed, peers[host]!.isGiven, peers[host]!.isAsked, peers[host]!.isTaken) = (false, false, false, false)
            peers[host]?.extra = []
        } else if difference == nil, peer.difference != nil {
            sendStatus(to: host)
            join(host)
        }
    }

    private func handle(_ frame: N1MMFrame, from host: String) {
        // A station speaks for itself, whichever of its addresses it used.
        guard let peer = peers[host] else { return }
        peers[host]?.lastHeard = now()
        peers[host]?.lastAnswer = min(peer.lastAnswer, now())
        switch frame.command {
        case "ECHOREQ":
            if let sent = N1MMTime.date(frame[0] + " " + frame[1]) {
                // The station's own local time: a whole number of quarter
                // hours is its time zone, and the rest is its clock.
                let gap = sent.timeIntervalSince(now())
                peers[host]?.clockOffset = gap - (gap / 900).rounded() * 900
            }
            send("ECHO", frame.fields.prefix(2), to: host)
        case "ECHO":
            peers[host]?.lastAnswer = now()
        case "IAM":
            send("STOPIAM", to: host)
        case "CONTESTNAME":
            // It may have left this log and come back, connected all along.
            if let peer = peers[host], let was = peer.contest, [was, peer.subtype] != [frame[1], frame[2]] {
                peers[host] = peer.withAnotherLog
                // Not LASTQAT again: a new, empty log would ask for all the
                // contacts this Mac has, and take them out of the old one.
                peers[host]?.isGreeted = peer.isGreeted
                // And it says its categories next, which may be others.
                (peers[host]!.hasStatus, peers[host]!.setup, peers[host]!.difference) = (false, N1MMSetup(), nil)
            }
            peers[host]?.contest = frame[1]
            peers[host]?.subtype = frame[2]
            join(host)
        case "STATUS":
            peers[host]?.status = frame
            peers[host]?.hasStatus = true
            review(host)
            join(host)
            if let hundredths = Int(frame[1]), hundredths > 0 { peers[host]?.frequency = hundredths / 100 }
        case "FREQ":
            if let hundredths = Int(frame[0]), hundredths > 0 { peers[host]?.frequency = hundredths / 100 }
        case "QSO", "RESYNCQSO":
            // It logs under the callsign of the log it has open now. Those it
            // hands over can be older than that.
            if frame.command == "QSO", let call = self.host?.log().station.callsign.uppercased(), !call.isEmpty,
               let contact = N1MMContact(fields: Array(frame.fields.dropFirst())), !contact[.stationPrefix].isEmpty,
               contact[.stationPrefix].uppercased() != call, contact[.contest].uppercased() == layout?.contest.uppercased() {
                return isElsewhere(host, as: contact[.stationPrefix])
            }
            // Only one it has just made: those it hands over are from where it was.
            if frame.command == "QSO", let log = self.host?.log(), let contact = N1MMContact(fields: Array(frame.fields.dropFirst())),
               contact[.station].uppercased() == peer.name.uppercased(), contact[.contest].uppercased() == layout?.contest.uppercased() {
                peers[host]?.setup.place = N1MMTranslation.ownPlace(of: contact, in: log)
                review(host)
            }
            take(Array(frame.fields.dropFirst()), replacing: nil, from: host)
        case "REEDITQSO":
            take(Array(frame.fields.dropFirst(2)), replacing: (frame[0], frame[1]), from: host)
        case "QSODELETE":
            remove(call: frame[0], time: frame[1], from: host)
        case "CONFIRMED":
            if peer.isAsked, peer.askedFrom == frame[0] { answered(frame[2], by: host) }
        case "TALK":
            // Seen 2026-12-31: "[RUN-1] My callsign K1XYZ, yours: W5XYZ".
            if let calls = frame[0].firstMatch(of: #/\] My callsign ([^ ,]+), yours: ([^ ]*)$/#),
               let source = self.host, calls.2.uppercased() == source.log().station.callsign.uppercased() {
                isElsewhere(host, as: String(calls.1))
            }
        case "CHECKSUM":
            answer(frame, to: host)
        case "LASTQAT":
            if peers[host]?.isTaken == true { catchUp(ifBehind: frame[0], with: host) }
        case "RESERVENR":
            peers[host]?.heldSerial = Int(frame[0])
        case "REJECTNR":
            peers[host]?.heldSerial = nil
        case "DISCONNECT_ME":
            transport?.unlink(from: host)
            peers[host] = nil
        default:
            break
        }
    }

    // MARK: Joining

    /// What each side says first, and every few seconds after.
    private func greet(_ host: String) {
        guard peers[host]?.isLinked == true else { return }
        if peers[host]?.isGreeted == false {
            peers[host]?.isGreeted = true
            send("LASTQAT", [lastTime(keptBy: name)], to: host)
        }
        sendStatus(to: host)
        join(host)
    }

    private func sendStatus(to host: String) {
        guard let source = self.host, let layout, let peer = peers[host] else { return }
        // Local time, unlike a contact's.
        let local = now().addingTimeInterval(Double(TimeZone.current.secondsFromGMT(for: now())))
        let stamp = N1MMTime.text(local).split(separator: " ").map(String.init)
        send("ECHOREQ", stamp, to: host)
        send("CONTESTNAME", [name, layout.contest, layout.subtype], to: host)
        let activity = source.activity()
        let frequency = String((activity.frequencyKHz ?? 0) * 100)
        // What a station warns about when they differ from its own. This Mac
        // has no country file of N1MM's, so it gives back what it was told, as
        // it does a category it has no such value for. Until it has been told, it
        // says nothing: N1MM warns in red.
        guard let theirs = peer.status else { return }
        let mine = TeamSetup(source.log())
        // In its own word where that means the same: it compares the words.
        func own<T: RawRepresentable<String>>(_ own: T, _ said: String, means meant: T?) -> String {
            said.isEmpty || (meant != nil && meant?.rawValue != own.rawValue) ? own.rawValue : said
        }
        let entrant = own(mine.station.categoryOperator, theirs[7], means: TeamSetup.operators(n1mm: theirs[7]))
        let transmitters = own(mine.station.categoryTransmitter, theirs[8], means: mine.transmitters(n1mm: theirs[8]))
        send("STATUS", [frequency, frequency, activity.isRunning ? "-1" : "0", source.operatorCall(), "0", "0",
                        ["SSB": "SB", "CW": "CW", "": ""][activity.mode.uppercased()] ?? "DG", entrant, transmitters, theirs[9], peer.version,
                        "0", "0", "0", "0", "0", "0"], to: host)
    }

    /// Once both are known to be in one contest: ask for the station's
    /// contacts, and once it has answered hand over this Mac's.
    ///
    /// Nothing is handed over before that. N1MM stores what it is sent in
    /// whatever log it has open, and takes a contact it has in another log out
    /// of that one (seen 2026-12-31): one under another callsign must get
    /// none, and one that comes back only what it has never had.
    private func join(_ host: String) {
        guard alike.contains(host), let peer = peers[host] else { return }
        if !peer.questions.isEmpty {
            peers[host]?.questions = []
            for question in peer.questions { answer(question, to: host) }
        }
        if peer.isAgreed, !peer.isGiven {
            let isBack = !known.insert(peer.name).inserted
            Self.log.notice("joined \(peer.name, privacy: .public)")
            let missed = missed.removeValue(forKey: peer.name)
            for change in missed?.changes ?? [] {
                send(change.command, change.fields, to: host)
                if held[change.id]?[.station] == peer.name, !repeats.contains(where: { $0.id == change.id }) {
                    repeats.append((now(), peer.name, change.id, Array(change.fields.prefix(2))))
                }
            }
            let own = ownRows(), rows = isBack ? own.filter { missed?.new.contains($0.id) == true } : own
            if !rows.isEmpty {
                for row in rows { give(row, to: host) }
                // N1MM shows what it was given once it hears that is all.
                let (start, minutes) = span
                send("CONFIRMED", [N1MMTime.text(start), N1MMTime.text(now()), N1MMChecksum.text(of: own.map(form)),
                                   String(minutes)], to: host)
            }
            if let toldSerial { reserve(toldSerial, to: [host]) }
            peers[host]?.isGiven = true
        }
        // Its answer would put back what has been corrected here meanwhile.
        if !peer.isAsked { ask(host, onlyItsCall: !peer.isAgreed && missed[peer.name]?.changes.isEmpty == false) }
    }

    /// Its log is under another callsign, so it is not this one. It is asked
    /// again now and then: N1MM does not say when it opens another.
    private func isElsewhere(_ host: String, as call: String) {
        peers[host]?.loggingAs = call.uppercased()
        peers[host]?.isRefused = true
        peers[host]?.isAgreed = false
        peers[host]?.isGiven = false
    }

    private func answered(_ sum: String, by host: String) {
        guard let peer = peers[host], !peer.isRefused else { return }
        peers[host]?.loggingAs = nil
        peers[host]?.isAgreed = true
        if peer.isOnlyItsCall { peers[host]?.isAsked = false } else { settle(theirs: sum, with: host) }
        join(host)
    }

    /// The start of anything that could be in this log, and how many minutes
    /// from there past its end.
    private var span: (start: Date, minutes: Int) {
        let first = host?.log().qsos.map(\.timestampUTC).min() ?? now()
        let start = min(first, now().addingTimeInterval(-7 * 86_400)).addingTimeInterval(-3600)
        return (start, Int(now().addingTimeInterval(86_400).timeIntervalSince(start) / 60))
    }

    private func give(_ row: QSO, to host: String) {
        send("RESYNCQSO", [N1MMTime.none] + tell(row).values, to: host)
    }

    /// The contacts of `station` as it is thought to hold them.
    private func contacts(keptBy station: String) -> [QSO] {
        host?.log().qsos.filter { keeper(of: $0) == station } ?? []
    }

    /// Ask a station to compare. It hands over all its contacts if what is
    /// here differs, and either way says what its own come to. N1MM itself
    /// asks only from the last contact it has, and so never learns of an edit
    /// made while it was away (recorded 2026-12-31); this asks for them all.
    ///
    /// `onlyItsCall`: about a stretch that has yet to begin, as N1MM asks when
    /// it lacks nothing.
    private func ask(_ host: String, onlyItsCall: Bool = false) {
        guard let source = self.host, let layout else { return }
        let kept = onlyItsCall ? [] : contacts(keptBy: peers[host]?.name ?? "").map { held[$0.id] ?? form($0) }
        var (start, minutes) = onlyItsCall ? (now().addingTimeInterval(86_400), 11) : span
        // The answer names it, and must not pass for that to an earlier one.
        while N1MMTime.text(start) == peers[host]?.askedFrom { start -= 1 }
        peers[host]?.isAsked = true
        peers[host]?.isOnlyItsCall = onlyItsCall
        peers[host]?.isRefused = false
        peers[host]?.askedFrom = N1MMTime.text(start)
        peers[host]?.askedAt = now()
        peers[host]?.named = []
        send("CHECKSUM", [N1MMTime.text(start), N1MMTime.text(now()), N1MMChecksum.text(of: kept),
                          layout.contest, source.log().station.callsign.uppercased(), String(minutes), "False", "False"],
             to: host)
    }

    /// The station asks whether its copy of this Mac's contacts is right, one
    /// stretch of time after another. It asks as soon as it knows of a contact
    /// it lacks, before it has said how it is set up, and is answered when it has.
    private func answer(_ frame: N1MMFrame, to host: String) {
        guard alike.contains(host) else {
            peers[host]?.questions.removeAll { $0[0] == frame[0] }
            if let count = peers[host]?.questions.count, count < 500 { peers[host]?.questions.append(frame) }
            return
        }
        guard let source = self.host, let layout,
              frame[3].uppercased() == layout.contest.uppercased(),
              frame[4].uppercased() == source.log().station.callsign.uppercased(),
              let start = N1MMTime.date(frame[0]), let minutes = Double(frame[5]) else { return }
        let end = start.addingTimeInterval(minutes * 60)
        let rows = ownRows().filter { $0.timestampUTC >= start && $0.timestampUTC < end }
        let sum = N1MMChecksum.text(of: rows.map(form))
        if sum != frame[2], !rows.isEmpty {
            // N1MM clears its copies of this stretch, which begins at the last
            // contact it has from here, so that one renamed is not there twice.
            // With nothing to put in their place it is not told to.
            send("DELETEQS", [frame[0], name, frame[5]], to: host)
            for row in rows { give(row, to: host) }
        }
        send("CONFIRMED", [frame[0], frame[1], sum, frame[5]], to: host)
    }

    /// The station has said all it has to say, and what its contacts come to.
    private func settle(theirs: String, with host: String) {
        guard let peer = peers[host] else { return }
        let kept = contacts(keptBy: peer.name)
        let isSame = N1MMChecksum.text(of: kept.map { held[$0.id] ?? form($0) }) == theirs
        peers[host]?.isTaken = true
        peers[host]?.extra = isSame ? [] : Set(kept.map(\.id)).subtracting(peer.named)
        Self.log.notice("\(peer.name, privacy: .public): \(kept.count) contacts, the same: \(isSame, privacy: .public)")
    }

    private func catchUp(ifBehind time: String, with host: String) {
        guard let theirs = N1MMTime.date(time), let name = peers[host]?.name,
              let mine = N1MMTime.date(lastTime(keptBy: name)), theirs > mine else { return }
        ask(host)
    }

    private func lastTime(keptBy station: String) -> String {
        host?.log().qsos.filter { keeper(of: $0) == station }.map(\.timestampUTC).max().map(N1MMTime.text)
            // What N1MM says for a log with nothing in it: three days ago.
            ?? N1MMTime.text(now().addingTimeInterval(-3 * 86_400))
    }

    // MARK: Contacts from N1MM

    /// `old`: the time and call of the contact it takes the place of.
    private func take(_ fields: [String], replacing old: (time: String, call: String)?, from host: String) {
        guard let source = self.host, let context, alike.contains(host),
              var contact = N1MMContact(fields: fields),
              contact[.contest].uppercased() == context.layout.contest.uppercased() else { return }
        // A station tells of its own contacts. Anyone may correct any.
        guard old != nil || contact[.station].uppercased() == peers[host]?.name.uppercased() else { return }
        let log = source.log(), call = log.station.callsign.uppercased()
        if !contact[.stationPrefix].isEmpty, !call.isEmpty, contact[.stationPrefix].uppercased() != call {
            peers[host]?.otherCall = contact[.stationPrefix].uppercased()
            return
        }
        guard isOfThisLog(contact, log) else {
            peers[host]?.isFromAnotherTime = true
            return
        }
        // By its id or, should an edit have given it a new one, by what N1MM
        // itself goes by.
        let previous = contact.id.flatMap { id in log.qsos.first { $0.id == id } }
            ?? old.flatMap { old in rows(call: old.call, time: old.time).first { keeper(of: $0) == contact[.station] } }
        if let previous { contact.id = previous.id }
        do {
            var row = try N1MMTranslation.row(contact, previous: previous, held: previous.flatMap { held[$0.id] }, in: context)
            held[row.id] = contact
            peers[host]?.named.insert(row.id)
            if contact[.sentNumber] == peers[host]?.heldSerial.map(String.init) { peers[host]?.heldSerial = nil }
            if previous == nil, let other = lineMate(of: row, contact, in: log) { row.groupID = other.groupID }
            if let previous {
                if row != previous { source.take(.replaced([.init(old: previous, new: row)])) }
            } else {
                source.take(.added([row]))
            }
        } catch {
            peers[host]?.unreadable += 1
            Self.log.error("a contact from \(self.peers[host]?.name ?? "", privacy: .public) could not be read: \(String(describing: error), privacy: .public)")
        }
    }

    /// Another county of the same county-line contact.
    private func lineMate(of row: QSO, _ contact: N1MMContact, in log: ContestLog) -> QSO? {
        guard let line = N1MMTranslation.line(of: contact) else { return nil }
        return log.qsos.first {
            $0.call == row.call && $0.band == row.band && $0.modeClass == row.modeClass && $0.loggedBy == row.loggedBy
                && abs($0.timestampUTC.timeIntervalSince(row.timestampUTC)) <= 10
                && held[$0.id].flatMap(N1MMTranslation.line(of:)) == line
        }
    }

    private func isOfThisLog(_ contact: N1MMContact, _ log: ContestLog) -> Bool {
        let times = log.qsos.map(\.timestampUTC)
        guard let time = contact.time, let first = times.min(), let last = times.max() else { return true }
        return max(first.timeIntervalSince(time), time.timeIntervalSince(last)) <= TeamCompatibility.maximumGap
    }

    private func remove(call: String, time: String, from host: String) {
        guard alike.contains(host) else { return }
        let gone = rows(call: call, time: time).filter { keeper(of: $0) == peers[host]?.name }
        guard !gone.isEmpty else { return }
        for row in gone { held[row.id] = nil }
        self.host?.take(.removed(gone))
    }

    /// The contacts N1MM means by a call and a time.
    private func rows(call: String, time: String) -> [QSO] {
        host?.log().qsos.filter {
            $0.call.uppercased() == call.uppercased() && (held[$0.id]?[.timestamp] ?? N1MMTime.text($0.timestampUTC)) == time
        } ?? []
    }

    // MARK: Contacts from here

    /// The station a contact belongs to, as N1MM stations know it.
    private func keeper(of row: QSO) -> String {
        guard let host, let by = row.loggedBy else { return name }
        return by == host.stationName() ? name : by
    }

    /// The N1MM station that alone can delete this contact. None for one it
    /// has said it no longer has.
    func keeperElsewhere(of row: QSO) -> String? {
        guard isOn, row.loggedBy != nil else { return nil }
        let keeper = keeper(of: row)
        guard keeper != name, let peer = peers.values.first(where: { $0.name == keeper }) else { return nil }
        return peer.extra.contains(row.id) ? nil : keeper
    }

    private func ownRows() -> [QSO] {
        host?.log().qsos.filter { keeper(of: $0) == name }.sortedChronologically() ?? []
    }

    /// The row as N1MM stations are to have it.
    private func form(_ row: QSO) -> N1MMContact {
        guard let host, let context else { return N1MMContact() }
        // The second it was given when it was first told, should another county
        // of its line have been deleted since.
        let told = held[row.id]?.time.map { Int($0.timeIntervalSince(row.timestampUTC).rounded(.up)) }
        let line = host.log().qsos.filter { $0.groupID == row.groupID && $0.timestampUTC == row.timestampUTC }
        let offset = told.flatMap { (0..<10).contains($0) ? $0 : nil } ?? line.firstIndex { $0.id == row.id } ?? 0
        var contact = N1MMTranslation.contact(row, held: held[row.id], offset: offset, scoring: host.scoring(row), in: context)
        contact[.station] = keeper(of: row)
        // As N1MM marks a county line, on every row of it.
        if line.count > 1, contact[.comment].trimmingCharacters(in: .whitespaces).isEmpty {
            let counties = line.map(\.theirLoc).filter { !$0.isEmpty }
            if counties.count == line.count { contact[.comment] = counties.joined(separator: "/") }
        }
        // "Original" is said only by the station that keeps the contact.
        contact[.isOriginal] = contact[.station] == name ? "1" : "0"
        return contact
    }

    /// The same, noted as told.
    private func tell(_ row: QSO) -> N1MMContact {
        let contact = form(row)
        held[row.id] = contact
        return contact
    }

    /// Contacts changed in this log, here (`isLocal`) or on a teammate's Mac.
    /// A change to a contact this Mac keeps is told by this Mac wherever it
    /// was made; a correction to an N1MM station's, by the Mac it was made on.
    func note(_ change: QSOChange, isLocal: Bool) {
        guard isOn, context != nil else { return }
        let teammates = teammates
        func isOurs(_ row: QSO) -> Bool {
            let keeper = keeper(of: row)
            return keeper == name || (isLocal && !teammates.contains(N1MMStationName.make(keeper)))
        }
        switch change {
        case .added(let rows):
            for row in rows where keeper(of: row) == name {
                let fields = [N1MMTime.none] + tell(row).values
                broadcast("QSO", fields)
                told.append((now(), "QSO", fields, row.id))
                for station in away { missed[station, default: ([], [])].new.insert(row.id) }
            }
        case .replaced(let pairs):
            for pair in pairs where isOurs(pair.new) {
                let was = held[pair.old.id] ?? form(pair.old), contact = tell(pair.new)
                guard contact != was else { continue }
                tellAll("REEDITQSO", [was[.timestamp], was[.call]] + contact.values, of: pair.new.id)
            }
        case .removed(let rows):
            // Deleted on a Mac that is not on N1MM's network, say.
            let kept = rows.filter { keeperElsewhere(of: $0) != nil }
            if !kept.isEmpty { host?.take(.added(kept)) }
            for host in peers.keys where !peers[host]!.extra.isDisjoint(with: rows.map(\.id)) {
                peers[host]!.extra.subtract(rows.map(\.id))
                if peers[host]!.extra.isEmpty { peers[host]!.isAsked = false }
            }
            for row in rows where keeper(of: row) == name {
                let was = held.removeValue(forKey: row.id) ?? form(row)
                tellAll("QSODELETE", [was[.call], was[.timestamp]], of: row.id)
            }
        }
    }

    private var away: Set<String> { known.subtracting(joined.compactMap { peers[$0]?.name }) }

    /// Now to the stations that are here, and to the others when they return.
    private func tellAll(_ command: String, _ fields: [String], of id: UUID) {
        broadcast(command, fields)
        told.append((now(), command, fields, id))
        for station in away where missed[station]?.new.contains(id) != true {
            missed[station, default: ([], [])].changes.append((command, fields, id))
        }
    }

    // MARK: Serial numbers

    /// The numbers N1MM stations have taken for their next contacts.
    var heldSerials: [TeamSerials.Held] {
        stations.compactMap { station in
            guard station.problem == nil, let number = station.heldSerial else { return nil }
            return .init(number: number, station: station.id, isInUse: true)
        }
    }

    func hold(_ serial: Int?) {
        guard isOn, serial != toldSerial else { return }
        if let old = toldSerial { broadcast("REJECTNR", [String(old)]) }
        toldSerial = serial
        if let serial { reserve(serial, to: joined) }
    }

    private func reserve(_ serial: Int, to hosts: [String]) {
        for host in hosts { send("RESERVENR", [String(serial), String((self.host?.activity().frequencyKHz ?? 0) * 100)], to: host) }
    }

    // MARK: To the network

    private func broadcast(_ command: String, _ fields: [String]) {
        for host in joined { send(command, fields, to: host) }
    }

    private func send(_ command: String, _ fields: some Collection<String> = [String](), to host: String) {
        transport?.send(N1MMFrame(station: name, command: command, fields: Array(fields)).data, to: host)
    }

    /// Every few seconds, with the team link's own heartbeat.
    func beat() {
        guard isOn, transport != nil else { return }
        settleVersion()
        announce()
        for host in linked where now().timeIntervalSince(peers[host]!.lastAnswer) > Self.silenceLimit {
            Self.log.notice("\(self.peers[host]!.name, privacy: .public) does not answer: connecting again")
            transport?.unlink(from: host)
            lose(host)
            transport?.link(to: host)
        }
        for host in linked {
            review(host)
            if let peer = peers[host], peer.isAsked, !peer.isTaken, now().timeIntervalSince(peer.askedAt) > Self.silenceLimit {
                peers[host]?.isAsked = false
            }
            greet(host)
            // Its operator may have put its callsign right, or this one's.
            if let peer = peers[host], peer.loggingAs != nil, now().timeIntervalSince(peer.askedAt) > 60 { ask(host, onlyItsCall: true) }
        }
        told.removeAll { now().timeIntervalSince($0.at) > 60 }
        for late in repeats where now().timeIntervalSince(late.since) > Self.silenceLimit {
            guard let contact = held[late.id] else { continue }
            for host in joined where peers[host]?.name != late.keeper {
                send("REEDITQSO", late.was + contact.values, to: host)
            }
        }
        repeats.removeAll { now().timeIntervalSince($0.since) > Self.silenceLimit }
        refresh()
    }

    /// A contact a station was given points for that earns this Mac's side none:
    /// out-of-state stations that work only the state, and ARRL DX. The one sign
    /// of its side on the station network, and only from that side.
    private func otherSide(_ station: String, _ log: ContestLog, _ contest: ContestDefinition?) -> String? {
        guard let contest, contest.pairing != nil else { return nil }
        let workable = contest.workableSides(for: contest.resolvedSideID(log.sideID))
        guard let row = log.qsos.last(where: { row in
            guard row.loggedBy == station, let points = held[row.id].flatMap({ Int($0[.points]) }), points > 0,
                  let worked = ScoreEngine.workedSideID(of: row, contest: contest) else { return false }
            return !workable.contains(worked)
        }) else { return nil }
        let place = row.rcvd[ExchangeElementID.location].map { " in \($0)" } ?? ""
        return "has points for \(row.call)\(place), which earns none as this Mac is set up. It looks set up for the other "
            + "side of the contest — make them the same, here or in N1MM"
    }

    private func refresh() {
        let log = host?.log()
        var counts: [String: Int] = [:]
        for row in log?.qsos ?? [] { if let by = row.loggedBy { counts[by, default: 0] += 1 } }
        let setup = log.map { TeamSetup($0) }, contest = log.flatMap { ContestCatalog.contest(id: $0.partyID) }
        let list = peers.map { host, peer in
            // One this Mac does not connect to is heard only by its broadcasts.
            let isQuiet = peer.isSought
                ? now().timeIntervalSince(max(peer.lastHeard, peer.lastAnswer)) > Self.silenceLimit || !peer.isLinked
                : now().timeIntervalSince(peer.lastHeard) > Self.absenceLimit
            let reason = problem(peer)
            return Station(
                id: host, name: peer.name, version: peer.version,
                operatorCall: peer.status?[3] ?? "",
                band: peer.frequency.flatMap(Band.from(freqKHz:))?.rawValue ?? "",
                mode: peer.status.map { ["SB": "SSB", "DG": "Digital"][$0[6]] ?? $0[6] } ?? "", frequencyKHz: peer.frequency,
                isRunning: N1MMTranslation.isTrue(peer.status?[2] ?? ""), heldSerial: peer.heldSerial,
                problem: reason ?? (peer.unreadable > 0 ? "sent a contact that could not be read" : nil)
                    ?? (!peer.extra.isEmpty ? "no longer has \(peer.extra.count) of its contacts that are in this log" : nil),
                isKeptOut: reason != nil,
                difference: reason == nil && !peer.setup.saysExchange ? log.flatMap { otherSide(peer.name, $0, contest) } : nil,
                unsaid: setup?.unsaidByN1MM(peer.setup, n1mmOperator: peer.status?[7] ?? "", in: contest) ?? "",
                isInStep: peer.isTaken && peer.extra.isEmpty && !isQuiet, contactCount: counts[peer.name] ?? 0, clockOffset: peer.clockOffset,
                lostAt: isQuiet ? peer.lastHeard : nil)
        }.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
        if list != stations { stations = list }
        let isTaken = namesakeAt.map { now().timeIntervalSince($0) < 60 } ?? false
        if isTaken != isNameTaken { isNameTaken = isTaken }
    }
}
