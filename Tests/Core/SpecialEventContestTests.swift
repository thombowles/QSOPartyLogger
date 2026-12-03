import XCTest
@testable import QSOPartyLogger

/// The bundled Special Event Station contest — a general, score-free log
/// for operating an event callsign (W1AW/5, a club's anniversary call). It
/// has no sponsor and no rules of its own; what is banked is the ADIF
/// definitions its export follows and one event's operator guidelines as the
/// example. Spec: docs/superpowers/specs/
/// 2026-12-03-special-event-station-design.md; sources in
/// docs/research/specialevent/SOURCES.md.
final class SpecialEventContestTests: XCTestCase {

    private var event: ContestDefinition {
        get throws {
            try XCTUnwrap(ContestCatalog.loadBundled(bundle: .main)
                .first { $0.id == "specialevent" },
                "specialevent.json must be bundled and decodable")
        }
    }

    func testBundledAndValid() throws {
        let contest = try event
        XCTAssertNoThrow(try contest.validate())
        XCTAssertEqual(contest.name, "Special Event Station")
        XCTAssertEqual(contest.family, .specialEvent,
                       "its own family: the dashboard reads 'program' as POTA")
    }

    func testShape() throws {
        let contest = try event
        XCTAssertTrue(contest.eventStation)
        XCTAssertFalse(contest.potaProgram, "not POTA: no parks, no UTC-day dupes, no park files")
        XCTAssertEqual(contest.entryRow,
                       EntryRowTraits(state: true, notes: true, reportsInSpaceCycle: true))
        XCTAssertEqual(contest.cqLabel, "{EVENT}")
        XCTAssertTrue(contest.enrichFromCallbook)
        XCTAssertFalse(contest.cabrillo.submittable, "no sponsor takes a Cabrillo file for this")
        XCTAssertNil(contest.schedule, "an event runs when the event says, not when the app does")
        XCTAssertTrue(contest.multipliers.isEmpty)
        XCTAssertEqual(contest.points.map(\.points), [0])
        XCTAssertTrue(contest.bonuses.isEmpty)
        XCTAssertNil(contest.scoreFactors)
        XCTAssertEqual(contest.dupe.scope, .bandMode)
        XCTAssertFalse(contest.dupe.utcDay)
        XCTAssertFalse(contest.dupe.perMyPark)
    }

    /// The log type has no rules, so it narrows nothing: the app's whole
    /// vocabulary. An event's own band rules (WAS-250: "excluding 60
    /// Meters") are the operator's to follow.
    func testEveryBandAndModeTheAppKnows() throws {
        let contest = try event
        XCTAssertEqual(contest.bands, Band.allCases)
        XCTAssertEqual(contest.modeClasses, ModeClass.allCases)
        XCTAssertNil(contest.allowedRawModes)
        XCTAssertEqual(contest.excludedRawModes, [])
        XCTAssertEqual(contest.bands,
                       try XCTUnwrap(ContestCatalog.contest(id: "pota")).bands,
                       "the same list POTA carries")
    }

    func testExchangeIsRSTOnly() throws {
        let contest = try event
        XCTAssertEqual(contest.exchange.map(\.kind), [.rst])
        XCTAssertFalse(contest.exchange.contains { $0.id == ExchangeElementID.location },
                       "no location element: the row has no exchange field")
    }

    func testScoresZero() throws {
        let contest = try event
        var log = ContestLog(partyID: "specialevent")
        log.qsos = [Band.m40, .m20, .m15].enumerated().map { index, band in
            QSO(call: "K\(index + 1)ABC", band: band, modeClass: .cw, rawMode: "CW",
                sent: [ExchangeElementID.rst: "599"],
                rcvd: [ExchangeElementID.rst: "599"])
        }
        let score = ScoreEngine.score(log: log, contest: contest)
        XCTAssertEqual(score.total, 0)
        XCTAssertEqual(score.validQSOs, 3)
    }

    /// The same call twice on one band and mode is flagged, and — unlike
    /// POTA — a new UTC day does not make it new again.
    func testADupeIsFlaggedAcrossDays() throws {
        let contest = try event
        var log = ContestLog(partyID: "specialevent")
        let start = Date(timeIntervalSince1970: 1_797_400_000)
        func row(_ band: Band, after seconds: TimeInterval) -> QSO {
            QSO(timestampUTC: start.addingTimeInterval(seconds),
                call: "K1ABC", band: band, modeClass: .cw, rawMode: "CW",
                sent: [ExchangeElementID.rst: "599"], rcvd: [ExchangeElementID.rst: "599"])
        }
        let first = row(.m20, after: 0)
        let nextDay = row(.m20, after: 86_400)
        let otherBand = row(.m40, after: 90_000)
        log.qsos = [first, nextDay, otherBand]
        let score = ScoreEngine.score(log: log, contest: contest)
        XCTAssertEqual(score.dupeRowIDs, [nextDay.id])
    }

    func testDefaultCQNamesTheEvent() throws {
        let sets = MessageSets.defaults(for: try event)
        XCTAssertEqual(sets.run[0], "CQ {EVENT} {MYCALL}")
        XCTAssertEqual(sets.run[1], "{CALL} {RST}")
        XCTAssertFalse(sets.run.joined().contains("{EXCH}"))
        // What that keys, named and unnamed.
        XCTAssertEqual(AppSettings.expandMacros(sets.run[0], myCall: "W1AW/5", call: "", rst: "",
                                                exchange: "", event: "WAS-250"), "CQ WAS-250 W1AW/5")
        XCTAssertEqual(AppSettings.expandMacros(sets.run[0], myCall: "W1AW/5", call: "", rst: "",
                                                exchange: ""), "CQ W1AW/5")
    }

    func testStandaloneCatalogListsItBesidePota() {
        let ids = ContestCatalog.standalone(bundle: .main).map(\.id)
        XCTAssertTrue(ids.contains("pota"))
        XCTAssertTrue(ids.contains("specialevent"))
    }

    func testNotesSayThereAreNoSponsorRulesAndPointAtTheSources() throws {
        let notes = try XCTUnwrap(try event.notes)
        XCTAssertTrue(notes.contains("NO SPONSOR AND NO RULES OF ITS OWN"))
        XCTAssertTrue(notes.contains("adif.org/314"))
        XCTAssertTrue(notes.contains("fetched 2026-12-03"))
        XCTAssertTrue(notes.contains("docs/research/specialevent/SOURCES.md"))
    }
}
