import XCTest
@testable import QSOPartyLogger

/// Standing weekly sessions: a sponsor's formula ("Every Wednesday at
/// 1300 – 1400z…") turned into dated windows when asked, never stored as a
/// year of dates. Constitution Article 19 as amended 2026-12-07.
final class WeeklySessionTests: XCTestCase {

    private func utc(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    /// CWops' formula: Wednesday 1300 and 1900, Thursday 0300 and 0700.
    private let cwt = [
        WeeklySession(weekday: .wednesday, startUTC: "1300", minutes: 60),
        WeeklySession(weekday: .wednesday, startUTC: "1900", minutes: 60),
        WeeklySession(weekday: .thursday, startUTC: "0300", minutes: 60),
        WeeklySession(weekday: .thursday, startUTC: "0700", minutes: 60),
    ]

    private func party(extraKeys: String) throws -> PartyDefinition {
        let json = """
        {
          "schemaVersion": 1, "id": "weeklytest", "name": "Weekly Test",
          "cabrilloContest": "TEST", "homeState": "NA", "countyAbbrLength": 2,
          \(extraKeys)
          "validBands": ["40m", "20m"],
          "points": {"phone": 1, "cw": 1, "digital": 1},
          "dupeScope": "bandMode",
          "multipliers": {
            "inState":  {"classes": ["state"], "homeStateCountsViaCounty": false, "countScope": "perBand"},
            "outState": {"classes": ["state"], "homeStateCountsViaCounty": false, "countScope": "perBand"}
          },
          "bonuses": [], "counties": [], "hasHomeRegion": false
        }
        """
        return try PartyCatalog.decode(Data(json.utf8))
    }

    private let weeklyKeys = """
        "weeklySessions": [
          {"weekday": "monday", "startUTC": "0000", "minutes": 60},
          {"weekday": "friday", "startUTC": "2000", "minutes": 60}
        ],
        """

    // MARK: Expansion

    /// 2026-12-09 is a Wednesday and 2026-12-10 a Thursday — the sponsor's
    /// own printed 2026 table lists "9-10" for December's second week.
    func testAWeekOfSessionsLandsOnTheSponsorsDates() {
        let windows = WeeklySession.windows(cwt, around: utc(2026, 12, 9, 12))
            .filter { $0.start >= utc(2026, 12, 9) && $0.start < utc(2026, 12, 11) }
        XCTAssertEqual(windows.map(\.start), [
            utc(2026, 12, 9, 13), utc(2026, 12, 9, 19), utc(2026, 12, 10, 3), utc(2026, 12, 10, 7),
        ])
        XCTAssertEqual(windows.map(\.end), [
            utc(2026, 12, 9, 14), utc(2026, 12, 9, 20), utc(2026, 12, 10, 4), utc(2026, 12, 10, 8),
        ])
    }

    /// The reach is a week each way, so every session has exactly two
    /// occurrences near any moment — one behind or under way, one ahead.
    func testReachIsAWeekEachWay() {
        let windows = WeeklySession.windows(cwt, around: utc(2026, 12, 9, 12))
        XCTAssertEqual(windows.count, 8)
        XCTAssertEqual(windows.first?.start, utc(2026, 12, 2, 13))
        XCTAssertEqual(windows.last?.start, utc(2026, 12, 10, 7))
        XCTAssertEqual(windows, windows.sorted { $0.start < $1.start })
    }

    /// A session already under way at the start of the range is still found.
    func testASessionUnderWayAtTheRangeStartIsIncluded() {
        let session = WeeklySession(weekday: .wednesday, startUTC: "1300", minutes: 60)
        let windows = session.windows(from: utc(2026, 12, 9, 13, 30), to: utc(2026, 12, 9, 13, 45))
        XCTAssertEqual(windows.map(\.start), [utc(2026, 12, 9, 13)])
    }

    /// The year boundary needs nothing: 2026-12-30 is a Wednesday and
    /// 2027-01-06 the next one.
    func testTheFormulaCrossesTheNewYear() {
        let session = WeeklySession(weekday: .wednesday, startUTC: "1300", minutes: 60)
        let windows = session.windows(from: utc(2026, 12, 28), to: utc(2027, 1, 8))
        XCTAssertEqual(windows.map(\.start), [utc(2026, 12, 30, 13), utc(2027, 1, 6, 13)])
    }

    func testAMalformedStartIsInvalidAndExpandsToNothing() {
        for bad in ["13", "2500", "13:00", "1360", ""] {
            let session = WeeklySession(weekday: .monday, startUTC: bad, minutes: 60)
            XCTAssertFalse(session.isValid, bad)
            XCTAssertTrue(session.windows(from: utc(2026, 12, 1), to: utc(2026, 12, 31)).isEmpty, bad)
        }
        XCTAssertFalse(WeeklySession(weekday: .monday, startUTC: "0000", minutes: 0).isValid)
    }

    // MARK: Session identity

    func testAContactInsideASessionNamesIt() {
        XCTAssertEqual(WeeklySession.outing(cwt, firstContact: utc(2026, 12, 9, 13, 2)), "20261209T1300Z")
        XCTAssertEqual(WeeklySession.outing(cwt, firstContact: utc(2026, 12, 10, 3, 59)), "20261210T0300Z")
    }

    /// A contact logged a minute before the hour belongs to the session
    /// about to start, not to the one six hours earlier.
    func testAContactJustOutsideSnapsToTheNearestSession() {
        XCTAssertEqual(WeeklySession.outing(cwt, firstContact: utc(2026, 12, 9, 18, 59)), "20261209T1900Z")
        XCTAssertEqual(WeeklySession.outing(cwt, firstContact: utc(2026, 12, 9, 14, 3)), "20261209T1300Z")
    }

    func testSummaryReadsInWeekOrder() {
        XCTAssertEqual(WeeklySession.summary(cwt.reversed()),
                       "Weekly · Wed 1300Z · Wed 1900Z · Thu 0300Z · Thu 0700Z")
    }

    // MARK: The party field

    /// Article 4: a party with a dated schedule reads exactly as it did.
    func testADatedPartyReturnsItsOwnScheduleUntouched() throws {
        for party in PartyCatalog.loadBundled() where !(party.schedule ?? []).isEmpty {
            XCTAssertEqual(party.scheduleWindows(around: utc(2031, 3, 3)), party.schedule, party.id)
            XCTAssertTrue(party.weeklySessions.isEmpty || !(party.schedule ?? []).isEmpty, party.id)
        }
    }

    func testAPartyWithNeitherHasNoWindows() throws {
        let party = try party(extraKeys: "")
        XCTAssertNil(party.scheduleWindows(around: utc(2026, 12, 9)))
        XCTAssertTrue(party.weeklySessions.isEmpty)
    }

    func testAWeeklyPartyExpandsAroundTheDateAsked() throws {
        let party = try party(extraKeys: weeklyKeys)
        XCTAssertNil(party.schedule)
        XCTAssertEqual(party.weeklySessions.count, 2)
        // 2026-12-07 is a Monday, 2026-12-11 a Friday.
        let starts = party.scheduleWindows(around: utc(2026, 12, 8))?.map(\.start)
        XCTAssertEqual(starts, [
            utc(2026, 12, 4, 20), utc(2026, 12, 7, 0), utc(2026, 12, 11, 20), utc(2026, 12, 14, 0),
        ])
    }

    func testAMalformedSessionFailsTheFile() {
        let keys = #""weeklySessions": [{"weekday": "monday", "startUTC": "25:00", "minutes": 60}],"#
        XCTAssertThrowsError(try party(extraKeys: keys)) { error in
            XCTAssertEqual(error as? PartyValidationError, .badWeeklySession("monday 25:00"))
        }
    }

    func testLoweringCarriesTheSessions() throws {
        let party = try party(extraKeys: weeklyKeys)
        let contest = try PartyLowering.lower(party)
        XCTAssertEqual(contest.weeklySessions, party.weeklySessions)
        XCTAssertNil(contest.schedule)
    }

    /// The v2 form round-trips, and a file without the key decodes to none.
    func testContestDefinitionRoundTripsTheSessions() throws {
        let contest = try PartyLowering.lower(try party(extraKeys: weeklyKeys))
        let again = try ContestDefinition.decode(try contest.encoded())
        XCTAssertEqual(again.weeklySessions, contest.weeklySessions)
        let plain = try PartyLowering.lower(try party(extraKeys: ""))
        XCTAssertTrue(plain.weeklySessions.isEmpty)
    }

    // MARK: Consumers

    func testSuggestedPartyAndUpcomingSeeAWeeklySession() throws {
        let party = try party(extraKeys: weeklyKeys)
        let now = utc(2026, 12, 7, 0, 30)   // inside Monday's session
        let rows = UpcomingContests.upcoming(now: now, parties: [party], calendar: nil, records: [])
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].isLive, true)
        XCTAssertEqual(rows[0].nextWindow.start, utc(2026, 12, 7, 0))
        // Only the week still to come is listed — no year of dates, and not
        // last Friday's session.
        XCTAssertEqual(rows[0].windows.map(\.start),
                       [utc(2026, 12, 7, 0), utc(2026, 12, 11, 20), utc(2026, 12, 14, 0)])

        let between = UpcomingContests.upcoming(now: utc(2026, 12, 8), parties: [party], calendar: nil, records: [])
        XCTAssertEqual(between[0].isLive, false)
        XCTAssertEqual(between[0].nextWindow.start, utc(2026, 12, 11, 20))
    }

    // MARK: History

    private func qso(_ call: String, at date: Date) -> QSO {
        QSO(timestampUTC: date, call: call, band: .m20, modeClass: .cw, rawMode: "CW",
            rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: "MA")
    }

    private func record(_ qsos: [QSO], sessions: [WeeklySession]) -> ContestRecord? {
        let log = ContestLog(partyID: "weeklytest", station: StationProfile(callsign: "KE5CW"),
                             myLocation: .outOfState(location: "TX"), qsos: qsos)
        return ContestRecord.make(from: log, snapshot: ScoreSnapshot.countsOnly(log: log), updatedAt: Date(),
                                  sourceFileName: nil, sessions: sessions)
    }

    /// Two sessions in one year are two records; two files for one session
    /// still share an identity and fold.
    func testEachSessionIsItsOwnHistoryRecord() throws {
        let first = try XCTUnwrap(record([qso("K1RV", at: utc(2026, 12, 9, 13, 5))], sessions: cwt))
        let second = try XCTUnwrap(record([qso("K1RV", at: utc(2026, 12, 9, 19, 5))], sessions: cwt))
        let copy = try XCTUnwrap(record([qso("N1DC", at: utc(2026, 12, 9, 13, 40)),
                                         qso("K1RV", at: utc(2026, 12, 9, 13, 5))], sessions: cwt))
        XCTAssertEqual(first.outing, "20261209T1300Z")
        XCTAssertEqual(second.outing, "20261209T1900Z")
        XCTAssertNotEqual(first.identity, second.identity)
        XCTAssertEqual(first.identity, copy.identity)
    }

    /// Every contest without weekly sessions keeps the identity it had.
    func testADatedContestHasNoOuting() throws {
        let plain = try XCTUnwrap(record([qso("K1RV", at: utc(2026, 12, 9, 13, 5))], sessions: []))
        XCTAssertNil(plain.outing)
        XCTAssertEqual(plain.id, "weeklytest|2026|KE5CW")
    }
}
