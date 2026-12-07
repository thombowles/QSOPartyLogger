import XCTest
@testable import QSOPartyLogger

/// The entry form of a contest that is its own exchange spec: which fields
/// the row has, what it reads them as, where Space goes, and what is stamped
/// into a logged row. Every contest here is built in the test — the shapes
/// are the ARRL ones (a two-sided DX contest, an everyone-works-everyone
/// contest whose sides send different things, a Sweepstakes exchange), but
/// no bundled contest is read, so no sponsor's rules are pinned here.
final class ContestEntryFormTests: XCTestCase {

    // MARK: Builders

    /// North America by continent, everyone else after it — sides the CTY
    /// table decides from a callsign, with no entity codes to keep in step.
    let twoSides = [
        Side(id: "na", label: "North America", predicate: .init(kind: .continentIn, continents: ["NA"]),
             workedPredicate: .init(kind: .continentIn, continents: ["NA"])),
        Side(id: "dx", label: "DX", predicate: .always, workedPredicate: .always),
    ]
    let oneSide = [Side(id: "all", label: "Everyone", predicate: .always, workedPredicate: .always)]

    func contest(sides: [Side], exchange: [ExchangeElement], pairing: [String: [String]]? = nil,
                 entryRow: EntryRowTraits = .none) throws -> ContestDefinition {
        let c = ContestDefinition(
            id: "t", name: "T", family: .dx, bands: [.m20, .m40], modeClasses: [.cw, .phone],
            sides: sides, exchange: exchange, multipliers: [], points: [PointRule(points: 1)],
            dupe: DupeRule(scope: .band), pairing: pairing,
            cabrillo: CabrilloSpec(contest: "T", location: .state), entryRow: entryRow)
        try c.validate()
        return c
    }

    /// W/VE send a state or province and work only DX; DX sends its power
    /// and works only W/VE.
    func dxContest() throws -> ContestDefinition {
        try contest(sides: twoSides, exchange: [
            ExchangeElement(id: "rst", kind: .rst, sentBy: ["na": .init(), "dx": .init()]),
            ExchangeElement(id: "qth", kind: .token, label: "State/Prov",
                            sentBy: ["na": .init(sets: ["usStates", "provinces"])], fixed: true),
            ExchangeElement(id: "power", kind: .power, sentBy: ["dx": .init()], fixed: true),
        ], pairing: ["na": ["dx"], "dx": ["na"]])
    }

    /// Everyone works everyone; North America sends a state, the rest a number.
    func mixedContest(entryRow: EntryRowTraits = .none) throws -> ContestDefinition {
        try contest(sides: twoSides, exchange: [
            ExchangeElement(id: "rst", kind: .rst, sentBy: ["na": .init(), "dx": .init()]),
            ExchangeElement(id: "serial", kind: .serial, sentBy: ["dx": .init()]),
            ExchangeElement(id: "qth", kind: .token, label: "State/Prov",
                            sentBy: ["na": .init(sets: ["usStates", "provinces"])], fixed: true),
        ], entryRow: entryRow)
    }

    /// Number, precedence, the call, check, section — no report.
    func sweepstakes() throws -> ContestDefinition {
        try contest(sides: oneSide, exchange: [
            ExchangeElement(id: "serial", kind: .serial, sentBy: ["all": .init()]),
            ExchangeElement(id: "prec", kind: .precedence, sentBy: ["all": .init()], fixed: true,
                            derived: .init(kind: "categoryTable", table: [
                                .init(when: ["power": "QRP"], value: "Q"),
                                .init(when: ["power": "LOW"], value: "A"),
                                .init(when: [:], value: "B"),
                            ]),
                            letters: ["Q", "A", "B", "U", "M", "S"]),
            ExchangeElement(id: "call", kind: .callEcho, sentBy: ["all": .init()]),
            ExchangeElement(id: "check", kind: .check, sentBy: ["all": .init()], fixed: true),
            ExchangeElement(id: "section", kind: .token, label: "Section", shortLabel: "Sec",
                            sentBy: ["all": .init(sets: ["usStates"])], fixed: true),
        ])
    }

    func log(_ contest: ContestDefinition, call: String = "KE5CW", side: String,
             sent: [String: [String]] = [:], power: StationProfile.CategoryPower = .high) -> ContestLog {
        var log = ContestLog(partyID: contest.id)
        log.station.callsign = call
        log.station.categoryPower = power
        log.sideID = side
        log.sentExchange = sent
        return log
    }

    // MARK: Fields

    func testFieldsAreTheReceivedElementsInSpecOrderWithoutTheCallEcho() throws {
        let form = ContestEntryForm(contest: try sweepstakes(), sideID: "all")
        XCTAssertNil(form.rst, "Sweepstakes sends no report")
        XCTAssertEqual(form.serial?.id, "serial")
        XCTAssertEqual(form.fields.map(\.id), ["prec", "check", "section"])
        XCTAssertEqual(form.all.map(\.id), ["serial", "prec", "check", "section"])
        XCTAssertEqual(form.fields.map(\.label), ["Prec", "Check", "Section"])
        XCTAssertEqual(form.fields.map(\.shortLabel), ["Prec", "Check", "Sec"])
        XCTAssertTrue(form.hasExchange)
    }

    func testAReportOnlyContestHasNoExchange() throws {
        let c = try contest(sides: oneSide, exchange: [ExchangeElement(id: "rst", kind: .rst, sentBy: ["all": .init()])])
        let form = ContestEntryForm(contest: c, sideID: "all")
        XCTAssertEqual(form.rst?.id, "rst")
        XCTAssertFalse(form.hasExchange, "POTA's row keeps its own path")
    }

    func testEachSideSeesOnlyWhatTheSidesItMayWorkSend() throws {
        let c = try dxContest()
        XCTAssertEqual(ContestEntryForm(contest: c, sideID: "na").all.map(\.id), ["rst", "power"])
        XCTAssertEqual(ContestEntryForm(contest: c, sideID: "dx").all.map(\.id), ["rst", "qth"])
    }

    func testAnUnknownSideResolvesToTheContestsLastSide() throws {
        XCTAssertEqual(ContestEntryForm(contest: try dxContest(), sideID: "outside").side, "dx")
    }

    // MARK: The worked side decides which fields are asked for

    func testSpaceStopsAtWhatTheWorkedSideSends() throws {
        let form = ContestEntryForm(contest: try mixedContest(), sideID: "na")
        XCTAssertEqual(form.workedSide(call: "K1ABC"), "na")
        XCTAssertEqual(form.workedSide(call: "DL1AA"), "dx")
        XCTAssertNil(form.workedSide(call: ""))
        XCTAssertEqual(form.spaceStops(workedSide: "na"), ["qth"])
        XCTAssertEqual(form.spaceStops(workedSide: "dx"), ["serial"])
        XCTAssertEqual(form.spaceStops(workedSide: nil), ["serial", "qth"], "no side known: every field is a candidate")
        XCTAssertEqual(form.nextSpaceStop(after: nil, workedSide: "na"), "qth")
        XCTAssertNil(form.nextSpaceStop(after: "qth", workedSide: "na"), "back to the call")
        XCTAssertEqual(form.nextSpaceStop(after: "rst", workedSide: "na"), "qth", "from a field outside the cycle")
    }

    func testSpaceWalksTheReportsOnlyWhereTheContestSaysSo() throws {
        let walks = ContestEntryForm(contest: try mixedContest(entryRow: .init(reportsInSpaceCycle: true)), sideID: "na")
        XCTAssertEqual(walks.spaceStops(workedSide: "na"), ["rst", "qth"])
    }

    func testSpaceCyclesEveryRequiredFieldOfASweepstakesExchange() throws {
        let form = ContestEntryForm(contest: try sweepstakes(), sideID: "all")
        XCTAssertEqual(form.spaceStops(workedSide: "all"), ["serial", "prec", "check", "section"])
        XCTAssertEqual(form.nextSpaceStop(after: "prec", workedSide: "all"), "check")
        XCTAssertNil(form.nextSpaceStop(after: "section", workedSide: "all"))
    }

    // MARK: Reading

    func testAnEmptyCallIsIdleHoweverMuchIsTyped() throws {
        let form = ContestEntryForm(contest: try mixedContest(), sideID: "na")
        XCTAssertEqual(form.read(call: "", values: ["qth": "TX"]).status, .idle)
    }

    func testARequiredFieldOfTheWorkedSideHoldsTheRowIdleUntilCopied() throws {
        let form = ContestEntryForm(contest: try mixedContest(), sideID: "na")
        let waiting = form.read(call: "K1ABC", values: ["rst": "599"])
        XCTAssertEqual(waiting.missing, ["qth"])
        XCTAssertEqual(waiting.status, .idle)
        let copied = form.read(call: "K1ABC", values: ["rst": "599", "qth": "ct"])
        XCTAssertEqual(copied.status, .valid)
        XCTAssertEqual(copied.rcvd, ["rst": "599", "qth": "CT"])
        XCTAssertTrue(copied.creditable)
    }

    func testANumberNeverHoldsTheRow() throws {
        // The owner's rule, 2026-12-06: the row accepts a contact without a
        // received number. A DX station here sends nothing else.
        let form = ContestEntryForm(contest: try mixedContest(), sideID: "na")
        let reading = form.read(call: "DL1AA", values: [:])
        XCTAssertEqual(reading.missing, [])
        XCTAssertEqual(reading.status, .valid)
        XCTAssertEqual(form.read(call: "DL1AA", values: ["serial": "007"]).rcvd, ["serial": "7"])
    }

    func testAnUnreadableFieldIsInvalidInTheValidatorsWords() throws {
        let form = ContestEntryForm(contest: try sweepstakes(), sideID: "all")
        let reading = form.read(call: "W1AW", values: ["serial": "12", "prec": "A", "check": "7", "section": "CT"])
        XCTAssertEqual(reading.status, .invalid("A check is two digits."))
        XCTAssertEqual(reading.failure(for: "check"), "A check is two digits.")
        XCTAssertNil(reading.failure(for: "prec"))
        XCTAssertEqual(reading.rcvd, ["serial": "12", "prec": "A", "section": "CT"], "the unreadable field is not stored")

        let bad = form.read(call: "W1AW", values: ["prec": "X"])
        XCTAssertEqual(bad.failure(for: "prec"), "Precedence is one of Q A B U M S.")
    }

    func testACompleteSweepstakesExchangeIsValid() throws {
        let form = ContestEntryForm(contest: try sweepstakes(), sideID: "all")
        let reading = form.read(call: "W1AW", values: ["serial": "12", "prec": "a", "check": "38", "section": "ct"])
        XCTAssertEqual(reading.status, .valid)
        XCTAssertEqual(reading.rcvd, ["serial": "12", "prec": "A", "check": "38", "section": "CT"])
        let short = form.read(call: "W1AW", values: ["serial": "12", "prec": "A", "section": "CT"])
        XCTAssertEqual(short.missing, ["check"])
        XCTAssertEqual(short.status, .idle)
    }

    func testAStationOnASideThatEarnsNothingStillLogs() throws {
        // W/VE working W/VE in a DX contest: nothing to copy from him that
        // this entrant has a field for, and no credit — but it happened.
        let form = ContestEntryForm(contest: try dxContest(), sideID: "na")
        let reading = form.read(call: "K1ABC", values: [:])
        XCTAssertEqual(reading.workedSide, "na")
        XCTAssertFalse(reading.creditable)
        XCTAssertEqual(reading.missing, [])
        XCTAssertEqual(reading.status, .valid)
        XCTAssertEqual(form.spaceStops(workedSide: "na"), [])

        let dx = form.read(call: "DL1AA", values: [:])
        XCTAssertTrue(dx.creditable)
        XCTAssertEqual(dx.missing, ["power"])
    }

    func testReceivedFillsTheDefaultReportOnlyWhereOneIsExchanged() throws {
        let mixed = ContestEntryForm(contest: try mixedContest(), sideID: "na")
        XCTAssertEqual(mixed.received(mixed.read(call: "K1ABC", values: ["qth": "CT"]), defaultRST: "59"),
                       ["rst": "59", "qth": "CT"])
        XCTAssertEqual(mixed.received(mixed.read(call: "K1ABC", values: ["rst": "5nn", "qth": "CT"]), defaultRST: "599"),
                       ["rst": "599", "qth": "CT"], "cut numbers fold back")
        let ss = ContestEntryForm(contest: try sweepstakes(), sideID: "all")
        XCTAssertNil(ss.received(ss.read(call: "W1AW", values: [:]), defaultRST: "599")["rst"])
    }

    // MARK: Sent

    func testSentStampsTheReportTheNumberAndEverySetupValue() throws {
        let c = try sweepstakes()
        let form = ContestEntryForm(contest: c, sideID: "all")
        let low = log(c, side: "all", sent: ["check": ["71"], "section": ["tx"]], power: .low)
        XCTAssertEqual(form.sent(log: low, rst: "599", serial: 14),
                       ["serial": "14", "prec": "A", "check": "71", "section": "TX"],
                       "no report in the exchange, the precedence from the category, the call echo not stored")
        XCTAssertTrue(form.sendsSerial)

        let qrp = log(c, side: "all", sent: ["check": ["71"], "section": ["TX"]], power: .qrp)
        XCTAssertEqual(form.sent(log: qrp, rst: "599", serial: 1)["prec"], "Q")
        let school = log(c, side: "all", sent: ["prec": ["s"], "check": ["71"], "section": ["TX"]], power: .low)
        XCTAssertEqual(form.sent(log: school, rst: "599", serial: 1)["prec"], "S", "a value set in Setup wins over the derived one")
    }

    func testSentCarriesOnlyWhatThisSideSends() throws {
        let c = try dxContest()
        let na = ContestEntryForm(contest: c, sideID: "na")
        XCTAssertEqual(na.sent(log: log(c, side: "na", sent: ["qth": ["TX"]]), rst: "59", serial: nil), ["rst": "59", "qth": "TX"])
        XCTAssertFalse(na.sendsSerial)
        let dx = ContestEntryForm(contest: c, sideID: "dx")
        XCTAssertEqual(dx.sent(log: log(c, call: "DL1QPL", side: "dx", sent: ["power": ["100"]]), rst: "599", serial: nil),
                       ["rst": "599", "power": "100"])
    }

    func testMissingSentNamesWhatSetupStillNeeds() throws {
        let c = try sweepstakes()
        let form = ContestEntryForm(contest: c, sideID: "all")
        XCTAssertEqual(form.missingSent(log: log(c, side: "all")), ["Check", "Section"], "the precedence is derived")
        XCTAssertEqual(form.missingSent(log: log(c, side: "all", sent: ["check": ["71"], "section": ["TX"]])), [])
        XCTAssertEqual(ContestEntryForm.setupElements(contest: c, side: "all").map(\.id), ["prec", "check", "section"])
    }

    func testASentTokenMustComeFromTheSetsThisSideSends() throws {
        let c = try dxContest()
        let qth = try XCTUnwrap(c.exchange.first { $0.id == "qth" })
        XCTAssertEqual(try ContestEntryForm.validateSent(" tx ", element: qth, contest: c, side: "na").get(), "TX")
        XCTAssertEqual(try ContestEntryForm.validateSent("on", element: qth, contest: c, side: "na").get(), "ON")
        guard case .failure(.invalid("ZZ", _, let hint)) = ContestEntryForm.validateSent("ZZ", element: qth, contest: c, side: "na") else {
            return XCTFail("ZZ is in neither set")
        }
        XCTAssertEqual(hint, "state or province")
        guard case .failure(.empty) = ContestEntryForm.validateSent("  ", element: qth, contest: c, side: "na") else {
            return XCTFail("empty is its own failure")
        }
        let power = try XCTUnwrap(c.exchange.first { $0.id == "power" })
        XCTAssertEqual(try ContestEntryForm.validateSent("kw", element: power, contest: c, side: "dx").get(), "KW")
        XCTAssertThrowsError(try ContestEntryForm.validateSent("lots", element: power, contest: c, side: "dx").get())
    }

    // MARK: Messages

    func testTheExchangeMacroIsEverySetupElementInSendOrder() throws {
        let ss = try sweepstakes()
        let form = ContestEntryForm(contest: ss, sideID: "all")
        XCTAssertEqual(form.exchangeMacro(log: log(ss, call: "ke5cw", side: "all", sent: ["check": ["71"], "section": ["TX"]], power: .low)),
                       "A KE5CW 71 TX")
        XCTAssertEqual(form.sentTemplate, "{SERIAL} {EXCH}")

        let dx = try dxContest()
        XCTAssertEqual(ContestEntryForm(contest: dx, sideID: "na").sentTemplate, "{RST} {EXCH}")
        XCTAssertEqual(ContestEntryForm(contest: dx, sideID: "na").exchangeMacro(log: log(dx, side: "na", sent: ["qth": ["TX"]])), "TX")

        let mixed = try mixedContest()
        XCTAssertEqual(ContestEntryForm(contest: mixed, sideID: "dx").sentTemplate, "{RST} {SERIAL}")
        XCTAssertEqual(ContestEntryForm(contest: mixed, sideID: "dx").exchangeMacro(log: log(mixed, side: "dx")), "")
    }

    func testDefaultMessagesSendWhatTheEntrantsSideSends() throws {
        let ss = MessageSets.defaults(for: try sweepstakes(), sideID: "all")
        XCTAssertEqual(ss.run[1], "{CALL} {SERIAL} {EXCH}")
        XCTAssertEqual(ss.searchPounce[1], "{SERIAL} {EXCH}")
        XCTAssertEqual(ss.searchPounce[6], "R {SERIAL} {EXCH}")

        let mixed = try mixedContest()
        XCTAssertEqual(MessageSets.defaults(for: mixed, sideID: "na").run[1], "{CALL} {RST} {EXCH}")
        XCTAssertEqual(MessageSets.defaults(for: mixed, sideID: "dx").run[1], "{CALL} {RST} {SERIAL}")

        // A report-only contest derives exactly as it did with no side.
        let report = try contest(sides: oneSide, exchange: [ExchangeElement(id: "rst", kind: .rst, sentBy: ["all": .init()])])
        XCTAssertEqual(MessageSets.defaults(for: report, sideID: "all"), MessageSets.defaults(for: report))
    }

    // MARK: The entrant's side

    func testTheDefaultSideComesFromTheCallsign() throws {
        let c = try dxContest()
        XCTAssertEqual(ContestEntryForm.defaultSide(contest: c, callsign: "ke5cw"), "na")
        XCTAssertEqual(ContestEntryForm.defaultSide(contest: c, callsign: "VE3ABC"), "na")
        XCTAssertEqual(ContestEntryForm.defaultSide(contest: c, callsign: "DL1QPL"), "dx")
        XCTAssertEqual(ContestEntryForm.defaultSide(contest: c, callsign: ""), "dx", "no call: the catch-all side")
        XCTAssertEqual(ContestEntryForm.defaultSide(contest: try sweepstakes(), callsign: "KE5CW"), "all")
    }
}
