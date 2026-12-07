import XCTest
@testable import QSOPartyLogger

/// What the two Sweepstakes test files share: loading a bundled file, and
/// building rows and logs the way the sponsor's own examples are written.
/// The assertions are each file's own.
struct SweepstakesFixture {
    let contest: ContestDefinition
    let modeClass: ModeClass
    let rawMode: String

    static func bundled(_ id: String, file: StaticString = #filePath, line: UInt = #line) throws -> ContestDefinition {
        try XCTUnwrap(ContestCatalog.loadBundled(bundle: .main).first { $0.id == id },
                      "\(id).json must be bundled and decodable", file: file, line: line)
    }

    /// An ISO-8601 UTC instant ("2027-11-06T21:00:00Z").
    static func utc(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    var start: Date { contest.schedule![0].start }

    /// A complete contact in the contest's own mode, `minutes` after `from`.
    func qso(_ call: String, section: String, minutes: Int = 0, from: Date? = nil, seconds: Int = 0,
             band: Band = .m20, freqKHz: Int? = nil, modeClass: ModeClass? = nil, rawMode: String? = nil,
             sent: [String: String] = ["serial": "1", "precedence": "A", "check": "65", "section": "NTX"],
             serial: String = "1", precedence: String = "A", check: String = "72") -> QSO {
        QSO(timestampUTC: (from ?? start).addingTimeInterval(TimeInterval(minutes * 60 + seconds)),
            call: call, band: band, modeClass: modeClass ?? self.modeClass, rawMode: rawMode ?? self.rawMode,
            freqKHz: freqKHz, sent: sent,
            rcvd: ["serial": serial, "precedence": precedence, "check": check, "section": section])
    }

    func log(_ rows: [QSO], callsign: String = "W5XYZ",
             sent: [String: [String]] = ["precedence": ["A"], "check": ["65"], "section": ["NTX"]]) -> ContestLog {
        var log = ContestLog(partyID: contest.id)
        log.station.callsign = callsign
        log.sideID = "wve"
        log.sentExchange = sent
        log.qsos = rows
        return log
    }

    func score(_ rows: [QSO]) -> ScoreEngine.ScoreBreakdown {
        ScoreEngine.score(log: log(rows), contest: contest)
    }

    /// Distinct stateside-shaped calls: K1AAA, K1ABA, … K1AZA, K1BAA, …
    static func call(_ i: Int) -> String {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        return "K1\(letters[i / 26])\(letters[i % 26])A"
    }

    /// The sponsor's QSO data template (arrl.org/cabrillo-format-tutorial,
    /// "QSO DATA TEMPLATE"): W1AW, a Multioperator in Connecticut licensed
    /// in '38, working five stations from 2100Z on 2009-11-07. `mode` is the
    /// key's column B: "In the CW Sweepstakes, use CW; in the Phone
    /// Sweepstakes, use PH."
    static let templateDay = utc("2009-11-07T21:00:00Z")
    static let templateRows: [(minute: Int, nr: String, call: String, rcvd: String)] = [
        (0, "1", "K8MM", "1 Q 92 MI"),
        (1, "2", "K3TX", "1 A 59 EPA"),
        (4, "3", "W4DAN", "1 A 77 TN"),
        (6, "4", "K1BG", "2 U 68 WMA"),
        (6, "5", "K5AF", "10 A 60 STX"),
    ]

    static func templateLines(mode: String) -> [String] {
        templateRows.map { row in
            let time = String(format: "21%02d", row.minute)
            return "QSO: 14000 \(mode) 2009-11-07 \(time) W1AW \(row.nr) M 38 CT \(row.call) \(row.rcvd)"
        }
    }

    /// The template's five contacts as rows of this contest.
    func templateQSOs() -> [QSO] {
        Self.templateRows.map { row in
            let r = row.rcvd.split(separator: " ").map(String.init)
            return qso(row.call, section: r[3], minutes: row.minute, from: Self.templateDay, freqKHz: 14000,
                       sent: ["serial": row.nr, "precedence": "M", "check": "38", "section": "CT"],
                       serial: r[0], precedence: r[1], check: r[2])
        }
    }

    func templateLog() -> ContestLog {
        var entry = log(templateQSOs(), callsign: "W1AW", sent: ["precedence": ["M"], "check": ["38"], "section": ["CT"]])
        entry.station.categoryOperator = .multiOp
        entry.station.categoryAssisted = .assisted
        entry.station.categoryPower = .high
        return entry
    }

    static func collapsed(_ line: String) -> String {
        line.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }

    /// The precedence a log's Cabrillo categories derive, or nil.
    func derivedPrecedence(_ op: StationProfile.CategoryOperator, _ assisted: StationProfile.CategoryAssisted,
                           _ power: StationProfile.CategoryPower,
                           station: StationProfile.CategoryStation = .fixed) -> String? {
        var log = ContestLog(partyID: contest.id)
        log.station.categoryOperator = op
        log.station.categoryAssisted = assisted
        log.station.categoryPower = power
        log.station.categoryStation = station
        return contest.exchange.first { $0.id == "precedence" }?.derived?.value(for: log.categoryValues)
    }

    /// An entrant's empty log as Contest Setup leaves it: a category, a check
    /// and a section — and no precedence typed, so the category decides it.
    func entrant(_ op: StationProfile.CategoryOperator, _ assisted: StationProfile.CategoryAssisted,
                 _ power: StationProfile.CategoryPower, callsign: String = "W5XYZ",
                 check: String = "71", section: String = "NTX") -> ContestLog {
        var entry = log([], callsign: callsign, sent: ["check": [check], "section": [section]])
        entry.station.categoryOperator = op
        entry.station.categoryAssisted = assisted
        entry.station.categoryPower = power
        return entry
    }
}

/// ARRL November Sweepstakes, CW — the bundled `arrlsscw.json`, for the 2027
/// running. Rules: "ARRL November Sweepstakes Rules", Version 2.2, read
/// verbatim 2026-12-07. See docs/research/arrlss_rules.md and
/// arrlss_rules_2027.txt; the file is written by docs/research/gen_arrlss.py.
final class ARRLSweepstakesCWTests: XCTestCase {

    private var fixture: SweepstakesFixture {
        get throws {
            SweepstakesFixture(contest: try SweepstakesFixture.bundled("arrlsscw"), modeClass: .cw, rawMode: "CW")
        }
    }

    // MARK: The file

    func testBundledAndValid() throws {
        let c = try fixture.contest
        XCTAssertNoThrow(try c.validate())
        XCTAssertEqual(c.schemaVersion, 2)
        XCTAssertEqual(c.name, "ARRL November Sweepstakes, CW")
        XCTAssertEqual(c.family, .domestic)
        XCTAssertEqual(c.sponsor, "ARRL")
        XCTAssertEqual(c.modeClasses, [.cw], "'Use only CW during the CW weekend'")
        XCTAssertEqual(c.bands, [.m160, .m80, .m40, .m20, .m15, .m10],
                       "'Use only the 1.8, 3.5, 7, 14, 21, and 28 MHz bands'")
        XCTAssertEqual(c.cqLabel, "SS", "the package: 'stations calling “CQ SS” on CW'")
        XCTAssertEqual(c.sides.map(\.id), ["wve"])
        XCTAssertNil(c.pairing)
        XCTAssertTrue(c.bonuses.isEmpty, "no bonus points")
        XCTAssertNil(c.scoreFactors, "no final-score multiplier")
        XCTAssertTrue(c.tokenSets.isEmpty, "the section list is the app's built-in set, not a copy")
    }

    func testNotesCarryProvenanceAndTheArticleThreeMarkers() throws {
        let c = try fixture.contest
        let notes = try XCTUnwrap(c.notes)
        for needle in ["Version 2.2", "fetched 2026-12-07", "verified: partial",
                       "OPEN QUESTION 1:", "OPEN QUESTION 2:", "KNOWN LIMITATION 3:", "OPEN QUESTION 4:",
                       "KNOWN LIMITATION 5:", "KNOWN LIMITATION 6:"] {
            XCTAssertTrue(notes.contains(needle), needle)
        }
        XCTAssertEqual(notes.components(separatedBy: "OPEN QUESTION ").count - 1, 3)
        XCTAssertEqual(notes.components(separatedBy: "KNOWN LIMITATION ").count - 1, 3)
        XCTAssertEqual(c.caveats.map(\.kind),
                       [.provenance, .ruleInference, .scoreAffecting, .ruleInference, .cosmetic, .cosmetic])
        // The call is a declared piece of the exchange: no item tells the
        // operator to put it in the message by hand.
        XCTAssertFalse(notes.contains("PUT YOUR CALL SIGN"))
        XCTAssertFalse(c.caveats.contains { $0.summary.lowercased().contains("call sign") })
        for caveat in c.caveats {
            let detail = try XCTUnwrap(caveat.detail, caveat.summary)
            XCTAssertTrue(notes.contains(detail), "a caveat's detail is copied from the notes, never retyped: \(caveat.summary)")
            XCTAssertFalse(caveat.summary.isEmpty)
        }
    }

    // MARK: Sections

    func testEightyFiveSectionsAndTheIrregularOnes() throws {
        let c = try fixture.contest
        let sections = try XCTUnwrap(c.tokenSet(id: "sections"))
        XCTAssertEqual(sections.tokens.count, 85, "'These are the names of the 85 W/VE sections'")
        XCTAssertEqual(Set(sections.tokens.map(\.abbr)).count, 85)
        let irregular = ["TER": "Territories", "GH": "Ontario Golden Horseshoe", "PAC": "Pacific", "MDC": "Maryland-DC",
                         "NLI": "New York City-Long Island", "EB": "East Bay", "WTX": "West Texas", "ONE": "Ontario East"]
        for (abbr, name) in irregular {
            XCTAssertEqual(sections.token(for: abbr)?.name, name, abbr)
        }
        // A state, the territories' own postal codes, and the two 2023 removals are not sections.
        for bad in ["TX", "NY", "YT", "NT", "NU", "MAR", "GTA", "DX"] {
            XCTAssertFalse(sections.accepts(bad), bad)
        }
        let cls = try XCTUnwrap(c.multipliers.first)
        XCTAssertEqual(c.multipliers.count, 1)
        XCTAssertEqual(cls.id, "section")
        XCTAssertEqual(cls.roster, "sections")
        XCTAssertEqual(cls.counting, ["wve": .once])
    }

    // MARK: Exchange

    func testExchangeIsNumberPrecedenceCallCheckSectionWithNoReport() throws {
        let c = try fixture.contest
        // "the sequential serial number of the contact, your precedence …,
        // your call sign, your check …, and the abbreviation for your ARRL or
        // RAC section" — five pieces, in the order the sponsor recommends.
        XCTAssertEqual(c.exchange.map(\.id), ["serial", "precedence", "call", "check", "section"])
        XCTAssertEqual(c.exchange.map(\.kind), [.serial, .precedence, .callEcho, .check, .token])
        XCTAssertEqual(c.sentElements(for: "wve").map(\.id), ["serial", "precedence", "call", "check", "section"])
        // The echoed call is the contact's call: the row has no field for it…
        XCTAssertEqual(c.receivedElements(for: "wve").map(\.id), ["serial", "precedence", "check", "section"])
        // …and the Cabrillo line no column — the 13-wide call column it
        // already has stands for it (the sponsor's template: each call once).
        XCTAssertEqual(c.receivedElements(for: "wve", includingCallEcho: true).map(\.id),
                       ["serial", "precedence", "call", "check", "section"])
        XCTAssertFalse(c.cabrillo.callEchoColumn)
        XCTAssertFalse(c.exchange.contains { $0.kind == .rst }, "no signal report in a Sweepstakes exchange")
        XCTAssertEqual(c.exchange.filter { $0.kind != .callEcho }.map(\.fixed), [false, true, true, true],
                       "only the number changes per contact")
        XCTAssertTrue(c.exchange.allSatisfy(\.required))
        XCTAssertEqual(c.exchange.map(\.cabrilloWidth), [4, 1, 0, 2, 3])
        XCTAssertEqual(c.exchange[4].sentBy["wve"]?.sets, ["sections"])
        XCTAssertEqual(c.exchange[2].sentBy.keys.sorted(), ["wve"])
        // Contest Setup asks for what the entrant chooses: not the number, not the call.
        XCTAssertEqual(ContestEntryForm.setupElements(contest: c, side: "wve").map(\.id), ["precedence", "check", "section"])
    }

    // MARK: Messages

    func testTheExchangeMessageCarriesTheCallBetweenPrecedenceAndCheck() throws {
        let f = try fixture
        // "Exchange example: 123 B K5OT 65 STX": the number has its own macro,
        // and {EXCH} is the rest, the station's own call in its place.
        let defaults = MessageSets.defaults(for: f.contest, sideID: "wve")
        XCTAssertEqual(defaults.searchPounce[1], "{SERIAL} {EXCH}")
        XCTAssertEqual(defaults.run[1], "{CALL} {SERIAL} {EXCH}")

        let form = ContestEntryForm(contest: f.contest, sideID: "wve")
        XCTAssertEqual(form.sentTemplate, "{SERIAL} {EXCH}")
        // A low-power, non-assisted single operator, first licensed in 1971, in North Texas:
        // the precedence is derived from the category, never typed.
        let entrant = f.entrant(.singleOp, .nonAssisted, .low, callsign: "ke5cw")
        XCTAssertEqual(form.exchangeMacro(log: entrant), "A KE5CW 71 NTX")
        XCTAssertEqual(form.missingSent(log: entrant), [])
        // The other rows of rule 4.2 follow the category the same way…
        XCTAssertEqual(form.exchangeMacro(log: f.entrant(.singleOp, .nonAssisted, .qrp)), "Q W5XYZ 71 NTX")
        XCTAssertEqual(form.exchangeMacro(log: f.entrant(.singleOp, .assisted, .high)), "U W5XYZ 71 NTX")
        XCTAssertEqual(form.exchangeMacro(log: f.entrant(.multiOp, .assisted, .high)), "M W5XYZ 71 NTX")
        // …and a precedence typed in Setup wins over the derived one.
        var typed = f.entrant(.singleOp, .nonAssisted, .low)
        typed.sentExchange["precedence"] = ["S"]
        XCTAssertEqual(form.exchangeMacro(log: typed), "S W5XYZ 71 NTX")
        // What is stored on a contact is the four values; the call is not repeated in the row.
        XCTAssertEqual(form.sent(log: entrant, rst: "", serial: 123),
                       ["serial": "123", "precedence": "A", "check": "71", "section": "NTX"])
    }

    func testReceivedElementValidation() throws {
        let c = try fixture.contest
        func value(_ raw: String, _ id: String) -> [String]? {
            guard let element = c.exchange.first(where: { $0.id == id }) else { return nil }
            return try? ExchangeValidator.validate(raw, element: element, contest: c, side: "wve").get()
        }
        // "a consecutive contact number starting with 1"
        XCTAssertEqual(value("1", "serial"), ["1"])
        XCTAssertEqual(value("007", "serial"), ["7"])
        XCTAssertEqual(value("1234", "serial"), ["1234"])
        for bad in ["0", "", "12A", "123456"] { XCTAssertNil(value(bad, "serial"), bad) }

        // Rule 4.2's six letters, and nothing else.
        for letter in ["Q", "A", "B", "U", "M", "S"] { XCTAssertEqual(value(letter, "precedence"), [letter]) }
        XCTAssertEqual(value("q", "precedence"), ["Q"])
        for bad in ["C", "X", "AB", "", "1"] { XCTAssertNil(value(bad, "precedence"), bad) }

        // "The last two digits of the year" — exactly two, as sent: 2005 is 05.
        XCTAssertEqual(value("05", "check"), ["05"])
        XCTAssertEqual(value("72", "check"), ["72"])
        XCTAssertEqual(value("00", "check"), ["00"])
        for bad in ["5", "005", "1972", "7A", ""] { XCTAssertNil(value(bad, "check"), bad) }

        // "send and log the abbreviations in the ARRL Contest Multipliers List"
        for good in ["NTX", "TER", "GH", "PAC", "MDC", "ct"] { XCTAssertEqual(value(good, "section"), [good.uppercased()]) }
        for bad in ["TX", "MAR", "GTA", "YT", "DX", "DL", ""] { XCTAssertNil(value(bad, "section"), bad) }
    }

    func testSentPrecedenceIsDerivedForEveryCategoryRowInTheRules() throws {
        let f = try fixture
        let element = try XCTUnwrap(f.contest.exchange.first { $0.id == "precedence" })
        XCTAssertEqual(element.letters, ["Q", "A", "B", "U", "M", "S"])
        XCTAssertEqual(element.derived?.kind, "categoryTable")
        XCTAssertEqual(element.derived?.table.count, 9, "one row per category in rule 4.2")
        // Rule 4.2, with the Cabrillo header of each category's own template.
        XCTAssertEqual(f.derivedPrecedence(.singleOp, .nonAssisted, .qrp), "Q", "Single Operator, QRP")
        XCTAssertEqual(f.derivedPrecedence(.singleOp, .nonAssisted, .low), "A", "Single Operator, Low Power")
        XCTAssertEqual(f.derivedPrecedence(.singleOp, .nonAssisted, .high), "B", "Single Operator, High Power")
        XCTAssertEqual(f.derivedPrecedence(.singleOp, .assisted, .qrp), "U", "Single Operator Unlimited, QRP")
        XCTAssertEqual(f.derivedPrecedence(.singleOp, .assisted, .low), "U", "Single Operator Unlimited, Low Power")
        XCTAssertEqual(f.derivedPrecedence(.singleOp, .assisted, .high), "U", "Single Operator Unlimited, High Power")
        XCTAssertEqual(f.derivedPrecedence(.multiOp, .assisted, .low), "M", "Multioperator, Low Power")
        XCTAssertEqual(f.derivedPrecedence(.multiOp, .assisted, .high), "M", "Multioperator, High Power")
        XCTAssertEqual(f.derivedPrecedence(.multiOp, .assisted, .high, station: .school), "S", "School Club")
        // School Club has "no power subcategories": the station decides, whatever else the header says.
        XCTAssertEqual(f.derivedPrecedence(.singleOp, .nonAssisted, .low, station: .school), "S")
        // A Multioperator is M with or without the assisted line.
        XCTAssertEqual(f.derivedPrecedence(.multiOp, .nonAssisted, .high), "M")
        // Not categories: the table's "Multioperator, Single Transmitter — QRP: No", and a checklog.
        XCTAssertNil(f.derivedPrecedence(.multiOp, .assisted, .qrp))
        XCTAssertNil(f.derivedPrecedence(.checklog, .nonAssisted, .low))

        let categories = f.contest.categories
        XCTAssertEqual(categories.allowedOperators, ["SINGLE-OP", "MULTI-OP", "CHECKLOG"])
        XCTAssertEqual(categories.allowedAssisted, ["NON-ASSISTED", "ASSISTED"])
        XCTAssertEqual(categories.allowedPowers, ["HIGH", "LOW", "QRP"])
        XCTAssertEqual(categories.allowedStations, ["FIXED", "SCHOOL"])
        XCTAssertEqual(categories.allowedTransmitters, ["ONE"], "'Only one transmitted signal is permitted at any time'")
        XCTAssertEqual(categories.allowedBands, ["ALL"])
        XCTAssertEqual(categories.allowedOverlays, [], "KNOWN LIMITATION 5: no Cabrillo word is printed for Limited Antennas")
    }

    // MARK: Points and multipliers

    func testTwoPointsPerContactAndSectionsOncePerContest() throws {
        let f = try fixture
        XCTAssertEqual(f.contest.points.map(\.points), [2], "'Each contact counts for two (2) points'")
        let s = f.score([
            f.qso("K1ABC", section: "EMA", minutes: 0, band: .m20),
            // The same section from another station on a second band: two more points, no new multiplier.
            f.qso("K1XYZ", section: "EMA", minutes: 1, band: .m40),
            f.qso("W9JJ", section: "IL", minutes: 2, band: .m40),
            f.qso("VY1AAA", section: "TER", minutes: 3, band: .m80),
        ])
        XCTAssertEqual(s.validQSOs, 4)
        XCTAssertEqual(s.qsoPoints, 8)
        XCTAssertEqual(s.multiplierCount, 3, "a per-band count would say 4")
        XCTAssertEqual(s.workedValues(classID: "section"), ["EMA", "IL", "TER"])
        XCTAssertEqual(s.multiplierKeys, [.init(classID: "section", value: "EMA", scope: ""),
                                          .init(classID: "section", value: "IL", scope: ""),
                                          .init(classID: "section", value: "TER", scope: "")])
        XCTAssertEqual(s.total, 24, "'Final score equals the total QSO points times the total multipliers contacted'")
        XCTAssertEqual(s.bonusPoints, 0)
    }

    func testEachStationOnceRegardlessOfBand() throws {
        let f = try fixture
        XCTAssertEqual(f.contest.dupe, DupeRule(scope: .contest, locationSensitive: false))
        let first = f.qso("K1ABC", section: "EMA", minutes: 0, band: .m20)
        let secondBand = f.qso("K1ABC", section: "EMA", minutes: 5, band: .m40, serial: "9")
        // …and a different section does not make it a new contact either.
        let otherSection = f.qso("K1ABC", section: "WMA", minutes: 9, band: .m80, serial: "12")
        let s = f.score([first, secondBand, otherSection])
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertEqual(s.dupeCount, 2, "'Each station may be contacted only once, regardless of band'")
        XCTAssertEqual(s.dupeRowIDs, [secondBand.id, otherSection.id])
        XCTAssertEqual(s.qsoPoints, 2)
        XCTAssertEqual(s.workedValues(classID: "section"), ["EMA"], "a dupe earns no multiplier")
    }

    // MARK: Scope

    func testOnlyWVEStationsCount() throws {
        let f = try fixture
        // 'W/VE stations may only contact other W/VE stations for contest credit.'
        let dx = [f.qso("DL1AA", section: "CT", minutes: 0),       // typed with a section it cannot have sent
                  f.qso("XE1AA", section: "STX", minutes: 1),
                  f.qso("CY9C", section: "NS", minutes: 2),        // 'with the exception of … St. Paul Island
                  f.qso("CY0S", section: "NS", minutes: 3)]        //  and Sable Island'
        let home = [f.qso("K1ABC", section: "EMA", minutes: 4), f.qso("VE3XYZ", section: "GH", minutes: 5),
                    f.qso("KL7AA", section: "AK", minutes: 6), f.qso("KH6AA", section: "PAC", minutes: 7),
                    f.qso("KP4AA", section: "PR", minutes: 8), f.qso("KP2AA", section: "VI", minutes: 9),
                    f.qso("KH2AA", section: "PAC", minutes: 10),
                    // OPEN QUESTION 2: the country file gives every KG4 call to Guantanamo.
                    f.qso("KG4ABC", section: "VA", minutes: 11)]
        let s = f.score(dx + home)
        XCTAssertEqual(s.outOfScopeCount, 4)
        XCTAssertEqual(s.outOfScopeRowIDs, Set(dx.map(\.id)))
        XCTAssertEqual(s.validQSOs, 8)
        XCTAssertEqual(s.qsoPoints, 16)
        XCTAssertEqual(s.workedValues(classID: "section"), ["EMA", "GH", "AK", "PAC", "PR", "VI", "VA"],
                       "a DX row's section is no multiplier")
        for row in dx { XCTAssertNil(s.pointsByRowID[row.id], row.call) }
        XCTAssertEqual(s.invalidModeCount, 0)
        XCTAssertEqual(s.dupeCount, 0)
        // "there is no penalty for including those contacts in a submitted log": the row is still written.
        let text = CabrilloExporter.export(log: f.log(dx + home), contest: f.contest, score: s)
        XCTAssertTrue(text.contains(" DL1AA "), text)

        let wve = try XCTUnwrap(f.contest.side(id: "wve"))
        XCTAssertEqual(wve.predicate, wve.workedPredicate)
        XCTAssertEqual(wve.workedPredicate.kind, .dxccIn)
        XCTAssertEqual(wve.workedPredicate.codes?.count, 19)
        XCTAssertEqual(Set(wve.workedPredicate.codes ?? []).intersection([211, 252]), [], "Sable and St. Paul")
    }

    func testAnIncompleteRowEarnsNothing() throws {
        let f = try fixture
        var noSection = f.qso("K1ABC", section: "EMA")
        noSection.rcvd["section"] = nil
        let s = f.score([noSection])
        XCTAssertEqual(s.validQSOs, 0)
        XCTAssertEqual(s.outOfScopeCount, 1)
    }

    // MARK: Mode

    func testPhoneIsInvalidInTheCWWeekendRatherThanZeroPoint() throws {
        let f = try fixture
        let phone = f.qso("K1ABC", section: "EMA", minutes: 0, modeClass: .phone, rawMode: "SSB")
        let cw = f.qso("K1ABC", section: "EMA", minutes: 1)
        let s = f.score([phone, cw])
        XCTAssertEqual(s.invalidModeCount, 1, "'Use only CW during the CW weekend'")
        XCTAssertEqual(s.invalidRowIDs, [phone.id])
        XCTAssertNil(s.pointsByRowID[phone.id], "not a zero-point contact: not a contact")
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertEqual(s.dupeCount, 0, "an invalid row never makes the real contact a dupe")
        XCTAssertEqual(s.qsoPoints, 2)
        XCTAssertEqual(s.multiplierCount, 1)

        let alone = f.score([phone])
        XCTAssertEqual(alone.validQSOs, 0)
        XCTAssertEqual(alone.qsoPoints, 0)
        XCTAssertTrue(alone.multiplierKeys.isEmpty)
    }

    // MARK: 24 of 30 hours

    func testOperatingTimeRule() throws {
        let c = try fixture.contest
        XCTAssertEqual(c.operatingTime, OperatingTimeRule(maxMinutes: 1440, minOffMinutes: 30),
                       "'All stations may operate no more than 24 of the 30 hours … Off times must be at least 30 minutes long'")
    }

    func testTheSponsorsOffTimeExample() throws {
        let f = try fixture
        let day = SweepstakesFixture.utc("2027-11-07T00:00:00Z")
        func rows(_ hhmm: [Int], seconds: [Int] = [0, 0, 0]) -> [QSO] {
            hhmm.enumerated().map { i, t in
                f.qso(SweepstakesFixture.call(i), section: "CT", minutes: (t / 100) * 60 + t % 100, from: day, seconds: seconds[i])
            }
        }
        // "If your last QSO before the break is at 0114, then the next QSO
        // should not resume until 0145 or later" — "minutes 0115 through 0144
        // (30 consecutive “empty” minutes) counts as off time".
        let thirty = rows([100, 114, 145])
        var s = f.score(thirty)
        XCTAssertEqual(s.offMinutes, 30)
        XCTAssertEqual(s.operatedMinutes, 14)
        XCTAssertEqual(s.outOfTimeCount, 0)
        XCTAssertEqual(s.validQSOs, 3)
        let text = CabrilloExporter.export(log: f.log(thirty), contest: f.contest, score: s)
        XCTAssertTrue(text.components(separatedBy: "\n").contains("OFFTIME: 2027-11-07 0115 2027-11-07 0144"), text)

        // "The period of 0115 to 0143 is 29 empty minutes and will not count as off time at all".
        let twentyNine = rows([100, 114, 144])
        s = f.score(twentyNine)
        XCTAssertEqual(s.offMinutes, 0)
        XCTAssertEqual(s.operatedMinutes, 44)
        XCTAssertFalse(CabrilloExporter.export(log: f.log(twentyNine), contest: f.contest, score: s).contains("OFFTIME:"))

        // "(seconds are ignored)": 01:14:59 to 01:45:00 is still minutes 0115 through 0144.
        s = f.score(rows([100, 114, 145], seconds: [0, 59, 0]))
        XCTAssertEqual(s.offMinutes, 30)
        XCTAssertEqual(s.operatedMinutes, 14)
    }

    func testContactsAfterTwentyFourHoursAreUnscoredAndStillExported() throws {
        let f = try fixture
        // A contact every 20 minutes from the first: no gap is off time, so
        // the 73rd falls exactly 24 hours (1440 minutes) in and still counts.
        var rows = (0...72).map { f.qso(SweepstakesFixture.call($0), section: "CT", minutes: $0 * 20) }
        let late = [f.qso("VY1AAA", section: "TER", minutes: 1441), f.qso("KH6AA", section: "PAC", minutes: 1445)]
        rows += late
        let s = f.score(rows)
        XCTAssertEqual(s.operatedMinutes, 1440)
        XCTAssertEqual(s.offMinutes, 0)
        XCTAssertEqual(s.outOfTimeRowIDs, Set(late.map(\.id)),
                       "'Contacts logged after 24 hours of operation will not be counted toward the final score'")
        XCTAssertEqual(s.validQSOs, 73)
        XCTAssertEqual(s.qsoPoints, 146)
        XCTAssertEqual(s.workedValues(classID: "section"), ["CT"], "a late contact's section is no multiplier")
        XCTAssertEqual(s.total, 146)
        for row in late { XCTAssertNil(s.pointsByRowID[row.id], row.call) }
        XCTAssertEqual(s.dupeCount, 0)
        XCTAssertEqual(s.outOfScopeCount, 0)

        // "there is no penalty for including those contacts in a submitted log"
        let lines = CabrilloExporter.export(log: f.log(rows), contest: f.contest, score: s).components(separatedBy: "\n")
        XCTAssertEqual(lines.filter { $0.hasPrefix("QSO: ") }.count, 75)
        XCTAssertTrue(lines.contains { $0.hasPrefix("QSO: ") && $0.contains(" VY1AAA ") && $0.contains("2027-11-07 2101") })
        XCTAssertTrue(lines.contains { $0.hasPrefix("QSO: ") && $0.contains(" KH6AA ") })
        XCTAssertTrue(lines.contains("CLAIMED-SCORE: 146"))
    }

    func testANoCreditContactDoesNotInterruptABreak() throws {
        // KNOWN LIMITATION 3 — this pins what the engine does today, not the
        // sponsor's rule ("Off Time: A period during which no contacts are
        // logged"): operating time is measured over the rows that count, so
        // a DX contact logged at 0130 leaves 0115–0144 credited as off time.
        let f = try fixture
        let day = SweepstakesFixture.utc("2027-11-07T00:00:00Z")
        let s = f.score([f.qso("K1AAA", section: "CT", minutes: 60, from: day),
                         f.qso("K1ABA", section: "CT", minutes: 74, from: day),
                         f.qso("DL1AA", section: "CT", minutes: 90, from: day),
                         f.qso("K1ACA", section: "CT", minutes: 105, from: day)])
        XCTAssertEqual(s.outOfScopeCount, 1)
        XCTAssertEqual(s.offMinutes, 30)
        XCTAssertEqual(s.operatedMinutes, 14)
    }

    // MARK: Schedule

    func testScheduleIsTheFirstFullWeekendOfNovember2027() throws {
        let c = try fixture.contest
        let windows = try XCTUnwrap(c.schedule)
        XCTAssertEqual(windows.count, 1)
        // Calendar: "SS CW … Nov 6-8" (2027). "Begins 2100 UTC Saturday and
        // runs through 0259 UTC Monday" — the end is the first instant after.
        XCTAssertEqual(windows[0].start, SweepstakesFixture.utc("2027-11-06T21:00:00Z"))
        XCTAssertEqual(windows[0].end, SweepstakesFixture.utc("2027-11-08T03:00:00Z"))
        XCTAssertEqual(windows[0].end.timeIntervalSince(windows[0].start), 30 * 3600, "'the 30-hour period'")
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        XCTAssertEqual(utc.component(.weekday, from: windows[0].start), 7, "Saturday")
        XCTAssertEqual(utc.component(.weekday, from: windows[0].end), 2, "Monday")
        XCTAssertEqual(utc.component(.day, from: windows[0].start), 6, "1 November 2027 is a Monday: the first full weekend is the 6th–7th")
        let lastMinute = SweepstakesFixture.utc("2027-11-08T02:59:59Z")
        XCTAssertTrue(windows[0].start <= lastMinute && lastMinute < windows[0].end, "0259 is in")
        XCTAssertTrue(c.weeklySessions.isEmpty)
    }

    // MARK: Cabrillo

    func testCabrilloHeaderAndTheSponsorsTemplateLines() throws {
        let f = try fixture
        XCTAssertEqual(f.contest.cabrillo.contest, "ARRL-SS-CW")
        XCTAssertEqual(f.contest.cabrillo.location, .section)
        XCTAssertEqual(f.contest.cabrillo.categoryMode, "CW")
        XCTAssertTrue(f.contest.cabrillo.submittable)
        XCTAssertFalse(f.contest.cabrillo.transmitterColumn)
        XCTAssertFalse(f.contest.cabrillo.reportColumn)

        let log = f.templateLog()
        let score = ScoreEngine.score(log: log, contest: f.contest)
        XCTAssertEqual(score.validQSOs, 5)
        XCTAssertEqual(score.total, 10 * 5, "five contacts, five sections")
        let lines = CabrilloExporter.export(log: log, contest: f.contest, score: score).components(separatedBy: "\n")
        // The sponsor's Multioperator CW template header.
        for header in ["CONTEST: ARRL-SS-CW", "CALLSIGN: W1AW", "LOCATION: CT", "CATEGORY-OPERATOR: MULTI-OP",
                       "CATEGORY-TRANSMITTER: ONE", "CATEGORY-ASSISTED: ASSISTED", "CATEGORY-BAND: ALL",
                       "CATEGORY-POWER: HIGH", "CATEGORY-MODE: CW", "CATEGORY-STATION: FIXED", "CLAIMED-SCORE: 50"] {
            XCTAssertTrue(lines.contains(header), header)
        }
        // The sponsor's QSO data template, field for field ("spaces delimit").
        XCTAssertEqual(lines.filter { $0.hasPrefix("QSO: ") }.map(SweepstakesFixture.collapsed),
                       SweepstakesFixture.templateLines(mode: "CW"))
        XCTAssertEqual(SweepstakesFixture.templateLines(mode: "CW")[0],
                       "QSO: 14000 CW 2009-11-07 2100 W1AW 1 M 38 CT K8MM 1 Q 92 MI")
        // Fourteen fields after "QSO:", with the call echo declared: the element writes no column of its own.
        XCTAssertTrue(f.contest.exchange.contains { $0.id == "call" && $0.kind == .callEcho })
        XCTAssertFalse(f.contest.cabrillo.callEchoColumn)
        for line in lines where line.hasPrefix("QSO: ") {
            XCTAssertEqual(SweepstakesFixture.collapsed(line).split(separator: " ").count - 1, 14, line)
            XCTAssertEqual(line.components(separatedBy: "W1AW").count - 1, 1, "my call once: \(line)")
        }
        // …and this app's own bytes for the first of them: each call once, in the 13-wide call columns.
        let pad = { (n: Int) in String(repeating: " ", count: n) }
        XCTAssertEqual(CabrilloExporter.qsoLine(log.qsos[0], myCall: "W1AW", contest: f.contest, side: "wve"),
                       "QSO: 14000 CW 2009-11-07 2100 W1AW" + pad(10) + "1" + pad(4) + "M 38 CT" + pad(2)
                           + "K8MM" + pad(10) + "1" + pad(4) + "Q 92 MI ")
    }

    func testCategoryModeIsPinnedEvenForAnEmptyLog() throws {
        let f = try fixture
        let text = CabrilloExporter.export(log: f.log([]), contest: f.contest, score: .init())
        XCTAssertTrue(text.components(separatedBy: "\n").contains("CATEGORY-MODE: CW"), text)
        XCTAssertTrue(text.components(separatedBy: "\n").contains("LOCATION: NTX"), text)
    }

    // MARK: What a station sends, offered

    func testTheCallHistoryFileIsTheCommunitysSSCWFile() throws {
        let source = try XCTUnwrap(try fixture.contest.sources.callHistory)
        XCTAssertEqual(source.filePrefix, "SSCW")
        XCTAssertEqual(source.token, "SSCW")
        XCTAssertEqual(source.kind, .n1mm)
        XCTAssertEqual(source.fields, ["section": ["Sect"], "check": ["CK"]],
                       "the file's precedence column is all but empty, and a precedence is not the station's to keep")
        XCTAssertTrue(source.claims(fileNamed: "SSCW.txt"))
        XCTAssertFalse(source.claims(fileNamed: "SSSSB_002.txt"), "the Phone weekend has its own file")
    }

    /// The check (the year first licensed) and the section are the station's
    /// to keep; the number changes every contact and the precedence with
    /// this year's power. Rows in the shape of `SSCW.txt` (listed 2026-11-02;
    /// `docs/research/n1mm_contest_callhistory_verify.json`), its one-digit
    /// and `-1` checks included.
    func testCheckAndSectionAreOfferedAndTheNumberAndPrecedenceNeverAre() throws {
        let contest = try fixture.contest
        let offered = Dictionary(uniqueKeysWithValues: contest.exchange.map { ($0.id, $0.prefill) })
        XCTAssertEqual(offered["check"], [.callHistory, .stationMemory])
        XCTAssertEqual(offered["section"], [.callHistory, .stationMemory])
        XCTAssertEqual(offered["serial"], [])
        XCTAssertEqual(offered["precedence"], [])
        XCTAssertEqual(offered["call"], [])

        let form = ContestEntryForm(contest: contest, sideID: "wve")
        let file = CallHistoryFile.parse("""
        !!Order!!,Call,Sect,State,CK,Exch1,
        # SSCW
        K5NA,STX,TX,72,
        W1AW,CT,CT,3,
        N0XX,MN,MN,-1,
        K9ZZ,IL,IL,88,B
        """)
        XCTAssertTrue(try XCTUnwrap(contest.sources.callHistory).isDeclared(inCommentTokens: file.tokens))
        func offers(_ call: String, index: StationMemory.Index = .empty,
                    file: CallHistoryFile.Parsed? = nil) -> [String: ContestPrefill.Offer] {
            ContestPrefill.offers(call: call, form: form, log: [], index: index, callHistory: file)
        }

        XCTAssertEqual(offers("K5NA", file: file), [
            "check": .init(value: "72", source: .callHistory),
            "section": .init(value: "STX", source: .callHistory),
        ])
        XCTAssertEqual(offers("W1AW", file: file), ["section": .init(value: "CT", source: .callHistory)],
                       "a one-digit check is no check")
        XCTAssertEqual(offers("N0XX", file: file), ["section": .init(value: "MN", source: .callHistory)])
        XCTAssertEqual(offers("K9ZZ", file: file), [
            "check": .init(value: "88", source: .callHistory),
            "section": .init(value: "IL", source: .callHistory),
        ], "the one precedence the file lists is not offered")

        // Last year's log of this contest: what he sent outranks the file,
        // and still no number and no precedence.
        let earlier = StationMemory.Index(byCall: ["K5NA": [StationMemory.ArchiveEntry(
            call: "K5NA", theirLoc: "", partyID: "arrlsscw", year: 2026,
            timestampUTC: Date(timeIntervalSince1970: 1_794_000_000), isCountyOfItsParty: false,
            rcvd: ["serial": "40", "precedence": "A", "check": "72", "section": "NTX"])]])
        XCTAssertEqual(offers("K5NA", index: earlier, file: file), [
            "check": .init(value: "72", source: .archive(partyID: "arrlsscw", year: 2026)),
            "section": .init(value: "NTX", source: .archive(partyID: "arrlsscw", year: 2026)),
        ])
    }
}
