import XCTest
@testable import QSOPartyLogger

/// Codes that name two places, or a place a sponsor counts another way: the
/// Dominican Republic's HI beside Hawaii's, told apart by the callsign, and
/// states a sponsor counts as countries.
final class CallsignTokenTests: XCTestCase {

    private func party(_ extra: String, classes: String = #""county","state","province""#) throws -> PartyDefinition {
        let rule = #"{"classes":[\#(classes)],"homeStateCountsViaCounty":false,"countScope":"perBand","dxCountsEntities":true}"#
        return try PartyCatalog.decode(Data(#"""
        {"schemaVersion":1,"id":"tst","name":"Test","cabrilloContest":"TST","homeState":"NA","countyAbbrLength":2,"dxStyle":"token",
         "validBands":["40m","20m"],"points":{"phone":1,"cw":1,"digital":1},"dupeScope":"bandMode","hasHomeRegion":false,\#(extra)
         "multipliers":{"inState":\#(rule),"outState":\#(rule)},
         "bonuses":[],"counties":[{"abbr":"KP4","name":"Puerto Rico"}]}
        """#.utf8))
    }

    private func qso(_ call: String, _ loc: String, _ band: Band = .m20) -> QSO {
        QSO(timestampUTC: Date(timeIntervalSince1970: 1_792_245_600), call: call, band: band, modeClass: .cw, rawMode: "CW",
            rstSent: "", rstRcvd: "", myLoc: "TX", theirLoc: loc)
    }
    private func log(_ rows: [QSO]) -> ContestLog {
        var log = ContestLog(partyID: "tst", myLocation: .outOfState(location: "TX"))
        log.qsos = rows
        return log
    }

    private let dominican = #""callsignCounties":[{"abbr":"HI","name":"Dominican Republic"}],"#

    func testOneCodeIsTwoPlacesToldApartByTheCallsign() throws {
        let p = try party(dominican)
        let s = ScoreEngine.score(log: log([qso("KH6AA", "HI"), qso("HI3AA", "HI"), qso("HI8BB", "HI"), qso("W6ZZ", "HI", .m40)]), party: p)
        XCTAssertEqual(s.multiplierCount, 3, "Hawaii on two bands, the Dominican Republic on one")
        XCTAssertEqual(s.multiplierKeys.filter { $0.multClass == .county }.map(\.value), ["HI"])
        XCTAssertEqual(s.multiplierKeys.filter { $0.multClass == .state }.map(\.value), ["HI", "HI"])
    }

    func testWithoutTheListTheCodeIsTheStates() throws {
        let s = ScoreEngine.score(log: log([qso("KH6AA", "HI"), qso("HI3AA", "HI")]), party: try party(""))
        XCTAssertEqual(s.multiplierCount, 1)
    }

    func testTheBadgeAndTheSidebarKnowBothPlaces() throws {
        let p = try party(dominican), l = log([qso("KH6AA", "HI")])
        func isNew(_ call: String) -> Bool {
            ScoreEngine.wouldAddMultiplier(theirLocs: ["HI"], band: .m20, modeClass: .cw, log: l, party: p, call: call)
        }
        XCTAssertTrue(isNew("HI3AA"))
        XCTAssertFalse(isNew("KH7XX"))
        XCTAssertEqual(try ExchangeParser.parse("HI", party: p, role: .outOfState).get().locations, ["HI"])
        let county = try XCTUnwrap(MultiplierRoster.classes(party: p, rule: p.multipliers.outState).first { $0.multClass == .county })
        XCTAssertEqual(county.entries.map(\.token), ["HI", "KP4"], "in its place, not at the end")
    }

    func testACodeThatIsNoCountrysPrefixIsRefused() {
        XCTAssertThrowsError(try party(#""callsignCounties":[{"abbr":"ZZZ","name":"Nowhere"}],"#))
    }

    /// The K1USN test: "KH6 Hawaii and KL7 Alaska are DX". The station may send
    /// its state or DX, and it is one country either way.
    func testAStateCountedAsACountryIsOnePlaceHoweverItIsSent() throws {
        let p = try party(#""statesCountedAsDX":["AK","HI"],"#, classes: #""state","province","dx""#)
        let s = ScoreEngine.score(log: log([qso("KL7AA", "AK"), qso("KL7BB", "DX"), qso("KH6AA", "HI"), qso("KH6BB", "DX"),
                                            qso("W5ZZ", "TX"), qso("N7AK", "AK", .m40)]), party: p)
        XCTAssertEqual(s.workedValues(.state), ["TX"])
        XCTAssertEqual(s.workedValues(.dx), ["KL", "KH6"])
        XCTAssertEqual(s.multiplierCount, 4)
        XCTAssertEqual(try ExchangeParser.parse("AK", party: p, role: .outOfState).get().locations, ["AK"])
        let states = try XCTUnwrap(MultiplierRoster.classes(party: p, rule: p.multipliers.outState).first { $0.multClass == .state })
        XCTAssertFalse(states.entries.contains { ["AK", "HI"].contains($0.token) })
    }

    func testOnlyAlaskaAndHawaiiCanBeCountedAsCountries() {
        XCTAssertThrowsError(try party(#""statesCountedAsDX":["TX"],"#))
    }
}
