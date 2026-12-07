import XCTest
@testable import QSOPartyLogger

/// The exports of a contest that is its own exchange spec — the Cabrillo
/// header and QSO lines, and the ADIF fields — for the Sweepstakes, Field Day
/// and DX shapes, plus the wiring that decides whether a log has a Cabrillo
/// file at all. Every contest is built in the test (`OwnExchangeContests`);
/// what is pinned is how the exporters read an exchange spec, not any
/// sponsor's format. Party, POTA and special-event bytes are pinned by
/// `ExportByteIdentityTests` and its fixtures, which this work leaves alone.
final class ContestExportShapesTests: XCTestCase {
    typealias C = OwnExchangeContests

    private func line(_ parts: [String]) -> String { parts.joined(separator: " ") }
    private func call(_ text: String) -> String { text.padded(to: 13) }
    private func lines(_ text: String) -> [String] { text.components(separatedBy: "\n") }

    // MARK: Cabrillo — Sweepstakes shape

    private func sweepstakesLog() throws -> (ContestDefinition, ContestLog) {
        let c = try C.sweepstakes()
        let sent = ["prec": "A", "check": "71", "section": "NTX"]
        let rows = [
            C.row("W1AW", minute: 0, sent: sent.merging(["serial": "1"]) { $1 },
                  rcvd: ["serial": "12", "prec": "B", "check": "38", "section": "EMA"]),
            C.row("K5ZD", minute: 3, band: .m40, kHz: 7042, sent: sent.merging(["serial": "2"]) { $1 },
                  rcvd: ["serial": "140", "prec": "U", "check": "82", "section": "WMA"]),
        ]
        return (c, C.log(c, side: "all", sent: ["check": ["71"], "section": ["NTX"]], power: .low, rows: rows))
    }

    func testSweepstakesShapeCabrillo() throws {
        let (c, log) = try sweepstakesLog()
        let score = ScoreEngine.score(log: log, contest: c)
        let text = try XCTUnwrap(CabrilloExporter.export(log: log, party: nil, standalone: c, score: score))
        let out = lines(text)

        XCTAssertEqual(out.first, "START-OF-LOG: 3.0")
        XCTAssertTrue(out.contains("CONTEST: TEST-SS-CW"))
        XCTAssertTrue(out.contains("CALLSIGN: KE5CW"))
        XCTAssertTrue(out.contains("LOCATION: NTX"), "the sent section")
        XCTAssertTrue(out.contains("CATEGORY-MODE: CW"), "derived from the rows")
        XCTAssertTrue(out.contains("CATEGORY-POWER: LOW"))
        XCTAssertTrue(out.contains("CLAIMED-SCORE: \(score.total)"))
        XCTAssertEqual(score.total, 8, "2 QSOs × 2 points × 2 sections")
        XCTAssertEqual(out.dropLast().last, "END-OF-LOG:")

        XCTAssertEqual(out.filter { $0.hasPrefix("QSO:") }, [
            line(["QSO:", "14042", "CW", "2026-11-28", "0002", call("KE5CW"), "1   ", "A", call("KE5CW"), "71", "NTX",
                  call("W1AW"), "12  ", "B", call("W1AW"), "38", "EMA"]),
            line(["QSO:", " 7042", "CW", "2026-11-28", "0005", call("KE5CW"), "2   ", "A", call("KE5CW"), "71", "NTX",
                  call("K5ZD"), "140 ", "U", call("K5ZD"), "82", "WMA"]),
        ])
    }

    // MARK: Cabrillo — Field Day shape

    func testFieldDayShapeCabrillo() throws {
        let c = try C.fieldDay()
        let sent = ["class": "3A", "section": "NTX"]
        let rows = [
            C.row("W1AW", minute: 0, sent: sent, rcvd: ["class": "1H", "section": "EMA"]),
            C.row("K5ZD", minute: 2, mode: "SSB", kHz: 14250, sent: sent, rcvd: ["class": "12A", "section": "WMA"]),
        ]
        let log = C.log(c, side: "all", sent: ["class": ["3A"], "section": ["NTX"]], power: .low, rows: rows)
        let score = ScoreEngine.score(log: log, contest: c)
        let out = lines(try XCTUnwrap(CabrilloExporter.export(log: log, party: nil, standalone: c, score: score)))

        XCTAssertTrue(out.contains("CONTEST: TEST-FD"))
        XCTAssertTrue(out.contains("LOCATION: NTX"))
        XCTAssertTrue(out.contains("CATEGORY-MODE: MIXED"), "pinned by the spec")
        XCTAssertTrue(out.contains("CLAIMED-SCORE: 6"), "(2 CW + 1 phone) × the LOW power factor of 2")
        XCTAssertEqual(out.filter { $0.hasPrefix("QSO:") }, [
            line(["QSO:", "14042", "CW", "2026-11-28", "0002", call("KE5CW"), "3A ", "NTX", call("W1AW"), "1H ", "EMA"]),
            line(["QSO:", "14250", "PH", "2026-11-28", "0004", call("KE5CW"), "3A ", "NTX", call("K5ZD"), "12A", "WMA"]),
        ], "class then section — no report column where the exchange has none")
    }

    // MARK: Cabrillo — DX shape

    func testDXShapeCabrilloFromEachSide() throws {
        let c = try C.dx()
        var home = C.log(c, side: "na", sent: ["qth": ["TX"]], rows: [
            C.row("DL1AA", minute: 0, sent: ["rst": "599", "qth": "TX"], rcvd: ["rst": "599", "power": "100"]),
            C.row("JA1ABC", minute: 4, band: .m15, kHz: 21030, sent: ["rst": "599", "qth": "TX"], rcvd: ["rst": "579", "power": "KW"]),
        ])
        var out = lines(try XCTUnwrap(CabrilloExporter.export(
            log: home, party: nil, standalone: c, score: ScoreEngine.score(log: home, contest: c))))
        XCTAssertTrue(out.contains("CONTEST: TEST-DX-CW"))
        XCTAssertTrue(out.contains("LOCATION: DX"),
                      "this entrant sends a state, not a section, and the profile holds none")
        XCTAssertTrue(out.contains("CLAIMED-SCORE: 12"), "2 QSOs × 3 points × 2 entities")
        XCTAssertEqual(out.filter { $0.hasPrefix("QSO:") }, [
            line(["QSO:", "14042", "CW", "2026-11-28", "0002", call("KE5CW"), "599", "TX    ", call("DL1AA"), "599", "100   "]),
            line(["QSO:", "21030", "CW", "2026-11-28", "0006", call("KE5CW"), "599", "TX    ", call("JA1ABC"), "579", "KW    "]),
        ])
        home.station.exchangeDefaults = ["section": "ntx"]
        XCTAssertEqual(CabrilloExporter.location(log: home, contest: c), "NTX", "the profile's section, where Setup asked for one")

        let away = C.log(c, call: "DL1QPL", side: "dx", sent: ["power": ["100"]], rows: [
            C.row("K1ABC", minute: 0, sent: ["rst": "599", "power": "100"], rcvd: ["rst": "599", "qth": "CT"]),
        ])
        out = lines(try XCTUnwrap(CabrilloExporter.export(
            log: away, party: nil, standalone: c, score: ScoreEngine.score(log: away, contest: c))))
        XCTAssertTrue(out.contains("LOCATION: DX"))
        XCTAssertEqual(out.filter { $0.hasPrefix("QSO:") }, [
            line(["QSO:", "14042", "CW", "2026-11-28", "0002", call("DL1QPL"), "599", "100   ", call("K1ABC"), "599", "CT    "]),
        ])
    }

    // MARK: Cabrillo — LOCATION by what the element is

    func testLocationReadsTheSentTokenWhateverTheElementIsCalled() throws {
        // `.section`, the element is `sect`.
        let oneSixty = try C.oneSixty()
        XCTAssertEqual(CabrilloExporter.location(log: C.log(oneSixty, side: "na", sent: ["sect": ["ntx"]]), contest: oneSixty), "NTX")
        XCTAssertEqual(CabrilloExporter.location(log: C.log(oneSixty, call: "DL1QPL", side: "dx"), contest: oneSixty), "DX",
                       "a side that sends no section")
        XCTAssertEqual(CabrilloExporter.location(log: C.log(oneSixty, side: "na", sent: ["sect": ["ZZZ"]]), contest: oneSixty), "DX",
                       "not a section: not written")

        // `.state`, the element is `qth` and there is no `location` element.
        let ten = try C.tenMeter()
        XCTAssertEqual(CabrilloExporter.location(log: C.log(ten, side: "na", sent: ["qth": ["TX"]]), contest: ten), "TX")
        XCTAssertEqual(CabrilloExporter.location(log: C.log(ten, call: "VE3ABC", side: "na", sent: ["qth": ["ON"]]), contest: ten), "ON")
        XCTAssertEqual(CabrilloExporter.location(log: C.log(ten, call: "DL1QPL", side: "dx"), contest: ten), "DX")
    }

    // MARK: Which logs have a Cabrillo file

    func testAStandaloneContestExportsOnlyWhereItsSpecSaysTheSponsorTakesOne() throws {
        let (ss, log) = try sweepstakesLog()
        let score = ScoreEngine.score(log: log, contest: ss)
        XCTAssertEqual(CabrilloExporter.submittedContest(party: nil, standalone: ss), ss)
        XCTAssertEqual(CabrilloExporter.export(log: log, party: nil, standalone: ss, score: score),
                       CabrilloExporter.export(log: log, contest: ss, score: score))

        let report = try C.reportOnly()
        XCTAssertNil(CabrilloExporter.submittedContest(party: nil, standalone: report))
        XCTAssertNil(CabrilloExporter.export(log: C.log(report, side: "all"), party: nil, standalone: report, score: .init()))
        XCTAssertNil(CabrilloExporter.submittedContest(party: nil, standalone: nil), "a log whose contest is not installed")
    }

    func testPOTAAndASpecialEventStillHaveNoCabrilloFile() throws {
        for id in ["pota", "specialevent"] {
            let contest = try XCTUnwrap(ContestCatalog.contest(id: id), id)
            XCTAssertNil(CabrilloExporter.submittedContest(party: nil, standalone: contest), id)
        }
    }

    func testAPartyExportsExactlyAsItsOwnOverloadDoes() throws {
        let ksqp = try XCTUnwrap(PartyCatalog.party(id: "ksqp"))
        var log = ContestLog(partyID: "ksqp", myLocation: .outOfState(location: "TX"))
        log.station.callsign = "KE5CW"
        log.qsos = [QSO(timestampUTC: C.start, call: "K0ABC", band: .m20, modeClass: .cw, rawMode: "CW", freqKHz: 14042,
                        rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: ksqp.counties[0].abbr)]
        let score = ScoreEngine.score(log: log, party: ksqp)
        XCTAssertEqual(CabrilloExporter.export(log: log, party: ksqp, standalone: nil, score: score),
                       CabrilloExporter.export(log: log, party: ksqp, score: score))
    }

    // MARK: ADIF — fields by what the element is

    func testTokenFieldsFollowTheOwningSet() {
        XCTAssertEqual(AdifExporter.tokenFields(ownedBy: "usStates")?.received, "state")
        XCTAssertEqual(AdifExporter.tokenFields(ownedBy: "usStates")?.sent, "my_state")
        XCTAssertEqual(AdifExporter.tokenFields(ownedBy: "provinces")?.received, "state",
                       "ADIF 3.1.4 STATE: the primary administrative subdivision, a VE province included")
        XCTAssertEqual(AdifExporter.tokenFields(ownedBy: "provinces")?.sent, "my_state")
        XCTAssertEqual(AdifExporter.tokenFields(ownedBy: "sections")?.received, "arrl_sect")
        XCTAssertEqual(AdifExporter.tokenFields(ownedBy: "sections")?.sent, "my_arrl_sect")
        XCTAssertNil(AdifExporter.tokenFields(ownedBy: "dxccPrefix"))
        XCTAssertNil(AdifExporter.tokenFields(ownedBy: "dxToken"))
        XCTAssertNil(AdifExporter.tokenFields(ownedBy: "counties"), "a contest's own list has no ADIF field")
    }

    func testDXShapeAdifFromTheDomesticSide() throws {
        let c = try C.dx()
        let log = C.log(c, side: "na", sent: ["qth": ["TX"]], rows: [
            C.row("DL1AA", minute: 0, sent: ["rst": "599", "qth": "TX"], rcvd: ["rst": "579", "power": "100"]),
            C.row("JA1ABC", minute: 4, band: .m15, kHz: 21030, sent: ["rst": "599", "qth": "TX"], rcvd: ["rst": "599", "power": "KW"]),
        ])
        let records = AdifExporter.export(log: log, contest: c).components(separatedBy: "<eor>\n")
        let dl = try XCTUnwrap(records.first { $0.contains("<call:5>DL1AA") })
        for field in ["<rst_sent:3>599", "<rst_rcvd:3>579", "<my_state:2>TX", "<rx_pwr:3>100", "<dxcc:3>230", "<cont:2>EU",
                      "<contest_id:10>TEST-DX-CW", "<station_callsign:5>KE5CW"] {
            XCTAssertTrue(dl.contains(field), field)
        }
        XCTAssertFalse(dl.contains("stx_string"), "no party location element")
        XCTAssertFalse(dl.contains("<state:"), "a DX station sends no state")
        let ja = try XCTUnwrap(records.first { $0.contains("<call:6>JA1ABC") })
        XCTAssertFalse(ja.contains("rx_pwr"), "KW is not a number of watts")
        XCTAssertTrue(ja.contains("<my_state:2>TX"))
    }

    func testDXShapeAdifFromTheDXSideWritesStatesAndProvincesAsState() throws {
        let c = try C.dx()
        let log = C.log(c, call: "DL1QPL", side: "dx", sent: ["power": ["100"]], rows: [
            C.row("K1ABC", minute: 0, sent: ["rst": "599", "power": "100"], rcvd: ["rst": "599", "qth": "CT"]),
            C.row("VE3ABC", minute: 2, sent: ["rst": "599", "power": "100"], rcvd: ["rst": "599", "qth": "ON"]),
        ])
        let adif = AdifExporter.export(log: log, contest: c)
        let records = adif.components(separatedBy: "<eor>\n")
        let k1 = try XCTUnwrap(records.first { $0.contains("<call:5>K1ABC") })
        XCTAssertTrue(k1.contains("<state:2>CT"))
        XCTAssertTrue(k1.contains("<tx_pwr:3>100"))
        XCTAssertFalse(k1.contains("my_state"), "this side sends no state")
        let ve = try XCTUnwrap(records.first { $0.contains("<call:6>VE3ABC") })
        XCTAssertTrue(ve.contains("<state:2>ON"))
        XCTAssertFalse(adif.lowercased().contains("ve_prov"))
    }

    func testTenMeterShapeAdifCarriesTheNumberEachWay() throws {
        let c = try C.tenMeter()
        let home = C.log(c, side: "na", sent: ["qth": ["TX"]], rows: [
            C.row("DL1AA", minute: 0, band: .m10, kHz: 28030, sent: ["rst": "599", "qth": "TX"], rcvd: ["rst": "599", "serial": "12"]),
            C.row("K1ABC", minute: 1, band: .m10, kHz: 28030, sent: ["rst": "599", "qth": "TX"], rcvd: ["rst": "599", "qth": "CT"]),
        ])
        let records = AdifExporter.export(log: home, contest: c).components(separatedBy: "<eor>\n")
        XCTAssertTrue(try XCTUnwrap(records.first { $0.contains("DL1AA") }).contains("<srx:2>12"))
        XCTAssertTrue(try XCTUnwrap(records.first { $0.contains("K1ABC") }).contains("<state:2>CT"))

        let away = C.log(c, call: "DL1QPL", side: "dx", rows: [
            C.row("K1ABC", minute: 0, band: .m10, kHz: 28030, sent: ["rst": "599", "serial": "7"], rcvd: ["rst": "599", "qth": "CT"]),
        ])
        XCTAssertTrue(AdifExporter.export(log: away, contest: c).contains("<stx:1>7"))
    }

    func testOneSixtyShapeAdifWritesTheSectionWhateverTheElementIsCalled() throws {
        let c = try C.oneSixty()
        let log = C.log(c, side: "na", sent: ["sect": ["NTX"]], rows: [
            C.row("K1ABC", minute: 0, band: .m160, kHz: 1820, sent: ["rst": "599", "sect": "NTX"], rcvd: ["rst": "599", "sect": "EMA"]),
            C.row("DL1AA", minute: 1, band: .m160, kHz: 1822, sent: ["rst": "599", "sect": "NTX"], rcvd: ["rst": "599"]),
        ])
        let records = AdifExporter.export(log: log, contest: c).components(separatedBy: "<eor>\n")
        let k1 = try XCTUnwrap(records.first { $0.contains("K1ABC") })
        XCTAssertTrue(k1.contains("<arrl_sect:3>EMA"))
        XCTAssertTrue(k1.contains("<my_arrl_sect:3>NTX"))
        let dl = try XCTUnwrap(records.first { $0.contains("DL1AA") })
        XCTAssertFalse(dl.contains("<arrl_sect"), "DX sends a report alone")
        XCTAssertTrue(dl.contains("<my_arrl_sect:3>NTX"))
    }

    func testSweepstakesShapeAdif() throws {
        let (c, log) = try sweepstakesLog()
        let adif = AdifExporter.export(log: log, contest: c)
        let w1 = try XCTUnwrap(adif.components(separatedBy: "<eor>\n").first { $0.contains("<call:4>W1AW") })
        for field in ["<stx:1>1", "<srx:2>12", "<precedence:1>B", "<check:2>38", "<arrl_sect:3>EMA", "<my_arrl_sect:3>NTX",
                      "<contest_id:10>TEST-SS-CW"] {
            XCTAssertTrue(w1.contains(field), field)
        }
        XCTAssertFalse(adif.contains("rst_"), "Sweepstakes exchanges no report, and the rows hold none")
        XCTAssertFalse(adif.contains("<state:"))
        XCTAssertEqual(w1.components(separatedBy: "<arrl_sect:").count - 1, 1, "written once")
    }

    func testFieldDayShapeAdif() throws {
        let c = try C.fieldDay()
        let log = C.log(c, side: "all", sent: ["class": ["3A"], "section": ["NTX"]], rows: [
            C.row("W1AW", sent: ["class": "3A", "section": "NTX"], rcvd: ["class": "1H", "section": "EMA"]),
        ])
        let adif = AdifExporter.export(log: log, contest: c)
        for field in ["<class:2>1H", "<arrl_sect:3>EMA", "<my_arrl_sect:3>NTX", "<contest_id:7>TEST-FD"] {
            XCTAssertTrue(adif.contains(field), field)
        }
    }

    func testAReportOrANumberUnderAnotherIDIsStillWrittenByKind() throws {
        let c = ContestDefinition(
            id: "t-ids", name: "T", family: .dx, bands: [.m20], modeClasses: [.cw], sides: C.oneSide,
            exchange: [ExchangeElement(id: "rs", kind: .rst, sentBy: ["all": .init()]),
                       ExchangeElement(id: "nr", kind: .serial, sentBy: ["all": .init()])],
            multipliers: [], points: [PointRule(points: 1)], dupe: DupeRule(scope: .band),
            cabrillo: CabrilloSpec(contest: "T", location: .state))
        try c.validate()
        let log = C.log(c, side: "all", rows: [C.row("W1AW", sent: ["rs": "599", "nr": "4"], rcvd: ["rs": "579", "nr": "31"])])
        let adif = AdifExporter.export(log: log, contest: c)
        for field in ["<rst_sent:3>599", "<rst_rcvd:3>579", "<stx:1>4", "<srx:2>31"] {
            XCTAssertTrue(adif.contains(field), field)
        }
    }

    func testMyStateIsWrittenOnceWhenTheProfileAndTheExchangeBothNameIt() throws {
        let c = try C.tenMeter()
        var log = C.log(c, side: "na", sent: ["qth": ["TX"]], rows: [
            C.row("K1ABC", band: .m10, kHz: 28030, sent: ["rst": "599", "qth": "TX"], rcvd: ["rst": "599", "qth": "CT"]),
        ])
        log.station.exchangeDefaults = ["state": "TX"]
        let adif = AdifExporter.export(log: log, contest: c)
        XCTAssertEqual(adif.components(separatedBy: "<my_state:").count - 1, 1)
        XCTAssertEqual(adif.components(separatedBy: "<state:").count - 1, 1)
    }
}
