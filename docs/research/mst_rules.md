# ICWC Medium Speed Test (MST) — Rules Research

Researched 2026-12-07 for Mac contest logger implementation, at KE5CW's
request. Not a State QSO Party — a standing one-hour CW contest held three
times every week. The Article 15 template is applied with the county and
location sections answered honestly: this contest has no counties, **no
location in its exchange at all**, and no dated schedule (Article 19 as amended
2026-12-07).

## 1. Sponsor / sources

- Sponsor: **International CW Council (ICWC)**, internationalcwcouncil.org.
- **Rules**: "MST Contest", https://internationalcwcouncil.org/mst-contest/ —
  the page's own timestamp is `2024-01-10T16:21:01+00:00` (the only revision
  marker printed). Fetched 2026-12-07, banked as
  [`mst_rules_2026.txt`](mst_rules_2026.txt).
- **Log submission: none.** "To be submitted to 3830scores.com website
  without logs. Keep logs available in your station."
- WA7BNM contest calendar, contest id 720 (fetched 2026-12-07): Cabrillo name
  `ICWC-MST`, banked in
  [`weekly_tests_cabnames_2026.txt`](weekly_tests_cabnames_2026.txt). The
  registry's own page for the contest is banked as
  [`mst_wa7bnm_2026.txt`](mst_wa7bnm_2026.txt); its summary of the exchange
  — "Name + QSO No." — agrees with the sponsor's order, and its multiplier
  line reads "Each call once".
- Behaviour reference only, never rule authority: N1MM Logger+'s note on the
  ICWC's User Defined Contest file ("Exchange: Serial Nr+Name"), banked in
  [`n1mm_weekly_tests_2026.txt`](n1mm_weekly_tests_2026.txt).
- **Call history file: none of its own upstream today; the CWT's is
  borrowed.** The N1MM listing carried `ICWC-MST-055.txt` on 2026-07-27
  (banked inventory); on 2026-12-07 — re-checked live the same day by
  searching the listing for ICWC, MST and Medium — it holds no ICWC or MST
  file under any name, and the three old pages answer 404. The file was
  never downloaded, so its comment token is unknown. Neither the sponsor's
  MST page nor N1MM's `ICWC-MST.udc` page links one. At KE5CW's request
  (2026-12-07) the contest reads the CWT's `CWOPS_*.txt` file instead, for
  its Name column only — the MST exchanges no location, so the file's
  number-or-place column is ignored.

## 2. Dates and times, in UTC

> "Times: Every Monday: 1300-1400Z and 1900-2000Z
> Every Tuesday: 0300-0400Z"

A standing formula. Shipped as `weeklySessions`: **Monday 1300–1400Z**,
**Monday 1900–2000Z**, **Tuesday 0300–0400Z** (Monday evening in North
America), 60 minutes each.

## 3. Exchange

> "Exchange: Name and QSO serial number"

- **Name, then a QSO serial number. No RST, and no location of any kind** —
  no state, province, country or DX token. Every entrant sends the same shape.
- The sponsor's order is name first; the WA7BNM summary says the same ("Name +
  QSO No."). N1MM's contest file lists its entry fields the other way round
  ("Serial Nr+Name").
- The serial number runs across the whole session — nothing says it restarts
  per band.

## 4. QSO points by mode

> "counting 1 point per QSO"

CW only: "the MST (Medium Speed Test) to help populate the CW bands".

## 5. Dupe rule

> "(work a station once per band only)"

## 6. Multipliers

> "multiplying total points by the number of unique callsigns worked.
> Example: If you had 75 QSOs on all bands with 40 unique call signs, your
> score is 75 x 40 = 3000."

- **Every different callsign worked is one multiplier, once for the whole
  session** — "on all bands … 40 unique call signs". Working the same station
  on a second band is a second point and no new multiplier.
- One rule for every entrant; there is no inside or outside (Article 16 is
  answered, not assumed).
- No cap.

## 7. Bonus stations and bonus points

**NONE.** (Year-end certificates count sessions entered and 3830 standings;
neither is a score item.)

## 8. Final-score multipliers

**NONE.** Power is a class: "State which power class: QRP, LP, HP and check
SO2R and/or remote operation if applicable."

## 9. County-line / multi-county rules

Not applicable — no location is exchanged.

## 10. Valid bands

> "160m: 1812-1828 / 80m: 3528-3550 / 40m: … / 20m: 14028-14050 / 15m:
> 21028-21050 / 10m: 28028-28050"

Six bands; no WARC, no 6 m. The frequency ranges are band-plan guidance, not
scoring rules, with one request: "All IARU regions respect the QRP frequency
of 7030 +/- 0.5khz where any running station (calling CQ) should be at 5 watts
maximum."

## 11. Categories

> "Power Levels: QRP (5W or less), LP (6W-100W), HP (Over 100W- maximum
> allowed for your station)"

Single operator; the power classes map to Cabrillo `CATEGORY-POWER`. SO2R and
remote are check-boxes on the 3830 form.

## 12. Cabrillo `CONTEST:` header

`ICWC-MST` — the WA7BNM registry's name (Article 1's stated exception: the
sponsor takes no logs and prints no token). The export exists for the
operator's own records. It has **no `LOCATION:` value to write**: the contest
exchanges none.

## 13. County list

None. `counties: []`.

## 14. Engine shapes to watch

1. **Weekly sessions, no dates** — `weeklySessions`; each session is its own
   history record.
2. **No location element** — `exchangeIncludesLocation: false`, new with this
   contest. The entry row has no exchange field, Contest Setup asks for no
   location, and rows carry an empty location both ways.
3. **Serial + name**, the first bundled contest with both; the sponsor's order
   is name first (`nameBeforeSerial`), which the default messages follow.
4. **Callsign multipliers, once** — `classes: ["callsign"]`,
   `countScope: "once"`, both sides.
5. **`CQ MST`** — `cqLabel: "MST"`. The sponsor prints no CQ wording; the
   contest's own name is what is sent on the air.
6. **Borrowed call history** — `callHistory` names the CWT's `CWOPS` file;
   `CallHistoryFile.candidate` offers a location-less party the name and
   never a location, so a state in that file cannot reach a row.
7. **Not modelled, deliberately:** the 20–25 WPM band (the keyer speed is the
   operator's), the 7030 kHz QRP request, the SO2R/remote check-boxes, and the
   year-end participation count.
