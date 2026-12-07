import XCTest
@testable import QSOPartyLogger

/// What the entry row of a contest that is its own exchange spec offers for
/// the station in the call field, driven through the real flow: where an
/// offer goes, who owns the text, when it leaves, and that the operator's own
/// text always wins. The lookup itself is `ContestPrefillTests`; every
/// contest here is built in the test, so no sponsor's file is pinned.
@MainActor
final class ContestPrefillRowTests: XCTestCase {

    // MARK: Fixtures

    let oneSide = [Side(id: "all", label: "Everyone", predicate: .always, workedPredicate: .always)]
    let both: [ExchangeElement.PrefillSource] = [.callHistory, .stationMemory]
    let source = CallHistorySource(filePrefix: "SSCW", token: "SSCW",
                                   fields: ["section": ["Sect"], "check": ["CK"]])
    let file = CallHistoryFile.parse("""
    !!Order!!,Call,Sect,State,CK,Exch1,
    # SSCW
    K5NA,STX,TX,72,
    W1AW,CT,CT,38,
    N5XX,NTX,TX,,
    """)

    /// The Sweepstakes shape: number, precedence, call, check, section. The
    /// check and the section may be offered.
    func sweepstakes(source: CallHistorySource? = nil) throws -> ContestDefinition {
        let c = ContestDefinition(
            id: "t-ss", name: "t-ss", family: .dx, bands: [.m20, .m40], modeClasses: [.cw, .phone],
            sides: oneSide, exchange: [
                ExchangeElement(id: "serial", kind: .serial, sentBy: ["all": .init()]),
                ExchangeElement(id: "prec", kind: .precedence, sentBy: ["all": .init()], fixed: true,
                                letters: ["Q", "A", "B", "U", "M", "S"]),
                ExchangeElement(id: "call", kind: .callEcho, sentBy: ["all": .init()]),
                ExchangeElement(id: "check", kind: .check, sentBy: ["all": .init()], fixed: true, prefill: both),
                ExchangeElement(id: "section", kind: .token, label: "Section", shortLabel: "Sec",
                                sentBy: ["all": .init(sets: ["sections"])], fixed: true, prefill: both),
            ], multipliers: [], points: [PointRule(points: 1)],
            dupe: DupeRule(scope: .band),
            cabrillo: CabrilloSpec(contest: "T", location: .state),
            sources: ContestSources(callHistory: source))
        try c.validate()
        return c
    }

    func flow(_ contest: ContestDefinition) -> (EntryFlow, LogDocument) {
        let doc = LogDocument()
        doc.updateStation(StationProfile(callsign: "KE5CW"), location: .outOfState(location: ""),
                          partyID: contest.id, undoManager: nil)
        doc.log.sideID = "all"
        doc.log.sentExchange = ["prec": ["A"], "check": ["71"], "section": ["NTX"]]
        doc.log.messages = MessageSets.defaults(for: contest, sideID: "all")
        doc.log.operatingMode = .searchPounce
        let flow = EntryFlow(document: doc)
        flow.contestResolver = { $0 == contest.id ? contest : nil }
        XCTAssertNil(flow.party)
        return (flow, doc)
    }

    func context(band: Band = .m20) -> EntryFlow.Context {
        EntryFlow.Context(
            band: band, modeClass: .cw, rawMode: "CW", freqKHz: band == .m20 ? 14_042 : 7_042,
            radioConnected: false, cursor: .exchange, keying: KeyingSettings(esmEnabled: false))
    }

    func typeCall(_ flow: EntryFlow, _ call: String, band: Band = .m20) {
        flow.entry.callTyped = call
        flow.callChanged(context(band: band))
    }

    /// Works `call` in this log with everything typed by hand.
    func work(_ flow: EntryFlow, _ call: String, number: String = "1", prec: String = "A",
              check: String, section: String) throws {
        typeCall(flow, call)
        flow.entry.serialRcvd = number
        for (id, text) in ["prec": prec, "check": check, "section": section] {
            flow.entry.setElementValue(text, for: id)
        }
        flow.revalidate(context())
        guard case .logged = flow.logContact(context(), undoManager: nil) else {
            return XCTFail("\(call) did not log")
        }
    }

    // MARK: This log

    func testAStationWorkedOnAnotherBandIsOfferedWhatItSentThen() throws {
        let (flow, _) = flow(try sweepstakes())
        try work(flow, "K5NA", check: "72", section: "STX")
        XCTAssertTrue(flow.entry.elementValues.isEmpty, "a logged row starts clean")

        typeCall(flow, "K5NA", band: .m40)
        XCTAssertEqual(flow.entry.elementValues, ["check": "72", "section": "STX"])
        XCTAssertTrue(flow.entry.elementIsAutoFilled("check"))
        XCTAssertTrue(flow.entry.elementIsAutoFilled("section"))
        XCTAssertFalse(flow.entry.elementIsAutoFilled("prec"), "the precedence is never offered")
        XCTAssertEqual(flow.entry.serialRcvd, "", "nor the number")
        XCTAssertFalse(flow.entry.hasCallHistoryElement, "this came from our own log")
    }

    func testAnOfferLeavesWithTheCallItWasFor() throws {
        let (flow, _) = flow(try sweepstakes())
        try work(flow, "K5NA", check: "72", section: "STX")

        typeCall(flow, "K5NA", band: .m40)
        XCTAssertEqual(flow.entry.elementValue("section"), "STX")
        typeCall(flow, "K5NAB", band: .m40)
        XCTAssertTrue(flow.entry.elementValues.isEmpty, "one more letter is another station")
        typeCall(flow, "K5NA", band: .m40)
        XCTAssertEqual(flow.entry.elementValue("section"), "STX")
        typeCall(flow, "", band: .m40)
        XCTAssertTrue(flow.entry.elementValues.isEmpty)
        XCTAssertTrue(flow.entry.elementOrigins.isEmpty)
    }

    func testAnOfferIsNotTheOperatorsTextUntilHeTypesInTheField() throws {
        let (flow, _) = flow(try sweepstakes())
        try work(flow, "K5NA", check: "72", section: "STX")

        // Arrived at from a spot: the call and both offers are the app's.
        flow.stationChanged(to: "K5NA", context(band: .m40))
        XCTAssertEqual(flow.entry.elementValues, ["check": "72", "section": "STX"])
        XCTAssertFalse(flow.entry.hasOperatorText, "tuning away may still clear this row")
        XCTAssertTrue(flow.entry.typedElementValues.isEmpty)

        flow.entry.setElementValue("STX", for: "section")
        XCTAssertFalse(flow.entry.elementIsAutoFilled("section"), "confirmed by a keystroke, it is his")
        XCTAssertTrue(flow.entry.elementIsAutoFilled("check"))
        XCTAssertTrue(flow.entry.hasOperatorText)
        XCTAssertEqual(flow.entry.typedElementValues, ["section": "STX"])
    }

    func testWhatTheOperatorTypedIsNeverOverwrittenOrTakenBack() throws {
        let (flow, _) = flow(try sweepstakes())
        try work(flow, "K5NA", check: "72", section: "STX")

        // He copies a section before the call is complete.
        typeCall(flow, "K5N", band: .m40)
        flow.entry.setElementValue("NTX", for: "section")
        typeCall(flow, "K5NA", band: .m40)
        XCTAssertEqual(flow.entry.elementValue("section"), "NTX", "what he copied outranks what he logged earlier")
        XCTAssertEqual(flow.entry.elementValue("check"), "72", "the field he left alone still takes its offer")

        typeCall(flow, "K5NAX", band: .m40)
        XCTAssertEqual(flow.entry.elementValues, ["section": "NTX"], "only the app's own text leaves")
    }

    func testAnOfferLeftStandingIsLoggedAsReceived() throws {
        let (flow, doc) = flow(try sweepstakes())
        try work(flow, "K5NA", check: "72", section: "STX")

        typeCall(flow, "K5NA", band: .m40)
        flow.entry.serialRcvd = "40"
        flow.entry.setElementValue("B", for: "prec")
        flow.revalidate(context(band: .m40))
        guard case .logged = flow.logContact(context(band: .m40), undoManager: nil) else {
            return XCTFail("the row should log with the offered check and section")
        }
        let row = try XCTUnwrap(doc.log.qsos.last)
        XCTAssertEqual(row.band, .m40)
        XCTAssertEqual(row.rcvd["check"], "72")
        XCTAssertEqual(row.rcvd["section"], "STX")
        XCTAssertTrue(flow.entry.elementOrigins.isEmpty, "the next row owes the last one nothing")
    }

    // MARK: Leaving a station unlogged

    func testOnlyWhatWasTypedIsKeptForAStationLeftUnlogged() throws {
        let (flow, _) = flow(try sweepstakes())
        try work(flow, "K5NA", check: "72", section: "STX")

        // Offers alone are not worth keeping.
        flow.stationChanged(to: "K5NA", context(band: .m40))
        flow.stationChanged(to: "W1AW", context(band: .m40))
        XCTAssertNil(flow.entry.pendingExchanges["K5NA"])
        XCTAssertTrue(flow.entry.elementValues.isEmpty, "W1AW is not in this log")

        // A precedence copied beside two offers: the precedence is kept, the
        // offers are derived again when he comes back.
        flow.stationChanged(to: "K5NA", context(band: .m40))
        flow.entry.setElementValue("B", for: "prec")
        flow.stationChanged(to: "W1AW", context(band: .m40))
        XCTAssertEqual(flow.entry.pendingExchanges["K5NA"]?.elements, ["prec": "B"])

        flow.stationChanged(to: "K5NA", context(band: .m40))
        XCTAssertEqual(flow.entry.elementValues, ["prec": "B", "check": "72", "section": "STX"])
        XCTAssertFalse(flow.entry.elementIsAutoFilled("prec"))
        XCTAssertTrue(flow.entry.elementIsAutoFilled("check"))
    }

    // MARK: Earlier logs and the call history file

    func testAnEarlierLogOfTheSameContestIsOffered() throws {
        let (flow, _) = flow(try sweepstakes())
        flow.archiveIndex = StationMemory.Index(byCall: ["K5NA": [StationMemory.ArchiveEntry(
            call: "K5NA", theirLoc: "", partyID: "t-ss", year: 2025,
            timestampUTC: Date(timeIntervalSince1970: 1_760_000_000), isCountyOfItsParty: false,
            rcvd: ["serial": "9", "prec": "A", "check": "72", "section": "STX"])]])
        typeCall(flow, "K5NA")
        XCTAssertEqual(flow.entry.elementValues, ["check": "72", "section": "STX"])
        XCTAssertFalse(flow.entry.hasCallHistoryElement)
    }

    func testTheCallHistoryFileIsOfferedAndSaidToBeOne() throws {
        let (flow, _) = flow(try sweepstakes(source: source))
        flow.callHistoryIndex = ("t-ss", file)
        typeCall(flow, "W1AW")
        XCTAssertEqual(flow.entry.elementValues, ["check": "38", "section": "CT"])
        XCTAssertEqual(flow.entry.elementOrigins, ["check": .callHistory, "section": .callHistory])
        XCTAssertTrue(flow.entry.hasCallHistoryElement, "the row says where this came from")

        typeCall(flow, "N5XX")
        XCTAssertEqual(flow.entry.elementValues, ["section": "NTX"], "a blank column offers nothing")

        flow.entry.setElementValue("NTX", for: "section")
        XCTAssertFalse(flow.entry.hasCallHistoryElement, "typed over, it is no longer the file's word")
    }

    func testOurOwnLogOutranksTheFileFieldByField() throws {
        let (flow, _) = flow(try sweepstakes(source: source))
        flow.callHistoryIndex = ("t-ss", file)
        try work(flow, "K5NA", check: "72", section: "NTX")
        typeCall(flow, "K5NA", band: .m40)
        XCTAssertEqual(flow.entry.elementValues, ["check": "72", "section": "NTX"])
        XCTAssertFalse(flow.entry.hasCallHistoryElement)
    }

    func testAFileLoadedForAnotherContestIsNotConsulted() throws {
        let (flow, _) = flow(try sweepstakes(source: source))
        flow.callHistoryIndex = ("ksqp", file)
        typeCall(flow, "W1AW")
        XCTAssertTrue(flow.entry.elementValues.isEmpty)
    }

    func testAContestThatNamesNoFileReadsNone() throws {
        let (flow, _) = flow(try sweepstakes())
        XCTAssertNil(flow.callHistoryFeed)
        flow.callHistoryIndex = ("t-ss", file)
        typeCall(flow, "W1AW")
        XCTAssertTrue(flow.entry.elementValues.isEmpty)
    }

    // MARK: Which file a log reads

    func testTheFeedIsTheContestsOwnSourceUnderItsOwnID() throws {
        let (flow, doc) = flow(try sweepstakes(source: source))
        XCTAssertEqual(flow.callHistoryFeed?.id, "t-ss")
        XCTAssertEqual(flow.callHistoryFeed?.source, source)

        // A party's log reads the party's, as it always did.
        doc.updateStation(StationProfile(callsign: "KE5CW"), location: .outOfState(location: "TX"),
                          partyID: "ksqp", undoManager: nil)
        XCTAssertEqual(flow.callHistoryFeed?.id, "ksqp")
        XCTAssertEqual(flow.callHistoryFeed?.source, PartyCatalog.party(id: "ksqp")?.callHistory)
    }

    func testTheFilesCallsFeedTheCheckStrip() throws {
        let (flow, _) = flow(try sweepstakes(source: source))
        XCTAssertFalse(flow.superCheckLive)
        flow.callHistoryIndex = ("t-ss", file)
        XCTAssertTrue(flow.superCheckLive)
        typeCall(flow, "W1A")
        XCTAssertEqual(flow.superCheckMatches.calls.map(\.call), ["W1AW"])
    }

    // MARK: The provenance line

    func testAnArchivedContactSaysWhatItCopied() {
        func entry(loc: String, rcvd: [String: String]) -> StationMemory.ArchiveEntry {
            StationMemory.ArchiveEntry(call: "K5NA", theirLoc: loc, partyID: "x", year: 2025,
                                       timestampUTC: Date(timeIntervalSince1970: 0),
                                       isCountyOfItsParty: false, rcvd: rcvd)
        }
        XCTAssertEqual(entry(loc: "JOH", rcvd: ["rst": "599", "location": "JOH"]).copied, "JOH")
        XCTAssertEqual(entry(loc: "", rcvd: ["serial": "9", "prec": "A", "check": "72", "section": "STX"]).copied,
                       "72 A STX")
        XCTAssertEqual(entry(loc: "", rcvd: ["class": "3A", "section": "CT"]).copied, "3A CT")
        XCTAssertEqual(entry(loc: "", rcvd: ["rst": "599"]).copied, "")
        XCTAssertEqual(entry(loc: "JOH", rcvd: ["rst": "599", "location": "JOH"]).provenanceLine, "X 2025 — JOH")
        XCTAssertEqual(entry(loc: "", rcvd: ["class": "3A", "section": "CT"]).provenanceLine, "X 2025 — 3A CT")
        XCTAssertEqual(entry(loc: "", rcvd: ["rst": "599"]).provenanceLine, "X 2025", "nothing copied but a report")
    }
}
