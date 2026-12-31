import XCTest
@testable import QSOPartyLogger

/// What the two weekends of the ARRL International DX Contest share: one
/// rules document governs both ("One contest period is CW-only and one is
/// Phone-only"), so the rule tests are written once, here, and run against
/// each bundled file by its own test class — `ARRLDXCWTests` below and
/// `ARRLDXSSBTests` in its own file. Every expectation is the sponsor's
/// sentence, quoted where it is asserted; the research is
/// docs/research/arrldx_rules.md.
///
/// Rows are built the way the log holds them: a W/VE entrant's row carries a
/// received power, a DX entrant's a received state or province.
final class ARRLDXHarness {
    let contest: ContestDefinition
    /// The one mode class the weekend runs.
    let mode: ModeClass
    private var minute = 0

    /// The **bundled** file — `loadBundled`, so a user file of the same id
    /// can never stand in for it.
    init(id: String, file: StaticString = #filePath, line: UInt = #line) throws {
        contest = try XCTUnwrap(ContestCatalog.loadBundled(bundle: .main).first { $0.id == id },
                                "\(id).json must be bundled and decodable", file: file, line: line)
        mode = try XCTUnwrap(contest.modeClasses.first, file: file, line: line)
    }

    // MARK: Builders

    var report: String { mode == .phone ? "59" : "599" }
    var otherMode: ModeClass { mode == .phone ? .cw : .phone }

    static func utc(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    private static func raw(_ mode: ModeClass) -> String {
        mode == .phone ? "SSB" : mode == .cw ? "CW" : "RTTY"
    }

    /// The next minute of the weekend, from its opening instant.
    private func nextMinute() -> Date {
        minute += 1
        return (contest.schedule?.first?.start ?? Date(timeIntervalSince1970: 0)).addingTimeInterval(Double(minute) * 60)
    }

    /// A row in a W/VE entrant's log: a report and Texas sent, a report and
    /// a power received ("DX stations send a signal report and power").
    func gotPower(_ call: String, _ band: Band = .m20, _ power: String? = "100", mode: ModeClass? = nil) -> QSO {
        let m = mode ?? self.mode
        var rcvd = ["rst": report]
        if let power { rcvd["power"] = power }
        return QSO(timestampUTC: nextMinute(), call: call, band: band, modeClass: m, rawMode: Self.raw(m),
                   sent: ["rst": report, "location": "TX"], rcvd: rcvd)
    }

    /// A row in a DX entrant's log: a report and a power sent, a report and
    /// a state or province received ("W/VE stations send a signal report and
    /// their state or province").
    func gotPlace(_ call: String, _ band: Band = .m20, _ place: String? = "CT", mode: ModeClass? = nil) -> QSO {
        let m = mode ?? self.mode
        var rcvd = ["rst": report]
        if let place { rcvd["location"] = place }
        return QSO(timestampUTC: nextMinute(), call: call, band: band, modeClass: m, rawMode: Self.raw(m),
                   sent: ["rst": report, "power": "100"], rcvd: rcvd)
    }

    func wveLog(_ rows: [QSO], call: String = "KE5CW", configure: (inout ContestLog) -> Void = { _ in }) -> ContestLog {
        var log = ContestLog(partyID: contest.id)
        log.station.callsign = call
        log.sideID = "wve"
        log.sentExchange = ["location": ["TX"]]
        log.qsos = rows
        configure(&log)
        return log
    }

    func dxLog(_ rows: [QSO], call: String = "DL1QPL", configure: (inout ContestLog) -> Void = { _ in }) -> ContestLog {
        var log = ContestLog(partyID: contest.id)
        log.station.callsign = call
        log.sideID = "dx"
        log.sentExchange = ["power": ["100"]]
        log.qsos = rows
        configure(&log)
        return log
    }

    func score(_ log: ContestLog) -> ScoreEngine.ScoreBreakdown {
        ScoreEngine.score(log: log, contest: contest)
    }

    /// `value|scope` for one class's keys — `DL|20m`.
    func keys(_ s: ScoreEngine.ScoreBreakdown, _ classID: String) -> Set<String> {
        Set(s.multiplierKeys.filter { $0.classID == classID }.map { "\($0.value)|\($0.scope)" })
    }

    private func element(_ id: String, file: StaticString, line: UInt) throws -> ExchangeElement {
        try XCTUnwrap(contest.exchange.first { $0.id == id }, "no \(id) element", file: file, line: line)
    }

    private func isAccepted(_ result: Result<[String], ExchangeValidator.Failure>) -> Bool {
        if case .success = result { return true }
        return false
    }

    /// Whitespace-split — the designated specification: "All of the major
    /// contest sponsors will also accept the fields in any column as long as
    /// there is a space between each item."
    static func fields(_ line: String) -> [String] {
        line.split(separator: " ").map(String.init)
    }

    /// The Saturdays of a month whose Sunday falls in the same month — its
    /// "full weekends" — as UTC midnights.
    static func fullWeekends(year: Int, month: Int) -> [Date] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return (1...31).compactMap { day -> Date? in
            let date = utc(year, month, day)
            let sunday = date.addingTimeInterval(86_400)
            guard calendar.component(.month, from: date) == month, calendar.component(.weekday, from: date) == 7,
                  calendar.component(.month, from: sunday) == month else { return nil }
            return date
        }
    }

    // MARK: Shape

    /// "W/VE stations may only contact DX stations. DX stations may only
    /// contact W/VE stations." — two sides, each paired with the other, and
    /// each receiving what the other sends.
    func assertShape(file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertNoThrow(try contest.validate(), file: file, line: line)
        XCTAssertEqual(contest.schemaVersion, 2, file: file, line: line)
        XCTAssertEqual(contest.family, .dx, file: file, line: line)
        XCTAssertEqual(contest.sponsor, "American Radio Relay League (ARRL), contests.arrl.org", file: file, line: line)
        // "Use only the 1.8, 3.5, 7, 14, 21, and 28 MHz bands."
        XCTAssertEqual(contest.bands, [.m160, .m80, .m40, .m20, .m15, .m10], file: file, line: line)

        XCTAssertEqual(contest.sides.map(\.id), ["wve", "dx"], "first match wins: W/VE, then everyone else", file: file, line: line)
        let wve = try XCTUnwrap(contest.side(id: "wve"), file: file, line: line)
        XCTAssertEqual(wve.predicate, SidePredicate(kind: .dxccIn, codes: [291, 1]), "the United States and Canada", file: file, line: line)
        XCTAssertEqual(wve.workedPredicate, wve.predicate, file: file, line: line)
        XCTAssertEqual(contest.side(id: "dx")?.workedPredicate, .always, file: file, line: line)
        XCTAssertEqual(contest.pairing, ["wve": ["dx"], "dx": ["wve"]], file: file, line: line)
        XCTAssertEqual(contest.workableSides(for: "wve"), ["dx"], file: file, line: line)
        XCTAssertEqual(contest.workableSides(for: "dx"), ["wve"], file: file, line: line)

        // "W/VE stations send a signal report and their state or province."
        // "DX stations send a signal report and power as a number or abbreviation."
        XCTAssertEqual(contest.exchange.map(\.id), ["rst", "location", "power"], file: file, line: line)
        XCTAssertEqual(contest.exchange.map(\.kind), [.rst, .token, .power], file: file, line: line)
        XCTAssertEqual(contest.sentElements(for: "wve").map(\.id), ["rst", "location"], file: file, line: line)
        XCTAssertEqual(contest.sentElements(for: "dx").map(\.id), ["rst", "power"], file: file, line: line)
        XCTAssertEqual(contest.receivedElements(for: "wve").map(\.id), ["rst", "power"], file: file, line: line)
        XCTAssertEqual(contest.receivedElements(for: "dx").map(\.id), ["rst", "location"], file: file, line: line)
        let location = try element("location", file: file, line: line)
        XCTAssertEqual(location.id, ExchangeElementID.location, "the id the exporters and the row read", file: file, line: line)
        XCTAssertEqual(location.sentBy["wve"]?.sets, ["states", "provinces"], file: file, line: line)
        XCTAssertNil(location.sentBy["wve"]?.multi, "one state or province, never a line", file: file, line: line)
        XCTAssertTrue(location.fixed, file: file, line: line)
        XCTAssertTrue(location.required, file: file, line: line)
        let power = try element("power", file: file, line: line)
        XCTAssertTrue(power.fixed, file: file, line: line)
        XCTAssertTrue(power.required, file: file, line: line)

        // "QSO points: Each contact counts for three (3) points."
        XCTAssertEqual(contest.points.map(\.points), [3], file: file, line: line)
        XCTAssertTrue(contest.points.allSatisfy { $0.when.isEmpty }, "three, whoever and wherever", file: file, line: line)
        // "Contact each station only once per band."
        XCTAssertEqual(contest.dupe, DupeRule(scope: .band), file: file, line: line)

        // "Multipliers count once per band."
        XCTAssertEqual(contest.multipliers.map(\.id), ["country", "state", "province"], file: file, line: line)
        XCTAssertEqual(contest.multipliers.map(\.counting),
                       [["wve": .perBand], ["dx": .perBand], ["dx": .perBand]], file: file, line: line)
        let country = try XCTUnwrap(contest.multipliers.first?.resolvers.first, file: file, line: line)
        XCTAssertEqual(country.kind, .dxccEntity, file: file, line: line)
        XCTAssertEqual(country.from, .callsign, "'Call signs must indicate the DXCC entity of operation.'", file: file, line: line)
        XCTAssertEqual(country.exclude, [291, 1], "'DXCC entities (except USA and Canada)'", file: file, line: line)
        XCTAssertEqual(country.unlessSuffix, ["MM", "AM"], file: file, line: line)
        XCTAssertEqual(country.list, .arrlViaCTY, "DXCC entities, found through cty", file: file, line: line)
        XCTAssertEqual(contest.multipliers.map(\.roster), [nil, "states", "provinces"], file: file, line: line)

        // No bonus stations, no final-score multiplier, no time limit:
        // "Final score equals the total QSO points times the total
        // multipliers contacted." "There are no operating time restrictions
        // in any category."
        XCTAssertTrue(contest.bonuses.isEmpty, file: file, line: line)
        XCTAssertNil(contest.scoreFactors, file: file, line: line)
        XCTAssertNil(contest.operatingTime, file: file, line: line)
        XCTAssertTrue(contest.sideRules.isEmpty, file: file, line: line)
        XCTAssertTrue(contest.weeklySessions.isEmpty, file: file, line: line)

        XCTAssertEqual(contest.categories.`operator`, ["SINGLE-OP", "MULTI-OP", "CHECKLOG"], file: file, line: line)
        XCTAssertEqual(contest.categories.assisted, ["NON-ASSISTED", "ASSISTED"], file: file, line: line)
        XCTAssertEqual(contest.categories.power, ["HIGH", "LOW", "QRP"], file: file, line: line)
        XCTAssertEqual(contest.categories.band, ["ALL", "160M", "80M", "40M", "20M", "15M", "10M"], file: file, line: line)
        XCTAssertEqual(contest.categories.transmitter, ["ONE", "TWO", "UNLIMITED"], file: file, line: line)
        XCTAssertNil(contest.categories.overlay, "OPEN QUESTION 2: no published token for Limited Antennas", file: file, line: line)

        XCTAssertEqual(contest.cabrillo.location, .section, file: file, line: line)
        XCTAssertTrue(contest.cabrillo.transmitterColumn, file: file, line: line)
        XCTAssertTrue(contest.cabrillo.submittable, file: file, line: line)
    }

    // MARK: Exchange

    /// "DX stations send a signal report and power as a number or
    /// abbreviation." The rules' two sample contacts send `KW` and `500`.
    /// OPEN QUESTION 1, pinned: nothing but a number, K and KW is named, so
    /// nothing else is taken.
    func assertAWVEEntrantReceivesAPower(file: StaticString = #filePath, line: UInt = #line) throws {
        let power = try element("power", file: file, line: line)
        for good in ["KW", "K", "500", "100", "5", "1500", "5W", "100W", "1K", "1KW", "kw"] {
            XCTAssertEqual(ExchangeValidator.validate(good, element: power, contest: contest, side: "wve"),
                           .success([good.uppercased()]), good, file: file, line: line)
        }
        for bad in ["", "QRP", "HP", "1.5K", "1TT", "5NN", "TX", "CT", "KW1", "W"] {
            XCTAssertFalse(isAccepted(ExchangeValidator.validate(bad, element: power, contest: contest, side: "wve")),
                           "\(bad) is not a power", file: file, line: line)
        }
        // A W/VE entrant never receives a state or province: no DX station sends one.
        let location = try element("location", file: file, line: line)
        XCTAssertFalse(isAccepted(ExchangeValidator.validate("CT", element: location, contest: contest, side: "wve")),
                       file: file, line: line)
    }

    /// "W/VE stations send a signal report and their state or province. (See
    /// the ARRL Contest Multipliers List for a list of abbreviations.)" The
    /// list's abbreviations and nothing else: not Alaska or Hawaii, which
    /// "participate as DX stations"; not a DX station's own tokens; not an
    /// ARRL section; not the paper checklist's `PEI` and `NWT`.
    func assertADXEntrantReceivesAStateOrProvince(file: StaticString = #filePath, line: UInt = #line) throws {
        let location = try element("location", file: file, line: line)
        func validate(_ text: String) -> Result<[String], ExchangeValidator.Failure> {
            ExchangeValidator.validate(text, element: location, contest: contest, side: "dx")
        }
        for good in ["CT", "NM", "TX", "DC", "MD", "PA", "LA", "ON", "QC", "NF", "LB", "PE", "NT", "NU", "YT", "ct"] {
            XCTAssertEqual(validate(good), .success([good.uppercased()]), good, file: file, line: line)
        }
        for bad in ["AK", "HI", "DX", "PR", "VI", "NL", "DL", "JA", "G", "KH6", "KL7", "NTX", "EMA", "GTA", "100", "KW", "ZZ"] {
            XCTAssertFalse(isAccepted(validate(bad)), "\(bad) is not a state or province here", file: file, line: line)
        }
        XCTAssertEqual(validate("PEI"), .failure(.invalid("PEI", suggestions: ["PE"], hint: "state or province")),
                       "the list prints PE", file: file, line: line)
        XCTAssertEqual(validate("NWT"), .failure(.invalid("NWT", suggestions: ["NT"], hint: "state or province")),
                       "the list prints NT", file: file, line: line)
        XCTAssertEqual(validate(""), .failure(.empty(hint: "state or province")), file: file, line: line)
        XCTAssertEqual(validate("CT/MA"), .failure(.mixed(hint: "state or province")), "one at a time", file: file, line: line)
    }

    /// "DX stations count US states, the District of Columbia (DC), and
    /// Canadian Provinces and Territories plus Labrador (LB)." The list's 51
    /// United States rows less Alaska and Hawaii, and its 14 Canadian rows:
    /// 63 on each band.
    func assertTheRosterIsSixtyThree(file: StaticString = #filePath, line: UInt = #line) throws {
        let states = try XCTUnwrap(contest.tokenSets.first { $0.id == "states" }, file: file, line: line)
        let provinces = try XCTUnwrap(contest.tokenSets.first { $0.id == "provinces" }, file: file, line: line)
        XCTAssertEqual(contest.tokenSets.map(\.id), ["states", "provinces"], file: file, line: line)
        XCTAssertEqual(states.tokens.count, 49, "48 states and DC", file: file, line: line)
        XCTAssertEqual(provinces.tokens.count, 14, file: file, line: line)
        XCTAssertEqual(states.tokens.count + provinces.tokens.count, 63, file: file, line: line)
        XCTAssertEqual(Set(states.tokens.map(\.abbr)).count, 49, file: file, line: line)
        XCTAssertEqual(provinces.tokens.map(\.abbr).sorted(),
                       ["AB", "BC", "LB", "MB", "NB", "NF", "NS", "NT", "NU", "ON", "PE", "QC", "SK", "YT"], file: file, line: line)
        XCTAssertTrue(states.accepts("DC"), file: file, line: line)
        XCTAssertFalse(states.accepts("AK"), file: file, line: line)
        XCTAssertFalse(states.accepts("HI"), file: file, line: line)
        // No aliases: an accepted spelling is exactly a listed abbreviation.
        XCTAssertEqual(states.acceptedTokens, Set(states.tokens.map(\.abbr)), file: file, line: line)
        XCTAssertEqual(provinces.acceptedTokens, Set(provinces.tokens.map(\.abbr)), file: file, line: line)
        // The names are the Multipliers List's own.
        XCTAssertEqual(states.token(for: "DC")?.name, "District of Columbia", file: file, line: line)
        XCTAssertEqual(provinces.token(for: "NF")?.name, "Newfoundland and Labrador (VO1/VO2)", file: file, line: line)
        XCTAssertEqual(provinces.token(for: "LB")?.name, "Labrador (VO2)", file: file, line: line)
        XCTAssertEqual(states.term, "state", file: file, line: line)
        XCTAssertEqual(provinces.term, "province", file: file, line: line)
    }

    // MARK: A W/VE entrant

    /// "Each contact counts for three (3) points." "W/VE stations count DXCC
    /// entities (except USA and Canada)"; "Hawaii (KH6) and Alaska (KL7)
    /// count as DXCC entities."; "Multipliers count once per band." And a
    /// W/VE callsign is not a zero-point contact — it is no contact at all.
    func assertAWVEEntrantCountsEntitiesPerBand(file: StaticString = #filePath, line: UInt = #line) {
        let rows = [
            gotPower("DL1AA", .m20, "KW"),
            gotPower("DL2BB", .m20, "500"),      // the same entity on the same band: points only
            gotPower("DL1AA", .m40, "KW"),       // the same entity on a second band: a new multiplier
            gotPower("KH6ABC", .m20),            // Hawaii
            gotPower("AH6XX", .m20),             // Hawaii again, by another prefix
            gotPower("KL7AA", .m20),             // Alaska
            gotPower("RU1A", .m20, "KW"),        // the rules' own example call
            gotPower("CY9C", .m20),              // St. Paul Island
            gotPower("CY0S", .m20),              // Sable Island
            gotPower("KP4AA", .m20),             // Puerto Rico — a US callsign block, a DXCC entity
            gotPower("W1AW", .m20),              // W/VE: out of scope
            gotPower("VE3ABC", .m20),            // W/VE: out of scope
        ]
        let s = score(wveLog(rows))
        XCTAssertEqual(s.validQSOs, 10, file: file, line: line)
        XCTAssertEqual(s.qsoPoints, 30, "three each", file: file, line: line)
        XCTAssertEqual(Set(rows.prefix(10).map { s.pointsByRowID[$0.id] }), [3], file: file, line: line)
        XCTAssertEqual(keys(s, "country"),
                       ["DL|20m", "DL|40m", "KH6|20m", "KL|20m", "UA|20m", "CY9|20m", "CY0|20m", "KP4|20m"], file: file, line: line)
        XCTAssertEqual(keys(s, "state"), [], "a W/VE entrant counts no states", file: file, line: line)
        XCTAssertEqual(keys(s, "province"), [], file: file, line: line)
        XCTAssertEqual(s.multiplierKeys.count, 8, file: file, line: line)
        XCTAssertEqual(s.total, 30 * 8, "'total QSO points times the total multipliers contacted'", file: file, line: line)
        XCTAssertEqual(s.bonusPoints, 0, file: file, line: line)

        // The two W/VE rows: out of scope — not valid, not dupes, not
        // invalid-mode, and absent from the points table rather than worth 0.
        XCTAssertEqual(s.outOfScopeCount, 2, file: file, line: line)
        XCTAssertEqual(s.outOfScopeRowIDs, Set(rows.suffix(2).map(\.id)), file: file, line: line)
        XCTAssertEqual(s.dupeCount, 0, file: file, line: line)
        XCTAssertEqual(s.invalidModeCount, 0, file: file, line: line)
        for row in rows.suffix(2) {
            XCTAssertNil(s.pointsByRowID[row.id], "\(row.call) is not a zero-point row", file: file, line: line)
        }
    }

    /// The NEW MULT question answers the same way the fold does.
    func assertNewMultiplierForAWVEEntrant(file: StaticString = #filePath, line: UInt = #line) {
        let held = wveLog([gotPower("DL1AA", .m20)])
        func isNew(_ call: String, _ band: Band, mode: ModeClass? = nil) -> Bool {
            ScoreEngine.wouldAddMultiplier(received: [["rst": report, "power": "100"]], call: call, band: band,
                                           modeClass: mode ?? self.mode, log: held, contest: contest)
        }
        XCTAssertFalse(isNew("DL2BB", .m20), "Germany is held on 20 m", file: file, line: line)
        XCTAssertTrue(isNew("DL2BB", .m40), "per band", file: file, line: line)
        XCTAssertTrue(isNew("KH6ABC", .m20), "Hawaii counts", file: file, line: line)
        XCTAssertFalse(isNew("W1AW", .m20), "the United States is no multiplier", file: file, line: line)
        XCTAssertFalse(isNew("VE3ABC", .m20), "nor Canada", file: file, line: line)
        XCTAssertFalse(isNew("DL1ABC/MM", .m40), "a maritime mobile is contact credit only", file: file, line: line)
        XCTAssertFalse(isNew("JA3YBK", .m20, mode: otherMode), "the other weekend's mode", file: file, line: line)
    }

    /// "Hawaii (KH6), Alaska (KL7), St. Paul Is. (CY9), and Sable Is. (CYØ)
    /// stations participate as DX stations." — and the callsign, read whole,
    /// names the side: "Call signs must indicate the DXCC entity of
    /// operation."
    func assertTheCallsignNamesTheSide(file: StaticString = #filePath, line: UInt = #line) {
        func side(_ call: String) -> String? {
            ScoreEngine.workedSideID(of: gotPower(call), contest: contest)
        }
        for call in ["W1AW", "K1ABC", "N2IC", "KE5CW", "VE3ABC", "VO1AA", "VO2AA", "VY2TT", "KL7AA/W4"] {
            XCTAssertEqual(side(call), "wve", call, file: file, line: line)
        }
        for call in ["KH6ABC", "AH6XX", "KL7AA", "CY9C", "CY0S", "KP4AA", "KP4/W9JJ", "DL1AA", "JA3YBK", "RU1A",
                     "HC8N", "XE1AA", "DL1ABC/MM"] {
            XCTAssertEqual(side(call), "dx", call, file: file, line: line)
        }
    }

    /// "In contests in which DX stations may be worked by W/VE stations,
    /// contacts with aeronautical mobile and maritime mobile stations outside
    /// the US and Canada count for contact credit only."
    func assertAMobileOutsideWVEIsContactCreditOnly(file: StaticString = #filePath, line: UInt = #line) {
        let s = score(wveLog([gotPower("DL1ABC/MM", .m20), gotPower("JA1ABC/AM", .m20)]))
        XCTAssertEqual(s.validQSOs, 2, file: file, line: line)
        XCTAssertEqual(s.qsoPoints, 6, file: file, line: line)
        XCTAssertEqual(s.multiplierKeys, [], "no entity for a ship or an aircraft", file: file, line: line)
        XCTAssertEqual(s.total, 0, "points times no multipliers", file: file, line: line)
        // Beside a land station the credit shows.
        let both = score(wveLog([gotPower("DL1ABC/MM", .m20), gotPower("DL1AA", .m20)]))
        XCTAssertEqual(keys(both, "country"), ["DL|20m"], file: file, line: line)
        XCTAssertEqual(both.total, 6 * 1, file: file, line: line)
    }

    /// OPEN QUESTION 3, pinned: a /MM with a US callsign is read as a W/VE
    /// station — out of scope for a W/VE entrant, an ordinary W/VE contact
    /// for a DX entrant.
    func assertOpenQuestionAWVEPrefixedMobileIsAWVEStation(file: StaticString = #filePath, line: UInt = #line) {
        let wve = score(wveLog([gotPower("W1ABC/MM", .m20)]))
        XCTAssertEqual(wve.validQSOs, 0, "the sponsor may credit this contact", file: file, line: line)
        XCTAssertEqual(wve.outOfScopeCount, 1, file: file, line: line)
        let dx = score(dxLog([gotPlace("W1ABC/MM", .m20, "CT")]))
        XCTAssertEqual(dx.validQSOs, 1, file: file, line: line)
        XCTAssertEqual(keys(dx, "state"), ["CT|20m"], file: file, line: line)
    }

    /// A row that lacks the element its station must send earns nothing —
    /// the app-wide rule for an incomplete exchange.
    func assertARowWithoutItsExchangeEarnsNothing(file: StaticString = #filePath, line: UInt = #line) {
        let wve = score(wveLog([gotPower("DL1AA", .m20, nil)]))
        XCTAssertEqual(wve.validQSOs, 0, file: file, line: line)
        XCTAssertEqual(wve.outOfScopeCount, 1, file: file, line: line)
        let dx = score(dxLog([gotPlace("W1AW", .m20, nil)]))
        XCTAssertEqual(dx.validQSOs, 0, file: file, line: line)
        XCTAssertEqual(dx.outOfScopeCount, 1, file: file, line: line)
    }

    // MARK: A DX entrant

    /// "DX stations count US states, the District of Columbia (DC), and
    /// Canadian Provinces and Territories plus Labrador (LB)."; "although
    /// VO1 and VO2 are officially a single province, they are counted
    /// separately in this contest by reason of tradition."; "Multipliers
    /// count once per band."
    func assertADXEntrantCountsStatesAndProvincesPerBand(file: StaticString = #filePath, line: UInt = #line) {
        let rows = [
            gotPlace("W1AW", .m20, "CT"),
            gotPlace("K1ABC", .m20, "CT"),       // the same state on the same band: points only
            gotPlace("W1AW", .m40, "CT"),        // the same state on a second band: a new multiplier
            gotPlace("VO1AA", .m20, "NF"),
            gotPlace("VO2AA", .m20, "LB"),       // Labrador, separately
            gotPlace("W3ABC", .m20, "DC"),       // DC is its own multiplier
            gotPlace("W3XYZ", .m20, "MD"),
            gotPlace("VE3ABC", .m20, "ON"),
        ]
        let s = score(dxLog(rows))
        XCTAssertEqual(s.validQSOs, 8, file: file, line: line)
        XCTAssertEqual(s.qsoPoints, 24, file: file, line: line)
        XCTAssertEqual(Set(rows.map { s.pointsByRowID[$0.id] }), [3], file: file, line: line)
        XCTAssertEqual(keys(s, "state"), ["CT|20m", "CT|40m", "DC|20m", "MD|20m"], file: file, line: line)
        XCTAssertEqual(keys(s, "province"), ["NF|20m", "LB|20m", "ON|20m"], file: file, line: line)
        XCTAssertEqual(keys(s, "country"), [], "a DX entrant counts no entities", file: file, line: line)
        XCTAssertEqual(s.multiplierKeys.count, 7, file: file, line: line)
        XCTAssertEqual(s.total, 24 * 7, file: file, line: line)
        XCTAssertEqual(s.outOfScopeCount, 0, file: file, line: line)
    }

    /// Every state and province on a band is 63 multipliers; on two bands,
    /// 126 — and no row past the list adds one.
    func assertTheWholeRosterOnTwoBands(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(contest.tokenSets.map(\.id), ["states", "provinces"], file: file, line: line)
        let tokens = contest.tokenSets.flatMap { $0.tokens.map(\.abbr) }
        XCTAssertEqual(tokens.count, 63, file: file, line: line)
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        let calls = tokens.indices.map { "W\($0 % 10)Q\(letters[$0 / 10])\(letters[$0 % 26])" }
        XCTAssertEqual(Set(calls).count, 63, file: file, line: line)
        for call in calls {
            XCTAssertEqual(ScoreEngine.workedSideID(of: gotPlace(call), contest: contest), "wve",
                           "\(call) must read as a W/VE station for this test to mean anything", file: file, line: line)
        }
        let oneBand = zip(calls, tokens).map { gotPlace($0, .m20, $1) }
        let one = score(dxLog(oneBand))
        XCTAssertEqual(one.validQSOs, 63, file: file, line: line)
        XCTAssertEqual(one.multiplierKeys.count, 63, file: file, line: line)
        XCTAssertEqual(one.total, 63 * 3 * 63, file: file, line: line)
        let two = score(dxLog(oneBand + zip(calls, tokens).map { gotPlace($0, .m15, $1) }))
        XCTAssertEqual(two.validQSOs, 126, file: file, line: line)
        XCTAssertEqual(keys(two, "state").count, 49 * 2, file: file, line: line)
        XCTAssertEqual(keys(two, "province").count, 14 * 2, file: file, line: line)
        XCTAssertEqual(two.multiplierKeys.count, 126, file: file, line: line)
        XCTAssertEqual(two.total, 126 * 3 * 126, file: file, line: line)
    }

    /// The NEW MULT question for a DX entrant.
    func assertNewMultiplierForADXEntrant(file: StaticString = #filePath, line: UInt = #line) {
        let held = dxLog([gotPlace("W1AW", .m20, "CT")])
        func isNew(_ place: String, _ band: Band) -> Bool {
            ScoreEngine.wouldAddMultiplier(received: [["rst": report, "location": place]], call: "K1ABC", band: band,
                                           modeClass: mode, log: held, contest: contest)
        }
        XCTAssertFalse(isNew("CT", .m20), file: file, line: line)
        XCTAssertTrue(isNew("CT", .m40), file: file, line: line)
        XCTAssertTrue(isNew("MA", .m20), file: file, line: line)
        XCTAssertTrue(isNew("LB", .m20), file: file, line: line)
        XCTAssertFalse(isNew("AK", .m20), "Alaska is not on a DX entrant's list", file: file, line: line)
    }

    // MARK: Pairing

    /// "W/VE stations may only contact DX stations. DX stations may only
    /// contact W/VE stations." A contact inside one side is out of scope —
    /// never valid, never a dupe, never a zero-point row.
    func assertContactsInsideOneSideAreOutOfScope(file: StaticString = #filePath, line: UInt = #line) {
        // W/VE to W/VE, whatever the row holds.
        let home = [gotPower("W1AW", .m20), gotPower("VE3ABC", .m20),
                    gotPlace("K1ABC", .m20, "CT"), gotPlace("VO1AA", .m20, "NF")]
        let w = score(wveLog(home))
        XCTAssertEqual(w.validQSOs, 0, file: file, line: line)
        XCTAssertEqual(w.outOfScopeCount, 4, file: file, line: line)
        XCTAssertEqual(w.qsoPoints, 0, file: file, line: line)
        XCTAssertTrue(w.pointsByRowID.isEmpty, "no row is scored at zero", file: file, line: line)
        XCTAssertTrue(w.multiplierKeys.isEmpty, file: file, line: line)
        XCTAssertEqual(w.dupeCount, 0, file: file, line: line)

        // DX to DX — Hawaii, Alaska, St. Paul and Sable among them.
        let away = [gotPlace("JA3YBK", .m20, "CT"), gotPower("G3ABC", .m20), gotPower("KH6ABC", .m20),
                    gotPower("KL7AA", .m20), gotPower("CY9C", .m20), gotPower("CY0S", .m20)]
        let d = score(dxLog(away))
        XCTAssertEqual(d.validQSOs, 0, file: file, line: line)
        XCTAssertEqual(d.outOfScopeCount, 6, file: file, line: line)
        XCTAssertTrue(d.pointsByRowID.isEmpty, file: file, line: line)
        XCTAssertTrue(d.multiplierKeys.isEmpty, file: file, line: line)

        // An entrant in Hawaii is a DX station and works W/VE.
        let hawaii = score(dxLog([gotPlace("W1AW", .m20, "CT"), gotPower("DL1AA", .m20)], call: "KH6ABC"))
        XCTAssertEqual(hawaii.validQSOs, 1, file: file, line: line)
        XCTAssertEqual(hawaii.outOfScopeCount, 1, file: file, line: line)
        XCTAssertEqual(hawaii.qsoPoints, 3, file: file, line: line)
    }

    /// Pinned so that it is never a surprise: the engine does not read a
    /// side's own `predicate` — a log has to *name* its side. One that does
    /// not — a log as `ContestLog(partyID:)` makes it, side `outside` —
    /// resolves to the last-listed side, the catch-all `dx`, whatever its
    /// callsign: a W/VE station's DX contacts are then DX to DX and score
    /// nothing. Contest Setup names the side
    /// (`ContestEntryForm.defaultSide`, `assertSetupOffersTheSideAndTheMessages`).
    func assertALogThatNamesNoSideIsADXEntrants(file: StaticString = #filePath, line: UInt = #line) {
        var unnamed = ContestLog(partyID: contest.id)
        unnamed.station.callsign = "KE5CW"
        unnamed.qsos = [gotPower("DL1AA", .m20)]
        XCTAssertEqual(unnamed.sideID, "outside", file: file, line: line)
        XCTAssertEqual(contest.resolvedSideID(unnamed.sideID), "dx", file: file, line: line)
        XCTAssertEqual(score(unnamed).validQSOs, 0, file: file, line: line)
        XCTAssertEqual(score(unnamed).outOfScopeCount, 1, file: file, line: line)
        XCTAssertEqual(score(wveLog(unnamed.qsos)).validQSOs, 1, "the same row in a log that says wve", file: file, line: line)
    }

    // MARK: Dupes and modes

    /// "Contact each station only once per band." — a second contact on the
    /// same band is a dupe whatever it sent; on another band it is new.
    func assertDupesAreOncePerBand(file: StaticString = #filePath, line: UInt = #line) {
        let rows = [gotPower("DL1AA", .m20, "KW"), gotPower("DL1AA", .m20, "KW"),
                    gotPower("DL1AA", .m20, "500"), gotPower("DL1AA", .m40, "KW")]
        let w = score(wveLog(rows))
        XCTAssertEqual(w.validQSOs, 2, file: file, line: line)
        XCTAssertEqual(w.dupeCount, 2, file: file, line: line)
        XCTAssertEqual(w.dupeRowIDs, [rows[1].id, rows[2].id], "a different power is the same station", file: file, line: line)
        XCTAssertEqual(w.qsoPoints, 6, file: file, line: line)
        XCTAssertEqual(keys(w, "country"), ["DL|20m", "DL|40m"], file: file, line: line)

        let places = [gotPlace("W1AW", .m80, "CT"), gotPlace("W1AW", .m80, "CT"), gotPlace("W1AW", .m160, "CT")]
        let d = score(dxLog(places))
        XCTAssertEqual(d.validQSOs, 2, file: file, line: line)
        XCTAssertEqual(d.dupeRowIDs, [places[1].id], file: file, line: line)
        XCTAssertEqual(keys(d, "state"), ["CT|80m", "CT|160m"], file: file, line: line)
        XCTAssertEqual(DupeChecker.key(places[0], rule: contest.dupe), DupeChecker.key(places[1], rule: contest.dupe),
                       file: file, line: line)
        XCTAssertNotEqual(DupeChecker.key(places[0], rule: contest.dupe), DupeChecker.key(places[2], rule: contest.dupe),
                          file: file, line: line)
    }

    /// "Contacts count for contest credit only on CW during the CW weekend
    /// and only on Phone during the Phone weekend." A row in any other mode
    /// is an invalid-mode row: not a contact, not a dupe of one, and not a
    /// zero-point row.
    func assertTheOtherModeIsInvalid(file: StaticString = #filePath, line: UInt = #line) {
        let rows = [gotPower("DL1AA", .m20), gotPower("DL1AA", .m20, mode: otherMode),
                    gotPower("JA3YBK", .m20, mode: otherMode), gotPower("G3ABC", .m20, mode: .digital)]
        let s = score(wveLog(rows))
        XCTAssertEqual(s.validQSOs, 1, file: file, line: line)
        XCTAssertEqual(s.invalidModeCount, 3, file: file, line: line)
        XCTAssertEqual(s.invalidRowIDs, Set(rows.dropFirst().map(\.id)), file: file, line: line)
        XCTAssertEqual(s.dupeCount, 0, "the other-mode DL1AA is not a dupe of the first", file: file, line: line)
        XCTAssertEqual(s.outOfScopeCount, 0, file: file, line: line)
        XCTAssertEqual(s.pointsByRowID, [rows[0].id: 3], "invalid rows are absent, not zero", file: file, line: line)
        XCTAssertEqual(keys(s, "country"), ["DL|20m"], "no multiplier from Japan or England", file: file, line: line)

        let d = score(dxLog([gotPlace("W1AW", .m20, "CT", mode: otherMode)]))
        XCTAssertEqual(d.validQSOs, 0, file: file, line: line)
        XCTAssertEqual(d.invalidModeCount, 1, file: file, line: line)
        XCTAssertTrue(d.pointsByRowID.isEmpty, file: file, line: line)
    }

    // MARK: Entities through cty

    /// "W/VE stations count DXCC entities (except USA and Canada)". The
    /// entity is found through cty.csv, which carries six records that are
    /// not DXCC entities — Sicily, African Italy, Shetland, Bear Island,
    /// European Turkey, the Vienna International Centre. Each is credited as
    /// the DXCC entity it belongs to (`list: arrlViaCTY`), never as a
    /// multiplier of its own: an Italian and a Sicilian call on one band are
    /// one multiplier. (Shetland is reached only through cty's exact-call
    /// entries and is left to the engine's own test.)
    func assertAWAEOnlyRecordCountsAsItsDXCCEntity(file: StaticString = #filePath, line: UInt = #line) {
        let rows = [
            gotPower("I1AAA", .m20), gotPower("IT9AAA", .m20), gotPower("IG9AAA", .m20), gotPower("IH9AAA", .m20),
            gotPower("TA3AA", .m15), gotPower("TA1AA", .m15),
            gotPower("OE1ABC", .m40), gotPower("4U1VIC", .m40),
            gotPower("JW5E", .m80), gotPower("JW0BEA", .m80),
        ]
        let s = score(wveLog(rows))
        XCTAssertEqual(s.validQSOs, 10, file: file, line: line)
        XCTAssertEqual(s.qsoPoints, 30, file: file, line: line)
        XCTAssertEqual(keys(s, "country"), ["I|20m", "TA|15m", "OE|40m", "JW|80m"],
                       "Italy, Turkey, Austria and Svalbard, once each", file: file, line: line)
        // Worked alone, the record still names its entity — and holds it:
        // the mainland call that follows on the band is not a new multiplier.
        let alone = wveLog([gotPower("IT9AAA", .m20)])
        XCTAssertEqual(keys(score(alone), "country"), ["I|20m"], file: file, line: line)
        XCTAssertFalse(ScoreEngine.wouldAddMultiplier(received: [["rst": report, "power": "100"]], call: "I1AAA",
                                                      band: .m20, modeClass: mode, log: alone, contest: contest),
                       "Italy is held by the Sicilian contact", file: file, line: line)
    }

    /// What the callsigns the ARRL list's printed prefix ranges cannot place
    /// resolve to through cty: RU1A — the rules' own example call — is
    /// European Russia; AH6, NH6 and WH6 are Hawaii; NP4 and WP4 are Puerto
    /// Rico; AL7 is Alaska. "Hawaii (KH6) and Alaska (KL7) count as DXCC
    /// entities." — they stay entities of their own, never folded into the
    /// excluded United States.
    func assertTheCallsignsTheARRLRangesCannotPlace(file: StaticString = #filePath, line: UInt = #line) {
        let rows = [
            gotPower("RU1A", .m20),
            gotPower("KH6AA", .m20), gotPower("AH6XX", .m40), gotPower("NH6YY", .m80), gotPower("WH6ZZ", .m15),
            gotPower("KP4AA", .m20), gotPower("NP4AA", .m40), gotPower("WP4BB", .m80),
            gotPower("KL7AA", .m20), gotPower("AL7XX", .m40),
        ]
        let s = score(wveLog(rows))
        XCTAssertEqual(s.validQSOs, 10, "every one is a DX station", file: file, line: line)
        XCTAssertEqual(s.outOfScopeCount, 0, file: file, line: line)
        XCTAssertEqual(keys(s, "country"),
                       ["UA|20m", "KH6|20m", "KH6|40m", "KH6|80m", "KH6|15m", "KP4|20m", "KP4|40m", "KP4|80m",
                        "KL|20m", "KL|40m"], file: file, line: line)
    }

    // MARK: What Contest Setup offers

    /// The side a callsign is on, as Contest Setup offers it
    /// (`ContestEntryForm.defaultSide`): the United States and Canada are
    /// W/VE; everyone else — Alaska and Hawaii with them — is DX. And the
    /// default exchange message is what that side sends: a report and one
    /// more element, a state or province for W/VE and a power for DX.
    func assertSetupOffersTheSideAndTheMessages(file: StaticString = #filePath, line: UInt = #line) {
        for call in ["KE5CW", "VE3ABC"] {
            XCTAssertEqual(ContestEntryForm.defaultSide(contest: contest, callsign: call), "wve", call, file: file, line: line)
        }
        for call in ["DL1AA", "KL7AA", "KH6AA"] {
            XCTAssertEqual(ContestEntryForm.defaultSide(contest: contest, callsign: call), "dx", call, file: file, line: line)
        }
        XCTAssertEqual(MessageSets.defaults(for: contest, sideID: "wve").run[1], "{CALL} {RST} {EXCH}", file: file, line: line)
        XCTAssertEqual(MessageSets.defaults(for: contest, sideID: "dx").run[1], "{CALL} {RST} {EXCH}", file: file, line: line)
        XCTAssertEqual(MessageSets.defaults(for: contest, sideID: "wve").searchPounce[1], "{RST} {EXCH}", file: file, line: line)
    }

    // MARK: Known limitations, pinned

    /// "Only contacts from the band of entry are counted towards the final
    /// score." (HCAT.3.5) The others stay in the file: "If contacts are made on
    /// other bands, they must be included in the log." (HCAT.3.1)
    func assertASingleBandEntryScoresItsBandAlone(file: StaticString = #filePath, line: UInt = #line) {
        let rows = [gotPower("DL1AA", .m20), gotPower("DL1AA", .m40), gotPower("JA3YBK", .m40)]
        let log = wveLog(rows) { $0.station.categoryBand = "20M" }
        let single = score(log)
        XCTAssertEqual(score(wveLog(rows)).qsoPoints, 9, file: file, line: line)
        XCTAssertEqual(single.qsoPoints, 3, file: file, line: line)
        XCTAssertEqual(single.multiplierKeys.count, 1, file: file, line: line)
        let text = CabrilloExporter.export(log: log, contest: contest, score: single)
        XCTAssertEqual(text.components(separatedBy: "\nQSO: ").count - 1, 3, file: file, line: line)
    }

    // MARK: Cabrillo

    /// The header's fixed lines, and LOCATION on each side. The designated
    /// specification: "For USA and Canada stations LOCATION must be the ARRL
    /// section abbreviation. For foreign stations LOCATION must be ‘DX’."
    /// The exchange carries a state or province, so Contest Setup asks a
    /// W/VE entrant for the section and stores it as the header's; a log
    /// never given one says DX (KNOWN LIMITATION 1).
    func assertCabrilloHeader(contestName: String, categoryMode: String,
                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(contest.cabrillo.contest, contestName, file: file, line: line)
        XCTAssertEqual(contest.cabrillo.categoryMode, categoryMode, file: file, line: line)

        let dx = dxLog([gotPlace("W1AW", .m20, "CT")])
        let dxText = CabrilloExporter.export(log: dx, contest: contest, score: score(dx))
        let dxLines = dxText.components(separatedBy: "\n")
        XCTAssertEqual(dxLines.first, "START-OF-LOG: 3.0", file: file, line: line)
        XCTAssertTrue(dxLines.contains("CONTEST: \(contestName)"), dxText, file: file, line: line)
        XCTAssertTrue(dxLines.contains("CATEGORY-MODE: \(categoryMode)"), dxText, file: file, line: line)
        XCTAssertTrue(dxLines.contains("CALLSIGN: DL1QPL"), dxText, file: file, line: line)
        XCTAssertTrue(dxLines.contains("LOCATION: DX"), "a foreign station's LOCATION is DX", file: file, line: line)
        XCTAssertTrue(dxLines.contains("CLAIMED-SCORE: 3"), dxText, file: file, line: line)
        XCTAssertFalse(dxText.contains("CATEGORY-OVERLAY"), "OPEN QUESTION 2: no overlay line", file: file, line: line)
        XCTAssertFalse(dxText.contains("OFFTIME"), "no operating-time rule", file: file, line: line)
        XCTAssertEqual(dxLines.filter { $0.hasPrefix("QSO:") }.count, 1, file: file, line: line)
        XCTAssertEqual(dxLines.dropLast().last, "END-OF-LOG:", file: file, line: line)

        let rows = [gotPower("DL1AA", .m20, "KW")]
        let withSection = wveLog(rows) { $0.station.exchangeDefaults["section"] = "NTX" }
        XCTAssertEqual(CabrilloExporter.location(log: withSection, contest: contest), "NTX", file: file, line: line)
        let asked = wveLog(rows) { $0.sentExchange[ContestSetup.headerSectionID] = ["STX"] }
        XCTAssertEqual(CabrilloExporter.location(log: asked, contest: contest), "STX",
                       "the section Contest Setup stored", file: file, line: line)
        let askedText = CabrilloExporter.export(log: asked, contest: contest, score: score(asked))
        XCTAssertTrue(askedText.contains("LOCATION: STX\n"), askedText, file: file, line: line)
        XCTAssertFalse(askedText.contains(" STX "), "the section is the header's, never a QSO column", file: file, line: line)
        let without = wveLog(rows)
        XCTAssertEqual(CabrilloExporter.location(log: without, contest: contest), "DX",
                       "KNOWN LIMITATION 1: a log whose Setup was never given a section", file: file, line: line)
        let text = CabrilloExporter.export(log: without, contest: contest, score: score(without))
        XCTAssertTrue(text.contains("LOCATION: DX\n"), text, file: file, line: line)
        XCTAssertTrue(text.contains("CALLSIGN: KE5CW\n"), text, file: file, line: line)
        XCTAssertTrue(text.contains("CLAIMED-SCORE: 3\n"), text, file: file, line: line)
    }

    /// One QSO line, as its whitespace-separated fields.
    func qsoFields(entrant: String, side: String, worked: String, band: Band, freq: Int, at time: Date,
                   sent: [String: String], rcvd: [String: String]) -> [String] {
        let row = QSO(timestampUTC: time, call: worked, band: band, modeClass: mode, rawMode: Self.raw(mode),
                      freqKHz: freq, sent: sent, rcvd: rcvd)
        return Self.fields(CabrilloExporter.qsoLine(row, myCall: entrant, contest: contest, side: side))
    }

    /// KNOWN LIMITATION 2, pinned: "Multioperator, Two Transmitter (M2)
    /// category logs must indicate which transmitter makes each contact in
    /// the log." (ELOG.5) — the column is 0 whatever the category.
    func assertKnownGapTheTransmitterColumnIsAlwaysZero(file: StaticString = #filePath, line: UInt = #line) {
        let log = wveLog([gotPower("DL1AA", .m20), gotPower("JA3YBK", .m40)]) {
            $0.station.categoryOperator = .multiOp
            $0.station.categoryTransmitter = .two
        }
        let text = CabrilloExporter.export(log: log, contest: contest, score: score(log))
        XCTAssertTrue(text.contains("CATEGORY-TRANSMITTER: TWO\n"), text, file: file, line: line)
        let lines = text.components(separatedBy: "\n").filter { $0.hasPrefix("QSO:") }
        XCTAssertEqual(lines.count, 2, file: file, line: line)
        XCTAssertEqual(lines.map { Self.fields($0).last }, ["0", "0"], file: file, line: line)
    }

    // MARK: Notes and caveats

    /// Provenance, the fetch date, `verified: partial`, and every gap marked
    /// (Articles 1 and 3); each caveat's detail copied from the notes, never
    /// retyped.
    func assertNotesAndCaveats(page: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let notes = try XCTUnwrap(contest.notes, file: file, line: line)
        for needle in ["verified: partial", "'Version 2.0'", "https://contests.arrl.org/ContestRules/DX-Rules.pdf",
                       page, "https://contests.arrl.org/contestmultipliers.php", "fetched 2026-12-07",
                       "docs/research/arrldx_rules.md", "docs/research/gen_arrldx.py"] {
            XCTAssertTrue(notes.contains(needle), "notes should carry \(needle)", file: file, line: line)
        }
        func count(_ needle: String) -> Int { notes.components(separatedBy: needle).count - 1 }
        XCTAssertEqual(count("KNOWN LIMITATION"), 2, file: file, line: line)
        XCTAssertEqual(count("OPEN QUESTION"), 3, file: file, line: line)
        for marker in (1...2).map({ "KNOWN LIMITATION \($0): " }) + (1...3).map({ "OPEN QUESTION \($0): " }) {
            XCTAssertEqual(count(marker), 1, marker, file: file, line: line)
        }
        XCTAssertEqual(contest.caveats.map(\.kind),
                       [.ruleInference, .ruleInference, .ruleInference, .cosmetic, .cosmetic], file: file, line: line)
        XCTAssertTrue(notes.contains("are credited as the DXCC entity they belong to"),
                      "the notes say how cty's six non-DXCC records count", file: file, line: line)
        for caveat in contest.caveats {
            XCTAssertFalse(caveat.summary.isEmpty, file: file, line: line)
            let detail = caveat.detail ?? ""
            XCTAssertFalse(detail.isEmpty, caveat.summary, file: file, line: line)
            XCTAssertTrue(notes.contains(detail), "detail is copied from the notes: \(caveat.summary)", file: file, line: line)
        }
    }
}

/// ARRL International DX Contest, CW — built from the sponsor's own rules
/// document ("ARRL International DX Contest Rules", "Version 2.0",
/// contests.arrl.org/ContestRules/DX-Rules.pdf, re-fetched byte-identical
/// 2026-12-07), its 2027 dates page and calendar, and its Contest Multipliers
/// List, all read verbatim 2026-12-07. See docs/research/arrldx_rules.md.
///
/// A two-sided contest: W/VE stations work DX and send a state or province;
/// DX stations work W/VE and send their power. Three points a contact; W/VE
/// count DXCC entities per band, DX count states and provinces per band.
final class ARRLDXCWTests: XCTestCase {

    var h: ARRLDXHarness!

    override func setUpWithError() throws {
        h = try ARRLDXHarness(id: "arrldxcw")
    }

    // MARK: Identity and schedule

    func testBundledAndShaped() throws {
        XCTAssertEqual(h.contest.id, "arrldxcw")
        XCTAssertEqual(h.contest.name, "ARRL International DX Contest, CW")
        // "One contest period is CW-only and one is Phone-only."
        XCTAssertEqual(h.contest.modeClasses, [.cw])
        XCTAssertNil(h.contest.allowedRawModes)
        try h.assertShape()
    }

    /// "CW: Third full weekend in February"; "Contest Period: Begins 0000 UTC
    /// Saturday and runs through 2359 UTC Sunday." The sponsor prints "2027:
    /// 0000Z, Feb 20 - 2359Z, Feb 21" — the weekend the formula gives
    /// (Article 19). The last minute of Sunday is inside the window, so it
    /// ends at 2400.
    func testTheWindowAsExactUTCInstants() throws {
        let start = ARRLDXHarness.utc(2027, 2, 20), end = ARRLDXHarness.utc(2027, 2, 22)
        XCTAssertEqual(h.contest.schedule, [PartyDefinition.ScheduleWindow(start: start, end: end)])
        XCTAssertEqual(start.timeIntervalSince1970, 1_803_081_600)
        XCTAssertEqual(end.timeIntervalSince(start), 48 * 3600)
        XCTAssertEqual(ARRLDXHarness.fullWeekends(year: 2027, month: 2).dropFirst(2).first, start,
                       "the third full weekend in February 2027")
        XCTAssertLessThan(ARRLDXHarness.utc(2027, 2, 21, 23, 59), end, "2359 UTC Sunday is a contest minute")
    }

    // MARK: Exchange

    func testAWVEEntrantReceivesAPower() throws { try h.assertAWVEEntrantReceivesAPower() }
    func testADXEntrantReceivesAStateOrProvince() throws { try h.assertADXEntrantReceivesAStateOrProvince() }
    func testTheRosterIsSixtyThree() throws { try h.assertTheRosterIsSixtyThree() }

    // MARK: Scoring

    func testAWVEEntrantCountsEntitiesPerBand() { h.assertAWVEEntrantCountsEntitiesPerBand() }
    func testNewMultiplierForAWVEEntrant() { h.assertNewMultiplierForAWVEEntrant() }
    func testTheCallsignNamesTheSide() { h.assertTheCallsignNamesTheSide() }
    func testAWAEOnlyRecordCountsAsItsDXCCEntity() { h.assertAWAEOnlyRecordCountsAsItsDXCCEntity() }
    func testTheCallsignsTheARRLRangesCannotPlace() { h.assertTheCallsignsTheARRLRangesCannotPlace() }
    func testSetupOffersTheSideAndTheMessages() { h.assertSetupOffersTheSideAndTheMessages() }
    func testAMobileOutsideWVEIsContactCreditOnly() { h.assertAMobileOutsideWVEIsContactCreditOnly() }
    func testADXEntrantCountsStatesAndProvincesPerBand() { h.assertADXEntrantCountsStatesAndProvincesPerBand() }
    func testTheWholeRosterOnTwoBands() { h.assertTheWholeRosterOnTwoBands() }
    func testNewMultiplierForADXEntrant() { h.assertNewMultiplierForADXEntrant() }
    func testContactsInsideOneSideAreOutOfScope() { h.assertContactsInsideOneSideAreOutOfScope() }
    func testALogThatNamesNoSideIsADXEntrants() { h.assertALogThatNamesNoSideIsADXEntrants() }
    func testARowWithoutItsExchangeEarnsNothing() { h.assertARowWithoutItsExchangeEarnsNothing() }
    func testDupesAreOncePerBand() { h.assertDupesAreOncePerBand() }

    /// A phone row on the CW weekend.
    func testAPhoneRowIsInvalidNotZeroPoint() {
        XCTAssertEqual(h.otherMode, .phone)
        h.assertTheOtherModeIsInvalid()
    }

    /// The rules' own CW contact, scored from both ends: "CQ TEST DE JA3YBK"
    /// / "N2IC" / "N2IC 599 500" / "599 NM" / "TU JA3YBK".
    func testTheSponsorsSampleContactFromBothEnds() {
        let n2ic = h.score(h.wveLog([h.gotPower("JA3YBK", .m20, "500")], call: "N2IC"))
        XCTAssertEqual(n2ic.qsoPoints, 3)
        XCTAssertEqual(h.keys(n2ic, "country"), ["JA|20m"])
        XCTAssertEqual(n2ic.total, 3)
        let ja3ybk = h.score(h.dxLog([h.gotPlace("N2IC", .m20, "NM")], call: "JA3YBK"))
        XCTAssertEqual(ja3ybk.qsoPoints, 3)
        XCTAssertEqual(h.keys(ja3ybk, "state"), ["NM|20m"])
        XCTAssertEqual(ja3ybk.total, 3)
    }

    // MARK: Known limitations and open questions

    func testASingleBandEntryScoresItsBandAlone() { h.assertASingleBandEntryScoresItsBandAlone() }
    func testKnownGapTheTransmitterColumnIsAlwaysZero() { h.assertKnownGapTheTransmitterColumnIsAlwaysZero() }
    func testOpenQuestionAWVEPrefixedMobileIsAWVEStation() { h.assertOpenQuestionAWVEPrefixedMobileIsAWVEStation() }

    // MARK: Cabrillo

    /// CONTEST is `ARRL-DX-CW`, from the CONTEST list of the specification
    /// the rules designate: "The official ARRL format for electronic logs is
    /// the Cabrillo format (wwrof.org/cabrillo)."
    func testCabrilloHeader() {
        h.assertCabrilloHeader(contestName: "ARRL-DX-CW", categoryMode: "CW")
    }

    /// The designated template — `QSO: freq mo date time call rst exch call
    /// rst exch t` — filled with the rules' own CW contact, from each end:
    /// JA3YBK sends 599 500, N2IC sends 599 NM.
    func testAQSOLinePerSideAgainstTheTemplate() {
        let time = ARRLDXHarness.utc(2027, 2, 20, 0, 7)
        XCTAssertEqual(h.qsoFields(entrant: "JA3YBK", side: "dx", worked: "N2IC", band: .m20, freq: 14_025, at: time,
                                    sent: ["rst": "599", "power": "500"], rcvd: ["rst": "599", "location": "NM"]),
                       ["QSO:", "14025", "CW", "2027-02-20", "0007", "JA3YBK", "599", "500", "N2IC", "599", "NM", "0"])
        XCTAssertEqual(h.qsoFields(entrant: "N2IC", side: "wve", worked: "JA3YBK", band: .m20, freq: 14_025, at: time,
                                    sent: ["rst": "599", "location": "NM"], rcvd: ["rst": "599", "power": "500"]),
                       ["QSO:", "14025", "CW", "2027-02-20", "0007", "N2IC", "599", "NM", "JA3YBK", "599", "500", "0"])
        // An abbreviation is written as it was sent.
        XCTAssertEqual(h.qsoFields(entrant: "W9JJ", side: "wve", worked: "RU1A", band: .m40, freq: 7_012, at: time,
                                    sent: ["rst": "599", "location": "CT"], rcvd: ["rst": "599", "power": "kw"]).suffix(4),
                       ["RU1A", "599", "KW", "0"])
    }

    // MARK: Notes and caveats

    func testNotesAndCaveats() throws {
        try h.assertNotesAndCaveats(page: "https://contests.arrl.org/dxcw/")
        let notes = try XCTUnwrap(h.contest.notes)
        XCTAssertTrue(notes.contains("'CW: Third full weekend in February'"))
        XCTAssertTrue(notes.contains("'2027: 0000Z, Feb 20 - 2359Z, Feb 21'"))
        XCTAssertTrue(notes.contains("'Logs due: 2359Z Feb 28'"))
    }

    // MARK: What a station sends, offered

    func testTheCallHistoryFileIsTheCommunitysCWFile() throws {
        let source = try XCTUnwrap(h.contest.sources.callHistory)
        XCTAssertEqual(source.filePrefix, "ARRLDXCW_USDX")
        XCTAssertEqual(source.token, "ARRLDXCW")
        XCTAssertEqual(source.kind, .n1mm)
        XCTAssertEqual(source.fields, ["location": ["State"], "power": ["Power"]])
        XCTAssertTrue(source.claims(fileNamed: "ARRLDXCW_USDX-2026-001.txt"))
        XCTAssertFalse(source.claims(fileNamed: "ARRLDXSSB_USDX-2026-009.txt"), "the Phone weekend has its own file")
    }

    /// Rows in the shape of `ARRLDXCW_USDX-2026-001.txt` (listed 2025-03-14;
    /// `docs/research/n1mm_contest_callhistory_verify.json`): DX rows carry a
    /// power, and a second `!!Order!!` line drops that column for the W/VE
    /// rows under it.
    func testAPowerIsOfferedToAWVEEntrantAndAStateToADXEntrant() throws {
        let file = CallHistoryFile.parse("""
        !!Order!!,Call,Name,State,Power,UserText,
        # ARRLDXCW
        # ARRLDXSSB
        DL1AA,HANS,,KW,
        JA1ABC,,,100,
        G3XYZ,,,C,
        !!Order!!,Call,Name,State,
        K1ABC,AL,MA
        VE3EJ,,ON
        """)
        XCTAssertTrue(try XCTUnwrap(h.contest.sources.callHistory).isDeclared(inCommentTokens: file.tokens))
        func offers(_ call: String, as side: String, log: [QSO] = []) -> [String: ContestPrefill.Offer] {
            ContestPrefill.offers(call: call, form: ContestEntryForm(contest: h.contest, sideID: side),
                                  log: log, index: .empty, callHistory: file)
        }

        // "DX stations send a signal report and power as a number or abbreviation."
        XCTAssertEqual(offers("DL1AA", as: "wve"), ["power": .init(value: "KW", source: .callHistory)])
        XCTAssertEqual(offers("JA1ABC", as: "wve"), ["power": .init(value: "100", source: .callHistory)])
        XCTAssertEqual(offers("G3XYZ", as: "wve"), [:], "C is no power")
        XCTAssertEqual(offers("K1ABC", as: "wve"), [:], "a W/VE entrant's row has no state field")

        // "W/VE stations send a signal report and their state or province."
        XCTAssertEqual(offers("K1ABC", as: "dx"), ["location": .init(value: "MA", source: .callHistory)])
        XCTAssertEqual(offers("VE3EJ", as: "dx"), ["location": .init(value: "ON", source: .callHistory)])
        XCTAssertEqual(offers("DL1AA", as: "dx"), [:], "a DX entrant's row has no power field")

        // Worked on 20 m, called on 15 m: what he sent outranks the file.
        let worked = [QSO(call: "DL1AA", band: .m20, modeClass: h.mode, rawMode: "CW",
                          sent: ["rst": "599", "location": "TX"], rcvd: ["rst": "599", "power": "500"])]
        XCTAssertEqual(offers("DL1AA", as: "wve", log: worked), ["power": .init(value: "500", source: .thisLog)])
    }
}
