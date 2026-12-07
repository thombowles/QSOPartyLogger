import XCTest
@testable import QSOPartyLogger

/// K1USN Slow Speed Test — built from the K1USN Radio Club's own rules
/// document, FAQ and 3830 guide, read verbatim 2026-12-07.
/// See docs/research/sst_rules.md.
///
/// **Not a State QSO Party**: a one-hour CW contest held twice every week.
/// No counties, no home region, no dates — a standing weekly formula — and
/// a name in the exchange. States, provinces and DXCC countries are summed
/// and counted again on each band.
@MainActor
final class SlowSpeedTestTests: XCTestCase {

    var sst: PartyDefinition!

    override func setUpWithError() throws {
        sst = try XCTUnwrap(PartyCatalog.party(id: "sst"), "bundled SST should load")
    }

    private func utc(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    var seq: TimeInterval = 0
    func qso(
        call: String = "K1RV", band: Band = .m20, mode: ModeClass = .cw,
        their: String = "MA", nameRcvd: String? = "PI"
    ) -> QSO {
        seq += 60
        // Monday 2026-12-07 00:00Z + n minutes — inside the Monday session.
        return QSO(
            timestampUTC: utc(2026, 12, 7).addingTimeInterval(seq),
            call: call, band: band, modeClass: mode,
            rawMode: mode == .phone ? "SSB" : mode == .cw ? "CW" : "RTTY",
            rstSent: "", rstRcvd: "",
            nameSent: "TOM", nameRcvd: nameRcvd,
            myLoc: "TX", theirLoc: their
        )
    }

    func log(_ qsos: [QSO]) -> ContestLog {
        var log = ContestLog(partyID: "sst")
        log.myLocation = .outOfState(location: "TX")
        log.station.callsign = "KE5CW"
        log.station.name = "Tom"
        log.exchangeName = "TOM"
        log.qsos = qsos
        return log
    }

    // MARK: Shape

    func testPartyShape() {
        XCTAssertEqual(sst.cabrilloContest, "K1USNSST", "the WA7BNM registry's name — the sponsor takes no logs")
        XCTAssertEqual(sst.homeState, "NA")
        XCTAssertEqual(sst.allowedModeClasses, [.cw])
        XCTAssertEqual(sst.maxSimultaneousCounties, 1, "one location per exchange")
        XCTAssertEqual(sst.dxStyle, .token, "'For DX stations use DX, not the country prefix'")
        XCTAssertFalse(sst.exchangeIncludesRST, "name and location, no report")
        XCTAssertFalse(sst.exchangeIncludesSerial)
        XCTAssertTrue(sst.exchangeIncludesName)
        XCTAssertFalse(sst.hasHomeRegion, "every entrant sends the same shape")
        XCTAssertTrue(sst.counties.isEmpty)
        XCTAssertTrue(sst.bonuses.isEmpty)
        XCTAssertNil(sst.scoreMultipliers, "QRP/Low/High are classes, not factors")
        XCTAssertNil(sst.hubSpots)
        XCTAssertNil(sst.memberExchange)
        XCTAssertEqual(sst.cqLabel, "SST", "'Call CQ SST'")
        XCTAssertFalse(sst.isPartiallyVerified)

        // One rule for every entrant — "applies to USA/Canada and all DX".
        for rule in [sst.multipliers.inState, sst.multipliers.outState] {
            XCTAssertEqual(rule.classes, [.state, .province, .dx])
            XCTAssertEqual(rule.countScope, .perBand)
            XCTAssertTrue(rule.dxCountsEntities, "'the sum of States, Provinces and DXCC Countries'")
            XCTAssertFalse(rule.homeStateCountsViaCounty)
            XCTAssertNil(rule.dxMultCap)
        }
    }

    func testSixBandsAndNoWARC() {
        XCTAssertEqual(sst.validBands, [.m160, .m80, .m40, .m20, .m15, .m10])
    }

    /// The sponsor's own table: the usual thirteen with NL replaced by NF,
    /// plus LB for Labrador. The irregular ones are the point.
    func testProvincesAreTheSponsorsFourteen() {
        XCTAssertEqual(sst.provinces.count, 14)
        XCTAssertTrue(sst.provinces.isSuperset(of: ["NF", "LB", "YT", "NU", "NT", "PE"]))
        XCTAssertFalse(sst.provinces.contains("NL"), "'NL is not in the table shown'")
        XCTAssertEqual(sst.provinces.subtracting(MultClass.canadianProvinces), ["NF", "LB"])
        XCTAssertEqual(MultClass.canadianProvinces.subtracting(sst.provinces), ["NL"])
    }

    // MARK: Schedule — a formula, not dates

    /// "Every Monday from 0000 UTC to 0100 UTC and every Friday from 2000 to
    /// 2100 UTC". 2026-12-07 is a Monday, 2026-12-11 a Friday.
    func testTheStandingSessionsAsExactInstants() throws {
        XCTAssertNil(sst.schedule, "no dated schedule — Article 19 as amended")
        XCTAssertEqual(sst.weeklySessions, [
            WeeklySession(weekday: .monday, startUTC: "0000", minutes: 60),
            WeeklySession(weekday: .friday, startUTC: "2000", minutes: 60),
        ])
        let windows = try XCTUnwrap(sst.scheduleWindows(around: utc(2026, 12, 8)))
        XCTAssertEqual(windows.map(\.start), [
            utc(2026, 12, 4, 20), utc(2026, 12, 7, 0), utc(2026, 12, 11, 20), utc(2026, 12, 14, 0),
        ])
        XCTAssertEqual(windows.map(\.end), [
            utc(2026, 12, 4, 21), utc(2026, 12, 7, 1), utc(2026, 12, 11, 21), utc(2026, 12, 14, 1),
        ])
    }

    /// The sponsor takes a score per session, so each session is its own
    /// entry in the history — and two files for one session still fold.
    func testEachSessionIsItsOwnHistoryRecord() throws {
        func record(at date: Date) throws -> ContestRecord {
            var contest = log([])
            contest.qsos = [QSO(timestampUTC: date, call: "K1RV", band: .m20, modeClass: .cw, rawMode: "CW",
                                rstSent: "", rstRcvd: "", nameSent: "TOM", nameRcvd: "PI",
                                myLoc: "TX", theirLoc: "MA")]
            return try XCTUnwrap(ContestRecord.make(
                from: contest, snapshot: ScoreSnapshot.countsOnly(log: contest), updatedAt: Date(),
                sourceFileName: nil, sessions: sst.weeklySessions))
        }
        let monday = try record(at: utc(2026, 12, 7, 0, 5))
        let friday = try record(at: utc(2026, 12, 11, 20, 5))
        XCTAssertEqual(monday.outing, "20261207T0000Z")
        XCTAssertEqual(friday.outing, "20261211T2000Z")
        XCTAssertNotEqual(monday.identity, friday.identity)
        XCTAssertEqual(try record(at: utc(2026, 12, 7, 0, 40)).identity, monday.identity)
    }

    // MARK: Exchange parsing

    func testEveryLocationShapeParses() {
        for token in ["TX", "MA", "DC", "ON", "NF", "LB", "DX", "AK", "HI"] {
            guard case .success(let exchange) = ExchangeParser.parse(token, party: sst, role: .outOfState) else {
                return XCTFail("\(token) should be a valid SST location")
            }
            XCTAssertEqual(exchange.locations, [token])
        }
    }

    /// NL is refused — the sponsor's table has no such row, and a silent
    /// second token for Newfoundland would count it twice. A country prefix
    /// is refused too: "For DX stations use DX, not the country prefix."
    func testNLAndCountryPrefixesAreRefused() {
        for bad in ["NL", "DL", "JA", "G", "NA", "TXX"] {
            if case .success = ExchangeParser.parse(bad, party: sst, role: .outOfState) {
                XCTFail("\(bad) should not validate")
            }
        }
    }

    func testOneLocationPerExchange() {
        guard case .failure = ExchangeParser.parse("MA/NH", party: sst, role: .outOfState) else {
            return XCTFail("two locations must not validate")
        }
    }

    // MARK: The sponsor's sample log

    /// The twelve rows of the sample log in the rules document
    /// (docs/research/sst_sample_log_2026.png): "A total of 12 QSO's
    /// generated 12 points with 7 State/Province mult's and 3 DX mults for a
    /// total score of 120". It is the sponsor's only statement of the
    /// counting scope, and it fails under any other: counted once per
    /// contest the same rows give 5 + 2.
    func testTheSponsorsSampleLogScoresOneHundredTwenty() {
        let s = ScoreEngine.score(log: log([
            qso(call: "K1VUT", band: .m80, their: "MA", nameRcvd: "DAVE"),
            qso(call: "N3QE", band: .m80, their: "MD", nameRcvd: "TIM"),
            qso(call: "VE3KI", band: .m80, their: "ON", nameRcvd: "RICH"),
            qso(call: "DK9PY", band: .m80, their: "DX", nameRcvd: "ARMIN"),
            qso(call: "K4BAI", band: .m40, their: "GA", nameRcvd: "JOHN"),
            qso(call: "K1RV", band: .m40, their: "MA", nameRcvd: "PI"),
            qso(call: "N1VH", band: .m40, their: "MA", nameRcvd: "MARTY"),
            qso(call: "K9ZO", band: .m40, their: "IL", nameRcvd: "AL"),
            qso(call: "K1DJ", band: .m20, their: "MA", nameRcvd: "RICH"),
            qso(call: "DK9PY", band: .m20, their: "DX", nameRcvd: "ARMIN"),
            qso(call: "F6HKA", band: .m20, their: "DX", nameRcvd: "BERT"),
            qso(call: "K1RV", band: .m20, their: "MA", nameRcvd: "PI"),
        ]), party: sst)
        XCTAssertEqual(s.validQSOs, 12)
        XCTAssertEqual(s.dupeCount, 0)
        XCTAssertEqual(s.qsoPoints, 12, "'1 point for each QSO regardless of QTH'")
        let keys = s.multiplierKeys
        XCTAssertEqual(keys.filter { $0.classID == "state" || $0.classID == "province" }.count, 7)
        XCTAssertEqual(keys.filter { $0.classID == "dx" }.count, 3)
        XCTAssertEqual(s.multiplierCount, 10)
        XCTAssertEqual(s.total, 120)
        // The values, regardless of band: five places and two countries.
        XCTAssertEqual(s.workedValues(.state), ["MA", "MD", "GA", "IL"])
        XCTAssertEqual(s.workedValues(.province), ["ON"])
        XCTAssertEqual(s.workedValues(.dx).count, 2, "Germany and France")
    }

    // MARK: Multipliers

    /// "DXCC Multiplier for stations worked outside the USA lower 48 states
    /// and Canada" — the exchange says only DX; the country is the
    /// callsign's. Two countries on one band are two; one country twice is
    /// one.
    func testADXMultiplierIsTheCallsignsCountry() {
        let s = ScoreEngine.score(log: log([
            qso(call: "DK9PY", their: "DX"),
            qso(call: "DL1ABC", their: "DX"),
            qso(call: "F6HKA", their: "DX"),
        ]), party: sst)
        XCTAssertEqual(s.validQSOs, 3)
        XCTAssertEqual(s.multiplierCount, 2)
    }

    /// The FAQ's own case: before the sponsor fixed its contest file, ON6PQ
    /// logged as ON earned Ontario and Belgium both. "There should only be
    /// one MULT per station". Typed either way it is one multiplier, and it
    /// is Belgium's.
    func testON6PQIsBelgiumHoweverItIsTyped() {
        for typed in ["DX", "ON"] {
            let s = ScoreEngine.score(log: log([qso(call: "ON6PQ", their: typed, nameRcvd: "PAT")]), party: sst)
            XCTAssertEqual(s.multiplierCount, 1, typed)
            XCTAssertTrue(s.workedValues(.province).isEmpty, "\(typed): not Ontario")
            XCTAssertEqual(s.workedValues(.dx).count, 1, typed)
        }
        // And a real Ontario station is Ontario.
        let s = ScoreEngine.score(log: log([qso(call: "VE3KI", their: "ON")]), party: sst)
        XCTAssertEqual(s.workedValues(.province), ["ON"])
        XCTAssertTrue(s.workedValues(.dx).isEmpty)
    }

    /// DC counts with the states: the sponsor's own contest file notes
    /// "'DC' mult added". Never aliased to Maryland.
    func testDCIsItsOwnMultiplier() {
        let s = ScoreEngine.score(log: log([
            qso(call: "W3DC", their: "DC"),
            qso(call: "N3QE", their: "MD"),
        ]), party: sst)
        XCTAssertEqual(s.workedValues(.state), ["DC", "MD"])
        XCTAssertEqual(s.multiplierCount, 2)
    }

    /// Nothing is excluded: a Texas entrant working Texas earns Texas.
    func testYourOwnStateCounts() {
        let s = ScoreEngine.score(log: log([qso(call: "K5OT", their: "TX")]), party: sst)
        XCTAssertEqual(s.workedValues(.state), ["TX"])
        XCTAssertEqual(s.total, 1)
    }

    /// Alaska and Hawaii, as sent. The rules class them as DX; the stations
    /// send AK and HI. Either way it is one multiplier on the band — the
    /// score is a sum, so the column does not matter.
    func testAlaskaCountsOnceHoweverItIsSent() {
        let asState = ScoreEngine.score(log: log([qso(call: "KL7RA", their: "AK")]), party: sst)
        XCTAssertEqual(asState.multiplierCount, 1)
        XCTAssertEqual(asState.workedValues(.state), ["AK"])
        let asDX = ScoreEngine.score(log: log([qso(call: "KL7RA", their: "DX")]), party: sst)
        XCTAssertEqual(asDX.multiplierCount, 1)
        XCTAssertEqual(asDX.workedValues(.dx).count, 1)
    }

    /// **The caveat, pinned.** One Alaskan logged AK and another DX on the
    /// same band is two multipliers here and one for the sponsor.
    func testKnownGapMixingAKAndDXOnOneBandCountsAlaskaTwice() {
        let s = ScoreEngine.score(log: log([
            qso(call: "KL7RA", their: "AK"),
            qso(call: "KL2R", their: "DX"),
        ]), party: sst)
        XCTAssertEqual(s.multiplierCount, 2, "the sponsor counts 1 — see the caveat")
        XCTAssertEqual(sst.caveats.first?.kind, .scoreAffecting)
    }

    // MARK: Modes and dupes

    /// A CW contest: a phone or digital row is invalid, not zero-point.
    func testOnlyCWCounts() {
        let s = ScoreEngine.score(log: log([
            qso(call: "K5OT", mode: .cw, their: "TX"),
            qso(call: "W1AW", mode: .phone, their: "CT"),
            qso(call: "W9PA", mode: .digital, their: "IL"),
        ]), party: sst)
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertEqual(s.invalidModeCount, 2)
        XCTAssertEqual(s.qsoPoints, 1)
        XCTAssertEqual(s.workedValues(.state), ["TX"])
    }

    /// "Work each station once per band"
    func testDupesArePerBand() {
        let s = ScoreEngine.score(log: log([
            qso(call: "K1RV", band: .m20),
            qso(call: "K1RV", band: .m20),
            qso(call: "K1RV", band: .m40),
        ]), party: sst)
        XCTAssertEqual(s.validQSOs, 2)
        XCTAssertEqual(s.dupeCount, 1)
    }

    // MARK: Messages, entry and export

    /// "Call CQ SST" — and the exchange is the name, then the location.
    func testTheDefaultMessagesAreTheSponsorsExchange() {
        let messages = MessageSets.defaults(for: sst)
        XCTAssertEqual(messages.run[0], "CQ SST {MYCALL}")
        XCTAssertEqual(messages.run[1], "{CALL} {NAME} {EXCH}")
        XCTAssertEqual(messages.searchPounce[1], "{NAME} {EXCH}")
    }

    func testLoggingRequiresTheReceivedName() {
        let doc = LogDocument()
        doc.updateStation(
            StationProfile(callsign: "KE5CW"),
            location: .outOfState(location: "TX"),
            partyID: "sst",
            exchangeName: "Tom",
            undoManager: nil
        )
        let flow = EntryFlow(document: doc)
        let context = EntryFlow.Context(
            band: .m20, modeClass: .cw, rawMode: "CW",
            freqKHz: nil, radioConnected: false, cursor: .call,
            keying: KeyingSettings()
        )

        flow.entry.call = "K1RV"
        flow.entry.exchangeTyped = "MA"
        XCTAssertEqual(flow.logContact(context, undoManager: nil), .nothing, "no received name, no contact")
        XCTAssertTrue(doc.log.qsos.isEmpty)

        flow.entry.nameRcvd = "PI"
        guard case .logged(let rows, _) = flow.logContact(context, undoManager: nil) else {
            return XCTFail("a complete exchange logs")
        }
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].nameSent, "TOM")
        XCTAssertEqual(rows[0].nameRcvd, "PI")
        XCTAssertEqual(rows[0].theirLoc, "MA")
    }

    /// The export is for the operator's own records — the sponsor takes
    /// scores at 3830 — and carries the registry's contest name.
    func testCabrilloCarriesTheNames() throws {
        let contest = log([qso(call: "K1RV", their: "MA")])
        let score = ScoreEngine.score(log: contest, party: sst)
        let export = CabrilloExporter.export(log: contest, party: sst, score: score)
        XCTAssertTrue(export.contains("CONTEST: K1USNSST"), export)
        XCTAssertTrue(export.contains("LOCATION: TX"))
        let line = try XCTUnwrap(export.split(separator: "\n").first { $0.hasPrefix("QSO:") })
        let fields = line.split(separator: " ").map(String.init)
        XCTAssertEqual(Array(fields.suffix(6)), ["KE5CW", "TOM", "TX", "K1RV", "PI", "MA"])
    }

    // MARK: Sources and caveats

    /// The N1MM call history file, verified by gen_callhistory.py
    /// (K1USNSST-067.txt declares `# K1USNSST`).
    func testCallHistoryIsTheN1MMFile() {
        XCTAssertEqual(sst.callHistory?.kind, .n1mm)
        XCTAssertEqual(sst.callHistory?.filePrefix, "K1USNSST")
        XCTAssertEqual(sst.callHistory?.token, "K1USNSST")
    }

    func testCaveatsAreTheThreeMarkedItems() {
        XCTAssertEqual(sst.caveats.map(\.kind), [.scoreAffecting, .cosmetic, .cosmetic])
        for caveat in sst.caveats {
            let detail = caveat.detail ?? ""
            XCTAssertFalse(detail.isEmpty)
            XCTAssertTrue(sst.notes?.contains(detail) ?? false, "detail is copied from the notes, never retyped")
        }
    }
}
