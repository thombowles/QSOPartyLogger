import XCTest
@testable import QSOPartyLogger

/// "For contests with a bonus station, make the bonus station list
/// configurable in the setup. Prepopulate the ones that make sense" (Tom,
/// 2026-12-31). A log scores from its own list where it has one, and from the
/// contest's where it does not.
final class BonusStationTests: XCTestCase {

    private func party(_ id: String) throws -> PartyDefinition { try XCTUnwrap(PartyCatalog.party(id: id), id) }

    private func published(_ contest: ContestDefinition) -> [BonusStation] {
        BonusStation.published(bonuses: contest.bonuses, points: contest.points)
    }

    private let start = Date(timeIntervalSince1970: 1_792_245_600)

    private func row(_ call: String, _ minute: Int, to: String, band: Band = .m40, mode: ModeClass = .cw) -> QSO {
        QSO(timestampUTC: start.addingTimeInterval(Double(minute) * 60), call: call, band: band, modeClass: mode,
            rawMode: mode == .cw ? "CW" : "SSB", rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: to)
    }

    private func log(_ party: PartyDefinition, _ calls: [String], stations: [BonusStation]?) -> ContestLog {
        var log = ContestLog(partyID: party.id, myLocation: .outOfState(location: "TX"))
        log.station.callsign = "KE5CW"
        log.qsos = calls.enumerated().map { row($1, $0, to: party.counties[$0].abbr) }
        log.bonusStations = stations
        return log
    }

    // MARK: What each contest publishes

    /// Every bundled contest that names bonus stations, and nobody else.
    func testThePublishedStationsAreReadOffTheRules() throws {
        let named = (PartyCatalog.loadBundled().map(PartyLowering.lowered) + ContestCatalog.standalone())
            .filter { !published($0).isEmpty }
        XCTAssertEqual(Set(named.map(\.id)), [
            "arqp", "azqp", "bcqp", "ilqp", "ksqp", "kyqp", "laqp", "mdc", "moqp", "ncqp", "neqp", "oqp",
            "scqp", "sdqp", "tnqp", "warun", "wiqp", "tspota",
        ])
        XCTAssertEqual(published(PartyLowering.lowered(try party("ksqp"))), [.init(call: "KS0KS", points: 100, scope: .once)])
        XCTAssertEqual(published(PartyLowering.lowered(try party("scqp"))), [
            .init(call: "W4CAE", points: 350, scope: .perBandMode),
            .init(call: "WW4SF", points: 250, scope: .perBandMode),
            .init(call: "K4YTZ", points: 250, scope: .perBandMode),
        ])
    }

    /// Ontario's are worth 10 points a contact in place of the usual, which is
    /// a point rule and not a bonus.
    func testOntariosStationsAreItsPointRule() throws {
        XCTAssertEqual(published(PartyLowering.lowered(try party("oqp"))),
                       ["VA3CCO", "VE3CCO", "VE3ODX", "VA3RAC", "VE3RHQ"].map { .init(call: $0, points: 10, scope: nil) })
    }

    // MARK: Scoring from the log's list

    func testALogWithNoListScoresTheContestsStations() throws {
        let ks = try party("ksqp")
        let score = ScoreEngine.score(log: log(ks, ["KS0KS", "W0BH"], stations: nil), party: ks)
        XCTAssertEqual(score.bonusPoints, 100)
        XCTAssertEqual(score.earnedBonusIDs, ["KS0KS"])
    }

    func testALogsOwnListReplacesTheContests() throws {
        let ks = try party("ksqp")
        let score = ScoreEngine.score(
            log: log(ks, ["KS0KS", "W0BH"], stations: [.init(call: "w0bh", points: 150, scope: .once)]), party: ks)
        XCTAssertEqual(score.bonusPoints, 150, "W0BH's, and KS0KS is no longer one")
        XCTAssertEqual(score.earnedBonusIDs, ["W0BH"])
    }

    func testAnEmptyListPaysNothing() throws {
        let ks = try party("ksqp")
        XCTAssertEqual(ScoreEngine.score(log: log(ks, ["KS0KS"], stations: []), party: ks).bonusPoints, 0)
    }

    /// The other bonuses of the contest are not the list's to change.
    func testOnlyTheStationsAreReplaced() throws {
        let sc = try party("scqp")
        let others = { (rules: [BonusRule]) in rules.filter { if case .workStation = $0 { false } else { true } } }
        let edited = BonusStation.bonuses(sc.bonuses, with: [.init(call: "W4X", points: 1, scope: .once)])
        XCTAssertEqual(others(edited), others(sc.bonuses))
        XCTAssertEqual(edited.count - others(edited).count, 1)
    }

    /// A contest that has not named one yet takes the log's all the same.
    func testAContestWithoutOneTakesTheLogs() throws {
        let pa = try party("paqp")
        let edited = BonusStation.bonuses(pa.bonuses, with: [.init(call: "W3X", points: 200, scope: .perQSO)])
        XCTAssertEqual(edited, [.workStation(call: "W3X", points: 200, scope: .perQSO)] + pa.bonuses)
    }

    /// North Carolina pays 200 for all six; change one of the six and the
    /// sweep is of the list as it now stands.
    func testASweepOfTheStationsFollowsTheList() throws {
        let nc = try party("ncqp")
        let calls = ["N4H", "N4I"]
        let two = calls.map { BonusStation(call: $0, points: 50, scope: .once) }
        XCTAssertEqual(ScoreEngine.score(log: log(nc, calls, stations: nil), party: nc).bonusPoints, 100)
        XCTAssertEqual(ScoreEngine.score(log: log(nc, calls, stations: two), party: nc).bonusPoints, 300)
        XCTAssertFalse(BonusStation.bonuses(nc.bonuses, with: []).contains { if case .stationSweep = $0 { true } else { false } },
                       "nothing is left to sweep")
    }

    func testOntariosPointsFollowTheList() throws {
        let on = try party("oqp")
        let usual = ScoreEngine.score(log: log(on, ["VE3AAA"], stations: nil), party: on).qsoPoints
        XCTAssertEqual(ScoreEngine.score(log: log(on, ["VA3CCO"], stations: nil), party: on).qsoPoints, 10)
        let mine: [BonusStation] = [.init(call: "VE3AAA", points: 12, scope: nil)]
        XCTAssertEqual(ScoreEngine.score(log: log(on, ["VE3AAA"], stations: mine), party: on).qsoPoints, 12)
        XCTAssertEqual(ScoreEngine.score(log: log(on, ["VA3CCO"], stations: mine), party: on).qsoPoints, usual)
        let rules = PartyLowering.lowered(on).points
        XCTAssertEqual(BonusStation.points(rules, with: published(PartyLowering.lowered(on))), rules,
                       "the sponsor's own list written back is the sponsor's rule")
    }

    // MARK: Contest Setup's list

    private func setup(_ contest: ContestDefinition, _ edit: (inout ContestLog) -> Void = { _ in }) -> ContestSetup {
        var log = ContestLog(partyID: contest.id)
        edit(&log)
        return ContestSetup(contest: contest, standalone: PartyCatalog.party(id: contest.id) == nil, log: log, station: log.station)
    }

    private func setup(_ id: String, _ edit: (inout ContestLog) -> Void = { _ in }) throws -> ContestSetup {
        setup(try XCTUnwrap(ContestCatalog.contest(id: id)), edit)
    }

    /// A contest that pays for a station and has not named it yet.
    private func unnamed() throws -> ContestDefinition {
        try PartyLowering.lower(try PartyCatalog.decode(Data(#"""
        {"schemaVersion":1,"id":"tst","name":"Test","cabrilloContest":"TST","homeState":"KS","countyAbbrLength":3,
         "validBands":["40m"],"points":{"phone":1,"cw":2,"digital":2},"dupeScope":"bandMode",
         "bonusStationRule":{"points":200,"scope":"perQSO"},
         "multipliers":{"inState":{"classes":["county"],"homeStateCountsViaCounty":false,"countScope":"once"},
                        "outState":{"classes":["county"],"homeStateCountsViaCounty":false,"countScope":"once"}},
         "bonuses":[],"counties":[{"abbr":"ALL","name":"Allen"}]}
        """#.utf8)))
    }

    func testSetupStartsFromTheSponsorsList() throws {
        let sc = try setup("scqp")
        XCTAssertTrue(sc.takesBonusStations)
        XCTAssertEqual(sc.bonusStations.map(\.call), ["W4CAE", "WW4SF", "K4YTZ"])
        XCTAssertEqual(sc.bonusStations.map(\.points), [350, 250, 250])
        XCTAssertFalse(sc.canRestoreBonusStations)
        XCTAssertNil(sc.storedBonusStations, "a list nobody edited stays the contest's")
    }

    /// Virginia dropped its stations for 2027 and Quebec has none.
    func testAContestWithoutBonusStationsAsksForNone() throws {
        for id in ["vaqp", "qcqp", "cqp", "arrlfd"] {
            XCTAssertFalse(try setup(id).takesBonusStations, id)
            XCTAssertNil(try setup(id).storedBonusStations, id)
        }
        XCTAssertFalse(ContestSetup().takesBonusStations)
    }

    /// A new row pays what the contest's stations pay, so a call is all there
    /// is to type.
    func testANewStationPaysWhatTheOthersDo() throws {
        var ks = try setup("ksqp")
        let id = ks.addBonusStation()
        XCTAssertEqual(ks.bonusStations.last, .init(id: id, call: "", points: 100, scope: .once))
        XCTAssertNil(ks.storedBonusStations, "a row with no call is nothing yet")
        ks.setBonusStation(id, call: " w0bh ")
        XCTAssertEqual(ks.storedBonusStations, [.init(call: "KS0KS", points: 100, scope: .once),
                                                .init(call: "W0BH", points: 100, scope: .once)])
        ks.setBonusStation(id, points: 150)
        XCTAssertEqual(ks.storedBonusStations?.last?.points, 150)
        ks.setBonusStation(id, points: 0)
        XCTAssertEqual(ks.storedBonusStations?.last?.points, 100, "an empty field is the usual points")
        ks.setBonusStation(id, call: "ks0ks")
        XCTAssertNil(ks.storedBonusStations, "one station twice is one station")
    }

    func testStationsCanBeRemovedAndTheSponsorsPutBack() throws {
        var ks = try setup("ksqp")
        ks.removeBonusStation(ks.bonusStations[0].id)
        XCTAssertEqual(ks.storedBonusStations, [])
        XCTAssertTrue(ks.canRestoreBonusStations)
        XCTAssertEqual(ks.bonusStations.count, 0)
        XCTAssertEqual(ks.addBonusStation(), ks.bonusStations.last?.id)
        XCTAssertEqual(ks.bonusStations.last?.points, 100)
        ks.restoreBonusStations()
        XCTAssertEqual(ks.bonusStations.map(\.call), ["KS0KS"])
        XCTAssertNil(ks.storedBonusStations)
    }

    func testAnEditedListComesBackForItsOwnContestOnly() throws {
        let list = [BonusStation(call: "W0BH", points: 150, scope: .once)]
        XCTAssertEqual(try setup("ksqp") { $0.bonusStations = list }.bonusStations.map(\.call), ["W0BH"])
        XCTAssertEqual(try setup("ksqp") { $0.bonusStations = list }.storedBonusStations, list)
        XCTAssertEqual(try setup("ksqp") { $0.bonusStations = []}.bonusStations.count, 0)
        XCTAssertEqual(try setup("azqp") { $0.partyID = "ksqp"; $0.bonusStations = list }.bonusStations.map(\.call), ["K7A"])
    }

    /// The station is announced after the app ships: an empty list, the
    /// points already known.
    func testAStationNotNamedYetCanBeTypedIn() throws {
        var draft = setup(try unnamed())
        XCTAssertTrue(draft.takesBonusStations)
        XCTAssertEqual(draft.bonusStations.count, 0)
        XCTAssertNil(draft.storedBonusStations)
        XCTAssertFalse(draft.canRestoreBonusStations)
        XCTAssertEqual(draft.bonusStationNote, "Not named yet. Add the station when the sponsor announces it.")
        draft.setBonusStation(draft.addBonusStation(), call: "W3X")
        XCTAssertEqual(draft.storedBonusStations, [.init(call: "W3X", points: 200, scope: .perQSO)])
        XCTAssertFalse(draft.canRestoreBonusStations, "there is no sponsor's list to go back to")
        XCTAssertEqual(draft.bonusStationNote, "Added for every contact with the station.")
    }

    func testTheNoteSaysHowTheyCount() throws {
        XCTAssertEqual(try setup("ksqp").bonusStationNote, "Added once for each station.")
        XCTAssertEqual(try setup("warun").bonusStationNote, "Added once for each mode you work the station on.")
        XCTAssertEqual(try setup("scqp").bonusStationNote, "Added once for each band and mode you work the station on.")
        XCTAssertEqual(try setup("wiqp").bonusStationNote, "Added once for each band and mode you work the station on, below 50 MHz.")
        XCTAssertEqual(try setup("oqp").bonusStationNote, "Points for each contact, in place of the usual.")
        XCTAssertEqual(try setup("ncqp").bonusStationNote, "Added once for each station. Working them all adds 200 more.")
    }

    // MARK: The lists that show them

    func testTheScoreboardListsTheLogsStations() throws {
        let contest = try XCTUnwrap(ContestCatalog.contest(id: "tspota"))
        var log = ContestLog(partyID: contest.id)
        log.bonusStations = [.init(call: "W5X", points: 7, scope: .once)]
        let lines = ContestScoreboard.make(log: log, contest: contest, score: ScoreEngine.score(log: log, contest: contest)).bonuses
        XCTAssertTrue(lines.contains { $0.label == "Work W5X" && $0.value == "+7" })
        XCTAssertFalse(lines.contains { $0.label.contains("K5LRK") })
    }

    func testTheAdvisorAsksForTheLogsStations() throws {
        let ks = try party("ksqp")
        let log = log(ks, ["W0BH"], stations: [.init(call: "W0BH", points: 150, scope: .perMode), .init(call: "W0Q", points: 90, scope: .once)])
        let now = try XCTUnwrap(ks.schedule?.first).start.addingTimeInterval(3600)
        let input = Advisor.Input.make(
            goal: .score, log: log, party: ks, score: ScoreEngine.score(log: log, party: ks), reading: .init(),
            currentBand: .m40, currentModeClass: .cw, spotsOnBand: { _ in [] }, spaceWeather: nil,
            followsBandPlan: true, mutedKinds: [], now: now)
        XCTAssertEqual(Set(input.bonusWorked.keys), ["W0BH"])
        let headlines = Advisor.evaluate(input, state: .init(), now: now).advisories.filter { $0.kind == .bonusStanding }.map(\.headline)
        XCTAssertTrue(headlines.contains { $0.contains("W0Q") }, "\(headlines)")
        XCTAssertFalse(headlines.contains { $0.contains("KS0KS") }, "\(headlines)")
    }

    // MARK: Where the list is kept

    func testTheListIsSavedOnlyWhereItWasEdited() throws {
        var log = ContestLog(partyID: "ksqp")
        XCTAssertFalse(String(decoding: try log.encoded(), as: UTF8.self).contains("bonusStations"))
        XCTAssertNil(try ContestLog.decode(from: try log.encoded()).bonusStations)
        for list in [[], [BonusStation(call: "W3X", points: 200, scope: .perQSO), .init(call: "VE3X", points: 10, scope: nil)]] {
            log.bonusStations = list
            XCTAssertEqual(try ContestLog.decode(from: try log.encoded()).bonusStations, list)
        }
    }

    func testATeamSharesTheList() throws {
        var log = ContestLog(partyID: "ksqp")
        log.bonusStations = [.init(call: "W0BH", points: 150, scope: .once)]
        let setup = TeamSetup(log)
        XCTAssertEqual(setup.bonusStations, log.bonusStations)
        // A Mac on an earlier version says nothing about the list.
        var older = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(setup)) as? [String: Any])
        older["bonusStations"] = nil
        XCTAssertNil(try JSONDecoder().decode(TeamSetup.self, from: JSONSerialization.data(withJSONObject: older)).bonusStations)
    }
}
