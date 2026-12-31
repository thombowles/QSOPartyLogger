import XCTest
@testable import QSOPartyLogger

/// Idaho QSO Party ("The SPUD RUN") — built from the sponsor's own rules page and
/// its 44-county map/list, read verbatim 2026-07-26. See docs/research/idqp_rules.md.
///
/// **Its dates are reconstructed, not copied.** The sponsor's date block carries
/// four errors in eleven lines, including a literal `xxxxZ` placeholder — see
/// `testScheduleIsReconstructedFromFormulaDurationAndEDTAnchors`.
///
/// Idaho is also one of 7QP's seven states, so this county list is reusable when
/// the 7th Call Area party is built.
final class IdahoQSOPartyTests: XCTestCase {

    var idqp: PartyDefinition!

    override func setUpWithError() throws {
        idqp = try XCTUnwrap(PartyCatalog.party(id: "idqp"), "bundled IDQP should load")
    }

    var seq: TimeInterval = 0
    /// The exchange carries no signal report — "the RST is no longer part of the
    /// contest" — so the report fields are empty, as the app records them.
    func qso(
        call: String = "K7ABC",
        band: Band = .m20,
        mode: ModeClass = .cw,
        my: String = "TX",
        their: String = "ADA"
    ) -> QSO {
        seq += 60
        return QSO(
            timestampUTC: Date(timeIntervalSince1970: 1_804_953_600 + seq),  // 2027-03-13 16:00Z
            call: call, band: band, modeClass: mode,
            rawMode: mode == .phone ? "SSB" : mode == .cw ? "CW" : "RTTY",
            rstSent: "", rstRcvd: "",
            myLoc: my, theirLoc: their
        )
    }

    func outLog(_ qsos: [QSO]) -> ContestLog {
        var log = ContestLog(partyID: "idqp")
        log.myLocation = .outOfState(location: "TX")
        log.qsos = qsos
        return log
    }

    func inLog(_ qsos: [QSO], from county: String = "ADA") -> ContestLog {
        var log = ContestLog(partyID: "idqp")
        log.myLocation = .inState(counties: [county])
        log.qsos = qsos
        return log
    }

    // MARK: County data — 44, and the B cluster is the worst in the repo

    func testCountyData() {
        XCTAssertEqual(idqp.counties.count, 44, "Idaho has 44 counties")
        XCTAssertEqual(Set(idqp.counties.map(\.abbr)).count, 44)
        XCTAssertEqual(Set(idqp.counties.map(\.name)).count, 44)
        XCTAssertEqual(idqp.countyAbbrLengths, [3], "uniformly 3 letters")
    }

    /// **Ten counties begin with B, and `BON` is not a code at all** — Bonner and
    /// Bonneville would both claim it, so the sponsor gave neither the naive
    /// abbreviation.
    func testTheBClusterAndTheMissingBON() {
        XCTAssertEqual(idqp.county(for: "BNR")?.name, "Bonner")
        XCTAssertEqual(idqp.county(for: "BNV")?.name, "Bonneville")
        XCTAssertNil(idqp.county(for: "BON"), "neither Bonner nor Bonneville is BON")

        for (code, name) in [("BAN", "Bannock"), ("BEA", "Bear Lake"), ("BEN", "Benewah"),
                             ("BIN", "Bingham"), ("BLA", "Blaine"), ("BOI", "Boise"),
                             ("BOU", "Boundary"), ("BUT", "Butte")] {
            XCTAssertEqual(idqp.county(for: code)?.name, name)
        }
        XCTAssertEqual(idqp.counties.filter { $0.abbr.hasPrefix("B") }.count, 10)
    }

    func testTheOtherDenseClusters() {
        XCTAssertEqual(idqp.county(for: "CAM")?.name, "Camas")
        XCTAssertEqual(idqp.county(for: "CAN")?.name, "Canyon")
        XCTAssertEqual(idqp.county(for: "CAR")?.name, "Caribou")
        XCTAssertEqual(idqp.county(for: "CAS")?.name, "Cassia")
        XCTAssertEqual(idqp.county(for: "CLA")?.name, "Clark")
        XCTAssertEqual(idqp.county(for: "CLE")?.name, "Clearwater")
        XCTAssertEqual(idqp.county(for: "LAT")?.name, "Latah")
        XCTAssertEqual(idqp.county(for: "LEM")?.name, "Lemhi")
        XCTAssertEqual(idqp.county(for: "LEW")?.name, "Lewis")
        XCTAssertEqual(idqp.county(for: "LIN")?.name, "Lincoln")
        XCTAssertEqual(idqp.county(for: "NEZ")?.name, "Nez Perce", "two words")
        XCTAssertEqual(idqp.county(for: "TWI")?.name, "Twin Falls", "two words")
        XCTAssertEqual(idqp.county(for: "IDA")?.name, "Idaho",
                       "the county — distinct from the ID token, which is never sent")
        XCTAssertEqual(idqp.county(for: "koo")?.name, "Kootenai", "case-insensitive")
    }

    // MARK: Shape

    func testPartyShape() {
        XCTAssertEqual(idqp.cabrilloContest, "ID-QSO-PARTY", "WA7BNM; the rules print none")
        XCTAssertEqual(idqp.homeState, "ID")
        XCTAssertEqual(idqp.allowedModeClasses, ModeClass.allCases)
        XCTAssertEqual(idqp.dxStyle, .prefix, "'DX stations send your DXCC prefix/country'")
        XCTAssertFalse(idqp.exchangeIncludesRST,
                       "'the RST is no longer part of the contest'")
        XCTAssertFalse(idqp.exchangeIncludesSerial)
        XCTAssertNil(idqp.scoreMultipliers)
        XCTAssertTrue(idqp.isPartiallyVerified)
    }

    /// "Bands, only 160 - 80 - 40 - 20 - 15 - 10 meters" — stated twice, HF only.
    func testSixHFBands() {
        XCTAssertEqual(idqp.validBands, [.m160, .m80, .m40, .m20, .m15, .m10])
        for excluded in [Band.m60, .m30, .m17, .m12, .m6, .m2, .cm125, .cm70] {
            XCTAssertFalse(idqp.validBands.contains(excluded), "\(excluded.rawValue) excluded")
        }
    }

    // MARK: Points

    func testPointsByMode() {
        XCTAssertEqual(idqp.points.points(for: .phone), 1)
        XCTAssertEqual(idqp.points.points(for: .cw), 2)
        XCTAssertEqual(idqp.points.points(for: .digital), 2)
    }

    // MARK: Modes — "No FT-8 type modes"

    /// Rule 5D: "Digital only, these include any digital mode that requires
    /// operator input, FT-8 is incompatible with our exchange, so No FT-8 type
    /// modes". Re-read 2026-12-02. FT4 is the same type, so both are barred and
    /// RTTY and PSK31 stay. The radio bar's standing note is the one the spec
    /// put to Tom, word for word.
    func testFT8TypeModesAreBarred() {
        XCTAssertEqual(idqp.excludedRawModes, ["FT8", "FT4"], "'so No FT-8 type modes'")
        XCTAssertEqual(ModeCatalog.offered(for: idqp), ["CW", "SSB", "FM", "AM", "RTTY", "PSK31"],
                       "'any digital mode that requires operator input'")
        XCTAssertEqual(ModeCatalog.notices(refused: nil, logged: "FT8", party: idqp),
                       ["FT8 not valid for Idaho QSO Party"])

        var ft8 = qso(call: "K7A", mode: .digital, their: "ADA")
        ft8.rawMode = "FT8"
        let log = outLog([ft8, qso(call: "K7B", mode: .digital, their: "BNR")])
        let s = ScoreEngine.score(log: log, party: idqp)
        XCTAssertEqual(s.invalidModeCount, 1, "'FT-8 is incompatible with our exchange'")
        XCTAssertEqual(s.qsoPoints, 2, "the RTTY contact's 2 alone")
        XCTAssertEqual(s.multiplierCount, 1, "Bonner only: a barred contact works no county")

        // Not a contest QSO, so not in the Cabrillo file either (2026-12-02).
        // The ADIF keeps it: that file is the station's record.
        XCTAssertTrue(idqp.cabrilloOmitsExcludedModes, "'so No FT-8 type modes'")
        let cabrillo = CabrilloExporter.export(log: log, party: idqp, score: s)
        XCTAssertFalse(cabrillo.contains("K7A"), "'so No FT-8 type modes'")
        XCTAssertTrue(cabrillo.contains("K7B"))
        XCTAssertTrue(AdifExporter.export(log: log, party: idqp).contains("K7A"), "the ADIF keeps every row")
    }

    /// "ALL QRP QSO's count 5 points. voice, CW, digital" — a QRP entrant's,
    /// since a worked station's power is in no exchange.
    func testEveryQRPContactPaysFivePoints() {
        var log = outLog([
            qso(band: .m20, mode: .phone, their: "ADA"),
            qso(band: .m20, mode: .cw, their: "BNR"),
            qso(band: .m20, mode: .digital, their: "BUT"),
        ])
        for (power, points) in [(StationProfile.CategoryPower.qrp, 15), (.low, 5), (.high, 5)] {
            log.station.categoryPower = power
            XCTAssertEqual(ScoreEngine.score(log: log, party: idqp).qsoPoints, points, power.rawValue)
        }
    }

    /// "Any Expedition or Rover or a home station… will get 500 bonus points
    /// (or 1000) (or 1500) (see list) if they make MORE THAN 10 contacts", and
    /// the list's page says 10. Eleven satisfies both. The 2027 list is 25
    /// counties, none of them at 1500.
    func testActivatingADormantCountyPaysItsListedValue() {
        func rows(_ county: String, _ n: Int) -> [QSO] {
            (0..<n).map { qso(call: "W\($0)AA", mode: .phone, my: county, their: "TX") }
        }
        func bonus(_ rows: [QSO], _ category: StationProfile.CategoryStation) -> Int {
            var log = inLog(rows)
            log.station.categoryStation = category
            return ScoreEngine.score(log: log, party: idqp).bonusPoints
        }
        for category in [StationProfile.CategoryStation.fixed, .rover, .expedition, .mobile, .portable] {
            XCTAssertEqual(bonus(rows("BUT", 11), category), 1000, category.rawValue)
        }
        XCTAssertEqual(bonus(rows("ADM", 11) + rows("VAL", 11), .rover), 1500)
        XCTAssertEqual(bonus(rows("ADM", 10), .rover), 0, "more than ten")
        XCTAssertEqual(bonus(rows("ADA", 11), .fixed), 0, "Ada is on the air every year")
        let listed = idqp.bonuses.flatMap { rule -> [String] in
            if case .activatedCountyCount(_, _, _, _, _, let counties) = rule { return counties ?? [] }
            return []
        }
        XCTAssertEqual(Set(listed).count, 25)
        XCTAssertTrue(Set(listed).isSubset(of: Set(idqp.counties.map(\.abbr))))
    }

    // MARK: Multipliers — once per mode

    /// "A multiplier is counted once per mode, regardless of the number of bands
    /// on which it is worked." The Article 18 pair: a second *band* adds nothing,
    /// a second *mode* adds one.
    func testMultipliersCountOncePerMode() {
        XCTAssertEqual(idqp.multipliers.inState.countScope, .perMode)
        XCTAssertEqual(idqp.multipliers.outState.countScope, .perMode)

        let secondBand = ScoreEngine.score(log: outLog([
            qso(call: "K7A", band: .m20, mode: .cw, their: "ADA"),
            qso(call: "K7A", band: .m40, mode: .cw, their: "ADA"),
        ]), party: idqp)
        XCTAssertEqual(secondBand.validQSOs, 2)
        XCTAssertEqual(secondBand.multiplierCount, 1, "a second band adds nothing")

        let secondMode = ScoreEngine.score(log: outLog([
            qso(call: "K7A", band: .m20, mode: .cw, their: "ADA"),
            qso(call: "K7A", band: .m20, mode: .phone, their: "ADA"),
        ]), party: idqp)
        XCTAssertEqual(secondMode.multiplierCount, 2, "a second mode does")
    }

    func testOutOfStateCeilingIs44CountiesPerMode() {
        XCTAssertEqual(Set(idqp.multipliers.outState.classes), [.county])
        let rows = idqp.counties.enumerated().map { i, c in qso(call: "K7\(i)", their: c.abbr) }
        XCTAssertEqual(ScoreEngine.score(log: outLog(rows), party: idqp).multiplierCount, 44)
    }

    /// "count each US state (**including Idaho**), Canada province, and DXCC
    /// country" — stated outright, as SCQP does, while Idaho stations send a
    /// county so the token `ID` is never received.
    func testIdahoIsAMultiplierReachableThroughACounty() {
        XCTAssertTrue(idqp.multipliers.inState.homeStateCountsViaCounty)
        XCTAssertFalse(idqp.validOutStateTokens.contains("ID"))
        let s = ScoreEngine.score(log: inLog([
            qso(call: "K7A", my: "ADA", their: "KOO"),
        ]), party: idqp)
        XCTAssertEqual(s.workedValues(.county), ["KOO"])
        XCTAssertEqual(s.workedValues(.state), ["ID"], "the county yields the state too")
        XCTAssertEqual(s.multiplierCount, 2)
    }

    /// DXCC countries count individually and are uncapped for Idaho stations.
    func testDXCCCountriesAreUncappedForIdahoStations() {
        XCTAssertNil(idqp.multipliers.inState.dxMultCap)
        let prefixes = ["DL", "JA", "G", "F", "I", "EA"]
        let rows = prefixes.enumerated().map { i, p in
            qso(call: "\(p)1AA\(i)", my: "ADA", their: p)
        }
        XCTAssertEqual(ScoreEngine.score(log: inLog(rows), party: idqp).multiplierCount, 6)
    }

    /// "W/VE stations (including KH6/KL7)… DX stations (including KH2/KP4)" —
    /// the same split OKQP states, one party earlier.
    func testAlaskaAndHawaiiAreStatesWhileGuamAndPuertoRicoAreDX() throws {
        for token in ["AK", "HI"] {
            XCTAssertEqual(
                try ExchangeParser.parse(token, party: idqp, role: .inState).get().locations,
                [token]
            )
        }
        let s = ScoreEngine.score(log: inLog([
            qso(call: "KL7A", my: "ADA", their: "AK"),
            qso(call: "KH2B", my: "ADA", their: "KH2"),
        ]), party: idqp)
        XCTAssertEqual(s.workedValues(.state), ["AK"])
        XCTAssertEqual(s.workedValues(.dx), ["KH2"])
    }

    // MARK: County lines — two

    /// "Idaho stations on a county line may be claimed as a QSO and a multiplier
    /// from each county (**2 QSO's and 2 multipliers**)."
    func testCountyLineIsTwoAndPaysTwoOfEach() throws {
        XCTAssertEqual(idqp.maxSimultaneousCounties, 2)
        XCTAssertEqual(
            ExchangeParser.parse("ADA/BOI/CAN", party: idqp, role: .inState),
            .failure(.tooManyCounties(3))
        )
        let rows = CountyLineExpander.expand(
            entry: .init(
                call: "K7IQP", rstSent: "", rstRcvd: "",
                band: .m40, modeClass: .cw, rawMode: "CW",
                freqKHz: nil, timestampUTC: Date(timeIntervalSince1970: 1_773_504_000)
            ),
            myLocs: ["TX"],
            theirLocs: ["ADA", "BOI"]
        )
        XCTAssertEqual(rows.count, 2)
        let s = ScoreEngine.score(log: outLog(rows), party: idqp)
        XCTAssertEqual(s.validQSOs, 2, "'2 QSO's'")
        XCTAssertEqual(s.qsoPoints, 4, "CW 2 points each")
        XCTAssertEqual(s.multiplierCount, 2, "'and 2 multipliers'")
    }

    // MARK: Dupes, exchange, credit

    func testMobileChangingCountyIsANewQSO() {
        let s = ScoreEngine.score(log: outLog([
            qso(call: "K7IQP", band: .m40, mode: .cw, their: "ADA"),
            qso(call: "K7IQP", band: .m40, mode: .cw, their: "KOO"),
        ]), party: idqp)
        XCTAssertEqual(s.dupeCount, 0)
        XCTAssertEqual(s.validQSOs, 2)
        XCTAssertEqual(s.multiplierCount, 2)
    }

    func testExchangeParsing() throws {
        XCTAssertEqual(try ExchangeParser.parse("ada", party: idqp, role: .inState).get().locations,
                       ["ADA"])
        XCTAssertEqual(try ExchangeParser.parse("BNV", party: idqp, role: .inState).get().locations,
                       ["BNV"])
        XCTAssertEqual(try ExchangeParser.parse("TX", party: idqp, role: .inState).get().locations,
                       ["TX"])
        XCTAssertEqual(try ExchangeParser.parse("DL", party: idqp, role: .inState).get().locations,
                       ["DL"])
        guard case .failure = ExchangeParser.parse("ID", party: idqp, role: .inState) else {
            return XCTFail("ID must be rejected — Idaho stations send a county")
        }
    }

    /// Inferred rather than stated — the objective and the multiplier rules point
    /// this way but no sentence forbids other contacts outright, unlike MNQP's
    /// and NCQP's. Shipped on so a stray contact is visibly flagged; open
    /// question 2.
    func testOutOfStateCreditIsRestrictedByInference() throws {
        XCTAssertTrue(idqp.outStateWorksHomeStationsOnly)
        let s = ScoreEngine.score(log: outLog([
            qso(call: "K7A", their: "ADA"),
            qso(call: "K5B", their: "TX"),
        ]), party: idqp)
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertEqual(s.outOfScopeCount, 1)
        XCTAssertTrue(try XCTUnwrap(idqp.openQuestions).contains("no sentence forbids"))
    }

    // MARK: Schedule — three instants printed, one worked out

    /// The rules page prints 03:59Z and 1400Z on 14 March 2027 and 01:59Z on the
    /// 15th, and a literal `xxxxZ` for the Saturday start. "ON THE AIR 12 Hours"
    /// under each day puts that at 1600Z.
    func testScheduleIsThePrintedTimesAndTwelveHoursADay() throws {
        let windows = try XCTUnwrap(idqp.schedule)
        XCTAssertEqual(windows.count, 2)
        let f = ISO8601DateFormatter()

        XCTAssertEqual(windows[0].start, f.date(from: "2027-03-13T16:00:00Z"))
        XCTAssertEqual(windows[0].end, f.date(from: "2027-03-14T04:00:00Z"))
        XCTAssertEqual(windows[1].start, f.date(from: "2027-03-14T14:00:00Z"))
        XCTAssertEqual(windows[1].end, f.date(from: "2027-03-15T02:00:00Z"))
        for w in windows {
            XCTAssertEqual(w.end.timeIntervalSince(w.start), 12 * 3600, "'ON THE AIR 12 Hours'")
        }

        // The second full weekend of March 2027 is the 13th–14th.
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        XCTAssertEqual(utc.component(.weekday, from: windows[0].start), 7, "Saturday the 13th")
        XCTAssertEqual(utc.component(.day, from: windows[0].start), 13)
        XCTAssertEqual(utc.component(.weekday, from: windows[1].start), 1, "Sunday the 14th")
        XCTAssertEqual(utc.component(.day, from: windows[1].start), 14)

        // US daylight time starts that Sunday. Its local times agree with the Z
        // times; Saturday's printed "12 noon" would be 1700Z, which is open
        // question 1.
        var eastern = Calendar(identifier: .gregorian)
        eastern.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        XCTAssertEqual(eastern.component(.hour, from: windows[0].start), 11, "the page says 12 noon, still on standard time")
        XCTAssertEqual(eastern.component(.hour, from: windows[1].start), 10, "10 am Sunday")
        XCTAssertEqual(eastern.component(.hour, from: windows[1].end), 22,
                       "the printed 9:59 pm, rounded up to the stated 12 hours")
    }

    func testNotesRecordTheSaturdayStartAndEveryOpenQuestion() throws {
        let notes = try XCTUnwrap(idqp.notes)
        XCTAssertTrue(notes.contains("verified: partial"))
        XCTAssertTrue(notes.contains("THE SATURDAY START IS WORKED OUT, NOT PRINTED"))
        XCTAssertFalse(notes.contains("KNOWN LIMITATION"), "both closed 2026-12-31")
        XCTAssertTrue(idqp.blockingCaveats.isEmpty)
        XCTAssertTrue(notes.contains("FT8 AND FT4 ARE BARRED, AND THIS APP BARS THEM"))
        XCTAssertTrue(notes.contains("the Cabrillo export leaves it out"),
                      "a barred row stays out of the Cabrillo file since 2026-12-02")
        XCTAssertFalse(notes.contains("KEEP FT8 AND FT4 OUT OF THE LOG"))
        XCTAssertFalse(notes.contains("below this app's mode-class granularity"),
                       "excludedModes bars them now")
        let questions = try XCTUnwrap(idqp.openQuestions)
        XCTAssertTrue(questions.contains("idahoqso@gmail.com"))
    }
}
