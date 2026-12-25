import XCTest
@testable import QSOPartyLogger

final class LogDocumentTests: XCTestCase {

    /// Regression: `DocumentGroup`'s new-document factory runs on a background
    /// dispatch queue. `LogDocument()` must be constructible off the main
    /// thread — an earlier version wrapped it in `MainActor.assumeIsolated`,
    /// which tripped a dispatch assertion and crashed on launch.
    func testConstructsOffMainThread() {
        let done = expectation(description: "constructed off main")
        DispatchQueue.global(qos: .userInitiated).async {
            XCTAssertFalse(Thread.isMainThread, "must exercise the background path")
            let document = LogDocument()
            XCTAssertEqual(document.log.partyID, "ksqp")
            XCTAssertEqual(document.log.qsos.count, 0)
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
    }

    func testSavedStationProfileReadIsThreadSafe() {
        // Reading the persisted profile must not require the main actor.
        let done = expectation(description: "read off main")
        DispatchQueue.global().async {
            _ = LogDocument.savedStationProfile()  // may be nil; must not crash
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
    }

    // MARK: Message defaults follow the party (2026-07-25)

    /// A new document starts at ksqp and the operator picks the real party in
    /// Contest Setup, so the macros have to follow that choice — deriving them
    /// at init alone would give a CQP operator Kansas's macros.
    @MainActor
    func testUntouchedMacrosFollowThePartyChosenInSetup() throws {
        let doc = LogDocument()
        XCTAssertEqual(doc.log.partyID, "ksqp")
        XCTAssertEqual(doc.log.messages, MessageSets.standard, "precondition")

        doc.updateStation(
            StationProfile(), location: .outOfState(location: "TX"),
            partyID: "cqp", undoManager: nil
        )
        XCTAssertEqual(doc.log.messages.run[1], "{CALL} {SERIAL} {EXCH}")
        XCTAssertEqual(
            doc.log.messages,
            MessageSets.defaults(for: PartyCatalog.party(id: "cqp"))
        )
    }

    @MainActor
    func testCustomisedMacrosSurviveAPartyChange() throws {
        let doc = LogDocument()
        var custom = MessageSets.standard
        custom.run[0] = "CQ CQP {MYCALL} {MYCALL}"
        doc.log.messages = custom

        doc.updateStation(
            StationProfile(), location: .outOfState(location: "TX"),
            partyID: "cqp", undoManager: nil
        )
        XCTAssertEqual(doc.log.messages, custom,
                       "an edited set encodes an on-air habit; it is not ours to rewrite")
    }

    /// Undo must be an exact inverse: a Kansas log must not keep California
    /// macros after the party change is undone.
    @MainActor
    func testUndoRestoresBothPartyAndMacros() throws {
        let doc = LogDocument()
        let undo = UndoManager()
        doc.updateStation(
            StationProfile(), location: .outOfState(location: "TX"),
            partyID: "cqp", undoManager: undo
        )
        XCTAssertEqual(doc.log.messages.run[1], "{CALL} {SERIAL} {EXCH}", "precondition")

        undo.undo()
        XCTAssertEqual(doc.log.partyID, "ksqp")
        XCTAssertEqual(doc.log.messages, MessageSets.standard)
    }

    /// The open path: a CQP log saved before this change carries the old fixed
    /// report macros, and gets upgraded.
    func testOpeningACQPLogUpgradesUntouchedMacros() {
        var saved = ContestLog(partyID: "cqp")
        saved.messages = MessageSets.standard
        let opened = LogDocument.upgradingUntouchedMessages(saved)
        XCTAssertEqual(opened.messages.run[1], "{CALL} {SERIAL} {EXCH}")
    }

    func testOpeningACQPLogLeavesEditedMacrosAlone() {
        var saved = ContestLog(partyID: "cqp")
        var custom = MessageSets.standard
        custom.run[1] = "{CALL} 5NN {EXCH} HI HI"
        saved.messages = custom
        XCTAssertEqual(LogDocument.upgradingUntouchedMessages(saved).messages, custom)
    }

    func testOpeningAReportPartyLogChangesNothing() {
        var saved = ContestLog(partyID: "ksqp")
        saved.messages = MessageSets.standard
        XCTAssertEqual(
            LogDocument.upgradingUntouchedMessages(saved).messages, MessageSets.standard
        )
    }

    /// Re-opening an already-upgraded log is a no-op, not a second rewrite.
    func testOpeningAnAlreadyUpgradedLogIsIdempotent() {
        var saved = ContestLog(partyID: "cqp")
        saved.messages = MessageSets.defaults(for: PartyCatalog.party(id: "cqp"))
        let once = LogDocument.upgradingUntouchedMessages(saved)
        XCTAssertEqual(once.messages, saved.messages)
        XCTAssertEqual(LogDocument.upgradingUntouchedMessages(once).messages, saved.messages)
    }

    /// Two party changes without an intervening report party. After the first
    /// hop the stored set is untouched *for CQP* but is no longer `.standard`,
    /// so only the `defaults(for: oldParty)` baseline still recognises it as
    /// unedited. Comparing against `.standard` here would strand a CQP
    /// operator's macros on a Kansas log.
    @MainActor
    func testUntouchedMacrosFollowAHopBetweenPartiesOfDifferentShape() throws {
        let doc = LogDocument()
        doc.updateStation(
            StationProfile(), location: .outOfState(location: "TX"),
            partyID: "cqp", undoManager: nil
        )
        XCTAssertEqual(
            doc.log.messages, MessageSets.defaults(for: PartyCatalog.party(id: "cqp")),
            "precondition: untouched, in CQP's shape, and no longer .standard"
        )

        doc.updateStation(
            StationProfile(), location: .outOfState(location: "TX"),
            partyID: "ksqp", undoManager: nil
        )
        XCTAssertEqual(doc.log.messages.run[1], "{CALL} {RST} {EXCH}")
        XCTAssertEqual(doc.log.messages, MessageSets.standard,
                       "a report party's macros must come back")
    }

    /// Undo's statement order is load-bearing: the nested `updateStation` may
    /// re-derive, and the explicit restore afterwards is what makes undo exact.
    /// Observable only here — macros that are customised relative to KSQP yet
    /// identical to what CQP derives, so the nested call re-derives on the way
    /// back and the restore has to overrule it.
    @MainActor
    func testUndoIsExactEvenWhenTheNestedCallWouldReDerive() throws {
        let doc = LogDocument()
        let serialForm = MessageSets.defaults(for: PartyCatalog.party(id: "cqp"))
        doc.log.messages = serialForm

        let undo = UndoManager()
        doc.updateStation(
            StationProfile(), location: .outOfState(location: "TX"),
            partyID: "cqp", undoManager: undo
        )
        XCTAssertEqual(doc.log.messages, serialForm,
                       "customised relative to KSQP, so left alone")

        undo.undo()
        XCTAssertEqual(doc.log.partyID, "ksqp")
        XCTAssertEqual(doc.log.messages, serialForm,
                       "restored exactly, not replaced by what KSQP would derive")
    }

    /// Pins the wiring itself, not just the transform: deleting the upgrade
    /// call from the open path previously left the whole suite green.
    func testDecodeUpgradingRoutesThroughTheUpgrade() throws {
        var saved = ContestLog(partyID: "cqp")
        saved.messages = MessageSets.standard
        let opened = try LogDocument.decodeUpgrading(saved.encoded())
        XCTAssertEqual(opened.messages,
                       MessageSets.defaults(for: PartyCatalog.party(id: "cqp")))
    }

    /// The oldest real file on disk: written before per-contest macros existed,
    /// so it carries no `messages` key at all. It decodes to `.standard` and
    /// must then be upgraded — the full decode-then-upgrade chain, which no
    /// test previously exercised. The fixture is derived from the model rather
    /// than hand-typed, so it cannot drift from `StationProfile`.
    func testOpeningALogPredatingPerContestMacrosUpgradesIt() throws {
        let log = ContestLog(partyID: "cqp")
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: log.encoded()) as? [String: Any]
        )
        XCTAssertNotNil(object.removeValue(forKey: "messages"),
                        "the key must exist before removing it, or this proves nothing")
        let legacy = try JSONSerialization.data(withJSONObject: object)

        let opened = try LogDocument.decodeUpgrading(legacy)
        XCTAssertEqual(opened.messages.run[1], "{CALL} {SERIAL} {EXCH}",
                       "absent messages key decodes to .standard, then upgrades")
    }

    /// `init()` pairs a literal party id with `ContestLog`'s literal `.standard`
    /// macros. That is correct only while the new-document party derives exactly
    /// `.standard`; if it ever becomes a party that sends a QSO number, the
    /// macros would be wrong *and* would then read as customised and never be
    /// fixed.
    func testNewDocumentsMacrosMatchItsParty() {
        let doc = LogDocument()
        XCTAssertEqual(
            doc.log.messages,
            MessageSets.defaults(for: PartyCatalog.party(id: doc.log.partyID)),
            "new-document party and its default macros must agree"
        )
    }

    // MARK: Messages remembered per party (2026-08-16)

    /// A scratch memory per test — nil by default on a document, so none of
    /// the tests above can be reached by what these remember.
    private func scratchMemory() throws -> MessageMemory {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LogDocumentTests-messages-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return MessageMemory(folder: folder)
    }

    private var customCQP: MessageSets {
        var sets = MessageSets.defaults(for: PartyCatalog.party(id: "cqp"))
        sets.run[0] = "CQ CQP {MYCALL} {MYCALL}"
        return sets
    }

    private var customKS: MessageSets {
        var sets = MessageSets.standard
        sets.run[0] = "CQ KS {MYCALL}"
        return sets
    }

    /// The editor's Save banks the set under the log's party.
    @MainActor
    func testSavingMessagesRemembersThemForTheParty() throws {
        let memory = try scratchMemory()
        let doc = LogDocument()
        doc.messageMemory = memory
        doc.updateStation(
            StationProfile(), location: .outOfState(location: "TX"),
            partyID: "cqp", undoManager: nil
        )
        doc.updateMessages(customCQP, undoManager: nil)
        XCTAssertEqual(memory.messages(for: "cqp"), customCQP)
        XCTAssertNil(memory.messages(for: "ksqp"), "only the party being edited")
    }

    /// The report: a new log for a party the operator has already customised
    /// starts from what they saved last, not from the defaults.
    @MainActor
    func testANewLogForARememberedPartyStartsFromTheRememberedSet() throws {
        let memory = try scratchMemory()
        try memory.remember(customCQP, for: "cqp")
        let doc = LogDocument()
        doc.messageMemory = memory
        doc.updateStation(
            StationProfile(), location: .outOfState(location: "TX"),
            partyID: "cqp", undoManager: nil
        )
        XCTAssertEqual(doc.log.messages, customCQP)
    }

    /// Setup that keeps the new document's own party (ksqp → ksqp) still
    /// reads the memory — the party did not change, but the log is new.
    @MainActor
    func testANewLogForTheDefaultPartyStartsFromTheRememberedSetToo() throws {
        let memory = try scratchMemory()
        try memory.remember(customKS, for: "ksqp")
        let doc = LogDocument()
        doc.messageMemory = memory
        doc.updateStation(
            StationProfile(), location: .outOfState(location: "TX"),
            partyID: "ksqp", undoManager: nil
        )
        XCTAssertEqual(doc.log.messages, customKS)
    }

    /// This log's own edits are banked under the old party, so a party change
    /// can safely take the new party's set — the old habit is one setup away,
    /// not lost — and undo puts the old set back exactly.
    @MainActor
    func testSwitchingPartyBanksThisLogsEditsAndTakesTheNewPartysSet() throws {
        let memory = try scratchMemory()
        try memory.remember(customKS, for: "ksqp")
        let doc = LogDocument()
        doc.messageMemory = memory
        doc.updateStation(
            StationProfile(), location: .outOfState(location: "TX"),
            partyID: "cqp", undoManager: nil
        )
        doc.updateMessages(customCQP, undoManager: nil)

        // Only the party change is undoable here: with no run loop turning,
        // one manager would fold every registration into a single group.
        let undo = UndoManager()
        doc.updateStation(
            StationProfile(), location: .outOfState(location: "TX"),
            partyID: "ksqp", undoManager: undo
        )
        XCTAssertEqual(doc.log.messages, customKS, "the new party's remembered set")
        XCTAssertEqual(memory.messages(for: "cqp"), customCQP, "the old party's is still banked")

        undo.undo()
        XCTAssertEqual(doc.log.partyID, "cqp")
        XCTAssertEqual(doc.log.messages, customCQP, "undo is exact")
    }

    /// A set that matches neither the old party's defaults nor its memory is
    /// the operator's, and is left alone across a party change — as before.
    @MainActor
    func testAnUnbankedEditSurvivesAPartyChange() throws {
        let memory = try scratchMemory()
        try memory.remember(customKS, for: "ksqp")
        let doc = LogDocument()
        doc.messageMemory = memory
        var edited = MessageSets.standard
        edited.run[0] = "CQ CQ {MYCALL} K"
        doc.log.messages = edited  // not through the editor, so never banked

        doc.updateStation(
            StationProfile(), location: .outOfState(location: "TX"),
            partyID: "cqp", undoManager: nil
        )
        XCTAssertEqual(doc.log.messages, edited)
    }

    /// Undoing an edit is an edit: the memory follows the log back.
    @MainActor
    func testUndoingAMessageEditRemembersTheOldSet() throws {
        let memory = try scratchMemory()
        let doc = LogDocument()
        doc.messageMemory = memory
        doc.updateStation(
            StationProfile(), location: .outOfState(location: "TX"),
            partyID: "cqp", undoManager: nil
        )
        let undo = UndoManager()
        let before = doc.log.messages
        doc.updateMessages(customCQP, undoManager: undo)
        undo.undo()
        XCTAssertEqual(doc.log.messages, before)
        XCTAssertEqual(memory.messages(for: "cqp"), before)
    }

    /// Without a memory wired — every document a test builds — nothing is
    /// remembered and setup falls back to the party defaults, as it always did.
    @MainActor
    func testWithoutAMemoryNothingIsRememberedOrRead() throws {
        let doc = LogDocument()
        XCTAssertNil(doc.messageMemory)
        doc.updateStation(
            StationProfile(), location: .outOfState(location: "TX"),
            partyID: "cqp", undoManager: nil
        )
        doc.updateMessages(customCQP, undoManager: nil)
        XCTAssertEqual(doc.log.messages, customCQP)
    }

    // MARK: Operating mode re-derivation (2026-07-25)

    @MainActor
    func testSetupPicksTheModeForAnOutOfStateOperator() throws {
        let doc = LogDocument()
        doc.updateStation(
            StationProfile(), location: .outOfState(location: "TX"),
            partyID: "ksqp", undoManager: nil
        )
        XCTAssertEqual(doc.log.operatingMode, .searchPounce)
    }

    @MainActor
    func testSetupPicksTheModeForAnInStateOperator() throws {
        let doc = LogDocument()
        doc.updateStation(
            StationProfile(), location: .inState(counties: ["SED"]),
            partyID: "ksqp", undoManager: nil
        )
        XCTAssertEqual(doc.log.operatingMode, .run)
    }

    /// Reopening Contest Setup to fix a callsign typo must not undo a
    /// deliberate mid-contest switch to Run.
    @MainActor
    func testAnEditOnTheSameSideOfTheLineKeepsADeliberateSwitch() throws {
        let doc = LogDocument()
        doc.updateStation(
            StationProfile(), location: .outOfState(location: "TX"),
            partyID: "ksqp", undoManager: nil
        )
        doc.log.operatingMode = .run  // the operator switches by hand

        var fixed = StationProfile()
        fixed.callsign = "KE5CW"
        doc.updateStation(
            fixed, location: .outOfState(location: "TX"),
            partyID: "ksqp", undoManager: nil
        )
        XCTAssertEqual(doc.log.operatingMode, .run, "still out of state — nothing flipped")

        // Still out of state, different state: also not a flip.
        doc.updateStation(
            fixed, location: .outOfState(location: "OK"),
            partyID: "ksqp", undoManager: nil
        )
        XCTAssertEqual(doc.log.operatingMode, .run)
    }

    /// Crossing the state line is the one location change that implies a
    /// different operating style.
    @MainActor
    func testCrossingTheStateLineReDerivesTheMode() throws {
        let doc = LogDocument()
        doc.updateStation(
            StationProfile(), location: .outOfState(location: "TX"),
            partyID: "ksqp", undoManager: nil
        )
        XCTAssertEqual(doc.log.operatingMode, .searchPounce, "precondition")

        doc.updateStation(
            StationProfile(), location: .inState(counties: ["SED"]),
            partyID: "ksqp", undoManager: nil
        )
        XCTAssertEqual(doc.log.operatingMode, .run)
    }

    /// A county change within the state is not a flip.
    @MainActor
    func testChangingCountyWithinTheStateKeepsTheMode() throws {
        let doc = LogDocument()
        doc.updateStation(
            StationProfile(), location: .inState(counties: ["SED"]),
            partyID: "ksqp", undoManager: nil
        )
        doc.log.operatingMode = .searchPounce  // deliberate

        doc.updateStation(
            StationProfile(), location: .inState(counties: ["BUT"]),
            partyID: "ksqp", undoManager: nil
        )
        XCTAssertEqual(doc.log.operatingMode, .searchPounce)
    }

    /// Undo restores the mode the operator actually had, not what the old
    /// location would derive. An out-of-state operator who switched to Run by
    /// hand and then crossed the line must get Run back on undo — re-deriving
    /// would silently discard a deliberate choice they never see reverted.
    @MainActor
    func testUndoRestoresAManuallyChosenModeAcrossAFlip() throws {
        let doc = LogDocument()
        doc.updateStation(
            StationProfile(), location: .outOfState(location: "TX"),
            partyID: "ksqp", undoManager: nil
        )
        doc.log.operatingMode = .run  // by hand, and deliberately not undoable

        let undo = UndoManager()
        doc.updateStation(
            StationProfile(), location: .inState(counties: ["SED"]),
            partyID: "ksqp", undoManager: undo
        )

        undo.undo()
        XCTAssertFalse(doc.log.myLocation.isInState, "precondition: back out of state")
        XCTAssertEqual(doc.log.operatingMode, .run,
                       "the manual choice survives; re-deriving would give S&P")
    }

    // MARK: Export file naming (2026-07-28)

    /// The export panel offers the log's own name, not the bare callsign: a
    /// saved document exports under its file name...
    func testExportBaseNameUsesTheSavedFilesName() {
        let url = URL(fileURLWithPath: "/logs/2026-08-29 KSQP KE5CW.qplog")
        XCTAssertEqual(
            LogDocument.exportBaseName(fileURL: url, log: ContestLog(partyID: "ksqp")),
            "2026-08-29 KSQP KE5CW"
        )
    }

    /// ...and an unsaved draft exports under the same dated name the
    /// first auto-save is about to give its file.
    func testExportBaseNameForADraftMatchesItsFutureFileName() {
        var log = ContestLog(partyID: "moqp")
        log.station.callsign = "KE5CW"
        log.qsos = [
            QSO(
                timestampUTC: Date(timeIntervalSince1970: 1_788_013_920),  // 2026-08-29Z
                call: "W0AAA",
                band: .m20,
                modeClass: .cw,
                rawMode: "CW",
                rstSent: "599",
                rstRcvd: "599",
                myLoc: "ADR",
                theirLoc: "SED"
            )
        ]
        XCTAssertEqual(
            LogDocument.exportBaseName(fileURL: nil, log: log),
            "2026-08-29 MOQP KE5CW"
        )
    }

    // MARK: The spot-use fact (2026-07-28)

    /// A spot delivered into the session is recorded on the document — once.
    /// The method takes no undo manager on purpose: this is an observation,
    /// not an operator edit, and ⌘Z must never clear an integrity record.
    @MainActor
    func testNoteSpotsUsedRecordsTheFactOnce() {
        let doc = LogDocument()
        XCTAssertFalse(doc.log.usedSpots, "precondition: a fresh document has used nothing")

        doc.noteSpotsUsed()
        XCTAssertTrue(doc.log.usedSpots)

        doc.noteSpotsUsed()  // the thousandth spot says nothing the first didn't
        XCTAssertTrue(doc.log.usedSpots)
    }

    // MARK: Bulk row edits are one undoable step (2026-08-05)

    @MainActor
    func bulkDocument(count: Int) -> LogDocument {
        let doc = LogDocument()
        doc.log.qsos = (0..<count).map { index in
            QSO(
                call: "W\(index)AW", band: .m40, modeClass: .cw, rawMode: "CW",
                rstSent: "599", rstRcvd: "599", myLoc: "JOH", theirLoc: "TX"
            )
        }
        return doc
    }

    /// The whole point of a bulk change is that it touches many rows, so undo
    /// has to give them all back at once. Fifteen `update(qso:)` calls would
    /// cost fifteen ⌘Z presses.
    @MainActor
    func testABulkChangeUndoesInOneStep() {
        let undo = UndoManager()
        let doc = bulkDocument(count: 5)
        let moved = doc.log.qsos.map { row -> QSO in
            var row = row
            row.band = .m20
            return row
        }

        doc.update(qsos: moved, actionName: "Change 5 Contacts", undoManager: undo)
        XCTAssertEqual(doc.log.qsos.map(\.band), Array(repeating: .m20, count: 5))
        XCTAssertEqual(undo.undoActionName, "Change 5 Contacts")

        undo.undo()
        XCTAssertEqual(
            doc.log.qsos.map(\.band), Array(repeating: .m40, count: 5),
            "one undo restores every row the change touched"
        )

        undo.redo()
        XCTAssertEqual(doc.log.qsos.map(\.band), Array(repeating: .m20, count: 5))
    }

    /// Only the rows handed in move. A bulk change is a selection, not the log.
    @MainActor
    func testABulkChangeLeavesUnselectedRowsAlone() {
        let doc = bulkDocument(count: 3)
        var first = doc.log.qsos[0]
        first.myLoc = "MIA"

        doc.update(qsos: [first], actionName: "Change 1 Contact", undoManager: nil)
        XCTAssertEqual(doc.log.qsos.map(\.myLoc), ["MIA", "JOH", "JOH"])
    }

    /// A row deleted while the sheet was open is simply not written — undo of
    /// a deletion is `append`'s job, and resurrecting it here would make a
    /// bulk edit quietly undo someone else's delete.
    @MainActor
    func testARowNoLongerInTheLogIsNotResurrected() {
        let doc = bulkDocument(count: 2)
        var stale = doc.log.qsos[0]
        doc.remove(ids: [stale.id], undoManager: nil)
        stale.band = .m20

        doc.update(qsos: [stale], actionName: "Change 1 Contact", undoManager: nil)
        XCTAssertEqual(doc.log.qsos.count, 1)
        XCTAssertFalse(doc.log.qsos.contains { $0.id == stale.id })
    }

    @MainActor
    func testUpdateStationPersistsAndUndoesMyParks() {
        let doc = LogDocument()
        let undo = UndoManager()
        doc.updateStation(
            StationProfile(callsign: "KE5CW"),
            location: .outOfState(location: "TX"),
            partyID: "ksqp",
            myPotaRefs: ["US-3315"],
            undoManager: undo
        )
        XCTAssertEqual(doc.log.myPotaRefs, ["US-3315"])
        undo.undo()
        XCTAssertEqual(doc.log.myPotaRefs, [])
    }

    // MARK: The save path stamps the score into the file

    /// What the document writes — to its own file and to the iCloud mirror
    /// alike — carries the score as computed at that save, so the dashboard
    /// reads a frozen figure from the log itself. The document's own model
    /// is not touched.
    func testDataForSavingCarriesTheScoreSnapshot() throws {
        let party = try XCTUnwrap(PartyCatalog.party(id: "ksqp"))
        var log = ContestLog(partyID: "ksqp")
        log.station.callsign = "KE5CW"
        log.myLocation = .inState(counties: [party.counties[0].abbr])
        log.setupCompleted = true
        log.qsos = [
            QSO(
                timestampUTC: Date(timeIntervalSince1970: 1_770_000_000), call: "W0BH", band: .m20,
                modeClass: .cw, rawMode: "CW", rstSent: "599", rstRcvd: "599",
                myLoc: party.counties[0].abbr, theirLoc: "MO"
            )
        ]

        let written = try ContestLog.decode(from: try LogDocument.dataForSaving(log))
        let snapshot = try XCTUnwrap(written.scoreSnapshot)
        XCTAssertEqual(snapshot.validQSOs, 1)
        XCTAssertNotNil(snapshot.figures)
        var unstamped = written
        unstamped.scoreSnapshot = nil
        XCTAssertEqual(unstamped, log)
    }

    /// A draft — Contest Setup not finished — is written without a score.
    func testDataForSavingLeavesADraftUnscored() throws {
        var log = ContestLog(partyID: "ksqp")
        log.station.callsign = "KE5CW"
        log.qsos = [
            QSO(
                timestampUTC: Date(timeIntervalSince1970: 1_770_000_000), call: "W0BH", band: .m20,
                modeClass: .cw, rawMode: "CW", rstSent: "599", rstRcvd: "599",
                myLoc: "TX", theirLoc: "MO"
            )
        ]
        XCTAssertNil(try ContestLog.decode(from: try LogDocument.dataForSaving(log)).scoreSnapshot)
    }

    // MARK: The row-change seam (RUMlogNG broadcast, 2026-09-07)

    @MainActor
    private func observedDocument() -> (LogDocument, () -> [QSOChange]) {
        let doc = LogDocument()
        var seen: [QSOChange] = []
        doc.qsoObserver = { seen.append($0) }
        return (doc, { seen })
    }

    private func row(_ call: String, county: String = "MRN") -> QSO {
        QSO(timestampUTC: Date(timeIntervalSince1970: 1_770_000_000), call: call, band: .m20,
            modeClass: .cw, rawMode: "CW", rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: county)
    }

    @MainActor
    func testAppendReportsTheRowsAdded() {
        let (doc, seen) = observedDocument()
        let rows = [row("W0BH"), row("N0XYZ")]
        doc.append(qsos: rows, undoManager: nil)
        XCTAssertEqual(seen(), [.added(rows)])
    }

    @MainActor
    func testAppendingNothingReportsNothing() {
        let (doc, seen) = observedDocument()
        doc.append(qsos: [], undoManager: nil)
        XCTAssertEqual(seen(), [])
    }

    @MainActor
    func testRemoveReportsTheRowsRemovedAndRemoveGroupTheWholeGroup() {
        let (doc, seen) = observedDocument()
        let a = row("W0BH"), b = row("N0XYZ")
        let c1 = row("K5TR")
        var c2 = row("K5TR", county: "BOU")
        c2.groupID = c1.groupID
        doc.append(qsos: [a, b, c1, c2], undoManager: nil)
        doc.remove(ids: [b.id], undoManager: nil)
        doc.removeGroup(groupID: c1.groupID, undoManager: nil)
        XCTAssertEqual(Array(seen().dropFirst()), [.removed([b]), .removed([c1, c2])])
    }

    @MainActor
    func testRemovingAnUnknownIDReportsNothing() {
        let (doc, seen) = observedDocument()
        doc.remove(ids: [UUID()], undoManager: nil)
        XCTAssertEqual(seen(), [])
    }

    @MainActor
    func testUpdateReportsOldAndNew() {
        let (doc, seen) = observedDocument()
        let old = row("W0BH")
        doc.append(qsos: [old], undoManager: nil)
        var new = old
        new.theirLoc = "BOU"
        doc.update(qso: new, undoManager: nil)
        XCTAssertEqual(seen().last, .replaced([.init(old: old, new: new)]))
    }

    @MainActor
    func testBulkUpdateReportsEveryPairOnceAndSkipsRowsNotInTheLog() {
        let (doc, seen) = observedDocument()
        let a = row("W0BH"), b = row("N0XYZ")
        doc.append(qsos: [a, b], undoManager: nil)
        var a2 = a, b2 = b
        a2.rstRcvd = "579"; b2.rstRcvd = "559"
        doc.update(qsos: [a2, b2, row("K5TR")], actionName: "Change 2 Contacts", undoManager: nil)
        XCTAssertEqual(seen().last, .replaced([.init(old: a, new: a2), .init(old: b, new: b2)]))
    }

    @MainActor
    func testUndoReportsTheInverseChange() {
        let (doc, seen) = observedDocument()
        let undo = UndoManager()
        undo.groupsByEvent = false
        let a = row("W0BH")
        undo.beginUndoGrouping()
        doc.append(qsos: [a], undoManager: undo)
        undo.endUndoGrouping()
        undo.undo()
        XCTAssertEqual(seen(), [.added([a]), .removed([a])])
        undo.redo()
        XCTAssertEqual(seen().last, .added([a]))
    }

    /// Opening a file sets the log outright; nothing must re-send it.
    @MainActor
    func testLoadingALogReportsNothing() throws {
        let (doc, seen) = observedDocument()
        var log = ContestLog(partyID: "ksqp")
        log.qsos = [row("W0BH")]
        doc.log = try LogDocument.decodeUpgrading(try log.encoded())
        XCTAssertEqual(seen(), [])
    }

    // MARK: Special Event Station — names (2026-12-03)

    /// 2026-12-16 UTC.
    private let dec16 = Date(timeIntervalSince1970: 1_797_433_200)

    /// The event's name stands where a party's id does, and a portable
    /// call's `/` never reaches a default name — the rule saved file names
    /// already follow.
    func testEventLogNameUsesTheEventAndNoSlash() {
        XCTAssertEqual(LogDocument.defaultDisplayName(partyID: "specialevent", callsign: "w1aw/5", date: dec16,
                                                      eventName: "WAS-250"), "2026-12-16 WAS-250 W1AW-5")
        XCTAssertEqual(LogDocument.defaultDisplayName(partyID: "specialevent", callsign: "W1AW/5", date: dec16),
                       "2026-12-16 SPECIALEVENT W1AW-5")
        XCTAssertEqual(LogDocument.defaultDisplayName(partyID: "specialevent", callsign: "W1AW/5", date: dec16,
                                                      eventName: "WAS 250/TX"), "2026-12-16 WAS 250-TX W1AW-5")
        XCTAssertEqual(LogDocument.defaultDisplayName(partyID: "specialevent", callsign: "W1AW/5", date: dec16,
                                                      eventName: "   "), "2026-12-16 SPECIALEVENT W1AW-5",
                       "a blank name is no name")
    }

    func testPartyNamesAreUnchangedExceptTheSlash() {
        XCTAssertEqual(LogDocument.defaultDisplayName(partyID: "ksqp", callsign: "KE5CW", date: dec16),
                       "2026-12-16 KSQP KE5CW")
        XCTAssertEqual(LogDocument.defaultDisplayName(partyID: "ksqp", callsign: "KE5CW/M", date: dec16),
                       "2026-12-16 KSQP KE5CW-M")
    }

    func testPotaOutingNameHasNoSlash() {
        XCTAssertEqual(LogDocument.defaultDisplayName(partyID: "pota", callsign: "KE5CW/P", date: dec16,
                                                      activatedParks: ["US-1234"], potaProgram: true),
                       "2026-12-16-KE5CW-P@US-1234")
    }

    func testShortLabelIsTheEventName() {
        XCTAssertEqual(LogDocument.contestShortLabel(partyID: "specialevent", eventName: "WAS-250"), "WAS-250")
        XCTAssertEqual(LogDocument.contestShortLabel(partyID: "specialevent", eventName: ""), "SPECIALEVENT")
        XCTAssertEqual(LogDocument.contestShortLabel(partyID: "specialevent", eventName: "  "), "SPECIALEVENT")
    }

    /// The draft's name and the export stem follow the log's event name.
    func testMirrorNameCarriesTheEventName() {
        var log = ContestLog(partyID: "specialevent", station: StationProfile(callsign: "W1AW/5", operators: "KE5CW"))
        log.eventName = "WAS-250"
        log.qsos = [QSO(timestampUTC: dec16, call: "K1ABC", band: .m20, modeClass: .cw, rawMode: "CW",
                        sent: [ExchangeElementID.rst: "599"], rcvd: [ExchangeElementID.rst: "599"])]
        XCTAssertEqual(LogDocument.mirrorFileName(for: log), "2026-12-16 WAS-250 W1AW-5")
        XCTAssertEqual(LogDocument.exportBaseName(fileURL: nil, log: log), "2026-12-16 WAS-250 W1AW-5")
    }

    // MARK: Special Event Station — Contest Setup's save

    /// Puts the remembered profile back however the test leaves it —
    /// including back to nothing, which the setting's own `didSet` cannot do.
    @MainActor
    private func restoringRememberedProfile() {
        let original = Preferences.store.data(forKey: "lastStationProfile")
        addTeardownBlock { @MainActor in
            if let original {
                Preferences.store.set(original, forKey: "lastStationProfile")
                AppSettings.shared.lastStationProfile = LogDocument.savedStationProfile()
            } else {
                AppSettings.shared.lastStationProfile = nil
                Preferences.store.removeObject(forKey: "lastStationProfile")
            }
        }
    }

    @MainActor
    func testUpdateStationStoresTheEventFieldsAndUndoRestoresThem() {
        restoringRememberedProfile()
        let doc = LogDocument()
        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        doc.updateStation(
            StationProfile(callsign: "W1AW/5", operators: "KE5CW"),
            location: .outOfState(location: ""), partyID: "specialevent",
            eventName: "  WAS-250 ", sendsToLogbook: true, undoManager: undo
        )
        undo.endUndoGrouping()
        XCTAssertEqual(doc.log.eventName, "WAS-250", "trimmed, case kept")
        XCTAssertTrue(doc.log.sendsToLogbook)

        undo.undo()
        XCTAssertEqual(doc.log.eventName, "")
        XCTAssertFalse(doc.log.sendsToLogbook)
        XCTAssertEqual(doc.log.partyID, "ksqp")

        undo.redo()
        XCTAssertEqual(doc.log.eventName, "WAS-250")
        XCTAssertTrue(doc.log.sendsToLogbook)
    }

    /// The W1AW states typed in Setup are an event log's alone, like its name.
    @MainActor
    func testW1AWStatesFromOtherLogsAreStoredUndoneAndDroppedWithTheEventLog() {
        restoringRememberedProfile()
        let doc = LogDocument()
        let event = StationProfile(callsign: "KE5CW", operators: "KE5CW")
        doc.updateStation(event, location: .outOfState(location: ""), partyID: "specialevent",
                          w1awStatesElsewhere: ["IL", "VT"], undoManager: nil)
        XCTAssertEqual(doc.log.w1awStatesElsewhere, ["IL", "VT"])
        doc.updateStation(event, location: .outOfState(location: ""), partyID: "specialevent", undoManager: nil)
        XCTAssertEqual(doc.log.w1awStatesElsewhere, ["IL", "VT"], "a caller that does not say leaves them")

        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        doc.updateStation(event, location: .outOfState(location: "TX"), partyID: "ksqp",
                          w1awStatesElsewhere: ["IL", "VT"], undoManager: undo)
        undo.endUndoGrouping()
        XCTAssertEqual(doc.log.w1awStatesElsewhere, [])
        undo.undo()
        XCTAssertEqual(doc.log.w1awStatesElsewhere, ["IL", "VT"])
    }

    /// A caller that does not mention the event fields leaves them alone —
    /// every existing call site.
    @MainActor
    func testUpdateStationWithoutEventFieldsLeavesThemAlone() {
        restoringRememberedProfile()
        let doc = LogDocument()
        doc.log.eventName = "WAS-250"
        doc.log.sendsToLogbook = true
        doc.updateStation(StationProfile(callsign: "W1AW/5", operators: "KE5CW"),
                          location: .outOfState(location: ""), partyID: "specialevent", undoManager: nil)
        XCTAssertEqual(doc.log.eventName, "WAS-250")
        XCTAssertTrue(doc.log.sendsToLogbook)
    }

    /// Setup can turn an event log into a party log. The event's name and
    /// its logbook switch are the event log's alone: left behind, a Kansas
    /// log's band map and file name would read WAS-250, `{EVENT}` would
    /// still key it, and the party log's file would carry both keys.
    @MainActor
    func testAnEventLogTurnedIntoAPartyLogDropsItsNameAndSwitch() throws {
        restoringRememberedProfile()
        let doc = LogDocument()
        doc.updateStation(StationProfile(callsign: "W1AW/5", operators: "KE5CW"),
                          location: .outOfState(location: ""), partyID: "specialevent",
                          eventName: "WAS-250", sendsToLogbook: true, undoManager: nil)
        XCTAssertEqual(doc.log.eventName, "WAS-250")

        // What the sheet sends: its fields as they stand, whatever the contest.
        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        doc.updateStation(StationProfile(callsign: "KE5CW"),
                          location: .outOfState(location: "TX"), partyID: "ksqp",
                          eventName: "WAS-250", sendsToLogbook: true, undoManager: undo)
        undo.endUndoGrouping()
        XCTAssertEqual(doc.log.eventName, "")
        XCTAssertFalse(doc.log.sendsToLogbook)
        let saved = try XCTUnwrap(String(data: doc.log.encoded(), encoding: .utf8))
        XCTAssertFalse(saved.contains("eventName"), "the party log's file gains no event key")
        XCTAssertFalse(saved.contains("sendsToLogbook"))

        undo.undo()
        XCTAssertEqual(doc.log.partyID, "specialevent")
        XCTAssertEqual(doc.log.eventName, "WAS-250", "undo brings the event log back whole")
        XCTAssertTrue(doc.log.sendsToLogbook)
    }

    /// The next new log must open as the operator. Saving an event log's
    /// Setup keeps the remembered identity and takes only the station's
    /// facts.
    @MainActor
    func testAnEventLogNeverBecomesTheRememberedCallsign() {
        restoringRememberedProfile()
        AppSettings.shared.lastStationProfile = StationProfile(callsign: "KE5CW", name: "TOM BOWLES")
        var station = StationProfile(callsign: "W1AW/5", name: "TOM BOWLES", operators: "KE5CW")
        station.county = "POTTER"
        station.cqZone = "4"
        let doc = LogDocument()
        doc.updateStation(station, location: .outOfState(location: ""),
                          partyID: "specialevent", undoManager: nil)

        XCTAssertEqual(doc.log.station.callsign, "W1AW/5", "the log itself is the event's")
        let remembered = AppSettings.shared.lastStationProfile
        XCTAssertEqual(remembered?.callsign, "KE5CW")
        XCTAssertEqual(remembered?.operators, "")
        XCTAssertEqual(remembered?.county, "POTTER")
        XCTAssertEqual(remembered?.cqZone, "4")
        XCTAssertEqual(LogDocument.savedStationProfile()?.callsign, "KE5CW",
                       "and that is what the next new log reads")
    }

    /// With nothing remembered yet, the operator is who is remembered.
    @MainActor
    func testAFirstEverEventLogRemembersTheOperator() {
        restoringRememberedProfile()
        AppSettings.shared.lastStationProfile = nil
        let doc = LogDocument()
        doc.updateStation(StationProfile(callsign: "W1AW/5", operators: "KE5CW"),
                          location: .outOfState(location: ""), partyID: "specialevent", undoManager: nil)
        XCTAssertEqual(AppSettings.shared.lastStationProfile?.callsign, "KE5CW")
        XCTAssertEqual(AppSettings.shared.lastStationProfile?.operators, "")
    }

    @MainActor
    func testAPartyLogStillRemembersItsStationWhole() {
        restoringRememberedProfile()
        AppSettings.shared.lastStationProfile = StationProfile(callsign: "KE5CW")
        var station = StationProfile(callsign: "N5XYZ", operators: "N5XYZ KE5CW")
        station.categoryOperator = .multiOp
        let doc = LogDocument()
        doc.updateStation(station, location: .outOfState(location: "TX"),
                          partyID: "ksqp", undoManager: nil)
        XCTAssertEqual(AppSettings.shared.lastStationProfile, station)
    }

    // MARK: The file's name after joining a team

    /// Tom, 2026-12-25: a log that took a teammate's contest kept the name of
    /// the contest it was made for.
    func testAFileIsRenamedForTheContestItNowHolds() {
        let old = "2026-12-25 WFD KE5CW", new = "2026-12-25 KSQP W5XYZ"
        func name(_ current: String) -> String? { LogDocument.fileName(current, from: old, to: new) }
        XCTAssertEqual(name("2026-12-25 WFD KE5CW"), new)
        XCTAssertEqual(name("2026-12-24 WFD KE5CW"), "2026-12-24 KSQP W5XYZ", "made the day before")
        XCTAssertEqual(name("2026-12-25 WFD KE5CW 2"), new)
        XCTAssertEqual(name("2026-12-25 WFD KE5CW (RUN-1)"), new)
        XCTAssertNil(name("Field Day at the lake"), "the operator's own name")
        XCTAssertNil(name("2026-12-25 WFD KE5CW at the lake"))
        XCTAssertNil(name("2026-12-25 WFD KE5CWX"))
        XCTAssertNil(LogDocument.fileName(old, from: old, to: old))
        XCTAssertEqual(LogDocument.fileName("2026-12-25-KE5CW@US-1234", from: "2026-12-25-KE5CW@US-1234", to: new), new)
    }

    /// A log that changed contest in a build that did not rename: nothing
    /// changes now, but the name still says a contest the log does not hold.
    func testAFileNamedForAContestItDoesNotHoldIsPutRight() {
        let holds = "2026-12-25 SPECIALEVENT KE5CW"
        func name(_ current: String) -> String? {
            LogDocument.fileName(current, from: holds, to: holds, contestIDs: ["wfd", "ksqp", "specialevent"])
        }
        XCTAssertEqual(name("2026-12-25 WFD KE5CW"), holds)
        XCTAssertEqual(name("2026-12-24 WFD KE5CW-P 2"), "2026-12-24 SPECIALEVENT KE5CW")
        XCTAssertNil(name(holds))
        XCTAssertNil(name("2026-12-25 SPECIALEVENT KE5CW 2"), "a copy, rightly named")
        XCTAssertNil(name("2026-12-25 LAKE KE5CW"), "no contest of ours")
        XCTAssertNil(name("2026-12-25 WFD notes"), "the operator's own name")
        XCTAssertNil(name("2026-12-25 WFD KE5CW at the lake"))
    }
}
