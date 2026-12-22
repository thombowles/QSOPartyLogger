# CQ WPX RTTY Contest — Rules Research

Banked 2026-12-22 for the 2027 running (13–14 February). **Not a State QSO
Party**: a worldwide RTTY contest on five HF bands, entered here as a v2
contest file (`Resources/Contests/cqwpxrtty.json`, family `dx`). Article 15's
fourteen sections are kept, in order; those that only a party has say what
stands in their place.

Raw sources, beside this file: `cqwpxrtty_rules_2027.txt` (four pages, `[1]`
to `[4]` below). Generator: `gen_cqwpxrtty.py`. Every sentence quoted here is
asserted against that file by the generator, or stands in it verbatim.

## 1. Sponsor / sources

The CQ WPX RTTY Contest Committee; the site's copyright line names the World
Wide Radio Operators Foundation, Inc.

| Source | URL | Revision as printed | Fetched |
| --- | --- | --- | --- |
| **The rules** `[1]` | `https://cqwpxrtty.com/rules.htm` | "The 2026 CQ World-Wide WPX RTTY Contest" | 2026-12-22 |
| Home page: dates, differences from WPX SSB/CW `[2]` | `https://cqwpxrtty.com/` | "2027 CQ WPX RTTY Contest" | 2026-12-22 |
| Cabrillo format `[3]` | `https://cqwpxrtty.com/cabrillo.htm` | none | 2026-12-22 |
| Log checklist `[4]` | `https://cqwpxrtty.com/logs.htm` | none | 2026-12-22 |

Byte counts and sha256 sums are in the bank's index.

**The rules are one edition behind the dates.** On the fetch date the site
gave the 2027 dates and still served the 2026 rules — **OPEN QUESTION 1**, a
`provenance` caveat. Read `[1]` again before 13 February 2027.

Log submission: web upload at `cqwpxrtty.com/logcheck/`, "WITHIN 48 HOURS
after the end of the contest". The rules' date, "no later than 2359 UTC 17
February 2026", is the 2026 one.

## 2. Dates and times for 2027, in UTC

> 2027 CQ WPX RTTY Contest / February 13 - 14, 2027 / Starts: 0000 GMT
> Saturday / Ends: 2359 GMT Sunday / Contest is always second full weekend of
> February.

The generator computes the formula and asserts it against all four years the
sponsor prints (2026 to 2029).

| | UTC |
| --- | --- |
| Start | 2027-02-13 00:00:00 (Saturday) |
| End | 2027-02-14 23:59:59 (Sunday) — shipped as the exclusive instant 2027-02-15 00:00:00 |

### Operating time

> Single Operator stations may operate 30 of the 48 hours – off times must be
> a minimum of 60 minutes during which no QSO is logged. Multi-operator
> stations may operate the full 48 hours.

`operatingTime: { maxMinutes: 1800, minOffMinutes: 60, appliesTo: { operator:
SINGLE-OP } }`. "During which no QSO is logged" is what the engine measures:
contacts at 0900 and 1001 have 60 empty minutes between them and are a break;
0900 and 1000 have 59 and are not. Any number of breaks counts. Contacts past
30 hours stay in the log and earn nothing.

## 3. Exchange

> IV. EXCHANGE: RST report plus a progressive contact serial number starting
> with 001 for the first contact. Note: Multi-Two, Multi-Unlimited and
> Multi-Distributed entrants use separate serial number sequences on each
> band.

One side, `all`. Two elements: `rst` and `serial`, the log's own `nextSerial`.
The sponsor's sample log writes numbers with and without leading zeros on one
line (`599 1 … 599 001`), so the file writes them plain.

The per-band sequences are not supported (`serialSequence: perBand` is a
schema word nothing reads), so those categories are not offered — **KNOWN
LIMITATION 3**.

The engine never requires a received number in any contest: a row with it left
empty scores, where "Contacts with an incorrectly received exchange are
removed with no additional penalty." — **KNOWN LIMITATION 1**,
`scoreAffecting`, as in the RTTY Roundup.

## 4. QSO points by mode

One mode: "Only RTTY (45.45 Baud, 170 Hz) is permitted."
`allowedRawModes: ["RTTY"]`; anything else is an invalid-mode row.

| Worked station | 28, 21, 14 MHz | 7, 3.5 MHz |
| --- | --- | --- |
| Different continent (V.B.1) | 3 | 6 |
| Same continent, different country (V.B.2) | 2 | 4 |
| Same country (V.B.3) | 1 | 2 |

**This is not the WPX SSB/CW table**, and the sponsor says so: "Different-country
contacts within any continent (not just North America) get 2 or 4 points" and
"Same-country contacts get 2 points on the low bands". No North America rule.

Continent and country come from both callsigns through `cty.dat`. The rules do
not define a country — **OPEN QUESTION 2**. The same-country rules are listed
last without a condition, so a callsign the table does not know pays the least
rather than the most.

## 5. Dupe rule

> V.B. QSO Points. A station may be worked once on each band for QSO point
> credit

`dupe: { scope: band }`, not location-sensitive. "Duplicate contacts are
removed with no additional penalty."

## 6. Multipliers

> V.C. Prefix Multipliers: The prefix multiplier is the number of valid
> prefixes worked. Each PREFIX is counted only once regardless of the band or
> number of times the same prefix is worked.

`once` for the log, for everyone. The value is the worked callsign's prefix,
by `WPXPrefix.swift`, which was written from the CQ WPX rules' V.C.1. The
generator asserts that this contest's V.C.1 is that same text. The sponsor's
own examples: `PA/N8BJQ` is `PA0`, `XEFTJW` is `XE0`, and "/A, /E, /J, /P, or
other license class identifiers do not count as prefixes".

The entrant's own prefix counts when somebody else with it is worked.

## 7. Bonus stations and bonus points

**NONE.**

## 8. Final-score multipliers

**NONE.** "The final score is the result of the total QSO points multiplied by
the number of different prefixes worked." The rules print no worked example.

## 9. County-line / multi-county rules

Not applicable — no station gives a location.

## 10. Valid bands

> III. BANDS: Only the 3.5, 7, 14, 21, and 28 MHz bands may be used.

## 11. Categories

| Cabrillo header | Values offered | Why |
| --- | --- | --- |
| `CATEGORY-OPERATOR` | `SINGLE-OP`, `MULTI-OP`, `CHECKLOG` | `[3]` |
| `CATEGORY-ASSISTED` | `NON-ASSISTED`, `ASSISTED` | `[3]`; allowed everywhere but Classic |
| `CATEGORY-POWER` | `HIGH`, `LOW`, `QRP` | VI.A.1–3. `[3]` omits QRP — **OPEN QUESTION 3** |
| `CATEGORY-BAND` | `ALL`, `80M` … `10M` | `[3]` |
| `CATEGORY-MODE` | `RTTY`, pinned | `[3]` |
| `CATEGORY-TRANSMITTER` | `ONE` | the others number per band — **KNOWN LIMITATION 3** |
| `CATEGORY-STATION` | `FIXED` | `[3]`; `DISTRIBUTED` is a per-band category |
| `CATEGORY-OVERLAY` | `TB-WIRES`, `ROOKIE`, `CLASSIC`, `YOUTH` | VI.B |

**Single band.** "Only contacts made on the band specified in the Cabrillo
header will be considered for scoring purposes." The engine reads no band
category, so a single-band entry's claimed score counts every band — **KNOWN
LIMITATION 2**, `scoreAffecting`.

**Classic.** "If the log shows more than 24 hours of operation, only the first
24 hours will be counted for the overlay score." That is a second score beside
the entry's own; the app shows the entry's — **KNOWN LIMITATION 4**. Rookie and
Youth want a date in `SOAPBOX:`, which the app leaves blank.

## 12. Cabrillo `CONTEST:` header

**`CQ-WPX-RTTY`.** "This is the only name that is accepted." WWROF's
specification and WA7BNM's registry agree.

The sponsor's sample lines, compared field by field in the tests:

```text
QSO: 7044 RY 2009-02-14 0002 NP3U 599 1 VE1SK 599 001 0
QSO: 7044 RY 2009-02-14 0003 NP3U 599 2 HB9DHG 599 002 0
```

`LOCATION:` — "U.S. stations must indicate the station location in the
CABRILLO header (e.g., LOCATION: OH)"; `[3]`: "ARRL/RAC section for US/VE,
otherwise DX". Contest Setup asks for it, since the exchange does not carry it
— **KNOWN LIMITATION 5**.

## 13. Token lists (in place of a county list)

None. Nothing in the exchange is from a list.

## 14. Engine shapes to watch

1. **First bundled contest to count prefixes and to pay by relation.** Both
   were in the engine and tested against the WPX and CQ WW rules; no schema
   change was needed.
2. **The points need the entrant's callsign.** With none in Contest Setup
   nothing has a relation and every contact pays the same-country points.
3. **Not enforced:** Multi-One's ten band changes an hour, the overlays' terms,
   and "Self-spotting or asking to be spotted is not permitted."
4. **Call history:** nothing to offer. A serial number is never prefilled, and
   the exchange has no other piece.
