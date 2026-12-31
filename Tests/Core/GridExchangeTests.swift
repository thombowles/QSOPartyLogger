import XCTest
@testable import QSOPartyLogger

/// FT8 and FT4 send a grid square where every other mode sends a county or a
/// state, and a sponsor who runs them counts grids; club stations that are
/// multipliers by their call; bands open to some modes only; and a mobile
/// whose score is the sum of what each county made.
final class GridExchangeTests: XCTestCase {

    private func party(classesIn: String = #""county","state","dx","grid","club""#, share: String = #","gridShare":{"per":3}"#,
                       homeGrids: String = #""EM41","EM42""#, extra: String = "", scope: String = "once") throws -> PartyDefinition {
        try PartyCatalog.decode(Data(#"""
        {"schemaVersion":1,"id":"tst","name":"Test","cabrilloContest":"TST","homeState":"MS","countyAbbrLength":3,"dxStyle":"prefix",
         "validBands":["40m","30m","20m"],"points":{"phone":1,"cw":2,"digital":2},"dupeScope":"bandMode",
         "outStateWorksHomeStationsOnly":true,"maxSimultaneousCounties":2,
         "gridExchange":{"rawModes":["FT8","FT4"],"homeGrids":[\#(homeGrids)]},"multiplierStations":["W1NVT"],\#(extra)
         "multipliers":{"inState":{"classes":[\#(classesIn)],"homeStateCountsViaCounty":false,"countScope":"\#(scope)","dxCountsEntities":true\#(share)},
                        "outState":{"classes":["county","grid","club"],"homeStateCountsViaCounty":false,"countScope":"\#(scope)"}},
         "bonuses":[],"counties":[{"abbr":"ALL","name":"Allen"},{"abbr":"BAR","name":"Barton"}]}
        """#.utf8))
    }

    private let start = Date(timeIntervalSince1970: 1_792_245_600)
    private func qso(_ call: String, _ mode: String = "SSB", _ band: Band = .m20, from: String = "TX", to: String = "",
                     grid: String? = nil, minute: Double = 0) -> QSO {
        var q = QSO(timestampUTC: start.addingTimeInterval(minute * 60), call: call, band: band, modeClass: .classify(rawMode: mode),
                    rawMode: mode, rstSent: "59", rstRcvd: "59", myLoc: from, theirLoc: to)
        if let grid { q.rcvd[ExchangeElementID.grid] = grid }
        return q
    }
    private func log(_ rows: [QSO], inside: Bool = false, _ edit: (inout ContestLog) -> Void = { _ in }) -> ContestLog {
        var log = ContestLog(partyID: "tst", myLocation: inside ? .inState(counties: ["ALL"]) : .outOfState(location: "TX"))
        log.qsos = rows
        edit(&log)
        return log
    }
    private func score(_ p: PartyDefinition, _ rows: [QSO], inside: Bool = false,
                       _ edit: (inout ContestLog) -> Void = { _ in }) -> ScoreEngine.ScoreBreakdown {
        ScoreEngine.score(log: log(rows, inside: inside, edit), party: p)
    }

    // MARK: Grids

    func testAnOutsideEntrantCountsEachHomeGridOnceAndNoOther() throws {
        let s = score(try party(), [qso("W5A", "FT8", grid: "EM42"), qso("W5B", "FT4", .m40, grid: "em42ab"),
                                    qso("W5C", "FT8", grid: "EM41"), qso("K1A", "FT8", grid: "FN42"),
                                    qso("W5D", to: "ALL")])
        XCTAssertEqual(s.workedValues(.grid), ["EM41", "EM42"])
        XCTAssertEqual(s.multiplierCount, 3)
        XCTAssertEqual(s.validQSOs, 4)
        XCTAssertEqual(s.outOfScopeCount, 1, "FN42 is not a Mississippi grid")
        XCTAssertEqual(s.qsoPoints, 7)
    }

    func testAHomeEntrantsGridsAreDividedAndRounded() throws {
        let grids = (0..<5).map { qso("K\($0)A", "FT8", from: "ALL", grid: "FN4\($0)") } + [qso("K9A", from: "ALL", to: "TX")]
        XCTAssertEqual(score(try party(), grids, inside: true).multiplierCount, 1 + 1, "5 grids, a third, rounded down")
        XCTAssertEqual(score(try party(share: #","gridShare":{"per":3,"roundsUp":true}"#), grids, inside: true).multiplierCount, 1 + 2)
        XCTAssertEqual(score(try party(share: ""), grids, inside: true).multiplierCount, 1 + 5)
        XCTAssertEqual(score(try party(), grids, inside: true).total, 11 * 2)
    }

    /// "An FT8 or FT4 contact cannot count for county multiplier credit."
    func testAGridModeContactGivesNoCountyOrState() throws {
        let s = score(try party(), [qso("W5A", "FT8", to: "ALL", grid: "EM42")])
        XCTAssertEqual(s.workedValues(.county), [])
        XCTAssertEqual(s.workedValues(.grid), ["EM42"])
        XCTAssertEqual(score(try party(), [qso("W5A", "RTTY", to: "ALL")]).workedValues(.county), ["ALL"])
    }

    /// Where the sponsor lists no grids, a grid cannot say a station is home.
    func testWithNoListAGridAloneIsNotAHomeStationAndACountyIs() throws {
        let p = try party(homeGrids: "")
        XCTAssertEqual(score(p, [qso("W5A", "FT8", grid: "EM42")]).validQSOs, 0)
        let s = score(p, [qso("W5A", "FT8", to: "ALL", grid: "EM42")])
        XCTAssertEqual([s.validQSOs, s.multiplierCount], [1, 1])
        XCTAssertEqual(score(p, [qso("W5A", "FT8", from: "ALL", grid: "EM42")], inside: true).validQSOs, 1)
    }

    func testTheEntryFieldTakesAGridOnlyInAGridMode() throws {
        let p = try party()
        func read(_ text: String, _ mode: String, inside: Bool = false) -> [String]? {
            try? ExchangeParser.parse(text, party: p, role: inside ? .inState : .outOfState, rawMode: mode).get().locations
        }
        XCTAssertEqual(read("em42", "FT8"), ["EM42"])
        XCTAssertEqual(read("EM42ab", "FT4"), ["EM42"])
        XCTAssertNil(read("EM42", "RTTY"))
        XCTAssertNil(read("FN42", "FT8"), "an outside entrant works home stations only")
        XCTAssertEqual(read("FN42", "FT8", inside: true), ["FN42"])
        XCTAssertEqual(read("ALL", "FT8"), ["ALL"])
        XCTAssertEqual(score(p, [qso("W5A", "FT8", to: "EM42")]).workedValues(.grid), ["EM42"], "a typed grid counts as well")
    }

    func testTheBadgeAndTheFileKnowTheGrid() throws {
        let p = try party(), contest = PartyLowering.lowered(p)
        XCTAssertTrue(ScoreEngine.wouldAddMultiplier(theirLocs: ["EM42"], band: .m20, modeClass: .digital, rawMode: "FT8",
                                                     log: log([]), party: p, call: "W5A"))
        XCTAssertFalse(ScoreEngine.wouldAddMultiplier(theirLocs: ["EM42"], band: .m20, modeClass: .digital, rawMode: "FT8",
                                                      log: log([qso("W5B", "FT8", grid: "EM42")]), party: p, call: "W5A"))
        let l = log([qso("W5A", "FT8", grid: "EM42")]) { $0.station.callsign = "K5ZZ"; $0.station.gridLocator = "EM12ab" }
        let text = CabrilloExporter.export(log: l, contest: contest, score: ScoreEngine.score(log: l, contest: contest))
        let line = try XCTUnwrap(text.components(separatedBy: "\n").first { $0.hasPrefix("QSO:") })
        XCTAssertEqual(line.split(separator: " ").suffix(6).map(String.init), ["K5ZZ", "59", "EM12", "W5A", "59", "EM42"])
        let typed = log([qso("W5A", "FT8", to: "EM42")])
        XCTAssertTrue(AdifExporter.export(log: typed, party: p).lowercased().contains("<gridsquare:4>em42"))
    }

    func testAnFT8ContactFromWSJTXEarnsCreditWithoutANotice() throws {
        let contest = PartyLowering.lowered(try party())
        XCTAssertNil(DigitalContact.notice(rawMode: "FT8", log: log([]), contest: contest, contestName: "Test"))
        XCTAssertNotNil(DigitalContact.notice(rawMode: "PSK31", log: log([]), contest: contest, contestName: "Test"))
        XCTAssertEqual(DigitalContact.status(call: "W5A", grid: "EM42", band: .m20, rawMode: "FT8", log: log([]), contest: contest,
                                             multiplierKeys: [], worked: { _ in false }), .neededMultiplier)
        XCTAssertEqual(DigitalContact.status(call: "K1A", grid: "FN42", band: .m20, rawMode: "FT8", log: log([]), contest: contest,
                                             multiplierKeys: [], worked: { _ in false }), .unworked)
    }

    // MARK: Club stations

    func testAClubStationIsAMultiplierByItsCallOncePerMode() throws {
        let s = score(try party(scope: "perMode"), [qso("W1NVT", to: "ALL"), qso("W1NVT", "SSB", .m40, to: "ALL"),
                                                     qso("W1NVT", "CW", to: "ALL"), qso("W1NVT", "FT8", grid: "EM42")])
        XCTAssertEqual(s.multiplierKeys.filter { $0.multClass == .club }.count, 3)
        XCTAssertEqual(s.multiplierCount, 3 + 2 + 1, "three club, a county on two modes, one grid")
    }

    // MARK: Bands for some modes

    func testABandOpenToFT8Alone() throws {
        let p = try party(extra: #""bandRawModes":{"30m":["FT8","FT4"]},"#)
        let s = score(p, [qso("W5A", "FT8", .m30, grid: "EM42"), qso("W5B", "CW", .m30, to: "ALL"), qso("W5C", "CW", .m20, to: "ALL")])
        XCTAssertEqual([s.validQSOs, s.outOfScopeCount], [2, 1])
    }

    // MARK: A score for each county

    func testAMobileScoresEachCountyByItselfAndAddsThem() throws {
        let p = try party(extra: #""scoresEachCounty":["MOBILE","PORTABLE"],"#)
        let rows = [qso("K1A", from: "ALL", to: "TX"), qso("K1B", from: "ALL", to: "CT", minute: 1),
                    qso("K1A", from: "BAR", to: "TX", minute: 2), qso("K1B", from: "BAR", to: "CT", minute: 3)]
        let fixed = score(p, rows, inside: true)
        XCTAssertEqual(fixed.total, 4 * 2)
        let mobile = score(p, rows, inside: true) { $0.station.categoryStation = .mobile }
        XCTAssertEqual(mobile.productByLocation, ["ALL": 4, "BAR": 4])
        XCTAssertEqual(mobile.total, 8)
        let lopsided = score(p, rows + [qso("K1C", "CW", from: "BAR", to: "TX", minute: 4)], inside: true) { $0.station.categoryStation = .mobile }
        XCTAssertEqual(lopsided.total, 2 * 2 + 4 * 2)
    }

    /// A state worked from the last county is new again in this one.
    func testAMultiplierIsNewInEachCounty() throws {
        let p = try party(extra: #""scoresEachCounty":["MOBILE"],"#)
        var l = log([qso("K1A", from: "ALL", to: "TX")], inside: true) { $0.station.categoryStation = .mobile }
        func isNew() -> Bool {
            ScoreEngine.wouldAddMultiplier(theirLocs: ["TX"], band: .m40, modeClass: .phone, log: l, party: p, call: "K1Z")
        }
        XCTAssertFalse(isNew())
        l.myLocation = .inState(counties: ["BAR"])
        XCTAssertTrue(isNew())
        let s = ScoreEngine.score(log: l, party: p)
        XCTAssertEqual(s.heldKeys(from: ["BAR"]), [])
        XCTAssertEqual(s.heldKeys(from: ["ALL"]).count, 1)
    }
}
