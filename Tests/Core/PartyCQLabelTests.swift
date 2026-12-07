import XCTest
@testable import QSOPartyLogger

/// A party's own CQ word: the sponsor's "Call CQ SST" becomes the default
/// F1, "CQ SST {MYCALL}", where a party without the key keeps "CQ TEST".
final class PartyCQLabelTests: XCTestCase {

    private func party(extraKeys: String) throws -> PartyDefinition {
        let json = """
        {
          "schemaVersion": 1, "id": "cqtest", "name": "CQ Test",
          "cabrilloContest": "TEST", "homeState": "NA", "countyAbbrLength": 2,
          \(extraKeys)
          "validBands": ["40m", "20m"],
          "points": {"phone": 1, "cw": 1, "digital": 1},
          "dupeScope": "bandMode",
          "multipliers": {
            "inState":  {"classes": ["state"], "homeStateCountsViaCounty": false, "countScope": "perBand"},
            "outState": {"classes": ["state"], "homeStateCountsViaCounty": false, "countScope": "perBand"}
          },
          "bonuses": [], "counties": [], "hasHomeRegion": false
        }
        """
        return try PartyCatalog.decode(Data(json.utf8))
    }

    func testTheLabelLeadsTheDefaultCQ() throws {
        let party = try party(extraKeys: #""cqLabel": "SST","#)
        XCTAssertEqual(party.cqLabel, "SST")
        XCTAssertEqual(MessageSets.defaults(for: party).run[0], "CQ SST {MYCALL}")
    }

    /// The label is the CQ word and nothing else: every other default
    /// message is what the party's exchange shape already derived.
    func testOnlyTheCQChanges() throws {
        let labelled = MessageSets.defaults(for: try party(extraKeys: #""cqLabel": "SST","#))
        let plain = MessageSets.defaults(for: try party(extraKeys: ""))
        XCTAssertEqual(plain.run[0], "CQ TEST {MYCALL}")
        XCTAssertEqual(Array(labelled.run.dropFirst()), Array(plain.run.dropFirst()))
        XCTAssertEqual(labelled.searchPounce, plain.searchPounce)
    }

    /// A blank or lowercase label is normalised rather than keyed as typed.
    func testABlankLabelIsNoLabel() throws {
        XCTAssertNil(try party(extraKeys: #""cqLabel": "  ","#).cqLabel)
        XCTAssertEqual(try party(extraKeys: #""cqLabel": " cwt ","#).cqLabel, "CWT")
    }

    /// The lowered contest carries the word, so the two derivations of the
    /// defaults — from the party and from the contest — still agree.
    func testLoweringCarriesTheLabel() throws {
        let party = try party(extraKeys: #""cqLabel": "MST","#)
        let contest = try PartyLowering.lower(party)
        XCTAssertEqual(contest.cqLabel, "MST")
        XCTAssertEqual(MessageSets.defaults(for: contest), MessageSets.defaults(for: party))
    }

    /// Article 4: a bundled party that names no CQ word keys what it did.
    func testAPartyWithoutTheKeyKeepsCQTest() throws {
        for party in PartyCatalog.loadBundled() where party.cqLabel == nil {
            XCTAssertEqual(MessageSets.defaults(for: party).run[0], "CQ TEST {MYCALL}", party.id)
        }
    }
}
