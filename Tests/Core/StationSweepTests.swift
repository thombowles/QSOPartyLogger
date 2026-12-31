import XCTest
@testable import QSOPartyLogger

/// Two bonus shapes on a synthetic party: `stationSweep`, a one-time bonus for
/// working every station on a list, and `activatedCountyCount.categories`, which
/// narrows the activation bonus to the categories a sponsor names.
final class StationSweepTests: XCTestCase {

    func party(_ bonus: String) throws -> PartyDefinition {
        try PartyCatalog.decode(Data("""
        {"schemaVersion":1,"id":"sw","name":"Sweep","cabrilloContest":"SW",
        "homeState":"KS","countyAbbrLength":3,"validBands":["40m","20m"],
        "points":{"phone":1,"cw":1,"digital":1},"dupeScope":"bandMode","allowedModes":["cw"],
        "multipliers":{
          "inState":{"classes":["county"],"homeStateCountsViaCounty":false,"countScope":"once"},
          "outState":{"classes":["county"],"homeStateCountsViaCounty":false,"countScope":"once"}},
        "bonuses":[\(bonus)],"counties":[{"abbr":"ALL","name":"Allen"}]}
        """.utf8))
    }

    let sweep = #"{"type":"stationSweep","calls":["N4H","N4I"],"points":200}"#

    var seq: TimeInterval = 0
    func qso(_ call: String, band: Band = .m20, my: String = "TX", their: String = "ALL") -> QSO {
        seq += 60
        return QSO(timestampUTC: Date(timeIntervalSince1970: 1_770_000_000 + seq), call: call, band: band, modeClass: .cw,
                   rawMode: "CW", rstSent: "599", rstRcvd: "599", myLoc: my, theirLoc: their)
    }

    func log(_ qsos: [QSO]) -> ContestLog {
        var log = ContestLog(partyID: "sw")
        log.myLocation = .outOfState(location: "TX")
        log.qsos = qsos
        return log
    }

    func testTheSweepPaysOnceWhenEveryStationIsWorked() throws {
        let p = try party(sweep)
        let short = log([qso("N4H"), qso("N4H", band: .m40), qso("W0X")])
        XCTAssertEqual(ScoreEngine.score(log: short, party: p).bonusPoints, 0, "one station twice is one station")
        XCTAssertEqual(ScoreEngine.stationsWorked(["N4H", "N4I"], log: short, party: p), ["N4H"])

        let all = log([qso("N4H"), qso("n4i"), qso("N4I", band: .m40)])
        XCTAssertEqual(ScoreEngine.score(log: all, party: p).bonusPoints, 200)
        XCTAssertEqual(ScoreEngine.stationsWorked(["N4H", "N4I"], log: all, party: p), ["N4H", "N4I"])
    }

    /// A contact that earns no credit reaches no sweep.
    func testAnUncreditedContactDoesNotCompleteIt() throws {
        var phone = qso("N4I")
        phone.modeClass = .phone
        XCTAssertEqual(ScoreEngine.score(log: log([qso("N4H"), phone]), party: try party(sweep)).bonusPoints, 0, "this party is CW only")
    }

    func testTheActivationBonusPaysOnlyTheCategoriesNamed() throws {
        func bonus(_ p: PartyDefinition, _ category: StationProfile.CategoryStation) -> Int {
            var l = log([qso("K5A", my: "ALL")])
            l.myLocation = .inState(counties: ["ALL"])
            l.station.categoryStation = category
            return ScoreEngine.score(log: l, party: p).bonusPoints
        }
        let named = try party(#"{"type":"activatedCountyCount","minQSOs":1,"points":100,"categories":["MOBILE","PORTABLE"]}"#)
        XCTAssertEqual([.mobile, .portable, .expedition, .rover, .fixed].map { bonus(named, $0) }, [100, 100, 0, 0, 0])
        let open = try party(#"{"type":"activatedCountyCount","minQSOs":1,"points":100}"#)
        XCTAssertEqual([.mobile, .portable, .expedition, .rover, .fixed].map { bonus(open, $0) }, [100, 100, 100, 100, 0],
                       "no list: every category that moves or sets up in the field, as before")
    }

    func testBothRoundTripThroughJSON() throws {
        for rule: BonusRule in [.stationSweep(calls: ["N4H", "N4I"], points: 200),
                                .activatedCountyCount(minQSOs: 1, points: 100, categories: [.mobile]),
                                .activatedCountyCount(minQSOs: 1, points: 100)] {
            XCTAssertEqual(try JSONDecoder().decode(BonusRule.self, from: JSONEncoder().encode(rule)), rule)
        }
    }
}
