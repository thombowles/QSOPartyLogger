import XCTest
@testable import QSOPartyLogger

/// The RTTY pane reaching the entry row (design 2026-12-09, "What the
/// operator sees": Keys, Ghost call, Click, Exchange offered; rulings R19,
/// R20): picking a call heard holds the text, the ghost follows the calls
/// heard and never takes itself, and what a station sends is offered — in
/// a Roundup log, on an injected clock, with bursts handed straight to the
/// store. Nothing here writes the call field but a key or a click.
@MainActor
final class RTTYCallsHeardTests: XCTestCase {

    // MARK: Fixtures

    private final class Clock { var now = Date(timeIntervalSince1970: 1_800_000_000) }

    private func store(_ clock: Clock) -> RTTYStore {
        let store = RTTYStore()
        store.now = { clock.now }
        store.callLists = RTTYCallLists(myCall: "KE5CW")
        return store
    }

    private func burst(_ text: String, id: UUID = UUID()) -> RTTYBurst {
        RTTYBurst(id: id, startedAt: 0,
                  characters: text.map { RTTYCharacter(character: $0, confidence: 1, time: 0) },
                  isComplete: true, alternates: [])
    }

    /// A Roundup log from Texas, W/VE side, in `mode`, set up to log.
    private func roundup(_ mode: OperatingMode) throws -> (EntryFlow, LogDocument) {
        let contest = try XCTUnwrap(ContestCatalog.loadBundled(bundle: .main).first { $0.id == "arrlrtty" })
        let doc = LogDocument()
        doc.updateStation(StationProfile(callsign: "KE5CW"), location: .outOfState(location: ""),
                          partyID: contest.id, undoManager: nil)
        doc.log.sideID = "wve"
        doc.log.sentExchange = ["rst": ["599"], "location": ["TX"]]
        doc.log.messages = MessageSets.defaults(for: contest, sideID: "wve")
        doc.log.operatingMode = mode
        let flow = EntryFlow(document: doc)
        flow.contestResolver = { $0 == contest.id ? contest : nil }
        return (flow, doc)
    }

    /// RTTY, connected, ESM on, the path ready.
    private func rtty(cursor: ESM.Cursor = .call, esm: Bool = true) -> EntryFlow.Context {
        var keying = KeyingSettings()
        keying.esmEnabled = esm
        return EntryFlow.Context(band: .m20, modeClass: .digital, rawMode: "RTTY", freqKHz: 14_085,
                                 radioConnected: true, cursor: cursor, keying: keying, rtty: .ready)
    }

    /// The ghost wiring the pane does, by hand: the store's best call into
    /// the flow.
    private func refreshGhost(_ flow: EntryFlow, _ store: RTTYStore, status: [String: SpotStatus] = [:]) {
        let best = store.ghost(status: { status[$0] ?? .unworked },
                               running: flow.document.log.operatingMode == .run)
        flow.updateHeardFrame(best, atKHz: 14_085.2)
    }

    // MARK: Keys: the selection (design "Keys"; ruling R20)

    func testTheFirstMoveSelectsTheNewestAndTheSelectionClampsAtBothEnds() {
        let clock = Clock()
        let store = store(clock)
        store.moveSelection(by: 1)
        XCTAssertNil(store.selectedCall, "nothing heard, nothing to select")
        store.receive(burst("CQ RU K5ZD K5ZD"))
        store.receive(burst("CQ RU N6RO N6RO"))
        XCTAssertEqual(store.heard.map(\.call), ["N6RO", "K5ZD"])

        store.moveSelection(by: 1)
        XCTAssertEqual(store.selectedCall, "N6RO", "the first press selects the newest, as the decode list does")
        store.moveSelection(by: 1)
        XCTAssertEqual(store.selectedCall, "K5ZD")
        store.moveSelection(by: 1)
        XCTAssertEqual(store.selectedCall, "K5ZD", "clamps at the oldest")
        store.moveSelection(by: -1)
        store.moveSelection(by: -1)
        XCTAssertEqual(store.selectedCall, "N6RO", "clamps at the newest — no deselect, as the decode list")
        store.moveSelection(by: Int.min)
        XCTAssertEqual(store.selectedCall, "N6RO")
    }

    func testLinesHoldWhileACallIsSelectedAndAllAppearInOrderOnRelease() {
        let clock = Clock()
        let store = store(clock)
        let open = UUID()
        store.receive(burst("CQ RU K5ZD K5ZD"))
        store.receive(burst("N6RO N6", id: open))
        store.moveSelection(by: 1)
        let held = store.shownLines
        XCTAssertEqual(held.count, 2)

        // Decoding goes on underneath: the open transmission grows, two more
        // arrive. None of it shows while the call is selected.
        store.receive(burst("N6RO N6RO", id: open))
        store.receive(burst("CQ RU W0YK W0YK"))
        store.receive(burst("TU 599 CA CA"))
        XCTAssertEqual(store.shownLines, held, "the shown lines do not advance")
        XCTAssertEqual(store.lines.count, 4, "decoding never stopped")

        store.releaseSelection(because: "test")
        XCTAssertNil(store.selectedCall)
        XCTAssertEqual(store.shownLines.map(\.text),
                       ["CQ RU K5ZD K5ZD", "N6RO N6RO", "CQ RU W0YK W0YK", "TU 599 CA CA"],
                       "every line, in order, the open one in its latest state")
    }

    func testTheSelectedCallLeavingTheRowReleasesIt() {
        let store = store(Clock())
        store.receive(burst("CQ RU K5ZD K5ZD"))
        store.moveSelection(by: 1)
        store.receive(burst("TU 599 TX TX"))
        store.clearHeard()
        XCTAssertNil(store.selectedCall)
        XCTAssertEqual(store.shownLines.count, 2, "the held line shows")
    }

    func testALoggedContactTakesItsCallOutOfTheRowAndReleases() {
        let store = store(Clock())
        store.receive(burst("CQ RU K5ZD K5ZD"))
        store.receive(burst("CQ RU N6RO N6RO"))
        store.moveSelection(by: 1)
        XCTAssertEqual(store.selectedCall, "N6RO")
        store.receive(burst("CQ RU W0YK W0YK"))

        store.contactLogged("k5zd")
        XCTAssertEqual(store.heard.map(\.call), ["W0YK", "N6RO"], "that call only — not the row")
        XCTAssertNil(store.selectedCall, "a contact logged releases the selection")
        XCTAssertEqual(store.shownLines.count, 3)
    }

    func testTakingTheCallReleasesTheSelection() throws {
        let (flow, _) = try roundup(.run)
        let store = store(Clock())
        store.receive(burst("K5ZD K5ZD"))
        store.moveSelection(by: 1)
        store.receive(burst("K5ZD 599 MA MA"))
        // What MainView does for ⇧⌘Return and for a click.
        flow.takeHeardCall(try XCTUnwrap(store.selectedCall), how: .key, rtty())
        store.releaseSelection(because: "taken")
        XCTAssertEqual(flow.entry.call, "K5ZD")
        XCTAssertEqual(store.shownLines.count, 2)
    }

    /// Esc releases, after its abort; only while the pane shows, only from
    /// the document.
    func testEscReleasesTheSelectionAsWellAsAborting() {
        let esc = KeyMonitorGate.response(keyCode: 53, command: false, focus: .document, repeatRunning: false,
                                          rttyPaneLive: true)
        XCTAssertTrue(esc.abortsTransmission, "Esc still aborts")
        XCTAssertTrue(esc.releasesHeardSelection)
        XCTAssertTrue(esc.consumesEvent)
        XCTAssertNil(esc.action)
        XCTAssertFalse(KeyMonitorGate.response(keyCode: 53, command: false, focus: .document,
                                               repeatRunning: false).releasesHeardSelection)
        let sheet = KeyMonitorGate.response(keyCode: 53, command: false, focus: .sheet, repeatRunning: false,
                                            rttyPaneLive: true)
        XCTAssertTrue(sheet.abortsTransmission)
        XCTAssertFalse(sheet.releasesHeardSelection, "a sheet owns the key")
        XCTAssertFalse(sheet.consumesEvent)
    }

    // MARK: Keys: shared with the decode list

    func testTheListKeysGoToTheCallsHeardWhileThePaneShows() {
        func action(_ key: UInt16, pane: Bool, list: Bool) -> KeyMonitorGate.Action? {
            KeyMonitorGate.response(keyCode: key, command: true, shift: true, focus: .document,
                                    repeatRunning: false, decodeListLive: list, rttyPaneLive: pane).action
        }
        XCTAssertEqual(action(126, pane: true, list: false), .moveHeardSelection(by: -1))
        XCTAssertEqual(action(125, pane: true, list: false), .moveHeardSelection(by: 1))
        XCTAssertEqual(action(36, pane: true, list: false), .takeHeardCall)
        XCTAssertEqual(action(76, pane: true, list: false), .takeHeardCall)
        // Hidden: the decode list's, exactly as before.
        XCTAssertEqual(action(126, pane: false, list: true), .moveDecodeSelection(by: -1))
        XCTAssertEqual(action(36, pane: false, list: true), .answerDecode)
        XCTAssertNil(action(126, pane: false, list: false))
        // Never both; were they, the pane — which shows only with the link down.
        XCTAssertEqual(action(36, pane: true, list: true), .takeHeardCall)
        // A shortcut: a running repeat is left alone.
        let during = KeyMonitorGate.response(keyCode: 125, command: true, shift: true, focus: .document,
                                             repeatRunning: true, rttyPaneLive: true)
        XCTAssertFalse(during.stopsRepeat)
        XCTAssertFalse(during.abortsTransmission)
    }

    func testShiftCommandTAlignsOnlyWhileThePaneShows() {
        XCTAssertEqual(KeyMonitorGate.action(keyCode: 17, command: true, shift: true), .alignRTTY)
        XCTAssertNil(KeyMonitorGate.action(keyCode: 17, command: true), "⌘T is left alone")
        XCTAssertNil(KeyMonitorGate.action(keyCode: 17, command: false, shift: true), "⇧T is a letter")
        let shown = KeyMonitorGate.response(keyCode: 17, command: true, shift: true, focus: .document,
                                            repeatRunning: true, rttyPaneLive: true)
        XCTAssertEqual(shown.action, .alignRTTY)
        XCTAssertTrue(shown.consumesEvent)
        XCTAssertFalse(shown.stopsRepeat, "a shortcut")
        let hidden = KeyMonitorGate.response(keyCode: 17, command: true, shift: true, focus: .document,
                                             repeatRunning: false)
        XCTAssertNil(hidden.action)
        XCTAssertFalse(hidden.consumesEvent, "outside RTTY it passes through")
    }

    /// ⌥⌘T is the Messages editor's test send; ⇧⌥⌘T must not also align.
    func testShiftOptionCommandTDoesNotAlign() {
        XCTAssertNil(KeyMonitorGate.action(keyCode: 17, command: true, shift: true, option: true))
        let r = KeyMonitorGate.response(keyCode: 17, command: true, shift: true, option: true, focus: .document,
                                        repeatRunning: false, rttyPaneLive: true)
        XCTAssertNil(r.action)
        XCTAssertFalse(r.consumesEvent)
    }

    /// Esc in a sheet while RTTY is on the air — the editor's test send —
    /// stops the message and is consumed, so the editor stays open with its
    /// edits; with nothing on the air Esc reaches Cancel as it always has.
    func testEscInASheetThatStopsRTTYLeavesTheSheetOpen() {
        let sending = KeyMonitorGate.response(keyCode: 53, command: false, focus: .sheet,
                                              repeatRunning: false, rttyPaneLive: true, rttySending: true)
        XCTAssertTrue(sending.abortsTransmission)
        XCTAssertTrue(sending.consumesEvent, "the sheet never sees it")
        XCTAssertNil(sending.action)
        XCTAssertFalse(sending.releasesHeardSelection, "a sheet owns the key")
        let idle = KeyMonitorGate.response(keyCode: 53, command: false, focus: .sheet,
                                           repeatRunning: false, rttyPaneLive: true, rttySending: false)
        XCTAssertTrue(idle.abortsTransmission)
        XCTAssertFalse(idle.consumesEvent, "Esc closes the sheet")
        // Any other key in a sheet is still the sheet's.
        let letter = KeyMonitorGate.response(keyCode: 0, command: false, focus: .sheet,
                                             repeatRunning: false, rttySending: true)
        XCTAssertFalse(letter.consumesEvent)
    }

    /// ⌘/ lists every new key, and the last-key line names what each did.
    func testTheShortcutHintsNameTheNewKeys() {
        let line = ShortcutLegend.line
        for key in ["⇧⌘↑", "⇧⌘↓", "⇧⌘Return", "⇧⌘T"] {
            XCTAssertTrue(line.contains(key), "legend lacks \(key): \(line)")
        }
        XCTAssertEqual(KeyDiagnostics.describe(.alignRTTY), "align RTTY")
        XCTAssertEqual(KeyDiagnostics.describe(.takeHeardCall), "take the selected call heard, else the ghost")
        XCTAssertEqual(KeyDiagnostics.describe(.moveHeardSelection(by: -1)), "calls heard up")
    }

    // MARK: The text, word by word

    /// A line heard is drawn as its words, each clickable; put back
    /// together they are the line as it was drawn whole.
    func testALineHeardIsItsWordsDrawnAsBefore() {
        let line = RTTYLine(id: UUID(), time: Date(),
                            characters: "\r\nCQ RU  K5ZD K5ZD".map { RTTYCharacter(character: $0, confidence: 1, time: 0) },
                            isOwn: false)
        let words = RTTYTextView.words(line, calls: ["K5ZD": .neededMultiplier])
        XCTAssertEqual(words.map(\.word), ["CQ", "RU", "K5ZD", "K5ZD"])
        let joined = words.reduce(into: RTTYTextView.timePrefix("18:04")) { $0 += $1.text }
        XCTAssertEqual(joined, RTTYTextView.attributed(line, calls: ["K5ZD": .neededMultiplier], time: "18:04"))
    }

    // MARK: The ghost call

    /// Searching: the heard ghost is taken by Return under ESM, as a spot's.
    func testSearchingReturnUnderESMTakesTheHeardGhostAsASpotsGhost() throws {
        let (flow, _) = try roundup(.searchPounce)
        let store = store(Clock())
        store.receive(burst("CQ RU K5ZD K5ZD"))
        refreshGhost(flow, store)
        XCTAssertEqual(flow.entry.callFrame?.call, "K5ZD")
        XCTAssertEqual(flow.entry.call, "", "a suggestion only")

        let outcome = flow.returnPressed(rtty(), undoManager: nil)
        XCTAssertEqual(flow.entry.call, "K5ZD")
        guard case .send(index: 0, transmission: .rtty) = outcome else {
            return XCTFail("S&P F1 — my call — with the call in the field, got \(outcome)")
        }
    }

    /// Running: Return on an empty call field is the CQ, ghost or no ghost
    /// (ruling R19); Space takes the ghost; after that Return is the exchange.
    func testRunningReturnIsTheCQWithAHeardGhostShowingAndSpaceTakesIt() throws {
        let clock = Clock()
        let (bare, _) = try roundup(.run)
        let withoutGhost = bare.returnPressed(rtty(), undoManager: nil)

        let (flow, _) = try roundup(.run)
        let store = store(clock)
        store.setTransmitting(true)
        store.setTransmitting(false)
        clock.now += 2
        store.receive(burst("K5ZD K5ZD"))
        refreshGhost(flow, store)
        XCTAssertEqual(flow.entry.callFrame?.call, "K5ZD", "drawn")

        let outcome = flow.returnPressed(rtty(), undoManager: nil)
        XCTAssertEqual(outcome, withoutGhost, "the same CQ as with no ghost")
        guard case .send(index: 0, transmission: .rtty) = outcome else { return XCTFail("the CQ, got \(outcome)") }
        XCTAssertEqual(flow.entry.call, "", "Return took nothing")
        XCTAssertEqual(flow.entry.callFrame?.call, "K5ZD", "still offered")

        XCTAssertTrue(flow.takeCallFrame(rtty()), "Space takes it")
        XCTAssertEqual(flow.entry.call, "K5ZD")
        guard case .send(index: 1, transmission: .rtty) = flow.returnPressed(rtty(), undoManager: nil) else {
            return XCTFail("with the call in, Return is ordinary ESM: the exchange")
        }
    }

    // MARK: ⇧⌘Return with nothing selected (ruling R21)

    /// A heard ghost drawn after this station's last transmission, in Run.
    private func runningWithAHeardGhost() throws -> (EntryFlow, RTTYStore) {
        let clock = Clock()
        let (flow, _) = try roundup(.run)
        let store = store(clock)
        store.setTransmitting(true)
        store.setTransmitting(false)
        clock.now += 2
        store.receive(burst("K5ZD K5ZD"))
        refreshGhost(flow, store)
        XCTAssertEqual(flow.entry.callFrame?.call, "K5ZD", "drawn")
        XCTAssertEqual(flow.entry.callFrame?.source, .heard)
        return (flow, store)
    }

    func testRunningShiftCommandReturnWithNothingSelectedTakesTheHeardGhost() throws {
        let (flow, store) = try runningWithAHeardGhost()
        XCTAssertNil(store.selectedCall)
        XCTAssertEqual(flow.takeHeardKey(selected: store.selectedCall, rtty()), .ghost("K5ZD"))
        XCTAssertEqual(flow.entry.call, "K5ZD", "in the call field, as Space puts it")
        XCTAssertFalse(store.isTransmitting, "nothing keyed")
    }

    func testSearchingShiftCommandReturnWithNothingSelectedTakesTheHeardGhost() throws {
        let (flow, _) = try roundup(.searchPounce)
        let store = store(Clock())
        store.receive(burst("CQ RU K5ZD K5ZD"))
        refreshGhost(flow, store)
        XCTAssertEqual(flow.entry.callFrame?.source, .heard)
        XCTAssertEqual(flow.takeHeardKey(selected: nil, rtty()), .ghost("K5ZD"))
        XCTAssertEqual(flow.entry.call, "K5ZD")
        XCTAssertFalse(store.isTransmitting, "nothing keyed")
    }

    func testASelectedCallWinsOverTheGhost() throws {
        let (flow, store) = try runningWithAHeardGhost()
        store.receive(burst("N6RO N6RO"))
        store.select("K5ZD")
        refreshGhost(flow, store)
        let ghost = try XCTUnwrap(flow.entry.callFrame?.call)
        let other = ghost == "K5ZD" ? "N6RO" : "K5ZD"
        XCTAssertEqual(flow.takeHeardKey(selected: other, rtty()), .selected(other))
        XCTAssertEqual(flow.entry.call, other)
    }

    func testASpotsGhostIsNotTakenWithNothingSelected() throws {
        let (flow, _) = try roundup(.searchPounce)
        flow.updateCallFrame(Spot(call: "W1AW", freqKHz: 14_085.2, spotter: "N0AX", comment: "",
                                  receivedAt: Date(), source: .cluster))
        XCTAssertEqual(flow.entry.callFrame?.call, "W1AW")
        XCTAssertEqual(flow.takeHeardKey(selected: nil, rtty()), .nothing)
        XCTAssertEqual(flow.entry.call, "", "a spot's ghost is Space's alone")
    }

    func testNoGhostAndNothingSelectedChangesNothing() throws {
        let (flow, _) = try roundup(.run)
        XCTAssertNil(flow.entry.callFrame)
        XCTAssertEqual(flow.takeHeardKey(selected: nil, rtty()), .nothing)
        XCTAssertEqual(flow.entry.call, "")
    }

    func testACallInTheFieldAndNothingSelectedChangesNothing() throws {
        let (flow, _) = try runningWithAHeardGhost()
        flow.entry.callTyped = "W5XYZ"
        flow.callChanged(rtty())
        flow.entry.callFrame = Spot(call: "K5ZD", freqKHz: 0, spotter: "", comment: "",
                                    receivedAt: Date(), source: .heard)
        XCTAssertEqual(flow.takeHeardKey(selected: nil, rtty()), .nothing)
        XCTAssertEqual(flow.entry.call, "W5XYZ", "the call typed stays")
    }

    func testRunningACallHeardBeforeTheLastTransmissionEndedIsNoGhost() throws {
        let clock = Clock()
        let (flow, _) = try roundup(.run)
        let store = store(clock)
        store.receive(burst("K5ZD K5ZD"))
        refreshGhost(flow, store)
        XCTAssertNil(flow.entry.callFrame, "no transmission this session: no ghost in Run")

        clock.now += 5
        store.setTransmitting(true)
        refreshGhost(flow, store)
        XCTAssertNil(flow.entry.callFrame)
        store.setTransmitting(false)
        refreshGhost(flow, store)
        XCTAssertNil(flow.entry.callFrame, "heard before the transmission ended")

        clock.now += 1
        store.receive(burst("N6RO N6RO"))
        refreshGhost(flow, store)
        XCTAssertEqual(flow.entry.callFrame?.call, "N6RO")
    }

    /// Searching: a call heard 30 s ago outranks the spot under the VFO; at
    /// 31 s the spot is back.
    func testSearchingAHeardCallOutranksTheSpotForThirtySeconds() throws {
        let clock = Clock()
        let (flow, _) = try roundup(.searchPounce)
        flow.now = { clock.now }
        let store = store(clock)
        flow.updateCallFrame(Spot(call: "W1AW", freqKHz: 14_085.2, spotter: "N0AX", comment: "",
                                  receivedAt: clock.now, source: .cluster))
        XCTAssertEqual(flow.entry.callFrame?.call, "W1AW")
        store.receive(burst("CQ RU K5ZD K5ZD"))
        refreshGhost(flow, store)
        XCTAssertEqual(flow.entry.callFrame?.call, "K5ZD")
        clock.now += 30
        refreshGhost(flow, store)
        XCTAssertEqual(flow.entry.callFrame?.call, "K5ZD")
        clock.now += 1
        refreshGhost(flow, store)
        XCTAssertEqual(flow.entry.callFrame?.call, "W1AW")
        flow.updateCallFrame(nil)
        XCTAssertEqual(flow.entry.callFrame?.call, "K5ZD", "no spot: the older heard call")
    }

    func testAWorkedCallIsNeverTheGhost() throws {
        let (flow, _) = try roundup(.searchPounce)
        let store = store(Clock())
        store.receive(burst("CQ RU K5ZD K5ZD"))
        refreshGhost(flow, store, status: ["K5ZD": .worked])
        XCTAssertNil(flow.entry.callFrame)
        XCTAssertEqual(store.heard.map(\.call), ["K5ZD"], "it stays in the row, grey")
    }

    // MARK: Nothing writes the call field by itself

    func testNothingButAKeyOrAClickWritesTheCallField() throws {
        let clock = Clock()
        for mode in [OperatingMode.run, .searchPounce] {
            let (flow, _) = try roundup(mode)
            flow.now = { clock.now }
            let store = store(clock)
            store.setTransmitting(true)
            store.setTransmitting(false)
            for text in ["CQ RU K5ZD K5ZD", "N6RO N6RO", "W0YK 599 CA CA", "TU 599 MA MA"] {
                clock.now += 3
                store.receive(burst(text))
                refreshGhost(flow, store)
                flow.offerHeardExchange(RTTYOfferWords.words(in: text, call: flow.entry.callNormalized,
                                                             otherCalls: Set(store.heard.map(\.call))) ?? [],
                                        rtty())
                XCTAssertEqual(flow.entry.call, "", "\(mode): a burst arriving")
            }
            XCTAssertNotNil(flow.entry.callFrame, "\(mode): the ghost changed and is showing")
            store.moveSelection(by: 1)
            store.moveSelection(by: 1)
            clock.now += 40
            refreshGhost(flow, store)
            store.releaseSelection(because: "test")
            XCTAssertEqual(flow.entry.call, "", "\(mode): a selection moving, the clock, a release")
            XCTAssertEqual(flow.entry.elementValue("location"), "", "\(mode): no call, no offer")
        }
    }

    // MARK: Clicks

    func testAClickOnACallIsTakeAndOnAnyOtherWordAnOffer() {
        XCTAssertEqual(RTTYPaneSlot.click(on: "k5zd", heard: ["N6RO", "K5ZD"]), .take("K5ZD"))
        XCTAssertEqual(RTTYPaneSlot.click(on: "CA", heard: ["N6RO", "K5ZD"]), .offer("CA"))
        XCTAssertEqual(RTTYPaneSlot.click(on: "W1AW", heard: []), .offer("W1AW"),
                       "a word not in the row is not a call heard")
    }

    /// A click on a call does what ⇧⌘Return does: the same row, either way.
    func testAClickedCallFillsTheRowAsTheKeyDoes() throws {
        let (byKey, _) = try roundup(.run)
        let (byClick, _) = try roundup(.run)
        for flow in [byKey, byClick] { flow.entry.callTyped = "W1A"; flow.callChanged(rtty()) }
        byKey.takeHeardCall("K5ZD", how: .key, rtty())
        byClick.takeHeardCall("K5ZD", how: .click, rtty())
        XCTAssertEqual(byKey.entry.call, "K5ZD")
        XCTAssertEqual(byClick.entry.call, byKey.entry.call)
        XCTAssertEqual(byClick.entry.callIsAutoFilled, byKey.entry.callIsAutoFilled)
        XCTAssertEqual(byClick.entry.exchangeStatus, byKey.entry.exchangeStatus)
    }

    func testAClickedWordGoesToTheFieldItFitsAndAWordFittingNoneDoesNothing() throws {
        let (flow, _) = try roundup(.searchPounce)
        flow.takeHeardCall("K5ZD", how: .key, rtty())
        flow.offerHeardExchange(["HELLO"], clicked: true, rtty())
        XCTAssertEqual(flow.entry.elementValue("location"), "")
        XCTAssertFalse(flow.entry.hasHeardOffer)
        flow.offerHeardExchange(["MA"], clicked: true, rtty())
        XCTAssertEqual(flow.entry.elementValue("location"), "MA")
        XCTAssertTrue(flow.entry.elementIsHeard("location"))
    }

    // MARK: The offered exchange

    func testTheNextBurstFillsTheReceivedFieldsAsOffered() throws {
        let (flow, _) = try roundup(.run)
        flow.takeHeardCall("K5ZD", how: .key, rtty())
        flow.offerHeardExchange(["TU", "599", "MA", "MA"], rtty())
        XCTAssertEqual(flow.entry.elementValue("location"), "MA")
        XCTAssertTrue(flow.entry.elementIsHeard("location"))
        XCTAssertFalse(flow.entry.hasOperatorText, "an offer is not the operator's text")
        XCTAssertEqual(flow.entry.call, "K5ZD")
    }

    func testTypingInAFieldReplacesTheOfferAndAnotherBurstLeavesItAlone() throws {
        let (flow, _) = try roundup(.run)
        flow.takeHeardCall("K5ZD", how: .key, rtty())
        flow.offerHeardExchange(["599", "MA"], rtty())
        flow.entry.setElementValue("NH", for: "location")
        flow.revalidate(rtty())
        XCTAssertFalse(flow.entry.elementIsHeard("location"), "typed: his now")
        flow.offerHeardExchange(["599", "CT", "CT"], rtty())
        XCTAssertEqual(flow.entry.elementValue("location"), "NH", "an offer never overwrites what he typed")
    }

    func testLoggingAcceptsTheOffer() throws {
        let (flow, doc) = try roundup(.run)
        flow.takeHeardCall("K5ZD", how: .key, rtty())
        flow.offerHeardExchange(["599", "MA", "MA"], rtty())
        guard case .logged(let rows, _) = flow.logContact(rtty(), undoManager: nil) else {
            return XCTFail("the offered row logs")
        }
        XCTAssertEqual(rows.first?.rcvd["location"], "MA")
        XCTAssertEqual(doc.log.qsos.last?.call, "K5ZD")
        XCTAssertFalse(flow.entry.hasHeardOffer, "the row is clear for the next")
    }

    /// Heard off the air outranks what the app knew of the station (this log,
    /// earlier logs, the call history file); the operator outranks both.
    func testAnOfferOutranksPrefillButNeverTypedText() throws {
        let (flow, _) = try roundup(.run)
        flow.takeHeardCall("K5ZD", how: .key, rtty())
        flow.offerHeardExchange(["599", "MA"], rtty())
        flow.logContact(rtty(), undoManager: nil)
        // K5ZD again, as on another band: this log offers MA (grey).
        flow.takeHeardCall("K5ZD", how: .key, rtty())
        XCTAssertEqual(flow.entry.elementValue("location"), "MA")
        XCTAssertTrue(flow.entry.elementIsAutoFilled("location"))
        XCTAssertFalse(flow.entry.elementIsHeard("location"), "a prefill, not heard")
        flow.offerHeardExchange(["599", "NH"], rtty())
        XCTAssertEqual(flow.entry.elementValue("location"), "NH", "heard replaces the prefill")
        XCTAssertTrue(flow.entry.elementIsHeard("location"))
        // A prefill refresh — a keystroke in the call field — keeps the heard value.
        flow.callChanged(rtty())
        XCTAssertEqual(flow.entry.elementValue("location"), "NH")
    }

    func testANewCallTakesTheHeardOffersBack() throws {
        let (flow, _) = try roundup(.run)
        flow.takeHeardCall("K5ZD", how: .key, rtty())
        flow.offerHeardExchange(["579", "MA"], rtty())
        XCTAssertEqual(flow.entry.rstRcvd, "579")
        XCTAssertTrue(flow.entry.rstRcvdIsHeard)
        flow.entry.callTyped = "K5Z"
        flow.callChanged(rtty())
        XCTAssertEqual(flow.entry.elementValue("location"), "")
        XCTAssertEqual(flow.entry.rstRcvd, ModeClass.digital.defaultRST, "the report back to the default")
        XCTAssertFalse(flow.entry.hasHeardOffer)
    }

    // MARK: Tabbing through an offered field (design, "Exchange offered")

    func testTabbingThroughAnOfferedFieldAcceptsIt() throws {
        let (flow, _) = try roundup(.run)
        flow.takeHeardCall("K5ZD", how: .key, rtty())
        flow.offerHeardExchange(["599", "MA"], rtty())
        flow.operatorLeftField("location")
        XCTAssertFalse(flow.entry.elementIsHeard("location"), "accepted: no longer an offer")
        XCTAssertFalse(flow.entry.elementIsAutoFilled("location"), "drawn as entered, not grey or blue")
        XCTAssertEqual(flow.entry.elementValue("location"), "MA")
        flow.offerHeardExchange(["599", "CT", "CT"], rtty())
        XCTAssertEqual(flow.entry.elementValue("location"), "MA", "a later transmission does not replace it")
    }

    func testAnOfferedFieldNeverVisitedIsStillReplaced() throws {
        let (flow, _) = try roundup(.run)
        flow.takeHeardCall("K5ZD", how: .key, rtty())
        flow.offerHeardExchange(["599", "MA"], rtty())
        flow.operatorLeftField("rst")
        flow.offerHeardExchange(["599", "CT"], rtty())
        XCTAssertEqual(flow.entry.elementValue("location"), "CT", "the focus never left it: still an offer")
        XCTAssertTrue(flow.entry.elementIsHeard("location"))
    }

    /// An accepted report stays, even when it is the mode's default.
    func testTabbingThroughAnOfferedReportAcceptsIt() throws {
        let (flow, _) = try roundup(.run)
        flow.takeHeardCall("K5ZD", how: .key, rtty())
        flow.offerHeardExchange(["599", "MA"], rtty())
        XCTAssertTrue(flow.entry.rstRcvdIsHeard)
        flow.operatorLeftField("rst")
        XCTAssertFalse(flow.entry.rstRcvdIsHeard, "drawn as entered")
        flow.offerHeardExchange(["579"], rtty())
        XCTAssertEqual(flow.entry.rstRcvd, "599", "accepted: a later report does not replace it")
    }

    func testAcceptedByTabIsLoggedAndANewCallStartsFresh() throws {
        let (flow, _) = try roundup(.run)
        flow.takeHeardCall("K5ZD", how: .key, rtty())
        flow.offerHeardExchange(["599", "MA"], rtty())
        flow.operatorLeftField("location")
        guard case .logged(let rows, _) = flow.logContact(rtty(), undoManager: nil) else {
            return XCTFail("the accepted row logs")
        }
        XCTAssertEqual(rows.first?.rcvd["location"], "MA")
        flow.takeHeardCall("N6RO", how: .key, rtty())
        flow.offerHeardExchange(["599", "CA"], rtty())
        XCTAssertTrue(flow.entry.elementIsHeard("location"), "the next station's offer is an offer again")
    }

    /// Focus the app moves — taking a call, logging, a wipe, a keystroke's
    /// revalidation — never comes through `operatorLeftField`, and leaves an
    /// offer an offer.
    func testFocusTheAppMovesAcceptsNothing() throws {
        let (flow, _) = try roundup(.run)
        flow.takeHeardCall("K5ZD", how: .key, rtty())
        flow.offerHeardExchange(["599", "MA"], rtty())
        flow.revalidate(rtty())
        flow.callChanged(rtty())
        XCTAssertTrue(flow.entry.elementIsHeard("location"))
        flow.offerHeardExchange(["599", "CT"], rtty())
        XCTAssertEqual(flow.entry.elementValue("location"), "CT")
    }

    /// Which field a key left, as an element id: the element fields by their
    /// own id, the received report and number by the form; nothing else.
    func testTheFieldLeftMapsToItsElement() throws {
        let (flow, _) = try roundup(.run)
        let form = try XCTUnwrap(flow.contestForm)
        XCTAssertEqual(EntrySection.elementID(leaving: .element("location"), form: form), "location")
        XCTAssertEqual(EntrySection.elementID(leaving: .rstRcvd, form: form), "rst")
        XCTAssertEqual(EntrySection.elementID(leaving: .serialRcvd, form: form), "serial")
        XCTAssertNil(EntrySection.elementID(leaving: .call, form: form))
        XCTAssertNil(EntrySection.elementID(leaving: .rstSent, form: form))
        XCTAssertNil(EntrySection.elementID(leaving: .element("location"), form: nil), "a party: nothing")
    }

    /// Without a heard offer on the row — every row outside RTTY — leaving a
    /// field changes nothing at all.
    func testLeavingAFieldWithNoOfferChangesNothing() throws {
        let (flow, _) = try roundup(.run)
        flow.entry.callTyped = "K5ZD"
        flow.callChanged(rtty())
        flow.entry.setElementValue("MA", for: "location")
        let before = flow.entry.values(for: try XCTUnwrap(flow.contestForm))
        let typed = flow.entry.hasOperatorText
        flow.operatorLeftField("location")
        flow.operatorLeftField("rst")
        XCTAssertEqual(flow.entry.values(for: try XCTUnwrap(flow.contestForm)), before)
        XCTAssertEqual(flow.entry.hasOperatorText, typed)
    }

    /// The same offer again — a transmission rewritten as it arrives, up to
    /// four times a second — writes nothing, so nothing drawn from the row
    /// is invalidated (the house rule: write only what moved).
    func testAnIdenticalOfferNotifiesNothing() throws {
        let (flow, _) = try roundup(.run)
        let form = try XCTUnwrap(flow.contestForm)
        flow.takeHeardCall("DL1ABC", how: .key, rtty())
        let values = ["rst": "599", "serial": "2084"]
        XCTAssertEqual(flow.entry.offerHeard(values, call: "DL1ABC", form: form, defaultRST: "599").sorted(),
                       ["rst", "serial"])
        final class Flag: @unchecked Sendable { var tripped = false }
        let invalidated = Flag()
        withObservationTracking {
            _ = flow.entry.rstRcvd
            _ = flow.entry.serialRcvd
            _ = flow.entry.rstRcvdIsHeard
            _ = flow.entry.serialRcvdIsHeard
            _ = flow.entry.hasHeardOffer
        } onChange: {
            invalidated.tripped = true
        }
        _ = flow.entry.offerHeard(values, call: "DL1ABC", form: form, defaultRST: "599")
        XCTAssertFalse(invalidated.tripped, "an identical offer wrote to the row")
    }

    /// A DX station's number is offered into the number field, and the row
    /// does not count it as typed: tuning may still take the row back.
    func testADXSerialIsOfferedAsHeard() throws {
        let (flow, _) = try roundup(.run)
        flow.takeHeardCall("DL1ABC", how: .key, rtty())
        flow.offerHeardExchange(["599", "WPIR"], rtty())
        XCTAssertEqual(flow.entry.serialRcvd, "2084", "the number sent in letters, read as its figures")
        XCTAssertTrue(flow.entry.serialRcvdIsHeard)
        XCTAssertFalse(flow.entry.hasOperatorText)
        flow.entry.serialRcvd = "2049"
        XCTAssertFalse(flow.entry.serialRcvdIsHeard, "typed over: his")
        flow.offerHeardExchange(["599", "QRZ", "0042"], rtty())
        XCTAssertEqual(flow.entry.serialRcvd, "2049")
    }

    // MARK: Align (⇧⌘T)

    func testTheAlignTargetFollowsTheSideband() {
        // Lower sideband: a signal higher in the audio is lower on the band.
        XCTAssertEqual(RadioController.alignTargetHz(markHz: 14_083_000, relation: .markBelowDial(hz: 2125),
                                                     offsetHz: 23.6), 14_082_976)
        XCTAssertEqual(RadioController.alignTargetHz(markHz: 14_083_000, relation: .markBelowDial(hz: 2125),
                                                     offsetHz: -12.4), 14_083_012)
        XCTAssertEqual(RadioController.alignTargetHz(markHz: 14_083_000, relation: .markAboveDial(hz: 2125),
                                                     offsetHz: 23.6), 14_083_024)
        XCTAssertNil(RadioController.alignTargetHz(markHz: 14_083_000, relation: .markIsDial(audio: nil), offsetHz: 20))
    }

    /// A radio that shows the mark and says which way its audio runs: the
    /// same rule as the sideband it names.
    func testTheAlignTargetFollowsTheStatedSenseWhenTheMarkIsTheDial() {
        XCTAssertEqual(RadioController.alignTargetHz(markHz: 14_083_000, relation: .markIsDial(audio: .lower),
                                                     offsetHz: 23.6), 14_082_976)
        XCTAssertEqual(RadioController.alignTargetHz(markHz: 14_083_000, relation: .markIsDial(audio: .lower),
                                                     offsetHz: -12.4), 14_083_012)
        XCTAssertEqual(RadioController.alignTargetHz(markHz: 14_083_000, relation: .markIsDial(audio: .upper),
                                                     offsetHz: 23.6), 14_083_024)
    }

    /// An Align moves the dial by at most the decoder's ±60 Hz: inside the
    /// default digital tolerance, so Run stays Run.
    func testAnAlignWithinTheTrackingRangeKeepsRun() {
        let tolerance = TuningDistances.defaultTolerance.digitalHz
        let leave = TuningDistances.defaultLeaveRun.digitalHz
        let zone = TuningPolicy.zone(vfoHz: 14_085_125 + 60, cqHz: 14_085_125, toleranceHz: tolerance, leaveHz: leave)
        XCTAssertEqual(zone, TuningPolicy.Zone.onFrequency)
        XCTAssertNil(TuningPolicy.modeChange(from: .onFrequency, to: zone, mode: .run,
                                             leaveEnabled: true, returnEnabled: true))
    }
}
