#!/usr/bin/env python3
"""Generate nyqp.json from the sponsor's own rules PDF and county CSV.

The 62 counties are taken from TWO sponsor sources and checked against each
other: the NAMES come from the rules PDF's Name/Abbreviation table, and the
ABBREVIATION SET is cross-checked against the official CSV. A mis-parse of
either shows up as a set difference rather than as a wrong county.

Sources (committed alongside this script, so the run is reproducible):
  nyqp_rules_2025.txt  — pdftotext -layout of the official rules PDF,
                         footer "v1.2 FINAL 2025-10-01", from
                         nyqp.org/wordpress/nyqp-rules/; what this is built from
  nyqp_rules_2026.txt  — the same page's 2026 edition, "v1.1 2026-09-25",
                         fetched 2026-12-02. Read here for the band sentence,
                         the sample log's microwave rows and the 2026 window.
  nyqp_counties.csv    — nyqp.org/.../2025/04/NYQP-Counties-Sheet1.csv
  nyqp_rules.md        — full rules research; both fetched 2026-07-24

PARSING NOTE: "New York County List" and "SCORING" both appear in the PDF's table
of contents before they appear as headings, so anchoring on those strings alone
captures the TOC. This anchors on the table's own "Name  Abbreviation" header row.

NOTE the definition was built from the 2025 edition, with the 2026 date taken
from the formula printed in the document's own title block ("Third Saturday in
October"). The 2026 edition, banked 2026-12-02, was compared word for word and
changes no rule this file encodes; see nyqp_rules.md §2 and §15. The party ships
verified: partial for its remaining open question.

Sponsor: Rochester (NY) DX Association, https://nyqp.org

Usage:  python3 gen_nyqp.py        (run from docs/research/)
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "Resources", "Parties", "nyqp.json")
RULES = os.path.join(HERE, "nyqp_rules_2025.txt")
RULES_2026 = os.path.join(HERE, "nyqp_rules_2026.txt")
CSV = os.path.join(HERE, "nyqp_counties.csv")

rules_raw = open(RULES, encoding="utf-8").read().replace("’", "'").replace("“", '"').replace("”", '"')
rules = re.sub(r"\s+", " ", rules_raw)
# The 2026 edition, without the '#' provenance header banked above it, so no
# assertion below can be satisfied by the header instead of the sponsor's text.
rules_2026_raw = "\n".join(
    line for line in open(RULES_2026, encoding="utf-8").read().splitlines()
    if not line.startswith("#")).replace("’", "'").replace("“", '"').replace("”", '"')
rules_2026 = re.sub(r"\s+", " ", rules_2026_raw)
assert "2026 New York QSO Party" in rules_2026 and "v1.1 2026-09-25" in rules_2026, \
    "nyqp_rules_2026.txt is not v1.1 of the 2026 rules"
assert "Third Saturday in October: October 17, 2026 1400 UTC (10 AM Eastern)" in rules_2026, \
    "the 2026 edition no longer gives the date this definition ships"
# 2025 wrote the window to the second ("14:00:00 UTC through 01:59:59 UTC"),
# 2026 to the minute; both end where the stored exclusive 02:00 does.
assert "12-hour Contest Period: October 17, 2026, from 14:00 UTC through 01:59 UTC." in rules_2026, \
    "the 2026 edition no longer gives the window this definition ships"
for edition in (rules, rules_2026):
    assert "bonus" not in edition.lower(), "a bonus appeared — re-read the source"

# --- Counties: the PDF's own table, anchored on its header row. ---
m = re.search(r"Name\s+Abbreviation(.*?)^SCORING", rules_raw, re.S | re.M)
if not m:
    sys.exit("county table not found in nyqp_rules_2025.txt")
counties = {}
for name, abbr in re.findall(r"^\s*([A-Z][A-Za-z.'\- ]*?)\s{2,}([A-Z]{3})\s*$", m.group(1), re.M):
    name = name.strip()
    if abbr in counties:
        sys.exit(f"NYQP duplicate county abbreviation: {abbr}")
    counties[abbr] = name

# --- Cross-check the abbreviation set against the sponsor's official CSV. ---
csv_codes = [
    line.strip()
    for line in open(CSV, encoding="utf-8-sig")
    if re.fullmatch(r"[A-Z]{3}", line.strip())
]

assert len(counties) == 62, f"expected 62 NY counties, got {len(counties)}: {sorted(counties)}"
assert len(csv_codes) == 62, f"expected 62 codes in the CSV, got {len(csv_codes)}"
assert set(counties) == set(csv_codes), (
    "the rules PDF and the official CSV disagree on the county codes: "
    f"pdf-only {sorted(set(counties) - set(csv_codes))}, "
    f"csv-only {sorted(set(csv_codes) - set(counties))}"
)
assert len(set(counties.values())) == 62, "NY county names not unique"
assert all(len(a) == 3 for a in counties), "all NYQP abbreviations are 3 letters"
# The rules state the count themselves, twice.
assert "New York Counties (62)" in rules and "maximum of 62 multipliers" in rules, \
    "the rules' own county count is gone — re-read the source"

# Spot checks: the near-collision clusters and the five NYC boroughs (Article 18).
for abbr, name in [
    ("CHA", "Chautauqua"), ("CHE", "Chemung"), ("CGO", "Chenango"),  # CGO breaks the pattern
    ("COL", "Columbia"), ("COR", "Cortland"),
    ("ONE", "Oneida"), ("ONO", "Onondaga"), ("ONT", "Ontario"),
    ("ORA", "Orange"), ("ORL", "Orleans"),
    ("SCH", "Schenectady"), ("SCO", "Schoharie"), ("SCU", "Schuyler"),
    ("STE", "Steuben"), ("STL", "St. Lawrence"),
    ("BRX", "Bronx"), ("BRM", "Broome"),
    ("KIN", "Kings"), ("NEW", "New York"), ("QUE", "Queens"), ("RIC", "Richmond"),
    ("MTG", "Montgomery"),
]:
    assert counties.get(abbr) == name, f"{abbr} should be {name}, got {counties.get(abbr)!r}"

# --- Multipliers: the sponsor's arithmetic must close exactly. ---
US_STATES, PROVINCES = 50, 13
IN_STATE_MAX = US_STATES + len(counties) + PROVINCES
assert IN_STATE_MAX == 125, f"50 + 62 + 13 should be 125, got {IN_STATE_MAX}"
assert "Maximum of 125 multipliers" in rules, \
    "the rules' own in-state maximum changed — re-check nyqp_rules.md §6"
assert "Count US states (50), New York Counties (62) and Canadian provinces (13)" in rules
assert "The first valid New York county logged will count as the multiplier for New York" in rules, \
    "the rule that makes homeStateCountsViaCounty true is gone"
assert "DX counts as QSO points but not multipliers" in rules

# --- Bands: "All FCC allocated amateur frequencies (excluding the 30, 17, and 12
# meter bands)". Only three exclusions, all WARC — so 60 m is included on a
# literal reading. 33 cm and 23 cm joined on 2026-12-02, once the app had them;
# above 23 cm (the sample log's 10G) has nowhere to go in Band. Both editions
# carry the sentence and the sample log word for word. ---
BANDS = ["160m", "80m", "60m", "40m", "20m", "15m", "10m", "6m", "2m", "1.25m", "70cm",
         "33cm", "23cm"]
for edition in (rules, rules_2026):
    assert "All FCC allocated amateur frequencies (excluding the 30, 17, and 12 meter bands)" in edition, \
        "the band sentence changed — re-read the source and revisit 60 m"
for warc in ["30m", "17m", "12m"]:
    assert warc not in BANDS
assert "60m" in BANDS, "60 m is included by the literal reading; see nyqp_rules.md §10"
# The sponsor's sample log proves microwave is really in use: 902 MHz and 1.2 GHz
# (33 cm and 23 cm, loggable now) and 10 GHz (not).
for edition in (rules_raw, rules_2026_raw):
    for row in ["QSO: 1.2G FM", "QSO:   902 FM", "QSO:   10G CW"]:
        assert row in edition, f"the sample Cabrillo no longer has a {row!r} row"

# --- The rule sentences this file encodes. ---
for quote in [
    "Third Saturday in October",
    "14:00:00 UTC through 01:59:59 UTC",
    "New York stations send signal report and three-letter county abbreviation",
    "Stations outside of New York send signal report plus state or Canadian province",
    "Each complete, non-duplicate Phone contact is worth 1 point per band",
    "Each complete, non-duplicate CW contact is worth 2 points per band",
    "worth 3 points per",
    "You may contact each station once on each band and mode",
    "only two counties at a time may be counted for the same contact",
    "County line exchanges should be logged as two separate QSOs",
    "The total score is the total number of QSO points multiplied by the total number of multipliers",
    "CONTEST: NY-QSO-PARTY",
]:
    assert quote in rules, f"rules text no longer contains: {quote!r}"

# --- Cabrillo LOCATION: a county for an in-state entrant (cabrilloInStateLocation).
# Both editions' "LOCATION field" bullets, word for word, and both sample headers.
# Outside New York the app already wrote the state, province or DX the first
# bullet asks for; inside, it wrote NY until 2026-12-02. See nyqp_rules.md §12. ---
for edition in (rules, rules_2026):
    for quote in [
        "For fixed stations outside New York, use your state abbreviation, Canadian province "
        "abbreviation, or DX.",
        "For fixed stations in New York, use your NYQP-approved three-letter county abbreviation.",
        "For mobile and portable stations in New York, use the NYQP-approved three-letter county "
        "abbreviation of any county activated during the contest.",
    ]:
        assert quote in edition, f"the LOCATION guidance changed: {quote!r}"
for edition in (rules_raw, rules_2026_raw):
    assert edition.count("LOCATION: MON") == 2, "both sample headers should read LOCATION: MON"

# Built from the 2025 edition, whose sentences are asserted above; the 2026
# edition is asserted for the band sentence, sample log, window and no bonus.
assert "2025 New York QSO Party" in rules and "v1.2 FINAL 2025-10-01" in rules, \
    "the rules PDF is no longer the 2025 v1.2 revision — re-verify and revisit the partial marker"

nyqp = {
    "schemaVersion": 1,
    "id": "nyqp",
    "name": "New York QSO Party",
    # The sponsor publishes this itself, in its own sample Cabrillo header — the
    # first party where Article 1's WA7BNM exception is not needed.
    "cabrilloContest": "NY-QSO-PARTY",
    # "For fixed stations in New York, use your NYQP-approved three-letter county
    # abbreviation"; a mobile uses "any county activated during the contest". The
    # app writes the county of the first contact. Cabrillo only: ADIF keeps NY.
    "cabrilloInStateLocation": "county",
    "homeState": "NY",
    "countyAbbrLength": 3,
    # "All FCC allocated amateur frequencies (excluding the 30, 17, and 12 meter
    # bands)". 60 m is included on that literal reading; microwave above 23 cm
    # cannot be expressed by Band. See notes and nyqp_rules.md §10.
    "validBands": BANDS,
    # Phone 1, CW 2, RTTY/digital 3 — the first party where digital outscores CW.
    "points": {"phone": 1, "cw": 2, "digital": 3},
    # "You may contact each station once on each band and mode, for a maximum of
    # three contacts per station"
    "dupeScope": "bandMode",
    "multipliers": {
        # "Count US states (50), New York Counties (62) and Canadian provinces
        # (13) ... Maximum of 125 multipliers. (DX counts as QSO points but not
        # multipliers.)" 50 + 62 + 13 = 125 exactly.
        "inState": {
            "classes": ["county", "state", "province"],
            # "The first valid New York county logged will count as the
            # multiplier for New York." Stated outright, and required for the
            # sponsor's own 125 to close.
            "homeStateCountsViaCounty": True,
            "countScope": "once",
        },
        # "Count New York counties for a maximum of 62 multipliers."
        "outState": {
            "classes": ["county"],
            "homeStateCountsViaCounty": False,
            "countScope": "once",
        },
    },
    # No bonus station and no bonus points in either edition (17 pages in
    # 2025, 18 in 2026); asserted above.
    "bonuses": [],
    # 'send signal report and "DX."' — the literal token.
    "dxStyle": "token",
    # Phone, CW and digital are all legal; digital is Mixed-category only, which
    # is an entry-class rule rather than a scoring one.
    "allowedModes": ["phone", "cw", "digital"],
    # "If the portable or mobile station is operating from the intersection of
    # three or more NY counties, only two counties at a time may be counted for
    # the same contact." A stated numeric maximum, which is rare.
    "maxSimultaneousCounties": 2,
    # DC is not mentioned; no alias is invented, and the default token stands.
    # "signal report and three-letter county abbreviation"
    "exchangeIncludesRST": True,
    # An aim rather than a stated limit; shipped on with an open question.
    "outStateWorksHomeStationsOnly": True,
    # "Third Saturday in October", 14:00:00 UTC through 01:59:59 UTC, 12 hours.
    # 17 October 2026 is the third Saturday, and 1400Z = 10 AM EDT holds since
    # DST ends 1 November. Stored with the exclusive 02:00 end instant.
    "schedule": [{"start": "2026-10-17T14:00:00Z", "end": "2026-10-18T02:00:00Z"}],
    "counties": [{"abbr": a, "name": n} for a, n in sorted(counties.items(), key=lambda kv: kv[1])],
    "notes": (
        "verified: partial — rules from the Rochester (NY) DX Association's official PDF "
        "('2025 New York QSO Party', footer 'v1.2 FINAL 2025-10-01'), with the county codes "
        "cross-checked against the sponsor's official CSV, both read verbatim 2026-07-24. This "
        "is the best-documented party in the repo: the PDF carries a county table, a Canadian "
        "multiplier list, and a full Cabrillo specification with sample header and QSO lines - "
        "so the Cabrillo CONTEST value NY-QSO-PARTY comes from THE SPONSOR rather than from "
        "WA7BNM, the first party where that fallback is not needed. "
        "IN NEW YORK THE CABRILLO LOCATION IS YOUR COUNTY: 'For fixed stations in New York, use "
        "your NYQP-approved three-letter county abbreviation', and a mobile or portable station "
        "uses 'the NYQP-approved three-letter county abbreviation of any county activated during "
        "the contest'. Both sample headers read 'LOCATION: MON'. The app writes the county of "
        "your first contact; outside New York it writes your state, province or DX, as the rules "
        "ask. The ADIF export still names New York as your state. "
        "The sponsor's multiplier arithmetic closes exactly and is asserted by the generator: "
        "'Count US states (50), New York Counties (62) and Canadian provinces (13) ... Maximum "
        "of 125 multipliers', and 50 + 62 + 13 = 125. Out-of-state entrants count the 62 "
        "counties. Everything counts ONCE, not per band. DX scores QSO points but is NEVER a "
        "multiplier for either side ('DX counts as QSO points but not multipliers'). NEW YORK "
        "ITSELF IS EARNED VIA A COUNTY, stated outright - 'The first valid New York county "
        "logged will count as the multiplier for New York' - and the 125 total only closes if "
        "it is, since NY stations send counties and the token NY is never received. Canada is "
        "the standard 13, listed twice. "
        "DIGITAL IS LEGAL AND PAYS MOST: phone 1 point, CW 2, RTTY/digital 3 - the first "
        "bundled party where digital outscores CW. All RTTY and digital modes count as one "
        "mode, and digital is permitted in the Mixed entry category only, which is an "
        "entry-class rule rather than a scoring one. "
        "County lines have a STATED numeric maximum of two: 'If the portable or mobile station "
        "is operating from the intersection of three or more NY counties, only two counties at "
        "a time may be counted for the same contact.' The separator is '/' and the sponsor "
        "expects 'County line exchanges should be logged as two separate QSOs', which is "
        "exactly what this app does with a DUT/PUT entry. Only Portable and stationary Mobile "
        "stations may operate a county line; a moving mobile changes county instead, and a New "
        "York station that changes county is a new station for points and multiplier credit. "
        "No bonus station, no bonus points, no final-score multiplier. "
        "THE 2026 EDITION CHANGES NO RULE THIS DEFINITION ENCODES. The definition was built from "
        "the 2025 edition, with the 2026 date from the formula in its own title block ('Third "
        "Saturday in October'). The sponsor has since posted '2026 New York QSO Party Rules v1.1 "
        "2026-09-25', banked as nyqp_rules_2026.txt on 2026-12-02 and introduced on its rules "
        "page as 'no substantial changes'. A word-by-word comparison with the 2025 text bears that "
        "out: the frequencies, QSO points, multipliers, scoring, county list and sample log are "
        "unchanged. What differs is the dates (October 17, 2026, which this definition already "
        "ships, and the 1 November log deadline), the window written to the minute ('from 14:00 "
        "UTC through 01:59 UTC') rather than to the second, category and overlay wording, a new "
        "'Additional Overlay Details' section, the Rookie licence year and the New York club "
        "definition used for awards. The generator asserts the band sentence, the sample log's "
        "microwave rows, the 2026 date and window, and the absence of any bonus against it. "
        "THIRTEEN VALID BANDS: 'All FCC allocated amateur frequencies (excluding the 30, 17, "
        "and 12 meter bands)'. Note two consequences. First, "
        "60 M IS INCLUDED on that literal reading - the rules exclude only the three WARC bands "
        "and 60 m is an FCC amateur allocation - which no other bundled party permits, so treat "
        "it as the sponsor's words rather than as settled convention. Second, KNOWN LIMITATION: "
        "this app's band list stops at 23 cm, so the 10 GHz contacts in the sponsor's own sample "
        "log cannot be logged. The same log's 902 MHz and 1.2 GHz rows are 33 cm and 23 cm, "
        "which the app gained, and this list took, on 2026-12-02. Recorded rather than built, "
        "as PAQP's 630 m and 2200 m are. "
        "OPEN QUESTION (why this is partial): No rule states whether stations outside New York may "
        "work only New York stations. The Objective reads 'Work as many New York stations and as "
        "many New York counties as possible', which is an aim rather than a limit, and out-of-state "
        "multipliers are NY counties only. Shipped with the restriction ON, as for NJQP, IAQP, "
        "NHQP, PAQP and SDQP, so a stray non-NY contact is visibly flagged NO CREDIT rather "
        "than silently adding points. Confirm it, and the 60 m reading, with the sponsor "
        "before submitting a log."
    ),
}

with open(OUT, "w", encoding="utf-8") as f:
    json.dump(nyqp, f, indent=2, ensure_ascii=False)
    f.write("\n")

print(f"nyqp.json: {len(counties)} counties, names from the rules PDF and codes "
      f"cross-checked against the official CSV")
print(f"  in-state ceiling: {US_STATES} states + {len(counties)} counties + "
      f"{PROVINCES} provinces = {IN_STATE_MAX} (rules say 125)")
print(f"  out-of-state ceiling: {len(counties)} counties (rules say 62)")
print(f"  points: phone 1, CW 2, digital 3 — digital outscores CW here")
print(f"  bands: {len(BANDS)} — all but WARC, including 60 m and 33/23 cm; 10 GHz unloggable")
print(f"  schedule: 1 window, 12 h (1400Z Sat 17 Oct -> 0200Z Sun 18 Oct 2026)")
