import XCTest
@testable import QSOPartyLogger

/// Contest Setup read off a `ContestDefinition`: the side, what that side
/// sends, the category values a contest admits, and its entry class,
/// objectives and declared bonuses.
///
/// Every standalone contest here is built in the test. The shapes are the
/// ARRL ones — a two-sided DX contest, a contest whose DX side sends only a
/// number, one whose DX side sends only a report, a Sweepstakes exchange, a
/// Field Day one — but no bundled contest is read, so no sponsor's rules
/// are pinned here. The party and POTA checks read the bundled files those
/// have always had: what must not change for them is what ships.
final class ContestSetupTests: XCTestCase {

    // MARK: Builders

    static let twoSides = [
        Side(id: "na", label: "W/VE", predicate: .init(kind: .continentIn, continents: ["NA"]),
             workedPredicate: .init(kind: .continentIn, continents: ["NA"])),
        Side(id: "dx", label: "DX", predicate: .always, workedPredicate: .always),
    ]
    static let oneSide = [Side(id: "all", label: "Everyone", predicate: .always, workedPredicate: .always)]

    static func contest(id: String = "t", sides: [Side], exchange: [ExchangeElement], pairing: [String: [String]]? = nil,
                        scoreFactors: ScoreFactors? = nil, categories: Categories = .all,
                        location: CabrilloSpec.Location = .state) throws -> ContestDefinition {
        let c = ContestDefinition(
            id: id, name: "The Test", family: .dx, bands: [.m20, .m40], modeClasses: [.cw, .phone],
            sides: sides, exchange: exchange, multipliers: [], points: [PointRule(points: 1)],
            dupe: DupeRule(scope: .band), pairing: pairing, scoreFactors: scoreFactors, categories: categories,
            cabrillo: CabrilloSpec(contest: "T", location: location))
        try c.validate()
        return c
    }

    /// W/VE send a state or province; DX sends a power.
    static func dxContest() throws -> ContestDefinition {
        try contest(sides: twoSides, exchange: [
            ExchangeElement(id: "rst", kind: .rst, sentBy: ["na": .init(), "dx": .init()]),
            ExchangeElement(id: "qth", kind: .token, label: "State/Prov",
                            sentBy: ["na": .init(sets: ["usStates", "provinces"])], fixed: true),
            ExchangeElement(id: "power", kind: .power, sentBy: ["dx": .init()], fixed: true),
        ], pairing: ["na": ["dx"], "dx": ["na"]])
    }

    /// The same exchange under the ids the ARRL DX file uses — the state or
    /// province is `location` — and a Cabrillo header that names a section,
    /// which neither side's exchange carries.
    static func sectionHeaderDX() throws -> ContestDefinition {
        try contest(sides: twoSides, exchange: [
            ExchangeElement(id: "rst", kind: .rst, sentBy: ["na": .init(), "dx": .init()]),
            ExchangeElement(id: "location", kind: .token, label: "State/Prov",
                            sentBy: ["na": .init(sets: ["usStates", "provinces"])], fixed: true),
            ExchangeElement(id: "power", kind: .power, sentBy: ["dx": .init()], fixed: true),
        ], pairing: ["na": ["dx"], "dx": ["na"]], location: .section)
    }

    /// W/VE send a state or province; DX sends a number — nothing to set up.
    static func tenMeter() throws -> ContestDefinition {
        try contest(sides: twoSides, exchange: [
            ExchangeElement(id: "rst", kind: .rst, sentBy: ["na": .init(), "dx": .init()]),
            ExchangeElement(id: "serial", kind: .serial, sentBy: ["dx": .init()]),
            ExchangeElement(id: "qth", kind: .token, label: "State/Prov",
                            sentBy: ["na": .init(sets: ["usStates", "provinces"])], fixed: true),
        ], categories: Categories(mode: ["CW", "SSB", "MIXED"]))
    }

    /// W/VE send an ARRL section; DX sends nothing but a report.
    static func oneSixty() throws -> ContestDefinition {
        try contest(sides: twoSides, exchange: [
            ExchangeElement(id: "rst", kind: .rst, sentBy: ["na": .init(), "dx": .init()]),
            ExchangeElement(id: "section", kind: .token, label: "Section", sentBy: ["na": .init(sets: ["sections"])], fixed: true),
        ])
    }

    /// Number, precedence (from the category), the call, check, section.
    static func sweepstakes(id: String = "t") throws -> ContestDefinition {
        try contest(id: id, sides: oneSide, exchange: [
            ExchangeElement(id: "serial", kind: .serial, sentBy: ["all": .init()]),
            ExchangeElement(id: "prec", kind: .precedence, label: "Precedence", sentBy: ["all": .init()], fixed: true,
                            derived: .init(kind: "categoryTable", table: [
                                .init(when: ["operator": "MULTI-OP"], value: "M"),
                                .init(when: ["power": "QRP"], value: "Q"),
                                .init(when: ["power": "LOW"], value: "A"),
                                .init(when: [:], value: "B"),
                            ]),
                            letters: ["Q", "A", "B", "U", "M", "S"]),
            ExchangeElement(id: "call", kind: .callEcho, sentBy: ["all": .init()]),
            ExchangeElement(id: "check", kind: .check, sentBy: ["all": .init()], fixed: true),
            ExchangeElement(id: "section", kind: .token, label: "Section", sentBy: ["all": .init(sets: ["sections"])], fixed: true),
        ])
    }

    static let fieldDayFactors = ScoreFactors(
        entryClasses: [.init(id: "HIGH", label: "Over 100 W", factor: .one),
                       .init(id: "LOW", label: "100 W or less", factor: ScoreFactor(2)),
                       .init(id: "QRP", label: "5 W on battery", factor: ScoreFactor(5))],
        objectives: [.init(id: "outdoors", label: "Operate outdoors", om: 1),
                     .init(id: "away", label: "Away from home", om: 2)],
        declaredBonuses: [.init(id: "emergency", label: "Emergency power", points: 100, perCount: .init(label: "transmitters", max: 20)),
                          .init(id: "media", label: "Media publicity", points: 100, perCount: nil)])

    /// Class (transmitter count and a letter) and section, with a class
    /// table, objectives and a checklist of bonuses.
    static func fieldDay() throws -> ContestDefinition {
        try contest(sides: oneSide, exchange: [
            ExchangeElement(id: "class", kind: .classToken, sentBy: ["all": .init()], fixed: true,
                            letters: ["A", "B", "C", "D", "E", "F", "H", "I", "O", "M"], minNumber: 1),
            ExchangeElement(id: "section", kind: .token, label: "Section", sentBy: ["all": .init(sets: ["sections"])], fixed: true),
        ], scoreFactors: fieldDayFactors,
           categories: Categories(operator: ["SINGLE-OP", "MULTI-OP"], power: ["LOW", "QRP"], band: ["ALL", "10M"],
                                  overlay: ["CLASSIC", "ROOKIE"]))
    }

    /// A report and nothing else, one side — POTA's shape.
    static func reportOnly() throws -> ContestDefinition {
        try contest(sides: oneSide, exchange: [ExchangeElement(id: "rst", kind: .rst, sentBy: ["all": .init()])])
    }

    func station(_ call: String = "KE5CW", power: StationProfile.CategoryPower = .high) -> StationProfile {
        var station = StationProfile()
        station.callsign = call
        station.categoryPower = power
        return station
    }

    /// A log as `LogDocument()` makes one: a party id, the party pair's
    /// `outside`, never through Setup.
    func newLog(_ station: StationProfile = StationProfile()) -> ContestLog {
        var log = ContestLog(partyID: "ksqp")
        log.station = station
        return log
    }

    /// A log saved for `contest` on `side`.
    func savedLog(_ contest: ContestDefinition, side: String, sent: [String: [String]] = [:],
                  station: StationProfile = StationProfile()) -> ContestLog {
        var log = ContestLog(partyID: contest.id, station: station, setupCompleted: true)
        log.sideID = side
        log.sentExchange = sent
        return log
    }

    func setup(_ contest: ContestDefinition, log: ContestLog? = nil, station: StationProfile? = nil) -> ContestSetup {
        let station = station ?? self.station()
        return ContestSetup(contest: contest, standalone: true, log: log ?? newLog(station), station: station)
    }

    // MARK: Which contests are asked for an exchange

    func testOnlyAStandaloneContestWithMoreThanAReportOwnsItsExchange() throws {
        XCTAssertTrue(setup(try Self.dxContest()).ownsExchange)
        XCTAssertTrue(setup(try Self.sweepstakes()).ownsExchange)
        XCTAssertTrue(setup(try Self.oneSixty()).ownsExchange, "two sides, though one sends only a report")
        XCTAssertFalse(setup(try Self.reportOnly()).ownsExchange, "POTA's shape: a callsign is the whole of it")
        XCTAssertFalse(ContestSetup().ownsExchange)

        // The same rules lowered from a party are the party Setup's to ask.
        let lowered = ContestSetup(contest: try Self.sweepstakes(), standalone: false, log: newLog(), station: station())
        XCTAssertFalse(lowered.ownsExchange)
        XCTAssertEqual(lowered.sentRows(log: newLog(), station: station()), [])
        XCTAssertEqual(lowered.storedSentExchange(), [:])
        XCTAssertTrue(lowered.canSave(log: newLog(), station: station()))
        XCTAssertEqual(lowered.sides.map(\.id), [])
    }

    // MARK: Side

    func testANewLogsSideComesFromTheCallsign() throws {
        let c = try Self.dxContest()
        // `outside` is the party pair's id, which this contest does not declare.
        XCTAssertEqual(newLog().sideID, "outside", "precondition")
        let home = setup(c, station: station("KE5CW"))
        XCTAssertEqual(home.sideID, "na")
        XCTAssertFalse(home.sideChosen)
        XCTAssertNotNil(home.sideNote)
        XCTAssertEqual(home.sides.map(\.label), ["W/VE", "DX"])
        XCTAssertEqual(setup(c, station: station("DL1QPL")).sideID, "dx")
        XCTAssertEqual(setup(c, station: station("")).sideID, "dx", "no call yet: the catch-all side")
    }

    func testTheSideFollowsTheCallsignOnlyUntilTheOperatorChooses() throws {
        let c = try Self.dxContest()
        var s = setup(c, station: station(""))
        XCTAssertEqual(s.sideID, "dx")
        s.callsignChanged(station: station("KE5CW"))
        XCTAssertEqual(s.sideID, "na", "typing the call moves a side nobody picked")
        s.callsignChanged(station: station("DL1QPL"))
        XCTAssertEqual(s.sideID, "dx")

        s.chooseSide("na", station: station("DL1QPL"))
        XCTAssertTrue(s.sideChosen)
        XCTAssertNil(s.sideNote)
        s.callsignChanged(station: station("JA1ABC"))
        XCTAssertEqual(s.sideID, "na", "the operator's choice outlives a callsign edit")

        s.chooseSide("nowhere", station: station())
        XCTAssertEqual(s.sideID, "na", "a side the contest does not declare is not a choice")
    }

    func testASavedSideIsTheOperatorsAndNoLongerFollows() throws {
        let c = try Self.dxContest()
        // A US call that saved Setup as DX — operating from abroad.
        let log = savedLog(c, side: "dx", sent: ["power": ["100"]], station: station("KE5CW"))
        var s = setup(c, log: log, station: station("KE5CW"))
        XCTAssertEqual(s.sideID, "dx")
        XCTAssertTrue(s.sideChosen)
        s.callsignChanged(station: station("W1AW"))
        XCTAssertEqual(s.sideID, "dx")
    }

    func testAStoredSideIsNotTakenFromAnotherContestOrAnUnfinishedSetup() throws {
        let c = try Self.dxContest()
        // The same side id, stored for a different contest.
        var other = savedLog(try Self.sweepstakes(id: "other"), side: "dx")
        other.sideID = "dx"
        XCTAssertEqual(setup(c, log: other, station: station("KE5CW")).sideID, "na")
        XCTAssertFalse(setup(c, log: other, station: station("KE5CW")).sideChosen)
        // This contest, but never through Setup.
        var draft = savedLog(c, side: "dx")
        draft.setupCompleted = false
        XCTAssertEqual(setup(c, log: draft, station: station("KE5CW")).sideID, "na")
        // This contest, saved with a side it no longer declares.
        XCTAssertEqual(setup(c, log: savedLog(c, side: "inside"), station: station("KE5CW")).sideID, "na")
    }

    func testASingleSideContestIsOnItsOneSideWithNothingToPick() throws {
        let s = setup(try Self.sweepstakes())
        XCTAssertEqual(s.sideID, "all")
        XCTAssertEqual(s.sides.map(\.id), [], "no picker")
        XCTAssertNil(s.sideNote)
        XCTAssertFalse(s.sideChosen)
    }

    // MARK: What each shape asks for

    func testEachSideIsAskedOnlyForWhatItSends() throws {
        let log = newLog()
        func ids(_ c: ContestDefinition, _ call: String) -> [String] {
            setup(c, station: station(call)).sentRows(log: log, station: station(call)).map(\.id)
        }
        XCTAssertEqual(ids(try Self.dxContest(), "KE5CW"), ["qth"])
        XCTAssertEqual(ids(try Self.dxContest(), "DL1QPL"), ["power"])
        XCTAssertEqual(ids(try Self.tenMeter(), "KE5CW"), ["qth"])
        XCTAssertEqual(ids(try Self.tenMeter(), "DL1QPL"), [], "a number is not set up")
        XCTAssertEqual(ids(try Self.oneSixty(), "KE5CW"), ["section"])
        XCTAssertEqual(ids(try Self.oneSixty(), "DL1QPL"), [], "a report is not set up")
        XCTAssertEqual(ids(try Self.sweepstakes(), "KE5CW"), ["prec", "check", "section"], "the echoed call is the callsign")
        XCTAssertEqual(ids(try Self.fieldDay(), "KE5CW"), ["class", "section"])

        let rows = setup(try Self.sweepstakes()).sentRows(log: log, station: station())
        XCTAssertEqual(rows.map(\.label), ["Precedence", "Check", "Section"], "the element's own label")
    }

    func testASideWithNothingToSetUpCanBeSaved() throws {
        let dx = setup(try Self.tenMeter(), station: station("DL1QPL"))
        XCTAssertTrue(dx.canSave(log: newLog(), station: station("DL1QPL")))
        XCTAssertEqual(dx.storedSentExchange(), [:])
        XCTAssertNil(dx.firstUnanswered(log: newLog(), station: station("DL1QPL")))
    }

    // MARK: Validation, inline

    func testAnEmptyRequiredFieldIsUnansweredNotWrong() throws {
        let s = setup(try Self.dxContest())
        let row = try XCTUnwrap(s.sentRows(log: newLog(), station: station()).first)
        XCTAssertEqual(row.status, .missing(hint: "Enter a state or province."))
        XCTAssertEqual(row.note, "Enter a state or province.")
        XCTAssertFalse(row.isError, "nothing typed: nothing to tint")
        XCTAssertTrue(row.blocksSave)
        XCTAssertFalse(s.canSave(log: newLog(), station: station()))
        XCTAssertEqual(s.firstUnanswered(log: newLog(), station: station()), "qth")
    }

    func testATokenMustBeOneTheChosenSideSends() throws {
        var s = setup(try Self.dxContest())
        s.setSent("qth", "zz")
        var row = try XCTUnwrap(s.sentRows(log: newLog(), station: station()).first)
        XCTAssertEqual(row.text, "ZZ", "folded as typed")
        guard case .invalid(let message) = row.status else { return XCTFail("ZZ is in neither set this side sends") }
        XCTAssertTrue(message.contains("ZZ"), "the validator's own words: \(message)")
        XCTAssertEqual(row.note, message)
        XCTAssertTrue(row.isError)
        XCTAssertFalse(s.canSave(log: newLog(), station: station()))
        XCTAssertEqual(s.storedSentExchange(), [:], "an unreadable value is never stored")

        s.setSent("qth", " tx ")
        row = try XCTUnwrap(s.sentRows(log: newLog(), station: station()).first)
        XCTAssertEqual(row.status, .valid("TX"))
        XCTAssertNil(row.note)
        XCTAssertTrue(s.canSave(log: newLog(), station: station()))
        XCTAssertEqual(s.storedSentExchange(), ["qth": ["TX"]], "trimmed, upper-cased, one value")

        s.setSent("qth", "on")
        XCTAssertEqual(s.storedSentExchange(), ["qth": ["ON"]], "a province is the other set this side sends")
    }

    func testADXEntrantSendsAPower() throws {
        var s = setup(try Self.dxContest(), station: station("DL1QPL"))
        let dl = station("DL1QPL")
        XCTAssertEqual(s.sentRows(log: newLog(), station: dl).first?.status, .missing(hint: "Power is a number, or K/KW."))
        s.setSent("power", "lots")
        XCTAssertEqual(s.sentRows(log: newLog(), station: dl).first?.status, .invalid("Power is a number, or K/KW."))
        s.setSent("power", "kw")
        XCTAssertEqual(s.storedSentExchange(), ["power": ["KW"]])
        s.setSent("power", "100")
        XCTAssertEqual(s.storedSentExchange(), ["power": ["100"]])
    }

    func testASectionACheckAndAClassEachHaveTheirShape() throws {
        var fd = setup(try Self.fieldDay())
        fd.setSent("class", "3a")
        fd.setSent("section", "ntx")
        XCTAssertEqual(fd.storedSentExchange(), ["class": ["3A"], "section": ["NTX"]])
        fd.setSent("class", "A3")
        XCTAssertEqual(fd.sentRows(log: newLog(), station: station()).first?.isError, true)
        fd.setSent("class", "1h")
        fd.setSent("section", "TX")
        let rows = fd.sentRows(log: newLog(), station: station())
        XCTAssertEqual(rows.map(\.isError), [false, true], "a state is not a section")
        XCTAssertEqual(fd.storedSentExchange(), ["class": ["1H"]])

        var ss = setup(try Self.sweepstakes())
        ss.setSent("check", "7")
        XCTAssertEqual(ss.sentRows(log: newLog(), station: station())[1].status, .invalid("A check is two digits."))
        ss.setSent("check", "71")
        XCTAssertEqual(ss.sentRows(log: newLog(), station: station())[1].status, .valid("71"))
    }

    func testOnlyTheChosenSidesValuesAreStored() throws {
        let c = try Self.dxContest()
        var s = setup(c, station: station("KE5CW"))
        s.setSent("qth", "TX")
        s.chooseSide("dx", station: station("KE5CW"))
        XCTAssertEqual(s.sentRows(log: newLog(), station: station()).map(\.id), ["power"])
        XCTAssertEqual(s.storedSentExchange(), [:], "a state is not what DX sends")
        s.setSent("power", "100")
        XCTAssertEqual(s.storedSentExchange(), ["power": ["100"]])
        // Put back: what was typed for the first side is still there.
        s.chooseSide("na", station: station("KE5CW"))
        XCTAssertEqual(s.storedSentExchange(), ["qth": ["TX"]])
    }

    func testWhatTheLogHoldsForThisContestIsLoaded() throws {
        let c = try Self.sweepstakes()
        let log = savedLog(c, side: "all", sent: ["check": ["71"], "section": ["ntx"], "location": ["TX"]])
        let s = setup(c, log: log)
        XCTAssertEqual(s.sentText("check"), "71")
        XCTAssertEqual(s.sentText("section"), "NTX")
        XCTAssertEqual(s.storedSentExchange(), ["check": ["71"], "section": ["NTX"]],
                       "a key no element of this contest owns is not carried")
        // The same values under another contest's id are not this one's.
        var other = log
        other.partyID = "other"
        XCTAssertEqual(setup(c, log: other).sentText("check"), "")
    }

    // MARK: The section the Cabrillo header needs

    func testASideThatSendsNoSectionIsAskedForTheHeaders() throws {
        let c = try Self.sectionHeaderDX()
        var s = setup(c, station: station("KE5CW"))
        var rows = s.sentRows(log: newLog(), station: station())
        XCTAssertEqual(rows.map(\.id), ["location", "section"], "under what the side sends")
        XCTAssertEqual(rows.map(\.label), ["State/Prov", "ARRL/RAC section"])
        guard case .missing = rows[1].status else { return XCTFail("nothing typed: unanswered, not wrong") }
        XCTAssertFalse(rows[1].isError)

        s.setSent("location", "TX")
        XCTAssertFalse(s.canSave(log: newLog(), station: station()), "the header cannot be written without it")
        XCTAssertEqual(s.firstUnanswered(log: newLog(), station: station()), "section")

        s.setSent("section", "tx")
        rows = s.sentRows(log: newLog(), station: station())
        guard case .invalid(let message) = rows[1].status else { return XCTFail("TX is a state, not a section") }
        XCTAssertTrue(message.contains("NTX"), "the sections it could be: \(message)")
        XCTAssertEqual(s.storedSentExchange(), ["location": ["TX"]], "an unreadable section is never stored")

        s.setSent("section", " ntx ")
        XCTAssertEqual(s.sentRows(log: newLog(), station: station())[1].status, .valid("NTX"))
        XCTAssertTrue(s.canSave(log: newLog(), station: station()))
        XCTAssertEqual(s.storedSentExchange(), ["location": ["TX"], "section": ["NTX"]])
        XCTAssertEqual(s.remembering(in: station()).exchangeDefaults, ["location": "TX", "section": "NTX"])

        // A station on this side with no section — the row takes DX, and
        // DX is not remembered as anyone's section.
        s.setSent("section", "dx")
        XCTAssertEqual(s.storedSentExchange()["section"], ["DX"])
        XCTAssertEqual(s.remembering(in: station()).exchangeDefaults, ["location": "TX"])
    }

    func testTheCatchAllSideIsDXWithoutBeingAsked() throws {
        let c = try Self.sectionHeaderDX()
        var s = setup(c, station: station("DL1QPL"))
        XCTAssertEqual(s.sideID, "dx")
        XCTAssertEqual(s.sentRows(log: newLog(), station: station()).map(\.id), ["power"], "no row for the section")
        s.setSent("power", "100")
        XCTAssertEqual(s.storedSentExchange(), ["power": ["100"], "section": ["DX"]])
        XCTAssertEqual(s.remembering(in: station()).exchangeDefaults, ["power": "100"])

        // Saved as DX and opened again on the other side: the stored DX is
        // not waiting in the field as though it had been typed.
        let saved = savedLog(c, side: "dx", sent: s.storedSentExchange(), station: station("DL1QPL"))
        var reopened = setup(c, log: saved, station: station("DL1QPL"))
        XCTAssertEqual(reopened.sentText("section"), "")
        reopened.chooseSide("na", station: station("DL1QPL"))
        XCTAssertEqual(reopened.sentRows(log: saved, station: station()).map(\.id), ["location", "section"])
        guard case .missing = reopened.sentRows(log: saved, station: station())[1].status else {
            return XCTFail("the side that is asked starts unanswered")
        }
    }

    func testTheHeadersSectionIsSeededAndLoadedLikeAnySentValue() throws {
        let c = try Self.sectionHeaderDX()
        var me = station("KE5CW")
        me.exchangeDefaults = ["section": "ntx"]
        XCTAssertEqual(setup(c, station: me).sentText("section"), "NTX", "what Sweepstakes or Field Day remembered")
        // Remembered, but this entrant is on the catch-all side: still DX.
        var away = me
        away.callsign = "DL/KE5CW"
        let dx = setup(c, station: away)
        XCTAssertEqual(dx.sideID, "dx", "precondition")
        XCTAssertEqual(dx.storedSentExchange()["section"], ["DX"])

        let saved = savedLog(c, side: "na", sent: ["location": ["TX"], "section": ["STX"]], station: me)
        XCTAssertEqual(setup(c, log: saved, station: me).sentText("section"), "STX", "the log's own value wins")
    }

    func testNoSectionIsAskedForWhereTheExchangeCarriesItOrTheHeaderNeedsNone() throws {
        // The side sends its section: that element is the row.
        let ss = try Self.contest(sides: Self.oneSide, exchange: try Self.sweepstakes().exchange, location: .section)
        XCTAssertEqual(setup(ss).sentRows(log: newLog(), station: station()).map(\.id), ["prec", "check", "section"])
        XCTAssertEqual(setup(ss).sentRows(log: newLog(), station: station()).last?.label, "Section")
        // The header is a state: nothing more to ask.
        XCTAssertEqual(setup(try Self.dxContest()).sentRows(log: newLog(), station: station()).map(\.id), ["qth"])
        var dx = setup(try Self.dxContest(), station: station("DL1QPL"))
        dx.setSent("power", "100")
        XCTAssertEqual(dx.storedSentExchange(), ["power": ["100"]], "and no DX stored for a header that reads no section")
        // A single side that is everyone: asked, and DX is an answer.
        let everyone = try Self.contest(sides: Self.oneSide, exchange: [
            ExchangeElement(id: "rst", kind: .rst, sentBy: ["all": .init()]),
            ExchangeElement(id: "serial", kind: .serial, sentBy: ["all": .init()]),
        ], location: .section)
        var all = setup(everyone)
        XCTAssertEqual(all.sentRows(log: newLog(), station: station()).map(\.id), ["section"])
        all.setSent("section", "DX")
        XCTAssertTrue(all.canSave(log: newLog(), station: station()))
    }

    // MARK: A derived value

    func testADerivedValueIsThePlaceholderAndFollowsTheCategory() throws {
        let s = setup(try Self.sweepstakes())
        func prec(_ station: StationProfile) throws -> ContestSetup.SentRow {
            try XCTUnwrap(s.sentRows(log: newLog(), station: station).first)
        }
        let low = try prec(station(power: .low))
        XCTAssertEqual(low.status, .derived("A"))
        XCTAssertEqual(low.placeholder, "A — from your category")
        XCTAssertEqual(low.text, "")
        XCTAssertFalse(low.blocksSave)
        XCTAssertFalse(low.isError)
        XCTAssertEqual(try prec(station(power: .qrp)).placeholder, "Q — from your category")
        XCTAssertEqual(try prec(station(power: .high)).placeholder, "B — from your category")
        var multi = station(power: .low)
        multi.categoryOperator = .multiOp
        XCTAssertEqual(try prec(multi).status, .derived("M"))
        XCTAssertEqual(s.storedSentExchange()["prec"], nil, "left to the category: nothing is stored")
    }

    func testATypedValueOverridesTheDerivedOneAndClearingRestoresIt() throws {
        let c = try Self.sweepstakes()
        var s = setup(c)
        let low = station(power: .low)
        s.setSent("prec", "s")
        var row = try XCTUnwrap(s.sentRows(log: newLog(), station: low).first)
        XCTAssertEqual(row.status, .valid("S"), "a School Club: a class no category axis expresses")
        XCTAssertEqual(row.placeholder, "A — from your category", "the derived value is still what clearing returns to")
        XCTAssertNotNil(row.note)
        XCTAssertEqual(s.storedSentExchange()["prec"], ["S"])

        s.setSent("prec", "x")
        row = try XCTUnwrap(s.sentRows(log: newLog(), station: low).first)
        XCTAssertEqual(row.status, .invalid("Precedence is one of Q A B U M S."))

        s.setSent("prec", "")
        row = try XCTUnwrap(s.sentRows(log: newLog(), station: low).first)
        XCTAssertEqual(row.status, .derived("A"))
        XCTAssertNil(s.storedSentExchange()["prec"])

        // What the row then sends is the seam's own answer.
        var log = savedLog(c, side: "all", sent: s.storedSentExchange(), station: low)
        let prec = try XCTUnwrap(c.exchange.first { $0.id == "prec" })
        XCTAssertEqual(ContestEntryForm.sentValue(of: prec, log: log), "A")
        log.sentExchange["prec"] = ["S"]
        XCTAssertEqual(ContestEntryForm.sentValue(of: prec, log: log), "S")
    }

    func testSaveWaitsForEveryRequiredValueButNotForADerivedOne() throws {
        var s = setup(try Self.sweepstakes())
        let me = station(power: .low)
        XCTAssertFalse(s.canSave(log: newLog(), station: me))
        XCTAssertEqual(s.firstUnanswered(log: newLog(), station: me), "check", "the precedence is already answered")
        s.setSent("check", "71")
        XCTAssertFalse(s.canSave(log: newLog(), station: me))
        s.setSent("section", "NTX")
        XCTAssertTrue(s.canSave(log: newLog(), station: me))
        XCTAssertEqual(s.firstUnanswered(log: newLog(), station: me), "prec", "nothing waiting: the first row")
        s.setSent("prec", "Z")
        XCTAssertFalse(s.canSave(log: newLog(), station: me), "an unreadable override blocks Save")
    }

    // MARK: Remembered across contests

    func testAnEmptyFieldIsSeededFromWhatTheStationSentBeforeWhereItIsValid() throws {
        var me = station(power: .low)
        me.exchangeDefaults = ["check": "71", "section": "ntx", "prec": "S", "class": "banana"]
        let ss = setup(try Self.sweepstakes(), station: me)
        XCTAssertEqual(ss.sentText("check"), "71")
        XCTAssertEqual(ss.sentText("section"), "NTX")
        XCTAssertEqual(ss.sentText("prec"), "", "the category decides a derived element, not last year's override")
        let fd = setup(try Self.fieldDay(), station: me)
        XCTAssertEqual(fd.sentText("section"), "NTX")
        XCTAssertEqual(fd.sentText("class"), "", "a remembered value this contest cannot read is not offered")

        // Never over what the log already holds.
        let c = try Self.sweepstakes()
        let stored = setup(c, log: savedLog(c, side: "all", sent: ["check": ["88"]]), station: me)
        XCTAssertEqual(stored.sentText("check"), "88")
    }

    func testWhatIsSentIsRememberedForTheNextContest() throws {
        var s = setup(try Self.sweepstakes())
        s.setSent("prec", "S")
        s.setSent("check", "71")
        s.setSent("section", "ntx")
        s.setSent("call", "W1AW")
        let remembered = s.remembering(in: station())
        XCTAssertEqual(remembered.exchangeDefaults, ["check": "71", "section": "NTX"],
                       "not the override of a derived value, and nothing Setup does not hold")
        var before = station()
        before.exchangeDefaults = ["zone": "4"]
        XCTAssertEqual(s.remembering(in: before).exchangeDefaults, ["zone": "4", "check": "71", "section": "NTX"])

        // A contest that asks for no exchange leaves the profile alone.
        let pota = ContestSetup(contest: try Self.reportOnly(), standalone: true, log: newLog(), station: before)
        XCTAssertEqual(pota.remembering(in: before), before)
    }

    // MARK: Categories

    func testPickersOfferOnlyWhatTheContestAdmits() throws {
        let s = setup(try Self.fieldDay())
        XCTAssertEqual(s.operatorChoices(current: .singleOp).map(\.label), ["SINGLE-OP", "MULTI-OP"])
        XCTAssertEqual(s.powerChoices(current: .low).map(\.value), [.low, .qrp], "in the enum's own order")
        XCTAssertEqual(s.assistedChoices(current: .nonAssisted).map(\.value), StationProfile.CategoryAssisted.allCases,
                       "an axis the contest does not list keeps every value")
        XCTAssertEqual(s.stationChoices(current: .fixed).map(\.value), StationProfile.CategoryStation.allCases)
        XCTAssertEqual(s.transmitterChoices(current: .one).map(\.value), StationProfile.CategoryTransmitter.allCases)
        XCTAssertEqual(s.categoryProblems(station: station(power: .low)), [])
    }

    func testAStoredValueTheContestDoesNotAdmitIsKeptAndMarked() throws {
        let s = setup(try Self.fieldDay())
        var me = station(power: .high)
        me.categoryOperator = .checklog
        let power = s.powerChoices(current: me.categoryPower)
        XCTAssertEqual(power.map(\.value), [.high, .low, .qrp], "still selectable: nothing is changed for the operator")
        XCTAssertEqual(power.map(\.allowed), [false, true, true])
        XCTAssertEqual(power.first?.label, "HIGH — not in this contest")
        XCTAssertEqual(s.categoryProblem(.power, station: me), "The Test has no HIGH power category. Choose one it lists.")
        XCTAssertEqual(s.categoryProblem(.operator, station: me), "The Test has no CHECKLOG operator category. Choose one it lists.")
        XCTAssertNil(s.categoryProblem(.station, station: me))
        XCTAssertEqual(s.categoryProblems(station: me).count, 2)
        XCTAssertEqual(me.categoryPower, .high, "the model never rewrites the station")
    }

    func testBandOverlayAndTimeAppearOnlyWhereThereIsSomethingToChoose() throws {
        let fd = setup(try Self.fieldDay())
        XCTAssertEqual(fd.bandChoices(current: nil).map(\.value), ["ALL", "10M"])
        XCTAssertEqual(fd.overlayChoices(current: nil).map(\.label), ["None", "CLASSIC", "ROOKIE"])
        XCTAssertEqual(fd.timeChoices(current: nil), [], "the contest has no time category")
        XCTAssertNil(fd.modeNote)

        var me = station()
        me.categoryBand = "20m"
        me.categoryOverlay = "YOUTH"
        me.categoryTime = "6-HOURS"
        XCTAssertEqual(fd.bandChoices(current: me.categoryBand).last,
                       ContestSetup.Choice<String>(value: "20M", label: "20M — not in this contest", allowed: false))
        XCTAssertEqual(fd.categoryProblem(.band, station: me), "The Test has no 20M band category. Choose one it lists.")
        XCTAssertEqual(fd.overlayChoices(current: me.categoryOverlay).last?.allowed, false)
        XCTAssertNotNil(fd.categoryProblem(.overlay, station: me))
        // A claim carried in from another contest is shown so it can be put
        // right, though this contest lists nothing on that axis.
        XCTAssertEqual(fd.timeChoices(current: me.categoryTime).map(\.label), ["None", "6-HOURS — not in this contest"])
        XCTAssertNotNil(fd.categoryProblem(.time, station: me))

        // The pickers' selections and what they store.
        XCTAssertEqual(ContestSetup.bandSelection(nil), "ALL")
        XCTAssertEqual(ContestSetup.bandSelection(" 10m "), "10M")
        XCTAssertNil(ContestSetup.storedBand("ALL"))
        XCTAssertEqual(ContestSetup.storedBand("10M"), "10M")
        XCTAssertEqual(ContestSetup.optionalSelection(nil), "")
        XCTAssertNil(ContestSetup.storedOptional(""))
        XCTAssertEqual(ContestSetup.storedOptional("CLASSIC"), "CLASSIC")

        XCTAssertEqual(setup(try Self.tenMeter()).modeNote, "Mode category (CW, SSB, MIXED) follows the contacts you log.")
    }

    // MARK: Entry class, objectives, declared bonuses

    func testTheEntryClassIsTheStoredOneOrTheFirstListed() throws {
        let c = try Self.fieldDay()
        XCTAssertEqual(setup(c).entryClasses.map(\.id), ["HIGH", "LOW", "QRP"])
        XCTAssertEqual(setup(c).entryClassID, "HIGH", "never chosen: the first, lowest-factor class — the engine's rule")
        var log = savedLog(c, side: "all")
        log.entryClassID = "QRP"
        XCTAssertEqual(setup(c, log: log).entryClassID, "QRP")
        log.entryClassID = "X4"
        XCTAssertEqual(setup(c, log: log).entryClassID, "HIGH", "a stale id from another contest")
        XCTAssertEqual(setup(try Self.sweepstakes()).entryClassID, "")
        XCTAssertEqual(setup(try Self.sweepstakes()).entryClasses.map(\.id), [])
    }

    func testObjectivesAreClaimedOneByOneAndStoredInTheContestsOrder() throws {
        let c = try Self.fieldDay()
        var s = setup(c)
        XCTAssertEqual(s.objectiveOptions.map(\.id), ["outdoors", "away"])
        XCTAssertEqual(s.storedObjectives, [])
        s.setObjective("away", claimed: true)
        s.setObjective("outdoors", claimed: true)
        s.setObjective("moonbounce", claimed: true)
        XCTAssertTrue(s.isClaimed(objective: "away"))
        XCTAssertEqual(s.storedObjectives, ["outdoors", "away"])
        s.setObjective("outdoors", claimed: false)
        XCTAssertEqual(s.storedObjectives, ["away"])
        XCTAssertEqual(ContestSetup.objectiveLabel(s.objectiveOptions[1]), "Away from home (+2)")

        var log = savedLog(c, side: "all")
        log.selectedObjectives = ["away", "gone"]
        XCTAssertEqual(setup(c, log: log).storedObjectives, ["away"], "an id the contest does not declare is dropped")
    }

    func testBonusCountsAreHeldToWhatTheContestPaysFor() throws {
        let c = try Self.fieldDay()
        var s = setup(c)
        XCTAssertEqual(s.bonusOptions.map(\.id), ["emergency", "media"])
        s.setBonus("emergency", count: 25)
        XCTAssertEqual(s.bonusCount("emergency"), 20, "up to 20 transmitters")
        s.setBonus("media", count: 3)
        XCTAssertEqual(s.bonusCount("media"), 1, "a plain bonus is claimed once")
        s.setBonus("unknown", count: 1)
        XCTAssertEqual(s.storedBonuses, ["emergency": 20, "media": 1])
        s.setBonus("media", count: 0)
        s.setBonus("emergency", count: -4)
        XCTAssertEqual(s.storedBonuses, [:], "an unclaimed bonus is not stored")

        XCTAssertEqual(ContestSetup.bonusLabel(s.bonusOptions[0]), "Emergency power — 100 points each, up to 20 transmitters")
        XCTAssertEqual(ContestSetup.bonusLabel(s.bonusOptions[1]), "Media publicity — 100 points")
        XCTAssertEqual(ContestSetup.count(fromText: " 12x"), 12)
        XCTAssertEqual(ContestSetup.count(fromText: ""), 0)
        XCTAssertEqual(ContestSetup.countText(0), "")
        XCTAssertEqual(ContestSetup.countText(3), "3")

        var log = savedLog(c, side: "all")
        log.declaredBonuses = ["emergency": 99, "media": 1, "gone": 2]
        XCTAssertEqual(setup(c, log: log).storedBonuses, ["emergency": 20, "media": 1])
    }

    // MARK: A party and POTA are untouched

    func testAPartysPickersListEverythingTheyAlwaysDid() throws {
        let ksqp = try XCTUnwrap(ContestCatalog.contest(id: "ksqp"))
        let log = ContestLog(partyID: "ksqp", myLocation: .outOfState(location: "TX"), setupCompleted: true)
        let s = ContestSetup(contest: ksqp, standalone: false, log: log, station: station())
        XCTAssertFalse(s.ownsExchange)
        XCTAssertEqual(s.operatorChoices(current: .singleOp).map(\.label), StationProfile.CategoryOperator.allCases.map(\.rawValue))
        XCTAssertEqual(s.assistedChoices(current: .nonAssisted).map(\.label), StationProfile.CategoryAssisted.allCases.map(\.rawValue))
        XCTAssertEqual(s.powerChoices(current: .low).map(\.label), StationProfile.CategoryPower.allCases.map(\.rawValue))
        XCTAssertEqual(s.stationChoices(current: .fixed).map(\.label), StationProfile.CategoryStation.allCases.map(\.rawValue))
        XCTAssertEqual(s.transmitterChoices(current: .one).map(\.label), StationProfile.CategoryTransmitter.allCases.map(\.rawValue))
        XCTAssertEqual(s.bandChoices(current: nil), [])
        XCTAssertEqual(s.overlayChoices(current: nil), [])
        XCTAssertEqual(s.timeChoices(current: nil), [])
        XCTAssertNil(s.modeNote)
        XCTAssertEqual(s.categoryProblems(station: station()), [])
        XCTAssertEqual(s.entryClasses.map(\.id), [])
        XCTAssertEqual(s.objectiveOptions.map(\.id), [])
        XCTAssertEqual(s.bonusOptions.map(\.id), [])
        XCTAssertEqual(s.sides.map(\.id), [])
        XCTAssertEqual(s.sentRows(log: log, station: station()), [])
        XCTAssertTrue(s.canSave(log: log, station: station()))
        XCTAssertEqual(s.remembering(in: station()), station())
    }

    /// The class picker reads the lowered contest's `scoreFactors`; for a
    /// party that is the party's own table, resolved by the party's own rule.
    func testAPartysEntryClassesComeThroughTheSamePath() throws {
        let party = try XCTUnwrap(PartyCatalog.party(id: "skeeter"))
        let contest = try XCTUnwrap(ContestCatalog.contest(id: "skeeter"))
        XCTAssertFalse(party.entryClasses.isEmpty, "precondition")
        for stored in ["", "X3", "nope"] {
            var log = ContestLog(partyID: "skeeter", myLocation: .outOfState(location: "TX"))
            log.entryClassID = stored
            let s = ContestSetup(contest: contest, standalone: false, log: log, station: station())
            XCTAssertEqual(s.entryClasses, party.entryClasses)
            XCTAssertEqual(s.entryClassID, party.resolvedEntryClass(id: stored)?.id ?? "")
        }
    }

    func testPotaAndTheEventLogAreAskedNothingMore() throws {
        for id in ["pota", "specialevent"] {
            let contest = try XCTUnwrap(ContestCatalog.contest(id: id))
            let log = ContestLog(partyID: id, myLocation: .outOfState(location: "TX"), setupCompleted: true)
            let s = ContestSetup(contest: contest, standalone: true, log: log, station: station())
            XCTAssertFalse(s.ownsExchange, id)
            XCTAssertEqual(s.sides.map(\.id), [], id)
            XCTAssertEqual(s.sentRows(log: log, station: station()), [], id)
            XCTAssertTrue(s.canSave(log: log, station: station()), id)
            XCTAssertEqual(s.powerChoices(current: .low).map(\.value), StationProfile.CategoryPower.allCases, id)
            XCTAssertEqual(s.bandChoices(current: nil), [], id)
            XCTAssertEqual(s.overlayChoices(current: nil), [], id)
            XCTAssertEqual(s.entryClasses.map(\.id), [], id)
            XCTAssertEqual(s.storedObjectives, [], id)
            XCTAssertEqual(s.storedBonuses, [:], id)
        }
    }
}
