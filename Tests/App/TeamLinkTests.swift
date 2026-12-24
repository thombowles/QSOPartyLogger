import XCTest
@testable import QSOPartyLogger

/// Several stations' links joined in memory. No socket is opened.
final class TeamLinkTests: XCTestCase {

    /// The network: whoever has started with the same code is connected.
    @MainActor private final class Hub {
        var members: [FakeTeamTransport] = []

        func join(_ new: FakeTeamTransport) {
            for other in members where other.configuration?.teamCode == new.configuration?.teamCode { connect(new, other) }
            members.append(new)
        }

        func connect(_ a: FakeTeamTransport, _ b: FakeTeamTransport) {
            let mine = TeamConnectionID(), theirs = TeamConnectionID()
            a.links[mine] = (b, theirs)
            b.links[theirs] = (a, mine)
            a.onEvent?(.opened(mine, isDialed: true))
            b.onEvent?(.opened(theirs, isDialed: false))
            flush()
        }

        /// Deliver until nobody has anything more to say.
        func flush() {
            while let sender = members.first(where: { !$0.outbox.isEmpty }) ?? pending {
                let (data, id) = sender.outbox.removeFirst()
                guard let (peer, theirs) = sender.links[id] else { continue }
                peer.onEvent?(.received(theirs, data))
            }
        }
        /// One mid-join, not yet a member.
        private var pending: FakeTeamTransport? { joining.first { !$0.outbox.isEmpty } }
        var joining: [FakeTeamTransport] = []

        /// The cable comes out.
        func cut(_ gone: FakeTeamTransport) {
            members.removeAll { $0 === gone }
            joining.removeAll { $0 === gone }
            for (id, (peer, theirs)) in gone.links {
                peer.links[theirs] = nil
                peer.onEvent?(.closed(theirs))
                gone.onEvent?(.closed(id))
            }
            gone.links = [:]
        }
    }

    private final class FakeTeamTransport: TeamTransport, @unchecked Sendable {
        let hub: Hub
        var onEvent: (@Sendable (TeamTransportEvent) -> Void)?
        var configuration: TeamTransportConfiguration?
        var links: [TeamConnectionID: (FakeTeamTransport, TeamConnectionID)] = [:]
        var outbox: [(Data, TeamConnectionID)] = []

        init(hub: Hub) { self.hub = hub }
        func start(_ configuration: TeamTransportConfiguration) {
            self.configuration = configuration
            MainActor.assumeIsolated {
                hub.joining.append(self)
                hub.join(self)
            }
        }
        func send(_ data: Data, to connection: TeamConnectionID) { outbox.append((data, connection)) }
        func close(_ connection: TeamConnectionID, isDuplicate: Bool) {
            guard let (peer, theirs) = links.removeValue(forKey: connection) else { return }
            peer.links[theirs] = nil
            peer.onEvent?(.closed(theirs))
        }
        func stop() {
            MainActor.assumeIsolated {
                hub.flush()
                hub.members.removeAll { $0 === self }
                hub.joining.removeAll { $0 === self }
            }
            for id in Array(links.keys) { close(id, isDuplicate: false) }
        }
    }

    @MainActor private final class Station {
        let document = LogDocument()
        let link: TeamLink
        let hub: Hub
        var transport: FakeTeamTransport?
        var code = "ABCD2345"
        var kept = 0
        private let clock: Clock

        init(_ id: String, hub: Hub, clock: Clock, call: String = "W5XYZ") {
            self.hub = hub
            self.clock = clock
            var made: ((FakeTeamTransport) -> Void)?
            var identity: (() -> TeamLink.Identity)?
            link = TeamLink(
                makeTransport: {
                    let transport = FakeTeamTransport(hub: hub)
                    made?(transport)
                    return transport
                },
                identity: { identity!() }, now: { clock.now }, beatsByItself: false)
            document.log = ContestLog(partyID: "ksqp", myLocation: .outOfState(location: "TX"))
            document.log.station.callsign = call
            document.stationID = id
            made = { [weak self] in self?.transport = $0 }
            identity = { [weak self] in
                .init(stationID: id, stationName: "Mac \(id)", teamCode: self?.code ?? "", transmitter: 0, otherAddress: "")
            }
            document.qsoObserver = { [weak self] change in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.link.note(change, in: self.document)
                }
            }
        }

        @discardableResult func share() -> String? {
            link.share(document, host: .init(keep: { [weak self] in self?.kept += 1 }, changed: {}, activity: { .init() }))
        }
        func log(_ call: String) {
            clock.now += 1
            document.append(qsos: [QSO(timestampUTC: clock.now, call: call, band: .m20, modeClass: .cw, rawMode: "CW",
                                       freqKHz: 14_035, rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: "SED")],
                            undoManager: nil)
            hub.flush()
        }
        var calls: Set<String> { Set(document.log.qsos.map(\.call)) }
    }

    @MainActor private final class Clock { var now = Date(timeIntervalSince1970: 1_790_000_000) }

    @MainActor private func beat(_ stations: [Station], hub: Hub, times: Int = 3) {
        for _ in 0..<times {
            stations.forEach { $0.link.beat() }
            hub.flush()
        }
    }

    @MainActor
    func testWhatWasLoggedBeforeAndAfterJoiningReachesEveryone() {
        let hub = Hub(), clock = Clock()
        let a = Station("A", hub: hub, clock: clock), b = Station("B", hub: hub, clock: clock)
        a.log("K1AA")
        b.log("K2BB")
        XCTAssertNil(a.share())
        XCTAssertNil(b.share())
        a.log("K3CC")
        XCTAssertEqual(a.calls, ["K1AA", "K2BB", "K3CC"])
        XCTAssertEqual(b.calls, a.calls)
        beat([a, b], hub: hub)
        XCTAssertEqual(a.link.peers.map(\.isInStep), [true])
        XCTAssertEqual(a.document.log.qsos.first { $0.call == "K3CC" }?.loggedBy, "Mac A")
    }

    @MainActor
    func testAnEditAndADeletionReachTheOther() throws {
        let hub = Hub(), clock = Clock()
        let a = Station("A", hub: hub, clock: clock), b = Station("B", hub: hub, clock: clock)
        a.share(); b.share()
        a.log("K1AA"); a.log("K2BB")
        clock.now += 1
        var edited = try XCTUnwrap(b.document.log.qsos.first { $0.call == "K1AA" })
        edited.call = "K1AB"
        b.document.update(qso: edited, undoManager: nil)
        let gone = try XCTUnwrap(b.document.log.qsos.first { $0.call == "K2BB" })
        b.document.remove(ids: [gone.id], undoManager: nil)
        hub.flush()
        XCTAssertEqual(a.calls, ["K1AB"])
    }

    /// The whole point: an hour off the network loses nothing.
    @MainActor
    func testAStationThatDropsOutIsMissedThenCatchesUp() throws {
        let hub = Hub(), clock = Clock()
        let a = Station("A", hub: hub, clock: clock), b = Station("B", hub: hub, clock: clock)
        a.share(); b.share()
        a.log("K1AA")
        hub.cut(try XCTUnwrap(b.transport))
        XCTAssertNotNil(a.link.peers.first?.lostAt, "a missing station stays on the list")
        a.log("K2BB"); b.log("K3CC")
        XCTAssertEqual(b.calls, ["K1AA", "K3CC"])
        let (mine, theirs) = (try XCTUnwrap(a.transport), try XCTUnwrap(b.transport))
        hub.members.append(theirs)
        hub.connect(mine, theirs)
        beat([a, b], hub: hub)
        XCTAssertEqual(a.calls, ["K1AA", "K2BB", "K3CC"])
        XCTAssertEqual(b.calls, a.calls)
        XCTAssertEqual(a.link.peers.count, 1)
        XCTAssertNil(a.link.peers.first?.lostAt)
    }

    @MainActor
    func testAStationThatSaysGoodbyeIsNotMissed() {
        let hub = Hub(), clock = Clock()
        let a = Station("A", hub: hub, clock: clock), b = Station("B", hub: hub, clock: clock)
        a.share(); b.share()
        b.link.unshare(b.document)
        hub.flush()
        XCTAssertTrue(a.link.peers.isEmpty)
        XCTAssertEqual(b.document.teamLedger?.isShared, false)
    }

    @MainActor
    func testAnotherEntryIsRefusedAndNothingCrosses() {
        let hub = Hub(), clock = Clock()
        let a = Station("A", hub: hub, clock: clock), b = Station("B", hub: hub, clock: clock, call: "W0BH")
        a.log("K1AA")
        a.share(); b.share()
        beat([a, b], hub: hub)
        XCTAssertTrue(b.calls.isEmpty)
        XCTAssertNotNil(b.link.peers.first?.problem)
    }

    /// An empty log takes the teammate's Contest Setup and is in.
    @MainActor
    func testAnEmptyLogJoinsWithATeammatesSetup() throws {
        let hub = Hub(), clock = Clock()
        let a = Station("A", hub: hub, clock: clock), b = Station("B", hub: hub, clock: clock, call: "W0BH")
        a.log("K1AA")
        a.share(); b.share()
        b.document.adopt(try XCTUnwrap(b.link.peers.first?.setup), undoManager: nil)
        b.link.identityChanged()
        hub.flush()
        XCTAssertEqual(b.document.log.station.callsign, "W5XYZ")
        XCTAssertEqual(b.document.log.sentExchange, a.document.log.sentExchange)
        XCTAssertTrue(b.document.log.setupCompleted)
        XCTAssertEqual(b.calls, ["K1AA"])
    }

    @MainActor
    func testTheOthersSeeWhoIsOperating() {
        let hub = Hub(), clock = Clock()
        let a = Station("A", hub: hub, clock: clock), b = Station("B", hub: hub, clock: clock)
        a.share(); b.share()
        b.document.signOn("W0BH")
        beat([a, b], hub: hub)
        XCTAssertEqual(a.link.peers.first?.status?.operatorCall, "W0BH")
        b.log("K1AA")
        XCTAssertEqual(a.document.log.qsos.first?.operatorCall, "W0BH")
    }

    @MainActor
    func testStationsHoldDifferentSerialNumbers() {
        let hub = Hub(), clock = Clock()
        let a = Station("A", hub: hub, clock: clock), b = Station("B", hub: hub, clock: clock)
        a.share(); b.share()
        func number(_ s: Station, inUse: Bool = false) -> Int? {
            s.link.serial(logNext: 1, isInUse: inUse, in: s.document)
        }
        _ = number(b)
        for _ in 0..<2 {
            _ = number(a); _ = number(b)
            beat([a, b], hub: hub)
        }
        XCTAssertEqual(number(a), 1)
        XCTAssertEqual(number(b), 2)
        XCTAssertNil(a.link.serial(logNext: 1, isInUse: false, in: LogDocument()), "another log numbers itself")
    }

    @MainActor
    func testOneLogAtATimeAndACodeIsNeeded() {
        let hub = Hub(), clock = Clock()
        let a = Station("A", hub: hub, clock: clock)
        a.code = ""
        XCTAssertNotNil(a.share())
        a.code = "ABCD2345"
        XCTAssertNil(a.share())
        XCTAssertNotNil(a.link.share(LogDocument(), host: .init(keep: {}, changed: {}, activity: { .init() })))
    }

    /// The team block goes into the file and comes back out of it.
    @MainActor
    func testASharedLogRemembersItWasShared() throws {
        let hub = Hub(), clock = Clock()
        let a = Station("A", hub: hub, clock: clock)
        a.share()
        a.log("K1AA")
        let saved = try a.document.snapshot(contentType: .qplog).log
        let read = try ContestLog.decode(from: saved.encoded())
        XCTAssertEqual(read.team, a.document.teamLedger)
        XCTAssertEqual(read.team?.isShared, true)
        XCTAssertNil(a.document.log.team, "one copy, kept beside the log")
    }
}
