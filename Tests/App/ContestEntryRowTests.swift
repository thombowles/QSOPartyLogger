import AppKit
import SwiftUI
import XCTest
@testable import QSOPartyLogger

/// The entry row of a contest that is its own exchange spec, driven through
/// the real flow: which fields the row has, where Space goes, what the row
/// reads as, and what a Return writes into the log and puts on the air.
///
/// Every contest here is built in the test and handed to the flow through
/// `EntryFlow.contestResolver` — the five shapes are the ARRL ones (a paired
/// DX contest, an everyone-works-everyone contest whose sides send different
/// things, a contest one side of which sends a report and nothing else, a
/// Sweepstakes exchange, a Field Day exchange), but no bundled contest is
/// read, so no sponsor's rules are pinned here.
@MainActor
final class ContestEntryRowTests: XCTestCase {

    // MARK: Contests

    /// North America by continent, everyone else after it — sides the CTY
    /// table decides from a callsign.
    let twoSides = [
        Side(id: "na", label: "W/VE", predicate: .init(kind: .continentIn, continents: ["NA"]),
             workedPredicate: .init(kind: .continentIn, continents: ["NA"])),
        Side(id: "dx", label: "DX", predicate: .always, workedPredicate: .always),
    ]
    let oneSide = [Side(id: "all", label: "Everyone", predicate: .always, workedPredicate: .always)]

    func contest(id: String, sides: [Side], exchange: [ExchangeElement], multipliers: [MultiplierClass] = [],
                 pairing: [String: [String]]? = nil, entryRow: EntryRowTraits = .none) throws -> ContestDefinition {
        let c = ContestDefinition(
            id: id, name: id, family: .dx, bands: [.m20, .m40], modeClasses: [.cw, .phone],
            sides: sides, exchange: exchange, multipliers: multipliers, points: [PointRule(points: 1)],
            dupe: DupeRule(scope: .band), pairing: pairing,
            cabrillo: CabrilloSpec(contest: "T", location: .state), entryRow: entryRow)
        try c.validate()
        return c
    }

    /// The ARRL DX shape: W/VE send a state or province and work only DX;
    /// DX sends its power and works only W/VE.
    func dxContest() throws -> ContestDefinition {
        try contest(id: "t-dx", sides: twoSides, exchange: [
            ExchangeElement(id: "rst", kind: .rst, sentBy: ["na": .init(), "dx": .init()]),
            ExchangeElement(id: "qth", kind: .token, label: "State/Prov",
                            sentBy: ["na": .init(sets: ["usStates", "provinces"])], fixed: true),
            ExchangeElement(id: "power", kind: .power, sentBy: ["dx": .init()], fixed: true),
        ], pairing: ["na": ["dx"], "dx": ["na"]])
    }

    /// The 10-Meter shape: everyone works everyone; W/VE send a state or
    /// province, DX a number.
    func tenMeter(entryRow: EntryRowTraits = .none) throws -> ContestDefinition {
        try contest(id: "t-10m", sides: twoSides, exchange: [
            ExchangeElement(id: "rst", kind: .rst, sentBy: ["na": .init(), "dx": .init()]),
            ExchangeElement(id: "serial", kind: .serial, sentBy: ["dx": .init()]),
            ExchangeElement(id: "qth", kind: .token, label: "State/Prov",
                            sentBy: ["na": .init(sets: ["usStates", "provinces"])], fixed: true),
        ], entryRow: entryRow)
    }

    /// The 160-Meter shape: W/VE send a section, DX a report and no more.
    func oneSixty() throws -> ContestDefinition {
        try contest(id: "t-160", sides: twoSides, exchange: [
            ExchangeElement(id: "rst", kind: .rst, sentBy: ["na": .init(), "dx": .init()]),
            ExchangeElement(id: "section", kind: .token, label: "Section", shortLabel: "Sec",
                            sentBy: ["na": .init(sets: ["sections"])], fixed: true),
        ])
    }

    /// The Sweepstakes shape: number, precedence, the call, check, section —
    /// and no report at all. Sections are the multiplier.
    func sweepstakes() throws -> ContestDefinition {
        try contest(id: "t-ss", sides: oneSide, exchange: [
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
                            sentBy: ["all": .init(sets: ["sections"])], fixed: true),
        ], multipliers: [
            MultiplierClass(id: "section", term: "section",
                            resolvers: [Resolver(kind: .receivedToken, element: "section", set: "sections")],
                            counting: ["all": .once], roster: "sections"),
        ])
    }

    /// The Field Day shape: a class and a section — no report, no number.
    func fieldDay() throws -> ContestDefinition {
        try contest(id: "t-fd", sides: oneSide, exchange: [
            ExchangeElement(id: "class", kind: .classToken, sentBy: ["all": .init()], fixed: true,
                            letters: ["A", "B", "C", "D", "E", "F", "H", "I", "O", "M"]),
            ExchangeElement(id: "section", kind: .token, label: "Section", shortLabel: "Sec",
                            sentBy: ["all": .init(sets: ["sections"])], fixed: true),
        ])
    }

    // MARK: Fixtures

    /// A log of `contest`, entered on `side`, as it stands after Contest
    /// Setup — and the flow over it, resolving the id to the test's contest.
    func flow(_ contest: ContestDefinition, side: String, call: String = "KE5CW",
              sent: [String: [String]] = [:], power: StationProfile.CategoryPower = .high,
              mode: OperatingMode = .searchPounce) -> (EntryFlow, LogDocument) {
        let doc = LogDocument()
        var station = StationProfile(callsign: call)
        station.categoryPower = power
        doc.updateStation(station, location: .outOfState(location: ""), partyID: contest.id, undoManager: nil)
        doc.log.sideID = side
        doc.log.sentExchange = sent
        doc.log.messages = MessageSets.defaults(for: contest, sideID: side)
        doc.log.operatingMode = mode
        let flow = EntryFlow(document: doc)
        flow.contestResolver = { $0 == contest.id ? contest : nil }
        XCTAssertNil(flow.party, "\(contest.id) must resolve to no PartyDefinition")
        return (flow, doc)
    }

    func context(cursor: ESM.Cursor = .exchange, esm: Bool = false, connected: Bool = false,
                 modeClass: ModeClass = .cw) -> EntryFlow.Context {
        EntryFlow.Context(
            band: .m20, modeClass: modeClass, rawMode: modeClass == .cw ? "CW" : "SSB", freqKHz: 14_042,
            radioConnected: connected, cursor: cursor, keying: KeyingSettings(esmEnabled: esm))
    }

    /// Types a contact into the row the way the operator would, and
    /// revalidates the way the view's `onChange` does.
    func type(_ flow: EntryFlow, call: String, _ elements: [String: String] = [:], number: String = "") {
        flow.entry.callTyped = call
        flow.callChanged(context())
        flow.entry.serialRcvd = number
        for (id, text) in elements { flow.entry.setElementValue(text, for: id) }
        flow.revalidate(context())
    }

    func logged(_ flow: EntryFlow, file: StaticString = #filePath, line: UInt = #line) throws -> QSO {
        let outcome = flow.logContact(context(), undoManager: nil)
        guard case .logged(let rows, _) = outcome else {
            XCTFail("expected .logged, got \(outcome)", file: file, line: line)
            throw XCTSkip("nothing logged")
        }
        XCTAssertEqual(rows.count, 1, "one contact, one row", file: file, line: line)
        return try XCTUnwrap(rows.first, file: file, line: line)
    }

    func layout(_ flow: EntryFlow, activation: Bool = false) -> EntryLayout {
        EntryLayout(party: flow.party, contest: flow.standaloneContest, form: flow.contestForm,
                    isActivation: activation)
    }

    // MARK: POTA and a special event keep their row

    func testAReportOnlyContestNeverTakesTheContestPath() throws {
        for id in ["pota", "specialevent"] {
            let doc = LogDocument()
            doc.updateStation(StationProfile(callsign: "KE5CW"), location: .outOfState(location: ""),
                              partyID: id, undoManager: nil)
            let flow = EntryFlow(document: doc)
            let contest = try XCTUnwrap(flow.standaloneContest, id)
            XCTAssertNil(flow.contestForm, "\(id): a report is not an exchange")
            XCTAssertEqual(layout(flow), EntryLayout(party: nil, contest: contest, isActivation: false), id)
            XCTAssertNil(layout(flow).contestRow, id)
            XCTAssertNil(flow.nextSerialIfUsed, id)

            flow.entry.callTyped = "W1AW"
            flow.callChanged(context())
            XCTAssertEqual(flow.entry.exchangeStatus, .idle, "\(id): nothing to parse, as before")
            XCTAssertNil(flow.contestReading, id)
            XCTAssertNil(flow.creditNotice, id)
            XCTAssertNil(flow.setupNotice, id)
            let row = try logged(flow)
            XCTAssertEqual(row.sent, ["rst": "599"], id)
            XCTAssertEqual(row.rcvd, ["rst": "599"], id)
            XCTAssertEqual(EntryBar.Field.call.next(layout: layout(flow)), .rstSent, "\(id): Space as it was")
        }
    }

    func testAPartyNeverTakesTheContestPath() {
        let doc = LogDocument()
        doc.updateStation(StationProfile(callsign: "KE5CW"), location: .outOfState(location: "TX"),
                          partyID: "cqp", undoManager: nil)
        let flow = EntryFlow(document: doc)
        XCTAssertNotNil(flow.party)
        XCTAssertNil(flow.contestForm)
        XCTAssertNil(layout(flow).contestRow)
        XCTAssertEqual(flow.nextSerialIfUsed, 1, "CQP's number, by the party's own flag")
    }

    // MARK: The fields each shape shows

    func testADXContestShowsWhatTheOtherSideSends() throws {
        let c = try dxContest()
        let na = layout(flow(c, side: "na").0)
        XCTAssertTrue(na.showsRST)
        XCTAssertNil(na.contestRow?.serialSentLabel)
        XCTAssertNil(na.contestRow?.serial)
        XCTAssertEqual(na.contestRow?.fields.map(\.id), ["power"])
        XCTAssertEqual(na.contestRow?.fields.map(\.label), ["Power"])

        let dx = layout(flow(c, side: "dx", call: "DL1QPL").0)
        XCTAssertEqual(dx.contestRow?.fields.map(\.label), ["State/Prov"])
    }

    func testTheTenMeterRowHasANumberAndAStateWhicheverSideIsEntered() throws {
        let c = try tenMeter()
        let na = layout(flow(c, side: "na").0)
        XCTAssertTrue(na.showsRST)
        XCTAssertNil(na.contestRow?.serialSentLabel, "W/VE send no number")
        XCTAssertEqual(na.contestRow?.serial?.id, "serial")
        XCTAssertEqual(na.contestRow?.serialRcvdLabel, "Nr", "the only number in the row needs no direction")
        XCTAssertEqual(na.contestRow?.fields.map(\.id), ["qth"])

        let dx = layout(flow(c, side: "dx", call: "DL1QPL").0)
        XCTAssertEqual(dx.contestRow?.serialSentLabel, "Nr S")
        XCTAssertEqual(dx.contestRow?.serialRcvdLabel, "Nr R")
        XCTAssertEqual(dx.contestRow?.fields.map(\.id), ["qth"])
    }

    func testSweepstakesHasNoReportAndFieldDayNoNumberEither() throws {
        let ss = layout(flow(try sweepstakes(), side: "all").0)
        XCTAssertFalse(ss.showsRST, "Sweepstakes exchanges no report")
        XCTAssertEqual(ss.contestRow?.serialSentLabel, "Nr S")
        XCTAssertEqual(ss.contestRow?.serial?.id, "serial")
        XCTAssertEqual(ss.contestRow?.fields.map(\.id), ["prec", "check", "section"], "the echoed call has no field")
        XCTAssertEqual(ss.contestRow?.fields.map(\.label), ["Prec", "Check", "Section"])

        let fd = layout(flow(try fieldDay(), side: "all").0)
        XCTAssertFalse(fd.showsRST)
        XCTAssertNil(fd.contestRow?.serialSentLabel)
        XCTAssertNil(fd.contestRow?.serial)
        XCTAssertEqual(fd.contestRow?.fields.map(\.id), ["class", "section"])

        let top = layout(flow(try oneSixty(), side: "na").0)
        XCTAssertTrue(top.showsRST)
        XCTAssertEqual(top.contestRow?.fields.map(\.id), ["section"])
    }

    /// The party's own number, name, location and member fields are off for
    /// every such contest — an element is drawn once, as itself.
    func testNoElementIsDrawnTwice() throws {
        for (c, side) in [(try dxContest(), "na"), (try tenMeter(), "dx"), (try oneSixty(), "na"),
                          (try sweepstakes(), "all"), (try fieldDay(), "all")] {
            let l = layout(flow(c, side: side).0)
            XCTAssertFalse(l.showsSerial, c.id)
            XCTAssertFalse(l.showsName, c.id)
            XCTAssertFalse(l.showsLocation, c.id)
            XCTAssertNil(l.member, c.id)
            XCTAssertFalse(l.showsTheirPark, c.id)
            XCTAssertFalse(l.showsTheirState, c.id)
            XCTAssertFalse(l.showsNotes, c.id)
        }
        // An activation still gets its park field, as in a party.
        XCTAssertTrue(layout(flow(try fieldDay(), side: "all").0, activation: true).showsTheirPark)
    }

    func testFieldsAreSizedFromTheirColumns() throws {
        let form = ContestEntryForm(contest: try sweepstakes(), sideID: "all")
        let widths = form.all.map { EntryLayout.fieldWidth(columns: $0.columns) }
        XCTAssertEqual(widths, [67, 44, 49, 76], "number, precedence, check, section")
        XCTAssertEqual(EntryLayout.fieldWidth(columns: 1), 44, "never narrower than its label")
    }

    // MARK: The row in a narrow window

    private struct RowHost: View {
        let form: ContestEntryForm
        var setupNotice: String? = nil
        @State private var entry = EntryState()
        @FocusState private var focus: EntryBar.Field?
        var body: some View {
            EntryBar(entry: entry, party: nil,
                     layout: EntryLayout(party: nil, contest: form.contest, form: form, isActivation: false),
                     form: form, setupNotice: setupNotice, onLog: {}, focus: $focus)
        }
    }

    private func size<V: View>(of view: V, atWidth width: CGFloat) -> CGSize {
        NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 10_000))
    }

    /// The pane's floor is 560 points, 24 of them padding (`WindowSizeTests`).
    /// A DX row — call, two reports, one field — is one line there; the
    /// widest row, Sweepstakes', is one line where it fits and folds below
    /// that, never wider than the pane.
    func testTheRowFitsThePaneFloor() throws {
        let floor: CGFloat = 560 - 24
        let dx = RowHost(form: ContestEntryForm(contest: try dxContest(), sideID: "na"))
        XCTAssertEqual(size(of: dx, atWidth: floor).height, size(of: dx, atWidth: 10_000).height)

        let ss = RowHost(form: ContestEntryForm(contest: try sweepstakes(), sideID: "all"))
        let oneLine = size(of: ss, atWidth: 10_000).height
        XCTAssertEqual(size(of: ss, atWidth: 800).height, oneLine)
        XCTAssertLessThanOrEqual(size(of: ss, atWidth: floor).width, floor)
        XCTAssertGreaterThan(size(of: ss, atWidth: 300).height, oneLine, "and folds where it must")
        XCTAssertLessThan(NSHostingController(rootView: ss).sizeThatFits(in: .zero).width, 320)

        // The Setup notice wraps under the row rather than widening it.
        let noticed = RowHost(form: ss.form, setupNotice: String(repeating: "Contest Setup still needs your Check. ", count: 6))
        XCTAssertLessThanOrEqual(size(of: noticed, atWidth: floor).width, floor)
    }

    // MARK: Space

    func testSpaceGoesToWhatTheCallsSideSends() throws {
        let (flow, _) = flow(try tenMeter(), side: "na")
        let form = try XCTUnwrap(flow.contestForm)
        let l = layout(flow)
        func worked(_ call: String) -> String? { form.read(call: call, values: [:]).workedSide }
        typealias F = EntryBar.Field

        // A W/VE call: straight to the state, and home.
        XCTAssertEqual(F.call.next(form: form, workedSide: worked("K1ABC"), layout: l), .element("qth"))
        XCTAssertEqual(F.element("qth").next(form: form, workedSide: worked("K1ABC"), layout: l), .call)
        // A DX call: the number, and home.
        XCTAssertEqual(F.call.next(form: form, workedSide: worked("DL1AA"), layout: l), .element("serial"))
        XCTAssertEqual(F.element("serial").next(form: form, workedSide: worked("DL1AA"), layout: l), .call)
        // No call yet: every field is a candidate, in send order.
        XCTAssertEqual(F.call.next(form: form, workedSide: nil, layout: l), .element("serial"))
        XCTAssertEqual(F.element("serial").next(form: form, workedSide: nil, layout: l), .element("qth"))
        // From a report, on to the exchange — the reports themselves are
        // skipped from the call, as in a party.
        XCTAssertEqual(F.rstSent.next(form: form, workedSide: worked("K1ABC"), layout: l), .rstRcvd)
        XCTAssertEqual(F.rstRcvd.next(form: form, workedSide: worked("K1ABC"), layout: l), .element("qth"))
    }

    func testSpaceWalksASweepstakesExchangeAndComesHome() throws {
        let (flow, _) = flow(try sweepstakes(), side: "all")
        let form = try XCTUnwrap(flow.contestForm)
        let l = layout(flow)
        var at = EntryBar.Field.call
        var walked: [EntryBar.Field] = []
        repeat {
            at = at.next(form: form, workedSide: "all", layout: l)
            walked.append(at)
        } while at != .call && walked.count < 10
        XCTAssertEqual(walked, [.element("serial"), .element("prec"), .element("check"), .element("section"), .call])
        XCTAssertEqual(EntryBar.Field.serialSent.next(form: form, workedSide: "all", layout: l), .element("serial"))
    }

    func testSpaceHasNowhereToGoForAStationThatSendsNothing() throws {
        let (flow, _) = flow(try dxContest(), side: "na")
        let form = try XCTUnwrap(flow.contestForm)
        XCTAssertEqual(EntryBar.Field.call.next(form: form, workedSide: "na", layout: layout(flow)), .call)
        XCTAssertEqual(EntryBar.Field.call.next(form: form, workedSide: "dx", layout: layout(flow)), .element("power"))
    }

    func testSpaceWalksTheReportsAndTheAdvisoryTailWhereTheContestAsks() throws {
        let (flow, _) = flow(try tenMeter(entryRow: .init(state: true, reportsInSpaceCycle: true)), side: "na")
        let form = try XCTUnwrap(flow.contestForm)
        let l = layout(flow)
        XCTAssertEqual(EntryBar.Field.call.next(form: form, workedSide: "na", layout: l), .rstSent)
        XCTAssertEqual(EntryBar.Field.rstSent.next(form: form, workedSide: "na", layout: l), .rstRcvd)
        XCTAssertEqual(EntryBar.Field.rstRcvd.next(form: form, workedSide: "na", layout: l), .element("qth"))
        XCTAssertEqual(EntryBar.Field.element("qth").next(form: form, workedSide: "na", layout: l), .theirState)
        XCTAssertEqual(EntryBar.Field.theirState.next(form: form, workedSide: "na", layout: l), .call)
    }

    // MARK: ESM

    func testAnElementFieldIsTheExchangeCursor() {
        for hasExchangeField in [true, false] {
            XCTAssertEqual(EntryBar.Field.element("section").esmCursor(hasExchangeField: hasExchangeField), .exchange)
            XCTAssertEqual(EntryBar.Field.element("serial").esmCursor(hasExchangeField: hasExchangeField), .exchange,
                           "the received number is tagged as an element, so it reads as the exchange too")
        }
        XCTAssertEqual(EntryBar.Field.rstRcvd.esmCursor(hasExchangeField: true), .other)
        XCTAssertEqual(EntryBar.Field.call.esmCursor(hasExchangeField: true), .call)
    }

    func testAnUnreadableFieldAsksForARepeatUnderESM() throws {
        let (flow, doc) = flow(try sweepstakes(), side: "all", sent: ["check": ["71"], "section": ["NTX"]], mode: .run)
        type(flow, call: "W1AW", ["prec": "A", "check": "7", "section": "CT"], number: "12")
        let esm = context(cursor: .exchange, esm: true, connected: true)
        XCTAssertEqual(flow.esmAction(esm), .sendMessage(index: ESM.againIndex))
        guard case .send(let index, _) = flow.returnPressed(esm, undoManager: nil) else {
            return XCTFail("an unreadable check asks him to repeat")
        }
        XCTAssertEqual(index, ESM.againIndex)
        XCTAssertTrue(doc.log.qsos.isEmpty)

        // From the call field Return only ever calls, however complete the row.
        flow.entry.setElementValue("38", for: "check")
        flow.revalidate(esm)
        XCTAssertEqual(flow.esmAction(context(cursor: .call, esm: true, connected: true)), .sendMessage(index: 1))
        XCTAssertEqual(flow.esmAction(esm), .logAndSend(index: 2))
    }

    /// The 2026-07-25 rule on this path too: the number on the air is the
    /// number in the log.
    func testReturnKeysTheNumberItLogs() throws {
        let (flow, doc) = flow(try sweepstakes(), side: "all", sent: ["check": ["71"], "section": ["NTX"]], power: .low)
        XCTAssertEqual(doc.log.messages.searchPounce[1], "{SERIAL} {EXCH}")
        let esm = context(cursor: .exchange, esm: true, connected: true)
        for expected in ["1", "2"] {
            type(flow, call: expected == "1" ? "W1AW" : "K1ABC", ["prec": "A", "check": "38", "section": "CT"], number: "12")
            guard case .logged(let rows, let transmission) = flow.returnPressed(esm, undoManager: nil) else {
                return XCTFail("a complete Sweepstakes exchange logs")
            }
            XCTAssertEqual(rows.first?.sent["serial"], expected)
            XCTAssertEqual(transmission, .cw("\(expected) A KE5CW 71 NTX"))
        }
    }

    // MARK: What the row reads as

    func testADXContestAsksForThePowerAndSaysWhenThereIsNoCredit() throws {
        let (flow, _) = flow(try dxContest(), side: "na", sent: ["qth": ["TX"]])
        type(flow, call: "DL1AA")
        XCTAssertEqual(flow.entry.exchangeStatus, .idle, "his power is still to copy")
        XCTAssertEqual(flow.contestReading?.missing, ["power"])
        XCTAssertNil(flow.creditNotice)

        type(flow, call: "DL1AA", ["power": "100"])
        XCTAssertEqual(flow.entry.exchangeStatus, .valid([]))

        type(flow, call: "DL1AA", ["power": "lots"])
        XCTAssertEqual(flow.entry.exchangeStatus, .invalid("Power is a number, or K/KW."))
        XCTAssertEqual(flow.contestReading?.failure(for: "power"), "Power is a number, or K/KW.")

        flow.clearEntry(context())
        type(flow, call: "K1ABC")
        XCTAssertEqual(flow.entry.exchangeStatus, .valid([]), "it happened, so it logs")
        XCTAssertEqual(flow.creditNotice, "No credit: K1ABC is W/VE — W/VE works DX only")
        let form = try XCTUnwrap(flow.contestForm)
        XCTAssertFalse(form.applies(try XCTUnwrap(form.fields.first), workedSide: flow.contestReading?.workedSide),
                       "the power field is dimmed: a W/VE station sends none")
    }

    func testTheTenMeterRowAsksForWhatTheCallsSideSends() throws {
        let (flow, _) = flow(try tenMeter(), side: "na", sent: ["qth": ["TX"]])
        let form = try XCTUnwrap(flow.contestForm)
        let number = try XCTUnwrap(form.serial), state = try XCTUnwrap(form.fields.first)

        type(flow, call: "K1ABC")
        XCTAssertEqual(flow.entry.exchangeStatus, .idle)
        XCTAssertTrue(form.applies(state, workedSide: flow.contestReading?.workedSide))
        XCTAssertFalse(form.applies(number, workedSide: flow.contestReading?.workedSide), "W/VE send no number")
        type(flow, call: "K1ABC", ["qth": "ct"])
        XCTAssertEqual(flow.entry.exchangeStatus, .valid([]))
        XCTAssertNil(flow.creditNotice)

        flow.clearEntry(context())
        type(flow, call: "DL1AA")
        XCTAssertEqual(flow.entry.exchangeStatus, .valid([]), "a number never holds the row")
        XCTAssertFalse(form.applies(state, workedSide: flow.contestReading?.workedSide), "DX sends no state")
        type(flow, call: "DL1AA", number: "x7")
        guard case .invalid = flow.entry.exchangeStatus else { return XCTFail("x7 is not a number") }
        XCTAssertNotNil(flow.contestReading?.failure(for: "serial"))
    }

    func testAStationThatSendsOnlyAReportIsCompleteAtTheCall() throws {
        let (flow, _) = flow(try oneSixty(), side: "na", sent: ["section": ["NTX"]])
        type(flow, call: "DL1AA")
        XCTAssertEqual(flow.entry.exchangeStatus, .valid([]))
        flow.clearEntry(context())
        type(flow, call: "K1ABC")
        XCTAssertEqual(flow.entry.exchangeStatus, .idle)
        type(flow, call: "K1ABC", ["section": "CT"])
        XCTAssertEqual(flow.entry.exchangeStatus, .valid([]))
        type(flow, call: "K1ABC", ["section": "ZZZ"])
        guard case .invalid = flow.entry.exchangeStatus else { return XCTFail("ZZZ is no section") }
    }

    func testSweepstakesAndFieldDayHoldTheRowUntilEveryRequiredFieldIsCopied() throws {
        let (ss, _) = flow(try sweepstakes(), side: "all", sent: ["check": ["71"], "section": ["NTX"]])
        type(ss, call: "W1AW", ["prec": "A", "section": "CT"], number: "12")
        XCTAssertEqual(ss.entry.exchangeStatus, .idle)
        XCTAssertEqual(ss.contestReading?.missing, ["check"])
        type(ss, call: "W1AW", ["prec": "A", "check": "38", "section": "CT"], number: "12")
        XCTAssertEqual(ss.entry.exchangeStatus, .valid([]))
        type(ss, call: "W1AW", ["prec": "X", "check": "38", "section": "CT"], number: "12")
        XCTAssertEqual(ss.entry.exchangeStatus, .invalid("Precedence is one of Q A B U M S."))

        let (fd, _) = flow(try fieldDay(), side: "all", sent: ["class": ["1D"], "section": ["NTX"]])
        type(fd, call: "W1AW", ["class": "3a"])
        XCTAssertEqual(fd.entry.exchangeStatus, .idle)
        type(fd, call: "W1AW", ["class": "3a", "section": "ct"])
        XCTAssertEqual(fd.entry.exchangeStatus, .valid([]))
        type(fd, call: "W1AW", ["class": "3Z", "section": "CT"])
        guard case .invalid = fd.entry.exchangeStatus else { return XCTFail("3Z is no class") }
        XCTAssertNotNil(fd.contestReading?.failure(for: "class"))
        XCTAssertNil(fd.contestReading?.failure(for: "section"))
    }

    // MARK: Logging

    func testADXContactStoresWhatEachSideSends() throws {
        let c = try dxContest()
        let (na, naDoc) = flow(c, side: "na", sent: ["qth": ["TX"]])
        type(na, call: "DL1AA", ["power": "kw"])
        let row = try logged(na)
        XCTAssertEqual(row.call, "DL1AA")
        XCTAssertEqual(row.sent, ["rst": "599", "qth": "TX"])
        XCTAssertEqual(row.rcvd, ["rst": "599", "power": "KW"])
        XCTAssertEqual(row.posture, .searchPounce)
        XCTAssertEqual(naDoc.log.qsos, [row])
        XCTAssertTrue(na.entry.call.isEmpty, "the row is cleared for the next contact")
        XCTAssertTrue(na.entry.elementValues.isEmpty)
        XCTAssertEqual(na.entry.exchangeStatus, .idle)

        // A contact that earns nothing still logs — with nothing but reports.
        type(na, call: "K1ABC")
        let zero = try logged(na)
        XCTAssertEqual(zero.rcvd, ["rst": "599"])

        let (dx, _) = flow(c, side: "dx", call: "DL1QPL", sent: ["power": ["100"]])
        dx.entry.rstRcvd = "579"
        type(dx, call: "K1ABC", ["qth": "ct"])
        let other = try logged(dx)
        XCTAssertEqual(other.sent, ["rst": "599", "power": "100"])
        XCTAssertEqual(other.rcvd, ["rst": "579", "qth": "CT"])
    }

    func testATenMeterContactStoresANumberOrAStateByTheSideWorked() throws {
        let c = try tenMeter()
        let (na, _) = flow(c, side: "na", sent: ["qth": ["TX"]])
        type(na, call: "DL1AA", number: "007")
        let first = try logged(na)
        XCTAssertEqual(first.sent, ["rst": "599", "qth": "TX"], "W/VE send no number")
        XCTAssertEqual(first.rcvd, ["rst": "599", "serial": "7"])
        type(na, call: "K1ABC", ["qth": "CT"])
        XCTAssertEqual(try logged(na).rcvd, ["rst": "599", "qth": "CT"])

        // DX sends a number, and it follows the log.
        let (dx, _) = flow(c, side: "dx", call: "DL1QPL")
        XCTAssertEqual(dx.nextSerialIfUsed, 1)
        type(dx, call: "K1ABC", ["qth": "CT"])
        XCTAssertEqual(try logged(dx).sent, ["rst": "599", "serial": "1"])
        XCTAssertEqual(dx.entry.serialSent, "2")
        type(dx, call: "JA1ABC", number: "44")
        let second = try logged(dx)
        XCTAssertEqual(second.sent, ["rst": "599", "serial": "2"])
        XCTAssertEqual(second.rcvd, ["rst": "599", "serial": "44"])
        XCTAssertNil(na.nextSerialIfUsed, "and the W/VE side has none to show")
    }

    func testAOneSixtyContactStoresTheSectionOnlyWhereOneIsSent() throws {
        let (flow, _) = flow(try oneSixty(), side: "na", sent: ["section": ["NTX"]])
        type(flow, call: "DL1AA")
        let dx = try logged(flow)
        XCTAssertEqual(dx.sent, ["rst": "599", "section": "NTX"])
        XCTAssertEqual(dx.rcvd, ["rst": "599"])
        type(flow, call: "K1ABC", ["section": "ct"])
        XCTAssertEqual(try logged(flow).rcvd, ["rst": "599", "section": "CT"])
    }

    func testASweepstakesContactHasNoReportAndADerivedPrecedence() throws {
        let (flow, doc) = flow(try sweepstakes(), side: "all", sent: ["check": ["71"], "section": ["NTX"]], power: .low)
        XCTAssertEqual(flow.entry.serialSent, "1")
        type(flow, call: "W1AW", ["prec": "b", "check": "38", "section": "ct"], number: "12")
        let first = try logged(flow)
        XCTAssertEqual(first.sent, ["serial": "1", "prec": "A", "check": "71", "section": "NTX"],
                       "low power is precedence A, and the echoed call is not stored")
        XCTAssertEqual(first.rcvd, ["serial": "12", "prec": "B", "check": "38", "section": "CT"])
        XCTAssertNil(first.sent["rst"])
        XCTAssertNil(first.rcvd["rst"])

        // The number advances with the log, and a typed one is recorded as
        // it went out — then the row is back on the log's numbering.
        XCTAssertEqual(flow.entry.serialSent, "2")
        flow.entry.serialSent = "9"
        type(flow, call: "K1ABC", ["prec": "A", "check": "60", "section": "ME"], number: "3")
        XCTAssertEqual(try logged(flow).sent["serial"], "9")
        XCTAssertEqual(flow.entry.serialSent, "10")
        XCTAssertEqual(doc.log.qsos.count, 2)
    }

    func testAFieldDayContactIsAClassAndASectionEachWay() throws {
        let (flow, _) = flow(try fieldDay(), side: "all", sent: ["class": ["1d"], "section": ["ntx"]], mode: .run)
        type(flow, call: "W1AW", ["class": "3a", "section": "ct"])
        let row = try logged(flow)
        XCTAssertEqual(row.sent, ["class": "1D", "section": "NTX"])
        XCTAssertEqual(row.rcvd, ["class": "3A", "section": "CT"])
        XCTAssertEqual(row.posture, .run)
        XCTAssertNil(flow.nextSerialIfUsed)
    }

    /// The park, the note and the callbook stamp ride a contest row exactly
    /// as they ride a POTA one.
    func testAContestRowKeepsItsParksAndItsNote() throws {
        let (flow, doc) = flow(try fieldDay(), side: "all", sent: ["class": ["1B"], "section": ["NTX"]])
        doc.log.myPotaRefs = ["US-1111"]
        type(flow, call: "W1AW", ["class": "1B", "section": "CT"])
        flow.entry.theirParkTyped = "3315"
        flow.entry.notesTyped = "  battery, park to park  "
        let row = try logged(flow)
        XCTAssertEqual(row.myPotaRefs, ["US-1111"])
        XCTAssertEqual(row.theirPotaRefs, ["US-3315"])
        XCTAssertEqual(row.notes, "battery, park to park")
        XCTAssertNil(row.callbook, "no stamp unless the contest asks for one")

        type(flow, call: "K1ABC", ["class": "1B", "section": "CT"])
        flow.entry.theirParkTyped = "USA-33"
        guard case .nothing = flow.logContact(context(), undoManager: nil) else {
            return XCTFail("an unparseable park refuses to log here too")
        }
    }

    // MARK: What refuses to log

    func testAnUnreadableOrIncompleteRowDoesNotLog() throws {
        let (flow, doc) = flow(try sweepstakes(), side: "all", sent: ["check": ["71"], "section": ["NTX"]])
        type(flow, call: "W1AW", ["prec": "A", "check": "7", "section": "CT"], number: "12")
        guard case .nothing = flow.logContact(context(), undoManager: nil) else {
            return XCTFail("a one-digit check is not a check")
        }
        XCTAssertEqual(flow.entry.elementValue("check"), "7", "and the row keeps what was typed")

        type(flow, call: "W1AW", ["prec": "A", "check": "", "section": "CT"], number: "12")
        guard case .nothing = flow.logContact(context(), undoManager: nil) else {
            return XCTFail("a missing check holds the row")
        }
        flow.entry.callTyped = ""
        flow.entry.setElementValue("38", for: "check")
        guard case .nothing = flow.logContact(context(), undoManager: nil) else {
            return XCTFail("no call, no contact")
        }
        XCTAssertTrue(doc.log.qsos.isEmpty)
    }

    /// The other path into the log asks for an operator too.
    func testAContestRowOnANetworkWaitsForAnOperator() throws {
        let (flow, doc) = flow(try sweepstakes(), side: "all", power: .low)
        doc.log.sentExchange = ["check": ["71"], "section": ["NTX"]]
        flow.needsOperator = { doc.operatorOnDuty == nil }
        type(flow, call: "W1AW", ["prec": "A", "check": "38", "section": "CT"], number: "12")
        XCTAssertEqual(flow.logContact(context(), undoManager: nil), .needsOperator)
        XCTAssertTrue(doc.log.qsos.isEmpty)
        XCTAssertEqual(flow.entry.callNormalized, "W1AW")
        doc.signOn("W0BH")
        guard case .logged = flow.logContact(context(), undoManager: nil) else { return XCTFail("not logged") }
        XCTAssertEqual(doc.log.qsos.first?.operatorCall, "W0BH")
    }

    func testNothingLogsUntilSetupHoldsWhatThisSideSends() throws {
        let (flow, doc) = flow(try sweepstakes(), side: "all", power: .low)
        XCTAssertEqual(flow.setupNotice,
                       "Contest Setup still needs your Check and Section — nothing logs until it is set. "
                       + "Return on a complete contact opens Setup.")
        type(flow, call: "W1AW", ["prec": "A", "check": "38", "section": "CT"], number: "12")
        XCTAssertEqual(flow.entry.exchangeStatus, .valid([]))
        XCTAssertEqual(flow.logContact(context(), undoManager: nil), .needsSetup)
        XCTAssertTrue(doc.log.qsos.isEmpty)
        XCTAssertEqual(flow.entry.callNormalized, "W1AW", "the copied contact stays in the row")
        // Under ESM too: nothing is keyed for a contact that did not happen.
        XCTAssertEqual(flow.returnPressed(context(cursor: .exchange, esm: true, connected: true), undoManager: nil),
                       .needsSetup)

        doc.log.sentExchange = ["check": ["71"]]
        XCTAssertEqual(flow.setupNotice,
                       "Contest Setup still needs your Section — nothing logs until it is set. "
                       + "Return on a complete contact opens Setup.")
        doc.log.sentExchange = ["check": ["71"], "section": ["NTX"]]
        XCTAssertNil(flow.setupNotice)
        XCTAssertEqual(try logged(flow).sent["section"], "NTX")
    }

    // MARK: Messages

    func testTheExchangeMacroKeysWhatSetupHolds() throws {
        let (ss, _) = flow(try sweepstakes(), side: "all", sent: ["check": ["71"], "section": ["NTX"]], power: .low)
        ss.entry.callTyped = "W1AW"
        XCTAssertEqual(ss.expandMacros("{CALL} {SERIAL} {EXCH}", context: context()), "W1AW 1 A KE5CW 71 NTX")
        ss.entry.serialSent = "14"
        XCTAssertEqual(ss.expandMacros("{SERIAL} {EXCH}", context: context()), "14 A KE5CW 71 NTX")

        let (dx, _) = flow(try dxContest(), side: "na", sent: ["qth": ["TX"]])
        XCTAssertEqual(dx.expandMacros("{RST} {EXCH}", context: context()), "599 TX")
        XCTAssertEqual(dx.expandMacros("{RST} {EXCH}", context: context(modeClass: .phone)), "59 TX")
        XCTAssertEqual(dx.expandMacros("{SERIAL}", context: context()), "", "W/VE send no number")

        let (fd, _) = flow(try fieldDay(), side: "all", sent: ["class": ["1D"], "section": ["NTX"]])
        XCTAssertEqual(fd.expandMacros("{MYCALL} {EXCH}", context: context()), "KE5CW 1D NTX")
        XCTAssertEqual(fd.expandedMessage(at: 1, context: context()), "1D NTX", "the default S&P exchange message")
    }

    // MARK: Dupes and multipliers

    func testTheDupeWarningAndTheNewMultBadgeFollowTheLog() throws {
        let (flow, _) = flow(try sweepstakes(), side: "all", sent: ["check": ["71"], "section": ["NTX"]])
        type(flow, call: "W1AW", ["prec": "A", "check": "38", "section": "CT"], number: "12")
        XCTAssertTrue(flow.entry.isNewMult, "the first Connecticut")
        XCTAssertNil(flow.entry.dupeWarning)
        _ = try logged(flow)

        type(flow, call: "K1ABC", ["prec": "A", "check": "60", "section": "CT"], number: "3")
        XCTAssertFalse(flow.entry.isNewMult, "Connecticut is in the log")
        type(flow, call: "K1ABC", ["prec": "A", "check": "60", "section": "ME"], number: "3")
        XCTAssertTrue(flow.entry.isNewMult)
        type(flow, call: "K1ABC", ["prec": "A", "check": "6", "section": "ME"], number: "3")
        XCTAssertFalse(flow.entry.isNewMult, "an unreadable row promises nothing")

        flow.clearEntry(context())
        type(flow, call: "W1AW")
        XCTAssertEqual(flow.entry.dupeWarning, "DUPE: W1AW already worked on 20m CW")
    }

    /// With the window's `LiveScore` wired in, the badge and the warning are
    /// answered from the key sets it holds — no fold per keystroke. Proved by
    /// handing the flow sets that disagree with the (empty) log.
    func testTheBadgeAndTheWarningReadTheKeySetsTheWindowHolds() throws {
        let c = try sweepstakes()
        let (flow, doc) = flow(c, side: "all", sent: ["check": ["71"], "section": ["NTX"]])
        var asked = 0
        // The sets a log holding one Connecticut contact would give.
        var seeded = doc.log
        seeded.qsos = [QSO(call: "W1AW", band: .m20, modeClass: .cw, rawMode: "CW",
                           sent: ["serial": "1", "prec": "A", "check": "71", "section": "NTX"],
                           rcvd: ["serial": "12", "prec": "A", "check": "38", "section": "CT"])]
        let held = ScoreEngine.score(log: seeded, contest: c).multiplierKeys
        XCTAssertEqual(held.map(\.value), ["CT"])
        let dupes = Set(seeded.qsos.map { DupeChecker.key($0, rule: c.dupe) })
        flow.currentMultKeys = { asked += 1; return held }
        flow.loggedRuleKeys = { dupes }

        type(flow, call: "W1AW", ["prec": "A", "check": "38", "section": "CT"], number: "12")
        XCTAssertTrue(doc.log.qsos.isEmpty)
        XCTAssertGreaterThan(asked, 0)
        XCTAssertFalse(flow.entry.isNewMult, "Connecticut is in the held set, whatever the log says")
        XCTAssertNotNil(flow.entry.dupeWarning, "and W1AW in the held dupe keys")
        type(flow, call: "K1ABC", ["prec": "A", "check": "38", "section": "ME"], number: "12")
        XCTAssertTrue(flow.entry.isNewMult)
        XCTAssertNil(flow.entry.dupeWarning)
    }

    // MARK: Moving between stations

    func testWhatWasCopiedLeavesWithTheStationAndComesBackWithHim() throws {
        let (flow, _) = flow(try sweepstakes(), side: "all", sent: ["check": ["71"], "section": ["NTX"]])
        type(flow, call: "W1AW", ["prec": "A", "section": "CT"], number: "12")
        XCTAssertTrue(flow.entry.hasOperatorText)

        flow.stationChanged(to: "K1ABC", context())
        XCTAssertEqual(flow.entry.callNormalized, "K1ABC")
        XCTAssertTrue(flow.entry.elementValues.isEmpty, "the last station's exchange is not this one's")
        XCTAssertEqual(flow.entry.serialRcvd, "")
        XCTAssertEqual(flow.entry.exchangeStatus, .idle)

        flow.stationChanged(to: "W1AW", context())
        XCTAssertEqual(flow.entry.elementValues, ["prec": "A", "section": "CT"])
        XCTAssertEqual(flow.entry.serialRcvd, "12")

        // Logged, he has nothing pending; tuned away from, an untouched row
        // stashes nothing.
        flow.entry.setElementValue("38", for: "check")
        flow.revalidate(context())
        _ = try logged(flow)
        XCTAssertNil(flow.entry.pendingExchanges["W1AW"])
        flow.stationChanged(to: "K1ABC", context())
        flow.stationLeft(context())
        XCTAssertTrue(flow.entry.pendingExchanges.isEmpty)
    }

    func testClearingTheRowClearsEveryElementField() throws {
        let (flow, _) = flow(try fieldDay(), side: "all", sent: ["class": ["1D"], "section": ["NTX"]])
        type(flow, call: "W1AW", ["class": "3A", "section": "CT"])
        flow.clearEntry(context())
        XCTAssertTrue(flow.entry.elementValues.isEmpty)
        XCTAssertFalse(flow.entry.hasOperatorText)
        XCTAssertNil(flow.contestReading?.workedSide)
        flow.entry.setElementValue("", for: "class")
        XCTAssertTrue(flow.entry.elementValues.isEmpty, "empty text holds no key")
    }

    /// Contest Setup can move the log to the other side under the row: the
    /// form, the fields and the number follow it.
    func testTheRowFollowsTheSideTheLogIsEnteredOn() throws {
        let (flow, doc) = flow(try tenMeter(), side: "na", sent: ["qth": ["TX"]])
        XCTAssertNil(flow.nextSerialIfUsed)
        XCTAssertNil(layout(flow).contestRow?.serialSentLabel)
        doc.log.sideID = "dx"
        XCTAssertEqual(flow.contestForm?.side, "dx")
        XCTAssertEqual(flow.nextSerialIfUsed, 1)
        XCTAssertEqual(layout(flow).contestRow?.serialSentLabel, "Nr S")
    }
}
