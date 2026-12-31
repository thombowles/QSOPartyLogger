import XCTest
@testable import QSOPartyLogger

/// What the score sidebar says for a special event log: how many contacts,
/// how fast, and how far they reached — and nothing about a score, because
/// an event log has none.
///
/// A SwiftUI body cannot be asserted on, so the words and the rows live in
/// pure functions (`EventSpread`, `ScoreSidebar.figures`).
final class EventSpreadTests: XCTestCase {

    private let t0 = Date(timeIntervalSince1970: 1_770_000_000)

    // MARK: The spread line

    func testTheSpreadLineCountsStatesAndDX() {
        XCTAssertEqual(EventSpread.line(states: 12, dx: 3), "12 states · 3 DX")
        XCTAssertEqual(EventSpread.line(states: 1, dx: 0), "1 state · 0 DX")
        XCTAssertEqual(EventSpread.line(states: 0, dx: 2), "0 states · 2 DX")
    }

    func testNothingWorkedDrawsNoLine() {
        XCTAssertNil(EventSpread.line(states: 0, dx: 0))
    }

    // MARK: The totals card

    private func eventScore(dupe: Bool) throws -> ScoreEngine.ScoreBreakdown {
        let contest = try XCTUnwrap(ContestCatalog.contest(id: "specialevent"))
        var log = ContestLog(partyID: "specialevent")
        log.station.callsign = "W1AW/5"
        log.station.operators = "KE5CW"
        let calls = dupe ? ["W0BH", "W0BH"] : ["W0BH", "K5AAA"]
        log.qsos = calls.enumerated().map { index, call in
            QSO(timestampUTC: t0.addingTimeInterval(Double(index) * 60), call: call,
                band: .m20, modeClass: .phone, rawMode: "SSB", freqKHz: 14250,
                rstSent: "59", rstRcvd: "59", myLoc: "", theirLoc: "")
        }
        return ScoreEngine.score(log: log, contest: contest)
    }

    /// No Points, Mults or Bonus rows — they would all read zero, and a row
    /// of zeros says "you scored nothing" about a log that was never scored.
    func testAnEventLogShowsNoScoreFigures() throws {
        let clean = ScoreSidebar.figures(score: try eventScore(dupe: false),
                                         party: nil, eventLog: true)
        XCTAssertEqual(clean.map(\.label), [])

        let dupes = ScoreSidebar.figures(score: try eventScore(dupe: true),
                                         party: nil, eventLog: true)
        XCTAssertEqual(dupes.map(\.label), ["Dupes"], "a dupe is still worth knowing about")
        XCTAssertEqual(dupes.map(\.value), ["1"])
    }

    /// The headline is the contact count where a score would be.
    func testAnEventLogHeadlinesItsContactCount() throws {
        let score = try eventScore(dupe: true)
        let headline = ScoreSidebar.headline(score: score, eventLog: true)
        XCTAssertEqual(headline.heading, "QSOS")
        XCTAssertEqual(headline.value, 1, "valid contacts — the dupe is not one")
    }

    /// The combined May log is four contests with four scores, shown beside
    /// each: its card counts contacts too.
    func testACombinedLogHasNoOneScore() throws {
        XCTAssertTrue(ScoreSidebar.hasNoOneScore(party: PartyCatalog.party(id: "in7qpne"), eventLog: false))
        XCTAssertTrue(ScoreSidebar.hasNoOneScore(party: nil, eventLog: true))
        XCTAssertFalse(ScoreSidebar.hasNoOneScore(party: PartyCatalog.party(id: "inqp"), eventLog: false))
    }

    /// Every other log's card is what it always was.
    func testAnyOtherLogKeepsItsScoreCard() throws {
        let score = try eventScore(dupe: true)
        XCTAssertEqual(ScoreSidebar.figures(score: score, party: nil, eventLog: false).map(\.label),
                       ["QSOs", "Points", "Mults", "Bonus", "Dupes"])
        let headline = ScoreSidebar.headline(score: score, eventLog: false)
        XCTAssertEqual(headline.heading, "SCORE")
        XCTAssertEqual(headline.value, score.total)
    }
}
