import XCTest
@testable import QSOPartyLogger

/// What the radio actually keys, driven through the real sequences.
///
/// This suite exists because on 2026-07-25 two bugs in exactly this code
/// shipped through eight review rounds: ESM in Search & Pounce keyed the *next*
/// contact's QSO number, and the first contact of a new CQP log keyed no number
/// at all. Both were unreachable by any test, because the code lived inside a
/// SwiftUI `View`. Deleting the QSO number from the air entirely
/// (`serial: entry.serialSent` → `serial: ""`) left all 643 tests of the time
/// green.
///
/// The two acceptance tests are marked. Each has been confirmed to fail against
/// the pre-`7651adc` behaviour it guards; see
/// `docs/superpowers/specs/2026-07-25-keying-path-seam-design.md`.
///
/// CQP is the party to drive these with: its exchange carries a QSO number and
/// *no* signal report, so the number is the whole message and a wrong one is
/// unmissable. Out-of-state TX makes `{EXCH}` a single stable token.
@MainActor
final class EntryFlowTests: XCTestCase {

    // MARK: Fixtures

    /// A CQP log, out-of-state TX, set up and ready to work someone — the state
    /// the app is in after Contest Setup.
    func cqpDocument(mode: OperatingMode = .searchPounce) -> LogDocument {
        let doc = LogDocument()
        doc.updateStation(
            StationProfile(callsign: "KE5CW"),
            location: .outOfState(location: "TX"),
            partyID: "cqp",
            undoManager: nil
        )
        doc.log.operatingMode = mode
        return doc
    }

    /// CW, radio connected, ESM on — the conditions ESM runs under.
    func context(
        cursor: ESM.Cursor = .exchange,
        esm: Bool = true,
        connected: Bool = true,
        modeClass: ModeClass = .cw,
        cutNumbers: Bool = false,
        cutOne: Bool = false
    ) -> EntryFlow.Context {
        EntryFlow.Context(
            band: .m20,
            modeClass: modeClass,
            rawMode: modeClass == .cw ? "CW" : "SSB",
            freqKHz: 14_042,
            radioConnected: connected,
            cursor: cursor,
            keying: KeyingSettings(esmEnabled: esm, cutNumbers: cutNumbers, cutOne: cutOne)
        )
    }

    /// A contact copied and ready for the Return that logs it.
    func readyToLog(_ flow: EntryFlow, call: String = "W6ABC", their: String = "SCLA") {
        flow.entry.call = call
        flow.entry.exchange = their
        flow.revalidate(context())
    }

    // MARK: Acceptance — bug 1 (2026-07-25)

    /// **The number on the air is the number in the log.**
    ///
    /// Pre-`7651adc`, `returnPressed` logged before it expanded. Logging
    /// advances the entry to the next number, so the log recorded n while the
    /// radio sent n+1 — every contact, CQP and PAQP, silently. Both stations
    /// would be removed from each other's logs.
    func testSearchPounceReturnKeysTheNumberItJustLogged() throws {
        let flow = EntryFlow(document: cqpDocument(mode: .searchPounce))
        readyToLog(flow)
        XCTAssertEqual(flow.entry.serialSent, "1", "precondition: first contact")

        let outcome = flow.returnPressed(context(), undoManager: nil)

        guard case .logged(let rows, .cw(let keyed)) = outcome else {
            return XCTFail("expected the contact to be logged with CW, got \(outcome)")
        }
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].serialSent, 1, "the number written to the log")
        XCTAssertEqual(keyed, "1 TX", "the number put on the air — pre-fix: \"2 TX\"")

        // Stated as the invariant rather than two literals, because the
        // literals are what a future edit would update in lockstep while
        // breaking the thing that matters.
        let logged = try XCTUnwrap(rows[0].serialSent)
        XCTAssertTrue(
            keyed.split(separator: " ").contains(Substring(String(logged))),
            "the QSO number keyed (\(keyed)) must be the one logged (\(logged))"
        )
    }

    /// The same guarantee on the next contact, where the log is no longer
    /// empty — n+1 and n are both plausible-looking numbers by then.
    func testTheGuaranteeHoldsOnLaterContacts() throws {
        let flow = EntryFlow(document: cqpDocument(mode: .searchPounce))
        readyToLog(flow, call: "W6ABC", their: "SCLA")
        _ = flow.returnPressed(context(), undoManager: nil)

        readyToLog(flow, call: "K6XYZ", their: "ALAM")
        let outcome = flow.returnPressed(context(), undoManager: nil)

        guard case .logged(let rows, .cw(let keyed)) = outcome else {
            return XCTFail("expected the contact to be logged with CW, got \(outcome)")
        }
        XCTAssertEqual(rows[0].serialSent, 2)
        XCTAssertEqual(keyed, "2 TX", "pre-fix: \"3 TX\"")
    }

    // MARK: Acceptance — bug 2 (2026-07-25)

    /// **The first contact of a new CQP log sends number 1.**
    ///
    /// A new document is `ksqp` — which exchanges no QSO number — until Contest
    /// Setup runs. Pre-`7651adc` the entry was seeded once, while the document
    /// was still the placeholder, and nothing re-seeded it when the real party
    /// arrived: the first contact keyed a blank where the number should be,
    /// while the logged row (which falls back to `nextSerial`) looked correct.
    ///
    /// No re-seed call appears in this test on purpose. The number follows the
    /// log, so there is no lifecycle moment left for a caller to miss.
    func testFirstContactOfANewCQPLogKeysNumberOne() {
        let doc = LogDocument()
        XCTAssertEqual(doc.log.partyID, "ksqp", "precondition: the placeholder party")

        let flow = EntryFlow(document: doc)
        flow.onAppear(context())
        XCTAssertEqual(flow.entry.serialSent, "", "ksqp exchanges no number")

        // Contest Setup picks the real party.
        doc.updateStation(
            StationProfile(callsign: "KE5CW"),
            location: .outOfState(location: "TX"),
            partyID: "cqp",
            undoManager: nil
        )
        doc.log.operatingMode = .searchPounce
        flow.entry.call = "W6ABC"

        XCTAssertEqual(flow.entry.serialSent, "1")
        XCTAssertEqual(
            flow.expandedMessage(at: 1, context: context()),
            "1 TX",
            "pre-fix: \"TX\" — the number never went out"
        )
    }

    /// The converse: a party that exchanges no number must not grow one.
    func testAPartyWithoutANumberKeysNone() {
        let doc = LogDocument()
        doc.updateStation(
            StationProfile(callsign: "KE5CW"),
            location: .outOfState(location: "TX"),
            partyID: "ksqp",
            undoManager: nil
        )
        doc.log.operatingMode = .searchPounce
        let flow = EntryFlow(document: doc)
        flow.entry.call = "W6ABC"

        XCTAssertEqual(flow.entry.serialSent, "")
        XCTAssertEqual(flow.expandedMessage(at: 1, context: context()), "599 TX")
    }

    // MARK: The mutants that survived the 2026-07-25 suite

    /// `serial: entry.serialSent` → `serial: ""` deletes the feature the
    /// branch existed for. It left all 643 tests green.
    func testTheQSONumberReachesTheAir() {
        let flow = EntryFlow(document: cqpDocument(mode: .run))
        flow.entry.call = "W6ABC"
        XCTAssertEqual(flow.expandedMessage(at: 1, context: context()), "W6ABC 1 TX")
    }

    /// `cutOne: settings.cwCutNumberOne` → `cutOne: settings.cwCutNumbers`
    /// also left all 643 green. Cutting 1 → A is the less universal habit and
    /// is a separate switch: with cut numbers on and cut-one off, 1 stays 1.
    func testCutOneIsASeparateSwitchFromCutNumbers() {
        let flow = EntryFlow(document: cqpDocument(mode: .searchPounce))
        flow.entry.call = "W6ABC"

        XCTAssertEqual(
            flow.expandedMessage(at: 1, context: context(cutNumbers: true, cutOne: false)),
            "1 TX",
            "cut numbers alone must not turn 1 into A"
        )
        XCTAssertEqual(
            flow.expandedMessage(at: 1, context: context(cutNumbers: true, cutOne: true)),
            "A TX"
        )
        XCTAssertEqual(
            flow.expandedMessage(at: 1, context: context(cutNumbers: false, cutOne: true)),
            "1 TX",
            "cut-one is meaningless with cut numbers off"
        )
    }

    /// Cut numbers are a CW habit. On phone the macro expands plainly.
    func testCutNumbersDoNotApplyOnPhone() {
        let flow = EntryFlow(document: cqpDocument(mode: .searchPounce))
        flow.entry.call = "W6ABC"
        for _ in 0..<9 { appendFiller(flow) }

        XCTAssertEqual(flow.entry.serialSent, "10", "precondition")
        XCTAssertEqual(
            flow.expandedMessage(
                at: 1,
                context: context(modeClass: .phone, cutNumbers: true, cutOne: true)
            ),
            "10 TX"
        )
    }

    // MARK: A number the operator typed

    /// The field stays editable so a mis-sent number is recorded as it actually
    /// went out. What was typed must reach both the log and the air.
    func testATypedNumberGoesToBothTheLogAndTheAir() throws {
        let flow = EntryFlow(document: cqpDocument(mode: .searchPounce))
        readyToLog(flow)
        flow.entry.serialSent = "17"

        let outcome = flow.returnPressed(context(), undoManager: nil)
        guard case .logged(let rows, .cw(let keyed)) = outcome else {
            return XCTFail("expected the contact to be logged with CW, got \(outcome)")
        }
        XCTAssertEqual(rows[0].serialSent, 17)
        XCTAssertEqual(keyed, "17 TX")
    }

    /// …and it belongs to that contact alone. The next one is back on the log's
    /// own numbering, which the typed number has moved.
    func testTheNextContactIsBackOnTheLogsNumbering() {
        let flow = EntryFlow(document: cqpDocument(mode: .searchPounce))
        readyToLog(flow)
        flow.entry.serialSent = "17"
        _ = flow.returnPressed(context(), undoManager: nil)

        XCTAssertFalse(flow.entry.hasSerialOverride)
        XCTAssertEqual(flow.entry.serialSent, "18")
    }

    // MARK: When ESM does and does not drive Return

    /// ESM only drives Return on CW with the radio connected. Otherwise Return
    /// is a plain log key and nothing goes on the air.
    func testReturnOnlyKeysUnderESMOnCWWithAConnectedRadio() {
        for ctx in [
            context(esm: false),
            context(connected: false),
            context(modeClass: .phone),
        ] {
            let flow = EntryFlow(document: cqpDocument(mode: .searchPounce))
            readyToLog(flow)
            let outcome = flow.returnPressed(ctx, undoManager: nil)

            guard case .logged(let rows, let transmission) = outcome else {
                return XCTFail("expected a plain log, got \(outcome)")
            }
            XCTAssertEqual(rows.count, 1, "the contact is still logged")
            XCTAssertEqual(transmission, .silent, "but nothing is keyed")
        }
    }

    /// The call field never logs, however complete the row looks — it calls.
    /// In S&P that is F1, my own call.
    func testTheCallFieldCallsInsteadOfLogging() {
        let flow = EntryFlow(document: cqpDocument(mode: .searchPounce))
        readyToLog(flow)

        let outcome = flow.returnPressed(context(cursor: .call), undoManager: nil)
        XCTAssertEqual(outcome, .send(index: 0, transmission: .cw("KE5CW")))
        XCTAssertTrue(flow.document.log.qsos.isEmpty, "nothing was logged")
    }

    /// An exchange that matches no county asks him to repeat rather than
    /// logging a guess.
    func testAnUnmatchedExchangeAsksForARepeat() {
        let flow = EntryFlow(document: cqpDocument(mode: .searchPounce))
        readyToLog(flow, their: "ZZZZ")

        let outcome = flow.returnPressed(context(cursor: .exchange), undoManager: nil)
        XCTAssertEqual(outcome, .send(index: ESM.againIndex, transmission: .cw("AGN?")))
        XCTAssertTrue(flow.document.log.qsos.isEmpty)
    }

    // MARK: Return's other jobs

    /// "14025", "40M", "CW" in the call field is a QSY, not a contact.
    func testAQSYCommandInTheCallFieldTunesInsteadOfLogging() {
        let flow = EntryFlow(document: cqpDocument())
        flow.entry.call = "14025"

        let outcome = flow.returnPressed(context(), undoManager: nil)
        XCTAssertEqual(outcome, .qsy(.frequency(kHz: 14025)))
        XCTAssertEqual(flow.entry.call, "", "the command is consumed, not logged")
        XCTAssertTrue(flow.document.log.qsos.isEmpty)
    }

    /// A log whose station has no location cannot produce a submittable row.
    /// Return asks for Contest Setup rather than logging a blank exchange.
    func testAContactWithNoLocationAsksForSetup() {
        let doc = LogDocument()
        doc.log.partyID = "cqp"
        doc.log.myLocation = .outOfState(location: "")
        doc.log.station = StationProfile(callsign: "KE5CW")
        doc.log.messages = MessageSets.defaults(for: PartyCatalog.party(id: "cqp"))
        doc.log.operatingMode = .searchPounce

        let flow = EntryFlow(document: doc)
        readyToLog(flow)
        XCTAssertEqual(flow.returnPressed(context(), undoManager: nil), .needsSetup)
        XCTAssertTrue(doc.log.qsos.isEmpty)
    }

    /// On a multi-op network a contact waits for an operator (Tom,
    /// 2026-12-25). It stays in the row, and nothing is keyed for it.
    func testAContactOnANetworkWaitsForAnOperator() throws {
        let doc = cqpDocument()
        let flow = EntryFlow(document: doc)
        flow.needsOperator = { doc.operatorOnDuty == nil }
        flow.entry.call = "W6ABC"
        flow.revalidate(context())
        XCTAssertNotEqual(flow.returnPressed(context(), undoManager: nil), .needsOperator,
                          "calling him, or half a contact, asks nothing")
        readyToLog(flow)
        XCTAssertEqual(flow.returnPressed(context(), undoManager: nil), .needsOperator)
        XCTAssertEqual(flow.logContact(context(), undoManager: nil), .needsOperator)
        XCTAssertTrue(doc.log.qsos.isEmpty)
        XCTAssertEqual(flow.entry.callNormalized, "W6ABC")
        XCTAssertEqual(flow.entry.exchange, "SCLA")

        doc.signOn("W0BH")
        guard case .logged(let rows, .cw) = flow.returnPressed(context(), undoManager: nil) else {
            return XCTFail("signed on, the same Return logs it")
        }
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(doc.log.qsos.first?.operatorCall, "W0BH")
    }

    /// An empty F-key slot keys nothing rather than an empty transmission.
    func testAnEmptySlotKeysNothing() {
        let doc = cqpDocument(mode: .searchPounce)
        doc.log.messages.searchPounce[0] = ""
        let flow = EntryFlow(document: doc)

        XCTAssertEqual(flow.expandedMessage(at: 0, context: context()), "")
        XCTAssertEqual(flow.returnPressed(context(cursor: .call), undoManager: nil), .nothing)
    }

    /// The messages row highlights what Return will send next, and reads the
    /// same decision Return does — the two can never disagree.
    func testThePendingHighlightMatchesWhatReturnWouldSend() {
        let flow = EntryFlow(document: cqpDocument(mode: .searchPounce))
        readyToLog(flow)

        XCTAssertEqual(flow.pendingMessageIndex(context(cursor: .call)), 0)
        XCTAssertEqual(flow.pendingMessageIndex(context(cursor: .exchange)), 1)
        XCTAssertNil(flow.pendingMessageIndex(context(esm: false)),
                     "no highlight when ESM is not driving Return")
    }

    // MARK: County lines

    /// A county-line contact expands into several rows that share one number,
    /// and the message goes out once carrying that number.
    func testACountyLineContactKeysOneNumberForAllItsRows() throws {
        let doc = LogDocument()
        doc.updateStation(
            StationProfile(callsign: "W6ABC"),
            location: .inState(counties: ["SCLA", "ALAM"]),
            partyID: "cqp",
            undoManager: nil
        )
        doc.log.operatingMode = .run
        let flow = EntryFlow(document: doc)
        flow.entry.call = "K5XYZ"
        flow.entry.exchange = "TX"
        flow.revalidate(context())

        let outcome = flow.returnPressed(context(), undoManager: nil)
        guard case .logged(let rows, .cw(let keyed)) = outcome else {
            return XCTFail("expected the contact to be logged with CW, got \(outcome)")
        }
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(Set(rows.compactMap(\.serialSent)), [1],
                       "one contact, one QSO number")
        XCTAssertEqual(keyed, "TU W6ABC")
        XCTAssertEqual(flow.entry.serialSent, "2",
                       "the next number, not one per row")
    }

    // MARK: The party the flow reads

    /// The party lookup is cached to keep `PartyCatalog` off the keystroke
    /// path, so a party change has to invalidate it.
    func testThePartyFollowsTheDocument() {
        let doc = LogDocument()
        let flow = EntryFlow(document: doc)
        XCTAssertEqual(flow.party?.id, "ksqp")
        XCTAssertNil(flow.nextSerialIfUsed)

        doc.updateStation(
            StationProfile(callsign: "KE5CW"),
            location: .outOfState(location: "TX"),
            partyID: "cqp",
            undoManager: nil
        )
        XCTAssertEqual(flow.party?.id, "cqp")
        XCTAssertEqual(flow.nextSerialIfUsed, 1)
    }

    // MARK: Helpers

    /// Log a throwaway contact to advance the log's numbering.
    private func appendFiller(_ flow: EntryFlow) {
        let n = flow.document.log.nextSerial
        flow.document.append(
            qsos: [
                QSO(
                    timestampUTC: Date(timeIntervalSince1970: 1_791_000_000 + Double(n) * 60),
                    call: "N0FILL\(n)", band: .m20, modeClass: .cw, rawMode: "CW",
                    rstSent: "", rstRcvd: "", serialSent: n, serialRcvd: n,
                    myLoc: "TX", theirLoc: "SCLA"
                )
            ],
            undoManager: nil
        )
    }

    // MARK: Exchange prefill

    /// A KSQP log, out-of-state TX — the seat that receives Kansas counties.
    func ksqpDocument() -> LogDocument {
        let doc = LogDocument()
        doc.updateStation(
            StationProfile(callsign: "KE5CW"),
            location: .outOfState(location: "TX"),
            partyID: "ksqp",
            undoManager: nil
        )
        return doc
    }

    /// The same, with one contact already in the log.
    func ksqpDocumentWorking(_ call: String, as loc: String) -> LogDocument {
        let doc = ksqpDocument()
        doc.append(
            qsos: [
                QSO(
                    call: call, band: .m40, modeClass: .cw, rawMode: "CW",
                    rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: loc
                )
            ],
            undoManager: nil
        )
        return doc
    }

    func testTypingAKnownCallFillsTheExchange() {
        let flow = EntryFlow(document: ksqpDocumentWorking("K5NA", as: "JOH"))
        flow.entry.call = "K5NA"
        flow.callChanged(context())
        XCTAssertEqual(flow.entry.exchange, "JOH")
        XCTAssertTrue(flow.entry.exchangeIsAutoFilled)
    }

    func testAutoFillNeverOverwritesTypedText() {
        let flow = EntryFlow(document: ksqpDocumentWorking("K5NA", as: "JOH"))
        flow.entry.exchangeTyped = "MIA"
        flow.entry.call = "K5NA"
        flow.callChanged(context())
        XCTAssertEqual(flow.entry.exchange, "MIA", "what the operator typed stands")
        XCTAssertFalse(flow.entry.exchangeIsAutoFilled)
    }

    /// Auto-filled text is the app's, so the app takes it back the moment the
    /// call it belonged to is no longer in the field.
    func testAutoFillWithdrawsWhenTheCallStopsMatching() {
        let flow = EntryFlow(document: ksqpDocumentWorking("K5NA", as: "JOH"))
        flow.entry.call = "K5NA"
        flow.callChanged(context())
        XCTAssertEqual(flow.entry.exchange, "JOH")

        flow.entry.call = "K5NAX"
        flow.callChanged(context())
        XCTAssertEqual(flow.entry.exchange, "", "the fill belonged to K5NA")
    }

    func testUnknownCallFillsNothing() {
        let flow = EntryFlow(document: ksqpDocumentWorking("K5NA", as: "JOH"))
        flow.entry.call = "W1ABC"
        flow.callChanged(context())
        XCTAssertEqual(flow.entry.exchange, "")
    }

    // MARK: Pending exchanges across spot moves

    /// The niggle itself: a county copied for a station who never came back
    /// must not follow you to the next spot and get logged against him.
    func testMovingToAnotherStationClearsWhatWasCopied() {
        let flow = EntryFlow(document: ksqpDocument())
        flow.entry.call = "K5NA"
        flow.entry.exchangeTyped = "JOH"
        flow.entry.serialRcvd = "42"

        flow.stationChanged(to: "W0BH", context())

        XCTAssertEqual(flow.entry.call, "W0BH")
        XCTAssertEqual(flow.entry.exchange, "")
        XCTAssertEqual(flow.entry.serialRcvd, "")
    }

    func testComingBackRestoresWhatWasCopied() {
        let flow = EntryFlow(document: ksqpDocument())
        flow.entry.call = "K5NA"
        flow.entry.exchangeTyped = "JOH"
        flow.entry.serialRcvd = "42"

        flow.stationChanged(to: "W0BH", context())
        flow.stationChanged(to: "K5NA", context())

        XCTAssertEqual(flow.entry.exchange, "JOH")
        XCTAssertEqual(flow.entry.serialRcvd, "42")
        XCTAssertFalse(
            flow.entry.exchangeIsAutoFilled,
            "restored text is the operator's, not the app's"
        )
    }

    /// The restore hangs off the call, not off the navigation.
    func testTypingTheCallBackRestoresWhatWasCopied() {
        let flow = EntryFlow(document: ksqpDocument())
        flow.entry.call = "K5NA"
        flow.entry.exchangeTyped = "JOH"
        flow.stationChanged(to: "W0BH", context())

        flow.entry.call = "K5NA"
        flow.callChanged(context())

        XCTAssertEqual(flow.entry.exchange, "JOH")
    }

    /// Auto-filled text regenerates from the log, so stashing it would only
    /// make a typed-looking copy of something the app already knows.
    func testAutoFilledTextIsNeverStashed() {
        let flow = EntryFlow(document: ksqpDocumentWorking("K5NA", as: "JOH"))
        flow.entry.call = "K5NA"
        flow.callChanged(context())
        XCTAssertTrue(flow.entry.exchangeIsAutoFilled)

        flow.stationChanged(to: "W0BH", context())
        XCTAssertNil(flow.entry.pendingExchanges["K5NA"])
    }

    func testLoggingAContactDropsItsPendingExchange() {
        let doc = ksqpDocument()
        let flow = EntryFlow(document: doc)
        flow.entry.call = "K5NA"
        flow.entry.exchangeTyped = "JOH"
        flow.stationChanged(to: "W0BH", context())
        XCTAssertNotNil(flow.entry.pendingExchanges["K5NA"])

        flow.stationChanged(to: "K5NA", context())
        _ = flow.logContact(context(), undoManager: nil)

        XCTAssertEqual(doc.log.qsos.count, 1)
        XCTAssertNil(
            flow.entry.pendingExchanges["K5NA"],
            "he is in the log now — there is nothing pending about him"
        )
    }

    func testAnEmptyExchangeIsNotStashed() {
        let flow = EntryFlow(document: ksqpDocument())
        flow.entry.call = "K5NA"
        flow.stationChanged(to: "W0BH", context())
        XCTAssertTrue(flow.entry.pendingExchanges.isEmpty)
    }

    // MARK: POTA

    func testActivationStampsMyParksOnEveryLoggedRow() throws {
        let doc = cqpDocument(mode: .searchPounce)
        doc.log.myPotaRefs = ["US-3315", "US-4571"]
        let flow = EntryFlow(document: doc)
        readyToLog(flow)
        let outcome = flow.returnPressed(context(), undoManager: nil)
        guard case .logged(let rows, _) = outcome else {
            return XCTFail("expected the contact to be logged, got \(outcome)")
        }
        XCTAssertEqual(rows.map(\.myPotaRefs), [["US-3315", "US-4571"]])
        XCTAssertNil(rows[0].theirPotaRefs)
    }

    func testNoActivationStampsNil() throws {
        let flow = EntryFlow(document: cqpDocument(mode: .searchPounce))
        readyToLog(flow)
        let outcome = flow.returnPressed(context(), undoManager: nil)
        guard case .logged(let rows, _) = outcome else {
            return XCTFail("expected the contact to be logged, got \(outcome)")
        }
        XCTAssertNil(rows[0].myPotaRefs)
    }

    func testTheirParkIsParsedNormalizedAndCleared() throws {
        let doc = cqpDocument(mode: .searchPounce)
        doc.log.myPotaRefs = ["US-3315"]
        let flow = EntryFlow(document: doc)
        readyToLog(flow)
        flow.entry.theirParkTyped = "us-0088, us-0119"
        let outcome = flow.returnPressed(context(), undoManager: nil)
        guard case .logged(let rows, _) = outcome else {
            return XCTFail("expected the contact to be logged, got \(outcome)")
        }
        XCTAssertEqual(rows[0].theirPotaRefs, ["US-0088", "US-0119"])
        XCTAssertEqual(flow.entry.theirParkTyped, "", "cleared for the next contact")
    }

    /// An unparseable park refuses to log, exactly as an unreadable member
    /// element does — the reference decides P2P credit, and a mis-keyed one
    /// must not be logged in silence. Nothing is keyed either: ESM's
    /// `logAndSend` passes a non-`logged` outcome straight through, so no
    /// report goes out for a contact that did not happen.
    func testMalformedTheirParkRefusesToLog() throws {
        let doc = cqpDocument(mode: .searchPounce)
        doc.log.myPotaRefs = ["US-3315"]
        let flow = EntryFlow(document: doc)
        readyToLog(flow)
        flow.entry.theirParkTyped = "USA-331"
        let outcome = flow.returnPressed(context(), undoManager: nil)
        guard case .nothing = outcome else {
            return XCTFail("must not log a garbled park reference, got \(outcome)")
        }
        XCTAssertTrue(doc.log.qsos.isEmpty)
        XCTAssertTrue(flow.entry.invalidTheirPark())
    }

    /// Working the same activator again on another band: the park he gave
    /// an hour ago comes back offered, so it is not re-typed every time.
    func testSecondBandP2PContactPrefillsTheirPark() throws {
        let doc = cqpDocument(mode: .searchPounce)
        doc.log.myPotaRefs = ["US-3315"]
        let flow = EntryFlow(document: doc)
        readyToLog(flow)
        flow.entry.theirParkTyped = "US-0088"
        guard case .logged = flow.returnPressed(context(), undoManager: nil) else {
            return XCTFail("should log")
        }
        XCTAssertEqual(flow.entry.theirParkTyped, "", "precondition: cleared after logging")

        flow.entry.call = "W6ABC"
        flow.callChanged(context())
        XCTAssertEqual(flow.entry.theirParkTyped, "US-0088")
    }

    /// A park is a same-day fact about where someone is sitting, so it is
    /// only ever offered from this log — never from the archive of past
    /// contests the exchange prefill draws on.
    func testAParkIsNeverOfferedForAStationThisLogHasNotWorked() {
        let doc = cqpDocument(mode: .searchPounce)
        doc.log.myPotaRefs = ["US-3315"]
        let flow = EntryFlow(document: doc)
        flow.entry.call = "K6XYZ"
        flow.callChanged(context())
        XCTAssertEqual(flow.entry.theirParkTyped, "")
    }

    // MARK: Voice

    private func phoneContext(memories: Int, cursor: ESM.Cursor = .call) -> EntryFlow.Context {
        var keying = KeyingSettings()
        keying.esmEnabled = true
        return EntryFlow.Context(
            modeClass: .phone,
            rawMode: "SSB",
            radioConnected: true,
            cursor: cursor,
            keying: keying,
            voiceMemoryCount: memories
        )
    }

    /// A radio with no memories leaves Return a plain log key, exactly as a
    /// disconnected radio does.
    func testESMDoesNotDriveReturnOnPhoneWithoutMemories() {
        let flow = EntryFlow(document: LogDocument())
        XCTAssertFalse(flow.esmDrivesReturn(phoneContext(memories: 0)))
    }

    func testESMDrivesReturnOnPhoneWithMemories() {
        let flow = EntryFlow(document: LogDocument())
        XCTAssertTrue(flow.esmDrivesReturn(phoneContext(memories: 8)))
    }

    /// Digital never drives ESM in either mode class.
    func testESMNeverDrivesReturnOnDigital() {
        var keying = KeyingSettings()
        keying.esmEnabled = true
        let context = EntryFlow.Context(
            modeClass: .digital, rawMode: "RTTY", radioConnected: true,
            cursor: .call, keying: keying, voiceMemoryCount: 8
        )
        XCTAssertFalse(EntryFlow(document: LogDocument()).esmDrivesReturn(context))
    }

    /// The same F-key indexes as CW — ESM.swift is untouched by this feature.
    ///
    /// A fresh `LogDocument()` derives Search & Pounce (its default location is
    /// out-of-state), so Run is set explicitly — the mapping under test here is
    /// `phoneRun`, not `phoneSearchPounce`.
    func testPhoneTransmissionUsesTheMappedMemoryAndItsCaption() {
        let document = LogDocument()
        document.log.operatingMode = .run
        let flow = EntryFlow(document: document)
        // Run default: F1 → M1, named "CQ".
        XCTAssertEqual(
            flow.transmission(at: 0, context: phoneContext(memories: 8)),
            .voice(memory: 1, caption: "M1 CQ")
        )
    }

    func testUnassignedPhoneKeyIsSilent() {
        let document = LogDocument()
        document.log.operatingMode = .run
        let flow = EntryFlow(document: document)
        // Run default: F4 is unassigned.
        XCTAssertEqual(flow.transmission(at: 3, context: phoneContext(memories: 8)), .silent)
    }

    /// The behaviour the S&P phone default relies on: Return on an unassigned
    /// key does nothing — it does not log, and it does not transmit. The call
    /// field never logs, so there is nothing else for it to do while the
    /// operator says their own callsign.
    func testReturnOnAnUnassignedPhoneKeyDoesNothing() {
        let document = LogDocument()          // derives S&P for an out-of-state log
        let flow = EntryFlow(document: document)
        flow.entry.call = "W6ABC"

        let outcome = flow.returnPressed(phoneContext(memories: 8), undoManager: nil)

        XCTAssertEqual(outcome, .nothing)
        XCTAssertTrue(document.log.qsos.isEmpty, "the call field must never log")
    }

    /// A mapping built for an 8-memory radio must not fire memory 5 at a radio
    /// that has two. Silence, not a clamp onto a neighbouring recording.
    func testPhoneKeyBeyondTheRadiosMemoryCountIsSilent() {
        let document = LogDocument()
        document.log.operatingMode = .run
        var sets = document.log.messages
        sets.phoneRun = [5, nil, nil, nil, nil, nil, nil, nil]
        document.updateMessages(sets, undoManager: nil)

        let flow = EntryFlow(document: document)
        XCTAssertEqual(flow.transmission(at: 0, context: phoneContext(memories: 2)), .silent)
        XCTAssertEqual(
            flow.transmission(at: 0, context: phoneContext(memories: 8)),
            .voice(memory: 5, caption: "M5")
        )
    }

    func testCWTransmissionStillCarriesExpandedText() {
        let document = LogDocument()
        // Run, explicitly: a fresh out-of-state log opens in S&P, where F1 is
        // the bare `{MYCALL}` — empty until some *other* test has saved a
        // profile into the store, which is how this passed by order for a
        // while. Run's F1 carries text of its own.
        document.log.operatingMode = .run
        let flow = EntryFlow(document: document)
        flow.entry.call = "W6ABC"
        var keying = KeyingSettings()
        keying.esmEnabled = true
        let context = EntryFlow.Context(
            modeClass: .cw, rawMode: "CW", radioConnected: true,
            cursor: .call, keying: keying
        )
        guard case .cw(let text) = flow.transmission(at: 0, context: context) else {
            return XCTFail("expected CW")
        }
        XCTAssertFalse(text.isEmpty)
    }

    // MARK: Recordings on this Mac

    /// Phone, ESM on, the recordings source — ready unless a test says otherwise.
    private func recordingsContext(ready: Bool = true) -> EntryFlow.Context {
        var keying = KeyingSettings()
        keying.esmEnabled = true
        return EntryFlow.Context(
            modeClass: .phone, rawMode: "USB", radioConnected: true,
            cursor: .call, keying: keying, voiceMemoryCount: 0,
            phoneSource: .recordings(ready: ready)
        )
    }

    private let clip = VoiceAudio(sampleRate: 48_000, samples: [0.1, 0.2, 0.3])

    func testRecordingsSourcePlaysTheMappedRecording() {
        let document = LogDocument()
        document.log.operatingMode = .run
        let flow = EntryFlow(document: document)
        flow.voiceRecordings = [1: clip]
        // Run default: F1 → M1, named "CQ".
        XCTAssertEqual(
            flow.transmission(at: 0, context: recordingsContext()),
            .recording(memory: 1, audio: clip, caption: "M1 CQ")
        )
    }

    func testUnrecordedMemoryIsSilentUnderRecordings() {
        let document = LogDocument()
        document.log.operatingMode = .run
        let flow = EntryFlow(document: document)
        flow.voiceRecordings = [2: clip]                 // F1 → M1 has nothing
        XCTAssertEqual(flow.transmission(at: 0, context: recordingsContext()), .silent)
        XCTAssertEqual(
            flow.transmission(at: 1, context: recordingsContext()),
            .recording(memory: 2, audio: clip, caption: "M2 Exch")
        )
    }

    /// The operator chose recordings; the path is not set up. The key stays
    /// silent — it must not quietly play the radio's own memory 1 instead,
    /// which would be a different recording than the one they expect.
    func testUnreadyRecordingsSourceIsSilentAndNeverFallsBackToTheRadio() {
        let document = LogDocument()
        document.log.operatingMode = .run
        let flow = EntryFlow(document: document)
        flow.voiceRecordings = [1: clip]
        var context = recordingsContext(ready: false)
        context.voiceMemoryCount = 8                       // the radio has memories, too
        XCTAssertEqual(flow.transmission(at: 0, context: context), .silent)
        XCTAssertFalse(flow.esmDrivesReturn(context))
    }

    func testESMDrivesReturnUnderRecordingsOnlyWhenReadyAndSomethingIsRecorded() {
        let flow = EntryFlow(document: LogDocument())
        XCTAssertFalse(flow.esmDrivesReturn(recordingsContext()), "nothing recorded")
        flow.voiceRecordings = [3: clip]
        XCTAssertTrue(flow.esmDrivesReturn(recordingsContext()))
        XCTAssertFalse(flow.esmDrivesReturn(recordingsContext(ready: false)))
    }

    /// The default `phoneSource` is the radio's memories, so every context
    /// built before this feature — and every test above — means what it did.
    func testRadioMemoriesSourceIgnoresRecordings() {
        let document = LogDocument()
        document.log.operatingMode = .run
        let flow = EntryFlow(document: document)
        flow.voiceRecordings = [1: clip]
        XCTAssertEqual(
            flow.transmission(at: 0, context: phoneContext(memories: 8)),
            .voice(memory: 1, caption: "M1 CQ")
        )
        XCTAssertEqual(EntryFlow.Context().phoneSource, .radioMemories)
    }

    /// Return under ESM with a recording mapped: the same `.send`/`.logged`
    /// outcomes CW gets, carrying the recording.
    func testReturnSendsARecordingUnderESM() {
        let document = LogDocument()
        document.log.operatingMode = .run
        let flow = EntryFlow(document: document)
        flow.voiceRecordings = [1: clip]
        // Empty call field in Run: F1 (CQ) is what Return sends.
        let outcome = flow.returnPressed(recordingsContext(), undoManager: nil)
        XCTAssertEqual(outcome, .send(index: 0, transmission: .recording(memory: 1, audio: clip, caption: "M1 CQ")))
    }

    // MARK: RTTY (design 2026-12-09, "Transmit")

    /// The station's digital mode, connected, ESM on — the RTTY path ready
    /// unless a test says otherwise.
    private func digitalContext(_ mode: String = "RTTY", rtty: RTTYPathStatus = .ready,
                                esm: Bool = true, cursor: ESM.Cursor = .call) -> EntryFlow.Context {
        var keying = KeyingSettings()
        keying.esmEnabled = esm
        return EntryFlow.Context(modeClass: .digital, rawMode: mode, radioConnected: true,
                                 cursor: cursor, keying: keying, rtty: rtty)
    }

    /// A CQP log in Run with an RTTY set of its own: F4 and F6–F8 empty, F5
    /// nothing RTTY can carry.
    private func rttyDocument() -> LogDocument {
        let document = cqpDocument(mode: .run)
        var sets = document.log.messages
        sets.rtty = MessageSets.RTTYMessages(
            run: ["CQ {MYCALL} {MYCALL} CQ", "{CALL} {RST} {EXCH} {EXCH}", "TU {MYCALL} CQ", "",
                  "[ ] é", "", "", ""],
            searchPounce: ["{MYCALL} {MYCALL}", "TU {RST} {EXCH} {EXCH}", "", "", "", "", "", ""])
        document.updateMessages(sets, undoManager: nil)
        return document
    }

    func testAnFKeyInRTTYSendsTheRTTYSetsExpandedText() {
        let flow = EntryFlow(document: rttyDocument())
        flow.entry.call = "W6ABC"
        XCTAssertEqual(flow.transmission(at: 0, context: digitalContext()), .rtty(text: "CQ KE5CW KE5CW CQ"))
        XCTAssertEqual(flow.transmission(at: 1, context: digitalContext()), .rtty(text: "W6ABC 599 TX TX"))
        XCTAssertEqual(flow.transmission(at: 2, context: digitalContext()), .rtty(text: "TU KE5CW CQ"))
    }

    /// A log with no RTTY set of its own sends the contest's RTTY defaults —
    /// never the CW set.
    func testTheContestsRTTYDefaultsStandInWhileTheLogHasNone() {
        let document = cqpDocument(mode: .run)
        XCTAssertNil(document.log.messages.rtty, "precondition: no RTTY set of its own")
        let flow = EntryFlow(document: document)
        let template = document.log.messages.rttyMessages(defaults: document.defaultRTTYMessages)
            .messages(for: .run)[0]
        let expected = flow.expandMacros(template, context: digitalContext())
        XCTAssertFalse(expected.isEmpty)
        XCTAssertEqual(flow.transmission(at: 0, context: digitalContext()), .rtty(text: expected))
        XCTAssertNotEqual(flow.transmission(at: 0, context: digitalContext()),
                          .rtty(text: flow.expandedMessage(at: 0, context: digitalContext())),
                          "the RTTY set, not the CW one")
    }

    /// An empty slot, and one holding only characters RTTY cannot carry,
    /// key nothing.
    func testAnRTTYKeyWithNothingSendableIsSilent() {
        let flow = EntryFlow(document: rttyDocument())
        XCTAssertEqual(flow.transmission(at: 3, context: digitalContext()), .silent)
        XCTAssertEqual(flow.transmission(at: 4, context: digitalContext()), .silent)
    }

    /// Not ready: every key is silent, Return does not send, and the row says
    /// why — never a fall back to CW or to anything else (Article 11).
    func testRTTYKeysAreSilentWhenThePathIsNotReady() {
        let flow = EntryFlow(document: rttyDocument())
        let context = digitalContext(rtty: .notReady(reason: "No radio connected."))
        for index in 0..<8 {
            XCTAssertEqual(flow.transmission(at: index, context: context), .silent, "F\(index + 1)")
        }
        XCTAssertFalse(flow.esmDrivesReturn(context))
        XCTAssertEqual(flow.digitalKeysNotice(context: context),
                       "RTTY keys send nothing: No radio connected.")
        XCTAssertNil(flow.digitalKeysNotice(context: digitalContext()), "ready: nothing to say")
    }

    /// FT8, FT4 and PSK31: every key is inert, with the reason. Red before
    /// 2026-12-10 — an F-key there fell through to `.cw` and the keyer sent
    /// the CW message.
    func testFT8FT4AndPSK31KeysAreInert() {
        let flow = EntryFlow(document: rttyDocument())
        flow.entry.call = "W6ABC"
        for mode in ["FT8", "FT4", "PSK31"] {
            for index in 0..<8 {
                XCTAssertEqual(flow.transmission(at: index, context: digitalContext(mode)), .silent,
                               "\(mode) F\(index + 1)")
            }
            XCTAssertFalse(flow.esmDrivesReturn(digitalContext(mode)), mode)
            XCTAssertNotNil(flow.digitalKeysNotice(context: digitalContext(mode)), mode)
        }
    }

    /// Nothing in any digital mode, ready or not, ever reaches `sendCW`.
    func testNoDigitalModeEverResolvesToCW() {
        for document in [rttyDocument(), cqpDocument(mode: .run), cqpDocument(mode: .searchPounce)] {
            let flow = EntryFlow(document: document)
            flow.entry.call = "W6ABC"
            for mode in ["RTTY", "FT8", "FT4", "PSK31"] {
                for rtty in [RTTYPathStatus.ready, .notReady(reason: "x")] {
                    for index in 0..<8 {
                        if case .cw = flow.transmission(at: index, context: digitalContext(mode, rtty: rtty)) {
                            XCTFail("\(mode) \(rtty) F\(index + 1) resolved to CW")
                        }
                    }
                }
            }
        }
    }

    /// The radio's own modem ready is RTTY ready: the keys, ESM's Return and
    /// the CQ send the RTTY set exactly as they do for tones — the road is
    /// the controller's business, never the entry row's — and FT8 stays
    /// inert.
    func testTheRadiosOwnModemReadyDrivesTheRTTYKeys() throws {
        let suite = "EntryFlowTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.radioID = "elecraft-k3"
        settings.portPath = "/dev/null"
        let radio = RadioController()
        radio.makeDriver = { _ in RadioControllerRTTYModemTests.ModemDriver() }
        radio.connect(settings: settings)
        defer { radio.disconnect() }
        radio.driverDidReportState(RadioState(frequencyHz: 14_085_000, rawMode: "RTTY", isTransmitting: false))
        XCTAssertTrue(radio.rttyUsesRadioModem, "precondition: the radio's own modem")
        let ready = radio.rttyStatus
        XCTAssertEqual(ready, .ready)

        let flow = EntryFlow(document: rttyDocument())
        flow.entry.call = "W6ABC"
        XCTAssertEqual(flow.transmission(at: 1, context: digitalContext(rtty: ready)), .rtty(text: "W6ABC 599 TX TX"))
        XCTAssertTrue(flow.esmDrivesReturn(digitalContext(rtty: ready)))
        XCTAssertEqual(flow.transmission(at: 0, context: digitalContext("FT8", rtty: ready)), .silent)
        XCTAssertFalse(flow.esmDrivesReturn(digitalContext("FT8", rtty: ready)))
        flow.entry.call = ""
        XCTAssertEqual(flow.returnPressed(digitalContext(rtty: ready), undoManager: nil),
                       .send(index: 0, transmission: .rtty(text: "CQ KE5CW KE5CW CQ")))
    }

    func testESMDrivesReturnInRTTYOnlyWhenReady() {
        let flow = EntryFlow(document: rttyDocument())
        XCTAssertTrue(flow.esmDrivesReturn(digitalContext()))
        XCTAssertFalse(flow.esmDrivesReturn(digitalContext(rtty: .notReady(reason: "x"))))
        XCTAssertFalse(flow.esmDrivesReturn(digitalContext(esm: false)), "ESM off")
    }

    /// Return in Run with the call field empty sends the RTTY CQ.
    func testReturnInRTTYUnderESMSendsTheRTTYCQ() {
        let flow = EntryFlow(document: rttyDocument())
        let outcome = flow.returnPressed(digitalContext(), undoManager: nil)
        XCTAssertEqual(outcome, .send(index: 0, transmission: .rtty(text: "CQ KE5CW KE5CW CQ")))
    }

    /// Not ready, Return is the plain log key it is on digital today: a call
    /// with no exchange logs nothing and sends nothing.
    func testReturnInRTTYWhenNotReadyNeitherSendsNorLogs() {
        let document = rttyDocument()
        let flow = EntryFlow(document: document)
        flow.entry.call = "W6ABC"
        let outcome = flow.returnPressed(digitalContext(rtty: .notReady(reason: "x")), undoManager: nil)
        XCTAssertEqual(outcome, .nothing)
        XCTAssertTrue(document.log.qsos.isEmpty)
    }

    /// The default context is not ready, so every context built before RTTY
    /// could send means what it did.
    func testTheDefaultContextIsNotReadyForRTTY() {
        XCTAssertFalse(EntryFlow.Context().rtty.isReady)
    }

    // MARK: Posture

    /// Every logged row is stamped from the log's own Run/S&P flag — the same
    /// one that picks the message set and decides what ⇧⌘S means. Without
    /// this the advisor's own-rate strands would have nothing to read, and
    /// their silence would look exactly like a quiet band.
    func testLoggedRowsAreStampedWithTheOperatingPosture() {
        for posture in OperatingMode.allCases {
            let flow = EntryFlow(document: cqpDocument(mode: posture))
            readyToLog(flow)
            guard case .logged(let rows, _) = flow.returnPressed(context(), undoManager: nil)
            else { return XCTFail("expected the contact to be logged") }
            XCTAssertEqual(rows.map(\.posture), [posture])
        }
    }

    /// Toggling mid-contest stamps the contacts on either side of it
    /// differently — which is the whole point of recording it per row rather
    /// than once per log.
    func testTogglingPostureMidContestSplitsTheLog() {
        let doc = cqpDocument(mode: .run)
        let flow = EntryFlow(document: doc)
        readyToLog(flow, call: "W6ABC", their: "SCLA")
        _ = flow.returnPressed(context(), undoManager: nil)

        doc.log.operatingMode = .searchPounce
        readyToLog(flow, call: "K6XYZ", their: "ALAM")
        _ = flow.returnPressed(context(), undoManager: nil)

        XCTAssertEqual(doc.log.qsos.map(\.posture), [.run, .searchPounce])
    }

    // MARK: POTA — the nil-party path (spec 2026-08-25 §entry row)

    /// A POTA activation log at one park — the dedicated-mode state after
    /// Contest Setup. No `PartyDefinition` resolves; the contest comes from
    /// the catalog.
    func potaDocument(parks: [String] = ["US-1111"]) -> LogDocument {
        let doc = LogDocument()
        doc.updateStation(
            StationProfile(callsign: "KE5CW"),
            location: .outOfState(location: ""),
            partyID: "pota",
            undoManager: nil
        )
        doc.log.myPotaRefs = parks
        return doc
    }

    // MARK: Special Event Station — the same nil-party path, no park

    /// An event log offers the State from the callbook as POTA does — the
    /// row trait asks for it, not the POTA flag — and logs the state and
    /// the note with no park and no exchange.
    func testAnEventLogOffersTheStateAndLogsStateAndNote() throws {
        let doc = LogDocument()
        doc.updateStation(
            StationProfile(callsign: "W1AW/5", operators: "KE5CW"),
            location: .outOfState(location: ""),
            partyID: "specialevent",
            undoManager: nil
        )
        let flow = EntryFlow(document: doc)
        XCTAssertNil(flow.party)
        XCTAssertEqual(flow.standaloneContest?.id, "specialevent")

        flow.entry.callTyped = "K1ABC"
        flow.callbookRecord = CallbookRecord(
            call: "K1ABC", name: "Ann", qth: nil, state: "ME", county: nil,
            grid: nil, country: nil, dxccID: nil, source: .qrz, fetchedAt: Date())
        XCTAssertEqual(flow.entry.stateTyped, "ME")
        XCTAssertTrue(flow.entry.stateIsAutoFilled)

        flow.entry.notesTyped = "First WAS-250 contact"
        guard case .logged(let rows, _) = flow.logContact(
            context(esm: false, connected: false), undoManager: nil) else {
            return XCTFail("an event contact needs only a call")
        }
        XCTAssertEqual(rows.count, 1)
        let row = try XCTUnwrap(doc.log.qsos.first)
        XCTAssertEqual(row.theirState, "ME")
        XCTAssertEqual(row.notes, "First WAS-250 contact")
        XCTAssertNil(row.myPotaRefs)
        XCTAssertNil(row.theirPotaRefs)
        XCTAssertEqual(row.callbook?.name, "Ann", "enrichFromCallbook stamps the row")
    }

    // MARK: ESM on a row whose only exchange is the call (special event, POTA)

    /// A special event log, set up and ready to work someone.
    func eventDocument(mode: OperatingMode) -> LogDocument {
        let doc = LogDocument()
        doc.updateStation(
            StationProfile(callsign: "W1AW/5", operators: "KE5CW"),
            location: .outOfState(location: ""),
            partyID: "specialevent",
            undoManager: nil
        )
        doc.log.operatingMode = mode
        return doc
    }

    /// What Return reads the cursor as when it sits in the given field.
    func cursorContext(_ field: EntryBar.Field) -> EntryFlow.Context {
        context(cursor: field.esmCursor(hasExchangeField: true))
    }

    /// **The State field arms TU** (operator report, 2026-12-13). A special
    /// event row has nothing to parse — the call and a prefilled report are
    /// the contact — so moving off the call into the State field is "I have
    /// him", exactly as moving into the exchange is in a party: the messages
    /// row lights F3 and Return logs and sends it. Pre-fix the row's status
    /// stayed `.idle` on this path, ESM read that as nothing copied, and
    /// Return went on sending F2 from every field.
    func testEventLogStateFieldArmsTUAndReturnLogsAndSendsIt() throws {
        let doc = eventDocument(mode: .run)
        let flow = EntryFlow(document: doc)
        let inState = cursorContext(.theirState)
        flow.entry.callTyped = "K1ABC"
        flow.revalidate(inState)

        XCTAssertEqual(flow.esmAction(inState), .logAndSend(index: 2))
        XCTAssertEqual(flow.pendingMessageIndex(inState), 2, "the messages row lights F3 (TU)")

        let tu = flow.expandedMessage(at: 2, context: inState)
        let outcome = flow.returnPressed(inState, undoManager: nil)
        guard case .logged(let rows, .cw(let keyed)) = outcome else {
            return XCTFail("Return in the State field must log and send TU, got \(outcome)")
        }
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(keyed, tu)
        XCTAssertEqual(doc.log.qsos.map(\.call), ["K1ABC"])
    }

    /// The rest of the rule, unchanged on this path: the call field only ever
    /// calls, an empty call is a CQ, and in S&P the field off the call logs
    /// and sends the report (F2).
    func testEventLogCallFieldStillCallsAndSearchPounceLogsWithTheReport() {
        let run = EntryFlow(document: eventDocument(mode: .run))
        XCTAssertEqual(run.esmAction(cursorContext(.theirState)), .sendMessage(index: 0),
                       "no call is no contact — CQ")
        run.entry.callTyped = "K1ABC"
        run.revalidate(cursorContext(.call))
        XCTAssertEqual(run.esmAction(cursorContext(.call)), .sendMessage(index: 1),
                       "the call field only ever calls")
        XCTAssertEqual(run.esmAction(cursorContext(.rstRcvd)), .logAndSend(index: 2),
                       "the reports are off the call too")

        let sp = EntryFlow(document: eventDocument(mode: .searchPounce))
        sp.entry.callTyped = "K1ABC"
        sp.revalidate(cursorContext(.theirState))
        XCTAssertEqual(sp.esmAction(cursorContext(.call)), .sendMessage(index: 0))
        XCTAssertEqual(sp.esmAction(cursorContext(.theirState)), .logAndSend(index: 1))
    }

    /// POTA shares the path: off the call, Return logs and sends TU — and a
    /// garbled park, which the Log button refuses, keeps Return calling
    /// rather than logging.
    func testPotaFieldsOffTheCallArmTUUnlessTheParkIsGarbled() throws {
        let (flow, doc) = try potaFlow()
        doc.log.operatingMode = .run
        flow.entry.callTyped = "W1AW"
        flow.revalidate(cursorContext(.theirState))
        XCTAssertEqual(flow.esmAction(cursorContext(.theirState)), .logAndSend(index: 2))
        XCTAssertEqual(flow.esmAction(cursorContext(.theirPark)), .logAndSend(index: 2))

        flow.entry.theirParkTyped = "USA-33"
        flow.revalidate(cursorContext(.theirPark))
        XCTAssertEqual(flow.esmAction(cursorContext(.theirPark)), .sendMessage(index: 1))
        let outcome = flow.returnPressed(cursorContext(.theirPark), undoManager: nil)
        if case .logged = outcome { XCTFail("a garbled park must not log, got \(outcome)") }
        XCTAssertTrue(doc.log.qsos.isEmpty)
    }

    func potaFlow(parks: [String] = ["US-1111"]) throws -> (EntryFlow, LogDocument) {
        let doc = potaDocument(parks: parks)
        let flow = EntryFlow(document: doc)
        XCTAssertNil(flow.party, "pota must resolve to no PartyDefinition")
        XCTAssertNotNil(flow.standaloneContest)
        return (flow, doc)
    }

    func testPotaLogsOneRowWithParksBothWays() throws {
        let (flow, doc) = try potaFlow()
        flow.entry.callTyped = "W1AW"
        flow.entry.theirParkTyped = "US-2222,US-3333"
        let outcome = flow.logContact(context(esm: false, connected: false),
                                      undoManager: nil)
        guard case .logged(let rows, _) = outcome else {
            return XCTFail("expected .logged, got \(outcome)")
        }
        XCTAssertEqual(rows.count, 1, "no county line in POTA — one row per contact")
        let q = try XCTUnwrap(doc.log.qsos.first)
        XCTAssertEqual(q.call, "W1AW")
        XCTAssertEqual(q.myPotaRefs, ["US-1111"])
        XCTAssertEqual(q.theirPotaRefs, ["US-2222", "US-3333"])
        XCTAssertEqual(q.rstSent, "599")
        XCTAssertEqual(q.myLoc, "", "no location element, no location")
        XCTAssertTrue(flow.entry.call.isEmpty, "row cleared for the next contact")
    }

    func testPotaHunterLogsWithNoOwnPark() throws {
        let (flow, doc) = try potaFlow(parks: [])
        flow.entry.callTyped = "K5ABC"
        flow.entry.theirParkTyped = "US-4444"
        guard case .logged = flow.logContact(context(esm: false, connected: false),
                                             undoManager: nil) else {
            return XCTFail("a hunter log must log without an own park — decision 1")
        }
        XCTAssertNil(doc.log.qsos.first?.myPotaRefs)
        XCTAssertEqual(doc.log.qsos.first?.theirPotaRefs, ["US-4444"])
    }

    func testPotaRefusesAGarbledPark() throws {
        let (flow, doc) = try potaFlow()
        flow.entry.callTyped = "W1AW"
        flow.entry.theirParkTyped = "USA-33"
        guard case .nothing = flow.logContact(context(esm: false, connected: false),
                                              undoManager: nil) else {
            return XCTFail("an unparseable park must refuse to log")
        }
        XCTAssertTrue(doc.log.qsos.isEmpty)
    }

    func testPotaDupeWarningIsPerDayAndPark() throws {
        let (flow, doc) = try potaFlow()
        let ctx = context(esm: false, connected: false)
        flow.entry.callTyped = "W1AW"
        guard case .logged = flow.logContact(ctx, undoManager: nil) else {
            return XCTFail("first contact must log")
        }
        // Same call, band, mode, same UTC day, same park: warned.
        flow.entry.callTyped = "W1AW"
        flow.revalidate(ctx)
        XCTAssertNotNil(flow.entry.dupeWarning)
        // Rove to a new park: the same station is new again.
        doc.log.myPotaRefs = ["US-9999"]
        flow.revalidate(ctx)
        XCTAssertNil(flow.entry.dupeWarning)
    }

    func testPotaLogsStateAndNotes() throws {
        let (flow, doc) = try potaFlow()
        flow.entry.callTyped = "W0ABC"
        flow.entry.stateTyped = "mo"
        flow.entry.notesTyped = "  2-fer, rain  "
        guard case .logged = flow.logContact(context(esm: false, connected: false),
                                             undoManager: nil) else {
            return XCTFail("must log")
        }
        let q = try XCTUnwrap(doc.log.qsos.first)
        XCTAssertEqual(q.theirState, "MO", "folded to caps like every token")
        XCTAssertEqual(q.notes, "2-fer, rain", "trimmed, case kept")
        XCTAssertTrue(flow.entry.stateTyped.isEmpty, "cleared for the next contact")
        XCTAssertTrue(flow.entry.notesTyped.isEmpty)
    }

    func testPotaStateComesBackForAKnownStation() throws {
        let (flow, _) = try potaFlow()
        let ctx = context(esm: false, connected: false)
        flow.entry.callTyped = "W0ABC"
        flow.entry.stateTyped = "MO"
        guard case .logged = flow.logContact(ctx, undoManager: nil) else {
            return XCTFail("first contact must log")
        }
        flow.entry.callTyped = "W0ABC"
        flow.callChanged(ctx)
        XCTAssertEqual(flow.entry.stateTyped, "MO",
                       "his state does not change between bands")
    }

    func testPotaLogStampsTheCallbookRecord() throws {
        let (flow, doc) = try potaFlow()
        flow.callbookRecord = CallbookRecord(
            call: "W1AW", name: "Bob", qth: "Newington", state: "CT",
            county: nil, grid: "FN31pr", country: nil, dxccID: nil,
            source: .qrz, fetchedAt: Date())
        flow.entry.callTyped = "W1AW"
        guard case .logged = flow.logContact(context(esm: false, connected: false),
                                             undoManager: nil) else {
            return XCTFail("must log")
        }
        let stamp = try XCTUnwrap(doc.log.qsos.first?.callbook)
        XCTAssertEqual(stamp.name, "Bob")
        XCTAssertEqual(stamp.state, "CT")
        XCTAssertEqual(stamp.source, "QRZ")
    }

    func testStampSkipsAMismatchedRecordAndPartyLogs() throws {
        // A stale record for another call must not stamp.
        let (flow, doc) = try potaFlow()
        flow.callbookRecord = CallbookRecord(
            call: "K9ZZZ", name: "Ann", qth: nil, state: nil, county: nil,
            grid: nil, country: nil, dxccID: nil, source: .hamqth, fetchedAt: Date())
        flow.entry.callTyped = "W1AW"
        _ = flow.logContact(context(esm: false, connected: false), undoManager: nil)
        XCTAssertNil(doc.log.qsos.first?.callbook)

        // A party log never stamps — enrichFromCallbook is POTA-only
        // (spec decision 4; the operator's own answer).
        let partyDoc = cqpDocument()
        let partyFlow = EntryFlow(document: partyDoc)
        partyFlow.callbookRecord = CallbookRecord(
            call: "W6ABC", name: "Cy", qth: nil, state: "CA", county: nil,
            grid: nil, country: nil, dxccID: nil, source: .qrz, fetchedAt: Date())
        readyToLog(partyFlow)
        _ = partyFlow.logContact(context(esm: false), undoManager: nil)
        XCTAssertNil(partyDoc.log.qsos.first?.callbook)
    }

    func testPotaShorthandParkLogsExpanded() throws {
        let (flow, doc) = try potaFlow()
        flow.entry.callTyped = "W1AW"
        flow.entry.theirParkTyped = "2222"
        guard case .logged = flow.logContact(context(esm: false, connected: false),
                                             undoManager: nil) else {
            return XCTFail("shorthand must expand and log")
        }
        XCTAssertEqual(doc.log.qsos.first?.theirPotaRefs, ["US-2222"])
    }

    // MARK: State offers (operator request, 2026-08-25): park > own log >
    // callbook, always as app-owned grey text the first keystroke takes.

    func testParkLocationOffersTheState() throws {
        let (flow, _) = try potaFlow()
        let ctx = context(esm: false, connected: false)
        flow.parkLocation = { $0 == "US-6653" ? "US-MI" : nil }
        flow.entry.callTyped = "W8EKM"
        flow.entry.theirParkTyped = "US-6653"
        flow.theirParkEdited()
        XCTAssertEqual(flow.entry.stateTyped, "MI",
                       "where he is sitting, not where he lives")
        XCTAssertTrue(flow.entry.stateIsAutoFilled)
        // The park's claim outranks the callbook's home state.
        flow.callbookRecord = CallbookRecord(
            call: "W8EKM", name: nil, qth: nil, state: "TX", county: nil,
            grid: nil, country: nil, dxccID: nil, source: .qrz, fetchedAt: Date())
        XCTAssertEqual(flow.entry.stateTyped, "MI")
        _ = ctx
    }

    func testCallbookOffersTheStateWhereNoParkDoes() throws {
        let (flow, _) = try potaFlow()
        flow.entry.callTyped = "W0ABC"
        flow.callbookRecord = CallbookRecord(
            call: "W0ABC", name: "Bob", qth: nil, state: "MO", county: nil,
            grid: nil, country: nil, dxccID: nil, source: .hamqth, fetchedAt: Date())
        XCTAssertEqual(flow.entry.stateTyped, "MO")
        XCTAssertTrue(flow.entry.stateIsAutoFilled)
        // A record for some other call claims nothing here.
        flow.entry.callTyped = "K5X"
        flow.callChanged(context(esm: false, connected: false))
        XCTAssertTrue(flow.entry.stateTyped.isEmpty,
                      "the offer left with the call it belonged to")
    }

    func testTypedStateIsNeverTouchedAndOwnLogOutranksCallbook() throws {
        let (flow, doc) = try potaFlow()
        let ctx = context(esm: false, connected: false)
        // He gave me OK on 20 m; QRZ thinks TX.
        flow.entry.callTyped = "W5XYZ"
        flow.entry.stateTyped = "OK"
        guard case .logged = flow.logContact(ctx, undoManager: nil) else {
            return XCTFail("first contact must log")
        }
        XCTAssertEqual(doc.log.qsos.first?.theirState, "OK")
        flow.callbookRecord = CallbookRecord(
            call: "W5XYZ", name: nil, qth: nil, state: "TX", county: nil,
            grid: nil, country: nil, dxccID: nil, source: .qrz, fetchedAt: Date())
        flow.entry.callTyped = "W5XYZ"
        flow.callChanged(ctx)
        XCTAssertEqual(flow.entry.stateTyped, "OK", "what he sent outranks the database")
        // Operator text is sacred: an offer never overwrites typing.
        flow.entry.stateTyped = "AR"
        flow.theirParkEdited()
        flow.callbookRecord = CallbookRecord(
            call: "W5XYZ", name: nil, qth: nil, state: "TX", county: nil,
            grid: nil, country: nil, dxccID: nil, source: .qrz, fetchedAt: Date())
        XCTAssertEqual(flow.entry.stateTyped, "AR")
    }

    func testStraddlingParkFallsThroughToTheNextSource() throws {
        let (flow, _) = try potaFlow()
        flow.parkLocation = { $0 == "US-0044" ? "US-TN,US-NC" : nil }
        flow.callbookRecord = CallbookRecord(
            call: "N4GSM", name: nil, qth: nil, state: "GA", county: nil,
            grid: nil, country: nil, dxccID: nil, source: .qrz, fetchedAt: Date())
        flow.entry.callTyped = "N4GSM"
        flow.entry.theirParkTyped = "US-0044"
        flow.theirParkEdited()
        XCTAssertEqual(flow.entry.stateTyped, "GA",
                       "a straddling park names no state; the callbook may")
    }

    func testHunterOnTheBoardBringsTheirParkAlong() throws {
        // An activator hunting me is spotted on the POTA board; his park
        // arrives with his call (operator report 2, 2026-08-25).
        let (flow, _) = try potaFlow()
        flow.parkOnBoard = { call in call == "W8EKM" ? "US-6653" : nil }
        flow.entry.callTyped = "W8EKM"
        flow.callChanged(context(esm: false, connected: false))
        XCTAssertEqual(flow.entry.theirParkTyped, "US-6653")
    }

    func testBoardParkNeverOverwritesTypedTextAndOutranksTheOldLog() throws {
        let (flow, doc) = try potaFlow()
        let ctx = context(esm: false, connected: false)
        // Logged him at US-1111 earlier; the board says he roved to US-2222.
        flow.entry.callTyped = "W8EKM"
        flow.entry.theirParkTyped = "US-1111"
        guard case .logged = flow.logContact(ctx, undoManager: nil) else {
            return XCTFail("first contact must log")
        }
        XCTAssertEqual(doc.log.qsos.first?.theirPotaRefs, ["US-1111"])
        flow.parkOnBoard = { _ in "US-2222" }
        flow.entry.callTyped = "W8EKM"
        flow.callChanged(ctx)
        XCTAssertEqual(flow.entry.theirParkTyped, "US-2222",
                       "the board is his own current claim — fresher than my old row")
        // Typed text is never overwritten, board or no board.
        flow.entry.theirParkTyped = "US-9999"
        flow.callChanged(ctx)
        XCTAssertEqual(flow.entry.theirParkTyped, "US-9999")
    }

    func testPotaTheirParkComesBackOnTheNextBand() throws {
        let (flow, _) = try potaFlow()
        let ctx = context(esm: false, connected: false)
        flow.entry.callTyped = "W1AW"
        flow.entry.theirParkTyped = "US-2222"
        guard case .logged = flow.logContact(ctx, undoManager: nil) else {
            return XCTFail("first contact must log")
        }
        flow.entry.callTyped = "W1AW"
        flow.callChanged(ctx)
        XCTAssertEqual(flow.entry.theirParkTyped, "US-2222",
                       "the park prefill must not be party-gated")
    }

    // MARK: Phone keys notice

    /// The message row's inline explanation for silent phone keys. Each case
    /// is the same guard `transmission(at:)` goes silent on, so the notice can
    /// only name a blocker that is really blocking — a KSQP phone afternoon
    /// was lost to bare dashes whose reason lived only in the Messages editor
    /// (2026-08-29).

    func testPhoneNoticeNamesAnUnreportedVoiceKeyer() throws {
        let flow = EntryFlow(document: cqpDocument())
        let ctx = EntryFlow.Context(modeClass: .phone, rawMode: "LSB", radioConnected: true,
                                    voiceMemoryCount: 0, phoneSource: .radioMemories)
        XCTAssertEqual(
            flow.phoneKeysNotice(context: ctx, voiceStatus: .unsupported),
            "Phone keys play the radio's voice memories, and it hasn't reported any — "
                + "disconnect and reconnect to ask again."
        )
    }

    func testPhoneNoticeNamesAMissingRecorderOption() throws {
        let flow = EntryFlow(document: cqpDocument())
        let ctx = EntryFlow.Context(modeClass: .phone, rawMode: "LSB", radioConnected: true,
                                    voiceMemoryCount: 0, phoneSource: .radioMemories)
        XCTAssertEqual(
            flow.phoneKeysNotice(context: ctx, voiceStatus: .notInstalled),
            "Phone keys play the radio's voice memories, and this radio's recorder isn't "
                + "installed — switch to Mac recordings in the Messages editor (⇧⌘V)."
        )
    }

    func testPhoneNoticeNamesAnUnreadyRecordingsPath() throws {
        let flow = EntryFlow(document: cqpDocument())
        let ctx = EntryFlow.Context(modeClass: .phone, rawMode: "USB", radioConnected: true,
                                    phoneSource: .recordings(ready: false))
        XCTAssertEqual(
            flow.phoneKeysNotice(context: ctx, voiceStatus: .unsupported),
            "Phone keys play recordings from this Mac, and the audio path isn't set up — "
                + "pick devices in the Messages editor (⇧⌘V), or switch to the radio's memories."
        )
    }

    /// A path withheld because the radio is not in a voice mode (2026-12-17,
    /// "Build the gate") says so, in the controller's words — not "pick
    /// devices", which would change nothing.
    func testPhoneNoticeGivesTheModeReasonForAWithheldPath() throws {
        let flow = EntryFlow(document: cqpDocument())
        flow.voiceRecordings[1] = VoiceAudio.silence(seconds: 0.1, sampleRate: 48_000)
        let reason = RadioController.recordingModeNotReportedReason
        let ctx = EntryFlow.Context(modeClass: .phone, rawMode: "USB", radioConnected: true,
                                    phoneSource: .recordings(ready: false),
                                    recordingsUnreadyReason: reason)
        XCTAssertEqual(flow.phoneKeysNotice(context: ctx, voiceStatus: .unsupported),
                       "Phone keys send nothing: \(reason)")
        XCTAssertEqual(flow.transmission(at: 0, context: ctx), .silent)
        var esm = ctx
        esm.keying.esmEnabled = true
        XCTAssertFalse(flow.esmDrivesReturn(esm), "ESM's Return logs; it plays nothing")
    }

    func testPhoneNoticeNamesAnEmptyRecordingLibrary() throws {
        let flow = EntryFlow(document: cqpDocument())
        let ctx = EntryFlow.Context(modeClass: .phone, rawMode: "USB", radioConnected: true,
                                    phoneSource: .recordings(ready: true))
        XCTAssertEqual(
            flow.phoneKeysNotice(context: ctx, voiceStatus: .unsupported),
            "Phone keys play recordings from this Mac, and none are recorded for this party — "
                + "record in the Messages editor (⇧⌘V), or switch to the radio's memories."
        )
    }

    /// A playable source shows no notice — and neither do CW, digital, or a
    /// disconnected radio, where silent keys are the intended state.
    func testPhoneNoticeIsSilentWheneverTheKeysCanPlay() throws {
        let flow = EntryFlow(document: cqpDocument())
        XCTAssertNil(flow.phoneKeysNotice(
            context: EntryFlow.Context(modeClass: .phone, rawMode: "LSB", radioConnected: true,
                                       voiceMemoryCount: 8, phoneSource: .radioMemories),
            voiceStatus: .available(count: 8)))
        flow.voiceRecordings[1] = VoiceAudio.silence(seconds: 0.1, sampleRate: 48_000)
        XCTAssertNil(flow.phoneKeysNotice(
            context: EntryFlow.Context(modeClass: .phone, rawMode: "USB", radioConnected: true,
                                       phoneSource: .recordings(ready: true)),
            voiceStatus: .unsupported))
        XCTAssertNil(flow.phoneKeysNotice(
            context: EntryFlow.Context(modeClass: .cw, rawMode: "CW", radioConnected: true),
            voiceStatus: .unsupported))
        XCTAssertNil(flow.phoneKeysNotice(
            context: EntryFlow.Context(modeClass: .phone, rawMode: "LSB", radioConnected: false,
                                       phoneSource: .radioMemories),
            voiceStatus: .unsupported))
    }
}
