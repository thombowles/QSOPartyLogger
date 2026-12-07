import XCTest
@testable import QSOPartyLogger

/// The score sidebar's model for a contest that is its own exchange spec:
/// each multiplier class the entrant's side counts, with its count — by band
/// or by mode where the class counts that way — its checklist where it has
/// one, and the score factors, objectives and declared bonuses the log
/// claims. All of it read off a `ScoreBreakdown` from
/// `ScoreEngine.score(log:contest:)`; every contest is built in the test.
final class ContestScoreboardTests: XCTestCase {
    typealias C = OwnExchangeContests

    private func board(_ log: ContestLog, _ contest: ContestDefinition) -> (ContestScoreboard, ScoreEngine.ScoreBreakdown) {
        let score = ScoreEngine.score(log: log, contest: contest)
        return (ContestScoreboard.make(log: log, contest: contest, score: score), score)
    }

    // MARK: Entities per band, no checklist

    func testEntitiesCountPerBandAndListWhatWasWorked() throws {
        let c = try C.dx()
        let sent = ["rst": "599", "qth": "TX"], rcvd = ["rst": "599", "power": "100"]
        let log = C.log(c, side: "na", sent: ["qth": ["TX"]], rows: [
            C.row("DL1AA", minute: 0, band: .m20, sent: sent, rcvd: rcvd),
            C.row("F5ABC", minute: 1, band: .m20, sent: sent, rcvd: rcvd),
            C.row("DL1AA", minute: 2, band: .m40, kHz: 7010, sent: sent, rcvd: rcvd),
            C.row("DL2BB", minute: 3, band: .m20, sent: sent, rcvd: rcvd),
        ])
        let (board, score) = board(log, c)
        let germany = try XCTUnwrap(DXCCTable.shared.match(callsign: "DL1AA")?.label)
        let france = try XCTUnwrap(DXCCTable.shared.match(callsign: "F5ABC")?.label)

        XCTAssertEqual(board.classes.map(\.id), ["country"], "W/VE count entities; states are the DX side's")
        let country = board.classes[0]
        XCTAssertEqual(country.title, "DXCC entities")
        XCTAssertEqual(country.scope, .perBand)
        XCTAssertEqual(country.count, 3, "Germany on two bands, France on one")
        XCTAssertEqual(country.worked, 2)
        XCTAssertEqual(country.breakdown, [.init(label: "40m", count: 1), .init(label: "20m", count: 2), .init(label: "15m", count: 0)])
        XCTAssertTrue(country.entries.isEmpty, "no finite list")
        XCTAssertEqual(country.unlisted, [germany, france].sorted())
        XCTAssertEqual(country.held[germany], ["20m", "40m"])
        XCTAssertEqual(ScoreSidebar.contestCounts(country), "2 · 3")

        XCTAssertEqual(board.multiplierCount, 3)
        XCTAssertEqual(board.multiplierCount, score.multiplierCount)
        XCTAssertEqual(score.validQSOs, 4)
        XCTAssertEqual(score.qsoPoints, 12)
        XCTAssertEqual(score.total, 36)
        XCTAssertEqual(board.modeClasses, [.cw])
        XCTAssertTrue(board.factors.isEmpty)
        XCTAssertTrue(board.bonuses.isEmpty)
        XCTAssertNil(board.categoryFactor)
    }

    // MARK: States and provinces per band, with checklists

    func testStatesAndProvincesCountPerBandAgainstTheirRosters() throws {
        let c = try C.dx()
        let sent = ["rst": "599", "power": "100"]
        let log = C.log(c, call: "DL1QPL", side: "dx", sent: ["power": ["100"]], rows: [
            C.row("K1ABC", minute: 0, band: .m20, sent: sent, rcvd: ["rst": "599", "qth": "CT"]),
            C.row("W2XYZ", minute: 1, band: .m20, sent: sent, rcvd: ["rst": "599", "qth": "NY"]),
            C.row("K1ABC", minute: 2, band: .m40, kHz: 7010, sent: sent, rcvd: ["rst": "599", "qth": "CT"]),
            C.row("VE3ABC", minute: 3, band: .m20, sent: sent, rcvd: ["rst": "599", "qth": "ON"]),
            C.row("W2XYZ", minute: 4, band: .m20, sent: sent, rcvd: ["rst": "599", "qth": "NY"]),   // a dupe
        ])
        let (board, score) = board(log, c)
        XCTAssertEqual(board.classes.map(\.id), ["state", "province"])
        XCTAssertEqual(score.dupeCount, 1)

        let state = board.classes[0]
        XCTAssertEqual(state.title, "States")
        XCTAssertEqual(state.count, 3, "CT on 20 and 40, NY on 20")
        XCTAssertEqual(state.breakdown.map(\.count), [1, 2, 0])
        XCTAssertEqual(state.entries.count, TokenSet.usStates.tokens.count)
        XCTAssertEqual(state.workedListed, 2)
        XCTAssertTrue(state.unlisted.isEmpty)
        let ct = try XCTUnwrap(state.entries.first { $0.token == "CT" })
        let tx = try XCTUnwrap(state.entries.first { $0.token == "TX" })
        XCTAssertEqual(state.heldSlots(ct), ["20m", "40m"])
        XCTAssertEqual(state.heldSlots(tx), [], "still needed everywhere")
        XCTAssertEqual(state.slots.map(\.scope), ["40m", "20m", "15m"])
        XCTAssertEqual(state.columns.map(\.label), ["40m", "20m", "15m"])
        XCTAssertEqual(ScoreSidebar.contestCounts(state), "2/51 · 3")

        let province = board.classes[1]
        XCTAssertEqual(province.count, 1)
        XCTAssertEqual(province.workedListed, 1)
        XCTAssertEqual(province.entries.count, TokenSet.provinces.tokens.count)
        XCTAssertEqual(board.multiplierCount, 4)
    }

    // MARK: Per mode

    func testAClassCountedPerModeBreaksDownByMode() throws {
        let c = try C.tenMeter()
        let sent = ["rst": "599", "qth": "TX"]
        let log = C.log(c, side: "na", sent: ["qth": ["TX"]], rows: [
            C.row("K1ABC", minute: 0, band: .m10, mode: "CW", kHz: 28030, sent: sent, rcvd: ["rst": "599", "qth": "CT"]),
            C.row("K1ABC", minute: 1, band: .m10, mode: "SSB", kHz: 28400, sent: sent, rcvd: ["rst": "59", "qth": "CT"]),
            C.row("W2XYZ", minute: 2, band: .m10, mode: "CW", kHz: 28031, sent: sent, rcvd: ["rst": "599", "qth": "NY"]),
            C.row("DL1AA", minute: 3, band: .m10, mode: "CW", kHz: 28032, sent: sent, rcvd: ["rst": "599", "serial": "9"]),
        ])
        let (board, score) = board(log, c)
        let state = try XCTUnwrap(board.classes.first)
        XCTAssertEqual(state.scope, .perMode)
        XCTAssertEqual(state.count, 3)
        XCTAssertEqual(state.breakdown, [.init(label: "CW", count: 2), .init(label: "PH", count: 1)])
        XCTAssertEqual(state.held["CT"], ["cw", "phone"])
        XCTAssertEqual(state.held["NY"], ["cw"])
        XCTAssertEqual(score.validQSOs, 4, "the DX station counts as a contact and brings no state")
        XCTAssertEqual(board.modeClasses, [.cw, .phone])
    }

    // MARK: Once, against a checklist

    func testSectionsCountOnceAgainstTheFullList() throws {
        let c = try C.sweepstakes()
        let sent = ["serial": "1", "prec": "A", "check": "71", "section": "NTX"]
        let log = C.log(c, side: "all", sent: ["check": ["71"], "section": ["NTX"]], rows: [
            C.row("W1AW", minute: 0, sent: sent, rcvd: ["serial": "12", "prec": "B", "check": "38", "section": "CT"]),
            C.row("K5ZD", minute: 1, sent: sent, rcvd: ["serial": "40", "prec": "U", "check": "82", "section": "WMA"]),
            C.row("W1AW", minute: 2, band: .m40, kHz: 7042, sent: sent, rcvd: ["serial": "90", "prec": "B", "check": "38", "section": "CT"]),
            C.row("N1MM", minute: 3, sent: sent, rcvd: ["serial": "7", "prec": "A", "check": "90", "section": "CT"]),
        ])
        let (board, score) = board(log, c)
        let section = try XCTUnwrap(board.classes.first)
        XCTAssertEqual(section.title, "Sections")
        XCTAssertEqual(section.scope, .once)
        XCTAssertEqual(section.count, 2)
        XCTAssertTrue(section.breakdown.isEmpty, "a multiplier that counts once has no band or mode split")
        XCTAssertEqual(section.entries.count, 85)
        XCTAssertEqual(section.workedListed, 2)
        XCTAssertEqual(section.slots.map(\.scope), [""])
        XCTAssertEqual(ScoreSidebar.contestCounts(section), "2/85")
        XCTAssertEqual(score.validQSOs, 3)
        XCTAssertEqual(score.dupeCount, 1)
        XCTAssertEqual(score.total, 12, "3 QSOs × 2 points × 2 sections")
        XCTAssertEqual(board.multiplierCount, 2)
    }

    // MARK: Granted multipliers

    func testAGrantedMultiplierFillsEverySlot() throws {
        let c = ContestDefinition(
            id: "t-granted", name: "T", family: .domestic, bands: [.m40, .m20], modeClasses: [.cw], sides: C.oneSide,
            exchange: [ExchangeElement(id: "rst", kind: .rst, sentBy: ["all": .init()]),
                       ExchangeElement(id: "qth", kind: .token, sentBy: ["all": .init(sets: ["provinces"])], fixed: true)],
            multipliers: [MultiplierClass(id: "province", term: "province",
                                          resolvers: [Resolver(kind: .receivedToken, element: "qth", set: "provinces")],
                                          counting: ["all": .perBand], roster: "provinces")],
            points: [PointRule(points: 1)], dupe: DupeRule(scope: .band),
            sideRules: ["all": SideRules(granted: [.init(classID: "province", value: "ON")])],
            cabrillo: CabrilloSpec(contest: "T", location: .state))
        try c.validate()
        let log = C.log(c, side: "all", rows: [C.row("VE7ABC", sent: ["rst": "599", "qth": "ON"], rcvd: ["rst": "599", "qth": "BC"])])
        let (board, _) = board(log, c)
        let province = try XCTUnwrap(board.classes.first)
        let on = try XCTUnwrap(province.entries.first { $0.token == "ON" })
        let bc = try XCTUnwrap(province.entries.first { $0.token == "BC" })
        XCTAssertTrue(on.granted)
        XCTAssertEqual(province.heldSlots(on), ["40m", "20m"], "credited by the rules on every band")
        XCTAssertEqual(province.heldSlots(bc), ["20m"])
        XCTAssertEqual(province.count, 2)
    }

    // MARK: Score factors, objectives, declared bonuses

    func testFieldDayShapeListsFactorsObjectivesAndBonusesWithWhatIsClaimed() throws {
        let c = try C.fieldDay()
        let sent = ["class": "3A", "section": "NTX"]
        var log = C.log(c, side: "all", sent: ["class": ["3A"], "section": ["NTX"]], power: .low, rows: [
            C.row("W1AW", minute: 0, sent: sent, rcvd: ["class": "1H", "section": "EMA"]),
            C.row("K5ZD", minute: 1, mode: "SSB", kHz: 14250, sent: sent, rcvd: ["class": "12A", "section": "WMA"]),
        ])
        log.selectedObjectives = ["away"]
        log.declaredBonuses = ["emergency": 3]
        let (board, score) = board(log, c)

        XCTAssertTrue(board.classes.isEmpty, "no multiplier class")
        XCTAssertEqual(board.factors, [
            .init(id: "power", label: "Power — LOW", value: "×2", claimed: true),
            .init(id: "objective.away", label: "Away from home", value: "+1", claimed: true),
            .init(id: "objective.antennas", label: "Multiple antennas", value: "+1", claimed: false),
        ])
        XCTAssertEqual(board.bonuses, [
            .init(id: "bonus.emergency", label: "Emergency power (3 × 100)", value: "+300", claimed: true),
            .init(id: "bonus.media", label: "Media publicity", value: "+100", claimed: false),
        ])
        XCTAssertEqual(board.categoryFactor, "×4", "power ×2, and 1 + one objective")
        XCTAssertEqual(board.bonusPoints, 300)
        XCTAssertEqual(board.bonusPoints, score.bonusPoints)
        XCTAssertEqual(score.qsoPoints, 3)
        XCTAssertEqual(score.total, 3 * 4 + 300, "the same figures the engine scored")
        XCTAssertEqual(board.modeClasses, [.cw, .phone])
    }

    func testAnUnclaimedPerCountBonusSaysWhatItPaysPer() throws {
        let c = try C.fieldDay()
        let (board, score) = board(C.log(c, side: "all", power: .high), c)
        XCTAssertEqual(board.bonuses.first,
                       .init(id: "bonus.emergency", label: "Emergency power (per transmitter, up to 20)", value: "+100", claimed: false))
        XCTAssertEqual(board.factors.first, .init(id: "power", label: "Power — HIGH", value: "×1", claimed: true))
        XCTAssertNil(board.categoryFactor)
        XCTAssertEqual(score.bonusPoints, 0)
    }

    func testAPerCountBonusIsCappedAtItsMaximum() throws {
        let c = try C.fieldDay()
        var log = C.log(c, side: "all")
        log.declaredBonuses = ["emergency": 25, "media": 1]
        let (board, score) = board(log, c)
        XCTAssertEqual(board.bonuses.map(\.value), ["+2000", "+100"])
        XCTAssertEqual(board.bonuses[0].label, "Emergency power (20 × 100)")
        XCTAssertEqual(score.bonusPoints, 2100)
    }

    // MARK: Who gets a scoreboard

    func testOnlyAContestThatIsItsOwnExchangeSpecGetsOne() throws {
        let ss = try C.sweepstakes()
        XCTAssertNotNil(ContestScoreboard.ownExchange(log: C.log(ss, side: "all"), contest: ss, score: .init()))
        let report = try C.reportOnly()
        XCTAssertNil(ContestScoreboard.ownExchange(log: C.log(report, side: "all"), contest: report, score: .init()))
        XCTAssertNil(ContestScoreboard.ownExchange(log: ContestLog(partyID: "ksqp"), contest: nil, score: .init()), "a party")
        for id in ["pota", "specialevent"] {
            let contest = try XCTUnwrap(ContestCatalog.contest(id: id), id)
            XCTAssertNil(ContestScoreboard.ownExchange(log: ContestLog(partyID: id), contest: contest, score: .init()), id)
        }
    }
}
