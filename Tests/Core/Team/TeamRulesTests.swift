import XCTest
@testable import QSOPartyLogger

final class TeamRulesTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)

    private func hello(contest: String = "ksqp", call: String = "W5XYZ", version: Int = 1,
                       from: Date? = nil, to: Date? = nil) -> TeamHello {
        TeamHello(version: version, appVersion: "1.15", stationID: "B", stationName: "RUN-2", contestID: contest,
                  contestName: contest.uppercased(), callsign: call, firstContact: from, lastContact: to)
    }

    func testOneEntryIsOneLog() {
        XCTAssertNil(TeamCompatibility.refusal(mine: hello(), theirs: hello(call: "w5xyz ")))
    }

    func testAnotherContestCallVersionOrYearIsRefused() {
        XCTAssertNotNil(TeamCompatibility.refusal(mine: hello(), theirs: hello(contest: "tqp")))
        XCTAssertNotNil(TeamCompatibility.refusal(mine: hello(), theirs: hello(call: "W0BH")))
        XCTAssertNotNil(TeamCompatibility.refusal(mine: hello(), theirs: hello(call: "")))
        XCTAssertNotNil(TeamCompatibility.refusal(mine: hello(), theirs: hello(version: 2)))
        let lastYear = start.addingTimeInterval(-365 * 86_400)
        XCTAssertNotNil(TeamCompatibility.refusal(
            mine: hello(from: start, to: start), theirs: hello(from: lastYear, to: lastYear)))
    }

    func testAnOldLogWaitsToBeAsked() {
        XCTAssertTrue(TeamResume.isAutomatic(lastContact: nil, now: start))
        XCTAssertTrue(TeamResume.isAutomatic(lastContact: start.addingTimeInterval(-86_400), now: start))
        XCTAssertFalse(TeamResume.isAutomatic(lastContact: start.addingTimeInterval(-5 * 86_400), now: start))
    }

    // MARK: Addresses and invitations

    func testAnAddressIsAHostAndPerhapsAPort() {
        XCTAssertEqual(TeamAddress("100.101.102.103"), TeamAddress(host: "100.101.102.103"))
        XCTAssertEqual(TeamAddress(" shack-mac:52771 "), TeamAddress(host: "shack-mac", port: 52_771))
        XCTAssertEqual(TeamAddress("fd7a:115c:a1e0::1")?.host, "fd7a:115c:a1e0::1")
        for bad in ["", "shack:mac", ":52770", "shack:0", "shack:99999"] { XCTAssertNil(TeamAddress(bad), bad) }
        XCTAssertEqual(TeamAddress(host: "a").text, "a")
        XCTAssertEqual(TeamAddress(host: "a", port: 9).text, "a:9")
        XCTAssertEqual(TeamAddress.list("a, b;c  d:9"), ["a", "b", "c", "d:9"])
    }

    func testSeveralAddressesAreEditedOneRowAtATime() {
        XCTAssertEqual(TeamAddress.list("", replacing: 0, with: "10.0.0.1"), "10.0.0.1")
        XCTAssertEqual(TeamAddress.list("10.0.0.1", replacing: 1, with: "tent, 10.0.0.3:9"), "10.0.0.1 tent 10.0.0.3:9")
        XCTAssertEqual(TeamAddress.list("a b c", replacing: 1, with: "d"), "a d c")
        XCTAssertEqual(TeamAddress.list("a b c", replacing: 1, with: " "), "a c")
        XCTAssertEqual(TeamAddress.list("a b", replacing: .max, with: "B"), "a b", "there already")
        XCTAssertEqual(TeamAddress.list("a, b", replacing: 9, with: ""), "a b")
    }

    func testAnInvitationIsPastedWhereTheCodeIsTyped() {
        let text = TeamInvitation.text(code: "7kqmr4tx", address: "100.101.102.103")
        XCTAssertEqual(text, "7KQM-R4TX@100.101.102.103")
        XCTAssertEqual(TeamInvitation.parse(text + "\n").code, "7KQM-R4TX")
        XCTAssertEqual(TeamInvitation.parse(text + "\n").address, "100.101.102.103")
        XCTAssertEqual(TeamInvitation.parse("7kqm r4tx").code, "7KQM-R4TX")
        XCTAssertNil(TeamInvitation.parse("7kqm r4tx@ ").address)
        XCTAssertEqual(TeamInvitation.parse("").code, "")
    }

    func testAnEmptyLogTakesTheSetupOnlyWhenThereIsOneToTake() {
        func setup(_ call: String, _ contest: String = "ksqp") -> TeamSetup {
            var log = ContestLog(partyID: contest)
            log.station.callsign = call
            return TeamSetup(log)
        }
        XCTAssertNil(TeamSetup.agreed([]))
        XCTAssertEqual(TeamSetup.agreed([setup("W5XYZ"), setup("W5XYZ")])?.station.callsign, "W5XYZ")
        XCTAssertNil(TeamSetup.agreed([setup("W5XYZ"), setup("W0BH")]))
        XCTAssertNil(TeamSetup.agreed([setup("W5XYZ"), setup("W5XYZ", "cqp")]))
    }

    /// GOV at one station, KIN at another, and nothing said so (Tom, 2027-01-01).
    func testTwoCountiesInOneEntryArePointedOut() {
        func setup(_ location: MyLocation, _ change: (inout ContestLog) -> Void = { _ in }) -> TeamSetup {
            var log = ContestLog(partyID: "ksqp", myLocation: location)
            change(&log)
            return TeamSetup(log)
        }
        let mine = setup(.inState(counties: ["GOV"]))
        func said(_ theirs: TeamSetup, isEvent: Bool = false) -> String? {
            TeamSetup.difference(mine: mine, theirs: theirs, isEvent: isEvent)
        }
        XCTAssertEqual(said(setup(.inState(counties: ["KIN"])))?.hasPrefix("sends KIN, not GOV"), true)
        XCTAssertEqual(said(setup(.outOfState(location: "TX")))?.hasPrefix("sends TX, not GOV"), true)
        XCTAssertNil(said(setup(.inState(counties: ["gov "]))))
        XCTAssertNil(said(setup(.inState(counties: ["KIN"])), isEvent: true), "an event's stations are anywhere")
        XCTAssertNil(said(setup(.inState(counties: ["GOV"])) { $0.exchangeName = "PAT" }), "each operator's own")
        let line = setup(.inState(counties: ["GOV", "KIN"]))
        XCTAssertNil(TeamSetup.difference(mine: line, theirs: setup(.inState(counties: ["KIN", "GOV"]))))
        XCTAssertEqual(line.sentText, "GOV/KIN")
    }

    // MARK: One file on two Macs

    func testAFileIsKnownByWhereItIsSynced() {
        let inICloud = "/Users/tom/Library/Mobile Documents/com~apple~CloudDocs/Logs/a.qplog"
        XCTAssertEqual(TeamFile.syncedPath(inICloud, isInICloud: true, isOnServer: false),
                       "Library/Mobile Documents/com~apple~CloudDocs/Logs/a.qplog")
        XCTAssertEqual(TeamFile.syncedPath("/Users/w0bh/Documents/a.qplog", isInICloud: true, isOnServer: false),
                       TeamFile.syncedPath("/Users/tom/Documents/a.qplog", isInICloud: true, isOnServer: false))
        XCTAssertNotNil(TeamFile.syncedPath("/Users/tom/Library/CloudStorage/Dropbox/a.qplog", isInICloud: false, isOnServer: false))
        XCTAssertNotNil(TeamFile.syncedPath("/Volumes/shack/a.qplog", isInICloud: false, isOnServer: true))
        XCTAssertNil(TeamFile.syncedPath("/Users/tom/Documents/a.qplog", isInICloud: false, isOnServer: false))
        XCTAssertNil(TeamFile(logID: "1", path: nil, since: 0))
        XCTAssertNotEqual(TeamFile(logID: "1", path: "a", since: 0), TeamFile(logID: "2", path: "a", since: 0))
    }

    // MARK: Serial numbers

    func testTwoIdleStationsTakeDifferentNumbers() {
        XCTAssertEqual(TeamSerials.number(logNext: 10, held: nil, isInUse: false, station: "A",
                                          others: [.init(number: 10, station: "B", isInUse: false)]), 10)
        XCTAssertEqual(TeamSerials.number(logNext: 10, held: nil, isInUse: false, station: "B",
                                          others: [.init(number: 10, station: "A", isInUse: false)]), 11)
    }

    func testANumberInUseIsKeptAndRespected() {
        XCTAssertEqual(TeamSerials.number(logNext: 12, held: 10, isInUse: true, station: "B",
                                          others: [.init(number: 10, station: "A", isInUse: false)]), 10)
        XCTAssertEqual(TeamSerials.number(logNext: 10, held: nil, isInUse: false, station: "A",
                                          others: [.init(number: 10, station: "B", isInUse: true)]), 11)
    }

    // MARK: The code

    func testACodeIsTheSameHoweverItIsTyped() {
        XCTAssertEqual(TeamCode.normalized("abcd-2345"), "ABCD2345")
        XCTAssertEqual(TeamCode.normalized(" ABCD 2345"), "ABCD2345")
        XCTAssertFalse(TeamCode.isUsable("ABC-2"))
        let made = TeamCode.make()
        XCTAssertTrue(TeamCode.isUsable(made))
        XCTAssertEqual(made.count, 9)
        XCTAssertTrue(TeamCode.normalized(made).allSatisfy(TeamCode.alphabet.contains))
    }

    // MARK: The wire

    func testMessagesSurviveBeingCutAnywhere() throws {
        let messages: [TeamMessage] = [.hello(hello(from: start, to: start)), .goodbye,
                                       .digest(["x": TeamStamp(ms: 1, counter: 2, station: "A")])]
        let stream = try messages.reduce(into: Data()) { $0.append(TeamFramer.frame(try $1.encoded())) }
        for size in [1, 3, 7, stream.count] {
            var framer = TeamFramer(), read: [TeamMessage] = []
            for at in stride(from: 0, to: stream.count, by: size) {
                read += try framer.receive(stream[at..<min(at + size, stream.count)]).map(TeamMessage.decoded)
            }
            XCTAssertEqual(read, messages, "pieces of \(size)")
        }
    }

    func testSomethingElseOnThePortIsRefused() {
        var framer = TeamFramer()
        XCTAssertThrowsError(try framer.receive(Data("GET / HTTP/1.1\r\n".utf8)))
    }

    func testStampsReadBackAndOrder() {
        let stamp = TeamStamp(ms: 5, counter: 1, station: "A.B")
        XCTAssertEqual(TeamStamp(stamp.description), stamp)
        XCTAssertNil(TeamStamp("5.1"))
        XCTAssertLessThan(TeamStamp(ms: 5, counter: 9, station: "Z"), TeamStamp(ms: 6, station: "A"))
        XCTAssertLessThan(TeamStamp(ms: 5, counter: 1, station: "A"), TeamStamp(ms: 5, counter: 2, station: "A"))
    }

    // MARK: Contest Setup handed over

    func testASetupLeavesThePersonalPartsBehind() {
        var log = ContestLog(partyID: "ksqp", myLocation: .inState(counties: ["SED"]))
        log.station.callsign = "W5XYZ"
        log.station.name = "Pat"
        log.station.email = "pat@example.com"
        log.station.address = "1 Main St"
        log.station.categoryOperator = .multiOp
        let setup = TeamSetup(log)
        XCTAssertEqual([setup.station.name, setup.station.email, setup.station.address], ["", "", ""])
        var mine = StationProfile()
        mine.callsign = "W0BH"
        mine.name = "Bo"
        let joined = setup.station(keeping: mine)
        XCTAssertEqual(joined.callsign, "W5XYZ")
        XCTAssertEqual(joined.categoryOperator, .multiOp)
        XCTAssertEqual(joined.name, "Bo")
    }
}
