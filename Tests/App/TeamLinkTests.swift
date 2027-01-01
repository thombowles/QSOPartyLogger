import XCTest
@testable import QSOPartyLogger

/// Several stations' links joined in memory. No socket is opened.
final class TeamLinkTests: XCTestCase {

    /// The network: whoever has started is connected.
    @MainActor private final class Hub {
        var members: [FakeTeamTransport] = []
        /// Off for stations on a VPN, which reach only an address they know.
        var discovers = true

        func join(_ new: FakeTeamTransport) {
            for other in members where discovers { connect(new, other) }
            members.append(new)
        }

        func connect(_ a: FakeTeamTransport, _ b: FakeTeamTransport, at address: String? = nil) {
            let mine = TeamConnectionID(), theirs = TeamConnectionID()
            a.links[mine] = (b, theirs)
            b.links[theirs] = (a, mine)
            a.onEvent?(.opened(mine, isDialed: true, address: address))
            b.onEvent?(.opened(theirs, isDialed: false, address: nil))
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
        var dialed: [String] = []
        /// Delivered by the caller's next `flush`, as the network would: later.
        func dial(_ address: String) { dialed.append(address) }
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
        var kept = 0
        /// Where its file is synced, and who it was asked to leave it to.
        var path: String?
        var leftFileTo: [String] = []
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
                identity: { identity!() }, localAddresses: { ["10.0.0.\(id)"] }, now: { clock.now }, beatsByItself: false)
            document.log = ContestLog(partyID: "ksqp", myLocation: .outOfState(location: "TX"))
            document.log.station.callsign = call
            document.stationID = id
            made = { [weak self] in self?.transport = $0 }
            identity = {
                .init(stationID: id, stationName: "Mac \(id)", transmitter: 0, otherAddress: "")
            }
            document.qsoObserver = { [weak self] change in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.link.note(change, in: self.document)
                }
            }
        }

        @discardableResult func share() -> String? {
            link.share(document, host: .init(keep: { [weak self] in self?.kept += 1 }, changed: {}, activity: { .init() },
                                              syncedPath: { [weak self] in self?.path },
                                              takeOwnFile: { [weak self] in self?.leftFileTo.append($0) }))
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

    /// Kept apart at both, with the reason, and nothing lost by it.
    @MainActor
    func testAnotherCountyKeepsTwoMacsApartUntilItIsPutRight() {
        let hub = Hub(), clock = Clock()
        let a = Station("A", hub: hub, clock: clock), b = Station("B", hub: hub, clock: clock)
        a.document.log.myLocation = .inState(counties: ["GOV"])
        b.document.log.myLocation = .inState(counties: ["KIN"])
        a.share(); b.share()
        a.log("K1AA"); b.log("K2BB")
        beat([a, b], hub: hub)
        XCTAssertEqual([a.calls, b.calls], [["K1AA"], ["K2BB"]])
        XCTAssertEqual(a.link.peers.first?.problem?.hasPrefix("sends KIN, not GOV"), true)
        XCTAssertEqual(b.link.peers.first?.problem?.hasPrefix("sends GOV, not KIN"), true)
        XCTAssertEqual([a.link.peers.first?.isKeptOut, a.link.peers.first?.needsLook], [true, true])
        b.document.log.myLocation = .inState(counties: ["GOV"])
        b.link.identityChanged()
        hub.flush()
        XCTAssertEqual([a.link.peers.first?.isKeptOut, b.link.peers.first?.isKeptOut], [false, false])
        XCTAssertEqual(a.calls, ["K1AA", "K2BB"])
        XCTAssertEqual(b.calls, ["K1AA", "K2BB"])
        // And apart again if one is changed in the middle of it.
        a.document.log.station.categoryPower = .high
        a.link.identityChanged()
        hub.flush()
        b.log("K3CC")
        XCTAssertEqual(a.calls, ["K1AA", "K2BB"])
        XCTAssertEqual(b.link.peers.first?.isKeptOut, true)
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
    func testOneLogAtATimeAndNothingToTypeFirst() {
        let hub = Hub(), clock = Clock()
        let a = Station("A", hub: hub, clock: clock)
        XCTAssertNil(a.share())
        XCTAssertNotNil(a.link.share(LogDocument(), host: .init(keep: {}, changed: {}, activity: { .init() })))
    }

    /// "Another open log is shared. Turn that one off first." — with no other
    /// log open to turn off (Tom, 2026-12-24). A log asked for by hand is
    /// shared, whatever was before.
    @MainActor
    func testAskingForAnotherLogMovesTheLinkToIt() {
        let hub = Hub(), clock = Clock()
        let a = Station("A", hub: hub, clock: clock)
        a.share()
        let other = LogDocument()
        let host = TeamLink.Host(keep: {}, changed: {}, activity: { .init() })
        XCTAssertNil(a.link.share(other, host: host, takingOver: true))
        XCTAssertTrue(a.link.isSharing(other))
        XCTAssertFalse(a.link.isSharing(a.document))
        XCTAssertEqual(a.document.teamLedger?.isShared, false, "nor does it take the link back when reopened")
        XCTAssertEqual(a.kept, 1)
    }

    @MainActor
    func testALogThatIsGoneDoesNotHoldTheLink() {
        let hub = Hub(), clock = Clock()
        let a = Station("A", hub: hub, clock: clock)
        let host = TeamLink.Host(keep: {}, changed: {}, activity: { .init() })
        autoreleasepool {
            let gone = LogDocument()
            XCTAssertNil(a.link.share(gone, host: host))
        }
        XCTAssertNil(a.share())
        XCTAssertTrue(a.link.isSharing(a.document))
    }

    // MARK: One file open on two Macs

    /// The first two-Mac trial: one log, opened on both from iCloud Drive.
    @MainActor
    func testTheLaterOfTwoMacsWithOneFileOpenTakesItsOwn() {
        let hub = Hub(), clock = Clock()
        let b = Station("B", hub: hub, clock: clock), a = Station("A", hub: hub, clock: clock)
        b.log("K1AA")
        a.document.log.qsos = b.document.log.qsos
        for station in [a, b] { station.path = "Library/Mobile Documents/x/log.qplog" }
        b.share()
        clock.now += 60
        a.share()
        hub.flush()
        XCTAssertEqual(a.leftFileTo, ["Mac B"])
        XCTAssertEqual(b.leftFileTo, [], "it was here first, whatever its id")

        // Said once, and not again once it has moved.
        a.link.identityChanged(); hub.flush()
        XCTAssertEqual(a.leftFileTo.count, 1)
        a.path = "Library/Mobile Documents/x/log (Mac A).qplog"
        a.link.identityChanged(); hub.flush()
        beat([a, b], hub: hub)
        XCTAssertEqual(a.leftFileTo.count, 1)
        a.log("K2BB")
        XCTAssertEqual(b.calls, ["K1AA", "K2BB"], "still one log")
    }

    /// Two operators, each with their own iCloud Drive and a log of their own
    /// by the same name in it.
    @MainActor
    func testLogsOfTheirOwnByTheSameNameAreLeftAlone() {
        let hub = Hub(), clock = Clock()
        let a = Station("A", hub: hub, clock: clock), b = Station("B", hub: hub, clock: clock)
        a.log("K1AA"); b.log("K2BB")
        for station in [a, b] {
            station.path = "Library/Mobile Documents/x/log.qplog"
            station.share()
        }
        hub.flush()
        XCTAssertEqual(a.calls, b.calls)
        XCTAssertEqual(a.leftFileTo + b.leftFileTo, [])
    }

    // MARK: Stations that cannot discover each other

    /// Three Macs on Tailscale: two know the first one's address, and it
    /// introduces them to each other.
    @MainActor
    func testOneAddressIsEnoughForAWholeTeam() throws {
        let hub = Hub(), clock = Clock()
        hub.discovers = false
        let a = Station("A", hub: hub, clock: clock), b = Station("B", hub: hub, clock: clock),
            c = Station("C", hub: hub, clock: clock)
        for station in [a, b, c] {
            station.share()
            station.transport?.onEvent?(.listening(port: TeamAddress.defaultPort))
        }
        XCTAssertEqual(a.link.ownAddresses, ["10.0.0.A"])
        let (ta, tb, tc) = (try XCTUnwrap(a.transport), try XCTUnwrap(b.transport), try XCTUnwrap(c.transport))
        hub.connect(tb, ta, at: "shack-mac")
        hub.connect(tc, ta, at: "shack-mac")
        XCTAssertEqual(b.link.peers.map(\.name), ["Mac A"])

        beat([a, b, c], hub: hub)
        XCTAssertEqual(tb.dialed, ["10.0.0.C"], "once, not at every heartbeat")
        XCTAssertEqual(tc.dialed, ["10.0.0.B"])
        XCTAssertEqual(ta.dialed, [], "it is joined to both")
        hub.connect(tb, tc, at: "10.0.0.C")
        hub.connect(tc, tb, at: "10.0.0.B")
        beat([a, b, c], hub: hub)
        XCTAssertEqual(b.link.peers.map(\.name), ["Mac A", "Mac C"])
        XCTAssertEqual(c.link.peers.map(\.name), ["Mac A", "Mac B"])
        XCTAssertEqual(tb.links.count, 2, "one connection each, though both dialed")
        b.log("K1AA")
        XCTAssertEqual(c.calls, ["K1AA"])

        clock.now += TeamLink.introductionInterval + 1
        beat([a, b, c], hub: hub)
        XCTAssertEqual(tb.dialed.count, 1, "met already")
    }

    @MainActor
    func testAnAddressNobodyAnswersAtIsNamedUntilSomebodyDoes() throws {
        let hub = Hub(), clock = Clock()
        hub.discovers = false
        let a = Station("A", hub: hub, clock: clock), b = Station("B", hub: hub, clock: clock)
        a.share(); b.share()
        let mine = try XCTUnwrap(a.transport)
        mine.onEvent?(.unanswered(address: "shack-mac"))
        XCTAssertEqual(Array(a.link.unanswered.keys), ["shack-mac"])
        hub.connect(mine, try XCTUnwrap(b.transport), at: "shack-mac")
        XCTAssertTrue(a.link.unanswered.isEmpty)
    }

    @MainActor
    func testEachAddressSaysWhichStationAnswered() throws {
        let hub = Hub(), clock = Clock()
        hub.discovers = false
        let a = Station("A", hub: hub, clock: clock), b = Station("B", hub: hub, clock: clock)
        a.share(); b.share()
        let mine = try XCTUnwrap(a.transport)
        XCTAssertEqual(a.link.reach("tent"), .trying)
        mine.onEvent?(.unanswered(address: "attic"))
        XCTAssertEqual(a.link.reach("attic"), .silent)
        hub.connect(mine, try XCTUnwrap(b.transport), at: "tent")
        XCTAssertEqual(a.link.reach("tent"), .station("Mac B"))
        // A second way to the same station: one connection stays, both say so.
        hub.connect(mine, try XCTUnwrap(b.transport), at: "10.0.0.B")
        XCTAssertEqual(mine.links.count, 1)
        XCTAssertEqual(a.link.reach("tent"), .station("Mac B"))
        XCTAssertEqual(a.link.reach("10.0.0.B"), .station("Mac B"))
        hub.cut(try XCTUnwrap(b.transport))
        XCTAssertEqual(a.link.reach("tent"), .trying)
    }

    /// Tom, 2026-12-25: at least five stations, and more is better.
    @MainActor
    func testTwelveStationsKeepOneLog() throws {
        let hub = Hub(), clock = Clock()
        let all = (0..<12).map { Station(String(format: "%02d", $0), hub: hub, clock: clock) }
        all.forEach { XCTAssertNil($0.share()) }
        beat(all, hub: hub)
        for station in all { XCTAssertEqual(station.link.peers.count, 11) }

        func call(_ station: Int, _ n: Int) -> String { "K\(n)A" + String(UnicodeScalar(UInt8(65 + station))) }
        for n in 0..<5 { for (i, station) in all.enumerated() { station.log(call(i, n)) } }
        beat(all, hub: hub)
        for station in all {
            XCTAssertEqual(station.document.log.qsos.count, 60)
            XCTAssertTrue(station.link.peers.allSatisfy(\.isInStep))
        }

        // Every operator types a call at once: twelve different numbers.
        for _ in 0..<12 {
            for station in all { _ = station.link.serial(logNext: 61, isInUse: false, in: station.document) }
            beat(all, hub: hub, times: 1)
        }
        let numbers = all.map { $0.link.serial(logNext: 61, isInUse: true, in: $0.document) }
        XCTAssertEqual(Set(numbers), Set((61..<73).map { $0 }))

        // Three drop out, everyone goes on logging, and they come back.
        let gone = Array(all.prefix(3))
        gone.forEach { hub.cut($0.transport!) }
        for (i, station) in all.enumerated() { station.log(call(i, 9)) }
        XCTAssertEqual(all[5].document.log.qsos.count, 69)
        XCTAssertEqual(all[5].link.peers.count { $0.lostAt != nil }, 3)
        gone.forEach { hub.join($0.transport!) }
        beat(all, hub: hub)
        for station in all {
            XCTAssertEqual(station.document.log.qsos.count, 72)
            XCTAssertEqual(station.calls, all[0].calls)
            XCTAssertTrue(station.link.peers.allSatisfy { $0.isInStep && $0.lostAt == nil })
        }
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
