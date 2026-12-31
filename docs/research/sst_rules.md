# K1USN Slow Speed Test (SST) — Rules Research

Researched 2026-12-07 for Mac contest logger implementation, at KE5CW's
request. Not a State QSO Party — a standing one-hour CW practice contest held
twice every week. The Article 15 template is applied with the county sections
answered honestly: this contest has no counties, and no dated schedule either
(Article 19 as amended 2026-12-07).

## 1. Sponsor / sources

- Sponsor: **K1USN Radio Club** (k1usn.com), with CWops. Contact:
  `k1usn.radioclub.sst@gmail.com`.
- **Rules**: "K1USN SST Slow Speed Test RULES", a published Google Doc the
  sponsor's page `https://www.k1usn.com/sst_rules.html` embeds in an iframe
  (`docs.google.com/document/d/e/2PACX-1vTFtjDXVkS_wGX2XmBV4P8VyT40iSx_NJcx-m2C9Gb9ANJiCMwNeZdpqk_P8DMNJ2OvIGHydv5e36lQ/pub`).
  No revision marker is printed. Fetched 2026-12-07, banked as
  [`sst_rules_2026.txt`](sst_rules_2026.txt).
- **Sample log with scoring explanation** — an image inside the rules
  document, banked as [`sst_sample_log_2026.png`](sst_sample_log_2026.png).
  It is the only place the sponsor shows *how* multipliers count (§6).
- **FAQ**: "K1USN SST FREQUENTLY ASKED QUESTIONS", embedded by
  `https://www.k1usn.com/sst_faq.html`
  (`…/2PACX-1vQE0mZkKt5qr-KJ1B7cfOgfgPcCfghxT-jIZd2JomJp1kNelaIAyvyZEViq1sB9aYm3IezL-abEPsi4/pub`),
  banked as [`sst_faq_2026.txt`](sst_faq_2026.txt). Its Canadian province
  table is an image, banked as
  [`sst_provinces_table_2026.png`](sst_provinces_table_2026.png).
- **Score reporting guide**: "K1USN SST Using 3830.scores.com", embedded by
  `https://www.k1usn.com/sst_3830scores.html`
  (`…/2PACX-1vRsdvDAJQrzemloRQD_LY6Vder_Bv-vx-QNHPZWfCeuBymZpdKkfJkdSkpszmAuPpooSL20Q7GOIwp_/pub`),
  banked as [`sst_3830_guide_2026.txt`](sst_3830_guide_2026.txt).
- **The SST page itself**, `https://www.k1usn.com/sst.html`, banked as
  [`sst_page_2026.txt`](sst_page_2026.txt) — history, the session times in
  local time, and the special-event notices (§2).
- **Log submission: none.** Scores are typed into 3830scores.com (§11, §12).
- WA7BNM Cabrillo name registry (contestcalendar.com/cabnames.php, fetched
  2026-12-07): `K1USNSST`, contest id 681 — banked in
  [`weekly_tests_cabnames_2026.txt`](weekly_tests_cabnames_2026.txt).
- Behaviour reference only, never rule authority: the N1MM Logger+ notes on
  the sponsor's own User Defined Contest file, banked in
  [`n1mm_weekly_tests_2026.txt`](n1mm_weekly_tests_2026.txt); and the N1MM
  call history file `K1USNSST-067.txt` (listed 2026-10-27, 15,704 rows, read
  2026-12-07 and not banked), used in §14 to see what stations actually send.

## 2. Dates and times, in UTC

> "Every Monday from 0000 UTC to 0100 UTC and every Friday from 2000 to 2100 UTC"

- A standing formula, not a list of dates. Shipped as `weeklySessions`:
  **Monday 0000–0100Z** and **Friday 2000–2100Z**, 60 minutes each. The
  Monday session is Sunday evening in North America.
- The sponsor moves or replaces a session now and then, and says so only on
  its page:
  > "there may be special cases where the SST will move to the next day. Some
  > contests (like the ARRL Sweepstakes) operate until 0300 UTC on Monday. …
  > Watch the K1USN SST website for special operating announcements"

  and on 2026-09-11 the annual Slow Speed Open ran 20:00–23:59Z in the Friday
  slot. The app knows only the formula (§14).

## 3. Exchange

> "The exchange is your NAME and STATE for USA stations, NAME and PROVINCE
> for Canadian Stations and NAME and DX for DX Stations. Using abbreviations
> for States, Provinces is acceptable. For DX stations use DX, not the country
> prefix."

- **No RST, no serial.** Name, then one location token.
- **No home region**: every entrant sends the same shape.
- DX is the literal token `DX`, and the FAQ repeats why: "a QSO with ON6PQ
  should be entered as ON6PQ Pat DX, not ON6PQ Pat ON."
- "Call CQ SST or simply answer stations calling CQ SST."

## 4. QSO points by mode

> "1 point for each QSO regardless of QTH"

CW only — the contest is a CW speed event ("an upper limit of 20 wpm").

## 5. Dupe rule

> "Work each station once per band"

## 6. Multipliers

> "Multipliers are the sum of States, Provinces and DXCC Countries"
> "No DXCC credit for the USA lower 48 States or Canada QSO's just State or
> Province (applies to USA/Canada/all DX)"
> "DXCC Multiplier for stations worked outside the USA lower 48 states and
> Canada (applies to USA/Canada and all DX)"
> "Stations outside USA and Canada get credit for State/Province mult only,
> not the K or VE DX mult"
> "DX is anything outside the USA lower 48 States and Canada (KH6 Hawaii and
> KL7 Alaska are DX)"

- **One rule for every entrant** — the sponsor says "applies to USA/Canada
  and all DX" twice. There is no inside/outside asymmetry (Article 16 is
  answered, not assumed).
- **Counting scope: once per band.** The rules text never says so; the
  sponsor's sample log does, row by row: "MA (Massachusetts worked 2nd time -
  new band)" earns a multiplier on 40 m after MA on 80 m; "No MA Mult (MA
  worked before on 40M)" does not; "DL (Germany worked 2nd time new band)"
  earns a second DX multiplier. Its totals — 12 contacts, 7 state/province
  multipliers, 3 DX multipliers — only add up per band. The 3830 guide agrees:
  "N1DC had 32 QSO's and 18 Mults on 40M, 22 QSO's and 15 Mults on 20M."
- **DX multipliers are DXCC countries, named from the callsign** — the
  exchange says only `DX`, and "N1MM also keeps track of all the different DX
  stations and country totals." The sample log's `Pfx` column (DL, F) is that
  derivation.
- **DC.** The rules say "States". The sponsor's own N1MM contest file notes
  "'DC' mult added" (v1.1.4, 2021-08-04), and the call history file carries 8
  DC rows. DC ships as its own multiplier with the states.
- **Provinces: the sponsor's own 14-token table**, not the usual 13:
  AB BC LB MB NB NF NS NT NU ON PE QC SK YT. Newfoundland is `NF` and
  Labrador `LB`:
  > "A Newfoundland station sends his province as NL … That will result in a
  > missed multiplier because NL is not in the table shown. For Newfoundland
  > QSO's only the province abbreviation needs to be changed to NF."
- No cap.

## 7. Bonus stations and bonus points

**NONE.** (A one-time K1USN QSO certificate exists; it is not a score item.)

## 8. Final-score multipliers

**NONE.** Power is an entry class only.

> "Score = Totals QSO's x Total Mulipliers (the same as total points x total
> multipliers)"
> "Let's say you work 12 stations in 6 states, 1 Province and 3 DXCC
> countries. That's 12 points and a total of 10 multipliers. (6+1+3) The score
> is 12 x 10 = 120"

The sample log reaches the same 120 as 12 × (7 + 3), and is replayed row for
row in `SlowSpeedTestTests`.

## 9. County-line / multi-county rules

Not applicable — no counties. One location per station.

## 10. Valid bands

> "160, 80, 40, 20, 15 and 10M"

Six bands; no WARC, no 6 m. Recommended frequencies are printed and are not
rules ("OK to spread out further if necessary").

## 11. Categories

> "Academy Single Op and Single Op ( QRP / Low / High) QRP: 5 watts, LP: 100
> watts, HP: > 100 watts"

Single operator only. The power classes map to Cabrillo `CATEGORY-POWER`;
"Academy" (a current CW Academy student) has no Cabrillo field and is a
choice made on the 3830 form.

## 12. Cabrillo `CONTEST:` header

`K1USNSST` — from the WA7BNM registry (Article 1's stated exception: the
sponsor prints no token because it takes no logs):

> "Do I need to send in a Cabrillo (.log) or .adif file to the K1USN Radio
> Club? NO. … Select the K1USNSST submittal form and enter your log
> information."

The export exists for the operator's own records. What the sponsor wants is
QSOs and multipliers **per band**, within 2 days, at 3830scores.com.

## 13. County list

None. `counties: []`.

## 14. Engine shapes to watch

1. **Weekly sessions, no dates** — `weeklySessions`, and each session is its
   own history record (the 3830 form is per session).
2. **States + provinces + DXCC entities, summed, per band**, with the entity
   read from the callsign behind a literal `DX`: `classes: ["state",
   "province", "dx"]`, `countScope: "perBand"`, `dxCountsEntities: true`,
   `dxStyle: "token"`, identical on both sides.
3. **The province list is the sponsor's** (`provinces` override, 14 tokens);
   `NL` is refused so the operator types `NF`, as the sponsor instructs.
4. **Alaska and Hawaii.** The rules class them as DX. On the air they send
   their state: the call history file records `AK` for 20 calls and `HI` for
   24, and `DX` for none of them. The score is a *sum* of states, provinces
   and countries, so which column Alaska lands in does not change the total —
   one multiplier per band either way — **unless the two forms are mixed on
   one band** (one Alaskan logged `AK`, another `DX`), which counts the same
   place twice here. Shipped accepting `AK` and `HI` as sent, with the mixing
   case carried as a score-affecting caveat. Refusing the tokens would be
   truer to the sentence and wrong for the operator copying what was sent.
5. **`CQ SST`** — `cqLabel: "SST"`.
6. **Not modelled, deliberately:** the 20 WPM ceiling (the keyer speed is the
   operator's), the Academy class, and session moves the sponsor announces on
   its page.

**Closed 2026-12-31:** Alaska and Hawaii count as the DXCC countries the rules
call them, whether the station sends its state or DX (`statesCountedAsDX`), so
one Alaskan logged `AK` and another `DX` on a band are one multiplier.
