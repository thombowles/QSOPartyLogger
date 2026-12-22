import XCTest
@testable import QSOPartyLogger

/// CQ WPX RTTY — the bundled `Resources/Contests/cqwpxrtty.json`, built by
/// `docs/research/gen_cqwpxrtty.py` from the sponsor's rules, home, Cabrillo
/// and log pages, all read 2026-12-22. See `docs/research/cqwpxrtty_rules.md`.
///
/// Every test loads the **bundled** file through the catalogue. Sponsor
/// sentences are quoted where a test pins the rule they state.
final class CQWPXRTTYTests: XCTestCase {
    var seq = 0

    override func setUp() { seq = 0 }

    // MARK: Builders

    func utc(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    var start: Date { utc("2027-02-13T00:00:00Z") }

    func contest() throws -> ContestDefinition {
        try XCTUnwrap(ContestCatalog.loadBundled(bundle: .main).first { $0.id == "cqwpxrtty" },
                      "cqwpxrtty.json is not in the app bundle, or does not decode and validate")
    }

    /// Every call advances the clock a minute unless `at` places it.
    func row(_ call: String, serial: String? = "1", band: Band = .m20, raw: String = "RTTY",
             at time: Date? = nil, freq: Int? = nil) -> QSO {
        seq += 1
        var rcvd = ["rst": "599"]
        if let serial { rcvd["serial"] = serial }
        return QSO(timestampUTC: time ?? start.addingTimeInterval(Double(seq) * 60), call: call, band: band,
                   modeClass: ModeClass.classify(rawMode: raw), rawMode: raw, freqKHz: freq,
                   sent: ["rst": "599", "serial": String(seq)], rcvd: rcvd)
    }

    func log(call: String = "KE5CW", rows: [QSO], configure: (inout ContestLog) -> Void = { _ in }) -> ContestLog {
        var log = ContestLog(partyID: "cqwpxrtty")
        log.station.callsign = call
        log.station.categoryOperator = .singleOp
        log.sideID = "all"
        log.sentExchange = ["rst": ["599"]]
        log.qsos = rows
        configure(&log)
        return log
    }

    func score(_ rows: [QSO], call: String = "KE5CW",
               configure: (inout ContestLog) -> Void = { _ in }) throws -> ScoreEngine.ScoreBreakdown {
        ScoreEngine.score(log: log(call: call, rows: rows, configure: configure), contest: try contest())
    }

    static func fields(_ line: String) -> [String] { line.split(separator: " ").map(String.init) }

    // MARK: The file

    func testTheBundledFileSaysWhereItCameFrom() throws {
        let c = try contest()
        XCTAssertEqual(c.name, "CQ WPX RTTY Contest")
        XCTAssertEqual(c.family, .dx)
        XCTAssertTrue(ContestCatalog.standalone(bundle: .main).contains { $0.id == "cqwpxrtty" })
        XCTAssertNil(PartyCatalog.party(id: "cqwpxrtty"), "no party file claims the id")

        let notes = try XCTUnwrap(c.notes)
        XCTAssertTrue(notes.hasPrefix("verified: partial"))
        XCTAssertTrue(notes.contains("fetched 2026-12-22"))
        XCTAssertEqual(c.caveats.map(\.kind),
                       [.scoreAffecting, .scoreAffecting, .ruleInference, .ruleInference, .provenance,
                        .cosmetic, .cosmetic, .cosmetic])
        for caveat in c.caveats {
            XCTAssertTrue(notes.contains(try XCTUnwrap(caveat.detail)), "not the notes' own prose: \(caveat.summary)")
        }
    }

    // MARK: Bands and mode

    /// "Only the 3.5, 7, 14, 21, and 28 MHz bands may be used." "Only RTTY
    /// (45.45 Baud, 170 Hz) is permitted."
    func testFiveBandsAndRTTYOnly() throws {
        let c = try contest()
        XCTAssertEqual(c.bands, [.m80, .m40, .m20, .m15, .m10])
        XCTAssertEqual(ContestOffer.modes(c), ["RTTY"])
        let psk = row("K1XX", raw: "PSK31"), ft8 = row("K2XX", raw: "FT8"), cw = row("K3XX", raw: "CW")
        let s = try score([row("W1AW"), psk, ft8, cw])
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertEqual(s.invalidRowIDs, [psk.id, ft8.id, cw.id])
        XCTAssertEqual(s.multiplierCount, 1, "an invalid row earns no prefix")
    }

    // MARK: Exchange

    /// "RST report plus a progressive contact serial number starting with 001
    /// for the first contact."
    func testEveryoneSendsAReportAndASerialNumber() throws {
        let c = try contest()
        XCTAssertEqual(c.sides.map(\.id), ["all"])
        XCTAssertEqual(c.exchange.map(\.id), ["rst", "serial"])
        XCTAssertEqual(c.exchange.map(\.kind), [.rst, .serial])
        XCTAssertNil(c.pairing)

        let form = ContestEntryForm(contest: c, sideID: "all")
        XCTAssertTrue(form.sendsSerial)
        XCTAssertEqual(form.sentTemplate, "{RST} {SERIAL}")
        var mine = log(rows: [])
        XCTAssertEqual(form.missingSent(log: mine), [])
        XCTAssertEqual(mine.nextSerial, 1)
        mine.qsos = [row("W1AW"), row("DL1AA")]
        XCTAssertEqual(mine.nextSerial, 3)

        let read = form.read(call: "DL1AA", values: ["serial": "428"])
        XCTAssertEqual(read.status, .valid)
        XCTAssertEqual(read.rcvd["serial"], "428")
    }

    /// The number goes out twice in RTTY, as in the other serial contests.
    func testTheRTTYMessagesSendTheNumberTwice() {
        let d = LogDocument.defaultRTTYMessages(contestID: "cqwpxrtty", sideID: "all")
        XCTAssertEqual(d.run[1], "{CALL} {RST} {SERIAL} {SERIAL}")
        XCTAssertEqual(d.searchPounce[1], "TU {RST} {SERIAL} {SERIAL}")
    }

    /// The sponsor's page names no CQ, so the word is the app's default.
    func testNoCQWordIsClaimedForTheSponsor() throws { XCTAssertNil(try contest().cqLabel) }

    /// KNOWN LIMITATION 1, pinned: a received number is never required, in
    /// any contest. When that changes this fails and the caveat goes.
    func testARowWithoutItsNumberStillScoresKnownLimitation1() throws {
        let s = try score([row("DL1AA", serial: nil)])
        XCTAssertEqual(s.validQSOs, 1, "the sponsor would remove this contact")
        XCTAssertEqual(s.qsoPoints, 3)
    }

    // MARK: Points

    /// V.B.1–3, every cell, from Texas: Germany is another continent, Canada
    /// and Alaska other countries on this one, Connecticut the same country.
    func testThePointsTable() throws {
        let high: [Band] = [.m20, .m15, .m10], low: [Band] = [.m80, .m40]
        for (call, onHigh, onLow) in [("DL1AA", 3, 6), ("KH6AA", 3, 6), ("VE3AA", 2, 4), ("KL7AA", 2, 4),
                                      ("XE1AA", 2, 4), ("W1AW", 1, 2)] {
            for band in high { XCTAssertEqual(try score([row(call, band: band)]).qsoPoints, onHigh, "\(call) \(band)") }
            for band in low { XCTAssertEqual(try score([row(call, band: band)]).qsoPoints, onLow, "\(call) \(band)") }
        }
    }

    /// "Different-country contacts within any continent (not just North
    /// America) get 2 or 4 points" — unlike WPX SSB/CW's 1 and 2.
    func testDifferentCountriesInEuropePayTheSameAsInNorthAmerica() throws {
        XCTAssertEqual(try score([row("F5AA")], call: "DL1AA").qsoPoints, 2)
        XCTAssertEqual(try score([row("F5AA", band: .m40)], call: "DL1AA").qsoPoints, 4)
        XCTAssertEqual(try score([row("DL2BB", band: .m40)], call: "DL1AA").qsoPoints, 2)
    }

    /// OPEN QUESTION 2, pinned: Sicily is its own country to an Italian
    /// entrant, and a callsign cty does not know pays the least.
    func testOpenQuestionWhatACountryIs() throws {
        XCTAssertEqual(try score([row("IT9AA")], call: "I2AA").qsoPoints, 2)
        XCTAssertNil(CTYTable.shared?.match(callsign: "Q1QQ"))
        XCTAssertEqual(try score([row("Q1QQ")]).qsoPoints, 1)
        XCTAssertEqual(try score([row("Q1QQ", band: .m80)]).qsoPoints, 2)
    }

    // MARK: Multipliers

    /// "Each PREFIX is counted only once regardless of the band or number of
    /// times the same prefix is worked." — the 40 m row is the one a per-band
    /// count would fail.
    func testAPrefixCountsOnce() throws {
        XCTAssertEqual(try contest().multipliers.map(\.counting), [["all": .once]])
        let s = try score([row("N8AA"), row("N8BB"), row("N8AA", band: .m40), row("W8AA"), row("WD8AA")])
        XCTAssertEqual(s.validQSOs, 5)
        XCTAssertEqual(Set(s.multiplierKeys.map(\.value)), ["N8", "W8", "WD8"])
    }

    /// The sponsor's examples: "PA/N8BJQ would become PA0", "XEFTJW would
    /// count as XE0", and "/A, /E, /J, /P … do not count as prefixes".
    func testTheSponsorsPrefixExamples() throws {
        let s = try score([row("PA/N8BJQ"), row("XEFTJW"), row("HG19AA"), row("LY1000A"), row("W1AW/P"), row("K9AA/MM")])
        XCTAssertEqual(Set(s.multiplierKeys.map(\.value)), ["PA0", "XE0", "HG19", "LY1000", "W1", "K9"])
    }

    // MARK: Dupes and the score

    /// "A station may be worked once on each band for QSO point credit".
    func testAStationCountsOncePerBand() throws {
        let again = row("W1AW", serial: "9")
        let s = try score([row("W1AW", at: start), again, row("W1AW", band: .m40)])
        XCTAssertEqual(s.validQSOs, 2)
        XCTAssertEqual(s.dupeRowIDs, [again.id])
    }

    /// "The final score is the result of the total QSO points multiplied by
    /// the number of different prefixes worked."
    func testFinalScoreIsPointsTimesPrefixes() throws {
        let s = try score([row("DL1AA"), row("DL1AA", band: .m40), row("VE3AA"), row("W1AW"), row("W1XX", band: .m80)])
        XCTAssertEqual(s.qsoPoints, 3 + 6 + 2 + 1 + 2)
        XCTAssertEqual(s.multiplierCount, 3)            // DL1 VE3 W1
        XCTAssertEqual(s.total, 14 * 3)
        XCTAssertEqual(s.bonusPoints, 0)
    }

    /// KNOWN LIMITATION 2, pinned: "Only contacts made on the band specified
    /// in the Cabrillo header will be considered for scoring purposes."
    func testASingleBandEntryStillCountsEveryBandKnownLimitation2() throws {
        let rows = [row("DL1AA", band: .m20), row("W1AW", band: .m40)]
        let s = try score(rows) { $0.station.categoryBand = "20M" }
        XCTAssertEqual(s.validQSOs, 2, "the sponsor would count one")
        let file = CabrilloExporter.export(log: log(rows: rows) { $0.station.categoryBand = "20M" },
                                           contest: try contest(), score: s)
        XCTAssertTrue(file.contains("\nCATEGORY-BAND: 20M\n"))
        XCTAssertEqual(file.components(separatedBy: "\nQSO: ").count - 1, 2, "all contacts made stay in the log")
    }

    // MARK: Operating time

    /// "Single Operator stations may operate 30 of the 48 hours – off times
    /// must be a minimum of 60 minutes during which no QSO is logged."
    func testThirtyHoursForSingleOperators() throws {
        XCTAssertEqual(try contest().operatingTime,
                       OperatingTimeRule(maxMinutes: 30 * 60, minOffMinutes: 60, appliesTo: ["operator": "SINGLE-OP"]))
        // A contact every 30 minutes for all 48 hours, and no break.
        let rows = (0..<96).map { n in
            row("K\(n % 10)A\(Character(UnicodeScalar(65 + n / 10)!))", at: start.addingTimeInterval(Double(n) * 1800))
        }
        let single = try score(rows)
        XCTAssertEqual(single.operatedMinutes, 30 * 60)
        XCTAssertEqual(single.validQSOs, 61, "0000 Saturday to 0600 Sunday, both ends")
        XCTAssertEqual(single.outOfTimeRowIDs.count, 96 - 61)
        let multi = try score(rows) { $0.station.categoryOperator = .multiOp }
        XCTAssertEqual(multi.validQSOs, 96, "Multi-operator stations may operate the full 48 hours.")
    }

    func testABreakIsSixtyEmptyMinutes() throws {
        let nine = utc("2027-02-13T09:00:00Z")
        XCTAssertEqual(try score([row("W1AW", at: nine), row("W2AW", at: nine.addingTimeInterval(3660))]).offMinutes, 60)
        XCTAssertEqual(try score([row("W1AW", at: nine), row("W2AW", at: nine.addingTimeInterval(3600))]).offMinutes, 0)
    }

    // MARK: Schedule

    /// "February 13 - 14, 2027 / Starts: 0000 GMT Saturday / Ends: 2359 GMT
    /// Sunday / Contest is always second full weekend of February."
    func testScheduleIsTheSecondFullWeekendOfFebruary2027() throws {
        let windows = try XCTUnwrap(try contest().schedule)
        XCTAssertEqual(windows.count, 1)
        XCTAssertEqual(windows[0].start, start)
        XCTAssertEqual(windows[0].end, utc("2027-02-15T00:00:00Z"), "2359 is the whole of that minute")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        XCTAssertEqual(calendar.component(.weekday, from: windows[0].start), 7, "Saturday")
    }

    // MARK: Cabrillo and categories

    /// The first two QSO lines of the sponsor's sample log.
    func testTheSponsorsSampleLines() throws {
        let c = try contest()
        for (line, call, sent, rcvd, time) in [
            ("QSO: 7044 RY 2009-02-14 0002 NP3U 599 1 VE1SK 599 001 0", "VE1SK", "1", "001", "2009-02-14T00:02:00Z"),
            ("QSO: 7044 RY 2009-02-14 0003 NP3U 599 2 HB9DHG 599 002 0", "HB9DHG", "2", "002", "2009-02-14T00:03:00Z"),
        ] {
            var q = row(call, serial: rcvd, band: .m40, at: utc(time), freq: 7_044)
            q.sent["serial"] = sent
            XCTAssertEqual(Self.fields(CabrilloExporter.qsoLine(q, myCall: "NP3U", contest: c, side: "all")),
                           Self.fields(line))
        }
    }

    /// "The contest name in the log is CONTEST: CQ-WPX-RTTY This is the only
    /// name that is accepted." "U.S. stations must indicate the station
    /// location in the CABRILLO header".
    func testCabrilloHeader() throws {
        let c = try contest()
        var mine = log(rows: [row("DL1AA")]) { $0.station.categoryOverlay = "TB-WIRES" }
        let s = ScoreEngine.score(log: mine, contest: c)
        XCTAssertTrue(CabrilloExporter.export(log: mine, contest: c, score: s).contains("\nLOCATION: DX\n"),
                      "no section given yet")
        mine.sentExchange["section"] = ["NTX"]
        let file = CabrilloExporter.export(log: mine, contest: c, score: s)
        for line in ["CONTEST: CQ-WPX-RTTY", "LOCATION: NTX", "CATEGORY-MODE: RTTY", "CATEGORY-BAND: ALL",
                     "CATEGORY-TRANSMITTER: ONE", "CATEGORY-OVERLAY: TB-WIRES", "CLAIMED-SCORE: \(s.total)"] {
            XCTAssertTrue(file.contains("\n\(line)\n"), line)
        }
    }

    func testCategories() throws {
        let c = try contest().categories
        XCTAssertEqual(c.allowedOperators, ["SINGLE-OP", "MULTI-OP", "CHECKLOG"])
        XCTAssertEqual(c.allowedAssisted, ["NON-ASSISTED", "ASSISTED"])
        XCTAssertEqual(c.allowedPowers, ["HIGH", "LOW", "QRP"])
        XCTAssertEqual(c.allowedBands, ["ALL", "80M", "40M", "20M", "15M", "10M"])
        XCTAssertEqual(c.allowedOverlays, ["TB-WIRES", "ROOKIE", "CLASSIC", "YOUTH"])
        XCTAssertEqual(c.allowedTransmitters, ["ONE"], "the others number each band separately")
        XCTAssertEqual(c.allowedStations, ["FIXED"])
    }
}
