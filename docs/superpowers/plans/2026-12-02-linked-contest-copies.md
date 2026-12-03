# Linked Contest Copies Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A contact logged in an out-of-state log is copied, as its state, into every open in-state log that can take it, and the copy stays linked to its original through edits, deletes and undo.

**Architecture:** A pure decision type in Core (`ContactCopy`) answers "what rows, if any, belong in that other log" from the two logs and their party definitions. An app-level `LogLinker` knows the open documents, listens to each document's existing `QSOChange` feed, and applies the decisions to the other documents with `undoManager: nil`, telling the receiving window to save. The tie between an original and its copy is the shared `QSO.groupID`; nothing in the saved format changes.

**Tech Stack:** Swift 6, SwiftUI, AppKit `NSDocument` bridge, XCTest. XcodeGen (`project.yml` is the source of truth).

**Spec:** `docs/superpowers/specs/2026-12-02-linked-contest-copies-design.md` — read it first; this plan argues from it.

## Global Constraints

- Work in the worktree `.claude/worktrees/linked-contest-copies`, branch `worktree-linked-contest-copies`. Never `cd` to the main checkout.
- New source files need `xcodegen generate` before they build. Never edit `QSOPartyLogger.xcodeproj` by hand. Commit the regenerated `project.pbxproj` with the files that caused it.
- Before any `xcodebuild test`: `pgrep -x QSOPartyLogger`. A test run terminates a running copy of the app. If it prints a pid, stop and say so; do not run tests.
- Test command (one suite): `set -o pipefail; xcodebuild test -project QSOPartyLogger.xcodeproj -scheme QSOPartyLogger -destination 'platform=macOS' -only-testing:QSOPartyLoggerTests/<SuiteName> 2>&1 | tail -40`. Trust the log's own `** TEST SUCCEEDED **` / `Executed N tests, with 0 failures` lines, not the pipeline's exit code alone.
- `CWKeyerTests.testOnFinishedFiresAfterAbort` can hang when another `xcodebuild` is running; if a full run says FAILED on that test alone, rerun the suite alone.
- No `.qplog` schema change, no party JSON change, no change to scoring, Cabrillo or ADIF. The golden corpus and export fixtures must not move.
- `Sources/UI/` gets no party-specific branching. Every rule is read from `PartyDefinition`.
- Nothing at app launch may touch `AppSettings.shared` (the test bundle is hosted in the app and redirects preferences after launch). No menu `Toggle` bound to a setting.
- Every mutation the linker makes in another document passes `undoManager: nil`.
- A regression test is proven red first: see it fail with the real symptom before writing the code that passes it.
- In tests, setup mutations pass `undoManager: nil`; without a run loop every `registerUndo` lands in one undo group.
- Commit messages end with `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`.
- Docs ship with the behaviour: README features, keyboard table, test count (Task 5).

## Review Focus

Inputs the spec implies that are most likely to bite on contest day, each pinned by a test in the task named:

1. A Washington rover worked a second time from another county on the same band and mode — the second copy would be a dupe in the in-state log and must be skipped with a notice (Task 1, `testASecondCountyOnTheSameBandAndModeIsADupe`).
2. A contact made after the in-state party closed for the night while the out-of-state party is still running (0300Z on 20 Sep 2026: TQP off, Salmon Run on) (Task 1, `testAContactInTheOvernightBreakIsNotCopied`).
3. A bundled schedule dated a year ago must not switch copying off (Task 1, `testAScheduleForAnotherDateDoesNotBlock`).
4. Undo then redo of a logged contact must not leave two copies, and undo of a delete must not duplicate one (Task 2, `testRedoDoesNotDuplicateTheCopy`).
5. A call corrected in the in-state tab must reach the original without the two documents echoing edits at each other forever (Task 2, `testACallCorrectedInTheCopyReachesTheOriginal`, which also asserts the change count).

---

### Task 1: `ContactCopy` — the decision, in Core

**Files:**
- Create: `Sources/Core/Engine/ContactCopy.swift`
- Test: `Tests/Core/ContactCopyTests.swift`

**Interfaces:**
- Consumes (all exist): `PartyCatalog.party(id:)`, `PartyDefinition.state(forCounty:)`, `.counties`, `.hasHomeRegion`, `.validBands`, `.allowedModeClasses`, `.excludedRawModes`, `.schedule`, `.exchangeIncludesSerial`, `.exchangeIncludesName`, `.memberExchange`; `ExchangeParser.parse(_:party:role:)`; `CountyLineExpander.QSOEntry`; `DupeChecker.existingDupePairs(call:band:modeClass:myLocs:theirLocs:log:)`; `ContestLog.sideID`, `.myLocation.sentExchanges`, `.station.callsign`, `.myPotaRefs`; `PartyLowering.insideID`; `ExchangeElementID`.
- Produces:

```swift
enum ContactCopy {
    enum Skip: Equatable, Sendable {
        /// The state token the target refused; "" when a county-line
        /// original's counties lie in more than one state.
        case stateNotAccepted(String)
        /// ExchangeElementID.serial, .name or .member
        case needsExchange(String)
        case bandNotRun(Band)
        /// The raw mode
        case modeNotRun(String)
        case notRunning
        case dupe(band: Band, modeClass: ModeClass)
    }

    enum Decision: Equatable, Sendable {
        /// Conditions 1–4 of the spec: not a source, not a host, different
        /// station, or no county to translate. Nothing is shown.
        case notApplicable
        case skip(Skip)
        case copy(rows: [QSO], state: String)
    }

    /// The spec's 24 hours.
    static let offPeriodMargin: TimeInterval = 24 * 3600

    static func isSource(_ log: ContestLog, party: PartyDefinition) -> Bool   // condition 1
    static func isHost(_ log: ContestLog, party: PartyDefinition) -> Bool     // condition 2

    /// `rows` are every row of one contact (one groupID) in `source`.
    /// `checkingDupes: false` is the re-check after an edit (conditions 5–9).
    static func decide(
        contact rows: [QSO],
        source: ContestLog, sourceParty: PartyDefinition,
        target: ContestLog, targetParty: PartyDefinition,
        checkingDupes: Bool = true
    ) -> Decision

    static func inOffPeriod(_ date: Date, schedule: [PartyDefinition.ScheduleWindow]?) -> Bool

    /// What an original and its copy have in common — the fields an edit syncs.
    struct SharedFacts: Equatable, Sendable {
        var call: String
        var band: Band
        var modeClass: ModeClass
        var rawMode: String
        var freqKHz: Int?
        var timestampUTC: Date
        var rstSent: String
        var rstRcvd: String
    }
    static func sharedFacts(of row: QSO) -> SharedFacts
    static func applying(_ facts: SharedFacts, to row: QSO) -> QSO

    /// The notice strip's line for one target. `nil` for `.notApplicable`.
    /// `removed: true` words a copy taken out after an edit.
    static func noticeText(_ decision: Decision, targetLabel: String, removed: Bool = false) -> String?
}
```

Rules the signatures do not determine:

- Conditions are checked in the spec's order 1–10; the first failure is the result.
- Condition 3 compares `station.callsign` case-insensitively; two empty callsigns do not match.
- Condition 4: every row's `theirLoc` (uppercased) must be a county `abbr` of the source party. Condition 5: map each to `sourceParty.state(forCounty:)`; more than one distinct state → `.skip(.stateNotAccepted(""))`; otherwise the state must come back from `ExchangeParser.parse(state, party: targetParty, role: .inState)` as `.success` with `isInStateCounties == false`.
- Condition 6 order: serial, then name, then member.
- Condition 8: mode class not in `allowedModeClasses`, or raw mode in `excludedRawModes` (case-insensitive) → `.modeNotRun(rawMode)`.
- Condition 10 asks `DupeChecker.existingDupePairs` with the target's sent counties as `myLocs` and `[state]` as `theirLocs`, against the target's rows **other than** those sharing the contact's `groupID`. Any pair → `.dupe`.
- `inOffPeriod`: `nil` or empty schedule → false; inside any window (`start <= date && date < end`) → false; otherwise true only if `date` is within `offPeriodMargin` before some window's `start` or after some window's `end`.
- The copy's rows: one per target sent county (non-empty entries of `target.myLocation.sentExchanges`), all with the original's `groupID` and fresh `id`s. From the first original row: `timestampUTC`, `call`, `band`, `modeClass`, `rawMode`, `freqKHz`, `rstSent`, `rstRcvd`, `posture`, `notes`, `theirPotaRefs`. From the target log: `myLoc`, `myPotaRefs` (nil when empty). `theirLoc` is the state. No serial, name, member or callbook. Build each `QSO` directly with the v2 initialiser (`CountyLineExpander.expand` mints its own `groupID`, so it is not used).
- `applying(_:to:)` changes only the eight shared fields.
- `noticeText` copy, exactly (`TQP` stands for `targetLabel`; band is `band.rawValue`, mode is `modeClass.displayName`):

| Decision | Text |
| --- | --- |
| `.copy(_, state: "WA")` | `Also logged in TQP as WA` |
| `.skip(.dupe(band: 20m, modeClass: .cw))` | `Not copied to TQP — already worked there on 20m CW` |
| `.skip(.notRunning)` | `Not copied to TQP — not on the air right now` |
| `.skip(.needsExchange(serial))` | `Not copied to TQP — it needs a serial number` |
| `.skip(.needsExchange(name))` | `Not copied to TQP — it needs a name` |
| `.skip(.needsExchange(member))` | `Not copied to TQP — it needs a member number` |
| `.skip(.bandNotRun(60m))` | `Not copied to TQP — it does not run 60m` |
| `.skip(.modeNotRun("FT8"))` | `Not copied to TQP — it does not accept FT8` |
| `.skip(.stateNotAccepted("WA"))` | `Not copied to TQP — it does not take WA` |
| `.skip(.stateNotAccepted(""))` | `Not copied to TQP — the counties are in two states` |
| any skip with `removed: true` | the same tail after `Removed from TQP — ` |

Write the band exactly as `Band.rawValue` prints it; if that is not `20m`, use what it prints and make the tests agree.

- [ ] **Step 1: Write the failing tests** in `Tests/Core/ContactCopyTests.swift`.

Fixture, used by every test (real bundled parties — Texas in-state, Salmon Run out-of-state, the spec's own example):

```swift
private var tqp: PartyDefinition!     // PartyCatalog.party(id: "tqp")
private var warun: PartyDefinition!   // PartyCatalog.party(id: "warun")
/// 19 Sep 2026 18:00Z — both parties on the air.
private let bothOn = ISO8601DateFormatter().date(from: "2026-09-19T18:00:00Z")!

private func station() -> StationProfile { var s = StationProfile(); s.callsign = "KE5CW"; return s }
private func texasLog(counties: [String] = ["ANDE"], qsos: [QSO] = []) -> ContestLog {
    ContestLog(partyID: "tqp", station: station(), myLocation: .inState(counties: counties), qsos: qsos)
}
private func salmonLog(qsos: [QSO] = []) -> ContestLog {
    ContestLog(partyID: "warun", station: station(), myLocation: .outOfState(location: "TX"), qsos: qsos)
}
private func waRow(call: String = "K7ABC", county: String = "KING", band: Band = .m20,
                   modeClass: ModeClass = .cw, rawMode: String = "CW",
                   at date: Date? = nil, groupID: UUID = UUID()) -> QSO {
    QSO(groupID: groupID, timestampUTC: date ?? bothOn, call: call, band: band, modeClass: modeClass,
        rawMode: rawMode, freqKHz: 14_035, rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: county)
}
```

(Use whatever the 20 m case of `Band` is actually called.)

Tests and their assertions:

- `testAWashingtonCountyBecomesWAInTheTexasLog` — `decide` returns `.copy`; one row; `theirLoc == "WA"`, `myLoc == "ANDE"`, `call == "K7ABC"`, `groupID ==` the original's, `id !=` the original's, `timestampUTC == bothOn`, `freqKHz == 14_035`, `serialSent == nil`.
- `testACountyLineTexanGetsOneRowPerSentCounty` — target counties `["ANDE", "ANDR"]` → two rows, `myLoc`s `["ANDE", "ANDR"]`, same `groupID`.
- `testACountyLineOriginalInOneStateIsOneCopy` — two source rows (`KING`, `PIE`, one `groupID`) → `.copy` with one row, state `WA`.
- `testAnInStateSourceIsNotApplicable` — source log `.inState` → `.notApplicable`.
- `testAnOutOfStateTargetIsNotApplicable` — target Texas log `.outOfState(location: "OK")` → `.notApplicable`.
- `testADifferentStationIsNotApplicable` — target callsign `W5XYZ` → `.notApplicable`.
- `testANonCountyRowIsNotApplicable` — source row `theirLoc: "TX"` → `.notApplicable`.
- `testATargetThatNeedsASerialIsSkipped` — target `ContestLog(partyID: "cqp", …inState(counties: [first CQP county abbr]))`, party `cqp` → `.skip(.needsExchange(ExchangeElementID.serial))`.
- `testATargetThatNeedsANameIsSkipped` — target party `mnqp` → `.skip(.needsExchange(ExchangeElementID.name))`.
- `testABandTheTargetDoesNotRunIsSkipped` — pick a `Band` not in `tqp.validBands` (assert the precondition with `XCTSkipIf` if every band is valid) → `.skip(.bandNotRun(band))`.
- `testAnExcludedRawModeIsSkipped` — source: the Salmon Run log with a row `modeClass: .digital, rawMode: "FT8"`; target: an `okqp` in-state log (its first county). Assert the precondition first — `okqp.excludedRawModes` contains `FT8` — then `.skip(.modeNotRun("FT8"))`.
- `testAContactInTheOvernightBreakIsNotCopied` — row at `2026-09-20T03:00:00Z` → `.skip(.notRunning)`.
- `testAContactBeforeTheTargetOpensIsNotCopied` — source `tqp` out-of-state (`.outOfState(location: "WA")`, row county `ANDE`), target `warun` in-state (`.inState(counties: ["KING"])`), row at `2026-09-19T14:30:00Z` → `.skip(.notRunning)`.
- `testAScheduleForAnotherDateDoesNotBlock` — row at `2027-09-18T18:00:00Z` → `.copy`.
- `testOffPeriodEdges` — `inOffPeriod` with `tqp.schedule`: false at `2026-09-19T14:00:00Z`, true at `2026-09-20T02:00:00Z` (end is exclusive), true at `2026-09-21T19:59:00Z`, false at `2026-09-21T20:01:00Z`, false for `nil` and `[]`.
- `testASecondCountyOnTheSameBandAndModeIsADupe` — target log already holds a `K7ABC` 20 m CW row with `myLoc: "ANDE"`, `theirLoc: "WA"` and a different `groupID` → `.skip(.dupe(band:, modeClass: .cw))`.
- `testTheCopyItselfIsNotItsOwnDupe` — target holds a row with the **same** `groupID` → `.copy`.
- `testTheEditRecheckIgnoresDupes` — same target as the dupe test, `checkingDupes: false` → `.copy`.
- `testApplyingSharedFactsChangesOnlyThoseFields` — a Texas row with `myLoc: "ANDE"`, `theirLoc: "WA"`; apply facts with call `K7ABD`, another band, `rstRcvd: "579"`; assert those changed and `id`, `groupID`, `myLoc`, `theirLoc` did not.
- `testNoticeText` — one `XCTAssertEqual` per row of the table above, plus `nil` for `.notApplicable`.

- [ ] **Step 2: Run to see them fail**

Run `xcodegen generate`, then the test command with `-only-testing:QSOPartyLoggerTests/ContactCopyTests`.
Expected: build failure, `cannot find 'ContactCopy' in scope`.

- [ ] **Step 3: Implement `ContactCopy`** in `Sources/Core/Engine/ContactCopy.swift` to the interface and rules above. Header comment: what it answers, that it reads each party's own definition and guesses no sponsor's rule, and a pointer to the spec.

- [ ] **Step 4: Run to see them pass**

Same command. Expected: `Executed 20 tests, with 0 failures` and `** TEST SUCCEEDED **`.

- [ ] **Step 5: Commit**

```bash
git add Sources/Core/Engine/ContactCopy.swift Tests/Core/ContactCopyTests.swift QSOPartyLogger.xcodeproj/project.pbxproj
git commit -m "ContactCopy: decide what a contact in one log becomes in another"
```

---

### Task 2: `LogLinker` — applying the decisions across open documents

**Files:**
- Create: `Sources/App/LogLinker.swift`
- Test: `Tests/App/LogLinkerTests.swift`

**Interfaces:**
- Consumes: Task 1's `ContactCopy` (all of it); `LogDocument.append(qsos:undoManager:)`, `.remove(ids:undoManager:)`, `.update(qsos:actionName:undoManager:)`, `.qsoObserver`, `.log`, `.party`; `QSOChange`; `LogDocument.contestShortLabel(partyID:)`.
- Produces:

```swift
@MainActor
final class LogLinker {
    static let shared = LogLinker()

    /// `isEnabled` is read on every change; `shared` reads
    /// `AppSettings.shared.copyContactsToInStateLogs` (Task 3) — lazily, so
    /// building the linker touches no settings.
    init(isEnabled: @escaping @MainActor () -> Bool = { AppSettings.shared.copyContactsToInStateLogs })

    /// `keep` makes the window save what the linker just changed in
    /// `document`; `notify` shows one line in that window's notice strip.
    func register(_ document: LogDocument,
                  keep: @escaping @MainActor () -> Void,
                  notify: @escaping @MainActor (String) -> Void)
    func unregister(_ document: LogDocument)

    /// Called from the document's `qsoObserver`.
    func handle(_ change: QSOChange, in document: LogDocument)
}
```

Until Task 3 lands, give `init` the default `{ true }` and switch it in Task 3.

Behaviour the signature does not determine (spec § "App: `LogLinker`"):

- Documents are held weakly; a document that has gone is dropped on the next change.
- `handle` returns at once when `isEnabled()` is false, when the linker is in the middle of its own mutation (a private flag set around every mutation it makes), when `document` is not registered, or when it has no `party`.
- `.added(rows)`: for each distinct `groupID`, take **every** row with that `groupID` now in `document.log`. For each other registered document with a party: if it already holds a row with that `groupID`, do nothing; otherwise `decide`. `.copy` → `append(qsos:undoManager: nil)` then that document's `keep()`. Collect `noticeText` for each target; if any, call the **changed** document's `notify` once with the lines joined by ` · `.
- `.removed(rows)`: for each `groupID` with no row left in `document.log`, and only when `ContactCopy.isSource(document.log, party:)`: in each other registered document where `ContactCopy.isHost` holds, remove the rows with that `groupID` (`remove(ids:undoManager: nil)`, then `keep()`). No notice.
- `.replaced(replacements)`: for each distinct `groupID` among the `new` rows, in each other registered document holding rows with that `groupID`:
  - `decide(contact: document's rows for the group, source: document.log, …, target: other.log, …, checkingDupes: false)`.
  - `.skip(reason)` → remove the other document's rows for the group, `keep()`, and notify the changed document with `noticeText(…, removed: true)`.
  - `.copy(_, state)` → the other document's rows get the shared facts of the edited row and `theirLoc = state`.
  - `.notApplicable` (the edit was made in the copy, or the pair is not source/host) → the other document's rows get the shared facts of the edited row; nothing else.
  - Apply with one `update(qsos:actionName: "Edit Contact", undoManager: nil)` holding only rows that actually differ; if none differ, do not call `update` and do not call `keep`.
- `LogLinker` logs one line per mutation it makes, through `Logger(subsystem: Bundle.main.bundleIdentifier ?? "QSOPartyLogger", category: "linker")`: the action, the target's short label, the row count.

- [ ] **Step 1: Write the failing tests** in `Tests/App/LogLinkerTests.swift` (`@MainActor` test methods).

Fixture:

```swift
private struct Tab {
    let document: LogDocument
    var kept = Counter()        // final class Counter { var count = 0 }
    var notices = Lines()       // final class Lines { var all: [String] = [] }
}
/// A document with its log set, registered with `linker`, and its observer
/// wired the way MainView wires it.
@MainActor private func tab(_ log: ContestLog, in linker: LogLinker) -> Tab
```

`tab` sets `document.log = log`, registers with closures that bump `kept.count` and append to `notices.all`, and sets `document.qsoObserver = { [weak document] in guard let document else { return }; linker.handle($0, in: document) }`. Logs come from the same `texasLog()` / `salmonLog()` / `waRow()` helpers as Task 1 (copy them; test files do not share helpers). Each test builds `LogLinker(isEnabled: { true })` unless stated.

- `testLoggingInTheOutOfStateTabCopiesIntoTheInStateTab` — append `waRow()` to the Salmon Run tab (`undoManager: nil`). Texas document has 1 row, `theirLoc == "WA"`, same `groupID`; Texas `kept.count == 1`; Salmon Run `notices.all == ["Also logged in TQP as WA"]`; Texas `notices.all` is empty.
- `testLoggingInTheInStateTabCopiesNothing` — append a Texas row (`theirLoc: "WA"`) to the Texas tab; Salmon Run document is still empty; no notices anywhere.
- `testASkipIsAnnouncedAndNothingIsCopied` — row at `2026-09-20T03:00:00Z`; Texas empty; Salmon Run notice `Not copied to TQP — not on the air right now`; Texas `kept.count == 0`.
- `testTwoInStateTabsAreBothNamed` — two Texas tabs; one notice containing ` · `; both hold a copy.
- `testUndoInTheOriginatingTabRemovesTheCopy` — `let undo = UndoManager(); undo.groupsByEvent = false`; `undo.beginUndoGrouping()`, append with `undoManager: undo`, `undo.endUndoGrouping()`; `undo.undo()` → both documents empty.
- `testRedoDoesNotDuplicateTheCopy` — as above, then `undo.redo()` → Texas holds exactly 1 row; `undo.undo()`, `undo.redo()` again → still exactly 1.
- `testTheCopyIsNotOnTheReceivingTabsUndoStack` — append one hand-typed Texas row (`theirLoc: "OK"`) to the Texas tab inside its own explicit undo group on `texasUndo`; then log a WA contact in the Salmon Run tab; `texasUndo.undo()` → the Texas document holds exactly one row and it is the copy (`theirLoc == "WA"`).
- `testDeletingTheOriginalRemovesTheCopy` — `remove(ids:)` the original → Texas empty, Texas `kept.count == 2`.
- `testDeletingOneRowOfACountyLineOriginalKeepsTheCopy` — two-row original (`KING`, `PIE`); remove one row → Texas still holds the copy.
- `testDeletingTheCopyLeavesTheOriginal` — remove the copy in Texas → Salmon Run still has its row.
- `testACallCorrectedInTheOriginalReachesTheCopy` — `update(qso:)` the original with call `K7ABD` → Texas row's call is `K7ABD`, `theirLoc` still `WA`, `myLoc` still `ANDE`.
- `testACallCorrectedInTheCopyReachesTheOriginal` — `update(qso:)` the Texas copy with call `K7ABD` → Salmon Run row's call is `K7ABD`, its `theirLoc` still `KING`. Also count the `QSOChange`s each document reports during the edit (wrap the observer): Texas reports exactly 1, Salmon Run exactly 1.
- `testAnEditThatDisqualifiesTheCopyRemovesItWithANotice` — edit the original's `timestampUTC` to `2026-09-20T03:00:00Z` → Texas empty; Salmon Run's last notice is `Removed from TQP — not on the air right now`.
- `testAnEditNeverCreatesACopy` — log at `03:00Z` (skipped), then edit the original's time to `bothOn` → Texas still empty.
- `testAnUnchangedEditTouchesNothing` — `update(qso:)` the original with only `notes` changed → Texas `kept.count` unchanged from after the copy.
- `testSwitchedOffTheLinkerDoesNothing` — `LogLinker(isEnabled: { false })`; append, then remove → Texas never changes, no notices.
- `testAnUnregisteredTabGetsNothing` — `unregister` the Texas document, then log → Texas empty.
- `testAClosedDocumentIsDropped` — create the Texas tab in an inner scope so the document is released; logging in Salmon Run does not crash and produces no notice.

- [ ] **Step 2: Run to see them fail**

`xcodegen generate`, then `-only-testing:QSOPartyLoggerTests/LogLinkerTests`.
Expected: build failure, `cannot find 'LogLinker' in scope`.

- [ ] **Step 3: Implement `LogLinker`** in `Sources/App/LogLinker.swift`.

- [ ] **Step 4: Run to see them pass**

Expected: `Executed 18 tests, with 0 failures`, `** TEST SUCCEEDED **`. Then run `ContactCopyTests` and `LogDocumentTests` as well; both still pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/App/LogLinker.swift Tests/App/LogLinkerTests.swift QSOPartyLogger.xcodeproj/project.pbxproj
git commit -m "LogLinker: keep a contact's copy in step across open logs"
```

---

### Task 3: The setting and its key

**Files:**
- Modify: `Sources/App/AppSettings.swift` (beside `qsoBroadcastEnabled`, line ~82, and its load at line ~499)
- Modify: `Sources/App/LogLinker.swift` (the `init` default)
- Modify: `Sources/UI/KeyMonitorGate.swift` (`Action`, `commandAction`, line ~291)
- Modify: `Sources/UI/KeyDiagnostics.swift` (the action's readout name, beside line ~201)
- Modify: `Sources/UI/ShortcutHint.swift` (`ShortcutLegend.items`)
- Test: `Tests/App/ContactCopyPreferenceTests.swift`; add to `Tests/App/KeyMonitorGateTests.swift`

**Interfaces:**
- Produces: `AppSettings.copyContactsToInStateLogs: Bool` — default **true**, stored under the key `"copyContactsToInStateLogs"`. `KeyMonitorGate.Action.toggleContactCopying`, fired by ⌥⌘L (key code 37 with option and without shift; ⇧⌘L stays `.sendLogToRUMlog`).
- `LogLinker.init`'s default `isEnabled` becomes `{ AppSettings.shared.copyContactsToInStateLogs }`.

- [ ] **Step 1: Write the failing tests**

`ContactCopyPreferenceTests` (model on `Tests/App/QSOBroadcastPreferenceTests.swift`, suite name `org.b5n.QSOPartyLogger.tests.contactcopy`):

- `testAnEmptyStoreIsOn` — `AppSettings(defaults: scratch).copyContactsToInStateLogs == true`.
- `testOffPersistsUnderItsOwnKey` — set false; `scratch.object(forKey: "copyContactsToInStateLogs") as? Bool == false`; a second `AppSettings(defaults: scratch)` reads false.

In `KeyMonitorGateTests`, following the file's existing style for ⇧⌘L:

- `testOptionCommandLTogglesContactCopying` — ⌥⌘L resolves to `.toggleContactCopying`.
- `testShiftCommandLStillSendsTheLog` — ⇧⌘L still resolves to `.sendLogToRUMlog`.
- `testPlainCommandLIsLeftAlone` — ⌘L resolves to no action.

- [ ] **Step 2: Run to see them fail** — `-only-testing:QSOPartyLoggerTests/ContactCopyPreferenceTests -only-testing:QSOPartyLoggerTests/KeyMonitorGateTests`. Expected: build failure on the missing members.

- [ ] **Step 3: Implement.** The setting follows `qsoBroadcastEnabled` exactly (property with `didSet`, load with `?? true`). Doc comment: on by default because the operator asked for it; off, the linker does nothing at all. Legend item: `Item(keys: "⌥⌘L", action: "copy contacts to in-state logs")`, after the ⇧⌘L item. Diagnostics name: `"contact copying"`.

- [ ] **Step 4: Run to see them pass**, plus `ShortcutHintsTests`, `KeyDiagnosticsTests`, `PreferenceIsolationTests`, `LogLinkerTests`. Expected: all `0 failures`. If a legend or diagnostics test pins the item list or count, update it to include the new item.

- [ ] **Step 5: Commit**

```bash
git add Sources/App/AppSettings.swift Sources/App/LogLinker.swift Sources/UI/KeyMonitorGate.swift Sources/UI/KeyDiagnostics.swift Sources/UI/ShortcutHint.swift Tests/App/ContactCopyPreferenceTests.swift Tests/App/KeyMonitorGateTests.swift QSOPartyLogger.xcodeproj/project.pbxproj
git commit -m "Copying contacts to in-state logs: the setting and ⌥⌘L"
```

---

### Task 4: Wire the window

**Files:**
- Modify: `Sources/UI/MainView.swift` — `onAppear` wiring beside the `qsoObserver` closure (line ~1215), `onDisappear` (line ~662), `perform(_:)` (line ~2371), a new `@State`, the `EntrySection(...)` call (line ~501), the settings `.onChange` chain (line ~558), and a new helper beside `autoSaveAfterChange()` (line ~2260)
- Modify: `Sources/UI/EntrySection.swift` — one more binding (beside `exportNotice`, line 39) and one more block in `noticeStrip` (after the export notice, line ~266)
- Modify: `Sources/App/QSOPartyLoggerApp.swift` — one more `Button` in the existing `CommandGroup`

**Interfaces:**
- Consumes: `LogLinker.shared.register/unregister/handle` (Task 2), `AppSettings.copyContactsToInStateLogs` and `KeyMonitorGate.Action.toggleContactCopying` (Task 3).

There is no unit test for this task — it is view glue. It is verified by build, by the full suite still passing, and by the log line in Step 4.

- [ ] **Step 1: `EntrySection`.** Add `@Binding var copyNotice: String?`. In `noticeStrip`, after the export notice, the same shape as the export notice's `HStack`: `Label(notice, systemImage: "arrow.turn.down.right")`, `.font(.caption)`, `.foregroundStyle(.secondary)`, a dismiss button with `.accessibilityLabel("Dismiss copy notice")` that sets `copyNotice = nil`.

- [ ] **Step 2: `MainView`.**
  - `@State private var copyNotice: String?`, passed as `copyNotice: $copyNotice` in the existing `EntrySection(...)` call.
  - A helper `keepLinkedChange()` beside `autoSaveAfterChange()`: find the `NSDocument` the same way; if it has a `fileURL`, save exactly as `autoSaveAfterChange()` does; otherwise `nsDocument.updateChangeCount(.changeDone)`. Log one line through a `Logger` with category `"linker"`: `kept linked change in <short label>: saved` or `: marked edited (no file yet)` or `: no document reachable`.
  - In `onAppear`'s wiring, where `document.qsoObserver` is set: register with `LogLinker.shared.register(document, keep: { keepLinkedChange() }, notify: { copyNotice = $0 })`, and have the existing observer closure also call `LogLinker.shared.handle(change, in: document)` **after** `broadcaster.handle(...)`.
  - In `onDisappear`, before `document.qsoObserver = nil`: `LogLinker.shared.unregister(document)`.
  - In `perform(_:)`: `case .toggleContactCopying: settings.copyContactsToInStateLogs.toggle()`.
  - On the modifier chain that already holds `.onChange(of: settings.qsoBroadcast)`: `.onChange(of: settings.copyContactsToInStateLogs) { copyNotice = settings.copyContactsToInStateLogs ? "Copying contacts to in-state logs is on (⌥⌘L)" : "Copying contacts to in-state logs is off (⌥⌘L)" }`.
  - `MainView`'s `leftPane` is at the type-checker's limit. Add nothing inline to it beyond the one extra argument to `EntrySection(...)`. If the build fails with "unable to type-check this expression in reasonable time", move the addition out of the pane; do not simplify the pane.

- [ ] **Step 3: The menu item.** In `QSOPartyLoggerApp`'s existing `CommandGroup(after: .help)`, a second `Button("Copy Contacts to In-State Logs") { AppSettings.shared.copyContactsToInStateLogs.toggle() }` with `.keyboardShortcut("l", modifiers: [.command, .option])`. A `Button`, not a `Toggle` — the comment already there says why; extend it to name this item too.

- [ ] **Step 4: Build, then run everything**

```bash
pgrep -x QSOPartyLogger
```
Expected: no output. Then:

```bash
set -o pipefail; xcodebuild -project QSOPartyLogger.xcodeproj -scheme QSOPartyLogger build 2>&1 | tail -5
```
Expected: `** BUILD SUCCEEDED **`.

```bash
set -o pipefail; xcodebuild test -project QSOPartyLogger.xcodeproj -scheme QSOPartyLogger -destination 'platform=macOS' 2>&1 | tail -15
```
Expected: `** TEST SUCCEEDED **`, `Executed 3550 tests, with 0 failures` (3507 before this plan + 20 in Task 1 + 18 in Task 2 + 5 in Task 3; if a count differs, report the real number and why).

Confirm the golden corpus and export fixtures did not move: `git status --short Tests/Fixtures` prints nothing.

- [ ] **Step 5: Commit**

```bash
git add Sources/UI/MainView.swift Sources/UI/EntrySection.swift Sources/App/QSOPartyLoggerApp.swift
git commit -m "Log window: register with the linker, show its notices, ⌥⌘L"
```

---

### Task 5: Docs

**Files:**
- Modify: `README.md` — the features list (beside "Every contest is a tab", line ~214), the keyboard table (after the `⇧⌘L` row, line ~145), the test count (line ~1412)

- [ ] **Step 1: Features.** One bullet after the tabs bullet, in the README's voice, saying: with one log open in-state and others out-of-state, a contact logged in an out-of-state tab is also logged in the in-state tab as its state (the Salmon Run county becomes `WA` in the Texas log); the copy follows its original — ⌘Z or delete in the tab where it was logged removes both, and a corrected call, band, mode, time or report in either tab corrects both; a line under the entry row says what happened or why it was not copied (a dupe there, the party off the air at that moment, a band or mode it does not run, an exchange that needs a serial or name); ⌘Z in the in-state tab never removes a copy; contacts logged while the in-state log was closed are not caught up; both rows still go to RUMlogNG; **⌥⌘L** turns it off and on.

- [ ] **Step 2: Keyboard table.** A row: `` | `⌥⌘L` | Copy contacts from out-of-state logs into the open in-state log — on or off (also Help › Copy Contacts to In-State Logs) | ``.

- [ ] **Step 3: Test count.** Replace `3507` with the number Task 4 Step 4 actually reported.

- [ ] **Step 4: Commit**

```bash
git add README.md
git commit -m "README: linked copies between open contest logs, ⌥⌘L"
```

---

## What stays unproven after this plan

No test saves an `NSDocument` from a tab that is not in front. The `linker` log category is the evidence: with two logs open, log a contact in the out-of-state tab and run

```bash
/usr/bin/log show --last 5m --predicate 'category == "linker"' --style compact
```

Expected: a `kept linked change in TQP: saved` line. Tom runs this himself — never launch the app or a GUI probe while he may be on the air.
