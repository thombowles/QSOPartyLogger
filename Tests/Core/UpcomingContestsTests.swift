import XCTest
@testable import QSOPartyLogger

final class UpcomingContestsTests: XCTestCase {

    private var calendar: ChallengeCalendar!
    private var parties: [PartyDefinition]!

    override func setUpWithError() throws {
        calendar = try XCTUnwrap(ChallengeCalendar.loadBundled())
        parties = try Self.season2026(PartyCatalog.loadBundled())
    }

    /// The bundled parties, with the ones these tests name put back on their
    /// 2026 dates. Each party's file moves to the next year when its sponsor
    /// prints the date; the list's order is what is tested here, not which
    /// year a sponsor has reached.
    private static func season2026(_ bundled: [PartyDefinition]) throws -> [PartyDefinition] {
        let dates: [String: [(String, String)]] = [
            "alqp": [("2026-07-25T15:00:00Z", "2026-07-26T03:00:00Z")],
            "fobb": [("2026-07-26T17:00:00Z", "2026-07-26T21:00:00Z")],
            "naqpcw": [("2026-08-01T18:00:00Z", "2026-08-02T06:00:00Z")],
            "mdc": [("2026-08-08T14:00:00Z", "2026-08-09T04:00:00Z")],
            "ksqp": [("2026-08-29T14:00:00Z", "2026-08-30T02:00:00Z")],
            "njqp": [("2026-09-12T14:00:00Z", "2026-09-13T02:00:00Z")],
        ]
        return try bundled.map { party in
            guard let windows = dates[party.id] else { return party }
            let url = try XCTUnwrap(Bundle.main.url(forResource: party.id, withExtension: "json", subdirectory: "Parties"))
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            json["schedule"] = windows.map { ["start": $0.0, "end": $0.1] }
            return try PartyCatalog.decode(JSONSerialization.data(withJSONObject: json))
        }
    }

    private func instant(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }

    private func upcoming(now: String, records: [ContestRecord] = []) -> [UpcomingContest] {
        UpcomingContests.upcoming(
            now: instant(now), parties: parties, calendar: calendar, records: records
        )
    }

    func testNextContestOnJulyMorningIsAlabama() {
        let list = upcoming(now: "2026-07-25T12:00:00Z")
        let first = try? XCTUnwrap(list.first)
        XCTAssertEqual(first?.partyID, "alqp")
        XCTAssertEqual(first?.dateSource, .partyDefinition)
        XCTAssertEqual(first?.isLive, false)
        XCTAssertEqual(first?.isApproved, true)
        XCTAssertEqual(first?.nextWindow.start, instant("2026-07-25T15:00:00Z"))
        // Sorted by next start: FOBB's July running is the very next day,
        // then the K1USN SST's standing Monday 0000Z session (Jul 27),
        // ICWC's MST at 1300Z the same day and CWops' CWT on Wednesday
        // (Jul 29, 1300Z), the WRT on Thursday night (Fri Jul 31, 0145Z),
        // NAQP CW on Aug 1 and Maryland-DC on Aug 8 — bundled non-Challenge
        // contests take their place in the list like any other.
        XCTAssertEqual(list.dropFirst().first?.partyID, "fobb")
        XCTAssertEqual(list.dropFirst().first?.isApproved, false)
        XCTAssertEqual(list.dropFirst().first?.nextWindow.start,
                       instant("2026-07-26T17:00:00Z"))
        XCTAssertEqual(list.dropFirst(2).first?.partyID, "sst")
        XCTAssertEqual(list.dropFirst(2).first?.nextWindow.start,
                       instant("2026-07-27T00:00:00Z"))
        XCTAssertEqual(list.dropFirst(3).first?.partyID, "mst")
        XCTAssertEqual(list.dropFirst(3).first?.nextWindow.start,
                       instant("2026-07-27T13:00:00Z"))
        XCTAssertEqual(list.dropFirst(4).first?.partyID, "cwt")
        XCTAssertEqual(list.dropFirst(4).first?.nextWindow.start,
                       instant("2026-07-29T13:00:00Z"))
        XCTAssertEqual(list.dropFirst(5).first?.partyID, "wrt")
        XCTAssertEqual(list.dropFirst(5).first?.nextWindow.start,
                       instant("2026-07-31T01:45:00Z"))
        XCTAssertEqual(list.dropFirst(6).first?.partyID, "naqpcw")
        XCTAssertEqual(list.dropFirst(6).first?.isApproved, false)
        XCTAssertEqual(list.dropFirst(7).first?.partyID, "mdc")
    }

    func testLiveWindowIsFlaggedAndStaysFirst() {
        let list = upcoming(now: "2026-07-25T16:00:00Z")   // inside ALQP's window
        XCTAssertEqual(list.first?.partyID, "alqp")
        XCTAssertEqual(list.first?.isLive, true)
    }

    /// Contests the app has no definition for still appear, dated by the
    /// challenge's own calendar and labeled as such.
    ///
    /// **The example is computed, not named.** This test used to hard-code
    /// Louisiana, which stopped being calendar-only the moment LAQP was bundled
    /// — the same rot that moved the user-party fixture three times in one day.
    /// It now asks the calendar for any contest with no bundled party, so it
    /// keeps testing the real behaviour as parties land. When every approved
    /// contest is bundled there is nothing left to test, and it says so rather
    /// than passing vacuously.
    func testCalendarOnlyContestsAppearAsCalendarSourced() throws {
        let bundledIDs = Set(parties.map(\.id))
        let unmapped = calendar.approvedContests.filter {
            $0.partyID == nil || !bundledIDs.contains($0.partyID!)
        }
        try XCTSkipIf(
            unmapped.isEmpty,
            "every approved contest now has a bundled party — nothing is calendar-only"
        )

        let list = UpcomingContests.upcoming(
            now: instant("2026-01-01T00:00:00Z"),
            parties: parties, calendar: calendar, records: []
        )
        let names = Set(unmapped.map(\.name))
        let row = try XCTUnwrap(list.first { names.contains($0.name) },
                                "a calendar-only contest should still be listed")
        XCTAssertNil(row.partyID)
        XCTAssertEqual(row.dateSource, .challengeCalendar)
        XCTAssertEqual(row.isApproved, true)

        // ...while a bundled party in the same list comes from its own schedule.
        let alabama = try XCTUnwrap(list.first { $0.partyID == "alqp" })
        XCTAssertEqual(alabama.dateSource, .partyDefinition)
    }

    /// The calendar's NJQP row is known-wrong (Sep 19); the sponsor says
    /// Sep 12 and the bundled schedule must win.
    func testSponsorScheduleBeatsCalendarForNJQP() throws {
        let list = upcoming(now: "2026-09-01T00:00:00Z")
        let njqp = try XCTUnwrap(list.first { $0.partyID == "njqp" })
        let party = try XCTUnwrap(parties.first { $0.id == "njqp" })
        XCTAssertEqual(njqp.dateSource, .partyDefinition)
        XCTAssertEqual(njqp.nextWindow, party.schedule?.first)
        XCTAssertEqual(njqp.nextWindow.start, instant("2026-09-12T14:00:00Z"))
        // And no phantom duplicate row from the calendar's name.
        XCTAssertEqual(list.filter { $0.name == "New Jersey QSO Party" }.count, 1)
    }

    /// The challenge's approved list spells two contests differently than
    /// their sponsors do: "Maryland/DC QSO Party" for the sponsor's
    /// "Maryland-DC QSO Party", "Washington State Salmon Run" for "Washington
    /// Salmon Run". Both spellings are sourced — the site's list and the
    /// sponsor's own rules — so neither may be hand-edited into agreement, and
    /// dedup by name alone listed each of those contests twice. The calendar
    /// row already carries the bundled party's id; that is what has to claim it.
    ///
    /// **Computed, not named.** Every id-mapped contest is checked, so a
    /// spelling that diverges in some future calendar is caught for free.
    func testCalendarNeverAddsAPhantomRowForABundledParty() throws {
        let scheduled = Set(parties.filter { !($0.schedule ?? []).isEmpty }.map(\.id))
        let mapped = calendar.approvedContests.filter { $0.partyID.map(scheduled.contains) ?? false }
        XCTAssertFalse(mapped.isEmpty, "the calendar maps bundled parties by id")

        let list = upcoming(now: "2026-01-01T00:00:00Z")   // whole season ahead
        let byName = Dictionary(grouping: list, by: \.name)

        for contest in mapped {
            let party = try XCTUnwrap(parties.first { $0.id == contest.partyID })
            let rows = byName[contest.name, default: []]
                + (contest.name == party.name ? [] : byName[party.name, default: []])
            XCTAssertEqual(
                rows.count, 1,
                "\(party.name) (\(party.id)) should list once, got \(rows.map(\.name))"
            )
            XCTAssertEqual(rows.first?.partyID, party.id)
            XCTAssertEqual(rows.first?.dateSource, .partyDefinition)
        }

        // `UpcomingContest.id` is the name — a repeat would also collide in
        // any SwiftUI ForEach over this list.
        XCTAssertEqual(Set(list.map(\.id)).count, list.count, "row ids must be unique")
    }

    func testEnteredThisYearComesFromRecords() throws {
        var log = ContestLog(partyID: "ksqp")
        log.station.callsign = "KE5CW"
        log.qsos = [QSO(
            timestampUTC: instant("2026-08-29T15:00:00Z"),
            call: "W0AAA", band: .m20, modeClass: .cw, rawMode: "CW",
            rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: "SED"
        )]
        let record = try XCTUnwrap(ContestRecord.make(
            from: log,
            snapshot: ScoreSnapshot.countsOnly(log: log),
            updatedAt: instant("2026-08-29T15:00:00Z"),
            sourceFileName: nil
        ))

        let list = upcoming(now: "2026-08-01T00:00:00Z", records: [record])
        XCTAssertEqual(list.first { $0.partyID == "ksqp" }?.enteredThisYear, true)
        XCTAssertEqual(list.first { $0.partyID == "tqp" }?.enteredThisYear, false)
    }

    /// With the dated season over, what is left is what never ends: the
    /// standing weekly contests, each with its next session. 2026-12-01 is
    /// a Tuesday; ICWC's MST runs at 0300Z that day, CWops' CWT on
    /// Wednesday at 1300Z, the WRT on Friday at 0145Z (Thursday night in
    /// the US), and the K1USN SST's next session is Friday 2000Z. After them
    /// come the parties already dated for 2027, soonest first.
    func testSeasonOverLeavesTheWeeklyContestsAndNextYearsParties() {
        let list = upcoming(now: "2026-12-01T00:00:00Z")
        let weekly = list.prefix(4)
        XCTAssertEqual(weekly.map(\.partyID), ["mst", "cwt", "wrt", "sst"])
        XCTAssertEqual(weekly.map(\.nextWindow.start),
                       [instant("2026-12-01T03:00:00Z"), instant("2026-12-02T13:00:00Z"),
                        instant("2026-12-04T01:45:00Z"), instant("2026-12-04T20:00:00Z")])
        XCTAssertEqual(weekly.map(\.isApproved), [false, false, false, false])

        let dated = list.dropFirst(4)
        let year = instant("2027-01-01T00:00:00Z")
        XCTAssertEqual(Set(dated.compactMap(\.partyID)),
                       Set(parties.filter { ($0.schedule ?? []).contains { $0.start >= year } }.map(\.id)))
        XCTAssertTrue(dated.contains { $0.partyID == "naqprtty" })
        XCTAssertEqual(dated.map(\.nextWindow.start), dated.map(\.nextWindow.start).sorted())
    }

    /// A user-installed party whose name matches a calendar contest takes
    /// over that row — its (sponsor-sourced) schedule wins, no duplicate.
    ///
    /// **This fixture no longer depends on any party staying unbundled.** It was
    /// Minnesota, then Wisconsin, then Virginia, and each in turn got bundled
    /// and broke it — three rotations in one day. The invariant under test is
    /// only that a party the calendar cannot map *by id* is still matched *by
    /// name*, so the durable way to stage it is to drop the bundled party from
    /// the input and hand in a same-named one under an id the calendar has never
    /// heard of. Nothing here rots when the next party lands.
    func testUserPartyReplacesCalendarRowByName() throws {
        let withoutVirginia = parties.filter { $0.id != "vaqp" }
        XCTAssertEqual(withoutVirginia.count, parties.count - 1, "VAQP is bundled and removed")

        let virginia = try PartyCatalog.decode(Data("""
        {
          "schemaVersion": 1,
          "id": "my-own-virginia",
          "name": "Virginia QSO Party",
          "cabrilloContest": "VAQP",
          "homeState": "VA",
          "countyAbbrLength": 3,
          "validBands": ["80m", "40m", "20m"],
          "points": { "phone": 1, "cw": 2, "digital": 2 },
          "dupeScope": "bandMode",
          "multipliers": {
            "inState":  { "classes": ["county", "state"], "homeStateCountsViaCounty": true, "countScope": "once" },
            "outState": { "classes": ["county"], "homeStateCountsViaCounty": false, "countScope": "once" }
          },
          "bonuses": [],
          "schedule": [ { "start": "2026-03-21T14:00:00Z", "end": "2026-03-22T04:00:00Z" } ],
          "counties": [ { "abbr": "ACC", "name": "Accomack" } ]
        }
        """.utf8))

        let list = UpcomingContests.upcoming(
            now: instant("2026-02-01T00:00:00Z"),
            parties: withoutVirginia + [virginia],
            calendar: calendar,
            records: []
        )
        let rows = list.filter { $0.name == "Virginia QSO Party" }
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.partyID, "my-own-virginia")
        XCTAssertEqual(rows.first?.dateSource, .partyDefinition)
        XCTAssertEqual(rows.first?.isApproved, true)
    }

    // MARK: Contests that are their own exchange spec

    private func dated(_ id: String, _ name: String, _ windows: [(String, String)]) -> ContestDefinition {
        ContestDefinition(
            id: id, name: name, family: .dx,
            schedule: windows.map { .init(start: instant($0.0), end: instant($0.1)) },
            bands: [.m10], modeClasses: [.cw],
            sides: [Side(id: "all", label: "Everyone", predicate: .always, workedPredicate: .always)],
            exchange: [ExchangeElement(id: "rst", kind: .rst, sentBy: ["all": .init()])],
            multipliers: [], points: [PointRule(points: 1)], dupe: DupeRule(scope: .band),
            cabrillo: CabrilloSpec(contest: "X", location: .state))
    }

    func testADatedContestJoinsTheListFromItsOwnSchedule() {
        let ten = dated("ten", "Ten Metre Test", [("2026-12-12T00:00:00Z", "2026-12-14T00:00:00Z")])
        let undated = ContestDefinition(
            id: "program", name: "A Program", family: .program, bands: [.m20], modeClasses: [.cw],
            sides: [Side(id: "all", label: "Everyone", predicate: .always, workedPredicate: .always)],
            exchange: [ExchangeElement(id: "rst", kind: .rst, sentBy: ["all": .init()])],
            multipliers: [], points: [PointRule(points: 1)], dupe: DupeRule(scope: .band),
            cabrillo: CabrilloSpec(contest: "X", location: .state))
        let before = UpcomingContests.upcoming(now: instant("2026-12-07T00:00:00Z"), parties: parties,
                                               contests: [ten, undated], calendar: calendar, records: [])
        let row = before.first { $0.partyID == "ten" }
        XCTAssertEqual(row?.name, "Ten Metre Test")
        XCTAssertEqual(row?.dateSource, .partyDefinition)
        XCTAssertEqual(row?.isLive, false)
        XCTAssertEqual(row?.isApproved, false, "not a State QSO Party")
        XCTAssertFalse(before.contains { $0.partyID == "program" }, "no dates, no row")

        let during = UpcomingContests.upcoming(now: instant("2026-12-12T18:00:00Z"), parties: parties,
                                               contests: [ten], calendar: calendar, records: [])
        XCTAssertEqual(during.first { $0.partyID == "ten" }?.isLive, true)
        let after = UpcomingContests.upcoming(now: instant("2026-12-14T00:00:01Z"), parties: parties,
                                              contests: [ten], calendar: calendar, records: [])
        XCTAssertFalse(after.contains { $0.partyID == "ten" }, "its windows have passed")
    }

    func testAPartyOfTheSameIDKeepsItsRowAndTheDefaultIsNoContests() {
        let shadow = dated("ksqp", "Kansas, as a contest", [("2027-08-28T14:00:00Z", "2027-08-29T20:00:00Z")])
        let now = instant("2026-07-25T12:00:00Z")
        let with = UpcomingContests.upcoming(now: now, parties: parties, contests: [shadow], calendar: calendar, records: [])
        let without = UpcomingContests.upcoming(now: now, parties: parties, calendar: calendar, records: [])
        XCTAssertEqual(with, without)
    }
}
