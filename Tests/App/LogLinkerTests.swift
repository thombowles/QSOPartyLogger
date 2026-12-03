import XCTest
@testable import QSOPartyLogger

/// Open logs kept in step: a contact logged out-of-state is copied into the
/// in-state log, and the copy follows its original through delete, undo and
/// edit. Bare documents wired the way `MainView` wires them — no windows.
/// The pair is the spec's: Texas in-state, Washington's Salmon Run
/// out-of-state, 19 September 2026.
final class LogLinkerTests: XCTestCase {

    @MainActor private final class Counter { var count = 0 }
    /// What a window's notice strip was sent: every line, and what it shows
    /// now — `nil` once the linker has cleared it.
    @MainActor private final class Lines {
        var all: [String] = []
        var current: String?
    }

    /// One open log as the linker sees it: the document, how many times its
    /// window was told to keep a change, what its notice strip was sent, and
    /// how many row changes the document reported.
    @MainActor private struct Tab {
        let document: LogDocument
        let kept = Counter()
        let notices = Lines()
        let changes = Counter()
    }

    @MainActor private func tab(_ log: ContestLog, in linker: LogLinker) -> Tab {
        let document = LogDocument()
        document.log = log
        let tab = Tab(document: document)
        let kept = tab.kept, notices = tab.notices, changes = tab.changes
        linker.register(document, keep: { kept.count += 1 }, notify: { line in
            notices.current = line
            if let line { notices.all.append(line) }
        })
        document.qsoObserver = { [weak document, weak linker] change in
            changes.count += 1
            guard let document, let linker else { return }
            MainActor.assumeIsolated { linker.handle(change, in: document) }
        }
        return tab
    }

    private func utc(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }
    private var bothOn: Date { utc("2026-09-19T18:00:00Z") }
    /// Texas closed at 0200Z; the Salmon Run runs to 0700Z.
    private var texasOff: Date { utc("2026-09-20T03:00:00Z") }

    private func station() -> StationProfile {
        var s = StationProfile()
        s.callsign = "KE5CW"
        return s
    }

    private func texasLog() -> ContestLog {
        ContestLog(partyID: "tqp", station: station(), myLocation: .inState(counties: ["ANDE"]))
    }

    private func salmonLog() -> ContestLog {
        ContestLog(partyID: "warun", station: station(), myLocation: .outOfState(location: "TX"))
    }

    private func waRow(
        call: String = "K7ABC", county: String = "KING", at date: Date? = nil, groupID: UUID = UUID()
    ) -> QSO {
        QSO(groupID: groupID, timestampUTC: date ?? bothOn, call: call, band: .m20, modeClass: .cw,
            rawMode: "CW", freqKHz: 14_035, rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: county)
    }

    /// An undo manager that groups when told to — there is no run loop here,
    /// so event grouping would put every registration in one group.
    private func manualUndo() -> UndoManager {
        let undo = UndoManager()
        undo.groupsByEvent = false
        return undo
    }

    @MainActor private func log(_ rows: [QSO], in tab: Tab, undo: UndoManager) {
        undo.beginUndoGrouping()
        tab.document.append(qsos: rows, undoManager: undo)
        undo.endUndoGrouping()
    }

    // MARK: Logging

    @MainActor
    func testLoggingInTheOutOfStateTabCopiesIntoTheInStateTab() throws {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        let original = waRow()

        salmon.document.append(qsos: [original], undoManager: nil)

        XCTAssertEqual(texas.document.log.qsos.count, 1)
        let copy = try XCTUnwrap(texas.document.log.qsos.first)
        XCTAssertEqual(copy.theirLoc, "WA")
        XCTAssertEqual(copy.myLoc, "ANDE")
        XCTAssertEqual(copy.groupID, original.groupID)
        XCTAssertEqual(texas.kept.count, 1)
        XCTAssertEqual(salmon.notices.all, ["Also logged in TQP as WA"])
        XCTAssertEqual(texas.notices.all, [])
        XCTAssertEqual(salmon.document.log.qsos, [original])
    }

    @MainActor
    func testLoggingInTheInStateTabCopiesNothing() {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        let row = QSO(call: "K7ABC", band: .m20, modeClass: .cw, rawMode: "CW",
                      rstSent: "599", rstRcvd: "599", myLoc: "ANDE", theirLoc: "WA")

        texas.document.append(qsos: [row], undoManager: nil)

        XCTAssertEqual(salmon.document.log.qsos, [])
        XCTAssertEqual(texas.notices.all, [])
        XCTAssertEqual(salmon.notices.all, [])
    }

    @MainActor
    func testASkipIsAnnouncedAndNothingIsCopied() {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)

        salmon.document.append(qsos: [waRow(at: texasOff)], undoManager: nil)

        XCTAssertEqual(texas.document.log.qsos, [])
        XCTAssertEqual(texas.kept.count, 0)
        XCTAssertEqual(salmon.notices.all, ["Not copied to TQP — not on the air right now"])
    }

    @MainActor
    func testTwoInStateTabsAreBothNamed() {
        let linker = LogLinker(isEnabled: { true })
        let first = tab(texasLog(), in: linker)
        let second = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)

        salmon.document.append(qsos: [waRow()], undoManager: nil)

        XCTAssertEqual(first.document.log.qsos.count, 1)
        XCTAssertEqual(second.document.log.qsos.count, 1)
        XCTAssertEqual(salmon.notices.all, ["Also logged in TQP as WA · Also logged in TQP as WA"])
    }

    /// Several contacts arriving in one change — the undo of a multi-row
    /// delete — are counted, not listed: the strip is one line, not thirty.
    @MainActor
    func testSeveralContactsAtOnceAreSummarised() {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)

        salmon.document.append(
            qsos: [waRow(call: "K7ABC"), waRow(call: "K7XYZ"), waRow(call: "W7DEF", at: texasOff)],
            undoManager: nil
        )

        XCTAssertEqual(texas.document.log.qsos.map(\.call), ["K7ABC", "K7XYZ"])
        XCTAssertEqual(salmon.notices.all, ["Also logged 2 contacts in TQP · 1 not copied to TQP"])
    }

    // MARK: Undo

    @MainActor
    func testUndoInTheOriginatingTabRemovesTheCopy() {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        let undo = manualUndo()
        log([waRow()], in: salmon, undo: undo)
        XCTAssertEqual(texas.document.log.qsos.count, 1)

        undo.undo()

        XCTAssertEqual(salmon.document.log.qsos, [])
        XCTAssertEqual(texas.document.log.qsos, [])
    }

    @MainActor
    func testRedoDoesNotDuplicateTheCopy() {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        let undo = manualUndo()
        log([waRow()], in: salmon, undo: undo)

        undo.undo()
        undo.redo()
        XCTAssertEqual(texas.document.log.qsos.count, 1)
        XCTAssertEqual(salmon.document.log.qsos.count, 1)

        undo.undo()
        undo.redo()
        XCTAssertEqual(texas.document.log.qsos.count, 1)
        XCTAssertEqual(salmon.document.log.qsos.count, 1)
    }

    /// One row of a county-line original deleted and brought back: the copy
    /// never left, so the returning row must not make a second one.
    @MainActor
    func testUndoingAPartialDeleteDoesNotDuplicateTheCopy() {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        let group = UUID()
        let king = waRow(county: "KING", groupID: group)
        let pierce = waRow(county: "PIE", groupID: group)
        salmon.document.append(qsos: [king, pierce], undoManager: nil)
        let undo = manualUndo()
        undo.beginUndoGrouping()
        salmon.document.remove(ids: [pierce.id], undoManager: undo)
        undo.endUndoGrouping()

        undo.undo()

        XCTAssertEqual(salmon.document.log.qsos.count, 2)
        XCTAssertEqual(texas.document.log.qsos.count, 1)
    }

    /// ⌘Z in the in-state tab undoes what was done in that tab — never a
    /// copy the linker put there.
    @MainActor
    func testTheCopyIsNotOnTheReceivingTabsUndoStack() {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        let texasUndo = manualUndo()
        let typed = QSO(timestampUTC: bothOn, call: "W5OK", band: .m40, modeClass: .cw, rawMode: "CW",
                        rstSent: "599", rstRcvd: "599", myLoc: "ANDE", theirLoc: "OK")
        log([typed], in: texas, undo: texasUndo)
        salmon.document.append(qsos: [waRow()], undoManager: nil)
        XCTAssertEqual(texas.document.log.qsos.count, 2)

        texasUndo.undo()

        XCTAssertEqual(texas.document.log.qsos.map(\.theirLoc), ["WA"])
        XCTAssertFalse(texasUndo.canUndo)
    }

    // MARK: Deleting

    @MainActor
    func testDeletingTheOriginalRemovesTheCopy() {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        let original = waRow()
        salmon.document.append(qsos: [original], undoManager: nil)

        salmon.document.remove(ids: [original.id], undoManager: nil)

        XCTAssertEqual(texas.document.log.qsos, [])
        XCTAssertEqual(texas.kept.count, 2)
    }

    @MainActor
    func testDeletingOneRowOfACountyLineOriginalKeepsTheCopy() {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        let group = UUID()
        let king = waRow(county: "KING", groupID: group)
        let pierce = waRow(county: "PIE", groupID: group)
        salmon.document.append(qsos: [king, pierce], undoManager: nil)
        XCTAssertEqual(texas.document.log.qsos.count, 1)

        salmon.document.remove(ids: [pierce.id], undoManager: nil)

        XCTAssertEqual(texas.document.log.qsos.count, 1)
    }

    @MainActor
    func testDeletingTheCopyLeavesTheOriginal() throws {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        let original = waRow()
        salmon.document.append(qsos: [original], undoManager: nil)
        let copy = try XCTUnwrap(texas.document.log.qsos.first)

        texas.document.remove(ids: [copy.id], undoManager: nil)

        XCTAssertEqual(salmon.document.log.qsos, [original])
        XCTAssertEqual(texas.document.log.qsos, [])
    }

    // MARK: Editing

    @MainActor
    func testACallCorrectedInTheOriginalReachesTheCopy() throws {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        var original = waRow()
        salmon.document.append(qsos: [original], undoManager: nil)

        original.call = "K7ABD"
        salmon.document.update(qso: original, undoManager: nil)

        let copy = try XCTUnwrap(texas.document.log.qsos.first)
        XCTAssertEqual(copy.call, "K7ABD")
        XCTAssertEqual(copy.theirLoc, "WA")
        XCTAssertEqual(copy.myLoc, "ANDE")
        XCTAssertEqual(texas.document.log.qsos.count, 1)
    }

    /// Either tab: whichever is in front when the busted call is noticed.
    /// And exactly one change each — the two documents must not echo.
    @MainActor
    func testACallCorrectedInTheCopyReachesTheOriginal() throws {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        salmon.document.append(qsos: [waRow()], undoManager: nil)
        var copy = try XCTUnwrap(texas.document.log.qsos.first)
        let texasBefore = texas.changes.count, salmonBefore = salmon.changes.count

        copy.call = "K7ABD"
        texas.document.update(qso: copy, undoManager: nil)

        let original = try XCTUnwrap(salmon.document.log.qsos.first)
        XCTAssertEqual(original.call, "K7ABD")
        XCTAssertEqual(original.theirLoc, "KING")
        XCTAssertEqual(texas.changes.count - texasBefore, 1)
        XCTAssertEqual(salmon.changes.count - salmonBefore, 1)
        XCTAssertEqual(salmon.kept.count, 1)
    }

    @MainActor
    func testAnEditThatDisqualifiesTheCopyRemovesItWithANotice() {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        var original = waRow()
        salmon.document.append(qsos: [original], undoManager: nil)

        original.timestampUTC = texasOff
        salmon.document.update(qso: original, undoManager: nil)

        XCTAssertEqual(texas.document.log.qsos, [])
        XCTAssertEqual(salmon.notices.all.last, "Removed from TQP — not on the air right now")
    }

    /// A copy the operator removed on purpose — or one that was never made —
    /// must not appear because the original was touched.
    @MainActor
    func testAnEditNeverCreatesACopy() {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        var original = waRow(at: texasOff)
        salmon.document.append(qsos: [original], undoManager: nil)
        XCTAssertEqual(texas.document.log.qsos, [])

        original.timestampUTC = bothOn
        salmon.document.update(qso: original, undoManager: nil)

        XCTAssertEqual(texas.document.log.qsos, [])
    }

    @MainActor
    func testAnUnchangedEditTouchesNothing() {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        var original = waRow()
        salmon.document.append(qsos: [original], undoManager: nil)
        let keptAfterCopy = texas.kept.count, changesAfterCopy = texas.changes.count

        original.notes = "loud"
        salmon.document.update(qso: original, undoManager: nil)

        XCTAssertEqual(texas.kept.count, keptAfterCopy)
        XCTAssertEqual(texas.changes.count, changesAfterCopy)
    }

    /// An edit that takes the copy out, undone: the copy comes back. The
    /// in-state log must not lose a good contact to a slip of the hand.
    @MainActor
    func testUndoingADisqualifyingEditBringsTheCopyBack() throws {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        var original = waRow()
        salmon.document.append(qsos: [original], undoManager: nil)
        let undo = manualUndo()
        original.timestampUTC = texasOff
        undo.beginUndoGrouping()
        salmon.document.update(qso: original, undoManager: undo)
        undo.endUndoGrouping()
        XCTAssertEqual(texas.document.log.qsos, [])

        undo.undo()

        let copy = try XCTUnwrap(texas.document.log.qsos.first)
        XCTAssertEqual(texas.document.log.qsos.count, 1)
        XCTAssertEqual(copy.timestampUTC, bothOn)
        XCTAssertEqual(copy.theirLoc, "WA")
        XCTAssertEqual(salmon.notices.current, "Also logged in TQP as WA")
    }

    /// Only a copy the linker itself took out comes back. One the operator
    /// deleted stays deleted, whatever is done to the original afterwards.
    @MainActor
    func testAnEditDoesNotBringBackACopyDeletedByHand() throws {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        var original = waRow()
        salmon.document.append(qsos: [original], undoManager: nil)
        let copy = try XCTUnwrap(texas.document.log.qsos.first)
        texas.document.remove(ids: [copy.id], undoManager: nil)

        original.call = "K7ABD"
        salmon.document.update(qso: original, undoManager: nil)

        XCTAssertEqual(texas.document.log.qsos, [])
    }

    /// Two copies of one log open side by side — File › Duplicate before a
    /// bulk edit — share every `groupID`. They are not an original and its
    /// copy, and an edit to one must not be written into the other.
    @MainActor
    func testTwoCopiesOfOneLogAreNotSynced() {
        let linker = LogLinker(isEnabled: { true })
        var row = waRow()
        var log = salmonLog()
        log.qsos = [row]
        let working = tab(log, in: linker)
        let backup = tab(log, in: linker)

        row.call = "K7ABD"
        working.document.update(qso: row, undoManager: nil)

        XCTAssertEqual(backup.document.log.qsos.map(\.call), ["K7ABC"])
        XCTAssertEqual(backup.kept.count, 0)
    }

    // MARK: The strip is never stale

    /// The in-state tab closed by accident: the next contact is copied
    /// nowhere, and the strip must stop saying the last one was.
    @MainActor
    func testAContactWithNothingToSayClearsTheStrip() {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        salmon.document.append(qsos: [waRow(call: "K7ABC")], undoManager: nil)
        XCTAssertEqual(salmon.notices.current, "Also logged in TQP as WA")
        linker.unregister(texas.document)

        salmon.document.append(qsos: [waRow(call: "K7XYZ")], undoManager: nil)

        XCTAssertNil(salmon.notices.current)
    }

    @MainActor
    func testUndoingTheContactClearsTheStrip() {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        let original = waRow()
        salmon.document.append(qsos: [original], undoManager: nil)
        XCTAssertEqual(salmon.notices.current, "Also logged in TQP as WA")

        salmon.document.remove(ids: [original.id], undoManager: nil)

        XCTAssertNil(salmon.notices.current)
        XCTAssertEqual(texas.document.log.qsos, [])
    }

    /// The strip of the tab the copy landed in is not the linker's to clear.
    @MainActor
    func testTheReceivingTabsStripIsLeftAlone() {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        texas.notices.current = "something of its own"

        salmon.document.append(qsos: [waRow()], undoManager: nil)

        XCTAssertEqual(texas.notices.current, "something of its own")
    }

    // MARK: Off, unregistered, gone

    @MainActor
    func testSwitchedOffTheLinkerDoesNothing() {
        let linker = LogLinker(isEnabled: { false })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        let original = waRow()

        salmon.document.append(qsos: [original], undoManager: nil)
        salmon.document.remove(ids: [original.id], undoManager: nil)

        XCTAssertEqual(texas.document.log.qsos, [])
        XCTAssertEqual(texas.changes.count, 0)
        XCTAssertEqual(salmon.notices.all, [])
    }

    @MainActor
    func testAnUnregisteredTabGetsNothing() {
        let linker = LogLinker(isEnabled: { true })
        let texas = tab(texasLog(), in: linker)
        let salmon = tab(salmonLog(), in: linker)
        linker.unregister(texas.document)

        salmon.document.append(qsos: [waRow()], undoManager: nil)

        XCTAssertEqual(texas.document.log.qsos, [])
        XCTAssertEqual(salmon.notices.all, [])
    }

    @MainActor
    func testAClosedDocumentIsDropped() {
        let linker = LogLinker(isEnabled: { true })
        weak var closed: LogDocument?
        do {
            let texas = tab(texasLog(), in: linker)
            closed = texas.document
        }
        XCTAssertNil(closed, "the linker must not keep a closed log alive")
        let salmon = tab(salmonLog(), in: linker)

        salmon.document.append(qsos: [waRow()], undoManager: nil)

        XCTAssertEqual(salmon.notices.all, [])
        XCTAssertEqual(salmon.document.log.qsos.count, 1)
    }
}
