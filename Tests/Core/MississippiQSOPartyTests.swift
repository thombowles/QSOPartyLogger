import XCTest
@testable import QSOPartyLogger

/// Mississippi QSO Party — Vicksburg Amateur Radio Club, manager W5XX. Built
/// from the sponsor's official 2026 rules PDF and its County Check List, read
/// verbatim 2026-07-26. See docs/research/msqp_rules.md.
///
/// **The first party here that builds FT4/FT8 in on purpose** — four parties
/// this run bar it outright — and every one of its four limitations flows from
/// that: grid-square multipliers, a grid-square exchange, an RTTY-vs-FT4/8 mode
/// split, and per-county mobile scoring.
final class MississippiQSOPartyTests: XCTestCase {

    var msqp: PartyDefinition!

    override func setUpWithError() throws {
        msqp = try XCTUnwrap(PartyCatalog.party(id: "msqp"), "bundled MSQP should load")
    }

    var seq: TimeInterval = 0
    func qso(
        call: String = "W5ABC",
        band: Band = .m20,
        mode: ModeClass = .cw,
        my: String = "TX",
        their: String = "HIN"
    ) -> QSO {
        seq += 60
        return QSO(
            timestampUTC: Date(timeIntervalSince1970: 1_775_311_200 + seq),  // 2026-04-04 14:00Z
            call: call, band: band, modeClass: mode,
            rawMode: mode == .phone ? "SSB" : mode == .cw ? "CW" : "RTTY",
            rstSent: mode == .phone ? "59" : "599",
            rstRcvd: mode == .phone ? "59" : "599",
            myLoc: my, theirLoc: their
        )
    }

    func outLog(_ qsos: [QSO]) -> ContestLog {
        var log = ContestLog(partyID: "msqp")
        log.myLocation = .outOfState(location: "TX")
        log.qsos = qsos
        return log
    }

    func inLog(_ qsos: [QSO], from county: String = "HIN") -> ContestLog {
        var log = ContestLog(partyID: "msqp")
        log.myLocation = .inState(counties: [county])
        log.qsos = qsos
        return log
    }

    // MARK: County data — 82, with some of the densest clusters in the repo

    func testCountyData() {
        XCTAssertEqual(msqp.counties.count, 82, "Mississippi has 82 counties")
        XCTAssertEqual(Set(msqp.counties.map(\.abbr)).count, 82)
        XCTAssertEqual(Set(msqp.counties.map(\.name)).count, 82)
        XCTAssertEqual(msqp.countyAbbrLengths, [3], "uniformly 3 letters")
    }

    /// Four `Ca-`/`Cl-` counties, and `CLA` is **Clay** — not Claiborne, not
    /// Clarke, and not Calhoun.
    func testTheFourCaAndClCounties() {
        XCTAssertEqual(msqp.county(for: "CAL")?.name, "Calhoun")
        XCTAssertEqual(msqp.county(for: "CLA")?.name, "Clay")
        XCTAssertEqual(msqp.county(for: "CLB")?.name, "Claiborne")
        XCTAssertEqual(msqp.county(for: "CLK")?.name, "Clarke")
    }

    func testTheFourLaCountiesAndTheFourWaCounties() {
        XCTAssertEqual(msqp.county(for: "LAF")?.name, "Lafayette")
        XCTAssertEqual(msqp.county(for: "LAM")?.name, "Lamar")
        XCTAssertEqual(msqp.county(for: "LAU")?.name, "Lauderdale")
        XCTAssertEqual(msqp.county(for: "LAW")?.name, "Lawrence")
        XCTAssertEqual(msqp.county(for: "WAL")?.name, "Walthall")
        XCTAssertEqual(msqp.county(for: "WAR")?.name, "Warren")
        XCTAssertEqual(msqp.county(for: "WAS")?.name, "Washington")
        XCTAssertEqual(msqp.county(for: "WAY")?.name, "Wayne")
    }

    /// `GRN` Greene against `GRE` Grenada — one letter apart, with the
    /// shorter-looking code on the longer name.
    func testGreeneAgainstGrenadaAndMarshallAgainstMarion() {
        XCTAssertEqual(msqp.county(for: "GRN")?.name, "Greene")
        XCTAssertEqual(msqp.county(for: "GRE")?.name, "Grenada")
        XCTAssertEqual(msqp.county(for: "MAR")?.name, "Marshall")
        XCTAssertEqual(msqp.county(for: "MRN")?.name, "Marion")
        XCTAssertEqual(msqp.county(for: "MAD")?.name, "Madison")
    }

    /// The Jefferson pair Louisiana also has, with different codes — and DeSoto,
    /// which Louisiana prints as two words.
    func testTheCodesSharedWithLouisianaDiffer() throws {
        XCTAssertEqual(msqp.county(for: "JEF")?.name, "Jefferson")
        XCTAssertEqual(msqp.county(for: "JDV")?.name, "Jefferson Davis")
        XCTAssertEqual(msqp.county(for: "DES")?.name, "DeSoto", "one word here")

        let laqp = try XCTUnwrap(PartyCatalog.party(id: "laqp"))
        XCTAssertEqual(laqp.county(for: "JEFF")?.name, "Jefferson", "Louisiana uses four letters")
        XCTAssertEqual(laqp.county(for: "DESO")?.name, "De Soto", "…and two words")
        XCTAssertEqual(msqp.county(for: "hin")?.name, "Hinds", "case-insensitive")
    }

    // MARK: Shape

    func testPartyShape() {
        XCTAssertEqual(msqp.cabrilloContest, "MS-QSO-PARTY",
                       "WA7BNM; the rules print none and do not require Cabrillo")
        XCTAssertEqual(msqp.homeState, "MS")
        XCTAssertEqual(msqp.allowedModeClasses, ModeClass.allCases)
        XCTAssertEqual(msqp.dxStyle, .prefix, "'DX stations send signal report and Country'")
        XCTAssertTrue(msqp.exchangeIncludesRST)
        XCTAssertFalse(msqp.exchangeIncludesSerial)
        XCTAssertEqual(msqp.bonuses, [], "no bonus station and no activation bonus")
        XCTAssertNil(msqp.scoreMultipliers, "'No separate mode or power categories'")
        XCTAssertTrue(msqp.isPartiallyVerified)
    }

    func testEightBandsListedOutright() {
        XCTAssertEqual(msqp.validBands, [.m160, .m80, .m40, .m20, .m15, .m10, .m6, .m2])
        for excluded in [Band.m60, .m30, .m17, .m12, .cm125, .cm70] {
            XCTAssertFalse(msqp.validBands.contains(excluded))
        }
    }

    // MARK: Points

    /// "SSB = 1; CW = 2; RTTY = 2; FT4/8 = 2" — four sponsor modes into three
    /// mode classes with **no loss of points accuracy**, because RTTY and FT4/8
    /// pay alike. The difference between them matters for multipliers and dupes.
    func testPointsByMode() {
        XCTAssertEqual(msqp.points.points(for: .phone), 1)
        XCTAssertEqual(msqp.points.points(for: .cw), 2)
        XCTAssertEqual(msqp.points.points(for: .digital), 2)
    }

    // MARK: Multipliers — once overall

    /// "Multipliers: (Earned ONCE regardless of band/mode worked.)" — stated in
    /// the heading, before the list.
    func testMultipliersCountOnceOverall() {
        XCTAssertEqual(msqp.multipliers.inState.countScope, .once)
        XCTAssertEqual(msqp.multipliers.outState.countScope, .once)
        let s = ScoreEngine.score(log: outLog([
            qso(call: "W5A", band: .m20, mode: .cw, their: "HIN"),
            qso(call: "W5A", band: .m40, mode: .cw, their: "HIN"),
            qso(call: "W5A", band: .m20, mode: .phone, their: "HIN"),
        ]), party: msqp)
        XCTAssertEqual(s.validQSOs, 3)
        XCTAssertEqual(s.multiplierCount, 1)
    }

    func testOutOfStateCeilingIs82Counties() {
        XCTAssertEqual(Set(msqp.multipliers.outState.classes), [.county, .grid])
        let rows = msqp.counties.enumerated().map { i, c in qso(call: "W5\(i)", their: c.abbr) }
        XCTAssertEqual(ScoreEngine.score(log: outLog(rows), party: msqp).multiplierCount, 82)
    }

    /// "1 for each of the **remaining** States worked (**49** possible)" — 49,
    /// not 50, so Mississippi is excluded.
    func testMississippiIsNotAStateMultiplier() {
        XCTAssertFalse(msqp.multipliers.inState.homeStateCountsViaCounty)
        let s = ScoreEngine.score(log: inLog([qso(my: "HIN", their: "WAR")]), party: msqp)
        XCTAssertEqual(s.workedValues(.state), [])
        XCTAssertFalse(msqp.validOutStateTokens.contains("MS"))
    }

    func testInStateCountsCountiesStatesProvincesAndDXCC() {
        XCTAssertEqual(Set(msqp.multipliers.inState.classes), [.county, .state, .province, .dx, .grid])
        let s = ScoreEngine.score(log: inLog([
            qso(call: "W5A", my: "HIN", their: "WAR"),
            qso(call: "K5B", my: "HIN", their: "TX"),
            qso(call: "VE3C", my: "HIN", their: "ON"),
            qso(call: "DL1D", my: "HIN", their: "DL"),
        ]), party: msqp)
        XCTAssertEqual(s.multiplierCount, 4)
    }

    // MARK: FT8 and FT4 — grid squares

    private func ft8(_ call: String, _ grid: String, band: Band = .m20, my: String = "TX") -> QSO {
        var row = qso(call: call, band: band, mode: .digital, my: my, their: "")
        row.rawMode = "FT8"
        row.rcvd[ExchangeElementID.grid] = grid
        return row
    }

    /// "1 for each MS Grid Square worked in FT8/4 (9 possible...EM41-44 and
    /// EM50-54)", on top of the counties worked on the other modes.
    func testOutsideMississippiNineGridsJoinTheCounties() {
        let grids = ["EM41", "EM42", "EM43", "EM44", "EM50", "EM51", "EM52", "EM53", "EM54"]
        let rows = grids.enumerated().map { ft8("W5A\($0)", $1) }
            + [ft8("W5B", "EM42", band: .m40), ft8("K1C", "FN42"), qso(call: "W5D", their: "HIN")]
        let s = ScoreEngine.score(log: outLog(rows), party: msqp)
        XCTAssertEqual(s.workedValues(.grid), Set(grids))
        XCTAssertEqual(s.multiplierCount, 9 + 1)
        XCTAssertEqual(s.outOfScopeCount, 1, "FN42 is not Mississippi")
    }

    /// "taking the total number of Grid Squares worked in FT8/4 and dividing by
    /// 4 … (Round up to nearest whole number.)", with the sponsor's own example.
    func testInsideMississippiGridsAreDividedByFourAndRoundedUp() {
        func multipliers(_ grids: Int) -> Int {
            let rows = (0..<grids).map { ft8("K\($0)A", String(format: "EN%02d", $0), my: "HIN") }
            return ScoreEngine.score(log: inLog(rows), party: msqp).multiplierCount
        }
        XCTAssertEqual(multipliers(100), 25)
        XCTAssertEqual(multipliers(5), 2)
    }

    /// A grid is read as a grid on FT8 and FT4, and never as a country: `EM`
    /// alone is Ukraine's.
    func testAGridIsTakenOnFT8AndIsNeverACountry() throws {
        XCTAssertEqual(try ExchangeParser.parse("EM42", party: msqp, role: .inState, rawMode: "FT8").get().locations, ["EM42"])
        guard case .failure = ExchangeParser.parse("EM42", party: msqp, role: .inState, rawMode: "RTTY") else {
            return XCTFail("RTTY sends a county, a state or a country")
        }
        XCTAssertTrue(msqp.isDXPrefix("EM"))
        XCTAssertFalse(msqp.isDXPrefix("EM42"))
        XCTAssertEqual(ScoreEngine.score(log: inLog([ft8("W1AW", "EM42", my: "HIN")]), party: msqp).workedValues(.dx), [])
    }

    /// The sponsor's own example: "W5XX can work W1AW on 20m CW, 20m SSB, 20m
    /// RTTY, 20m FT4/8". FT4 after FT8 is the same mode again.
    func testOneStationIsWorkedOnFourModesOnOneBand() {
        var rtty = qso(call: "W1AW", band: .m20, mode: .digital, my: "HIN", their: "CT")
        rtty.rawMode = "RTTY"
        var ft4 = ft8("W1AW", "FN31", my: "HIN")
        ft4.rawMode = "FT4"
        let s = ScoreEngine.score(log: inLog([
            qso(call: "W1AW", band: .m20, mode: .cw, my: "HIN", their: "CT"),
            qso(call: "W1AW", band: .m20, mode: .phone, my: "HIN", their: "CT"),
            rtty, ft8("W1AW", "FN31", my: "HIN"), ft4,
        ]), party: msqp)
        XCTAssertEqual(s.validQSOs, 4)
        XCTAssertEqual(s.dupeCount, 1)
        XCTAssertEqual(s.multiplierCount, 2, "Connecticut once, and one grid rounded up")
    }

    // MARK: Portables and mobiles

    /// "Portable/Mobile: Final score will be the sum of the scores from each
    /// County operated."
    func testAMobilesScoreIsTheSumOfItsCounties() {
        let rows = [qso(call: "W1AW", my: "HIN", their: "CT"), qso(call: "K5B", my: "HIN", their: "TX"),
                    qso(call: "W1AW", my: "WAR", their: "CT"), qso(call: "K5B", my: "WAR", their: "TX")]
        var log = inLog(rows)
        let fixed = ScoreEngine.score(log: log, party: msqp).total
        for station in [StationProfile.CategoryStation.mobile, .portable, .rover] {
            log.station.categoryStation = station
            let s = ScoreEngine.score(log: log, party: msqp)
            XCTAssertEqual(s.productByLocation.count, 2, station.rawValue)
            XCTAssertEqual(s.total, s.productByLocation.values.reduce(0, +))
            XCTAssertEqual(s.total, fixed, "two like counties add up to the whole")
        }
        log.qsos.append(qso(call: "N0C", my: "WAR", their: "KS"))
        XCTAssertEqual(ScoreEngine.score(log: log, party: msqp).total, 2 * 2 * 2 + 2 * 3 * 3)
    }

    // MARK: County lines — the rules say nothing

    /// **The rules contain no county-line provision at all** — neither
    /// permitting nor forbidding. Shipped at 1 on the reading that silence is
    /// not permission; open question 2. Contrast SCQP, which permits line
    /// contacts without capping them and therefore ships the schema default.
    func testCountyLinesAreRejectedBecauseTheRulesAreSilent() throws {
        XCTAssertEqual(msqp.maxSimultaneousCounties, 1)
        XCTAssertEqual(
            ExchangeParser.parse("HIN/WAR", party: msqp, role: .inState),
            .failure(.tooManyCounties(2))
        )
        let scqp = try XCTUnwrap(PartyCatalog.party(id: "scqp"))
        XCTAssertEqual(scqp.maxSimultaneousCounties, 4,
                       "SCQP permits them and caps nothing — the contrasting call")
        XCTAssertTrue(try XCTUnwrap(msqp.openQuestions).contains("NOT MENTIONED ANYWHERE"))
    }

    // MARK: Dupes, exchange, credit

    func testMobileChangingCountyIsANewQSO() {
        let s = ScoreEngine.score(log: outLog([
            qso(call: "W5MOB", band: .m40, mode: .cw, their: "HIN"),
            qso(call: "W5MOB", band: .m40, mode: .cw, their: "WAR"),
        ]), party: msqp)
        XCTAssertEqual(s.dupeCount, 0)
        XCTAssertEqual(s.multiplierCount, 2)
    }

    func testExchangeParsing() throws {
        XCTAssertEqual(try ExchangeParser.parse("hin", party: msqp, role: .inState).get().locations,
                       ["HIN"])
        XCTAssertEqual(try ExchangeParser.parse("JDV", party: msqp, role: .inState).get().locations,
                       ["JDV"])
        XCTAssertEqual(try ExchangeParser.parse("TX", party: msqp, role: .inState).get().locations,
                       ["TX"])
        XCTAssertEqual(try ExchangeParser.parse("DL", party: msqp, role: .inState).get().locations,
                       ["DL"])
        guard case .failure = ExchangeParser.parse("MS", party: msqp, role: .inState) else {
            return XCTFail("MS must be rejected — Mississippi stations send a county")
        }
    }

    /// Inferred rather than stated — the objectives and the multiplier list both
    /// point that way but no sentence forbids other contacts. Open question 3.
    func testOutOfStateCreditIsRestrictedByInference() {
        XCTAssertTrue(msqp.outStateWorksHomeStationsOnly)
        let s = ScoreEngine.score(log: outLog([
            qso(call: "W5A", their: "HIN"),
            qso(call: "K5B", their: "TX"),
        ]), party: msqp)
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertEqual(s.outOfScopeCount, 1)
    }

    // MARK: Schedule

    /// The section's calendar says "Apr 3, 9:00 am - 9:00 pm, 2027 Mississippi
    /// QSO Party", which is the rules' 1400Z to 0200Z.
    func testScheduleIsTheSectionCalendarsTwelveHours() throws {
        let windows = try XCTUnwrap(msqp.schedule)
        XCTAssertEqual(windows.count, 1)
        let f = ISO8601DateFormatter()
        XCTAssertEqual(windows[0].start, f.date(from: "2027-04-03T14:00:00Z"))
        XCTAssertEqual(windows[0].end, f.date(from: "2027-04-04T02:00:00Z"))
        XCTAssertEqual(windows[0].end.timeIntervalSince(windows[0].start), 12 * 3600,
                       "the rules state 'Duration: 12 Hours'")

        // The calendar's local hours, against a real zone.
        var central = Calendar(identifier: .gregorian)
        central.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Chicago"))
        XCTAssertEqual(central.component(.hour, from: windows[0].start), 9, "9 am CDT")
        XCTAssertEqual(central.component(.hour, from: windows[0].end), 21, "9 pm CDT")
    }

    /// Mississippi and Louisiana share 3 April and overlap for their whole
    /// twelve hours, and Missouri starts with them.
    func testItOverlapsLouisianaCompletely() throws {
        let mine = try XCTUnwrap(msqp.schedule).first
        XCTAssertEqual(try XCTUnwrap(PartyCatalog.party(id: "laqp")?.schedule).first, mine)
        XCTAssertEqual(try XCTUnwrap(PartyCatalog.party(id: "moqp")?.schedule).first?.start,
                       mine?.start)
    }

    /// Each caveat's detail is the paragraph its summary names. The county-line
    /// one used to show the tail of the item before it.
    func testTheCountyLineCaveatShowsTheCountyLineText() throws {
        let caveat = try XCTUnwrap(msqp.caveats.first { $0.summary.contains("County lines") })
        XCTAssertTrue(try XCTUnwrap(caveat.detail).contains("COUNTY LINES ARE NOT MENTIONED ANYWHERE"))
    }

    func testNothingThatChangesTheScoreIsStillOpen() throws {
        let notes = try XCTUnwrap(msqp.notes)
        XCTAssertTrue(notes.contains("verified: partial"))
        XCTAssertFalse(notes.contains("KNOWN LIMITATION"), "the four closed 2026-12-31")
        XCTAssertEqual(msqp.caveats.map(\.kind), [.ruleInference])
        XCTAssertTrue(notes.contains("BUILDS FT4/FT8 IN ON PURPOSE"))
    }
}
