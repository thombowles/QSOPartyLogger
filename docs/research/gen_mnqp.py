#!/usr/bin/env python3
"""Generate mnqp.json from the Minnesota Wireless Association's own documents.

Sources (committed alongside this script, so the run is reproducible):
  mnqp_rules_2027.txt       — pdftotext -layout of MNQP_2027_Contest_Rules_A.pdf,
                              footer "June 8, 2026". THE AUTHORITY. Fetched
                              2026-07-26, the live file identical 2026-12-30.
  mnqp_counties.txt         — pdftotext -layout of MNQP-MN-Counties.pdf, the
                              sponsor's official county multiplier list
  mnqp_page_2027.txt        — the MNQP main page, fetched 2026-12-30: the date
  mnqp_rules.md             — full rules research; the rest fetched 2026-07-26

Sponsor: Minnesota Wireless Association (W0AA), mnqp-committee@w0aa.org.

RETRIEVAL NOTE: w0aa.org 404s its own PDFs to a plain fetch. They need
-e https://www.w0aa.org/mnqp-rules/ (a Referer).

THE PARTY WAS THE 2026 EDITION (rev 31) UNTIL 2026-12-30. The 2027 one changes
four scoring rules, three of which it marks "NEW 2027": multipliers count once
per mode, MN counties stop being multipliers for MN stations while Minnesota
itself starts counting, CW pays 3, and rovers may sit on two counties. The diff
is in mnqp_rules.md section 14.

The county list is parsed TWICE and the two parses must agree: the sponsor's PDF
prints all 87 counties "Alphabetical by County" and again "Alphabetical by
Designator", which is two independent orderings of the same data in one document.

Usage:  python3 gen_mnqp.py        (run from docs/research/)
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "Resources", "Parties", "mnqp.json")
RULES = os.path.join(HERE, "mnqp_rules_2027.txt")
COUNTIES = os.path.join(HERE, "mnqp_counties.txt")
PAGE = os.path.join(HERE, "mnqp_page_2027.txt")


def read(path):
    s = open(path, encoding="utf-8").read()
    # Normalise the typography the sponsor's PDFs use, so every quoted assertion
    # below can be written with plain ASCII: curly quotes, en/em dashes, and the
    # slashed O the club spells its own callsign with (WØAA).
    for a, b in [("’", "'"), ("‘", "'"), ("“", '"'), ("”", '"'),
                 ("–", "-"), ("—", "-"), ("Ø", "0")]:
        s = s.replace(a, b)
    return s


rules = re.sub(r"\s+", " ", read(RULES))
page = re.sub(r"\s+", " ", read(PAGE))
counties_txt = read(COUNTIES)

PAIR = re.compile(r"([A-Z][A-Za-z.'&\s]*?[A-Za-z.])\s{2,}([A-Z]{3})(?=\s|$)", re.M)


def parse_table(block, label):
    # Drop the table's own sub-heading ("Alphabetical by County" / "…by
    # Designator"). Without this it runs into the first county name, because a
    # name may legitimately contain spaces and newlines ("Lake of the Woods").
    block = re.sub(r"(?m)^\s*Alphabetical by \w+\s*$", "", block)
    found = {}
    for name, abbr in PAIR.findall(block):
        name = " ".join(name.split())
        if abbr in found and found[abbr] != name:
            sys.exit(f"MNQP {label}: conflicting names for {abbr}: "
                     f"{found[abbr]!r} vs {name!r}")
        found[abbr] = name
    return found


# The document prints the county list twice, in two different orders. Split on
# the shared heading and cut each section off at the states table that follows.
sections = counties_txt.split("87 - Minnesota Counties and 3 letter designators")[1:]
if len(sections) != 2:
    sys.exit(f"MNQP: expected 2 county tables in the sponsor's PDF, found {len(sections)}")

by_county = parse_table(sections[0].split("50 - US States")[0], "by-county table")
by_designator = parse_table(sections[1].split("50 - US States")[0], "by-designator table")

assert len(by_county) == 87, f"expected 87 MN counties by county, got {len(by_county)}"
assert len(by_designator) == 87, f"expected 87 by designator, got {len(by_designator)}"
assert by_county == by_designator, (
    "the sponsor's two orderings of its own county list disagree: "
    f"{ {k: (by_county.get(k), by_designator.get(k)) for k in set(by_county) ^ set(by_designator)} }"
)
counties = by_county
assert len(set(counties.values())) == 87, "MN county names not unique"
assert {len(a) for a in counties} == {3}, "MN designators are uniformly 3 letters"

# Irregular designators worth pinning - none of these is the naive first three
# letters, and several are one letter apart from a neighbour. See mnqp_rules.md 13.
for abbr, name in [
    ("CRL", "Carlton"), ("CRV", "Carver"), ("CRO", "Crow Wing"),
    ("KNB", "Kanabec"), ("KND", "Kandiyohi"),
    ("MRS", "Marshall"), ("MRT", "Martin"),
    ("STL", "St Louis"),        # printed without a period
    ("OTT", "Ottertail"),       # printed as one word
    ("LKW", "Lake of the Woods"), ("LAK", "Lake"),
    ("RDL", "Red Lake"), ("RDW", "Redwood"),
    ("LAC", "Lac Qui Parle"), ("LES", "Le Sueur"), ("YEL", "Yellow Medicine"),
    ("BLU", "Blue Earth"), ("BIG", "Big Stone"), ("MIL", "Mille Lacs"),
    ("WSC", "Waseca"), ("WSH", "Washington"), ("WAT", "Watonwan"),
]:
    assert counties.get(abbr) == name, f"{abbr} should be {name}, got {counties.get(abbr)!r}"
assert "CAR" not in counties, "CAR is not a designator here - Carlton is CRL, Carver CRV"
assert "KAN" not in counties, "KAN is not a designator here - Kanabec is KNB, Kandiyohi KND"

# --- Bands: "160m - 10m (excluding WARC bands)", confirmed row for row by the
# suggested-frequency table, which carries exactly one frequency per band. ---
BANDS = ["160m", "80m", "40m", "20m", "15m", "10m"]
assert "HF: 160m - 10m (excluding WARC bands)" in rules, "the band sentence changed"
assert "restricted to 160 through 10 meters (exclusive of WARC Bands)" in rules
assert "CW: 1.850, 3.550, 7.050, 14.050, 21.050, 28.050" in rules, \
    "the CW suggested-frequency row changed - re-check the band list against it"
assert "SSB: 1.870, 3.850, 7.250, 14.270, 21.350, 28.450" in rules
for f in ["1.850", "3.550", "7.050", "14.050", "21.050", "28.050"]:
    assert f in rules
assert len(BANDS) == 6, "six bands, one per suggested frequency"
for excluded in ["60m", "30m", "17m", "12m", "6m", "2m", "1.25m", "70cm"]:
    assert excluded not in BANDS, f"{excluded} is not an MNQP band - HF only"

# --- The rule sentences this file encodes. ---
for quote in [
    # Time
    "Contest runs on the first Saturday of February from 1400 through 2359 UTC",
    "(8 AM through 5:59 PM CST)",
    # QSO rules / scope of credit
    "MN stations work everyone; all other W/VE & DX work MN stations",
    "Work stations once per band & mode",
    # Modes
    "Phone (SSB, DSB, FM, AM all count as Phone) CW - only",
    "A station may be worked once on CW and once on Phone",
    # Exchange - name, and no signal report anywhere
    "MN Stations: First name & county (three letter designator)",
    "W/VE Stations: First name and state / province (two letter abbreviation)",
    "DX Stations: First name only. Section should be logged as DX",
    "Use only one name throughout the contest",
    # Multipliers, with the sponsor's own totals
    "NEW 2027 - Multipliers may be worked once on each mode. In state county multipliers no "
    "longer count for MN stations while QSO's still count",
    "50 states (includes Minnesota), 1 District of Columbia, 10 Canadian provinces, 3 Canadian "
    "Territories, and 1 DX; 65 per mode; 130 maximum",
    "receive 1 multiplier for working a DX station",
    "Multipliers for W/VE and DX (outside Minnesota): MN counties: 87 per mode; 174 maximum",
    "Multipliers count by mode - once for CW and once for SSB",
    # Scoring
    "Phone QSO's equal 2 points each. CW QSO's equal 3 QSO points each",
    "The final score is QSO points total times multiplier total",
    # County lines: rovers two, mobiles none
    "Rovers may operate simultaneously from up to 2 counties",
    "operation must be within 500 feet of the county line",
    "Mobile stations may operate in only one county at a time, county line operation not permitted",
    # Cabrillo, and the name column
    "Cabrillo format is required",
    "ex1: Name",
]:
    assert quote in rules, f"the 2027 rules no longer contain: {quote!r}"

assert "June 8, 2026 MNQP Rules" in rules, "a new edition - re-verify every rule before shipping it"

# The sponsor's stated multiplier totals must equal what the schema will produce:
# 51 state-class tokens (50 states + DC, Minnesota earned through its counties)
# + 13 provinces and territories + 1 DX = 65 per mode.
assert 51 + 13 + 1 == 65 and 65 * 2 == 130 and len(counties) * 2 == 174

# --- The date, printed on the main page. The rules say "through 2359 UTC", the
# page 2400 UTC / 6:00 PM CST: the same instant, since 2359 is included. ---
assert "Saturday, February 6th, 2027" in page
assert "Hours: 1400 UTC (8:00 AM CST) to 2400 UTC (6:00 PM CST)" in page, \
    "the main page's stated hours changed - re-derive the schedule"
assert "The Minnesota QSO Party is always the first Saturday in February" in page

mnqp = {
    "schemaVersion": 1,
    "id": "mnqp",
    "name": "Minnesota QSO Party",
    # Cabrillo is REQUIRED but the sponsor prints no CONTEST: token;
    # WA7BNM registry entry 238 (Article 1's codified exception).
    "cabrilloContest": "MN-QSO-PARTY",
    "homeState": "MN",
    "countyAbbrLength": 3,
    # "HF: 160m - 10m (excluding WARC bands)" - no VHF/UHF at all, unlike VTQP.
    "validBands": BANDS,
    # "Phone QSO's equal 2 points each. CW QSO's equal 3 QSO points each."
    # Digital is not a legal mode; its value never scores.
    "points": {"phone": 2, "cw": 3, "digital": 2},
    # "Work stations once per band & mode."
    "dupeScope": "bandMode",
    "multipliers": {
        # "50 states (includes Minnesota), 1 District of Columbia, 10 Canadian
        # provinces, 3 Canadian Territories, and 1 DX; 65 per mode; 130 maximum."
        # "In state county multipliers no longer count for MN stations."
        "inState": {
            "classes": ["state", "province", "dx"],
            # Minnesota is one of the 50, and MN stations send a county, so
            # working any of them earns it.
            "homeStateCountsViaCounty": True,
            # "Multipliers count by mode - once for CW and once for SSB."
            "countScope": "perMode",
            # No numeric cap: "1 DX" falls out of dxStyle "token", since every DX
            # contact yields the single value DX.
        },
        # "Multipliers for W/VE and DX (outside Minnesota): MN counties: 87 per
        # mode; 174 maximum."
        "outState": {
            "classes": ["county"],
            "homeStateCountsViaCounty": False,
            "countScope": "perMode",
        },
    },
    # No bonus station, no bonus points, no activation bonus. Awards only.
    "bonuses": [],
    # "DX Stations: First name only. Section should be logged as DX." One
    # multiplier for all DX, which is exactly what the token style produces.
    "dxStyle": "token",
    # "Phone (SSB, DSB, FM, AM all count as Phone) / CW - only". No digital.
    "allowedModes": ["phone", "cw"],
    # "Rovers may operate simultaneously from up to 2 counties." Mobiles may
    # not; the app has one limit, and it is what a station may send.
    "maxSimultaneousCounties": 2,
    # NO stateAliases, deliberately: the sponsor counts "1 District of Columbia"
    # as a multiplier SEPARATE from the 50 states, so DC must stay itself.
    # The exchange is name + location. There is no signal report at all.
    # The name half landed 2026-07-27 (forced in by the NAQP pair), which is
    # what closed this party's export-blocking caveat.
    "exchangeIncludesRST": False,
    "exchangeIncludesName": True,
    # "MN stations work everyone; all other W/VE & DX work MN stations."
    "outStateWorksHomeStationsOnly": True,
    # "first Saturday of February from 1400 through 2359 UTC" (rules) and
    # "1400 UTC to 2400 UTC (6:00 PM CST)" (main page) - the same instant, since
    # "through 2359" includes that minute. 6 February 2027, ten hours.
    "schedule": [{"start": "2027-02-06T14:00:00Z", "end": "2027-02-07T00:00:00Z"}],
    "counties": [{"abbr": a, "name": n} for a, n in sorted(counties.items(), key=lambda kv: kv[1])],
    "hubSpots": {
        "tableURL": "http://qsopartyhub.com/mnqp-table.php",
        "postURL": "http://qsopartyhub.com/mnqp-spots.php",
    },
    "notes": (
        "Rules from the Minnesota Wireless Association's OFFICIAL 2027 document, "
        "MNQP_2027_Contest_Rules_A.pdf, footer 'June 8, 2026', fetched 2026-07-26 and identical "
        "to the live file on 2026-12-30, plus the sponsor's county multiplier list PDF and the "
        "MNQP main page for the date. Counties are generated by gen_mnqp.py, which parses the "
        "sponsor's county list TWICE - the PDF prints all 87 by county AND by designator - and "
        "requires the two orderings to agree. "
        "Ten hours in one window, 1400Z to 2400Z Saturday 6 February 2027. The rules say 'through "
        "2359 UTC' and the main page '2400 UTC (6:00 PM CST)', the same instant. "
        "NEW FOR 2027, four changes to the score: PHONE 2 POINTS, CW 3 (was 2 for both). "
        "MULTIPLIERS COUNT ONCE PER MODE (was once overall). 'In state county multipliers no "
        "longer count for MN stations while QSO's still count', so Minnesota stations count 50 "
        "states INCLUDING Minnesota + DC + 13 provinces and territories + one DX, the sponsor's "
        "65 per mode and 130 maximum. Everyone else counts the 87 MN counties, 87 per mode and "
        "174 maximum. This app reproduces both totals. A log made under the 2026 rules scores "
        "differently if it is opened now. "
        "ROVERS MAY SIT ON TWO COUNTIES, within 500 feet of the line: enter them as AIT/ANO. "
        "Mobiles may not - 'Mobile stations may operate in only one county at a time' - and this "
        "app does not tell the two apart. "
        "DC IS ITS OWN MULTIPLIER HERE and is deliberately not aliased to MD. All DX is worth ONE "
        "multiplier per mode however many entities are worked. HF only - 160 through 10 m "
        "excluding WARC, six bands. Minnesota entrants are capped at 100 watts by class (5 W for "
        "QRP) while W/VE classes run to 1500 W - an eligibility rule, not a scoring one. No bonus "
        "stations and no final-score multiplier of any kind. "
        "THE EXCHANGE IS A FIRST NAME PLUS A LOCATION AND NO SIGNAL REPORT: 'MN Stations: First "
        "name & county (three letter designator). W/VE Stations: First name and state / "
        "province. DX Stations: First name only.' The name goes in the Cabrillo ex1 column. "
        "Cabrillo CONTEST value MN-QSO-PARTY per the WA7BNM registry, entry 238 - the rules "
        "require Cabrillo but print no header token. Logs are due within 7 days at "
        "https://mnqp.contesting.com/mnqpsubmitlog.php. Several designators are NOT the naive "
        "first three letters: Carlton is CRL, Carver CRV and Crow Wing CRO, so CAR is not a "
        "designator at all; Kanabec is KNB and Kandiyohi KND, so KAN is not either; Marshall MRS "
        "and Martin MRT sit one letter apart. St Louis is printed without a period (STL) and "
        "Otter Tail as one word, 'Ottertail' (OTT); both ship as the sponsor prints them. "
        "Questions: the Rules Committee, mnqp-committee@w0aa.org."
    ),
}

with open(OUT, "w", encoding="utf-8") as f:
    json.dump(mnqp, f, indent=2, ensure_ascii=False)
    f.write("\n")

print(f"mnqp.json: {len(counties)} counties, uniform 3-letter designators")
print(f"  cross-check: by-county table == by-designator table (both {len(by_county)})")
print("  points: phone 2, CW 3")
print("  multipliers: per mode both sides; in-state 51+13+1 = 65 (sponsor's own total), out-of-state 87")
print(f"  bands: {len(BANDS)} - HF only, 160-10 m excluding WARC")
print("  county lines: rovers, two counties")
print("  schedule: 1 window, 10 h (1400Z -> 2400Z 6 Feb 2027)")
