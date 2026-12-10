import XCTest
@testable import QSOPartyLogger

/// Weekly RTTY Test (WRT) — built from the organizers' own page,
/// radiosport.world/wrt.html, read verbatim 2026-12-10, with their N1MM
/// module and WA7BNM's calendar as cross-checks. See docs/research/wrt_rules.md.
///
/// **Not a State QSO Party**: a half-hour RTTY contest held every Thursday
/// evening (Friday 0145Z), "similar to the highly successful Wednesday CWT".
/// The exchange is a name and a state, province or DX prefix, and the
/// multiplier is every different callsign worked, counted once. The first
/// bundled party that runs one digital mode and nothing else.
@MainActor
final class WeeklyRTTYTestTests: XCTestCase {

    var wrt: PartyDefinition!

    override func setUpWithError() throws {
        wrt = try XCTUnwrap(PartyCatalog.party(id: "wrt"), "bundled WRT should load")
    }

    private func utc(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    var seq = 0
    func qso(call: String = "W1AW", band: Band = .m20, rawMode: String = "RTTY",
             their: String = "CT", mine: String = "TX", nameRcvd: String? = "HIRAM") -> QSO {
        seq += 1
        // Friday 2026-12-11 01:45Z + n × 10 s — inside the session.
        return QSO(
            timestampUTC: utc(2026, 12, 11, 1, 45).addingTimeInterval(Double(seq) * 10),
            call: call, band: band, modeClass: ModeClass.classify(rawMode: rawMode),
            rawMode: rawMode,
            rstSent: "", rstRcvd: "",
            nameSent: "TOM", nameRcvd: nameRcvd,
            myLoc: mine, theirLoc: their
        )
    }

    func log(_ qsos: [QSO], mine: String = "TX") -> ContestLog {
        var log = ContestLog(partyID: "wrt")
        log.myLocation = .outOfState(location: mine)
        log.station.callsign = "KE5CW"
        log.station.name = "Tom"
        log.station.stateProvince = "TX"
        log.exchangeName = "TOM"
        log.qsos = qsos
        return log
    }

    func document(mine: String = "TX") -> LogDocument {
        let doc = LogDocument()
        doc.updateStation(
            StationProfile(callsign: "KE5CW"),
            location: .outOfState(location: mine),
            partyID: "wrt",
            exchangeName: "Tom",
            undoManager: nil
        )
        doc.log.operatingMode = .searchPounce
        return doc
    }

    func context() -> EntryFlow.Context {
        EntryFlow.Context(
            band: .m20, modeClass: .digital, rawMode: "RTTY",
            freqKHz: 14_085, radioConnected: false, cursor: .exchange,
            keying: KeyingSettings(esmEnabled: false)
        )
    }

    private func accepts(_ text: String) -> Bool {
        if case .success = ExchangeParser.parse(text, party: wrt, role: .outOfState) { return true }
        return false
    }

    // MARK: Shape

    func testPartyShape() {
        XCTAssertEqual(wrt.name, "Weekly RTTY Test (WRT)")
        XCTAssertEqual(wrt.cabrilloContest, "WRT", "the WA7BNM registry's name — the sponsor takes no logs")
        XCTAssertEqual(wrt.homeState, "NA")
        XCTAssertEqual(wrt.maxSimultaneousCounties, 1, "one element per exchange")
        XCTAssertFalse(wrt.exchangeIncludesRST, "'W/VE - Name and State'")
        XCTAssertFalse(wrt.exchangeIncludesSerial)
        XCTAssertTrue(wrt.exchangeIncludesName)
        XCTAssertTrue(wrt.exchangeIncludesLocation)
        XCTAssertFalse(wrt.locationAcceptsMemberNumber, "no member numbers in this exchange")
        XCTAssertEqual(wrt.dxStyle, .prefix, "'DX - Name and Country Prefix'")
        XCTAssertTrue(wrt.dxTokenAliases.isEmpty)
        XCTAssertFalse(wrt.hasHomeRegion, "'Everyone Works Everyone'")
        XCTAssertTrue(wrt.counties.isEmpty)
        XCTAssertTrue(wrt.bonuses.isEmpty)
        XCTAssertNil(wrt.scoreMultipliers, "Low and QRP are classes, not factors")
        XCTAssertNil(wrt.hubSpots)
        XCTAssertNil(wrt.memberExchange)
        XCTAssertNil(wrt.cqLabel, "the sponsor names no CQ")
        XCTAssertTrue(wrt.isPartiallyVerified, "the dupe rule and the VE reading are not the sponsor's sentences")
        XCTAssertEqual(wrt.dupeScope, .bandMode)

        // One rule for every entrant: "Each unique call (once per session)
        // is a multiplier".
        for rule in [wrt.multipliers.inState, wrt.multipliers.outState] {
            XCTAssertEqual(rule.classes, [.callsign])
            XCTAssertEqual(rule.countScope, .once)
        }
    }

    /// "10, 15, 20, 40, and 80 Meter bands" — no 160, no WARC.
    func testFiveBands() {
        XCTAssertEqual(wrt.validBands, [.m80, .m40, .m20, .m15, .m10])
    }

    /// "we will hold a half-hour RTTY Contest": the digital class, and RTTY
    /// alone within it — every picker offers RTTY and nothing else.
    func testRTTYIsTheOnlyModeOffered() {
        XCTAssertEqual(wrt.allowedModeClasses, [.digital])
        XCTAssertEqual(Set(wrt.excludedRawModes), ["FT8", "FT4", "PSK31"])
        XCTAssertEqual(ModeCatalog.offered(for: wrt), ["RTTY"])
    }

    func testTheLoweredExchangeIsNameThenTheOneElement() throws {
        let contest = try PartyLowering.lower(wrt)
        XCTAssertEqual(contest.exchange.map(\.id), ["name", "location"])
    }

    // MARK: Schedule — a formula, not dates

    /// "Held every Thursday night, 0145-0215Z (Friday UTC)". 2026-12-10 is a
    /// Thursday; its session starts 0145Z on Friday the 11th. (The windows
    /// "around" a moment reach a week either side of it.)
    func testTheStandingSessionAsExactInstants() throws {
        XCTAssertNil(wrt.schedule, "no dated schedule — Article 19 as amended")
        XCTAssertEqual(wrt.weeklySessions, [WeeklySession(weekday: .friday, startUTC: "0145", minutes: 30)])
        let windows = try XCTUnwrap(wrt.scheduleWindows(around: utc(2026, 12, 14)))
        let next = windows.filter { $0.start >= utc(2026, 12, 10) && $0.start < utc(2026, 12, 19) }
        XCTAssertEqual(next.map(\.start), [utc(2026, 12, 11, 1, 45), utc(2026, 12, 18, 1, 45)])
        XCTAssertEqual(next.map(\.end), [utc(2026, 12, 11, 2, 15), utc(2026, 12, 18, 2, 15)])
    }

    /// "once per session" — each week is its own entry in the history.
    func testEachSessionIsItsOwnHistoryRecord() throws {
        func record(at date: Date) throws -> ContestRecord {
            var contest = log([])
            contest.qsos = [QSO(timestampUTC: date, call: "W1AW", band: .m20, modeClass: .digital, rawMode: "RTTY",
                                rstSent: "", rstRcvd: "", nameSent: "TOM", nameRcvd: "HIRAM",
                                myLoc: "TX", theirLoc: "CT")]
            return try XCTUnwrap(ContestRecord.make(
                from: contest, snapshot: ScoreSnapshot.countsOnly(log: contest), updatedAt: Date(),
                sourceFileName: nil, sessions: wrt.weeklySessions))
        }
        let thisWeek = try record(at: utc(2026, 12, 11, 1, 50))
        let nextWeek = try record(at: utc(2026, 12, 18, 1, 50))
        XCTAssertEqual(thisWeek.outing, "20261211T0145Z")
        XCTAssertEqual(nextWeek.outing, "20261218T0145Z")
        XCTAssertNotEqual(thisWeek.identity, nextWeek.identity)
        XCTAssertEqual(try record(at: utc(2026, 12, 11, 2, 10)).identity, thisWeek.identity)
    }

    // MARK: Exchange parsing

    /// "W/VE - Name and State", "DX - Name and Country Prefix" — and a VE
    /// station's "State" read as its province (OPEN QUESTION 2).
    func testTheOneElementTakesAStateAProvinceOrAPrefix() {
        for token in ["TX", "CT", "MN", "DC", "AK", "HI", "ON", "NS", "BC", "QC", "NL",
                      "DL", "G", "JA", "tx", "on"] {
            XCTAssertTrue(accepts(token), "\(token) should be a valid WRT exchange")
        }
    }

    /// Seven of the nine DX prefixes the N1MM call history file carries
    /// (WRT-075.txt, 2026-10-29) validate as sent.
    func testThePrefixesOnTheAirValidate() {
        for prefix in ["KP4", "YV", "VP9", "CM", "HH", "KP2", "VP5"] {
            XCTAssertTrue(accepts(prefix), "\(prefix) should validate")
        }
    }

    /// KNOWN LIMITATION 5, pinned: a prefix must be in the ARRL list's own
    /// form. Russia's are printed with their call-area digit, so a bare UA
    /// or R9 is refused; Brazil's and Venezuela's without one, so PY2 and
    /// YV5 — the other two in the call history file — are refused, and PY
    /// and YV are what to type. So is DX.
    func testKnownGapAPrefixOutsideTheListsOwnFormIsRefused() {
        for refused in ["UA", "R9", "PY2", "YV5"] {
            XCTAssertFalse(accepts(refused), refused)
        }
        for typed in ["UA3", "UA9", "PY", "YV", "DX"] {
            XCTAssertTrue(accepts(typed), typed)
        }
    }

    /// The literal DX is taken although the sponsor asks for a prefix — 14
    /// calls in the call history file send it.
    func testTheLiteralDXIsTaken() {
        XCTAssertTrue(wrt.acceptsDXToken)
        XCTAssertTrue(accepts("DX"))
    }

    /// No member numbers here — that is the CWT's exchange, not this one.
    func testWhatIsRefused() {
        for bad in ["1", "2381", "ZZZ", "EM32", "TXX", "12A", "TX/OK", "CWA"] {
            XCTAssertFalse(accepts(bad), "\(bad) should not validate")
        }
    }

    /// The lowered contest's validator agrees with the entry row's parser.
    func testTheValidatorAgreesWithTheParser() throws {
        let contest = try PartyLowering.lower(wrt)
        let element = try XCTUnwrap(contest.exchange.first { $0.id == ExchangeElementID.location })
        for token in ["TX", "ON", "DL", "KP4", "DX", "2381", "ZZZ", "TX/OK"] {
            let validated: Bool = { if case .success = ExchangeValidator.validate(token, element: element, contest: contest, side: "all") { true } else { false } }()
            XCTAssertEqual(validated, accepts(token), token)
        }
    }

    /// Contest Setup: an entrant types a state or a province — or DX.
    func testAnEntrantMaySendAStateAProvinceOrDX() {
        for good in ["TX", "ON", "DX"] {
            XCTAssertTrue(wrt.acceptsEntrantToken(good), good)
        }
        for bad in ["", "1234", "ZZZ"] {
            XCTAssertFalse(wrt.acceptsEntrantToken(bad), bad)
        }
    }

    /// KNOWN LIMITATION 5, pinned: Setup takes a DX entrant's own country
    /// prefix only in a party whose slot also takes a member number (CWT),
    /// so here a DX entrant types DX.
    func testKnownGapADXEntrantsOwnPrefixIsRefusedInSetup() {
        XCTAssertFalse(wrt.acceptsEntrantToken("DL"))
    }

    // MARK: Scoring

    /// "1 Point per QSO" times "Each unique call (once per session)".
    func testPointsTimesUniqueCallsigns() {
        let s = ScoreEngine.score(log: log([
            qso(call: "W1AW", band: .m20, their: "CT"),
            qso(call: "W1AW", band: .m40, their: "CT"),
            qso(call: "VE3AAQ", band: .m20, their: "ON"),
            qso(call: "KP4AA", band: .m15, their: "KP4"),
            qso(call: "AA0AC", band: .m80, their: "MN"),
        ]), party: wrt)
        XCTAssertEqual(s.validQSOs, 5)
        XCTAssertEqual(s.qsoPoints, 5)
        XCTAssertEqual(s.multiplierKeys.count, 4, "W1AW on a second band is a point, not a multiplier")
        XCTAssertEqual(s.total, 20)
    }

    /// OPEN QUESTION 1, pinned: once per band — the CWT's rule, the NAQP's
    /// for one mode, and the sponsor's own module's DupeType 2.
    func testDupesArePerBand() {
        let s = ScoreEngine.score(log: log([
            qso(call: "W1AW", band: .m20),
            qso(call: "W1AW", band: .m20),
            qso(call: "W1AW", band: .m40),
        ]), party: wrt)
        XCTAssertEqual(s.validQSOs, 2)
        XCTAssertEqual(s.dupeCount, 1)
        XCTAssertEqual(s.total, 2)
    }

    /// KNOWN LIMITATION 3, pinned: the dupe check reads the received
    /// exchange as part of the contact, so one station logged on one band
    /// with two different exchanges is two points. The multiplier is not.
    func testKnownGapOneStationLoggedWithTwoExchangesCountsTwice() {
        let s = ScoreEngine.score(log: log([
            qso(call: "W1AW", band: .m20, their: "CT"),
            qso(call: "W1AW", band: .m20, their: "MA"),
        ]), party: wrt)
        XCTAssertEqual(s.validQSOs, 2, "once per band would count one")
        XCTAssertEqual(s.multiplierKeys.count, 1, "a callsign counts once")
        XCTAssertEqual(s.total, 2)
    }

    /// RTTY only: an FT8 contact and a CW contact are invalid, not
    /// zero-point — no point, no multiplier, counted as invalid.
    func testOnlyRTTYCounts() {
        let s = ScoreEngine.score(log: log([
            qso(call: "W1AW"),
            qso(call: "K1RV", rawMode: "FT8"),
            qso(call: "N1DC", rawMode: "CW"),
        ]), party: wrt)
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertEqual(s.qsoPoints, 1)
        XCTAssertEqual(s.multiplierKeys.count, 1)
        XCTAssertEqual(s.invalidModeCount, 2)
        XCTAssertEqual(s.total, 1)
    }

    // MARK: Messages and entry

    /// The sponsor names no CQ, so the default stands; the exchange is the
    /// name, then the place.
    func testTheDefaultMessagesAreNameThenPlace() {
        let messages = MessageSets.defaults(for: wrt)
        XCTAssertEqual(messages.run[0], "CQ TEST {MYCALL}")
        XCTAssertEqual(messages.run[1], "{CALL} {NAME} {EXCH}")
        XCTAssertEqual(messages.searchPounce[1], "{NAME} {EXCH}")
        XCTAssertNil(messages.exchangeMismatch(with: wrt))
    }

    /// What the built-in RTTY modem sends by default: the app's RTTY
    /// practice (docs/research/rtty_message_practice.md) applied to this
    /// exchange — no report, and the name and the place sent twice. With no
    /// CQ word from the sponsor, the call leads with CQ.
    func testTheRTTYDefaultsSendTheNameAndThePlaceTwice() throws {
        let rtty = MessageSets.rttyDefaults(for: try PartyLowering.lower(wrt))
        XCTAssertEqual(rtty.run[0], "CQ {MYCALL} {MYCALL} CQ")
        XCTAssertEqual(rtty.run[1], "{CALL} {NAME} {EXCH} {NAME} {EXCH}")
        XCTAssertEqual(rtty.run[2], "TU {MYCALL} CQ")
        XCTAssertEqual(rtty.searchPounce[0], "{MYCALL} {MYCALL}")
        XCTAssertEqual(rtty.searchPounce[1], "TU {NAME} {EXCH} {NAME} {EXCH}")
    }

    func testTheRowHasANameAndOnePlaceField() {
        let layout = EntryLayout(party: wrt, contest: nil, isActivation: false)
        XCTAssertTrue(layout.showsLocation)
        XCTAssertTrue(layout.showsName)
        XCTAssertFalse(layout.showsRST)
        XCTAssertFalse(layout.showsSerial)
    }

    /// A name and a province are a complete exchange, logged as RTTY.
    func testAContactLogsInRTTY() {
        let doc = document()
        let flow = EntryFlow(document: doc)

        flow.entry.call = "VE3AAQ"
        flow.entry.exchangeTyped = "on"
        XCTAssertEqual(flow.logContact(context(), undoManager: nil), .nothing, "no received name, no contact")

        flow.entry.nameRcvd = "Dave"
        guard case .logged(let rows, _) = flow.logContact(context(), undoManager: nil) else {
            return XCTFail("a name and a province are a complete exchange")
        }
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].theirLoc, "ON")
        XCTAssertEqual(rows[0].myLoc, "TX")
        XCTAssertEqual(rows[0].nameRcvd, "DAVE")
        XCTAssertEqual(rows[0].modeClass, .digital)
        XCTAssertEqual(rows[0].rawMode, "RTTY")
    }

    // MARK: Export

    /// The export is for the operator's own records — scores go to 3830 —
    /// and carries the registry's name, RTTY as RY, and the exchange as sent.
    func testCabrilloCarriesTheRegistryNameAndRY() throws {
        let entry = log([qso(call: "W1AW", their: "CT")])
        let export = CabrilloExporter.export(log: entry, party: wrt,
                                             score: ScoreEngine.score(log: entry, party: wrt))
        XCTAssertTrue(export.contains("CONTEST: WRT"), export)
        XCTAssertTrue(export.contains("LOCATION: TX\n"), export)
        let line = try XCTUnwrap(export.split(separator: "\n").first { $0.hasPrefix("QSO:") })
        let fields = line.split(separator: " ").map(String.init)
        XCTAssertEqual(fields[2], "RY")
        XCTAssertEqual(Array(fields.suffix(6)), ["KE5CW", "TOM", "TX", "W1AW", "HIRAM", "CT"])
    }

    // MARK: Sources and caveats

    /// The N1MM call history file, verified by gen_callhistory.py
    /// (WRT-075.txt declares `# WRT`).
    func testCallHistoryIsTheN1MMFile() {
        XCTAssertEqual(wrt.callHistory?.kind, .n1mm)
        XCTAssertEqual(wrt.callHistory?.filePrefix, "WRT")
        XCTAssertEqual(wrt.callHistory?.token, "WRT")
    }

    /// The file's own shape, rows verbatim from WRT-075.txt: a state, a
    /// province and a prefix, each offered with the name.
    func testTheCallHistoryFilePrefillsTheNameAndThePlace() throws {
        let file = CallHistoryFile.parse("""
        !!Order!!,Call,Name,Exch1,UserText,
        #
        # 0-This is helping file, LOG what is sent.
        # WRT
        AA0AC,DAVE,MN,
        VE3AAQ,DAVE,ON,
        KP4AA,KEN,KP4,
        PY2QT,PAULO,DX,
        """)
        XCTAssertTrue(wrt.callHistory?.isDeclared(inCommentTokens: file.tokens) ?? false)
        for (call, place, name) in [("AA0AC", "MN", "DAVE"), ("VE3AAQ", "ON", "DAVE"),
                                    ("KP4AA", "KP4", "KEN"), ("PY2QT", "DX", "PAULO")] {
            let offer = try XCTUnwrap(CallHistoryFile.candidate(for: call, in: file, party: wrt, role: .outOfState), call)
            XCTAssertEqual(offer.exchange, place, call)
            XCTAssertEqual(offer.name, name, call)
        }
    }

    /// Five marked items, shown most severe first.
    func testCaveatsAreTheFiveMarkedItems() {
        XCTAssertEqual(wrt.caveats.map(\.kind),
                       [.scoreAffecting, .ruleInference, .ruleInference, .cosmetic, .cosmetic])
        for caveat in wrt.caveats {
            let detail = caveat.detail ?? ""
            XCTAssertFalse(detail.isEmpty)
            XCTAssertTrue(wrt.notes?.contains(detail) ?? false, "detail is copied from the notes, never retyped")
        }
    }
}
