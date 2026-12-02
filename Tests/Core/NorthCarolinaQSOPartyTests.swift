import XCTest
@testable import QSOPartyLogger

/// North Carolina QSO Party — NCQP Committee. Built from the sponsor's official
/// 2026 rules ("Updated 10/13/2025") and its county abbreviation sheet, read
/// verbatim 2026-07-26. See docs/research/ncqp_rules.md.
///
/// **The party that forced points-by-county into the schema.** Its "Rarest of
/// NC" rules move every entrant's score, in state and out: ten designated
/// counties pay 10× QSO points *before* multiplication (`countyPointFactor`),
/// and five of those ten pay a further 500 *after* it
/// (`BonusRule.designatedCountySweep`). Which side of the multiplier each lands
/// on is the sponsor's own emphasis, and the cases below pin both.
///
/// **Every scoring rule of this party is now modelled.** The self-activation
/// multiplier was the last one outstanding and landed 2026-08-04: every NC
/// station counts the county it operates from, fixed stations included. The
/// party remains `verified: partial` on a provenance question that costs no
/// points — the Cabrillo CONTEST header is the WA7BNM registry's, since the
/// sponsor's rules state none.
final class NorthCarolinaQSOPartyTests: XCTestCase {

    var ncqp: PartyDefinition!

    override func setUpWithError() throws {
        ncqp = try XCTUnwrap(PartyCatalog.party(id: "ncqp"), "bundled NCQP should load")
    }

    /// The ten counties the sponsor designates "Rarest of NC", each worth 10×.
    static let rarest = ["CAB", "GRM", "VAN", "MAC", "DAV", "CUR", "PAM", "ALL", "PER", "CAS"]

    var seq: TimeInterval = 0
    /// NCQP exchanges call sign and location and **no signal report** — "Sending
    /// signal report (i.e., 59) is optional".
    func qso(
        call: String = "W4ABC",
        band: Band = .m20,
        mode: ModeClass = .cw,
        my: String = "TX",
        their: String = "WAK"
    ) -> QSO {
        seq += 60
        return QSO(
            timestampUTC: Date(timeIntervalSince1970: 1_772_377_200 + seq),  // 2026-03-01 15:00Z
            call: call, band: band, modeClass: mode,
            rawMode: mode == .phone ? "SSB" : mode == .cw ? "CW" : "RTTY",
            rstSent: "", rstRcvd: "",
            myLoc: my, theirLoc: their
        )
    }

    func outLog(_ qsos: [QSO]) -> ContestLog {
        var log = ContestLog(partyID: "ncqp")
        log.myLocation = .outOfState(location: "TX")
        log.qsos = qsos
        return log
    }

    func inLog(
        _ qsos: [QSO],
        from county: String = "WAK",
        station: StationProfile.CategoryStation = .fixed
    ) -> ContestLog {
        var log = ContestLog(partyID: "ncqp")
        log.myLocation = .inState(counties: [county])
        log.station.categoryStation = station
        log.qsos = qsos
        return log
    }

    // MARK: County data — 100, read from the sheet's colour rather than its case

    func testCountyData() {
        XCTAssertEqual(ncqp.counties.count, 100, "North Carolina has 100 counties")
        XCTAssertEqual(Set(ncqp.counties.map(\.abbr)).count, 100)
        XCTAssertEqual(Set(ncqp.counties.map(\.name)).count, 100)
        XCTAssertEqual(ncqp.countyAbbrLengths, [3], "uniformly 3 letters")
    }

    /// The sponsor encodes the code as the **dark-red** letters of the name, not
    /// as its capitals — and New Hanover is the county that proves the two are
    /// different. Its capital `H` is black, so a case-based read gives `NEWH`.
    func testNewHanoverIsNEWBecauseTheHIsBlack() {
        XCTAssertEqual(ncqp.county(for: "NEW")?.name, "New Hanover")
        XCTAssertNil(ncqp.county(for: "NEWH"),
                     "reading the capitals instead of the colour would produce this")
    }

    /// `DVD` Davidson against `DAV` Davie is the costliest confusion in this
    /// party: Davie is one of the ten rare counties, so mixing them swaps a
    /// 3-point QSO for a 30-point one.
    func testDavidsonAndDavieAreDifferentCountiesAndOnlyOneIsRare() {
        XCTAssertEqual(ncqp.county(for: "DVD")?.name, "Davidson")
        XCTAssertEqual(ncqp.county(for: "DAV")?.name, "Davie")
        XCTAssertTrue(Self.rarest.contains("DAV"))
        XCTAssertFalse(Self.rarest.contains("DVD"))
    }

    func testOtherCodesTheColourReadingHasToGetRight() {
        XCTAssertEqual(ncqp.county(for: "GRM")?.name, "Graham")
        XCTAssertEqual(ncqp.county(for: "GRA")?.name, "Granville", "GRA is not Graham")
        XCTAssertEqual(ncqp.county(for: "PEQ")?.name, "Perquimans")
        XCTAssertEqual(ncqp.county(for: "PER")?.name, "Person")
        XCTAssertEqual(ncqp.county(for: "WLK")?.name, "Wilkes")
        XCTAssertEqual(ncqp.county(for: "WIL")?.name, "Wilson", "WIL is Wilson, not Wilkes")
        XCTAssertEqual(ncqp.county(for: "MCD")?.name, "McDowell", "not 'Mcdowell'")
        XCTAssertEqual(ncqp.county(for: "LEE")?.name, "Lee",
                       "printed entirely in red, since the name is the code")
        XCTAssertEqual(ncqp.county(for: "wak")?.name, "Wake", "case-insensitive")
    }

    /// The sponsor's sheet misspells Chowan as "Chowen". Shipped as printed — the
    /// code is unaffected — and pinned so nobody "corrects" it later, exactly as
    /// the repo handles NHQP's "Merrimac".
    func testTheSponsorsChowanTypoShipsAsPrinted() {
        XCTAssertEqual(ncqp.county(for: "CHO")?.name, "Chowen")
    }

    /// All ten rare-county codes are cross-checked by the generator against the
    /// rules PDF, which prints them in plain text. Assert they all exist here.
    func testEveryRarestOfNCCodeIsARealCounty() {
        for code in Self.rarest {
            XCTAssertNotNil(ncqp.county(for: code), "\(code) must be a county")
        }
        XCTAssertEqual(Set(Self.rarest).count, 10)
    }

    // MARK: Shape

    func testPartyShape() {
        XCTAssertEqual(ncqp.cabrilloContest, "NC-QSO-PARTY", "WA7BNM; the rules omit CONTEST:")
        XCTAssertEqual(ncqp.homeState, "NC")
        XCTAssertEqual(ncqp.allowedModeClasses, ModeClass.allCases)
        XCTAssertEqual(ncqp.dxStyle, .token)
        XCTAssertFalse(ncqp.exchangeIncludesRST,
                       "'Sending signal report (i.e., 59) is optional'")
        XCTAssertFalse(ncqp.exchangeIncludesSerial)
        XCTAssertNil(ncqp.scoreMultipliers, "power selects the award class only")
        XCTAssertTrue(ncqp.isPartiallyVerified)
    }

    /// "Operate on 80/75, 40, 20, 15, 10, 6, and 2 meters. **No 160**, WARC, or
    /// above 2 meters." The only bundled party that runs 80 m and up while
    /// excluding 160.
    func testSevenBandsWith160mExcluded() {
        XCTAssertEqual(ncqp.validBands, [.m80, .m40, .m20, .m15, .m10, .m6, .m2])
        XCTAssertFalse(ncqp.validBands.contains(.m160), "explicitly excluded")
        for excluded in [Band.m60, .m30, .m17, .m12, .cm125, .cm70] {
            XCTAssertFalse(ncqp.validBands.contains(excluded))
        }
    }

    // MARK: Points — the only party where digital outscores CW

    func testPointsByMode() {
        XCTAssertEqual(ncqp.points.points(for: .phone), 2)
        XCTAssertEqual(ncqp.points.points(for: .cw), 3)
        XCTAssertEqual(ncqp.points.points(for: .digital), 5,
                       "the only bundled party where digital beats CW")
        XCTAssertNil(ncqp.homeStationPoints, "points are by mode, not by who was worked")
    }

    // MARK: Modes — FT8 and FT4 belong to the Weak Signal Showcase

    /// "Digital - Except for FT-8/4 as noted below in Weak Signal Showcase, all
    /// other digital modes are allowed and considered one mode. (Note: QSO's
    /// made using FT-8/4 should not be included.)" The 2026 rules, and the 2027
    /// edition word for word (re-read 2026-12-02). The pickers drop the two and
    /// keep every other digital mode. A contact logged in either anyway earns
    /// nothing: no points, no county, and it is counted as an invalid-mode row.
    func testFT8AndFT4AreBarredAndEveryOtherDigitalModeIsAllowed() {
        XCTAssertEqual(ncqp.excludedRawModes, ["FT8", "FT4"],
                       "'Except for FT-8/4 ..., all other digital modes are allowed'")
        XCTAssertEqual(ModeCatalog.offered(for: ncqp), ["CW", "SSB", "FM", "AM", "RTTY", "PSK31"])

        var ft8 = qso(call: "W4FT", mode: .digital, their: "CAB")
        ft8.rawMode = "FT8"
        let log = outLog([ft8, qso(call: "K4XYZ", mode: .digital, their: "WAK")])
        let s = ScoreEngine.score(log: log, party: ncqp)
        XCTAssertEqual(s.invalidModeCount, 1, "'QSO's made using FT-8/4 should not be included'")
        XCTAssertEqual(s.qsoPoints, 5, "the RTTY contact's 5 alone; Cabarrus at 10X would have paid 50 more")
        XCTAssertEqual(s.multiplierCount, 1, "Wake only: a barred contact works no county")

        // And out of the Cabrillo file, which the rules ask for in so many
        // words (2026-12-02). The ADIF keeps it.
        XCTAssertTrue(ncqp.cabrilloOmitsExcludedModes)
        let cabrillo = CabrilloExporter.export(log: log, party: ncqp, score: s)
        XCTAssertFalse(cabrillo.contains("W4FT"), "'DO NOT INCLUDE FT-8/4 QSOS in the regular Cabrillo log'")
        XCTAssertTrue(cabrillo.contains("K4XYZ"))
        XCTAssertTrue(AdifExporter.export(log: log, party: ncqp).contains("W4FT"), "the ADIF keeps every row")
    }

    // MARK: The "Rarest of NC" — 10× before the multiplier, 500 after it

    /// The party file designates exactly the ten codes the rules PDF prints in
    /// plain text, at the factor it states — and no eleventh.
    func testTheDesignatedTenAreTheSponsorsTen() throws {
        let factor = try XCTUnwrap(ncqp.countyPointFactor, "the Rarest of NC 10× must ship")
        XCTAssertEqual(factor.factor, 10, "'will be scored 10X QSO points'")
        XCTAssertEqual(Set(factor.counties), Set(Self.rarest))
        XCTAssertEqual(factor.counties.count, 10, "'Ten NC Counties designated below'")
    }

    /// "A QSO with someone in one of these counties will be scored **10X QSO
    /// points** as follows: Phone - 20 points each / CW – 30 points each /
    /// Digital - 50 points each."
    func testARareCountyPaysTenTimesTheModeRate() {
        let abbrs = Set(ncqp.counties.map(\.abbr))
        for (mode, rare, ordinary) in [
            (ModeClass.phone, 20, 2), (.cw, 30, 3), (.digital, 50, 5),
        ] {
            XCTAssertEqual(
                ncqp.pointsTable(forTheirLoc: "GRM", countyAbbrs: abbrs).points(for: mode),
                rare, "\(mode) in Graham — the sponsor's printed rare-county table")
            XCTAssertEqual(
                ncqp.pointsTable(forTheirLoc: "WAK", countyAbbrs: abbrs).points(for: mode),
                ordinary, "\(mode) in Wake — an ordinary county")
        }
    }

    /// The county-code trap with a price on it, now that the price is real:
    /// `DAV` Davie is one of the rare ten and `DVD` Davidson is not, so logging
    /// the wrong one of the two costs 27 points on a single CW QSO before the
    /// multiplier ever touches it.
    func testDavieIsRareAndDavidsonIsNot() {
        let abbrs = Set(ncqp.counties.map(\.abbr))
        XCTAssertEqual(ncqp.pointsTable(forTheirLoc: "DAV", countyAbbrs: abbrs).cw, 30)
        XCTAssertEqual(ncqp.pointsTable(forTheirLoc: "DVD", countyAbbrs: abbrs).cw, 3)
        // …and the same one letter apart in the other confusable pairs.
        XCTAssertEqual(ncqp.pointsTable(forTheirLoc: "GRM", countyAbbrs: abbrs).cw, 30)
        XCTAssertEqual(ncqp.pointsTable(forTheirLoc: "GRA", countyAbbrs: abbrs).cw, 3)
        XCTAssertEqual(ncqp.pointsTable(forTheirLoc: "PER", countyAbbrs: abbrs).cw, 30)
        XCTAssertEqual(ncqp.pointsTable(forTheirLoc: "PEQ", countyAbbrs: abbrs).cw, 3)
    }

    /// **The placement the sponsor insists on**: "These points are added to the
    /// rest of the regular QSO Points **prior to MULT multiplication** so they
    /// have a significant positive effect on the final score."
    ///
    /// One rare and one ordinary county, both CW, two multipliers: 30 + 3 = 33
    /// QSO points × 2 = 66. Paid as a bonus instead it would have been
    /// 6 + 27 = 33 — half the score — so this number is what separates the two
    /// readings.
    func testTheTenTimesLandsBeforeTheMultiplication() {
        let s = ScoreEngine.score(log: outLog([
            qso(call: "W4G", band: .m20, mode: .cw, their: "GRM"),
            qso(call: "W4W", band: .m20, mode: .cw, their: "WAK"),
        ]), party: ncqp)
        XCTAssertEqual(s.qsoPoints, 33, "30 for Graham, 3 for Wake")
        XCTAssertEqual(s.multiplierCount, 2)
        XCTAssertEqual(s.bonusPoints, 0, "two counties is short of the five-county sweep")
        XCTAssertEqual(s.total, 66)
    }

    /// The 10× is stated unconditionally, two paragraphs after the multiplier
    /// rules split "NC participants" from "Non-NC participants" — so an NC
    /// station working Graham earns it exactly as an out-of-state entrant does.
    func testAnInStateEntrantEarnsTheTenTimesToo() {
        let s = ScoreEngine.score(log: inLog([
            qso(call: "W4G", band: .m20, mode: .cw, my: "WAK", their: "GRM"),
        ]), party: ncqp)
        XCTAssertEqual(s.qsoPoints, 30)
    }

    /// "If at least one QSO is made with a station in **five** of the 'Rarest of
    /// NC' counties, **500 additional bonus points** are added to the score
    /// **after multiplication**. This would constitute a sweep."
    func testFiveOfTheRareTenPaysFiveHundredOnce() throws {
        XCTAssertEqual(
            ncqp.bonuses,
            [.designatedCountySweep(counties: Self.rarest.sorted(), need: 5, points: 500)],
            "the sweep is over the named ten, not any five counties")

        func bonus(_ counties: ArraySlice<String>) -> Int {
            let rows = counties.enumerated().map { i, c in qso(call: "W4R\(i)", their: c) }
            return ScoreEngine.score(log: outLog(Array(rows)), party: ncqp).bonusPoints
        }
        XCTAssertEqual(bonus(Self.rarest.prefix(4)), 0, "four is short of the sweep")
        XCTAssertEqual(bonus(Self.rarest.prefix(5)), 500)
        XCTAssertEqual(bonus(Self.rarest.prefix(10)), 500,
                       "'at least' five — all ten still pays the one 500")
    }

    /// Five *ordinary* counties are not a sweep. This is the distinction
    /// `sweepTiers` could not draw, and the reason it was not reused: it counts
    /// any counties, so it would have paid nearly every log.
    func testFiveOrdinaryCountiesAreNotASweep() {
        let ordinary = ["WAK", "MEC", "GUI", "FOR", "DUR"]
        for c in ordinary { XCTAssertFalse(Self.rarest.contains(c), "\(c) is not rare") }
        let rows = ordinary.enumerated().map { i, c in qso(call: "W4O\(i)", their: c) }
        let s = ScoreEngine.score(log: outLog(rows), party: ncqp)
        XCTAssertEqual(s.multiplierCount, 5)
        XCTAssertEqual(s.bonusPoints, 0)
    }

    /// Both rules together, end to end, in the sponsor's own order: "Multiply
    /// the total (QSO points plus Bonus QSO Points) times the total multiplier
    /// value. Add bonus points to score (as applicable) after the
    /// multiplication."
    ///
    /// Five rare counties on phone (5 × 20 = 100) plus two ordinary ones
    /// (2 × 2 = 4) is 104 QSO points over 7 multipliers — 728 — and the sweep
    /// adds its 500 afterwards.
    func testTheWholeFormulaEndToEnd() {
        var rows = Self.rarest.prefix(5).enumerated().map { i, c in
            qso(call: "W4R\(i)", mode: .phone, their: c)
        }
        rows += ["WAK", "MEC"].enumerated().map { i, c in
            qso(call: "W4O\(i)", mode: .phone, their: c)
        }
        let s = ScoreEngine.score(log: outLog(rows), party: ncqp)
        XCTAssertEqual(s.validQSOs, 7)
        XCTAssertEqual(s.qsoPoints, 104)
        XCTAssertEqual(s.multiplierCount, 7)
        XCTAssertEqual(s.bonusPoints, 500)
        XCTAssertEqual(s.total, 104 * 7 + 500)
    }

    // MARK: Multipliers — once overall, and the sponsor states the total

    /// "Count each multiplier worked only once across all modes, bands, and
    /// operating location." The Article 18 pair: neither a second band nor a
    /// second mode may add anything.
    func testMultipliersCountOnceOverall() {
        XCTAssertEqual(ncqp.multipliers.inState.countScope, .once)
        XCTAssertEqual(ncqp.multipliers.outState.countScope, .once)
        let s = ScoreEngine.score(log: outLog([
            qso(call: "W4A", band: .m20, mode: .cw, their: "WAK"),
            qso(call: "W4A", band: .m40, mode: .cw, their: "WAK"),
            qso(call: "W4A", band: .m20, mode: .phone, their: "WAK"),
        ]), party: ncqp)
        XCTAssertEqual(s.validQSOs, 3)
        XCTAssertEqual(s.multiplierCount, 1)
    }

    func testOutOfStateCeilingIs100Counties() {
        XCTAssertEqual(Set(ncqp.multipliers.outState.classes), [.county])
        let rows = ncqp.counties.enumerated().map { i, c in qso(call: "W4\(i)", their: c.abbr) }
        XCTAssertEqual(ScoreEngine.score(log: outLog(rows), party: ncqp).multiplierCount, 100)
    }

    /// "Work 100 North Carolina Counties, 49 US States (not NC) plus DC, 13
    /// Canadian Provinces/Territories, plus one DX. **164 total possible.**"
    func testInStateMaximumIsExactlyTheSponsorsStated164() {
        XCTAssertEqual(Set(ncqp.multipliers.inState.classes), [.county, .state, .province, .dx])
        var rows: [QSO] = []
        for (i, c) in ncqp.counties.enumerated() {
            rows.append(qso(call: "W4C\(i)", my: "WAK", their: c.abbr))
        }
        let stateTokens = MultClass.acceptedStateTokens.subtracting(["NC"]).sorted()
        XCTAssertEqual(stateTokens.count, 50, "49 states + DC")
        for (i, t) in stateTokens.enumerated() {
            rows.append(qso(call: "K\(i)ST", my: "WAK", their: t))
        }
        for (i, p) in MultClass.canadianProvinces.sorted().enumerated() {
            rows.append(qso(call: "VE\(i)P", my: "WAK", their: p))
        }
        rows.append(qso(call: "JA1XX", my: "WAK", their: "DX"))

        let s = ScoreEngine.score(log: inLog(rows), party: ncqp)
        XCTAssertEqual(s.workedValues(.county).count, 100)
        XCTAssertEqual(s.workedValues(.state).count, 50)
        XCTAssertEqual(s.workedValues(.province).count, 13)
        XCTAssertEqual(s.workedValues(.dx), ["DX"], "'plus one DX' — all DX is one multiplier")
        XCTAssertEqual(s.multiplierCount, 164, "the sponsor's own stated maximum")
        // …and WAK, the county this log is operating from, is among the 100 it
        // worked. The county-activation multiplier is forfeit on a worked county
        // precisely so that this stays 164 rather than becoming 165, which is
        // how the arithmetic settles a rule the sponsor never qualified.
        XCTAssertEqual(s.selfActivatedCounties, [])
    }

    /// "49 US States (**not NC**)" — stated outright in the negative, as MNQP
    /// does and the opposite of SCQP.
    func testNorthCarolinaIsNotAStateMultiplier() {
        XCTAssertFalse(ncqp.multipliers.inState.homeStateCountsViaCounty)
        let s = ScoreEngine.score(log: inLog([qso(my: "WAK", their: "MEC")]), party: ncqp)
        XCTAssertEqual(s.workedValues(.state), [])
        XCTAssertFalse(ncqp.validOutStateTokens.contains("NC"))
    }

    func testDCCountsWithTheStatesAndIsNotAliased() throws {
        XCTAssertEqual(ncqp.stateAliases, [:])
        XCTAssertEqual(try ExchangeParser.parse("DC", party: ncqp, role: .inState).get().locations,
                       ["DC"])
    }

    // MARK: The county you operate from — every NC station, fixed included

    /// "Note: **NC stations** may include the county from which operation takes
    /// place in the Multiplier count regardless of whether any QSOs are logged
    /// from that same county."
    ///
    /// **The broadest form of this rule in the catalogue.** Four other sponsors
    /// give it to roving categories; NCQP says "NC stations", naming Mobile and
    /// Portable only as the multi-county case — so a *fixed* NC station counts
    /// the county it sits in, and NCQP is the only party where that is true.
    func testEveryNCStationCountsTheCountyItOperatesFrom() throws {
        let act = try XCTUnwrap(ncqp.multipliers.inState.activatedCountyMultiplier)
        XCTAssertEqual(Set(act.categories), Set(StationProfile.CategoryStation.allCases))

        for category in StationProfile.CategoryStation.allCases {
            let s = ScoreEngine.score(
                log: inLog([qso(call: "K5A", my: "WAK", their: "TX")], station: category),
                party: ncqp
            )
            XCTAssertEqual(s.selfActivatedCounties, ["WAK"], "\(category.rawValue)")
            XCTAssertEqual(s.multiplierCount, 2, "TX worked, WAK sat in")
        }
    }

    /// "…this provision is applied to **each county activated where at least one
    /// QSO was completed**." A mobile counts every county it made a QSO from.
    func testAMobileCountsEachCountyItActivated() throws {
        let act = try XCTUnwrap(ncqp.multipliers.inState.activatedCountyMultiplier)
        XCTAssertEqual(act.minCount, 1)
        XCTAssertEqual(act.countUnit, .qsos)
        XCTAssertEqual(act.countScope, .once, "counted once, like everything else here")

        let s = ScoreEngine.score(log: inLog([
            qso(call: "K5A", my: "WAK", their: "TX"),
            qso(call: "K5B", my: "MEC", their: "OK"),
            qso(call: "K5C", my: "GRM", their: "VA"),
        ], station: .mobile), party: ncqp)
        XCTAssertEqual(s.selfActivatedCounties, ["WAK", "MEC", "GRM"])
        XCTAssertEqual(s.multiplierCount, 6, "three states worked, three counties sat in")
    }

    /// **The 164 ceiling is what settles this**, since the rules attach no "if
    /// not otherwise worked" clause the way TnQP and VAQP do: 100 counties + 50
    /// state-class tokens + 13 provinces + 1 DX is exactly 164, so a county both
    /// operated from and worked cannot make it 165.
    func testACountyBothOperatedFromAndWorkedCountsOnce() throws {
        let act = try XCTUnwrap(ncqp.multipliers.inState.activatedCountyMultiplier)
        XCTAssertTrue(act.notOtherwiseWorked, "165 is not an available total")

        let s = ScoreEngine.score(log: inLog([
            qso(call: "W4A", my: "WAK", their: "WAK"),
        ], station: .mobile), party: ncqp)
        XCTAssertEqual(s.workedValues(.county), ["WAK"])
        XCTAssertEqual(s.selfActivatedCounties, [], "already earned by working it")
        XCTAssertEqual(s.multiplierCount, 1)
    }

    /// Out-of-state entrants never reach the rule: it lives on the in-state side.
    func testOutOfStateEntrantsAreUnaffected() {
        XCTAssertNil(ncqp.multipliers.outState.activatedCountyMultiplier)
        let s = ScoreEngine.score(log: outLog([qso(call: "W4A", their: "WAK")]), party: ncqp)
        XCTAssertEqual(s.selfActivatedCounties, [])
        XCTAssertEqual(s.multiplierCount, 1)
    }

    // MARK: County lines — two, logged as two

    func testCountyLineIsTwoAndLogsAsTwoRows() throws {
        XCTAssertEqual(ncqp.maxSimultaneousCounties, 2)
        XCTAssertEqual(
            ExchangeParser.parse("WAK/DUR/ORA", party: ncqp, role: .inState),
            .failure(.tooManyCounties(3)),
            "'A maximum of two counties may be worked simultaneously'"
        )
        let rows = CountyLineExpander.expand(
            entry: .init(
                call: "W4LIN", rstSent: "", rstRcvd: "",
                band: .m40, modeClass: .cw, rawMode: "CW",
                freqKHz: nil, timestampUTC: Date(timeIntervalSince1970: 1_772_377_200)
            ),
            myLocs: ["TX"],
            theirLocs: ["WAK", "DUR"]
        )
        XCTAssertEqual(rows.count, 2, "'must be logged as separate QSOs with two lines'")
        let s = ScoreEngine.score(log: outLog(rows), party: ncqp)
        XCTAssertEqual(s.validQSOs, 2)
        XCTAssertEqual(s.multiplierCount, 2)
    }

    // MARK: Dupes and scope of credit

    func testDupesAreOncePerBandPerMode() {
        let a = qso(call: "W4M", band: .m20, mode: .cw, their: "WAK")
        var repeated = a
        repeated.id = UUID()
        repeated.timestampUTC = a.timestampUTC.addingTimeInterval(600)
        let s = ScoreEngine.score(log: outLog([a, repeated]), party: ncqp)
        XCTAssertEqual(s.dupeCount, 1)
        XCTAssertEqual(s.validQSOs, 1)
    }

    func testMobileChangingCountyIsANewQSO() {
        let s = ScoreEngine.score(log: outLog([
            qso(call: "W4MOB", band: .m40, mode: .cw, their: "WAK"),
            qso(call: "W4MOB", band: .m40, mode: .cw, their: "DUR"),
        ]), party: ncqp)
        XCTAssertEqual(s.dupeCount, 0)
        XCTAssertEqual(s.validQSOs, 2)
        XCTAssertEqual(s.multiplierCount, 2)
    }

    func testExchangeParsing() throws {
        XCTAssertEqual(try ExchangeParser.parse("wak", party: ncqp, role: .inState).get().locations,
                       ["WAK"])
        XCTAssertEqual(try ExchangeParser.parse("NEW", party: ncqp, role: .inState).get().locations,
                       ["NEW"])
        XCTAssertEqual(try ExchangeParser.parse("TX", party: ncqp, role: .inState).get().locations,
                       ["TX"])
        XCTAssertEqual(try ExchangeParser.parse("DX", party: ncqp, role: .inState).get().locations,
                       ["DX"])
        guard case .failure = ExchangeParser.parse("NC", party: ncqp, role: .inState) else {
            return XCTFail("NC must be rejected — North Carolina stations send a county")
        }
    }

    /// "Stations outside of North Carolina (Non-NC) work NC stations only."
    func testOutOfStateEntrantsGetNoCreditForNonNorthCarolinaContacts() {
        XCTAssertTrue(ncqp.outStateWorksHomeStationsOnly)
        let s = ScoreEngine.score(log: outLog([
            qso(call: "W4A", their: "WAK"),
            qso(call: "K5B", their: "TX"),
        ]), party: ncqp)
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertEqual(s.outOfScopeCount, 1)
    }

    // MARK: Schedule — ten hours, Sunday only

    func testScheduleIsOneTenHourSundayWindow() throws {
        let windows = try XCTUnwrap(ncqp.schedule)
        XCTAssertEqual(windows.count, 1)
        let f = ISO8601DateFormatter()
        XCTAssertEqual(windows[0].start, f.date(from: "2026-03-01T15:00:00Z"))
        XCTAssertEqual(windows[0].end, f.date(from: "2026-03-02T01:00:00Z"),
                       "printed as a round instant — no last-minute notation to resolve")
        XCTAssertEqual(windows[0].end.timeIntervalSince(windows[0].start), 10 * 3600)

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        XCTAssertEqual(utc.component(.weekday, from: windows[0].start), 1, "Sunday, like ILQP")
        XCTAssertEqual(utc.component(.day, from: windows[0].start), 1)
        XCTAssertEqual(utc.component(.month, from: windows[0].start), 3)
    }

    func testNotesRecordNoLimitationsAndTheFT8Exclusion() throws {
        let notes = try XCTUnwrap(ncqp.notes)
        XCTAssertTrue(notes.contains("verified: partial"))
        // None left. The 10× and the sweep stopped being limitations on
        // 2026-07-28, the county-activation multiplier on 2026-08-04, and each
        // one's prose is now a plain statement of what the app does.
        XCTAssertFalse(notes.contains("KNOWN LIMITATION"),
                       "every scoring rule of this party is expressed")
        XCTAssertTrue(notes.contains("THE 'RAREST OF NC' SCORING IS APPLIED, BOTH HALVES OF IT"))
        XCTAssertTrue(notes.contains("EVERY NC STATION COUNTS THE COUNTY IT OPERATES FROM"))
        XCTAssertTrue(notes.contains("the Cabrillo export leaves it out, as the rules ask"))
        XCTAssertTrue(notes.contains("Showcase contacts go to the sponsor through its separate form"),
                      "FT8/FT4 belong to the separate Weak Signal Showcase")
        XCTAssertFalse(notes.contains("KEEP FT8/FT4 OUT OF THIS LOG"))
        XCTAssertTrue(notes.contains("ENCODED BY COLOUR"))
        // What keeps it partial is now a provenance question, not a score.
        let questions = try XCTUnwrap(ncqp.openQuestions)
        XCTAssertTrue(questions.contains("CABRILLO CONTEST VALUE"))
    }

    /// The gaps that closed, stated as a roster: nothing `scoreAffecting` is
    /// left, and the one caveat that remains costs the operator no points.
    func testNoScoreAffectingCaveatRemains() {
        XCTAssertEqual(ncqp.caveats.count, 1)
        XCTAssertEqual(ncqp.caveats.first?.kind, .provenance)
        XCTAssertTrue(ncqp.blockingCaveats.isEmpty,
                      "the 10×, the sweep and the self-activation multiplier all score now")
        XCTAssertTrue(
            ncqp.caveats.first?.summary.contains("WA7BNM") ?? false,
            "what is left is where the Cabrillo CONTEST header came from")
    }
}
