import XCTest
@testable import QSOPartyLogger

/// ICWC Medium Speed Test — built from the International CW Council's own
/// rules page (timestamp 2024-01-10), read verbatim 2026-12-07.
/// See docs/research/mst_rules.md.
///
/// **Not a State QSO Party**: a one-hour CW contest held three times every
/// week. The exchange is a name and a QSO number and nothing else — no
/// report and **no location of any kind** — and the multiplier is every
/// different callsign worked, counted once.
@MainActor
final class MediumSpeedTestTests: XCTestCase {

    var mst: PartyDefinition!

    override func setUpWithError() throws {
        mst = try XCTUnwrap(PartyCatalog.party(id: "mst"), "bundled MST should load")
    }

    private func utc(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    var seq = 0
    func qso(call: String = "K1RV", band: Band = .m20, mode: ModeClass = .cw,
             serialRcvd: Int? = 7, nameRcvd: String? = "PI") -> QSO {
        seq += 1
        // Monday 2026-12-07 13:00Z + n minutes — inside the first session.
        return QSO(
            timestampUTC: utc(2026, 12, 7, 13).addingTimeInterval(Double(seq) * 60),
            call: call, band: band, modeClass: mode,
            rawMode: mode == .phone ? "SSB" : mode == .cw ? "CW" : "RTTY",
            rstSent: "", rstRcvd: "",
            serialSent: seq, serialRcvd: serialRcvd,
            nameSent: "TOM", nameRcvd: nameRcvd,
            myLoc: "", theirLoc: ""
        )
    }

    func log(_ qsos: [QSO]) -> ContestLog {
        var log = ContestLog(partyID: "mst")
        log.station.callsign = "KE5CW"
        log.station.name = "Tom"
        log.station.stateProvince = "TX"
        log.exchangeName = "TOM"
        log.qsos = qsos
        return log
    }

    /// An MST log as Contest Setup leaves it: no location asked, none stored.
    func document(mode: OperatingMode = .searchPounce) -> LogDocument {
        let doc = LogDocument()
        doc.updateStation(
            StationProfile(callsign: "KE5CW"),
            location: .outOfState(location: ""),
            partyID: "mst",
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

    // MARK: Shape

    func testPartyShape() {
        XCTAssertEqual(mst.name, "ICWC Medium Speed Test")
        XCTAssertEqual(mst.cabrilloContest, "ICWC-MST", "the WA7BNM registry's name — the sponsor takes no logs")
        XCTAssertEqual(mst.allowedModeClasses, [.cw])
        XCTAssertFalse(mst.exchangeIncludesRST, "'Exchange: Name and QSO serial number'")
        XCTAssertTrue(mst.exchangeIncludesSerial)
        XCTAssertTrue(mst.exchangeIncludesName)
        XCTAssertFalse(mst.exchangeIncludesLocation, "no state, province or DX token is exchanged")
        XCTAssertTrue(mst.nameBeforeSerial, "the sponsor's order: name, then number")
        XCTAssertFalse(mst.hasHomeRegion, "every entrant sends the same shape")
        XCTAssertTrue(mst.counties.isEmpty)
        XCTAssertTrue(mst.bonuses.isEmpty)
        XCTAssertNil(mst.scoreMultipliers, "QRP/LP/HP are classes, not factors")
        XCTAssertNil(mst.hubSpots)
        XCTAssertNil(mst.memberExchange)
        XCTAssertNotNil(mst.callHistory, "borrowed — see the call history tests below")
        XCTAssertEqual(mst.cqLabel, "MST")
        XCTAssertFalse(mst.isPartiallyVerified)

        // One rule for every entrant: "the number of unique callsigns worked".
        for rule in [mst.multipliers.inState, mst.multipliers.outState] {
            XCTAssertEqual(rule.classes, [.callsign])
            XCTAssertEqual(rule.countScope, .once, "'75 QSOs on all bands with 40 unique call signs'")
        }
    }

    func testSixBandsAndNoWARC() {
        XCTAssertEqual(mst.validBands, [.m160, .m80, .m40, .m20, .m15, .m10])
    }

    func testTheLoweredExchangeIsNameThenNumber() throws {
        let contest = try PartyLowering.lower(mst)
        XCTAssertEqual(contest.exchange.map(\.id), ["name", "serial"])
    }

    // MARK: Schedule — a formula, not dates

    /// "Every Monday: 1300-1400Z and 1900-2000Z / Every Tuesday: 0300-0400Z".
    /// 2026-12-07 is a Monday.
    func testTheStandingSessionsAsExactInstants() throws {
        XCTAssertNil(mst.schedule, "no dated schedule — Article 19 as amended")
        XCTAssertEqual(mst.weeklySessions, [
            WeeklySession(weekday: .monday, startUTC: "1300", minutes: 60),
            WeeklySession(weekday: .monday, startUTC: "1900", minutes: 60),
            WeeklySession(weekday: .tuesday, startUTC: "0300", minutes: 60),
        ])
        let windows = try XCTUnwrap(mst.scheduleWindows(around: utc(2026, 12, 7, 12)))
        let thisWeek = windows.filter { $0.start >= utc(2026, 12, 7) && $0.start < utc(2026, 12, 14) }
        XCTAssertEqual(thisWeek.map(\.start), [utc(2026, 12, 7, 13), utc(2026, 12, 7, 19), utc(2026, 12, 8, 3)])
        XCTAssertEqual(thisWeek.map(\.end), [utc(2026, 12, 7, 14), utc(2026, 12, 7, 20), utc(2026, 12, 8, 4)])
    }

    /// A score is posted per session, so the two Monday sessions are two
    /// entries in the history, not one day's.
    func testEachSessionIsItsOwnHistoryRecord() throws {
        func record(at date: Date) throws -> ContestRecord {
            var contest = log([])
            contest.qsos = [QSO(timestampUTC: date, call: "K1RV", band: .m20, modeClass: .cw, rawMode: "CW",
                                rstSent: "", rstRcvd: "", serialSent: 1, serialRcvd: 1,
                                nameSent: "TOM", nameRcvd: "PI", myLoc: "", theirLoc: "")]
            return try XCTUnwrap(ContestRecord.make(
                from: contest, snapshot: ScoreSnapshot.countsOnly(log: contest), updatedAt: Date(),
                sourceFileName: nil, sessions: mst.weeklySessions))
        }
        let early = try record(at: utc(2026, 12, 7, 13, 5))
        let late = try record(at: utc(2026, 12, 7, 19, 5))
        let tuesday = try record(at: utc(2026, 12, 8, 3, 5))
        XCTAssertEqual(early.outing, "20261207T1300Z")
        XCTAssertEqual(late.outing, "20261207T1900Z")
        XCTAssertEqual(tuesday.outing, "20261208T0300Z")
        XCTAssertEqual(Set([early.identity, late.identity, tuesday.identity]).count, 3)
    }

    // MARK: Scoring

    /// "counting 1 point per QSO (work a station once per band only) and
    /// multiplying total points by the number of unique callsigns worked."
    func testPointsTimesUniqueCallsigns() {
        let s = ScoreEngine.score(log: log([
            qso(call: "K1RV", band: .m20),
            qso(call: "K1RV", band: .m40),
            qso(call: "N1DC", band: .m20),
            qso(call: "DL1ABC", band: .m15),
        ]), party: mst)
        XCTAssertEqual(s.validQSOs, 4)
        XCTAssertEqual(s.qsoPoints, 4)
        XCTAssertEqual(s.multiplierKeys.count, 3, "K1RV on a second band is a point, not a multiplier")
        XCTAssertEqual(s.total, 12)
    }

    /// The sponsor's own example: "If you had 75 QSOs on all bands with 40
    /// unique call signs, your score is 75 x 40 = 3000." Forty stations on
    /// 20 m, thirty-five of them again on 40 m.
    func testTheSponsorsExampleScoresThreeThousand() {
        let calls = (1...40).map { "K\($0 % 10)T\(Character(UnicodeScalar(65 + $0 / 10)!))\(Character(UnicodeScalar(65 + $0 % 26)!))" }
        XCTAssertEqual(Set(calls).count, 40)
        let rows = calls.map { qso(call: $0, band: .m20) } + calls.prefix(35).map { qso(call: $0, band: .m40) }
        let s = ScoreEngine.score(log: log(rows), party: mst)
        XCTAssertEqual(s.validQSOs, 75)
        XCTAssertEqual(s.multiplierKeys.count, 40)
        XCTAssertEqual(s.total, 3000)
    }

    /// "work a station once per band only"
    func testDupesArePerBand() {
        let s = ScoreEngine.score(log: log([
            qso(call: "K1RV", band: .m20),
            qso(call: "K1RV", band: .m20),
            qso(call: "K1RV", band: .m40),
        ]), party: mst)
        XCTAssertEqual(s.validQSOs, 2)
        XCTAssertEqual(s.dupeCount, 1)
        XCTAssertEqual(s.total, 2)
    }

    func testOnlyCWCounts() {
        let s = ScoreEngine.score(log: log([
            qso(call: "K1RV"),
            qso(call: "N1DC", mode: .phone),
        ]), party: mst)
        XCTAssertEqual(s.qsoPoints, 1)
        XCTAssertEqual(s.multiplierKeys.count, 1)
    }

    // MARK: Messages and entry

    /// The name leads the number, there is no `{EXCH}`, and the CQ is the
    /// contest's own name.
    func testTheDefaultMessagesAreTheSponsorsExchange() {
        let messages = MessageSets.defaults(for: mst)
        XCTAssertEqual(messages.run[0], "CQ MST {MYCALL}")
        XCTAssertEqual(messages.run[1], "{CALL} {NAME} {SERIAL}")
        XCTAssertEqual(messages.searchPounce[1], "{NAME} {SERIAL}")
        XCTAssertNil(messages.exchangeMismatch(with: mst))
    }

    func testTheRowHasNoExchangeField() {
        let layout = EntryLayout(party: mst, contest: nil, isActivation: false)
        XCTAssertFalse(layout.showsLocation)
        XCTAssertFalse(layout.showsRST)
        XCTAssertTrue(layout.showsSerial)
        XCTAssertTrue(layout.showsName)
        XCTAssertEqual(EntryBar.Field.call.next(layout: layout), .serialRcvd)
        XCTAssertEqual(EntryBar.Field.serialRcvd.next(layout: layout), .nameRcvd)
        XCTAssertEqual(EntryBar.Field.nameRcvd.next(layout: layout), .call)
    }

    /// A contact needs no location set up and none typed: the number and
    /// the name are the whole exchange, and the row carries no location.
    func testAContactLogsWithNumberAndNameAlone() {
        let doc = document()
        let flow = EntryFlow(document: doc)
        let plain = context(esm: false, connected: false)

        flow.entry.call = "K1RV"
        XCTAssertEqual(flow.logContact(plain, undoManager: nil), .nothing, "nothing copied yet")
        flow.entry.serialRcvd = "12"
        XCTAssertEqual(flow.logContact(plain, undoManager: nil), .nothing, "no name, no contact")
        XCTAssertTrue(doc.log.qsos.isEmpty)

        flow.entry.nameRcvd = "Pi"
        guard case .logged(let rows, _) = flow.logContact(plain, undoManager: nil) else {
            return XCTFail("a number and a name are a complete exchange")
        }
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].serialSent, 1)
        XCTAssertEqual(rows[0].serialRcvd, 12)
        XCTAssertEqual(rows[0].nameSent, "TOM")
        XCTAssertEqual(rows[0].nameRcvd, "PI")
        XCTAssertEqual(rows[0].myLoc, "")
        XCTAssertEqual(rows[0].theirLoc, "")
        XCTAssertEqual(flow.entry.serialSent, "2", "the next contact's number")
    }

    /// Search & Pounce with ESM: Return calls until the exchange is copied,
    /// then logs and keys the name and the number just logged.
    func testReturnCallsThenLogsAndKeysNameAndNumber() {
        let doc = document(mode: .searchPounce)
        let flow = EntryFlow(document: doc)

        flow.entry.call = "K1RV"
        XCTAssertEqual(flow.returnPressed(context(cursor: .call), undoManager: nil),
                       .send(index: 0, transmission: .cw("KE5CW")))
        // In the number field with nothing copied: still calling.
        XCTAssertEqual(flow.returnPressed(context(cursor: .exchange), undoManager: nil),
                       .send(index: 0, transmission: .cw("KE5CW")))

        flow.entry.serialRcvd = "12"
        flow.entry.nameRcvd = "PI"
        guard case .logged(let rows, .cw(let keyed)) = flow.returnPressed(context(cursor: .exchange), undoManager: nil) else {
            return XCTFail("a copied exchange logs")
        }
        XCTAssertEqual(rows[0].serialSent, 1)
        XCTAssertEqual(keyed, "TOM 1", "the name, then the number that was logged")
    }

    /// A number that is not a number asks for a repeat instead of logging.
    func testAnUnreadableNumberAsksAgain() {
        let flow = EntryFlow(document: document(mode: .searchPounce))
        flow.entry.call = "K1RV"
        flow.entry.serialRcvd = "1Z"
        flow.entry.nameRcvd = "PI"
        XCTAssertEqual(flow.returnPressed(context(cursor: .exchange), undoManager: nil),
                       .send(index: ESM.againIndex, transmission: .cw("AGN?")))
    }

    /// The same station on the same band warns from the call alone.
    func testTheDupeWarningNamesNoLocation() {
        let doc = document()
        let flow = EntryFlow(document: doc)
        let plain = context(esm: false, connected: false)
        flow.entry.call = "K1RV"
        flow.entry.serialRcvd = "12"
        flow.entry.nameRcvd = "PI"
        _ = flow.logContact(plain, undoManager: nil)

        flow.entry.call = "K1RV"
        flow.revalidate(plain)
        XCTAssertEqual(flow.entry.dupeWarning, "DUPE: K1RV already worked on 20m CW")
    }

    // MARK: Call history — borrowed for its names

    /// The MST has no file of its own upstream (the N1MM listing carried
    /// `ICWC-MST-055.txt` in July 2026 and none on 2026-12-07), so at
    /// KE5CW's request it reads the CWT's — the very same source block.
    func testCallHistoryIsTheCWTsFile() throws {
        XCTAssertEqual(mst.callHistory?.kind, .n1mm)
        XCTAssertEqual(mst.callHistory?.filePrefix, "CWOPS")
        XCTAssertEqual(mst.callHistory?.token, "CWOPS")
        XCTAssertEqual(mst.callHistory, try XCTUnwrap(PartyCatalog.party(id: "cwt")).callHistory)
    }

    /// The CWOPS file's shape: a name, then a member number or a place.
    private func cwopsIndex() -> (partyID: String, parsed: CallHistoryFile.Parsed) {
        ("mst", CallHistoryFile.parse("""
        # CWOPS
        !!Order!!,Call,Name,Exch1,UserText
        2E0OBO,BOB,2381,
        N1DC,RICK,MA,
        K9ZZZ,,TX,
        """))
    }

    /// Only the name is read. The file's second column is the CWT's
    /// exchange, not this contest's — and `MA` would parse as a state, so
    /// it has to be refused outright, not left to the parser.
    func testTheFileOffersTheNameAndNeverALocation() throws {
        let parsed = cwopsIndex().parsed
        let member = try XCTUnwrap(CallHistoryFile.candidate(for: "2E0OBO", in: parsed, party: mst, role: .outOfState))
        XCTAssertEqual(member.name, "BOB")
        XCTAssertNil(member.exchange)
        let nonMember = try XCTUnwrap(CallHistoryFile.candidate(for: "N1DC", in: parsed, party: mst, role: .outOfState))
        XCTAssertEqual(nonMember.name, "RICK")
        XCTAssertNil(nonMember.exchange, "a state is not part of this exchange")
        XCTAssertNil(CallHistoryFile.candidate(for: "K9ZZZ", in: parsed, party: mst, role: .outOfState),
                     "no name on file, nothing to offer")
        XCTAssertNil(StationMemory.knownLocation(call: "N1DC", log: [], index: StationMemory.Index(),
                                                 callHistory: parsed, party: mst, role: .outOfState))
    }

    /// Typing a call offers the name from the file; the number is still
    /// the operator's to copy, and the row logs with no location.
    func testTypingACallPrefillsTheNameAlone() {
        let doc = document()
        let flow = EntryFlow(document: doc)
        let plain = context(esm: false, connected: false)
        flow.callHistoryIndex = cwopsIndex()

        flow.entry.call = "N1DC"
        flow.callChanged(plain)
        XCTAssertEqual(flow.entry.nameRcvd, "RICK")
        XCTAssertTrue(flow.entry.nameIsAutoFilled)
        XCTAssertEqual(flow.entry.exchange, "", "no location is offered")
        XCTAssertEqual(flow.entry.serialRcvd, "", "the number is copied, never offered")
        XCTAssertEqual(flow.logContact(plain, undoManager: nil), .nothing, "no number, no contact")

        flow.entry.serialRcvd = "5"
        guard case .logged(let rows, _) = flow.logContact(plain, undoManager: nil) else {
            return XCTFail("a copied number and the offered name are a complete exchange")
        }
        XCTAssertEqual(rows[0].nameRcvd, "RICK")
        XCTAssertEqual(rows[0].serialRcvd, 5)
        XCTAssertEqual(rows[0].theirLoc, "")
    }

    /// What was copied on the air outranks the roster: a name logged
    /// earlier in this log comes back, not the file's.
    func testANameCopiedInThisLogOutranksTheFile() {
        let doc = document()
        let flow = EntryFlow(document: doc)
        let plain = context(esm: false, connected: false)
        flow.callHistoryIndex = cwopsIndex()

        flow.entry.call = "N1DC"
        flow.entry.serialRcvd = "5"
        flow.entry.nameRcvd = "RICHARD"
        _ = flow.logContact(plain, undoManager: nil)
        XCTAssertEqual(doc.log.qsos.count, 1)

        flow.entry.call = "N1DC"
        flow.callChanged(plain)
        XCTAssertEqual(flow.entry.nameRcvd, "RICHARD")
    }

    /// A station in neither the log nor the file gets nothing offered.
    func testAnUnknownStationGetsNoName() {
        let flow = EntryFlow(document: document())
        flow.callHistoryIndex = cwopsIndex()
        flow.entry.call = "W1AW"
        flow.callChanged(context(esm: false, connected: false))
        XCTAssertEqual(flow.entry.nameRcvd, "")
    }

    // MARK: Export

    /// The export is for the operator's own records — scores go to 3830
    /// "without logs" — and carries the registry's name, the exchange in
    /// sent order, and no location column.
    func testCabrilloCarriesNameAndNumber() throws {
        let contest = log([qso(call: "K1RV", serialRcvd: 12)])
        let export = CabrilloExporter.export(log: contest, party: mst,
                                             score: ScoreEngine.score(log: contest, party: mst))
        XCTAssertTrue(export.contains("CONTEST: ICWC-MST"), export)
        XCTAssertTrue(export.contains("LOCATION: TX\n"), "the station profile's state — the contest exchanges none")
        let line = try XCTUnwrap(export.split(separator: "\n").first { $0.hasPrefix("QSO:") })
        let fields = line.split(separator: " ").map(String.init)
        XCTAssertEqual(Array(fields.suffix(6)), ["KE5CW", "TOM", "1", "K1RV", "PI", "12"])
    }

    // MARK: Caveats

    func testBothCaveatsAreAdvisory() {
        XCTAssertEqual(mst.caveats.map(\.kind), [.cosmetic, .cosmetic])
        for caveat in mst.caveats {
            let detail = caveat.detail ?? ""
            XCTAssertFalse(detail.isEmpty)
            XCTAssertTrue(mst.notes?.contains(detail) ?? false, "detail is copied from the notes, never retyped")
        }
    }
}
