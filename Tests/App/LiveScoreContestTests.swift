import XCTest
@testable import QSOPartyLogger

/// `LiveScore` for a contest that is its own exchange spec: the sidebar's
/// scoreboard comes out of the same fold as the score, once per log change,
/// and is absent for a party and for a report-only contest.
final class LiveScoreContestTests: XCTestCase {
    typealias C = OwnExchangeContests

    @MainActor
    private func live(_ contest: ContestDefinition, side: String, rows: [QSO]) -> (LiveScore, LogDocument) {
        let document = LogDocument()
        document.log = C.log(contest, side: side, rows: rows)
        let live = LiveScore(document: document)
        live.partyResolver = { _ in nil }
        live.contestResolver = { $0 == contest.id ? contest : nil }
        return (live, document)
    }

    private func sweepstakesRows() -> [QSO] {
        let sent = ["serial": "1", "prec": "A", "check": "71", "section": "NTX"]
        return [
            C.row("W1AW", minute: 0, sent: sent, rcvd: ["serial": "12", "prec": "B", "check": "38", "section": "CT"]),
            C.row("K5ZD", minute: 1, sent: sent, rcvd: ["serial": "40", "prec": "U", "check": "82", "section": "WMA"]),
        ]
    }

    @MainActor
    func testTheScoreboardIsTheFoldsOwn() throws {
        let contest = try C.sweepstakes()
        let (live, document) = live(contest, side: "all", rows: sweepstakesRows())
        let score = ScoreEngine.score(log: document.log, contest: contest)
        XCTAssertEqual(live.breakdown, score)
        XCTAssertEqual(live.contestScoreboard, ContestScoreboard.make(log: document.log, contest: contest, score: score))
        XCTAssertEqual(live.contestScoreboard?.multiplierCount, 2)
        XCTAssertEqual(live.breakdown.total, 8)
    }

    @MainActor
    func testTheScoreboardCostsNoSecondFoldAndFollowsTheLog() throws {
        let contest = try C.sweepstakes()
        let (live, document) = live(contest, side: "all", rows: sweepstakesRows())
        _ = live.breakdown
        _ = live.contestScoreboard
        _ = live.bandModeCounts
        XCTAssertEqual(live.foldCount, 1)

        document.log.qsos.append(C.row("N6TR", minute: 2, sent: ["serial": "3"],
                                       rcvd: ["serial": "7", "prec": "A", "check": "70", "section": "OR"]))
        XCTAssertEqual(live.contestScoreboard?.multiplierCount, 3)
        XCTAssertEqual(live.contestScoreboard?.classes.first?.worked, 3)
        XCTAssertEqual(live.foldCount, 2)
    }

    @MainActor
    func testAReportOnlyContestHasNoScoreboard() throws {
        let contest = try C.reportOnly()
        let (live, _) = live(contest, side: "all", rows: [C.row("W1AW", sent: ["rst": "599"], rcvd: ["rst": "599"])])
        XCTAssertNil(live.contestScoreboard, "POTA's and a special event's shape: the sidebar stays as it was")
        XCTAssertEqual(live.foldCount, 1)
    }

    @MainActor
    func testAPartyHasNoScoreboard() throws {
        let document = LogDocument()
        var log = ContestLog(partyID: "ksqp")
        log.station.callsign = "KE5CW"
        log.myLocation = .outOfState(location: "TX")
        document.log = log
        let live = LiveScore(document: document)
        XCTAssertNil(live.contestScoreboard)
    }
}
