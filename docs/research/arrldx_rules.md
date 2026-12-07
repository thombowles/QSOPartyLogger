# ARRL International DX Contest, CW and Phone — official rules research

Researched 2026-12-07 for the 2027 runnings (CW 20–21 February, Phone 6–7
March). Template per constitution Article 15, adapted for a contest that is
not a State QSO Party: there is no home state and no county, so §3 and §6 are
written per *side* (W/VE and DX) and §9 and §13 say what stands in their
place. One document for the pair — the sponsor publishes one rules document
for both weekends:

> "One contest period is CW-only and one is Phone-only."

Two contests ship, `arrldxcw` and `arrldxssb`, generated from one template by
[`gen_arrldx.py`](gen_arrldx.py); they differ in mode, name, dates and
Cabrillo names and in nothing that scores a contact.

**Not a State QSO Party**, and not on the State QSO Party Challenge's list.

## 1. Sponsor / sources

- **Sponsor:** American Radio Relay League (ARRL), Contest Program,
  contests@arrl.org ("All contest queries should be directed to
  contests@arrl.org or 860-594-0232.").
- **Rules:** "ARRL International DX Contest Rules", page footer "Version 2.0";
  its parts carry their own markers — "Categories for ARRL International DX
  Contest / Version 2.0 – 04 Jan 2024", "Rules for Entry / Version 1.3 – 29
  Nov 2023", "Log Submission Rules / Version 1.01 – 30 April 2020",
  "Definitions and Glossary / Version 1.05 – 10 Feb 2022".
  - PDF: <https://contests.arrl.org/ContestRules/DX-Rules.pdf>, HTTP
    `Last-Modified: Mon, 03 Mar 2025 16:56:12 GMT`, 250 769 bytes, sha256
    `bd87f1b3f635c4cd25c8d80f4b0ca06dca0a4a0f10c819289634492ae1fefee9`.
  - First fetched **2026-08-17**; banked as
    [`arrldx_rules_v2.0.pdf`](arrldx_rules_v2.0.pdf) and, as text, section [1]
    of [`arrldx_rules_2026.txt`](arrldx_rules_2026.txt).
  - **Re-fetched 2026-12-07: unchanged** — byte-identical (`cmp`, and the
    same sha256), `pdftotext -layout` output identical. Still Version 2.0.
    Recorded as section [E] of [`arrldx_rules_2027.txt`](arrldx_rules_2027.txt);
    `gen_arrldx.py` asserts the banked PDF's sha256 on every run.
- **Dates for 2027** (fetched **2026-12-07**, banked in
  `arrldx_rules_2027.txt`): <https://contests.arrl.org/dxcw/> [A],
  <https://contests.arrl.org/dxph/> [B] (both "Version: 1.5.1, Revised:
  August 16, 2023") and the contest calendar
  <https://contests.arrl.org/calendar.php> [C] ("Version: 1.5.2, Revised:
  July 9, 2025"). These pages are dynamic and the server sends **no
  `Last-Modified` header**; the printed revision markers are what there is.
- **Multiplier list:** rules 4.2.1 and 5.2.3 name it — "(See the ARRL Contest
  Multipliers List for a list of abbreviations.)" —
  <https://contests.arrl.org/contestmultipliers.php> (`?a=usa`, `?a=ve`),
  "Version: 1.2.0, Revised: May 12, 2023", fetched 2026-08-17 and again
  **2026-12-07** [D]; the two fetches are equal row for row (asserted).
- **Paper forms:** <https://www.arrl.org/files/file/Contest%20Forms/> —
  `dxcw-non-wve 2022.pdf`, `dxcw-wve 2022.pdf`, `dxphone-non-wve 2022.pdf`,
  `dxphone-wve 2022.pdf` ("Rev 03/2022"), fetched 2026-08-17, section [6] of
  the 2026 bank. Used for one thing: the non-W/VE form's multiplier checklist
  is a second sponsor copy of the 63-row list (§13).
- **Cabrillo:** the rules designate the specification — "ELOG.1. The official
  ARRL format for electronic logs is the Cabrillo format
  (wwrof.org/cabrillo)." — <https://wwrof.org/cabrillo/cabrillo-v3-header/>
  ("Last update: 5 June 2025") and
  <https://wwrof.org/cabrillo/cabrillo-qso-data/> ("Last update: 15 March
  2021"), fetched 2026-08-17, section [7] of the 2026 bank.
- **Log submission:** "ELOG.2. Electronic logs must be submitted via
  contest-log-submission.arrl.org". "8.1 Logs are due SEVEN (7) days after
  the event is over at 2359 UTC." The 2027 pages print "Logs due: 2359Z Feb
  28" (CW) and "Logs due: 2359Z Mar 14" (Phone). "8.2 Send paper logs to the
  ARRL, addressed to DX CW Contest or DX Phone Contest."
  - The upload form (`index.php?eid=13`) was fetched 2026-08-17 (section [8]:
    a "Location During Contest:" list headed "Select ARRL/RAC sections or
    DX") and again
    2026-12-07 [F], when the DX link answered with the **160 Meter contest's
    form** (hidden field `eid=20`) — the DX form is not served between
    runnings. That fetch is banked for one fact, used in §11: the sponsor's
    form asks for the Limited Antennas overlay itself.
- **Not available:** `https://www.arrl.org/general-rules-for-all-arrl-contests`
  redirects to the portal home, and `https://www.arrl.org/hf-contest-rules`
  is "Page not found" (2026-08-17). The general rules that used to live there
  are inside the rules PDF now (HCAT, COND, OPRG, STTN, ELOG sections).
- No superseded revision was consulted; none is published.

## 2. Dates and times for 2027, UTC

> "Contest Period: (All dates are maintained in the ARRL contest calendar):
> CW: Third full weekend in February
> Phone: First full weekend in March
> Contest Period: Begins 0000 UTC Saturday and runs through 2359 UTC Sunday."

and rule 1: "Operating Period: 0000 UTC Saturday through 2359 UTC Sunday. 1.1
There are no operating time restrictions in any category."

The sponsor's pages, fetched 2026-12-07:

- CW: "2027: 0000Z, Feb 20 - 2359Z, Feb 21	 Logs due: 2359Z Feb 28"; calendar
  row "DX CW … Feb 20-21".
- Phone: "2027: 0000Z, Mar 6 - 2359Z, Mar 7	 Logs due: 2359Z Mar 14";
  calendar row "DX Phone … Mar 6-7".

Formula cross-check (Article 19): 1 February 2027 is a Monday, so February's
full weekends open on the 6th, 13th and **20th**; 1 March 2027 is a Monday,
so March's first full weekend opens on the **6th**. Formula and printed dates
agree for both; `gen_arrldx.py` computes the weekends and asserts the printed
window, the log deadline and the calendar cell. With the repo's exclusive-end
convention ("through 2359" ships as the next `00:00:00Z`):

- **CW: 2027-02-20T00:00:00Z → 2027-02-22T00:00:00Z** (logs due
  2027-02-28 23:59Z)
- **Phone: 2027-03-06T00:00:00Z → 2027-03-08T00:00:00Z** (logs due
  2027-03-14 23:59Z)

48 hours each, no off-time rule.

## 3. Exchange

Rule 4:

> "4. Contest Exchange - the required exchange consists of:
> 4.1 Signal report
> 4.2 Location or Power
> 4.2.1 W/VE stations send a signal report and their state or province. (See
> the ARRL Contest Multipliers List for a list of abbreviations.)
> 4.2.2 DX stations send a signal report and power as a number or
> abbreviation."

RST **is** part of the exchange on both sides. The rules' own sample
contacts:

> "CQing Station: CQ test from W9JJ / Answering Station: RU1A / CQer: RU1A 59
> Connecticut / Answer: 59 KW"
>
> "CQing Station: CQ TEST DE JA3YBK / Answering Station: N2IC / CQer: N2IC
> 599 500 / Answer: 599 NM"

- **W/VE entrant** — sends report + state or province; **receives report +
  power**. The power is "a number or abbreviation"; the only abbreviation the
  sponsor shows is `KW`.
- **DX entrant** — sends report + power; **receives report + state or
  province**, by the Multipliers List's abbreviation (the W9JJ contact speaks
  "Connecticut" and it is logged `CT`).
- Who is on which side — the glossary: "W/VE stations: stations operating in
  the United States and District of Columbia with the exception of Alaska and
  Hawaii, and stations operating within the Canadian provinces and territories
  with the exception of the DXCC entities St Paul Island and Sable Island."
  and rule 2.3: "Hawaii (KH6), Alaska (KL7), St. Paul Is. (CY9), and Sable
  Is. (CYØ) stations participate as DX stations." The callsign says which:
  "6.2 Call signs must indicate the DXCC entity of operation. For example, a
  KL7 station operating in Florida must use a call sign such as KL7AA/W4 and
  a US station operating in Puerto Rico must use KP4/W9JJ or the equivalent."
- "OPRG.1. Call signs and exchange information must be sent, received,
  acknowledged, and logged correctly for a complete contact."

## 4. QSO points by mode

> "5.1 QSO points: Each contact counts for three (3) points."

Three, on either weekend, whoever is worked. One mode per weekend: "2.4
Contacts count for contest credit only on CW during the CW weekend and only
on Phone during the Phone weekend." A contact in the other mode is not a
contest contact at all — an invalid-mode row, never a zero-point one.

## 5. Dupe rule

> "2.2 Contact each station only once per band."

Once per band; mode cannot matter (one mode per weekend). The received
exchange is not part of the key. "LGCK.1. Duplicate contacts are removed with
no additional scoring penalty." For a two-transmitter station: "HCAT.4.3.3.
Both transmitters may contact any station. A station may only be contacted
once per band regardless of which transmitter is used."

## 6. Multipliers

> "5.2 Multipliers:
> 5.2.1 Multipliers count once per band.
> 5.2.2 W/VE stations count DXCC entities (except USA and Canada)
> 5.2.3 DX stations count US states, the District of Columbia (DC), and
> Canadian Provinces and Territories plus Labrador (LB). (See the ARRL
> Contest Multipliers List.) Note - although VO1 and VO2 are officially a
> single province, they are counted separately in this contest by reason of
> tradition.
> 5.2.3.1 Hawaii (KH6) and Alaska (KL7) count as DXCC entities."

- **W/VE entrants:** DXCC entities other than the United States and Canada,
  **once per band**, no cap. Hawaii and Alaska count (and, being entities of
  their own, so do St. Paul and Sable). The entity is the callsign's (6.2).
- **DX entrants:** the states and provinces of §13 — 48 states, DC and 14
  Canadian rows, 63 — **once per band**, no cap. DC is its own multiplier
  (nothing folds it into Maryland here); Newfoundland (`NF`) and Labrador
  (`LB`) are two.
- **Maritime and aeronautical mobiles:** "OPRG.5.1. In contests in which DX
  stations may be worked by W/VE stations, contacts with aeronautical mobile
  and maritime mobile stations outside the US and Canada count for contact
  credit only." — three points, no multiplier.

## 7. Bonus stations and bonus points

**NONE.** No bonus station, no bonus points, in the rules or on the sponsor's
pages.

## 8. Final-score multipliers

**NONE.** "5.3 Final score equals the total QSO points times the total
multipliers contacted." Power, operator count and the Limited Antennas
overlay are categories, not factors.

## 9. County-line / multi-county rules

**Not applicable** — no counties, no mobiles or rovers as a class, and one
state or province per station. A station sends exactly one location.

## 10. Valid bands

> "2.1 Use only the 1.8, 3.5, 7, 14, 21, and 28 MHz bands."

160, 80, 40, 20, 15 and 10 m. No WARC bands, no 60 m, nothing above 28 MHz.
"PROH.1. Claiming cross-band contacts." is prohibited conduct.

## 11. Categories

Rule 3 and the "Category Summary" table:

| Category | QRP | Low | High | Band changes | Spotting | Signals |
| --- | --- | --- | --- | --- | --- | --- |
| Single Operator (SO) | Yes | Yes | Yes | None | No | One |
| Single Operator Unlimited (SOU) | Yes | Yes | Yes | None | Yes | One |
| Single Operator, Single Band (SOSB) | Yes | Yes | Yes | n/a | No | One |
| Single Operator Unlimited, Single Band (SOUSB) | Yes | Yes | Yes | n/a | Yes | One |
| Multioperator, Single Transmitter (MS) | No | Yes | Yes | 10 per clock hour | Yes | One |
| Multioperator, Two Transmitter (M2) | No | No | Yes | 6 per clock hour for each transmitter | Yes | Two |
| Multioperator, Multitransmitter (MM) | No | No | Yes | None | Yes | One per band |
| Checklog | n/a | | | n/a | n/a | n/a |

Power: "1 — 5 watts PEP output or less / 2 — 100 watts PEP output or less /
3 — 1500 watts PEP output or the maximum allowable power level established by
the national licensing authority".

In Cabrillo terms — the values of the designated specification's lists that
these categories use, which is what the files' `categories` offer:
`CATEGORY-OPERATOR` SINGLE-OP, MULTI-OP, CHECKLOG; `CATEGORY-ASSISTED`
NON-ASSISTED (SO, SOSB), ASSISTED (SOU, SOUSB, every multi-op);
`CATEGORY-POWER` HIGH, LOW, QRP; `CATEGORY-BAND` ALL, 160M, 80M, 40M, 20M,
15M, 10M; `CATEGORY-TRANSMITTER` ONE, TWO, UNLIMITED ("The
category-transmitter is required for multi-operator entries"; the
specification's LIMITED and SWL have no category here); `CATEGORY-MODE` CW on
the CW weekend and SSB on the Phone weekend.

Three things the categories carry that matter to this app:

- **Single band:** "HCAT.3.1. … If contacts are made on other bands, they
  must be included in the log." and "HCAT.3.5. Only contacts from the band of
  entry are counted towards the final score. Contacts from other bands will
  be used for log-checking but will not result in log-checking penalties."
- **Band changes:** rule 6.1 — "Multioperator, Single Transmitter stations
  are limited to ten (10) band changes per clock hour; Multioperator, Two
  Transmitter stations are limited to six (6) band changes per clock hour per
  transmitter."
- **Limited Antennas overlay:** "Any Single Operator, Single Operator
  Unlimited, Single Operator Single Band or Single Operator Unlimited Single
  Band entrant can enter using the Limited Antennas Overlay." No Cabrillo
  token for it is published: the designated specification's
  `CATEGORY-OVERLAY` list is CLASSIC, ROOKIE, TB-WIRES, YOUTH, NOVICE-TECH,
  YL. The sponsor's upload form asks the question itself — "Click on any
  overlay categories that describe your operation: Limited Antennas (see
  rules)" (checkbox `LIMITED`), seen 2026-12-07 on the 160 Meter form the DX
  link was serving. **OPEN QUESTION 2.**

## 12. Cabrillo `CONTEST:` header

**`ARRL-DX-CW`** and **`ARRL-DX-SSB`** — authority: the `CONTEST:` list of
the specification the sponsor's rules designate (ELOG.1,
wwrof.org/cabrillo), banked in section [7] of the 2026 bank. Not N1MM, not a
contest calendar.

The same specification's QSO template is this contest's own:

```
                              --------info sent------- -------info rcvd--------
QSO:  freq mo date       time call          rst exch   call          rst exch   t
QSO: ***** ** yyyy-mm-dd nnnn ************* nnn ****** ************* nnn ****** n
QSO:  3799 PH 1999-03-06 0711 HC8N           59 700    W1AW           59 CT     0
```

HC8N, a DX station, sends 59 and 700; W1AW sends 59 and CT. "All of the major
contest sponsors will also accept the fields in any column as long as there
is a space between each item." — so the tests compare a line field by field,
not column by column. "t is transmitter id. … Not used in single-op or M/M.
It is a single digit of 0 or 1."

`LOCATION:` — "For USA and Canada stations LOCATION must be the ARRL section
abbreviation. For foreign stations LOCATION must be ‘DX’." The upload form
asks the same: its "Location During Contest:" list is headed "Select ARRL/RAC
sections or DX".

## 13. County list — the 63 states and provinces, and what ships

No counties. What takes their place is the DX entrant's multiplier roster,
generated — never typed — from the sponsor's Multipliers List:

- `?a=usa`: 51 rows (50 states and DC). **Alaska and Hawaii are removed** —
  rule 2.3 makes them DX — leaving **49: 48 states and DC**.
- `?a=ve`: **14 rows** — AB, BC, LB, MB, NB, NF, NS, NT, NU, ON, PE, QC, SK,
  YT, with the list's own names ("Newfoundland and Labrador (VO1/VO2)" is
  `NF`; "Labrador (VO2)" is `LB`).
- 49 + 14 = **63**, asserted; the 2026-08-17 and 2026-12-07 fetches of the
  list are asserted equal.

Abbreviations are two letters throughout. **Spelling anomaly, flagged:** the
sponsor's paper checklist ("Rev 03/2022") prints **`PEI`** and **`NWT`**
where the Multipliers List prints `PE` and `NT`. The generator parses the
checklist's 63 rows and asserts it equals the list but for exactly those two.
The rules name the list, so the list's spellings ship and no alias is
declared: `PEI` and `NWT` are refused at entry, with `PE` and `NT` offered.
Do not "fix" this by adding aliases without a sponsor sentence that says a
station sends them. `NL` is not a token either — this contest has `NF` and
`LB`.

The W/VE entrant's multipliers are not a list in the file: an entity is
whatever the worked callsign resolves to (§14.2).

## 14. Engine shapes to watch

1. **Two sides that receive different things.** Sides `wve` (predicate and
   worked predicate `dxccIn [291, 1]` — the United States and Canada) and
   `dx` (`always`, listed second, so it takes everyone else, Hawaii, Alaska,
   St. Paul and Sable included). `pairing` is `wve → [dx]`, `dx → [wve]`, so
   a contact inside one side is **out of scope** — not valid, not a dupe,
   absent from the points table — rather than a zero-point row. Element ids:
   `rst` (kind `rst`, both sides), **`location`** (kind `token`, sent by
   `wve`, sets `states` then `provinces`) and `power` (kind `power`, sent by
   `dx`). `location` is the well-known id (`ExchangeElementID.location`) the
   exporters and the entry row already read; an element called `state` would
   not have been written to ADIF or picked up as "their location".
   **The log has to name its side.** The engine does not read
   `Side.predicate`: it scores the side the log's `sideID` names, and an id
   the contest does not declare — `outside`, which is what a log gets from
   the party reading of its location — resolves to the last-listed side
   (`ContestDefinition.resolvedSideID`), here `dx`. A W/VE station's log
   left at that scores nothing (every DX station it works is DX to DX); the
   tests pin it. The side a callsign is on is
   `ContestEntryForm.defaultSide(contest:callsign:)` — the first side whose
   `predicate` matches the call through cty — which is what Contest Setup
   offers; the tests assert it puts KE5CW and VE3ABC on `wve` and DL1AA,
   KL7AA and KH6AA on `dx`.
2. **Which entity list.** `Resolver.list` offers `arrl` (the ARRL list's
   printed prefix ranges, `DXCCTable`), `arrlPlusWAE` (cty.csv, `CTYTable`,
   CQ WW's list) and `arrlViaCTY`. The ARRL ranges cannot place real contest
   callsigns — they do not resolve RU1A, the rules' own example call, and
   they put AH6, NH6, WH6, NP4 and WP4 in the United States — and cty.csv,
   which places them, carries six records that are not DXCC entities (Sicily
   `IT9`, African Italy `IG9`, Shetland `GM/s`, Bear Island `JW/b`, European
   Turkey `TA1`, Vienna Intl Centre `4U1V`), each a multiplier of its own
   under `arrlPlusWAE`. The files use **`arrlViaCTY`**: the callsign is
   resolved through cty and a WAE-only record is credited as the DXCC entity
   whose code it carries (Sicily and African Italy as Italy, Shetland as
   Scotland, Bear Island as Svalbard, European Turkey as Turkey, 4U1V as
   Austria), which is the sponsor's "DXCC entities (except USA and Canada)".
   Hawaii and Alaska are cty records of their own with their own entity
   codes, so they stay multipliers and stay outside the `[291, 1]` exclusion.
   (This was a known limitation in the first cut of these files, when
   `arrlPlusWAE` was the only cty-backed list; `arrlViaCTY` closed it.)
3. **Single-band entries.** HCAT.3.5 counts only the band of entry; the
   engine never reads `CATEGORY-BAND`, so a single-band log that also holds
   other bands over-claims. **KNOWN LIMITATION 1.** Smallest additive fix: an
   optional contest flag (default false) under which rows off the entry band
   are logged and exported but not scored.
4. **`LOCATION:` for a W/VE entrant.** The specification wants the ARRL/RAC
   section; the exchange carries a state or province, and Texas alone is
   three sections. `cabrillo.location` is `section`, which reads a sent
   `section` element or the station profile's `exchangeDefaults["section"]`
   and falls back to `DX`. This contest sends no section, so Contest Setup
   asks a W/VE entrant for one beside the state or province sent
   (`ContestSetup.headerSectionID`) and the exporter writes it. A log never
   given one still says `DX` — **KNOWN LIMITATION 2**, now a cosmetic caveat.
5. **Transmitter column and band changes.** ELOG.5 wants the transmitter on
   every M2 QSO line; the exporter writes `0`. Band-change limits (6.1) are
   not counted. **KNOWN LIMITATION 3**; single-operator entries are
   unaffected.
6. **Power as received.** The `power` kind accepts a whole number, alone or
   followed by `W`, `K` or `KW`, and a bare `K` or `KW`. `QRP`, `1.5K`, a cut
   number (`1TT`) and any other word are refused. The sponsor names no
   abbreviation but shows `KW`. **OPEN QUESTION 1.**
7. **Limited Antennas overlay.** No token published (§11); `categories` lists
   no overlay and no `CATEGORY-OVERLAY` line is written. **OPEN QUESTION 2.**
8. **A /MM or /AM with a US or Canadian callsign.** OPRG.5.1 speaks of
   mobiles "outside the US and Canada". The multiplier resolver's
   `unlessSuffix: ["MM", "AM"]` gives `DL1ABC/MM` its three points and no
   multiplier, as the rule says. `W1ABC/MM` is read by its callsign as a W/VE
   station — out of scope for a W/VE entrant, an ordinary W/VE contact for a
   DX entrant. The rules do not say what such a station sends or how it is
   credited. **OPEN QUESTION 3.**
9. **Not gaps, but worth knowing.** The engine does not filter rows by band —
   in this app the band list is an entry constraint (the band picker), so a
   row moved to 17 m by hand would score. A row whose received exchange lacks
   the element its side must send (a W/VE entrant's row with no power) earns
   nothing and is left out of the Cabrillo file — the app-wide rule for an
   incomplete exchange. The power sub-categories a multi-operator class may
   enter (MS: no QRP; M2 and MM: high only) are not enforced; the category
   axes are independent lists.
10. **Next season.** Re-fetch the rules PDF and compare its sha256 with the
    one in §1; re-fetch `dxcw/`, `dxph/`, `calendar.php` and both Multipliers
    List pages into a new `arrldx_rules_<year>.txt`; point `gen_arrldx.py` at
    it. The generator stops on any rule sentence, date or list row that has
    moved. When the DX upload form is being served again, bank it and settle
    OPEN QUESTION 2.

## 15. Call history and station memory (hints, not rules)

Not from the sponsor, and never a rule (Constitution, Article 1): what the app
may *offer* for a station, grey — a DX station's power to a W/VE entrant, a
W/VE station's state or province to a DX entrant.

- **The N1MM community's files**, one per weekend, both read 2026-12-07 in a
  browser and banked in `n1mm_contest_callhistory_verify.json` (mechanics in
  `n1mm_callhistory.md`):
  - CW: `ARRLDXCW_USDX-2026-001.txt` (listed 2025-03-14, 8350 stations),
    prefix `ARRLDXCW_USDX`, token `ARRLDXCW`.
  - Phone: `ARRLDXSSB_USDX-2026-009.txt` (listed 2026-03-07, 8358 stations),
    prefix `ARRLDXSSB_USDX`, token `ARRLDXSSB`.
  Both open `!!Order!!,Call,Name,State,Power,UserText,` and re-declare
  `!!Order!!,Call,Name,State,` part-way down; both declare `# ARRLDXCW` and
  `# ARRLDXSSB`. `location` ← State, `power` ← Power. The Power column has 37
  distinct values in the CW file — `100`, `5W`, `1KW`, `K`, `KW`, and a few
  that are no power (`C`), which the power's own validator refuses.
- **Your own logs first.** A DX station worked on 20 m is offered the power
  it sent when you call it on 15 m; an earlier running's log offers the same.
  The file ranks last.
- **Only what the worked side sends.** A W/VE entrant's row has no state
  field and a DX entrant's no power field; within a row, a field is offered
  only for a call on a side that sends it.
