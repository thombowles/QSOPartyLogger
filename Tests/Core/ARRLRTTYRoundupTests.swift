import XCTest
@testable import QSOPartyLogger

/// ARRL RTTY Roundup — the bundled `Resources/Contests/arrlrtty.json`, built by
/// `docs/research/gen_arrlrtty.py` from the sponsor's rules (Version 3.0b),
/// its RTTY Roundup page and portal, and the ARRL Contest Multipliers List,
/// all read 2026-12-09. See `docs/research/arrlrtty_rules.md`.
///
/// Every test loads the **bundled** file through the catalogue, so a file
/// that stops decoding, or a token list that changes, fails here. Sponsor
/// sentences are quoted where a test pins the rule they state.
final class ARRLRTTYRoundupTests: XCTestCase {
    var seq = 0

    override func setUp() { seq = 0 }

    // MARK: Builders

    func utc(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    /// 1800 UTC Saturday 2 January 2027 — the start of the 2027 running.
    var start: Date { utc("2027-01-02T18:00:00Z") }

    func contest() throws -> ContestDefinition {
        try XCTUnwrap(ContestCatalog.loadBundled(bundle: .main).first { $0.id == "arrlrtty" },
                      "arrlrtty.json is not in the app bundle, or does not decode and validate")
    }

    /// A row in a W/VE entrant's log (Texas sent): `rcvd` is a state or
    /// province from a W/VE station, or a serial number from a DX one. Every
    /// call advances the clock a minute unless `minute` (from the start)
    /// places it.
    func row(_ call: String, state: String? = nil, serial: String? = nil, band: Band = .m20,
             raw: String = "RTTY", minute: Int? = nil, at time: Date? = nil, freq: Int? = nil) -> QSO {
        seq += 1
        var rcvd = ["rst": "599"]
        if let state { rcvd["location"] = state }
        if let serial { rcvd["serial"] = serial }
        return QSO(timestampUTC: time ?? start.addingTimeInterval(Double(minute ?? seq) * 60), call: call, band: band,
                   modeClass: ModeClass.classify(rawMode: raw), rawMode: raw, freqKHz: freq,
                   sent: ["rst": "599", "location": "TX"], rcvd: rcvd)
    }

    /// A row in a DX entrant's log: its own serial number sent.
    func dxRow(_ call: String, sentSerial: Int, state: String? = nil, serial: String? = nil, band: Band = .m20,
               at time: Date? = nil, freq: Int? = nil) -> QSO {
        var q = row(call, state: state, serial: serial, band: band, at: time, freq: freq)
        q.sent = ["rst": "599", "serial": String(sentSerial)]
        return q
    }

    /// A distinct United States call for the n-th contact of a long log.
    func wve(_ n: Int) -> String {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        return "K1\(letters[(n / 26) % 26])\(letters[n % 26])"
    }

    func log(_ contest: ContestDefinition, call: String = "KE5CW", side: String = "wve", location: String? = "TX",
             rows: [QSO], configure: (inout ContestLog) -> Void = { _ in }) -> ContestLog {
        var log = ContestLog(partyID: contest.id)
        log.station.callsign = call
        log.station.categoryOperator = .singleOp
        log.sideID = side
        log.sentExchange = location.map { ["rst": ["599"], "location": [$0]] } ?? ["rst": ["599"]]
        log.qsos = rows
        configure(&log)
        return log
    }

    func score(_ rows: [QSO], side: String = "wve") throws -> ScoreEngine.ScoreBreakdown {
        let c = try contest()
        return ScoreEngine.score(log: log(c, side: side, rows: rows), contest: c)
    }

    /// The values of one class's multipliers.
    func values(_ s: ScoreEngine.ScoreBreakdown, _ classID: String) -> Set<String> {
        Set(s.multiplierKeys.filter { $0.classID == classID }.map(\.value))
    }

    static func fields(_ line: String) -> [String] { line.split(separator: " ").map(String.init) }

    // MARK: The file

    func testTheBundledFileDecodesValidatesAndSaysWhereItCameFrom() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "arrlrtty", withExtension: "json", subdirectory: "Contests"))
        let decoded = try ContestDefinition.decode(try Data(contentsOf: url))
        let c = try contest()
        XCTAssertEqual(decoded, c)
        XCTAssertEqual(c.schemaVersion, 2)
        XCTAssertEqual(c.name, "ARRL RTTY Roundup")
        XCTAssertEqual(c.family, .dx)
        XCTAssertEqual(c.sponsor, "ARRL")

        let notes = try XCTUnwrap(c.notes)
        XCTAssertTrue(notes.hasPrefix("verified: partial"))
        for marker in ["Version 3.0b", "fetched 2026-12-09", "Version: 1.2.0, Revised: May 12, 2023",
                       "OPEN QUESTION", "KNOWN LIMITATION", "2027: 1800Z, Jan 2 - 2359Z, Jan 3"] {
            XCTAssertTrue(notes.contains(marker), "notes should carry '\(marker)'")
        }
        // Article 3: typed caveats, each one's detail copied from the notes.
        XCTAssertEqual(c.caveats.map(\.kind),
                       [.scoreAffecting, .ruleInference, .ruleInference, .ruleInference, .cosmetic, .cosmetic])
        // KNOWN LIMITATION 3 is the score-affecting one, and quotes OPRG.1.
        let missingNumber = try XCTUnwrap(c.caveats.first?.detail)
        XCTAssertTrue(missingNumber.hasPrefix("KNOWN LIMITATION 3:"))
        XCTAssertTrue(missingNumber.contains("must be sent, received, acknowledged, and logged correctly"))
        // KNOWN LIMITATION 2 names the multi-operator power classes.
        XCTAssertTrue(try XCTUnwrap(c.caveats.last?.detail).contains("Low Power (MSLP) and High Power (MSHP)"))
        for caveat in c.caveats {
            XCTAssertFalse(caveat.summary.isEmpty)
            let detail = try XCTUnwrap(caveat.detail)
            XCTAssertTrue(notes.contains(detail), "caveat detail is not the notes' own prose: \(caveat.summary)")
        }
    }

    func testTheCatalogueListsItAsAContestOfItsOwn() throws {
        XCTAssertTrue(ContestCatalog.standalone(bundle: .main).contains { $0.id == "arrlrtty" })
        XCTAssertNil(PartyCatalog.party(id: "arrlrtty"), "no party file claims the id")
    }

    // MARK: Bands and mode

    /// "2.1 Use only the 3.5, 7, 14, 21, and 28 MHz bands." "2.2 Use only the
    /// Radioteletype (RTTY) mode." The portal: "Baudot RTTY only".
    func testFiveBandsAndRTTYOnly() throws {
        let c = try contest()
        XCTAssertEqual(c.bands, [.m80, .m40, .m20, .m15, .m10])
        XCTAssertEqual(c.modeClasses, [.digital])
        XCTAssertEqual(c.allowedRawModes, ["RTTY"])
        XCTAssertTrue(c.excludedRawModes.isEmpty)
        XCTAssertEqual(ContestOffer.modes(c), ["RTTY"], "the mode picker offers RTTY alone")
    }

    /// Any other mode is not a contest contact at all: invalid, never a
    /// zero-point row (Article 18).
    func testAnyOtherModeIsInvalidRatherThanZeroPoint() throws {
        let rtty = row("W1AW", state: "CT"), psk = row("K1XX", state: "MA", raw: "PSK31")
        let ft8 = row("K1YY", state: "MA", raw: "FT8"), cw = row("K1ZZ", state: "MA", raw: "CW")
        let s = try score([rtty, psk, ft8, cw])
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertEqual(s.invalidModeCount, 3)
        XCTAssertEqual(s.invalidRowIDs, [psk.id, ft8.id, cw.id])
        XCTAssertNil(s.pointsByRowID[psk.id])
        XCTAssertEqual(values(s, "state"), ["CT"], "an invalid row earns no multiplier")
    }

    // MARK: Token sets

    /// "US states plus the District of Columbia, and Canadian Provinces and
    /// Territories plus Labrador" — from the ARRL Contest Multipliers List,
    /// less Alaska and Hawaii: "Hawaii (KH6) and Alaska (KL7) count as DXCC
    /// entities."
    func testTokenSetsAreTheMultipliersListLessAlaskaAndHawaii() throws {
        let c = try contest()
        XCTAssertEqual(c.tokenSets.map(\.id), ["states", "provinces"])
        let states = try XCTUnwrap(c.tokenSet(id: "states"))
        let provinces = try XCTUnwrap(c.tokenSet(id: "provinces"))
        XCTAssertEqual(states.tokens.count, 49)
        XCTAssertEqual(provinces.tokens.count, 14)
        XCTAssertEqual(states.token(for: "DC")?.name, "District of Columbia")
        XCTAssertFalse(states.accepts("AK"), "Alaska sends a serial number here")
        XCTAssertFalse(states.accepts("HI"), "Hawaii sends a serial number here")
        XCTAssertFalse(states.accepts("PR"))
        XCTAssertEqual(provinces.token(for: "LB")?.name, "Labrador (VO2)")
        XCTAssertEqual(provinces.token(for: "NF")?.name, "Newfoundland and Labrador (VO1/VO2)")
        XCTAssertEqual(provinces.token(for: "YT")?.name, "Yukon Territories (VY1)")
        XCTAssertEqual(provinces.token(for: "PE")?.name, "Prince Edward Island (VY2)")
        XCTAssertEqual(provinces.token(for: "NU")?.name, "Nunavut (VY0)")
        XCTAssertFalse(provinces.accepts("NL"), "the sponsor's list has NF and LB, and no NL")
        XCTAssertEqual(states.abbrs.union(provinces.abbrs).count, 49 + 14, "no token is in both lists")
    }

    // MARK: Exchange

    /// "4.2.1 W/VE stations send a signal report and their state or province."
    /// "4.2.2 DX stations send a signal report and serial number beginning
    /// with 1."
    func testEachSideSendsItsOwnExchange() throws {
        let c = try contest()
        XCTAssertEqual(c.sides.map(\.id), ["wve", "dx"])
        XCTAssertEqual(c.exchange.map(\.id), ["rst", "location", "serial"])
        XCTAssertEqual(c.exchange.map(\.kind), [.rst, .token, .serial])
        XCTAssertEqual(Set(c.exchange[0].sentBy.keys), ["wve", "dx"])
        XCTAssertEqual(c.exchange[1].sentBy.keys.sorted(), ["wve"])
        XCTAssertEqual(c.exchange[1].sentBy["wve"]?.sets, ["states", "provinces"])
        XCTAssertTrue(c.exchange[1].fixed)
        XCTAssertEqual(c.exchange[2].sentBy.keys.sorted(), ["dx"])
        XCTAssertFalse(c.exchange[2].fixed, "a serial number counts up")
        XCTAssertNil(c.pairing, "All stations may contact any other station.")
        XCTAssertEqual(c.cqLabel, "RU", "the rules' example: CQ RU DE W1PY")
    }

    /// The glossary: W/VE is the United States "with the exception of Alaska
    /// and Hawaii" and Canada "with the exception of the DXCC entities St Paul
    /// Island and Sable Island"; "DX Stations: Any non-W/VE station."
    func testWorkedStationsFallOnTheSideTheirCallsignNames() throws {
        let c = try contest()
        func side(_ call: String) -> String? { ScoreEngine.workedSideID(of: row(call, state: "CT"), contest: c) }
        XCTAssertEqual(side("W1AW"), "wve")
        XCTAssertEqual(side("VE6SH"), "wve")
        XCTAssertEqual(side("VO2AA"), "wve")
        XCTAssertEqual(side("KL7AC"), "dx", "the sponsor's published 2026 log: KL7AC sends a serial, LOCATION: DX")
        XCTAssertEqual(side("KH6ZM"), "dx", "and so does KH6ZM")
        XCTAssertEqual(side("KP4NZ"), "dx")
        XCTAssertEqual(side("CY9C"), "dx", "St. Paul Island")
        XCTAssertEqual(side("DL1QW"), "dx")
    }

    func testTheEntrantsSideComesFromTheCallsign() throws {
        let c = try contest()
        func side(_ call: String) -> String? { ContestEntryForm.defaultSide(contest: c, callsign: call) }
        XCTAssertEqual(side("KE5CW"), "wve")
        XCTAssertEqual(side("VE3ABC"), "wve")
        XCTAssertEqual(side("KL7AA"), "dx")
        XCTAssertEqual(side("KH6AA"), "dx")
        XCTAssertEqual(side("DL1AA"), "dx")
    }

    /// Contest Setup takes, for the entrant's own exchange, only what the
    /// entrant's side sends: a W/VE station's state, never Alaska or a number.
    func testSetupTakesAStateOrProvinceFromAWVEEntrant() throws {
        let c = try contest()
        let location = try XCTUnwrap(c.exchange.first { $0.id == "location" })
        func sent(_ raw: String) -> String? {
            try? ContestEntryForm.validateSent(raw, element: location, contest: c, side: "wve").get()
        }
        XCTAssertEqual(sent("TX"), "TX")
        XCTAssertEqual(sent("lb"), "LB")
        XCTAssertNil(sent("AK"))
        XCTAssertNil(sent("NL"))
        XCTAssertNil(sent("123"))
    }

    /// What each side keys. The rules' examples: "CQer: K9CT 599 CT" from a
    /// W/VE station, "CQer: WK6I 599 428" from a DX one.
    func testWhatEachSideSends() throws {
        let c = try contest()
        XCTAssertEqual(MessageSets.defaults(for: c, sideID: "wve").run[0], "CQ RU {MYCALL}")
        XCTAssertEqual(MessageSets.defaults(for: c, sideID: "wve").run[1], "{CALL} {RST} {EXCH}")
        XCTAssertEqual(MessageSets.defaults(for: c, sideID: "dx").run[1], "{CALL} {RST} {SERIAL}")

        let wve = ContestEntryForm(contest: c, sideID: "wve")
        let wveLog = log(c, rows: [])
        XCTAssertEqual(wve.sentTemplate, "{RST} {EXCH}")
        XCTAssertFalse(wve.sendsSerial)
        XCTAssertEqual(wve.exchangeMacro(log: wveLog), "TX")
        XCTAssertEqual(wve.missingSent(log: wveLog), [])
        XCTAssertEqual(wve.sent(log: wveLog, rst: "599", serial: nil), ["rst": "599", "location": "TX"])

        let dx = ContestEntryForm(contest: c, sideID: "dx")
        let dxLog = log(c, call: "DL1QW", side: "dx", location: nil, rows: [])
        XCTAssertEqual(dx.sentTemplate, "{RST} {SERIAL}")
        XCTAssertTrue(dx.sendsSerial)
        XCTAssertEqual(dx.missingSent(log: dxLog), [])
        XCTAssertEqual(dx.sent(log: dxLog, rst: "599", serial: 1), ["rst": "599", "serial": "1"])
    }

    /// "serial number beginning with 1": a DX entrant's next number is the
    /// log's own count.
    func testADXEntrantsSerialStartsAtOneAndCountsUp() throws {
        let c = try contest()
        var dxLog = log(c, call: "DL1QW", side: "dx", location: nil, rows: [])
        XCTAssertEqual(dxLog.nextSerial, 1)
        dxLog.qsos = [dxRow("NR4M", sentSerial: 1, state: "VA"), dxRow("KM4OQO", sentSerial: 2, state: "VA")]
        XCTAssertEqual(dxLog.nextSerial, 3)
    }

    // MARK: The entry row

    /// A W/VE entrant copies a state or province from a W/VE station and a
    /// serial number from a DX one; the call decides which is asked for.
    func testTheEntryRowOfAWVEEntrant() throws {
        let c = try contest()
        let form = ContestEntryForm(contest: c, sideID: "wve")
        XCTAssertEqual(form.all.map(\.id), ["rst", "location", "serial"])
        XCTAssertEqual(form.serial?.id, "serial")
        XCTAssertEqual(form.fields.map(\.id), ["location"])

        let state = form.read(call: "K9CT", values: ["location": "ct"])
        XCTAssertEqual(state.status, .valid)
        XCTAssertEqual(state.rcvd["location"], "CT")
        XCTAssertEqual(state.workedSide, "wve")

        let serial = form.read(call: "JH3HHT", values: ["serial": "428"])
        XCTAssertEqual(serial.status, .valid)
        XCTAssertEqual(serial.rcvd["serial"], "428")
        XCTAssertEqual(serial.workedSide, "dx")

        let alaska = form.read(call: "KL7AC", values: ["serial": "2"])
        XCTAssertEqual(alaska.status, .valid)
        XCTAssertEqual(alaska.workedSide, "dx")

        let empty = form.read(call: "K9CT", values: [:])
        XCTAssertEqual(empty.missing, ["location"])
        // A received number is never required, in any contest
        // (`ContestDefinition.missingRequiredReceived`): the row logs a DX
        // call with the number left empty.
        let emptyDX = form.read(call: "JH3HHT", values: [:])
        XCTAssertEqual(emptyDX.missing, [])

        let wrong = form.read(call: "K9CT", values: ["location": "AK"])
        guard case .invalid = wrong.status else { return XCTFail("AK should be refused, got \(wrong.status)") }
    }

    // MARK: What a station sends, offered

    /// No call history file is mapped (arrlrtty_rules.md, section 15): one is
    /// on the community's listing, unread and unbanked.
    func testNoCallHistoryFileIsMapped() throws {
        XCTAssertNil(try contest().sources.callHistory)
        let location = try XCTUnwrap(try contest().exchange.first { $0.id == "location" })
        XCTAssertEqual(location.prefill, [.callHistory, .stationMemory])
        XCTAssertEqual(try contest().exchange.first { $0.id == "serial" }?.prefill, [])
    }

    /// A W/VE station's state is offered when it is called on another band;
    /// a DX station's serial number never is.
    func testAStateIsOfferedAndASerialNumberNeverIs() throws {
        let c = try contest()
        let form = ContestEntryForm(contest: c, sideID: "wve")
        let worked = [row("K9CT", state: "IL"), row("JH3HHT", serial: "428")]
        func offers(_ call: String) -> [String: ContestPrefill.Offer] {
            ContestPrefill.offers(call: call, form: form, log: worked, index: .empty, callHistory: nil)
        }
        XCTAssertEqual(offers("K9CT"), ["location": .init(value: "IL", source: .thisLog)])
        XCTAssertEqual(offers("JH3HHT"), [:], "JH3HHT's next number is not 428")
    }

    // MARK: Points

    /// "5.1 QSO points: Each contact counts for one (1) point."
    func testOnePointAContact() throws {
        let s = try score([row("W1AW", state: "CT"), row("DL1QW", serial: "1"), row("KL7AC", serial: "2", band: .m10)])
        XCTAssertEqual(s.validQSOs, 3)
        XCTAssertEqual(s.qsoPoints, 3)
        XCTAssertTrue(s.pointsByRowID.values.allSatisfy { $0 == 1 })
    }

    // MARK: Multipliers

    /// "5.2.1 Multipliers count only once, not once per band."
    ///
    /// The second and third assertions are the ones a wrong scope fails: per
    /// band, Connecticut and Germany on 40 m would each count again.
    func testMultipliersCountOnceNotOncePerBand() throws {
        let c = try contest()
        for cls in c.multipliers {
            XCTAssertEqual(cls.counting, ["wve": .once, "dx": .once], cls.id)
        }
        let s = try score([row("W1AW", state: "CT", band: .m20), row("W1AW", state: "CT", band: .m40),
                           row("DL1QW", serial: "1", band: .m20), row("DL1QW", serial: "9", band: .m40)])
        XCTAssertEqual(s.validQSOs, 4, "a station counts once per band")
        XCTAssertEqual(s.multiplierCount, 2)
        XCTAssertEqual(s.total, 4 * 2)
    }

    /// "5.2.2 All Stations count DXCC entities (Except USA and Canada), US
    /// states plus the District of Columbia, and Canadian Provinces and
    /// Territories plus Labrador. … Hawaii (KH6) and Alaska (KL7) count as
    /// DXCC entities."
    func testEachKindOfMultiplier() throws {
        let s = try score([
            row("W1AW", state: "CT"), row("W3XYZ", state: "DC"),
            row("VE6SH", state: "AB"), row("VO2AA", state: "LB"), row("VO1GO", state: "NF"),
            row("DL1QW", serial: "17"), row("KL7AC", serial: "2"), row("KH6ZM", serial: "5"), row("KP4NZ", serial: "8"),
        ])
        XCTAssertEqual(s.validQSOs, 9)
        XCTAssertEqual(values(s, "state"), ["CT", "DC"])
        XCTAssertEqual(values(s, "province"), ["AB", "LB", "NF"])
        XCTAssertEqual(values(s, "country").count, 4, "Germany, Alaska, Hawaii, Puerto Rico")
        XCTAssertEqual(s.multiplierCount, 2 + 3 + 4)
        XCTAssertEqual(s.total, 9 * 9)
    }

    /// "DXCC entities (Except USA and Canada)": a W/VE station gives its
    /// state or province and nothing else.
    func testUSAndCanadianCallsNeverEarnAnEntity() throws {
        let s = try score([row("W1AW", state: "CT"), row("VE3XX", state: "ON")])
        XCTAssertTrue(values(s, "country").isEmpty)
        XCTAssertEqual(s.multiplierCount, 2)
    }

    /// "All Stations count …" — the same three classes, the same way, for a
    /// DX entrant, who may work anyone: "All stations may contact any other
    /// station." The sponsor's published logs of DL1QW and KH6ZM work both.
    func testADXEntrantWorksAnyoneAndCountsTheSameMultipliers() throws {
        let rows = [dxRow("NR4M", sentSerial: 1, state: "VA"), dxRow("P49X", sentSerial: 2, serial: "650"),
                    dxRow("HA8WY", sentSerial: 3, serial: "116", band: .m40), dxRow("VE7FI", sentSerial: 4, state: "BC"),
                    dxRow("DL1AA", sentSerial: 5, serial: "33", band: .m40)]
        let s = try score(rows, side: "dx")
        XCTAssertEqual(s.validQSOs, 5)
        XCTAssertEqual(s.outOfScopeCount, 0)
        XCTAssertEqual(values(s, "state"), ["VA"])
        XCTAssertEqual(values(s, "province"), ["BC"])
        XCTAssertEqual(values(s, "country").count, 3, "Aruba, Hungary and the entrant's own Germany")
        XCTAssertEqual(s.total, 5 * 5)
    }

    /// "OPRG.5.1. … contacts with aeronautical mobile and maritime mobile
    /// stations outside the US and Canada count for contact credit only."
    func testAMobileOutsideWVEIsContactCreditOnly() throws {
        let s = try score([row("DL1ABC/MM", serial: "1"), row("G4ABC/AM", serial: "2")])
        XCTAssertEqual(s.validQSOs, 2)
        XCTAssertEqual(s.qsoPoints, 2)
        XCTAssertEqual(s.multiplierCount, 0)
    }

    /// OPEN QUESTION 2, pinned: a /MM with a US callsign is read as W/VE, and
    /// what it sent counts.
    func testOpenQuestionAWVEPrefixedMobileIsAWVEStation() throws {
        let s = try score([row("W1ABC/MM", state: "CT")])
        XCTAssertEqual(values(s, "state"), ["CT"])
    }

    /// KNOWN LIMITATION 3, pinned. "OPRG.1. Call signs and exchange
    /// information must be sent, received, acknowledged, and logged correctly
    /// for a complete contact." A W/VE row with no state or province earns
    /// nothing, as the sponsor would have it; a DX row with no number still
    /// scores its point and its entity, because the engine never requires a
    /// received number in any contest
    /// (`ContestDefinition.missingRequiredReceived`). When that changes, this
    /// test fails and the caveat goes.
    func testADXRowWithoutItsNumberStillScoresKnownLimitation3() throws {
        let noState = row("W1AW"), noNumber = row("DL1QW")
        let s = try score([noState, noNumber])
        XCTAssertNil(s.pointsByRowID[noState.id], "no state or province: no contact")
        XCTAssertEqual(s.pointsByRowID[noNumber.id], 1, "the sponsor would remove this contact")
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertEqual(s.outOfScopeCount, 1)
        XCTAssertEqual(values(s, "country").count, 1)
    }

    // MARK: Dupes

    /// "2.3 Contact each station only once per band."
    func testAStationCountsOncePerBand() throws {
        let first = row("W1AW", state: "CT"), again = row("W1AW", state: "CT"), moved = row("W1AW", state: "MA")
        let on40 = row("W1AW", state: "CT", band: .m40)
        let s = try score([first, again, moved, on40])
        XCTAssertEqual(s.validQSOs, 2)
        XCTAssertEqual(s.dupeRowIDs, [again.id, moved.id], "a different exchange does not make a new contact")
        let c = try contest()
        XCTAssertEqual(c.dupe.scope, .band)
        XCTAssertFalse(c.dupe.locationSensitive)
    }

    // MARK: Operating time

    /// "Single-Op stations may operate for 24 hours out of the 30-hour contest
    /// period. Multioperator stations may operate the entire 30 hours." and
    /// "1.2 Off time must be taken in one or two breaks that are at least 30
    /// minutes long."
    func testTheRuleIsTwentyFourHoursTwoBreaksForSingleOperators() throws {
        let c = try contest()
        XCTAssertEqual(c.operatingTime, OperatingTimeRule(maxMinutes: 24 * 60, minOffMinutes: 30,
                                                          appliesTo: ["operator": "SINGLE-OP"], maxOffPeriods: 2))
    }

    /// The page's example: "start an hour late at 1900, take 2 two-hour
    /// breaks, end at 2300 one hour early" — 24 hours exactly, every contact
    /// counts.
    func testTheSponsorsTwoBreakExampleIsTwentyFourHours() throws {
        let c = try contest()
        let first = utc("2027-01-02T19:00:00Z"), last = utc("2027-01-03T23:00:00Z")
        let breaks = [(utc("2027-01-03T01:00:00Z"), utc("2027-01-03T03:00:00Z")),
                      (utc("2027-01-03T09:00:00Z"), utc("2027-01-03T11:00:00Z"))]
        var rows: [QSO] = []
        var t = first, n = 0
        while t <= last {
            if !breaks.contains(where: { t > $0.0 && t < $0.1 }) {
                n += 1
                rows.append(row(wve(n), state: "CT", band: n % 2 == 0 ? .m20 : .m40, at: t))
            }
            t = t.addingTimeInterval(600)
        }
        let s = ScoreEngine.score(log: log(c, rows: rows), contest: c)
        XCTAssertEqual(s.operatedMinutes, 24 * 60)
        XCTAssertTrue(s.outOfTimeRowIDs.isEmpty)
        XCTAssertEqual(s.offMinutes, 2 * 119)
    }

    /// "If you take several 30-minute off-times, even if they total 6 hours
    /// or more, only the first two will be counted" — every other break is
    /// time on the air, so the 24 hours run out sooner, and contacts after
    /// them "will not count toward the final score" but stay in the log.
    func testOnlyTwoBreaksAreCreditedAndContactsAfterTwentyFourHoursEarnNothing() throws {
        let c = try contest()
        // A contact every 10 minutes from 1800, with a 40-minute gap (39
        // empty minutes) after every third hour: eight breaks.
        var rows: [QSO] = []
        var t = start, n = 0
        while t < utc("2027-01-04T00:00:00Z") {
            n += 1
            rows.append(row(wve(n), state: "CT", band: n % 2 == 0 ? .m20 : .m40, at: t))
            t = t.addingTimeInterval(n % 18 == 0 ? 2400 : 600)
        }
        let s = ScoreEngine.score(log: log(c, rows: rows), contest: c)
        XCTAssertEqual(s.offMinutes, 2 * 39, "two breaks, of the eight")
        XCTAssertEqual(s.operatedMinutes, 24 * 60)
        XCTAssertFalse(s.outOfTimeRowIDs.isEmpty)
        XCTAssertEqual(s.validQSOs + s.outOfTimeRowIDs.count, rows.count, "past the limit: logged, earning nothing")
        let file = CabrilloExporter.export(log: log(c, rows: rows), contest: c, score: s)
        XCTAssertEqual(file.components(separatedBy: "\n").filter { $0.hasPrefix("QSO: ") }.count, rows.count,
                       "no penalty for including those contacts in a submitted log")
        XCTAssertEqual(file.components(separatedBy: "\n").filter { $0.hasPrefix("OFFTIME: ") }.count, 2)

        // A multi-operator station "may operate the entire 30 hours".
        let multi = ScoreEngine.score(log: log(c, rows: rows) { $0.station.categoryOperator = .multiOp }, contest: c)
        XCTAssertTrue(multi.outOfTimeRowIDs.isEmpty)
        XCTAssertEqual(multi.validQSOs, rows.count)
    }

    // MARK: Schedule

    /// "First full weekend of January (but never on January 1)"; "Begins 1800
    /// UTC Saturday and runs through 2359 UTC Sunday." The portal: "2027:
    /// 1800Z, Jan 2 - 2359Z, Jan 3".
    func testScheduleIsTheFirstFullWeekendOfJanuary2027() throws {
        let windows = try XCTUnwrap(try contest().schedule)
        XCTAssertEqual(windows.count, 1)
        let window = windows[0]
        XCTAssertEqual(window.start, utc("2027-01-02T18:00:00Z"))
        XCTAssertEqual(window.end, utc("2027-01-04T00:00:00Z"), "2359 UTC Sunday is the whole of that minute")
        XCTAssertEqual(window.end.timeIntervalSince(window.start), 30 * 3600)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        XCTAssertEqual(calendar.component(.weekday, from: window.start), 7, "Saturday")

        func inside(_ text: String) -> Bool { window.start <= utc(text) && utc(text) < window.end }
        XCTAssertFalse(inside("2027-01-02T17:59:59Z"))
        XCTAssertTrue(inside("2027-01-02T18:00:00Z"))
        XCTAssertTrue(inside("2027-01-03T23:59:59Z"))
        XCTAssertFalse(inside("2027-01-04T00:00:00Z"))
    }

    // MARK: Cabrillo

    /// The lines are the sponsor's own display of logs it accepted — 2026,
    /// `docs/research/arrlrtty_rules_2027.txt` block 7: each kind of station
    /// working each. Columns are whitespace-delimited, so fields are
    /// compared; the app writes the transmitter column (0) on every line,
    /// which DL1QW's log has and the others leave out.
    func testCabrilloContestNameAndTheQSOLinesTheSponsorAccepted() throws {
        let c = try contest()
        XCTAssertEqual(c.cabrillo.contest, "ARRL-RTTY")
        XCTAssertEqual(c.cabrillo.categoryMode, "RTTY")
        XCTAssertTrue(c.cabrillo.transmitterColumn)
        struct Published { let line: String; let me: String; let side: String; let q: QSO }
        /// K0AD sent Minnesota, not the builders' Texas.
        func fromMN(_ q: QSO) -> QSO { var q = q; q.sent["location"] = "MN"; return q }
        let published = [
            Published(line: "QSO: 14110 RY 2026-01-03 1812 K0AD 599 MN W5AP 599 CO", me: "K0AD", side: "wve",
                      q: fromMN(row("W5AP", state: "CO", at: utc("2026-01-03T18:12:00Z"), freq: 14_110))),
            Published(line: "QSO: 14110 RY 2026-01-03 1911 K0AD 599 MN EA8BW 599 0266", me: "K0AD", side: "wve",
                      q: fromMN(row("EA8BW", serial: "0266", at: utc("2026-01-03T19:11:00Z"), freq: 14_110))),
            Published(line: "QSO: 14095 RY 2026-01-03 2110 DL1QW 599 1 NR4M 599 VA 0", me: "DL1QW", side: "dx",
                      q: dxRow("NR4M", sentSerial: 1, state: "VA", at: utc("2026-01-03T21:10:00Z"), freq: 14_095)),
            Published(line: "QSO: 7039 RY 2026-01-03 2118 DL1QW 599 5 HA8WY 599 116 0", me: "DL1QW", side: "dx",
                      q: dxRow("HA8WY", sentSerial: 5, serial: "116", band: .m40, at: utc("2026-01-03T21:18:00Z"),
                               freq: 7_039)),
            Published(line: "QSO: 28112 RY 2026-01-03 1931 KL7AC 599 2 N6QEK/KL7 599 0002", me: "KL7AC", side: "dx",
                      q: dxRow("N6QEK/KL7", sentSerial: 2, serial: "0002", band: .m10, at: utc("2026-01-03T19:31:00Z"),
                               freq: 28_112)),
            Published(line: "QSO: 14083 RY 2026-01-03 1821 KH6ZM 599 1 VE7FI 599 BC", me: "KH6ZM", side: "dx",
                      q: dxRow("VE7FI", sentSerial: 1, state: "BC", at: utc("2026-01-03T18:21:00Z"), freq: 14_083)),
        ]
        for p in published {
            var fields = Self.fields(CabrilloExporter.qsoLine(p.q, myCall: p.me, contest: c, side: p.side))
            XCTAssertEqual(fields.removeLast(), "0", "the transmitter column")
            var expected = Self.fields(p.line)
            if expected.count == fields.count + 1 { expected.removeLast() }
            XCTAssertEqual(fields, expected, p.line)
        }
    }

    /// The header: CONTEST, a pinned CATEGORY-MODE, and LOCATION — the
    /// ARRL/RAC section Contest Setup is given, DX otherwise (KNOWN LIMITATION 1).
    func testCabrilloHeader() throws {
        let c = try contest()
        let k0ad = log(c, call: "K0AD", location: "MN", rows: [row("W5AP", state: "CO")])
        let s = ScoreEngine.score(log: k0ad, contest: c)
        let file = CabrilloExporter.export(log: k0ad, contest: c, score: s)
        XCTAssertTrue(file.contains("\nCONTEST: ARRL-RTTY\n"))
        XCTAssertTrue(file.contains("\nCATEGORY-MODE: RTTY\n"))
        XCTAssertTrue(file.contains("\nCLAIMED-SCORE: \(s.total)\n"))
        XCTAssertTrue(file.contains("\nLOCATION: DX\n"), "no section given yet")
        var sectioned = k0ad
        sectioned.sentExchange["section"] = ["MN"]
        XCTAssertTrue(CabrilloExporter.export(log: sectioned, contest: c, score: s).contains("\nLOCATION: MN\n"))
        let dx = log(c, call: "DL1QW", side: "dx", location: nil, rows: [])
        XCTAssertEqual(CabrilloExporter.location(log: dx, contest: c), "DX")
        XCTAssertEqual(CabrilloExporter.cabrilloMode("RTTY"), "RY", "2.4 … contacts must be coded as RY (RTTY).")
    }

    // MARK: Score

    /// "5.3 Final score equals the total QSO points times the total
    /// multipliers contacted." No bonus, no factor.
    func testFinalScoreIsPointsTimesMultipliers() throws {
        let rows = [row("W1AW", state: "CT"), row("K1XX", state: "MA"), row("K1YY", state: "MA"),
                    row("VE3AA", state: "ON"), row("DL1AA", serial: "1"), row("JA1AAA", serial: "2"),
                    row("W1AW", state: "CT", band: .m40), row("DL1AA", serial: "7", band: .m40)]
        let s = try score(rows)
        XCTAssertEqual(s.validQSOs, 8)
        XCTAssertEqual(s.multiplierCount, 2 + 1 + 2)    // CT MA · ON · DL JA
        XCTAssertEqual(s.total, 8 * 5)
        XCTAssertEqual(s.bonusPoints, 0)
        XCTAssertEqual(s.categoryFactor, .one)
    }

    // MARK: Categories

    func testCategories() throws {
        let c = try contest()
        XCTAssertEqual(c.categories.allowedOperators, ["SINGLE-OP", "MULTI-OP", "CHECKLOG"])
        XCTAssertEqual(c.categories.allowedAssisted, ["NON-ASSISTED", "ASSISTED"])
        XCTAssertEqual(c.categories.allowedPowers, ["HIGH", "LOW", "QRP"])
        XCTAssertEqual(c.categories.allowedBands, ["ALL"])
        XCTAssertEqual(c.categories.mode, ["RTTY"])
        XCTAssertEqual(c.categories.allowedTransmitters, ["ONE", "TWO", "UNLIMITED"],
                       "What transmitter category are you entering? One Two Unlimited")
        // OPEN QUESTION 1: the Limited Antennas overlay has no Cabrillo word.
        XCTAssertEqual(c.categories.allowedOverlays, [])
        XCTAssertNil(c.scoreFactors)
        XCTAssertTrue(c.bonuses.isEmpty)
    }
}
