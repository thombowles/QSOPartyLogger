import XCTest
@testable import QSOPartyLogger

/// What a sponsor calls a mode, where it is not one of this app's three
/// classes: "phone and CW/digital" (two), or RTTY apart from FT8 (four).
/// One declaration decides dupes, per-mode multipliers and the sidebar's
/// slots, so the three can never disagree.
final class ModeGroupTests: XCTestCase {

    private func party(groups: String = "", scope: String = "perBandMode", dupe: String = "bandMode") throws -> PartyDefinition {
        try PartyCatalog.decode(Data(#"""
        {"schemaVersion":1,"id":"tst","name":"Test","cabrilloContest":"TST","homeState":"KS","countyAbbrLength":3,
         "validBands":["20m","40m"],"points":{"phone":1,"cw":2,"digital":2},"dupeScope":"\#(dupe)",\#(groups)
         "multipliers":{"inState":{"classes":["county"],"homeStateCountsViaCounty":false,"countScope":"\#(scope)"},
                        "outState":{"classes":["county"],"homeStateCountsViaCounty":false,"countScope":"\#(scope)"}},
         "bonuses":[],"counties":[{"abbr":"ALL","name":"Allen"},{"abbr":"BAR","name":"Barton"}]}
        """#.utf8))
    }
    private let merged = #""modeGroups":[{"id":"cwDigital","label":"CW/DIG","modeClasses":["cw","digital"]}],"#
    private let split = #""modeGroups":[{"id":"rtty","label":"RTTY","rawModes":["RTTY"]}],"#

    private func qso(_ mode: String, _ loc: String = "ALL", minute: Int, call: String = "W0BH") -> QSO {
        QSO(timestampUTC: Date(timeIntervalSince1970: 1_800_000_000 + Double(minute) * 60), call: call, band: .m20,
            modeClass: .classify(rawMode: mode), rawMode: mode, rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: loc)
    }
    private func log(_ rows: [QSO]) -> ContestLog {
        var log = ContestLog(partyID: "tst", myLocation: .outOfState(location: "TX"))
        log.qsos = rows
        return log
    }

    func testWithoutGroupsTheThreeClassesAreTheModes() throws {
        let s = ScoreEngine.score(log: log([qso("CW", minute: 0), qso("RTTY", minute: 1), qso("FT8", minute: 2)]), party: try party())
        XCTAssertEqual([s.validQSOs, s.dupeCount, s.multiplierCount], [2, 1, 2])
        XCTAssertEqual(Set(s.multiplierKeys.map(\.scope)), ["20m/cw", "20m/digital"])
    }

    func testMergedClassesAreOneModeForDupesAndMultipliers() throws {
        let s = ScoreEngine.score(log: log([qso("CW", minute: 0), qso("RTTY", minute: 1), qso("SSB", minute: 2)]), party: try party(groups: merged))
        XCTAssertEqual([s.validQSOs, s.dupeCount, s.multiplierCount], [2, 1, 2])
        XCTAssertEqual(Set(s.multiplierKeys.map(\.scope)), ["20m/cwDigital", "20m/phone"])
    }

    func testARawModeCanBeAModeOfItsOwn() throws {
        let s = ScoreEngine.score(log: log([qso("RTTY", minute: 0), qso("FT8", minute: 1), qso("FT4", minute: 2)]), party: try party(groups: split))
        XCTAssertEqual([s.validQSOs, s.dupeCount, s.multiplierCount], [2, 1, 2])
    }

    func testTheBadgeAsksWithTheSameModes() throws {
        let merged = try party(groups: merged), split = try party(groups: split)
        let cw = log([qso("CW", minute: 0)]), rtty = log([qso("RTTY", minute: 0)])
        XCTAssertFalse(ScoreEngine.wouldAddMultiplier(theirLocs: ["ALL"], band: .m20, modeClass: .digital, log: cw, party: merged))
        XCTAssertTrue(ScoreEngine.wouldAddMultiplier(theirLocs: ["ALL"], band: .m20, modeClass: .digital, rawMode: "FT8", log: rtty, party: split))
        XCTAssertFalse(ScoreEngine.wouldAddMultiplier(theirLocs: ["ALL"], band: .m20, modeClass: .digital, rawMode: "RTTY", log: rtty, party: split))
    }

    func testTheLiveDupeCheckUsesTheSameModes() throws {
        let rule = PartyLowering.lowered(try party(groups: merged)).dupe
        func dupes(_ mode: ModeClass) -> Int {
            DupeChecker.existingDupePairs(call: "W0BH", band: .m20, modeClass: mode, rawMode: "", myLocs: ["TX"], theirLocs: ["ALL"],
                                          log: [qso("CW", minute: 0)], rule: rule).count
        }
        XCTAssertEqual([dupes(.digital), dupes(.cw), dupes(.phone)], [1, 1, 0])
    }

    /// "Once per band": a second copy of the exchange is the same contact.
    func testABandDupeIgnoresTheLocation() throws {
        let once = try party(dupe: "band"), rows = log([qso("CW", minute: 0), qso("CW", "BAR", minute: 1)])
        XCTAssertEqual(ScoreEngine.score(log: rows, party: once).dupeCount, 1)
        XCTAssertEqual(ScoreEngine.score(log: rows, party: try party()).dupeCount, 0)
        XCTAssertEqual(DupeChecker.existingDupePairs(call: "W0BH", band: .m20, modeClass: .cw, myLocs: ["TX"], theirLocs: ["BAR"],
                                                     log: rows.qsos.dropLast(), rule: PartyLowering.lowered(once).dupe).count, 1)
    }

    func testTheSidebarDrawsOneSlotPerMode() throws {
        func labels(_ p: PartyDefinition) -> [String] {
            MultiplierRoster.slots(party: p, rule: p.multipliers.outState).filter { $0.group == "20m" }.map(\.label)
        }
        XCTAssertEqual(labels(try party()), ["PH", "CW", "DIG"])
        XCTAssertEqual(labels(try party(groups: merged)), ["PH", "CW/DIG"])
        XCTAssertEqual(labels(try party(groups: split)), ["PH", "CW", "RTTY", "DIG"])
    }

    func testAGroupNamesAtLeastOneMode() {
        XCTAssertThrowsError(try party(groups: #""modeGroups":[{"id":"x","label":"X"}],"#))
        XCTAssertThrowsError(try party(groups: #""modeGroups":[{"id":"x","label":"X","rawModes":["RTTY"]},{"id":"x","label":"Y","rawModes":["PSK31"]}],"#))
    }
}
