import XCTest
@testable import QSOPartyLogger

/// Texas State Parks on the Air, as bundled (`Resources/Contests/tspota.json`,
/// written by docs/research/gen_tspota.py). The sponsor's words are banked in
/// docs/research/tspota_rules_2027.txt; the engine shapes are tested on their
/// own in `ParkContestTests`.
final class TSPOTAContestTests: XCTestCase {

    private var tspota: ContestDefinition {
        get throws {
            try XCTUnwrap(ContestCatalog.loadBundled(bundle: .main).first { $0.id == "tspota" },
                          "tspota.json must be bundled and decodable")
        }
    }

    private static let start = Date(timeIntervalSince1970: 1_807_920_000)   // 2027-04-17 00:00Z

    private func row(_ call: String, _ minute: Int, band: Band = .m20, mode: ModeClass = .phone, raw: String? = nil,
                     my: String? = nil, their: String? = nil) -> QSO {
        QSO(timestampUTC: Self.start.addingTimeInterval(Double(minute) * 60), call: call, band: band, modeClass: mode,
            rawMode: raw ?? (mode == .cw ? "CW" : mode == .phone ? "SSB" : "FT8"),
            sent: ["rst": "59"], rcvd: ["rst": "59"],
            myPotaRefs: my.map { [$0] }, theirPotaRefs: their.map { [$0] })
    }

    private func score(_ rows: [QSO], power: StationProfile.CategoryPower = .low,
                       photo: Bool = false) throws -> ScoreEngine.ScoreBreakdown {
        var log = ContestLog(partyID: "tspota")
        log.station.callsign = "W5AAA"
        log.station.categoryPower = power
        if photo { log.declaredBonuses["photo"] = 1 }
        log.qsos = rows
        return ScoreEngine.score(log: log, contest: try tspota)
    }

    /// `count` different stations worked from `park`.
    private func activation(_ park: String, count: Int = 10, from minute: Int = 0, mode: ModeClass = .phone) -> [QSO] {
        (0..<count).map { row("K\($0)AA", minute + $0, mode: mode, my: park) }
    }

    // MARK: The file

    func testShape() throws {
        let c = try tspota
        XCTAssertNoThrow(try c.validate())
        XCTAssertEqual(c.name, "Texas State Parks on the Air (TSPOTA)")
        XCTAssertTrue(c.potaProgram, "the POTA row, park picker, park board and per-park ADIF")
        XCTAssertNotEqual(c.family, .program, "that family is POTA itself, which the dashboard shows without a score")
        XCTAssertEqual(c.exchange.map(\.kind), [.rst])
        XCTAssertFalse(c.cabrillo.submittable, "'No other file types are supported at this time.'")
        XCTAssertEqual(c.cqLabel, "POTA")
    }

    func testTheWeekendIsTheHomePages() throws {
        let window = try XCTUnwrap(try tspota.schedule?.first)
        XCTAssertEqual(try tspota.schedule?.count, 1)
        XCTAssertEqual(window.start, Self.start, "Friday, April 16 @ 7:00 PM CDT (Saturday 4/17 00:00 UTC)")
        XCTAssertEqual(window.end, Self.start.addingTimeInterval(48 * 3600), "(Monday 4/19 00:00 UTC)")
    }

    func testEveryBandButTheFourTheRulesLeaveOut() throws {
        XCTAssertEqual(try tspota.bands, Band.allCases.filter { ![.m60, .m30, .m17, .m12].contains($0) })
        XCTAssertEqual(ModeCatalog.offered(classes: try tspota.modeClasses, excluding: try tspota.excludedRawModes),
                       ModeCatalog.offered, "'Operation in all modes is permitted.'")
    }

    func testTheEightyParks() throws {
        let parks = try XCTUnwrap(try tspota.tokenSet(id: "tspotaParks"))
        XCTAssertEqual(parks.tokens.count, 80)
        XCTAssertEqual(parks.abbrs.count, 80)
        // The irregular ones: out of the 2983-3061 run, or out of alphabetical order in it.
        for (ref, name) in ["US-3051": "Ray Roberts Lake State Park", "US-3496": "Davis Hill State Park",
                            "US-13588": "Post Oak Ridge State Park", "US-3047": "Palo Pinto Mountains State Park",
                            "US-3037": "Martin Dies, Jr. State Park", "US-3000": "Cooper Lake State Park"] {
            XCTAssertEqual(parks.token(for: ref)?.name, name)
        }
        XCTAssertFalse(parks.accepts("US-3007"), "not in the sponsor's directory")
    }

    func testNotesAndCaveats() throws {
        let c = try tspota
        let notes = try XCTUnwrap(c.notes)
        XCTAssertTrue(notes.hasPrefix("verified: partial"))
        XCTAssertTrue(notes.contains("fetched 2026-12-22"))
        XCTAssertEqual(c.caveats.count, 8)
        for caveat in c.caveats { XCTAssertTrue(notes.contains(try XCTUnwrap(caveat.detail)), caveat.summary) }
        XCTAssertFalse(c.caveats.contains { $0.kind == .scoreAffecting || $0.kind == .exportBlocking })
    }

    // MARK: Points and dupes

    func testPhoneAndDigitalPayOneAndCWTwo() throws {
        let s = try score([row("K5A", 0, their: "US-3051"), row("K5A", 1, mode: .digital, their: "US-3051"),
                           row("K5A", 2, mode: .cw, their: "US-3051")])
        XCTAssertEqual(s.qsoPoints, 1 + 1 + 2)
    }

    func testOncePerBandPerModePerPark() throws {
        let s = try score([
            row("K5A", 0, their: "US-3051"),
            row("K5A", 1, their: "US-3051"),                                  // dupe
            row("K5A", 2, band: .m40, their: "US-3051"),
            row("K5A", 3, their: "US-3000"),
            row("K5A", 4, mode: .digital, raw: "FT8", their: "US-3000"),
            row("K5A", 5, mode: .digital, raw: "FT4", their: "US-3000"),      // "Each mode (FT8, FT4, RTTY, etc.)…"
            row("K5A", 24 * 60, their: "US-3051"),                            // a new day is not a new contact
        ])
        XCTAssertEqual(s.validQSOs, 5)
        XCTAssertEqual(s.dupeCount, 2)
    }

    // MARK: Hunters

    func testAHunterScoresTexasParksOnly() throws {
        let s = try score([row("K5A", 0, their: "US-3051"), row("K5B", 1, mode: .cw, their: "US-3000"),
                           row("K5C", 2, their: "US-0001"), row("K5D", 3)], power: .qrp)
        XCTAssertEqual(s.outOfScopeCount, 2)
        XCTAssertEqual(s.qsoPoints, 3)
        XCTAssertEqual(s.total, 3 * (3 + 2), "3 points × (QRP 3 + 2 parks)")
    }

    // MARK: Activators

    /// "total QSO points X (power multiplier + … worked multiplier + … activated multiplier) + bonus points"
    func testAnActivatorsScoreIsTheSponsorsSum() throws {
        let rows = activation("US-3051") + activation("US-3000", from: 100, mode: .cw)
            + [row("W5P2P", 200, my: "US-3000", their: "US-3059"), row("K5LRK", 201, my: "US-3000")]
        let s = try score(rows, photo: true)
        XCTAssertEqual(s.qsoPoints, 10 + 20 + 1 + 1)
        XCTAssertEqual(s.workedValues(classID: "park"), ["US-3059"])
        XCTAssertEqual(s.workedValues(classID: "parkActivated"), ["US-3051", "US-3000"])
        XCTAssertEqual(s.bonusPoints, 5 + 50)
        XCTAssertEqual(s.total, 32 * (2 + 1 + 2) + 55)
    }

    func testNineContactsDoNotActivateAPark() throws {
        XCTAssertEqual(try score(activation("US-3051", count: 9)).total, 9 * 2)
        XCTAssertEqual(try score(activation("US-3051", count: 10)).total, 10 * (2 + 1))
    }

    func testAnActivatorOutsideTexasIsAHunter() throws {
        let s = try score(activation("US-0001") + [row("K5A", 50, my: "US-0001", their: "US-3051")])
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertEqual(s.total, 1 * (2 + 1))
    }

    // MARK: Bonuses

    func testTheHostClubPaysFiveOnce() throws {
        let s = try score([row("K5LRK", 0, their: "US-3051"), row("K5LRK", 1, band: .m40, their: "US-3051")])
        XCTAssertEqual(s.bonusPoints, 5)
        XCTAssertEqual(try score([row("K5LRK", 0)]).bonusPoints, 0, "not a contest contact")
    }

    func testMoreThanThreeParksIsFour() throws {
        let parks = ["US-3051", "US-3000", "US-3059", "US-3005"]
        func rows(_ n: Int) -> [QSO] { parks.prefix(n).enumerated().flatMap { activation($1, from: $0 * 60) } }
        XCTAssertEqual(try score(rows(3)).bonusPoints, 0)
        XCTAssertEqual(try score(rows(4)).bonusPoints, 50)
    }

    func testOneActivatorInThreeParks() throws {
        let parks = ["US-3051", "US-3000", "US-3059"]
        XCTAssertEqual(try score(parks.enumerated().map { row("K5A", $0, their: $1) }).bonusPoints, 50)
        XCTAssertEqual(try score(parks.enumerated().map { row("K5\($0)A", $0, their: $1) }).bonusPoints, 0)
    }

    // MARK: The sidebar and the exports

    func testTheSidebarListsParksPowerAndBonuses() throws {
        let c = try tspota
        var log = ContestLog(partyID: "tspota")
        log.station.categoryPower = .low
        log.qsos = activation("US-3051") + [row("K5LRK", 60, my: "US-3051", their: "US-3051")]
        let board = try XCTUnwrap(ContestScoreboard.ownExchange(log: log, contest: c, score: ScoreEngine.score(log: log, contest: c)))
        XCTAssertEqual(board.classes.map(\.title), ["Parks worked", "Parks activated"])
        XCTAssertEqual(board.classes.map(ScoreSidebar.contestCounts), ["1/80", "1"])
        XCTAssertEqual(board.factors.map(\.value), ["+2"])
        XCTAssertEqual(board.bonuses.map(\.value), ["+5", "+50", "+50", "+50"])
        XCTAssertEqual(board.bonuses.map(\.claimed), [true, false, false, false])
    }

    /// "You can combine all your activations into one log as long as the
    /// <MY_SIG_INFO> field indicates the activated park number for every QSO";
    /// "sig_info is required for … every activator Park to Park QSO".
    func testTheADIFCarriesBothParks() throws {
        var log = ContestLog(partyID: "tspota")
        log.station.callsign = "W5AAA"
        log.qsos = [row("K5A", 0, my: "US-3051"), row("K5B", 1, my: "US-3000", their: "US-3059")]
        let adif = AdifExporter.export(log: log, contest: try tspota)
        for field in ["<my_sig_info:7>US-3051", "<my_sig_info:7>US-3000", "<sig_info:7>US-3059"] {
            XCTAssertTrue(adif.contains(field), field)
        }
    }

    /// Setup says what this contest is, and the dashboard's list has its dates.
    func testItIsListedAmongTheUpcomingContests() throws {
        let c = try tspota
        let list = UpcomingContests.upcoming(now: Self.start.addingTimeInterval(-86_400), parties: [], contests: [c],
                                             calendar: nil, records: [])
        XCTAssertEqual(list.map(\.partyID), ["tspota"])
        XCTAssertEqual(list.first?.isApproved, false, "not a State QSO Party")
    }
}
