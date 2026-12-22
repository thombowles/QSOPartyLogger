import XCTest
@testable import QSOPartyLogger

/// The score card's hours used and hours left (docs/PARTIES.md, the contests
/// with an operating-time limit).
final class OperatingHoursTests: XCTestCase {
    private let start = ISO8601DateFormatter().date(from: "2027-01-02T18:00:00Z")!
    private func at(_ minute: Int) -> Date { start.addingTimeInterval(Double(minute) * 60) }
    private func row(_ minute: Int, call: String = "W1AW") -> QSO {
        QSO(timestampUTC: at(minute), call: call, band: .m20, modeClass: .digital, rawMode: "RTTY",
            rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: "CT")
    }
    /// An hour on the air with no gap long enough to be a break.
    private var hour: [QSO] { [row(0), row(20), row(40), row(60)] }
    /// 30 hours, as the Roundup and Sweepstakes run.
    private func limit(max: Int = 1440, off: Int = 30, breaks: Int? = nil) -> OperatingHours.Limit {
        .init(rule: OperatingTimeRule(maxMinutes: max, minOffMinutes: off, maxOffPeriods: breaks),
              windows: [.init(start: start, end: at(1800))])
    }

    func testNothingUsedBeforeTheFirstContact() {
        let h = OperatingHours.reading(rows: [], limit: limit(), now: at(90))
        XCTAssertEqual(h.usedMinutes, 0)
        XCTAssertEqual(h.leftMinutes, 1440)
        XCTAssertEqual(h.status, .none)
    }

    func testTheClockRunsOnSinceTheLastContact() {
        let h = OperatingHours.reading(rows: hour, limit: limit(), now: at(63))
        XCTAssertEqual(h.usedMinutes, 63)
        XCTAssertEqual(h.leftMinutes, 1440 - 63)
        XCTAssertEqual(h.status, .none, "three minutes is a slow band, not a break")
    }

    /// Thirty empty minutes: a contact at minute 91 after one at minute 60.
    func testAPauseBecomesOffTimeWhenTheRuleSaysSo() {
        let waiting = OperatingHours.reading(rows: hour, limit: limit(), now: at(90))
        XCTAssertEqual(waiting.usedMinutes, 90)
        XCTAssertEqual(waiting.status, .breakCounts(from: at(91)))
        XCTAssertEqual(waiting.statusText, "Off time if you stay off until 1931Z")

        let off = OperatingHours.reading(rows: hour, limit: limit(), now: at(91))
        XCTAssertEqual(off.usedMinutes, 60, "the pause comes back")
        XCTAssertEqual(off.status, .onBreak(minutes: 30))
        XCTAssertEqual(off.statusText, "On a break: 0:30 off so far")
    }

    /// The Roundup credits two breaks and no more.
    func testAThirdRoundupBreakIsTimeUsed() {
        let rows = [row(0), row(100), row(200), row(210)]
        let h = OperatingHours.reading(rows: rows, limit: limit(breaks: 2), now: at(260))
        XCTAssertEqual(h.breaksText, "2 of 2")
        XCTAssertEqual(h.status, .noBreaksLeft)
        XCTAssertEqual(h.usedMinutes, 60, "10 on the air and 50 idle")
        // Longer than an earlier break, it takes that one's place.
        let longer = OperatingHours.reading(rows: rows, limit: limit(breaks: 2), now: at(400))
        XCTAssertEqual(longer.status, .onBreak(minutes: 189))
        XCTAssertEqual(longer.breaksText, "2 of 2")
    }

    func testTheLimitIsReachedWhenAContactNowWouldNotScore() {
        let rows = stride(from: 0, through: 600, by: 20).map { row($0) }
        let atLimit = OperatingHours.reading(rows: rows, limit: limit(max: 600), now: at(600))
        XCTAssertEqual(atLimit.leftMinutes, 0)
        XCTAssertEqual(atLimit.status, .none, "a contact in this minute still counts")
        let over = OperatingHours.reading(rows: rows, limit: limit(max: 600), now: at(601))
        XCTAssertEqual(over.usedMinutes, 600)
        XCTAssertEqual(over.status, .limitReached)
        XCTAssertTrue(over.isLow)
    }

    /// After the contest a log reads what it used, whatever the time is.
    func testAFinishedLogStandsStill() {
        let rows = hour
        for now in [at(1800), at(100_000)] {
            let h = OperatingHours.reading(rows: rows, limit: limit(), now: now)
            XCTAssertEqual(h.usedMinutes, 60)
            XCTAssertEqual(h.status, .none)
        }
    }

    /// Practice outside the contest runs too, until it is left alone.
    func testAPracticeLogRunsUntilItIsLeftIdle() {
        let rows = [row(-5000), row(-4990)]
        XCTAssertEqual(OperatingHours.reading(rows: rows, limit: limit(), now: at(-4980)).usedMinutes, 20)
        XCTAssertEqual(OperatingHours.reading(rows: rows, limit: limit(), now: at(-4000)).usedMinutes, 10)
    }

    func testAClockBehindTheLastContactIsNotMeasured() {
        XCTAssertEqual(OperatingHours.reading(rows: hour, limit: limit(), now: at(30)).usedMinutes, 60)
    }

    // MARK: The bundled contests

    func testTheLimitsThatReachTheCard() throws {
        let naqp = try XCTUnwrap(PartyCatalog.party(id: "naqprtty"))
        XCTAssertEqual(OperatingHours.Limit(party: naqp, standalone: nil)?.rule.maxMinutes, 600)
        for (id, minutes) in [("arrlrtty", 1440), ("cqwpxrtty", 1800)] {
            let contest = try XCTUnwrap(ContestCatalog.contest(id: id))
            let limit = try XCTUnwrap(OperatingHours.Limit(party: nil, standalone: contest), id)
            XCTAssertEqual(limit.rule.maxMinutes, minutes, id)
            XCTAssertFalse(limit.windows.isEmpty, id)
        }
        XCTAssertNil(OperatingHours.Limit(party: try XCTUnwrap(PartyCatalog.party(id: "ksqp")), standalone: nil))
        XCTAssertNil(OperatingHours.Limit(party: nil, standalone: nil))
    }

    /// The card and the score agree, and a multi-operator entry has no limit.
    func testTheCardReadsWhatTheScoreCounted() throws {
        let naqp = try XCTUnwrap(PartyCatalog.party(id: "naqprtty"))
        let limit = try XCTUnwrap(OperatingHours.Limit(party: naqp, standalone: nil))
        let opening = try XCTUnwrap(limit.windows.first).start
        var log = ContestLog(partyID: "naqprtty")
        log.myLocation = .outOfState(location: "TX")
        log.qsos = [0, 20, 40].map { minute in
            QSO(timestampUTC: opening.addingTimeInterval(Double(minute) * 60), call: "K\(minute)A", band: .m20,
                modeClass: .digital, rawMode: minute == 40 ? "FT8" : "RTTY", rstSent: "", rstRcvd: "",
                nameSent: "TOM", nameRcvd: "BOB", myLoc: "TX", theirLoc: "CT")
        }
        let score = ScoreEngine.score(log: log, party: naqp)
        let later = opening.addingTimeInterval(400 * 3600)
        let h = try XCTUnwrap(OperatingHours.reading(log: log, score: score, limit: limit, now: later))
        XCTAssertEqual(h.usedMinutes, 20, "the FT8 row is not a contest row")
        XCTAssertEqual(h.usedMinutes, score.operatedMinutes)
        log.station.categoryOperator = .multiOp
        XCTAssertNil(OperatingHours.reading(log: log, score: score, limit: limit, now: later))
    }
}
