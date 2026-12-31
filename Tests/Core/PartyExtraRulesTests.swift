import XCTest
@testable import QSOPartyLogger

/// The rule shapes a mode-keyed points table and an on-the-air bonus cannot
/// say: points by who, where or with what power, and bonuses paid for how a
/// log is sent, when a contact was made, or what the operator declares.
final class PartyExtraRulesTests: XCTestCase {

    private func party(_ extra: String = "", bonuses: String = "", bands: String = #""80m","40m","20m","6m""#) throws -> PartyDefinition {
        try PartyCatalog.decode(Data(#"""
        {"schemaVersion":1,"id":"tst","name":"Test","cabrilloContest":"TST","homeState":"KS","countyAbbrLength":3,
         "validBands":[\#(bands)],"points":{"phone":1,"cw":2,"digital":2},"dupeScope":"bandMode",\#(extra)
         "multipliers":{"inState":{"classes":["county"],"homeStateCountsViaCounty":false,"countScope":"once"},
                        "outState":{"classes":["county"],"homeStateCountsViaCounty":false,"countScope":"once"}},
         "bonuses":[\#(bonuses)],"counties":[{"abbr":"ALL","name":"Allen"},{"abbr":"BAR","name":"Barton"}]}
        """#.utf8))
    }

    /// 2026-10-17 14:00 UTC, a Saturday.
    private let start = Date(timeIntervalSince1970: 1_792_245_600)
    private func qso(_ call: String, _ mode: String = "SSB", _ band: Band = .m20, from: String = "TX", to: String = "ALL",
                     hours: Double = 0) -> QSO {
        QSO(timestampUTC: start.addingTimeInterval(hours * 3600), call: call, band: band, modeClass: .classify(rawMode: mode),
            rawMode: mode, rstSent: "59", rstRcvd: "59", myLoc: from, theirLoc: to)
    }
    private func score(_ p: PartyDefinition, _ rows: [QSO], inside: Bool = false,
                       _ edit: (inout ContestLog) -> Void = { _ in }) -> ScoreEngine.ScoreBreakdown {
        var log = ContestLog(partyID: "tst", myLocation: inside ? .inState(counties: ["ALL"]) : .outOfState(location: "TX"))
        log.qsos = rows
        edit(&log)
        return ScoreEngine.score(log: log, party: p)
    }

    // MARK: Points

    func testAPointRuleComesBeforeTheTableAndTheTableTakesTheRest() throws {
        let p = try party(#""pointRules":[{"when":[{"callsign":["W0AAA"]}],"points":10}],"#)
        XCTAssertEqual(score(p, [qso("W0AAA"), qso("W0BBB"), qso("W0BBB", "CW")]).qsoPoints, 13)
    }

    func testPointsByTheEntrantsPower() throws {
        let p = try party(#""pointRules":[{"when":[{"entrantPower":["QRP"]}],"points":5}],"#)
        XCTAssertEqual(score(p, [qso("W0AAA"), qso("W0AAA", "CW")]) { $0.station.categoryPower = .qrp }.qsoPoints, 10)
        XCTAssertEqual(score(p, [qso("W0AAA"), qso("W0AAA", "CW")]) { $0.station.categoryPower = .low }.qsoPoints, 3)
    }

    func testPointsByTheWorkedCallsSuffixOnlyInsideTheState() throws {
        let p = try party(#""pointRules":[{"when":[{"callSuffix":["M","R"],"workedSide":["inside"]}],"points":3}],"#)
        let rows = [qso("W0AAA/M"), qso("W0AAA/r", "CW"), qso("W0AAA"), qso("N5AAA/M", from: "ALL", to: "TX")]
        XCTAssertEqual(score(p, rows, inside: true).qsoPoints, 3 + 3 + 1 + 1)
    }

    func testAPointRuleNamingAnUnknownSideIsRefused() {
        XCTAssertThrowsError(try party(#""pointRules":[{"when":[{"side":["nowhere"]}],"points":3}],"#))
    }

    // MARK: Bonuses

    func testASubmissionBonusNeedsALogWorthSubmitting() throws {
        let p = try party(bonuses: #"{"type":"submission","points":50}"#)
        XCTAssertEqual(score(p, [qso("W0AAA")]).bonusPoints, 50)
        XCTAssertEqual(score(p, []).bonusPoints, 0)
    }

    func testAnHoursBonusPaysOnItsBandsInsideItsHoursUpToItsMost() throws {
        let p = try party(bonuses: #"{"type":"hoursOfDay","bands":["40m","80m"],"fromUTC":"1400","toUTC":"2000","points":1,"max":3}"#)
        XCTAssertEqual(score(p, [qso("W0A", "SSB", .m40), qso("W0B", "SSB", .m20), qso("W0C", "SSB", .m80, hours: 6)]).bonusPoints, 2)
        XCTAssertEqual(score(p, [qso("W0A", "SSB", .m40, hours: 6.1)]).bonusPoints, 0)
        XCTAssertEqual(score(p, (0..<5).map { qso("W0A\($0)", "SSB", .m40) }).bonusPoints, 3)
    }

    func testAnActivationCanCountDifferentStationsAndLeaveOutHome() throws {
        func bonus(_ extra: String) throws -> PartyDefinition {
            try party(bonuses: #"{"type":"activatedCountyCount","minQSOs":2,"points":300\#(extra)}"#)
        }
        let sameTwice = [qso("W0A", from: "ALL"), qso("W0A", "CW", from: "ALL")]
        let mobile: (inout ContestLog) -> Void = { $0.station.categoryStation = .mobile }
        XCTAssertEqual(score(try bonus(""), sameTwice, inside: true, mobile).bonusPoints, 300)
        XCTAssertEqual(score(try bonus(#","countUnit":"stations""#), sameTwice, inside: true, mobile).bonusPoints, 0)
        XCTAssertEqual(score(try bonus(#","countUnit":"stations""#), [qso("W0A", from: "ALL"), qso("W0B", from: "ALL")],
                             inside: true, mobile).bonusPoints, 300)
        let away = try bonus(#","excludesHomeCounty":true"#)
        XCTAssertEqual(score(away, sameTwice, inside: true) { mobile(&$0); $0.station.county = "all" }.bonusPoints, 0)
        XCTAssertEqual(score(away, sameTwice, inside: true) { mobile(&$0); $0.station.county = "Allen" }.bonusPoints, 0)
        XCTAssertEqual(score(away, sameTwice, inside: true) { mobile(&$0); $0.station.county = "BAR" }.bonusPoints, 300)
    }

    /// Idaho pays 500 for some counties and 1000 for others, off a list.
    func testAnActivationCanPayForListedCountiesOnly() throws {
        let p = try party(bonuses: #"{"type":"activatedCountyCount","minQSOs":1,"points":500,"counties":["ALL"],"categories":["FIXED"]},{"type":"activatedCountyCount","minQSOs":1,"points":1000,"counties":["BAR"],"categories":["FIXED"]}"#)
        XCTAssertEqual(score(p, [qso("W0A", from: "ALL")], inside: true).bonusPoints, 500)
        XCTAssertEqual(score(p, [qso("W0A", from: "BAR"), qso("W0A", from: "ALL")], inside: true).bonusPoints, 1500)
        XCTAssertEqual(score(p, [qso("W0A", from: "BUT")], inside: true).bonusPoints, 0)
    }

    func testABonusStationCanPayBelowFiftyMegahertzOnly() throws {
        let p = try party(bonuses: #"{"type":"workStation","call":"W9FK","points":100,"scope":"perHFBandMode"}"#)
        XCTAssertEqual(score(p, [qso("W9FK"), qso("W9FK", "CW"), qso("W9FK", "SSB", .m6)]).bonusPoints, 200)
    }

    func testAGridBonusMultipliesThePointsMadeInTheGrid() throws {
        let p = try party(bonuses: #"{"type":"operatingGrid","grids":["DN91CE"],"factor":5}"#)
        XCTAssertEqual(score(p, [qso("W0A"), qso("W0B", "CW")]) { $0.station.gridLocator = "dn91ce" }.bonusPoints, 15)
        XCTAssertEqual(score(p, [qso("W0A")]) { $0.station.gridLocator = "DN91" }.bonusPoints, 0)
    }

    func testEveryNewBonusSurvivesEncoding() throws {
        for json in [#"{"type":"submission","points":50}"#,
                     #"{"type":"hoursOfDay","bands":["40m"],"fromUTC":"1400","toUTC":"2000","points":1,"max":3}"#,
                     #"{"type":"operatingGrid","grids":["DN91CE"],"factor":5}"#,
                     #"{"type":"activatedCountyCount","minQSOs":3,"points":300,"countUnit":"stations","excludesHomeCounty":true,"counties":["ALL"]}"#] {
            let bonus = try XCTUnwrap(try party(bonuses: json).bonuses.first)
            XCTAssertEqual(try JSONDecoder().decode(BonusRule.self, from: JSONEncoder().encode(bonus)), bonus)
        }
    }

    // MARK: Declared

    func testADeclaredItemPaysAsABonusOrAsQSOPoints() throws {
        let p = try party(#""declaredBonuses":[{"id":"stream","label":"Live streaming","points":500},{"id":"sat","label":"Satellite contacts","points":0,"perCount":{"label":"contacts","max":999},"qsoPoints":4}],"#)
        XCTAssertEqual(PartyLowering.lowered(p).scoreFactors?.declaredBonuses.map(\.id), ["stream", "sat"])
        let s = score(p, [qso("W0A")]) { $0.declaredBonuses = ["stream": 1, "sat": 3] }
        XCTAssertEqual([s.qsoPoints, s.bonusPoints, s.total], [13, 500, 513])
    }
}
