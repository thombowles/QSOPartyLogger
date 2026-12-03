# Linked copies between open contest logs — design

**Date:** 2026-12-02 · **Status:** draft, awaiting Tom's approval

## Intent

On a weekend where several QSO parties run at once, KE5CW has one log open
in-state and others open out-of-state — the example is 19 September 2026,
Texas QSO Party in-state with Washington's Salmon Run out-of-state. A
Washington station worked for the Salmon Run is also a valid Texas QSO Party
contact (an in-state station works all comers, and `WA` is a state). Today
that contact is typed twice: once in the Salmon Run tab with its county, once
in the TQP tab as `WA`.

Tom's words: *"If any one of the open contests are 'in state' then replicate
the QSOs from the relevant 'out of state' contests."* The copy must stay
**linked** to its original (decided 2026-12-02): a busted call fixed in one
log must not stay busted in the other.

## Goals

- A contact logged in an out-of-state log is copied into every open in-state
  log that can take it, with the received location translated from the
  county to its state.
- The copy follows its original: delete or ⌘Z the original and the copy
  goes; edit the on-air facts and the copy changes.
- The operator is told, by the entry row, what happened each time — copied,
  or not copied and why.
- No sponsor's rules are guessed. Whether the in-state party can take the
  contact is answered by that party's own definition.

## Non-goals

- **The other direction.** A contact logged in the in-state tab as `WA`
  carries no county, so it cannot become a Salmon Run row.
- **Catching up.** Contacts logged while the in-state log was closed are not
  back-filled when it opens. (A later "copy what I missed" command is
  possible; it is not this change.)
- **Out-of-state to out-of-state.** A Washington station is nothing to a
  third party's out-of-state log.
- **Deduplicating RUMlogNG.** Both rows are broadcast, exactly as when both
  are typed by hand today.
- No change to scoring, Cabrillo, ADIF, or any party JSON. No `.qplog`
  schema change.

## Anti-goals

- A copy that the in-state sponsor would not accept (outside its hours, a
  band or mode it does not run, an exchange element nobody copied).
- A copy the operator did not see happen.
- A stale bundled schedule silently switching the feature off on contest day.

## How the relevant parts work today

- Every tab is its own `LogDocument` (`Sources/App/LogDocument.swift`) in its
  own `NSWindow`; documents know nothing of each other. `MainView.onAppear`
  wires each document's services.
- `LogDocument` has four undoable mutations — `append`, `remove`,
  `update(qso:)`, `update(qsos:)` — and reports each through a single
  `qsoObserver: ((QSOChange) -> Void)?` closure (`.added`, `.removed`,
  `.replaced`). Undo and redo come back through the same mutations.
  `MainView` sets that closure to feed `QSOBroadcaster` (RUMlogNG).
- Saving does not depend on undo. `MainView` writes the log through to disk
  on every row change — `.onChange(of: document.log.qsos)` calls
  `autoSaveAfterChange()`, which saves the `NSDocument` directly and skips a
  draft that has no file yet. An undo registration additionally marks the
  document edited. *(Corrected 2026-12-02 after the design review: the
  first draft said undo registration was the only route to a save.)*
- Whether that `.onChange` runs for a tab that is not in front is
  **unproven** — a background tab's window is ordered out.
- `QSO.groupID` is "shared by all rows created from a single on-air
  contact"; county-line rows share one. Row `id`s are unique.
- `ContestLog.sideID == PartyLowering.insideID` is the in-state side;
  `ContestLog.myLocation.sentExchanges` are my sent counties.
- `PartyDefinition.state(forCounty:)` gives a county's state, including the
  multi-state parties (7QP, New England). `ExchangeParser.parse(_:party:role:)`
  with `role: .inState` is what the entry row uses to accept a state token.
- `PartyDefinition` carries `validBands`, `allowedModeClasses`,
  `excludedRawModes`, `schedule`, `exchangeIncludesSerial`,
  `exchangeIncludesName`, `memberExchange`, `hasHomeRegion`.
- `CountyLineExpander.expand(entry:myLocs:theirLocs:)` builds the rows for
  one contact. `DupeChecker` answers dupe questions under the party's rule.
- `EntrySection` has a notice strip under the entry row for inline status.

## Approaches

**Tying a copy to its original**

1. **Shared `groupID` — chosen.** The copy's rows carry the original's
   `groupID`. The field already means "one on-air contact", which is exactly
   what the two rows are. No schema change; the tie is in both files, so it
   survives closing and reopening.
2. *A new optional "copied from" field on `QSO`.* More explicit and could
   drive a badge, but it changes the saved row for something `groupID`
   already answers. Not needed for any behaviour below.
3. *Match by call + band + mode + time.* Rejected: correcting the call breaks
   the very match the correction needs.

**Who copies**

One sensible way: an app-level linker that knows the open documents and
listens to their `QSOChange` feed, with the decision itself a pure function
in Core. Copying inside `EntryFlow.logContact` was rejected — it never sees
edits, deletes or undo, so it cannot be linked.

**Undo in the receiving tab**

1. **Linker changes stay off the receiving tab's undo stack — chosen.** ⌘Z
   in each tab undoes only what was done in that tab. The receiving window
   is told to save. Cost: a copy cannot be removed with ⌘Z from the
   in-state tab; it is deleted by hand.
2. *Linker changes go on the receiving tab's undo stack.* Rejected: ⌘Z in
   the in-state tab would remove a copy instead of the last contact typed
   there, could bring back a copy whose original is gone, and could revert
   a call correction in both logs from the tab where it was not made.

## Design

### Core: `ContactCopy` (pure, `Sources/Core/Engine/`)

Answers one question without touching a document: *given this contact in
this source log, what rows — if any — belong in that target log?*

Input: the source rows of one contact (same `groupID`), the source log and
party, the target log and party. Output: either the rows to add, or a typed
reason for not copying.

A target takes a copy when **all** of these hold; the first that fails is
the reason reported:

| # | Condition | Reason when it fails |
| --- | --- | --- |
| 1 | Source party has a home region and the source log is on its outside side | (not a source — silent) |
| 2 | Target party has a home region and the target log is on its inside side, with at least one sent county | (not a target — silent) |
| 3 | Both logs have the same station callsign | (silent) |
| 4 | The source rows' received location is a county of the source party | (silent — a non-county row has no state to give) |
| 5 | That county's state (`state(forCounty:)`) parses as a non-county location for the target with `role: .inState` | `stateNotAccepted` |
| 6 | Target exchange needs nothing the source never copied: no serial, no name, no member element | `needsExchange(element)` |
| 7 | Band is in the target's `validBands` | `bandNotRun` |
| 8 | Mode class is allowed and the raw mode is not excluded by the target | `modeNotRun` |
| 9 | The time is not in an off period of the target (see below) | `notRunning` |
| 10 | The contact would not be a dupe in the target under the target's own dupe rule | `dupe` |

**Off period (condition 9).** If the target has no schedule, or the contact
time falls inside one of its windows, it passes. If it falls outside every
window but within 24 hours of one (before its start or after its end), the
party is on this weekend and off the air right now — it fails. If it is
further than that from every window, the bundled schedule is for another
date (a stale year, or practice) and the app cannot know — it passes. *(My
call: this is what keeps a year-old schedule from disabling the feature
while still respecting TQP closing at 0200Z when the Salmon Run runs to
0700Z.)*

**The rows produced.** Built with `CountyLineExpander` so a county-line
in-state operator gets one row per sent county:

- `groupID`: the original's. Row `id`s: fresh.
- `timestampUTC`, `call`, `band`, `modeClass`, `rawMode`, `freqKHz`,
  `rstSent`, `rstRcvd`, `posture`, `notes`, `theirPotaRefs`: from the
  original.
- `myLoc`: the target log's sent counties. `myPotaRefs`: the target log's.
- `theirLoc`: the state token. A county-line original whose counties lie in
  **one** state yields one state; in two states (possible in 7QP / New
  England) it yields no copy, reason `stateNotAccepted`. *(My call.)*
- No serial, name, member element or callbook stamp.

`ContactCopy` also exposes the **shared facts** of a contact — call, band,
mode class, raw mode, frequency, time, both RSTs — as the one list the
linker syncs on edit.

### App: `LogLinker` (`Sources/App/`)

A `@MainActor` shared object, in the manner of `RadioController.shared`.

- **Registration.** Each log window registers its document in
  `MainView.onAppear` with two closures — one that makes that window keep
  what the linker just changed, one delivering a notice to that window —
  and unregisters in `onDisappear`. Held weakly.
- **Linker changes stay off the receiving tab's undo stack.** Every
  mutation the linker makes in another document passes `undoManager: nil`.
  ⌘Z in a tab therefore only ever undoes what was done in that tab; the
  originating tab's undo and redo carry the copy with them through the
  feed. *(Decided after the design review — see Approaches, "Undo".)*
- **Keeping the change.** After each linker mutation the receiving window's
  "keep" closure runs: it saves the document through to its file exactly as
  `autoSaveAfterChange()` does, and where the log has no file yet it marks
  the document edited (`updateChangeCount(.changeDone)`) so closing it
  asks. The linker calls this itself rather than relying on the receiving
  window's `.onChange`, which is unproven for a tab that is not in front. A
  copy is never left only in memory in a document that looks saved.
- **Feed.** `MainView`'s existing `qsoObserver` closure calls the linker as
  well as the broadcaster. `LogDocument` keeps its single observer.
- **On `.added` in a document:** group the rows by `groupID`; for every
  *other* registered document, ask `ContactCopy`. Rows → `append` them to
  the target. If the target already holds rows with that `groupID`, do
  nothing — this is what makes redo and undo-of-delete safe to replay.
- **On `.removed`:** for each `groupID` that now has **no** rows left in the
  source log, remove the rows with that `groupID` from every other
  registered document where they are copies (the target is an inside-side
  log and the changed document is not).
- **On `.replaced`:** for each edited row, in every other registered
  document, rows with the same `groupID` get the shared facts from the
  edited row where they differ — **either direction**, so fixing the call in
  whichever tab is in front fixes both. *(My call; "linked" as Tom asked
  for, applied to the facts both rows share.)* After an edit to an
  original, its copy is re-checked against conditions 5–9; a copy that no
  longer qualifies is removed with a notice. An edit never **creates** a
  copy. *(My call: a copy the operator removed on purpose must not
  reappear because the original was touched.)*
- **Re-entrancy.** Changes the linker itself makes arrive back through the
  feed. A flag set for the duration of the linker's own mutations makes it
  ignore them; "apply only where different" is the second guard.
- **Off switch.** `AppSettings` gains one Bool, default **on**. Off, the
  linker does nothing at all — including for edits and deletes.

### Undo, as the operator meets it

- ⌘Z in the out-of-state tab right after logging: the original goes, and so
  does the copy. Redo brings both back.
- ⌘Z in the in-state tab never touches a copy the linker put there. It
  undoes the last thing done **in that tab** — the last contact typed
  there, the last edit made there.
- A copy is removed on its own by deleting it by hand in the in-state tab
  (that delete is the operator's, so ⌘Z there restores it). The original is
  left alone; it is still a valid Salmon Run contact.
- A call corrected in either tab is corrected in both; ⌘Z in the tab where
  the correction was made reverts both.

### What the operator sees

One line in the entry row's notice strip of the tab the contact was logged
in, replaced by the next contact's line and dismissible like the strip's
other notices:

```
↳ Also logged in TQP as WA
↳ Not copied to TQP — already worked there on 20 m CW
↳ Not copied to TQP — not on the air right now
↳ Not copied to TQP — it needs a serial number
↳ Not copied to TQP — it does not run 60 m
```

Party named by the short label the band map title uses
(`LogDocument.contestShortLabel`). Silent reasons (conditions 1–4) show
nothing. With two in-state targets the line names each.

**⌥⌘L** toggles the setting from the log window, and **Help › Copy
Contacts to In-State Logs** does the same from anywhere. The menu item has
no checkmark: a menu toggle bound to a setting reads the real preferences
at launch, before the test bundle redirects them (the 2026-08-15 lesson).
The notice strip says which way it went — `Copying contacts to in-state
logs is off (⌥⌘L)`. *(Amended while planning, 2026-12-02; ⌥⌘L confirmed
free.)*

## Constraints

- Constitution rule 9: the toggle has a keyboard path. Rule 8: README
  features, keyboard table and test count ship in the same commit. Rule 7:
  verified by test, build and log.
- `Sources/UI/` gets no party-specific branching; every rule is read from
  `PartyDefinition`.
- `MainView`'s left pane is at its type-checker budget — the notice goes in
  through `EntrySection`'s existing strip.
- App launch must not touch `AppSettings.shared` before the test redirect.
- Tests run without windows where possible: `ContactCopy` entirely; the
  linker against bare `LogDocument`s with stand-in undo managers (setup
  steps with `undoManager: nil`, per the UndoManager-groups lesson).
- Regression tests are proven red first.

## Left to the builder

- Names (`ContactCopy`, `LogLinker`), file split, and the notice's exact
  wording and icon.
- How the "keep" closure reaches its window's `NSDocument`, and proving by
  log that a copy made into a tab that is not in front reaches its file.
- Whether the off-period margin is a named constant or a parameter.
- Which `DupeChecker` entry point answers condition 10.

## Calls I made for Tom to check

1. Edits to the shared facts sync **both ways**; deletes go original → copy
   only.
2. An edit never creates a copy; only logging (or redo) does.
3. Off-period rule: skip only within 24 h of a scheduled window; otherwise
   copy.
4. In-state party needing a serial or name: skipped with a notice, never
   invented.
5. Both rows still go to RUMlogNG.
6. On by default, **⌥⌘L** toggles.
7. Nothing is back-filled for contacts logged while the in-state log was
   closed.
8. ⌘Z in the in-state tab does not remove a copy; ⌘Z in the tab where the
   contact was logged removes both.

## Amendments after the whole-branch review (2026-12-02)

Five gaps the review found, closed in the same branch. Each changes
behaviour described above; where they disagree, this section wins.

1. **A log from another date is not a target** (new condition, after 9).
   If the target log already holds contacts and the nearest is more than
   72 hours from this one, nothing is copied: reason `otherEvent`, notice
   `Not copied to TQP — that log is from another date`. Last weekend's
   finished log left open as a tab, or last year's opened for reference,
   used to pass the off-period rule (more than 24 h from every window reads
   as a stale schedule) and receive — and auto-save — copies. An empty
   target has no date to be from and is unaffected, so a fresh pair of logs
   can still be tried out of season.
2. **A copy the linker removed comes back when the original qualifies
   again.** "An edit never creates a copy" stands for copies the operator
   deleted and for contacts that were never copied. But a copy removed
   *because an edit disqualified it* is remembered for the session, and a
   later edit that qualifies — the ⌘Z of that very edit — restores it.
   Otherwise a slip in the out-of-state tab, undone, cost the in-state log
   a good contact for good.
3. **The strip is never stale.** Every change made in a tab leaves that
   tab's strip saying what that change did, which may be nothing: the line
   from the previous contact is cleared. An in-state tab closed by accident
   no longer leaves "Also logged in TQP as WA" on screen while later
   contacts go uncopied.
4. **A copy that could not be saved says so.** The receiving document is
   marked edited before the save in every case, so a failed save leaves a
   log that asks on close, and the failure is shown in that log's strip.
5. **Only an original and its copy are kept in step.** Two logs that merely
   share ids — a log and its File › Duplicate — are not a pair; an edit to
   one is no longer written into the other.
