#!/usr/bin/env python3
"""Generate Resources/Contests/cqwpxrtty.json - the CQ WPX RTTY Contest.

Sources, banked beside this script in cqwpxrtty_rules_2027.txt (read 2026-12-22):
  [1] the rules page, still the 2026 edition on that date
  [2] the home page, which prints the 2027 dates
  [3] the Cabrillo page: header values and the QSO template
  [4] the log page: the one accepted contest name

Every rule sentence this file relies on is asserted against the banked text
before the JSON is written, so a new revision that changes one stops the
generator rather than shipping a stale rule. There is no token list: the
multiplier is the worked callsign's own prefix.

WHAT IS UNUSUAL HERE, so the next reader is not surprised:

1. ONE SIDE. Everyone sends a report and a serial number, everyone works
   everyone, and nobody's own location is in the exchange. Points depend on
   where the two stations are, read from the two callsigns through cty.

2. POINTS ARE A TABLE OF THREE RELATIONS AND TWO BAND GROUPS. The last two
   rules - the same country - carry no relation, so a callsign cty does not
   know pays the least the table has rather than the most.

3. NOT THE SSB/CW TABLE. "Different-country contacts within any continent (not
   just North America) get 2 or 4 points" and "Same-country contacts get 2
   points on the low bands": the home page says both differ from WPX SSB/CW.

4. PREFIXES ONCE. "Each PREFIX is counted only once regardless of the band".

5. ONE TRANSMITTER. The multi-transmitter categories number each band
   separately, which the app cannot, so they are not offered.

The whole file is written. Run from anywhere:

    python3 docs/research/gen_cqwpxrtty.py

Research write-up: cqwpxrtty_rules.md.
"""

import datetime
import json
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "Resources", "Contests", "cqwpxrtty.json")
FETCHED = "2026-12-22"
YEAR = 2027


def flat(text):
    """One line, plain quotes and dashes, single spaces - for sentence checks."""
    for a, b in (("‘", "'"), ("’", "'"), ("“", '"'), ("”", '"'),
                 ("–", "-"), ("—", "-"), ("\xa0", " ")):
        text = text.replace(a, b)
    return re.sub(r"\s+", " ", text)


def bank(name):
    with open(os.path.join(HERE, name), encoding="utf-8") as f:
        return flat(f.read())


RULES = bank("cqwpxrtty_rules_2027.txt")
WPX = bank("cqwpx_rules_2026.txt")
REGISTRY = bank("cabrillo_v3_spec_2025.txt")


def sponsor(sentence):
    """A sentence of the banked sources, returned as written here once found there."""
    assert flat(sentence) in RULES, f"not in the banked rules: {sentence}"
    return sentence


# --- The sponsor's sentences this file is built on ---------------------------

sponsor("The 2026 CQ World-Wide WPX RTTY Contest February 14-15, 2026 Starts: 0000 UTC Saturday Ends: 2359 UTC Sunday")
S_HOME_DATES = sponsor("2027 CQ WPX RTTY Contest February 13 - 14, 2027 Starts: 0000 GMT Saturday Ends: 2359 GMT Sunday")
S_FORMULA = sponsor("Contest is always second full weekend of February.")
sponsor("2028: February 12 - 13 2029: February 10 - 11")
S_SINGLE_TIME = sponsor(
    "Single Operator stations may operate 30 of the 48 hours - off times must be a minimum of 60 minutes during "
    "which no QSO is logged.")
S_MULTI_TIME = sponsor("Multi-operator stations may operate the full 48 hours.")
S_BANDS = sponsor("Only the 3.5, 7, 14, 21, and 28 MHz bands may be used.")
S_EXCHANGE = sponsor("RST report plus a progressive contact serial number starting with 001 for the first contact.")
S_PER_BAND = sponsor(
    "Multi-Two, Multi-Unlimited and Multi-Distributed entrants use separate serial number sequences on each band.")
S_SCORE = sponsor(
    "The final score is the result of the total QSO points multiplied by the number of different prefixes worked.")
S_DUPES = sponsor("A station may be worked once on each band for QSO point credit:")
S_DIFFERENT = sponsor(
    "Contacts between stations on different continents are worth three (3) points on 28, 21, and 14 MHz and six (6) "
    "points on 7 and 3.5 MHz.")
S_CONTINENT = sponsor(
    "Contacts between stations on the same continent, but different countries, are worth two (2) points on 28, 21, "
    "and 14 MHz and four (4) points on 7 and 3.5 MHz.")
S_COUNTRY = sponsor(
    "Contacts between stations in the same country are worth 1 point on 28, 21, and 14 MHz and two (2) points on 7 "
    "and 3.5 MHz.")
S_ONCE = sponsor(
    "Each PREFIX is counted only once regardless of the band or number of times the same prefix is worked.")
S_PREFIX = sponsor(
    "A PREFIX is the letter/numeral combination which forms the first part of the amateur call. Examples: N8, W8, "
    "WD8, HG1, HG19, KC2, OE2, OE25, LY1000, etc.")
S_PORTABLE = sponsor("Example: PA/N8BJQ would become PA0.")
S_NO_NUMBER = sponsor("Example: XEFTJW would count as XE0.")
S_SUFFIXES = sponsor(
    "Maritime mobile, mobile, /A, /E, /J, /P, or other license class identifiers do not count as prefixes.")
S_ASSISTED = sponsor(
    "Use of QSO alerting assistance is permitted in all categories with the exception of the Single Operator Classic "
    "Overlay.")
S_QRP = sponsor("Single Operator QRP (All Band or Single Band): Total output power must not exceed 5 watts.")
S_OVERLAY = sponsor(
    "Any Single Operator entrant may ALSO enter one of the categories shown below by adding the appropriate "
    "CATEGORY-OVERLAY line in the Cabrillo log file header.")
for word in ("(TB-WIRES)", "(ROOKIE)", "(CLASSIC)", "(YOUTH)"):
    sponsor(word)
S_CLASSIC = sponsor(
    "If the log shows more than 24 hours of operation, only the first 24 hours will be counted for the overlay score.")
S_MULTI_ONE = sponsor("Use a single serial number sequence for the entire log.")
S_CHANGES = sponsor("A maximum of ten (10) band changes may be made in any clock hour (00 through 59 minutes).")
S_MODE = sponsor("Only RTTY (45.45 Baud, 170 Hz) is permitted.")
S_SINGLE_BAND = sponsor(
    "Only contacts made on the band specified in the Cabrillo header will be considered for scoring purposes.")
S_LOCATION = sponsor("U.S. stations must indicate the station location in the CABRILLO header (e.g., LOCATION: OH).")
S_DEADLINE = sponsor("All entries must be submitted WITHIN 48 HOURS after the end of the contest")
S_REMOVED = sponsor("Contacts with an incorrectly received exchange are removed with no additional penalty.")
sponsor("Duplicate contacts are removed with no additional penalty.")
S_DIFFERENCES = sponsor("Different-country contacts within any continent (not just North America) get 2 or 4 points")
sponsor("- Same-country contacts get 2 points on the low bands")
sponsor("No 1.8 MHz operation Single-Op 30-hour limit (vs. 36)")
S_BOTH_SERIALS = sponsor("All logs, including Multi-Op, must include both sent and received serial numbers.")

# --- The prefix rule is WPX's own, which WPXPrefix.swift was written from -----

rule = RULES[RULES.index("1. A PREFIX is the letter/numeral"):RULES.index(" 2. Special event, commemorative")]
squeeze = lambda s: re.sub(r"[^a-z0-9]", "", s.lower().replace("ø", "0"))
assert squeeze(rule) in squeeze(WPX), "V.C.1 no longer matches the banked WPX SSB/CW prefix rule"

# --- Cabrillo -----------------------------------------------------------------

CABRILLO_CONTEST = "CQ-WPX-RTTY"
S_NAME = sponsor("The contest name in the log is CONTEST: CQ-WPX-RTTY This is the only name that is accepted.")
assert "CQ-WPX-RTTY" in REGISTRY
BANDS = ["ALL", "80M", "40M", "20M", "15M", "10M"]
sponsor("CATEGORY-BAND: " + " ".join(BANDS))
sponsor("CATEGORY-ASSISTED: ASSISTED NON-ASSISTED")
sponsor("CATEGORY-OPERATOR: SINGLE-OP MULTI-OP CHECKLOG")
sponsor("CATEGORY-POWER: HIGH LOW CATEGORY-STATION: FIXED")
sponsor("CATEGORY-MODE: RTTY CATEGORY-OPERATOR:")
S_SECTION = sponsor("ARRL/RAC section for US/VE, otherwise DX [required for US, optional for others]")
sponsor("QSO: 7044 RY 2009-02-14 0002 NP3U 599 1 VE1SK 599 001 0")
sponsor("QSO: 28000 RY 2002-02-10 2126 LU/N5KO 599 0001 KA4RRU 599 0530")

# --- The dates: the formula, and the page that prints them --------------------


def second_full_weekend(year):
    """The second Saturday in February whose Sunday is in February too."""
    day = datetime.date(year, 2, 1)
    while day.weekday() != 5:
        day += datetime.timedelta(days=1)
    return day + datetime.timedelta(days=7)


for year, day in ((2026, 14), (2027, 13), (2028, 12), (2029, 10)):
    assert second_full_weekend(year) == datetime.date(year, 2, day), year   # all four are printed by the sponsor
saturday = second_full_weekend(YEAR)
sunday = saturday + datetime.timedelta(days=1)
assert f"February {saturday.day} - {sunday.day}, {YEAR}" in S_HOME_DATES
# "Ends: 2359 GMT Sunday" is the whole of that minute: the window ends at
# 0000 UTC Monday, exclusive (the app's schedule convention).
START = f"{saturday.isoformat()}T00:00:00Z"
END = f"{(sunday + datetime.timedelta(days=1)).isoformat()}T00:00:00Z"
assert (datetime.datetime.fromisoformat(END[:-1]) - datetime.datetime.fromisoformat(START[:-1])
        == datetime.timedelta(hours=48)), "PERIOD OF OPERATION: 48 hours"

# --- Notes --------------------------------------------------------------------

HEAD = (
    f"verified: partial - CQ WPX RTTY Contest, {YEAR} running: 0000 UTC Saturday {saturday.day} February through "
    f"2359 UTC Sunday {sunday.day} February {YEAR}. Rules: https://cqwpxrtty.com/rules.htm, the 2026 edition; dates: "
    f"https://cqwpxrtty.com/ ('{S_FORMULA}'); log format: https://cqwpxrtty.com/cabrillo.htm and /logs.htm; all "
    f"fetched {FETCHED}. Cabrillo CONTEST: CQ-WPX-RTTY, which the log page calls the only name accepted. Research: "
    "docs/research/cqwpxrtty_rules.md; raw sources: docs/research/cqwpxrtty_rules_2027.txt."
)

MODELLED = (
    f"AS MODELLED: 80, 40, 20, 15 and 10 m ('{S_BANDS}'), RTTY only ('{S_MODE}'): a row in any other mode is an "
    f"invalid-mode row. Exchange, from everyone: '{S_EXCHANGE}' A station counts once per band ('{S_DUPES}'). "
    f"Points: '{S_DIFFERENT}' '{S_CONTINENT}' '{S_COUNTRY}' Multipliers are prefixes, once for the log ('{S_ONCE}'), "
    f"read from the worked callsign ('{S_PREFIX}' '{S_PORTABLE}' '{S_NO_NUMBER}' '{S_SUFFIXES}'). Score = QSO points "
    f"x prefixes. '{S_SINGLE_TIME}' Contacts past 30 hours stay in the log and earn nothing. '{S_MULTI_TIME}' Logs "
    f"are due within 48 hours of the end ('{S_DEADLINE}')."
)

OPEN_1 = (
    "OPEN QUESTION 1: The rules read are the 2026 edition. On "
    f"{FETCHED} the sponsor's home page gives the {YEAR} dates and its rules page is still headed 'The 2026 CQ "
    f"World-Wide WPX RTTY Contest'. Read the rules page again before the {YEAR} running."
)
OPEN_2 = (
    "OPEN QUESTION 2: What a country is. Points turn on 'the same country' and 'different countries', and the rules "
    "define neither. The app reads both callsigns through cty.dat, which lists a few Worked All Europe countries "
    "(Sicily, for one) apart from their DXCC entity: for an entrant in Europe they are different countries here. A "
    "station outside Europe is not affected. A /MM is read by its callsign, and a callsign cty.dat does not know "
    "pays the same-country points, the least there are."
)
OPEN_3 = (
    f"OPEN QUESTION 3: QRP in the Cabrillo header. The rules have the category ('{S_QRP}') and the sponsor's Cabrillo "
    "page lists only HIGH and LOW for CATEGORY-POWER. The app writes QRP, the Cabrillo specification's own word."
)
LIMIT_1 = (
    "KNOWN LIMITATION 1: A contact whose received serial number was not logged still scores. "
    f"'{S_BOTH_SERIALS}' and '{S_REMOVED}' The app never requires a received serial number, in any contest, so a row "
    "with the number left empty earns its points and its prefix here, and the claimed score can run higher than the "
    "sponsor's. Copy the number on every contact."
)
LIMIT_2 = (
    "KNOWN LIMITATION 2: A single-band entry's score counts every band. "
    f"'{S_SINGLE_BAND}' With a single band chosen in Contest Setup the Cabrillo header names it and the log keeps "
    "every contact, as the rules ask, but the score shown, and the CLAIMED-SCORE: line, include contacts on the "
    "other bands. An all-band entry is not affected."
)
LIMIT_3 = (
    "KNOWN LIMITATION 3: One transmitter only. "
    f"'{S_PER_BAND}' The app runs one number sequence for the whole log, so Contest Setup offers the single-operator "
    f"categories and Multi-One ('{S_MULTI_ONE}') and not the others. Multi-One's limit is not counted: '{S_CHANGES}'"
)
LIMIT_4 = (
    "KNOWN LIMITATION 4: The Classic overlay's own score is not shown. "
    f"'{S_CLASSIC}' The app writes the CATEGORY-OVERLAY: line and scores the 30-hour entry; the sponsor works out "
    "the overlay score. Nor does it check the overlay's other terms: no alerting assistance, one radio. Rookie and "
    "Youth entrants put a date in SOAPBOX:, which the app leaves blank: add it to the file."
)
sponsor("The date the operator was first licensed must be indicated in the SOAPBOX field.")
sponsor("Indicate the birth date in the SOAPBOX field.")
LIMIT_5 = (
    "KNOWN LIMITATION 5: The Cabrillo LOCATION: line is the ARRL/RAC section entered in Contest Setup, which is not "
    f"part of the exchange. '{S_LOCATION}' The Cabrillo page: '{S_SECTION}'. A log whose Setup was never given a "
    "section says DX."
)

NOTES = " ".join([HEAD, MODELLED, "OPEN QUESTIONS:", OPEN_1, OPEN_2, OPEN_3,
                  "KNOWN LIMITATIONS:", LIMIT_1, LIMIT_2, LIMIT_3, LIMIT_4, LIMIT_5])

# Typed caveats (Article 3), most severe first. `summary` is authored;
# `detail` is the prose above, the same string object - never retyped.
CAVEATS = [
    {"kind": "scoreAffecting",
     "summary": "A contact logged without its serial number still scores; the sponsor removes it",
     "detail": LIMIT_1},
    {"kind": "scoreAffecting",
     "summary": "Single-band entries: the score shown counts every band; the sponsor counts only yours",
     "detail": LIMIT_2},
    {"kind": "ruleInference",
     "summary": "Countries are read from callsigns through cty.dat; the rules do not define one",
     "detail": OPEN_2},
    {"kind": "ruleInference",
     "summary": "QRP is written as CATEGORY-POWER: QRP, which the sponsor's Cabrillo page does not list",
     "detail": OPEN_3},
    {"kind": "provenance",
     "summary": "Built from the 2026 rules; the 2027 text was not yet published on 2026-12-22",
     "detail": OPEN_1},
    {"kind": "cosmetic",
     "summary": "Multi-Two, Multi-Unlimited and Distributed are not offered; Multi-One band changes are not counted",
     "detail": LIMIT_3},
    {"kind": "cosmetic",
     "summary": "The Classic overlay's separate 24-hour score is not shown",
     "detail": LIMIT_4},
    {"kind": "cosmetic",
     "summary": "Cabrillo LOCATION: is the ARRL/RAC section you give Contest Setup; with none given it says DX",
     "detail": LIMIT_5},
]
for c in CAVEATS:
    assert c["detail"] in NOTES
    assert len(c["summary"]) < 160
assert len({c["detail"] for c in CAVEATS}) == len(CAVEATS)
assert NOTES.count("OPEN QUESTION") == 4 and NOTES.count("KNOWN LIMITATION") == 6   # each heading and its items
assert NOTES.endswith(LIMIT_5), "something follows the last marked item"
ORDER = ["exportBlocking", "scoreAffecting", "ruleInference", "provenance", "cosmetic"]
assert [c["kind"] for c in CAVEATS] == sorted((c["kind"] for c in CAVEATS), key=ORDER.index)

# --- The contest --------------------------------------------------------------

EVERYONE = {"kind": "always"}
LOW_BANDS = ["80m", "40m"]
contest = {
    "schemaVersion": 2,
    "id": "cqwpxrtty",
    "name": "CQ WPX RTTY Contest",
    "family": "dx",
    "sponsor": "CQ WPX RTTY Contest Committee",
    "notes": NOTES,
    "caveats": CAVEATS,
    "schedule": [{"start": START, "end": END}],
    "bands": ["80m", "40m", "20m", "15m", "10m"],
    "modeClasses": ["digital"],
    "allowedRawModes": ["RTTY"],
    "sides": [{"id": "all", "label": "Everyone", "predicate": EVERYONE, "workedPredicate": EVERYONE}],
    "exchange": [
        {"id": "rst", "kind": "rst", "sentBy": {"all": {}}, "cabrilloWidth": 3},
        # "a progressive contact serial number": the log's own count, never offered.
        {"id": "serial", "kind": "serial", "label": "Nr", "sentBy": {"all": {}},
         "fixed": False, "required": True, "cabrilloWidth": 6},
    ],
    "multipliers": [
        {"id": "prefix", "term": "prefix", "termPlural": "prefixes",
         "resolvers": [{"kind": "wpxPrefix"}], "counting": {"all": "once"}, "layout": "workedOnly"},
    ],
    # First match pays. The same-country pair comes last, without a relation:
    # see note 2 at the top.
    "points": [
        {"when": [{"relation": "differentContinent", "band": LOW_BANDS}], "points": 6},
        {"when": [{"relation": "differentContinent"}], "points": 3},
        {"when": [{"relation": "sameContinent", "band": LOW_BANDS}], "points": 4},
        {"when": [{"relation": "sameContinent"}], "points": 2},
        {"when": [{"band": LOW_BANDS}], "points": 2},
        {"points": 1},
    ],
    "dupe": {"scope": "band", "locationSensitive": False},
    "operatingTime": {"maxMinutes": 30 * 60, "minOffMinutes": 60, "appliesTo": {"operator": "SINGLE-OP"}},
    "categories": {
        "operator": ["SINGLE-OP", "MULTI-OP", "CHECKLOG"],
        "assisted": ["NON-ASSISTED", "ASSISTED"],
        "power": ["HIGH", "LOW", "QRP"],
        "band": BANDS,
        "mode": ["RTTY"],
        "transmitter": ["ONE"],
        "station": ["FIXED"],
        "overlay": ["TB-WIRES", "ROOKIE", "CLASSIC", "YOUTH"],
    },
    "cabrillo": {"contest": CABRILLO_CONTEST, "location": "section", "transmitterColumn": True,
                 "categoryMode": "RTTY"},
}

with open(OUT, "w", encoding="utf-8") as f:
    json.dump(contest, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(f"wrote {os.path.normpath(OUT)}: {START} to {END}; notes {len(NOTES)} characters, {len(CAVEATS)} caveats")
