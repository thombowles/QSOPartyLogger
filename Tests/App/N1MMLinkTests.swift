import XCTest
@testable import QSOPartyLogger

/// A Mac's log beside N1MM Logger+ stations, played by this test from the
/// messages real ones send. No socket is opened.
final class N1MMLinkTests: XCTestCase {

    private final class FakeN1MMTransport: N1MMTransport, @unchecked Sendable {
        var onEvent: (@Sendable (N1MMTransportEvent) -> Void)?
        var isRunning = false
        var stops = 0
        var unlinks = 0
        var beacons: [N1MMBeacon] = []
        var linked: Set<String> = []
        var sent: [(host: String, frame: N1MMFrame)] = []
        func start() { isRunning = true }
        func stop() { isRunning = false; stops += 1 }
        func announce(_ beacon: N1MMBeacon) { beacons.append(beacon) }
        func link(to host: String) { linked.insert(host) }
        func unlink(from host: String) { linked.remove(host); unlinks += 1 }
        func send(_ data: Data, to host: String) {
            var framer = N1MMFramer()
            sent += framer.receive(data).map { (host, $0) }
        }
    }

    /// The team's own network, with nobody on it.
    private final class SilentTeamTransport: TeamTransport, @unchecked Sendable {
        var onEvent: (@Sendable (TeamTransportEvent) -> Void)?
        func start(_ configuration: TeamTransportConfiguration) {}
        func stop() {}
        func dial(_ address: String) {}
        func send(_ data: Data, to connection: TeamConnectionID) {}
        func close(_ connection: TeamConnectionID, isDuplicate: Bool) {}
    }

    @MainActor private final class Mac {
        let document = LogDocument()
        let link: TeamLink
        let transport = FakeN1MMTransport()
        var now = Date(timeIntervalSince1970: 1_790_000_000)
        var name = "Shack Mac"

        init(reachesN1MM: Bool = true, contest: String = "wfd") {
            var clock: (() -> Date)?, called: (() -> String)?
            let transport = transport
            link = TeamLink(
                makeTransport: { SilentTeamTransport() },
                identity: { .init(stationID: "0A", stationName: called!(), transmitter: 0,
                                  otherAddress: "", reachesN1MM: reachesN1MM) },
                localAddresses: { [] }, now: { clock!() }, beatsByItself: false,
                n1mm: N1MMLink(makeTransport: { transport }, now: { clock!() }))
            document.log = ContestLog(partyID: contest)
            document.log.station.callsign = "W5XYZ"
            document.log.sentExchange = contest == "wfd" ? ["class": ["2O"], "section": ["NTX"]] : ["location": ["TX"]]
            document.stationID = "0A"
            clock = { [unowned self] in now }
            called = { [unowned self] in name }
            document.qsoObserver = { [weak self] change in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.link.note(change, in: self.document)
                }
            }
        }

        @discardableResult func share() -> String? {
            link.share(document, host: .init(keep: {}, changed: {}, activity: {
                .init(band: "20m", mode: "CW", frequencyKHz: 14_035, isRunning: true)
            }))
        }

        func log(_ call: String) {
            now += 1
            document.append(qsos: [QSO(
                timestampUTC: now, call: call, band: .m20, modeClass: .cw, rawMode: "CW", freqKHz: 14_035,
                sent: ["rst": "599", "class": "2O", "section": "NTX"],
                rcvd: ["rst": "599", "class": "1H", "section": "KS"])], undoManager: nil)
        }

        /// What it has sent since this was last asked.
        func said(_ command: String, to host: String = N1MM.host) -> [N1MMFrame] {
            let found = transport.sent.filter { $0.host == host && $0.frame.command == command }.map(\.frame)
            transport.sent.removeAll { $0.host == host && $0.frame.command == command }
            return found
        }

        var calls: Set<String> { Set(document.log.qsos.map(\.call)) }
        func row(_ call: String) -> QSO? { document.log.qsos.first { $0.call == call } }
    }

    /// An N1MM station.
    @MainActor private struct N1MM {
        nonisolated static let host = "192.0.2.10"
        let mac: Mac
        var name = "RUN-1"
        var host = N1MM.host
        var contest = "WFD"
        var subtype = ""
        /// The callsign its log is under.
        var call = "W5XYZ"
        private let connection = UUID()

        init(_ mac: Mac, name: String = "RUN-1", host: String = N1MM.host, contest: String = "WFD", subtype: String = "") {
            self.subtype = subtype
            self.mac = mac
            self.name = name
            self.host = host
            self.contest = contest
        }

        func beacon() {
            mac.transport.onEvent?(.heard(N1MMBeacon(
                station: name, address: host, version: "1.0.11545.0", operatorCall: "W1AW").data, host: host))
        }
        func join() {
            connect()
            answer()
        }
        /// As far as the Mac's first question.
        func connect() {
            beacon()
            mac.transport.onEvent?(.linked(host: host))
            say("CONTESTNAME", [name, contest, subtype])
            status()
        }
        /// Another log of its own.
        func opens(_ contest: String, _ subtype: String) {
            say("CONTESTNAME", [name, contest, subtype])
            status()
        }
        /// What it says of itself next, and every few seconds.
        func status(_ entrant: String = "SINGLE-OP", _ transmitters: String = "ONE") {
            say("STATUS", ["703000", "703000", "0", "W1AW", "0", "0", "CW", entrant, transmitters, "VK9W", "1.0.11545.0",
                           "0", "0", "0", "0", "0", "0"])
        }
        /// What the Mac asks is answered: that its copy is right or, with
        /// `sum`, what the station's own contacts come to. A log under another
        /// callsign says so first, and answers all the same.
        func answer(_ sum: String? = nil) {
            var done = 0
            while true {
                let asked = mac.transport.sent.filter { $0.host == host && $0.frame.command == "CHECKSUM" }.map(\.frame)
                guard asked.count > done else { return }
                for question in asked[done...] {
                    if question[4] != call { say("TALK", ["[\(name)] My callsign \(call), yours: \(question[4])"]) }
                    say("CONFIRMED", [question[0], question[1], sum ?? question[2], question[5]])
                }
                done = asked.count
            }
        }
        func say(_ command: String, _ fields: [String]) {
            mac.transport.onEvent?(.received(
                N1MMFrame(station: name, command: command, fields: fields).data, host: host, connection: connection))
        }
        func contact(_ call: String, id: UUID = UUID(), time: String = "2026-09-21 14:00:00",
                     section: String = "EMA") -> N1MMContact {
            var contact = N1MMContact()
            contact.id = id
            contact[.timestamp] = time
            contact[.call] = call
            contact[.freq] = "7034.12"
            contact[.txFreq] = "7034.12"
            contact[.band] = "7"
            contact[.mode] = "CW"
            contact[.contest] = "WFD"
            contact[.sent] = "599"
            contact[.received] = "599"
            contact[.stationPrefix] = "W5XYZ"
            contact[.exchange1] = "3O"
            contact[.section] = section
            contact[.operatorCall] = "W1AW"
            contact[.station] = name
            contact[.isOriginal] = "1"
            contact[.miscText] = "N1MM's own"
            contact[.sentNumber] = "9"
            contact[.points] = "2"
            return contact
        }
        func logs(_ contact: N1MMContact) { say("QSO", [N1MMTime.none] + contact.values) }
    }

    @MainActor
    func testNothingIsOpenedUnlessItIsAskedFor() {
        let mac = Mac(reachesN1MM: false)
        XCTAssertNil(mac.share())
        XCTAssertFalse(mac.transport.isRunning)
        XCTAssertFalse(mac.link.n1mm.isOn)
    }

    @MainActor
    func testAContestWithNoRecordedFormOpensNothingAndSaysSo() {
        let mac = Mac(contest: "a-contest-from-a-file")
        mac.share()
        XCTAssertFalse(mac.transport.isRunning)
        XCTAssertTrue(mac.link.n1mm.isContestUnknown)
    }

    /// "I don't want the connection to be allowed if the validation doesn't pass"
    /// (Tom, 2027-01-01). Its two categories are all it always says of its setup.
    @MainActor
    func testAStationInAnotherCategoryIsKeptOutUntilItIsPutRight() {
        let mac = Mac(), run = N1MM(mac)
        mac.log("W7STU")
        mac.share()
        run.beacon()
        mac.transport.onEvent?(.linked(host: run.host))
        run.say("CHECKSUM", ["2026-09-21 14:00:00", "2026-09-21 15:00:00", "0", "WFD", "W5XYZ", "60", "False", "False"])
        run.say("CONTESTNAME", ["RUN-1", "WFD", ""])
        run.status("MULTI-OP", "ONE")
        mac.link.beat()
        let peer = mac.link.stations.first
        XCTAssertEqual(peer?.problem, "has Operator MULTI-OP, not SINGLE-OP — make them the same, here or in N1MM")
        XCTAssertEqual([peer?.isKeptOut, peer?.needsLook, peer?.isInStep], [true, true, false])
        // N1MM says so of this Mac too, by what it is told.
        XCTAssertEqual(mac.said("STATUS").last.map { Array($0.fields[7...9]) }, ["SINGLE-OP", "ONE", "VK9W"])

        let theirs = run.contact("K1ABC")
        run.logs(theirs)
        mac.log("W8VWX")
        mac.link.beat()
        XCTAssertEqual(mac.calls, ["W7STU", "W8VWX"])
        XCTAssertEqual(mac.transport.sent.map(\.frame.command).filter { !["ECHOREQ", "ECHO", "CONTESTNAME", "STATUS", "LASTQAT"].contains($0) }, [])

        mac.document.log.station.categoryOperator = .multiOp
        mac.link.beat()
        XCTAssertNil(mac.link.stations.first?.problem)
        XCTAssertEqual(mac.link.stations.first?.isKeptOut, false)
        XCTAssertEqual(mac.said("RESYNCQSO").map { $0[2] }, ["W7STU", "W8VWX"], "what it asked before it could be told")
        run.say("RESYNCQSO", [N1MMTime.none] + theirs.values)
        run.answer()
        XCTAssertEqual(mac.calls, ["W7STU", "W8VWX", "K1ABC"])
        XCTAssertEqual(mac.link.stations.first?.isInStep, true)
    }

    /// One that had joined: each has the other's from before, and is given what
    /// it missed, a correction and a deletion too.
    @MainActor
    func testAStationThatChangesItsCategoryIsOutUntilItChangesBack() {
        let mac = Mac(), run = N1MM(mac)
        mac.share()
        mac.log("W7STU"); mac.log("W8VWX")
        run.join()
        run.logs(run.contact("K1ABC"))
        run.status("SINGLE-OP", "UNLIMITED")
        XCTAssertEqual(mac.link.stations.first?.isKeptOut, true)
        mac.transport.sent = []
        mac.document.remove(ids: [mac.row("W7STU")!.id], undoManager: nil)
        mac.log("W9YZA")
        run.say("QSODELETE", ["K1ABC", "2026-09-21 14:00:00"])
        run.say("RESERVENR", ["7", "0"])
        XCTAssertEqual(mac.transport.sent.map(\.frame.command), [])
        XCTAssertEqual(mac.calls, ["W8VWX", "W9YZA", "K1ABC"])
        XCTAssertEqual(mac.link.n1mm.heldSerials, [])
        run.status()
        run.answer()
        XCTAssertEqual(mac.said("QSODELETE").map { $0[0] }, ["W7STU"])
        XCTAssertEqual(mac.said("RESYNCQSO").map { $0[2] }, ["W9YZA"], "not what it has had")
        XCTAssertEqual(mac.link.stations.first?.isKeptOut, false)
    }

    /// A new Texas State Parks log in N1MM, beside a club's Mac.
    @MainActor
    func testTexasParksConnectsWithN1MMAsItComesAndSetsOffNoWarning() {
        let mac = Mac(contest: "tspota"), run = N1MM(mac, contest: "TX-PARKS")
        mac.document.log.station.categoryOperator = .multiOp
        mac.document.log.station.categoryTransmitter = .unlimited
        mac.share()
        run.connect()
        for entrant in ["SINGLE-OP-ASSISTED", "MULTI-MULTI"] {
            mac.transport.sent = []
            run.status(entrant)
            mac.link.beat()
            XCTAssertEqual(mac.link.stations.first?.isKeptOut, false)
            XCTAssertNil(mac.link.stations.first?.problem)
            XCTAssertEqual(mac.said("STATUS").last.map { [$0[7], $0[8]] }, [entrant, "ONE"], "N1MM warns of any other word")
        }
        run.status("SINGLE-OP")
        mac.link.beat()
        XCTAssertEqual(mac.link.stations.first?.isKeptOut, true)
        XCTAssertEqual(mac.said("STATUS").last.map { [$0[7], $0[8]] }, ["MULTI-OP", "ONE"])
    }

    /// Seen 2027-01-01 with 1.0.11437 and 1.0.11545 on one network: the Mac said
    /// whichever it had heard last, and N1MM warned of it each time.
    @MainActor
    func testTheMacGoesByOneVersionAndAStationWithAnotherIsNotConnected() {
        let mac = Mac(), first = N1MM(mac), second = N1MM(mac, name: "RUN-2", host: "192.0.2.11")
        func heard(_ station: N1MM, _ version: String) {
            mac.transport.onEvent?(.heard(N1MMBeacon(
                station: station.name, address: station.host, version: version, operatorCall: "").data, host: station.host))
        }
        func row(_ name: String) -> TeamLink.Peer? { mac.link.stations.first { $0.name == name } }
        mac.share()
        first.join()
        mac.transport.beacons = []
        heard(second, "1.0.11437.0")
        heard(first, "1.0.11545.0")
        heard(second, "1.0.11437.0")
        mac.link.beat()
        XCTAssertEqual(Set(mac.transport.beacons.map(\.version)), ["1.0.11545.0"])
        XCTAssertEqual(mac.transport.linked, [first.host])
        XCTAssertEqual(Set(mac.said("STATUS").map { $0[10] }), ["1.0.11545.0"], "the one N1MM keeps contacts by")
        XCTAssertEqual(mac.said("STATUS", to: second.host), [])
        XCTAssertEqual(row("RUN-2")?.problem, "runs N1MM 1.0.11437.0, not 1.0.11545.0 — put one version on every N1MM computer")
        XCTAssertEqual([row("RUN-2")?.isKeptOut, row("RUN-1")?.isKeptOut], [true, false])
        XCTAssertNil(row("RUN-2")?.lostAt)
        mac.log("W7STU")
        XCTAssertEqual(mac.said("QSO", to: second.host), [])

        // Two to one, and it goes by theirs. Updated, they are all connected.
        heard(N1MM(mac, name: "RUN-3", host: "192.0.2.12"), "1.0.11437.0")
        XCTAssertEqual(mac.transport.linked, [second.host, "192.0.2.12"])
        XCTAssertEqual(row("RUN-1")?.isKeptOut, true)
        heard(first, "1.0.11437.0")
        XCTAssertEqual(mac.transport.linked, [first.host, second.host, "192.0.2.12"])
        XCTAssertEqual(row("RUN-1")?.isKeptOut, false)
    }

    /// N1MM takes two computers of one name for one that has moved.
    @MainActor
    func testAnN1MMComputerWithThisMacsNameIsPointedOut() {
        let mac = Mac()
        mac.share()
        N1MM(mac, name: "SHACK-MAC").beacon()
        XCTAssertEqual(mac.link.n1mm.trouble?.hasPrefix("An N1MM computer is also called SHACK-MAC"), true)
        XCTAssertTrue(mac.link.stations.isEmpty)
        mac.now += 61
        mac.link.beat()
        XCTAssertNil(mac.link.n1mm.trouble)
    }

    /// Out of state here and in state there, and the list showed a plain check
    /// (Tom, 2027-01-01).
    @MainActor
    func testAContactThatEarnsNothingHereShowsTheOtherSide() {
        let mac = Mac(contest: "ksqp")
        mac.document.log.myLocation = .outOfState(location: "TX")
        mac.share()
        let run = N1MM(mac, contest: "QSOPARTY", subtype: "KS")
        run.join()
        func logs(_ call: String, _ place: String, points: String) {
            mac.now += 1
            var contact = run.contact(call, time: N1MMTime.text(mac.now))
            contact[.contest] = "QSOPARTY"
            contact[.exchange1] = place
            contact[.section] = place == "JOH" ? "KS" : place
            contact[.points] = points
            run.logs(contact)
            mac.link.beat()
        }
        logs("W0AAA", "JOH", points: "3")
        XCTAssertNil(mac.link.stations.first?.difference, "both sides work Kansas")
        XCTAssertEqual(mac.link.stations.first?.unsaid, "sends TX; Assisted NON-ASSISTED; Power LOW; Station FIXED")
        logs("K5AAA", "TX", points: "0")
        XCTAssertNil(mac.link.stations.first?.difference, "no points there either")
        logs("K5CCW", "TX", points: "3")
        XCTAssertEqual(mac.link.stations.first?.difference?.hasPrefix("has points for K5CCW in TX, which earns none"), true)
        mac.document.log.myLocation = .inState(counties: ["GOV"])
        mac.link.beat()
        XCTAssertNil(mac.link.stations.first?.difference)
    }

    /// KIN in N1MM's own contact, as one came on 2027-01-01. It is not taken until
    /// the two agree, and then it is, and kept as what was sent.
    @MainActor
    func testAStationInAnotherCountyIsKeptOut() {
        let mac = Mac(contest: "ksqp")
        mac.document.log.myLocation = .inState(counties: ["GOV"])
        mac.share()
        let run = N1MM(mac, contest: "QSOPARTY", subtype: "KS")
        run.join()
        func contact(_ call: String, from place: String) -> N1MMContact {
            mac.now += 1
            var contact = run.contact(call, time: N1MMTime.text(mac.now))
            contact[.contest] = "QSOPARTY"
            contact[.exchange1] = "TX"
            contact[.section] = "TX"
            contact[.roverLocation] = place
            return contact
        }
        let before = [contact("K5AAA", from: " "), contact("K5CCC", from: "NOWHERE")]
        before.forEach(run.logs)
        XCTAssertEqual(mac.row("K5AAA")?.sent["location"], "GOV", "it does not say, so this Mac's")
        XCTAssertEqual(mac.row("K5CCC")?.sent["location"], "GOV")
        XCTAssertNil(mac.link.stations.first?.problem)

        let first = contact("KD2KW", from: "KIN")
        run.logs(first)
        mac.link.beat()
        XCTAssertNil(mac.row("KD2KW"))
        XCTAssertEqual(mac.link.stations.first?.problem, "sends KIN, not GOV — make them the same, here or in N1MM")
        XCTAssertEqual(mac.link.stations.first?.unsaid, "Assisted NON-ASSISTED; Power LOW; Station FIXED")
        mac.document.log.myLocation = .inState(counties: ["KIN"])
        mac.link.beat()
        XCTAssertNil(mac.link.stations.first?.problem)
        for contact in before + [first] { run.say("RESYNCQSO", [N1MMTime.none] + contact.values) }
        run.answer()
        XCTAssertEqual(mac.row("KD2KW")?.sent["location"], "KIN")

        // Corrected here, and then another field in N1MM: the correction stands.
        var row = mac.row("KD2KW")!
        row.sent["location"] = "SHA"
        mac.document.update(qso: row, undoManager: nil)
        var edited = first
        edited[.section] = "OK"
        edited[.exchange1] = "OK"
        run.say("REEDITQSO", [first[.timestamp], first[.call]] + edited.values)
        XCTAssertEqual(mac.row("KD2KW")?.rcvd["location"], "OK")
        XCTAssertEqual(mac.row("KD2KW")?.sent["location"], "SHA")

        // A mobile moves on: what N1MM sent from the last county says nothing of
        // this one. Its next contact does.
        mac.document.log.myLocation = .inState(counties: ["SHA"])
        mac.link.beat()
        XCTAssertNil(mac.link.stations.first?.problem)
        run.say("RESYNCQSO", [N1MMTime.none] + first.values)
        XCTAssertNil(mac.link.stations.first?.problem, "where it was")
        run.logs(contact("K5DDD", from: "KIN"))
        XCTAssertEqual(mac.link.stations.first?.isKeptOut, true)
        mac.document.log.myLocation = .inState(counties: ["GOV"])
        mac.link.beat()
        XCTAssertEqual(mac.link.stations.first?.isKeptOut, true, "a slip is not cured by another")
        run.logs(contact("K5EEE", from: "GOV"))
        XCTAssertEqual(mac.link.stations.first?.isKeptOut, false)
    }

    /// What it broadcasts of its setup settles it, whichever the side.
    @MainActor
    func testWhatN1MMBroadcastsOfItsSetupIsCompared() {
        let mac = Mac(contest: "ksqp")
        mac.document.log.myLocation = .inState(counties: ["GOV"])
        mac.share()
        let run = N1MM(mac, contest: "QSOPARTY", subtype: "KS")
        run.join()
        func broadcast(_ text: String) {
            mac.transport.onEvent?(.heard(Data(text.utf8), host: N1MM.host))
            mac.link.beat()
        }
        func contact(_ sent: String, call: String = "W5XYZ") -> String {
            "<?xml version=\"1.0\"?><contactinfo><mycall>\(call)</mycall><SentExchange>\(sent)</SentExchange></contactinfo>"
        }
        broadcast(contact("KIN", call: "W0BH"))
        XCTAssertNil(mac.link.stations.first?.problem, "another station's")
        broadcast(contact("KIN"))
        XCTAssertEqual(mac.link.stations.first?.problem?.hasPrefix("sends KIN, not GOV"), true)
        XCTAssertEqual(mac.link.stations.first?.unsaid.isEmpty, false)
        broadcast(contact("GOV"))
        broadcast("<dynamicresults><call>W5XYZ</call><class power=\"HIGH\" assisted=\"NON-ASSISTED\" bands=\"ALL\"></class></dynamicresults>")
        XCTAssertEqual(mac.link.stations.first?.problem, "has Power HIGH, not LOW — make them the same, here or in N1MM")
        XCTAssertEqual(mac.link.stations.first?.unsaid, "")
    }

    /// N1MM stations connect only to their own version, so a Mac says theirs.
    @MainActor
    func testTheMacSaysNothingUntilItHearsAVersionThenSaysThatOne() {
        let mac = Mac()
        mac.share()
        mac.link.beat()
        XCTAssertTrue(mac.transport.beacons.isEmpty)
        N1MM(mac).beacon()
        XCTAssertEqual(mac.transport.beacons.last?.version, "1.0.11545.0")
        XCTAssertEqual(mac.transport.beacons.last?.station, "SHACK-MAC")
        XCTAssertEqual(mac.transport.linked, [N1MM.host])
    }

    /// Its own broadcast comes back to it, and a teammate's Mac has the log
    /// already.
    @MainActor
    func testMacsAreNotTakenForN1MMStations() throws {
        let mac = Mac()
        mac.share()
        N1MM(mac).beacon()
        let own = try XCTUnwrap(mac.transport.beacons.last)
        var other = own
        other.station = "ANOTHER-MAC"
        for beacon in [own, other] { mac.transport.onEvent?(.heard(beacon.data, host: "192.0.2.77")) }
        XCTAssertEqual(mac.transport.linked, [N1MM.host])
        XCTAssertEqual(mac.link.stations.map(\.name), ["RUN-1"])
    }

    @MainActor
    func testAContactLoggedThereArrivesHere() throws {
        let mac = Mac(), station = N1MM(mac)
        mac.share()
        station.join()
        let contact = station.contact("K1ABC")
        station.logs(contact)
        let row = try XCTUnwrap(mac.row("K1ABC"))
        XCTAssertEqual(row.id, contact.id)
        XCTAssertEqual(row.band, .m40)
        XCTAssertEqual(row.freqKHz, 7034)
        XCTAssertEqual(row.rcvd["class"], "3O")
        XCTAssertEqual(row.rcvd["section"], "EMA")
        XCTAssertEqual(row.sent["section"], "NTX")
        XCTAssertEqual(row.loggedBy, "RUN-1")
        XCTAssertEqual(row.operatorCall, "W1AW")
        XCTAssertNotNil(mac.document.teamLedger?.live[row.id], "and goes on to the team's other Macs")
        station.logs(contact)
        XCTAssertEqual(mac.document.log.qsos.count, 1, "told twice, logged once")
        XCTAssertTrue(mac.said("QSO").isEmpty, "never told back to N1MM")
    }

    @MainActor
    func testAContactLoggedHereIsToldThere() throws {
        let mac = Mac(), station = N1MM(mac)
        mac.share()
        station.join()
        mac.log("W7STU")
        let frame = try XCTUnwrap(mac.said("QSO").first)
        XCTAssertEqual(frame[0], N1MMTime.none)
        let contact = try XCTUnwrap(N1MMContact(fields: Array(frame.fields.dropFirst())))
        XCTAssertEqual(contact[.call], "W7STU")
        XCTAssertEqual(contact.id, mac.row("W7STU")?.id)
        XCTAssertEqual(contact[.section], "KS")
        XCTAssertEqual(contact[.exchange1], "1H")
        XCTAssertEqual(contact[.station], "SHACK-MAC")
        XCTAssertEqual(contact[.stationPrefix], "W5XYZ")
    }

    @MainActor
    func testAnEditThereAndAnEditHere() throws {
        let mac = Mac(), station = N1MM(mac)
        mac.share()
        station.join()
        var contact = station.contact("K1ABC")
        station.logs(contact)
        contact[.call] = "K1ABD"
        station.say("REEDITQSO", [contact[.timestamp], "K1ABC"] + contact.values)
        XCTAssertEqual(mac.calls, ["K1ABD"])
        XCTAssertTrue(mac.said("REEDITQSO").isEmpty)

        var row = try XCTUnwrap(mac.row("K1ABD"))
        row.rcvd["section"] = "WMA"
        mac.document.update(qso: row, undoManager: nil)
        let frame = try XCTUnwrap(mac.said("REEDITQSO").first)
        XCTAssertEqual(Array(frame.fields.prefix(2)), [contact[.timestamp], "K1ABD"])
        let told = try XCTUnwrap(N1MMContact(fields: Array(frame.fields.dropFirst(2))))
        XCTAssertEqual(told[.section], "WMA")
        XCTAssertEqual(told[.station], "RUN-1", "it is still that station's contact")
        XCTAssertEqual(told[.isOriginal], "0")
        XCTAssertEqual(told[.miscText], "N1MM's own", "what this app has no use for goes back as it came")
        XCTAssertEqual(told[.freq], "7034.12")
        // Seen 2026-12-31: N1MM stores what it is sent, so 0 here cost the
        // contact its points.
        XCTAssertEqual(told[.sentNumber], "9")
        XCTAssertEqual(told[.points], "2")
        row.band = .m20
        row.freqKHz = 14_034
        mac.document.update(qso: row, undoManager: nil)
        XCTAssertEqual(mac.said("REEDITQSO").first?[2 + N1MMContact.Field.points.rawValue], "0",
                       "worked out again once the band changes")
    }

    /// An N1MM station takes no notice of a deletion by anybody but the
    /// contact's keeper (seen 2026-12-31), so the log here keeps it too.
    @MainActor
    func testOnlyItsKeeperCanDeleteAContact() throws {
        let mac = Mac(), station = N1MM(mac), other = N1MM(mac, name: "RUN-2", host: "192.0.2.11")
        mac.share()
        station.join()
        other.join()
        let contact = station.contact("K1ABC")
        station.logs(contact)
        mac.log("W7STU")
        let row = try XCTUnwrap(mac.row("K1ABC"))
        XCTAssertEqual(mac.link.keeperElsewhere(of: row, in: mac.document), "RUN-1")
        XCTAssertNil(mac.link.keeperElsewhere(of: try XCTUnwrap(mac.row("W7STU")), in: mac.document))
        other.say("QSODELETE", ["K1ABC", contact[.timestamp]])
        XCTAssertEqual(mac.calls, ["K1ABC", "W7STU"])
        // Past the window's own refusal, as from a Mac that is not on N1MM's network.
        mac.document.remove(ids: [row.id], undoManager: nil)
        XCTAssertEqual(mac.document.log.qsos.filter { $0.id == row.id }.count, 1)
        XCTAssertTrue(mac.said("QSODELETE").isEmpty)
        station.say("QSODELETE", ["K1ABC", contact[.timestamp]])
        XCTAssertEqual(mac.calls, ["W7STU"])
    }

    /// A station that has met this Mac before asks for what it lacks at once,
    /// before it has said what contest it is in (recorded 2026-12-31).
    @MainActor
    func testAStationsFirstQuestionIsAnswered() {
        let mac = Mac(), station = N1MM(mac)
        mac.log("W7STU")
        mac.share()
        station.beacon()
        mac.transport.onEvent?(.linked(host: station.host))
        let start = N1MMTime.text(mac.now.addingTimeInterval(-60)), end = N1MMTime.text(mac.now)
        station.say("CHECKSUM", [start, end, "0", "WFD", "K1XYZ", "18", "False", "False"])
        station.say("CHECKSUM", [start, end, "0", "ARRL-10", "W5XYZ", "18", "False", "False"])
        station.say("CHECKSUM", [start, end, "0", "WFD", "W5XYZ", "18", "False", "False"])
        XCTAssertTrue(mac.said("RESYNCQSO").isEmpty, "not before it has said how it is set up")
        station.opens("WFD", "")
        let rows = mac.said("RESYNCQSO").compactMap { N1MMContact(fields: Array($0.fields.dropFirst())) }
        XCTAssertEqual(rows.map { $0[.call] }, ["W7STU"])
        XCTAssertEqual(mac.said("DELETEQS").map { Array($0.fields.prefix(3)) }, [[start, "SHACK-MAC", "18"]])
        station.say("CHECKSUM", ["2026-01-01 00:00:00", end, "123", "WFD", "W5XYZ", "60", "False", "False"])
        XCTAssertTrue(mac.said("DELETEQS").isEmpty, "nothing is cleared that has nothing to take its place")
        XCTAssertEqual(mac.said("CONFIRMED").prefix(1).map { Array($0.fields.prefix(4)) }, [[start, end, N1MMChecksum.text(of: rows), "18"]])
        station.say("CHECKSUM", [start, end, N1MMChecksum.text(of: rows), "WFD", "W5XYZ", "18", "False", "False"])
        XCTAssertTrue(mac.said("RESYNCQSO").isEmpty, "nothing is sent twice")
    }

    /// A number is said to be taken before it is sent, a station that comes
    /// later is told of it too, and one an N1MM station has taken is left to it.
    @MainActor
    func testANumberIsTakenBeforeItIsSent() {
        let mac = Mac(contest: "vaqp")
        let first = N1MM(mac, contest: "QSOPARTY", subtype: "VA")
        let second = N1MM(mac, name: "RUN-2", host: "192.0.2.11", contest: "QSOPARTY", subtype: "VA")
        mac.share()
        first.join()
        XCTAssertEqual(mac.link.serial(logNext: 1, isInUse: true, in: mac.document), 1)
        XCTAssertEqual(mac.said("RESERVENR").map { $0[0] }, ["1"])
        second.join()
        XCTAssertEqual(mac.said("RESERVENR", to: second.host).map { $0[0] }, ["1"], "it came later")
        XCTAssertEqual(mac.said("RESERVENR"), [], "told already")

        first.say("RESERVENR", ["2", "1403500"])
        XCTAssertEqual(mac.link.serial(logNext: 2, isInUse: false, in: mac.document), 3)
        XCTAssertEqual(mac.said("REJECTNR").map { $0[0] }, ["1"])
        XCTAssertEqual(mac.said("RESERVENR").map { $0[0] }, ["3"])
    }

    /// A station that lost its network is reached before it has reached back,
    /// and answers nothing until then (seen 2026-12-31).
    @MainActor
    func testAReturningStationIsAskedOnceItCanAnswerAndAskedAgainIfItDoesNot() {
        let mac = Mac(), station = N1MM(mac)
        mac.share()
        station.join()
        mac.transport.onEvent?(.unlinked(host: station.host))
        mac.transport.sent = []
        mac.transport.onEvent?(.linked(host: station.host))
        XCTAssertTrue(mac.said("CHECKSUM").isEmpty)
        station.opens("WFD", "")
        XCTAssertEqual(mac.said("CHECKSUM").count, 1)
        for _ in 0..<5 {
            mac.now += 5
            station.say("ECHO", ["2026-09-21", "09:00:00"])
            mac.link.beat()
        }
        XCTAssertEqual(mac.said("CHECKSUM").count, 1)
    }

    /// Deleted at its station while this Mac was away: nothing says so but the
    /// station's own list, and the operator here decides.
    @MainActor
    func testAContactItsStationNoLongerHasCanBeDeletedHere() throws {
        let mac = Mac(), station = N1MM(mac)
        mac.share()
        station.join()
        station.logs(station.contact("K1ABC"))
        mac.transport.onEvent?(.unlinked(host: station.host))
        mac.transport.sent = []
        station.connect()
        let asked = try XCTUnwrap(mac.said("CHECKSUM").last)
        station.say("CONFIRMED", [asked[0], asked[1], "0", asked[5]])
        let row = try XCTUnwrap(mac.row("K1ABC"))
        XCTAssertNil(mac.link.keeperElsewhere(of: row, in: mac.document))
        mac.document.remove(ids: [row.id], undoManager: nil)
        XCTAssertTrue(mac.calls.isEmpty)
        mac.link.beat()
        let again = try XCTUnwrap(mac.said("CHECKSUM").last, "it is asked again")
        XCTAssertEqual(again[2], "0")
        station.say("CONFIRMED", [again[0], again[1], "0", again[5]])
        XCTAssertNil(mac.link.stations.first?.problem)
        XCTAssertEqual(mac.link.stations.first?.isInStep, true)
    }

    /// A station can drop its end of the connection and leave this Mac's open
    /// (seen 2026-12-31): it goes on talking, and answers nothing.
    @MainActor
    func testAStationThatStopsAnsweringIsConnectedToAgain() {
        let mac = Mac(), station = N1MM(mac)
        mac.share()
        station.join()
        for _ in 0..<4 {
            mac.now += 5
            station.say("ECHO", ["2026-09-21", "09:00:00"])
            mac.link.beat()
        }
        mac.transport.sent = []
        for _ in 0..<5 {
            mac.now += 5
            station.say("FREQ", ["703400"])
            mac.link.beat()
        }
        XCTAssertTrue(mac.transport.linked.contains(station.host))
        mac.transport.onEvent?(.linked(host: station.host))
        XCTAssertEqual(mac.said("LASTQAT").count, 1, "it says hello again")
    }

    @MainActor
    func testADeletionThereAndADeletionHere() throws {
        let mac = Mac(), station = N1MM(mac)
        mac.share()
        station.join()
        let contact = station.contact("K1ABC")
        station.logs(contact)
        station.say("QSODELETE", ["K1ABC", contact[.timestamp]])
        XCTAssertTrue(mac.calls.isEmpty)
        XCTAssertTrue(mac.said("QSODELETE").isEmpty)

        mac.log("W7STU")
        let row = try XCTUnwrap(mac.row("W7STU"))
        mac.document.remove(ids: [row.id], undoManager: nil)
        XCTAssertEqual(mac.said("QSODELETE").first?.fields.prefix(2), ["W7STU", N1MMTime.text(row.timestampUTC)])
    }

    /// What was logged on both sides before they met.
    @MainActor
    func testJoiningHandsOverThisMacsContactsAndAsksForTheirs() throws {
        let mac = Mac(), station = N1MM(mac)
        mac.log("W7STU")
        mac.share()
        station.connect()
        XCTAssertEqual(mac.said("RESYNCQSO"), [], "its log may be another one")
        let asked = try XCTUnwrap(mac.said("CHECKSUM").first)
        XCTAssertEqual(asked[3], "WFD")
        XCTAssertEqual(asked[4], "W5XYZ")
        let theirs = station.contact("K1ABC")
        station.say("DELETEQS", [asked[0], "RUN-1", asked[5]])
        station.say("RESYNCQSO", [N1MMTime.none] + theirs.values)
        station.say("CONFIRMED", [asked[0], asked[1], N1MMChecksum.text(of: [theirs]), asked[5]])
        XCTAssertEqual(mac.calls, ["W7STU", "K1ABC"])
        XCTAssertEqual(mac.said("RESYNCQSO").map { $0[2] }, ["W7STU"])
        XCTAssertEqual(mac.link.stations.map(\.isInStep), [true])
    }

    /// A station that comes back with an empty database, and this Mac with an
    /// empty log: neither takes anything from the other.
    @MainActor
    func testCatchingUpNeverTakesContactsAway() {
        let mac = Mac(), station = N1MM(mac)
        mac.share()
        station.join()
        station.logs(station.contact("K1ABC"))
        station.say("DELETEQS", ["2026-09-01 00:00:00", "RUN-1", "99999"])
        station.say("CONFIRMED", ["2026-09-01 00:00:00", "2026-10-01 00:00:00", "0", "99999"])
        XCTAssertEqual(mac.calls, ["K1ABC"])
        mac.transport.onEvent?(.unlinked(host: station.host))
        station.connect()
        let asked = mac.said("CHECKSUM").last
        station.say("CONFIRMED", [asked?[0] ?? "", asked?[1] ?? "", "0", asked?[5] ?? ""])
        XCTAssertEqual(mac.calls, ["K1ABC"])
        XCTAssertEqual(mac.link.stations.first?.problem, "no longer has 1 of its contacts that are in this log")
        station.say("CHECKSUM", ["2026-09-01 00:00:00", "2026-10-01 00:00:00", "5", "WFD", "W5XYZ", "99999", "False", "False"])
        XCTAssertTrue(mac.said("DELETEQS").isEmpty)
        XCTAssertEqual(mac.said("CONFIRMED").count, 1)
    }

    @MainActor
    func testAnotherContestOrAnotherCallIsLeftAlone() {
        let mac = Mac(), station = N1MM(mac, contest: "FD")
        mac.log("W7STU")
        mac.share()
        station.join()
        XCTAssertTrue(mac.said("RESYNCQSO").isEmpty)
        XCTAssertTrue(mac.said("CHECKSUM").isEmpty)
        XCTAssertEqual(mac.link.stations.first?.problem, "is in FD, not WFD")

        let other = N1MM(mac, name: "RUN-2", host: "192.0.2.11")
        other.join()
        var contact = other.contact("K1ABC")
        contact[.stationPrefix] = "W0BH"
        other.logs(contact)
        XCTAssertEqual(mac.calls, ["W7STU"])
        XCTAssertEqual(mac.link.stations.last?.problem, "is logging as W0BH, not W5XYZ")
    }

    /// Two years' logs of one contest are not one log.
    @MainActor
    func testContactsFromAnotherYearAreLeftAlone() {
        let mac = Mac(), station = N1MM(mac)
        mac.log("W7STU")
        mac.share()
        station.join()
        station.logs(station.contact("K1ABC", time: "2025-09-21 14:00:00"))
        XCTAssertEqual(mac.calls, ["W7STU"])
        XCTAssertNotNil(mac.link.stations.first?.problem)
    }

    /// What each station missed is told to it when it returns, and only to it.
    @MainActor
    func testChangesMadeWhileAStationWasAwayAreToldOnItsReturn() throws {
        let mac = Mac(), station = N1MM(mac), other = N1MM(mac, name: "RUN-2", host: "192.0.2.11")
        mac.share()
        mac.log("W7STU")
        mac.log("W8VWX")
        station.join()
        other.join()
        station.say("DISCONNECT_ME", [])
        mac.transport.sent = []
        mac.document.remove(ids: [try XCTUnwrap(mac.row("W7STU")).id], undoManager: nil)
        var row = try XCTUnwrap(mac.row("W8VWX"))
        row.call = "W8VWY"
        mac.document.update(qso: row, undoManager: nil)
        mac.log("W9YZA")
        row = try XCTUnwrap(mac.row("W9YZA"))
        row.call = "W9YZB"
        mac.document.update(qso: row, undoManager: nil)
        XCTAssertEqual(mac.transport.sent.filter { $0.host == other.host }.map(\.frame.command),
                       ["QSODELETE", "REEDITQSO", "QSO", "REEDITQSO"])
        XCTAssertTrue(mac.transport.sent.filter { $0.host == station.host }.isEmpty)
        mac.transport.sent = []
        station.join()
        XCTAssertEqual(mac.transport.sent.map(\.frame.command).filter { !["LASTQAT", "ECHOREQ", "CONTESTNAME"].contains($0) },
                       ["CHECKSUM", "QSODELETE", "REEDITQSO", "RESYNCQSO", "CONFIRMED", "CHECKSUM"])
        XCTAssertEqual(mac.said("RESYNCQSO").map { $0[2] }, ["W9YZB"], "and not what it had")
        XCTAssertEqual(mac.said("REEDITQSO").first?[1], "W8VWX")
    }

    /// A contact edited here while its station was away is put right there
    /// before that station's own copy is asked for.
    @MainActor
    func testAnEditMadeWhileItsStationWasAwayWaitsForIt() throws {
        let mac = Mac(), station = N1MM(mac)
        mac.share()
        station.join()
        station.logs(station.contact("K1ABC"))
        mac.transport.onEvent?(.unlinked(host: station.host))
        var row = try XCTUnwrap(mac.row("K1ABC"))
        row.call = "K1ABD"
        mac.document.update(qso: row, undoManager: nil)
        mac.transport.sent = []
        station.connect()
        let first = try XCTUnwrap(mac.transport.sent.last { $0.frame.command == "CHECKSUM" }?.frame)
        XCTAssertGreaterThan(first[0], N1MMTime.text(mac.now), "about no contacts: only whose log it is")
        station.answer()
        let order = mac.transport.sent.map(\.frame.command).filter { ["REEDITQSO", "CHECKSUM"].contains($0) }
        XCTAssertEqual(order, ["CHECKSUM", "REEDITQSO", "CHECKSUM"])
        XCTAssertEqual(mac.said("REEDITQSO").first?[1], "K1ABC", "named as that station still has it")
    }

    /// RUN-1 is away while its contact is corrected here. When it returns it
    /// catches RUN-2 up with its old copy, so RUN-2 is told again.
    @MainActor
    func testACorrectionIsRepeatedOnceItsStationIsBack() throws {
        let mac = Mac(), station = N1MM(mac), other = N1MM(mac, name: "RUN-2", host: "192.0.2.11")
        mac.share()
        station.join()
        other.join()
        station.logs(station.contact("K1ABC"))
        mac.transport.onEvent?(.unlinked(host: station.host))
        var row = try XCTUnwrap(mac.row("K1ABC"))
        row.rcvd["section"] = "WMA"
        mac.document.update(qso: row, undoManager: nil)
        XCTAssertEqual(mac.said("REEDITQSO", to: other.host).count, 1)
        station.join()
        XCTAssertEqual(mac.said("REEDITQSO").count, 1)
        for _ in 0..<8 {
            mac.now += 5
            for each in [station, other] { each.say("ECHO", ["2026-09-21", "09:00:00"]) }
            mac.link.beat()
        }
        let again = mac.said("REEDITQSO", to: other.host)
        XCTAssertEqual(again.count, 1)
        XCTAssertEqual(again.first?[2 + N1MMContact.Field.section.rawValue], "WMA")
        XCTAssertTrue(mac.said("REEDITQSO").isEmpty)
    }

    @MainActor
    func testAStationThatGoesQuietIsMissing() {
        let mac = Mac(), station = N1MM(mac)
        mac.share()
        station.join()
        mac.link.beat()
        XCTAssertNil(mac.link.stations.first?.lostAt)
        mac.now += 30
        mac.link.beat()
        XCTAssertNotNil(mac.link.stations.first?.lostAt)
        mac.link.forget(mac.link.stations[0])
        XCTAssertTrue(mac.link.stations.isEmpty)
    }

    /// After a Mac has quit and come back, N1MM can take 23 seconds to connect
    /// to it again (measured 2026-12-31), and answers nothing until it has.
    @MainActor
    func testAStationThatHasYetToConnectBackIsGivenTime() {
        let mac = Mac(), station = N1MM(mac)
        mac.share()
        station.beacon()
        mac.transport.onEvent?(.linked(host: station.host))
        mac.now += 25
        mac.link.beat()
        XCTAssertEqual(mac.transport.unlinks, 0)
        XCTAssertNil(mac.link.stations.first?.lostAt, "catching up, not missing")
        station.say("QSONRS", ["WFD"])
        mac.now += 15
        mac.link.beat()
        XCTAssertEqual(mac.transport.unlinks, 0, "counted from when it could answer")
        mac.now += 10
        mac.link.beat()
        XCTAssertEqual(mac.transport.unlinks, 1, "it speaks and does not answer")

        mac.transport.onEvent?(.linked(host: station.host))
        mac.now += 45
        mac.link.beat()
        XCTAssertEqual(mac.transport.unlinks, 2, "it never connected back")
    }

    /// Its clock, whatever time zone it is in.
    @MainActor
    func testAStationsClockIsCompared() throws {
        let mac = Mac(), station = N1MM(mac)
        mac.share()
        station.join()
        let there = N1MMTime.text(mac.now.addingTimeInterval(-6 * 3600 + 7)).split(separator: " ").map(String.init)
        station.say("ECHOREQ", there)
        XCTAssertEqual(try XCTUnwrap(mac.link.stations.first?.clockOffset), 7, accuracy: 1)
        XCTAssertEqual(mac.said("ECHO").first?.fields.prefix(2), there[...])
    }

    /// As N1MM leaves: it closes its connections and says nothing. Told
    /// DISCONNECT_ME as well, N1MM once crashed (2026-12-31).
    @MainActor
    func testLeavingOnlyClosesTheConnections() {
        let mac = Mac(contest: "vaqp"), station = N1MM(mac, contest: "QSOPARTY", subtype: "VA")
        mac.share()
        station.join()
        XCTAssertEqual(mac.link.serial(logNext: 1, isInUse: false, in: mac.document), 1)
        mac.transport.sent = []
        mac.link.unshare(mac.document)
        XCTAssertEqual(mac.transport.sent.map(\.frame.command), ["REJECTNR"], "its number is free again")
        XCTAssertFalse(mac.transport.isRunning)
        XCTAssertFalse(mac.link.n1mm.isOn)
    }

    /// N1MM stays connected while its contest changes, and so does the Mac.
    @MainActor
    func testTheConnectionsStayUpWhileTheContestChanges() {
        let mac = Mac(), station = N1MM(mac)
        mac.share()
        station.join()
        station.logs(station.contact("K1ABC"))
        let stops = mac.transport.stops
        mac.transport.sent = []

        mac.document.log = ContestLog(partyID: "vaqp")
        mac.document.log.station.callsign = "W5XYZ"
        mac.link.identityChanged()
        XCTAssertEqual(mac.transport.stops, stops)
        XCTAssertEqual(mac.said("CONTESTNAME").first?.fields.prefix(3), ["SHACK-MAC", "QSOPARTY", "VA"])
        XCTAssertEqual(mac.said("CHECKSUM"), [], "the station is still in the other contest")
        XCTAssertNotNil(mac.link.stations.first?.problem)

        station.opens("QSOPARTY", "VA")
        XCTAssertEqual(mac.said("CHECKSUM").first?[3], "QSOPARTY")
        XCTAssertNil(mac.link.stations.first?.problem)
        XCTAssertEqual(mac.transport.stops, stops)
    }

    /// The same when the operator opens another log and shares that one.
    @MainActor
    func testTheConnectionsStayUpWhenAnotherLogIsShared() {
        let mac = Mac(), station = N1MM(mac), other = LogDocument()
        mac.share()
        station.join()
        let stops = mac.transport.stops
        mac.transport.sent = []
        other.log = ContestLog(partyID: "vaqp")
        other.log.station.callsign = "W5XYZ"
        XCTAssertNil(mac.link.share(other, host: .init(keep: {}, changed: {}, activity: { .init() }), takingOver: true))
        XCTAssertEqual(mac.transport.stops, stops)
        XCTAssertEqual(mac.said("CONTESTNAME").first?[1], "QSOPARTY")

        other.log = ContestLog(partyID: "no-such-contest")
        mac.link.identityChanged()
        XCTAssertFalse(mac.transport.isRunning, "N1MM has no name for that one")
    }

    /// Under another name it is another station to N1MM.
    @MainActor
    func testARenamedMacConnectsAgain() {
        let mac = Mac(), station = N1MM(mac)
        mac.share()
        station.join()
        let stops = mac.transport.stops
        mac.name = "Barn Mac"
        mac.link.identityChanged()
        XCTAssertGreaterThan(mac.transport.stops, stops)
        XCTAssertTrue(mac.transport.isRunning)
    }

    /// A station that opens another log and comes back never disconnects. It
    /// is told what it missed all the same.
    @MainActor
    func testAStationBackFromAnotherContestIsToldWhatItMissed() throws {
        let mac = Mac(), station = N1MM(mac)
        mac.share()
        mac.log("W7STU")
        station.join()
        station.opens("ARRLRTTY", "")
        mac.transport.sent = []
        mac.document.remove(ids: [try XCTUnwrap(mac.row("W7STU")).id], undoManager: nil)
        mac.log("W8VWX")
        XCTAssertEqual(mac.transport.sent.count, 0)
        station.opens("WFD", "")
        station.answer()
        XCTAssertEqual(mac.transport.sent.map(\.frame.command), ["CHECKSUM", "QSODELETE", "RESYNCQSO", "CONFIRMED", "CHECKSUM"])
    }

    /// Seen 2026-12-31: a station that went from one Hawaii log to another was
    /// given all this Mac's contacts again. N1MM, which has a contact in one
    /// log at a time, took them out of the first.
    @MainActor
    func testAStationsOtherLogOfTheContestGetsNothingItAlreadyHad() {
        let mac = Mac(), station = N1MM(mac)
        mac.share()
        mac.log("W7STU")
        station.join()
        mac.log("W8VWX")
        mac.transport.sent = []
        station.opens("DX", "")
        mac.log("W9YZA")
        station.opens("WFD", "")
        station.answer()
        mac.link.beat()
        XCTAssertEqual(mac.said("RESYNCQSO").map { $0[2] }, ["W9YZA"])
        XCTAssertEqual(mac.said("QSO"), [])
        XCTAssertEqual(mac.said("LASTQAT"), [], "a new log would ask for everything")
    }

    /// The same under another callsign gets nothing at all. N1MM objects to
    /// the callsign, and then answers as if it had not.
    @MainActor
    func testALogUnderAnotherCallsignGetsNothing() {
        let mac = Mac()
        var station = N1MM(mac)
        mac.share()
        mac.log("W7STU")
        station.join()
        station.opens("DX", "")
        mac.transport.sent = []
        mac.log("W8VWX")
        station.call = "K1XYZ"
        station.opens("WFD", "")
        station.answer()
        mac.log("W9YZA")
        XCTAssertEqual(mac.link.stations.first?.problem, "is logging as K1XYZ, not W5XYZ")
        XCTAssertEqual(Set(mac.transport.sent.map(\.frame.command)), ["CHECKSUM"])

        // Once its operator has put that right it gets what it missed.
        station.call = "W5XYZ"
        for _ in 0..<13 {
            mac.now += 5
            station.say("ECHO", ["2026-09-21", "09:00:00"])
            mac.link.beat()
        }
        station.answer()
        XCTAssertNil(mac.link.stations.first?.problem)
        XCTAssertEqual(mac.said("RESYNCQSO").map { $0[2] }, ["W8VWX", "W9YZA"])
    }

    /// N1MM does not say that it opens another log of the same contest. The
    /// callsign on its next contact does, and it is asked until it is back.
    @MainActor
    func testAStationThatOpensAnotherLogWithoutSayingSo() {
        let mac = Mac(), station = N1MM(mac)
        mac.share()
        station.join()
        var contact = station.contact("K1ABC")
        contact[.stationPrefix] = "K1XYZ"
        station.logs(contact)
        mac.transport.sent = []
        mac.log("W7STU")
        XCTAssertEqual(mac.link.stations.first?.problem, "is logging as K1XYZ, not W5XYZ")
        XCTAssertEqual(mac.transport.sent.count, 0)
        for _ in 0..<13 {
            mac.now += 5
            station.say("ECHO", ["2026-09-21", "09:00:00"])
            mac.link.beat()
        }
        station.answer()
        XCTAssertNil(mac.link.stations.first?.problem)
        XCTAssertEqual(mac.calls, ["W7STU"])
        XCTAssertEqual(mac.said("RESYNCQSO").map { $0[2] }, ["W7STU"])
    }

    /// A connection that breaks takes what was just sent with it.
    @MainActor
    func testWhatWasToldAsTheConnectionBrokeIsToldAgain() throws {
        let mac = Mac(), station = N1MM(mac)
        mac.share()
        mac.log("W7STU")
        mac.log("W8VWX")
        station.join()
        mac.now += 20
        station.say("ECHO", ["2026-09-21", "09:00:00"])
        mac.now += 10
        mac.log("W9YZA")
        mac.document.remove(ids: [try XCTUnwrap(mac.row("W7STU")).id], undoManager: nil)
        mac.transport.onEvent?(.unlinked(host: station.host))
        mac.transport.sent = []
        station.join()
        XCTAssertEqual(mac.said("QSODELETE").map { $0[0] }, ["W7STU"])
        XCTAssertEqual(mac.said("RESYNCQSO").map { $0[2] }, ["W9YZA"])
    }

    // MARK: Real stations

    /// Both sides of a recording, played to the Mac as if it had been the
    /// third station. Returns when everything has been said.
    @MainActor private func play(_ name: String, to mac: Mac) throws {
        // The stations recorded were.
        mac.document.log.station.categoryOperator = .multiOp
        mac.document.log.station.categoryTransmitter = .unlimited
        let file = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../Fixtures/N1MM/\(name).txt").standardizedFileURL
        var connections: [String: UUID] = [:]
        for line in try String(contentsOf: file, encoding: .utf8).split(separator: "\n") where !line.hasPrefix("#") {
            let part = line.split(separator: " ", maxSplits: 3).map(String.init)
            let host = part[2], data = Data(part[3].utf8)
            if part[1] == "UDP" {
                mac.transport.onEvent?(.heard(data, host: host))
            } else {
                if connections[host] == nil {
                    connections[host] = UUID()
                    mac.transport.onEvent?(.linked(host: host))
                }
                mac.transport.onEvent?(.received(data, host: host, connection: connections[host]!))
            }
        }
        for station in mac.link.n1mm.stations {
            var player = N1MM(mac, name: station.name, host: station.id)
            player.call = mac.document.log.station.callsign
            player.answer()
        }
    }

    /// Winter Field Day between two N1MM 1.0.11545 stations: what they held
    /// at the end of it (their databases) is what the Mac holds: edits, a
    /// deletion, and catching up after an outage.
    @MainActor
    func testWinterFieldDayAsRecorded() throws {
        let mac = Mac()
        mac.document.log.station.callsign = "KE5CW"
        mac.now = try XCTUnwrap(N1MMTime.date("2026-12-31 05:20:00"))
        mac.share()
        try play("wfd", to: mac)
        let rows = mac.document.log.qsos.sortedChronologically().map {
            [$0.call, $0.rawMode, "\($0.freqKHz ?? 0)", $0.rcvd["class"] ?? "", $0.rcvd["section"] ?? "",
             $0.loggedBy ?? "", $0.operatorCall ?? ""].joined(separator: " ")
        }
        XCTAssertEqual(rows, [
            "K1ABD CW 14030 2O EMA N1MM-A KE5CW",
            "N4JKL SSB 14200 1H SC N1MM-B W1AW",
            "K2DEF CW 14030 3O SNJ N1MM-A KE5CW",
            "N5MNO SSB 14200 2O STX N1MM-B W1AW",
            "N6PQR CW 7035 4H WTX N1MM-B W1AW",
            "W7STU SSB 7200 2H WWA N1MM-A KE5CW",
            "W9YZA CW 7035 1O IL N1MM-B W1AW",
            "W8VWX SSB 7200 3O MI N1MM-A KE5CW",
            "W0BCD CW 7035 1H KS N1MM-B W1AW",
        ])
        XCTAssertEqual(mac.link.stations.map(\.name), ["N1MM-A", "N1MM-B"])
        XCTAssertTrue(mac.link.stations.allSatisfy { $0.problem == nil })
        XCTAssertTrue(mac.said("QSO", to: "10.77.0.1").isEmpty)
    }

    /// The same for the Kansas QSO Party, from two stations outside Kansas,
    /// with a county line.
    @MainActor
    func testTheKansasQSOPartyAsRecorded() throws {
        let mac = Mac(contest: "ksqp")
        mac.document.log.station.callsign = "KE5CW"
        mac.now = try XCTUnwrap(N1MMTime.date("2026-12-31 06:28:00"))
        mac.share()
        try play("ksqp", to: mac)
        let log = mac.document.log.qsos.sortedChronologically()
        XCTAssertEqual(log.map { [$0.call, $0.rawMode, "\($0.freqKHz ?? 0)", $0.theirLoc, $0.loggedBy ?? "", $0.notes ?? "-"].joined(separator: " ") }, [
            "W0AAA CW 7030 MIA N1MM-A -",
            "W0DDD SSB 14250 SHA N1MM-B -",
            "W0BBB CW 7030 BUT N1MM-A -",
            "W0CCC SSB 14255 DOU N1MM-A -",
            "W0FFF CW 7040 LEA N1MM-B -",
            "W0LLL SSB 14255 JOH N1MM-A -",
            "W0LLL SSB 14255 WYA N1MM-A -",
            "W0GGG CW 7040 RIL N1MM-B -",
            "W0HHH SSB 14255 SAL N1MM-A -",
        ])
        XCTAssertEqual(Set(log.filter { $0.call == "W0LLL" }.map(\.groupID)).count, 1, "one contact, as if it were typed here")
        XCTAssertEqual(Set(log.map(\.groupID)).count, 8)
        XCTAssertTrue(mac.link.stations.allSatisfy { $0.problem == nil })
    }

    /// Inside Kansas a station also works states, provinces and DX. N1MM puts
    /// those in both fields, and leaves *Sect* behind when the exchange is
    /// corrected (W5TTT, from TX to OK), so *Exchange1* is the one to go by.
    @MainActor
    func testTheKansasQSOPartyFromInsideAsRecorded() throws {
        let mac = Mac(contest: "ksqp")
        mac.document.log.station.callsign = "KE5CW"
        mac.now = try XCTUnwrap(N1MMTime.date("2026-12-31 06:50:00"))
        mac.document.log.sideID = PartyLowering.insideID
        mac.document.log.sentExchange = ["location": ["JOH"]]
        mac.share()
        try play("ksqp-inside", to: mac)
        let log = mac.document.log.qsos.sortedChronologically()
        XCTAssertEqual(log.map { "\($0.call) \($0.theirLoc) \($0.myLoc)" },
                       ["W0AAK SED JOH", "W5TTT OK JOH", "VE3AAA ON JOH", "DL1AAA DX JOH", "K1BBB MA JOH"])
        for (call, place) in [("W0MAC", "SED"), ("W5MAC", "TX"), ("DL2MAC", "DX")] {
            mac.document.append(qsos: [QSO(timestampUTC: mac.now, call: call, band: .m40, modeClass: .cw, rawMode: "CW",
                freqKHz: 7030, sent: ["rst": "599", "location": "JOH"], rcvd: ["rst": "599", "location": place])], undoManager: nil)
        }
        let told = mac.said("QSO", to: "192.0.2.116").compactMap { N1MMContact(fields: Array($0.fields.dropFirst())) }
        XCTAssertEqual(told.map { [$0[.section], $0[.exchange1]] }, [["KS", "SED"], ["TX", "TX"], ["DX", "DX"]])
    }

    /// A state is in *Sect*, a DX station's number in *NR*, and either in
    /// *Exchange1* as well. The numbers N1MM gives its own contacts are not
    /// sent in this contest from W/VE, and two of them are the same.
    @MainActor
    func testTheRTTYRoundupAsRecorded() throws {
        let mac = Mac(contest: "arrlrtty")
        mac.document.log.station.callsign = "KE5CW"
        mac.now = try XCTUnwrap(N1MMTime.date("2026-12-31 07:00:00"))
        mac.document.log.sideID = "wve"
        mac.share()
        try play("arrlrtty", to: mac)
        let log = mac.document.log.qsos.sortedChronologically()
        XCTAssertEqual(log.map { "\($0.call) \($0.rawMode) \($0.freqKHz ?? 0) \($0.rcvd["location"] ?? "-") \($0.rcvd["serial"] ?? "-")" }, [
            "W1AAA RTTY 7085 MA -", "VE3BBB RTTY 7085 ON -", "DL1BBB RTTY 14085 - 48", "W4DDD RTTY 14085 FL -",
            "W9EEE RTTY 7085 IL -", "JA1FFF RTTY 14085 - 12",
        ])
        for (call, rcvd) in [("W8MAC", ["location": "OH"]), ("DL2MAC", ["serial": "31"])] {
            mac.document.append(qsos: [QSO(timestampUTC: mac.now, call: call, band: .m40, modeClass: .digital, rawMode: "RTTY",
                freqKHz: 7085, sent: ["rst": "599", "location": "TX"], rcvd: rcvd.merging(["rst": "599"]) { a, _ in a })], undoManager: nil)
        }
        let told = mac.said("QSO", to: "192.0.2.116").compactMap { N1MMContact(fields: Array($0.fields.dropFirst())) }
        XCTAssertEqual(told.map { [$0[.section], $0[.number], $0[.exchange1], $0[.mode]] },
                       [["OH", "0", "OH", "RTTY"], ["", "31", "31", "RTTY"]])
        // A corrected exchange is corrected in both.
        var row = try XCTUnwrap(mac.row("DL1BBB"))
        row.rcvd["serial"] = "49"
        mac.document.update(qso: row, undoManager: nil)
        let edit = try XCTUnwrap(mac.said("REEDITQSO", to: "192.0.2.116").first)
        let contact = try XCTUnwrap(N1MMContact(fields: Array(edit.fields.dropFirst(2))))
        XCTAssertEqual([contact[.number], contact[.exchange1]], ["49", "49"])
    }

    @MainActor
    func testACountyLineLoggedHere() throws {
        let mac = Mac(contest: "ksqp"), station = N1MM(mac, contest: "QSOPARTY", subtype: "KS")
        mac.share()
        station.join()
        let group = UUID()
        let rows = ["JOH", "WYA"].map {
            QSO(groupID: group, timestampUTC: mac.now.addingTimeInterval(0.9), call: "W0LLL", band: .m20, modeClass: .cw,
                rawMode: "CW", freqKHz: 14_035, sent: ["rst": "599", "location": "TX"], rcvd: ["rst": "599", "location": $0])
        }
        mac.document.append(qsos: rows, undoManager: nil)
        let told = mac.said("QSO").compactMap { N1MMContact(fields: Array($0.fields.dropFirst())) }
        XCTAssertEqual(told.map { $0[.exchange1] }, ["JOH", "WYA"])
        XCTAssertEqual(told.map { $0[.section] }, ["KS", "KS"])
        XCTAssertEqual(told.map { $0[.contest] }, ["QSOPARTY", "QSOPARTY"])
        XCTAssertEqual(told.map { $0[.comment] }, ["JOH/WYA", "JOH/WYA"], "as N1MM marks a county line")
        XCTAssertEqual(Set(told.map { $0[.timestamp] }).count, 2, "N1MM's database has one contact for a call and a second")
        // The other half keeps the second it was given.
        mac.document.remove(ids: [rows[0].id], undoManager: nil)
        var left = rows[1]
        left.rcvd["location"] = "LEV"
        mac.document.update(qso: left, undoManager: nil)
        let edit = try XCTUnwrap(mac.said("REEDITQSO").first)
        XCTAssertEqual(edit[0], told[1][.timestamp])
        XCTAssertEqual(edit[2], told[1][.timestamp])
    }
}
