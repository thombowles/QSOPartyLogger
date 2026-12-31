#!/usr/bin/env python3
"""Generate tnqp.json from the official Tennessee county abbreviation list.

Sources (committed alongside this script, so the run is reproducible):
  tnqp_counties.tsv — extracted from the sponsor's official abbreviation PDF,
  https://tnqp.org/wp-content/uploads/2025/01/tnqp_county_abbreviations.pdf
  ("TNQP Counties List"); the same list is printed in the rules document.
  tnqp_rules_2026.txt — the sponsor's 2026 rules PDF as text, banked
  2026-12-02 and read in full against this definition 2026-12-30.
  tnqp_home_2027.txt — https://tnqp.org/, which prints the 2027 date,
  fetched 2026-12-30.

See tnqp_rules.md for the full rules research.

Usage:  python3 gen_tnqp.py        (run from docs/research/)
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "Resources", "Parties", "tnqp.json")
SRC = os.path.join(HERE, "tnqp_counties.tsv")
RULES = os.path.join(HERE, "tnqp_rules_2026.txt")

rules = open(RULES, encoding="utf-8").read()
flat = " ".join(rules.split())
assert "Tennessee QSO Party 2026 Rules" in flat, "not the 2026 rules document"
# The band sentence, word for word as the 2025 document had it.
assert "All amateur bands are valid, with the exception of 60, 30, 17 and 12 meters." in flat, \
    "the band sentence changed - re-derive validBands"
assert "VHF/UHF: 50.195, 144.195, 146.55, 223.50, 446.0" in flat
assert "1700z Sunday, September 6 until 0300z Monday, September 7, 2026" in flat, \
    "the 2026 window moved - re-check schedule"

for quote in [
    "Stations outside of Tennessee work only Tennessee stations",
    "Fixed Stations may be worked once per band/mode",
    "3 points per QSO regardless of mode.",
    "Three and four county lines may not be run simultaneously.",
    "Multipliers accumulate on a per band basis.",
    "do not count Tennessee as a state, District of Columbia counts as Maryland",
    "Canadian provinces/territories (13 max/band",
    "Alaska & Hawaii count as states only",
    "may claim one multiplier for any Tennessee county from which they complete at least 10 QSOs "
    "if they do not earn a multiplier for that county otherwise.",
    "All entrants may claim 100 bonus points for each QSO (one per band/mode) with TCG "
    "headquarters station K4TCG.",
    "may claim 500 bonus points for each Tennessee county from which they complete at least 10 QSOs.",
    "All bonus points are added after the geographic multiplier.",
]:
    assert quote in flat, f"the rules no longer contain: {quote!r}"

counties = {}
for line in open(SRC, encoding="utf-8"):
    line = line.rstrip("\n")
    if not line.strip() or line.lstrip().startswith("#"):
        continue
    parts = line.split("\t")
    if len(parts) != 2:
        sys.exit(f"malformed TSV row (want abbr/name): {line!r}")
    abbr, name = (p.strip() for p in parts)
    if abbr in counties:
        sys.exit(f"TnQP duplicate abbreviation: {abbr}")
    counties[abbr] = name

# Rules: "Multipliers are Tennessee counties (95 max/band)".
assert len(counties) == 95, f"expected 95 TN counties, got {len(counties)}"
assert len(set(counties.values())) == 95, "TN county names not unique"
assert all(len(a) == 4 for a in counties), "all TnQP abbreviations are 4 letters"
# The classic TnQP trap: Hardeman and Hardin both start HARD.
assert counties["HARD"] == "Hardeman", f"HARD should be Hardeman, got {counties['HARD']!r}"
assert counties["HARN"] == "Hardin", f"HARN should be Hardin, got {counties['HARN']!r}"
# Sponsor's own spellings, preserved deliberately (see tnqp_rules.md §13).
assert counties["DEKA"] == "Dekalb", "official list prints 'Dekalb', not 'DeKalb'"
assert counties["VANB"] == "Van Buren"
# The 2026 rules print the same 95 (three columns of "Name ABBR").
_table = rules.split("List of Tennessee Counties and Abbreviations:")[1]
_printed = {abbr: name for name, abbr in
            re.findall(r"([A-Z][A-Za-z]+(?: [A-Z][a-z]+)?) ([A-Z]{4})\b", _table)}
assert _printed == counties, "the 2026 rules' county table differs from tnqp_counties.tsv"

# --- The 2027 date, from the sponsor's own page, fetched 2026-12-30.
# The hours are the 2026 rules' own, asserted above: 1700z to 0300z. ---
date_page = re.sub(r"\s+", " ", open(os.path.join(HERE, "tnqp_home_2027.txt"), encoding="utf-8").read())
assert 'Tennessee QSO Party September 5, 2027' in date_page, \
    "the sponsor's 2027 date moved - re-derive the schedule"

tnqp = {
    "schemaVersion": 1,
    "id": "tnqp",
    "name": "Tennessee QSO Party",
    "cabrilloContest": "TN-QSO-PARTY",
    "homeState": "TN",
    "countyAbbrLength": 4,
    # "All amateur bands are valid, with the exception of 60, 30, 17 and 12
    # meters." That includes 1.25 m, which the suggested-frequency list gives as
    # 223.50; the app gained the band on 2026-07-24. And 33 cm and 23 cm, which
    # the app gained, and this list took, on 2026-12-02.
    "validBands": [
        "160m", "80m", "40m", "20m", "15m", "10m", "6m", "2m", "1.25m", "70cm",
        "33cm", "23cm",
    ],
    # "3 points per QSO regardless of mode."
    "points": {"phone": 3, "cw": 3, "digital": 3},
    # "Fixed Stations may be worked once per band/mode"; mobiles/rovers again on
    # a county change, which the dupe key already covers via the received QTH.
    "dupeScope": "bandMode",
    "multipliers": {
        # In-state, per band: TN counties + 49 states (not TN) + 13 provinces +
        # DXCC less USA/Canada/AK/HI.
        "inState": {
            "classes": ["county", "state", "province", "dx"],
            # The sponsor counts DXCC entities individually -- see the
            # multiplier quote in the notes. Resolved against the ARRL
            # DXCC List (Resources/DXCC, generated by gen_dxcc.py).
            "dxCountsEntities": True,
            # TN is never counted as a state at all ("do not count Tennessee as
            # a state"), so no home-state-via-county credit.
            "homeStateCountsViaCounty": False,
            "countScope": "perBand",
            # "Tennessee mobiles and rovers may claim one multiplier for any
            # Tennessee county from which they complete at least 10 QSOs if they
            # do not earn a multiplier for that county otherwise."
            "activatedCountyMultiplier": {
                "minCount": 10,
                # "at least 10 QSOS" - VaQP's near-identical rule says "10 (ten)
                # or more different STATIONS", which is a different number. Do
                # not read one across to the other.
                "countUnit": "qsos",
                # "ONE multiplier" - THE REASON THIS FIELD CARRIES ITS OWN SCOPE
                # RATHER THAN INHERITING THE SIDE'S. Everything else TnQP counts
                # accumulates per band; this one does not, and inheriting
                # "perBand" would pay a mobile once for every band it used from
                # the county instead of once for the county.
                "countScope": "once",
                # "Tennessee MOBILES AND ROVERS". Portable is not a TnQP roving
                # class at all: "All Tennessee portable operations operating
                # from a single location compete in the Fixed categories."
                "categories": ["MOBILE", "ROVER"],
                # "IF THEY DO NOT EARN A MULTIPLIER FOR THAT COUNTY OTHERWISE",
                # stated outright. Load-bearing here in a way it is not for the
                # once-scoped parties: TnQP's worked county keys are scoped by
                # band and this one is not, so the two would never have
                # collided, and set semantics alone would have paid both.
                "notOtherwiseWorked": True,
            },
        },
        # "Multipliers accumulate on a per band basis. Multipliers are Tennessee
        # counties (95 max/band) ... all 95 on 40M and again on 20M = 190."
        "outState": {
            "classes": ["county"],
            "homeStateCountsViaCounty": False,
            "countScope": "perBand",
        },
    },
    "bonuses": [
        # "All entrants may claim 100 bonus points for each QSO (one per
        # band/mode) with TCG headquarters station K4TCG."
        {"type": "workStation", "call": "K4TCG", "points": 100, "scope": "perBandMode"},
        # "Tennessee mobile & rover operators may claim 500 bonus points for
        # each Tennessee county from which they complete at least 10 QSOs."
        {"type": "activatedCountyCount", "minQSOs": 10, "points": 500},
    ],
    # Exchange sends a DXCC entity, not a literal "DX" token.
    "dxStyle": "prefix",
    # "District of Columbia counts as Maryland."
    "stateAliases": {"DC": "MD"},
    # County lines allowed per MARAC rules, but "Three and four county lines may
    # not be run simultaneously" — so at most 2 at once.
    "maxSimultaneousCounties": 2,
    # "Outside Tennessee stations work only Tennessee stations."
    "outStateWorksHomeStationsOnly": True,
    # First Sunday of September; 1700Z Sunday to 0300Z Monday. The home page
    # prints 2027's date.
    "schedule": [{"start": "2027-09-05T17:00:00Z", "end": "2027-09-06T03:00:00Z"}],
    "counties": [{"abbr": a, "name": n} for a, n in sorted(counties.items(), key=lambda kv: kv[1])],
    "notes": (
        "Rules from the Tennessee Contest Group's 'Tennessee QSO Party 2026 Rules' (the PDF on "
        "tnqp.org/rules/, banked as tnqp_rules_2026.txt), read in full against this definition "
        "2026-12-30; the 2027 edition is not posted. The 2027 date is the home page's, 'September "
        "5, 2027', the first Sunday of September, with the 2026 rules' hours, 1700z to 0300z. "
        "Counties generated from the sponsor's official abbreviation PDF via "
        "tnqp_counties.tsv — never hand-typed; note HARD=Hardeman vs HARN=Hardin, and the "
        "official list's own spellings 'Dekalb' and 'Van Buren' are preserved. 3 points per "
        "QSO in every mode. Multipliers accumulate PER BAND for both in-state and "
        "out-of-state entrants (95 counties per band out-of-state); Tennessee is never a "
        "state multiplier, DC counts as Maryland, and AK/HI count as states only, never "
        "DXCC. Out-of-state stations work only Tennessee stations. County lines allowed up "
        "to 2 counties at once (three- and four-county lines are forbidden). K4TCG pays 100 "
        "bonus points once per band and mode ('for each QSO (one per band/mode)'), and TN mobiles/rovers 500 per county with 10+ QSOs; bonuses "
        "are added after the multiplier. "
        "TN MOBILES AND ROVERS ALSO CLAIM A MULTIPLIER FOR EACH COUNTY THEY MAKE 10 QSOS "
        "FROM: 'Tennessee mobiles and rovers may claim one multiplier for any Tennessee "
        "county from which they complete at least 10 QSOs if they do not earn a multiplier "
        "for that county otherwise.' The app now counts it, alongside the 500-point bonus "
        "the same threshold pays. NOTE THE WORD 'ONE': this multiplier is counted ONCE for "
        "the log, while every other multiplier in this party accumulates PER BAND - so a "
        "mobile that works four bands from a county gets one activation multiplier, not "
        "four. And 'if they do not earn a multiplier for that county otherwise' is honoured "
        "on ANY band: work somebody in that county on any one band and the activation "
        "multiplier is forfeit. No power or category multiplier. All amateur "
        "bands are valid except 60, 30, 17 and 12 m — 1.25 m included since 2026-07-24, "
        "and 33 cm and 23 cm since 2026-12-02, each shipped when the app gained the band; "
        "the sponsor's rule itself never changed."
    ),
}

with open(OUT, "w", encoding="utf-8") as f:
    json.dump(tnqp, f, indent=2, ensure_ascii=False)
    f.write("\n")

print(f"tnqp.json: {len(counties)} counties")
print(f"  HARD={counties['HARD']}  HARN={counties['HARN']}  (the lookalike pair)")
