import XCTest
@testable import QSOPartyLogger

/// The log table for a contest that is its own exchange spec: the `Pts`
/// column prints what the engine paid the row — as it does for a party — and
/// the exchange columns make room for a longer exchange. A log with no party
/// and no such contest (POTA, a special event) still reads `-`.
final class LogTableContestTests: XCTestCase {
    typealias C = OwnExchangeContests

    func testPointsColumnPrintsWhatTheEnginePaidAContestRow() throws {
        let c = try C.sweepstakes()
        let sent = ["serial": "1", "prec": "A", "check": "71", "section": "NTX"]
        let first = C.row("W1AW", minute: 0, sent: sent, rcvd: ["serial": "12", "prec": "B", "check": "38", "section": "CT"])
        let again = C.row("W1AW", minute: 1, band: .m40, kHz: 7042, sent: sent,
                          rcvd: ["serial": "40", "prec": "B", "check": "38", "section": "CT"])
        let short = C.row("K1ABC", minute: 2, sent: sent, rcvd: ["serial": "5"])
        let log = C.log(c, side: "all", rows: [first, again, short])
        let score = ScoreEngine.score(log: log, contest: c)

        XCTAssertEqual(LogTable.pointsText(for: first, score: score, party: nil, contestScores: true), "2")
        XCTAssertEqual(LogTable.pointsText(for: again, score: score, party: nil, contestScores: true), "0", "a dupe")
        XCTAssertEqual(LogTable.pointsText(for: short, score: score, party: nil, contestScores: true), "0",
                       "a required element missing: no credit")
    }

    func testALogWithNoPartyAndNoSuchContestStillReadsADash() throws {
        let row = C.row("W1AW", sent: ["rst": "59"], rcvd: ["rst": "59"])
        XCTAssertEqual(LogTable.pointsText(for: row, score: .init(), party: nil), "-")
        XCTAssertEqual(LogTable.pointsText(for: row, score: .init(), party: nil, contestScores: false), "-")
    }

    func testExchangeColumnsWidenOnlyForALongExchange() {
        XCTAssertEqual(LogTable.exchangeWidth(elements: nil), 100, "every party, POTA, a special event")
        XCTAssertEqual(LogTable.exchangeWidth(elements: 2), 100)
        XCTAssertEqual(LogTable.exchangeWidth(elements: 3), 100)
        XCTAssertEqual(LogTable.exchangeWidth(elements: 4), 128, "Sweepstakes' four elements")
    }
}
