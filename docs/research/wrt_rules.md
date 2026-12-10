# Weekly RTTY Test (WRT) — Rules Research

Researched 2026-12-10 for Mac contest logger implementation, at KE5CW's
request. Not a State QSO Party — a standing half-hour RTTY contest held once
every week, "similar to the highly successful Wednesday CWT". The Article 15
template is applied with the county sections answered honestly: this contest
has no counties and no dated schedule (Article 19 as amended 2026-12-07).

## 1. Sponsor / sources

- Organizers: **N3QE Tim Shoppa and WV4P Ron Koenig**, on Radiosport.World.
- **Rules**: "WRT, the Weekly RTTY Test", https://radiosport.world/wrt.html —
  no revision marker is printed; the server's `Last-Modified` is
  Thu, 04 Sep 2025 19:53:09 GMT. Fetched 2026-12-10, banked as
  [`wrt_rules_2026.txt`](wrt_rules_2026.txt).
- **Log submission: none.** "Report your results on 3830scores.com". The page
  also invites real-time reporting to Hamscore; neither is a log the sponsor
  checks.
- **The sponsor's own N1MM module**, `WRT.udc`, linked from the rules page
  ("N1MM users can use the WRT UDC module. (Most recently revised January 4,
  2024)"): `Revision =1.0.2`, `LastUpdate =2024-01-04`, author N3QE. Fetched
  2026-12-10, banked as [`wrt_udc_2024.txt`](wrt_udc_2024.txt) with the
  author's e-mail address left out. **Behaviour reference only** — a logger
  configuration file is never rule authority (Article 1), even one the
  organizer wrote. It is read for one gap the page leaves (section 5), and
  N1MM's own documentation of its keys is banked beside it as
  [`n1mm_udc_editor_2026.txt`](n1mm_udc_editor_2026.txt).
- WA7BNM contest calendar, contest id 753 (fetched 2026-12-10): Cabrillo name
  `WRT`, banked in [`wrt_wa7bnm_2026.txt`](wrt_wa7bnm_2026.txt) with the
  calendar's details page, which agrees with every rule below and is a
  cross-check only.
- **Call history file**: the N1MM listing's `WRT-nnn.txt` series
  (`WRT-075.txt`, listed 2026-10-29, 3,460 calls; comment line `# WRT`;
  `!!Order!!,Call,Name,Exch1,UserText,`). Exch1 holds what the station sends:
  a state for 2,620 calls, a province for 784, the literal `DX` for 14, a DX
  prefix for 12 (`KP4` ×4, then `YV`, `VP9`, `CM`, `HH`, `KP2`, `PY2`, `VP5`,
  `YV5`), nothing for 30.

## 2. Dates and times, in UTC

> "Held every Thursday night, 0145-0215Z (Friday UTC)"

> "starting Thursday evening Jan 4th (Friday Morning UTC) from 0145-0215Z we
> will hold a half-hour RTTY Contest."

A standing formula and nothing else: the page prints no table of dates and no
exceptions. Shipped as `weeklySessions`: **Friday 0145–0215Z** (Thursday
evening in North America), 30 minutes. The next sessions are 2026-12-11 and
2026-12-18 at 0145Z, which WA7BNM's calendar also lists.

## 3. Exchange

> "Exchange
> W/VE - Name and State
> DX - Name and Country Prefix"

- **Name, then one more element.** No RST, no serial number.
- A W/VE station sends a **state**, a DX station a **country prefix**.
- **A VE station's "State" is read as its province** — the page says "State"
  for W and VE alike, and a Canadian station has none. The call history file
  agrees: 784 of its calls carry a province. Accepted for the station worked
  and for the entrant in Contest Setup; nothing counts the element either way.
- Every entrant sends the same shape — "Everyone Works Everyone" — so there
  is no home region.
- The sponsor prints no table of states or provinces; the 50 states, DC and
  the thirteen provinces and territories are accepted.
- The literal `DX` is accepted too, although the sponsor asks for a prefix:
  nothing counts this element, a log has to take what a station sent, and 14
  calls in the call history file carry it.

## 4. QSO points by mode

> "1 Point per QSO"

**RTTY only**: "we will hold a half-hour RTTY Contest", "This standard format
30 minute RTTY test". The digital class is the contest's class, and within it
the modes this app offers besides RTTY — FT8, FT4 and PSK31 — are barred
(`excludedModes`): a contact in them is not a contact in an RTTY contest.

## 5. Dupe rule

**The rules page is silent.** It says nothing about working a station twice,
on one band or on several. Three things point the same way:

- the page's own comparison — "Rules are similar to the highly successful
  Wednesday CWT" — and the CWT's rule is "work a station once per band only";
- its advice to other loggers — "we suggest using the NAQP contest" — whose
  rule is once per band and mode, which for one mode is once per band;
- the sponsor's own N1MM module sets `DupeType =2`, which N1MM documents as
  "2 = Each band (stations may be worked once on each band – default value)".

Shipped as **once per band** (`dupeScope: "bandMode"`, one mode) and recorded
as an inference (`ruleInference` caveat), because no sentence of the
sponsor's says it.

## 6. Multipliers

> "Each unique call (once per session) is a multiplier"

> "Ignore the logger's multiplier count; instead manually count unique
> callsigns per session for the multiplier."

- **Every different callsign worked is one multiplier, once for the whole
  session.** Working the same station on a second band is a second point and
  no new multiplier. The module agrees: `Multiplier1Name =CallSign`,
  `IsMultPer = 4` ("4 OncePerContest").
- **The name, the state and the prefix count for nothing.**
- One rule for every entrant; there is no inside or outside (Article 16 is
  answered, not assumed).
- No cap.

## 7. Bonus stations and bonus points

**NONE.**

## 8. Final-score multipliers

**NONE.** Power is a category: "100 Watt (Low-Power) and 5 Watt (QRP)
Categories." There is no high-power category.

## 9. County-line / multi-county rules

Not applicable — no counties.

## 10. Valid bands

> "10, 15, 20, 40, and 80 Meter bands"

Five bands; no 160 m, no WARC. The "Suggested Frequencies" (3.585–3.590,
7.083–7.090, 14.083–14.090, 21.083–21.090 and 28.083–28.090 MHz) are a
suggestion.

## 11. Categories

Low Power (100 W) and QRP (5 W) (Cabrillo `CATEGORY-POWER: LOW` / `QRP`).
Nothing is said about assistance, operators or transmitters. **Contest Setup
offers High as well**, because a party cannot yet narrow the power picker;
recorded as a cosmetic caveat — choose Low or QRP.

## 12. Cabrillo `CONTEST:` header

`WRT` — the WA7BNM registry's name (Article 1's stated exception: the sponsor
takes no logs and the rules page prints no token). The sponsor's own module
writes the same (`CabrilloName =WRT`). The export exists for the operator's
own records.

## 13. County list

None. `counties: []`.

## 14. Engine shapes to watch

1. **Weekly sessions, no dates** — `weeklySessions`, one of them, Friday
   0145Z for 30 minutes; each session is its own history record, as the
   sponsor scores "per session".
2. **The first digital-only party** — `allowedModes: ["digital"]` with
   `excludedModes: ["FT8", "FT4", "PSK31"]`, so the mode pickers offer RTTY
   alone. The party file says nothing about sending: the app's built-in
   RTTY modem (merged to master 2026-12-10, after this party's branch was
   cut) sends the F-key messages; the party only says which mode counts.
3. **DX is a country prefix** — `dxStyle: "prefix"`; the literal `DX` is
   accepted as well (section 3).
4. **Callsign multipliers, once** — `classes: ["callsign"]`,
   `countScope: "once"`, both sides.
5. **No `cqLabel`** — the sponsor names no CQ, so the default `CQ TEST`
   stands.
6. **Call history** — the `WRT` series prefills the name and the state,
   province or prefix by callsign.
7. **Known limitation (inherited from the CWT's shape):** the dupe check reads
   the received exchange as part of a contact (it has to, for a county
   mobile), so one station logged twice on one band with two different
   exchanges is two contacts here and one for the sponsor.
8. **Known limitation:** a DX prefix is checked against the ARRL DXCC list
   in the list's own form. It prints Russia's with a call-area digit (`UA3`,
   `UA9`), so a bare `UA` or `R9` is refused, and Brazil's and Venezuela's
   without one (`PY`, `YV`), so `PY2` and `YV5` — two of the nine prefixes
   in the call history file — are refused too (tested in
   `WeeklyRTTYTestTests`; the other seven validate). Contest Setup takes a DX
   entrant's own country prefix only where the slot also takes a member
   number (the CWT), so a DX entrant here types `DX`. `DX` is the way out
   everywhere, and nothing counts the element.
