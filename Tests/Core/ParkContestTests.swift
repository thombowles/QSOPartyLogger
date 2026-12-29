import XCTest
@testable import QSOPartyLogger

/// Parks as what a contest counts (`ParkRules`), a power bonus that is added
/// to the multipliers (`ScoreFactors.powerAddend`), and the two dupe-rule
/// fields that came with them. Every contest is built in the test; the
/// sponsor's own numbers are in `TSPOTAContestTests`.
final class ParkContestTests: XCTestCase {

    private static let start = Date(timeIntervalSince1970: 1_807_920_000)   // 2027-04-17 00:00Z

    private func contest(minQSOs: Int = 2, bonuses: [ParkRules.Bonus] = [], dupe: DupeRule? = nil,
                         parks: Bool = true, addend: [String: Int]? = ["QRP": 3, "LOW": 2, "HIGH": 1]) -> ContestDefinition {
        ContestDefinition(
            id: "parktest", name: "Park Test", family: .domestic, bands: [.m40, .m20], modeClasses: [.phone, .cw, .digital],
            tokenSets: [TokenSet(id: "list", term: "park", termPlural: "parks",
                                 tokens: ["US-0001", "US-0002", "US-0003", "US-0004"].map { .init(abbr: $0) })],
            sides: [Side(id: "all", label: "Everyone", predicate: .always, workedPredicate: .always)],
            exchange: [ExchangeElement(id: "rst", kind: .rst, sentBy: ["all": .init()])],
            multipliers: [
                MultiplierClass(id: "park", term: "park worked", termPlural: "parks worked", resolvers: [],
                                counting: ["all": .once], roster: "list"),
                MultiplierClass(id: "parkActivated", term: "park activated", termPlural: "parks activated", resolvers: [],
                                counting: ["all": .once], layout: .workedOnly),
            ],
            points: [PointRule(points: 1)],
            dupe: dupe ?? DupeRule(scope: .bandMode, perMyPark: true, perTheirPark: true, digitalByMode: true),
            scoreFactors: ScoreFactors(powerAddend: addend),
            cabrillo: CabrilloSpec(contest: "X", location: .state),
            potaProgram: true,
            parks: parks ? ParkRules(set: "list", workedClass: "park", activatedClass: "parkActivated",
                                     activationMinQSOs: minQSOs, bonuses: bonuses) : nil)
    }

    private func row(_ call: String, _ minute: Int, band: Band = .m20, mode: ModeClass = .cw, raw: String = "CW",
                     my: [String]? = nil, their: [String]? = nil) -> QSO {
        QSO(timestampUTC: Self.start.addingTimeInterval(Double(minute) * 60), call: call, band: band, modeClass: mode, rawMode: raw,
            sent: ["rst": "599"], rcvd: ["rst": "599"], myPotaRefs: my, theirPotaRefs: their)
    }

    private func log(_ rows: [QSO], power: StationProfile.CategoryPower = .low, my: [String] = []) -> ContestLog {
        var log = ContestLog(partyID: "parktest")
        log.station.callsign = "W5AAA"
        log.station.categoryPower = power
        log.myPotaRefs = my
        log.qsos = rows
        return log
    }

    private func score(_ rows: [QSO], _ c: ContestDefinition? = nil, power: StationProfile.CategoryPower = .low) -> ScoreEngine.ScoreBreakdown {
        ScoreEngine.score(log: log(rows, power: power), contest: c ?? contest())
    }

    // MARK: What counts

    func testAContactCountsOnlyWithAListedParkAtOneEnd() {
        let hunted = row("K5A", 0, their: ["US-0001"])
        let plain = row("K5B", 1)
        let elsewhere = row("K5C", 2, my: ["US-9999"], their: ["US-8888"])
        let activated = row("K5D", 3, my: ["US-0002"])
        let s = score([hunted, plain, elsewhere, activated])
        XCTAssertEqual(s.validQSOs, 2)
        XCTAssertEqual(s.outOfScopeRowIDs, [plain.id, elsewhere.id])
    }

    func testABandTheContestLeavesOutEarnsNothing() {
        let warc = row("K5A", 0, band: .m30, their: ["US-0001"])
        XCTAssertEqual(score([warc]).outOfScopeRowIDs, [warc.id])
    }

    func testWithoutParkRulesNothingIsFilteredOrCounted() {
        let s = score([row("K5A", 0, band: .m30), row("K5B", 1, their: ["US-0001"])], contest(parks: false, addend: nil))
        XCTAssertEqual(s.validQSOs, 2)
        XCTAssertTrue(s.multiplierKeys.isEmpty)
        XCTAssertEqual(s.multiplierAddend, 0)
    }

    // MARK: Multipliers

    func testAParkWorkedCountsOnceWhateverTheBandAndMode() {
        let first = row("K5A", 0, their: ["US-0001"])
        let s = score([first, row("K5A", 1, band: .m40, their: ["US-0001"]),
                       row("K5B", 2, mode: .phone, raw: "SSB", their: ["US-0001"])])
        XCTAssertEqual(s.workedValues(classID: "park"), ["US-0001"])
        XCTAssertEqual(s.multiplierCount, 1)
        XCTAssertEqual(s.newMultRowIDs, [first.id])
    }

    func testATwoParkStationCreditsBothAndASubdivisionIsDropped() {
        let s = score([row("K5A", 0, their: ["US-0001@US-TX", "US-0003", "US-9999"])])
        XCTAssertEqual(s.workedValues(classID: "park"), ["US-0001", "US-0003"])
        XCTAssertEqual(s.validQSOs, 1, "one contact, two parks")
    }

    func testAParkIsActivatedByEnoughContactsInOneUTCDay() {
        let day = 24 * 60
        let split = score([row("K5A", day - 1, my: ["US-0001"]), row("K5B", day, my: ["US-0001"])])
        XCTAssertEqual(split.workedValues(classID: "parkActivated"), [], "one each side of midnight")
        let together = score([row("K5A", day, my: ["US-0001"]), row("K5B", day + 1, my: ["US-0001"])])
        XCTAssertEqual(together.workedValues(classID: "parkActivated"), ["US-0001"])
        let dupe = score([row("K5A", 0, my: ["US-0001"]), row("K5A", 1, my: ["US-0001"])])
        XCTAssertEqual(dupe.workedValues(classID: "parkActivated"), [], "a dupe is not a second contact")
    }

    func testTheSameParkWorkedAndActivatedIsTwoMultipliers() {
        let s = score([row("K5A", 0, my: ["US-0001"], their: ["US-0001"]), row("K5B", 1, my: ["US-0001"])])
        XCTAssertEqual(s.multiplierCount, 2)
    }

    // MARK: Power is added, not multiplied

    func testPowerIsAddedToTheMultipliers() {
        let rows = [row("K5A", 0, their: ["US-0001"]), row("K5B", 1, their: ["US-0002"]), row("K5C", 2, their: ["US-0002"])]
        for (power, want) in [(StationProfile.CategoryPower.qrp, 3 * (2 + 3)), (.low, 3 * (2 + 2)), (.high, 3 * (2 + 1))] {
            let s = score(rows, power: power)
            XCTAssertEqual(s.total, want, power.rawValue)
            XCTAssertEqual(s.multiplierCount, 2, "the count itself is parks alone")
            XCTAssertTrue(s.categoryFactor.isOne)
        }
    }

    func testTheSidebarAndTheCopiedSummarySayWhatPowerAdds() {
        let s = score([row("K5A", 0, their: ["US-0001"])])
        let figure = ScoreSidebar.figures(score: s, party: nil, eventLog: false).first { $0.label == "Power" }
        XCTAssertEqual(figure?.value, "+2")
        XCTAssertTrue(ScoreSummaryText.make(log: log([]), party: nil, score: s).contains("Power (added)"))
        let without = score([row("K5A", 0, their: ["US-0001"])], contest(addend: nil))
        XCTAssertNil(ScoreSidebar.figures(score: without, party: nil, eventLog: false).first { $0.label == "Power" })
        XCTAssertFalse(ScoreSummaryText.make(log: log([]), party: nil, score: without).contains("Power"))
    }

    // MARK: Bonuses

    func testParkBonusesPayOnceAtTheirCount() {
        let c = contest(minQSOs: 1, bonuses: [
            .init(id: "many", label: "Two parks", kind: .parksActivated, count: 2, points: 50),
            .init(id: "same", label: "Same call", kind: .sameCallParks, count: 3, points: 70),
        ])
        XCTAssertEqual(score([row("K5A", 0, my: ["US-0001"])], c).bonusPoints, 0)
        let two = score([row("K5A", 0, my: ["US-0001"]), row("K5A", 1, my: ["US-0002"]), row("K5A", 2, my: ["US-0003"])], c)
        XCTAssertEqual(two.bonusPoints, 50, "three parks pay what two do")
        XCTAssertEqual(two.earnedBonusIDs, ["many"])
        let different = score([row("K5A", 0, their: ["US-0001"]), row("K5B", 1, their: ["US-0002"]), row("K5C", 2, their: ["US-0003"])], c)
        XCTAssertEqual(different.bonusPoints, 0, "three parks, three calls")
        let same = score((0..<4).map { row("K5A", $0, their: ["US-000\($0 + 1)"]) }, c)
        XCTAssertEqual(same.bonusPoints, 70)
        XCTAssertEqual(same.earnedBonusIDs, ["same"])
    }

    // MARK: Dupes

    func testADupeIsPerParkAtBothEnds() {
        let s = score([row("K5A", 0, my: ["US-0001"]), row("K5A", 1, my: ["US-0001"]),
                       row("K5A", 2, my: ["US-0002"]), row("K5A", 3, my: ["US-0002"], their: ["US-0003"])])
        XCTAssertEqual(s.dupeCount, 1)
        XCTAssertEqual(s.validQSOs, 3)
    }

    func testEachDigitalModeIsItsOwnContactAndPhoneIsOne() {
        let s = score([
            row("K5A", 0, mode: .digital, raw: "FT8", my: ["US-0001"]),
            row("K5A", 1, mode: .digital, raw: "FT4", my: ["US-0001"]),
            row("K5A", 2, mode: .digital, raw: "ft8", my: ["US-0001"]),
            row("K5A", 3, mode: .phone, raw: "USB", my: ["US-0001"]),
            row("K5A", 4, mode: .phone, raw: "FM", my: ["US-0001"]),
        ])
        XCTAssertEqual(s.validQSOs, 3)
        XCTAssertEqual(s.dupeCount, 2)
    }

    func testTheNewDupeFieldsAreOffByDefault() throws {
        let rule = try JSONDecoder().decode(DupeRule.self, from: Data(#"{"scope":"bandMode"}"#.utf8))
        XCTAssertEqual(rule, DupeRule(scope: .bandMode))
        let a = row("K5A", 0, mode: .digital, raw: "FT8", their: ["US-0001"])
        let b = row("K5A", 1, mode: .digital, raw: "FT4", their: ["US-0002"])
        XCTAssertEqual(DupeChecker.key(a, rule: rule), DupeChecker.key(b, rule: rule))
    }

    // MARK: The entry row and the band map

    @MainActor
    func testTheRowWarnsAndBadgesByPark() {
        let c = contest()
        let log = log([row("K5A", 0, their: ["US-0001"])])
        func entry(_ call: String, _ park: String, raw: String = "CW", mode: ModeClass = .cw) -> EntryState {
            let entry = EntryState()
            entry.callTyped = call
            entry.theirParkTyped = park
            entry.revalidate(contest: c, log: log, band: .m20, modeClass: mode, now: Self.start, rawMode: raw)
            return entry
        }
        XCTAssertNotNil(entry("K5A", "US-0001").dupeWarning)
        XCTAssertFalse(entry("K5A", "US-0001").isNewMult)
        XCTAssertNil(entry("K5A", "0002").dupeWarning, "the same call from another park, by its bare number")
        XCTAssertTrue(entry("K5A", "0002").isNewMult)
        XCTAssertFalse(entry("K5B", "US-9999").isNewMult, "not a listed park")
        XCTAssertFalse(entry("K5B", "US-00").isNewMult, "half typed")
        XCTAssertFalse(entry("K5B", "").isNewMult)
    }

    func testWouldAddParkAgreesWithTheScore() {
        let c = contest()
        let keys = score([row("K5A", 0, their: ["US-0001"])], c).multiplierKeys
        XCTAssertFalse(ScoreEngine.wouldAddPark(["US-0001"], contest: c, current: keys))
        XCTAssertTrue(ScoreEngine.wouldAddPark(["US-0001", "US-0002"], contest: c, current: keys))
        XCTAssertFalse(ScoreEngine.wouldAddPark(["US-0002"], contest: contest(parks: false), current: []))
    }

    // MARK: The sidebar

    func testAParkContestGetsAScoreboardThoughItsExchangeIsAReport() throws {
        let c = contest(minQSOs: 1, bonuses: [.init(id: "many", label: "Two parks", kind: .parksActivated, count: 2, points: 50)])
        let log = log([row("K5A", 0, my: ["US-0001"], their: ["US-0002"])])
        let board = try XCTUnwrap(ContestScoreboard.ownExchange(log: log, contest: c, score: ScoreEngine.score(log: log, contest: c)))
        XCTAssertEqual(board.classes.map(\.id), ["park", "parkActivated"])
        XCTAssertEqual(ScoreSidebar.contestCounts(board.classes[0]), "1/4")
        XCTAssertEqual(board.classes[1].unlisted, ["US-0001"])
        XCTAssertEqual(board.factors.map(\.value), ["+2"])
        XCTAssertEqual(board.bonuses.map(\.claimed), [false])
        XCTAssertNil(ContestScoreboard.ownExchange(log: log, contest: contest(parks: false), score: .init()))
    }

    // MARK: Files

    func testParkRulesRoundTripAndAreValidated() throws {
        let c = contest(bonuses: [.init(id: "many", label: "Two parks", kind: .parksActivated, count: 2, points: 50)])
        XCTAssertEqual(try ContestDefinition.decode(try c.encoded()), c)

        func with(_ parks: ParkRules) -> ContestDefinition {
            ContestDefinition(id: c.id, name: c.name, family: c.family, bands: c.bands, modeClasses: c.modeClasses,
                              tokenSets: c.tokenSets, sides: c.sides, exchange: c.exchange, multipliers: c.multipliers,
                              points: c.points, dupe: c.dupe, cabrillo: c.cabrillo, parks: parks)
        }
        func error(_ parks: ParkRules) -> ContestValidationError? {
            do { try with(parks).validate(); return nil } catch { return error as? ContestValidationError }
        }
        XCTAssertEqual(error(ParkRules(set: "nope", workedClass: "park")), .unknownTokenSet("nope"))
        XCTAssertEqual(error(ParkRules(set: "list", workedClass: "nope")), .unknownMultiplierClass("nope"))
        XCTAssertEqual(error(ParkRules(set: "list", workedClass: "park", activatedClass: "park")), .badParks)
        XCTAssertEqual(error(ParkRules(set: "list", workedClass: "park", activationMinQSOs: 0)), .badParks)
        XCTAssertNil(error(ParkRules(set: "list", workedClass: "park")))
    }

    // MARK: FT8

    func testFT8SaysThatAHuntersContactWaitsForItsPark() {
        let c = contest()
        let hunting = DigitalContact.notice(rawMode: "FT8", log: log([]), contest: c, contestName: "Park Test")
        XCTAssertEqual(hunting, "Park Test: FT8 contacts need a park to earn credit: filled in when pota.app spotted them "
                       + "in the last 30 minutes, else add it to the row")
        XCTAssertNil(DigitalContact.notice(rawMode: "FT8", log: log([], my: ["US-0001"]), contest: c, contestName: "Park Test"))
    }

    func testAnFT8CallerAtANeededParkIsRedUntilThatParkIsWorked() {
        let c = contest()
        func status(_ park: String?, _ qsos: [QSO] = []) -> SpotStatus {
            let l = log(qsos)
            return DigitalContact.status(call: "K5Z", grid: "EM12", theirPark: park, band: .m20, rawMode: "FT8",
                                         log: l, contest: c,
                                         multiplierKeys: ScoreEngine.score(log: l, contest: c).multiplierKeys,
                                         worked: { _ in false })
        }
        XCTAssertEqual(status("US-0001"), .neededMultiplier)
        XCTAssertEqual(status(nil), .unworked)
        XCTAssertEqual(status("US-0001", [row("K5A", 0, their: ["US-0001"])]), .unworked)
        XCTAssertEqual(DigitalContact.verdict(call: "K5Z", grid: "EM12", theirPark: "US-0001", band: .m20,
                                              rawMode: "FT8", log: log([]), contest: c, multiplierKeys: [],
                                              worked: { _ in false }).need, "new park US-0001")
    }
}
