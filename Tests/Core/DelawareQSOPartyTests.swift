import XCTest
@testable import QSOPartyLogger

/// Delaware QSO Party — built from the First State Amateur Radio Club's own
/// rules, read verbatim 2026-07-26. See docs/research/deqp_rules.md.
///
/// **Three counties, the smallest list in the app** — and the one party where
/// the list is trivial and nothing else is. Its newest rules are titled 2024,
/// it states no contest times at all, and its QSO points depend on which side
/// of the state line you are on.
final class DelawareQSOPartyTests: XCTestCase {

    var deqp: PartyDefinition!

    override func setUpWithError() throws {
        deqp = try XCTUnwrap(PartyCatalog.party(id: "deqp"), "bundled DEQP should load")
    }

    var seq: TimeInterval = 0
    func qso(
        call: String = "W3ABC", band: Band = .m20, mode: ModeClass = .cw,
        my: String = "TX", their: String = "NDE"
    ) -> QSO {
        seq += 60
        return QSO(
            timestampUTC: Date(timeIntervalSince1970: 1_777_741_200 + seq),  // 2026-05-02 17:00Z
            call: call, band: band, modeClass: mode,
            rawMode: mode == .phone ? "SSB" : mode == .cw ? "CW" : "RTTY",
            rstSent: mode == .phone ? "59" : "599",
            rstRcvd: mode == .phone ? "59" : "599",
            myLoc: my, theirLoc: their
        )
    }

    func outLog(_ qsos: [QSO], power: StationProfile.CategoryPower = .high) -> ContestLog {
        var log = ContestLog(partyID: "deqp")
        log.myLocation = .outOfState(location: "TX")
        log.station.categoryPower = power
        log.qsos = qsos
        return log
    }

    func inLog(_ qsos: [QSO], from county: String = "NDE") -> ContestLog {
        var log = ContestLog(partyID: "deqp")
        log.myLocation = .inState(counties: [county])
        log.qsos = qsos
        return log
    }

    // MARK: Three counties

    /// The smallest county list in the app, and the codes are the county's
    /// **initial plus DE** rather than a truncation of its name.
    func testThreeCountiesCodedByInitial() {
        XCTAssertEqual(deqp.counties.count, 3)
        XCTAssertEqual(deqp.county(for: "NDE")?.name, "New Castle")
        XCTAssertEqual(deqp.county(for: "KDE")?.name, "Kent")
        XCTAssertEqual(deqp.county(for: "SDE")?.name, "Sussex")
        XCTAssertNil(deqp.county(for: "NEW"), "not a truncation")
        XCTAssertEqual(deqp.county(for: "nde")?.name, "New Castle", "case-insensitive")

        // The Skeeter Hunt enumerates nothing at all (its multipliers are
        // the standard tables), so the superlative is among the parties
        // that enumerate.
        let smallest = PartyCatalog.loadBundled()
            .map(\.counties.count)
            .filter { $0 > 0 }
            .min()
        XCTAssertEqual(smallest, 3, "no enumerating party has fewer")
    }

    // MARK: Shape

    func testPartyShape() {
        XCTAssertEqual(deqp.cabrilloContest, "DE-QSO-PARTY")
        XCTAssertEqual(deqp.homeState, "DE")
        XCTAssertEqual(deqp.allowedModeClasses, ModeClass.allCases)
        XCTAssertTrue(deqp.exchangeIncludesRST)
        XCTAssertTrue(deqp.isPartiallyVerified)
        XCTAssertNil(deqp.hubSpots)
    }

    /// "…over 100 watts **×1**, 100 watts or less **×2**, 5 watts or less **×3**."
    func testThePowerMultiplierShips() throws {
        let m = try XCTUnwrap(deqp.scoreMultipliers)
        XCTAssertEqual(m.factor(power: .qrp, station: .fixed), 3)
        XCTAssertEqual(m.factor(power: .low, station: .fixed), 2)
        XCTAssertEqual(m.factor(power: .high, station: .fixed), 1)
    }

    // MARK: The asymmetric points

    /// **QSO points depend on which side of the state line you are on.**
    /// "Stations inside DE earn 1 point per phone QSO… Stations outside DE earn
    /// **10** points per phone QSO" — exactly ten times as much.
    ///
    /// An out-of-state entrant's valid QSOs are all with Delaware, so they all
    /// take the 10/20/20 table. This is the case that matters most and it is
    /// right.
    func testAnOutOfStateEntrantEarnsTenTimesAsMuch() {
        let s = ScoreEngine.score(log: outLog([
            qso(call: "W3A", mode: .phone, their: "NDE"),
            qso(call: "W3B", mode: .cw, their: "KDE"),
            qso(call: "W3C", mode: .digital, their: "SDE"),
        ]), party: deqp)
        XCTAssertEqual(s.validQSOs, 3)
        XCTAssertEqual(s.qsoPoints, 10 + 20 + 20)
    }

    /// A Delaware station working outside Delaware takes the 1/2/2 table, which
    /// is also right.
    func testADelawareStationWorkingOutsideEarnsTheSmallValues() {
        let s = ScoreEngine.score(log: inLog([
            qso(call: "W5A", mode: .phone, my: "NDE", their: "TX"),
            qso(call: "W5B", mode: .cw, my: "NDE", their: "CA"),
        ]), party: deqp)
        XCTAssertEqual(s.qsoPoints, 1 + 2)
    }

    /// "Stations inside DE earn 1 point per phone QSO, 2 points for digital QSO,
    /// and 2 points per CW QSO" — whoever they work, another Delaware station
    /// included, and that one "only count[s] for QSO point credit".
    func testDelawareToDelawarePaysTheInsideRate() {
        let s = ScoreEngine.score(log: inLog([
            qso(call: "W3DE", mode: .phone, my: "NDE", their: "KDE"),
            qso(call: "W3DE", mode: .cw, my: "NDE", their: "KDE"),
            qso(call: "W3DE", mode: .digital, my: "NDE", their: "KDE"),
        ]), party: deqp)
        XCTAssertEqual(s.validQSOs, 3)
        XCTAssertEqual(s.qsoPoints, 1 + 2 + 2)
        XCTAssertEqual(s.multiplierCount, 0)
    }

    /// "…any band and mode **6 meters and up**… 1 point per voice contact, 2
    /// points per digital contact to include CW", on either side of the line.
    func testSixMetersAndUpPaysOneAndTwo() {
        for (band, name) in [(Band.m6, "6 m"), (.m2, "2 m"), (.cm70, "70 cm"), (.cm23, "23 cm")] {
            let s = ScoreEngine.score(log: outLog([
                qso(call: "W3A", band: band, mode: .phone, their: "NDE"),
                qso(call: "W3A", band: band, mode: .cw, their: "NDE"),
                qso(call: "W3A", band: band, mode: .digital, their: "NDE"),
            ]), party: deqp)
            XCTAssertEqual(s.qsoPoints, 1 + 2 + 2, name)
        }
        let hf = ScoreEngine.score(log: outLog([qso(call: "W3A", band: .m10, mode: .phone, their: "NDE")]), party: deqp)
        XCTAssertEqual(hf.qsoPoints, 10, "10 m is still HF")
    }

    /// "Final score = the total of QSO points X location multipliers X power
    /// multiplier, + 50 point electronic submission bonus": added at the end,
    /// and this app writes the log that earns it.
    func testTheSubmissionBonusIsAddedAfterTheMultipliers() throws {
        XCTAssertEqual(deqp.bonuses, [.submission(points: 50)])
        var log = outLog([qso(call: "W3A", mode: .phone, their: "NDE")])
        log.station.categoryPower = .qrp
        XCTAssertEqual(ScoreEngine.score(log: log, party: deqp).total, 10 * 1 * 3 + 50)
        XCTAssertEqual(ScoreEngine.score(log: outLog([]), party: deqp).total, 0, "an empty log is not sent")
    }

    /// FT8's Field Day exchange ("1A DE") is the one gap left, and it costs
    /// nothing in the score.
    func testOnlyTheHoursAndTheFieldDayExchangeAreStillOpen() {
        XCTAssertEqual(deqp.caveats.map(\.kind), [.provenance, .cosmetic])
    }

    /// "Suggested frequencies: **All HF bands excluding WARC bands**", and
    /// "contacts on **any band and mode 6 meters and up**" — so the list runs
    /// to the top of the app's bands, 33 cm and 23 cm included.
    func testBandsAreHFLessWARCAndAnyBandFromSixMetresUp() {
        XCTAssertEqual(deqp.validBands,
                       [.m160, .m80, .m40, .m20, .m15, .m10, .m6, .m2, .cm125, .cm70, .cm33, .cm23])
        for warc in [Band.m30, .m17, .m12] {
            XCTAssertFalse(deqp.validBands.contains(warc), "excluding WARC bands")
        }
        for upper in [Band.cm33, .cm23] {
            XCTAssertTrue(deqp.validBands.contains(upper), "'any band and mode 6 meters and up'")
        }
    }

    // MARK: Multipliers

    /// "**Multipliers are by Band.**"
    func testMultipliersCountPerBand() {
        XCTAssertEqual(deqp.multipliers.inState.countScope, .perBand)
        XCTAssertEqual(deqp.multipliers.outState.countScope, .perBand)
        let s = ScoreEngine.score(log: outLog([
            qso(call: "W3A", band: .m20, mode: .cw, their: "NDE"),
            qso(call: "W3A", band: .m20, mode: .phone, their: "NDE"),
            qso(call: "W3B", band: .m40, mode: .cw, their: "NDE"),
        ]), party: deqp)
        XCTAssertEqual(s.multiplierCount, 2, "New Castle on 20 m and on 40 m")
    }

    /// "Delaware stations use, states, Canadian provinces, and DXCC countries" —
    /// **not counties**, which is why "Delaware stations may contact other
    /// Delaware stations but only count for QSO point credit."
    func testDelawareEntrantsCountNoCounties() {
        XCTAssertEqual(Set(deqp.multipliers.inState.classes), [.state, .province, .dx])
        XCTAssertFalse(deqp.multipliers.inState.homeStateCountsViaCounty)
        let s = ScoreEngine.score(log: inLog([
            qso(call: "W3A", my: "NDE", their: "KDE"),
            qso(call: "W5B", my: "NDE", their: "TX"),
        ]), party: deqp)
        XCTAssertEqual(s.workedValues(.county), [])
        XCTAssertEqual(s.workedValues(.state), ["TX"])
    }

    func testOutOfStateCeilingIsThreePerBand() {
        XCTAssertEqual(Set(deqp.multipliers.outState.classes), [.county])
        var rows: [QSO] = []
        for band in [Band.m20, .m40] {
            for (i, c) in deqp.counties.enumerated() {
                rows.append(qso(call: "W3\(i)", band: band, their: c.abbr))
            }
        }
        XCTAssertEqual(ScoreEngine.score(log: outLog(rows), party: deqp).multiplierCount, 6)
    }

    // MARK: Credit, county lines, schedule

    /// "**Non-Delaware stations work Delaware only.**"
    func testOutOfStateEntrantsWorkDelawareOnly() {
        XCTAssertTrue(deqp.outStateWorksHomeStationsOnly)
        let s = ScoreEngine.score(log: outLog([
            qso(call: "W3A", their: "NDE"),
            qso(call: "K5B", their: "TX"),
        ]), party: deqp)
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertEqual(s.outOfScopeCount, 1)
    }

    /// "**County line QSOs should be logged as two separate QSOs.**"
    func testCountyLinesAreLoggedSeparately() {
        XCTAssertEqual(deqp.maxSimultaneousCounties, 1)
        XCTAssertEqual(
            ExchangeParser.parse("NDE/KDE", party: deqp, role: .inState),
            .failure(.tooManyCounties(2)))
    }

    /// **OPEN QUESTION 1, pinned.** The rules state **no contest times at all** —
    /// only "Date: First full weekend in May". The date is the sponsor's; the
    /// hours come from the New England QSO Party's page, which lists Delaware's
    /// for the weekend the two share.
    func testTheScheduleHoursAreNotTheSponsorsAndThatIsRecorded() throws {
        let w = try XCTUnwrap(deqp.schedule)
        XCTAssertEqual(w.count, 1)
        let f = ISO8601DateFormatter()
        XCTAssertEqual(w[0].start, f.date(from: "2027-05-01T17:00:00Z"))
        XCTAssertEqual(w[0].end, f.date(from: "2027-05-03T00:00:00Z"))

        // The DATE is derivable from the sponsor: the first full weekend in May
        // 2027 is the 1st and 2nd.
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        XCTAssertEqual(utc.component(.weekday, from: w[0].start), 7, "Saturday")
        XCTAssertEqual(utc.component(.day, from: w[0].start), 1)

        XCTAssertTrue(try XCTUnwrap(deqp.notes).contains("OPEN QUESTION 1"))
        XCTAssertTrue(try XCTUnwrap(deqp.notes).contains("NO CONTEST TIMES AT ALL"))
    }

    func testNotesRecordTheStaleRulesChain() throws {
        let notes = try XCTUnwrap(deqp.notes)
        XCTAssertTrue(notes.contains("verified: partial"))
        XCTAssertTrue(notes.contains("NEWEST RULES ARE TITLED 2024"))
        XCTAssertTrue(notes.contains("THE SITE'S OWN LINKS LAND SHORT"))
    }
}
