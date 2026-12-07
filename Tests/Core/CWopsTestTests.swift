import XCTest
@testable import QSOPartyLogger

/// CWops Test (CWT) — built from The CW Operators Club's own rules page, its
/// 2026 schedule table and its 2026 calendar file, read verbatim 2026-12-07.
/// See docs/research/cwt_rules.md.
///
/// **Not a State QSO Party**: a one-hour CW contest held four times every
/// week. The exchange is a name and one more element — a member number for
/// a member, a state, province or DX country prefix for everyone else — and
/// the multiplier is every different callsign worked, counted once.
@MainActor
final class CWopsTestTests: XCTestCase {

    var cwt: PartyDefinition!

    override func setUpWithError() throws {
        cwt = try XCTUnwrap(PartyCatalog.party(id: "cwt"), "bundled CWT should load")
    }

    private func utc(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    var seq = 0
    func qso(call: String = "K1RV", band: Band = .m20, mode: ModeClass = .cw,
             their: String = "2381", mine: String = "1234", nameRcvd: String? = "PI") -> QSO {
        seq += 1
        // Wednesday 2026-12-09 13:00Z + n half-minutes — inside the first session.
        return QSO(
            timestampUTC: utc(2026, 12, 9, 13).addingTimeInterval(Double(seq) * 30),
            call: call, band: band, modeClass: mode,
            rawMode: mode == .phone ? "SSB" : mode == .cw ? "CW" : "RTTY",
            rstSent: "", rstRcvd: "",
            nameSent: "TOM", nameRcvd: nameRcvd,
            myLoc: mine, theirLoc: their
        )
    }

    func log(_ qsos: [QSO], mine: String = "1234") -> ContestLog {
        var log = ContestLog(partyID: "cwt")
        log.myLocation = .outOfState(location: mine)
        log.station.callsign = "KE5CW"
        log.station.name = "Tom"
        log.station.stateProvince = "TX"
        log.exchangeName = "TOM"
        log.qsos = qsos
        return log
    }

    /// A CWT log as Contest Setup leaves it for a member: the number is the
    /// entrant's own token.
    func document(mine: String = "1234", mode: OperatingMode = .searchPounce) -> LogDocument {
        let doc = LogDocument()
        doc.updateStation(
            StationProfile(callsign: "KE5CW"),
            location: .outOfState(location: mine),
            partyID: "cwt",
            exchangeName: "Tom",
            undoManager: nil
        )
        doc.log.operatingMode = mode
        return doc
    }

    func context(cursor: ESM.Cursor = .exchange, esm: Bool = true, connected: Bool = true) -> EntryFlow.Context {
        EntryFlow.Context(
            band: .m20, modeClass: .cw, rawMode: "CW",
            freqKHz: 14_035, radioConnected: connected, cursor: cursor,
            keying: KeyingSettings(esmEnabled: esm)
        )
    }

    private func accepts(_ text: String) -> Bool {
        if case .success = ExchangeParser.parse(text, party: cwt, role: .outOfState) { return true }
        return false
    }

    // MARK: Shape

    func testPartyShape() {
        XCTAssertEqual(cwt.name, "CWops Test (CWT)")
        XCTAssertEqual(cwt.cabrilloContest, "CW-OPS", "the WA7BNM registry's name — the sponsor takes no logs")
        XCTAssertEqual(cwt.homeState, "NA")
        XCTAssertEqual(cwt.allowedModeClasses, [.cw])
        XCTAssertEqual(cwt.maxSimultaneousCounties, 1, "one element per exchange")
        XCTAssertFalse(cwt.exchangeIncludesRST, "'Just send your First Name and CWops member number'")
        XCTAssertFalse(cwt.exchangeIncludesSerial)
        XCTAssertTrue(cwt.exchangeIncludesName)
        XCTAssertTrue(cwt.exchangeIncludesLocation)
        XCTAssertTrue(cwt.locationAcceptsMemberNumber, "a member's number rides the location slot")
        XCTAssertEqual(cwt.dxStyle, .prefix, "'State, Province, or DX Country prefix'")
        XCTAssertEqual(cwt.dxTokenAliases, ["CWA"], "'CW Academy students exchange: CWA'")
        XCTAssertFalse(cwt.hasHomeRegion, "every entrant sends the same shape")
        XCTAssertTrue(cwt.counties.isEmpty)
        XCTAssertTrue(cwt.bonuses.isEmpty)
        XCTAssertNil(cwt.scoreMultipliers, "QRP/LP/HP are classes, not factors")
        XCTAssertNil(cwt.hubSpots)
        XCTAssertNil(cwt.memberExchange, "the number is not a scoring element")
        XCTAssertEqual(cwt.cqLabel, "CWT", "'Call \"CQ CWT\"'")
        XCTAssertFalse(cwt.isPartiallyVerified)

        // One rule for every entrant, member or not: "the number of unique
        // callsigns worked".
        for rule in [cwt.multipliers.inState, cwt.multipliers.outState] {
            XCTAssertEqual(rule.classes, [.callsign])
            XCTAssertEqual(rule.countScope, .once)
        }
    }

    /// "Six bands are used – 10, 15, 20, 40, 80 and 160m."
    func testSixBandsAndNoWARC() {
        XCTAssertEqual(cwt.validBands, [.m160, .m80, .m40, .m20, .m15, .m10])
    }

    func testTheLoweredExchangeIsNameThenTheOneElement() throws {
        let contest = try PartyLowering.lower(cwt)
        XCTAssertEqual(contest.exchange.map(\.id), ["name", "location"])
    }

    // MARK: Schedule — a formula, not dates

    /// "Every Wednesday at 1300 – 1400z and 1900 – 2000z, and every Thursday
    /// at 0300 – 0400z and 0700 – 0800z." 2026-12-09 is a Wednesday.
    func testTheStandingSessionsAsExactInstants() throws {
        XCTAssertNil(cwt.schedule, "no dated schedule — Article 19 as amended")
        XCTAssertEqual(cwt.weeklySessions, [
            WeeklySession(weekday: .wednesday, startUTC: "1300", minutes: 60),
            WeeklySession(weekday: .wednesday, startUTC: "1900", minutes: 60),
            WeeklySession(weekday: .thursday, startUTC: "0300", minutes: 60),
            WeeklySession(weekday: .thursday, startUTC: "0700", minutes: 60),
        ])
        let windows = try XCTUnwrap(cwt.scheduleWindows(around: utc(2026, 12, 9, 12)))
        let thisWeek = windows.filter { $0.start >= utc(2026, 12, 7) && $0.start < utc(2026, 12, 14) }
        XCTAssertEqual(thisWeek.map(\.start),
                       [utc(2026, 12, 9, 13), utc(2026, 12, 9, 19), utc(2026, 12, 10, 3), utc(2026, 12, 10, 7)])
        XCTAssertEqual(thisWeek.map(\.end),
                       [utc(2026, 12, 9, 14), utc(2026, 12, 9, 20), utc(2026, 12, 10, 4), utc(2026, 12, 10, 8)])
    }

    /// "Report results by time segment: CWT-1300, CWT-1900, CWT-0300 or
    /// CWT-0700" — four entries in the history, not one day's.
    func testEachSessionIsItsOwnHistoryRecord() throws {
        func record(at date: Date) throws -> ContestRecord {
            var contest = log([])
            contest.qsos = [QSO(timestampUTC: date, call: "K1RV", band: .m20, modeClass: .cw, rawMode: "CW",
                                rstSent: "", rstRcvd: "", nameSent: "TOM", nameRcvd: "PI",
                                myLoc: "1234", theirLoc: "2381")]
            return try XCTUnwrap(ContestRecord.make(
                from: contest, snapshot: ScoreSnapshot.countsOnly(log: contest), updatedAt: Date(),
                sourceFileName: nil, sessions: cwt.weeklySessions))
        }
        let records = try [utc(2026, 12, 9, 13, 5), utc(2026, 12, 9, 19, 5),
                           utc(2026, 12, 10, 3, 5), utc(2026, 12, 10, 7, 5)].map(record(at:))
        XCTAssertEqual(records.map(\.outing),
                       ["20261209T1300Z", "20261209T1900Z", "20261210T0300Z", "20261210T0700Z"])
        XCTAssertEqual(Set(records.map(\.identity)).count, 4)
        XCTAssertEqual(try record(at: utc(2026, 12, 9, 13, 50)).identity, records[0].identity)
    }

    // MARK: Exchange parsing

    /// "First Name and CWops member number. Non-members will send First
    /// Name, and State, Province, or DX Country prefix." — and "CW Academy
    /// students exchange: CWA".
    func testTheOneElementTakesANumberOrAPlace() {
        for token in ["1", "2381", "40004", "TX", "MA", "DC", "AK", "HI", "ON", "BC", "NL",
                      "DL", "G", "JA", "9A", "CWA", "cwa", "tx"] {
            XCTAssertTrue(accepts(token), "\(token) should be a valid CWT exchange")
        }
    }

    /// The country prefixes the N1MM call history file carries more than
    /// once (CWOPS_4047.txt, 2026-12-04) validate — all but a bare UA.
    func testThePrefixesOnTheAirValidate() {
        for prefix in ["DL", "G", "PA", "OK", "I", "SP", "F", "HA", "LZ", "YU", "9A", "LY", "E7", "SM",
                       "EA", "OE", "OM", "S5", "YO", "HB", "PY", "SV", "UR", "EI", "GI", "LU",
                       "4O", "EU", "VK", "Z3", "ZL"] {
            XCTAssertTrue(accepts(prefix), "\(prefix) should validate")
        }
    }

    /// KNOWN LIMITATION 3, pinned: the ARRL list prints Russia's prefixes
    /// with their call-area digit, so a bare UA or R9 is refused and UA3
    /// or UA9 — or DX — is what to type.
    func testKnownGapABareRussianPrefixIsRefused() {
        XCTAssertFalse(accepts("UA"))
        XCTAssertFalse(accepts("R9"))
        XCTAssertTrue(accepts("UA3"))
        XCTAssertTrue(accepts("UA9"))
    }

    /// The literal DX is taken although the sponsor asks for a prefix:
    /// nothing counts the element, and a log has to take what was sent.
    func testTheLiteralDXIsTaken() {
        XCTAssertTrue(cwt.acceptsDXToken)
        XCTAssertTrue(accepts("DX"))
    }

    func testWhatIsRefused() {
        for bad in ["0", "000", "123456", "ZZZ", "EM32", "TXX", "12A", "2381/TX", "TX/MA"] {
            XCTAssertFalse(accepts(bad), "\(bad) should not validate")
        }
    }

    /// The lowered contest's validator agrees with the entry row's parser.
    func testTheValidatorAgreesWithTheParser() throws {
        let contest = try PartyLowering.lower(cwt)
        let element = try XCTUnwrap(contest.exchange.first { $0.id == ExchangeElementID.location })
        XCTAssertEqual(element.label, "Nr or S/P/C")
        for token in ["2381", "TX", "ON", "DL", "CWA", "DX", "0", "ZZZ", "123456", "2381/TX"] {
            let validated: Bool = { if case .success = ExchangeValidator.validate(token, element: element, contest: contest, side: "all") { true } else { false } }()
            XCTAssertEqual(validated, accepts(token), token)
        }
    }

    /// Contest Setup: a member types their number; a non-member a state, a
    /// province or a prefix; a student CWA.
    func testAnEntrantMaySendANumberAPlaceOrAPrefix() {
        for good in ["1234", "TX", "ON", "DL", "CWA", "DX"] {
            XCTAssertTrue(cwt.acceptsEntrantToken(good), good)
        }
        for bad in ["0", "", "ZZZ", "123456"] {
            XCTAssertFalse(cwt.acceptsEntrantToken(bad), bad)
        }
    }

    // MARK: Scoring

    /// "counting 1 point per QSO (work a station once per band only) and
    /// multiply total points by the number of unique callsigns worked."
    /// A member, a non-member and a DX station are each one of each.
    func testPointsTimesUniqueCallsigns() {
        let s = ScoreEngine.score(log: log([
            qso(call: "K1RV", band: .m20, their: "2381"),
            qso(call: "K1RV", band: .m40, their: "2381"),
            qso(call: "N1DC", band: .m20, their: "MA"),
            qso(call: "DL1ABC", band: .m15, their: "DL"),
            qso(call: "W9XYZ", band: .m15, their: "CWA"),
        ]), party: cwt)
        XCTAssertEqual(s.validQSOs, 5)
        XCTAssertEqual(s.qsoPoints, 5)
        XCTAssertEqual(s.multiplierKeys.count, 4, "K1RV on a second band is a point, not a multiplier")
        XCTAssertEqual(s.total, 20)
    }

    /// The sponsor's own example: "If you had 75 QSOs with 40 different
    /// callsigns, your score is 75 x 40 = 3000 points." Forty stations on
    /// 20 m, thirty-five of them again on 40 m.
    func testTheSponsorsExampleScoresThreeThousand() {
        let calls = (1...40).map { "K\($0 % 10)T\(Character(UnicodeScalar(65 + $0 / 10)!))\(Character(UnicodeScalar(65 + $0 % 26)!))" }
        XCTAssertEqual(Set(calls).count, 40)
        let rows = calls.enumerated().map { qso(call: $1, band: .m20, their: $0 % 2 == 0 ? "\(100 + $0)" : "MA") }
            + calls.prefix(35).enumerated().map { qso(call: $1, band: .m40, their: $0 % 2 == 0 ? "\(100 + $0)" : "MA") }
        let s = ScoreEngine.score(log: log(rows), party: cwt)
        XCTAssertEqual(s.validQSOs, 75)
        XCTAssertEqual(s.multiplierKeys.count, 40)
        XCTAssertEqual(s.total, 3000)
    }

    /// The same score whatever the entrant sends: a member's number and a
    /// non-member's state are both just what was sent.
    func testAMemberAndANonMemberScoreAlike() {
        func total(mine: String) -> Int {
            ScoreEngine.score(log: log([
                qso(call: "K1RV", their: "2381", mine: mine),
                qso(call: "N1DC", their: "MA", mine: mine),
            ], mine: mine), party: cwt).total
        }
        XCTAssertEqual(total(mine: "1234"), 4)
        XCTAssertEqual(total(mine: "TX"), 4)
    }

    /// "work a station once per band only"
    func testDupesArePerBand() {
        let s = ScoreEngine.score(log: log([
            qso(call: "K1RV", band: .m20),
            qso(call: "K1RV", band: .m20),
            qso(call: "K1RV", band: .m40),
        ]), party: cwt)
        XCTAssertEqual(s.validQSOs, 2)
        XCTAssertEqual(s.dupeCount, 1)
        XCTAssertEqual(s.total, 2)
    }

    /// KNOWN LIMITATION 1, pinned: the dupe check reads the received
    /// exchange as part of the contact, so one station logged on one band
    /// with two different exchanges is two points here and one for the
    /// sponsor. The multiplier is unaffected.
    func testKnownGapOneStationLoggedWithTwoExchangesCountsTwice() {
        let s = ScoreEngine.score(log: log([
            qso(call: "K1RV", band: .m20, their: "2381"),
            qso(call: "K1RV", band: .m20, their: "MA"),
        ]), party: cwt)
        XCTAssertEqual(s.validQSOs, 2, "the sponsor counts one")
        XCTAssertEqual(s.dupeCount, 0)
        XCTAssertEqual(s.multiplierKeys.count, 1, "a callsign counts once")
        XCTAssertEqual(s.total, 2)
    }

    func testOnlyCWCounts() {
        let s = ScoreEngine.score(log: log([
            qso(call: "K1RV"),
            qso(call: "N1DC", mode: .phone),
        ]), party: cwt)
        XCTAssertEqual(s.qsoPoints, 1)
        XCTAssertEqual(s.multiplierKeys.count, 1)
    }

    // MARK: Messages and entry

    /// "Call “CQ CWT”" — and the exchange is the name, then the number or
    /// the place.
    func testTheDefaultMessagesAreTheSponsorsExchange() {
        let messages = MessageSets.defaults(for: cwt)
        XCTAssertEqual(messages.run[0], "CQ CWT {MYCALL}")
        XCTAssertEqual(messages.run[1], "{CALL} {NAME} {EXCH}")
        XCTAssertEqual(messages.searchPounce[1], "{NAME} {EXCH}")
        XCTAssertNil(messages.exchangeMismatch(with: cwt))
    }

    /// One field for the second element, labelled as N1MM's CWOPS window
    /// labels it.
    func testTheRowHasOneFieldForTheNumberOrThePlace() {
        let layout = EntryLayout(party: cwt, contest: nil, isActivation: false)
        XCTAssertTrue(layout.showsLocation)
        XCTAssertEqual(layout.locationLabel, "Nr or S/P/C")
        XCTAssertTrue(layout.showsName)
        XCTAssertFalse(layout.showsRST)
        XCTAssertFalse(layout.showsSerial)
    }

    /// A member's number and a name are a complete exchange; so are a state
    /// and a name.
    func testAContactLogsWithANumberOrAPlace() {
        let doc = document()
        let flow = EntryFlow(document: doc)
        let plain = context(esm: false, connected: false)

        flow.entry.call = "K1RV"
        flow.entry.exchangeTyped = "2381"
        XCTAssertEqual(flow.logContact(plain, undoManager: nil), .nothing, "no received name, no contact")
        XCTAssertTrue(doc.log.qsos.isEmpty)

        flow.entry.nameRcvd = "Pi"
        guard case .logged(let member, _) = flow.logContact(plain, undoManager: nil) else {
            return XCTFail("a number and a name are a complete exchange")
        }
        XCTAssertEqual(member.count, 1)
        XCTAssertEqual(member[0].theirLoc, "2381")
        XCTAssertEqual(member[0].myLoc, "1234")
        XCTAssertEqual(member[0].nameSent, "TOM")
        XCTAssertEqual(member[0].nameRcvd, "PI")
        XCTAssertNil(member[0].serialRcvd)

        flow.entry.call = "N1DC"
        flow.entry.exchangeTyped = "ma"
        flow.entry.nameRcvd = "Rick"
        guard case .logged(let nonMember, _) = flow.logContact(plain, undoManager: nil) else {
            return XCTFail("a state and a name are a complete exchange")
        }
        XCTAssertEqual(nonMember[0].theirLoc, "MA")
        XCTAssertEqual(doc.log.qsos.count, 2)
    }

    /// Search & Pounce with ESM: Return logs a copied exchange and keys the
    /// name and the entrant's own number.
    func testReturnLogsAndKeysNameAndNumber() {
        let doc = document(mode: .searchPounce)
        let flow = EntryFlow(document: doc)

        flow.entry.call = "K1RV"
        XCTAssertEqual(flow.returnPressed(context(cursor: .call), undoManager: nil),
                       .send(index: 0, transmission: .cw("KE5CW")))

        flow.entry.exchangeTyped = "2381"
        flow.entry.nameRcvd = "PI"
        guard case .logged(let rows, .cw(let keyed)) = flow.returnPressed(context(cursor: .exchange), undoManager: nil) else {
            return XCTFail("a copied exchange logs")
        }
        XCTAssertEqual(rows[0].theirLoc, "2381")
        XCTAssertEqual(keyed, "TOM 1234", "the name, then the member's own number")
    }

    /// Something that is neither a number nor a place asks for a repeat.
    func testAnUnreadableExchangeAsksAgain() {
        let flow = EntryFlow(document: document(mode: .searchPounce))
        flow.entry.call = "K1RV"
        flow.entry.exchangeTyped = "ZZZ"
        flow.entry.nameRcvd = "PI"
        XCTAssertEqual(flow.returnPressed(context(cursor: .exchange), undoManager: nil),
                       .send(index: ESM.againIndex, transmission: .cw("AGN?")))
    }

    // MARK: Export

    /// The export is for the operator's own records — scores go to 3830 —
    /// and carries the registry's name and the exchange as sent. A member's
    /// own exchange is a number, which is not a place, so LOCATION is the
    /// station profile's state.
    func testCabrilloCarriesTheNumberAndNeverCallsItALocation() throws {
        let member = log([qso(call: "K1RV", their: "2381")])
        let export = CabrilloExporter.export(log: member, party: cwt,
                                             score: ScoreEngine.score(log: member, party: cwt))
        XCTAssertTrue(export.contains("CONTEST: CW-OPS"), export)
        XCTAssertTrue(export.contains("LOCATION: TX\n"), export)
        let line = try XCTUnwrap(export.split(separator: "\n").first { $0.hasPrefix("QSO:") })
        XCTAssertEqual(Array(line.split(separator: " ").map(String.init).suffix(6)),
                       ["KE5CW", "TOM", "1234", "K1RV", "PI", "2381"])

        // A non-member's own state is a location and is written as one.
        let nonMember = log([qso(call: "K1RV", their: "2381", mine: "OK")], mine: "OK")
        let other = CabrilloExporter.export(log: nonMember, party: cwt,
                                            score: ScoreEngine.score(log: nonMember, party: cwt))
        XCTAssertTrue(other.contains("LOCATION: OK\n"), other)
    }

    // MARK: Sources and caveats

    /// The N1MM call history file, verified by gen_callhistory.py
    /// (CWOPS_4047.txt declares `# CWOPS`).
    func testCallHistoryIsTheN1MMFile() {
        XCTAssertEqual(cwt.callHistory?.kind, .n1mm)
        XCTAssertEqual(cwt.callHistory?.filePrefix, "CWOPS")
        XCTAssertEqual(cwt.callHistory?.token, "CWOPS")
    }

    /// The file's own shape, first rows verbatim: the one exchange column is
    /// a number for a member and a prefix for a non-member, and either is
    /// offered with the name.
    func testTheCallHistoryFilePrefillsTheNumberOrThePlace() throws {
        let file = CallHistoryFile.parse("""
        # CWOPS
        !!Order!!,Call,Name,Exch1,UserText
        # LastEdit 2026-12-04
        # Temporary CHF for CWOPS
        2E0JGV,DAVID,G,
        2E0OBO,BOB,2381,
        3D2AG,TONY,2554,
        """)
        let member = try XCTUnwrap(CallHistoryFile.candidate(for: "2E0OBO", in: file, party: cwt, role: .outOfState))
        XCTAssertEqual(member.exchange, "2381")
        XCTAssertEqual(member.name, "BOB")
        let nonMember = try XCTUnwrap(CallHistoryFile.candidate(for: "2E0JGV", in: file, party: cwt, role: .outOfState))
        XCTAssertEqual(nonMember.exchange, "G")
        XCTAssertEqual(nonMember.name, "DAVID")
    }

    func testCaveatsAreTheThreeMarkedItems() {
        XCTAssertEqual(cwt.caveats.map(\.kind), [.scoreAffecting, .cosmetic, .cosmetic])
        for caveat in cwt.caveats {
            let detail = caveat.detail ?? ""
            XCTAssertFalse(detail.isEmpty)
            XCTAssertTrue(cwt.notes?.contains(detail) ?? false, "detail is copied from the notes, never retyped")
        }
    }
}
