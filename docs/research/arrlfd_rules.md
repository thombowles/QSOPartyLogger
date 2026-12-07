# ARRL Field Day — Rules Research

Researched 2026-12-07 for Mac contest logger implementation, at KE5CW's
request, for the **2027 running (June 26–27, 2027)**. Not a State QSO Party,
and by ARRL's own account not a contest ("Field Day is not a contest"). The
Article 15 template is applied with the county sections answered honestly:
there are no counties, no home region and no multipliers from contacts — the
score is QSO points times a **power multiplier**, plus **bonus points the
entrant claims**.

**The 2027 rules are not published.** As fetched 2026-12-07, ARRL's current
rules document is still "ARRL Field Day 2026 Rules". What ARRL has published
for 2027 is the date. This write-up, and `arrlfd.json`, are the 2026 rules on
the 2027 date — `verified: partial`, with a `provenance` caveat — and must be
read again when ARRL posts the 2027 rules (normally in the spring).

## 1. Sponsor / sources

- Sponsor: **ARRL, the National Association for Amateur Radio**,
  arrl.org/field-day. Contact: fdinfo@arrl.org.
- **Rules**: "ARRL Field Day 2026 Rules", footer **"Revised 4/2026"**, first
  line "No changes have been made to the rules in the past year."
  - https://contests.arrl.org/ContestRules/Field-Day-Rules.pdf — fetched
    **2026-12-07**; `Last-Modified: Thu, 11 Jun 2026 05:43:59 GMT`, 273,624
    bytes, sha256 `9d89311f…b19e5197`, 7 pages. Text banked as section [2] of
    [`arrlfd_rules_2027.txt`](arrlfd_rules_2027.txt).
  - The same bytes were fetched 2026-08-17 from
    https://www.arrl.org/files/file/Field-Day/2026/2026-Field-Day-Rules.pdf and
    are banked as [`arrlfd_rules_2026.pdf`](arrlfd_rules_2026.pdf); text in
    section [1] of [`arrlfd_rules_2026.txt`](arrlfd_rules_2026.txt). The two
    extractions agree word for word (4,744 words).
- **The 2027 date**: ARRL Contest Calendar,
  https://contests.arrl.org/calendar.php, "Version: 1.5.2, Revised: July 9,
  2025", fetched 2026-12-07 (sha256 `a84a6cb0…7265ade`) — section [1] of
  `arrlfd_rules_2027.txt`. Row: "Field Day | Jun 27-28 | Jun 26-27 | Jun 24-25
  | Jun 23-24 | Jun 22-23 | Jun 28-29" under "2026 | 2027 | 2028 | 2029 | 2030
  | 2031".
- **Landing page**: https://www.arrl.org/field-day, fetched 2026-12-07 —
  still the 2026 running ("2026 ARRL Field Day is June 27 - 28"); section [3].
- **Banked 2026-08-17 with the rules, in `arrlfd_rules_2026.txt`** (all ARRL):
  the Field Day FAQ ("Revised 4/2024", section [2]); the Field Day packet's
  GOTA Scoring FAQ, overview, Summary Sheet "June 2026 – FD Form" and entry
  instructions (sections [4]–[8]); the **web-app entry form**,
  https://field-day.arrl.org/fdentry.php, "Version: 1.18.3, Revised: July 6,
  2025" (section [10]) and its help page (section [11]); the ARRL/RAC section
  list (section [12]).
- **Log submission**: the web app, or a mailed summary sheet — "8.1.1. Field
  Day Web App at https://field-day.arrl.org/fdentry.php or 8.1.2. USPS or other
  delivery service to … Field Day Entries, 225 Main St, Newington, CT 06111."
  The 2026 deadline was "Tuesday July 28, 2026"; the 2027 deadline is not
  published.
- WA7BNM Cabrillo-name registry (contestcalendar.com/cabnames.php, fetched
  2026-08-17, banked in [`cabrillo_v3_spec_2025.txt`](cabrillo_v3_spec_2025.txt)):
  "57 | ARRL Field Day | ARRL-FD". ARRL's own Cabrillo tutorial has no Field
  Day template.
- Generator: [`gen_arrlfd.py`](gen_arrlfd.py) — asserts every sentence quoted
  below against the banked text and parses every list.

## 2. Dates and times for 2027, in UTC

> "3. Date and Time Period: Field Day 2026 will be held June 27-28. Field Day
> is ALWAYS the fourth full weekend of June, beginning at 1800 UTC Saturday and
> ending at 2059 UTC Sunday."

| | UTC |
| --- | --- |
| Start | **2027-06-26T18:00:00Z** (Saturday) |
| End (exclusive) | **2027-06-27T21:00:00Z** (Sunday) |

- **Formula against print (Article 19)**: the Saturdays of June 2027 are the
  5th, 12th, 19th and 26th, each with its Sunday in June, so the fourth full
  weekend is June 26–27 — and ARRL's calendar prints "Jun 26-27" in its 2027
  column. The generator checks all six years of the calendar row against the
  formula, and the 2026 column against the rules' own "June 27-28", before it
  trusts the 2027 column.
- "2059" names the last minute; 1800 Saturday to 2100 Sunday is rule 3.1's
  "entire 27-hour Field Day period". The file's window is half-open.
- **Not yet printed by ARRL**: a sentence "Field Day 2027 will be held…".

The operating-time rule:

> "3.1. Class A and B (see below) stations that do not begin setting up until
> 1800 UTC on Saturday may operate the entire 27-hour Field Day period."
>
> "3.2. Stations who begin setting up before 1800 UTC Saturday may work only 24
> consecutive hours, commencing when on-the-air operations begin."
>
> "3.3. No class A or B station may begin its set-up earlier than 0000 UTC on
> the Friday (Thursday afternoon or evening local time) preceding the Field Day
> period. Cumulative set-up time shall not exceed a total of 24 hours."

## 3. Exchange

> "5. Exchange: Stations in ARRL / RAC sections will exchange their Field Day
> operating Class and ARRL / RAC section. Example: a three transmitter Class A
> station in Connecticut which also has a GOTA station and the extra VHF
> station would send "3A CT" on CW or Digital, or "3 Alpha Connecticut" on
> Phone. DX stations send operating class and the term DX (i.e. 2A DX)."

**No RST.**

- **Class** = transmitter count + letter: "Field Day entries are classified
  according to the maximum number of simultaneously transmitted signals,
  followed by a designator indicating the nature of their individual or group
  participation. The minimum number of transmitters that must be claimed is one
  (1)." There is no upper limit on the number: "(i.e. 22 transmitters = 22A)".
- **Letters** (rule 4):
  - **A** — "Club / non-club portable: Club or a non-club group of three or
    more persons set up specifically for Field Day."
  - **B** — "One or two person portable".
  - **C** — "Mobile: Stations in vehicles capable of operating while in motion
    and normally operated in this manner."
  - **D** — "Home stations: Stations operating from permanent or licensed
    station locations using commercial power. **Class D may work all Field Day
    stations.**"
  - **E** — "Home stations - Emergency power: Same as Class D, but using
    emergency power for transmitters and receivers. Class E may work all Field
    Day stations."
  - **F** — "Emergency Operations Centers (EOC)".
- **Battery classes** — rule 4.2 "(Class A - Battery)" and 4.4 "(Class B -
  Battery)": "All contacts must be made using an output power of 5 watts or
  less and the power source must be something other than commercial power mains
  or motor-driven generator". 4.2 uses the words "Class AB" once. The exchange
  example is "3A CT"; the web app's class choice is the six letters with no
  battery letter, and its help says such a station "will be classified as Class
  B-Battery" from its power and source. Read here as a **listing**, not a
  letter sent on the air (OPEN QUESTION 7).
- **Location** — an ARRL/RAC section, or `DX`. The FAQ: "Give the section in
  which you are currently located."
- **Who**: "Field Day is open to all amateurs in the areas covered by the
  ARRL/RAC Field Organizations and countries within IARU Region 2. DX stations
  residing in other regions may be contacted for credit and may submit entries
  as check-logs."

No in-state / out-of-state split: one side, `all`. **Class D against Class D**:
the current rules put no restriction on it — "Class D may work all Field Day
stations."

## 4. QSO points by mode

> "7.1.1. Phone contacts count one point each. 7.1.2. CW contacts count two
> points each. 7.1.3. Digital contacts count two points each."

| Mode | Points |
| --- | --- |
| Phone | 1 |
| CW | 2 |
| Digital | 2 |

- "6.6. All voice contacts are equivalent." "6.7. All non-CW digital contacts
  are equivalent."
- FT8 and FT4 count. The FAQ: "Q. Can I operate FT4/FT8 for Field Day? A. All
  digital modes can be used during Field Day, provided they can accommodate the
  Field Day exchange." The landing page: "Any mode supporting the Field Day
  exchange is allowed."
- "6.8. Cross-band contacts are not permitted (Satellite QSOs cross-band
  contacts are exempted)." "6.10. No repeater contacts are allowed." "6.4. …
  Fully automated contacts are prohibited." "6.5. … Multi Streaming (eg. using
  Fox and Hound Mode; Dxpedition Mode, or MSHV) is prohibited."

## 5. Dupe rule

> "6.3. Field Day contacts are allowed using Phone, CW and Digital (non-CW)
> modes. Stations can be worked once per band per mode under this rule."

Band × mode (the three modes), for the whole period. A mobile that changes
section is still one station: "You may work a station only once per band/mode,
even if you change sections while mobile."

## 6. Multipliers

**NONE from contacts.** Sections are not counted.

## 7. Bonus stations and bonus points

No bonus stations. **Bonus points**, rule 7.3:

> "7.3. Bonus Points: All stations are eligible for certain bonus points,
> depending on their entry class. The following bonus points will be added to
> the score, after the multiplier is applied, to determine the final Field Day
> score. Bonus points will be applied only when the claim is made on the
> summary sheet and any proof required accompanies the entry or is received via
> email or normal mail delivery."

Eighteen numbered bonuses; 7.3.13 is two claims, so nineteen in `arrlfd.json`.

| Rule | Bonus (ARRL's heading) | Points | Count / cap | Classes ("Available to …") | id |
| --- | --- | --- | --- | --- | --- |
| 7.3.1 | 100% Emergency Power | 100 | per transmitter, "up to a total of 20 transmitters (maximum 2,000 points.)" | "Classes A, B, C, E, and F" | `emergencyPower` |
| 7.3.2 | Media Publicity | 100 | — | "all Classes" | `mediaPublicity` |
| 7.3.3 | Public Location | 100 | — | "Classes A, B and F" | `publicLocation` |
| 7.3.4 | Public Information Table | 100 | — | "Classes A, B and F" | `publicInformationTable` |
| 7.3.5 | Message Origination to Section Manager | 100 | — | "all Classes" | `messageToSectionManager` |
| 7.3.6 | Message Handling | 10 | each, "up to a maximum of 100 points (ten messages)" | "all Classes" | `messageHandling` |
| 7.3.7 | Satellite QSO | 100 | — | "Classes A, B, and F" | `satelliteQSO` |
| 7.3.8 | Alternate Power | 100 | — ("a minimum of five QSOs") | "Classes A, B, E, and F" | `alternatePower` |
| 7.3.9 | W1AW Bulletin | 100 | — | "all Classes" | `w1awBulletin` |
| 7.3.10 | Educational activity bonus | 100 | "One (1) 100-point bonus" | "Classes A & F entries and available clubs or groups operating from a club station in class D and E with 3 or more participants" | `educationalActivity` |
| 7.3.11 | Site Visitation by an elected governmental official | 100 | — | "all Classes" | `electedOfficialVisit` |
| 7.3.12 | Site Visitation by a representative of an agency | 100 | — | "all Classes" | `agencyVisit` |
| 7.3.13.1 | GOTA Bonus — each GOTA contact | 5 | each; "There is no limit to the number of contacts a single GOTA operator can make." | "Class A and F stations operating a GOTA station" | `gotaContacts` |
| 7.3.13.2 | GOTA Bonus — GOTA Coach | 100 | "a single 100-point bonus" | as above | `gotaCoach` |
| 7.3.14 | Web submission | 50 | — | "all Classes" | `webSubmission` |
| 7.3.15 | Field Day Youth Participation | 20 | each, "(up to a maximum of 100 points)"; Class B "(maximum of 40 points.)" | "any Class A, C, D, E, or F group"; Class B per 7.3.15.2 | `youthParticipation` |
| 7.3.16 | Social Media | 100 | — | "all classes" | `socialMedia` |
| 7.3.17 | Safety Officer Bonus | 100 | — | "Class A entries only" | `safetyOfficer` |
| 7.3.18 | Field Day Site Responsibilities Bonus | 50 | — | "Class B, C, D, E, or F entries" | `siteResponsibilities` |

Checks the generator makes: eighteen numbered rules in order; fifteen flat
bonuses summing to 1,400; the four counted ones (100 × 20, 10 × 10, 5 × no
limit, 20 × 5); eighteen checkboxes on the web-app form and eighteen lines on
the summary sheet.

Sentences that matter to the arithmetic:

- 7.3.1's example: "a club operating 3 transmitters plus a GOTA station and
  using 100% emergency power receives 300 bonus points."
- Rule 4: "Twenty (20) transmitters maximum are eligible for the purpose of
  calculating bonus points (2,000 points maximum)."
- 7.3.13.1: "The GOTA station bonus points are not multiplied by the power
  multiplier (this is a clarification of the rules published in 2023.)"
- The web app: "Note: Bonus points for satellite QSO, GOTA QSOs and web
  submission will be automatically determined from info entered elsewhere on
  this form."

## 8. Final-score multipliers — the power multiplier

> "7. Scoring: Scores are based on the total number of QSO points times the
> power multiplier corresponding to the highest power level under which any
> contact was made during the Field Day period plus the bonus points."

> "7.2. Power multipliers: The power multiplier that applies is determined by
> the highest power output of any of the transmitters used during the Field Day
> operation. Power output for classes A, B and C cannot exceed 500 watts Peak
> Envelope Power (PEP) transmitter output. Power output for classes D, E and F
> cannot exceed 100 watts Peak Envelope Power (PEP) transmitter output."

| × | Rule | Condition | The web app's label |
| --- | --- | --- | --- |
| 5 | 7.2.1 | "all contacts are made using a power of 5 watts or less and … a power source other than commercial mains or motor-driven generator is used (batteries, solar cells, water-driven generator)" | "5 watts or less and battery powered = 5x" |
| 2 | 7.2.2 | "5 watts or less, but the power source is from a commercial main or from a motor-driven generator"; or batteries charged from either | "100 watts or less = 2x" |
| 2 | 7.2.3 | "any or all contacts are made using an output power up to 100 watts or less" | "100 watts or less = 2x" |
| 1 | 7.2.4 | "any or all contacts are made using an output power greater than 100 watts" | "500 watts or less = 1x (Class A, B or C only)" |

- 7.2.5: "The power multiplier for an entry is determined by the maximum output
  power used by any transmitter used to complete any contact during the event.
  (Example: a group has one QRP station running 3 watts and a second station
  running 500 watts, the power multiplier of one (1) applies to all contacts
  made by the entire operation)."
- Class C: "If the Class C station is being powered from a car battery or
  alternator, it qualifies for emergency power but does not qualify for the
  multiplier of 5".
- The FAQ, of 100 W on battery and of QRP on a generator: "In both of these
  cases, the power multiplier is 2."
- The web app's fourth choice, "More than 500 watts (will not be listed in the
  results)", is not a tier and is not in the file.

The summary sheet's arithmetic: "14. Multiply line 12 times line 13 to
calculate your claimed score, exclusive of bonus points."

## 9. County-line / multi-location rules

None. One class and one section per entry.

## 10. Valid bands

> "2. Object: To work as many stations as possible on the 160-, 80-, 40-, 20-,
> 15- and 10-Meter HF bands, as well as all bands 50 MHz and above"

The landing page: "[No Field Day activity is permitted on the 60-, 30-, 17- or
12- Meter HF Bands.]"

Of the sixteen bands this app knows, twelve: 160, 80, 40, 20, 15, 10, 6 and
2 m, 1.25 m, 70 cm, 33 cm, 23 cm. The app has nothing above 23 cm and no
satellite band ("Satellite QSOs also count for regular QSO credit. Show them
listed separately on the summary sheet as a separate "band."").

## 11. Categories

The entry category *is* the exchange class. For the Cabrillo header the app
offers `CATEGORY-POWER` QRP / LOW / HIGH (a header only — the multiplier is the
tier of §8, because 5 W from the mains is QRP and still ×2) and
`CATEGORY-TIME: 24-HOURS` for a station held to rule 3.2.

**GOTA station** (Class A and F): "This station must use a different callsign
from the primary Field Day station." "QSOs made by this station may be claimed
for credit by its primary Field Day operation." The GOTA FAQ: "The QSOs made at
the GOTA station will also count toward the total QSO points, but those QSOs
will be scored the same as all other QSOs made by the primary Field Day
operation."

## 12. Cabrillo `CONTEST:` header

`ARRL-FD` — the WA7BNM registry's name (id 57); ARRL prints none.

> "8.7. Cabrillo format log files are NOT required for Field Day entries, but
> they will be accepted in lieu of the dupe sheets (but do not constitute an
> entry unless the web app or a corresponding summary sheet with complete
> mailed entry) is also submitted."

> "8.6. Complete station logs are NOT required for submission, and ARRL does
> not use the logs. … However, a list of stations worked sorted by band and
> mode (dupe sheet) is required."

The FAQ: "Any submission without a completed summary (either paper or
electronic) will be classified as a checklog."

There being no sponsor template, the QSO line is the app's own: frequency,
mode, date, time, own call, own class, own section, their call, their class,
their section — e.g. `QSO:  7035 CW 2027-06-26 1801 W1AW 3A CT DL1AAA 2A DX`.

## 13. Section list

No counties. The 85 ARRL/RAC sections of the app's built-in `sections` set
(contests.arrl.org/contestmultipliers.php?a=wve, "Version: 1.2.0, Revised: May
12, 2023"), plus the built-in `DX`. The FAQ on the split states: "Eight states
(California, Washington, Texas, Florida, New Jersey, Pennsylvania, New York and
Massachusetts – and the Canadian province of Ontario) have multiple ARRL
sections."

## 14. Engine shapes to watch

1. **A schema-2 contest file, not a party** — `Resources/Contests/arrlfd.json`,
   family `fieldDay`, one side `all`, no `pairing`.
2. **Exchange** = `class` (kind `classToken`, letters A–F, minimum 1) +
   `section` (kind `token`, sets `sections` and `dxToken`). Both `fixed`.
3. **No multiplier classes**, so `sideRules.all.multiplierFloor` is 1.
4. **The power multiplier is `scoreFactors.entryClasses`** — `over100W` ×1,
   `upTo100W` ×2, `qrpBattery` ×5, lowest first, because the engine gives an
   unchosen log the first. Not `scoreFactors.power`: the Cabrillo power
   category cannot tell 5 W on batteries (×5) from 5 W on the mains (×2).
5. **The bonuses are `scoreFactors.declaredBonuses`**, added after the factor.
   A counted bonus is `points × min(count, max)`. The schema's `max` is
   required, so the GOTA contacts carry 100,000 — more than one a second for
   27 hours. A bonus has no class eligibility and no per-class cap (KNOWN
   LIMITATION 3).
6. **Rule 3.2** is `operatingTime` `{maxMinutes: 1440, minOffMinutes: 1620}`,
   applying only to `CATEGORY-TIME: 24-HOURS`: with a minimum off time as long
   as the whole period no gap is ever credited, so "operated" time is elapsed
   time from the first contact — "24 consecutive hours, commencing when
   on-the-air operations begin" (OPEN QUESTION 8).
7. **Bands are not checked by the engine** (KNOWN LIMITATION 5).
8. **Mode groups** come from `ModeClass.classify`; DMR and C4FM fall under
   digital (KNOWN LIMITATION 6). No raw mode is excluded — FT8 counts.
9. **The GOTA station** is a second callsign; a log has one (KNOWN LIMITATION 4).
10. **Default CQ** `CQ FD`: ARRL prints no CQ call; `FD` is its own
    abbreviation ("FD Form"), not a rule.

## 15. What changed from the previous edition (Article 20)

Nothing, and ARRL says so: "No changes have been made to the rules in the past
year." The document fetched 2026-12-07 is byte for byte the one fetched
2026-08-17. The only 2027 fact is the date (June 26–27 against 2026's June
27–28). Rule 7.3.13.1 notes one earlier clarification ("this is a clarification
of the rules published in 2023") and 4.1.1 is marked "(updated for 2025)".

## 16. Open questions and known limitations

Numbered as in `arrlfd.json`'s notes.

1. **OPEN — the 2027 rules are not published.**
2. **LIMITATION — the Cabrillo file is the dupe sheet, not the entry.**
3. **LIMITATION — bonuses are added as claimed; class eligibility and the
   Class B youth cap are not enforced.**
4. **LIMITATION — GOTA contacts are not in this log.**
5. **LIMITATION — barred bands are scored if logged.**
6. **LIMITATION — digital voice is filed under Digital.**
7. **OPEN — battery classes are read as listings, not letters.**
8. **OPEN — the 24-hour limit applies only to a log that asks for it; whether
   it reaches home classes D and E is not stated.**
9. **LIMITATION — no satellite band, nothing above 23 cm.**

## 17. Call history and station memory (hints, not rules)

Not from the sponsor, and never a rule (Constitution, Article 1).

- **No call history file.** The N1MM listing carries none for Field Day as
  read 2026-12-07 — the `FD_2026-0xx` files in the July 2026 inventory are
  gone (`n1mm_contest_callhistory_verify.json`, `noFile`). The contest file
  names no source, Contest Setup shows no download row, and
  `gen_arrlfd.py` stops if the bank ever records a file, so the mapping is
  written on purpose when one returns.
- **Your own logs.** A station worked on another band or mode is offered the
  class and section it gave then; an earlier Field Day log offers both too
  (a class changes from year to year, which is why an offer is grey and
  yours to type over); a state copied in another contest is offered only
  where it is also a section.
