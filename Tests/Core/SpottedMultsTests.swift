import XCTest
@testable import QSOPartyLogger

/// Which spots are multipliers this log still needs, and which station a click
/// on one means (design 2026-12-23).
final class SpottedMultsTests: XCTestCase {

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func spot(_ call: String, _ kHz: Double, comment: String = "", county: String? = nil,
                      park: String? = nil, age: TimeInterval = 0, source: SpotSource = .cluster) -> Spot {
        Spot(call: call, freqKHz: kHz, spotter: "W3LPL", comment: comment,
             receivedAt: Self.now.addingTimeInterval(-age), county: county, source: source, park: park)
    }

    private func contest(_ id: String) throws -> ContestDefinition {
        try XCTUnwrap(ContestCatalog.loadBundled(bundle: .main).first { $0.id == id })
    }

    private func archive(_ call: String, _ loc: String, contest: String, county: Bool = false,
                         rcvd: [String: String] = [:]) -> StationMemory.Index {
        StationMemory.Index(byCall: [call: [StationMemory.ArchiveEntry(
            call: call, theirLoc: loc, partyID: contest, year: 2025, timestampUTC: Self.now,
            isCountyOfItsParty: county, rcvd: rcvd)]])
    }

    // A QSO party: ALQP, worked from Texas. Counties count once per mode.

    private func alqpLog(_ rows: [QSO] = []) -> ContestLog {
        var log = ContestLog(partyID: "alqp")
        log.station.callsign = "KE5CW"
        log.myLocation = .outOfState(location: "TX")
        log.qsos = rows
        return log
    }

    private func alqpRow(_ call: String, _ county: String, band: Band = .m40, mode: ModeClass = .cw) -> QSO {
        QSO(timestampUTC: Self.now, call: call, band: band, modeClass: mode, rawMode: mode == .cw ? "CW" : "SSB",
            rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: county)
    }

    private func alqp(_ spots: [Spot], log: ContestLog, archive: StationMemory.Index = .empty,
                      options: SpotFilter.Options = .init()) throws -> [SpottedMult] {
        let party = try XCTUnwrap(PartyCatalog.party(id: "alqp"))
        var finder = try XCTUnwrap(SpottedMultFinder(log: log, party: party, contest: nil, archive: archive))
        return finder.find(in: spots, options: options,
                           current: ScoreEngine.score(log: log, party: party).multiplierKeys, now: Self.now)
    }

    private func own(_ id: String, _ spots: [Spot], call: String = "KE5CW", side: String? = nil, rows: [QSO] = [],
                     archive: StationMemory.Index = .empty) throws -> [SpottedMult] {
        let rules = try contest(id)
        var log = ContestLog(partyID: id)
        log.station.callsign = call
        log.sideID = side ?? rules.sides[0].id
        log.qsos = rows
        var finder = try XCTUnwrap(SpottedMultFinder(log: log, party: nil, contest: rules, archive: archive))
        return finder.find(in: spots, current: ScoreEngine.score(log: log, contest: rules).multiplierKeys, now: Self.now)
    }

    // MARK: A party

    func testASpotThatNamesANeededCountyIsThatMultiplier() throws {
        let found = try alqp([spot("K4EES", 7030, county: "BALD", source: .hub)], log: alqpLog())
        XCTAssertEqual(found.map(\.mult), [.init(classID: "county", value: "BALD")])
        XCTAssertEqual(found.first?.basis, .spot)
        XCTAssertEqual(found.first?.band, .m40)
        XCTAssertEqual(found.first?.mode, .cw)
    }

    func testACountyHeldInThatModeIsNotMarkedAndTheOtherModeIs() throws {
        let log = alqpLog([alqpRow("K4AAA", "BALD")])
        XCTAssertEqual(try alqp([spot("K4EES", 7030, county: "BALD", source: .hub)], log: log), [])
        XCTAssertEqual(try alqp([spot("K4EES", 7200, county: "BALD", source: .hub)], log: log).map(\.key.scope),
                       [ModeClass.phone.rawValue])
    }

    func testAClusterSpotIsLookedUpAndAnUnknownStationMarksNothing() throws {
        XCTAssertEqual(try alqp([spot("K4EES", 7030)], log: alqpLog()), [])
        let found = try alqp([spot("K4EES", 7030)], log: alqpLog(),
                             archive: archive("K4EES", "BALD", contest: "alqp", county: true))
        XCTAssertEqual(found.map(\.mult.value), ["BALD"])
        XCTAssertEqual(found.first?.basis, .archive)
    }

    func testARoverWorkedInOneCountyIsMarkedInTheNextEvenWithWorkedHidden() throws {
        let log = alqpLog([alqpRow("K4EES", "MDSN")])
        let options = SpotFilter.Options(hideWorked: true, workedCalls: ["K4EES"])
        let found = try alqp([spot("K4EES", 7030, county: "BALD", source: .hub)], log: log, options: options)
        XCTAssertEqual(found.map(\.mult.value), ["BALD"])
    }

    func testTheOtherBandMapFiltersApply() throws {
        let spots = [spot("K4EES", 7030, county: "BALD", source: .hub)]
        XCTAssertEqual(try alqp(spots, log: alqpLog(), options: .init(bands: [.m20])), [])
        XCTAssertEqual(try alqp(spots, log: alqpLog(), options: .init(modes: [.phone])), [])
        XCTAssertEqual(try alqp(spots, log: alqpLog(), options: .init(sources: [.cluster])), [])
    }

    func testMyOwnSupersededAndWorkedMarkerSpotsMarkNothing() throws {
        var wrong = spot("K4EEZ", 7030, county: "BALD", source: .hub)
        wrong.isSuperseded = true
        XCTAssertEqual(try alqp([
            wrong,
            spot("KE5CW", 7030, county: "BALD", source: .hub),
            spot("K4EES", 7030, county: "BALD", source: .local),
        ], log: alqpLog()), [])
    }

    func testTheFinderFollowsTheLog() throws {
        let party = try XCTUnwrap(PartyCatalog.party(id: "alqp"))
        let spots = [spot("K4EES", 7030)]
        var finder = try XCTUnwrap(SpottedMultFinder(
            log: alqpLog(), party: party, contest: nil,
            archive: archive("K4EES", "BALD", contest: "alqp", county: true)))
        XCTAssertEqual(finder.find(in: spots, current: [], now: Self.now).map(\.mult.value), ["BALD"])
        // Worked on phone from Madison: this log now outranks the old one.
        let log = alqpLog([alqpRow("K4EES", "MDSN", mode: .phone)])
        finder.update(log: log)
        let current = ScoreEngine.score(log: log, party: party).multiplierKeys
        let found = finder.find(in: spots, current: current, now: Self.now)
        XCTAssertEqual(found.map(\.mult.value), ["MDSN"], "needed on CW still")
        XCTAssertEqual(found.first?.basis, .thisLog)
    }

    // MARK: Contests that are their own exchange spec

    func testARRLDXMarksACountryByItsCallsignPerBand() throws {
        let row = QSO(timestampUTC: Self.now, call: "DL1AAA", band: .m20, modeClass: .cw, rawMode: "CW",
                      sent: ["rst": "599"], rcvd: ["rst": "599", "power": "100"])
        let found = try own("arrldxcw", [spot("DL5XYZ", 14020), spot("DL5XYZ", 21020)], rows: [row])
        XCTAssertEqual(found.map(\.mult.classID), ["country"])
        XCTAssertEqual(found.map(\.band), [.m15], "Germany is held on 20 only")
        XCTAssertEqual(found.first?.basis, .callsign)
    }

    func testARRLDXMarksNoOneTheEntrantMayNotWork() throws {
        XCTAssertEqual(try own("arrldxcw", [spot("K1ABC", 14020), spot("VE3ABC", 14021)]), [])
    }

    func testADXEntrantNeedsTheStateLookedUp() throws {
        let known = archive("K1ABC", "", contest: "arrldxcw", rcvd: ["location": "CT", "state": "CT", "qth": "CT"])
        XCTAssertEqual(try own("arrldxcw", [spot("K1ABC", 14020)], call: "DL1AAA", side: "dx"), [])
        let found = try own("arrldxcw", [spot("K1ABC", 14020)], call: "DL1AAA", side: "dx", archive: known)
        XCTAssertEqual(found.map(\.mult), [.init(classID: "state", value: "CT")])
        XCTAssertEqual(found.first?.basis, .archive)
    }

    func testSweepstakesMarksASectionRememberedFromAnEarlierLog() throws {
        let known = archive("K5NA", "", contest: "arrlsscw", rcvd: ["section": "STX"])
        let found = try own("arrlsscw", [spot("K5NA", 14020)], archive: known)
        XCTAssertEqual(found.map(\.mult), [.init(classID: "section", value: "STX")])
        XCTAssertFalse(try XCTUnwrap(found.first).basis.isCertain)
    }

    func testWPXMarksANewPrefix() throws {
        XCTAssertEqual(try own("cqwpxrtty", [spot("DL5XYZ", 14085, comment: "RTTY")]).map(\.mult),
                       [.init(classID: "prefix", value: "DL5")])
    }

    /// The comment outranks the band plan: a mode that does not count here is
    /// not a multiplier, wherever it is.
    func testASpotInAModeTheContestDoesNotCountMarksNothing() throws {
        XCTAssertEqual(try own("arrldxcw", [spot("DL5XYZ", 14074, comment: "FT8 -12 dB")]), [])
        XCTAssertEqual(try own("cqwpxrtty", [spot("DL5XYZ", 14080, comment: "FT8 -12 dB")]), [])
    }

    func testAnActivatorAtANewParkIsMarkedThoughWorkedBefore() throws {
        let rules = try contest("tspota")
        let parks = try XCTUnwrap(ScoreEngine.listedParks(rules)).sorted()
        let row = QSO(timestampUTC: Self.now, call: "K5AAA", band: .m40, modeClass: .cw, rawMode: "CW",
                      sent: ["rst": "599"], rcvd: ["rst": "599"], theirPotaRefs: [parks[0]])
        XCTAssertEqual(try own("tspota", [spot("K5AAA", 7030, park: parks[0], source: .pota)], rows: [row]), [])
        XCTAssertEqual(try own("tspota", [spot("K5AAA", 7030, park: parks[1], source: .pota)], rows: [row]).map(\.mult.value),
                       [parks[1]])
    }

    func testAContestWithNoMultipliersMarksNothing() throws {
        XCTAssertEqual(try own("arrlfd", [spot("DL5XYZ", 14020), spot("K1ABC", 14021)]), [])
    }

    /// What a mark promises is what logging the contact pays: every key found
    /// is one the engine then credits.
    func testAMarkedMultiplierIsTheOneTheEngineCredits() throws {
        let party = try XCTUnwrap(PartyCatalog.party(id: "alqp"))
        var log = alqpLog([alqpRow("K4AAA", "BALD")])
        let one = try XCTUnwrap(try alqp([spot("K4EES", 7030, county: "MDSN", source: .hub)], log: log).first)
        log.qsos.append(alqpRow("K4EES", "MDSN"))
        XCTAssertTrue(ScoreEngine.score(log: log, party: party).multiplierKeys.contains(one.key))
    }

    // MARK: The board

    private func made(_ call: String, _ kHz: Double, value: String = "BALD", basis: SpottedMult.Basis = .spot,
                      age: TimeInterval = 0) -> SpottedMult {
        let s = spot(call, kHz, age: age)
        let mode = SpotFilter.modeClass(freqKHz: kHz, comment: "")
        return SpottedMult(key: .init(classID: "county", value: value, scope: mode.rawValue), spot: s,
                           band: s.band!, mode: mode, basis: basis)
    }

    func testABoardDropsWhatTheLogHasSinceEarned() {
        let board = SpottedMultBoard([made("K4A", 7030), made("K4B", 7200)])
        XCTAssertEqual(board.open("county", "BALD", held: []).map(\.call), ["K4A", "K4B"])
        let cw = ScoreEngine.MultKey(classID: "county", value: "BALD", scope: ModeClass.cw.rawValue)
        XCTAssertEqual(board.open("county", "BALD", held: [cw]).map(\.call), ["K4B"])
    }

    func testABoardListsThisBandsValuesFirst() {
        let board = SpottedMultBoard([made("K4A", 14030, value: "AAAA"), made("K4B", 7030, value: "ZZZZ")])
        XCTAssertEqual(board.openValues("county", band: .m40, held: []), ["ZZZZ", "AAAA"])
        XCTAssertEqual(board.openValues("state", band: .m40, held: []), [])
    }

    func testAReSpotInPlaceLeavesTheBoardEqual() {
        XCTAssertEqual(SpottedMultBoard([made("K4A", 7030, age: 300)]), SpottedMultBoard([made("K4A", 7030)]))
    }

    // MARK: Which station a click means

    func testRankingIsBandThenModeThenCertaintyThenNewest() {
        let ranked = SpottedMult.ranked([
            made("FAR", 14250, age: 0),
            made("FARCW", 14030, age: 0),
            made("HERESSB", 7200, age: 0),
            made("GUESS", 7031, basis: .callHistory, age: 0),
            made("OLD", 7032, age: 600),
            made("NEW", 7033, age: 60),
        ], band: .m40, mode: .cw)
        XCTAssertEqual(ranked.map(\.spot.call), ["NEW", "OLD", "GUESS", "HERESSB", "FARCW", "FAR"])
    }

    func testClickingAgainVisitsEveryStationBeforeRepeating() throws {
        let all = [made("A", 7030), made("B", 14030), made("C", 21030)]
        let mult = all[0].mult
        var cycle = SpottedMultCycle()
        var at: Double? = 7000
        var band = Band.m40
        var calls: [String] = []
        for _ in 0..<4 {
            let pick = try XCTUnwrap(cycle.pick(mult, from: SpottedMult.ranked(all, band: band, mode: .cw), atKHz: at))
            calls.append(pick.spot.call)
            at = pick.spot.freqKHz
            band = pick.band
        }
        XCTAssertEqual(Set(calls.prefix(3)), ["A", "B", "C"])
        XCTAssertNotEqual(calls[3], calls[2])
    }

    func testAClickAfterTuningAwayReturnsToTheBest() {
        let all = [made("A", 7030, age: 0), made("B", 7035, age: 60)]
        var cycle = SpottedMultCycle()
        XCTAssertEqual(cycle.pick(all[0].mult, from: all, atKHz: 7000)?.spot.call, "A")
        XCTAssertEqual(cycle.pick(all[0].mult, from: all, atKHz: 7050)?.spot.call, "A")
        XCTAssertEqual(cycle.pick(all[0].mult, from: all, atKHz: 7030.1)?.spot.call, "B")
    }

    func testTheOnlyStationIsPickedEveryTimeAndNoneIsNil() {
        var cycle = SpottedMultCycle()
        let one = made("A", 7030)
        XCTAssertEqual(cycle.pick(one.mult, from: [one], atKHz: 7000)?.spot.call, "A")
        XCTAssertEqual(cycle.pick(one.mult, from: [one], atKHz: 7030)?.spot.call, "A")
        XCTAssertNil(cycle.pick(one.mult, from: [], atKHz: 7030))
    }

    // MARK: The mode the spotter wrote

    func testCommentMode() {
        XCTAssertEqual(SpotFilter.commentMode("CW 22 dB 25 WPM CQ")?.mode, .cw)
        XCTAssertEqual(SpotFilter.commentMode("ft8 -12 dB")?.token, "FT8")
        XCTAssertNil(SpotFilter.commentMode("tnx QSO K5CW"))
        XCTAssertNil(SpotFilter.commentMode(""))
    }
}
