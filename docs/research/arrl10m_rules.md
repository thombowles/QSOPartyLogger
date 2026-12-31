# ARRL 10-Meter Contest — Rules Research

Banked 2026-12-07 for the 2026 running (12–13 December). **Not a State QSO
Party**: a single-band worldwide contest, entered here as a v2 contest file
(`Resources/Contests/arrl10m.json`, family `dx`). Article 15's fourteen
sections are kept, in order; the two that only a party has (county lines, a
county list) say what stands in their place.

Raw sources, beside this file: `arrl10m_rules_2026.txt` (nine blocks, each
with its URL, fetch date and printed revision), `arrl10m_multipliers_2026.txt`,
`arrl10m_rules_v2.0.pdf`. Generator: `gen_arrl10m.py`. Results check:
`arrl10m_results_probe.py`.

## 1. Sponsor / sources

ARRL — the American Radio Relay League, Contest Program. Queries:
`contests@arrl.org`, 860-594-0232.

| Source | URL | Revision as printed | Fetched |
| --- | --- | --- | --- |
| **The rules** — "ARRL 10-Meter Contest Rules" | `https://www.arrl.org/files/file/Contest%20Rules%20PDFs/2026/10%20Meter%20Rules%20v%202_0%20-%202026.pdf`, linked from `https://www.arrl.org/10-meter` as "Click Here for the Complete ARRL 10-Meter Contest Rules (PDF)" | page footer "Version 2.0"; HTTP Last-Modified Fri, 24 Jul 2026; inside it "Entry Categories … Version 1.6 – 22 Nov 2023", "Rules for Entry Version 1.3 – 8 Dec 2023", "Log Submission Rules Version 1.01 – 30 April 2020", "Definitions and Glossary Version 1.06 – 15 Jul 2022" | 2026-12-07 |
| Superseded revision | `https://contests.arrl.org/ContestRules/10M-Rules.pdf` | page footer "Version 1.3b"; HTTP Last-Modified Thu, 22 Aug 2024 | 2026-12-07 |
| ARRL Contest Multipliers List | `https://contests.arrl.org/contestmultipliers.php?a=usa`, `?a=ve`, `?a=xe` | "Version: 1.2.0, Revised: May 12, 2023" | 2026-12-07 |
| ARRL's 10 Meter page | `https://www.arrl.org/10-meter` | none printed | 2026-12-07 |
| Contest portal | `https://contests.arrl.org/10m/` | "Version: 1.5.1, Revised: August 16, 2023" | 2026-12-07 |
| ARRL contest calendar | `https://contests.arrl.org/calendar.php` | "Version: 1.5.2, Revised: July 9, 2025" | 2026-12-07 |
| Log upload form | `https://contest-log-submission.arrl.org/index.php?eid=21` | "Version: 3.13.2, Revised: December 1, 2026" | 2026-12-07 |
| A log the sponsor accepted (2025, K5TR) and its result | `https://contests.arrl.org/showpubliclog.php?cn=10m&yr=2025&call=K5TR`, `https://contests.arrl.org/scores.php` | — | 2026-12-07 |
| Cabrillo header specification (WWROF) | `docs/research/cabrillo_v3_header_spec.txt` | "Last update: 5 June 2025" | 2026-07-28 |

**Two revisions are being served.** The contests.arrl.org host still serves
Version 1.3b (August 2024); the arrl.org contest page links Version 2.0 (July
2026). They were compared line by line — the diff is block 2 of
`arrl10m_rules_2026.txt`. Version 2.0 adds the youth paragraph, drops the paper
log rules ("Online Log Submission is required"), and rewords one exchange
sentence ("send ITU Region (1-3)" became "send their ITU Region (1, 2 or 3)").
**No scoring, exchange, multiplier, operating-time or category sentence
differs.** Everything below quotes Version 2.0.

Log submission: "Upload your log at contest-log-submission.arrl.org no later
than SEVEN (7) days after the contest is over at 2359 UTC." The portal prints
"Logs due: 2359Z Dec 20".

## 2. Dates and times for 2026, in UTC

> Second full weekend in December. Begins 0000 UTC Saturday and runs through
> 2359 UTC Sunday.

December 2026 begins on a Tuesday; its first Saturday is the 5th, so the second
full weekend is the 12th and 13th. The portal prints the same — "2026: 0000Z,
Dec 12 - 2359Z, Dec 13" — and so does the calendar's 10M row ("Dec 12-13"). The
generator computes the formula and asserts both pages agree with it.

| | UTC |
| --- | --- |
| Start | 2026-12-12 00:00:00 (Saturday) |
| End | 2026-12-13 23:59:59 (Sunday) — shipped as the exclusive instant 2026-12-14 00:00:00 |

> Operate for a maximum of 36 hours out of the 48-hour period. Off times must
> be at least 30 minutes long.

Special rules 1.1 and 1.2 say the same, of "all stations". Modelled as
`operatingTime: { maxMinutes: 2160, minOffMinutes: 30 }`, applying to every
entry.

## 3. Exchange

> All stations send a signal report. W/VE stations, including Alaska and
> Hawaii) send their state or province. (District of Columbia stations send
> "DC".) Mexican stations send their state or province. DX stations send a
> serial number. Maritime mobile stations send their ITU Region (1, 2 or 3).

(The unbalanced parenthesis is the sponsor's.) Special rule 4 repeats it and
adds: "Hawaii (KH6) and Alaska (KL7) operate as US stations and not DX
stations."

| Kind of station | Sends | In the file |
| --- | --- | --- |
| W/VE, with Alaska and Hawaii | RS(T) + state or province | side `wve`, sets `states`, `provinces` |
| Mexico | RS(T) + state | side `xe`, set `mexicanStates` |
| DX | RS(T) + serial number | side `dx`, the dynamic set `memberNumber` (any number 1–99999) |
| Maritime mobile | RS(T) + ITU Region 1, 2 or 3 | accepted as a number; **not counted** (section 6) |

The sponsor's two examples: `VE6SH 599 CT` answered `599 AB`; `PY5EG 59 CT`
answered `59 1256`.

RST is part of the exchange. The whole of the rest is **one field** — the
sponsor's log line has one column after the report (section 12) — so the file
has two elements: `rst`, and `location` (kind `token`), which accepts any of
the three lists or a number, whoever the entrant is.

## 4. QSO points by mode

> Each phone contact counts for two (2) QSO points. Each CW contact counts for
> four (4) QSO points.

Phone 2, CW 4. "Both Phone and CW may be used" — nothing else; a digital row is
not a contest contact.

## 5. Dupe rule

> Contact stations only once per mode.

Special rule 2.2: "Mixed-Mode entrants may contact stations for contest credit
once on phone and once on CW." One band, so `dupe: { scope: bandMode }`; not
location-sensitive (a station does not become new by sending something else).
"LGCK.1. Duplicate contacts are removed with no additional scoring penalty."

## 6. Multipliers

> To calculate your final score, multiply the total QSO points by the number of
> US states (plus the District of Columbia), Canadian Provinces and
> Territories, Mexican states, DXCC entities, and ITU regions you contacted.
> Each multiplier counts once on phone and once on CW.

Special rule 5.2:

> 5.2.1 Multipliers count once on phone and once on CW.
> 5.2.2 W/VE and Mexican states, the District of Columbia (DC), and Canadian
> Provinces and Territories plus Labrador. (See the ARRL Contest Multipliers
> List.)
> 5.2.2.1 Hawaii (KH6) and Alaska (KL7) count as US states.
> 5.2.3 DXCC entities
> 5.2.4 ITU regions

**There is one rule for every entrant** — the rules make no distinction by
where the entrant is (Article 16's asymmetry does not arise), so all three
sides count the same four classes, each `perMode`, no cap:

| Class | Value | Scope |
| --- | --- | --- |
| `state` | the received token, when it is one of the 51 | once per mode |
| `province` | the received token, when it is one of the 14 | once per mode |
| `mexicanState` | the received token, when it is one of the 32 | once per mode |
| `country` | the DXCC entity of the worked **callsign**, found through cty (rule 6.3: "Call signs must indicate the DXCC entity of operation"), except the United States, Canada, Alaska, Hawaii and Mexico, and except a `/MM` or `/AM` call | once per mode |
| ITU region | **not modelled** — see section 14 | — |

Maritime and aeronautical mobiles: "OPRG.5.1. In contests in which DX stations
may be worked by W/VE stations, contacts with aeronautical mobile and maritime
mobile stations outside the US and Canada count for contact credit only." So a
`/MM` earns no entity; the 10-Meter rules then give it an ITU region instead.

### What the sponsor's results say

The rules list "DXCC entities" and never say whether a station that gives a
state or province — American, Canadian, Mexican, Alaskan, Hawaiian — is an
entity as well. (They say only that Hawaii and Alaska "count as US states".)
The sponsor publishes both halves of the answer: each entrant's final QSO and
multiplier counts, and the log each sent in. `arrl10m_results_probe.py` counts
a published log the way the file does (H0) and then with each other reading
added. A log that log checking left untouched — final QSOs equal to the
distinct contacts in the file — decides the question; one that lost contacts
only bounds it. Its output, 2025 running, run 2026-12-07:

```text
call     final mults | lines distinct |   H0  +XE +KH/KL +W/VE | reading
W5JCC       40    22 |    40       40 |   22   22     22    24 | untouched: fits H0, +XE, +KH/KL; rules out +W/VE
KG5UNK      30    16 |    30       30 |   16   16     17    18 | untouched: fits H0, +XE; rules out +KH/KL, +W/VE
KT7P        41    41 |    41       41 |   41   42     41    43 | untouched: fits H0, +KH/KL; rules out +XE, +W/VE
W7ES       125    48 |   125      125 |   48   49     49    50 | untouched: fits H0; rules out +XE, +KH/KL, +W/VE
N6DHZ       81    60 |    81       81 |   60   60     62    64 | untouched: fits H0, +XE; rules out +KH/KL, +W/VE
KD7KDO      30    22 |    31       31 |   22   22     23    24 | 1 removed by log checking: sponsor is 0 below H0
N5KWN      114    54 |   115      115 |   54   54     55    56 | 1 removed by log checking: sponsor is 0 below H0
NO5V       161    64 |   165      163 |   64   64     64    66 | 2 removed by log checking: sponsor is 0 below H0
W5CUB      145    55 |   146      146 |   55   56     56    57 | 1 removed by log checking: sponsor is 0 below H0
WA8ZBT     307    88 |   308      308 |   88   89     88    92 | 1 removed by log checking: sponsor is 0 below H0
KD2KW      322   108 |   334      332 |  108  109    110   110 | 10 removed by log checking: sponsor is 0 below H0
WB0TEV     327    94 |   333      329 |   94   95     96    96 | 2 removed by log checking: sponsor is 0 below H0
K5TR      2595   146 |  2758     2655 |  147  148    149   149 | 60 removed by log checking: sponsor is 1 below H0
```

All five untouched logs equal H0. Mexico as an entity is ruled out by KT7P and
W7ES; Alaska and Hawaii by KG5UNK, W7ES and N6DHZ; the United States and
Canada by all five. No log anywhere in the table scores above H0. So the file
excludes those five entities, and says in its notes (`RULE INFERENCE`) and a
`ruleInference` caveat that the reading is the sponsor's results, not the
sponsor's text.

The probe resolves entities through cty.csv by prefix. The app resolves them
through cty.csv too (`list: arrlViaCTY`, section 14).

## 7. Bonus stations and bonus points

**NONE.** The rules name no bonus station and award no bonus points.

## 8. Final-score multipliers

**NONE.** "5.3 Final score equals the total QSO points times the total
multipliers contacted." No power, category or overlay factor.

The sponsor's worked example:

> KA1RWY makes 2235 contacts including 1305 phone QSOs, and 930 CW QSOs, for a
> total of 6330 QSO points. On phone, she works 49 states, 10 Canadian
> provinces, 3 Mexican states, 20 DXCC entities and a maritime mobile station
> in Region 2 for a total of 49+10+3+20+1 = 83 phone multipliers. On CW she
> works 30 states, 8 Canadian provinces, 1 Mexican state, and 18 DXCC entities
> for a total of 30+8+1+18 = 57 CW multipliers. Her final score = 6330 QSO
> points x (83+57) multipliers = 6330 x 140 = 886,200 points.

1305 × 2 + 930 × 4 = 6330 and 6330 × 140 = 886,200: the generator asserts the
arithmetic, and `ARRL10MeterTests` reproduces the formula at a scale a test can
hold.

## 9. County-line / multi-county rules

Not applicable — no station gives more than one location. In its place, the
rule about where a station is: "6.3 Call signs must indicate the DXCC entity of
operation. For example, a KL7 station operating in Florida must use a call sign
such as KL7AA/W4 and a US station operating in Puerto Rico must use KP4/W9JJ or
the equivalent."

## 10. Valid bands

> Use only the 28-MHz band. Both Phone and CW may be used.

`bands: ["10m"]`. Within it: "6.2 CW contacts must take place below 28.3 MHz."
— **not checked** by the file.

## 11. Categories

> Single Operator and Single Operator Unlimited stations in any power category
> can enter as Mixed-Mode, CW-Only, or Phone-Only. Multioperator stations may
> only enter as Mixed-Mode.

The category table ("Entry Categories for ARRL 10-Meter Contest, Version 1.6"):
Single Operator (QRP, Low, High; no spotting), Single Operator Unlimited (QRP,
Low, High; spotting), Multioperator Single Transmitter (Low, High; **no QRP**),
Checklog. QRP is "5 watts PEP output or less", Low Power "100 watts PEP output
or less", High Power 1500 W or the licence limit.

| Cabrillo header | Values offered |
| --- | --- |
| `CATEGORY-OPERATOR` | `SINGLE-OP`, `MULTI-OP`, `CHECKLOG` |
| `CATEGORY-ASSISTED` | `NON-ASSISTED`, `ASSISTED` (Unlimited) |
| `CATEGORY-POWER` | `HIGH`, `LOW`, `QRP` |
| `CATEGORY-BAND` | `10M` |
| `CATEGORY-MODE` | `MIXED`, `CW`, `SSB` — written from the modes in the log |
| `CATEGORY-TRANSMITTER` | `ONE` |

> Limited Antennas Overlay: Any Single Operator or Single Operator Unlimited
> entrant can enter using the Limited Antennas Overlay. Operation is limited
> to the use of single-element antennas such as a single vertical, end-fed
> wire, or a single dipole antenna no more than 50 feet above ground at its
> highest point.

The overlay, and the "25 or younger" youth box, are answers on the upload form
("Click on any overlay categories that describe your operation: Limited
Antennas (see rules)"). The sponsor publishes no `CATEGORY-OVERLAY:` word for
either, so the file offers none rather than invent one.

Not enforced: Multioperator is Mixed-Mode only and has no QRP class; a
CW-Only or Phone-Only entry holds one mode.

## 12. Cabrillo `CONTEST:` header

**`ARRL-10`.** Authority, in order:

1. The rules designate the format — "ELOG.1. The official ARRL format for
   electronic logs is the Cabrillo format (wwrof.org/cabrillo)." — and that
   specification's `CONTEST:` list carries `ARRL-10`
   (`cabrillo_v3_header_spec.txt`).
2. The logs the sponsor accepted and publishes carry it (`CONTEST: ARRL-10`,
   K5TR 2025, block 7 of the banked sources).
3. WA7BNM's registry agrees ("199 | ARRL 10-Meter Contest | ARRL-10"), as
   corroboration only.

The QSO line the sponsor's robot took — the app's line matches these, column
for column, in `ARRL10MeterTests`:

```text
QSO: 28000 PH 2025-12-13 0001 K5TR 59 TX N7GND 59 OR
QSO: 28000 PH 2025-12-13 0001 K5TR 59 TX SJ2W 59 72
QSO: 28000 PH 2025-12-13 0033 K5TR 59 TX XE1ZTW 59 EMX
QSO: 28000 PH 2025-12-13 0341 K5TR 59 TX KL7YK 59 TX
```

`LOCATION:` — the Cabrillo specification: "For USA and Canada stations LOCATION
must be the ARRL section abbreviation. For foreign stations LOCATION must be
'DX'." The accepted log says `LOCATION: STX`. The upload form asks again:
"Location During Contest: Select ARRL/RAC sections, Mexican states or DX". The
app writes the **section** Contest Setup asks a W/VE entrant for (`STX`), and
`DX` for an entrant outside W/VE/XE; a Mexican entrant is asked too and enters
`DX` — section 14.

## 13. Token lists (in place of a county list)

Generated by `gen_arrl10m.py` from the banked Multipliers List pages, with hard
count assertions; nothing typed.

| Set | Count | Abbreviation | Source page's own words |
| --- | --- | --- | --- |
| `states` | 51 | 2 letters | "the names of the United States, along with their standard abbreviations. (Note: District of Columbia may only be considered as a separate multiplier for some contests.)" |
| `provinces` | 14 | 2 letters | "the names of the Canadian Provinces and Territories … (Note: Labrador may only be considered a separate province for some contests.)" |
| `mexicanStates` | 32 | 3 letters | "the names of the 32 Mexican multipliers used in the ARRL 10-Meter Contest" |

Anomalies, flagged so nobody "fixes" them:

- **DC is a multiplier here** (rule 5.2.2), so the 51 includes it.
- **Labrador is its own multiplier**, `LB`, printed "Labrador (VO2)"; the
  province is `NF`, printed "Newfoundland and Labrador (VO1/VO2)". **There is
  no `NL`** on the sponsor's list, and the file refuses it. K5TR's published
  2025 log has its two VO1 contacts as `NF` (VO1GO, VO1KVT). The file's own
  `provinces` set (14) shadows the app's built-in one (13, with `NL`).
- "Yukon Territories" is the sponsor's spelling; the abbreviation `YT` is
  unaffected.
- Mexican look-alikes: `CMX` Ciudad de México and `EMX` Estado de México;
  `CHI` Chiapas and `CHH` Chihuahua; `BAC` Baja California and `BCS` Baja
  California Sur; `QRO` Querétaro and `QUI` Quintana Roo. Names keep the
  sponsor's accents.
- No abbreviation is in two lists (asserted), which is what lets one field
  hold all three. `PA`, `ON`, `SK` and the like are states and provinces here
  and never DXCC prefixes: DX stations send numbers.

## 14. Engine shapes to watch

What the file does, where it stops, and the smallest change that would close
each gap. Line numbers are at commit f9b9ba2.

1. **The entry row is the contest's own exchange spec.** No party file claims
   this id, so the row is `ContestEntryForm`
   (`Sources/Core/Engine/ContestEntryForm.swift`): a call, the report, and
   the one `location` field, which takes a state, a province, a Mexican state
   or a number whoever is being worked. `testTheEntryRowOfAWVEEntrant` pins
   what an operator types on the day — `ct` from K1ABC, `123` from DL1AA,
   `cmx` from XE1AA are valid; an empty field waits; `ZZ` is refused; Space
   goes from the call to that field.
2. **The entrant's side comes from the callsign.**
   `ContestEntryForm.defaultSide` (line 339) evaluates `Side.predicate`
   against cty: KE5CW, VE3ABC, KL7AA and KH6AA are `wve`, XE1AA is `xe`, DL1AA
   is `dx`. The side decides what Contest Setup takes as the entrant's own
   exchange (`validateSent`, line 275: `TX` for `wve`, never a number) and
   what the messages key (`{CALL} {RST} {EXCH}`). It does **not** change the
   score or the file: all three sides send the same two fields and count
   alike, which `testEverySideScoresAndExportsAlike` pins — including for a
   log whose side nobody chose, which is scored as the last-listed side
   (`ContestDefinition.resolvedSideID`,
   `Sources/Core/Contests/ContestDefinition.swift:219`).
3. **ITU regions.** "Maritime mobile stations send their ITU Region (1, 2 or
   3)"; "5.2.4 ITU regions". A resolver can be switched *off* by suffix
   (`Resolver.unlessSuffix`, `Sources/Core/Contests/MultiplierClass.swift:178`)
   but not *on*, and a region digit is indistinguishable from a serial. The
   smallest additive change: `Resolver.onlySuffix: [String]?` (nil = today),
   with a `receivedToken` resolver over a three-token `ituRegions` set gated
   by `onlySuffix: ["MM"]`.
4. **A DX entrant's serial number.** "DX stations send a serial number."
   `ExchangeElement.fixed` and `kind` are per element, not per side
   (`Sources/Core/Contests/ExchangeElement.swift:93`), so the one field cannot
   be a fixed token for one side and a counting serial for another. Smallest
   additive change: `SentSpec.serial: Bool` (default false). Until then a
   `dx` entrant's messages key `{RST} {EXCH}` with one fixed number behind it.
5. **`LOCATION:` as an ARRL/RAC section — closed.** `CabrilloSpec.location:
   section` reads the section Contest Setup stores for a side whose exchange
   has none (`ContestSetup.headerSectionID`; the 85 are bundled in
   `Resources/Data/arrl_sections.json`). What is left is the Mexican entrant,
   who is asked for a section and enters `DX` where the upload form offers a
   Mexican state (KNOWN LIMITATION 1).
6. **The entity is found through cty** (`list: arrlViaCTY`,
   `ScoreEngine.entityValue`, `Sources/Core/Engine/ScoreEngine+Contest.swift:378`),
   because the bundled ARRL roster prints too few prefixes to place a
   callsign. Measured on K5TR's published 2025 log — 613 serial-sending calls,
   each asked of the engine and compared with the cty.dat prefix table:

   | List | Calls resolved differently | Counted entities found, of 79 |
   | --- | --- | --- |
   | `arrl` (the roster) | 27 | 77 — Asiatic Russia and Madeira lost |
   | `arrlViaCTY` | 1 | 79 |

   The 27 under the roster: 2E0JDQ 2E0PLA 2I0TJR AZ1D AZ6H L71D L75M RZ0L TM1C
   TM1X TM3DX TM4T TM6M TM7J VJ2W VJ2X VJ2Z XQ3WD to nothing; MM0TFU MM7JNT
   MM9YTN (Scotland) and MW0YVK MW7FON (Wales) to England; CQ9A (Madeira) to
   Portugal; NP4VM WP3GW WP4RF (Puerto Rico) to the United States.
   `testEntitiesAreFoundThroughCTY` pins a call of each kind.

   The one that remains is **KP4WW**: cty.dat lists that call, by itself, as
   being in the United States, so it earns no entity though it sent K5TR a
   serial number. That is cty's per-callsign knowledge overriding the prefix,
   where the rule goes by the callsign ("Call signs must indicate the DXCC
   entity of operation") — `KNOWN LIMITATION 4`, a `ruleInference` caveat. It
   cuts both ways: K5TR's log also has KL7YK sending `TX`.

   Still true under any list: nothing ties the entity to what was received,
   so a DX call that sent a state earns the state and its entity
   (`testKnownLimitationADXCallThatSentAStateEarnsBoth`). An optional
   `Resolver.whenReceivedIn: [String]?` (the owning sets for which the
   resolver fires; nil = today) would close it.
7. **The field's hint says "member number".** The dynamic set is named for
   CWT; the validator's hint for this element reads "state, province, Mexican
   state, or member number" (`Sources/Core/Contests/ExchangeValidator.swift:231`).
   The sponsor's word is "serial number".
8. **Not enforced:** CW below 28.3 MHz; the band itself (`classify` filters by
   mode, not band — `Sources/Core/Engine/ScoreEngine+Contest.swift:45`);
   Multioperator being Mixed-only with no QRP; `CATEGORY-BAND:` is whatever
   the station profile holds (`ALL` when unset; the sponsor's published logs
   carry `10M` and `ALL` alike).
9. **Past 36 hours.** The engine marks rows after the limit out of time: they
   earn nothing and stay in the file. The rules set the limit and do not say
   what becomes of such a contact (`OPEN QUESTION 1`).

## 15. Call history and station memory (hints, not rules)

Not from the sponsor, and never a rule (Constitution, Article 1): what the app
may *offer* for a station, grey, into the one field after the report.

- **The N1MM community's file.** `ARRL10M_2026-003.txt` (listed 2026-03-05,
  12097 stations) declares `# ARRL10M` and has one column after the call:
  `!!Order!!,Call,State,` — 95 distinct values, US states and DC, Canadian
  provinces and territories, Mexican states. The contest file names the
  prefix `ARRL10M`, the token `ARRL10M`, and maps `location` ← `State`. Read
  2026-12-07 in a browser; banked in `n1mm_contest_callhistory_verify.json`,
  mechanics in `n1mm_callhistory.md`.
- **Your own logs first.** A station worked on phone is offered its state on
  CW; a station in an earlier running of this contest, or whose state you
  copied in any other contest, likewise. The file ranks last.
- **A serial number is never offered.** The same field carries a DX station's
  number, and his last number is not his next one: a bare number is refused
  as an offer whatever its source, and a state is offered only for a call on
  a side that sends one (`testAStateIsOfferedAndASerialNumberNeverIs`).

## Re-verified 2026-12-30: the 2027 date

The calendar banked in `arrl10m_rules_2026.txt` prints six years, and its 2027 column
says "Dec 11-12", the second full weekend. ARRL's contest page still links the 2026
rules, Version 2.0, which say what the definition says.

- **Window: 2027-12-11 00:00Z to 2027-12-13 00:00Z**, the second instant exclusive.
