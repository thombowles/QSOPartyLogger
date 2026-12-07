# ARRL November Sweepstakes, CW and Phone (`arrlsscw`, `arrlssssb`) — 2027 Rules Research

Researched 2026-12-07 for the Mac contest logger. One document for the pair: the
sponsor writes one rules text for both weekends, and the two shipped files differ
only in id, name, mode class, Cabrillo contest name (and its pinned
`CATEGORY-MODE:`), and schedule — `gen_arrlss.py` writes both from one template
and asserts exactly that.

Raw text: [`arrlss_rules_2027.txt`](arrlss_rules_2027.txt) (documents `[1]`–`[8]`
below refer to it). The bank for the 2026 running,
[`arrlss_rules_2026.txt`](arrlss_rules_2026.txt), is kept and cited as "2026 bank".
All quotes are from rules **Version 2.2** unless marked otherwise.

## 1. Sponsor / sources

- Sponsor: ARRL (American Radio Relay League), Newington CT. contests@arrl.org.
- **Rules (current): "ARRL November Sweepstakes Rules", footer "Version 2.2"**,
  https://contests.arrl.org/ContestRules/SS-Rules.pdf — fetched 2026-12-07, HTTP
  Last-Modified Thu, 05 Nov 2026 14:49:25 GMT, 271794 bytes, PDF Author "Bourque,
  Paul, N1SFE", 10 pages. `[1]`. The PDF embeds four component documents whose
  own version lines did **not** move with v2.2: "Entry Categories for ARRL
  November Sweepstakes Version 1.6 – 20 Sep 2023", "Rules for Entry Version 1.3 –
  29 Nov 2023", "Log Submission Rules Version 1.01 – 30 April 2020", "Definitions
  and Glossary Version 1.06 – 15 Jul 2022".
- Superseded revision consulted: **Version 2.1** (PDF created 2024-01-04; fetched
  2026-08-17; 2026 bank `[1]`). Diff below.
- Sponsor's Sweepstakes page: https://www.arrl.org/sweepstakes — re-fetched
  2026-12-07. `[2]`. Still worded for 2026; several links now run through
  `web.archive.org/web/20260310190920`, i.e. the page reads as restored from a
  snapshot.
- Per-contest pages: https://contests.arrl.org/sscw/ and `/ssph/` ("Version:
  1.5.1, Revised: August 16, 2023"). `[3]`.
- Contest calendar: https://contests.arrl.org/calendar.php ("Version: 1.5.2,
  Revised: July 9, 2025"). `[4]`.
- "2026 ARRL November Sweepstakes Package" (PDF Author "Freedman, Max, N4ML",
  created 2026-11-05, 8 pages),
  https://www.arrl.org/files/file/Contest%20Rules%20PDFs/2026/2026_ARRL_November_Sweepstakes_Package.pdf.
  `[5]`. The page calls it "The current November Sweepstakes Information
  Package". It is a guide, not the rules; used for the category/precedence
  table, the off-time worked example and the CQ wording.
- Section list: https://contests.arrl.org/contestmultipliers.php?a=wve ("These
  are the names of the 85 W/VE sections used in ARRL contests", "Version: 1.2.0,
  Revised: May 12, 2023"). `[6]`.
- Cabrillo templates: https://www.arrl.org/cabrillo-format-tutorial `[7]`, and
  the 2025 package (2026 bank `[5]`). See section 12.
- Log submission: https://contest-log-submission.arrl.org — "Upload your log at
  contest-log-submission.arrl.org no later than SEVEN (7) days after the contest
  is over at 0259 UTC. Paper logs are not accepted."
- ARRL DXCC list, January 2026 edition: `arrl_dxcc_current_2026.txt` (for the
  W/VE entity codes, section 3).
- Same sponsor's 160 Meter rules, "Version 1.2b", two excerpts. `[8]`. Not
  Sweepstakes rules; a hint for one inference (section 3).

### What changed since v2.1 (Article 20)

Compared line by line (v2.1 from the 2026 bank against `[1]`). **No scoring,
exchange, dupe, band, mode or operating-time rule changed.** The app's rules are
the same under either revision; the code follows v2.2.

| Clause | v2.1 | v2.2 |
| --- | --- | --- |
| Log Deadline | "Paper log forms are available on the Sweepstakes web page." | "Paper logs are not accepted. For details, see the Sweepstakes web page." |
| Exchange | "The following six pieces of information must be sent in each contact" | "The following five pieces of information must be sent in each contact" (the list itself is unchanged, and always had five items) |
| Special Rules 3 | "3.1 See the HF Categories section for power sub-categories. 3.2 Single Operator (all power subcategories) 3.3 Single Operator Unlimited (all power subcategories) 3.4 Multioperator, Single Transmitter (High and Low Power) 3.5 School Club" | "3.1 Single Operator: QRP, Low Power (LP), and High Power (HP) 3.2 Single Operator Unlimited: QRP, Low Power (LP), and High Power (HP) 3.3 Multioperator, Single Transmitter: Low Power and High Power 3.4 School Club: no power subcategories 3.5 Power Subcategories 3.5.1 QRP – 5 watts PEP output or less 3.5.2 Low Power (LP) – 100 watts PEP output or less 3.5.3 High Power (HP) – 1500 watts PEP output or the maximum allowable power level established by the national licensing authority issuing the operator and/or station license, whichever is less." |
| 5.2 | "Multipliers: ARRL/RAC Sections plus Northern Territories. (See the ARRL Contest Multipliers List.)" | "Multipliers: ARRL/RAC Sections. (See the ARRL Contest Multipliers List.)" |
| 7.2 | "Plaques are available for top performance in a number of categories…" | "Plaques (if sponsored) will be awarded to the 1st Place station in each category and power subcategory in Section 3, in the areas listed below…" with new 7.2.1–7.2.4 (US, Canada, each ARRL Division, ten-entry minimum) |
| 8.2 | "Send paper logs to the ARRL, addressed to November SS CW or November SS Phone." | "Paper logs are not accepted. All logs must be submitted electronically in Cabrillo format." |
| Log Submission Rules | PLOG.1–PLOG.3 (paper forms, mailing, dupe sheet); LGDL.1 "For paper entries submitted by mail, submission date and time is determined from the postmark."; LGDL.3 "Logs not submitted or postmarked…" | One line: "PLOG.1. Paper logs are not accepted. All entries must be submitted electronically as described in ELOG.1 and ELOG.2."; the postmark sentence is gone; LGDL.3 "Logs not submitted…" |
| Glossary | has a "Dupe Sheet" entry | entry removed |

The 5.2 change is wording only: the Territories were already one section (TER)
in the 85-section list, and the list `[6]` is unchanged since May 12, 2023. The
package `[5]` says the same for last year: "For the 2026 Sweepstakes there is no
change in the Territory (TER) multiplier."

## 2. Dates and times for 2027, in UTC

- Formula `[1]`: "CW: First full weekend in November / Phone: Third full weekend
  in November / Contest Period: Begins 2100 UTC Saturday and runs through 0259 UTC
  Monday. Operate for a maximum of 24 hours out of the 30-hour period."
- Printed `[4]`, 2027 column: "SS CW … Nov 6-8", "SS Phone … Nov 20-22".
- 1 November 2027 is a Monday. The first full (Saturday + Sunday) weekend is
  6–7 November, the third is 20–21 November; each runs into Monday. **Formula and
  printed dates agree.** (The generator asserts the weekdays, the 30 hours, and
  that the starts are the first and third Saturdays whose Sunday is in November.)
- Concretely:
  - **CW: Sat 2027-11-06 21:00:00Z through Mon 2027-11-08 02:59Z** — shipped as
    `start 2027-11-06T21:00:00Z`, `end 2027-11-08T03:00:00Z`.
  - **Phone: Sat 2027-11-20 21:00:00Z through Mon 2027-11-22 02:59Z** — shipped
    as `start 2027-11-20T21:00:00Z`, `end 2027-11-22T03:00:00Z`.
  - The end is the first instant *after* the contest (the repo's exclusive-end
    convention, as `naqpcw_rules.md` records it): "runs through 0259" means the
    whole of minute 0259 is in, which is also what makes the period the
    sponsor's "30-hour period".
- Not yet confirmed anywhere else: the per-contest pages `[3]` still print only
  "2026: 2100Z, Nov 7 - 0259Z, Nov 9   Logs due: 0259Z Nov 16" and "2026: 2100Z,
  Nov 21 - 0259Z, Nov 23   Logs due: 0259Z Nov 30". The calendar is the sponsor's
  own page and the rules say "All dates are maintained in the ARRL contest
  calendar", so the dates ship; the missing second printing is OPEN QUESTION 1.
- Log deadlines by the rule ("SEVEN (7) days after the contest is over at 0259
  UTC"): CW 2027-11-15 02:59Z, Phone 2027-11-29 02:59Z. Not printed for 2027;
  not shipped as data.

## 3. Exchange

One form for everybody — there is no in-state/out-of-state split, and DX does
not take part for credit.

- "Exchange: The following five pieces of information must be sent in each
  contact: the sequential serial number of the contact, your precedence (type of
  station – A, B, Q, M, S, or U – see the Special Rules), your call sign, your
  check (the last two digits of the year the operator or station was first
  licensed), and the abbreviation for your ARRL or RAC section. It is highly
  recommended that you send the information in this order to avoid confusion.
  Your call sign must be included in the exchange transmitted to the other
  station."
- Example: "CQer: W1AW 123 A W9JJ 79 CT / Answer: 43 M W1AW 31 CT". Package:
  "Exchange example: 123 B K5OT 65 STX".
- **No RST.**
- Special Rules 4: "4.1 Serial Number - a consecutive contact number starting
  with 1"; "4.2 Precedence" (section 11); "4.3 Your call sign (the call sign must
  be included during the exchange)"; "4.4 Check 4.4.1 The last two digits of the
  year the operator or the station was first licensed 4.4.2 The same Check must
  be sent throughout the contest."; "4.5 Section – send and log the
  abbreviations in the ARRL Contest Multipliers List."
- Package on the check: "the last two digits of the year in which you were
  licensed (e.g., ‘02’ for 2002)" — two digits, leading zero kept.

### Who is W/VE

"Contacts: W/VE stations may only contact other W/VE stations for contest
credit." The Sweepstakes rules never list who that is:

- Objective: "Stations in the United States and Canada (including territories
  and possessions) exchange information with as many other US and Canadian
  stations as possible."
- Glossary: "W/VE stations: stations operating in the United States and District
  of Columbia with the exception of Alaska and Hawaii, and stations operating
  within the Canadian provinces and territories with the exception of the DXCC
  entities St. Paul Island and Sable Island. (Exception – See the Special Rules
  for Sweepstakes and the 160 Meter Contest regarding US possessions and
  territories.)"
- Glossary: "DX Stations: Any non-W/VE station. This includes US possessions and
  territories in the Caribbean and Pacific and St. Paul Island (CY9) and Sable
  Island (CYØ). Exceptions such as the status of Hawaii (KH6) and Alaska (KL7)
  are stated in the Special Rules for each contest."
- The Special Sweepstakes Rules then say nothing about Alaska, Hawaii or the
  possessions. The section list `[6]` has AK, PAC, PR and VI.
- The same sponsor's 160 Meter rules `[8]`, which the glossary names in the same
  breath, do enumerate: "Alaska (KL7 – AK) and Hawaii (KH6 – PAC), the Caribbean
  US possessions (KP1-KP5 - PR or VI), and all of the Pacific Ocean territories
  (KHØ-KH9 – PAC) participate as W/VE stations and count as ARRL sections."

Reading shipped (**ruleInference**, OPEN QUESTION 2): W/VE is the United States,
Canada, Alaska, Hawaii, every `KP1`–`KP5` entity and every `KH0`–`KH9` entity of
the ARRL DXCC list; St. Paul (CY9) and Sable (CY0) are out, in the glossary's own
words. `gen_arrlss.py` reads the entity codes out of `arrl_dxcc_current_2026.txt`
by prefix column and asserts 18 of them — 291, 001, 006, 110; KP: 182, 285, 202,
043; KH: 166, 020, 103, 123, 174, 197, 138, 009, 515, 297 — and that 211 and 252
are not among them.

One code is added that no sponsor sentence names: **105, Guantanamo Bay**. The
app's country file resolves every `KG4` callsign to Guantanamo (its record lists
the bare prefix), and the ARRL list prints no suffix-length rule to tell a
Guantanamo `KG4AA` from a stateside `KG4ABC`. Leaving 105 out would silently
drop every continental `KG4` contact and its section; leaving it in can only
credit a genuine Guantanamo station that somebody logged with a section. The
first failure is common and the second all but impossible, so 105 ships, named
in the same caveat.

## 4. QSO points by mode

- "Scoring: Each contact counts for 2 QSO points." / "5.1 QSO points: Each
  contact counts for two (2) points."
- One mode per weekend: "Use only CW during the CW weekend and Phone during the
  Phone weekend." A contact in the other mode is not a contest contact — shipped
  as a single mode class per file, so it is **invalid**, not zero-point.

## 5. Dupe rule

- "Each station may be contacted only once, regardless of band." (2.2)
- `dupe: {"scope": "contest", "locationSensitive": false}` — the key is the
  callsign alone. A second band is a dupe; so is a second contact where the
  station sent something different.

## 6. Multipliers

- "To calculate your final score, multiply the total QSO points by the number of
  ARRL and RAC sections you contacted." / "5.2 Multipliers: ARRL/RAC Sections.
  (See the ARRL Contest Multipliers List.)" / "5.3 Final score equals the total
  QSO points times the total multipliers contacted."
- **Once per contest** — the sponsor says "the number of … sections you
  contacted", and with one contact per station there is no band to count by.
  Package: "the number of different recognized locations (“multipliers”) is
  limited to the 85 ARRL and RAC sections."
- No cap other than the list's 85 ("Clean Sweep").
- One side only; nothing to state separately.

## 7. Bonus stations and bonus points

NONE. No bonus station, no bonus points, in the rules, the page or the package.
(Clean Sweep mugs and participation pins are awards, not score.)

## 8. Final-score multipliers

NONE. "Final score equals the total QSO points times the total multipliers
contacted." Power and category select the precedence letter and the entry class,
never a factor.

## 9. County-line / multi-county rules

Not applicable — no counties. A station sends one section. Nothing in the rules
lets a station send two, and the rules do not discuss changing section during
the contest ("The same Check must be sent throughout the contest" is the only
constancy rule, and it is about the check).

## 10. Valid bands

- "Bands and Modes: Use only the 1.8, 3.5, 7, 14, 21, and 28 MHz bands." →
  160, 80, 40, 20, 15, 10 m. No WARC bands, no 60 m, nothing at VHF.
- "6.1 There are no limitations on band changes in any category."

## 11. Categories

Rules, Special Rules 3 and the Entry Categories table (v1.6):

| Sponsor's category | Abbrev. (`[5]`) | Precedence | Cabrillo header (`[7]`) |
| --- | --- | --- | --- |
| Single Operator, QRP | SOQRP | Q | SINGLE-OP, NON-ASSISTED, QRP |
| Single Operator, Low Power | SOLP | A | SINGLE-OP, NON-ASSISTED, LOW |
| Single Operator, High Power | SOHP | B | SINGLE-OP, NON-ASSISTED, HIGH |
| Single Operator Unlimited, QRP | SOUQRP | U | SINGLE-OP, ASSISTED, QRP |
| Single Operator Unlimited, Low Power | SOULP | U | SINGLE-OP, ASSISTED, LOW |
| Single Operator Unlimited, High Power | SOUHP | U | SINGLE-OP, ASSISTED, HIGH |
| Multioperator, Single Transmitter, Low Power | MSLP | M | MULTI-OP, ASSISTED, LOW |
| Multioperator, Single Transmitter, High Power | MSHP | M | MULTI-OP, ASSISTED, HIGH |
| School Club | S | S | MULTI-OP, ASSISTED, HIGH, `CATEGORY-STATION: SCHOOL` |
| Checklog | — | n/a | — |

- Precedence, rule 4.2: "“Q” for Single Operator, QRP / “A” for Single Operator,
  Low Power / “B” for Single Operator, High Power / “U” for Single Operator
  Unlimited, High Power, Single Operator Unlimited, Low Power and Single Operator
  Unlimited, QRP / “M” for Multioperator, High Power or Multioperator, Low Power /
  “S” for School Club".
- Multioperator QRP is not a category (table: "Multioperator, Single Transmitter
  — QRP: No"). School Club has "No power sub-categories".
- Power: "QRP – 5 watts PEP output or less", "Low Power (LP) – 100 watts PEP
  output or less", "High Power (HP) – 1500 watts PEP output or the maximum
  allowable power level established by the national licensing authority…".
- Every category is one transmitted signal ("Only one transmitted signal is
  permitted at any time"; templates: `CATEGORY-TRANSMITTER: ONE`), all bands
  (`CATEGORY-BAND: ALL`).
- **Limited Antennas Overlay**: "Any Single Operator or Single Operator Unlimited
  entrant can enter using the Limited Antennas Overlay." No sponsor document
  read — rules, page, package, tutorial, upload form (2026 bank `[9]`) — prints a
  Cabrillo `CATEGORY-OVERLAY:` token for it, and the Cabrillo specification's own
  list (CLASSIC, ROOKIE, TB-WIRES, YOUTH, NOVICE-TECH) has none. Not offered;
  KNOWN LIMITATION 5.
- Shipped `categories`: operator SINGLE-OP / MULTI-OP / CHECKLOG; assisted
  NON-ASSISTED / ASSISTED; power HIGH / LOW / QRP; transmitter ONE; station
  FIXED / SCHOOL; band ALL; no overlay.
- The sent precedence is **derived** from those axes (`derived.categoryTable` on
  the `precedence` element), one row per sponsor row above, School Club first
  because its header is otherwise a Multioperator High Power one. Multioperator
  QRP and Checklog derive nothing.

## 12. Cabrillo `CONTEST:` header

- **`ARRL-SS-CW`** and **`ARRL-SS-SSB`** — the sponsor's own templates:
  `[7]` ("CONTEST: ARRL-SS-CW" under "CW TEMPLATES", "CONTEST: ARRL-SS-SSB" under
  "PHONE TEMPLATES"), and the 2025 package: "CONTEST: ARRL-SS-CW [or ARRL-SS-SSB
  for Phone Sweepstakes]" (2026 bank `[5]`).
- `CATEGORY-MODE:` — "CW [or SSB for Phone Sweepstakes]". Pinned in each file.
- `LOCATION:` — the entrant's section ("LOCATION: CT [Replace with your
  information]"; the 2025 package's template: "[CHANGE TO YOUR ARRL/RAC SECTION,
  or DX for DX]").
- QSO line, sponsor's template `[7]`:
  `QSO: 14000 CW 2009-11-07 2100 W1AW          1 M 38 CT K8MM        1 Q 92 MI`
  with the key "A= Operating frequency … B= Mode. In the CW Sweepstakes, use CW;
  in the Phone Sweepstakes, use PH. … E= Your call. F= Your QSO #. G= Your
  precedence. H= Your check … I= Your ARRL Section J= The call of the station you
  worked. K= Their QSO number to you. L= Their precedence. M= Their check. N =
  Their ARRL Section." The 2025 package prints the same line dated 2024-11-03.
  **The call sign appears once on each side** — columns E and J. The exchange's
  "your call sign" is not a further column: both files set
  `cabrillo.callEchoColumn: false`, so the declared `call` element writes
  nothing of its own and the line has the template's fourteen fields.
- Provenance note: the 2026 package `[5]` dropped the templates and sends
  entrants to wwrof.org/cabrillo/ and arrl.org/cabrillo-format-tutorial. The
  tutorial page is therefore the current sponsor printing; its captions are
  legacy ("150 watts or less", 2009 dates) and are not used for anything but the
  header tokens and the line layout.
- "ELOG.1. The official ARRL format for electronic logs is the Cabrillo format
  (wwrof.org/cabrillo)." "ELOG.4. Multioperator logs must include the complete
  list of operators in the Cabrillo OPERATORS: field."

## 13. Section list (no county list)

- 85 sections, abbreviations of two or three letters — `[6]`, re-fetched
  2026-12-07 and compared by `gen_arrlss.py` against the bundled
  `Resources/Data/arrl_sections.json` (the built-in `sections` token set): same
  85 abbreviations. Nothing is retyped; the contest files name the built-in set.
- Irregular ones worth a spot check: `TER` Territories (Yukon, Northwest
  Territories and Nunavut — "should continue to send TER"), `GH` Golden Horseshoe
  (was GTA), `PAC` Pacific (Hawaii and the Pacific territories), `MDC`
  Maryland-DC, `NLI` New York City-Long Island, `EB` East Bay, `WTX` West Texas,
  `ONE`/`ONN`/`ONS` the Ontario split. Not sections: `TX`, `NY`, `YT`/`NT`/`NU`,
  `MAR` (removed 2023), `GTA` (renamed 2023).
- No 2027 multiplier announcement exists yet: the page `[2]` still reads "NOTE:
  No Changes to Sweepstakes Multipliers for 2026." Part of OPEN QUESTION 1.

## Operating time (the rule with no Article 15 slot)

- "1.1 All stations may operate no more than 24 of the 30 hours, including
  listening and transmitting. Off times must be at least 30 minutes long. The
  operating period begins with the first contact, after which each off time must
  be at least 30 minutes long until 24 hours have been completed."
- "1.2 Contacts logged after 24 hours of operation will not be counted toward the
  final score, there is no penalty for including those contacts in a submitted
  log, and the station contacted is eligible to receive credit for the contact."
- Glossary: "Off Time: A period during which no contacts are logged. Unless
  otherwise specified, to count as off time, there must be at least 30
  consecutive minutes in the log without a contact. During off time, operators
  may not listen to contest activity."
- Package `[5]`, the worked example the tests pin: "the log must show a minimum
  of 30 consecutive minutes without operating (seconds are ignored) or that
  period will not be counted as off time. For example, the period in a log
  without contacts in minutes 0115 through 0144 (30 consecutive “empty” minutes)
  counts as off time. The period of 0115 to 0143 is 29 empty minutes and will not
  count as off time at all – off time must be at least 30 minutes long. Let’s say
  it another way: If your last QSO before the break is at 0114, then the next QSO
  should not resume until 0145 or later."
- Applies to "All stations" — no category condition.
- Shipped: `operatingTime: {"maxMinutes": 1440, "minOffMinutes": 30}`.

## 14. Engine shapes to watch

1. **The exchange's call sign is a declared element with no Cabrillo column.**
   The exchange is five elements in the sponsor's send order — `serial`,
   `precedence`, `call` (kind `callEcho`), `check`, `section` — so the entry
   row and the messages know the call goes between precedence and check:
   `{EXCH}` keys `A <call> 71 NTX` (`ContestEntryForm.exchangeMacro`). By
   default `CabrilloExporter.columns` writes a `callEcho` element as a 13-wide
   column on each side (`Sources/Core/Export/CabrilloExporter.swift:227-230`),
   which would make the line `… W1AW 1 M W1AW 38 CT K8MM 1 Q K8MM 92 MI` —
   sixteen fields where the sponsor's template has fourteen. Both files
   therefore set `cabrillo.callEchoColumn: false` (schema commit `e18cf9f`):
   the call column every line already has stands for the echo. The generator
   counts the fields the exporter will write and asserts them equal to the
   template's, and the tests pin the sponsor's two lines byte for byte.
2. **One side, decided by callsign.** `wve` is `dxccIn` over the codes of
   section 3 for both the entrant and the worked station. A call no side claims
   is out of scope (`ScoreEngine+Contest.swift:59`) yet still written to the
   Cabrillo file, which is the sponsor's "no penalty" posture for a contact that
   cannot count. No `dx` side and no pairing: the sponsor defines no DX entrant.
3. **Dupes ignore the band and the received exchange** — the first contest here
   whose dupe key is the callsign alone.
4. **Sections once per contest**, though the log spans six bands: a section
   worked again on another band from another station is not a new multiplier.
5. **The precedence is derived, not typed.** `derived.categoryTable` is what
   `ContestEntryForm.sentValue` sends when Contest Setup holds no precedence of
   its own (a typed value wins), so a low-power, non-assisted single operator
   sends `A` without typing it, and the default messages key `{SERIAL} {EXCH}`
   (`MessageSets.defaults(for:sideID:)`). A School Club entry is recognised by
   `CATEGORY-STATION: SCHOOL`.
6. **Check is two digits, as typed** — `05` stays `05`; it is not a number.
7. **24 of 30 hours.** The engine measures time over the rows that count
   (in mode, in scope, complete), so a logged no-credit contact inside a break
   does not break it, where the glossary counts any logged contact
   (`ScoreEngine+Contest.swift:72`, KNOWN LIMITATION 3). It counts the minutes
   from each session's first contact to its last (`OperatingTime.swift:50`); the
   sponsor prints no arithmetic for the on time, only for the off time (OPEN
   QUESTION 4). Rows past 24 hours stay in the file (rule 1.2).
8. **Mode column.** The sponsor's key says CW or PH. An FM phone contact on 10 m
   is written `FM` by `CabrilloExporter.cabrilloMode`; cosmetic, KNOWN
   LIMITATION 6.
9. **The schedule is not enforced.** A row timestamped outside the window scores
   like any other, as everywhere in the app.
10. **Twins.** Everything above is identical for the two files; only id, name,
    mode class, `cabrillo.contest`, `cabrillo.categoryMode` and `schedule`
    differ, and the generator fails if anything else does.

## Open questions and known limitations (as shipped in `notes`)

`verified: partial` — two items are unconfirmed (1, 2) and four are things the
app cannot do or had to choose (3–6). The numbered text lives in
`gen_arrlss.py` and is copied into each file's `notes` and `caveats`.

1. provenance — 2027 dates printed on the calendar only; no 2027 multiplier
   note yet.
2. ruleInference — who is W/VE (and Guantanamo's code).
3. scoreAffecting — a logged no-credit contact does not interrupt off time.
4. ruleInference — how the 24 hours of on time are counted.
5. cosmetic — the Limited Antennas Overlay cannot be claimed in the file.
6. cosmetic — FM rows are written `FM`, not `PH`.

## Call history and station memory (hints, not rules)

Not from the sponsor, and never a rule (Constitution, Article 1): what the app
may *offer* for a station, grey, into the check and section fields.

- **What is the station's to keep.** The check ("the last two digits of the
  year first licensed") and the section. Never the serial number, and never
  the precedence: it follows this year's power and operating arrangement,
  not the station.
- **The N1MM community's files**, one per weekend, both read 2026-12-07 in a
  browser and banked in `n1mm_contest_callhistory_verify.json` (mechanics in
  `n1mm_callhistory.md`); both are `!!Order!!,Call,Sect,State,CK,Exch1,`:
  - CW: `SSCW.txt` (listed 2026-11-02, 13200 stations), prefix `SSCW`, token
    `SSCW`. The prefix also claims an older `SSCW_new.txt` (2025-11-03),
    which the newest-first listing puts second. Some checks are one digit
    (`3`) or `-1`; the check's validator wants two digits, so those rows
    offer a section and no check.
  - Phone: `SSSSB_002.txt` (listed 2026-11-19, 13238 stations), prefix
    `SSSSB`, token `SSSSB`; checks zero-padded.
  `section` ← Sect, `check` ← CK. Exch1 — where a precedence would be — is
  filled in one row of the CW file and is not mapped; State is not mapped.
- **Your own logs first.** An earlier running's log of the same weekend
  offers the check and section you copied; from any other contest only a
  section carries over (so the CW weekend's check is not carried to the
  Phone weekend two weeks later — the Phone file supplies it). The file
  ranks last.
