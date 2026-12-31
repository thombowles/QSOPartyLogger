import XCTest
@testable import QSOPartyLogger

/// Which contacts a contest gives credit for, and as what: its bands, the
/// band of a single-band entry, the time a contact that earns nothing still
/// spends, digital voice, stateside KG4 calls and stations at sea.
final class ContestCreditRulesTests: XCTestCase {

    private func contest(_ extra: String = "", element: String = "", points: String = #"{"points":1}"#,
                         wveMobiles: String = "", multipliers: String = "") throws -> ContestDefinition {
        try ContestDefinition.decode(Data(#"""
        {"schemaVersion":2,"id":"tst","name":"Test","family":"dx","bands":["80m","40m","20m"],\#(extra)
         "tokenSets":[{"id":"st","term":"state","termPlural":"states","tokens":[{"abbr":"VA"},{"abbr":"TX"}]},
                      {"id":"region","term":"ITU region","termPlural":"ITU regions","tokens":[{"abbr":"1"},{"abbr":"2"},{"abbr":"3"}]}],
         "sides":[{"id":"us","label":"US","predicate":{"kind":"dxccIn","codes":[291]},
                   "workedPredicate":{"kind":"dxccIn","codes":[291]\#(wveMobiles)}},
                  {"id":"dx","label":"DX","predicate":{"kind":"always"},"workedPredicate":{"kind":"always"}}],
         "exchange":[{"id":"rst","kind":"rst","sentBy":{"us":{},"dx":{}}},
                     {"id":"qth","kind":"token","label":"State","sentBy":{"us":{"sets":["st"]}},"fixed":true}\#(element)],
         "multipliers":[\#(multipliers)],
         "points":[\#(points)],"dupe":{"scope":"bandMode"},"cabrillo":{"contest":"TST","location":"section"}}
        """#.utf8))
    }

    private func qso(_ call: String, _ qth: String? = "TX", band: Band = .m20, mode: String = "CW", minute: Int = 0,
                     more: [String: String] = [:]) -> QSO {
        QSO(timestampUTC: Date(timeIntervalSince1970: 1_800_000_000 + Double(minute) * 60), call: call, band: band,
            modeClass: .classify(rawMode: mode), rawMode: mode, sent: ["rst": "599"],
            rcvd: QSO.compact(["rst": "599", "qth": qth ?? ""].merging(more) { $1 }))
    }
    private func log(_ rows: [QSO], side: String = "us", band: String? = nil) -> ContestLog {
        var log = ContestLog(partyID: "tst"); log.sideID = side
        log.station.callsign = "KE5CW"; log.station.categoryBand = band
        log.qsos = rows
        return log
    }

    // MARK: Bands

    func testABandTheContestDoesNotRunEarnsNothingOnlyWhereTheContestSaysSo() throws {
        let rows = [qso("W1AW"), qso("W1AW", band: .m30)]
        XCTAssertEqual(ScoreEngine.score(log: log(rows), contest: try contest()).qsoPoints, 2)
        let s = ScoreEngine.score(log: log(rows), contest: try contest(#""bandCredit":{"contestBandsOnly":true},"#))
        XCTAssertEqual([s.qsoPoints, s.outOfScopeCount], [1, 1])
    }

    func testASingleBandEntryScoresItsBandAndExportsEveryRow() throws {
        let c = try contest(#""bandCredit":{"entryBandOnly":true},"#), rows = [qso("W1AW"), qso("W1AW", band: .m40)]
        for (band, points) in [("20M", 1), ("ALL", 2), (nil, 2)] as [(String?, Int)] {
            let l = log(rows, band: band), s = ScoreEngine.score(log: l, contest: c)
            XCTAssertEqual(s.qsoPoints, points, band ?? "nil")
            XCTAssertEqual(CabrilloExporter.export(log: l, contest: c, score: s).components(separatedBy: "\nQSO:").count, 3)
        }
    }

    // MARK: Off time

    func testAContactThatEarnsNothingStillEndsABreak() throws {
        let c = try contest(#""operatingTime":{"maxMinutes":600,"minOffMinutes":30},"pairing":{"us":["us"],"dx":["us"]},"#)
        let s = ScoreEngine.score(log: log([qso("W1AW"), qso("DL1ABC", nil, minute: 20), qso("W2AW", minute: 40)]), contest: c)
        XCTAssertEqual([s.offMinutes, s.operatedMinutes, s.outOfTimeRowIDs.count, s.outOfScopeCount], [0, 40, 0, 1])
    }

    // MARK: Modes

    func testDigitalVoiceIsPhoneAndMCWIsCW() {
        for mode in ["DMR", "C4FM", "DSTAR", "FREEDV", "M17", "DIGITALVOICE", "dmr"] {
            XCTAssertEqual(ModeClass.classify(rawMode: mode), .phone, mode)
        }
        XCTAssertEqual(ModeClass.classify(rawMode: "MCW"), .cw)
        XCTAssertEqual(CabrilloExporter.cabrilloMode("DMR"), "PH")
        XCTAssertEqual(CabrilloExporter.cabrilloMode("MCW"), "CW")
    }

    // MARK: KG4

    func testOnlyKG4WithTwoLettersIsGuantanamo() throws {
        for (call, name) in [("KG4AA", "Guantanamo Bay"), ("KG4", "Guantanamo Bay"), ("W1AW/KG4", "Guantanamo Bay"), ("KG4ZZ/P", "Guantanamo Bay"),
                             ("KG4W", "United States"), ("KG4UKV", "United States"), ("KG4UKV/M", "United States")] {
            XCTAssertTrue(try XCTUnwrap(CTYTable.shared?.match(callsign: call)).entity.name.hasPrefix(name), "cty \(call)")
            XCTAssertTrue(try XCTUnwrap(DXCCTable.shared.entity(forCallsign: call)).name.hasPrefix(name), "dxcc \(call)")
        }
        XCTAssertTrue(DXCCTable.shared.isDomestic(callsign: "KG4UKV"))
    }

    // MARK: At sea

    private let mobiles = #","mobiles":{"suffixes":["MM","AM"],"element":"qth","sets":["st"]}"#

    func testAStationAtSeaIsDXWhateverItsCallUnlessItSendsAState() throws {
        let c = try contest(points: #"{"when":[{"workedSide":["dx"]}],"points":5},{"points":2}"#, wveMobiles: mobiles)
        XCTAssertEqual(ScoreEngine.score(log: log([qso("W1AW/MM", nil), qso("DL1AA/MM", nil)]), contest: c).qsoPoints, 10)
        XCTAssertEqual(ScoreEngine.score(log: log([qso("W1AW/AM", "VA"), qso("W2AW", "TX")]), contest: c).qsoPoints, 4)
        XCTAssertEqual(ScoreEngine.score(log: log([qso("W1AW", nil)]), contest: c).qsoPoints, 0, "a call on land still owes its state")
    }

    func testARegionFieldShowsOnlyForAStationAtSeaAndIsWrittenInTheFile() throws {
        let c = try contest(element: #",{"id":"region","kind":"token","label":"ITU region","sentBy":{"dx":{"sets":["region"]}},"required":false,"onlySuffix":["MM","AM"]}"#,
                            wveMobiles: mobiles)
        let form = ContestEntryForm(contest: c, sideID: "us")
        let region = try XCTUnwrap(form.fields.first { $0.id == "region" })
        XCTAssertTrue(form.shows(region, call: "w1aw/mm"))
        XCTAssertFalse(form.shows(region, call: "DL1AA"))
        XCTAssertTrue(form.shows(form.fields[0], call: "DL1AA"))
        let l = log([qso("W1AW/MM", nil, more: ["region": "2"])])
        XCTAssertTrue(CabrilloExporter.export(log: l, contest: c, score: .init()).contains(#" W1AW/MM       599        2"#),
                      CabrilloExporter.export(log: l, contest: c, score: .init()))
        XCTAssertTrue(ContestEntryForm.setupElements(contest: c, side: "dx").isEmpty, "nothing to set up for a station on land")
    }

    func testAResolverCanCountOnlyStationsAtSea() throws {
        let c = try contest(element: #",{"id":"nr","kind":"serial","label":"Nr","sentBy":{"dx":{}}}"#, wveMobiles: mobiles,
                            multipliers: #"{"id":"region","term":"ITU region","termPlural":"ITU regions","counting":{"us":"once"},"resolvers":[{"kind":"receivedToken","element":"nr","set":"region","onlySuffix":["MM"]}]}"#)
        let s = ScoreEngine.score(log: log([qso("DL1AA/MM", nil, more: ["nr": "1"]), qso("DL2AA", nil, more: ["nr": "2"]),
                                            qso("W1AW/MM", nil, more: ["nr": "3"])]), contest: c)
        XCTAssertEqual(s.workedValues(classID: "region"), ["1", "3"])
    }

    // MARK: A number in the location's place

    func testASideCanSendACountingNumberWhereTheOthersSendAState() throws {
        let c = try contest(element: #",{"id":"loc","kind":"token","label":"State or number","sentBy":{"us":{"sets":["st"]},"dx":{"sets":["memberNumber"],"countsUp":true}},"fixed":true}"#)
        let form = ContestEntryForm(contest: c, sideID: "dx")
        XCTAssertTrue(form.sendsSerial)
        XCTAssertTrue(ContestEntryForm.setupElements(contest: c, side: "dx").isEmpty)
        XCTAssertEqual(form.sentTemplate, "{RST} {SERIAL}")
        let sent = form.sent(log: log([], side: "dx"), rst: "599", serial: 7)
        XCTAssertEqual([sent["loc"], sent["serial"]], ["7", "7"])
        XCTAssertFalse(ContestEntryForm(contest: c, sideID: "us").sendsSerial)
    }

    // MARK: Claimed in Setup

    func testAClaimIsHeldToTheClassAndGOTAContactsAreMultiplied() throws {
        let c = try contest(#"""
        "scoreFactors":{"power":{"LOW":2},"declaredBonuses":[
          {"id":"public","label":"Public Location","points":100,"classes":["A","B","F"]},
          {"id":"power","label":"Emergency","points":100,"perCount":{"label":"transmitters","max":20,"heldToTransmitters":true}},
          {"id":"youth","label":"Youth","points":20,"perCount":{"label":"participants","max":5,"maxByClass":{"B":2}}},
          {"id":"gota","label":"GOTA CW","points":5,"qsoPoints":2,"perCount":{"label":"contacts","max":1000}}]},
        """#, element: #",{"id":"class","kind":"classToken","label":"Class","sentBy":{"us":{}},"fixed":true,"letters":["A","B","D"],"required":false}"#)
        func total(_ cls: String) -> [Int] {
            var l = log([qso("W1AW")]); l.sentExchange["class"] = [cls]
            l.declaredBonuses = ["public": 1, "power": 20, "youth": 5, "gota": 3]
            let s = ScoreEngine.score(log: l, contest: c)
            return [s.qsoPoints, s.bonusPoints]
        }
        XCTAssertEqual(total("3A"), [1 + 6, 100 + 300 + 100 + 15])
        XCTAssertEqual(total("2B"), [1 + 6, 100 + 200 + 40 + 15])
        XCTAssertEqual(total("1D"), [1 + 6, 0 + 100 + 100 + 15])
        XCTAssertEqual(total(""), [1 + 6, 100 + 2000 + 100 + 15], "no class yet: nothing is held back")
    }
}
