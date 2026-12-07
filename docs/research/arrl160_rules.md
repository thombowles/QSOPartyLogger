# ARRL 160-Meter Contest — Rules Research

Researched 2026-12-07 for Mac contest logger implementation, at KE5CW's
request. Not a State QSO Party — a two-sided DX contest on one band and one
mode. The Article 15 template is applied with the county sections answered
honestly: no counties, **two sides that send different exchanges and count
different multipliers**, and a W/VE side that is eighteen DXCC entities, not
two.

**Edition, said plainly.** The 2026 running ended at 1559Z on 2026-12-06, the
day before this was fetched. ARRL has published no rules document dated for
2027. What was read is the rules PDF current on 2026-12-07 — **Version 1.2b** —
and the sponsor's calendar, which prints the 2027 dates. The file ships the
December 2027 window and says so in its `notes`; it is `verified: partial`
until the PDF and the calendar are fetched again before that running
(Article 20).

## 1. Sponsor / sources

- Sponsor: **American Radio Relay League (ARRL)**, Contest Program,
  contests@arrl.org.
- **Rules**: "ARRL 160-Meter Contest Rules", page footer **"Version 1.2b"**,
  nine pages, https://contests.arrl.org/ContestRules/160M-Rules.pdf — HTTP
  Last-Modified Thu, 22 Aug 2024 16:05:18 GMT, 193,962 bytes, sha256
  `d8b489caa5a9893de96d1edbdc9d9d87b63b6de83bb29b3d2d1c5e8fc4e830ef`. It embeds "Entry Categories for ARRL 160-Meter Contest
  Version 1.5 – 25 Aug 2022", "Rules for Entry Version 1.2 – 15 Jul 2022",
  "Log Submission Rules Version 1.01 – 30 April 2020" and "Definitions and
  Glossary Version 1.06 – 15 Jul 2022". Linked from the contest page as "Click
  Here for the Complete ARRL 160-Meter Contest Rules (PDF)".
- **Contest page**: https://www.arrl.org/160-meter. **Portal**:
  https://contests.arrl.org/160m/ ("Version: 1.5.1, Revised: August 16, 2023").
- **Calendar**: https://contests.arrl.org/calendar.php ("Version: 1.5.2,
  Revised: July 9, 2025") — the rules' own authority for dates ("All dates are
  maintained in the ARRL contest calendar").
- **Section list**: https://contests.arrl.org/contestmultipliers.php?a=wve —
  the "ARRL Contest Multipliers List" rules 4.2 and 5.2.1 name.
- **Summary sheet**: "160M Summary Sheet", "Rev 12-2020" (Last-Modified Fri,
  11 Dec 2020), linked from the contest page under "here are the historical
  forms used in the past". Stale in its section check-off list and its power
  wording, but it carries the sponsor's one sentence on what a contact is
  worth.
- **Upload form**: https://contest-log-submission.arrl.org/index.php?eid=20
  ("Version: 3.13.2, Revised: December 1, 2026") — the Location list and the
  category questions.
- **2025 results database**: `arrl-160-2025.tsv`, linked from the sponsor's
  scores page; 80,145 bytes, 1,085 entries, sha256
  `bda9c0d1237ae09865a602110101da00e58fa9f42150b10d946d0d75314acd5f`.
- **Two published logs** (the sponsor's "Public Logs"): K1EO and 4U1UN, 2025.
- All fetched 2026-12-07 and banked in
  [`arrl160_rules_2027.txt`](arrl160_rules_2027.txt), documents [1]–[9]. The
  results file and the two logs are excerpted there, with the figures computed
  from the whole of each; [`gen_arrl160.py`](gen_arrl160.py) asserts every
  sentence quoted below against that text before it writes the contest file.
- Already banked and reused: the ARRL DXCC List, Current Entities, January
  2026 Edition ([`arrl_dxcc_current_2026.txt`](arrl_dxcc_current_2026.txt));
  the Cabrillo V3 header specification
  ([`cabrillo_v3_header_spec.txt`](cabrillo_v3_header_spec.txt)), which the
  rules name as the official log format (ELOG.1).
- No N1MM file, contest wiki or other logger was consulted for a rule.

## 2. Dates and times, in UTC

> "Contest Period (All dates are maintained in the ARRL contest calendar):
> First full weekend in December. Begins 2200 UTC Friday and runs through 1559
> UTC Sunday. There is no operating time limitation in any category"

> "1.1 All stations may operate the entire 42-hour period."

A formula **and** a printed date (Article 19). The formula: the Friday before
December's first Saturday, 2200Z, to the Sunday after it. The calendar's 160M
row prints 2026 "Dec 4-6", **2027 "Dec 3-5"**, 2028 "Dec 1-3", 2029 "Nov
30-Dec 2", 2030 "Dec 6-8", 2031 "Dec 5-7"; the generator computes the formula
for each of those six years and they agree, the one that starts in November
included.

Shipped: **2027-12-03T22:00:00Z to 2027-12-05T16:00:00Z** — "through 1559"
closes at 1600, which is the rules' 42 hours exactly. No operating-time limit,
so no `operatingTime`.

## 3. Exchange

> "Exchange: W/VE stations send a signal report and their ARRL/RAC Section. DX
> stations send a signal report."

> "4.3 Maritime mobile (and aeronautical mobile stations if outside W/VE) also
> send their ITU region (1-3)"

The sponsor's two worked contacts: `W1BB 599 CT` answered `599 EMA`, and
`ON4UN 599 CT` answered `599`.

- **W/VE**: report + section. **DX**: report, and nothing else. A DX station's
  row is complete with an empty section field.
- **Who is W/VE** is wider here than in the glossary:

  > "2.1.1 Alaska (KL7 – AK) and Hawaii (KH6 – PAC), the Caribbean US
  > possessions (KP1-KP5 - PR or VI), and all of the Pacific Ocean territories
  > (KHØ-KH9 – PAC) participate as W/VE stations and count as ARRL sections."

  That is **eighteen DXCC entities**: the United States (291), Canada (1),
  Alaska (6), Hawaii (110), Navassa (182), Virgin Is. (285), Puerto Rico
  (202), Desecheo (43), Mariana Is. (166), Baker & Howland (20), Guam (103),
  Johnston (123), Midway (174), Palmyra & Jarvis (197), Kure (138), American
  Samoa (9), Swains (515) and Wake (297). The generator selects them from the
  bundled DXCC table by the rule's prefix ranges and checks the names against
  the banked DXCC list.
- **Still DX**: St. Paul (CY9) and Sable (CY0), by the glossary's "W/VE
  stations" entry; Guantanamo Bay (KG4), which is in neither of rule 2.1.1's
  ranges.
- The ITU region of a maritime or aeronautical mobile has no field (section
  14, item 6).

## 4. QSO points by mode

> "5.1.1 Each contact between W/VE stations counts for two (2) QSO points.
> 5.1.2 Each contact with a DX station counts five (5) points."

> "2.4 Use only the CW mode."

CW only; a phone or digital row is not a contest contact.

**What a DX entrant's contact is worth is not in the rules.** A DX station may
only work W/VE, so 5.1.1 (W/VE to W/VE) does not cover it and 5.1.2 (a contact
*with* a DX station) reads either way. Two pieces of sponsor evidence settle
it at **2 points**:

- The summary sheet: "\* Count 2 points for W/VE QSO, 5 points for DX" — the
  value goes with the station worked.
- The 2025 results database: of 97 DX entries, 58 score exactly 2 × QSOs ×
  multipliers, 39 score less (log-checking penalties), **none scores more**,
  and all 97 are whole multiples of 2 × multipliers. At 5 points each, none of
  that could hold.

Shipped: 5 for a W/VE entrant working DX, 2 for everything else. Flagged as a
`ruleInference` caveat because it is read from a form and a results file, not
from a rule sentence.

## 5. Dupe rule

One band and one mode, so a station counts once for the contest.

> "LGCK.1. Duplicate contacts are removed with no additional scoring penalty."

Not location-sensitive: nobody moves between sections in a way the rules
credit, and a second copy of the same call with a different section is a dupe.

## 6. Multipliers

> "5.2.1 W/VE stations count ARRL/RAC Sections plus the Northern Territories
> (see the ARRL Contest Multipliers List) plus DXCC entities.
> 5.2.2 DX stations count ARRL/RAC Sections."

> "5.3 Final score equals the total QSO points times the total multipliers
> contacted."

- **Two sides, two rules** (Article 16 answered): W/VE count sections **and**
  DXCC entities; DX count sections **only**.
- Each multiplier counts **once** — there is one band and one mode to count it
  on.
- **"plus the Northern Territories"** is older wording: the Multipliers List
  as fetched carries them as section **TER**, one of the 85. No 86th
  multiplier.
- **The eighteen W/VE entities never count as DXCC entities.** Rule 2.1.1
  says the possessions "count as ARRL sections"; for the United States and
  Canada themselves the rules are silent, and a published log answers: K1EO's
  2025 log holds 25 contacts — 24 with a section, 17 different sections,
  Canadian ones among them — and one DX station (PJ2T). The sponsor lists it
  at **18 multipliers** and 954 points (53 × 18). Seventeen sections, one
  entity, and neither the United States nor Canada.
- **Maritime and aeronautical mobiles** outside the US and Canada: "count for
  contact credit only" (OPRG.5.1) — points, no multiplier.
- No cap.

## 7. Bonus stations and bonus points

**NONE.**

## 8. Final-score multipliers

**NONE.** Power is a category: QRP "5 watts PEP output or less", Low Power
"100 watts PEP output or less", High Power 1500 watts or the licence limit.

## 9. County-line / multi-county rules

Not applicable — no counties, and one section per station.

## 10. Valid bands

> "Bands and Modes: Use only CW on the 1.8 MHz band."

160 m alone. Rule 6: "the 1830-1835 kHz window is no longer reserved for
W/VE-to-DX QSOs in this contest."

## 11. Categories

> "Categories: Single Operator, Single Operator Unlimited, and Multioperator,
> Single Transmitter."

- Single Operator and Single Operator Unlimited at QRP, Low and High power;
  Multioperator, Single Transmitter at Low and High only (no QRP); Checklog.
- Shipped: `SINGLE-OP`, `MULTI-OP`, `CHECKLOG`; `NON-ASSISTED`, `ASSISTED`;
  `HIGH`, `LOW`, `QRP`; transmitter `ONE`; mode `CW`.
- **Limited Antennas Overlay** — "Any Single Operator or Single Operator
  Unlimited entrant can enter using the Limited Antennas Overlay." The upload
  form has a "Limited Antennas (see rules)" checkbox. Neither the rules nor
  the Cabrillo specification's `CATEGORY-OVERLAY` list prints a header value
  for it, so none is offered: it is claimed on the form.
- The upload form asks power, operator and assistance itself rather than
  trusting the header.

## 12. Cabrillo `CONTEST:` header

**`ARRL-160`** — the sponsor's own: the `cabrillo_id` column of every one of
the 1,085 rows of its 2025 results database, and the `CONTEST:` line of both
published logs. (The Cabrillo specification lists the same name.)

- `LOCATION:` is the entrant's section, or **`DX`** — the upload form's
  Location list is `DX` "Outside US/Canada" plus the 85 sections.
- `CATEGORY-BAND:` in the logs the sponsor publishes is `ALL`.
- QSO lines the sponsor accepted and scored in 2025:

  ```
  QSO: 1831 CW 2025-12-07 0755 K1EO 599 EMA PJ2T 599
  QSO: 1839 CW 2025-12-06 2022 4U1UN 599 5NN K1LZ 599 ME
  ```

  The first is a W/VE entrant working DX: the received exchange is the report
  and nothing after it. The second is a DX entrant, whose logger wrote a
  filler in the sent-exchange column. The sponsor publishes no QSO template,
  so what its robot requires of a DX entrant's sent column is not known.

## 13. Section list

The built-in `sections` set — 85, generated from the sponsor's Multipliers
List by `gen_sections.py` (fetched 2026-08-17). `gen_arrl160.py` asserts that
the list as fetched 2026-12-07 is the same 85 in the same order, and that the
upload form offers exactly those 85 plus `DX`. This file names the set; it
copies nothing.

The 2020 summary sheet's check-off list still prints GTA, MAR and NT. None of
the three is among the 85 on the Multipliers List today, and all three are
refused.

## 14. Engine shapes to watch

1. **Two sides by callsign** — `wve` is `dxccIn` over the eighteen entity
   codes, `dx` is everything else; the same predicate decides the entrant's
   side and the worked station's. `pairing: {dx: [wve]}` puts DX-to-DX out of
   scope.
2. **A section only W/VE send** — the `section` element is `sentBy` the `wve`
   side alone and `required`. The engine asks for a required element only of
   a side that sends it, so a DX row with an empty section is valid and a W/VE
   row without one is out of scope and left out of the Cabrillo file.
3. **Points by both ends** — one conditional rule (entrant `wve`, worked
   `dx`: 5), then 2.
4. **Two multiplier classes, ids `section` and `dx`** — `section` is the
   received token, counted once for both sides; `dx` is the callsign's DXCC
   entity, counted for the `wve` side only, with the eighteen W/VE codes in
   the resolver's `exclude` and `MM`/`AM` in `unlessSuffix`. Two classes
   because a section and an entity can share a label (CT, LA, OK, OH, SV).
5. **KNOWN LIMITATION — a stateside KG4 call.** KG4 with a one- or
   three-letter suffix is an ordinary United States call (K1EO's 2025 log has
   KG4W sending VA, scored by the sponsor as W/VE), but the country table gives
   every KG4 call to Guantanamo Bay. Here a W/VE entrant gets 5 points and an
   entity for it, and a DX entrant gets no credit. The section it sent is
   still logged and counted. A side takes one predicate; this contest needs
   "sent a section, **or** signs from one of these entities".
6. **KNOWN LIMITATION — the ITU region.** No field for rule 4.3. A /MM or /AM
   signing a DX call logs with an empty exchange and scores as the sponsor
   scores it; one signing a W/VE call is asked for a section it did not send
   and earns nothing. `required` is per element, not per sending side, so an
   optional region cannot ride the same slot.
7. **The band is not enforced by the engine.** `bands: ["160m"]` is carried,
   and scoring does not read it; the band pickers offer every band for a
   contest that is not a party. A contact logged on another band would score.
8. **Cabrillo for a DX entrant** — the sent exchange is written as the report
   alone, and a DX station's received exchange as the report alone. The second
   has a scored precedent (K1EO); the first does not (OPEN QUESTION 2).
9. **Not modelled:** the Limited Antennas overlay (no header value), and
   "no QRP for Multioperator" (categories are independent lists).

## 15. Call history and station memory (hints, not rules)

Not from the sponsor, and never a rule (Constitution, Article 1): what the app
may *offer* for a W/VE station, grey, into the section field.

- **The N1MM community's file.** `ARRL160-2026-002.txt` (listed 2026-12-04,
  10864 stations) declares `# ARRL160`; `!!Order!!,Call,Exch1,` — one column
  after the call, 85 distinct values, the ARRL/RAC sections. The contest file
  names the prefix `ARRL160`, the token `ARRL160`, and maps `section` ←
  `Exch1`. The prefix also claims `ARRL160-2026-001 (2).txt` (2026-12-01),
  which the newest-first listing puts second. Read 2026-12-07 in a browser;
  banked in `n1mm_contest_callhistory_verify.json`, mechanics in
  `n1mm_callhistory.md`.
- **Your own logs first.** An earlier running's log offers the section you
  copied; a section — or a state that is also a section — copied in another
  contest carries over. The file ranks last.
- **Only a W/VE call.** A DX station sends a report and nothing else, so
  nothing is offered for one, whatever the file lists.
