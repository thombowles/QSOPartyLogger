# North American QSO Party, RTTY: official rules research

Researched 2026-12-22 for the 2027 runnings (February 27-28 and July 17-18).
Template per constitution Article 15. One NCJ document governs all three NAQP
modes; [`naqpcw_rules.md`](naqpcw_rules.md) has the full analysis of what they
share, and this file records the RTTY event and what changed for 2027.

**Not a State QSO Party Challenge contest**, as for the CW and SSB parties.

## 1. Sponsor / sources

- NCJ, "Rules: 2027 North American QSO Party (CW/SSB/RTTY)", NCJ
  October/November 2026 pp. 25-27, <https://www.ncjweb.com/NAQP-Rules.pdf>,
  fetched **2026-12-22**, sha256 `0edb723d…01cc3a`. Banked as
  [`naqp_rules_2027.pdf`](naqp_rules_2027.pdf). It is page images with no text
  layer, so [`naqp_rules_2027.txt`](naqp_rules_2027.txt) is a machine reading
  made by [`ocr_pdf.swift`](ocr_pdf.swift). Every sentence used here was
  checked against the page by eye, and `gen_naqp.py` asserts each one.
- The paper log form's multiplier checklist and the ARRL DXCC List, both banked
  for the CW party (fetched 2026-07-27).
- Cabrillo specification, wwrof.org ([`cabrillo_v3_spec_2025.txt`](cabrillo_v3_spec_2025.txt),
  fetched 2026-08-17), which rule 15 names.
- **Contest manager:** Mark Aaker, K6UFO, rttynaqpmgr@ncjweb.com.

## 2. Dates and times, UTC

Rule 4: "18:00 UTC Feb 27 to 05:59 UTC Feb 28" ("Starts last Saturday in
February") and "18:00 UTC Jul 17 to 05:59 UTC Jul 18" ("3rd full weekend
July"). The period "ends at 05:59:59 UTC", so with exclusive ends:

- **2027-02-27 18:00:00Z to 2027-02-28 06:00:00Z**
- **2027-07-17 18:00:00Z to 2027-07-18 06:00:00Z**

The generator checks both formulas against the calendar. They agree.

## 3. Exchange

Rule 10: name and location for North American stations, name only for others
(logged as `DX`). No report, no serial. New for 2027, information must come from
"live, on-the-air contact": log what is copied, not what a prefill offers.

## 4. QSO points by mode

One per valid contact. "RTTY only in RTTY parties": the digital class, with FT8,
FT4 and PSK31 barred by name.

## 5. Dupe rule

Once per band. One station logged with two different locations on a band counts
twice in this app; that is a caveat.

## 6. Multipliers

Rule 11, the same as CW: 50 states, DC, 13 provinces and territories, and 46 of
the 47 other North American entities, counted again on each band.

## 7. Bonus stations and bonus points

**NONE.**

## 8. Final-score multipliers

**NONE.**

## 9. County-line / multi-county rules

Not a county party; one location per exchange.

## 10. Valid bands

Rule 8: 80, 40, 20, 15 and 10 m, "no 160 meters for the RTTY contest".
As in every party, the list limits what the app offers, not what it scores: a
contact typed onto 160 m anyway still counts here, so do not log one.

## 11. Categories

Single Operator, Single Operator Assisted, and Multioperator Two-Transmitter;
QRP (5 W) and Low (100 W), with over 100 W a check log. The Cabrillo mapping is
the CW party's. New for 2027 is a Limited Antennas Overlay with no awards; the
app does not offer it. Logs are due within **5 days** (7 in 2026): 0600 UTC
March 5 and 0600 UTC July 23.

## 12. Cabrillo `CONTEST:` header

`NAQP-RTTY`, from the specification rule 15 points to.

## 13. County list

The CW party's 46 entities, from the same run of `gen_naqp.py`.

## 14. Engine shapes to watch

- **Operating time.** Single operators have 10 of the 12 hours, with off time
  from 30 empty minutes ("greater than or equal to 31 minutes" between
  contacts). `operatingTime` 600/30 for `SINGLE-OP`; the first party to use it.
  The rules do not say what happens to contacts past the limit. The app leaves
  them out: **OPEN QUESTION 3**, the reason for `verified: partial`. The app
  shows the hours used and left on the score card.
- The CW and SSB files do not carry this limit and remain on the 2026 edition.
- The two-transmitter 10-minute band rule and log-check penalties are not
  modelled.
- **Call history.** The N1MM listing's `NAQPRTTY.txt` (listed 2026-08-20,
  downloaded 2026-12-22) declares `# NAQPRTTY` and carries a name and a location
  per callsign. A prefill is a hint; rule 10 wants the exchange copied on the
  air.
