# Special Event Station log — design

2026-12-03. Status: awaiting Tom's approval.

## Intent

Tom will operate as W1AW/5 later this month (ARRL's WAS-250 portable
activations) and wants a log type for running a special event callsign: on the
air as the event call, not KE5CW, with no score to chase and a clean log to hand
to the event's coordinator. W1AW/5 is the example, not the scope — the next
event call should need no new work.

## What Tom decided

- **A general "Special Event Station" log type** (approach 1 below), not a
  W1AW-only one and not an operator call on every log.
- **Event logs stay out of RUMlogNG by default**, with a per-log switch to send
  them.
- **⇧⌘S works in an event log now**, not as a follow-up — knowing it means
  rewiring the outgoing-spot path, which is built on QSO party logs today, and
  that the same rewiring reaches POTA logs.

Everything else in this document is my call, marked as such, for Tom to
overturn.

## Sources

- *Operating W1AW/Portable … Guidelines for 2026 United States
  Semiquincentennial ARRL WAS-250 Worked All States Award* (PDF author Bart
  Jahnke W9JJ, created 2025-11-11; fetched 2026-12-03 from
  w1sye.org/wp-content/uploads/2025/11/2026-WAS-250-W1AW-Portable-Operator-Guidelines-002.pdf).
  What it asks of a logger:
  - "it is important that logging be done by computer using ADIF format";
    "any software that will generate an ADIF-formatted file is acceptable."
  - "Ensure that each band/mode operating station is prepared to supply ALL
    station data in every QSO line (such as county, grid square, CQ/ITU zones,
    etc.)"
  - The upload form asks for "Call sign used" (W1AW/7), "Call sign of station
    location used" and "Call signs of operators", then State, County, Grid
    Square, CQ Zone and ITU Zone.
  - "Calling 'CQ WAS-250' is a great way to draw attention."
  - Bands: everything "excluding 60 Meters".
  - "ARRL HQ will perform the ADIF file uploads to LoTW, as only we have the
    LoTW call sign certificates to sign and upload W1AW logs."
- ADIF 3.1.4 field definitions for `STATION_CALLSIGN`, `OPERATOR`, `MY_STATE`,
  `MY_CNTY`, `MY_GRIDSQUARE`, `MY_CQ_ZONE`, `MY_ITU_ZONE` — to be banked from
  adif.org with a fetch date during the build (Article 1).

The guidelines are banked under `docs/research/specialevent/` with a
`SOURCES.md`. They are the *example's* authority. The general log type has no
sponsor and no rules; its contest file says so in its notes.

## Goals

1. Pick "Special Event Station" in Contest Setup, next to POTA.
2. The log knows two calls: the event call on the air and the operator behind
   it.
3. ⌘E ADIF is what an event coordinator needs: both calls and the station's
   own location data on every record.
4. Nothing about an event log leaks into Tom's own identity: not his saved
   station profile, not his RUMlogNG log, not his cluster login.

## Non-goals

- Enforcing any one event's rules (the 60 m exclusion, the Wednesday-to-Tuesday
  week). The general type allows every band; the operator follows the event.
- Several operators taking turns in one log. One operator per log; a second
  operator keeps a second log.
- Uploading anywhere. The coordinator uploads; the app exports a file.
- Validating the typed county against a list.
- Changing any party's scoring, export, entry row or spots. POTA's file is not
  touched either; the one POTA change is that ⇧⌘S starts working in a
  dedicated POTA log (see "Outgoing spots").

## Anti-goals

- A W1AW/5 contact appearing in RUMlogNG, on a cluster, or in a future party
  log's Setup as if KE5CW made or owns it, without Tom having asked.
- An ADIF file whose `OPERATOR` is the event call.

## Approaches

1. **General "Special Event Station" log type — chosen.** One bundled contest
   file modelled on POTA plus an operator call and event name in Setup. Serves
   any event call. Cannot enforce one event's band rules.
2. **A dedicated W1AW/Portable WAS-250 type.** ARRL's rules baked in. Tighter
   for this event, dead after 31 December 2026, and the next event needs its
   own file.
3. **An operator call on every log, no new type.** Most general, but changes
   ADIF output for all 50 parties and still leaves no score-free log to run an
   event in.

Tom picked 1: W1AW/5 is one example of something he expects to do again.

## Design

### The contest file

`Resources/Contests/specialevent.json`, the second bundled v2 contest:

- id `specialevent`, name "Special Event Station".
- Exchange: RST only. Points 0, no multipliers, Cabrillo not submittable.
- Every band and mode the app knows, as POTA has.
- Dupes: per call, band and mode across the whole log; flagged, never
  blocking, as POTA's are. *(My call. The guidelines are silent; an event
  station works whoever calls.)*
- Callbook enrichment on, as POTA.
- Notes state that this is a general log with no sponsor rules, and cite the
  ADIF definitions the export follows.

### Schema additions (additive; every default keeps today's behaviour)

- `ContestFamily.specialEvent` — a new family. It cannot reuse `program`: the
  dashboard reads `program` as "this is POTA".
- One contest flag, working name `eventStation`, default false. It switches on
  everything under "Two calls" below.
- The entry-row traits POTA has today — a State field, a Notes field, and
  reports inside the Space cycle — become available to this contest too.
  *(My call: declared in the contest file rather than inferred from "is
  POTA"; the UI gains no `if specialevent` branch. POTA keeps reading its own
  flag; folding POTA onto the new declaration is a separate, later refactor.)*
- `ContestLog.eventName` (optional text) and `ContestLog.sendsToLogbook`
  (Bool, default false). Older builds ignore both.
- `StationProfile.county`, `.cqZone`, `.ituZone` (optional text). Station
  facts, remembered across logs like the grid square.

### Two calls

- **Callsign** stays the on-air call everywhere it is used today: messages
  (`{MYCALL}`), dupes, exports, the window title. In an event log Setup labels
  it "Event callsign".
- **Operator** reuses the existing `station.operators` field, which already
  feeds Cabrillo's `OPERATORS:`. In an event log Setup labels it "Operator
  (your call)", requires it, and pre-fills it from the saved profile's
  callsign. *(My call: no new field for something the log already stores.)*
- **Saved profile.** Saving Setup in an event log still remembers the station
  facts (grid, county, zones, address) but never the event callsign or
  operator: the saved profile keeps the callsign it had. The next party log
  opens as KE5CW.
- **Cluster.** An event log logs in to the cluster as the operator. *(My
  call: a cluster login is a person; the guidelines say nothing on
  spotting.)* What ⇧⌘S posts is under "Outgoing spots".
- **Linked copies.** Unaffected: the linker already requires the same station
  callsign in both logs, so an event log never pairs with a party log.

### Contest Setup, for an event log

Station section, top to bottom: Event callsign, Operator (your call), Event
name (optional, e.g. `WAS-250`), then today's rows, then County, CQ zone, ITU
zone. The Operators row lives in the Category section today
(`SetupSheet.swift:254`); for an event log it moves up here. My Location is
already hidden for a party-less contest. The Category section does not appear
either — an event has no entry category — which leaves one thing it used to
decide: the Assisted picker gates incoming spots (`MainView.swift:1094`,
`SpottingPolicy`). An event log always allows incoming spots, whatever the
saved profile last claimed, as a POTA log's board does. *(My call: there is no
non-assisted claim to protect in a log with no score.)* The
POTA Activation section stays — any log can double as an activation. A
"Send this log's contacts to RUMlogNG" switch sits in Setup, off. Every field
is an ordinary form row: Tab reaches all of them.

A caption under the contest picker, in POTA's style: no schedule, no score;
the callsign is the event's, the operator is you; ⌘E writes the ADIF the
coordinator needs.

### Entry row and messages

- Row: call · sent/received report · State · Notes. Space walks call, reports
  and State; Notes is Tab-only. State is offered in grey from an earlier
  contact in this log, then the callbook, exactly as POTA's is (minus the park
  source).
- A new message macro `{EVENT}` expands to the log's event name. The default
  CQ for this contest is `CQ {EVENT} {MYCALL}` — `CQ WAS-250 W1AW/5` — and
  collapses to `CQ W1AW/5` when no name is set. Messages remain editable and
  banked per contest as today.

### Outgoing spots (⇧⌘S)

Today ⇧⌘S is off in any log without a `PartyDefinition` — a POTA log, and so
an event log: `MainView.canSpot` and `beginSpot` require a party,
`SpotDispatcher.send`, `SpotDraft` and `SpotSheet` take one, and the cluster
remark comes from `party.cabrilloContest`.

**The rewiring, as its own party-free commit before any event work.** The
spot path takes the contest for what every log has (the cluster remark's tag)
and an optional party for what only a party has (the hub, the county row,
the county-change re-spot offer). With a party it behaves exactly as today —
the existing spot tests are the proof, unchanged. Without one:

- **Cluster** is on offer when connected, as now.
- **QSO Party Hub** is never on offer; its row says why inline, in the
  sheet's existing style.
- **POTA** is on offer under today's rules (your park set, or their park
  typed).
- The county row does not appear.

**In an event log:**

- Run mode spots you; S&P spots the call in the entry field — the rule
  ⇧⌘S already follows.
- The spotted station for a self-spot is the event callsign; the poster — the
  cluster's spotter and POTA's spotter — is the operator. The line reads
  `DX de KE5CW: 14250.0 W1AW/5 WAS-250`.
- The cluster remark's tag is the log's event name, and nothing when no name
  is set. *(My call: `SPECIAL-EVENT` on a cluster tells nobody anything.)*
- Every send still goes through the sheet and its receipt; nothing posts by
  itself.

**In a POTA log** (the consequence Tom accepted): ⇧⌘S opens the same sheet
with the cluster and POTA rows. The cluster remark's tag is `POTA`, the
contest's existing identifier. *(My call.)*

### ADIF export (⌘E)

Every ADIF record in every contest already writes `STATION_CALLSIGN` and
`OPERATOR`, both set to the station callsign (`AdifExporter.swift:256-257`).
For a contest with the `eventStation` flag, `OPERATOR` changes value and the
`MY_` fields are added:

| Field | From |
| --- | --- |
| `STATION_CALLSIGN` | the event callsign (as today) |
| `OPERATOR` | the operator (first call in the field), no longer the callsign |
| `MY_STATE` | station State / province |
| `MY_CNTY` | `ST,County` from State and the typed County |
| `MY_GRIDSQUARE` | station grid square |
| `MY_CQ_ZONE`, `MY_ITU_ZONE` | the typed zones |

Empty values are omitted, as the exporter already does. `CONTEST_ID` is not
written for this contest: a special event is not a contest, and the field
comes from `cabrillo.contest`, which validation requires to be non-empty, so
the omission is a condition on the flag in the exporter, not something the
contest file can say. The file's `cabrillo.contest` is `SPECIAL-EVENT`; the
RUMlogNG packet's `contestname` uses the log's event name when one is set and
that string otherwise. *(My call.)* The worked station's State, the callbook's
name/QTH/grid and the Notes field export as they do for POTA. One file for the
whole log. No other contest's ADIF changes by a byte — the existing export
fixtures prove it, and this contest adds its own fixture.

### RUMlogNG broadcast

For an event log the per-log switch decides, not the app-wide setting alone:
contacts go out only when the app-wide broadcast is on *and* this log's switch
is on. ⇧⌘L (send the whole log) obeys the same rule. When it is off, the
RUMlog popover says so inline — "Special event log — not sent. Turn it on in
Contest Setup." — rather than claiming Ready. When a contact is sent, the
packet's `mycall` is the event call and `operator` is the operator.

### Names and history

- Default log name: `2026-12-16 WAS-250 W1AW-5` (date, event name or
  `SPECIALEVENT`, callsign). Saved file names already turn `/` into `-`
  (`CloudMirror.swift:111,133`); the `/` survives today only in an unsaved
  draft's display name and export stem (`LogDocument.swift:288-299`) and in
  the POTA export's file name. Those three follow the saved name's rule. The
  band map title uses the event name.
- Dashboard: an event log is listed in the contests table under its event
  name and callsign with its QSO count and no score, and is left out of the
  season totals and the SQP Challenge. Two logs with the same event name,
  callsign and year are one entry's duplicates, as two files for one party are
  today. *(My call; the smallest thing that keeps it visible without counting
  it as Tom's own contesting.)*
- Sidebar: QSO count and rate as for any log, plus POTA's "N states · N DX"
  line. No score figures.

## Verification

By test, build and log (Article 8):

- The contest file decodes and scores zero; a contact on every band/mode
  passes validation.
- ADIF fixture for an event log, byte-exact, with both calls and all `MY_`
  fields; the 22 existing export fixtures and the 288-entry golden corpus
  unchanged.
- Operator ≠ callsign in the N1MM packet; nothing sent with the per-log switch
  off, including ⇧⌘L.
- Saving Setup in an event log leaves the saved profile's callsign and
  operators untouched and updates county/zones.
- Cluster login call is the operator's for an event log and the callsign's for
  every other log.
- Spots: every existing party spot test passes untouched after the rewiring;
  an event log's self-spot command is `DX <kHz> <event call> <event name>`
  with the operator as poster; the hub is never on offer without a party; a
  POTA log can open the sheet.
- `W1AW/5` never puts a `/` in a default file name.
- Entry-row layout for all 50 parties and POTA is equal to today's.
- `{EVENT}` expands, and collapses cleanly when empty.

README (features, keyboard table if anything changes, test count), PARTIES /
PROVENANCE entries and the research folder ship with the behaviour.

## Open questions (named, not blocking)

1. Whether ARRL's upload utility wants one ADIF file per band/mode or accepts
   one file covering several. The guidelines say "individual band/mode
   ADIF-formatted log files" of each *station*. Tom's state coordinator knows.
   The app writes one file; splitting it is a later addition if asked.
2. "Call sign of station location used" is typed into ARRL's form at upload.
   The app does not record it. If Tom operates from someone else's station and
   wants it in the file, ADIF's `OWNER_CALLSIGN` is where it would go.

## Left to the builder

Names of the new schema fields; where exactly the per-log switch and the three
station rows sit in the Setup form; how the dashboard excludes the new family
from totals; the shape of the value the spot path takes in place of a party;
commit order (the spot rewiring and the schema additions each party-free and
first, then the contest file, then each behaviour, docs in the same commit as
the behaviour).

## Not verified by this work

Nothing here is tried on the air or against a live service: no spot is posted
to a real cluster or to pota.app, no packet is checked in a running RUMlogNG,
and ARRL's upload utility is not exercised. Tests, build and log only; Tom's
first event contacts are the live check.
