import XCTest
@testable import QSOPartyLogger

/// ARRL 10-Meter Contest — the bundled `Resources/Contests/arrl10m.json`,
/// built by `docs/research/gen_arrl10m.py` from the sponsor's rules (Version
/// 2.0) and the ARRL Contest Multipliers List, both read 2026-12-07. See
/// `docs/research/arrl10m_rules.md`.
///
/// Every test loads the **bundled** file through the catalogue, so a file
/// that stops decoding, or a token list that changes, fails here. Sponsor
/// sentences are quoted where a test pins the rule they state.
final class ARRL10MeterTests: XCTestCase {
    var seq = 0

    override func setUp() { seq = 0 }

    // MARK: Builders

    func utc(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    /// 0000 UTC Saturday 11 December 2027 — the start of the 2027 running.
    var start: Date { utc("2027-12-11T00:00:00Z") }

    func contest() throws -> ContestDefinition {
        try XCTUnwrap(ContestCatalog.loadBundled(bundle: .main).first { $0.id == "arrl10m" },
                      "arrl10m.json is not in the app bundle, or does not decode and validate")
    }

    /// One 10 m row from a Texas station. Every call advances the clock a
    /// minute unless `minute` (from the contest's start) places it.
    func row(_ call: String, _ exchange: String, _ mode: ModeClass = .phone, minute: Int? = nil,
             at time: Date? = nil, freq: Int? = nil) -> QSO {
        seq += 1
        let rst = mode == .cw ? "599" : "59"
        return QSO(timestampUTC: time ?? start.addingTimeInterval(Double(minute ?? seq) * 60), call: call, band: .m10,
                   modeClass: mode, rawMode: mode == .cw ? "CW" : mode == .phone ? "SSB" : "FT8",
                   freqKHz: freq ?? (mode == .cw ? 28_030 : 28_400),
                   sent: ["rst": rst, "location": "TX"], rcvd: ["rst": rst, "location": exchange])
    }

    /// A log whose side nobody chose: `sideID` is the party word `outside`,
    /// which this contest does not declare — a log written before Contest
    /// Setup learned to ask (see `testEverySideScoresAndExportsAlike`).
    func log(_ contest: ContestDefinition, call: String = "KE5CW", side: String = "outside",
             location: String = "TX", rows: [QSO]) -> ContestLog {
        var log = ContestLog(partyID: contest.id)
        log.station.callsign = call
        log.sideID = side
        log.sentExchange = ["rst": ["59"], "location": [location]]
        log.qsos = rows
        return log
    }

    func score(_ rows: [QSO]) throws -> ScoreEngine.ScoreBreakdown {
        let c = try contest()
        return ScoreEngine.score(log: log(c, rows: rows), contest: c)
    }

    /// `value|scope` for every multiplier of one class.
    func keys(_ s: ScoreEngine.ScoreBreakdown, _ classID: String) -> Set<String> {
        Set(s.multiplierKeys.filter { $0.classID == classID }.map { "\($0.value)|\($0.scope)" })
    }

    func squeezed(_ line: String) -> String {
        line.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }

    // MARK: The file

    func testTheBundledFileDecodesValidatesAndSaysWhereItCameFrom() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "arrl10m", withExtension: "json", subdirectory: "Contests"))
        let decoded = try ContestDefinition.decode(try Data(contentsOf: url))
        let c = try contest()
        XCTAssertEqual(decoded, c)
        XCTAssertEqual(c.schemaVersion, 2)
        XCTAssertEqual(c.name, "ARRL 10-Meter Contest")
        XCTAssertEqual(c.family, .dx)
        XCTAssertEqual(c.sponsor, "ARRL")
        XCTAssertEqual(c.bands, [.m10])
        XCTAssertEqual(c.modeClasses, [.phone, .cw])

        let notes = try XCTUnwrap(c.notes)
        XCTAssertTrue(notes.hasPrefix("verified: partial"))
        for marker in ["Version 2.0", "fetched 2026-12-07", "Version: 1.2.0, Revised: May 12, 2023",
                       "OPEN QUESTION", "KNOWN LIMITATION", "RULE INFERENCE"] {
            XCTAssertTrue(notes.contains(marker), "notes should carry '\(marker)'")
        }
        // Article 3: typed caveats, each one's detail copied from the notes.
        XCTAssertEqual(c.caveats.map(\.kind),
                       [.ruleInference, .ruleInference, .ruleInference, .cosmetic, .cosmetic])
        for caveat in c.caveats {
            XCTAssertFalse(caveat.summary.isEmpty)
            let detail = try XCTUnwrap(caveat.detail)
            XCTAssertTrue(notes.contains(detail), "caveat detail is not the notes' own prose: \(caveat.summary)")
        }
    }

    func testTheCatalogueListsItAsAContestOfItsOwn() throws {
        XCTAssertTrue(ContestCatalog.standalone(bundle: .main).contains { $0.id == "arrl10m" })
        XCTAssertNil(PartyCatalog.party(id: "arrl10m"), "no party file claims the id")
    }

    // MARK: Token sets

    /// The ARRL Contest Multipliers List: 50 states and DC; the 13 provinces
    /// and territories and Labrador ("Canadian Provinces and Territories plus
    /// Labrador"); "the 32 Mexican multipliers used in the ARRL 10-Meter
    /// Contest".
    func testTokenSetsAreTheSponsorsThreeLists() throws {
        let c = try contest()
        let states = try XCTUnwrap(c.tokenSet(id: "states"))
        let provinces = try XCTUnwrap(c.tokenSet(id: "provinces"))
        let mexican = try XCTUnwrap(c.tokenSet(id: "mexicanStates"))
        XCTAssertEqual(c.tokenSets.map(\.id), ["states", "provinces", "mexicanStates", "ituRegions"])
        XCTAssertEqual(states.tokens.count, 51)
        XCTAssertEqual(provinces.tokens.count, 14)
        XCTAssertEqual(mexican.tokens.count, 32)

        // "District of Columbia stations send "DC"."; "Hawaii (KH6) and Alaska (KL7) count as US states."
        XCTAssertEqual(states.token(for: "DC")?.name, "District of Columbia")
        XCTAssertTrue(states.accepts("AK") && states.accepts("HI"))
        XCTAssertFalse(states.accepts("PR"), "Puerto Rico is a DXCC entity here, not a state")
        // The contest's own 14 shadow the built-in 13: Labrador is apart.
        XCTAssertEqual(provinces.abbrs.subtracting(TokenSet.provinces.abbrs), ["LB", "NF"])
        XCTAssertEqual(provinces.token(for: "LB")?.name, "Labrador (VO2)")
        XCTAssertEqual(provinces.token(for: "NF")?.name, "Newfoundland and Labrador (VO1/VO2)")
        XCTAssertFalse(provinces.accepts("NL"), "the sponsor's list has NF and LB, and no NL")
        // The look-alikes on the Mexican page.
        XCTAssertEqual(mexican.token(for: "CMX")?.name, "Ciudad de México")
        XCTAssertEqual(mexican.token(for: "EMX")?.name, "Estado de México")
        XCTAssertEqual(mexican.token(for: "CHI")?.name, "Chiapas")
        XCTAssertEqual(mexican.token(for: "CHH")?.name, "Chihuahua")
        XCTAssertEqual(mexican.token(for: "BAC")?.name, "Baja California")
        XCTAssertEqual(mexican.token(for: "BCS")?.name, "Baja California Sur")
        XCTAssertEqual(mexican.token(for: "QRO")?.name, "Querétaro")
        XCTAssertEqual(mexican.token(for: "QUI")?.name, "Quintana Roo")
        XCTAssertTrue(mexican.abbrs.allSatisfy { $0.count == 3 })

        // One field takes all three: no token may be in two lists.
        XCTAssertEqual(states.abbrs.union(provinces.abbrs).union(mexican.abbrs).count, 51 + 14 + 32)
        XCTAssertTrue(c.tokenSets.allSatisfy { $0.aliases.isEmpty })
    }

    // MARK: Exchange

    /// "All stations send a signal report. W/VE stations, including Alaska and
    /// Hawaii) send their state or province. … Mexican stations send their
    /// state or province. DX stations send a serial number."
    func testExchangeIsAReportAndOneFieldPerKindOfStation() throws {
        let c = try contest()
        XCTAssertEqual(c.sides.map(\.id), ["wve", "xe", "dx"])
        XCTAssertEqual(c.exchange.map(\.id), ["rst", "location"])
        XCTAssertEqual(c.exchange.map(\.kind), [.rst, .token])
        let field = try XCTUnwrap(c.exchange.last)
        XCTAssertTrue(field.required)
        XCTAssertEqual(field.sentBy["wve"]?.sets, ["states", "provinces"])
        XCTAssertEqual(field.sentBy["xe"]?.sets, ["mexicanStates"])
        XCTAssertEqual(field.sentBy["dx"]?.sets, [ExchangeValidator.memberNumberSet])
        XCTAssertEqual(Set(c.exchange[0].sentBy.keys), ["wve", "xe", "dx"])

        // Whoever the entrant is, the field takes what any station may send.
        for side in ["wve", "xe", "dx"] {
            func accepted(_ raw: String) -> [String]? {
                try? ExchangeValidator.validate(raw, element: field, contest: c, side: side).get()
            }
            func owner(_ raw: String) -> String? {
                ExchangeValidator.owningSet(of: raw, element: field, contest: c, side: side)
            }
            XCTAssertEqual(accepted("CT"), ["CT"])
            XCTAssertEqual(accepted("dc"), ["DC"])
            XCTAssertEqual(accepted("AB"), ["AB"])
            XCTAssertEqual(accepted("LB"), ["LB"])
            XCTAssertEqual(accepted("CMX"), ["CMX"])
            XCTAssertEqual(accepted("1256"), ["1256"], "the rules' own example: PY5EG sends 59 1256")
            XCTAssertEqual(accepted("001"), ["001"], "a serial is kept as it was sent")
            for bad in ["NL", "XX", "DX", "0", "123456", "", "CT AB", "12A"] {
                XCTAssertNil(accepted(bad), "'\(bad)' should be refused")
            }
            XCTAssertEqual(owner("CT"), "states")
            XCTAssertEqual(owner("NF"), "provinces")
            XCTAssertEqual(owner("EMX"), "mexicanStates")
            XCTAssertEqual(owner("72"), ExchangeValidator.memberNumberSet)
        }
    }

    /// The entity numbers in the file are typed, so they are checked against
    /// both bundled tables: cty decides who is on which side, the ARRL list
    /// who earns no entity.
    func testWorkedStationsFallOnTheSideTheirCallsignNames() throws {
        let c = try contest()
        func side(_ call: String) -> String? { ScoreEngine.workedSideID(of: row(call, "1"), contest: c) }
        XCTAssertEqual(side("W1AW"), "wve")
        XCTAssertEqual(side("VE6SH"), "wve")
        XCTAssertEqual(side("KH6XX"), "wve", "Hawaii (KH6) and Alaska (KL7) operate as US stations and not DX stations")
        XCTAssertEqual(side("KL7YK"), "wve")
        XCTAssertEqual(side("XE1ZTW"), "xe")
        XCTAssertEqual(side("PY5EG"), "dx")
        XCTAssertEqual(side("KP4NZ"), "dx", "Puerto Rico is DX: it sends a serial number")
    }

    // MARK: The entrant's side, and what it sends

    /// The side is the entrant's callsign's: "W/VE stations, including Alaska
    /// and Hawaii) send their state or province. … Mexican stations send
    /// their state or province. DX stations send a serial number."
    func testTheEntrantsSideComesFromTheCallsign() throws {
        let c = try contest()
        func side(_ call: String) -> String? { ContestEntryForm.defaultSide(contest: c, callsign: call) }
        XCTAssertEqual(side("KE5CW"), "wve")
        XCTAssertEqual(side("VE3ABC"), "wve")
        XCTAssertEqual(side("KL7AA"), "wve")
        XCTAssertEqual(side("KH6AA"), "wve")
        XCTAssertEqual(side("XE1AA"), "xe")
        XCTAssertEqual(side("DL1AA"), "dx")
    }

    /// Contest Setup takes, for the entrant's own exchange, only what the
    /// entrant's side sends.
    func testSetupTakesOnlyWhatTheEntrantsSideSends() throws {
        let c = try contest()
        let location = try XCTUnwrap(c.exchange.first { $0.id == "location" })
        func sent(_ raw: String, _ side: String) -> String? {
            try? ContestEntryForm.validateSent(raw, element: location, contest: c, side: side).get()
        }
        XCTAssertEqual(sent("TX", "wve"), "TX")
        XCTAssertEqual(sent("on", "wve"), "ON")
        XCTAssertNil(sent("123", "wve"), "a W/VE station sends a state or province, never a number")
        XCTAssertNil(sent("CMX", "wve"))
        XCTAssertEqual(sent("CMX", "xe"), "CMX")
        XCTAssertNil(sent("TX", "xe"))
        XCTAssertEqual(sent("123", "dx"), "123")
        XCTAssertNil(sent("TX", "dx"))
    }

    /// What a W/VE station keys: the report and its state — the rules'
    /// example, "VE6SH 599 CT".
    func testAWVEStationSendsTheReportAndItsState() throws {
        let c = try contest()
        XCTAssertEqual(MessageSets.defaults(for: c, sideID: "wve").run[1], "{CALL} {RST} {EXCH}")
        let form = ContestEntryForm(contest: c, sideID: "wve")
        XCTAssertEqual(form.sentTemplate, "{RST} {EXCH}")
        XCTAssertEqual(form.exchangeMacro(log: log(c, side: "wve", location: "TX", rows: [])), "TX")
        XCTAssertEqual(form.missingSent(log: log(c, side: "wve", location: "TX", rows: [])), [])
        XCTAssertEqual(form.sent(log: log(c, side: "wve", location: "TX", rows: []), rst: "59", serial: nil),
                       ["rst": "59", "location": "TX"])
    }

    // MARK: The entry row

    /// The row a W/VE entrant uses: a call, and one field after the report
    /// that takes a state, a province, a Mexican state or a serial number.
    func testTheEntryRowOfAWVEEntrant() throws {
        let c = try contest()
        let form = ContestEntryForm(contest: c, sideID: "wve")
        XCTAssertEqual(form.side, "wve")
        XCTAssertEqual(form.all.map(\.id), ["rst", "location"])
        XCTAssertEqual(form.fields.map(\.id), ["location"])
        XCTAssertNil(form.serial)

        let state = form.read(call: "K1ABC", values: ["location": "ct"])
        XCTAssertEqual(state.status, .valid)
        XCTAssertEqual(state.rcvd["location"], "CT")
        XCTAssertEqual(state.workedSide, "wve")
        XCTAssertTrue(state.creditable)

        let serial = form.read(call: "DL1AA", values: ["location": "123"])
        XCTAssertEqual(serial.status, .valid)
        XCTAssertEqual(serial.rcvd["location"], "123")
        XCTAssertEqual(serial.workedSide, "dx")

        let mexican = form.read(call: "XE1AA", values: ["location": "cmx"])
        XCTAssertEqual(mexican.status, .valid)
        XCTAssertEqual(mexican.rcvd["location"], "CMX")
        XCTAssertEqual(mexican.workedSide, "xe")

        let empty = form.read(call: "K1ABC", values: [:])
        XCTAssertEqual(empty.status, .idle)
        XCTAssertEqual(empty.missing, ["location"])

        let wrong = form.read(call: "K1ABC", values: ["location": "ZZ"])
        guard case .invalid = wrong.status else { return XCTFail("ZZ should be refused, got \(wrong.status)") }
        XCTAssertNotNil(wrong.failure(for: "location"))
        XCTAssertNil(wrong.rcvd["location"])

        // Space goes from the call to the one field, whoever is being worked.
        for worked in ["wve", "xe", "dx", nil] {
            XCTAssertEqual(form.spaceStops(workedSide: worked), ["location"])
        }
        XCTAssertEqual(form.nextSpaceStop(after: nil, workedSide: "wve"), "location")
        XCTAssertNil(form.nextSpaceStop(after: "location", workedSide: "wve"))

        // The row a logged contact becomes: the default report where none was typed.
        XCTAssertEqual(form.received(state, defaultRST: "59"), ["rst": "59", "location": "CT"])
    }

    // MARK: What a station sends, offered

    /// Rows in the shape of the N1MM community's `ARRL10M_2026-003.txt`
    /// (listed 2026-03-05; `docs/research/n1mm_contest_callhistory_verify.json`):
    /// one column after the call, State.
    let historyFile = CallHistoryFile.parse("""
    !!Order!!,Call,State,
    # ARRL10M
    K5NA,TX
    VE3EJ,ON
    XE2X,TAM
    KH6XX,HI
    DL1AA,NY
    W9XX,44
    """)

    func testTheCallHistoryFileIsTheCommunitysARRL10MFile() throws {
        let source = try XCTUnwrap(try contest().sources.callHistory)
        XCTAssertEqual(source.filePrefix, "ARRL10M")
        XCTAssertEqual(source.token, "ARRL10M")
        XCTAssertEqual(source.kind, .n1mm)
        XCTAssertEqual(source.fields, ["location": ["State"]])
        XCTAssertTrue(source.claims(fileNamed: "ARRL10M_2026-003.txt"))
        XCTAssertTrue(source.isDeclared(inCommentTokens: historyFile.tokens))
    }

    /// A state, a province or a Mexican state is the station's to keep and
    /// is offered; the same field carries a DX station's serial number, and
    /// his last number is not his next one.
    func testAStateIsOfferedAndASerialNumberNeverIs() throws {
        let c = try contest()
        let form = ContestEntryForm(contest: c, sideID: "wve")
        func offer(_ call: String, log: [QSO] = [], file: CallHistoryFile.Parsed? = nil) -> ContestPrefill.Offer? {
            ContestPrefill.offers(call: call, form: form, log: log, index: .empty, callHistory: file)["location"]
        }

        // Worked on phone, then called on CW.
        let worked = [row("K1ABC", "MA"), row("XE1ZTW", "CMX"), row("PY5EG", "123")]
        XCTAssertEqual(offer("K1ABC", log: worked), .init(value: "MA", source: .thisLog))
        XCTAssertEqual(offer("XE1ZTW", log: worked), .init(value: "CMX", source: .thisLog))
        XCTAssertNil(offer("PY5EG", log: worked), "PY5EG's next number is not 123")

        // The file, for stations not yet in the log.
        XCTAssertEqual(offer("K5NA", file: historyFile), .init(value: "TX", source: .callHistory))
        XCTAssertEqual(offer("VE3EJ", file: historyFile), .init(value: "ON", source: .callHistory))
        XCTAssertEqual(offer("XE2X", file: historyFile), .init(value: "TAM", source: .callHistory))
        XCTAssertEqual(offer("KH6XX", file: historyFile), .init(value: "HI", source: .callHistory))
        XCTAssertNil(offer("DL1AA", file: historyFile), "a DX call sends a number, whatever the file lists")
        XCTAssertNil(offer("W9XX", file: historyFile), "and a number is never an offer")
        XCTAssertNil(offer("N1NEW", file: historyFile))

        // What was copied outranks the file.
        XCTAssertEqual(offer("K5NA", log: [row("K5NA", "OK")], file: historyFile), .init(value: "OK", source: .thisLog))
    }

    // MARK: Points

    /// "Each phone contact counts for two (2) QSO points. Each CW contact
    /// counts for four (4) QSO points."
    func testPhoneIsTwoPointsAndCWIsFour() throws {
        let phone = row("W1AW", "CT", .phone), cw = row("W1AW", "CT", .cw), ft8 = row("K1XX", "MA", .digital)
        let s = try score([phone, cw, ft8])
        XCTAssertEqual(s.pointsByRowID[phone.id], 2)
        XCTAssertEqual(s.pointsByRowID[cw.id], 4)
        XCTAssertEqual(s.qsoPoints, 6)
        // "Both Phone and CW may be used." — nothing else is a contest contact.
        XCTAssertEqual(s.invalidModeCount, 1)
        XCTAssertNil(s.pointsByRowID[ft8.id])
        XCTAssertEqual(s.validQSOs, 2)
    }

    // MARK: Multipliers

    /// "Each multiplier counts once on phone and once on CW."
    ///
    /// The second assertion is the one a wrong scope fails: counted once for
    /// the log, or once per band (there is one band), Connecticut on CW adds
    /// nothing and the count is 1.
    func testMultipliersCountOncePerMode() throws {
        let c = try contest()
        for cls in c.multipliers {
            XCTAssertEqual(cls.counting, ["wve": .perMode, "xe": .perMode, "dx": .perMode], cls.id)
        }
        let samePhone = try score([row("W1AW", "CT", .phone), row("K1XX", "CT", .phone)])
        XCTAssertEqual(samePhone.multiplierCount, 1, "two stations in one state on one mode are one multiplier")

        let bothModes = try score([row("W1AW", "CT", .phone), row("W1AW", "CT", .cw),
                                   row("DL1ABC", "17", .phone), row("DL1ABC", "18", .cw)])
        XCTAssertEqual(keys(bothModes, "state"), ["CT|phone", "CT|cw"])
        XCTAssertEqual(keys(bothModes, "country"), ["DL|phone", "DL|cw"])
        XCTAssertEqual(bothModes.multiplierCount, 4)
    }

    /// "…the number of US states (plus the District of Columbia), Canadian
    /// Provinces and Territories, Mexican states, DXCC entities, and ITU
    /// regions you contacted." The regions are in
    /// `testAMaritimeMobileCountsItsITURegionOncePerMode`.
    func testEachKindOfMultiplier() throws {
        let s = try score([
            row("W1AW", "CT"), row("W3XYZ", "DC"),
            row("KH6XX", "HI"), row("KL7YK", "AK"),
            row("VE6SH", "AB"), row("VO2AA", "LB"), row("VO1GO", "NF"),
            row("XE1ZTW", "EMX"), row("XE2B", "AGS"),
            row("PY5EG", "1256"), row("DL1ABC", "72"), row("KP4NZ", "1915"),
        ])
        XCTAssertEqual(s.validQSOs, 12)
        // "Hawaii (KH6) and Alaska (KL7) count as US states."
        XCTAssertEqual(keys(s, "state"), ["CT|phone", "DC|phone", "HI|phone", "AK|phone"])
        XCTAssertEqual(keys(s, "province"), ["AB|phone", "LB|phone", "NF|phone"])
        XCTAssertEqual(keys(s, "mexicanState"), ["EMX|phone", "AGS|phone"])
        // The entity comes from the callsign: "Call signs must indicate the DXCC entity of operation."
        XCTAssertEqual(keys(s, "country"), ["PY|phone", "DL|phone", "KP4|phone"])
        XCTAssertEqual(s.multiplierCount, 4 + 3 + 2 + 3)
        XCTAssertEqual(s.total, 12 * 2 * 12)
    }

    /// The rules do not say it; the sponsor's 2025 results do (the notes'
    /// RULE INFERENCE, `docs/research/arrl10m_results_probe.py`): a station
    /// that gives a state or province is never a DXCC entity as well —
    /// whatever it sent.
    func testAmericanCanadianMexicanAlaskanAndHawaiianCallsNeverEarnAnEntity() throws {
        let s = try score([row("W1AW", "5"), row("VE3XX", "7"), row("XE1AA", "3"), row("KH6XX", "9"), row("KL7YK", "11")])
        XCTAssertEqual(s.validQSOs, 5)
        XCTAssertEqual(s.qsoPoints, 10)
        XCTAssertTrue(keys(s, "country").isEmpty)
        XCTAssertEqual(s.multiplierCount, 0)
    }

    /// "DX stations send a serial number." The number is copied and exported,
    /// and is never itself a multiplier.
    func testASerialNumberIsAcceptedAndIsNotAMultiplier() throws {
        let s = try score([row("DL1ABC", "1"), row("DL2XYZ", "250"), row("F5ABC", "1"), row("JA1AAA", "99999")])
        XCTAssertEqual(s.validQSOs, 4)
        XCTAssertEqual(s.outOfScopeCount, 0)
        XCTAssertEqual(keys(s, "country"), ["DL|phone", "F|phone", "JA|phone"])
        XCTAssertTrue(s.multiplierKeys.allSatisfy { Int($0.value) == nil })
        // A row with nothing copied after the report is not a contact the sponsor can check.
        let blank = try score([row("DL1ABC", "")])
        XCTAssertEqual(blank.validQSOs, 0)
        XCTAssertEqual(blank.outOfScopeCount, 1)
    }

    /// "Maritime mobile stations send their ITU Region (1, 2 or 3)" and
    /// "5.2.4 ITU regions", once per mode whatever the call. No entity:
    /// "contacts with aeronautical mobile and maritime mobile stations outside
    /// the US and Canada count for contact credit only."
    func testAMaritimeMobileCountsItsITURegionOncePerMode() throws {
        let s = try score([row("DL1ABC/MM", "1"), row("W1AW/MM", "2"), row("G4ABC/MM", "1"), row("DL1ABC/MM", "1", .cw),
                           row("G4ABC/AM", "2", .cw), row("F5ABC", "3")])
        XCTAssertEqual(s.validQSOs, 6)
        XCTAssertEqual(s.qsoPoints, 4 * 2 + 2 * 4)
        XCTAssertEqual(keys(s, "ituRegion"), ["1|phone", "2|phone", "1|cw"], "F5ABC's 3 is a serial number, and an aircraft sends no region")
        XCTAssertEqual(keys(s, "country"), ["F|phone"])
    }

    /// "DX stations send a serial number": one higher each contact, in the
    /// field where the others send a state, and Setup asks for nothing.
    func testADXEntrantSendsACountingSerialNumber() throws {
        let c = try contest(), form = ContestEntryForm(contest: c, sideID: "dx")
        XCTAssertTrue(form.sendsSerial)
        XCTAssertTrue(ContestEntryForm.setupElements(contest: c, side: "dx").isEmpty)
        XCTAssertEqual(form.sentTemplate, "{RST} {SERIAL}")
        XCTAssertEqual(form.sent(log: log(c, side: "dx", location: "", rows: []), rst: "59", serial: 12)["location"], "12")
        for side in ["wve", "xe"] { XCTAssertFalse(ContestEntryForm(contest: c, sideID: side).sendsSerial, side) }
    }

    /// The entity is found through cty (`list: arrlViaCTY`), which knows the
    /// prefixes the ARRL roster does not print. Every call here is one from
    /// the sponsor-published 2025 log of K5TR that the roster placed nowhere
    /// or in the wrong entity (`arrl10m_rules.md`, section 14).
    func testEntitiesAreFoundThroughCTY() throws {
        let c = try contest()
        XCTAssertEqual(c.multipliers.first { $0.id == "country" }?.resolvers.first?.list, .arrlViaCTY)
        func entity(_ calls: String...) throws -> Set<String> {
            keys(try score(calls.enumerated().map { row($0.element, String($0.offset + 1)) }), "country")
        }
        XCTAssertEqual(try entity("NP4VM", "WP3GW", "WP4RF", "KP4NZ"), ["KP4|phone"], "Puerto Rico, whichever prefix")
        XCTAssertEqual(try entity("MM0TFU", "GM3YTS"), ["GM|phone"], "Scotland")
        XCTAssertEqual(try entity("MW0YVK"), ["GW|phone"], "Wales")
        XCTAssertEqual(try entity("CQ9A", "CT3KN"), ["CT3|phone"], "Madeira")
        XCTAssertEqual(try entity("RZ0L"), ["UA9|phone"], "Asiatic Russia")
        XCTAssertEqual(try entity("TM1C", "F5ABC"), ["F|phone"])
        XCTAssertEqual(try entity("2E0JDQ", "G4BUO"), ["G|phone"])
        XCTAssertEqual(try entity("AZ1D", "L71D", "LU8YE"), ["LU|phone"])
        XCTAssertEqual(try entity("VJ2W"), ["VK|phone"])
        XCTAssertEqual(try entity("XQ3WD"), ["CE|phone"])
        // A WAE-only cty record is the DXCC entity it belongs to: Sicily is Italy.
        XCTAssertEqual(try entity("IT9ABC", "I1ABC"), ["I|phone"])
        XCTAssertEqual(try entity("4U1UN"), ["4U1U|phone"], "the United Nations, not Italy's 4U block")
    }

    /// KNOWN LIMITATION 2, pinned: what was received does not gate the
    /// entity, so a DX call that sent a state earns the state and its entity.
    func testKnownLimitationADXCallThatSentAStateEarnsBoth() throws {
        let s = try score([row("DL1ABC", "CT")])
        XCTAssertEqual(keys(s, "country"), ["DL|phone"])
        XCTAssertEqual(keys(s, "state"), ["CT|phone"])
    }

    // MARK: Dupes

    /// "Contact stations only once per mode." / "Mixed-Mode entrants may
    /// contact stations for contest credit once on phone and once on CW."
    func testAStationCountsOncePerMode() throws {
        let first = row("W1AW", "CT", .phone), again = row("W1AW", "CT", .phone)
        let onCW = row("W1AW", "CT", .cw), moved = row("W1AW", "MA", .phone)
        let s = try score([first, again, onCW, moved])
        XCTAssertEqual(s.validQSOs, 2)
        XCTAssertEqual(s.dupeRowIDs, [again.id, moved.id], "a different exchange does not make a new contact")
        XCTAssertEqual(s.qsoPoints, 2 + 4)
        let c = try contest()
        XCTAssertEqual(c.dupe.scope, .bandMode)
        XCTAssertFalse(c.dupe.locationSensitive)
    }

    // MARK: Operating time

    /// "Operate for a maximum of 36 hours out of the 48-hour period. Off times
    /// must be at least 30 minutes long."
    func testThirtySixHoursOfTheFortyEightWithThirtyMinuteOffTimes() throws {
        let c = try contest()
        XCTAssertEqual(c.operatingTime, OperatingTimeRule(maxMinutes: 36 * 60, minOffMinutes: 30))

        // A contact every 20 minutes is never off: the 109th (minute 2160) is
        // the last inside 36 hours, and what follows earns nothing (OPEN QUESTION 1).
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        let steady = (0...110).map { k in row("K1\(letters[k / 26])\(letters[k % 26])", "CT", minute: k * 20) }
        let s = ScoreEngine.score(log: log(c, rows: steady), contest: c)
        XCTAssertEqual(s.operatedMinutes, 2160)
        XCTAssertEqual(s.validQSOs, 109)
        XCTAssertEqual(s.outOfTimeRowIDs, [steady[109].id, steady[110].id])
        XCTAssertEqual(s.qsoPoints, 109 * 2)

        // 30 empty minutes are an off time; 29 are not.
        let gaps = [row("K1AA", "CT", minute: 0), row("K1AB", "CT", minute: 31), row("K1AC", "CT", minute: 61)]
        let gapLog = log(c, rows: gaps)
        let g = ScoreEngine.score(log: gapLog, contest: c)
        XCTAssertEqual(g.offMinutes, 30)
        XCTAssertEqual(g.operatedMinutes, 30)
        XCTAssertTrue(CabrilloExporter.export(log: gapLog, contest: c, score: g)
            .contains("OFFTIME: 2027-12-11 0001 2027-12-11 0030\n"))
    }

    // MARK: Schedule

    /// "Second full weekend in December. Begins 0000 UTC Saturday and runs
    /// through 2359 UTC Sunday." — ARRL's contest calendar: "Dec 11-12" for 2027.
    func testScheduleIsTheSecondFullWeekendOfDecemberInUTC() throws {
        let c = try contest()
        let windows = try XCTUnwrap(c.schedule)
        XCTAssertEqual(windows.count, 1)
        let window = windows[0]
        XCTAssertEqual(window.start, utc("2027-12-11T00:00:00Z"))
        XCTAssertEqual(window.end, utc("2027-12-13T00:00:00Z"), "2359 UTC Sunday is the whole of that minute")
        XCTAssertEqual(window.end.timeIntervalSince(window.start), 48 * 3600)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        XCTAssertEqual(calendar.component(.weekday, from: window.start), 7, "Saturday")
        XCTAssertEqual(calendar.component(.day, from: window.start), 11)

        func inside(_ text: String) -> Bool { window.start <= utc(text) && utc(text) < window.end }
        XCTAssertFalse(inside("2027-12-10T23:59:59Z"))
        XCTAssertTrue(inside("2027-12-11T00:00:00Z"))
        XCTAssertTrue(inside("2027-12-12T23:59:59Z"))
        XCTAssertFalse(inside("2027-12-13T00:00:00Z"))
    }

    // MARK: Cabrillo

    /// The four lines are the sponsor's own display of a log it accepted —
    /// 2025, K5TR, `docs/research/arrl10m_rules_2026.txt` block 7 — a state, a
    /// DX serial, a Mexican state, and an Alaska call giving a state. Columns
    /// are whitespace-delimited, so the comparison ignores padding.
    func testCabrilloContestNameAndTheQSOLineTheSponsorAccepts() throws {
        let c = try contest()
        XCTAssertEqual(c.cabrillo.contest, "ARRL-10")
        let published: [(line: String, call: String, exchange: String, time: String)] = [
            ("QSO: 28000 PH 2025-12-13 0001 K5TR 59 TX N7GND 59 OR", "N7GND", "OR", "2025-12-13T00:01:00Z"),
            ("QSO: 28000 PH 2025-12-13 0001 K5TR 59 TX SJ2W 59 72", "SJ2W", "72", "2025-12-13T00:01:30Z"),
            ("QSO: 28000 PH 2025-12-13 0033 K5TR 59 TX XE1ZTW 59 EMX", "XE1ZTW", "EMX", "2025-12-13T00:33:00Z"),
            ("QSO: 28000 PH 2025-12-13 0341 K5TR 59 TX KL7YK 59 TX", "KL7YK", "TX", "2025-12-13T03:41:00Z"),
        ]
        let rows = published.map { row($0.call, $0.exchange, at: utc($0.time), freq: 28_000) }
        let k5tr = log(c, call: "K5TR", rows: rows)
        let side = c.resolvedSideID(k5tr.sideID)
        for (expected, q) in zip(published.map(\.line), rows) {
            XCTAssertEqual(squeezed(CabrilloExporter.qsoLine(q, myCall: "K5TR", contest: c, side: side)), expected)
        }

        let s = ScoreEngine.score(log: k5tr, contest: c)
        let file = CabrilloExporter.export(log: k5tr, contest: c, score: s)
        XCTAssertTrue(file.contains("\nCONTEST: ARRL-10\n"))
        XCTAssertTrue(file.contains("\nCALLSIGN: K5TR\n"))
        XCTAssertTrue(file.contains("\nCATEGORY-MODE: SSB\n"), "a phone-only log is the Phone-Only category")
        XCTAssertTrue(file.contains("\nCLAIMED-SCORE: \(s.total)\n"))
        XCTAssertEqual(file.components(separatedBy: "\n").filter { $0.hasPrefix("QSO: ") }.count, 4)
        // The sponsor's copy of this log says `LOCATION: STX` — the ARRL
        // section, which the exchange does not carry: Contest Setup asks for
        // it beside the state sent, and stores it as the header's section.
        XCTAssertTrue(file.contains("\nLOCATION: DX\n"), "no section given yet")
        var sectioned = k5tr
        sectioned.sentExchange["section"] = ["STX"]
        let withSection = CabrilloExporter.export(log: sectioned, contest: c, score: s)
        XCTAssertTrue(withSection.contains("\nLOCATION: STX\n"))
        XCTAssertFalse(withSection.contains("STX N7GND"), "the section is the header's, never a QSO column")
        XCTAssertEqual(c.cabrillo.location, .section)

        // A CW contact makes it Mixed; a station outside W/VE/XE is DX.
        let mixed = log(c, call: "K5TR", rows: rows + [row("W1AW", "CT", .cw)])
        XCTAssertTrue(CabrilloExporter.export(log: mixed, contest: c, score: s).contains("\nCATEGORY-MODE: MIXED\n"))
        let dx = log(c, call: "DL1ABC", location: "1", rows: [])
        XCTAssertEqual(CabrilloExporter.location(log: dx, contest: c), "DX")
    }

    // MARK: Score

    /// "Final score equals the total QSO points times the total multipliers
    /// contacted." The sponsor's example — KA1RWY, 1305 phone and 930 CW
    /// contacts, 83 phone and 57 CW multipliers, 886,200 — at a scale a test
    /// can hold, its "maritime mobile station in Region 2" included.
    func testFinalScoreIsPointsTimesTheMultipliersOfBothModes() throws {
        XCTAssertEqual(1305 * 2 + 930 * 4, 6330)
        XCTAssertEqual(6330 * (83 + 57), 886_200)

        let phone = [row("W1AW", "CT"), row("K1XX", "MA"), row("K1YY", "MA"), row("VE3AA", "ON"),
                     row("XE1AA", "CMX"), row("DL1AA", "1"), row("PY5EG", "2"), row("G3AA/MM", "2")]
        let cw = [row("W1AW", "CT", .cw), row("VE3AA", "ON", .cw), row("DL1AA", "5", .cw)]
        let s = try score(phone + cw)
        let phoneMults = 2 + 1 + 1 + 2 + 1  // CT MA · ON · CMX · DL PY · Region 2
        let cwMults = 1 + 1 + 1             // CT · ON · DL
        XCTAssertEqual(s.validQSOs, phone.count + cw.count)
        XCTAssertEqual(s.qsoPoints, phone.count * 2 + cw.count * 4)
        XCTAssertEqual(s.multiplierKeys.filter { $0.scope == "phone" }.count, phoneMults)
        XCTAssertEqual(s.multiplierKeys.filter { $0.scope == "cw" }.count, cwMults)
        XCTAssertEqual(s.multiplierCount, phoneMults + cwMults)
        XCTAssertEqual(s.total, (8 * 2 + 3 * 4) * (7 + 3))
        XCTAssertEqual(s.bonusPoints, 0)
        XCTAssertEqual(s.categoryFactor, .one)
    }

    /// A log whose side nobody chose says `outside`, which the contest does
    /// not declare, so it is scored as the last-listed side. Every side sends
    /// the same two fields and counts the same multipliers the same way, so
    /// the score and the file do not depend on which.
    func testEverySideScoresAndExportsAlike() throws {
        let c = try contest()
        let rows = [row("W1AW", "CT"), row("W1AW", "CT", .cw), row("VE6SH", "AB"), row("XE1ZTW", "EMX"),
                    row("PY5EG", "1256", .cw), row("KH6XX", "HI"), row("W1AW", "CT")]
        let reference = ScoreEngine.score(log: log(c, side: "wve", rows: rows), contest: c)
        XCTAssertEqual(reference.total, (4 * 2 + 2 * 4) * 6)
        for side in ["xe", "dx", "outside", "inside"] {
            let entry = log(c, side: side, rows: rows)
            let s = ScoreEngine.score(log: entry, contest: c)
            XCTAssertEqual(s.total, reference.total, side)
            XCTAssertEqual(s.multiplierKeys, reference.multiplierKeys, side)
            XCTAssertEqual(s.dupeRowIDs, reference.dupeRowIDs, side)
            XCTAssertEqual(CabrilloExporter.export(log: entry, contest: c, score: s),
                           CabrilloExporter.export(log: log(c, side: "wve", rows: rows), contest: c, score: reference), side)
        }
    }

    // MARK: Categories

    /// "Single Operator and Single Operator Unlimited stations may enter as
    /// Mixed-Mode, CW-Only, or Phone-Only in any power category." The upload
    /// form's own three: "Mixed   CW Only   Phone Only".
    func testCategories() throws {
        let c = try contest()
        XCTAssertEqual(c.categories.allowedOperators, ["SINGLE-OP", "MULTI-OP", "CHECKLOG"])
        XCTAssertEqual(c.categories.allowedAssisted, ["NON-ASSISTED", "ASSISTED"])
        XCTAssertEqual(c.categories.allowedPowers, ["HIGH", "LOW", "QRP"])
        XCTAssertEqual(c.categories.allowedBands, ["10M"])
        XCTAssertEqual(c.categories.mode, ["MIXED", "CW", "SSB"])
        XCTAssertEqual(c.categories.allowedTransmitters, ["ONE"])
        // The Limited Antennas overlay is a tick on the upload form; the
        // sponsor publishes no Cabrillo word for it, so none is offered.
        XCTAssertEqual(c.categories.allowedOverlays, [])
        XCTAssertNil(c.scoreFactors)
        XCTAssertTrue(c.bonuses.isEmpty)
    }
}
