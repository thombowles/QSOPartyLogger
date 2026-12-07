# Winter Field Day (WFD) — Rules Research

Researched 2026-12-07 for Mac contest logger implementation, at KE5CW's
request, for the **2027 running (January 23–24, 2027)**. Not a State QSO
Party, and by the sponsor's own account not a contest: "We consider Winter
Field Day an Operating Event rather than a traditional contest." The Article
15 template is applied with the county sections answered honestly: there are
no counties, no home region and no multipliers from contacts — the score is
QSO points times a factor built from **objectives the entrant claims**.

## 1. Sponsor / sources

- Sponsor: **Winter Field Day Association (WFDA)**, winterfieldday.org.
- **Rules (HTML)**: "WFDA Presents the 2027 Winter Field Day Event!",
  https://winterfieldday.org/sop.php — an empty viewer filled from
  `/queries/query_rules.php` (29,063 bytes, sha256 `c47839da…714e9a`, no
  `Last-Modified`). No version string in the HTML; its edition markers are
  "Winter Field Day is back for 2027" and "Notable changes for Winter Field
  Day 2027". Fetched 2026-12-07.
- **Rules (PDF)**: https://winterfieldday.org/downloads/2027-rules-v3.pdf,
  linked from the HTML's "Download the complete WFD rules by clicking here".
  Cover: **"Version 3, 04 OCT 2026"**. `Last-Modified: Sun, 04 Oct 2026
  20:18:02 GMT`, 1,009,258 bytes, sha256 `d488e44d…7b4815b3`, 14 pages.
  Fetched 2026-12-07, banked as [`wfd_rules_2027.pdf`](wfd_rules_2027.pdf).
- Both, with the home page's date line and the resources page's rule lines,
  are banked as [`wfd_rules_2027.txt`](wfd_rules_2027.txt) (sections [1]–[4]).
  **HTML against PDF**: from "Notable changes for Winter Field Day 2027" to the
  Cabrillo example's "END-OF-LOG:" the two are the same text word for word
  (2,674 words against 2,673; the differences are a capital letter, a space in
  "callsign .adi", and two separators). The PDF adds a cover, an Event Summary
  sheet, map instructions and a flyer.
- **Superseded edition consulted (Article 20)**: the 2026 rules, "V3 9.8.25",
  fetched 2026-08-17, banked as [`wfd_rules_2026.txt`](wfd_rules_2026.txt).
  The diff is in §15 below.
- **A stale page on the sponsor's own site**: https://winterfieldday.org/resources.php
  was not revised for 2027 and disagrees with the 2027 rules on the weekend
  formula ("always on the last full weekend of January"), the bands ("the 160,
  80, 40, 20, 15, and 10 meter HF bands and all bands above 50 MHz") and the
  log deadline ("before 11:59 UTC on March 1st"). The rules document governs;
  the page is banked so the disagreement is on record.
- **Log submission**: an upload form on the sponsor's site — "submit your log
  onto our website by filling in the form and uploading a Cabrillo or ADIF
  file containing the proper exchange data. Logs must be submitted by 23:59 UTC
  on March 1st. Late entries cannot be accepted." The objectives are claimed
  on that form: "When you submit your log, we will ask you to select your
  completed objectives."
- WA7BNM Cabrillo-name registry (contestcalendar.com/cabnames.php, fetched
  2026-08-17, banked in [`cabrillo_v3_spec_2025.txt`](cabrillo_v3_spec_2025.txt)):
  "421 | Winter Field Day | WFD" — and the sponsor prints `CONTEST: WFD` itself.
- Generator: [`gen_wfd.py`](gen_wfd.py) — asserts every sentence quoted below
  against the banked text (HTML and PDF both) and parses every list.

## 2. Dates and times for 2027, in UTC

> "Operational Period: Winter Field Day is held the 4th full weekend in
> January. For 2027, it will be held on January 23rd and 24th. The 30-hour
> operational period starts at 1600 UTC on Saturday (11 am EST), the 23rd, and
> ends at 21:59 UTC on Sunday, the 24th (4:59 pm EST). Stations may begin
> setting up no earlier than 16:00 UTC (11 am EST) on the Friday before.
> However, cumulative set-up time shall not exceed 12 hours."

| | UTC |
| --- | --- |
| Start | **2027-01-23T16:00:00Z** (Saturday) |
| End (exclusive) | **2027-01-24T22:00:00Z** (Sunday) |

- "21:59" names the last minute; 16:00 Saturday to 22:00 Sunday is the printed
  "30-hour operational period". The file's window is half-open, `[start, end)`.
- **Formula against print (Article 19)**: the Saturdays of January 2027 are the
  2nd, 9th, 16th, 23rd and 30th, each with its Sunday in January, so the 4th
  full weekend is the 23rd–24th — the printed dates. It is **not the last**
  full weekend (the 30th–31st), which is what the 2026 PDF's formula and the
  stale resources page would give. The home page agrees: "January 23rd & 24th,
  2027" and "the 4th full weekend of January". The generator computes this.
- No operating-time limit: all 30 hours may be operated. ("Operate six
  continuous hours" is an objective, not a limit.)

## 3. Exchange

> "Exchange: The designated Winter Field Day exchange includes your callsign, a
> category letter, a class number, and a location identifier."

**No RST.** "Nothing additional is required in the exchange. However, we
encourage you to exchange additional information such as signal report, county,
grid square, temperature…" — optional chat, not logged.

- **Class** — "A number designated by the number of transceivers (stations) at
  your location that are capable of transmitting simultaneously. 1, 2, 3, etc."
- **Category** — one letter:
  - "H - Home station: operating inside a permanent livable residence."
  - "I - Indoor station: operating away from Home but from inside an insulated,
    weather-protected building (or structure) on a permanent foundation."
  - "O - Outdoor station: operating from a partly or fully exposed building or
    shelter that does not typically have plumbing, HVAC, or running water
    available."
  - "M - Mobile / Mobile Stationary: operating from a mobile or potentially
    mobile structure like an RV, car, van, sailboat, cargo trailer…"
- **Location identifier** — "US and Canadian stations will use the ARRL / RAC
  Section as designated by those organizations. Mexico stations will use MX.
  All other stations will use DX."
- **Sent as number-then-letter, then the location**: "If you have two stations
  and you are mobile in East Pennsylvania, you are 2M EPA. One station at home
  in Georgia would be 1H GA. Four stations outdoors in West Texas would be 4O
  WTX. Six stations indoors in Minnesota would be 6I MN."
- **Fixed for the event**: "Your Class, Category, and Location Identifiers must
  remain the same throughout the whole event, even if you move your operation
  across ARRL/RAC sections or change from outdoor to indoor operating."

There is no in-state / out-of-state split and DX stations send the same shape
with `DX` — one side, `all`.

Terminology note: the 2026 edition called the number the "category number" and
the letter the "class identifier"; 2027 swaps the words ("a category letter, a
class number"). The token on the air is unchanged.

## 4. QSO points by mode

> "QSO Points: Phone contacts count as one point each, and all CW and digital
> modes count as two points each."

> "Modes are combined into three groups: CW, Phone, and Digital. CW includes CW
> and MCW. Phone includes SSB, AM, FM, DMR, C4FM, and all other amateur radio
> voice modes. If the result is voice, it's Phone. Digital includes PSK, RTTY,
> Olivia, Packet, SSTV, ATV, JS8Call, and all other amateur radio data and
> image modes except the ones listed below. If the result is text or image,
> it's Digital."

| Group | Points |
| --- | --- |
| Phone | 1 |
| CW | 2 |
| Digital | 2 |

**Barred modes**: "All modes, except WSJT modes¹, may be used." — "¹ WSJT modes
include: FT2, FST4, FT4, FT8, JT4, JT9, JT65, Q65, MSK144, WSPR, FST4W, and
Echo. These modes do not pass emergency traffic effectively and therefore are
not appropriate for Winter Field Day." Twelve names.

**What counts at all**: "You may only claim credit for contacts that are on one
band, one mode, simplex, and made directly to the receiving station.
Cross-band, repeated, relayed, meshed, and/or internet-linked contacts do not
count. Do not log any such contacts."

## 5. Dupe rule

> "You may only contact other field day stations once per band-mode
> combination, for a maximum of three times per band. So K4FUN may be contacted
> on 20m using Phone, CW, and Digital for a total of five Points (one point for
> Phone, two points for CW, and two points for Digital). Any additional contact
> with K4FUN on 20m would be considered a duplicate and would not give any
> additional points."

Band × **mode group**, for the whole event (no per-day reset).

## 6. Multipliers

**NONE from contacts.** A new section, `MX` or `DX` is worth its QSO points and
nothing more. The only multiplier is the objective factor of §8.

## 7. Bonus stations and bonus points

**NONE.** No bonus stations and no added points; the objectives multiply, they
do not add.

## 8. Final-score multipliers — the objectives

> "Objective & Multipliers: … an Objective Multiplier (OM) has been assigned to
> each objective. We will add 1 to your objective multiplier, so you still get
> your QSO points if you do not complete any objectives. To calculate your
> overall score, we will take your OM+1 and multiply that number by your total
> QSO points."

> "Total score = (total QSO points) x (OM+1) The +1 is for participating."

The thirteen 2027 objectives, in the rules' order, with the OM each paragraph
ends on. The PDF's Event Summary sheet lists the same thirteen with the same
values; the generator requires the two to agree (count 13, sum **34**).

| # | Objective (the sponsor's heading) | OM | id in `wfd.json` |
| --- | --- | --- | --- |
| 1 | Operate station equipment on alternative power | 1 | `altPowerEquipment` |
| 2 | Operate 100% on alternative power | 2 | `altPower100` |
| 3 | Operate away from home | 3 | `awayFromHome` |
| 4 | Deploy and make at least one contact on multiple antennas | 1 | `multipleAntennas` |
| 5 | Send and receive the WFD SSTV image | 2 | `sstvImage` |
| 6 | Set up and make at least three contacts on a cross-band repeater | 3 | `crossBandRepeater` |
| 7 | Send and receive at least one Winlink email | 1 | `winlinkEmail` |
| 8 | Copy the Winter Field Day Bulletin | 1 | `bulletin` |
| 9 | Make three contacts on at least six (6) different bands | 6 | `sixBands` |
| 10 | Make three contacts on at least twelve (12) different bands | 6 | `twelveBands` |
| 11 | Use multiple modes | 2 | `multipleModes` |
| 12 | Operate the event QRP | 4 | `qrp` |
| 13 | Operate six continuous hours during the event | 2 | `sixHours` |

Sentences that decide how they combine:

- **One implies another.** Of #2: "Achieving this objective qualifies you for
  the 'Operate station equipment on alternative power' objective." So full
  alternative power is OM 1 + 2.
- **The band objectives stack.** Of #10: "The six bands from the previous
  objective count toward this one." Twelve bands is OM 6 + 6.
- **Multiple modes does not grow.** "Making a QSO on all three modes does not
  increase this OM."
- **QRP is an objective, not a class.** "Operating on QRP means every station
  in your Winter Field Day operation is using 10 watts or less on Phone or 5
  watts or less on CW or Digital for the entire time you choose to operate
  during the event."
- **Cross-band repeater contacts are not logged.** "Do not log these contacts
  for WFD. These contacts do not count for QSO credit."
- **Winlink** "contacts do not count for QSO credit unless you comply with the
  QSO Credit paragraph above."

With every objective claimed the factor is 35; with none it is 1.

## 9. County-line / multi-location rules

None. One location identifier per entry, fixed: "If your location changes
sections during the event, such as a long-haul trucker, your section is the
first section you made a contact from."

## 10. Valid bands

> "Bands: All Amateur bands may be used except 12, 17, 30, and 60 meters."

Of the sixteen bands this app knows, twelve remain: 160, 80, 40, 20, 15, 10, 6
and 2 m, 1.25 m, 70 cm, 33 cm and 23 cm. The app has no 2200 m, 630 m or
anything above 23 cm, which the sponsor allows ("You may have to pull out your
microwave equipment").

Power: "All stations are limited to a maximum of 100 Watts PEP at the final
transmitter."

## 11. Categories

The entry category *is* the exchange (class number + H/I/O/M). For the Cabrillo
header the sponsor's example prints one line: "CATEGORY-POWER: QRP (≤5W DIG/CW
or ≤10W PH) or LOW (≤100W)". No operator, assisted, band, mode or transmitter
category is defined.

Conduct rules that touch this app:

- "Spotting: You may spot yourself and others only via amateur RF."
- "QSOs may be solicited only over amateur RF during the event."
- "You shall not operate remotely."
- "You may not operate multiple transmitters on the same band-mode at once."

## 12. Cabrillo `CONTEST:` header and file format

`CONTEST: WFD` — the sponsor's own example, and WA7BNM id 421.

> "The main body must follow this format or we will reject your log:"

```
START-OF-LOG: 3.0
LOCATION: AL (ARRL/RAC Section) or MX (Mexico) or DX (All other entities)
CALLSIGN: K4SCO
CLUB: Jackson County Amateur Radio
CONTEST: WFD
CATEGORY-POWER: QRP (≤5W DIG/CW or ≤10W PH) or LOW (≤100W)
CLAIMED-SCORE: 1312 (your calculated total score including multipliers)
OPERATORS: KY4LV, W4OPS, W0MET, etc.
NAME: Fred Hampton (contact person)
X-EXCHANGE: 3O
EMAIL: fred@fakemail.com
QSO: 14070 DG 2027-01-23 2131 K4SCO 3O AL N2WFD 1H WI
QSO: 28000 CW 2027-01-24 1701 K4SCO 3O AL W4NRR 2M MO
END-OF-LOG: (add a space after the colon)
```

QSO line: frequency, mode, date, time, own call, own class, own location,
their call, their class, their location. "We do not use the SOAPOX field."
File name: "If your event call is K4SCO, make sure your file name is K4SCO.log
or K4SCO.txt".

**ADIF** — "The fields below are the absolute minimum needed for WFD. You can
have other fields; we will ignore them. If any of the required fields have the
wrong name, we will ignore them and reject your log." The example records
carry `CALL`, `QSO_DATE`, `TIME_ON`, `BAND`, `CLASS`, `MODE`, `ARRL_SECT`:

```
<CALL:5>W0MET <QSO_DATE:8>20270123 <TIME_ON:6>202120 <BAND:3>40M
<CLASS:2>1H <MODE:4>RTTY <ARRL_SECT:3>EMA <EOR>
```

(The example's second record prints `<QSO_DATE:8>2020124` and its third
`<BAND:4>160M!` — the sponsor's typos, in HTML and PDF alike.)

## 13. Section list

No counties. The location set is ARRL's 85 ARRL/RAC sections — the app's
built-in `sections` set (`Resources/Data/arrl_sections.json`, from
contests.arrl.org/contestmultipliers.php?a=wve, "Version 1.2.0, Revised May 12,
2023") — plus the contest's own `MX` and the built-in `DX`.

**Anomaly, flagged**: the sponsor's resources page says, beside its link to
that same ARRL list, "Note new RAC section YT, valid since July 2025." ARRL's
list, re-fetched 2026-12-07, still prints 85 sections with "Territories | TER"
and no `YT`. The rules say "as designated by those organizations", so the file
follows ARRL's list and the question is recorded as OPEN QUESTION 5.

## 14. Engine shapes to watch

1. **A schema-2 contest file, not a party** — `Resources/Contests/wfd.json`,
   family `fieldDay`, one side `all`.
2. **Exchange** = `class` (kind `classToken`, letters H I O M, minimum 1) +
   `section` (kind `token`, sets `sections`, the contest's own `mexico`, and
   `dxToken`). Both `fixed`. No `rst` element.
3. **No multiplier classes**, so `sideRules.all.multiplierFloor` is 1: the
   engine's total is `factor × (points × multipliers) + bonuses`, and without
   the floor a contest with nothing to count multiplies by zero.
4. **`scoreFactors.objectives`** carries the thirteen; the engine's factor is
   `1 + Σ om` over `ContestLog.selectedObjectives`. There is no implication
   between objectives, so #2 does not bring #1 (KNOWN LIMITATION 4).
5. **`excludedRawModes`** carries the twelve WSJT names; the engine upper-cases
   both sides, so `Echo` is stored `ECHO`. The pickers do not read a v2
   contest's excluded modes yet, so FT8 and FT4 are still offered and then
   voided by the fold.
6. **Bands are not checked by the engine** — a row on 17 m is scored (KNOWN
   LIMITATION 2). The band list only narrows the pickers.
7. **Mode groups** come from `ModeClass.classify`: CW; SSB/USB/LSB/AM/FM/PH;
   everything else digital. DMR and C4FM (sponsor: Phone) and MCW (sponsor:
   CW) therefore fall under digital (KNOWN LIMITATION 3).
8. **Cabrillo**: `contest: WFD`, `location: section`, `categoryMode: MIXED`,
   `exchangeHeader: class` and `endOfLogSpace: true` — the sponsor's
   `X-EXCHANGE: 3O` line (the entrant's own class, after `NAME:`) and
   "END-OF-LOG: (add a space after the colon)". The QSO line matches the
   sponsor's example field for field (columns are padded, so not byte for
   byte). The file also carries the ordinary header's `CATEGORY-*`,
   `CREATED-BY` and `SOAPBOX` lines, which the example does not show (OPEN
   QUESTION 1).
9. **ADIF**: `class` from the class-token element and `arrl_sect` /
   `my_arrl_sect` from the element whose id is `section` — which is why the
   element ids are exactly `class` and `section`.
10. **Default CQ** `CQ WFD` is the 2026 edition's sample ("You: CQ WFD K4SCO");
    the 2027 edition prints no on-air examples. The default exchange message
    is `{CALL} {EXCH}`, and `{EXCH}` is the log's own class and section in
    send order ("3O AL").
11. **Spotting**: this app can spot to the cluster and the web; the sponsor
    allows spotting "only via amateur RF". Nothing in the file can switch the
    spot commands off.

## 15. What changed from the 2026 rules (Article 20)

Compared: 2026 "V3 9.8.25" (fetched 2026-08-17) against 2027 "Version 3, 04 OCT
2026" (fetched 2026-12-07). The sponsor's own summary: "Several objectives have
been added. / Satellite objectives are gone / Alternative Power objective has
changed; pay attention to the laptop and HVAC requirements".

| | 2026 | 2027 |
| --- | --- | --- |
| Dates | January 24–25, 2026 | January 23–24, 2027 |
| Formula | HTML "4th full weekend"; PDF "last full weekend" | "4th full weekend" in both |
| Objectives | 12, OM sum 32 | 13, OM sum 34 |
| Satellite | "Make an FM satellite contact" ×2; "Make a SSB or CW satellite contact" ×3 | gone |
| Alternative power | one objective, ×1, "Lights and HVAC are exceptions" | two: station equipment ×1; 100% ×2, "lights, HVAC, and other appliances" included |
| New | — | "Send and receive the WFD SSTV image" ×2; "Set up and make at least three contacts on a cross-band repeater" ×3 |
| Bulletin | "Copy the Winter Field Day Special Bulletin" ×1 | "Copy the Winter Field Day Bulletin" ×1 |
| Barred WSJT modes | eleven | twelve — **FT2** added |
| Exchange wording | "category number", "class identifier" | "category letter", "class number" |
| On-air examples | printed ("CQ WFD K4SCO") | none |
| Cabrillo notes | "X-EXCHANGE: 2M (we do not use this data for WFD)"; valid modes "CW, PH, FM, RY, DG" | "X-EXCHANGE: 3O" with no such remark; no mode list; "The main body must follow this format or we will reject your log" |
| `CATEGORY-POWER` | "HIGH or LOW" remark | "QRP (≤5W DIG/CW or ≤10W PH) or LOW (≤100W)" |

Unchanged: the points (1 / 2 / 2), the dupe rule, the band rule, the four
category letters, the location rule, the 100 W limit, the score formula, and
the other nine Objective Multipliers.

## 16. Open questions and known limitations

Numbered as in `wfd.json`'s notes.

1. **OPEN — header lines beyond the example.** The file carries the example's
   lines, `X-EXCHANGE` included, and also `CATEGORY-*`, `CREATED-BY` and
   `SOAPBOX`; the 2026 edition said of the CATEGORY lines "(we do not use this
   data for WFD)" and the 2027 edition does not. The mode column may read PH,
   FM or RY where the 2027 examples show DG and CW. The ADIF carries every
   required field.
2. **LIMITATION — barred bands are scored if logged.**
3. **LIMITATION — DMR, C4FM and MCW are filed under Digital.**
4. **LIMITATION — objectives are claimed, never checked; #2 does not bring #1.**
5. **OPEN — `YT`.** See §13.
6. **LIMITATION — no bands below 160 m or above 23 cm.**

## 17. Call history and station memory (hints, not rules)

Not from the sponsor, and never a rule (Constitution, Article 1): what the app
may *offer* for a station, grey, into the class and section fields.

- **The N1MM community's file.** `WFD_2026-005.txt` (listed 2026-01-19, 2474
  stations) declares `# WFD`; `!!Order!!,Call,Sect,Exch1,UserText,`. Sect
  holds 87 distinct values — ARRL/RAC sections, `DX` and `MX` — and is mapped
  to `section`. Exch1, the class column, is empty in every row and is not
  mapped. Read 2026-12-07 in a browser; banked in
  `n1mm_contest_callhistory_verify.json`, mechanics in `n1mm_callhistory.md`.
- **Your own logs first.** A station worked on another band or mode is
  offered the class and section it gave then; last year's log of this contest
  offers both too — a class can change from year to year, which is why an
  offer is grey and yours to type over. A state copied in another contest is
  offered only where it is also a section (`CT`, never `TX`).
