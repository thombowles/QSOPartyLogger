import XCTest
@testable import QSOPartyLogger

/// What a contest that is its own exchange spec offers for a station: this
/// log, then earlier logs, then the contest's call history file — per field,
/// only where the element says so, only as a value its validator takes.
/// Every contest here is built in the test, so no sponsor's file is pinned.
final class ContestPrefillTests: XCTestCase {

    // MARK: Builders

    let oneSide = [Side(id: "all", label: "Everyone", predicate: .always, workedPredicate: .always)]
    let twoSides = [
        Side(id: "na", label: "North America", predicate: .init(kind: .continentIn, continents: ["NA"]),
             workedPredicate: .init(kind: .continentIn, continents: ["NA"])),
        Side(id: "dx", label: "DX", predicate: .always, workedPredicate: .always),
    ]
    let both: [ExchangeElement.PrefillSource] = [.callHistory, .stationMemory]

    func contest(id: String = "ss", sides: [Side], exchange: [ExchangeElement],
                 pairing: [String: [String]]? = nil,
                 source: CallHistorySource? = nil) throws -> ContestDefinition {
        let c = ContestDefinition(
            id: id, name: "T", family: .dx, bands: [.m20, .m40], modeClasses: [.cw, .phone],
            sides: sides, exchange: exchange, multipliers: [], points: [PointRule(points: 1)],
            dupe: DupeRule(scope: .band), pairing: pairing,
            cabrillo: CabrilloSpec(contest: "T", location: .state),
            sources: ContestSources(callHistory: source))
        try c.validate()
        return c
    }

    /// Number, precedence, call, check, section. The check and the section
    /// may be offered; the precedence — this year's power, not the station's
    /// — may not.
    func sweepstakes(source: CallHistorySource? = nil) throws -> ContestEntryForm {
        ContestEntryForm(contest: try contest(sides: oneSide, exchange: [
            ExchangeElement(id: "serial", kind: .serial, sentBy: ["all": .init()]),
            ExchangeElement(id: "prec", kind: .precedence, sentBy: ["all": .init()], fixed: true,
                            letters: ["Q", "A", "B", "U", "M", "S"]),
            ExchangeElement(id: "call", kind: .callEcho, sentBy: ["all": .init()]),
            ExchangeElement(id: "check", kind: .check, sentBy: ["all": .init()], fixed: true, prefill: both),
            ExchangeElement(id: "section", kind: .token, label: "Section",
                            sentBy: ["all": .init(sets: ["usStates"])], fixed: true, prefill: both),
        ], source: source), sideID: "all")
    }

    /// W/VE send a state or province, DX sends its power; each works the other.
    func dx(side: String, source: CallHistorySource? = nil) throws -> ContestEntryForm {
        ContestEntryForm(contest: try contest(id: "dx", sides: twoSides, exchange: [
            ExchangeElement(id: "rst", kind: .rst, sentBy: ["na": .init(), "dx": .init()]),
            ExchangeElement(id: "qth", kind: .token, label: "State/Prov",
                            sentBy: ["na": .init(sets: ["usStates", "provinces"])], fixed: true, prefill: both),
            ExchangeElement(id: "power", kind: .power, sentBy: ["dx": .init()], fixed: true, prefill: both),
        ], pairing: ["na": ["dx"], "dx": ["na"]], source: source), sideID: side)
    }

    /// Everyone works everyone; North America sends a state, the rest a number.
    func mixed(source: CallHistorySource? = nil) throws -> ContestEntryForm {
        ContestEntryForm(contest: try contest(id: "mixed", sides: twoSides, exchange: [
            ExchangeElement(id: "rst", kind: .rst, sentBy: ["na": .init(), "dx": .init()]),
            ExchangeElement(id: "serial", kind: .serial, sentBy: ["dx": .init()]),
            ExchangeElement(id: "qth", kind: .token, label: "State/Prov",
                            sentBy: ["na": .init(sets: ["usStates", "provinces"])], fixed: true, prefill: both),
        ], source: source), sideID: "na")
    }

    /// The 10-Meter shape: one field after the report — a state or province
    /// from North America, a QSO number from everyone else.
    func oneField(source: CallHistorySource? = nil) throws -> ContestEntryForm {
        ContestEntryForm(contest: try contest(id: "ten", sides: twoSides, exchange: [
            ExchangeElement(id: "rst", kind: .rst, sentBy: ["na": .init(), "dx": .init()]),
            ExchangeElement(id: "location", kind: .token, label: "State, province or serial",
                            sentBy: ["na": .init(sets: ["usStates", "provinces"]),
                                     "dx": .init(sets: [ExchangeValidator.memberNumberSet])],
                            fixed: true, prefill: both),
        ], source: source), sideID: "na")
    }

    func qso(_ call: String, rcvd: [String: String], band: Band = .m20, t: TimeInterval = 0) -> QSO {
        QSO(timestampUTC: Date(timeIntervalSince1970: 1_800_000_000 + t), call: call, band: band,
            modeClass: .cw, rawMode: "CW", sent: [:], rcvd: rcvd)
    }

    func archived(_ call: String, contest: String, year: Int = 2025, loc: String = "",
                  rcvd: [String: String] = [:], county: Bool = false, t: TimeInterval = 0) -> StationMemory.ArchiveEntry {
        StationMemory.ArchiveEntry(
            call: call, theirLoc: loc, partyID: contest, year: year,
            timestampUTC: Date(timeIntervalSince1970: 1_780_000_000 + t),
            isCountyOfItsParty: county, rcvd: rcvd)
    }

    func index(_ entries: StationMemory.ArchiveEntry...) -> StationMemory.Index {
        StationMemory.Index(byCall: Dictionary(grouping: entries, by: \.call)
            .mapValues { $0.sorted { $0.timestampUTC > $1.timestampUTC } })
    }

    let ssSource = CallHistorySource(filePrefix: "SSCW", token: "SSCW",
                                     fields: ["section": ["Sect"], "check": ["CK"], "prec": ["Exch1"]])
    let ssFile = CallHistoryFile.parse("""
    !!Order!!,Call,Sect,State,CK,Exch1,
    # SSCW
    K5NA,TX,TX,72,B
    W1AW,CT,CT,3,
    N0BAD,ZZ,MN,-1,
    """)

    func offers(_ call: String, _ form: ContestEntryForm, log: [QSO] = [],
                index: StationMemory.Index = .empty,
                file: CallHistoryFile.Parsed? = nil) -> [String: ContestPrefill.Offer] {
        ContestPrefill.offers(call: call, form: form, log: log, index: index, callHistory: file)
    }

    // MARK: Nothing to offer

    func testAnEmptyCallAndAnUnknownStationOfferNothing() throws {
        let form = try sweepstakes(source: ssSource)
        XCTAssertEqual(offers("", form, file: ssFile), [:])
        XCTAssertEqual(offers("   ", form, file: ssFile), [:])
        XCTAssertEqual(offers("N1NEW", form, file: ssFile), [:])
    }

    // MARK: This log

    func testAStationWorkedInThisLogOffersWhatItSentThen() throws {
        let form = try sweepstakes()
        let log = [qso("K5NA", rcvd: ["serial": "12", "prec": "B", "check": "72", "section": "TX"], band: .m40)]
        XCTAssertEqual(offers(" k5na ", form, log: log), [
            "check": .init(value: "72", source: .thisLog),
            "section": .init(value: "TX", source: .thisLog),
        ], "the number is never remembered, and the precedence says it may not be")
    }

    func testTheMostRecentContactThatCarriesAFieldWins() throws {
        let form = try sweepstakes()
        let log = [
            qso("K5NA", rcvd: ["check": "72", "section": "TX"], t: 0),
            qso("K5NA", rcvd: ["section": "OK"], t: 600),
        ]
        let got = offers("K5NA", form, log: log)
        XCTAssertEqual(got["section"]?.value, "OK")
        XCTAssertEqual(got["check"]?.value, "72", "a later contact without a check does not hide an earlier one")
    }

    // MARK: Earlier logs

    func testTheSameContestsArchiveCarriesEveryRememberedElement() throws {
        let form = try sweepstakes()
        let idx = index(archived("K5NA", contest: "ss", year: 2025,
                                 rcvd: ["serial": "40", "prec": "A", "check": "72", "section": "TX"]))
        XCTAssertEqual(offers("K5NA", form, index: idx), [
            "check": .init(value: "72", source: .archive(partyID: "ss", year: 2025)),
            "section": .init(value: "TX", source: .archive(partyID: "ss", year: 2025)),
        ])
    }

    func testAnotherContestCarriesOnlyAPlaceAndNeverACounty() throws {
        let form = try sweepstakes()
        // A QSO party's location, a county of its own party, and another
        // contest's check under the same element id.
        let state = index(archived("K5NA", contest: "ksqp", loc: "TX", rcvd: ["location": "TX", "check": "55"]))
        XCTAssertEqual(offers("K5NA", form, index: state), [
            "section": .init(value: "TX", source: .archive(partyID: "ksqp", year: 2025)),
        ], "a check is only a check under the contest that asked for it")

        // Colorado is CO; a county that happens to spell a state is still a county.
        let county = index(archived("K0XX", contest: "txqp", loc: "CO", county: true))
        XCTAssertEqual(offers("K0XX", form, index: county), [:])
    }

    func testAnotherContestsSectionCarriesToo() throws {
        let form = try sweepstakes()
        let idx = index(archived("W1AW", contest: "fd", rcvd: ["class": "3A", "section": "CT"]))
        XCTAssertEqual(offers("W1AW", form, index: idx)["section"],
                       .init(value: "CT", source: .archive(partyID: "fd", year: 2025)))
    }

    func testTheSameContestRanksAboveANewerLogOfAnotherAndThisLogAboveBoth() throws {
        let form = try sweepstakes()
        let idx = index(
            archived("K5NA", contest: "ksqp", year: 2026, loc: "OK", t: 9_000),
            archived("K5NA", contest: "ss", year: 2025, rcvd: ["section": "TX"]))
        XCTAssertEqual(offers("K5NA", form, index: idx)["section"],
                       .init(value: "TX", source: .archive(partyID: "ss", year: 2025)))
        XCTAssertEqual(offers("K5NA", form, log: [qso("K5NA", rcvd: ["section": "NM"])], index: idx)["section"],
                       .init(value: "NM", source: .thisLog))
    }

    // MARK: The call history file

    func testTheFileIsReadThroughTheSourcesColumnMap() throws {
        let form = try sweepstakes(source: ssSource)
        XCTAssertEqual(offers("K5NA", form, file: ssFile), [
            "check": .init(value: "72", source: .callHistory),
            "section": .init(value: "TX", source: .callHistory),
        ], "the precedence has a column but does not say it may be offered")
    }

    func testOnlyWhatTheValidatorTakesIsOffered() throws {
        let form = try sweepstakes(source: ssSource)
        XCTAssertEqual(offers("W1AW", form, file: ssFile), ["section": .init(value: "CT", source: .callHistory)],
                       "a one-digit check is not a check")
        XCTAssertEqual(offers("N0BAD", form, file: ssFile), [:])
    }

    func testALaterColumnIsTriedWhenTheFirstIsRefused() throws {
        let source = CallHistorySource(filePrefix: "SSCW", token: "SSCW", fields: ["section": ["Sect", "State"]])
        XCTAssertEqual(offers("N0BAD", try sweepstakes(source: source), file: ssFile)["section"],
                       .init(value: "MN", source: .callHistory))
    }

    func testWhatWasCopiedRanksAboveTheFilePerField() throws {
        let form = try sweepstakes(source: ssSource)
        let idx = index(archived("K5NA", contest: "ss", rcvd: ["section": "OK"]))
        XCTAssertEqual(offers("K5NA", form, index: idx, file: ssFile), [
            "check": .init(value: "72", source: .callHistory),
            "section": .init(value: "OK", source: .archive(partyID: "ss", year: 2025)),
        ])
    }

    func testAContestWithNoSourceOrNoColumnMapReadsNoFile() throws {
        XCTAssertEqual(offers("K5NA", try sweepstakes(), file: ssFile), [:])
        let unmapped = CallHistorySource(filePrefix: "SSCW", token: "SSCW")
        XCTAssertEqual(offers("K5NA", try sweepstakes(source: unmapped), file: ssFile), [:])
    }

    func testAnElementOffersOnlyFromThePlacesItNames() throws {
        let c = try contest(sides: oneSide, exchange: [
            ExchangeElement(id: "check", kind: .check, sentBy: ["all": .init()], fixed: true, prefill: [.stationMemory]),
            ExchangeElement(id: "section", kind: .token, sentBy: ["all": .init(sets: ["usStates"])], fixed: true,
                            prefill: [.callHistory]),
        ], source: CallHistorySource(filePrefix: "SSCW", token: "SSCW",
                                     fields: ["section": ["Sect"], "check": ["CK"]]))
        let form = ContestEntryForm(contest: c, sideID: "all")
        let log = [qso("K5NA", rcvd: ["check": "60", "section": "OK"])]
        XCTAssertEqual(offers("K5NA", form, log: log, file: ssFile), [
            "check": .init(value: "60", source: .thisLog),
            "section": .init(value: "TX", source: .callHistory),
        ])
    }

    // MARK: The worked side

    func testOnlyTheFieldsTheWorkedSideSendsAreOffered() throws {
        let source = CallHistorySource(filePrefix: "ARRLDXCW_USDX", token: "ARRLDXCW",
                                       fields: ["qth": ["State"], "power": ["Power"]])
        let file = CallHistoryFile.parse("""
        !!Order!!,Call,Name,State,Power,UserText,
        DL1AA,HANS,,KW,
        JA1ABC,,,C,
        !!Order!!,Call,Name,State,
        K1ABC,AL,MA
        """)
        let stateside = try dx(side: "na", source: source)
        XCTAssertEqual(offers("DL1AA", stateside, file: file), ["power": .init(value: "KW", source: .callHistory)])
        XCTAssertEqual(offers("JA1ABC", stateside, file: file), [:], "a letter is not a power")
        XCTAssertEqual(offers("K1ABC", stateside, file: file), [:], "a W/VE entrant has no state field to fill")

        let abroad = try dx(side: "dx", source: source)
        XCTAssertEqual(offers("K1ABC", abroad, file: file), ["qth": .init(value: "MA", source: .callHistory)])
    }

    func testAFieldTheWorkedSideDoesNotSendIsLeftAlone() throws {
        let source = CallHistorySource(filePrefix: "X", token: nil, fields: ["qth": ["State"]])
        let file = CallHistoryFile.parse("""
        !!Order!!,Call,State,
        DL1AA,NY
        K1ABC,MA
        """)
        let form = try mixed(source: source)
        XCTAssertEqual(offers("K1ABC", form, file: file), ["qth": .init(value: "MA", source: .callHistory)])
        XCTAssertEqual(offers("DL1AA", form, file: file), [:], "a DX station sends a number, not a state")
    }

    // MARK: One field, a place or a number

    func testAQSONumberInAPlaceFieldIsNeverOffered() throws {
        let form = try oneField()
        let log = [
            qso("K1ABC", rcvd: ["rst": "59", "location": "MA"]),
            qso("DL1AA", rcvd: ["rst": "59", "location": "123"]),
        ]
        XCTAssertEqual(form.read(call: "DL1AA", values: ["location": "123"]).rcvd["location"], "123",
                       "the row itself takes the number")
        XCTAssertEqual(offers("K1ABC", form, log: log), ["location": .init(value: "MA", source: .thisLog)])
        XCTAssertEqual(offers("DL1AA", form, log: log), [:], "his next number is not his last one")
    }

    func testATokenIsOfferedOnlyWhereTheWorkedSideSendsIt() throws {
        let source = CallHistorySource(filePrefix: "ARRL10M", token: "ARRL10M", fields: ["location": ["State"]])
        let file = CallHistoryFile.parse("""
        !!Order!!,Call,State,
        # ARRL10M
        K1ABC,MA
        VE3EJ,ON
        DL1AA,NY
        W9XX,44
        """)
        let form = try oneField(source: source)
        XCTAssertEqual(offers("K1ABC", form, file: file), ["location": .init(value: "MA", source: .callHistory)])
        XCTAssertEqual(offers("VE3EJ", form, file: file), ["location": .init(value: "ON", source: .callHistory)])
        XCTAssertEqual(offers("DL1AA", form, file: file), [:], "a DX call sends a number, whatever the file says")
        XCTAssertEqual(offers("W9XX", form, file: file), [:], "and a W/VE call does not send one")
        XCTAssertEqual(offers("DL1AA", form, index: index(archived("DL1AA", contest: "ksqp", loc: "NY"))), [:])
    }

    // MARK: Validation

    func testAColumnMappedToAnElementTheExchangeLacksIsRefused() throws {
        let stray = CallHistorySource(filePrefix: "SSCW", token: "SSCW", fields: ["section": ["Sect"], "class": ["Exch1"]])
        XCTAssertThrowsError(try sweepstakes(source: stray)) { error in
            XCTAssertEqual(error as? ContestValidationError, .unknownElement("class"))
        }
    }
}
