# CWops Test (CWT) — Rules Research

Researched 2026-12-07 for Mac contest logger implementation, at KE5CW's
request. Not a State QSO Party — a standing one-hour CW contest held four
times every week. The Article 15 template is applied with the county sections
answered honestly: this contest has no counties, no dated schedule (Article 19
as amended 2026-12-07), and **one exchange element that is a member number for
a member and a place for everyone else**.

## 1. Sponsor / sources

- Sponsor: **The CW Operators Club (CWops)**, cwops.org. CWT Manager: VE3KI.
- **Rules**: "CWops Tests (CWT)", https://cwops.org/cwops-tests/ — no revision
  marker is printed; the page carries the "2026 CWops Test (CWT) Schedule"
  table. Fetched 2026-12-07, banked as
  [`cwt_rules_2026.txt`](cwt_rules_2026.txt).
- **The sponsor's 2026 calendar**: `CWOPSCWT2026.ics`, linked from the rules
  page ("Add / Download CWT Calendar 2026 (.ics)"), fetched 2026-12-07 and
  banked as [`cwt_calendar_2026.ics`](cwt_calendar_2026.ics). Four weekly
  recurring events, each 60 minutes.
- **Log submission: none.** "Report results by time segment: CWT-1300,
  CWT-1900, CWT-0300 or CWT-0700 … everyone can post results on the
  https://3830scores.com/ website."
- WA7BNM contest calendar, contest id 498 (fetched 2026-12-07): Cabrillo name
  `CW-OPS`, banked in
  [`weekly_tests_cabnames_2026.txt`](weekly_tests_cabnames_2026.txt).
- Behaviour reference only, never rule authority: N1MM Logger+'s notes on its
  `CWOPS` log type ("Each 1-hour segment is a separate contest"; "Call history
  lookup for member numbers in the Sect or Exch1 field of the call history
  file is supported"), banked in
  [`n1mm_weekly_tests_2026.txt`](n1mm_weekly_tests_2026.txt).
- **Call history file**: the N1MM listing's `CWOPS_*.txt` series
  (`CWOPS_4047.txt`, listed 2026-12-04, 3,594 calls; comment line `# CWOPS`;
  `!!Order!!,Call,Name,Exch1,UserText`). Exch1 holds what the station sends:
  a member number for 2,390 calls, a state, province or country prefix for
  most of the rest, `CWA` for 38, nothing for 481.

## 2. Dates and times, in UTC

> "CWops Tests, or CWTs, are 60 minutes in duration and held on Wednesday and
> Thursday every week. There are now four events each week, at times that
> favor different geographic areas."

> "Every Wednesday at 1300 – 1400z and 1900 – 2000z, and every Thursday at
> 0300 – 0400z and 0700 – 0800z.
> Note: The exact dates for CWT each week are posted in the above table."

A standing formula **and** a table of dates. `gen_cwt.py` rebuilds the table
from the formula and compares it cell by cell:

- The sponsor's own calendar file is the formula exactly: four `FREQ=WEEKLY`
  events — Wednesday 1300Z and 1900Z from 2026-01-07, Thursday 0300Z and
  0700Z from 2026-01-01, until 2026-12-31 — with no exception dates.
- The table lists every Wednesday–Thursday pair of 2026 and nothing else,
  **with one cell different: May, week 1, is printed "7-8"** — a Thursday
  and a Friday. The Wednesday and Thursday were 6–7 May; the table's own
  next row reads "13-14", and the calendar file has the 6th. Read as a
  misprint, in a week now past; the generator asserts it is exactly that
  one cell, so a second difference or a correction stops it.

Shipped as `weeklySessions`: **Wednesday 1300–1400Z**, **Wednesday
1900–2000Z**, **Thursday 0300–0400Z** (Wednesday evening in North America) and
**Thursday 0700–0800Z**, 60 minutes each.

## 3. Exchange

> "Call “CQ CWT”. Exchange: Just send your First Name and CWops member number.
> Non-members will send First Name, and State, Province, or DX Country prefix."

> "CW Academy students exchange: CWA, in place of State, Province or DX
> Country prefix."

- **Name, then one more element.** No RST, no serial number.
- The second element is **a CWops member number** for a member and **a state,
  a province or a DX country prefix** for a non-member — or the literal
  **`CWA`** for a CW Academy student. One slot, two readings: N1MM's CWOPS
  window has a single "Nr or S/P/C" field for it.
- Every entrant sends the same shape, so there is no home region.
- The sponsor prints no table of states or provinces; the usual 50 + DC and
  the thirteen provinces and territories are accepted.

## 4. QSO points by mode

> "counting 1 point per QSO"

CW only — the club's whole subject, and the contest's name.

## 5. Dupe rule

> "(work a station once per band only)"

## 6. Multipliers

> "multiply total points by the number of unique callsigns worked. If you had
> 75 QSOs with 40 different callsigns, your score is 75 x 40 = 3000 points."

- **Every different callsign worked is one multiplier, once for the whole
  session.** Working the same station on a second band is a second point and
  no new multiplier.
- **The member number, the state and the prefix count for nothing.**
- One rule for every entrant — member or not; there is no inside or outside
  (Article 16 is answered, not assumed).
- No cap.

## 7. Bonus stations and bonus points

**NONE.** The year-end participation awards count sessions entered (ten
contacts from North America or Europe, five from elsewhere); that is not a
score item.

## 8. Final-score multipliers

**NONE.** Power is a class: "State which power class: QRP, LP, HP. If
applicable, check the SO2R and/or Remote operation checkbox(es)." The rules
print no wattages for the three classes.

## 9. County-line / multi-county rules

Not applicable — no counties.

## 10. Valid bands

> "Six bands are used – 10, 15, 20, 40, 80 and 160m. Suggested frequencies are
> from 28 to 45 kHz from the band edges. However, this range should not be
> considered a limit …"

Six bands; no WARC, no 6 m. The frequency range is a suggestion.

## 11. Categories

QRP, LP and HP power classes (Cabrillo `CATEGORY-POWER`). SO2R and Remote are
check-boxes on the 3830 form, and a CW Academy student "should select “Academy
Single OP” under class when logging results on 3830" — neither has a Cabrillo
field.

Assistance is unrestricted: "Packet, Skimmer, and Reverse Beacon systems are
allowed, as is self-spotting."

## 12. Cabrillo `CONTEST:` header

`CW-OPS` — the WA7BNM registry's name (Article 1's stated exception: the
sponsor takes no logs and prints no token). The export exists for the
operator's own records. A member's own exchange is a number, which is not a
place, so `LOCATION:` is written from the station profile's state instead.

## 13. County list

None. `counties: []`.

## 14. Engine shapes to watch

1. **Weekly sessions, no dates** — `weeklySessions`, four of them; each
   session is its own history record, as the sponsor reports "by time
   segment".
2. **A member number in the location slot** — `locationAcceptsMemberNumber`,
   new with this contest: the location field takes one to five digits beside
   states, provinces and DX prefixes, received and sent. The banked call
   history's largest number is five digits long.
3. **DX is a country prefix** — `dxStyle: "prefix"`, and `CWA` rides as a
   declared alias (`dxTokenAliases`), not a guess. The literal `DX` is
   accepted as well: nothing counts this element, and a log has to be able to
   take what a station actually sent.
4. **Callsign multipliers, once** — `classes: ["callsign"]`,
   `countScope: "once"`, both sides.
5. **`CQ CWT`** — `cqLabel: "CWT"`, the sponsor's own words.
6. **Call history** — the `CWOPS` series prefills the name and the number (or
   place) by callsign.
7. **Not modelled, deliberately:** the Academy class and the SO2R/Remote
   check-boxes (3830 form fields), and the participation-point count.
8. **Known limitation:** the dupe check reads the received exchange as part
   of a contact (it has to, for a county mobile), so one station logged twice
   on one band with two different exchanges is two contacts here and one for
   the sponsor.
9. **Known limitation:** a DX prefix is checked against the ARRL DXCC list,
   which prints Russia's prefixes with their call-area digit, so `UA3`
   validates and a bare `UA` or `R9` does not. Of the 3,113 calls with a
   value in `CWOPS_4047.txt`, nine would be refused: `UA` ×3 and `R9` ×1,
   and five that are not exchanges at all (`EXCH` ×2, `VI`, `NO`, `NONO`).
   `DX` is the way out, and nothing counts the element.
