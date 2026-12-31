#!/usr/bin/env python3
"""Generate iaqp.json from the official Iowa county abbreviation list.

Sources (committed alongside this script, so the run is reproducible):
  iaqp_county_list.txt — the sponsor's "IOWA QSO Party County List"
                         (Updated: 08 JUNE 2018), 99 counties in 3 columns
  iaqp_state_prov.txt  — the sponsor's "State and Province List"
                         (Updated: 12 AUG 2018)
  iaqp_page_2026.txt   — https://www.w0yl.com/IAQP, the 2026 rules page ("There
                         are no rule changes for 2026."), fetched 2026-12-02.
                         Read here: the band, scoring and date sentences are
                         asserted against it.
  iaqp_page_2027.txt   — the same page on 2026-12-30, which adds the 2027 date
  iaqp_page.txt        — the same page as it stood for 2025, fetched
                         2026-07-23 and re-checked live 2026-07-24; what the
                         definition was first built from. Not read here.

See iaqp_rules.md for the full rules research, including why this ships
`verified: partial`.

Usage:  python3 gen_iaqp.py        (run from docs/research/)
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "Resources", "Parties", "iaqp.json")
SRC = os.path.join(HERE, "iaqp_county_list.txt")
STATES = os.path.join(HERE, "iaqp_state_prov.txt")
PAGE = os.path.join(HERE, "iaqp_page_2026.txt")

text = open(SRC, encoding="utf-8").read()

# Three (num, abbr, name) triplets per line. Names carry spaces (Black Hawk,
# Palo Alto, Des Moines) and an apostrophe (O'Brien), and end at a run of two or
# more spaces or at end of line.
counties, numbers = {}, {}
for m in re.finditer(r"(\d{1,3})\s+([A-Z]{3})\s+([A-Za-z'][A-Za-z' ]*?)(?=\s{2,}|\s*$)",
                     text, re.MULTILINE):
    num, abbr, name = int(m.group(1)), m.group(2), m.group(3).strip()
    if abbr in counties and counties[abbr] != name:
        sys.exit(f"IAQP conflict: {abbr} -> {counties[abbr]} vs {name}")
    counties[abbr] = name
    numbers[abbr] = num

assert len(counties) == 99, f"expected 99 Iowa counties, got {len(counties)}"
assert len(set(counties.values())) == 99, "IA county names not unique"
assert all(len(a) == 3 for a in counties), "all IAQP abbreviations are 3 letters"
assert sorted(numbers.values()) == list(range(1, 100)), "numbering must be exactly 1..99"

# Abbreviations a human would get wrong. Iowa has four CL* counties and six PO*/
# W* clusters; O'Brien carries an apostrophe.
EXPECTED = {
    "BTL": "Butler", "HDN": "Hardin", "HRS": "Harrison",
    "CLR": "Clarke", "CLA": "Clay", "CLT": "Clayton", "CLN": "Clinton",
    "MNA": "Monona", "MOE": "Monroe", "MTG": "Montgomery",
    "MRN": "Marion", "MSL": "Marshall", "MAH": "Mahaska", "MAD": "Madison",
    "OBR": "O'Brien", "DSM": "Des Moines", "BKH": "Black Hawk",
    "BNV": "Buena Vista", "CEG": "Cerro Gordo", "PLA": "Palo Alto",
    "PLY": "Plymouth", "POC": "Pocahontas", "POL": "Polk",
    "POT": "Pottawattamie", "POW": "Poweshiek",
    "WNB": "Winnebago", "WNS": "Winneshiek", "WOO": "Woodbury", "WOR": "Worth",
    "VAN": "Van Buren", "LYN": "Lyon", "CRF": "Crawford",
}
for abbr, name in EXPECTED.items():
    assert counties.get(abbr) == name, \
        f"{abbr} should be {name!r}, source says {counties.get(abbr)!r}"
assert "BUT" not in counties, "Butler is BTL, not BUT"

# The sponsor's state list folds DC into Maryland and carries all 50 states
# (Iowa included) plus the standard 13 provinces with the modern NL spelling.
state_text = open(STATES, encoding="utf-8").read()
assert "Maryland and DC" in state_text, "sponsor's list must still fold DC into MD"
assert re.search(r"\bNL\s+Newfoundland", state_text), "sponsor uses NL, not NJQP's NF"
assert re.search(r"\bIA\s+Iowa\b", state_text), "Iowa is itself a listed multiplier"

# The 2026 rules page. Whitespace is folded so a re-capture with different line
# breaks still matches; every sentence the definition below rests on must still
# be there word for word, or the run stops.
page = " ".join(open(PAGE, encoding="utf-8").read().split())
for sentence in [
    "Iowa QSO Party — 2026 Rules",
    "There are no rule changes for 2026.",
    "Saturday, September 19, 2026 from 9AM – 9PM US Central Time "
    "(1400Z, September 19 – 0200Z, September 20)",
    "Contacts may be made on any amateur band EXCEPT the 60m, 30m, 17m, and 12m bands.",
    "This table lists some suggested frequencies (plus or minus).",
    "Each phone contact is worth one (1) point.",
    "Each CW contact is worth two (2) points.",
    "Each digital mode contact is worth two (2) points.",
    "Non-Iowa stations may be worked ONCE per MODE per BAND.",
    "Iowa stations may be worked ONCE per MODE per BAND per COUNTY.",
    "Stations Outside Iowa: One multiplier for each Iowa county worked",
    "Iowa Stations: One multiplier for each Iowa county worked, and one multiplier "
    "for each state (including Iowa) or Canadian province worked",
    "Iowa Stations: No multiplier for working DX stations.",
    "Multipliers are applied one time only, NOT per Band, and NOT per Mode.",
    "represent all counties at the intersection simultaneously.",
    "DX Stations (outside US and Canada): send RS/T and “DX”",
]:
    assert sentence in page, f"IAQP 2026 page no longer says: {sentence!r}"
assert "bonus" not in page.lower(), "the 2026 page has no bonus section; re-read it"

# --- The 2027 date, from the sponsor's own page, fetched 2026-12-30.
# The rules below that line are still 2026's, and give the hours. ---
date_page = re.sub(r"\s+", " ", open(os.path.join(HERE, "iaqp_page_2027.txt"), encoding="utf-8").read())
assert 'Mark your calendar for next year’s event on September 18, 2027.' in date_page, \
    "the sponsor's 2027 date moved - re-derive the schedule"

iaqp = {
    "schemaVersion": 1,
    "id": "iaqp",
    "name": "Iowa QSO Party",
    "cabrilloContest": "IAQP",
    "homeState": "IA",
    "countyAbbrLength": 3,
    # "any amateur band EXCEPT the 60m, 30m, 17m, and 12m bands." That includes
    # 1.25 m, for which the rules tabulate 222.150/223.450 (the app gained the
    # band on 2026-07-24), and 33 cm and 23 cm (gained 2026-12-02). The table
    # stops at 70 cm, but it "lists some suggested frequencies"; it does not
    # bound the bands.
    "validBands": [
        "160m", "80m", "40m", "20m", "15m", "10m", "6m", "2m", "1.25m", "70cm",
        "33cm", "23cm",
    ],
    # phone 1, CW 2, digital 2
    "points": {"phone": 1, "cw": 2, "digital": 2},
    # "Non-Iowa stations may be worked ONCE per MODE per BAND. Iowa stations may
    # be worked ONCE per MODE per BAND per COUNTY." The received county is part
    # of the engine's dupe key, so one scope covers both.
    "dupeScope": "bandMode",
    "multipliers": {
        # "One multiplier for each Iowa county worked, and one multiplier for
        # each state (including Iowa) or Canadian province worked." Iowa itself
        # is earned through an Iowa county, since Iowa stations send counties.
        # NOTE: no dx class — "No multiplier for working DX stations."
        "inState": {
            "classes": ["county", "state", "province"],
            "homeStateCountsViaCounty": True,
            "countScope": "once",
        },
        # "Stations Outside Iowa: One multiplier for each Iowa county worked."
        "outState": {
            "classes": ["county"],
            "homeStateCountsViaCounty": False,
            "countScope": "once",
        },
    },
    # The 2026 page has no bonus section at all; the 2025 page's read "No bonus
    # points this year" / "No Bonus Stations this year".
    "bonuses": [],
    # DX stations send the literal token. They score QSO points but never a
    # multiplier, which falls out of omitting dx from the class lists above.
    "dxStyle": "token",
    # Sponsor's official state list prints "MD  Maryland and DC".
    "stateAliases": {"DC": "MD"},
    # "may park/setup on a county line/junction and represent all counties at
    # the intersection simultaneously" — Iowa junctions reach four.
    "maxSimultaneousCounties": 4,
    # See iaqp_rules.md §14 — not stated by the sponsor either way.
    "outStateWorksHomeStationsOnly": True,
    # "September 18, 2027", the third weekend of September, 9AM-9PM US Central:
    # 1400Z Sep 18 - 0200Z Sep 19 (CDT = UTC-5).
    "schedule": [{"start": "2027-09-18T14:00:00Z", "end": "2027-09-19T02:00:00Z"}],
    "counties": [{"abbr": a, "name": n} for a, n in sorted(counties.items(), key=lambda kv: kv[1])],
    "notes": (
        "verified: partial — rules from the Story County Amateur Radio Club's page "
        "(w0yl.com/IAQP), built from its 2025 edition (captured 2026-07-23, re-checked "
        "live 2026-07-24) and re-read against the 2026 edition, banked as "
        "iaqp_page_2026.txt (fetched 2026-12-02; the site records the page as last "
        "modified 2026-11-13T00:54Z). The 2026 page opens 'There are no rule changes for "
        "2026.', and a word-by-word comparison of its rules with the 2025 capture finds no "
        "rule changed: beyond the dates, it adds a suggestion that mobiles post their "
        "locations via APRS, plaque sponsors and one logging program, and drops the 2025 "
        "page's 'no bonus' lines and its mention of a 2018 rules PDF, with no bonus "
        "section in their place. The generator asserts the 2026 page's band, scoring and "
        "date sentences. THE 2027 DATE is that page's too: 'Mark your calendar for next year's event on "
        "September 18, 2027'; its rules are unchanged on 2026-12-30. Counties "
        "generated from the sponsor's official county list (iaqp_county_list.txt, updated 08 "
        "JUNE 2018) — never hand-typed; Iowa's codes cluster badly and the generator pins 32 "
        "of them, including BTL Butler (not BUT), HDN Hardin, CLR/CLA/CLT/CLN "
        "Clarke/Clay/Clayton/Clinton, MNA/MOE/MTG Monona/Monroe/Montgomery, MRN/MSL "
        "Marion/Marshall, DSM Des Moines, BKH Black Hawk, BNV Buena Vista, PLA Palo Alto, "
        "WNB/WNS Winnebago/Winneshiek, and OBR O'Brien with its apostrophe. Phone 1 pt, CW "
        "and digital 2 pts. Multipliers are applied ONCE ONLY, explicitly 'NOT per Band, and "
        "NOT per Mode'. Iowa stations count Iowa counties plus each state INCLUDING IOWA "
        "plus Canadian provinces — Iowa itself is earned via an Iowa county, since Iowa "
        "stations send a county and never the token IA. Iowa stations get NO multiplier for "
        "DX, though DX contacts still score QSO points ('definitely DO work them'), which is "
        "why dx is absent from the multiplier classes. The sponsor's official state list "
        "prints 'MD Maryland and DC', so DC is credited as Maryland; the province list uses "
        "the standard 13 with the modern NL spelling, unlike NJQP's NF. Iowa mobiles, rovers "
        "and portables may sit on a county line or junction and claim ALL intersecting "
        "counties in a single exchange, up to four. No bonus points and no bonus stations. "
        "No power or category multiplier. Cabrillo CONTEST value IAQP per WA7BNM. Any "
        "amateur band except 60, 30, 17 and 12 m — 1.25 m included since 2026-07-24, and "
        "33 cm and 23 cm since 2026-12-02, each shipped when the app gained the band; the "
        "sponsor's rule itself never changed. Its frequency table stops at 70 cm, but it "
        "'lists some suggested frequencies' rather than bounding the bands. "
        "OPEN QUESTION (why this is partial): No rule states whether stations outside Iowa may "
        "work only Iowa stations. The Objective says 'Stations outside Iowa work as many "
        "Iowa stations as possible' — an aim, not a limit — and the dupe list's 'Non-Iowa "
        "stations may be worked ONCE per MODE per BAND' is not scoped to Iowa entrants, "
        "which arguably cuts the other way. Shipped with the restriction ON for consistency "
        "with every other bundled party and because a stray non-Iowa contact is then visibly "
        "flagged NO CREDIT rather than silently adding points; if the sponsor scores those "
        "QSOs, this under-counts and the flag makes that obvious. Confirm with "
        "iowaqsoparty@hotmail.com. "
        "Not modeled: satellite QSOs being allowed, and the club competition."
    ),
}

with open(OUT, "w", encoding="utf-8") as f:
    json.dump(iaqp, f, indent=2, ensure_ascii=False)
    f.write("\n")

print(f"iaqp.json: {len(counties)} counties")
print(f"  BTL={counties['BTL']}  OBR={counties['OBR']}  DSM={counties['DSM']}")
print(f"  CL* -> {', '.join(f'{a}={counties[a]}' for a in ['CLR','CLA','CLT','CLN'])}")
