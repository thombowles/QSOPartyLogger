import XCTest
@testable import QSOPartyLogger

/// ARRL International DX Contest, Phone — the Phone-only weekend of the
/// contest `ARRLDXCWTests` covers, under the same rules document ("ARRL
/// International DX Contest Rules", "Version 2.0",
/// contests.arrl.org/ContestRules/DX-Rules.pdf, re-fetched byte-identical
/// 2026-12-07): "One contest period is CW-only and one is Phone-only." The
/// 2027 dates are the sponsor's own page (contests.arrl.org/dxph/) and
/// calendar, read verbatim 2026-12-07. See docs/research/arrldx_rules.md.
///
/// The rule tests are the shared ones (`ARRLDXHarness`, beside the CW
/// tests), run here against **this** bundled file; what is the Phone
/// weekend's own — its mode, its dates, its Cabrillo names, the designated
/// specification's own example line — is asserted here.
final class ARRLDXSSBTests: XCTestCase {

    var h: ARRLDXHarness!

    override func setUpWithError() throws {
        h = try ARRLDXHarness(id: "arrldxssb")
    }

    // MARK: Identity and schedule

    func testBundledAndShaped() throws {
        XCTAssertEqual(h.contest.id, "arrldxssb")
        XCTAssertEqual(h.contest.name, "ARRL International DX Contest, Phone")
        // "One contest period is CW-only and one is Phone-only."
        XCTAssertEqual(h.contest.modeClasses, [.phone])
        XCTAssertNil(h.contest.allowedRawModes)
        try h.assertShape()
    }

    /// "Phone: First full weekend in March"; "Contest Period: Begins 0000
    /// UTC Saturday and runs through 2359 UTC Sunday." The sponsor prints
    /// "2027: 0000Z, Mar 6 - 2359Z, Mar 7" — the weekend the formula gives
    /// (Article 19). The last minute of Sunday is inside the window, so it
    /// ends at 2400.
    func testTheWindowAsExactUTCInstants() throws {
        let start = ARRLDXHarness.utc(2027, 3, 6), end = ARRLDXHarness.utc(2027, 3, 8)
        XCTAssertEqual(h.contest.schedule, [PartyDefinition.ScheduleWindow(start: start, end: end)])
        XCTAssertEqual(start.timeIntervalSince1970, 1_804_291_200)
        XCTAssertEqual(end.timeIntervalSince(start), 48 * 3600)
        XCTAssertEqual(ARRLDXHarness.fullWeekends(year: 2027, month: 3).first, start,
                       "the first full weekend in March 2027")
        XCTAssertLessThan(ARRLDXHarness.utc(2027, 3, 7, 23, 59), end, "2359 UTC Sunday is a contest minute")
    }

    /// The twin differs from the CW file in its mode, its name, its dates
    /// and its Cabrillo names — and in nothing that scores a contact.
    func testTheTwinDiffersOnlyInModeNameDatesAndCabrilloNames() throws {
        let cw = try ARRLDXHarness(id: "arrldxcw").contest, phone = h.contest
        XCTAssertEqual(phone.schemaVersion, cw.schemaVersion)
        XCTAssertEqual(phone.family, cw.family)
        XCTAssertEqual(phone.sponsor, cw.sponsor)
        XCTAssertEqual(phone.bands, cw.bands)
        XCTAssertEqual(phone.tokenSets, cw.tokenSets)
        XCTAssertEqual(phone.sides, cw.sides)
        XCTAssertEqual(phone.exchange, cw.exchange)
        XCTAssertEqual(phone.multipliers, cw.multipliers)
        XCTAssertEqual(phone.points, cw.points)
        XCTAssertEqual(phone.dupe, cw.dupe)
        XCTAssertEqual(phone.pairing, cw.pairing)
        XCTAssertEqual(phone.categories, cw.categories)
        XCTAssertEqual(phone.cabrillo.location, cw.cabrillo.location)
        XCTAssertEqual(phone.cabrillo.transmitterColumn, cw.cabrillo.transmitterColumn)
        XCTAssertEqual(phone.caveats, cw.caveats, "the same gaps on both weekends")

        XCTAssertNotEqual(phone.id, cw.id)
        XCTAssertNotEqual(phone.name, cw.name)
        XCTAssertNotEqual(phone.modeClasses, cw.modeClasses)
        XCTAssertNotEqual(phone.schedule, cw.schedule)
        XCTAssertNotEqual(phone.cabrillo.contest, cw.cabrillo.contest)
        XCTAssertNotEqual(phone.cabrillo.categoryMode, cw.cabrillo.categoryMode)
        // Two weeks apart: the third full weekend in February and the first in March.
        let gap = try XCTUnwrap(phone.schedule?.first?.start).timeIntervalSince(try XCTUnwrap(cw.schedule?.first?.start))
        XCTAssertEqual(gap, 14 * 86_400)
    }

    // MARK: Exchange

    func testAWVEEntrantReceivesAPower() throws { try h.assertAWVEEntrantReceivesAPower() }
    func testADXEntrantReceivesAStateOrProvince() throws { try h.assertADXEntrantReceivesAStateOrProvince() }
    func testTheRosterIsSixtyThree() throws { try h.assertTheRosterIsSixtyThree() }

    // MARK: Scoring

    func testAWVEEntrantCountsEntitiesPerBand() { h.assertAWVEEntrantCountsEntitiesPerBand() }
    func testNewMultiplierForAWVEEntrant() { h.assertNewMultiplierForAWVEEntrant() }
    func testTheCallsignNamesTheSide() { h.assertTheCallsignNamesTheSide() }
    func testAWAEOnlyRecordCountsAsItsDXCCEntity() { h.assertAWAEOnlyRecordCountsAsItsDXCCEntity() }
    func testTheCallsignsTheARRLRangesCannotPlace() { h.assertTheCallsignsTheARRLRangesCannotPlace() }
    func testSetupOffersTheSideAndTheMessages() { h.assertSetupOffersTheSideAndTheMessages() }
    func testAMobileOutsideWVEIsContactCreditOnly() { h.assertAMobileOutsideWVEIsContactCreditOnly() }
    func testADXEntrantCountsStatesAndProvincesPerBand() { h.assertADXEntrantCountsStatesAndProvincesPerBand() }
    func testTheWholeRosterOnTwoBands() { h.assertTheWholeRosterOnTwoBands() }
    func testNewMultiplierForADXEntrant() { h.assertNewMultiplierForADXEntrant() }
    func testContactsInsideOneSideAreOutOfScope() { h.assertContactsInsideOneSideAreOutOfScope() }
    func testALogThatNamesNoSideIsADXEntrants() { h.assertALogThatNamesNoSideIsADXEntrants() }
    func testARowWithoutItsExchangeEarnsNothing() { h.assertARowWithoutItsExchangeEarnsNothing() }
    func testDupesAreOncePerBand() { h.assertDupesAreOncePerBand() }

    /// A CW row on the Phone weekend.
    func testACWRowIsInvalidNotZeroPoint() {
        XCTAssertEqual(h.otherMode, .cw)
        h.assertTheOtherModeIsInvalid()
    }

    /// The rules' own phone contact, scored from both ends: "CQ test from
    /// W9JJ" / "RU1A" / "RU1A 59 Connecticut" / "59 KW". The state is spoken
    /// and logged by the list's abbreviation.
    func testTheSponsorsSampleContactFromBothEnds() {
        let w9jj = h.score(h.wveLog([h.gotPower("RU1A", .m20, "KW")], call: "W9JJ"))
        XCTAssertEqual(w9jj.qsoPoints, 3)
        XCTAssertEqual(h.keys(w9jj, "country"), ["UA|20m"], "European Russia, by its primary prefix")
        XCTAssertEqual(w9jj.total, 3)
        let ru1a = h.score(h.dxLog([h.gotPlace("W9JJ", .m20, "CT")], call: "RU1A"))
        XCTAssertEqual(ru1a.qsoPoints, 3)
        XCTAssertEqual(h.keys(ru1a, "state"), ["CT|20m"])
        XCTAssertEqual(ru1a.total, 3)
    }

    /// Phone is a mode class: a sideband, AM or FM row is a phone contact.
    func testEveryPhoneEmissionCounts() {
        let rows = ["USB", "LSB", "AM", "FM"].enumerated().map { index, raw -> QSO in
            var row = h.gotPower("DL\(index + 1)AA", .m10)
            row.rawMode = raw
            return row
        }
        let s = h.score(h.wveLog(rows))
        XCTAssertEqual(s.validQSOs, 4)
        XCTAssertEqual(s.invalidModeCount, 0)
    }

    // MARK: Known limitations and open questions

    func testKnownGapASingleBandEntryScoresEveryBand() { h.assertKnownGapASingleBandEntryScoresEveryBand() }
    func testKnownGapTheTransmitterColumnIsAlwaysZero() { h.assertKnownGapTheTransmitterColumnIsAlwaysZero() }
    func testOpenQuestionAWVEPrefixedMobileIsAWVEStation() { h.assertOpenQuestionAWVEPrefixedMobileIsAWVEStation() }

    // MARK: Cabrillo

    /// CONTEST is `ARRL-DX-SSB`, from the CONTEST list of the specification
    /// the rules designate: "The official ARRL format for electronic logs is
    /// the Cabrillo format (wwrof.org/cabrillo)."
    func testCabrilloHeader() {
        h.assertCabrilloHeader(contestName: "ARRL-DX-SSB", categoryMode: "SSB")
    }

    /// The designated specification's own example line is this contest's:
    ///
    ///     QSO:  3799 PH 1999-03-06 0711 HC8N           59 700    W1AW           59 CT     0
    ///
    /// HC8N — a DX station — sends 59 and 700 W; W1AW sends 59 and CT.
    /// Compared field by field: "All of the major contest sponsors will also
    /// accept the fields in any column as long as there is a space between
    /// each item."
    func testAQSOLinePerSideAgainstTheTemplate() {
        let template = "QSO:  3799 PH 1999-03-06 0711 HC8N           59 700    W1AW           59 CT     0"
        let time = ARRLDXHarness.utc(1999, 3, 6, 7, 11)
        XCTAssertEqual(h.qsoFields(entrant: "HC8N", side: "dx", worked: "W1AW", band: .m80, freq: 3_799, at: time,
                                   sent: ["rst": "59", "power": "700"], rcvd: ["rst": "59", "location": "CT"]),
                       ARRLDXHarness.fields(template))
        // The same contact in W1AW's log: the two halves change places.
        XCTAssertEqual(h.qsoFields(entrant: "W1AW", side: "wve", worked: "HC8N", band: .m80, freq: 3_799, at: time,
                                   sent: ["rst": "59", "location": "CT"], rcvd: ["rst": "59", "power": "700"]),
                       ["QSO:", "3799", "PH", "1999-03-06", "0711", "W1AW", "59", "CT", "HC8N", "59", "700", "0"])
    }

    // MARK: Notes and caveats

    func testNotesAndCaveats() throws {
        try h.assertNotesAndCaveats(page: "https://contests.arrl.org/dxph/")
        let notes = try XCTUnwrap(h.contest.notes)
        XCTAssertTrue(notes.contains("'Phone: First full weekend in March'"))
        XCTAssertTrue(notes.contains("'2027: 0000Z, Mar 6 - 2359Z, Mar 7'"))
        XCTAssertTrue(notes.contains("'Logs due: 2359Z Mar 14'"))
    }

    // MARK: What a station sends, offered

    func testTheCallHistoryFileIsTheCommunitysPhoneFile() throws {
        let source = try XCTUnwrap(h.contest.sources.callHistory)
        XCTAssertEqual(source.filePrefix, "ARRLDXSSB_USDX")
        XCTAssertEqual(source.token, "ARRLDXSSB")
        XCTAssertEqual(source.kind, .n1mm)
        XCTAssertTrue(source.claims(fileNamed: "ARRLDXSSB_USDX-2026-009.txt"))
        XCTAssertFalse(source.claims(fileNamed: "ARRLDXCW_USDX-2026-001.txt"), "the CW weekend has its own file")
        // The same columns as the CW weekend's file, and nothing else differs.
        let cw = try XCTUnwrap(try ARRLDXHarness(id: "arrldxcw").contest.sources.callHistory)
        XCTAssertEqual(source.fields, cw.fields)
        XCTAssertEqual(source.fields, ["location": ["State"], "power": ["Power"]])
    }

    /// Rows in the shape of `ARRLDXSSB_USDX-2026-009.txt` (listed 2026-03-07;
    /// `docs/research/n1mm_contest_callhistory_verify.json`).
    func testAPowerIsOfferedToAWVEEntrantAndAStateToADXEntrant() throws {
        let file = CallHistoryFile.parse("""
        !!Order!!,Call,Name,State,Power,UserText,
        # ARRLDXCW
        # ARRLDXSSB
        EA8RM,,,K,
        PY2XX,,,5W,
        !!Order!!,Call,Name,State,
        W1AW,,CT
        VE7XX,,BC
        """)
        XCTAssertTrue(try XCTUnwrap(h.contest.sources.callHistory).isDeclared(inCommentTokens: file.tokens))
        func offers(_ call: String, as side: String, log: [QSO] = []) -> [String: ContestPrefill.Offer] {
            ContestPrefill.offers(call: call, form: ContestEntryForm(contest: h.contest, sideID: side),
                                  log: log, index: .empty, callHistory: file)
        }
        XCTAssertEqual(offers("EA8RM", as: "wve"), ["power": .init(value: "K", source: .callHistory)])
        XCTAssertEqual(offers("PY2XX", as: "wve"), ["power": .init(value: "5W", source: .callHistory)])
        XCTAssertEqual(offers("W1AW", as: "dx"), ["location": .init(value: "CT", source: .callHistory)])
        XCTAssertEqual(offers("VE7XX", as: "dx"), ["location": .init(value: "BC", source: .callHistory)])
        XCTAssertEqual(offers("W1AW", as: "wve"), [:])

        let worked = [QSO(call: "EA8RM", band: .m20, modeClass: h.mode, rawMode: "SSB",
                          sent: ["rst": "59", "location": "TX"], rcvd: ["rst": "59", "power": "100"])]
        XCTAssertEqual(offers("EA8RM", as: "wve", log: worked), ["power": .init(value: "100", source: .thisLog)])
    }
}
