# Special Event Station Log Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A "Special Event Station" log type — an event callsign on the air, the operator's own call behind it — with coordinator-ready ADIF, per-log RUMlogNG opt-in, and ⇧⌘S working in logs that are not QSO parties.

**Architecture:** One bundled v2 contest file (`Resources/Contests/specialevent.json`) plus additive schema: a contest flag `eventStation`, declared entry-row traits, two log fields and three station fields. Every "which call is this?" decision goes through one pure namespace, `EventStation`, so UI files only ask it. The outgoing-spot path first stops requiring a `PartyDefinition` (a `SpotScope` value replaces it), as its own party-free commit.

**Tech Stack:** Swift 6, SwiftUI, macOS 15, XCTest, XcodeGen.

**Spec:** `docs/superpowers/specs/2026-12-03-special-event-station-design.md` — read it first; this plan argues from it.

## Global Constraints

- Schema changes are additive; every default keeps all 50 parties and POTA scoring, exporting and laying out exactly as today. `Tests/Fixtures/Equivalence/engine-golden.json` (288 entries) and the 22 fixture pairs in `Tests/Fixtures/Exports/` are never re-recorded by this work. `Resources/Contests/pota.json` and every file in `Resources/Parties/` are not edited.
- No contest-id or party-id branching anywhere in `Sources/UI/` — UI reads `ContestDefinition` flags and `EventStation` only.
- One concern per commit, in task order. Tasks 1 and 2 are party-free commits.
- Docs ship in the commit that changes behaviour (README features, keyboard table, test count where the README states one).
- Every new control has a keyboard path (form rows reachable by Tab count).
- New persisted keys are written only when set, so a log or profile that never uses them encodes byte-for-byte as before.
- Tests run without hardware or network and never read or write the real preferences or keychain.
- After adding or removing a source or test file: `xcodegen generate` (the `.xcodeproj` is generated; never hand-edit it).
- Test command (use `pipefail`; check `pgrep -fl QSOPartyLogger` is empty first — a test run kills a running copy):

  ```bash
  set -o pipefail; xcodebuild test -project QSOPartyLogger.xcodeproj -scheme QSOPartyLogger -destination 'platform=macOS' -derivedDataPath build/DerivedData -only-testing:QSOPartyLoggerTests/<TestClass> 2>&1 | tail -25
  ```

  Trust the log's own `** TEST SUCCEEDED **` / `Executed N tests` lines, not the exit code alone. Delete `build/DerivedData/Logs/Test/*.xcresult` between full runs.
- Commit messages end with `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`.
- Exact copy, wherever it appears:
  - Contest name: `Special Event Station`
  - RUMlog held status: `Special event log — not sent. Turn it on in Contest Setup.`
  - Setup switch: `Send this log's contacts to RUMlogNG`
  - Hub row without a party: `QSO Party Hub takes QSO party spots only`
  - Setup labels: `Event callsign`, `Operator (your call)`, `Event name (optional)`, `County`, `CQ zone`, `ITU zone`

## Review Focus

Inputs the spec implies and a person will hit; each has a test in the task named.

1. **Operators holds more than one call, or a host mark** (`KE5CW @W5XYZ`, `KE5CW,N5ABC`): `OPERATOR`, the cluster login and the spot poster are the first call, without `@`. — Task 2.
2. **Switching the Setup picker from the event log back to a party**: the callsign comes back as the operator's call; it is not left blank with the operator stranded in Operators. — Task 2 (pure function), Task 6 (wiring).
3. **The first log ever made is an event log** (no saved profile): the profile remembered afterwards has the operator as its callsign, never the event call. — Task 2.
4. **An event name with a slash or spaces** (`WAS 250/TX`): no `/` reaches a default file name; the cluster remark is one sanitised line. — Tasks 6 and 9.
5. **An event log saved, closed and reopened; and a party log saved by this build**: the event name and RUMlog switch survive; the party log's JSON gains no new keys. — Task 2.

---

### Task 1: Outgoing spots without a party (party-free refactor)

Turns ⇧⌘S on in any log with a contest. The only visible change is in a dedicated POTA log.

**Files:**
- Create: `Sources/Core/Spotting/SpotScope.swift`
- Modify: `Sources/Core/Spotting/SpotDraft.swift`, `Sources/Core/Spotting/SpotNetworkAvailability.swift`, `Sources/App/SpotDispatcher.swift`, `Sources/UI/SpotSheet.swift`, `Sources/UI/MainView.swift` (`spotContext` ~1719, `canSpot` ~1737, `retryFailedSpotNetworks`, `beginSpot`, the `SpotSheet(` call site and its `onSend`), `README.md` ("Spotting to the networks (⇧⌘S)" and "A dedicated POTA mode")
- Test: `Tests/Core/SpotScopeTests.swift` (new); `Tests/Core/SpotDraftTests.swift`, `Tests/App/SpotDispatcherTests.swift`, `Tests/Core/SpotNetworkAvailabilityTests.swift`, `Tests/Core/HubSelfSpotTests.swift` must pass **unedited**

**Interfaces:**
- Produces:
  ```swift
  struct SpotScope {
      /// First word of a cluster spot's remarks; nil writes none.
      let clusterTag: String?
      /// Present only for a QSO party: the hub, the county row.
      let party: PartyDefinition?
      init(party: PartyDefinition)        // clusterTag = party.cabrilloContest
      init(clusterTag: String?)           // party = nil
  }
  // SpotDraft
  func clusterFields(scope: SpotScope) -> ClusterSpot.Fields
  func problem(for network: SpotNetwork, scope: SpotScope) -> String?
  func problems(scope: SpotScope) -> [SpotNetwork: String]
  func canPost(scope: SpotScope) -> Bool
  func preview(for network: SpotNetwork, scope: SpotScope) -> String
  // SpotDispatcher
  func send(_ draft: SpotDraft, scope: SpotScope, now: Date = Date())
  // SpotNetworkAvailability.Context gains
  var isParty: Bool = true
  static let hubPartiesOnly = "QSO Party Hub takes QSO party spots only"
  ```
- The existing `party:` methods on `SpotDraft` and `SpotDispatcher.send(_:party:)` stay as one-line bridges to the `scope:` forms (`SpotScope(party:)`), the way `ScoreEngine`'s party overloads bridge — that is what lets the existing tests run unedited.

- [ ] **Step 1: Write the failing tests** in `Tests/Core/SpotScopeTests.swift`

```swift
final class SpotScopeTests: XCTestCase {
    private func draft(_ networks: Set<SpotNetwork>) -> SpotDraft {
        SpotDraft(station: "W1AW/5", frequencyKHz: 14250, county: nil, comment: "",
                  poster: "KE5CW", park: "", mode: "SSB", networks: networks)
    }

    func testClusterRemarkCarriesTheScopeTag() {
        let d = draft([.cluster])
        XCTAssertEqual(d.preview(for: .cluster, scope: SpotScope(clusterTag: "WAS-250")),
                       "DX 14250.0 W1AW/5 WAS-250")
    }

    func testNoTagWritesNoRemark() {
        XCTAssertEqual(draft([.cluster]).preview(for: .cluster, scope: SpotScope(clusterTag: nil)),
                       "DX 14250.0 W1AW/5")
    }

    func testPartyScopeEqualsThePartyForm() throws {
        let ksqp = try XCTUnwrap(PartyCatalog.party(id: "ksqp"))
        var d = draft([.cluster]); d.county = ksqp.counties.first?.abbr
        XCTAssertEqual(d.preview(for: .cluster, scope: SpotScope(party: ksqp)),
                       d.preview(for: .cluster, party: ksqp))
        XCTAssertEqual(d.problems(scope: SpotScope(party: ksqp)), d.problems(party: ksqp))
    }

    func testHubIsNeverPostableWithoutAParty() {
        let scope = SpotScope(clusterTag: nil)
        XCTAssertEqual(draft([.hub]).problem(for: .hub, scope: scope),
                       SpotNetworkAvailability.hubPartiesOnly)
        XCTAssertFalse(draft([.hub]).canPost(scope: scope))
    }

    func testHubUnavailableSaysWhyWithoutAParty() {
        let context = SpotNetworkAvailability.Context(
            clusterConnected: true, clusterHost: "node", clusterBlockedReason: nil,
            hubHost: nil, target: .myself, myParks: [], draftPark: "", isParty: false)
        XCTAssertEqual(SpotNetworkAvailability.availability(of: .hub, in: context),
                       .unavailable(SpotNetworkAvailability.hubPartiesOnly))
        XCTAssertEqual(SpotNetworkAvailability.available(in: context), [.cluster])
    }

    @MainActor
    func testDispatcherNeverPostsToTheHubWithoutAParty() {
        var hubPosts = 0, clusterCommands: [String] = []
        let dispatcher = SpotDispatcher(transports: .init(
            sendClusterCommand: { clusterCommands.append($0); return true },
            postToHub: { _, _ in hubPosts += 1 },
            postToPota: { _ in }))
        dispatcher.send(draft([.cluster, .hub]), scope: SpotScope(clusterTag: "WAS-250"))
        XCTAssertEqual(clusterCommands, ["DX 14250.0 W1AW/5 WAS-250"])
        XCTAssertEqual(hubPosts, 0)
    }
}
```

The exact frequency text is whatever `SpotFrequency.text(kHz: 14250)` returns — read it and match the literal in the three assertions before running.

- [ ] **Step 2: Run** `-only-testing:QSOPartyLoggerTests/SpotScopeTests` after `xcodegen generate`. Expected: build fails — `SpotScope` undefined.

- [ ] **Step 3: Implement** `SpotScope`, the `scope:` methods (hub `problem` with no party returns `hubPartiesOnly`; with a party, exactly today's body), the dispatcher's `scope:` send (hub transport only when `scope.party` is non-nil), `Context.isParty` (hub case returns `.unavailable(hubPartiesOnly)` when false, before the host check), and the `party:` bridges.

- [ ] **Step 4: Rewire `SpotSheet` and `MainView`.**
  - `SpotSheet`: `let party: PartyDefinition` becomes `let scope: SpotScope`; every `party:` call becomes `scope:`; the county `GridRow` (and its `.county` focus stop) renders only when `scope.party != nil`, labelled from `scope.party!.countyTerm`.
  - `MainView`: add `private var spotScope: SpotScope?` — `party.map(SpotScope.init(party:))`, else for `flow.standaloneContest` `SpotScope(clusterTag: contest.cabrillo.contest)`, else nil. `canSpot` and `retryFailedSpotNetworks` test `spotScope != nil` where they tested `party != nil`. `spotContext` passes `isParty: party != nil`. `beginSpot`: with a party, today's `HubSpotPrefill` path unchanged; without one, build the draft from `station.uppercased()`, `frequencyKHz ?? 0`, `county: nil`, the same poster. The sheet's `onSend` calls `spotDispatcher.send(_, scope:)`. `offerReSpotOnCountyChange` is not touched (it is hub-only and already requires a party's county).
  - Keep `MainView` additions inside the existing private helpers — do not add inline expressions to `leftPane` (type-checker budget).

- [ ] **Step 5: Run** `SpotScopeTests`, `SpotDraftTests`, `SpotDispatcherTests`, `SpotNetworkAvailabilityTests`, `HubSelfSpotTests`, `HubSpotPrefillTests`, `SpotCommandTests`. Expected: all pass; `git diff --stat -- Tests` shows only the new file.

- [ ] **Step 6: README.** In "Spotting to the networks (⇧⌘S)": the sheet opens in any log with a contest; the hub row is a QSO party's alone and says so; a POTA log offers the cluster and POTA. In "A dedicated POTA mode": ⇧⌘S works there, cluster remark `POTA`.

- [ ] **Step 7: Commit** — `Spots: the sheet no longer needs a party (⇧⌘S in POTA logs)`.

---

### Task 2: Schema additions and `EventStation` (party-free)

**Files:**
- Create: `Sources/Core/Models/EventStation.swift`, `docs/research/specialevent/SOURCES.md`, `docs/research/specialevent/2026-WAS-250-W1AW-Portable-Operator-Guidelines-002.pdf` (copy of the fetched PDF at `~/.claude/projects/-Users-tom-AppDev-Apple-QSOPartyLogger/af04515c-316a-417e-9d8e-6307419b3781/tool-results/webfetch-1796320027042-5o6msa.pdf`; if that file is gone, re-fetch the URL in the spec)
- Modify: `Sources/Core/Contests/ContestRules.swift` (`ContestFamily`), `Sources/Core/Contests/ContestDefinition.swift`, `Sources/Core/Models/ContestLog.swift`, `Sources/Core/Models/StationProfile.swift`
- Test: `Tests/Core/EventStationTests.swift` (new), `Tests/Core/ContestDefinitionTests.swift`, `Tests/Core/StationProfileNormalizationTests.swift`

**Interfaces:**
- Produces:
  ```swift
  // ContestRules.swift
  enum ContestFamily { …; case specialEvent }   // raw value "specialEvent"

  // ContestDefinition.swift
  struct EntryRowTraits: Codable, Equatable, Sendable {
      let state: Bool; let notes: Bool; let reportsInSpaceCycle: Bool
      static let none = EntryRowTraits(state: false, notes: false, reportsInSpaceCycle: false)
  }   // each key decodeIfPresent ?? false
  let eventStation: Bool          // JSON "eventStation", default false
  let entryRow: EntryRowTraits    // JSON "entryRow", default .none
  var rowShowsState: Bool { potaProgram || entryRow.state }
  var rowShowsNotes: Bool { potaProgram || entryRow.notes }
  var rowReportsInSpaceCycle: Bool { potaProgram || entryRow.reportsInSpaceCycle }

  // ContestLog.swift — encoded only when non-empty / true
  var eventName: String = ""
  var sendsToLogbook: Bool = false

  // StationProfile.swift — encoded only when non-empty; folded by normalized()
  var county: String = ""
  var cqZone: String = ""
  var ituZone: String = ""

  // EventStation.swift
  enum EventStation {
      /// First call in `operators` (split on whitespace and commas, "@" stripped,
      /// upper-cased); the callsign when operators names none.
      static func operatorCall(_ station: StationProfile) -> String
      /// The call a person logs in and spots as.
      static func loginCall(log: ContestLog, contest: ContestDefinition?) -> String
      /// Picking an event contest: operators empty → operators = callsign, callsign = "".
      static func entering(_ station: StationProfile) -> StationProfile
      /// Leaving one: callsign empty or ≠ operator → callsign = operatorCall, operators = "".
      static func leaving(_ station: StationProfile) -> StationProfile
      /// What Setup may remember after an event log: `station`'s facts with
      /// `previous`'s callsign and operators; with no previous, callsign =
      /// operatorCall and operators = "".
      static func profileToRemember(_ station: StationProfile, previous: StationProfile?) -> StationProfile
      /// False only for an event log whose switch is off.
      static func broadcasts(log: ContestLog, contest: ContestDefinition?) -> Bool
      /// Cluster remark tag: event name (nil when blank) for an event log,
      /// `cabrillo.contest` for any other contest.
      static func clusterTag(log: ContestLog, contest: ContestDefinition) -> String?
      /// "/" → "-", for anything headed into a file name.
      static func fileNameSafe(_ text: String) -> String
  }
  ```
  `loginCall` returns `station.callsign` upper-cased unless `contest?.eventStation == true`.

- [ ] **Step 1: Write the failing tests** in `Tests/Core/EventStationTests.swift`. Build contests with the memberwise `ContestDefinition` init (see `ContestDefinitionTests` for a minimal one), one with `eventStation: true`, one without.

```swift
func testOperatorIsTheFirstCallWithoutTheHostMark() {
    var s = StationProfile(); s.callsign = "W1AW/5"
    s.operators = "@ke5cw N5ABC";  XCTAssertEqual(EventStation.operatorCall(s), "KE5CW")
    s.operators = "KE5CW,N5ABC";   XCTAssertEqual(EventStation.operatorCall(s), "KE5CW")
    s.operators = "  ";            XCTAssertEqual(EventStation.operatorCall(s), "W1AW/5")
}
func testLoginCallIsTheOperatorOnlyInAnEventLog()      // event: "KE5CW"; party/nil contest: "W1AW/5"
func testEnteringMovesTheCallsignToOperator()          // KE5CW,"" → "", "KE5CW"; already-set operators untouched
func testLeavingBringsTheOperatorBackAsCallsign()      // "W1AW/5","KE5CW" → "KE5CW",""; and "" ,"KE5CW" → "KE5CW",""
func testEnteringThenLeavingIsTheIdentity()            // for callsign KE5CW, operators ""
func testRememberedProfileKeepsThePreviousIdentityAndTakesTheFacts() {
    var previous = StationProfile(); previous.callsign = "KE5CW"; previous.gridLocator = "DM95"
    var event = previous; event.callsign = "W1AW/5"; event.operators = "KE5CW"
    event.county = "POTTER"; event.cqZone = "4"; event.ituZone = "7"; event.gridLocator = "DM95AA"
    let kept = EventStation.profileToRemember(event, previous: previous)
    XCTAssertEqual(kept.callsign, "KE5CW"); XCTAssertEqual(kept.operators, "")
    XCTAssertEqual([kept.county, kept.cqZone, kept.ituZone, kept.gridLocator], ["POTTER", "4", "7", "DM95AA"])
}
func testRememberedProfileWithNoPreviousUsesTheOperator()  // callsign "KE5CW", operators ""
func testBroadcastsUnlessAnEventLogWithTheSwitchOff()      // party → true; event+false → false; event+true → true
func testClusterTag()                                      // event "WAS-250" → "WAS-250"; event "" → nil; POTA-like → "POTA"
func testFileNameSafe()                                    // "W1AW/5" → "W1AW-5"; "WAS 250/TX" → "WAS 250-TX"
func testEventLogRoundTripsItsNameAndSwitch()              // encode → decode keeps eventName "WAS-250", sendsToLogbook true
func testAPlainLogWritesNoNewKeys() {                      // JSON of a default log + default station
    // contains none of: "eventName", "sendsToLogbook", "county", "cqZone", "ituZone"
}
```

Add to `ContestDefinitionTests`: a v2 JSON without the new keys decodes with `eventStation == false`, `entryRow == .none`; one with `"eventStation": true, "entryRow": {"state": true}` decodes to those and `notes == false`; `"family": "specialEvent"` decodes. Add to `StationProfileNormalizationTests`: `county`, `cqZone`, `ituZone` are trimmed and upper-cased.

- [ ] **Step 2: Run** `EventStationTests` (after `xcodegen generate`). Expected: build fails — `EventStation` undefined.
- [ ] **Step 3: Implement** the interfaces above. `ContestDefinition`: new init parameters after `enrichFromCallbook`, both defaulted; add the two `CodingKeys`. `ContestFamily` is not switched over exhaustively anywhere in `Sources` today (verify with `grep -rn "switch.*family" Sources`); if a switch has appeared, give the new case the `program` behaviour only where that is "no schedule", never where it is "POTA".
- [ ] **Step 4: Write `docs/research/specialevent/SOURCES.md`**: the guidelines' title, PDF author and creation date (Bart Jahnke W9JJ, 2025-11-11), URL, fetch date 2026-12-03, and the six quoted sentences from the spec's Sources section, verbatim. Then fetch `https://adif.org/314/ADIF_314.htm` and bank the definitions of `STATION_CALLSIGN`, `OPERATOR`, `OWNER_CALLSIGN`, `MY_STATE`, `MY_CNTY`, `MY_GRIDSQUARE`, `MY_CQ_ZONE`, `MY_ITU_ZONE`, `CONTEST_ID` verbatim with the fetch date. If the fetch fails, say so in the file under "Not fetched" — do not write the definitions from memory.
- [ ] **Step 5: Run** `EventStationTests`, `ContestDefinitionTests`, `StationProfileNormalizationTests`, `EngineEquivalenceTests`, `ExportByteIdentityTests`, `EntryLayoutTests`. Expected: all pass, fixtures untouched (`git status --short Tests/Fixtures` empty).
- [ ] **Step 6: Commit** — `Schema: event-station flag, entry-row traits, event name and station facts (additive)`.

---

### Task 3: The `{EVENT}` macro (party-free)

**Files:**
- Modify: `Sources/Core/Models/MacroToken.swift`, `Sources/App/AppSettings.swift` (`expandMacros`), `Sources/App/EntryFlow.swift` (`expandMacros(_:context:)` ~436), `README.md` (the macro list in the messages section)
- Test: `Tests/Core/MacroTokenTests.swift`

**Interfaces:**
- Consumes: `ContestLog.eventName` (Task 2).
- Produces: `MacroToken.event = "{EVENT}"`, declared **last** in the enum; `AppSettings.expandMacros(…, event: String = "", …)`.

- [ ] **Step 1: Failing tests** in `MacroTokenTests`:

```swift
func testEventExpands() {
    XCTAssertEqual(AppSettings.expandMacros("CQ {EVENT} {MYCALL}", myCall: "W1AW/5", call: "", rst: "",
                                            exchange: "", event: "WAS-250"), "CQ WAS-250 W1AW/5")
}
func testAnEmptyEventLeavesNoGap() {
    XCTAssertEqual(AppSettings.expandMacros("CQ {EVENT} {MYCALL}", myCall: "W1AW/5", call: "", rst: "",
                                            exchange: ""), "CQ W1AW/5")
    XCTAssertEqual(AppSettings.expandMacros("{MYCALL} {EVENT}", myCall: "W1AW/5", call: "", rst: "",
                                            exchange: ""), "W1AW/5")
}
func testDeliberateDoubleSpacesElsewhereSurvive() {
    XCTAssertEqual(AppSettings.expandMacros("TU  {MYCALL}", myCall: "W1AW/5", call: "", rst: "",
                                            exchange: ""), "TU  W1AW/5")
}
```

- [ ] **Step 2: Run** `MacroTokenTests`. Expected: build fails — no `event` parameter.
- [ ] **Step 3: Implement.** An empty event removes the token together with one adjoining space (`"{EVENT} "`, then `" {EVENT}"`, then the bare token) *before* the general reduce; a non-empty one expands in the reduce like every other case. Do not collapse spaces anywhere else — operators space CW on purpose. `EntryFlow` passes `document.log.eventName`. Fix any test that asserts `MacroToken.helpList` or `allCases` order by appending `{EVENT}`.
- [ ] **Step 4: Run** `MacroTokenTests`, `MessageDefaultsTests`, `MessageSetsContestDefaultsTests`. Expected: pass.
- [ ] **Step 5: README** — add `{EVENT}` to the macro list with one line: the log's event name, nothing when unset.
- [ ] **Step 6: Commit** — `Messages: {EVENT} macro`.

---

### Task 4: The contest file and its entry row

After this task, picking "Special Event Station" in Setup gives a working, score-free log with the State and Notes row.

**Files:**
- Create: `Resources/Contests/specialevent.json`, `Tests/Core/SpecialEventContestTests.swift`
- Modify: `Sources/UI/EntryLayout.swift:55-59`, `Sources/App/EntryFlow.swift:114` (`offerState` guard), `Sources/UI/MainView.swift:656` (`showsPotaColumns:`), `Sources/UI/SetupSheet.swift` (caption under the picker, beside the POTA one at ~122), `Tests/UI/EntryLayoutTests.swift`, `Tests/Core/ContestCatalogStandaloneTests.swift`, `README.md` (new section "A Special Event Station log" after "A dedicated POTA mode"), `docs/PROVENANCE.md`
- Test: as listed

**Interfaces:**
- Consumes: `eventStation`, `entryRow`, `rowShowsState`/`rowShowsNotes`/`rowReportsInSpaceCycle`, `ContestFamily.specialEvent` (Task 2); `{EVENT}` (Task 3).
- Produces: contest id `specialevent`.

- [ ] **Step 1: Write `specialevent.json`** — copy `pota.json`'s shape with these values:

```json
{
  "schemaVersion": 2,
  "id": "specialevent",
  "name": "Special Event Station",
  "family": "specialEvent",
  "eventStation": true,
  "entryRow": { "state": true, "notes": true, "reportsInSpaceCycle": true },
  "cqLabel": "{EVENT}",
  "enrichFromCallbook": true,
  "cabrillo": { "contest": "SPECIAL-EVENT", "location": "state", "submittable": false },
  "bands": ["160m", "80m", "60m", "40m", "30m", "20m", "17m", "15m", "12m", "10m", "6m", "2m", "1.25m", "70cm", "33cm", "23cm"],
  "modeClasses": ["phone", "cw", "digital"],
  "sides": [{ "id": "all", "label": "Everyone", "predicate": { "kind": "always" }, "workedPredicate": { "kind": "always" } }],
  "exchange": [{ "id": "rst", "kind": "rst", "sentBy": { "all": {} } }],
  "multipliers": [],
  "points": [{ "points": 0 }],
  "dupe": { "scope": "bandMode" },
  "notes": "<see below>",
  "caveats": []
}
```

  `bands` must equal `pota.json`'s list character for character (copy it). `notes`, one string: this is a general log for operating a special event callsign and has no sponsor and no rules of its own — every band and mode is allowed and the operator follows the event's rules (ARRL's WAS-250 portable activations, for one, exclude 60 m); scoring: none, every QSO is zero points; dupes are flagged per call, band and mode and never block; the ADIF export follows ADIF 3.1.4 for STATION_CALLSIGN (the call on the air) and OPERATOR (the person), sources in docs/research/specialevent/SOURCES.md (fetched 2026-12-03).

- [ ] **Step 2: Failing tests** in `SpecialEventContestTests` (mirror `PotaModeContestTests`):

```swift
func testBundledAndValid()            // loads id "specialevent"; validate() does not throw; name; family == .specialEvent
func testShape() {                    // eventStation true; potaProgram false; entryRow all three true;
                                      // cqLabel "{EVENT}"; enrichFromCallbook; !cabrillo.submittable;
                                      // schedule nil; multipliers empty; points == [0]; dupe.scope == .bandMode,
                                      // !dupe.utcDay, !dupe.perMyPark
}
func testEveryBandAndModeTheAppKnows()   // bands == Band.allCases; modeClasses == ModeClass.allCases
func testScoresZero()                    // three rows on three bands → ScoreEngine.score(log:contest:) total 0, 3 valid QSOs
func testDefaultCQNamesTheEvent() {      // MessageSets.defaults(for: contest).run[0] == "CQ {EVENT} {MYCALL}"
}
func testStandaloneCatalogListsItBesidePota()   // ContestCatalog.standalone ids contain both "pota" and "specialevent"
```

  In `EntryLayoutTests` add: the event contest's layout has `showsRST`, `showsTheirState`, `showsNotes`, `rstInSpaceCycle` true and `showsTheirPark`, `theirParkInSpaceCycle`, `showsLocation`, `showsSerial`, `showsName` false (not an activation); and Space from `.call` walks call → sent report → received report → their state → call (assert with `EntryBar.Field.next(layout:)`, following the existing POTA routing test's style). The existing per-party and POTA equality tests stay unedited.

- [ ] **Step 3: Run** `SpecialEventContestTests`, `EntryLayoutTests` (after `xcodegen generate`). Expected: fail — contest not found / layout flags false.
- [ ] **Step 4: Implement.** `EntryLayout`: `showsTheirState = contest.rowShowsState`, `showsNotes = contest.rowShowsNotes`, `rstInSpaceCycle = contest.rowReportsInSpaceCycle`; the two park lines keep reading `potaProgram`. `EntryFlow.offerState` guards on `standaloneContest?.rowShowsState == true`. `MainView:656` passes `flow.standaloneContest.map { $0.rowShowsState || $0.rowShowsNotes } ?? false`. If `ContestCatalogStandaloneTests` asserts the standalone list is exactly `["pota"]`, extend the expectation.
- [ ] **Step 5: Setup caption**, shown when `standaloneContest?.eventStation == true`, in the POTA caption's style: `No schedule and no score. The callsign is the event's; the operator is you. ⌘E writes the ADIF the event's coordinator needs.`
- [ ] **Step 6: Run** the four test classes above plus `PotaModeContestTests`, `EngineEquivalenceTests`. Expected: pass.
- [ ] **Step 7: Docs.** README section "A Special Event Station log": what it is for, the row (call · reports · State · Notes; Space walks call, reports, State; Notes by Tab), no score, dupes flagged never blocking, every band (the event's own band rules are the operator's to follow), `CQ {EVENT} {MYCALL}`. `docs/PROVENANCE.md`: an entry pointing at `research/specialevent/SOURCES.md`, stating plainly that the log type has no sponsor rules.
- [ ] **Step 8: Commit** — `Special Event Station: the contest file and its entry row`.

---

### Task 5: ADIF — operator and station data

**Files:**
- Modify: `Sources/Core/Export/AdifExporter.swift` (`export(log:contest:rows:)`, `record(…)`, and the POTA per-park export's call into `record` if it shares it), `README.md` (Special Event section; "Files and export")
- Create: `Tests/Core/SpecialEventExportTests.swift`, `Tests/Fixtures/Exports/specialevent-w1aw5.adi`

**Interfaces:**
- Consumes: `EventStation.operatorCall`, `StationProfile.county/cqZone/ituZone`, `ContestDefinition.eventStation`.
- Produces: no new API; `record` gains whatever private parameters it needs.

- [ ] **Step 1: Failing test** `SpecialEventExportTests`:

```swift
/// W1AW/5 operated by KE5CW from Potter County TX, DM95, CQ 4, ITU 7.
private func log() throws -> (ContestLog, ContestDefinition)   // station via ExportFixtures.station { callsign "W1AW/5";
    // operators "KE5CW"; county "POTTER"; gridLocator "DM95"; cqZone "4"; ituZone "7" } (stateProvince "TX" is the default);
    // eventName "WAS-250"; rows via ExportFixtures.row: #1 K1ABC 20m CW my:"" their:"" with theirState "ME" and
    // notes "first one"; #2 VE3XYZ 40m SSB phone, no state, no notes.

func testEveryRecordNamesBothCallsAndTheStation() {
    // each record contains exactly once: <station_callsign:6>W1AW/5  <operator:5>KE5CW
    // <my_state:2>TX  <my_cnty:9>TX,POTTER  <my_gridsquare:4>DM95  <my_cq_zone:1>4  <my_itu_zone:1>7
}
func testNoContestID()            // the text contains no "<contest_id"
func testOperatorIsNeverTheEventCall()   // no "<operator:6>W1AW/5"
func testEmptyStationFactsAreOmitted()   // county/zones/grid blank → none of the four fields; my_state still TX
func testWithoutAnOperatorTheCallsignStands()   // operators "" → <operator:6>W1AW/5 (old logs, never worse than today)
func testByteIdenticalToTheFixture()     // AdifExporter.export(log:contest:) == Tests/Fixtures/Exports/specialevent-w1aw5.adi,
                                         // loaded like ExportByteIdentityTests.fixtureText
```

  `QSO` carries `theirState` and `notes` — set them on the row after `ExportFixtures.row` builds it.

- [ ] **Step 2: Run.** Expected: fail (no fixture; operator is the event call; contest_id present).
- [ ] **Step 3: Implement**, all conditions on `contest.eventStation`:
  - `OPERATOR` = `EventStation.operatorCall(log.station)`; every other contest keeps `myCall`.
  - `CONTEST_ID` is not written.
  - `my_state`: `log.station.stateProvince` upper-cased when it is a US state abbreviation (`TokenSet.usStates`), written where the existing `myState` branch would write it. `my_cnty` = `"<state>,<county>"` only when both are non-empty. `my_gridsquare`, `my_cq_zone`, `my_itu_zone` from the station, each omitted when empty (`field` already drops empties).
  - Field order: the new `my_` fields directly after the existing `my_state` position; `station_callsign` and `operator` stay where they are.
- [ ] **Step 4: Record the fixture.** Run the test once writing the actual text to the test host's temporary directory (print the path), read the file, check every field against Step 1 by eye **and** by the field-level tests passing, then copy it to `Tests/Fixtures/Exports/specialevent-w1aw5.adi` and `xcodegen generate` so the bundle carries it. Remove the temporary write.
- [ ] **Step 5: Run** `SpecialEventExportTests`, `ExportByteIdentityTests`, `AdifExporterTests`, `PotaFieldsTests`. Expected: pass; `git status --short Tests/Fixtures/Exports` shows only the new file.
- [ ] **Step 6: README** — in the Special Event section, the ADIF table from the spec (field → where it comes from) and the sentence that the coordinator, not the app, uploads; note the open question that some coordinators may want one file per band/mode.
- [ ] **Step 7: Commit** — `Special Event Station: ADIF names the operator and the station`.

---

### Task 6: Contest Setup — two calls, the saved profile, names

**Files:**
- Modify: `Sources/UI/SetupSheet.swift` (state, Station section ~141, Category section ~201, `canSave` ~713, `save` ~778, picker `onChange`), `Sources/App/LogDocument.swift` (`updateStation` ~326 and its undo, `defaultDisplayName` ~286, `contestShortLabel` ~277, `mirrorFileName` ~167), `Sources/UI/MainView.swift` (the three `defaultDisplayName`/`contestShortLabel` call sites ~1434, ~2234, ~2261; an `.onChange(of: document.log.eventName)` beside the callsign one at ~484), `Sources/Core/Export/AdifExporter.swift` (`potaFileName`), `README.md`
- Test: `Tests/App/LogDocumentTests.swift`, `Tests/Core/PotaFieldsTests.swift` or wherever `potaFileName` is tested (`grep -rn potaFileName Tests`)

**Interfaces:**
- Consumes: `EventStation.entering/leaving/profileToRemember/fileNameSafe`, `ContestLog.eventName/sendsToLogbook`, `StationProfile.county/cqZone/ituZone`.
- Produces:
  ```swift
  // LogDocument
  func updateStation(_ station: StationProfile, location: MyLocation, partyID: String,
                     exchangeName: String? = nil, exchangeMember: String? = nil,
                     entryClassID: String? = nil, myPotaRefs: [String]? = nil,
                     eventName: String? = nil, sendsToLogbook: Bool? = nil,
                     undoManager: UndoManager?)
  nonisolated static func defaultDisplayName(partyID: String, callsign: String, date: Date = Date(),
                                             activatedParks: [String] = [], potaProgram: Bool = false,
                                             eventName: String = "") -> String
  nonisolated static func contestShortLabel(partyID: String, activatedParks: [String] = [],
                                            potaProgram: Bool = false, eventName: String = "") -> String
  ```

- [ ] **Step 1: Failing tests** in `LogDocumentTests` (follow that file's existing fixture for a document and for redirected preferences; setup steps that are not under test pass `undoManager: nil`):

```swift
func testEventLogNameUsesTheEventAndNoSlash() {
    XCTAssertEqual(LogDocument.defaultDisplayName(partyID: "specialevent", callsign: "w1aw/5", date: dec16,
                                                  eventName: "WAS-250"), "2026-12-16 WAS-250 W1AW-5")
    XCTAssertEqual(LogDocument.defaultDisplayName(partyID: "specialevent", callsign: "W1AW/5", date: dec16),
                   "2026-12-16 SPECIALEVENT W1AW-5")
    XCTAssertEqual(LogDocument.defaultDisplayName(partyID: "specialevent", callsign: "W1AW/5", date: dec16,
                                                  eventName: "WAS 250/TX"), "2026-12-16 WAS 250-TX W1AW-5")
}
func testPartyNamesAreUnchangedExceptTheSlash()   // ("ksqp","KE5CW") → "2026-12-16 KSQP KE5CW"; ("ksqp","KE5CW/M") → "… KE5CW-M"
func testPotaOutingNameHasNoSlash()               // potaProgram, park US-1234, "KE5CW/P" → "2026-12-16-KE5CW-P@US-1234"
func testShortLabelIsTheEventName()               // eventName "WAS-250" → "WAS-250"; "" → "SPECIALEVENT"
func testUpdateStationStoresTheEventFieldsAndUndoRestoresThem()   // eventName "WAS-250", sendsToLogbook true; undo → "", false
func testAnEventLogNeverBecomesTheRememberedCallsign() {
    // saved profile callsign KE5CW; updateStation(station{callsign W1AW/5, operators KE5CW, county POTTER},
    // partyID "specialevent") → remembered profile: callsign KE5CW, operators "", county POTTER
}
func testAPartyLogStillRemembersItsStationWhole()  // partyID "ksqp" → remembered profile == station
```

  And where `potaFileName` is tested: callsign `KE5CW/P` yields a name with `KE5CW-P` and no `/`.

- [ ] **Step 2: Run** `LogDocumentTests`. Expected: build fails — new parameters missing.
- [ ] **Step 3: Implement `LogDocument`.** `updateStation`: store trimmed `eventName` (case kept) and `sendsToLogbook` when passed, capture the old values, and pass them back in the undo registration. The remembered profile becomes `EventStation.profileToRemember(station, previous: AppSettings.shared.lastStationProfile)` when `ContestCatalog.contest(id: partyID)?.eventStation == true`, else `station` as today. Names: every callsign and event name goes through `EventStation.fileNameSafe`; a non-empty `eventName` replaces the `partyID.uppercased()` token. `mirrorFileName` and the three `MainView` call sites pass `document.log.eventName`; the new `.onChange` calls `applyDefaultDocumentName()` and `refreshBandMapTitle()`.
- [ ] **Step 4: Implement `SetupSheet`** (no contest-id checks — read `standaloneContest?.eventStation`, called `isEventLog` below):
  - `@State private var eventName = ""`, `@State private var sendsToLogbook = false`, seeded from `document.log` where the other `@State` fields are seeded.
  - Picker `onChange(of: partyID)`: crossing into an event contest → `station = EventStation.entering(station)` and focus the callsign field; crossing out → `station = EventStation.leaving(station)`. Compare the old and new contest's `eventStation`, not ids.
  - Station section when `isEventLog`: the callsign row is labelled `Event callsign`; directly under it `Operator (your call)` bound to `station.operators` (monospaced, upper-casing) and `Event name (optional)` bound to `eventName` (plain `TextField`, case kept, prompt `WAS-250`); after the grid row, `County`, `CQ zone`, `ITU zone` (upper-casing). One labelled field per row, as the comment above the City row demands.
  - The whole `Section("Category")` is not built when `isEventLog` (the Operators row inside it therefore appears only for other logs, unchanged).
  - A `Toggle("Send this log's contacts to RUMlogNG", isOn: $sendsToLogbook)` in the Contest section under the caption, when `isEventLog`, with a caption: `Off keeps event contacts out of your own logbook.`
  - `canSave`: an event log also needs a non-blank `station.operators`.
  - `save()` passes `eventName:` and `sendsToLogbook:` (only meaningful for an event log; pass the state values always).
- [ ] **Step 5: Run** `LogDocumentTests`, the `potaFileName` test class, `StationProfileNormalizationTests`. Expected: pass.
- [ ] **Step 6: Build the app** (`xcodebuild … build`, not test) and confirm zero new warnings in `SetupSheet.swift`/`LogDocument.swift` with a clean build of those files (touch them first — incremental logs omit warnings for files not recompiled).
- [ ] **Step 7: README** — Special Event section: the Setup fields, that the saved profile keeps your own callsign, the default file name; keyboard table unchanged (state that in the commit body).
- [ ] **Step 8: Commit** — `Special Event Station: event callsign and operator in Contest Setup`.

---

### Task 7: RUMlogNG — held unless this log opts in

**Files:**
- Modify: `Sources/App/QSOBroadcaster.swift`, `Sources/Core/Export/N1MMContactBroadcast.swift` (`contact(…)` ~135-160), `Sources/UI/MainView.swift` (~1227 and an `.onChange` for the hold), `Sources/UI/QSOBroadcastPane.swift` (the Send Whole Log button's `disabled`), `README.md` ("Sending QSOs to RUMlogNG")
- Test: `Tests/App/QSOBroadcasterTests.swift`, `Tests/Core/N1MMContactBroadcastTests.swift`

**Interfaces:**
- Consumes: `EventStation.broadcasts(log:contest:)`, `EventStation.operatorCall`, `ContestLog.eventName`.
- Produces:
  ```swift
  // QSOBroadcaster
  private(set) var isHeld: Bool            // default false
  func setHeld(_ held: Bool)               // true also stops a whole-log send in flight and empties the queue
  enum Status { …; case held }             // text: "Special event log — not sent. Turn it on in Contest Setup."
  ```
  `status` returns `.held` when `config.enabled && isHeld`. `handle` and `sendWholeLog` return early when held.

- [ ] **Step 1: Failing tests.** `QSOBroadcasterTests` (use that file's existing fake sender and enabled config):

```swift
func testAHeldBroadcasterSendsNothing()        // setHeld(true); handle(.added…) and sendWholeLog → fake sender saw 0 datagrams
func testHeldStatusSaysWhyInline()             // status == .held; status.text == the exact copy; !status.isFailure
func testReleasingTheHoldSendsAgain()          // setHeld(false); handle → 1 datagram; status is .sent
func testHeldWhileOffStaysOff()                // config disabled + held → status == .off
```

  `N1MMContactBroadcastTests`:

```swift
func testAnEventPacketNamesBothCalls()   // event contest, station W1AW/5, operators KE5CW:
                                         // <mycall>W1AW/5</mycall>, <operator>KE5CW</operator>, <stationprefix>W1AW/5</stationprefix>
func testAnEventPacketsContestNameIsTheEvent()   // eventName "WAS-250" → <contestname>WAS-250</contestname>; "" → SPECIAL-EVENT
func testEveryOtherContestKeepsOperatorEqualToMycall()   // ksqp lowered: <operator> == <mycall>
```

- [ ] **Step 2: Run** both classes. Expected: build fails — `setHeld` undefined.
- [ ] **Step 3: Implement.** In `N1MMContactBroadcast.contact`, `operator` is `EventStation.operatorCall(log.station)` and `contestname` the non-blank `log.eventName` only when `contest.eventStation`. In `MainView`, a private helper `syncBroadcastHold()` calls `broadcaster.setHeld(!EventStation.broadcasts(log: document.log, contest: ContestCatalog.contest(id: document.log.partyID)))`; call it right after `broadcaster.configure(…)` at ~1227 and from `.onChange` of `document.log.partyID` and of `document.log.sendsToLogbook` (attach beside the existing `.onChange(of: settings.qsoBroadcast)`, not inside `leftPane`). `QSOBroadcastPane`'s button is also disabled when `broadcaster.isHeld`. `broadcastTint` stays plain while held.
- [ ] **Step 4: Run** both classes plus `QSOBroadcastPreferenceTests`. Expected: pass.
- [ ] **Step 5: README** — "Sending QSOs to RUMlogNG": a special event log sends nothing unless its Setup switch is on, why (the contacts belong to the event call), what the popover says, and what the packet carries when it is on.
- [ ] **Step 6: Commit** — `RUMlogNG: a special event log is held unless it opts in`.

---

### Task 8: Cluster — log in as the operator, always take spots, spot the event

**Files:**
- Modify: `Sources/UI/SpottingPolicy.swift`, `Sources/UI/MainView.swift` (`connectCluster` ~1130, the auto-connect check ~1265, `spottingAllowed` ~1094, the `potaShouldPoll` call ~1944, `spotScope` from Task 1, `beginSpot`'s poster ~1833), `README.md`
- Test: `Tests/UI/SpottingPolicyTests.swift`, `Tests/Core/EventStationTests.swift`

**Interfaces:**
- Consumes: `EventStation.loginCall`, `EventStation.clusterTag`, `SpotScope` (Task 1).
- Produces:
  ```swift
  static func allowsIncomingSpots(_ claim: StationProfile.CategoryAssisted, eventStation: Bool = false) -> Bool
  static func potaShouldPoll(isPotaProgramLog: Bool, partyOptIn: Bool,
                             claim: StationProfile.CategoryAssisted, eventStation: Bool = false) -> Bool
  ```

- [ ] **Step 1: Failing tests.** `SpottingPolicyTests`:

```swift
func testAnEventLogAlwaysTakesSpots() {
    XCTAssertTrue(SpottingPolicy.allowsIncomingSpots(.nonAssisted, eventStation: true))
    XCTAssertFalse(SpottingPolicy.allowsIncomingSpots(.nonAssisted))            // unchanged default
    XCTAssertTrue(SpottingPolicy.potaShouldPoll(isPotaProgramLog: false, partyOptIn: true,
                                                claim: .nonAssisted, eventStation: true))
    XCTAssertFalse(SpottingPolicy.potaShouldPoll(isPotaProgramLog: false, partyOptIn: false,
                                                 claim: .nonAssisted, eventStation: true))
}
```

  `EventStationTests` — the spot an event log composes, end to end through the pure pieces:

```swift
func testAnEventSelfSpotIsTheEventCallFromTheOperator() {
    // log: callsign W1AW/5, operators KE5CW, eventName "WAS 250/TX"; contest eventStation
    let scope = SpotScope(clusterTag: EventStation.clusterTag(log: log, contest: contest))
    let draft = SpotDraft(station: log.station.callsign, frequencyKHz: 14250, county: nil, comment: "",
                          poster: EventStation.loginCall(log: log, contest: contest), park: "US-1234",
                          mode: "SSB", networks: [.cluster, .pota])
    XCTAssertEqual(draft.preview(for: .cluster, scope: scope), "DX 14250.0 W1AW/5 WAS 250/TX")   // one line, sanitised
    XCTAssertEqual(draft.potaFields.activator, "W1AW/5")
    XCTAssertEqual(draft.potaFields.spotter, "KE5CW")
}
```

- [ ] **Step 2: Run** both classes. Expected: build fails — no `eventStation:` parameter.
- [ ] **Step 3: Implement.** `MainView`: a private `var isEventLog: Bool { flow.standaloneContest?.eventStation == true }` and `var loginCall: String { EventStation.loginCall(log: document.log, contest: flow.standaloneContest) }`. `connectCluster` and the auto-connect emptiness check use `loginCall`; `spottingAllowed` and the `potaShouldPoll` call pass `eventStation: isEventLog`; `beginSpot`'s poster (both the party and the party-less branch) is `loginCall`; `spotScope` for a standalone contest uses `EventStation.clusterTag(log:contest:)`. `beginSelfSpot` keeps `station: document.log.station.callsign`.
- [ ] **Step 4: Run** `SpottingPolicyTests`, `EventStationTests`, `SpotScopeTests`, `SpottingTests`. Expected: pass.
- [ ] **Step 5: README** — Special Event section and "Spotting and the band map": the cluster login is your own call; a self-spot reads `DX de KE5CW: … W1AW/5 WAS-250`; spots always flow in an event log; nothing posts without the sheet.
- [ ] **Step 6: Commit** — `Special Event Station: cluster login and spots as the operator`.

---

### Task 9: Dashboard and sidebar

**Files:**
- Modify: `Sources/Core/History/ContestRecord.swift` (`make`), `Sources/Core/History/LogFolder.swift:~118`, `Sources/UI/Dashboard/DashboardModel.swift` (`programPartyIDs` neighbourhood, `stats`, `partyName(for:)`, `partyInstalled`), `Sources/UI/Dashboard/DashboardContestsSection.swift:~130`, `Sources/UI/ScoreSidebar.swift`, `Sources/UI/MainView.swift:351`, `README.md` ("Your season")
- Create: `Sources/UI/EventSpreadSection.swift`
- Test: `Tests/App/DashboardModelTests.swift`, the `ContestRecord` test class (`grep -rln "ContestRecord.make" Tests`)

**Interfaces:**
- Consumes: `ContestFamily.specialEvent`, `ContestLog.eventName`, `PotaStats.compute(qsos:ownParks:now:myCall:)` (`distinctStates`, `dxEntities`).
- Produces:
  ```swift
  // ContestRecord
  static func make(from log: ContestLog, snapshot: ScoreSnapshot, scoreOrigin: ScoreOrigin = .computedNow,
                   updatedAt: Date, sourceFileName: String?, program: Bool = false,
                   event: Bool = false) -> ContestRecord?
  // event == true: outing = log.eventName trimmed and upper-cased, nil when blank
  // DashboardModel
  private(set) var eventPartyIDs: Set<String>
  var seasonRecords: [ContestRecord]     // contestRecords minus event records; `stats` reads this
  // ScoreSidebar
  var showsEventSpread: Bool = false
  ```

- [ ] **Step 1: Failing tests.**

```swift
// ContestRecord
func testAnEventRecordsOutingIsItsEventName()      // eventName " was-250 " → outing "WAS-250"; id ends "|WAS-250"
func testTwoEventsUnderOneCallAreTwoRecords()      // same callsign+year, names A and B → different identity
func testAPartyRecordHasNoOuting()                 // event: false → outing nil (unchanged)

// DashboardModel (use the file's existing temp-folder fixture: write one ksqp log and one specialevent log)
func testAnEventLogIsListedButNotCounted() {
    // contestRecords contains both; seasonRecords contains only ksqp;
    // stats.contests == 1 and stats.validQSOs == the ksqp log's count
}
func testAnEventRowIsNamedByItsEvent()             // partyName(for: record) → "WAS-250 · Special Event Station";
                                                   // no event name → "Special Event Station"
```

  `partyName(for:)` currently takes a party id; add an overload taking the record and have `DashboardContestsSection:~130` call it. `partyInstalled` must be true for an event record (the contest is in `ContestCatalog`), so its export affordances work.

- [ ] **Step 2: Run** both classes. Expected: build fails — `event:` parameter / `seasonRecords` undefined.
- [ ] **Step 3: Implement** as specified. `LogFolder.record` passes `event: contest?.family == .specialEvent`. `eventPartyIDs` is computed where `programPartyIDs` is, from `family == .specialEvent`. The SQP Challenge and upcoming widgets need no change (an event id is on no list) — confirm by reading `ChallengeStanding.compute`'s filter, and say so in the commit body.
- [ ] **Step 4: Sidebar.** `EventSpreadSection(log:)` — a small view titled `SPECIAL EVENT` showing `"<n> state(s) · <m> DX"` from `PotaStats.compute(qsos: log.qsos, ownParks: [], now: Date(), myCall: log.station.callsign)`, same fonts as the line in `PotaActivationSection`, hidden when both are zero. `ScoreSidebar` renders it after `totalsCard` when `showsEventSpread`; `MainView:351` passes `showsEventSpread: flow.standaloneContest?.eventStation == true` (one added argument; nothing inline in `leftPane` beyond it — if the type-checker balks, lift the `ScoreSidebar(…)` construction into a private computed property).
- [ ] **Step 5: Run** the two classes plus `DashboardWidgetsTests`, `PotaSeasonTests`, `DashboardPotaRowTests`. Expected: pass.
- [ ] **Step 6: README** — "Your season": an event log is listed with its QSO count and no score and is left out of the season totals and the Challenge.
- [ ] **Step 7: Commit** — `Special Event Station: listed in the dashboard, not counted in the season`.

---

### Task 10: Whole-suite verification and docs sweep

**Files:**
- Modify: `README.md` (test count, wherever the README states one — `grep -n "tests" README.md`), `docs/PARTIES.md` only if it lists standalone contests (`grep -n -i "standalone\|Resources/Contests" docs/PARTIES.md`)

- [ ] **Step 1:** `pgrep -fl QSOPartyLogger` — must print nothing. `df -h /` — at least 3 GiB free.
- [ ] **Step 2:** `xcodegen generate`, then a clean build: `xcodebuild -project QSOPartyLogger.xcodeproj -scheme QSOPartyLogger -derivedDataPath build/DerivedData clean build 2>&1 | grep -E "warning:|error:|BUILD"`. Expected: `** BUILD SUCCEEDED **`, and no warning in a file this branch touched (`git diff --name-only master...HEAD`).
- [ ] **Step 3:** Full suite, alone (no other xcodebuild running): the test command without `-only-testing`. Expected: `** TEST SUCCEEDED **`, 0 failures. If `CWKeyerTests.testOnFinishedFiresAfterAbort` alone fails, rerun the suite once by itself and report both runs.
- [ ] **Step 4:** `git status --short Tests/Fixtures` shows nothing modified — only `Exports/specialevent-w1aw5.adi` was added, in Task 5. `git diff master...HEAD --stat -- Resources/Parties Resources/Contests/pota.json` is empty.
- [ ] **Step 5:** Update the README's test count to the suite's `Executed N tests` figure. Commit — `README: test count`.
- [ ] **Step 6:** Delete `build/DerivedData`. Report: the commands run, the test totals, and the "Not verified by this work" list from the spec, verbatim.
