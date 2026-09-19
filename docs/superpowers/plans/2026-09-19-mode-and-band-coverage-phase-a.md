# Mode and Band Coverage — Phase A (the app's vocabulary) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make FM, AM and the common digital modes loggable everywhere (with or without CAT), make 2 m / 70 cm FM contacts work end to end, add 33 cm and 23 cm, and give a party file a way to bar a raw mode its sponsor forbids — all party-free, so no bundled party's score moves.

**Architecture:** Raw modes stay strings inside the three scoring classes (`ModeClass` is untouched). One new Core table, `ModeCatalog`, replaces two pieces of mode logic that live in the UI today and decides what a contact is logged as. `BandPlan` gains a second table of FM edges beside its CW/phone edges. `Band` gains two cases, and the golden corpus is pinned first so that does not disturb it. One additive schema field (`excludedModes`) joins the engine's existing invalid-mode test.

**Tech Stack:** Swift 6, SwiftUI, macOS 15+, XCTest, XcodeGen (`project.yml` is the source of truth; the generated `.xcodeproj` is tracked).

**Spec:** [`docs/superpowers/specs/2026-09-19-mode-and-band-coverage-design.md`](../specs/2026-09-19-mode-and-band-coverage-design.md). This plan is the spec's commit sequence 1–8.

**Not in this plan — Phase B, planned after this merges:** the per-party sweep (spec §9: TQP's bands, 33 cm / 23 cm for the ten open-ended sponsors, `excludedModes` for the ten that bar FT8/FT4, each with its own golden re-record), the combined IN/7QP/NE/DE generator's every-member rule for `excludedModes`, and the provenance-gated Flex narrow-FM / synchronous-AM commit (spec §10).

---

## Ground rules for this repo — read before Task 0

1. **`docs/CONSTITUTION.md` governs.** Provenance or it does not exist; verification is by test, build and log, never by looking; docs ship in the same commit as the behaviour.
2. **Work only in the worktree** `/Users/tom/AppDev/Apple/QSOPartyLogger/.claude/worktrees/fm-vhf-mode-band-coverage` (branch `worktree-fm-vhf-mode-band-coverage`). Every `xcodebuild` names that path's `.xcodeproj` explicitly — a bare project path builds the *main checkout* and reports plausible, wrong results.
3. **A test run kills any running copy of the app.** Before *every* `xcodebuild test`, run the gate below. If it prints a process, **stop and tell Tom** — do not run tests, do not quit his app.
   ```bash
   pgrep -lf "QSOPartyLogger.app/Contents/MacOS"
   ```
   Expected: no output.
4. **Commands are plain and literal.** This session's harness refuses compound commands that compute paths at run time. No shell variables for paths; one command per call where possible.
5. **Pipelines use `pipefail` and the log's own summary is the truth.** A focused run:
   ```bash
   mkdir -p build-logs
   ```
   ```bash
   set -o pipefail; xcodebuild test -project /Users/tom/AppDev/Apple/QSOPartyLogger/.claude/worktrees/fm-vhf-mode-band-coverage/QSOPartyLogger.xcodeproj -scheme QSOPartyLogger -destination 'platform=macOS' -only-testing:QSOPartyLoggerTests/ModeCatalogTests 2>&1 | tee build-logs/focused.log | grep -E "error:|warning: unre|Test Case .* failed|Executed [0-9]+ tests|\*\* TEST (SUCCEEDED|FAILED) \*\*"
   ```
   "PASS" means the log contains `** TEST SUCCEEDED **`. `build-logs/` is git-ignored.
   The full suite is the same command without `-only-testing:` (log to `build-logs/full.log`).
6. **New Swift files need `xcodegen generate`** before they compile, and the regenerated `QSOPartyLogger.xcodeproj/project.pbxproj` is staged in the same commit.
7. **README test count.** `README.md` says `**3411 unit tests**`. Each task states how many test methods it adds; the task's last step sets the README number to *previous + N* and confirms it against the full run's `Executed … tests` line. If Task 0's baseline is not 3411, use the real number as the base and say so in that commit's body.
8. **Known flake:** `CWKeyerTests.testOnFinishedFiresAfterAbort` can hang when another `xcodebuild` is running; XCTest restarts and the run says FAILED. Re-run that suite alone before believing it.
9. **Commit style** (from `git log`): `area: what is now true`, lower-case area, no trailing period, body explains why. End every commit message with:
   ```
   Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>
   ```
10. **Reading a web page for provenance:** use WebFetch or the in-app browser's page text and transcribe the needed rows verbatim into the named `.md`. Do not save pages as files. If the page disagrees with a number in this plan, **the page wins** — change code, test and doc together and say so in the commit body.
11. **No radio-specific or party-specific branching in `Sources/UI/`.** Everything the UI decides about modes comes from `ModeCatalog`.

## Amendments during execution

The plan below is what was dispatched; review changed what was built. Where a
completed task's text and the code disagree, **the code and this list win.**

| Task | As built (commit) | Why |
| --- | --- | --- |
| 2 | `ModeCatalog.pickerToken(for:in:)` holds a picker's seed to its own list; Bulk Edit seeds through it (`8dd8939`) | Quality review: an `FT8` row in a party with no digital class still seeded a value the picker had no tag for — the blank-picker trap was narrowed, not closed |
| 2 | `FT8WW` / `FT4YM` pinned as *not* commands; two assertions given messages (`8dd8939`) | The "a mode token cannot be a callsign" claim was only a comment |
| 3 | `loggedRawMode` substitutes for the **word `RTTY` only**, not the whole digital class (`ddf1fe8`) | `classify` files every unknown word under digital and the Flex driver passes unknown mode words through, so the bar would have shown a mode the radio was not in. Every driver's data read-path — reverse variants included — produces exactly `RTTY` |
| 3 | The digital mode in force lives on **`RadioController.digitalRawMode`**, not in `MainView` `@State` (`ddf1fe8`) | The radio connection is shared across contest tabs; two tabs must not log two modes from one radio. Each contest still clamps it (`ModeCatalog.digitalMode`) |
| 3 | `ModeCatalog.dataModeToken` and `loggedMode(forTyped:digitalInForce:)`; the view's `.mode` case calls it (`ddf1fe8`, `b8a9e6a`) | The typed-mode decision was inline in the view, untested, exactly where Tasks 4 and 8 add branches |
| 4 | `qsy(toKHz:)` converts with `Int(exactly:)`; a test pins that absurd and malformed numbers are not commands (`65a2778`) | `Int(_:)` traps outside `Int`'s range. Reading a pointed number as MHz multiplies by 1000 first, so a 16-digit pointed token in the uncapped, paste-enabled call field crashed the app — proven red first: `Fatal error: Double value cannot be converted to Int…` |
| 4 | `testNoValueIsInBandAsBothKilohertzAndMegahertz` (`65a2778`) | The kHz-first rule is unambiguous only while no value is in-band under both readings — a property of `Band`'s edges a future band could break in silence |
| 4 | MHz is read to the hertz, `(mhz * 1_000_000).rounded() / 1000`; `parse`'s tail reads in the comment's order (`65a2778`) | The radio is set in Hz; rounding stays only to kill float dust (`16.01` MHz) |
| 5 | Comments cite where their claims come from; Source 5 sits beside Source 4; two assertions harden tests (`d23c711`) | The Cabrillo designator comment cited the specification's sample beside a claim about the New York QSO Party's own (both exist — `nyqp_rules_2025.txt` carries N2ZN's log with FM rows on `902` and `1.2G`). No VHF band token is observed anywhere in the banked N1MM material, so `bandToken`'s comment now says those are the rule applied |
| 6 | Fixture 12's comment says which bytes it vouches for; its station moves from Amarillo to Albany and it is re-recorded; "no submode" is an `if let`; the ADIF note says it is a transcription (`7faf579`) | The first NYQP export fixture pinned `LOCATION: NY`, where the sponsor says an in-state station's LOCATION is its county and both of its samples read `MON`. Pre-existing cross-party convention (`PartyLowering`), now recorded in the spec's §9 for New York's own commit — and asked of every party with a home region |
| 6 | **Not** changed: `CATEGORY-MODE` stays `SSB` for an all-FM log; mode tables stay in their exporters | Both decided in review and written into the spec (Out of scope; §1) |
| 7 | **FM below a band's FM edge goes back to SSB** where the plan has no other opinion — 1.25 m and 70 cm (`4580cd5`) | The spec called "stays FM until the operator types SSB" a known limit. It stopped being one the moment the app itself selects FM at 446.000: IAQP's and SDQP's own tables read 432.105 / 432.150 / 446.550, and the typed `70CM` lands on 432.100. Verified exhaustively to fire only for `FM`, only on those two bands, only strictly below the edge |
| 7 | Private `PlanMode` enum, exhaustive switch; `rawModeToCommand(…)` holds the tune path's three gates (`4580cd5`) | A `default:` that meant CW; three conditions inline in the view with no test |
| 7 | Five comments, the toggle's tooltip and the setting's doc say what the code now does (`4580cd5`, `8d711e9`) | They still described a plan that only chose between CW and SSB |
| 8 | The refusal note clears on a change of party and when the radio or the picker changes mode (`fd90600`) | It was cleared only by the next typed command while its sentence was built from the *current* party, so switching parties in Contest Setup re-attributed it — "FT8 not valid for" a party whose picker offers FT8 |
| 8 | `ModeCatalog.typedMode(_:digitalInForce:party:)` → `.accepted` / `.refused`; the view switches on it (`fd90600`) | The refusal's invariants were inline in the view. The guard had also, unasked, stopped a refused `FT8` in one contest tab from reaching the station's digital mode that every tab shares — now pinned by a test |
| 8 | `CombinedLogSplit` reads the engine's mode verdict off the score it already folds (`d89556d`, `23796dd`) | It rebuilt "counted rows" from mode classes alone: the day 7QP bars FT8 its line would void a row from the score, credit its county, and leave it out of "ignored". Fixed here so 7QP's own commit stays one sponsor's rules |
| 8 | Article 17's mapping table gains a row for `excludedModes`, in its own commit (`0e8a539`) | The constitution amends an article in its own commit; the table is where a party author looks |
| 9 | `BandPlan.rawModeToCommand` gains a fourth gate, `excludedRawModes` (`febbebf`) | The final whole-branch review: the tune path was the one route to a mode that did not consult the deny-list. Inert today and for everything Phase B plans, but nothing would have caught it the day a sponsor bars FM |
| 8 | One rule for the typed path: `ModeCatalog.isOffered(_:for:)` — accepted exactly when the picker would offer it; `isBarred` dropped (`38c5c72`) | A guard on `excludedModes` alone would still let `FT8` into Colorado, which bars digital by *class* |

Test counts were re-based after each: +1 (Task 2's fix), +4 (Task 3's), +2 (Task 4's), +2 (Task 7's), +2 (Task 8's), +1 (the final review's) — 3411 at the baseline, 3465 at the end.

**Found in passing, not fixed here (one concern per commit):** the same unguarded
`Band.from(freqKHz: Int(x.rounded()))` appears seven times across
`Sources/Core/Spotting/` (`SpotParser` ×2, `HubFrequency`, `HubSpotParser`,
`HubSelfSpot`, `Spot`, `SpotFilter`), fed by cluster lines and hub pages — a
malformed frequency in a spot could trap the app the way the typed path could.
Pre-dates this work; it wants one shared, safe `Band.from(kHz: Double)`.

## File map

| File | Responsibility | Tasks |
| --- | --- | --- |
| `Tests/Core/EngineEquivalenceTests.swift` | golden corpus generator; gains the pinned off-list pool | 1 |
| `Sources/Core/Models/ModeCatalog.swift` (new) | the offered raw modes; picker lists; collapse rule; what a contact is logged as; barred-mode check | 2, 3, 8 |
| `Tests/Core/ModeCatalogTests.swift` (new) | its tests | 2, 3, 8 |
| `Sources/Core/Engine/EntryCommand.swift` | typed mode tokens; MHz at VHF+; band aliases | 2, 4, 5 |
| `Sources/UI/RadioBar.swift` | Mode picker list; shows the logged mode; the refusal note | 2, 3, 8 |
| `Sources/UI/EditQSOSheet.swift`, `Sources/UI/BulkEditSheet.swift` | mode pickers read the catalog | 2 |
| `Sources/UI/MainView.swift` | typed-mode execution; logged mode; digital mode in force; tune-path mode | 2, 3, 7, 8 |
| `Sources/App/RadioController.swift` | `resolvedRawMode`: digital sub-modes → `DIGI` | 3 |
| `Sources/Core/Models/Band.swift` | 33 cm, 23 cm, `cabrilloDesignator` | 5 |
| `Sources/Core/Models/SpaceWeather.swift`, `SolarGeometry.swift` | exhaustive `Band` switches | 5 |
| `Resources/Contests/pota.json` | POTA's bands, held to `Band.allCases` by an existing test | 5 |
| `Sources/Core/Export/CabrilloExporter.swift`, `AdifExporter.swift` | VHF designators; ADIF submodes | 6 |
| `Tests/Core/ExportFixtures.swift`, `Tests/Fixtures/Exports/nyqp-inside-vhf-fm-digital.{log,adi}` | the new byte-identity fixture | 6 |
| `Sources/Core/Models/BandPlan.swift` | FM edges; `planRawMode`; `rawModeChange` | 7 |
| `Sources/Core/Parties/PartyDefinition.swift`, `Sources/Core/Contests/ContestDefinition.swift`, `PartyLowering.swift`, `Sources/Core/Engine/ScoreEngine+Contest.swift` | `excludedModes`, lowered, enforced | 8 |
| `README.md`, `docs/PROVENANCE.md`, `docs/research/band_plan_sources.md`, `docs/research/adif_314_modes.md` (new), `docs/research/pota/SOURCES.md` | docs and provenance, each in the commit whose behaviour it describes | 2–8 |

---

### Task 0: Clean baseline (no commit)

**Files:** none.

- [ ] **Step 1: Gate — is the app running?**

```bash
pgrep -lf "QSOPartyLogger.app/Contents/MacOS"
```
Expected: no output. If a process is listed, stop and tell Tom.

- [ ] **Step 2: Generate the project**

```bash
xcodegen generate
```
Expected: `Created project at …/fm-vhf-mode-band-coverage/QSOPartyLogger.xcodeproj`, and `git status --short` prints nothing.

- [ ] **Step 3: Run the full suite**

```bash
mkdir -p build-logs
```
```bash
set -o pipefail; xcodebuild test -project /Users/tom/AppDev/Apple/QSOPartyLogger/.claude/worktrees/fm-vhf-mode-band-coverage/QSOPartyLogger.xcodeproj -scheme QSOPartyLogger -destination 'platform=macOS' 2>&1 | tee build-logs/baseline.log | grep -E "error:|Test Case .* failed|Executed [0-9]+ tests|\*\* TEST (SUCCEEDED|FAILED) \*\*"
```
Expected: `** TEST SUCCEEDED **` and a final `Executed 3411 tests, with 0 failures`. Write the real number down — it is the base for every later README edit. A failure other than the known flake (ground rule 8): stop and report it with the log lines; do not start Task 1 on a red baseline.

---

### Task 1: Pin the golden corpus's off-list band pool

The corpus draws one band in ten from `Band.allCases`. Task 5 adds two cases to `Band`; without this pin every party's corpus would shift and all 288 golden breakdowns would go red with no scoring change behind it.

**Files:**
- Modify: `Tests/Core/EngineEquivalenceTests.swift` (`enum EquivalenceCorpus` near line 22; the pick near line 137; one new test in `EngineEquivalenceTests`)
- Modify: `README.md` (test count)

- [ ] **Step 1: Write the failing test**

In `final class EngineEquivalenceTests`, directly above `func testTheCorpusIsDeterministic()`:

```swift
    /// A literal on purpose — see `EquivalenceCorpus.offListBands`.
    func testTheOffListPoolIsTheFourteenBandsTheGoldenWasRecordedWith() {
        XCTAssertEqual(
            EquivalenceCorpus.offListBands.map(\.rawValue),
            ["160m", "80m", "60m", "40m", "30m", "20m", "17m", "15m", "12m", "10m", "6m", "2m", "1.25m", "70cm"],
            "a new Band case must not be handed a share of every party's corpus"
        )
    }
```

- [ ] **Step 2: Run it to see it fail**

Run the focused command (ground rule 5) with `-only-testing:QSOPartyLoggerTests/EngineEquivalenceTests`.
Expected: build error — `type 'EquivalenceCorpus' has no member 'offListBands'`.

- [ ] **Step 3: Implement**

In `enum EquivalenceCorpus`, directly under `static let powers…`:

```swift
    /// The off-list pool: the one draw in ten that lands a row on a band the
    /// party may not run. Pinned to the fourteen bands `Band` had when
    /// `engine-golden.json` was recorded. `Band.allCases` here would hand every
    /// new band a share of every party's corpus and turn all 288 golden
    /// breakdowns red with no scoring change behind them.
    static let offListBands: [Band] = [
        .m160, .m80, .m60, .m40, .m30, .m20, .m17, .m15, .m12, .m10, .m6, .m2, .cm125, .cm70,
    ]
```

And in `log(for:seed:location:index:)` replace

```swift
                band = rng.chance(90) ? rng.pick(bands) : rng.pick(Band.allCases)
```
with
```swift
                band = rng.chance(90) ? rng.pick(bands) : rng.pick(offListBands)
```

- [ ] **Step 4: Run — everything green, golden untouched**

Same focused command. Expected: `** TEST SUCCEEDED **`, `testEveryPartyMatchesTheGoldenBreakdowns` among the passes.

```bash
git status --short
```
Expected: only `Tests/Core/EngineEquivalenceTests.swift` modified. `Tests/Fixtures/Equivalence/engine-golden.json` must **not** appear — the pin is inert by construction (same fourteen elements, same order, same `rng.int(14)` draws).

- [ ] **Step 5: README count and commit** (+1 test)

In `README.md` change `**3411 unit tests**` to `**3412 unit tests**`.

```bash
git add Tests/Core/EngineEquivalenceTests.swift README.md
```
```bash
git commit -F - <<'EOF'
corpus: the off-list band pool is the fourteen bands the golden was recorded with

EquivalenceCorpus drew one band in ten from Band.allCases, so teaching
Band a new case would have shifted every party's corpus and turned all
288 golden breakdowns red with no scoring change behind it. The pool is
now a literal. Inert: the golden test passes with no re-record.

Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>
EOF
```

---

### Task 2: `ModeCatalog` — eight modes in every picker, and a typed mode that sticks without CAT

**Files:**
- Create: `Sources/Core/Models/ModeCatalog.swift`
- Create: `Tests/Core/ModeCatalogTests.swift`
- Modify: `Sources/Core/Engine/EntryCommand.swift:11`
- Modify: `Tests/Core/EntryCommandTests.swift`
- Modify: `Sources/UI/RadioBar.swift` (`modeGroup`; delete `rawModes(for:)`)
- Modify: `Sources/UI/EditQSOSheet.swift:53-55`
- Modify: `Sources/UI/BulkEditSheet.swift:127-129` and `seed()`
- Modify: `Sources/UI/MainView.swift` (`execute`, `applyBandPlanMode`; delete `manualToken(for:)`)
- Modify: `README.md`

- [ ] **Step 1: Write the failing tests**

Create `Tests/Core/ModeCatalogTests.swift`:

```swift
import XCTest
@testable import QSOPartyLogger

/// The raw modes the app offers by name. Sponsors score three classes and say
/// in so many words which raw modes fall in each — COQP "CW and Phone (SSB, AM,
/// FM)", NYQP "Phone only (SSB, FM, AM)", NDQP "SSB/FM both counts as Phone" —
/// so every entry must classify into the class it is offered under.
final class ModeCatalogTests: XCTestCase {

    func testTheEightOfferedModesInPickerOrder() {
        XCTAssertEqual(ModeCatalog.offered, ["CW", "SSB", "FM", "AM", "RTTY", "FT8", "FT4", "PSK31"])
    }

    func testEveryOfferedModeClassifiesWhereSponsorsPutIt() {
        let expected: [String: ModeClass] = [
            "CW": .cw, "SSB": .phone, "FM": .phone, "AM": .phone,
            "RTTY": .digital, "FT8": .digital, "FT4": .digital, "PSK31": .digital,
        ]
        for mode in ModeCatalog.offered {
            XCTAssertEqual(ModeClass.classify(rawMode: mode), expected[mode], mode)
        }
    }

    func testTheListFollowsTheContestsClasses() {
        XCTAssertEqual(ModeCatalog.offered(classes: ModeClass.allCases, excluding: []), ModeCatalog.offered)
        XCTAssertEqual(ModeCatalog.offered(classes: [.phone, .cw], excluding: []), ["CW", "SSB", "FM", "AM"],
                       "a party with no digital class offers no digital mode")
        XCTAssertEqual(ModeCatalog.offered(classes: [.cw], excluding: []), ["CW"], "NAQP CW")
        XCTAssertEqual(ModeCatalog.offered(classes: [.phone], excluding: []), ["SSB", "FM", "AM"], "NAQP SSB")
    }

    func testABarredModeIsNotOffered() {
        XCTAssertEqual(ModeCatalog.offered(classes: ModeClass.allCases, excluding: ["FT8", "ft4"]),
                       ["CW", "SSB", "FM", "AM", "RTTY", "PSK31"])
    }

    func testPickerTokenKeepsAnOfferedModeAndCollapsesTheRest() {
        for mode in ModeCatalog.offered { XCTAssertEqual(ModeCatalog.pickerToken(for: mode), mode) }
        XCTAssertEqual(ModeCatalog.pickerToken(for: "fm"), "FM", "the defect: a typed FM used to collapse to SSB")
        XCTAssertEqual(ModeCatalog.pickerToken(for: "USB"), "SSB")
        XCTAssertEqual(ModeCatalog.pickerToken(for: "LSB"), "SSB")
        XCTAssertEqual(ModeCatalog.pickerToken(for: "PH"), "SSB")
        XCTAssertEqual(ModeCatalog.pickerToken(for: "DIGI"), "RTTY")
        XCTAssertEqual(ModeCatalog.pickerToken(for: "OLIVIA"), "RTTY", "an unknown word falls to its class's first entry")
    }

    func testEditListShowsARowsOwnModeWithoutRewritingIt() {
        let offered = ["CW", "SSB", "FM", "AM"]
        XCTAssertEqual(ModeCatalog.editList(offered: offered, current: "USB"), ["USB", "CW", "SSB", "FM", "AM"],
                       "a USB row from CAT shows USB, and an untouched save keeps it")
        XCTAssertEqual(ModeCatalog.editList(offered: offered, current: "FT8"), ["FT8", "CW", "SSB", "FM", "AM"],
                       "a row in a mode the party does not offer still shows what it is")
        XCTAssertEqual(ModeCatalog.editList(offered: offered, current: "FM"), offered, "nothing added when it is already there")
    }

    func testOfferedForNoPartyIsEverything() {
        XCTAssertEqual(ModeCatalog.offered(for: nil), ModeCatalog.offered, "POTA and the general contests: every mode")
    }

    func testOfferedForAPartyFollowsItsClasses() throws {
        let coqp = try XCTUnwrap(PartyCatalog.party(id: "coqp"))
        XCTAssertEqual(ModeCatalog.offered(for: coqp), ["CW", "SSB", "FM", "AM"],
                       "COQP: 'Modes. CW and Phone (SSB, AM, FM). Digital modes are not permitted.'")
    }
}
```

Append to `final class EntryCommandTests`, after `testParseMode()`:

```swift
    /// The digital modes sponsors name most after RTTY (FT8 in 23 banked rule
    /// sets, FT4 in 19, PSK in 11). None can be a callsign: each lacks a suffix.
    func testParseDigitalSubModes() {
        XCTAssertEqual(EntryCommand.parse("FT8"), .mode("FT8"))
        XCTAssertEqual(EntryCommand.parse("ft4"), .mode("FT4"))
        XCTAssertEqual(EntryCommand.parse("PSK31"), .mode("PSK31"))
        XCTAssertEqual(EntryCommand.parse("DIGI"), .mode("DIGI"), "still the radio's data mode")
    }

    func testEveryOfferedModeIsATypedCommand() {
        for mode in ModeCatalog.offered {
            XCTAssertEqual(EntryCommand.parse(mode), .mode(mode), mode)
        }
    }
```

- [ ] **Step 2: Generate and run to see them fail**

```bash
xcodegen generate
```
Focused run with `-only-testing:QSOPartyLoggerTests/ModeCatalogTests -only-testing:QSOPartyLoggerTests/EntryCommandTests`.
Expected: build error — `cannot find 'ModeCatalog' in scope`.

- [ ] **Step 3: Create the catalog**

Create `Sources/Core/Models/ModeCatalog.swift`:

```swift
import Foundation

/// The raw modes the app offers by name, and the rules that turn a picker's
/// word into a list and a radio's word into a picker entry.
///
/// A raw mode is a string on purpose (`QSO.rawMode`): the log keeps whatever a
/// radio or an older build wrote, and `ModeClass.classify` files it under one
/// of the three classes sponsors score by. This table is only what the app
/// *offers*. The eight are the modes the bundled sponsors' own rules name most
/// (banked captures, counted 2026-09-19: SSB 51 contests, RTTY 28, FM 23,
/// FT8 23, FT4 19, AM 18, PSK 11 — then a cliff to JS8 at 4), and sponsors say
/// in so many words that FM and AM are phone: COQP "CW and Phone (SSB, AM,
/// FM)", NYQP "Phone only (SSB, FM, AM)", NDQP "SSB/FM both counts as Phone".
enum ModeCatalog {

    /// Picker order. Each entry's class is `ModeClass.classify(rawMode:)`.
    static let offered = ["CW", "SSB", "FM", "AM", "RTTY", "FT8", "FT4", "PSK31"]

    /// The list a picker shows: `offered`, kept to the contest's classes, minus
    /// what its sponsor bars.
    static func offered(classes: [ModeClass], excluding: [String]) -> [String] {
        let barred = Set(excluding.map { $0.uppercased() })
        return offered.filter { classes.contains(ModeClass.classify(rawMode: $0)) && !barred.contains($0) }
    }

    /// The list for a party — every class and nothing barred when there is
    /// none (POTA, a general contest). The one place a party's mode rules
    /// reach a picker.
    static func offered(for party: PartyDefinition?) -> [String] {
        offered(classes: party?.allowedModeClasses ?? ModeClass.allCases, excluding: [])
    }

    /// Any raw mode → the picker entry that stands for it. USB and LSB are
    /// SSB; an offered mode is itself; anything else is its class's first
    /// entry (CW / SSB / RTTY).
    static func pickerToken(for rawMode: String) -> String {
        let raw = rawMode.uppercased()
        if raw == "USB" || raw == "LSB" { return "SSB" }
        if offered.contains(raw) { return raw }
        switch ModeClass.classify(rawMode: raw) {
        case .cw: return "CW"
        case .phone: return "SSB"
        case .digital: return "RTTY"
        }
    }

    /// Edit Contact's list: the offered modes plus the row's own raw mode when
    /// that is not among them, so a `USB` row from CAT shows `USB` and an
    /// untouched save keeps it — the picker must never rewrite a mode the
    /// operator did not touch.
    static func editList(offered: [String], current: String) -> [String] {
        offered.contains(current) ? offered : [current] + offered
    }
}
```

- [ ] **Step 4: The typed tokens**

In `Sources/Core/Engine/EntryCommand.swift` replace

```swift
    static let modeTokens: Set<String> = ["CW", "SSB", "USB", "LSB", "RTTY", "AM", "FM", "DIGI"]
```
with
```swift
    /// Every offered mode, the two explicit sidebands, and `DIGI` — the
    /// radio's data mode, logged as whatever digital mode is in force.
    static let modeTokens: Set<String> = Set(ModeCatalog.offered).union(["USB", "LSB", "DIGI"])
```

- [ ] **Step 5: The three pickers**

`Sources/UI/RadioBar.swift` — in `modeGroup` replace

```swift
                ForEach(Self.rawModes(for: party), id: \.self) { mode in
```
with
```swift
                ForEach(ModeCatalog.offered(for: party), id: \.self) { mode in
```
and delete the whole of this function and its doc comment:

```swift
    /// Manual raw-mode options limited to the party's legal mode classes.
    static func rawModes(for party: PartyDefinition?) -> [String] {
        let classes = party?.allowedModeClasses ?? ModeClass.allCases
        return classes.map { cls in
            switch cls {
            case .cw: "CW"
            case .phone: "SSB"
            case .digital: "RTTY"
            }
        }
    }
```

`Sources/UI/EditQSOSheet.swift` — replace

```swift
                        Picker("", selection: $rawMode) {
                            ForEach(RadioBar.rawModes(for: party), id: \.self) { Text($0).tag($0) }
                        }
```
with
```swift
                        Picker("", selection: $rawMode) {
                            ForEach(ModeCatalog.editList(offered: ModeCatalog.offered(for: party), current: original.rawMode),
                                    id: \.self) { Text($0).tag($0) }
                        }
```

`Sources/UI/BulkEditSheet.swift` — replace

```swift
                ForEach(RadioBar.rawModes(for: party), id: \.self) { Text($0).tag($0) }
```
with
```swift
                ForEach(ModeCatalog.offered(for: party), id: \.self) { Text($0).tag($0) }
```
and in `seed()` replace

```swift
        rawMode = rows.first?.rawMode ?? rawMode
```
with
```swift
        // The picker's word for it: a `USB` row seeds `SSB`, so what the sheet
        // shows is what Apply writes. (It used to seed a value the picker had
        // no tag for — a blank control that applied an invisible mode.)
        rawMode = ModeCatalog.pickerToken(for: rows.first?.rawMode ?? rawMode)
```

- [ ] **Step 6: A typed mode sticks without CAT**

`Sources/UI/MainView.swift` — in `execute(_:)` replace

```swift
                manualRawMode = manualToken(for: mode)
```
with
```swift
                manualRawMode = ModeCatalog.pickerToken(for: mode)
```
in `applyBandPlanMode(kHz:)` replace

```swift
            manualRawMode = manualToken(for: rawMode)
```
with
```swift
            manualRawMode = ModeCatalog.pickerToken(for: rawMode)
```
and delete the whole of:

```swift
    /// Map any typed mode onto the manual picker's CW/SSB/RTTY tokens.
    private func manualToken(for mode: String) -> String {
        switch ModeClass.classify(rawMode: mode) {
        case .cw: "CW"
        case .phone: "SSB"
        case .digital: "RTTY"
        }
    }
```

- [ ] **Step 7: Run the focused tests**

Same command as Step 2. Expected: `** TEST SUCCEEDED **`.

```bash
grep -rn -e "rawModes(for" -e "manualToken" Sources Tests
```
Expected: no output.

- [ ] **Step 8: README**

Replace the keyboard-table row that begins `` | `14025`, `7.040`, `40M`, `222`, `CW`, `SSB` in the call field | `` with:

```markdown
| `14025`, `7.040`, `40M`, `222`, `CW`, `SSB`, `FM`, `AM`, `RTTY`, `FT8`, `FT4`, `PSK31` in the call field | QSY, change band, change mode — `SSB` picks the band's conventional sideband (LSB below 10 MHz, USB above, USB on 60 m). A typed mode sticks with no radio connected too |
```

Insert this subsection immediately before the line `## Scoring`:

```markdown
### Modes and bands

The Mode picker, Edit Contact and the bulk editor offer **CW, SSB, FM, AM, RTTY,
FT8, FT4 and PSK31** — the modes the bundled sponsors' rules actually name — kept
to the classes the contest runs. FM and AM are phone, as the sponsors say in so
many words (Colorado: "CW and Phone (SSB, AM, FM)"), so they score, dupe and
multiply as phone and export as what they are: Cabrillo `FM` for FM, `PH` for AM.

- **No radio needed.** Type `FM` in the call field, or pick it, and the next
  contact is logged FM — the hand-held on 146.55 has no CAT to say so.
- **Edit Contact never rewrites a mode you did not touch.** A `USB` row from the
  radio shows `USB`, and saving a corrected call leaves it `USB`.

```

Set the test count to **3422** (+10).

- [ ] **Step 9: Full suite, then commit**

Gate (ground rule 3), then the full-suite command. Expected: `** TEST SUCCEEDED **`, `Executed 3422 tests`.

```bash
git add Sources/Core/Models/ModeCatalog.swift Tests/Core/ModeCatalogTests.swift Sources/Core/Engine/EntryCommand.swift Tests/Core/EntryCommandTests.swift Sources/UI/RadioBar.swift Sources/UI/EditQSOSheet.swift Sources/UI/BulkEditSheet.swift Sources/UI/MainView.swift README.md QSOPartyLogger.xcodeproj/project.pbxproj
```
```bash
git commit -F - <<'EOF'
modes: FM, AM, FT8, FT4 and PSK31 are offered everywhere, and a typed mode sticks without CAT

The Mode picker offered CW / SSB / RTTY, and a typed FM with no radio
connected was collapsed to SSB, so an FM contact from a hand-held logged
as SSB and exported PH. ModeCatalog is now the one table the pickers,
Edit Contact, Bulk Edit and the typed commands read. Edit Contact lists a
row's own raw mode when the contest does not offer it, so a USB row from
CAT shows USB and an untouched save keeps it. ModeClass is untouched:
nothing scores differently.

Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>
EOF
```

---

### Task 3: Under CAT, a data-mode radio logs the operator's digital mode

Every driver reports data as `RTTY` (`K3Mode.data`, Flex `DIGU`/`DIGL`), so a hand-typed FT8 contact exports Cabrillo `RY` where it must be `DG`.

**Files:**
- Modify: `Sources/Core/Models/ModeCatalog.swift`
- Modify: `Tests/Core/ModeCatalogTests.swift`
- Modify: `Sources/App/RadioController.swift` (`resolvedRawMode`)
- Modify: `Tests/App/RadioControllerModeTests.swift`
- Modify: `Sources/UI/MainView.swift`, `Sources/UI/RadioBar.swift`
- Modify: `README.md`

- [ ] **Step 1: Write the failing tests**

Append to `ModeCatalogTests`:

```swift
    // MARK: What a contact is logged as

    func testWithNoRadioTheManualPickerIsTheMode() {
        XCTAssertEqual(ModeCatalog.loggedRawMode(radio: nil, manual: "FM", digital: "FT8"), "FM")
    }

    func testTheRadiosWordStandsForEveryModeItCanName() {
        for mode in ["CW", "USB", "LSB", "FM", "AM"] {
            XCTAssertEqual(ModeCatalog.loggedRawMode(radio: mode, manual: "CW", digital: "FT8"), mode)
        }
    }

    /// Every driver reports a data mode as "RTTY" (`K3Mode.data`, Flex
    /// DIGU/DIGL): a radio cannot know what the sound card is sending.
    func testADataModeRadioLogsTheOperatorsDigitalMode() {
        XCTAssertEqual(ModeCatalog.loggedRawMode(radio: "RTTY", manual: "CW", digital: "FT8"), "FT8")
        XCTAssertEqual(ModeCatalog.loggedRawMode(radio: "RTTY", manual: "CW", digital: "RTTY"), "RTTY",
                       "the default: nothing changes until the operator says otherwise")
    }

    func testTheDigitalModeInForceFallsBackWhenTheContestDoesNotOfferIt() {
        XCTAssertEqual(ModeCatalog.digitalMode(chosen: "FT8", offered: ModeCatalog.offered), "FT8")
        XCTAssertEqual(ModeCatalog.digitalMode(chosen: "ft4", offered: ModeCatalog.offered), "FT4")
        let noFT = ModeCatalog.offered(classes: ModeClass.allCases, excluding: ["FT8", "FT4"])
        XCTAssertEqual(ModeCatalog.digitalMode(chosen: "FT8", offered: noFT), "RTTY")
        XCTAssertEqual(ModeCatalog.digitalMode(chosen: "FT8", offered: ["CW", "SSB"]), "FT8",
                       "no digital class at all: nothing to fall back to, and the engine voids the row anyway")
    }
```

Append to `RadioControllerModeTests`:

```swift
    /// A driver's digital vocabulary is "RTTY" and "DIGI". FT8, FT4 and PSK31
    /// are what the sound card sends; they all ride the radio's data mode.
    func testDigitalSubModesGoToTheDriverAsItsDataMode() {
        for mode in ["FT8", "FT4", "PSK31", "ft8"] {
            XCTAssertEqual(
                RadioController.resolvedRawMode(mode, commandedHz: nil, commandedAt: nil, polledHz: 14_074_000, now: t0),
                "DIGI", mode)
        }
    }

    func testRTTYFMAndAMAreSentAsAsked() {
        for mode in ["RTTY", "DIGI", "FM", "AM"] {
            XCTAssertEqual(
                RadioController.resolvedRawMode(mode, commandedHz: nil, commandedAt: nil, polledHz: 146_520_000, now: t0),
                mode, mode)
        }
    }

    func testDriversAcceptWhatADigitalSubModeResolvesTo() {
        XCTAssertEqual(ElecraftProtocol.cmdSetMode(rawMode: "DIGI", frequencyHz: 14_074_000), "MD6;")
        XCTAssertEqual(FlexRadioDriver.flexMode(forAppMode: "DIGI", frequencyHz: 14_074_000), "DIGU")
    }
```

- [ ] **Step 2: Run to see them fail**

Focused run with `-only-testing:QSOPartyLoggerTests/ModeCatalogTests -only-testing:QSOPartyLoggerTests/RadioControllerModeTests`.
Expected: build error — `type 'ModeCatalog' has no member 'loggedRawMode'`.

- [ ] **Step 3: The two catalog functions**

Append inside `enum ModeCatalog`:

```swift
    // MARK: What a contact is logged as

    /// The raw mode a contact made right now is logged with.
    ///
    /// No radio: the Mode picker's word. A radio that names its mode (CW, USB,
    /// LSB, FM, AM): the radio's word, as ever. A radio in a *data* mode: the
    /// operator's digital mode — every driver reports data as "RTTY", because
    /// a radio cannot know whether the sound card is sending RTTY or FT8, and
    /// Cabrillo needs to (`RY` against `DG`).
    static func loggedRawMode(radio: String?, manual: String, digital: String) -> String {
        guard let radio else { return manual }
        return ModeClass.classify(rawMode: radio) == .digital ? digital : radio
    }

    /// The digital mode in force: `chosen` while the contest offers it, else
    /// the first digital mode it does offer. With no digital mode offered at
    /// all there is nothing to fall back to and `chosen` stands — the engine
    /// voids such a row whatever it is called.
    static func digitalMode(chosen: String, offered: [String]) -> String {
        let digital = offered.filter { ModeClass.classify(rawMode: $0) == .digital }
        let wanted = chosen.uppercased()
        return digital.contains(wanted) ? wanted : (digital.first ?? wanted)
    }
```

- [ ] **Step 4: What the radio is told**

In `Sources/App/RadioController.swift` replace the body of `resolvedRawMode`:

```swift
        guard rawMode.uppercased() == "SSB",
              let hz = nudgeBase(polledHz: polledHz, lastTargetHz: commandedHz,
                                 lastIssuedAt: commandedAt, now: now)
        else { return rawMode }
        return BandPlan.sidebandRawMode(atKHz: Double(hz) / 1000)
```
with
```swift
        let mode = rawMode.uppercased()
        // A driver's digital vocabulary is "RTTY" and "DIGI". FT8, FT4 and
        // PSK31 are what the sound card sends, not something a radio has a
        // mode for: they all ride its data mode.
        if mode != "RTTY", ModeCatalog.offered.contains(mode), ModeClass.classify(rawMode: mode) == .digital {
            return "DIGI"
        }
        guard mode == "SSB",
              let hz = nudgeBase(polledHz: polledHz, lastTargetHz: commandedHz,
                                 lastIssuedAt: commandedAt, now: now)
        else { return rawMode }
        return BandPlan.sidebandRawMode(atKHz: Double(hz) / 1000)
```
and add one sentence to the end of that function's doc comment:

```swift
    /// A digital sub-mode the app offers (FT8, FT4, PSK31) goes out as "DIGI",
    /// the data mode every driver already maps.
```

- [ ] **Step 5: `MainView` — the digital mode in force**

Replace

```swift
    @State private var manualBand: Band = .m20
    @State private var manualRawMode = "CW"
```
with
```swift
    @State private var manualBand: Band = .m20
    @State private var manualRawMode = "CW"
    /// The operator's digital mode — what a contact is logged as while the
    /// radio reports its one data mode. Set by a typed `RTTY` / `FT8` / `FT4`
    /// / `PSK31` and by a digital pick in the Mode picker; not persisted,
    /// exactly like `manualRawMode`.
    @State private var digitalRawMode = "RTTY"
```

Replace

```swift
    private var currentRawMode: String {
        radio.radioState?.rawMode ?? manualRawMode
    }
```
with
```swift
    private var currentRawMode: String {
        ModeCatalog.loggedRawMode(radio: radio.radioState?.rawMode, manual: manualRawMode, digital: digitalModeInForce)
    }

    /// `digitalRawMode`, unless this contest does not offer it.
    private var digitalModeInForce: String {
        ModeCatalog.digitalMode(chosen: digitalRawMode, offered: ModeCatalog.offered(for: party))
    }
```

In `execute(_:)` replace the whole `.mode` case

```swift
        case .mode(let mode):
            if radio.isConnected {
                radio.setMode(rawMode: mode)
            } else {
                manualRawMode = ModeCatalog.pickerToken(for: mode)
            }
```
with
```swift
        case .mode(let mode):
            // DIGI names the radio's data mode, not a mode a contact is logged
            // in: it keeps whatever digital mode is already in force.
            let logged = mode == "DIGI" ? digitalModeInForce : mode
            if ModeClass.classify(rawMode: logged) == .digital { digitalRawMode = logged }
            if radio.isConnected {
                radio.setMode(rawMode: mode)
            } else {
                manualRawMode = ModeCatalog.pickerToken(for: logged)
            }
```

Replace

```swift
        .onChange(of: manualRawMode) { modeChanged() }
```
with
```swift
        .onChange(of: manualRawMode) { manualModeChanged() }
```
and add directly above `private func modeChanged()`:

```swift
    /// The Mode picker moved. A digital pick is also the digital mode in
    /// force, so connecting a radio afterwards does not forget it.
    private func manualModeChanged() {
        if ModeClass.classify(rawMode: manualRawMode) == .digital { digitalRawMode = manualRawMode }
        modeChanged()
    }
```

In the `radioBar` property replace

```swift
            manualBand: $manualBand,
            manualRawMode: $manualRawMode
        )
```
with
```swift
            manualBand: $manualBand,
            manualRawMode: $manualRawMode,
            loggedRawMode: currentRawMode
        )
```

- [ ] **Step 6: `RadioBar` shows the mode that will be logged**

Replace

```swift
    @Binding var manualBand: Band
    @Binding var manualRawMode: String
```
with
```swift
    @Binding var manualBand: Band
    @Binding var manualRawMode: String
    /// The mode the next contact will be logged in — the radio's word, except
    /// that a data-mode radio shows the operator's digital mode
    /// (`ModeCatalog.loggedRawMode`). Decided by the caller: the bar never
    /// inspects the radio or the party to work it out.
    let loggedRawMode: String
```
and in `liveDisplay(_:)` replace

```swift
            Text(state.rawMode)
```
with
```swift
            Text(loggedRawMode)
```

- [ ] **Step 7: Run the focused tests**

Same command as Step 2. Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 8: README**

Append to the `### Modes and bands` list:

```markdown
- **With a radio connected, digital is what you say it is.** A radio reports one
  data mode whatever the sound card is sending, so the app logs *your* digital
  mode: `RTTY` until you type `FT8`, `FT4` or `PSK31` (or `RTTY` to go back). The
  radio bar shows the mode the next contact will be logged in, and the radio is
  put in its data mode for all of them. It matters at the end: Cabrillo says `RY`
  for RTTY and `DG` for everything else.
```

Set the test count to **3430** (+7).

- [ ] **Step 9: Full suite, then commit**

Gate, full suite. Expected: `** TEST SUCCEEDED **`, `Executed 3430 tests`.

```bash
git add Sources/Core/Models/ModeCatalog.swift Tests/Core/ModeCatalogTests.swift Sources/App/RadioController.swift Tests/App/RadioControllerModeTests.swift Sources/UI/MainView.swift Sources/UI/RadioBar.swift README.md
```
```bash
git commit -F - <<'EOF'
modes: a data-mode radio logs the operator's digital mode, and the bar shows it

Every driver reports data as RTTY — a radio cannot know what the sound
card is sending — so an FT8 contact typed in with the radio connected
logged RTTY and exported RY where Cabrillo wants DG. The log now carries
the digital mode in force: RTTY until a typed FT8 / FT4 / PSK31 says
otherwise, so nothing changes for anyone who never types one. The radio
bar shows the mode that will be logged. No driver changes: the
controller sends the DIGI every driver already maps.

Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>
EOF
```

---

### Task 4: Typed MHz at VHF and up

Today a value ≥ 100 is always kHz, so `146.52` → 146 kHz → no band → not a command. Only `146520` works.

**Files:**
- Modify: `Sources/Core/Engine/EntryCommand.swift` (the numeric branch of `parse`)
- Modify: `Tests/Core/EntryCommandTests.swift`
- Modify: `README.md`

- [ ] **Step 1: Write the failing tests**

Append to `EntryCommandTests`:

```swift
    /// Above 100 a number was always kHz, so "146.52" was 146 kHz and rejected.
    /// A pointed number that is no band in kHz is megahertz.
    func testParseMegahertzAtVHFAndUp() {
        XCTAssertEqual(EntryCommand.parse("146.52"), .frequency(kHz: 146520))
        XCTAssertEqual(EntryCommand.parse("146.520"), .frequency(kHz: 146520))
        XCTAssertEqual(EntryCommand.parse("144.2"), .frequency(kHz: 144200))
        XCTAssertEqual(EntryCommand.parse("223.5"), .frequency(kHz: 223500))
        XCTAssertEqual(EntryCommand.parse("446.0"), .frequency(kHz: 446000))
    }

    /// kHz is tried first, exactly as ever: nothing already typed changes meaning.
    func testKilohertzStillWinsWhereItLandsInABand() {
        XCTAssertEqual(EntryCommand.parse("1825.5"), .frequency(kHz: 1825.5), "160 m, not 1825.5 MHz")
        XCTAssertEqual(EntryCommand.parse("14025.5"), .frequency(kHz: 14025.5))
        XCTAssertEqual(EntryCommand.parse("146520"), .frequency(kHz: 146520))
    }

    func testBareIntegersKeepTheirMeaning() {
        XCTAssertNil(EntryCommand.parse("446"), "no point, so kHz — and 446 kHz is no band")
        XCTAssertNil(EntryCommand.parse("599"), "an RST is not a QSY")
        XCTAssertNil(EntryCommand.parse("599.0"), "no band under either reading")
        XCTAssertNil(EntryCommand.parse("14"), "bare small number is ambiguous")
    }
```

- [ ] **Step 2: Run to see them fail**

Focused run with `-only-testing:QSOPartyLoggerTests/EntryCommandTests`.
Expected: `testParseMegahertzAtVHFAndUp` fails — `XCTAssertEqual failed: ("nil") is not equal to ("Optional(…frequency(kHz: 146520.0))")`. The other two pass already; they are the guard.

- [ ] **Step 3: Implement**

In `EntryCommand.parse` replace everything from the comment `// Frequency: "14025" / "14025.5" (kHz) or "14.025" (MHz).` to the end of the function with:

```swift
        // Frequency. Below 100 a number can only be megahertz, and only with a
        // point — "14.025", never a bare "14". At 100 and up it is kHz first,
        // exactly as ever ("14025.5", "1825.5"); a pointed number that lands in
        // no band as kHz is megahertz at VHF and up — "146.52", "446.0". No
        // value is in-band under both readings, and a bare integer stays kHz,
        // so "599" is still an RST and not a QSY.
        guard token.allSatisfy({ $0.isNumber || $0 == "." }),
              let value = Double(token) else { return nil }
        let hasPoint = token.contains(".")
        if value < 100 {
            return hasPoint ? qsy(toKHz: megahertzToKHz(value)) : nil
        }
        return qsy(toKHz: value) ?? (hasPoint ? qsy(toKHz: megahertzToKHz(value)) : nil)
    }

    /// MHz → kHz at 0.1 kHz resolution.
    private static func megahertzToKHz(_ mhz: Double) -> Double {
        (mhz * 10_000).rounded() / 10
    }

    /// A QSY only when it lands inside a known amateur band. (Not named
    /// `frequency(kHz:)`: that is the enum case's own constructor.)
    private static func qsy(toKHz kHz: Double) -> EntryCommand? {
        Band.from(freqKHz: Int(kHz.rounded())) == nil ? nil : .frequency(kHz: kHz)
    }
```

(`parse`'s closing brace is now the one after the `return`; the two helpers sit between it and the enum's own closing brace, which stays.)

- [ ] **Step 4: Run the focused tests**

Expected: `** TEST SUCCEEDED **`, every existing `EntryCommandTests` case included.

- [ ] **Step 5: README**

In the keyboard-table row from Task 2, change `` `14025`, `7.040`, `` to `` `14025`, `7.040`, `146.52`, ``.

Append to the `### Modes and bands` list:

```markdown
- **Type VHF the way you say it.** `146.52`, `446.0`, `223.5` are QSYs. Below
  100 a decimal has always meant MHz (`14.025`), and above it a number is still
  kHz first (`1825.5` is 160 m), so nothing you already type changes meaning.
```

Set the test count to **3437** (+3).

- [ ] **Step 6: Full suite, then commit**

Gate, full suite. Expected: `Executed 3437 tests`, `** TEST SUCCEEDED **`.

```bash
git add Sources/Core/Engine/EntryCommand.swift Tests/Core/EntryCommandTests.swift README.md
```
```bash
git commit -F - <<'EOF'
qsy: 146.52 is a frequency — typed megahertz works at VHF and up

At 100 and above a typed number was always kHz, so 146.52 read as 146 kHz,
landed in no band and was not a command; only 146520 worked. kHz is
still tried first, so 1825.5 stays 160 m; a pointed number that is no
band in kHz is read as MHz. No value is in-band both ways, and a bare
integer keeps its meaning, so 599 is still an RST.

Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>
EOF
```

---

### Task 5: `Band` gains 33 cm and 23 cm — and POTA with them

`PotaModeContestTests` already pins `pota.bands == Band.allCases`, so `pota.json` must move in this commit. That is the invariant doing its job.

**Files:**
- Modify: `Sources/Core/Models/Band.swift`
- Modify: `Sources/Core/Models/SpaceWeather.swift` (`group(_:)`), `Sources/Core/Models/SolarGeometry.swift` (`weight(band:daypart:)`)
- Modify: `Sources/Core/Engine/EntryCommand.swift` (`bandAliases`)
- Modify: `Resources/Contests/pota.json`
- Modify: `Tests/Core/ModelTests.swift`, `Tests/Core/EntryCommandTests.swift`, `Tests/Core/PotaModeContestTests.swift`, `Tests/Core/N1MMContactBroadcastTests.swift`, `Tests/Core/SpaceWeatherTests.swift:195`, `Tests/Core/SolarGeometryTests.swift:286`
- Modify: `docs/research/band_plan_sources.md`, `docs/research/pota/SOURCES.md`, `docs/PROVENANCE.md`, `README.md`

- [ ] **Step 1: Bank the sources (ground rule 10)**

Read `https://www.arrl.org/band-plan`, the *33 Centimeters* and *23 Centimeters* sections. Expected rows (as read 2026-09-19 through a summarising fetch):
`902.100 | CW/SSB; Weak signal calling; Regional option`, `903.100 | CW/SSB; Weak signal calling; Regional option`, `1296.080-1296.200 | CW, SSB; Weak Signal; CW, SSB calling frequency 1296.100`.

Read `https://adif.org/314/ADIF_314.htm`, *Band Enumeration*. Expected rows: `33cm | 902 | 928`, `23cm | 1240 | 1300`.

Read `https://docs.pota.app/docs/rules.html`, *Eligible QSOs*. Expected: "All Bands and Modes available to the participants, based on their license class, may be used in Parks on the Air", "Contacts made via land repeaters are not permitted.", "Satellite contacts are permitted."

Append to `docs/research/band_plan_sources.md`, with today's date in place of `<date>`:

```markdown
## Source 5 — ARRL band plan, 33 cm and 23 cm calling frequencies, read <date>

<https://www.arrl.org/band-plan>. Used only for `Band.defaultFreqKHz`, the
fallback frequency for a row logged without CAT, exactly as the 6 m–70 cm rows
are (Source 3). Quoted verbatim from the page:

- 33 cm: `"902.100 CW/SSB; Weak signal calling; Regional option"` and
  `"903.100 CW/SSB; Weak signal calling; Regional option"`. Two regional
  options; the app takes the first listed, **902.100**.
- 23 cm: `"1296.080-1296.200 CW, SSB; Weak Signal; CW, SSB calling frequency
  1296.100"` → **1296.100**.

Neither band gets a CW/phone crossover or an FM edge: both plans interleave
weak-signal, ATV, digital and FM segments all the way up.
```

Append to `docs/research/pota/SOURCES.md`, with today's date:

```markdown
## Bands and modes — read <date>

<https://docs.pota.app/docs/rules.html>, *Eligible QSOs*, verbatim:

> "All Bands and Modes available to the participants, based on their license
> class, may be used in Parks on the Air"

> "Contacts made via land repeaters are not permitted."

> "Satellite contacts are permitted."

So `Resources/Contests/pota.json` lists every band the app knows and bars no
mode, and `PotaModeContestTests` holds it there: `pota.bands == Band.allCases`,
and every `ModeCatalog` entry offered. What the app cannot log (above 23 cm,
630 m, 2200 m, satellite as a propagation mode) POTA cannot log here either.
```

In `docs/PROVENANCE.md`, in the bullet that begins `- Band edges and ADIF band strings:`, append this sentence to the end of the bullet (today's date for `<date>`):

```markdown
  33 cm (902–928 MHz) and 23 cm (1240–1300 MHz) come from the same ADIF table,
  read <date>; their default frequencies are the ARRL plan's weak-signal calling
  frequencies, 902.100 and 1296.100
  ([`research/band_plan_sources.md`](research/band_plan_sources.md), Source 5).
```

- [ ] **Step 2: Write the failing tests**

`Tests/Core/ModelTests.swift` — add after `testBand125MetersADIFString()`:

```swift
    /// ADIF 3.1.4 Band Enumeration: "33cm | 902 | 928", "23cm | 1240 | 1300".
    func testThirtyThreeAndTwentyThreeCentimeters() {
        XCTAssertEqual(Band.cm33.adif, "33cm")
        XCTAssertEqual(Band.cm23.adif, "23cm")
        XCTAssertEqual(Band.from(freqKHz: 902_000), .cm33)
        XCTAssertEqual(Band.from(freqKHz: 928_000), .cm33)
        XCTAssertNil(Band.from(freqKHz: 928_001))
        XCTAssertEqual(Band.from(freqKHz: 1_240_000), .cm23)
        XCTAssertEqual(Band.from(freqKHz: 1_300_000), .cm23)
        XCTAssertNil(Band.from(freqKHz: 1_300_001))
        XCTAssertEqual(Band.cm33.defaultFreqKHz, 902_100, "ARRL: 902.100 weak signal calling")
        XCTAssertEqual(Band.cm23.defaultFreqKHz, 1_296_100, "ARRL: CW, SSB calling frequency 1296.100")
        XCTAssertEqual(Band.allCases.count, 16)
    }

    /// Cabrillo v3, "freq is frequency or band: … 50, 70, 144, 222, 432, 902,
    /// 1.2G …" (`docs/research/cabrillo_qso_templates.txt`). Below 50 MHz the
    /// column is kHz, so there is no designator.
    func testCabrilloDesignators() {
        let expected: [Band: String] = [.m6: "50", .m2: "144", .cm125: "222", .cm70: "432", .cm33: "902", .cm23: "1.2G"]
        for band in Band.allCases {
            XCTAssertEqual(band.cabrilloDesignator, expected[band], band.rawValue)
        }
    }
```

`Tests/Core/EntryCommandTests.swift` — add after `testParse222AliasFor125Meters()`:

```swift
    /// Nobody says "thirty-three centimeters" on the air either.
    func testParse902And1296Aliases() {
        XCTAssertEqual(EntryCommand.parse("902"), .band(.cm33))
        XCTAssertEqual(EntryCommand.parse("1296"), .band(.cm23))
        XCTAssertEqual(EntryCommand.parse("33CM"), .band(.cm33))
        XCTAssertEqual(EntryCommand.parse("23cm"), .band(.cm23))
        XCTAssertEqual(EntryCommand.parse("902.1"), .frequency(kHz: 902100))
        XCTAssertEqual(EntryCommand.parse("1296.1"), .frequency(kHz: 1296100))
        XCTAssertEqual(EntryCommand.parse("1296100"), .frequency(kHz: 1296100))
    }
```

`Tests/Core/PotaModeContestTests.swift` — replace

```swift
    func testAllFourteenBandsIncludingWARCAndSixty() throws {
        XCTAssertEqual(try pota.bands, Band.allCases,
                       "POTA is legal on every band the app knows, WARC and 60 m included")
    }
```
with
```swift
    /// docs.pota.app/docs/rules.html, Eligible QSOs: "All Bands and Modes
    /// available to the participants, based on their license class, may be used
    /// in Parks on the Air". POTA is not a list to keep up: it is the app's
    /// whole vocabulary, and these two tests go red the day that grows without it.
    func testEveryBandTheAppKnowsIncludingWARCAndSixty() throws {
        XCTAssertEqual(try pota.bands, Band.allCases,
                       "POTA: 'All Bands and Modes available to the participants…' — every band the app knows")
    }

    func testEveryCatalogModeIsOfferedForPOTA() throws {
        XCTAssertEqual(ModeCatalog.offered(classes: try pota.modeClasses, excluding: []), ModeCatalog.offered,
                       "POTA: 'All Bands and Modes available to the participants…' — every mode the app offers")
    }
```

`Tests/Core/N1MMContactBroadcastTests.swift` — in `testBandTokensAreTheLowerEdgeInMegahertz()` replace

```swift
            .m15: "21", .m12: "24", .m10: "28", .m6: "50", .m2: "144", .cm125: "222", .cm70: "420",
```
with
```swift
            .m15: "21", .m12: "24", .m10: "28", .m6: "50", .m2: "144", .cm125: "222", .cm70: "420",
            .cm33: "902", .cm23: "1240",
```

`Tests/Core/SpaceWeatherTests.swift:195` and `Tests/Core/SolarGeometryTests.swift:286` — in each, replace

```swift
        for band in [Band.m6, .m2, .cm125, .cm70] {
```
with
```swift
        for band in [Band.m6, .m2, .cm125, .cm70, .cm33, .cm23] {
```

- [ ] **Step 3: Run to see them fail**

Focused run with `-only-testing:QSOPartyLoggerTests/ModelTests`.
Expected: build error — `type 'Band' has no member 'cm33'`.

- [ ] **Step 4: Implement `Band`**

In `Sources/Core/Models/Band.swift`:

After `case cm70 = "70cm"` add:

```swift
    case cm33 = "33cm"
    case cm23 = "23cm"
```

In `edges`, after `(.cm70, 420000...450000),` add:

```swift
        (.cm33, 902000...928000),
        (.cm23, 1240000...1300000),
```

Replace the doc comment and the end of `defaultFreqKHz`:

```swift
    /// Fallback frequency for Cabrillo rows logged without CAT data. At VHF and
    /// up these are the weak-signal calling frequencies from the ARRL band plan
    /// (arrl.org/band-plan, read 2026-07-24): 50.095, 144.200, 222.100, 432.100.
```
with
```swift
    /// Fallback frequency for rows logged without CAT data. At VHF and up these
    /// are the weak-signal calling frequencies from the ARRL band plan
    /// (arrl.org/band-plan): 50.095, 144.200, 222.100, 432.100 (read
    /// 2026-07-24), 902.100 and 1296.100 (`docs/research/band_plan_sources.md`,
    /// Source 5). 33 cm has two regional options, 902.100 and 903.100; the
    /// first listed is taken.
```
and after `case .cm70: 432100` add:

```swift
        case .cm33: 902100
        case .cm23: 1296100
```

Before `var adif: String { rawValue }` add:

```swift
    /// The Cabrillo `freq` column at 50 MHz and up, where the specification
    /// gives a band designator and not kilohertz — "freq is frequency or band:
    /// … 50, 70, 144, 222, 432, 902, 1.2G …"
    /// (`docs/research/cabrillo_qso_templates.txt`). New York's own sample log
    /// carries rows on all six. `nil` below 50 MHz, where the column is kHz.
    var cabrilloDesignator: String? {
        switch self {
        case .m160, .m80, .m60, .m40, .m30, .m20, .m17, .m15, .m12, .m10: nil
        case .m6: "50"
        case .m2: "144"
        case .cm125: "222"
        case .cm70: "432"
        case .cm33: "902"
        case .cm23: "1.2G"
        }
    }
```

- [ ] **Step 5: The exhaustive switches, the aliases, POTA**

`Sources/Core/Models/SpaceWeather.swift` — replace `case .m6, .m2, .cm125, .cm70: .vhf` with `case .m6, .m2, .cm125, .cm70, .cm33, .cm23: .vhf`.

`Sources/Core/Models/SolarGeometry.swift` — replace `case .m6, .m2, .cm125, .cm70: (0.50, 0.50, 0.50)` with `case .m6, .m2, .cm125, .cm70, .cm33, .cm23: (0.50, 0.50, 0.50)`.

Build; if the compiler names any other non-exhaustive `switch` over `Band`, add the two cases to its VHF arm and list the file in the commit.

`Sources/Core/Engine/EntryCommand.swift` — replace

```swift
    /// Spoken band names that are not the ADIF band string. Only 1.25 m needs
    /// one: nobody says "one point two five meters" on the air, and "222" is
    /// otherwise read as 222 kHz and rejected. Bare band numbers deliberately
    /// do not work for the other bands — "160" stays an unparsed token,
    /// exactly as before.
    static let bandAliases: [String: Band] = ["222": .cm125]
```
with
```swift
    /// Spoken band names that are not the ADIF band string. 1.25 m, 33 cm and
    /// 23 cm need one: nobody says "one point two five meters" or "thirty-three
    /// centimeters" on the air, and "222" / "902" / "1296" are otherwise read
    /// as kHz and rejected. Bare band numbers deliberately do not work for the
    /// other bands — "160" stays an unparsed token, exactly as before.
    static let bandAliases: [String: Band] = ["222": .cm125, "902": .cm33, "1296": .cm23]
```

`Resources/Contests/pota.json` — replace line 11

```json
  "bands": ["160m", "80m", "60m", "40m", "30m", "20m", "17m", "15m", "12m", "10m", "6m", "2m", "1.25m", "70cm"],
```
with
```json
  "bands": ["160m", "80m", "60m", "40m", "30m", "20m", "17m", "15m", "12m", "10m", "6m", "2m", "1.25m", "70cm", "33cm", "23cm"],
```
(The order is `Band.allCases`' order; the test compares arrays.)

- [ ] **Step 6: Run the focused tests**

Focused run with `-only-testing:QSOPartyLoggerTests/ModelTests -only-testing:QSOPartyLoggerTests/EntryCommandTests -only-testing:QSOPartyLoggerTests/PotaModeContestTests -only-testing:QSOPartyLoggerTests/N1MMContactBroadcastTests -only-testing:QSOPartyLoggerTests/SpaceWeatherTests -only-testing:QSOPartyLoggerTests/SolarGeometryTests -only-testing:QSOPartyLoggerTests/EngineEquivalenceTests`.
Expected: `** TEST SUCCEEDED **` — including `testEveryPartyMatchesTheGoldenBreakdowns`, which is Task 1 paying off. `git status --short` must not list `engine-golden.json`.

- [ ] **Step 7: README**

In the keyboard-table row, change `` `40M`, `222`, `` to `` `40M`, `222`, `902`, `1296`, ``.

Append to the `### Modes and bands` list:

```markdown
- **33 cm and 23 cm** join 6 m, 2 m, 1.25 m and 70 cm — `33CM` or `902`, `23CM`
  or `1296`, `902.1`, `1296.1`. POTA takes every band and mode the app knows, as
  its rules say ("All Bands and Modes available to the participants…"), and a
  test keeps it that way. A log holding a 33 cm or 23 cm contact will not open
  in a build older than this one.
```

Set the test count to **3443** (+4).

- [ ] **Step 8: Full suite, then commit**

Gate, full suite. Expected: `Executed 3443 tests`, `** TEST SUCCEEDED **`.

```bash
git add Sources/Core/Models/Band.swift Sources/Core/Models/SpaceWeather.swift Sources/Core/Models/SolarGeometry.swift Sources/Core/Engine/EntryCommand.swift Resources/Contests/pota.json Tests/Core/ModelTests.swift Tests/Core/EntryCommandTests.swift Tests/Core/PotaModeContestTests.swift Tests/Core/N1MMContactBroadcastTests.swift Tests/Core/SpaceWeatherTests.swift Tests/Core/SolarGeometryTests.swift docs/research/band_plan_sources.md docs/research/pota/SOURCES.md docs/PROVENANCE.md README.md
```
```bash
git commit -F - <<'EOF'
bands: 33 cm and 23 cm — and POTA with them, as its rules and its test require

Band stopped at 70 cm, a known limitation recorded against New York,
Pennsylvania and Wisconsin. Edges are the ADIF 3.1.4 Band Enumeration's
(902–928, 1240–1300 MHz); default frequencies are the ARRL plan's
weak-signal calling frequencies (902.100, 1296.100); cabrilloDesignator
gives the Cabrillo column its band names at 50 MHz and up. POTA's rules
say "All Bands and Modes available to the participants", and
PotaModeContestTests already pins its bands to Band.allCases, so
pota.json moves here. No party's band list changes; the golden corpus is
untouched because its off-list pool is pinned.

Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>
EOF
```

---

### Task 6: Exports — Cabrillo band designators at VHF, ADIF submodes, one new fixture

**Files:**
- Modify: `Sources/Core/Export/CabrilloExporter.swift` (`qsoLine`)
- Modify: `Sources/Core/Export/AdifExporter.swift` (`record`, new `adifModeFields`)
- Modify: `Tests/Core/CabrilloExporterTests.swift`, `Tests/Core/AdifExporterTests.swift`, `Tests/Core/N1MMContactBroadcastTests.swift`
- Modify: `Tests/Core/ExportFixtures.swift`, `Tests/Core/ExportByteIdentityTests.swift`
- Create: `Tests/Fixtures/Exports/nyqp-inside-vhf-fm-digital.log`, `…/nyqp-inside-vhf-fm-digital.adi`
- Create: `docs/research/adif_314_modes.md`
- Modify: `docs/PROVENANCE.md`, `README.md`

- [ ] **Step 1: Bank the ADIF source (ground rule 10)**

Read `https://adif.org/314/ADIF_314.htm`, *Mode Enumeration* and *Submode Enumeration*. Expected: `FT8` is a Mode; `FT4` is a Submode of `MFSK`; `PSK31` is a Submode of `PSK`; `AM`, `FM`, `CW`, `RTTY`, `SSB` are Modes; `SSB`'s Submodes are `LSB, USB`.

Create `docs/research/adif_314_modes.md` (today's date for `<date>`):

```markdown
# ADIF 3.1.4 — modes and submodes the app writes

<https://adif.org/314/ADIF_314.htm>, *Mode Enumeration* and *Submode
Enumeration*, read <date>.

| App raw mode | ADIF `MODE` | ADIF `SUBMODE` | From the tables |
| --- | --- | --- | --- |
| `CW` | `CW` | — | Mode |
| `SSB`, `USB`, `LSB` | `SSB` | — (not written) | Mode; its Submodes are "LSB, USB" |
| `FM` | `FM` | — | Mode |
| `AM` | `AM` | — | Mode |
| `RTTY` | `RTTY` | — | Mode |
| `FT8` | `FT8` | — | Mode, "Franke-Taylor design, 8-FSK modulation" |
| `FT4` | `MFSK` | `FT4` | `FT4` is a Submode of `MFSK` |
| `PSK31` | `PSK` | `PSK31` | `PSK31` is a Submode of `PSK` |

The sideband is deliberately not written as a submode: the exporter has written
`MODE SSB` alone since the first release and every banked fixture depends on it.
A raw mode not in this table is written upper-cased as `MODE`, as before.
```

- [ ] **Step 2: Write the failing tests**

Append to `CabrilloExporterTests`:

```swift
    // MARK: VHF and up

    private func row(_ band: Band, _ rawMode: String, freq: Int?) -> QSO {
        let cls = ModeClass.classify(rawMode: rawMode)
        return QSO(timestampUTC: t, call: "W0BH", band: band, modeClass: cls, rawMode: rawMode,
                   freqKHz: freq, rstSent: cls.defaultRST, rstRcvd: cls.defaultRST, myLoc: "TX", theirLoc: "MRN")
    }

    /// Cabrillo v3: "freq is frequency or band: … 50, 70, 144, 222, 432, 902,
    /// 1.2G …" — and New York's own sample log carries a row on every one.
    func testVHFRowsCarryTheBandDesignator() throws {
        let contest = try PartyLowering.lower(ksqp)
        func line(_ q: QSO) -> String { CabrilloExporter.qsoLine(q, myCall: "KE5CW", contest: contest, side: "outside") }
        // The report column is left-aligned in three: "59 " — compare the
        // tracked `ksqp-outside-phone.log`.
        XCTAssertEqual(line(row(.m2, "FM", freq: 146_520)),
                       "QSO:   144 FM 2026-08-29 1432 KE5CW         59  TX     W0BH          59  MRN   ")
        XCTAssertTrue(line(row(.m6, "USB", freq: 50_125)).hasPrefix("QSO:    50 PH "))
        XCTAssertTrue(line(row(.cm125, "FM", freq: nil)).hasPrefix("QSO:   222 FM "))
        XCTAssertTrue(line(row(.cm70, "FM", freq: 446_000)).hasPrefix("QSO:   432 FM "))
        XCTAssertTrue(line(row(.cm33, "FM", freq: 927_500)).hasPrefix("QSO:   902 FM "))
        XCTAssertTrue(line(row(.cm23, "FM", freq: 1_294_500)).hasPrefix("QSO:  1.2G FM "))
    }

    func testHFRowsStillCarryKilohertz() throws {
        let contest = try PartyLowering.lower(ksqp)
        let line = CabrilloExporter.qsoLine(row(.m10, "FM", freq: 29_600), myCall: "KE5CW", contest: contest, side: "outside")
        XCTAssertTrue(line.hasPrefix("QSO: 29600 FM "), "below 50 MHz the column is the frequency")
    }
```

Append to `AdifExporterTests`, after `testSSBNormalization()`:

```swift
    /// ADIF 3.1.4: FT4 is a Submode of MFSK and PSK31 a Submode of PSK
    /// (`docs/research/adif_314_modes.md`). `MODE FT4` is not valid ADIF.
    func testFT4AndPSK31AreSubmodes() {
        XCTAssertEqual(AdifExporter.adifModeFields("FT4").mode, "MFSK")
        XCTAssertEqual(AdifExporter.adifModeFields("FT4").submode, "FT4")
        XCTAssertEqual(AdifExporter.adifModeFields("psk31").mode, "PSK")
        XCTAssertEqual(AdifExporter.adifModeFields("psk31").submode, "PSK31")
    }

    func testModesInTheirOwnRightCarryNoSubmode() {
        for raw in ["CW", "FM", "AM", "RTTY", "FT8"] {
            XCTAssertEqual(AdifExporter.adifModeFields(raw).mode, raw)
            XCTAssertNil(AdifExporter.adifModeFields(raw).submode, raw)
        }
        XCTAssertEqual(AdifExporter.adifModeFields("USB").mode, "SSB")
        XCTAssertNil(AdifExporter.adifModeFields("USB").submode, "the sideband has never been written; fixtures depend on it")
        XCTAssertEqual(AdifExporter.adifModeFields("OLIVIA").mode, "OLIVIA", "an unknown word goes out as it is, as before")
    }

    func testTheSpotFormsModeWordIsUnchanged() {
        XCTAssertEqual(AdifExporter.adifMode("FT4"), "FT4", "pota.app's spot form takes FT4 as a mode word")
    }
```

Append to `N1MMContactBroadcastTests` (RUMlogNG's feed; nothing in the exporter changes — this pins that it does not need to):

```swift
    /// Every raw mode but a bare "SSB" goes out upper-cased as it is — FM, AM
    /// and the digital sub-modes included.
    func testFMAndTheDigitalSubModesGoOutAsTheyAre() {
        XCTAssertEqual(N1MMContactBroadcast.mode(w0bh(freq: 146_520, rawMode: "FM", mode: .phone)), "FM")
        XCTAssertEqual(N1MMContactBroadcast.mode(w0bh(freq: 29_050, rawMode: "AM", mode: .phone)), "AM")
        XCTAssertEqual(N1MMContactBroadcast.mode(w0bh(freq: 14_074, rawMode: "FT8", mode: .digital)), "FT8")
        XCTAssertEqual(N1MMContactBroadcast.mode(w0bh(freq: 14_080, rawMode: "ft4", mode: .digital)), "FT4")
    }
```
(This one passes as written — it is a guard, not a red-first test. Say so in the commit body rather than pretending otherwise.)

- [ ] **Step 3: Run to see them fail**

Focused run with `-only-testing:QSOPartyLoggerTests/CabrilloExporterTests -only-testing:QSOPartyLoggerTests/AdifExporterTests`.
Expected: build error — `type 'AdifExporter' has no member 'adifModeFields'`.

- [ ] **Step 4: Implement**

`Sources/Core/Export/CabrilloExporter.swift` — in `qsoLine` replace

```swift
        let freq = String(q.freqKHz ?? q.band.defaultFreqKHz)
```
with
```swift
        // At 50 MHz and up the column is the band, not the frequency — the
        // Cabrillo specification's rule (`Band.cabrilloDesignator`).
        let freq = q.band.cabrilloDesignator ?? String(q.freqKHz ?? q.band.defaultFreqKHz)
```

`Sources/Core/Export/AdifExporter.swift` — in `record` replace

```swift
        r += field("mode", adifMode(q.rawMode))
```
with
```swift
        let mode = adifModeFields(q.rawMode)
        r += field("mode", mode.mode)
        r += field("submode", mode.submode ?? "")
```
and directly above `static func adifMode(_ rawMode: String) -> String {` add:

```swift
    /// A raw mode as ADIF 3.1.4 spells it: FT4 is a Submode of MFSK and PSK31 a
    /// Submode of PSK, where FT8, FM, AM, CW and RTTY are Modes in their own
    /// right (`docs/research/adif_314_modes.md`). The sideband is deliberately
    /// not written as a submode — it never has been, and the fixtures say so.
    static func adifModeFields(_ rawMode: String) -> (mode: String, submode: String?) {
        switch rawMode.uppercased() {
        case "FT4": return ("MFSK", "FT4")
        case "PSK31": return ("PSK", "PSK31")
        default: return (adifMode(rawMode), nil)
        }
    }

    /// The one-word mode — what pota.app's spot form is told (`SpotDraft`), and
    /// the `MODE` of every raw mode that is not a submode.
```

(`field(_:_:)` already returns `""` for an empty value, so no `submode` field is written for the other modes and every existing fixture stays byte-identical.)

- [ ] **Step 5: Run the focused tests**

Expected: `** TEST SUCCEEDED **`, `ExportByteIdentityTests` untouched so far.

- [ ] **Step 6: Add the fixture's log**

`Tests/Core/ExportFixtures.swift` — give `row` a raw-mode override. Replace

```swift
                    myPotaRefs: [String]? = nil, theirPotaRefs: [String]? = nil,
                    my: String, their: String, group: Int? = nil) -> QSO {
        let raw = mode == .phone ? "SSB" : mode == .cw ? "CW" : "RTTY"
```
with
```swift
                    myPotaRefs: [String]? = nil, theirPotaRefs: [String]? = nil,
                    my: String, their: String, group: Int? = nil, rawMode: String? = nil) -> QSO {
        let raw = rawMode ?? (mode == .phone ? "SSB" : mode == .cw ? "CW" : "RTTY")
```

and before `return out` add:

```swift
        // 12. NYQP, inside: FM at VHF and up, AM, and the digital sub-modes. New
        //     York is the sponsor whose own sample log carries FM rows on 902 and
        //     1.2G, and whose rules name the Cabrillo tokens "FM, PH, CW, RY, DG".
        do {
            let p = try party("nyqp"); let c = p.counties.map(\.abbr)
            var log = ContestLog(partyID: p.id, station: station { $0.stateProvince = "NY" }, myLocation: .inState(counties: [c[0]]))
            log.qsos = [
                row(1, call: "W2ABC", band: .m2, mode: .phone, freq: 146_550, my: c[0], their: c[3], rawMode: "FM"),
                row(2, call: "W2ABC", band: .cm70, mode: .phone, freq: 446_000, my: c[0], their: c[3], rawMode: "FM"),
                row(3, call: "K2XYZ", band: .cm33, mode: .phone, freq: nil, my: c[0], their: c[4], rawMode: "FM"),
                row(4, call: "K2XYZ", band: .cm23, mode: .phone, freq: 1_294_500, my: c[0], their: c[4], rawMode: "FM"),
                row(5, call: "K5TR", band: .m6, mode: .phone, freq: 50_125, my: c[0], their: "TX", rawMode: "USB"),
                row(6, call: "W3XYZ", band: .m10, mode: .phone, freq: 29_050, my: c[0], their: "PA", rawMode: "AM"),
                row(7, call: "VE3ABC", band: .m40, mode: .digital, freq: 7_085, my: c[0], their: "ON"),
                row(8, call: "K0AA", mode: .digital, freq: 14_074, my: c[0], their: "KS", rawMode: "FT8"),
                row(9, call: "N0XYZ", mode: .digital, freq: 14_080, my: c[0], their: "KS", rawMode: "FT4"),
                row(10, call: "W0BH", mode: .digital, freq: 14_070, my: c[0], their: "KS", rawMode: "PSK31"),
            ]
            out.append(Fixture(name: "nyqp-inside-vhf-fm-digital", party: p, log: log))
        }
```

`Tests/Core/ExportByteIdentityTests.swift` — in `testFixturesCoverEveryShape()` replace

```swift
            "ksqp-outside-phone",
        ])
```
with
```swift
            "ksqp-outside-phone", "nyqp-inside-vhf-fm-digital",
        ])
```

- [ ] **Step 7: Record the two new files — and only them**

Gate (ground rule 3), then:

```bash
set -o pipefail; TEST_RUNNER_QPL_RECORD_EXPORTS=1 xcodebuild test -project /Users/tom/AppDev/Apple/QSOPartyLogger/.claude/worktrees/fm-vhf-mode-band-coverage/QSOPartyLogger.xcodeproj -scheme QSOPartyLogger -destination 'platform=macOS' -only-testing:QSOPartyLoggerTests/ExportByteIdentityTests/testRecordFixturesWhenAsked 2>&1 | tee build-logs/record-exports.log | grep -E "QPL_RECORD_DIR=|\*\* TEST (SUCCEEDED|FAILED) \*\*"
```
Expected: a line `QPL_RECORD_DIR=/Users/tom/Library/Containers/org.b5n.QSOPartyLogger/Data/tmp/QPLRecord/Exports` and `** TEST SUCCEEDED **`.

Copy the two new files only:

```bash
cp /Users/tom/Library/Containers/org.b5n.QSOPartyLogger/Data/tmp/QPLRecord/Exports/nyqp-inside-vhf-fm-digital.log Tests/Fixtures/Exports/nyqp-inside-vhf-fm-digital.log
```
```bash
cp /Users/tom/Library/Containers/org.b5n.QSOPartyLogger/Data/tmp/QPLRecord/Exports/nyqp-inside-vhf-fm-digital.adi Tests/Fixtures/Exports/nyqp-inside-vhf-fm-digital.adi
```

Prove the other eleven did not move — for each existing fixture the recorded copy must equal the tracked one:

```bash
diff -rq /Users/tom/Library/Containers/org.b5n.QSOPartyLogger/Data/tmp/QPLRecord/Exports Tests/Fixtures/Exports
```
Expected: no output (every file identical, the two new ones included now that they are copied). Any `differ` line is a byte-identity regression: stop and find it before going on.

- [ ] **Step 8: Read the new fixture — verification is by log**

```bash
grep "^QSO:" Tests/Fixtures/Exports/nyqp-inside-vhf-fm-digital.log
```
Expected, in order, the frequency and mode columns: `144 FM`, `432 FM`, `902 FM`, `1.2G FM`, `50 PH`, `29050 PH`, `7085 RY`, `14074 DG`, `14080 DG`, `14070 DG`.

```bash
grep -o -E "<mode:[0-9]+>[A-Z0-9]+ (<submode:[0-9]+>[A-Z0-9]+ )?" Tests/Fixtures/Exports/nyqp-inside-vhf-fm-digital.adi
```
Expected: four `<mode:2>FM`, then `<mode:3>SSB`, `<mode:2>AM`, `<mode:4>RTTY`, `<mode:3>FT8`, `<mode:4>MFSK <submode:3>FT4`, `<mode:3>PSK <submode:5>PSK31`.

- [ ] **Step 9: Docs**

`xcodegen generate` (the fixture directory is a resource path; regenerating is harmless and keeps the project current).

In `docs/PROVENANCE.md`, after the bullet that begins `- Band edges and ADIF band strings:`, add:

```markdown
- Cabrillo's frequency column at 50 MHz and up is the band designator — `50`,
  `144`, `222`, `432`, `902`, `1.2G` — from the Cabrillo v3 QSO template ("freq is
  frequency or band", banked in
  [`research/cabrillo_qso_templates.txt`](research/cabrillo_qso_templates.txt)),
  which New York's own sample log confirms row for row. ADIF modes and submodes
  (FT4 under MFSK, PSK31 under PSK) are from the ADIF 3.1.4 enumerations, banked
  in [`research/adif_314_modes.md`](research/adif_314_modes.md).
```

Append to README's `### Modes and bands` list:

```markdown
- **Cabrillo at 50 MHz and up carries the band, not the frequency** — `50`,
  `144`, `222`, `432`, `902`, `1.2G` — which is the Cabrillo specification's rule
  and what New York's sample log shows. ADIF writes FT4 and PSK31 the way ADIF
  3.1.4 defines them, as submodes of MFSK and PSK.
```

Set the test count to **3449** (+6).

- [ ] **Step 10: Full suite, then commit**

Gate, full suite. Expected: `Executed 3449 tests`, `** TEST SUCCEEDED **`.

```bash
git add Sources/Core/Export/CabrilloExporter.swift Sources/Core/Export/AdifExporter.swift Tests/Core/CabrilloExporterTests.swift Tests/Core/AdifExporterTests.swift Tests/Core/N1MMContactBroadcastTests.swift Tests/Core/ExportFixtures.swift Tests/Core/ExportByteIdentityTests.swift Tests/Fixtures/Exports/nyqp-inside-vhf-fm-digital.log Tests/Fixtures/Exports/nyqp-inside-vhf-fm-digital.adi docs/research/adif_314_modes.md docs/PROVENANCE.md README.md QSOPartyLogger.xcodeproj/project.pbxproj
```
```bash
git commit -F - <<'EOF'
export: Cabrillo names the band at 50 MHz and up; ADIF writes FT4 and PSK31 as submodes

A 2 m row went out as "QSO: 146520 FM". The Cabrillo specification's freq
column is "frequency or band" and at VHF it is the band — 50, 144, 222,
432, 902, 1.2G — which New York's own sample log confirms row for row.
This changes 6 m rows for every party that has them, deliberately: HF
rows and all eleven existing fixtures are byte-identical, and one new
fixture pair pins the VHF rows, AM, and the digital sub-modes. ADIF
3.1.4 makes FT4 a submode of MFSK and PSK31 a submode of PSK; "MODE FT4"
would not have been valid ADIF. The RUMlogNG feed needed no change; one
guard test pins that FM, AM and the digital sub-modes go out as they are.

Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>
EOF
```

---

### Task 7: The band plan learns FM

**Files:**
- Modify: `Sources/Core/Models/BandPlan.swift`
- Modify: `Tests/Core/BandPlanTests.swift`
- Modify: `Sources/UI/MainView.swift` (`applyBandPlanMode`)
- Modify: `docs/research/band_plan_sources.md`, `docs/PROVENANCE.md`, `README.md`

- [ ] **Step 1: Bank the FM rows (ground rule 10)**

Read `https://www.arrl.org/band-plan`: *10 Meters*, *6 Meters*, *2 Meters*, *1.25 Meters*, *70 Centimeters*. In `docs/research/band_plan_sources.md`, insert the section below directly AFTER the "## Source 5" section and BEFORE "## Behaviour reference — N1MM Logger+" (sources together, the behaviour reference last). Use today's date for `<date>`, and correct any row the page words differently:

```markdown
## Source 6 — ARRL band plan, where FM begins, read <date>

<https://www.arrl.org/band-plan>. A second table beside the CW/phone crossovers:
the frequency on each band above which FM is the only phone mode the plan has a
use for. **The rule: the edge is the lower bound of the lowest repeater or FM row
above which the plan lists no CW, SSB, weak-signal, EME, beacon or satellite
row.** Rows quoted verbatim.

| Band | FM from | The row that sets the edge | The last non-FM row below it |
| --- | --- | --- | --- |
| 10 m | 29.520 | `"29.520-29.590 Repeater Inputs"` (then `"29.600 FM Simplex"`, `"29.610-29.700 Repeater Outputs"`) | `"29.300-29.510 Satellite Uplinks or Downlinks"` |
| 6 m | 51.120 | `"51.12-51.48 Repeater inputs (19 channels)"` (then simplex, repeater and test-pair rows to 53.98) | `"51.0-51.1 Pacific DX window"` |
| 2 m | 146.010 | `"146.01-146.37 Repeater inputs"` (then `"146.40-146.58 Simplex"`, `"146.52 National Simplex Calling Frequency"`, … `"147.60-147.99 Repeater inputs"`) | `"145.80-146.00 OSCAR subband"` |
| 1.25 m | 222.250 | `"222.25-223.38 FM repeater inputs only"` (then `"223.40-223.52 FM simplex"` … `"223.85-224.98 Repeater outputs only"`) | `"222.15-222.25 Local coordinator's option; weak signal, ACSB, repeater inputs, control"` |
| 70 cm | 442.000 | `"442.00-445.00 Repeater inputs and outputs (local option)"` (then `"446.00 National simplex frequency"`, `"447.00-450.00 Repeater inputs and outputs (local option)"`) | `"435.00-438.00 Satellite only (internationally)"` |

Why 2 m's edge is not 144.600: `"144.60-144.90 FM repeater inputs"` has
`"144.90-145.10 Weak signal and FM simplex"`, linear-translator and OSCAR rows
above it. The 6 m plan's radio-control spot frequencies (53.1–53.8) and the 70 cm
ATV row that spans 442 (`"438.00-444.00 ATV repeater input …"`) are not modes a
contest QSY selects and do not move an edge.

33 cm and 23 cm get no FM edge (Source 5). 1.25 m and 70 cm still have **no
CW/phone crossover** — the section above stands — so below their FM edge the app
leaves the mode alone: a QSY from 446.000 FM to 432.100 stays FM until the
operator types `SSB`.

Behaviour reference unchanged: the plan still never selects a digital mode
(N1MM, *Behaviour reference* below).
```

In `docs/PROVENANCE.md`, at the end of the bullet that begins `- Band plan (the CW→phone crossovers`, append:

```markdown
  Where FM begins on 10 m, 6 m, 2 m, 1.25 m and 70 cm is the ARRL band plan's,
  by one stated rule — Source 6 of the same file.
```

- [ ] **Step 2: Write the failing tests**

In `Tests/Core/BandPlanTests.swift`, replace these two tests

```swift
    /// "SSB" not "USB"/"LSB": the driver picks the sideband from the frequency.
    func testRawModeStrings() {
        XCTAssertEqual(BandPlan.rawMode(for: .cw), "CW")
        XCTAssertEqual(BandPlan.rawMode(for: .phone), "SSB")
        XCTAssertNil(BandPlan.rawMode(for: .digital))
    }

    /// Every raw mode the plan emits has to survive the round trip back
    /// through the classifier the log and the entry bar use.
    func testRawModesRoundTripThroughModeClass() throws {
        for mode in [ModeClass.cw, .phone] {
            let raw = try XCTUnwrap(BandPlan.rawMode(for: mode))
            XCTAssertEqual(ModeClass.classify(rawMode: raw), mode)
        }
    }
```
with
```swift
    /// "SSB" not "USB"/"LSB": `RadioController` picks the sideband from the
    /// frequency. Every raw mode the plan emits has to survive the round trip
    /// through the classifier the log and the entry bar use.
    func testEveryRawModeThePlanEmitsRoundTrips() {
        XCTAssertEqual(BandPlan.planRawMode(atKHz: 14_040), "CW")
        XCTAssertEqual(BandPlan.planRawMode(atKHz: 14_250), "SSB")
        XCTAssertEqual(BandPlan.planRawMode(atKHz: 146_520), "FM")
        XCTAssertEqual(ModeClass.classify(rawMode: "CW"), .cw)
        XCTAssertEqual(ModeClass.classify(rawMode: "SSB"), .phone)
        XCTAssertEqual(ModeClass.classify(rawMode: "FM"), .phone)
    }
```

In `testDriversAcceptTheBandPlansRawModes()` add as its last line:

```swift
        XCTAssertEqual(ElecraftProtocol.cmdSetMode(rawMode: "FM", frequencyHz: 146_520_000), "MD4;")
```

Append a new section to the class:

```swift
    // MARK: FM — docs/research/band_plan_sources.md, Source 6

    func testFMEdgeOnEveryBandThatHasOne() {
        let cases: [(band: String, fmStart: Double)] = [
            ("10m", 29_520), ("6m", 51_120), ("2m", 146_010), ("1.25m", 222_250), ("70cm", 442_000),
        ]
        for (band, fmStart) in cases {
            XCTAssertNotEqual(BandPlan.planRawMode(atKHz: fmStart - 1), "FM", "\(band): just below \(fmStart) is not FM")
            XCTAssertEqual(BandPlan.planRawMode(atKHz: fmStart), "FM", "\(band): the edge itself is FM")
            XCTAssertEqual(BandPlan.planRawMode(atKHz: fmStart + 1), "FM", "\(band): above \(fmStart) is FM")
        }
    }

    /// The frequencies sponsors actually suggest for FM: COQP 52.525 and
    /// 146.52, IAQP/SDQP 52.550 / 146.550 / 446.550, WIQP 223.520 and 446.025.
    func testTheSponsorsFMFrequenciesAreFM() {
        for kHz in [29_600.0, 52_525, 52_550, 146_520, 146_550, 147_555, 223_500, 223_520, 446_000, 446_025, 446_550] {
            XCTAssertEqual(BandPlan.planRawMode(atKHz: kHz), "FM", "\(kHz) kHz")
        }
    }

    func testBelowTheFMEdgeTheOldAnswersStand() {
        XCTAssertEqual(BandPlan.planRawMode(atKHz: 144_200), "SSB", "2 m SSB calling")
        XCTAssertEqual(BandPlan.planRawMode(atKHz: 144_650), "SSB", "144.60–144.90 is not the edge: weak-signal rows lie above it")
        XCTAssertEqual(BandPlan.planRawMode(atKHz: 50_125), "SSB")
        XCTAssertEqual(BandPlan.planRawMode(atKHz: 28_400), "SSB")
        XCTAssertNil(BandPlan.planRawMode(atKHz: 432_100), "70 cm still has no CW/phone crossover")
        XCTAssertNil(BandPlan.planRawMode(atKHz: 222_100), "nor has 1.25 m")
    }

    func testThirtyThreeAndTwentyThreeCentimetersHaveNoOpinion() {
        for kHz in [902_100.0, 927_500, 1_294_500, 1_296_100] {
            XCTAssertNil(BandPlan.planRawMode(atKHz: kHz), "\(kHz) kHz")
            XCTAssertNil(BandPlan.rawModeChange(toKHz: kHz, currentRawMode: "FM"))
        }
    }

    func testRawModeChangeTransitionTable() {
        let fm = 146_520.0, ssb = 14_250.0, cw = 14_040.0
        // Plan says FM
        XCTAssertNil(BandPlan.rawModeChange(toKHz: fm, currentRawMode: "FM"))
        for current in ["USB", "SSB", "AM", "CW", "RTTY", "FT8"] {
            XCTAssertEqual(BandPlan.rawModeChange(toKHz: fm, currentRawMode: current), "FM", current)
        }
        // Plan says SSB
        XCTAssertEqual(BandPlan.rawModeChange(toKHz: ssb, currentRawMode: "FM"), "SSB", "FM does not belong in an SSB segment")
        for current in ["USB", "LSB", "SSB", "AM"] {
            XCTAssertNil(BandPlan.rawModeChange(toKHz: ssb, currentRawMode: current), "\(current) is already right")
        }
        XCTAssertEqual(BandPlan.rawModeChange(toKHz: ssb, currentRawMode: "CW"), "SSB")
        XCTAssertEqual(BandPlan.rawModeChange(toKHz: ssb, currentRawMode: "RTTY"), "SSB", "RTTY does not belong in the phone segment")
        // Plan says CW
        XCTAssertNil(BandPlan.rawModeChange(toKHz: cw, currentRawMode: "CW"))
        XCTAssertNil(BandPlan.rawModeChange(toKHz: cw, currentRawMode: "RTTY"), "a digital operator is at home in the CW/data portion")
        XCTAssertNil(BandPlan.rawModeChange(toKHz: cw, currentRawMode: "FT8"))
        for current in ["USB", "FM", "AM"] {
            XCTAssertEqual(BandPlan.rawModeChange(toKHz: cw, currentRawMode: current), "CW", current)
        }
        // No opinion
        XCTAssertNil(BandPlan.rawModeChange(toKHz: 432_100, currentRawMode: "FM"), "stays FM until the operator says SSB")
        XCTAssertNil(BandPlan.rawModeChange(toKHz: 5_332, currentRawMode: "CW"))
    }

    /// The needed-mult chips ask the class-level question and the tune path the
    /// raw one. They read the same tables, so they cannot disagree.
    func testRawAndClassLevelAnswersNeverDisagree() {
        let currents = ["CW", "USB", "LSB", "AM", "FM", "RTTY", "FT8"]
        for kHz in stride(from: 1_800.0, through: 450_000.0, by: 37.0) {
            for current in currents {
                let cls = ModeClass.classify(rawMode: current)
                let byClass = BandPlan.modeChange(toKHz: kHz, currentMode: cls)
                let byRaw = BandPlan.rawModeChange(toKHz: kHz, currentRawMode: current)
                if let byClass {
                    XCTAssertEqual(byRaw.map(ModeClass.classify(rawMode:)), byClass, "\(kHz) kHz from \(current)")
                } else if let byRaw {
                    XCTAssertEqual(ModeClass.classify(rawMode: byRaw), cls,
                                   "\(kHz) kHz from \(current): a raw change with no class change stays inside the class (FM ⇄ SSB)")
                }
            }
        }
    }
```

`testNeverSelectsADigitalMode` is not edited — it must still pass as it stands.

- [ ] **Step 3: Run to see them fail**

Focused run with `-only-testing:QSOPartyLoggerTests/BandPlanTests`.
Expected: build error — `type 'BandPlan' has no member 'planRawMode'`.

- [ ] **Step 4: Implement**

In `Sources/Core/Models/BandPlan.swift`:

Directly after the closing `]` of `private static let plan`, add:

```swift
    /// Where FM begins — a separate fact from the CW/phone crossover. The edge
    /// is the lower bound of the lowest repeater or FM row of the ARRL band
    /// plan above which the plan lists no CW, SSB, weak-signal, EME, beacon or
    /// satellite row: above it FM is the only phone mode the plan has a use
    /// for. Rows banked in `docs/research/band_plan_sources.md`, Source 6.
    ///
    /// 2 m's edge is 146.010, not 144.600: "144.60-144.90 FM repeater inputs"
    /// has weak-signal, linear-translator and OSCAR rows above it. 33 cm and
    /// 23 cm have none — their plans interleave weak-signal, ATV and FM.
    private static let fmFrom: [Band: Double] = [
        .m10: 29_520,     // "29.520-29.590 Repeater Inputs", "29.600 FM Simplex"
        .m6: 51_120,      // "51.12-51.48 Repeater inputs (19 channels)"
        .m2: 146_010,     // "146.01-146.37 Repeater inputs", "146.52 National Simplex Calling Frequency"
        .cm125: 222_250,  // "222.25-223.38 FM repeater inputs only"
        .cm70: 442_000,   // "442.00-445.00 Repeater inputs and outputs", "446.00 National simplex frequency"
    ]

    /// The raw mode the plan expects at a frequency — "CW", "SSB" or "FM" — or
    /// `nil` where it has no opinion. "SSB" rather than USB/LSB on purpose:
    /// `RadioController` resolves the sideband against the freshest frequency
    /// it knows (`resolvedRawMode`), and a driver falls back to its own polled
    /// frequency if a bare "SSB" ever reaches it. Never a digital mode.
    static func planRawMode(atKHz kHz: Double) -> String? {
        guard let band = Band.from(freqKHz: Int(kHz.rounded())) else { return nil }
        if let fm = fmFrom[band], kHz >= fm { return "FM" }
        guard let edge = plan[band] else { return nil }
        switch edge {
        case .never: return "CW"
        case .from(let phoneStart): return kHz >= phoneStart ? "SSB" : "CW"
        }
    }
```

Replace the body of `radioMode(atKHz:)`:

```swift
        guard let band = Band.from(freqKHz: Int(kHz.rounded())),
              let edge = plan[band] else { return nil }
        switch edge {
        case .never: return .cw
        case .from(let phoneStart): return kHz >= phoneStart ? .phone : .cw
        }
```
with
```swift
        planRawMode(atKHz: kHz).map(ModeClass.classify(rawMode:))
```

Directly after `modeChange(toKHz:currentMode:)` add:

```swift
    /// The raw mode to command when QSYing to `kHz` while operating in
    /// `currentRawMode`, or `nil` to leave the radio alone — the tune path's
    /// question, where `modeChange` is the needed-mult chips'. Both read the
    /// same tables.
    ///
    /// Into an FM segment: FM, unless it already is. Into an SSB segment: a
    /// phone mode that is not FM is already right and is left alone (the
    /// operator's USB, LSB or AM); FM is not — it does not belong there. Into
    /// the CW portion: the class rules of `modeChange`, unchanged.
    static func rawModeChange(toKHz kHz: Double, currentRawMode: String) -> String? {
        guard let target = planRawMode(atKHz: kHz) else { return nil }
        let current = currentRawMode.uppercased()
        let currentClass = ModeClass.classify(rawMode: current)
        switch target {
        case "FM": return current == "FM" ? nil : "FM"
        case "SSB": return currentClass == .phone && current != "FM" ? nil : "SSB"
        default: return currentClass == .phone ? "CW" : nil
        }
    }
```

Delete `rawMode(for:)` and its doc comment (the tune path no longer asks a class for a string):

```swift
    /// The raw mode string the radio drivers and the manual mode picker both
    /// understand. "SSB" rather than USB/LSB on purpose — `RadioController`
    /// resolves the sideband against the freshest frequency it knows,
    /// commanded or polled (`resolvedRawMode`), and a driver falls back to
    /// its own polled frequency if a bare "SSB" ever reaches it.
    static func rawMode(for mode: ModeClass) -> String? {
        switch mode {
        case .cw: "CW"
        case .phone: "SSB"
        case .digital: nil  // the band plan never selects a digital mode
        }
    }
```

In the type's opening doc comment, under "A band is absent when no defensible CW/phone boundary exists" there are three bullets (60 m; 1.25 m and 70 cm; 33 cm and 23 cm). Replace only the `**1.25 m, 70 cm**` bullet, so it reads:

```swift
    /// - **1.25 m, 70 cm** — all-mode allocations whose plans are organised by
    ///   activity (EME, beacons, repeater pairs, FM simplex), not by a single
    ///   CW→phone split. They do have an FM edge (`fmFrom`); below it the plan
    ///   has no opinion.
```

`Sources/UI/MainView.swift` — replace the whole of `applyBandPlanMode(kHz:)`'s body

```swift
        guard settings.followBandPlan,
              let target = BandPlan.modeChange(toKHz: kHz, currentMode: currentModeClass),
              party?.allowedModeClasses.contains(target) ?? true,
              let rawMode = BandPlan.rawMode(for: target)
        else { return }
        if radio.isConnected {
            radio.setMode(rawMode: rawMode)
        } else {
            manualRawMode = ModeCatalog.pickerToken(for: rawMode)
        }
```
with
```swift
        guard settings.followBandPlan,
              let rawMode = BandPlan.rawModeChange(toKHz: kHz, currentRawMode: currentRawMode),
              party?.allowedModeClasses.contains(ModeClass.classify(rawMode: rawMode)) ?? true
        else { return }
        if radio.isConnected {
            radio.setMode(rawMode: rawMode)
        } else {
            manualRawMode = ModeCatalog.pickerToken(for: rawMode)
        }
```
and in that function's doc comment change "Put the radio in the mode the band plan expects at a frequency." to "Put the radio in the mode the band plan expects at a frequency — CW, SSB or FM."

- [ ] **Step 5: Run the focused tests**

Focused run with `-only-testing:QSOPartyLoggerTests/BandPlanTests -only-testing:QSOPartyLoggerTests/NeededMultTests`.
Expected: `** TEST SUCCEEDED **` — every pre-existing `BandPlanTests` assertion included (`radioMode(atKHz: 432100)` and `222100` are still `nil`).

```bash
grep -rn "BandPlan.rawMode(for" Sources Tests
```
Expected: no output.

- [ ] **Step 6: README**

Replace the README bullet that begins `- **Band-plan-aware mode switching**:` through its last line `**Follow band plan on QSY** to disable.` with:

```markdown
- **Band-plan-aware mode switching**: tune into the phone segment and the radio
  goes to SSB — the band's conventional sideband, LSB below 10 MHz and USB
  above, USB on 60 m (IARU Region 2 convention) — into the CW segment and it
  goes to CW, and into the FM part of 10 m, 6 m, 2 m, 1.25 m or 70 cm (146.52,
  446.0) and it goes to **FM**; leave FM for 144.200 and it goes back to SSB. It
  only fires when *the app* moves you, so your own VFO knob never changes mode
  mid-QSO. Crossovers come from 47 CFR §97.305(c); where FM begins is the ARRL
  band plan's. 1.25 m and 70 cm have no CW/phone crossover, so below their FM
  edge the mode is left alone. Untick **Follow band plan on QSY** to disable.
```

Set the test count to **3454** (+5: seven added, two removed).

- [ ] **Step 7: Full suite, then commit**

Gate, full suite. Expected: `Executed 3454 tests`, `** TEST SUCCEEDED **`.

```bash
git add Sources/Core/Models/BandPlan.swift Tests/Core/BandPlanTests.swift Sources/UI/MainView.swift docs/research/band_plan_sources.md docs/PROVENANCE.md README.md
```
```bash
git commit -F - <<'EOF'
band plan: 146.52 is FM — the plan learns where FM begins

An app-initiated QSY to 146.520 put a connected radio in USB, because
the plan knew only "phone from 144.1"; and from FM, a QSY to 14.250
left it in FM, because FM counted as "already phone". A second table
beside the CW/phone edges holds where FM begins on 10 m, 6 m, 2 m,
1.25 m and 70 cm, by one rule read off the ARRL band plan: the lowest
repeater or FM row above which the plan lists no CW, SSB, weak-signal or
satellite row. The tune path asks a raw-mode question now; the
needed-mult chips keep the class-level one, and a test sweeps the
spectrum to prove the two cannot disagree. 1.25 m and 70 cm still have
no CW/phone crossover.

Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>
EOF
```

---

### Task 8: `excludedModes` — a sponsor's barred raw mode, enforced and honoured

Inert in this phase: no bundled file sets the key, so the golden test must pass with no re-record. That is the proof.

**Files:**
- Modify: `Sources/Core/Parties/PartyDefinition.swift`
- Modify: `Sources/Core/Contests/ContestDefinition.swift`, `Sources/Core/Contests/PartyLowering.swift`
- Modify: `Sources/Core/Engine/ScoreEngine+Contest.swift` (`classify`)
- Modify: `Sources/Core/Models/ModeCatalog.swift`
- Modify: `Sources/UI/MainView.swift`, `Sources/UI/RadioBar.swift`
- Modify: `Tests/Core/ModeCatalogTests.swift`, `Tests/Core/ContestScoreEngineTests.swift`, `Tests/Core/PartyLoweringTests.swift`, `Tests/Core/ContestDefinitionTests.swift`, `Tests/Core/PotaModeContestTests.swift`
- Modify: `README.md`

- [ ] **Step 1: Write the failing tests**

Append to `ModeCatalogTests`:

```swift
    // MARK: A sponsor's barred modes

    private func party(excludedModes: String?) throws -> PartyDefinition {
        let key = excludedModes.map { ",\"excludedModes\":\($0)" } ?? ""
        let json = """
        {"schemaVersion":1,"id":"xmt","name":"Excluded Modes Test","cabrilloContest":"XMT",
        "homeState":"KS","countyAbbrLength":3,
        "validBands":["40m","20m"],
        "points":{"phone":1,"cw":1,"digital":1},"dupeScope":"bandMode"\(key),
        "multipliers":{
          "inState":{"classes":["county"],"homeStateCountsViaCounty":false,"countScope":"once"},
          "outState":{"classes":["county"],"homeStateCountsViaCounty":false,"countScope":"once"}},
        "bonuses":[],
        "counties":[{"abbr":"ALL","name":"Allen"},{"abbr":"BAR","name":"Barton"}]}
        """
        return try PartyCatalog.decode(Data(json.utf8))
    }

    /// Additive (Article 4): an absent key bars nothing, so every existing file
    /// behaves exactly as it did.
    func testAnAbsentKeyBarsNothing() throws {
        let p = try party(excludedModes: nil)
        XCTAssertEqual(p.excludedRawModes, [])
        XCTAssertEqual(ModeCatalog.offered(for: p), ModeCatalog.offered)
    }

    func testABarredModeLeavesThePartysPickers() throws {
        let p = try party(excludedModes: "[\"FT8\",\"FT4\"]")
        XCTAssertEqual(p.excludedRawModes, ["FT8", "FT4"])
        XCTAssertEqual(ModeCatalog.offered(for: p), ["CW", "SSB", "FM", "AM", "RTTY", "PSK31"])
        XCTAssertEqual(ModeCatalog.digitalMode(chosen: "FT8", offered: ModeCatalog.offered(for: p)), "RTTY",
                       "a digital mode chosen in another contest does not follow the operator into this one")
    }

    /// One rule for the typed path: a mode is accepted exactly when the
    /// contest's pickers would offer it — its class is run, and its sponsor
    /// does not bar it. (Found in review of Task 2: a guard that consulted
    /// `excludedModes` alone would still let `FT8` into Colorado, which bars
    /// digital by class and so names no mode to exclude.)
    func testATypedModeIsAcceptedExactlyWhenThePickerWouldOfferIt() throws {
        let barred = try party(excludedModes: "[\"FT8\",\"FT4\"]")
        XCTAssertFalse(ModeCatalog.isOffered("ft8", for: barred), "barred by name, case-blind")
        XCTAssertTrue(ModeCatalog.isOffered("RTTY", for: barred))
        XCTAssertTrue(ModeCatalog.isOffered("USB", for: barred), "USB and LSB stand or fall with SSB")
        let coqp = try XCTUnwrap(PartyCatalog.party(id: "coqp"))
        XCTAssertFalse(ModeCatalog.isOffered("RTTY", for: coqp), "COQP: 'Digital modes are not permitted.' — barred by class")
        XCTAssertTrue(ModeCatalog.isOffered("FM", for: coqp), "COQP: 'CW and Phone (SSB, AM, FM)'")
        XCTAssertTrue(ModeCatalog.isOffered("FT8", for: nil), "POTA and the general contests: everything")
        XCTAssertEqual(ModeCatalog.refusal(of: "ft8", contestName: "Idaho QSO Party"), "FT8 not valid for Idaho QSO Party")
    }
```

Append to `ContestScoreEngineTests`, directly after `testRawModesRefineAClass()`:

```swift
    /// The mirror of `allowedRawModes`: a sponsor's "no FT8" is a deny-list, and
    /// a barred row is an invalid-mode row like any other — ILQP, "FT4 and FT8
    /// contacts will receive no contact credit."
    func testABarredRawModeIsAnInvalidModeRow() throws {
        let c = try contest(modeClasses: [.digital], excludedRawModes: ["FT8", "FT4"])
        let s = ScoreEngine.score(log: log(c, rows: [
            row("W1AW", mode: .digital, raw: "RTTY"), row("W2AA", mode: .digital, raw: "ft8"), row("W3AA", mode: .digital, raw: "FT4"),
        ]), contest: c)
        XCTAssertEqual(s.validQSOs, 1); XCTAssertEqual(s.invalidModeCount, 2)
    }

    func testAnEmptyDenyListVoidsNothing() throws {
        let c = try contest(modeClasses: [.digital])
        XCTAssertEqual(c.excludedRawModes, [])
        let s = ScoreEngine.score(log: log(c, rows: [row("W1AW", mode: .digital, raw: "FT8")]), contest: c)
        XCTAssertEqual(s.validQSOs, 1); XCTAssertEqual(s.invalidModeCount, 0)
    }
```
and give that file's `contest(…)` helper the parameter — replace

```swift
                 allowedRawModes: [String]? = nil, tokenSets: [TokenSet] = []) throws -> ContestDefinition {
        let c = ContestDefinition(
            id: "t", name: "T", family: .dx, bands: [.m20, .m40], modeClasses: modeClasses, allowedRawModes: allowedRawModes,
            tokenSets: tokenSets, sides: sides, exchange: exchange, multipliers: multipliers, points: points, dupe: dupe,
```
with
```swift
                 allowedRawModes: [String]? = nil, excludedRawModes: [String] = [],
                 tokenSets: [TokenSet] = []) throws -> ContestDefinition {
        let c = ContestDefinition(
            id: "t", name: "T", family: .dx, bands: [.m20, .m40], modeClasses: modeClasses, allowedRawModes: allowedRawModes,
            excludedRawModes: excludedRawModes,
            tokenSets: tokenSets, sides: sides, exchange: exchange, multipliers: multipliers, points: points, dupe: dupe,
```

Append to `PartyLoweringTests`:

```swift
    /// No bundled party bars a raw mode yet — each one that does gets its own
    /// commit with its sponsor's sentence — so lowering carries an empty list
    /// for all of them, and the golden corpus cannot notice the field.
    func testNoBundledPartyBarsARawModeYet() throws {
        for p in PartyCatalog.loadBundled() {
            XCTAssertEqual(p.excludedRawModes, [], p.id)
            XCTAssertEqual(try PartyLowering.lower(p).excludedRawModes, [], p.id)
        }
    }
```

`Tests/Core/ContestDefinitionTests.swift` — in **both** field-by-field copies (`testOwnTokenSetShadowsABuiltIn` and the Tennessee `bad` contest), add the new field on the line after `allowedRawModes:` so "every other field copied" stays true:

```swift
            allowedRawModes: f.allowedRawModes, excludedRawModes: f.excludedRawModes,
```
and
```swift
            allowedRawModes: tn.allowedRawModes, excludedRawModes: tn.excludedRawModes, tokenSets: tn.tokenSets, sides: tn.sides, exchange: tn.exchange,
```

`Tests/Core/PotaModeContestTests.swift` — in `testEveryCatalogModeIsOfferedForPOTA()` replace `excluding: []` with `excluding: try pota.excludedRawModes`.

- [ ] **Step 2: Run to see them fail**

Focused run with `-only-testing:QSOPartyLoggerTests/ModeCatalogTests`.
Expected: build error — `value of type 'PartyDefinition' has no member 'excludedRawModes'`.

- [ ] **Step 3: The schema**

`Sources/Core/Parties/PartyDefinition.swift` — directly after

```swift
    var allowedModeClasses: [ModeClass] { allowedModeClassesRaw ?? ModeClass.allCases }
    private let allowedModeClassesRaw: [ModeClass]?
```
add
```swift

    /// Raw modes the sponsor bars in so many words while admitting their class
    /// — OKQP, "Just to be clear, no FT8 or FT4"; ILQP, "FT4 and FT8 contacts
    /// will receive no contact credit." Rows in them are invalid, exactly like
    /// rows in a class the party does not run, and the pickers do not offer
    /// them. Only a sentence that bars a mode belongs here: a condition ("must
    /// carry the full exchange") bars nothing. Absent = nothing barred.
    var excludedRawModes: [String] { excludedRawModesRaw ?? [] }
    private let excludedRawModesRaw: [String]?
```
and in `CodingKeys`, after `case allowedModeClassesRaw = "allowedModes"`, add:

```swift
        case excludedRawModesRaw = "excludedModes"
```

`Sources/Core/Contests/ContestDefinition.swift` — after

```swift
    let allowedRawModes: [String]?
```
add
```swift
    /// The mirror image: concrete modes that do **not** count though their
    /// class does — a sponsor's "no FT8". A deny-list because that is the shape
    /// of the sponsors' sentences, and because an allow-list would have to name
    /// every raw word a log can hold (`USB`, `LSB`, `PH`…) and would silently
    /// void the ones it forgot. Empty = nothing barred.
    let excludedRawModes: [String]
```
In `init(…)` replace `allowedRawModes: [String]? = nil, tokenSets: [TokenSet] = [],` with `allowedRawModes: [String]? = nil, excludedRawModes: [String] = [], tokenSets: [TokenSet] = [],` and after `self.allowedRawModes = allowedRawModes` add `self.excludedRawModes = excludedRawModes`.
In `CodingKeys` replace `bands, modeClasses, allowedRawModes` with `bands, modeClasses, allowedRawModes, excludedRawModes`.
In `init(from:)` after the `allowedRawModes:` line add:

```swift
            excludedRawModes: try c.decodeIfPresent([String].self, forKey: .excludedRawModes) ?? [],
```

`Sources/Core/Contests/PartyLowering.swift` — replace

```swift
            schedule: p.schedule, bands: p.validBands, modeClasses: p.allowedModeClasses,
```
with
```swift
            schedule: p.schedule, bands: p.validBands, modeClasses: p.allowedModeClasses,
            excludedRawModes: p.excludedRawModes,
```

- [ ] **Step 4: The engine**

`Sources/Core/Engine/ScoreEngine+Contest.swift`, in `classify` — replace

```swift
        let rawModes = contest.allowedRawModes.map { Set($0.map { $0.uppercased() }) }
        let inAllowedMode = rows.filter {
            allowedModes.contains($0.modeClass) && (rawModes?.contains($0.rawMode.uppercased()) ?? true)
        }
```
with
```swift
        let rawModes = contest.allowedRawModes.map { Set($0.map { $0.uppercased() }) }
        // …and neither is a raw mode the sponsor bars inside a class it runs
        // (ILQP: "FT4 and FT8 contacts will receive no contact credit").
        let barredModes = Set(contest.excludedRawModes.map { $0.uppercased() })
        let inAllowedMode = rows.filter {
            allowedModes.contains($0.modeClass)
                && (rawModes?.contains($0.rawMode.uppercased()) ?? true)
                && !barredModes.contains($0.rawMode.uppercased())
        }
```

- [ ] **Step 5: The catalog honours it**

`Sources/Core/Models/ModeCatalog.swift` — in `offered(for:)` replace `excluding: []` with `excluding: party?.excludedRawModes ?? []`, and append inside the enum:

```swift
    // MARK: A typed mode the contest does not offer

    /// Whether a typed mode is one the contest's pickers would offer: its class
    /// is run and its sponsor does not bar it. One rule for both, because the
    /// operator's question is the same — "can I log this here?" — and because a
    /// party that bars a whole class (Colorado: "Digital modes are not
    /// permitted") names no mode to exclude. USB and LSB stand or fall with SSB.
    static func isOffered(_ rawMode: String, for party: PartyDefinition?) -> Bool {
        offered(for: party).contains(pickerToken(for: rawMode))
    }

    /// What the radio bar says when a typed mode is refused — the same words,
    /// in the same place, as its "not valid" note for a band.
    static func refusal(of rawMode: String, contestName: String) -> String {
        "\(rawMode.uppercased()) not valid for \(contestName)"
    }
```

- [ ] **Step 6: A typed barred mode is refused, inline**

`Sources/UI/MainView.swift` — after the `manualRawMode` declaration add:

```swift
    /// A typed mode this contest does not offer, refused — named inline by the
    /// Mode control until the next typed command.
    @State private var refusedMode: String?
```

In `execute(_:)`, make `refusedMode = nil` the first statement of the function (above `switch command {`), and replace the `.mode` case's first two statements (as Task 3's review fixes left them)

```swift
            let logged = ModeCatalog.loggedMode(forTyped: mode, digitalInForce: digitalModeInForce)
            if ModeClass.classify(rawMode: logged) == .digital { radio.digitalRawMode = logged }
```
with
```swift
            let logged = ModeCatalog.loggedMode(forTyped: mode, digitalInForce: digitalModeInForce)
            // Accepted exactly when the Mode picker would offer it: the contest
            // runs its class and its sponsor does not bar it. The radio's own
            // knob is still there for operating outside the contest on purpose.
            guard ModeCatalog.isOffered(logged, for: party) else {
                refusedMode = logged
                return
            }
            if ModeClass.classify(rawMode: logged) == .digital { radio.digitalRawMode = logged }
```

This is a deliberate behaviour change beyond barred modes, flagged to Tom on 2026-09-19: a typed mode whose *class* the contest does not run (`RTTY` in Colorado, `USB` in NAQP CW) used to be applied — leaving the manual Mode picker on a value it has no tag for, and logging rows the engine voids. It is now refused with the same inline note.

In the `radioBar` property replace `loggedRawMode: currentRawMode` with:

```swift
            loggedRawMode: currentRawMode,
            modeNotice: refusedMode.map { ModeCatalog.refusal(of: $0, contestName: party?.name ?? "this contest") }
```

`Sources/UI/RadioBar.swift` — after `let loggedRawMode: String` add:

```swift
    /// A refused typed mode, in words — shown beside the Mode control. Inline,
    /// never a modal.
    let modeNotice: String?
```
and in `body`, directly after the block

```swift
            if radio.radioState == nil {
                bandGroup
                modeGroup
            }
```
add
```swift
            if let modeNotice {
                Label(modeNotice, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize()
            }
```

- [ ] **Step 7: Run the focused tests — and the golden proof**

Focused run with `-only-testing:QSOPartyLoggerTests/ModeCatalogTests -only-testing:QSOPartyLoggerTests/ContestScoreEngineTests -only-testing:QSOPartyLoggerTests/PartyLoweringTests -only-testing:QSOPartyLoggerTests/ContestDefinitionTests -only-testing:QSOPartyLoggerTests/PotaModeContestTests -only-testing:QSOPartyLoggerTests/EngineEquivalenceTests -only-testing:QSOPartyLoggerTests/ExportByteIdentityTests`.
Expected: `** TEST SUCCEEDED **`. `testEveryPartyMatchesTheGoldenBreakdowns` passing with `git status --short` showing no `engine-golden.json` **is** the proof that the engine change is inert until a sponsor's sentence switches it on.

- [ ] **Step 8: README**

Append to the `### Modes and bands` list:

```markdown
- **A mode the sponsor bars is not offered, and earns nothing.** A party file can
  name the raw modes its rules rule out — `"excludedModes": ["FT8", "FT4"]` for
  a sponsor that says "no FT8 or FT4". The pickers leave them out, a typed `FT8`
  is refused with a note by the Mode control, and a row in a barred mode is an
  invalid-mode row — no points, no multipliers — exactly like a row in a mode
  class the contest does not run. The typed path follows one rule for both: a
  mode is accepted exactly when the Mode picker would offer it, so `RTTY` in a
  party with no digital class is refused with the same note, where it used to
  be applied and logged as rows worth nothing. The radio's own mode knob is
  still there for operating outside the contest on purpose.
```

In `## Adding a party without writing code`, immediately before the paragraph that begins `One field is worth calling out because **every part of it is required, on`, insert:

```markdown
`excludedModes` names raw modes the sponsor bars *in so many words* while
admitting their class — `"excludedModes": ["FT8", "FT4"]` where the rules say
"no FT8 or FT4". Rows in them score nothing and the pickers do not offer them.
Leave it out unless a sentence bars the mode: a condition such as "digital modes
must carry the full exchange" bars nothing, and neither does a list that merely
says "SSB" where another sponsor says "phone".

```

Set the test count to **3462** (+6).

- [ ] **Step 9: Full suite, then commit**

Gate, full suite. Expected: `Executed 3462 tests`, `** TEST SUCCEEDED **`.

```bash
git add Sources/Core/Parties/PartyDefinition.swift Sources/Core/Contests/ContestDefinition.swift Sources/Core/Contests/PartyLowering.swift "Sources/Core/Engine/ScoreEngine+Contest.swift" Sources/Core/Models/ModeCatalog.swift Sources/UI/MainView.swift Sources/UI/RadioBar.swift Tests/Core/ModeCatalogTests.swift Tests/Core/ContestScoreEngineTests.swift Tests/Core/PartyLoweringTests.swift Tests/Core/ContestDefinitionTests.swift Tests/Core/PotaModeContestTests.swift README.md
```
```bash
git commit -F - <<'EOF'
schema: excludedModes — a raw mode the sponsor bars is not offered and earns nothing

Ten bundled sponsors admit digital and bar FT8/FT4 in words ("FT4 and
FT8 contacts will receive no contact credit", "Just to be clear, no FT8
or FT4"). That was invisible while the app could not log FT8 at all.
The model already had allowedRawModes and the engine already voided a row
outside it; excludedRawModes is the mirror image — a deny-list, the shape
of the sponsors' own sentences — and joins that one test. The pickers
leave a barred mode out, and the typed path follows one rule: a mode is
accepted exactly when the picker would offer it, so a class the contest
does not run (RTTY in Colorado) is refused inline too, where it used to
be applied and logged as rows the engine voids. Additive: no
bundled file sets the key, so nothing scores differently and the golden
corpus passes with no re-record. Each party gets its own commit, with
its sponsor's sentence, in Phase B.

Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>
EOF
```

---

### Task 9: Close out Phase A

**Files:** none changed unless a check fails.

- [ ] **Step 1: The tree is what the commits say**

```bash
xcodegen generate
```
```bash
git status --short
```
Expected: no output. If `project.pbxproj` shows as modified, an earlier commit missed a regeneration: commit it alone as `project: regenerated` and say which task missed it.

- [ ] **Step 2: Nothing left behind**

```bash
grep -rn -e "rawModes(for" -e "manualToken" -e "BandPlan.rawMode(for" Sources Tests
```
Expected: no output.

```bash
git diff df83d60 --stat -- Tests/Fixtures/Equivalence/engine-golden.json Resources/Parties
```
Expected: no output — Phase A touched no party file and did not re-record the golden corpus.

- [ ] **Step 3: One clean full run, from a clean build, for warnings**

Incremental logs omit warnings for files they did not recompile. Gate, then:

```bash
set -o pipefail; xcodebuild clean test -project /Users/tom/AppDev/Apple/QSOPartyLogger/.claude/worktrees/fm-vhf-mode-band-coverage/QSOPartyLogger.xcodeproj -scheme QSOPartyLogger -destination 'platform=macOS' 2>&1 | tee build-logs/phase-a-final.log | grep -E "warning:|error:|Test Case .* failed|Executed [0-9]+ tests|\*\* TEST (SUCCEEDED|FAILED) \*\*"
```
Expected: `Executed 3464 tests, with 0 failures`, `** TEST SUCCEEDED **`, and no `warning:` line naming a file this plan touched (attribute any warning with `git log -1 --format=%h -- <file>`, not by diffing logs).

- [ ] **Step 4: Report, with what only Tom's eyes can check**

Report the command and its summary lines, the eight commits (`git log --oneline df83d60..HEAD`), and this list — the tests cannot see a screen:

1. The Mode picker at 84 pt shows `PSK31` without truncation.
2. Edit Contact on a `USB` row shows `USB` selected, not a blank control.
3. With a radio connected in data mode, the bar reads `RTTY`; after typing `FT8` it reads `FT8`.
4. The refusal note (type `RTTY` in a party with no digital class, e.g. Colorado) sits beside the Mode control and does not push the bar onto a third row at the 560 pt minimum width.
5. The band map on 23 cm: its ruler labels are the first with seven digits (`1240000`–`1300000`) in a 46 pt ruler — do they fit? And the span menu's "All" (10 000 kHz) does not show all of 33 cm or 23 cm, as it already does not for 70 cm.
6. With two contest tabs open on one radio, typing `FT8` in one changes the mode shown in both — by design (the digital mode belongs to the station).

Then use superpowers:finishing-a-development-branch. Do not merge, tag or build a release without Tom's word; do not rebuild any copy of the app that is running.
