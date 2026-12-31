import XCTest
@testable import QSOPartyLogger

/// Missouri QSO Party — BEARS-St. Louis (`WØMA`). Built from the sponsor's
/// official 2026 rules PDF and its Missouri County Listing, read verbatim
/// 2026-07-26. See docs/research/moqp_rules.md.
///
/// **The party with the most bonus rules in the repo** — five, of which two fit,
/// two do not, and one is not about QSOs at all.
final class MissouriQSOPartyTests: XCTestCase {

    var moqp: PartyDefinition!

    override func setUpWithError() throws {
        moqp = try XCTUnwrap(PartyCatalog.party(id: "moqp"), "bundled MOQP should load")
    }

    var seq: TimeInterval = 0
    func qso(
        call: String = "W0ABC",
        band: Band = .m20,
        mode: ModeClass = .cw,
        my: String = "TX",
        their: String = "SLC"
    ) -> QSO {
        seq += 60
        return QSO(
            timestampUTC: Date(timeIntervalSince1970: 1_775_916_000 + seq),  // 2026-04-11 14:00Z
            call: call, band: band, modeClass: mode,
            rawMode: mode == .phone ? "SSB" : mode == .cw ? "CW" : "RTTY",
            rstSent: mode == .phone ? "59" : "599",
            rstRcvd: mode == .phone ? "59" : "599",
            myLoc: my, theirLoc: their
        )
    }

    func outLog(_ qsos: [QSO]) -> ContestLog {
        var log = ContestLog(partyID: "moqp")
        log.myLocation = .outOfState(location: "TX")
        log.qsos = qsos
        return log
    }

    func inLog(
        _ qsos: [QSO],
        from county: String = "SLC",
        station: StationProfile.CategoryStation = .fixed
    ) -> ContestLog {
        var log = ContestLog(partyID: "moqp")
        log.myLocation = .inState(counties: [county])
        log.station.categoryStation = station
        log.qsos = qsos
        return log
    }

    // MARK: Entities — 115, because St. Louis City is not a county

    func testEntityCount() {
        XCTAssertEqual(moqp.counties.count, 115,
                       "Missouri's 114 counties plus the independent City of St. Louis")
        XCTAssertEqual(Set(moqp.counties.map(\.abbr)).count, 115)
        XCTAssertEqual(Set(moqp.counties.map(\.name)).count, 115)
        XCTAssertEqual(moqp.countyAbbrLengths, [3], "uniformly 3 letters")
    }

    /// **The trap this party turns on.** Two adjacent, differently governed
    /// entities whose names differ by one word and whose codes share all three
    /// letters in a different order.
    func testStLouisCityIsSTLAndStLouisCountyIsSLC() {
        XCTAssertEqual(moqp.county(for: "STL")?.name, "St. Louis City")
        XCTAssertEqual(moqp.county(for: "SLC")?.name, "St. Louis County")
    }

    /// Five `C-l` codes, and the one that contracts is Caldwell.
    func testTheFiveCLCodes() {
        XCTAssertEqual(moqp.county(for: "CAL")?.name, "Callaway")
        XCTAssertEqual(moqp.county(for: "CLA")?.name, "Clay")
        XCTAssertEqual(moqp.county(for: "CLK")?.name, "Clark")
        XCTAssertEqual(moqp.county(for: "CLN")?.name, "Clinton")
        XCTAssertEqual(moqp.county(for: "CWL")?.name, "Caldwell")
    }

    /// Four `B` counties, and the two that contract are not the guessable ones.
    func testTheFourBCounties() {
        XCTAssertEqual(moqp.county(for: "BAR")?.name, "Barry")
        XCTAssertEqual(moqp.county(for: "BTN")?.name, "Barton")
        XCTAssertEqual(moqp.county(for: "BAT")?.name, "Bates")
        XCTAssertEqual(moqp.county(for: "BTR")?.name, "Butler")
    }

    /// The `S` block — eight codes, five of them `SC*`/`ST*`.
    func testTheSBlock() {
        XCTAssertEqual(moqp.county(for: "SAL")?.name, "Saline")
        XCTAssertEqual(moqp.county(for: "SCH")?.name, "Schuyler")
        XCTAssertEqual(moqp.county(for: "SCL")?.name, "St. Clair")
        XCTAssertEqual(moqp.county(for: "SCO")?.name, "Scott")
        XCTAssertEqual(moqp.county(for: "SCT")?.name, "Scotland")
        XCTAssertEqual(moqp.county(for: "STC")?.name, "St. Charles")
        XCTAssertEqual(moqp.county(for: "STF")?.name, "St. Francois")
        XCTAssertEqual(moqp.county(for: "STG")?.name, "St. Genevieve",
                       "the sponsor's spelling; the county is officially Ste. Genevieve")
        XCTAssertEqual(moqp.county(for: "cpg")?.name, "Cape Girardeau", "case-insensitive")
    }

    // MARK: Shape

    func testPartyShape() {
        XCTAssertEqual(moqp.cabrilloContest, "MO-QSO-PARTY",
                       "WA7BNM; the rules require Cabrillo but print no token")
        XCTAssertEqual(moqp.homeState, "MO")
        XCTAssertEqual(moqp.allowedModeClasses, ModeClass.allCases)
        XCTAssertEqual(moqp.dxStyle, .token, "'the exchange \"DX\"'")
        XCTAssertTrue(moqp.exchangeIncludesRST)
        XCTAssertFalse(moqp.exchangeIncludesSerial)
        XCTAssertNil(moqp.scoreMultipliers, "power selects the entry class only")
        XCTAssertTrue(moqp.isPartiallyVerified)
    }

    func testTenBandsListedOutright() {
        XCTAssertEqual(moqp.validBands,
                       [.m160, .m80, .m40, .m20, .m15, .m10, .m6, .m2, .cm125, .cm70])
        for excluded in [Band.m60, .m30, .m17, .m12] {
            XCTAssertFalse(moqp.validBands.contains(excluded))
        }
    }

    func testPointsByMode() {
        XCTAssertEqual(moqp.points.points(for: .phone), 1)
        XCTAssertEqual(moqp.points.points(for: .cw), 2)
        XCTAssertEqual(moqp.points.points(for: .digital), 2)
    }

    /// Rule 8: "FT4/FT8 or similar modes that do not allow free text sending
    /// will not be allowed." Rule 7 makes every other digital mode one, so RTTY
    /// and PSK31 stay. Re-read 2026-12-02. A contact logged in FT8 or FT4
    /// anyway earns nothing.
    func testFT4AndFT8AreNotAllowed() throws {
        XCTAssertEqual(moqp.excludedRawModes, ["FT8", "FT4"],
                       "'FT4/FT8 or similar modes that do not allow free text sending will not be allowed.'")
        XCTAssertEqual(ModeCatalog.offered(for: moqp), ["CW", "SSB", "FM", "AM", "RTTY", "PSK31"],
                       "'Any digital mode contact counts as a valid QSO for digital.'")

        var ft4 = qso(call: "W0A", mode: .digital, their: "SLC")
        ft4.rawMode = "FT4"
        let log = outLog([ft4, qso(call: "W0B", mode: .digital, their: "STL")])
        let s = ScoreEngine.score(log: log, party: moqp)
        XCTAssertEqual(s.invalidModeCount, 1, "rule 8")
        XCTAssertEqual(s.qsoPoints, 2, "the RTTY contact's 2 alone")
        XCTAssertEqual(s.multiplierCount, 1, "St. Louis City only: a barred contact works no county")

        // A contact in a mode that "will not be allowed" is not a contest QSO,
        // and entries go in "electronically in Cabrillo format", so the
        // Cabrillo file leaves it out (2026-12-02). The ADIF keeps it. Counted
        // by QSO: line, since "W0A" is a prefix of "W0B".
        XCTAssertTrue(moqp.cabrilloOmitsExcludedModes)
        let qsoLines = CabrilloExporter.export(log: log, party: moqp, score: s)
            .split(separator: "\n").filter { $0.hasPrefix("QSO:") }
        XCTAssertEqual(qsoLines.count, 1, "'will not be allowed'")
        XCTAssertTrue(try XCTUnwrap(qsoLines.first).contains("W0B"), "the RTTY row stays")
        XCTAssertTrue(AdifExporter.export(log: log, party: moqp).contains("<call:3>W0A"), "the ADIF keeps every row")
        let notes = try XCTUnwrap(moqp.notes)
        XCTAssertTrue(notes.contains("the Cabrillo export leaves it out"))
        XCTAssertFalse(notes.contains("KEEP FT8/FT4 OUT OF THE LOG"))
    }

    // MARK: Multipliers — once overall, fixed by the sponsor's maxima

    func testMultipliersCountOnceOverall() {
        XCTAssertEqual(moqp.multipliers.inState.countScope, .once)
        XCTAssertEqual(moqp.multipliers.outState.countScope, .once)
        let s = ScoreEngine.score(log: outLog([
            qso(call: "W0A", band: .m20, mode: .cw, their: "SLC"),
            qso(call: "W0A", band: .m40, mode: .cw, their: "SLC"),
            qso(call: "W0A", band: .m20, mode: .phone, their: "SLC"),
        ]), party: moqp)
        XCTAssertEqual(s.validQSOs, 3)
        XCTAssertEqual(s.multiplierCount, 1)
    }

    func testOutOfStateCeilingIs115() {
        XCTAssertEqual(Set(moqp.multipliers.outState.classes), [.county])
        let rows = moqp.counties.enumerated().map { i, c in qso(call: "W0\(i)", their: c.abbr) }
        XCTAssertEqual(ScoreEngine.score(log: outLog(rows), party: moqp).multiplierCount, 115)
    }

    /// "US states (**49** maximum)" — 49, not 50, so Missouri is excluded.
    func testMissouriIsNotAStateMultiplier() {
        XCTAssertFalse(moqp.multipliers.inState.homeStateCountsViaCounty)
        let s = ScoreEngine.score(log: inLog([qso(my: "SLC", their: "JAC")]), party: moqp)
        XCTAssertEqual(s.workedValues(.state), [])
        XCTAssertFalse(moqp.validOutStateTokens.contains("MO"))
    }

    /// "An additional multiplier of the value of **one** will be added if at
    /// least one DX station is worked" — exactly what the token style produces.
    func testAllDXIsWorthExactlyOneMultiplier() {
        let rows = (0..<5).map { qso(call: "DL\($0)AA", my: "SLC", their: "DX") }
        let s = ScoreEngine.score(log: inLog(rows), party: moqp)
        XCTAssertEqual(s.validQSOs, 5)
        XCTAssertEqual(s.workedValues(.dx), ["DX"])
        XCTAssertEqual(s.multiplierCount, 1)
    }

    // MARK: Rule 3 — the county you make fifty contacts from

    /// "Any mobile or portable category entry that makes **50 or more valid
    /// contacts** from a county or county lines will be given the multiplier for
    /// that county or counties."
    ///
    /// **The highest threshold of the five parties with this rule** — five times
    /// TnQP's and VaQP's ten, fifty times SCQP's and NCQP's one.
    func testFiftyContactsFromACountyEarnsIt() throws {
        let act = try XCTUnwrap(moqp.multipliers.inState.activatedCountyMultiplier)
        XCTAssertEqual(act.minCount, 50)
        XCTAssertEqual(act.countUnit, .qsos, "\"50 or more valid CONTACTS\"")
        XCTAssertEqual(act.countScope, .once, "the stated maximum of 115 is a whole-log count")

        func rows(from county: String, _ n: Int) -> [QSO] {
            (0..<n).map { i in
                qso(call: "K5C\(county)\(i)", band: .m40, mode: .cw, my: county, their: "TX")
            }
        }
        // SLC qualifies with 50; JAC falls one short with 49.
        let s = ScoreEngine.score(
            log: inLog(rows(from: "SLC", 50) + rows(from: "JAC", 49), station: .mobile),
            party: moqp
        )
        XCTAssertEqual(s.validQSOs, 99)
        XCTAssertEqual(s.selfActivatedCounties, ["SLC"], "fifty qualifies, forty-nine does not")
    }

    /// **The unit is contacts, not stations** — VaQP's rule reads almost the
    /// same and counts distinct callsigns. Fifty QSOs with one chaser would pay
    /// nothing there and pays here.
    func testTheThresholdCountsContactsRatherThanDistinctStations() {
        // Five chasers worked on ten bands each: fifty contacts, five stations.
        var rows: [QSO] = []
        for band in moqp.validBands {
            for i in 0..<5 {
                rows.append(qso(call: "K5C\(i)", band: band, mode: .cw, my: "SLC", their: "TX"))
            }
        }
        XCTAssertEqual(rows.count, 50, "ten bands × five stations")
        let s = ScoreEngine.score(log: inLog(rows, station: .mobile), party: moqp)
        XCTAssertEqual(s.validQSOs, 50)
        XCTAssertEqual(s.selfActivatedCounties, ["SLC"])
    }

    /// **OPEN QUESTION 1, pinned.** Rule 3 names "mobile or portable", and MOQP
    /// defines a third roving class it does not name there — Missouri
    /// Expedition. Expedition ships covered, because rule 3 pays "from a county
    /// or **county lines**" and the expedition is the class MOQP permits at
    /// "the intersection of two or more counties". A fixed station gains
    /// nothing either way.
    func testMobilePortableAndExpeditionQualifyAndFixedDoesNot() throws {
        let act = try XCTUnwrap(moqp.multipliers.inState.activatedCountyMultiplier)
        XCTAssertEqual(Set(act.categories), [.mobile, .portable, .expedition])

        let rows = (0..<50).map { i in
            qso(call: "K5C\(i)", band: .m40, mode: .cw, my: "SLC", their: "TX")
        }
        for category in StationProfile.CategoryStation.allCases {
            let s = ScoreEngine.score(log: inLog(rows, station: category), party: moqp)
            XCTAssertEqual(
                s.selfActivatedCounties,
                [.mobile, .portable, .expedition].contains(category) ? ["SLC"] : [],
                "\(category.rawValue)"
            )
        }
        XCTAssertTrue(try XCTUnwrap(moqp.notes).contains("WHETHER AN EXPEDITION EARNS"))
    }

    /// **The 115 ceiling settles this**, since rule 3 attaches no "if not
    /// otherwise worked" clause: "Missouri counties (**115 maximum**)" is
    /// exactly the entity list, so 116 is not an available total.
    func testACountyBothOperatedFromAndWorkedCountsOnce() throws {
        let act = try XCTUnwrap(moqp.multipliers.inState.activatedCountyMultiplier)
        XCTAssertTrue(act.notOtherwiseWorked, "116 is not an available total")

        var rows = (0..<49).map { i in
            qso(call: "K5C\(i)", band: .m40, mode: .cw, my: "SLC", their: "TX")
        }
        rows.append(qso(call: "W0SLC", band: .m40, mode: .cw, my: "SLC", their: "SLC"))
        let s = ScoreEngine.score(log: inLog(rows, station: .mobile), party: moqp)
        XCTAssertEqual(s.validQSOs, 50)
        XCTAssertEqual(s.workedValues(.county), ["SLC"])
        XCTAssertEqual(s.selfActivatedCounties, [], "already earned by working it")
        XCTAssertEqual(s.multiplierCount, 2, "SLC worked, and TX")
    }

    /// Out-of-state entrants never reach the rule.
    func testOutOfStateEntrantsAreUnaffected() {
        XCTAssertNil(moqp.multipliers.outState.activatedCountyMultiplier)
        XCTAssertEqual(
            ScoreEngine.score(log: outLog([qso(call: "W0A", their: "SLC")]), party: moqp)
                .selfActivatedCounties, []
        )
    }

    // MARK: Bonuses — two of the sponsor's five

    func testTheTwoSpecialEventStations() {
        XCTAssertEqual(moqp.bonuses, [
            .workStation(call: "W0MA", points: 100, scope: .once),
            .workStation(call: "K0GQ", points: 100, scope: .once),
            .submission(points: 100),
            .hoursOfDay(bands: [.m40, .m80], fromUTC: "1400", toUTC: "2000", points: 1, max: 250),
        ])
        let s = ScoreEngine.score(log: outLog([
            qso(call: "W0MA", band: .m20, mode: .cw, their: "SLC"),
            qso(call: "W0MA", band: .m40, mode: .cw, their: "SLC"),
            qso(call: "K0GQ", band: .m20, mode: .phone, their: "JAC"),
        ]), party: moqp)
        XCTAssertEqual(s.bonusPoints - ScoreEngine.score(log: outLog([
            qso(call: "W0A", band: .m20, mode: .cw, their: "SLC"),
            qso(call: "W0A", band: .m40, mode: .cw, their: "SLC"),
        ]), party: moqp).bonusPoints, 200, "'a single 100-point bonus' each, not per band")
    }

    /// Rule 7: contacts "made between the hours of 1400 UTC Saturday to 2000 UTC
    /// Saturday and 1400 UTC Sunday to 2000 UTC Sunday on the 40 and 80 meter
    /// bands will count as an additional point each. Up to 250-point bonus can
    /// be **added to the total score**" — so nothing multiplies it.
    func testDaytimeContactsOn40And80PayAPointEachAddedToTheTotal() {
        // 2026-04-11 14:00Z, the start of a Saturday running.
        let start = Date(timeIntervalSince1970: 1_775_916_000)
        func at(_ hours: Double, _ call: String, _ band: Band) -> QSO {
            var row = qso(call: call, band: band, mode: .cw, their: "SLC")
            row.timestampUTC = start.addingTimeInterval(hours * 3600)
            return row
        }
        let s = ScoreEngine.score(log: outLog([
            at(0, "W0A", .m40), at(5.9, "W0B", .m80), at(24, "W0C", .m40),
            at(1, "W0D", .m20), at(7, "W0E", .m40), at(12, "W0F", .m80),
        ]), party: moqp)
        XCTAssertEqual(s.bonusPoints, 3 + 100, "two on Saturday, one on Sunday, and the log's own 100")
        XCTAssertEqual(s.total, s.qsoPoints * s.multiplierCount + 103)

        let many = (0..<260).map { at(Double($0) / 60, "K0\($0)X", .m40) }
        XCTAssertEqual(ScoreEngine.score(log: outLog(many), party: moqp).bonusPoints, 250 + 100)
    }

    /// "A 100 point bonus will be awarded for successfully submitting a Cabrillo
    /// log electronically."
    func testSubmittingTheLogPaysAHundred() {
        XCTAssertTrue(moqp.bonuses.contains(.submission(points: 100)))
        XCTAssertEqual(ScoreEngine.score(log: outLog([]), party: moqp).total, 0)
    }

    // MARK: County lines, dupes, credit

    /// "the intersection of **two or more** counties", with no stated cap — so
    /// four is this app's own maximum, not a sponsor's number. Open question 2.
    func testCountyLinesAreUncappedSoTheDefaultApplies() throws {
        XCTAssertEqual(moqp.maxSimultaneousCounties, 4)
        let rows = CountyLineExpander.expand(
            entry: .init(
                call: "W0EXP", rstSent: "599", rstRcvd: "599",
                band: .m40, modeClass: .cw, rawMode: "CW",
                freqKHz: nil, timestampUTC: Date(timeIntervalSince1970: 1_775_916_000)
            ),
            myLocs: ["TX"],
            theirLocs: ["STL", "SLC", "STC"]
        )
        XCTAssertEqual(rows.count, 3, "'must log these contacts as separate QSOs'")
        let s = ScoreEngine.score(log: outLog(rows), party: moqp)
        XCTAssertEqual(s.multiplierCount, 3)
        XCTAssertTrue(try XCTUnwrap(moqp.openQuestions).contains("county-line limit"))
    }

    func testMobileChangingCountyIsANewQSO() {
        let s = ScoreEngine.score(log: outLog([
            qso(call: "W0MOB", band: .m40, mode: .cw, their: "SLC"),
            qso(call: "W0MOB", band: .m40, mode: .cw, their: "JAC"),
        ]), party: moqp)
        XCTAssertEqual(s.dupeCount, 0)
        XCTAssertEqual(s.multiplierCount, 2)
    }

    func testExchangeParsing() throws {
        XCTAssertEqual(try ExchangeParser.parse("slc", party: moqp, role: .inState).get().locations,
                       ["SLC"])
        XCTAssertEqual(try ExchangeParser.parse("STL", party: moqp, role: .inState).get().locations,
                       ["STL"])
        XCTAssertEqual(try ExchangeParser.parse("TX", party: moqp, role: .inState).get().locations,
                       ["TX"])
        XCTAssertEqual(try ExchangeParser.parse("DX", party: moqp, role: .inState).get().locations,
                       ["DX"])
        guard case .failure = ExchangeParser.parse("MO", party: moqp, role: .inState) else {
            return XCTFail("MO must be rejected — Missouri stations send a county code")
        }
    }

    func testOutOfStateCreditIsRestrictedByInference() {
        XCTAssertTrue(moqp.outStateWorksHomeStationsOnly)
        let s = ScoreEngine.score(log: outLog([
            qso(call: "W0A", their: "SLC"),
            qso(call: "K5B", their: "TX"),
        ]), party: moqp)
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertEqual(s.outOfScopeCount, 1)
    }

    // MARK: Schedule

    /// "The 2027 Missouri QSO Party April 3 and 4, 2027", on the sponsor's home
    /// page, at the rules' hours. 2026 ran a week later for Easter; 2027 is back
    /// on the first full weekend.
    func testScheduleIsTheFirstFullWeekendOfApril() throws {
        let windows = try XCTUnwrap(moqp.schedule)
        XCTAssertEqual(windows.count, 2)
        let f = ISO8601DateFormatter()
        XCTAssertEqual(windows[0].start, f.date(from: "2027-04-03T14:00:00Z"))
        XCTAssertEqual(windows[0].end, f.date(from: "2027-04-04T04:00:00Z"))
        XCTAssertEqual(windows[1].start, f.date(from: "2027-04-04T14:00:00Z"))
        XCTAssertEqual(windows[1].end, f.date(from: "2027-04-04T20:00:00Z"))
        XCTAssertEqual(windows[0].end.timeIntervalSince(windows[0].start), 14 * 3600)
        XCTAssertEqual(windows[1].end.timeIntervalSince(windows[1].start), 6 * 3600)

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        XCTAssertEqual(utc.component(.weekday, from: windows[0].start), 7, "Saturday")
        XCTAssertEqual(utc.component(.day, from: windows[0].start), 3)
    }

    func testNotesRecordTheDateSource() throws {
        let notes = try XCTUnwrap(moqp.notes)
        XCTAssertTrue(notes.contains("verified: partial"))
        XCTAssertTrue(notes.contains("THE DATE IS THE SPONSOR'S, FROM ITS HOME PAGE"))
        XCTAssertFalse(notes.contains("KNOWN LIMITATION"), "the last two closed 2026-12-31")
        XCTAssertEqual(moqp.caveats.map(\.kind), [.ruleInference])
        XCTAssertTrue(notes.contains("FIFTY IS THE HIGHEST THRESHOLD OF ANY PARTY"))
        XCTAssertTrue(notes.contains("THE TRAP THIS PARTY TURNS ON IS STL versus SLC"))
        XCTAssertTrue(notes.contains("FT8 AND FT4 ARE BARRED, AND THIS APP BARS THEM"),
                      "rule 8, which the notes did not mention before 2026-12-02")
    }
}
