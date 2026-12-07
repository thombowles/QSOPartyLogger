#!/usr/bin/env python3
"""Generate Resources/Parties/sst.json — the K1USN Slow Speed Test.

Per CONSTITUTION.md Article 2 nothing here is recalled: every rule sentence
the party depends on is asserted against the banked sponsor text before the
file is written, so a drifted rules page cannot regenerate this party.

WHAT IS UNUSUAL HERE, so the next reader is not surprised:

1. THERE ARE NO DATES. The sponsor prints a standing formula ("Every Monday
   from 0000 UTC to 0100 UTC and every Friday from 2000 to 2100 UTC"), which
   ships as `weeklySessions` and no `schedule` (Article 19 as amended
   2026-12-07).

2. THE COUNTING SCOPE COMES FROM A PICTURE. The rules text says multipliers
   are "the sum of States, Provinces and DXCC Countries" and never says per
   band; the sample log inside the rules document does, row by row. The
   picture is banked (sst_sample_log_2026.png), its twelve rows are
   transcribed below, and this script re-derives the sponsor's 7 + 3
   multipliers and 120 points from them under a per-band count — and proves
   a once-per-contest count gives a different answer.

3. THE PROVINCE LIST IS THE SPONSOR'S, AND IT IS AN IMAGE TOO. The FAQ's
   Canadian table (sst_provinces_table_2026.png) has 14 rows: the usual
   thirteen with NL replaced by NF, plus LB for Labrador. The rows are
   transcribed below and tied to the FAQ's own sentence about NL.

4. ALASKA AND HAWAII ARE ACCEPTED AS SENT. The rules class KH6 and KL7 as
   DX; the stations send AK and HI (the N1MM call history file records 20
   and 24 of them that way, and none as DX). See sst_rules.md section 14.

Sources (all banked, all fetched 2026-12-07):

  sst_rules_2026.txt              k1usn.com/sst_rules.html (embedded document)
  sst_faq_2026.txt                k1usn.com/sst_faq.html (embedded document)
  sst_3830_guide_2026.txt         k1usn.com/sst_3830scores.html (embedded document)
  sst_sample_log_2026.png         image in the rules document
  sst_provinces_table_2026.png    image in the FAQ document
  weekly_tests_cabnames_2026.txt  contestcalendar.com/cabnames.php
  n1mm_weekly_tests_2026.txt      N1MM Logger+ notes - behaviour reference only

  See sst_rules.md.

Run:  python3 docs/research/gen_sst.py
Then: python3 docs/research/gen_callhistory.py && python3 docs/research/gen_caveats.py
"""

import json
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
PARTIES = os.path.join(HERE, "..", "..", "Resources", "Parties")


def read(name):
    with open(os.path.join(HERE, name), encoding="utf-8") as f:
        s = f.read()
    for a, b in [("’", "'"), ("‘", "'"), ("“", '"'), ("”", '"'),
                 ("–", "-"), ("—", "-"), (" ", " ")]:
        s = s.replace(a, b)
    return re.sub(r"\s+", " ", s)


rules = read("sst_rules_2026.txt")
faq = read("sst_faq_2026.txt")
guide = read("sst_3830_guide_2026.txt")
cabnames = read("weekly_tests_cabnames_2026.txt")
n1mm = read("n1mm_weekly_tests_2026.txt")

# ------------------------------------------------------------------ the rules
for quote in [
    "Every Monday from 0000 UTC to 0100 UTC and every Friday from 2000 to 2100 UTC",
    "160, 80, 40, 20, 15 and 10M",
    "The activity has an upper limit of 20 wpm",
    "Academy Single Op and Single Op ( QRP / Low / High) QRP: 5 watts, LP: 100 watts, HP: > 100 watts",
    "Call CQ SST or simply answer stations calling CQ SST.",
    "The exchange is your NAME and STATE for USA stations, NAME and PROVINCE for Canadian "
    "Stations and NAME and DX for DX Stations.",
    "For DX stations use DX, not the country prefix.",
    "1 point for each QSO regardless of QTH",
    "Multipliers are the sum of States, Provinces and DXCC Countries",
    "No DXCC credit for the USA lower 48 States or Canada QSO's just State or Province",
    "DXCC Multiplier for stations worked outside the USA lower 48 states and Canada",
    "Stations outside USA and Canada get credit for State/Province mult only, not the K or VE DX mult",
    "DX is anything outside the USA lower 48 States and Canada (KH6 Hawaii and KL7 Alaska are DX)",
    "Work each station once per band",
    "That's 12 points and a total of 10 multipliers. (6+1+3) The score is 12 x 10 = 120",
    "Score submittal to 3830 is due within 2 days of the contest.",
]:
    assert quote in rules, f"rules no longer print: {quote!r}"

for quote in [
    "a QSO with ON6PQ should be entered as ON6PQ Pat DX, not ON6PQ Pat ON",
    "That will result in a missed multiplier because NL is not in the table shown.",
    "For Newfoundland QSO's only the province abbreviation needs to be changed to NF.",
    "Do I need to send in a Cabrillo (.log) or .adif file to the K1USN Radio Club? NO.",
    "there may be special cases where the SST will move to the next day",
]:
    assert quote in faq, f"FAQ no longer prints: {quote!r}"

# The per-band count, in the sponsor's own words (the 3830 guide), beside the
# sample log that shows it.
assert "N1DC had 32 QSO's and 18 Mults on 40M, 22 QSO's and 15 Mults on 20M" in guide

# Cabrillo name: WA7BNM's registry (Article 1's exception - the sponsor takes
# no logs and prints no token). The same row carries the contest id the
# sponsor's own page links.
assert "K1USN Slow Speed Test | K1USNSST |" in cabnames and "ref=681" in cabnames
assert "CONTEST:" not in rules, "rules now print a Cabrillo header - drop the WA7BNM citation"

# The sponsor's own N1MM contest file counts DC; the rules say only "States".
assert "'DC' mult added" in n1mm

# ------------------------------------------------- the sample log, transcribed
# sst_sample_log_2026.png, columns: band, call, name, State/Prov/DX, the
# sponsor's Pfx column, and whether the row earns MULT 1 (state/province) or
# MULT 2 (DX). Twelve rows; the sponsor's totals are 12 / 7 / 3 and 120.
SAMPLE = [
    ("80m", "K1VUT", "Dave", "MA", "K", "sp"),
    ("80m", "N3QE", "Tim", "MD", "K", "sp"),
    ("80m", "VE3KI", "Rich", "ON", "VE", "sp"),
    ("80m", "DK9PY", "Armin", "DX", "DL", "dx"),
    ("40m", "K4BAI", "John", "GA", "K", "sp"),
    ("40m", "K1RV", "Pi", "MA", "K", "sp"),      # "worked 2nd time - new band"
    ("40m", "N1VH", "Marty", "MA", "K", None),   # "No MA Mult (MA worked before on 40M)"
    ("40m", "K9ZO", "Al", "IL", "K", "sp"),
    ("20m", "K1DJ", "Rich", "MA", "K", "sp"),    # "worked 3rd time - new band"
    ("20m", "DK9PY", "Armin", "DX", "DL", "dx"),  # "Germany worked 2nd time new band"
    ("20m", "F6HKA", "Bert", "DX", "F", "dx"),
    ("20m", "K1RV", "Pi", "MA", "K", None),      # "No MA Mult (MA worked before on 20M)"
]
assert len(SAMPLE) == 12


def multipliers(rows, per_band):
    seen, sp, dx = set(), 0, 0
    for band, _call, _name, loc, pfx, _ in rows:
        value = pfx if loc == "DX" else loc
        key = (band, value) if per_band else value
        if key in seen:
            continue
        seen.add(key)
        if loc == "DX":
            dx += 1
        else:
            sp += 1
    return sp, dx


assert multipliers(SAMPLE, per_band=True) == (7, 3), multipliers(SAMPLE, per_band=True)
assert 12 * (7 + 3) == 120
# The scope the text alone might suggest gives a different score - which is
# why the picture is the authority for it.
assert multipliers(SAMPLE, per_band=False) == (5, 2)
# And each row's printed mult mark agrees with the per-band derivation.
seen = set()
for band, _call, _name, loc, pfx, mark in SAMPLE:
    key = (band, pfx if loc == "DX" else loc)
    expected = None if key in seen else ("dx" if loc == "DX" else "sp")
    assert mark == expected, (band, _call, mark, expected)
    seen.add(key)

# --------------------------------------------- the province table, transcribed
# sst_provinces_table_2026.png, as printed: name (call area), abbreviation.
PROVINCE_TABLE = [
    ("Alberta (VE6)", "AB"),
    ("British Columbia (VE7)", "BC"),
    ("Labrador (VO2)", "LB"),
    ("Manitoba (VE4)", "MB"),
    ("New Brunswick (VE9)", "NB"),
    ("Newfoundland and Labrador (VO1/VO2)", "NF"),
    ("Nova Scotia (VE1)", "NS"),
    ("Northwest Territories (VE8)", "NT"),
    ("Nunavut (VY0)", "NU"),
    ("Ontario (VE3)", "ON"),
    ("Prince Edward Island (VY2)", "PE"),
    ("Quebec (VE2)", "QC"),
    ("Saskatchewan (VE5)", "SK"),
    ("Yukon Territories (VY1)", "YT"),
]
provinces = [abbr for _, abbr in PROVINCE_TABLE]
assert len(provinces) == 14 and len(set(provinces)) == 14
STANDARD_13 = {"AB", "BC", "MB", "NB", "NL", "NT", "NS", "NU", "ON", "PE", "QC", "SK", "YT"}
assert set(provinces) == (STANDARD_13 - {"NL"}) | {"NF", "LB"}
assert "NL" not in provinces, "the FAQ says NL is not in the table"

# ------------------------------------------------------------------ assembly
CAVEAT_AK_HI = (
    "LOG ALASKA AND HAWAII THE SAME WAY EVERY TIME - MIXING AK OR HI WITH DX ON ONE BAND "
    "COUNTS THE SAME PLACE TWICE. The rules class them as DX ('KH6 Hawaii and KL7 Alaska "
    "are DX'), counted as DXCC countries; on the air those stations send their state, and "
    "the N1MM call history file for this contest records AK for 20 calls and HI for 24, "
    "DX for none. This app accepts what was sent: AK or HI lands with the states, DX "
    "lands with the countries (named from the callsign). The score is the sum of the two "
    "columns, so the total is the sponsor's either way - one multiplier per band - unless "
    "one Alaskan is logged AK and another DX on the same band, which is two multipliers "
    "here and one for the sponsor."
)
CAVEAT_NF = (
    "NEWFOUNDLAND IS NF AND LABRADOR IS LB; NL IS REFUSED. The sponsor's own province "
    "table has 14 rows - the usual thirteen with NL replaced by NF, plus LB - and its FAQ "
    "says a station sending NL 'will result in a missed multiplier because NL is not in "
    "the table shown. For Newfoundland QSO's only the province abbreviation needs to be "
    "changed to NF.' This app refuses NL so the multiplier is not lost silently: type NF."
)
CAVEAT_SESSIONS = (
    "THE APP KNOWS THE STANDING SESSIONS ONLY - Monday 0000-0100Z and Friday 2000-2100Z. "
    "The sponsor moves or replaces one now and then and announces it on k1usn.com/sst.html "
    "alone: the FAQ names ARRL Sweepstakes, which runs past 0000Z Monday ('there may be "
    "special cases where the SST will move to the next day'), and on 2026-09-11 the annual "
    "Slow Speed Open took the Friday slot. Also not modelled: the 20 WPM ceiling (the "
    "keyer speed is yours to set) and the Academy Single Op class, which is a choice on "
    "the 3830 form with no Cabrillo field."
)

NOTES = (
    "Rules from the sponsor's own documents: 'K1USN SST Slow Speed Test RULES', the FAQ and "
    "the 3830 guide, published by the K1USN Radio Club and embedded in k1usn.com/"
    "sst_rules.html, sst_faq.html and sst_3830scores.html; fetched 2026-12-07 and read "
    "verbatim, with the two images they carry (the sample log and the province table). No "
    "revision marker is printed. NOT A STATE QSO PARTY: a one-hour CW practice contest, "
    "absent from the State QSO Party Challenge. A STANDING WEEKLY CONTEST, NO DATES: 'Every "
    "Monday from 0000 UTC to 0100 UTC and every Friday from 2000 to 2100 UTC' - shipped as "
    "weekly sessions, and each session is its own entry in the history because the sponsor "
    "takes a score per session. EXCHANGE IS NAME + LOCATION AND NOTHING ELSE - no RST, no "
    "serial: 'your NAME and STATE for USA stations, NAME and PROVINCE for Canadian Stations "
    "and NAME and DX for DX Stations ... For DX stations use DX, not the country prefix.' "
    "Every entrant sends the same shape, so there is no home region. CW ONLY, ONE POINT PER "
    "CONTACT ('1 point for each QSO regardless of QTH'), stations worked once per band. "
    "MULTIPLIERS ARE STATES + PROVINCES + DXCC COUNTRIES, COUNTED AGAIN ON EACH BAND, the "
    "same for every entrant ('applies to USA/Canada and all DX'). The per-band count is "
    "shown, not stated: the sponsor's sample log credits Massachusetts on 80, 40 and 20 m "
    "and Germany on 80 and 20 m, and reaches 12 contacts x (7 + 3) = 120; gen_sst.py "
    "replays its twelve rows. A DX multiplier is the DXCC country of the callsign behind "
    "the literal DX. DC counts with the states - the rules say only 'States', and the "
    "sponsor's own N1MM contest file notes \"'DC' mult added\". PROVINCES ARE THE SPONSOR'S "
    "14-TOKEN TABLE (AB BC LB MB NB NF NS NT NU ON PE QC SK YT). NO bonus stations, NO "
    "final-score multipliers; QRP (5 W), Low (100 W) and High are entry classes. Bands "
    "160/80/40/20/15/10 m. The default CQ is the sponsor's: 'Call CQ SST'. NO LOG IS "
    "SUBMITTED: scores go to 3830scores.com within 2 days, as QSOs and multipliers per "
    "band, which the score sidebar shows; the Cabrillo CONTEST header K1USNSST is the "
    "WA7BNM registry's (Article 1 exception - the sponsor prints no token) and the export "
    "is for your own records. Nothing may follow the last marked item below: the caveats "
    "pass (gen_caveats.py) copies each item's body from the notes, and a trailing "
    "paragraph would ride along into the last caveat's detail. "
    f"KNOWN LIMITATION 1: {CAVEAT_AK_HI} KNOWN LIMITATION 2: {CAVEAT_NF} "
    f"KNOWN LIMITATION 3: {CAVEAT_SESSIONS}"
)

RULE = {
    "classes": ["state", "province", "dx"],
    "homeStateCountsViaCounty": False,
    "countScope": "perBand",
    "dxCountsEntities": True,
}

party = {
    "schemaVersion": 1,
    "id": "sst",
    "name": "K1USN Slow Speed Test",
    "cabrilloContest": "K1USNSST",
    "homeState": "NA",
    "countyAbbrLength": 2,
    "validBands": ["160m", "80m", "40m", "20m", "15m", "10m"],
    "points": {"phone": 1, "cw": 1, "digital": 1},
    "dupeScope": "bandMode",
    # One rule for every entrant - the sponsor says "applies to USA/Canada
    # and all DX" - so the two sides are the same sentence, not a copy made
    # for convenience (Article 16).
    "multipliers": {"inState": dict(RULE), "outState": dict(RULE)},
    "bonuses": [],
    "dxStyle": "token",
    "allowedModes": ["cw"],
    "maxSimultaneousCounties": 1,
    "hasHomeRegion": False,
    "exchangeIncludesRST": False,
    "exchangeIncludesName": True,
    "provinces": provinces,
    "cqLabel": "SST",
    "weeklySessions": [
        {"weekday": "monday", "startUTC": "0000", "minutes": 60},
        {"weekday": "friday", "startUTC": "2000", "minutes": 60},
    ],
    "counties": [],
    "notes": NOTES,
    "caveats": [
        {
            "kind": "scoreAffecting",
            "summary": "Log Alaska and Hawaii the same way every time - mixing AK or HI "
                       "with DX on one band counts the same place twice.",
            "detail": CAVEAT_AK_HI,
        },
        {
            "kind": "cosmetic",
            "summary": "Newfoundland is NF and Labrador is LB, from the sponsor's own "
                       "table; NL is refused so the multiplier is not lost silently.",
            "detail": CAVEAT_NF,
        },
        {
            "kind": "cosmetic",
            "summary": "Only the standing Monday and Friday sessions are known - the "
                       "sponsor announces moved sessions on its page. The 20 WPM limit "
                       "is yours to keep.",
            "detail": CAVEAT_SESSIONS,
        },
    ],
}

for caveat in party["caveats"]:
    assert caveat["detail"] in party["notes"], "caveat detail not in notes"
assert party["notes"].count("KNOWN LIMITATION") == 3
assert "OPEN QUESTION" not in party["notes"]
assert "verified: partial" not in party["notes"].lower(), \
    "SST is fully verified - the marker must not appear"

path = os.path.join(PARTIES, "sst.json")
with open(path, "w", encoding="utf-8") as f:
    json.dump(party, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(f"wrote {path}: {len(provinces)} provinces, {len(party['weeklySessions'])} weekly sessions")
print("OK: rules, FAQ and 3830 guide quotes present; sample log replays to 7 + 3 "
      "multipliers and 120 points per band.")
