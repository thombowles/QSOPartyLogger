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
