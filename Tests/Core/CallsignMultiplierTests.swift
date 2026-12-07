import XCTest
@testable import QSOPartyLogger

/// The `callsign` multiplier class: every different callsign worked is a
/// multiplier, whatever it sent. ICWC's MST ("multiplying total points by
/// the number of unique callsigns worked") and CWops' CWT ("multiply total
/// points by the number of unique callsigns worked") print the same rule.
/// Sources: docs/research/mst_rules_2026.txt, docs/research/cwt_rules_2026.txt.
final class CallsignMultiplierTests: XCTestCase {

    /// A minimal callsign-mult party, decoded rather than constructed.
    private func party(scope: String = "once") throws -> PartyDefinition {
        let json = """
        {
          "schemaVersion": 1, "id": "calltest", "name": "Callsign Test",
          "cabrilloContest": "TEST", "homeState": "NA", "countyAbbrLength": 2,
          "validBands": ["40m", "20m"],
          "points": {"phone": 1, "cw": 1, "digital": 1},
          "dupeScope": "bandMode",
          "multipliers": {
            "inState":  {"classes": ["callsign"], "homeStateCountsViaCounty": false, "countScope": "\(scope)"},
            "outState": {"classes": ["callsign"], "homeStateCountsViaCounty": false, "countScope": "\(scope)"}
          },
          "bonuses": [], "counties": [], "hasHomeRegion": false,
          "allowedModes": ["cw"]
        }
        """
        return try PartyCatalog.decode(Data(json.utf8))
    }

    private var seq: TimeInterval = 0
    private func qso(_ call: String, band: Band = .m20, loc: String = "MA") -> QSO {
        seq += 30
        return QSO(timestampUTC: Date(timeIntervalSince1970: 1_796_821_200 + seq),
                   call: call, band: band, modeClass: .cw, rawMode: "CW",
                   rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: loc)
    }

    private func log(_ qsos: [QSO]) -> ContestLog {
        ContestLog(partyID: "calltest", station: StationProfile(callsign: "KE5CW"),
                   myLocation: .outOfState(location: "TX"), qsos: qsos)
    }

    /// The sponsors' own arithmetic: a station worked on two bands is two
    /// points and one multiplier.
    func testEachDifferentCallIsOneMultiplierHoweverManyBands() throws {
        let score = ScoreEngine.score(log: log([
            qso("K1RV", band: .m20),
            qso("K1RV", band: .m40),
            qso("N1DC", band: .m20),
            qso("DL1ABC", band: .m20, loc: "DX"),
        ]), party: try party())
        XCTAssertEqual(score.qsoPoints, 4)
        XCTAssertEqual(score.multiplierKeys.count, 3)
        XCTAssertEqual(Set(score.workedValues(.callsign)), ["K1RV", "N1DC", "DL1ABC"])
        XCTAssertEqual(score.total, 12)
    }

    /// What it sent decides nothing: two stations in one state are two
    /// multipliers, and the state itself is none.
    func testTheExchangeContributesNothing() throws {
        let score = ScoreEngine.score(log: log([
            qso("K1RV", loc: "MA"),
            qso("N1DC", loc: "MA"),
        ]), party: try party())
        XCTAssertEqual(score.multiplierKeys.count, 2)
        XCTAssertTrue(score.workedValues(.state).isEmpty)
    }

    /// Same band twice is a dupe — no second point, no second multiplier.
    func testADupeAddsNothing() throws {
        let score = ScoreEngine.score(log: log([qso("K1RV"), qso("K1RV")]), party: try party())
        XCTAssertEqual(score.dupeCount, 1)
        XCTAssertEqual(score.qsoPoints, 1)
        XCTAssertEqual(score.multiplierKeys.count, 1)
    }

    /// The raw call is the key, as it is for `member`: K1RV and K1RV/P are
    /// two different callsigns.
    func testTheRawCallIsTheIdentity() throws {
        let score = ScoreEngine.score(log: log([qso("K1RV"), qso("K1RV/P")]), party: try party())
        XCTAssertEqual(Set(score.workedValues(.callsign)), ["K1RV", "K1RV/P"])
    }

    /// The count scope is the party's to state: per band, the same call on
    /// a second band is a second multiplier.
    func testPerBandScopeCountsTheCallOnEachBand() throws {
        let score = ScoreEngine.score(log: log([
            qso("K1RV", band: .m20),
            qso("K1RV", band: .m40),
        ]), party: try party(scope: "perBand"))
        XCTAssertEqual(score.multiplierKeys.count, 2)
    }

    /// The NEW MULT badge: a call not yet in the log is one; a call already
    /// worked on another band is not, under the once scope.
    func testWouldAddMultiplierReadsTheCall() throws {
        let p = try party()
        let contest = log([qso("K1RV", band: .m20)])
        XCTAssertTrue(ScoreEngine.wouldAddMultiplier(
            theirLocs: ["MA"], band: .m20, modeClass: .cw, log: contest, party: p, call: "N1DC"))
        XCTAssertFalse(ScoreEngine.wouldAddMultiplier(
            theirLocs: ["MA"], band: .m40, modeClass: .cw, log: contest, party: p, call: "K1RV"))
        XCTAssertFalse(ScoreEngine.wouldAddMultiplier(
            theirLocs: ["MA"], band: .m40, modeClass: .cw, log: contest, party: p, call: ""))
    }

    /// Lowering: a `workedStation` resolver that names no element, laid
    /// out worked-only — and the lowered contest passes its own validation
    /// and round-trips.
    func testLoweringNamesNoElement() throws {
        let contest = try PartyLowering.lower(try party())
        let classes = contest.multipliers.filter { $0.id == "callsign" }
        XCTAssertFalse(classes.isEmpty)
        for c in classes {
            XCTAssertEqual(c.resolvers, [Resolver(kind: .workedStation)])
            XCTAssertEqual(c.layout, .workedOnly)
        }
        XCTAssertNoThrow(try ContestDefinition.decode(try contest.encoded()))
    }

    /// Article 4: no bundled party lists the class before MST and CWT do,
    /// and FOBB's member class still names its element.
    func testTheMemberClassStillNeedsItsNumber() throws {
        let fobb = try XCTUnwrap(PartyCatalog.party(id: "fobb"))
        let contest = try PartyLowering.lower(fobb)
        let member = contest.multipliers.filter { $0.id == "member" }
        XCTAssertFalse(member.isEmpty)
        XCTAssertTrue(member.allSatisfy { $0.resolvers.allSatisfy { $0.element == ExchangeElementID.member } })
    }
}
