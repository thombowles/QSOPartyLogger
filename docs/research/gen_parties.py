#!/usr/bin/env python3
"""Generate ksqp.json and tqp.json from the official source files.

Sources (downloaded from official sites 2026-07-23):
  KSQP-Mults.txt      — pdftotext of https://www.ksqsoparty.org/info/KSQP-Mults-P.pdf
  TX_county_abbrevs.txt — from https://www.txqp.net/tqp_resource/planning/txcounty.zip
"""
import json
import re
import sys

OUT_DIR = "/Users/tom/AppDev/Apple/QSOPartyLogger/Resources/Parties"

# --- Kansas: parse "ABB - Name" pairs anywhere in the text; dict dedupes the
# "watch out for similar abbreviations" sidebar repeats. En-dash tolerated (WYA).
ks_text = open("KSQP-Mults.txt").read()
ks = {}
for m in re.finditer(r"\b([A-Z]{3})\s*[-–]\s*([A-Z][a-zA-Z]+)", ks_text):
    abbr, name = m.group(1), m.group(2)
    if abbr in ks and ks[abbr] != name:
        sys.exit(f"KSQP conflict: {abbr} -> {ks[abbr]} vs {name}")
    ks[abbr] = name
assert len(ks) == 105, f"expected 105 KS counties, got {len(ks)}"
assert len(set(ks.values())) == 105, "KS county names not unique"

# --- Texas: "Name          ABBR" lines; names may contain spaces (Deaf Smith).
tx = {}
for line in open("TX_county_abbrevs.txt"):
    line = line.rstrip()
    m = re.match(r"^([A-Za-z][A-Za-z .']*?)\s+([A-Z]{2,4})$", line)
    if m:
        name, abbr = m.group(1).strip(), m.group(2)
        if abbr in tx and tx[abbr] != name:
            sys.exit(f"TQP conflict: {abbr} -> {tx[abbr]} vs {name}")
        tx[abbr] = name
assert len(tx) == 254, f"expected 254 TX counties, got {len(tx)}"
assert len(set(tx.values())) == 254, "TX county names not unique"

def counties(d):
    return [{"abbr": a, "name": n} for a, n in sorted(d.items(), key=lambda kv: kv[1])]

ksqp = {
    "schemaVersion": 1,
    "id": "ksqp",
    "name": "Kansas QSO Party",
    "cabrilloContest": "KS-QSO-PARTY",
    "homeState": "KS",
    "countyAbbrLength": 3,
    "validBands": ["80m", "40m", "20m", "15m", "10m", "6m"],
    "points": {"phone": 2, "cw": 3, "digital": 3},
    "dupeScope": "bandMode",
    # Miscellaneous rule 16 (ksqp_rules_2026.txt): "Don’t include FT4/8
    # contacts in your regular KSQP log." They belong to the FT4/8 category,
    # with a separate log and count-only scoring, which is not modelled. RTTY
    # stays ("complete non-duplicate CW or RTTY contacts are worth 3 points"),
    # and so does PSK31, which the rules never name. Added 2026-12-02.
    "excludedModes": ["FT8", "FT4"],
    # "Don’t include FT4/8 contacts in your regular KSQP log", so the Cabrillo
    # file leaves them out; the ADIF keeps them. Added 2026-12-02.
    "cabrilloOmitsExcludedModes": True,
    "multipliers": {
        "inState": {
            "classes": ["state", "province", "dx"],
            "homeStateCountsViaCounty": True,
            "countScope": "once",
        },
        "outState": {
            "classes": ["county"],
            "homeStateCountsViaCounty": False,
            "countScope": "once",
        },
    },
    "bonuses": [
        {"type": "workStation", "call": "KS0KS", "points": 100}
    ],
    "oneByOne": {
        "words": ["KANSAS", "QSOPARTY", "SUNFLOWER", "YELLOWBRICKROAD"],
        "wildcard": "KS0KS",
    },
    "schedule": [
        {"start": "2026-08-29T14:00:00Z", "end": "2026-08-30T02:00:00Z"},
        {"start": "2026-08-30T14:00:00Z", "end": "2026-08-30T20:00:00Z"},
    ],
    "counties": counties(ks),
    # The rules' OBJECT, b6c98a4 (2026-07-25); see ksqp_out_of_state_credit.md.
    "outStateWorksHomeStationsOnly": True,
    "notes": (
        "Verified against official 2026 rules (ksqsoparty.org, fetched 2026-07-23). "
        "Counties from official KSQP-Mults PDF. Out-of-state entrants work Kansas "
        "stations only, per the rules OBJECT (2026 rules PDF, fetched 2026-07-25). "
        "FT8 AND FT4 ARE KEPT OUT OF THE REGULAR LOG, AND THIS APP BARS THEM: "
        "'Don’t include FT4/8 contacts in your regular KSQP log.' RTTY stays - "
        "'complete non-duplicate CW or RTTY contacts are worth 3 points' - and so does "
        "PSK31, which the rules never name. The mode pickers leave FT8 and FT4 out, "
        "typing either is refused, and the radio bar warns while the next contact "
        "would be logged in one of them. A contact logged in either anyway earns no "
        "points and no multiplier, and the Cabrillo export leaves it out, as the "
        "sponsor asks, while the ADIF export keeps it. Re-read 2026-12-02: the 2026 "
        "rules PDF (Last-Modified 2026-07-18) extracts to the banked text unchanged, "
        "and no 2027 edition is posted. "
        # The marked item stays last: a KNOWN LIMITATION runs to the next marker
        # or the end of the notes (extract_caveats.items), and gen_caveats copies
        # it as the detail of KSQP's one cosmetic caveat. Moved here 2026-12-02.
        "KNOWN LIMITATION 1 - THE FT4/8 CATEGORY IS A WHOLE SECOND ENTRY: FT4/8 "
        "Single-Op has its own exchange, its own log, its own dupe rule and its own "
        "score. 'Only one entry per call sign is allowed plus one FT4/8 entry'; its "
        "contacts 'Log grid square' and go in 'a separate log (text file, ADIF or "
        "Cabrillo format) named YOURCALL_FT.LOG', where 'The same station may be "
        "worked once on FT4 and once on FT8 per band/county', and it is scored by "
        "'counting non-duplicate contacts (no multipliers)'. The "
        "schema describes one contest per party, so a second entry with its own "
        "scoring has no representation; FT4/8 entrants are out of scope, which the "
        "rules make a supported way to enter rather than a defect."
    ),
}

tqp = {
    "schemaVersion": 1,
    "id": "tqp",
    "name": "Texas QSO Party",
    "cabrilloContest": "TX-QSO-PARTY",
    "homeState": "TX",
    "countyAbbrLength": 4,
    # "Operation on all Amateur bands is permitted, except on 60 meters, 30
    # meters, 17 meters and 12 meters." (tqp_operating_rules.txt, 2026-07-25;
    # word for word on the rebuilt Rules page, tqp_rules_2026.txt, 2026-12-02).
    # Every band the app has but those four: 1.25 m to 23 cm joined 2026-12-02.
    "validBands": ["160m", "80m", "40m", "20m", "15m", "10m", "6m", "2m",
                   "1.25m", "70cm", "33cm", "23cm"],
    "points": {"phone": 2, "cw": 3, "digital": 3},
    "dupeScope": "bandMode",
    "multipliers": {
        "inState": {
            "classes": ["state", "county", "province", "dx"],
            # The sponsor counts DXCC entities individually -- see the
            # multiplier quote in the notes. Resolved against the ARRL
            # DXCC List (Resources/DXCC, generated by gen_dxcc.py).
            "dxCountsEntities": True,
            "homeStateCountsViaCounty": False,
            "countScope": "once",
        },
        "outState": {
            "classes": ["county"],
            "homeStateCountsViaCounty": False,
            "countScope": "once",
        },
    },
    "bonuses": [
        {"type": "mobileCountyCount", "per": 5, "points": 500}
    ],
    "schedule": [
        {"start": "2026-09-19T14:00:00Z", "end": "2026-09-20T02:00:00Z"},
        {"start": "2026-09-20T14:00:00Z", "end": "2026-09-20T20:00:00Z"},
    ],
    "counties": counties(tx),
    # Added to tqp.json directly in e7655bc (2026-07-25); see
    # tqp_out_of_state_credit.md. Mirrored here so this block matches the file.
    "outStateWorksHomeStationsOnly": True,
    "notes": "verified: partial — out-of-state entrants earn credit only for Texas contacts (operating rules, QSO points, fetched 2026-07-25); points/mults/bonus from txqp.net rules; counties from official txcounty.zip (2014 file, fetched 2026-07-23). Bands: 'Operation on all Amateur bands is permitted, except on 60 meters, 30 meters, 17 meters and 12 meters.' That sentence is in the 2026-07-25 capture and, word for word, on the sponsor's rebuilt Rules page (txqp.net/?page_id=23, last modified 2026-09-17, banked as tqp_rules_2026.txt on 2026-12-02), so every band the app has but those four: 1.25 m, 70 cm, 33 cm and 23 cm included since 2026-12-02. Confirm the current-year rules before submitting.",
}

for obj, fname in [(ksqp, "ksqp.json"), (tqp, "tqp.json")]:
    with open(f"{OUT_DIR}/{fname}", "w") as f:
        json.dump(obj, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(f"{fname}: {len(obj['counties'])} counties")

# --- Alabama: official page renders "Name / ABBR / Name" triplets.
al_lines = [l.strip() for l in open("research/alqp_counties_text.txt") if l.strip()]
al = {}
for i in range(len(al_lines) - 2):
    name, abbr, name2 = al_lines[i], al_lines[i + 1], al_lines[i + 2]
    if name == name2 and abbr.isupper() and 3 <= len(abbr) <= 4 and abbr.isalpha() and name[0].isupper() and not name.isupper():
        if abbr in al and al[abbr] != name:
            sys.exit(f"ALQP conflict: {abbr} -> {al[abbr]} vs {name}")
        al[abbr] = name
assert len(al) == 67, f"expected 67 AL counties, got {len(al)}: {sorted(al)}"
assert len(set(al.values())) == 67, "AL county names not unique"

alqp = {
    "schemaVersion": 1,
    "id": "alqp",
    "name": "Alabama QSO Party",
    "cabrilloContest": "AL-QSO-PARTY",
    "homeState": "AL",
    "countyAbbrLength": 4,
    "validBands": ["80m", "40m", "20m", "15m", "10m"],
    "points": {"phone": 2, "cw": 2, "digital": 0},
    "dupeScope": "bandMode",
    "multipliers": {
        "inState": {
            "classes": ["county", "state", "province", "dx"],
            # The sponsor counts DXCC entities individually -- see the
            # multiplier quote in the notes. Resolved against the ARRL
            # DXCC List (Resources/DXCC, generated by gen_dxcc.py).
            "dxCountsEntities": True,
            "homeStateCountsViaCounty": True,
            "countScope": "perMode",
        },
        "outState": {
            "classes": ["county"],
            "homeStateCountsViaCounty": False,
            "countScope": "perMode",
        },
    },
    "bonuses": [],
    "dxStyle": "prefix",
    "allowedModes": ["phone", "cw"],
    "maxSimultaneousCounties": 1,
    "stateAliases": {"DC": "MD"},
    "schedule": [
        {"start": "2026-07-25T15:00:00Z", "end": "2026-07-26T03:00:00Z"}
    ],
    "counties": counties(al),
    "notes": "Verified against official 2026 AQP rules (alabamacontestgroup.org, fetched 2026-07-23). Counties from official County Map and Counties page. County-line sitting is NOT permitted (rules Misc a). Mults count once per mode; DC counts as Maryland; DX mults are country prefixes.",
}

with open(f"{OUT_DIR}/alqp.json", "w") as f:
    json.dump(alqp, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(f"alqp.json: {len(alqp['counties'])} counties")
