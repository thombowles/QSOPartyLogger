# Mode and band coverage — FM, the common modes, VHF/UHF end to end — design

**Date:** 2026-09-19
**Status:** design approved by the operator (KE5CW) in session, 2026-09-19; this written spec awaits his review
**Kind:** app vocabulary (party-free commits) + one additive schema field (Article 4) + a per-party conformance sweep (Articles 9, 15–20) + one provenance-gated radio commit (Article 12) + docs (Article 6)
**Branch / worktree:** `worktree-fm-vhf-mode-band-coverage` at `.claude/worktrees/fm-vhf-mode-band-coverage`

## Why

Asked 2026-09-19:

> Add FM Mode support, and also make sure it supports 2m and 70cm bands

and, on seeing the first narrow design:

> Make sure this is a holistic improvement for any associated contests. All modes
> and bands that the contest supports should be added, so add support for all the
> most common ones.

Not time-critical: it is not needed for the Texas QSO Party running the same
weekend.

### What already works

`Band` has had 2 m, 1.25 m and 70 cm since 2026-07-24 — edges, band map, ADIF,
dupes, scoring. Of the 50 bundled parties, 26 list 2 m and 12 list 70 cm (POTA
lists both). FM already
classifies as phone (`ModeClass.classify`), the Elecraft driver sends `MD4`
(never to a KX2) and the Flex driver sends `FM`, Cabrillo writes `FM`, ADIF
writes `FM`, and `FM` is a typed entry-row command.

### What is broken or missing

| # | Gap | Where |
| --- | --- | --- |
| 1 | **No FM without CAT.** The Mode picker offers only CW / SSB / RTTY, and a typed `FM` with no radio connected is collapsed to SSB. An FM contact from a hand-held logs as SSB → Cabrillo `PH`. Edit QSO and Bulk Edit share the list, so it cannot be corrected afterwards. | `RadioBar.rawModes(for:)`, `MainView.manualToken(for:)` |
| 2 | **Same for AM and every digital sub-mode.** Anything digital is RTTY → Cabrillo `RY`, where an FT8 contact must be `DG`. | same |
| 3 | **Under CAT a radio only reports a generic data mode**, which the drivers map to `RTTY`. An FT8 contact typed in with the radio connected logs as RTTY. | `K3Mode.rawMode`, `FlexRadioDriver.appRawMode` |
| 4 | **Band-plan follow picks the wrong mode on FM frequencies.** An app-initiated QSY to 146.520 puts a connected radio in USB; from FM, a QSY to 14.250 leaves it in FM ("already phone"). | `BandPlan` |
| 5 | **Typed MHz fails at VHF and up.** `146.52` is read as 146 kHz and rejected; only `146520` works. | `EntryCommand.parse` |
| 6 | **Cabrillo frequency at VHF is off-spec.** The exporter writes kHz (`146520`); the banked Cabrillo spec says VHF rows carry a band designator. | `CabrilloExporter.qsoLine` |
| 7 | **`Band` stops at 70 cm**, already recorded as a known limitation against NYQP, PAQP and WIQP in their research notes. | `Band` |
| 8 | **ADIF would be invalid for FT4 and PSK31** once they can be logged: both are submodes in ADIF 3.1.4, and `adifMode` passes a raw mode straight through as `MODE`. | `AdifExporter.adifMode` |
| 9 | **TQP's file stops at 2 m** though its sponsor permits every band but four. | `Resources/Parties/tqp.json` |

## Evidence

### What the sponsors name

Counted across the banked rule captures in `docs/research/` (distinct contests
naming each term, 2026-09-19):

| Modes | Contests | | Bands above HF | Contests |
| --- | --- | --- | --- | --- |
| SSB | 51 | | 2 m | 29 |
| RTTY | 28 | | 6 m | 26 |
| FM | 23 | | 1.25 m | 15 |
| FT8 | 23 | | 70 cm | 15 |
| FT4 | 19 | | 902 MHz | 5 |
| AM | 18 | | 1296 MHz | 5 |
| PSK | 11 | | | |
| JS8 | 4 | | | |
| JT65/JT9 | 3 | | | |
| Olivia, SSTV | 2 each | | | |

There is a cliff after PSK. "The most common ones" is therefore **CW, SSB, FM,
AM, RTTY, FT8, FT4, PSK31**, and the band vocabulary grows by **33 cm and
23 cm**.

Sponsors say in so many words that FM and AM are phone: COQP "CW and Phone (SSB,
AM, FM)", NCQP "Phone - Includes SSB, AM, and FM voice", NDQP "SSB/FM both counts
as Phone", NEQP "Phone (SSB, AM, FM)", NYQP "Phone only (SSB, FM, AM)", MEQP
"phone (SSB, FM, AM)", MNQP "SSB, DSB, FM, AM all count as Phone", KYQP "Phone
(SSB/FM)", QCQP "Phone (SSB or FM)", PAQP "SSB, FM, AM, etc. Any voice mode".
TNQP's worked example treats 2 m SSB then 2 m FM as a dupe.

NYQP's rules name the Cabrillo tokens — "Modes permitted in Cabrillo file: FM, PH,
CW, RY, DG" — and the sponsor's own sample log carries rows on `50`, `144`, `222`,
`432`, `902`, `1.2G` and `10G`, FM among them. That is an independent sponsor
confirming both the Cabrillo spec's VHF designators and the 902/1.2G bands.

### The 51-contest audit

Every bundled contest's `validBands` and `allowedModes` was read against its
sponsor's own sentence (Appendix A). Results:

- **Mode classes: every file matches.** No change to any `allowedModes`.
- **Bands, in today's vocabulary: one real gap — TQP** (1.25 m and 70 cm).
  VTQP's 60 m is an open question its research note already carries; FOBB, GAQP
  and Skeeter have no sponsor band sentence at all and their lists are flagged
  inferences. None of those changes here.
- **Eleven sponsors' words are open-ended above 70 cm** and gain 33 cm and 23 cm
  the moment the app has them (Appendix A). MOQP and SDQP do **not** — their
  lists are closed at 70 cm — and MDC bars VHF/UHF by name.
- **Ten sponsors bar FT8/FT4 in words** while admitting digital. Today that is
  invisible because the app cannot log FT8 at all; once FT8 is first-class the
  picker must not offer it there.
- **POTA permits everything** — "All Bands and Modes available to the
  participants…" — so it takes the app's whole vocabulary, held there by a test
  (§9).

## Decisions

**D1 — FM, AM and the digital sub-modes are raw modes inside the three scoring
classes.** `ModeClass` stays phone / cw / digital. It is how sponsors score
(above), how `classify`, Cabrillo, ADIF and the drivers already behave, and it
means scoring, dupes, per-mode multipliers and the golden corpus do not move for
any of the mode work. Rejected: a fourth `ModeClass.fm` (would change every
party's allowed list, point table, dupe scope, sidebar grid and golden record to
model a distinction no sponsor draws); replacing the stringly `rawMode` with a
typed enum first (a structural refactor through drivers, QSO coding and
exporters — its own party-free effort, out of proportion here).

**D2 — Eight first-class raw modes,** in picker order: `CW`, `SSB`, `FM`, `AM`,
`RTTY`, `FT8`, `FT4`, `PSK31`. `USB` and `LSB` remain accepted everywhere they
are today (typed, from a radio, in a log) and collapse to `SSB` in a picker.

**D3 — `Band` gains 33 cm and 23 cm only.** Out: every band above 23 cm (NYQP's
`10G` included), 630 m and 2200 m. They are rows in the same tables later; the
affected research notes narrow their known-limitation paragraph from "above
70 cm" to "above 23 cm" rather than dropping it.

**D4 — Under CAT, a data-mode radio logs the operator's digital mode.** Default
`RTTY`, so nothing changes for anyone until they say otherwise.

**D5 — The band plan gets "FM from" edges,** separate from the CW/phone edges,
only where the banked ARRL plan is channelized FM above the edge.

**D6 — Cabrillo rows at 50 MHz and up carry the band designator.** This changes
6 m rows for every party that has them; it is the Cabrillo spec's rule and NYQP's
sample log agrees, so it lands as its own party-free commit with a new fixture.

**D7 — A sponsor's words are the only thing that excludes a raw mode,** through a
new additive per-party field that the engine enforces and the pickers honour
(§8). A mode is excluded only where the sponsor bars it
in so many words ("not allowed", "no", "will receive no credit", "don't
include"). A conditional ("must carry the full exchange") excludes nothing. An
enumeration that merely says "SSB" where others say "phone" (MIQP, OHQP) excludes
nothing either — *default chosen here; see Open questions.*

**D8 — One party per commit for the conformance sweep,** generator-driven, with
the sponsor's sentence, the test-floor assertion and — where the band list moves
— that party's golden entries re-recorded on purpose.

## Design

### 1. `ModeCatalog` — one table in Core

New `Sources/Core/Models/ModeCatalog.swift`. It replaces two pieces of logic that
live in the UI today (`RadioBar.rawModes(for:)`, `MainView.manualToken(for:)`).
It owns what the app *offers*. It does **not** own how a file format spells a
mode: each exporter keeps its own format's vocabulary (`cabrilloMode`,
`adifModeFields`, the N1MM feed's `mode`), because those are three different
specifications' words and none is the catalog's to decide. (An earlier draft of
this sentence promised the exporters "one place to read a mode's spelling"; the
design below never declared such a function, and review of the exporter commit
settled that it should not.)

```swift
enum ModeCatalog {
    /// Picker order. Every entry's class is `ModeClass.classify(rawMode:)`.
    static let offered = ["CW", "SSB", "FM", "AM", "RTTY", "FT8", "FT4", "PSK31"]

    /// The list a picker shows: `offered`, kept to the contest's classes,
    /// minus what its sponsor bars.
    static func offered(classes: [ModeClass], excluding: [String]) -> [String]

    /// Any raw mode → the picker entry that represents it. USB/LSB → SSB; an
    /// offered mode → itself; anything else → its class's first entry
    /// (CW / SSB / RTTY), which is exactly today's collapse.
    static func pickerToken(for rawMode: String) -> String

    /// The same list for a party (nil = POTA or a general contest: everything).
    /// The one place a party's mode rules reach a picker.
    static func offered(for party: PartyDefinition?) -> [String]

    /// Edit Contact's list: `offered` plus the row's own raw mode when absent.
    static func editList(offered: [String], current: String) -> [String]

    /// The typed command for the radio's data mode — the app layer's one spelling.
    static let dataModeToken = "DIGI"

    /// What a typed mode means for the log: `DIGI` keeps the mode in force.
    static func loggedMode(forTyped typed: String, digitalInForce: String) -> String

    /// What a contact made right now is logged as (Design §3).
    static func loggedRawMode(radio: String?, manual: String, digital: String) -> String

    /// The digital mode in force: `chosen` while the contest offers it, else
    /// the first digital mode it does offer.
    static func digitalMode(chosen: String, offered: [String]) -> String

    /// A picker's selection held to its own list (Bulk Edit's seed).
    static func pickerToken(for rawMode: String, in list: [String]) -> String

    /// The typed path's one rule (§2): offered by this contest's pickers, or
    /// refused — and the inline refusal's words.
    static func isOffered(_ rawMode: String, for party: PartyDefinition?) -> Bool
    static func refusal(of rawMode: String, contestName: String) -> String
}
```

`ModeClass.classify` is untouched: FT8, FT4 and PSK31 already fall to `.digital`
through its `default`.

Callers: `RadioBar` (Mode picker), `EditQSOSheet`, `BulkEditSheet`, `MainView`.
`RadioBar.rawModes(for:)` and `MainView.manualToken(for:)` are deleted. No
party-specific or radio-specific branching enters `Sources/UI/`.

**Edit QSO must never rewrite a mode the operator did not touch.** Today the
sheet seeds its picker with the row's own raw mode (`EditQSOSheet.swift:178`) and
saves whatever the picker holds (`:237`). A `USB` row from CAT is not among the
picker's tags, so the picker renders blank — but an untouched save does keep
`USB`. That behaviour is right and the blank is the wart. New: the catalog
supplies the sheet's list as the contest's offered list **plus the row's own raw
mode when it is not already in it** —

```swift
static func editList(offered: [String], current: String) -> [String]
```

— so a `USB` row shows `USB`, an `FT8` row in a party that now bars FT8 shows
`FT8`, either can be changed to any offered mode, and neither is changed by
opening and saving. Pinned by a test on `editList`. Bulk Edit has no single
current value and shows the offered list alone.

Until commit 8 wires a party's `excludedModes`, every caller passes
`excluding: []`.

### 2. Typed commands — `EntryCommand`

- `modeTokens` gains `FT8`, `FT4`, `PSK31`. Existing tokens stay, `DIGI` included
  (it means "the radio's data mode, logged as the digital mode in force").
  None of the three can be a callsign: each lacks a suffix.
- **MHz at VHF and up.** Today a value ≥ 100 is always kHz, so `146.52` → 146 kHz
  → not a band → not a command. New rule: read as kHz first, exactly as today;
  if that lands in no band **and the token has a decimal point**, read it as
  MHz. `146.52`, `446.0`, `223.5`, `902.1`, `1296.1` become QSYs. There is no
  ambiguity to resolve: no value is in-band under both readings (`1825.5` kHz is
  160 m and 1825.5 MHz is nothing; `1296.1` kHz is broadcast and 1296.1 MHz is
  23 cm). Bare integers keep today's meaning, so `599` is still an RST.
- `33cm` and `23cm` work through the existing raw-value match. `bandAliases`
  gains `902` and `1296`, by the precedent and the reasoning of `222`.

**A typed mode is accepted exactly when the contest's pickers would offer it** —
its class is run and its sponsor does not bar it (`ModeCatalog.isOffered`).
Anything else changes nothing and raises the same kind of inline label the bar
already shows for an invalid band — "FT8 not valid for Idaho QSO Party" — never
a modal (inline-status rule). One rule for both cases, found in review of the
first implementation commit: a guard that consulted `excludedModes` alone would
still let `FT8` into Colorado, which bars digital *by class* and so names no mode
to exclude. This is a deliberate behaviour change for class bars: a typed `RTTY`
in a party with no digital class used to be applied, leaving the manual picker on
a value it has no tag for and logging rows the engine voids. The radio's own
knob remains for operating outside the contest on purpose.

### 3. The mode a contact is logged in

`MainView.currentRawMode` becomes `ModeCatalog.loggedRawMode(radio:manual:digital:)`:

| Radio state | Logged raw mode |
| --- | --- |
| none (manual) | the Mode picker's value |
| reports a mode it can name (`CW`, `USB`, `LSB`, `FM`, `AM`) | the radio's word, as today |
| reports its **data** mode — the one word `RTTY` | the digital mode in force |
| reports a word the app has no case for | that word, as itself |

**Keyed on the word `RTTY`, not on the digital class** (corrected in review of
the first implementation, `ddf1fe8`). `ModeClass.classify` files every unknown
word under digital, and the Flex driver passes unknown mode words through; keyed
on the class, a radio in a mode the app has no case for would have been *shown
and logged* as the operator's digital mode, and the bar — this design's only
guard — would have claimed a state the radio was not in. Every driver's data
read-path produces exactly `RTTY`: `K3Mode.data` and `.dataReverse`,
`QMXMode.fsk` and `.fskReverse`, Flex `DIGU`/`DIGL`.

**The digital mode in force belongs to the station, not the window** (also
corrected in review). It lives on `RadioController.digitalRawMode`, beside the
shared connection: one radio serves every contest tab, and two tabs must not log
two modes from it. Default `RTTY`; set by a typed `RTTY` / `FT8` / `FT4` /
`PSK31` and by choosing a digital entry in a Mode picker; read through
`ModeCatalog.digitalMode`, so each contest falls back to a mode it offers
without overwriting the station's choice. Not persisted, and a disconnect does
not reset it. *(Superseded 2026-12-02: there is no fallback. The declared mode
is logged in every contest, and a barred one is flagged; see Open question
#4.)*

`RadioBar`'s live display shows the mode that will be logged (so `FT8`, not the
driver's `RTTY`), passed in as a value — the bar still never inspects the radio
or the party to decide it.

Known limit, accepted: drivers collapse a Flex's true `RTTY` mode and its `DIGU`
to the same word before the app sees them, so an operator who chose `FT8` and
then moves the radio to real RTTY must type `RTTY`. The bar shows what will be
logged; that is the guard.

### 4. What the radio is told — `RadioController.resolvedRawMode`

Already the single place an app mode becomes a driver mode (it resolves `SSB` to
a sideband). It gains one rule: a digital-class mode other than `RTTY`/`DIGI`
goes to the driver as `DIGI`. **No driver changes** — every driver already maps
`DIGI` to its data mode, and already maps or refuses `FM` and `AM` (KX2 and QMX
send nothing for FM; the bar then keeps showing the radio's real mode, so
nothing is claimed that did not happen).

Never key on connect is untouched: nothing here transmits.

### 5. `Band` — 33 cm and 23 cm

```swift
case cm33 = "33cm"   // 902–928 MHz
case cm23 = "23cm"   // 1240–1300 MHz
```

Raw values are the ADIF band strings and the edges come from the same ADIF 3.1.4
Band Enumeration the existing fourteen cite. `defaultFreqKHz` takes the ARRL band
plan's weak-signal calling frequency for each, as the existing VHF rows do:
**902.100** ("902.100 CW/SSB; Weak signal calling; Regional option" — 903.100 is
the plan's other regional option, and the first listed is taken) and
**1296.100** ("CW, SSB calling frequency 1296.100"). Banked verbatim first; the
banked row wins over these numbers if they differ.

New `Band.cabrilloDesignator: String?` — `50`, `144`, `222`, `432`, `902`, `1.2G`;
`nil` below 50 MHz.

The two exhaustive switches over `Band` (`SpaceWeather`, `SolarGeometry`) put both
cases with the existing VHF group; the compiler finds any other. The band map's
scale is already generic over `rangeKHz`.

Additive: every existing log decodes unchanged. As when 1.25 m arrived, a log
holding a 33 cm row will not open in an older build.

### 6. `BandPlan` — FM

A second private table beside the CW/phone edges:

| Band | FM from | ARRL row that makes it so |
| --- | --- | --- |
| 10 m | 29.520 | "29.520-29.590 Repeater Inputs", "29.600 FM Simplex", "29.610-29.700 Repeater Outputs" |
| 6 m | 51.120 | "51.12-51.48 Repeater inputs" and every row above it |
| 2 m | 146.010 | "146.01-146.37 Repeater inputs", "146.40-146.58 Simplex", "146.52 National Simplex Calling Frequency", … through "147.60-147.99 Repeater inputs" |
| 1.25 m | 222.250 | "222.25-223.38 FM repeater inputs only", then "223.40-223.52 FM simplex" … "223.85-224.98 Repeater outputs only" |
| 70 cm | 442.000 | "442.00-445.00 Repeater inputs and outputs", "446.00 National simplex frequency", "447.00-450.00 Repeater inputs and outputs" |

Rows quoted from arrl.org/band-plan as read 2026-09-19 through a summarising
fetch; the implementation re-reads the page itself and banks the rows verbatim
before any number enters the code. The rule is mechanical and is about the modes
this app would otherwise choose: **the edge is the lower bound of the lowest
repeater or FM row above which the plan lists no CW, SSB, weak-signal, EME,
beacon or satellite row.** Above it FM is the only phone mode the plan has a use
for (the 6 m plan's radio-control spot frequencies and the 70 cm ATV row that
spans the edge are not modes a contest QSY selects). That is why 2 m's edge is
146.010 and not 144.600: "144.60-144.90 FM repeater inputs" has weak-signal,
linear-translator and OSCAR rows above it. If a banked row contradicts a number
here, the banked row wins and the table changes with it.

33 cm and 23 cm get no FM edge: their plans interleave weak-signal, ATV,
digital and FM segments all the way up ("902.125-903.000 FM … Repeater inputs"
sits *below* "903.100 … Weak signal calling"; 23 cm's FM simplex at 1294.500 is
below its weak-signal segment at 1296.100).

1.25 m and 70 cm keep having no CW/phone edge, as `band_plan_sources.md` already
argues, so below their FM edge the plan has no opinion — **with one exception:
FM is taken back to SSB there** (corrected in review of the first
implementation, `4580cd5`). This spec first said a QSY from 446.000 FM to 432.100
"leaves the radio in FM, and the operator types `SSB`". That was sound only while
the app never touched the mode on those bands. Once the app itself selects FM at
446.000, declining to take it back out is a state this design creates: Iowa's and
South Dakota's own frequency tables read `432.105 / 432.150 / 446.550`, and the
typed `70CM` command lands on 432.100, the weak-signal calling frequency itself.
The exception is as narrow as the reason for it — current mode exactly `FM`, a
band that has an FM edge, a frequency strictly below it, and no other opinion
from the plan — and verified exhaustively to fire nowhere else.

API: the class-level functions stay exactly as they are, reading both tables, so
`NeededMult.workedModeClass` and the tune path cannot disagree —
`radioMode(atKHz: 446_000)` becomes `.phone` where it was `nil`, and every
existing assertion in `BandPlanTests` holds. The tune path moves to a new
raw-mode function:

```swift
static func rawModeChange(toKHz: Double, currentRawMode: String) -> String?
```

| Plan says | Current raw mode | Result |
| --- | --- | --- |
| FM | `FM` | leave |
| FM | anything else | `FM` |
| SSB | `FM` | `SSB` — FM does not belong in an SSB segment |
| SSB | `SSB` / `USB` / `LSB` / `AM` | leave — the operator's phone mode is already right |
| SSB | CW or digital | `SSB` |
| CW | CW | leave |
| CW | digital | leave — the existing N1MM-anchored rule |
| CW | any phone mode, FM included | `CW` |
| no opinion, below the band's FM edge (1.25 m, 70 cm) | `FM` | `SSB` — the plan put it in FM; the plan takes it back |
| no opinion | anything else | leave |

Inside, a private `PlanMode` enum makes that switch exhaustive — in a file whose
header says it "must not be wrong", a `default:` that silently meant CW was the
wrong shape — while the public functions still speak raw mode strings.

`MainView.applyBandPlanMode` calls `BandPlan.rawModeToCommand(toKHz:currentRawMode:followBandPlan:allowedClasses:)`,
which holds the tune path's gates — **Follow band plan on QSY**, the plan, the
contest allowing the target's class, and its sponsor not barring that raw mode
by name (`excludedModes`, §8) — in one tested place rather than inline in the
view. The fourth gate came from the final review of the whole branch
(`febbebf`): the tune path was the one route to a mode that did not consult the
deny-list. It could not fire — the plan only commands CW, SSB or FM, and every
sponsor that bars a mode bars FT8 or FT4 — but every route to a mode should
follow one rule, and nothing would have caught the exception the day a sponsor
bars FM. The N1MM behaviour reference in
`band_plan_sources.md` is unchanged in substance: the plan still never selects a
digital mode.

### 7. Exports

- **Cabrillo.** The frequency column is `band.cabrilloDesignator` where there is
  one, else kHz as today. HF rows are byte-identical. `cabrilloMode` is already
  right (`FM` → `FM`, `AM` → `PH`, `RTTY` → `RY`, other digital → `DG`).
- **ADIF.** A record's mode is written from a new mode + optional submode pair
  (`adifModeFields`); the one-word `adifMode` stays, because pota.app's spot form
  is told a mode word and takes `FT4` as one. The pairs are the ADIF 3.1.4 Mode
  and Submode enumerations' (read 2026-09-19; banked verbatim first): `FT4` → `MODE MFSK` +
  `SUBMODE FT4`; `PSK31` → `MODE PSK` + `SUBMODE PSK31`; `FT8`, `FM`, `AM`, `CW`,
  `RTTY` are modes in their own right; `USB`/`LSB`/`SSB` → `MODE SSB` as today.
  Every existing fixture is byte-identical — none holds an FT4 or PSK31 row.
- **N1MM broadcast (RUMlogNG), POTA spots.** Raw modes pass through as they do
  now. Not changed; checked by test that `FM` survives.

One new fixture pair, `nyqp-inside-vhf-fm-digital` (`.log` + `.adi`): NYQP is the
sponsor whose sample log has FM on `902` and `1.2G`, and it bars nothing. Rows:
2 m FM, 70 cm FM, 33 cm FM, 23 cm FM, 6 m SSB, 10 m AM, 40 m RTTY, 20 m FT8,
20 m FT4, 20 m PSK31.

### 8. `excludedModes` — the one schema change

`PartyDefinition` gains an optional JSON key `excludedModes: [String]` (Swift
`excludedRawModes`, default `[]`), lowered by `PartyLowering` onto a new
`ContestDefinition.excludedRawModes` (default `[]`).

**The engine enforces it** (operator's decision, 2026-09-19, on finding that the
model already has the mirror-image field). `ContestDefinition.allowedRawModes`
exists today — "Concrete modes that count when a class is too coarse (a
RTTY-only contest)" — and `ScoreEngine.classify` already makes a row outside it
an invalid-mode row: no points, no multipliers, counted in `invalidModeCount`,
the same fate as a row in a class the contest does not run (Salmon Run's "we
cannot accept" digital). A barred raw mode joins that one test, as a third
clause. That is also what the sponsors say: ILQP, "FT4 and FT8 contacts will
receive no contact credit"; WIQP, "FT8/FT4 QSO's are not accepted".

A deny-list rather than more `allowedRawModes`, because the sponsors' sentences
are deny-lists ("no FT8") and an allow-list would have to enumerate every raw
word a log can hold — `USB`, `LSB`, `PH`, whatever an older build or a hand edit
wrote — and would silently void the ones it forgot.

The pickers and typed commands honour the same field (§1, §2), so the engine's
verdict is never a surprise at the end of the contest.

Absent = nothing excluded = every existing file scores identically (Article 4).
No bundled party sets the key until its own Phase B commit, so Phase A moves no
golden record.

The combined IN/7QP/NE/DE file excludes a mode only when every member does, which
today is never (Delaware admits FT8).

### 9. The conformance sweep

One commit per party, in date order of each party's next running, each through
the generator pipeline (`gen_<party>.py` → `gen_hub_map` → `gen_callhistory` →
`gen_caveats`), each with its sponsor's sentence in the research note and an
assertion in that party's test file.

**Bands** (golden entries for that party re-recorded on purpose — the corpus
draws its bands from `validBands`):

| Party | Adds | Sponsor's words |
| --- | --- | --- |
| tqp | 1.25 m, 70 cm, 33 cm, 23 cm | "Operation on all Amateur bands is permitted, except on 60 meters, 30 meters, 17 meters and 12 meters." — re-fetched from txqp.net first (Article 20; the banked capture is 2026-07-23) |
| deqp | 33 cm, 23 cm | "any band and mode 6 meters and up" |
| iaqp | 33 cm, 23 cm | "any amateur band EXCEPT the 60m, 30m, 17m, and 12m bands" |
| neqp | 33 cm, 23 cm | "All VHF/UHF bands are allowed." |
| nyqp | 33 cm, 23 cm | "All FCC allocated amateur frequencies (excluding the 30, 17, and 12 meter bands)" + sample log rows on `902`, `1.2G` |
| paqp | 33 cm, 23 cm | "including 630m and 2200m and any VHF/UHF/Microwave frequencies" |
| tnqp | 33 cm, 23 cm | "All amateur bands are valid, with the exception of 60, 30, 17 and 12 meters." |
| vaqp | 33 cm, 23 cm | "160 meters and up, except no WARC band QSO's permitted." |
| vtqp | 33 cm, 23 cm | "VHF and UHF frequencies are allowed, but repeaters may not be used." |
| wiqp | 33 cm, 23 cm | "All amateur bands and modes not prohibited for contesting may be used." + its do-not-use list naming 906.50 and 1294.50 |
| in7qpne | regenerated union | follows Delaware |

**Three shipped caveats go stale the moment `Band` grows, and only these commits
can fix them** (found in review of the band commit, `f2cd404`). NYQP, PAQP and
WIQP each show the operator a note whose *conclusion* stays true until their
band list widens but whose stated *reason* is already false:

| Party | The sentence, as shipped | Where it is generated |
| --- | --- | --- |
| nyqp | "this app's band list stops at 70 cm, so microwave contacts cannot be logged" | `docs/research/gen_nyqp.py` (~line 223); also prose in `docs/research/nyqp_rules.md` (~line 218) |
| paqp | "630 m, 2200 m and anything above 70 cm are legal here but cannot be logged" / "this app's band list stops at 70 cm" | `docs/research/gen_paqp.py` (~line 277) |
| wiqp | "33 cm and 23 cm are plausibly legal here and cannot be logged at all" | `docs/research/gen_wiqp.py` (~lines 313–314) |

Caveats are generated, never hand-edited, and a party moves in its own commit —
so each of those three commits corrects its generator's note text (to "above
23 cm", keeping NYQP's `10G` and PAQP's 630 m / 2200 m as the limitation that
remains) and re-runs the whole pipeline. Widening `validBands` and re-running
the generators *without* that edit would carry a false sentence straight through.

**`excludedModes`** (golden entries for that party re-recorded on purpose — the
corpus holds FT8 rows, and there they now earn nothing):

| Party | Excludes | Sponsor's words |
| --- | --- | --- |
| idqp | FT8, FT4 | "FT-8 is incompatible with our exchange, so No FT-8 type modes" |
| ilqp | FT8, FT4 | "FT4 and FT8 contacts will receive no contact credit." |
| ksqp | FT8, FT4 | "Don't include FT4/8 contacts in your regular KSQP log." |
| moqp | FT8, FT4 | "FT4/FT8 or similar modes that do not allow free text sending will not be allowed." |
| ncqp | FT8, FT4 | "Except for FT-8/4 …, all other digital modes are allowed" |
| ndqp | FT8 | "Digital = (RTTY/PSK), NO FT8" — FT4 is not named; see Open questions |
| neqp | FT8, FT4 | "Digital (RTTY, PSK, and other digital modes, but not FT8/FT4)" |
| okqp | FT8, FT4 | "Only PSK, RTTY and JS8Call are allowed as digital contacts. Just to be clear, no FT8 or FT4." |
| sevenqp | FT8, FT4 | "WSJT modes do not support the 7QP exchange, so are not allowed." |
| wiqp | FT8, FT4 | "FT8/FT4 QSO's are not accepted." |

Not excluded, on the sponsor's own wording: IAQP ("FT modes are allowed as long
as the FULL … exchange is completed"), NMQP, TQP, HQP, LAQP, NJQP (all
conditional on carrying the exchange), WARUN (no digital class at all, so moot).

NEQP and WIQP appear in both tables: one commit each, both changes.

**A `LOCATION:` header the sponsor contradicts** (found in review of the exporter
commit, `522fa2f` — a bug that pre-dates this work and surfaced only because
Phase A minted the repo's first New York export fixture). `PartyLowering` gives
every party with a home region `location: .state`, so an in-state New York log
is written `LOCATION: NY`. NYQP's rules:

> "For fixed stations in New York, use your NYQP-approved three-letter county
> abbreviation."

and both sponsor sample headers read `LOCATION: MON`
(`docs/research/nyqp_rules_2025.txt`, *LOCATION field*). The fix is additive — a
county-valued Cabrillo location beside `.state` and `.entrantToken`, defaulting
so every other party exports identically — and lands in New York's own commit,
which re-records `nyqp-inside-vhf-fm-digital.log` on purpose. **The question is
wider than New York:** the convention is latent in every party with a home
region, so the sweep reads each sponsor's own `LOCATION:` sentence rather than
assuming the state is right anywhere. The fixture's comment already says which
of its bytes are sponsor-verified and which are not.

*Resolved 2026-12-02, New York only* (the operator's choice, after the sweep
below). Of the bundled sponsors only NYQP asks an in-state entrant for a county;
WIQP forbids one ("It should never contain county information."), and the rest
name their state, ask for state, province or DX, or say nothing. The fix is the
additive party field `cabrilloInStateLocation: "county"`, lowered to
`CabrilloSpec.homeSideWritesSentToken` beside `.state` rather than to
`.entrantToken`: ADIF's `my_state` reads `.state` with `homeLocation`, so
switching the case would have blanked New York's `MY_STATE`. The header names
the county of the first contact; the fixture's `.log` was re-recorded and its
`.adi` is byte-identical.

**POTA supports everything** (operator, 2026-09-19), and POTA's rules say so in
one sentence — docs.pota.app/docs/rules.html, *Eligible QSOs*, read 2026-09-19:

> "All Bands and Modes available to the participants, based on their license
> class, may be used in Parks on the Air"

with "Contacts made via land repeaters are not permitted." and "Satellite contacts
are permitted." beside it. So POTA is not a list to be kept up; it is **the app's
whole vocabulary, by invariant**:

- **The band half of the invariant already exists.** `PotaModeContestTests`
  pins `pota.bands == Band.allCases`
  (`testAllFourteenBandsIncludingWARCAndSixty`), so `Resources/Contests/pota.json`
  gains 33 cm and 23 cm **in the same Phase A commit that teaches `Band` those
  cases** — the test forces the two to move together, which is the invariant
  doing its job. The test is renamed for sixteen. The file is hand-maintained;
  there is no generator to run.
- **The mode half is new:** every `ModeCatalog` entry is offered for POTA's
  classes with nothing excluded, the sponsor's sentence in the assertion message.
  The next mode the app learns turns that red until POTA has it.
- The sentence is banked in `docs/research/pota/SOURCES.md`, which today quotes
  POTA on activations, sessions and log fields but carries no band or mode rule.

"Everything" is bounded by D3 like every other contest: what the app cannot log
(above 23 cm, 630 m, 2200 m, satellite as a propagation mode) POTA cannot log
either, and the invariant is what makes that one decision rather than two.

### 10. Flex narrow FM and synchronous AM — provenance-gated

A Flex slice in narrow FM or synchronous AM reports its own mode word, which
`appRawMode` passes through and `classify` then reads as *digital*. No banked
source names those words. This commit happens only if FlexRadio's own API mode
list can be fetched and banked; then narrow FM → `FM` and synchronous AM → `AM`,
one radio, one commit. Otherwise it is written into `docs/PROVENANCE.md` as an
open question and nothing is guessed (Article 12).

## The golden corpus

`EquivalenceCorpus` draws 90 % of each log's bands from the party's `validBands`
and **10 % from `Band.allCases`**. Two consequences, both designed for:

1. **Adding `Band` cases would shift every party's corpus** and turn all 288
   golden breakdowns red with no scoring change behind it. So the first commit of
   the band work pins the corpus's off-list pool to the literal fourteen bands
   the golden was recorded with. Proof it is inert: the golden test is green
   before and after, with no re-record.
2. **Adding bands to one party's file shifts that party's corpus**, and only
   that party's. Each band commit in §9 re-records with
   `TEST_RUNNER_QPL_RECORD_GOLDEN=1` and the commit's diff of
   `engine-golden.json` must touch that party's entries alone — checked, not
   assumed.

3. **Setting `excludedModes` on one party voids that party's FT8 rows** — the
   corpus writes `FT8` on about half its digital rows — so each of the ten
   exclusion commits in §9 re-records too, under the same one-party-only check.
   In Phase A the field exists and the engine reads it, but no file sets it, so
   the golden test stays green without a re-record; that is Phase A's proof the
   engine change is inert until a sponsor's sentence switches it on.

Nothing else in this design moves the golden file: the rest of the mode work is
below `ModeClass`.

## Testing

Unit, no hardware or network, red first wherever the test pins a fix:

- `ModeCatalogTests` — list per class set and exclusion; `pickerToken` for every
  offered mode, `USB`/`LSB`, and an unknown word; `loggedRawMode` truth table;
  `digitalMode` fallback (replaced 2026-12-02 by the bar's `notices` and a
  barred declared mode logged as itself; Open question #4); `editList` keeps a
  `USB` row's `USB` and a barred row's `FT8`, and adds nothing when the row's
  mode is already offered.
- `EntryCommandTests` — the three new tokens; `146.52`, `446.0`, `223.5`,
  `902.1`, `1296.1`; `1825.5` still 160 m; `599` and `14` still not commands;
  `902`, `1296`, `33cm`, `23cm`.
- `BandPlanTests` — each FM edge at −1 / 0 / +1 kHz; every row of the transition
  table; all existing assertions unchanged; 432.100 and 222.100 still `nil`.
- `BandTests` — edges, `from(freqKHz:)`, `cabrilloDesignator` for all sixteen.
- `RadioControllerTests` — `resolvedRawMode("FT8")` → `DIGI`; `FM`, `AM`, `RTTY`
  pass through; the `SSB` cases unchanged.
- `CabrilloExporterTests` / `AdifExporterTests` — designators; FT4 and PSK31
  submodes; byte-identity of all existing fixtures; the new NYQP pair.
- `PartyDefinitionTests` / `PartyLoweringTests` — `excludedModes` absent → `[]`;
  present → carried; the combined file's every-member rule.
- `ContestScoreEngineTests` — a barred raw mode is an invalid-mode row beside
  `testRawModesRefineAClass`; case-insensitive; an empty list voids nothing.
- Per party in §9 — band list and `excludedRawModes` asserted with the sponsor's
  words in the message, per Article 18.
- POTA — its bands are exactly `Band.allCases` (the existing test, renamed) and
  every `ModeCatalog` entry is offered with nothing excluded (new); red the day
  the vocabulary grows without it.

Commands are pinned to the worktree path, piped with `pipefail`, and the full
suite is run only after `pgrep` shows no copy of the app running — a test run
kills one, and TQP is on the air this weekend. The clean-baseline run was held
for that reason and is the plan's first step.

## Provenance to bank

| What | Where | For |
| --- | --- | --- |
| ARRL band plan, full page | `docs/research/band_plan_sources.md`, new Source 5 | FM edges; 33 cm / 23 cm calling frequencies |
| ADIF 3.1.4 Mode and Submode enumerations | `docs/research/adif_314_modes.md` | ADIF mode/submode pairs |
| ADIF 3.1.4 Band Enumeration rows for 33 cm, 23 cm | cited in `Band.swift` as the existing rows are | edges |
| Cabrillo v3 QSO template | already banked — `cabrillo_qso_templates.txt` | VHF designators, mode tokens |
| txqp.net current rules | `docs/research/tqp_*` | TQP band sentence, re-confirmed |
| FlexRadio API mode list | `docs/research/` | §10, if obtainable |
| POTA rules, *Eligible QSOs* (docs.pota.app/docs/rules.html) | `docs/research/pota/SOURCES.md` | §9 POTA — the all-bands, all-modes sentence, banked verbatim from the page itself rather than from the summarised reading above |

## Commit sequence

Phase A — the app's vocabulary, party-free:

1. corpus: pin the off-list band pool (golden green, no re-record)
2. core: `ModeCatalog`; pickers, Edit and Bulk Edit read it; the `FT8` / `FT4` / `PSK31` tokens; typed modes stick without CAT
3. core: the logged digital mode under CAT; the bar shows what will be logged; `resolvedRawMode` → `DIGI`
4. core: typed MHz at VHF and up
5. core: `Band` gains 33 cm and 23 cm — and POTA with them, by its existing invariant; `cabrilloDesignator`; aliases; POTA's sentence banked
6. export: Cabrillo VHF designators; ADIF submodes; the NYQP fixture pair
7. core: `BandPlan` FM edges and `rawModeChange`
8. schema: `excludedModes`, lowered, enforced by the engine, honoured by pickers and typed commands

Phase B — the sweep (§9), one party per commit in date order (POTA is already
done, in Phase A commit 5); then the Flex commit (§10) if its source can be
banked.

README (features, the typed-command row of the keyboard table, test count) and
`docs/PROVENANCE.md` move in the same commit as the behaviour they describe.
`xcodegen generate` per commit, since the project file is generated and tracked.

**Recommended planning split:** one implementation plan for Phase A now; the
Phase B plan written after A merges, when the vocabulary it depends on exists.

## Out of scope

- Bands above 23 cm, 630 m, 2200 m.
- JS8, JT65, Olivia, Hell, SSTV, digital voice as named modes.
- Repeater offsets, tones, satellite (NEQP's, VAQP's and POTA's satellite rules
  stay known limitations — a satellite contact still lands on a band the app
  knows, it just is not marked as one).
- Sub-mode **scoring**: VTQP and MSQP count RTTY and FT8 as separate modes for
  dupes; ILQP and LAQP fold CW and digital together. Those are engine questions
  with their own sponsors' sentences, not vocabulary.
- A WSJT-X bridge. Digital contacts are still typed in.
- **`CATEGORY-MODE` for an all-FM log stays `SSB`** (decided in review of the
  exporter commit). Cabrillo's enumeration does have an `FM` value, but
  `CabrilloExporter.categoryMode` folds the phone class to `SSB` because that is
  how the bundled sponsors' categories name "phone" (NYQP: CW / Phone / Mixed,
  no FM option), and no bundled sponsor has an FM category. A sponsor that does
  gets it in its own commit, with its own sentence.
- Typing `FM` to land on a band's FM calling frequency. `146.52` now works.

## Open questions

Each has a default the plan proceeds on unless overturned:

1. **"CW and SSB" sponsors (MIQP, OHQP, and others that never say "phone").**
   Default: FM and AM stay offered — only words that bar a mode exclude it (D7).
2. **NDQP names FT8 but not FT4.** Default: exclude FT8 alone, note FT4 as an
   open question in NDQP's research note.
3. **The `902` and `1296` aliases.** Default: in, by the `222` precedent.

**One question with no safe default — the operator's to decide before Phase B
sets `excludedModes` on any party** (raised in review of the schema commit; it
cannot fire in Phase A, because no file sets the key):

4. **What is logged when a contest bars the station's digital mode?**
   `ModeCatalog.digitalMode(chosen:offered:)` falls back to the first digital
   mode the contest offers. Trace it for an Idaho-style party (digital run,
   FT8/FT4 barred) with the radio in data mode and the station's digital mode
   `FT8`: offered digital modes are `[RTTY, PSK31]` → the mode in force becomes
   **`RTTY`** → the contact is logged RTTY — valid, scored, exported `RY`.
   *If the operator really is sending FT8*, that records a contact the sponsor
   gives no credit for as one it does, and misstates the mode in a submitted
   log. It is also inconsistent with the class-barred case, where the same
   function lets the chosen mode stand and "the engine voids such a row whatever
   it is called" — visible, red, unscored, which is what the operator approved
   for barred modes ("shown as invalid").
   - **(a) Log what was declared, and warn** *(recommended)*. Drop the fallback:
     the station's digital mode is logged as declared; where the contest does
     not offer it the row is an invalid-mode row, and the radio bar carries a
     standing, derived note — "FT8 not valid for Idaho QSO Party" — exactly as it
     already does for a band the contest does not run. Honest, and the operator
     is told at once; the cost is a new standing note, which would also appear
     for a radio sitting in any mode the contest does not run (USB during a
     CW-only contest).
   - **(b) Keep the fallback.** Its case: the digital mode is shared by every
     contest tab, and "a mode chosen in another contest does not follow the
     operator into this one" (the shipped test says so). Right when the
     operator has in fact changed what the sound card sends; silently wrong
     when they have not.
   - **(c) Keep the fallback and document it** in the README's POTA section: a
     party that bars a digital mode bars it for the whole log, so a POTA
     contact in that mode belongs in its own POTA log.

   **Decided 2026-12-02: (a).** Tom chose it when the question was put to him
   in the session that owns this effort, which relayed his choice to Phase B.
   The option he picked read: "Log what you declared (FT8). The row gets no
   points or mults, which is what those sponsors' rules say. The radio bar
   shows a standing 'FT8 not valid for Idaho QSO Party' note, like the one it
   already shows for a band the party doesn't run." It landed as one
   party-free commit ahead of the ten `excludedModes` commits:
   - `ModeCatalog.digitalMode(chosen:offered:)` is deleted, so nothing stands
     between the station's digital mode and the log. `MainView` passes
     `RadioController.digitalRawMode` as declared.
   - `ModeCatalog.notices(refused:logged:party:)` gives the bar its mode
     notes: a refused typed mode, as before, then the standing note for the
     mode the next contact will be logged in, said once when the two agree.
     The cost named under (a) is accepted: the note also shows for a radio in
     any mode the contest does not run (USB during NAQP CW).
   - A typed `DIGI` resolves to the declared mode, so it is refused where that
     mode is barred. It no longer resolves to a stand-in.

**Found in passing and scheduled, not fixed here** (one concern per commit):
- `Band.from(freqKHz: Int(x.rounded()))` is unguarded seven times across
  `Sources/Core/Spotting/` — a malformed frequency in a cluster line or a hub
  page can trap the app, the way the typed path could before `65a2778`.
- `LiveScore`'s live dupe keys and worked sets fold over every row, invalid-mode
  rows included, while the engine leaves those rows out of dupe accounting.
  Pre-existing; barred modes give it one more way to show.
- For a standalone v2 contest the pickers offer every mode, while the engine
  honours that contest's own `allowedRawModes` / `excludedRawModes`
  (`TODO(spec §1.4)` on `ModeCatalog.offered(for:)`). No bundled v2 contest sets
  either.
- `nhqp`, `tnqp` and `warun` have no raw sponsor capture banked.
- **Flex and transverters** (found on the air 2026-12-01, FLEX-6400, firmware
  4.2.20, five transverters on `XVTA`, 28 MHz IF). `FlexRadioDriver.setFrequency`
  applies a tune locally before the radio answers and `handleReply` reads only
  stream replies, so a refused `slice tune` (`5000000C`, "The frequency requested
  is out of range") goes unheard: the bar shows the typed frequency and the band
  plan may still send a mode. Crossing between HF and a transverter needs the
  slice's antenna moved to `XVTA` first — documented (`slice set rxant=/txant=`,
  names from the slice's `ant_list`) — and how the radio picks among transverters
  sharing one port is not documented and untested. Tom, 2026-12-01: no need to
  fix; change bands across that boundary in SmartSDR. The README says so.
- `MainView.manualRawMode` starts at `"CW"` and is never held to the party, so a
  phone-only party (NAQP SSB) opens with a blank Mode picker and logs its first
  no-radio contact as CW — an invalid-mode row, shown as such. Pre-existing; the
  tool to close it now exists (`ModeCatalog.pickerToken(for:in:)`).
- Edit Contact's **band** picker has the blank-selection defect `editList` fixed
  for modes: a row on a band the party's file does not list renders blank and an
  untouched save writes the first band. Pre-existing; it becomes reachable when
  Phase B widens eleven sponsors' band lists.
- A typed mode the connected radio cannot do (`FM` on a KX2 or QMX) is accepted
  and silently dropped by the driver. The log stays honest — the bar shows the
  radio's real mode — but the operator is not told. An owner question: is
  silence wanted, or should the radio's descriptor declare its modes?
- A row whose raw mode is the word `PH` classifies as phone but exports Cabrillo
  `DG`. No driver or picker produces it; only a hand-edited log could.

Resolved 2026-09-19: *POTA and 33 cm / 23 cm* — "POTA supports everything"
(operator), confirmed by POTA's own *Eligible QSOs* sentence; see §9.

## Appendix A — audit, by verdict

Read 2026-09-19 from the banked captures named in each party's research note.

**Closed at or below 2 m, file matches** (no change): alqp, arqp, azqp, bcqp,
coqp, cqp, fqp, hqp, idqp, ilqp, inqp, ksqp, kyqp, laqp, mdc (VHF/UHF barred by
name), meqp, miqp, mnqp, msqp, naqpcw, naqpssb, ncqp ("or above 2 meters"),
ndqp, newenglandqp, nhqp, njqp, nmqp ("bands above 2 meters" not permitted),
ohqp, okqp, oqp, qcqp, scqp, sevenqp, warun.

**Closed at 70 cm, file matches** (no change): moqp (ten bands enumerated),
sdqp ("160m thru 70cm").

**Open-ended, gain 33 cm / 23 cm:** deqp, iaqp, in7qpne, neqp, nyqp, paqp, tnqp,
tqp, vaqp, vtqp, wiqp.

**Everything, by invariant:** pota — "All Bands and Modes available to the
participants, based on their license class, may be used in Parks on the Air".

**Narrower today:** tqp.

**No sponsor band sentence; list is a flagged inference** (no change): fobb,
gaqp, skeeter.

**Standing 60 m ambiguities, already recorded, untouched here:** alqp, deqp,
ndqp, neqp, oqp, qcqp, vaqp, vtqp; nyqp includes 60 m on a literal reading.

**Provenance notes surfaced by the audit:** nhqp, tnqp and warun have no raw
sponsor capture banked — their quotes live only in the maintainer's `.md`. Not
fixed here; worth a worklist line.
