#!/usr/bin/env python3
"""Generate Resources/Contests/tspota.json - Texas State Parks on the Air.

Sources, banked beside this script (read 2026-12-22, Texas time):
  tspota_rules_2027.txt
    [1] the rules document, "Last modified: 2025-04-24", printing the 2026 weekend
    [2] the home page, which prints the 2027 weekend
    [3] the about page: which weekend of April it is
    [4] the FAQ: what the log uploader reads
  tspota_parks.tsv - the sponsor's park directory, 80 parks

Every rule sentence this file relies on is asserted against the banked text
before the JSON is written, so a new revision that changes one stops the
generator rather than shipping a stale rule. The parks are read from the
banked directory with a hard count, never typed here.

WHAT IS UNUSUAL HERE, so the next reader is not surprised:

1. PARKS, NOT AN EXCHANGE. The multiplier is the park, which is the P2P park
   field of a POTA row, so the file declares `parks` and its multiplier
   classes have no resolvers.

2. POWER IS ADDED. "total QSO points X (power multiplier + Texas State Parks
   worked multiplier + Texas State Parks activated multiplier) + bonus points":
   one sum in the brackets, not a product. `scoreFactors.powerAddend`.

3. ONE SIDE. A hunter and an activator differ only in having a park of their
   own: a contact counts when a Texas state park is at either end.

4. NO CABRILLO. ADIF is the only log the sponsor takes.

The whole file is written. Run from anywhere:

    python3 docs/research/gen_tspota.py

Research write-up: tspota_rules.md.
"""

import datetime
import json
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "Resources", "Contests", "tspota.json")
FETCHED = "2026-12-22"
YEAR = 2027
PARK_COUNT = 80


def flat(text):
    """One line, plain quotes and dashes, single spaces - for sentence checks."""
    for a, b in (("‘", "'"), ("’", "'"), ("“", '"'), ("”", '"'),
                 ("–", "-"), ("—", "-"), ("\xa0", " ")):
        text = text.replace(a, b)
    return re.sub(r"\s+", " ", text)


def bank(name):
    with open(os.path.join(HERE, name), encoding="utf-8") as f:
        return flat(f.read())


RULES = bank("tspota_rules_2027.txt")
REGISTRY = bank("cabrillo_v3_spec_2025.txt")


def sponsor(sentence):
    """A sentence of the banked sources, returned as written here once found there."""
    assert flat(sentence) in RULES, f"not in the banked rules: {sentence}"
    return sentence


# --- The sponsor's sentences this file is built on ---------------------------

sponsor("Last modified: 2025-04-24")
S_OLD_DATES = sponsor(
    "Operating times are from Friday, April 17 @ 7:00 PM CDT (Saturday 00:00 UTC) through Sunday, April 19, 6:59 PM "
    "CDT (23:59 UTC).")
S_START = sponsor("Start: Friday, April 16 @ 7:00 PM CDT (Saturday 4/17 00:00 UTC)")
S_END = sponsor("End: Sunday, April 18, 7:00 PM CDT (Monday 4/19 00:00 UTC)")
S_FORMULA = sponsor("Third weekend of April (Second weekend when Easter falls on the third weekend)")
S_MODES = sponsor("Operation in all modes is permitted.")
S_EACH_MODE = sponsor("Each mode (FT8, FT4, RTTY, etc.) counts as a separate contact.")
S_BANDS = sponsor(
    "Operation on all Amateur bands is permitted, except on 60 meters, 30 meters, 17 meters and 12 meters.")
S_EXCHANGE = sponsor("Use the standard POTA exchange.")
S_STATE = sponsor("Hunters should transmit a signal report and state.")
S_P2P = sponsor("Park-to-park contacts should include the park number, especially if in another Texas park.")
S_HUNTER = sponsor(
    "QSO with stations other than Texas State Park Activators do not count toward their Total Score.")
S_DUPES = sponsor("Stations may be worked once per band per mode per park for QSO count.")
S_POINT = sponsor(
    "Each non-duplicate phone or digital contact completed within the stated rules is worth one point.")
S_CW = sponsor("Each non-duplicate CW contact completed within the stated rules is worth two points.")
S_WORKED = sponsor("Each unique Texas state park worked is a multiplier")
sponsor("If a park is worked on Phone and CW on any band it counts as one multiplier")
S_ACTIVATED = sponsor("Each unique Texas State park activated is a multiplier.")
S_DOUBLES = sponsor("Successful activation of two parks doubles the park ACTIVATOR's score before bonus points.")
S_QRP = sponsor("QRP (<= 5 watts CW/Digital, <=10 watts SSB) = 3X")
S_LOW = sponsor("LOW (<= 150 Watts) = 2X")
S_HIGH = sponsor("HIGH (> 150 Watts) = 1X")
S_HOST = sponsor("Five (5) additional points for working the host club station, K5LRK, once per contest.")
S_MORE_THAN_THREE = sponsor(
    "Fifty (50) additional points for Activators who activate more than three (3) parks during the contest period.")
S_SAME_CALL = sponsor(
    "Fifty (50) additional points to the final score for working and logging the same Activator call in three (3) "
    "different parks throughout the contest period.")
S_PHOTO = sponsor(
    "Fifty (50) additional points for Activators that submit a photo of the Texas State Park entrance sign with "
    "station operators and write a note about their experience in the park in the online log upload form.")
S_TOTAL_ACTIVATOR = sponsor(
    "Total score = total QSO points X (power multiplier + Texas State Parks worked multiplier + Texas State Parks "
    "activated multiplier) + bonus points.")
S_TOTAL_HUNTER = sponsor(
    "Total score = total QSO points X (power multiplier + Texas State Parks worked multiplier) + bonus points.")
S_POTA_RULES = sponsor("All standard POTA rules apply.")
S_ADIF = sponsor("ADI/ADIF files are supported for TSPOTA log submission. No other file types are supported at this time.")
S_COMBINE = sponsor(
    "You can combine all your activations into one log as long as the <MY_SIG_INFO> field indicates the activated park "
    "number for every QSO")
S_SIG_INFO = sponsor("sig_info is required for every hunter QSO and for every activator Park to Park QSO.")
S_NOT_POTA = sponsor("TSPOTA is not associated with POTA.")
S_ALSO_POTA = sponsor("Activators must also submit .adi logs to POTA for the usual credits there.")
S_DEADLINE = sponsor("All logs must be submitted by April 30 immediately following the event")
for text in (S_START, S_END):
    assert "4/1" in text
assert "Texas State Parks on the Air | TSPOTA" in REGISTRY

# --- The parks ----------------------------------------------------------------

with open(os.path.join(HERE, "tspota_parks.tsv"), encoding="utf-8") as f:
    header, *rows = [line.rstrip("\n").split("\t") for line in f]
assert header == ["reference", "name"]
assert len(rows) == PARK_COUNT, len(rows)
assert len({r[0] for r in rows}) == PARK_COUNT and len({r[1] for r in rows}) == PARK_COUNT
for ref, name in rows:
    assert re.fullmatch(r"US-\d{4,5}", ref), ref
    assert name.endswith("State Park"), name
PARKS = sorted(rows, key=lambda r: int(r[0][3:]))
NAMES = dict(PARKS)
assert NAMES["US-3051"] == "Ray Roberts Lake State Park"      # the rules' own example, "park US-3051"
sponsor("KE5CW@US-3051")

# --- The dates ----------------------------------------------------------------


def easter(year):
    """Gregorian Easter Sunday (the anonymous algorithm)."""
    a, b, c = year % 19, year // 100, year % 100
    d, e, f = b // 4, b % 4, (b + 8) // 25
    g = (b - f + 1) // 3
    h = (19 * a + b - d - g + 15) % 30
    i, k = c // 4, c % 4
    l = (32 + 2 * e + 2 * i - h - k) % 7
    m = (a + 11 * h + 22 * l) // 451
    month, day = divmod(h + l - 7 * m + 114, 31)
    return datetime.date(year, month, day + 1)


def saturday(year):
    first = datetime.date(year, 4, 1)
    third = first + datetime.timedelta(days=(5 - first.weekday()) % 7 + 14)
    return third - datetime.timedelta(days=7) if easter(year) == third + datetime.timedelta(days=1) else third


assert saturday(2026) == datetime.date(2026, 4, 18)           # the rules: Friday, April 17
assert saturday(YEAR) == datetime.date(2027, 4, 17)           # the home page: Friday, April 16
START = f"{saturday(YEAR)}T00:00:00Z"
END = f"{saturday(YEAR) + datetime.timedelta(days=2)}T00:00:00Z"

# --- Notes and caveats --------------------------------------------------------

HEAD = (
    f"verified: partial. Texas State Parks on the Air, {YEAR}: {START} to {END}. Sponsor: Lake Area Amateur Radio Klub, "
    f"K5LRK. Rules, FAQ and park directory: https://www.tspota.org (fetched {FETCHED}); banked as text in "
    "docs/research/tspota_rules_2027.txt and tspota_parks.tsv. Write-up: docs/research/tspota_rules.md."
)
MODELLED = (
    f"One side. '{S_DUPES}' '{S_POINT}' '{S_CW}' A contact counts only with a park of the sponsor's directory at one "
    f"end of it: '{S_HUNTER}' Score: '{S_TOTAL_ACTIVATOR}' Logs go in as ADIF by April 30 ('{S_ADIF}'); Export for "
    f"POTA writes one file per park, and '{S_COMBINE}'. '{S_NOT_POTA}' '{S_ALSO_POTA}'"
)
OPEN_1 = (
    f"OPEN QUESTION 1: The rules read are not the {YEAR} edition. On {FETCHED} the rules document is dated 2025-04-24 "
    f"and prints '{S_OLD_DATES}', while the home page prints '{S_START}' and '{S_END}'. Read the rules again before "
    "April."
)
OPEN_2 = (
    "OPEN QUESTION 2: What activates a park. The rules credit 'Successful activation' and do not define it. The app "
    f"takes POTA's definition, since '{S_POTA_RULES}': ten counting contacts from the park within one UTC day. Fewer "
    "than ten earn their QSO points and no activation multiplier."
)
OPEN_3 = (
    f"OPEN QUESTION 3: How an activated park enters the score. '{S_DOUBLES}' does not agree with the formula, "
    f"'{S_TOTAL_ACTIVATOR}' The app uses the formula."
)
OPEN_4 = (
    "OPEN QUESTION 4: The sponsor's own scoring may differ. One 2026 activator log, checked against its published "
    "score, matches the formula with duplicates still counted, without the five K5LRK points, and with its own parks "
    "counted once rather than as both worked and activated or left out of one of them. One log cannot settle which. "
    "The app follows the printed rules."
)
OPEN_5 = (
    f"OPEN QUESTION 5: What a mode is. '{S_EACH_MODE}' The app keeps each digital mode apart, by name, and treats SSB, "
    "FM and AM as one mode, phone, as the points table does."
)
OPEN_6 = (
    "OPEN QUESTION 6: Two parks at once. The rules do not say whether a contact made from, or with, overlapping parks "
    "is one contact or one for each park. The app counts one contact for points and credits every park."
)
LIMIT_1 = (
    f"KNOWN LIMITATION 1: The power limits are yours to keep. '{S_QRP}' The app adds what the power category chosen in "
    "Contest Setup is worth and does not check the wattage of any contact."
)
LIMIT_2 = (
    "KNOWN LIMITATION 2: An FT8 or FT4 contact made through WSJT-X arrives without the worked park. The app fills it "
    "in when pota.app spotted the station in the last 30 minutes; otherwise add it to the row, as a hunter and for "
    f"park to park: '{S_SIG_INFO}'"
)
NOTES = " ".join([HEAD, MODELLED, "OPEN QUESTIONS:", OPEN_1, OPEN_2, OPEN_3, OPEN_4, OPEN_5, OPEN_6,
                  "KNOWN LIMITATIONS:", LIMIT_1, LIMIT_2])

# Typed caveats (Article 3), most severe first. `detail` is the prose above.
CAVEATS = [
    {"kind": "ruleInference",
     "summary": "A park counts as activated at ten contacts in one UTC day, POTA's rule; TSPOTA prints no number",
     "detail": OPEN_2},
    {"kind": "ruleInference",
     "summary": "One 2026 published score differs from the printed rules; the app follows the printed rules",
     "detail": OPEN_4},
    {"kind": "ruleInference",
     "summary": "Parks activated are added, as the score formula says; another sentence says two parks double the score",
     "detail": OPEN_3},
    {"kind": "ruleInference",
     "summary": "Each digital mode is a separate contact; SSB, FM and AM are one mode",
     "detail": OPEN_5},
    {"kind": "ruleInference",
     "summary": "A contact involving two parks at once earns its points once and credits both parks",
     "detail": OPEN_6},
    {"kind": "provenance",
     "summary": "Built from the rules on the site on 2026-12-22, which still print the 2026 weekend",
     "detail": OPEN_1},
    {"kind": "cosmetic",
     "summary": "FT8 and FT4 contacts from WSJT-X need the worked park added by hand unless pota.app recently spotted it",
     "detail": LIMIT_2},
    {"kind": "cosmetic",
     "summary": "The power limits are not checked against the radio",
     "detail": LIMIT_1},
]
for c in CAVEATS:
    assert c["detail"] in NOTES
    assert len(c["summary"]) < 160
assert len({c["detail"] for c in CAVEATS}) == len(CAVEATS)
ORDER = ["exportBlocking", "scoreAffecting", "ruleInference", "provenance", "cosmetic"]
assert [c["kind"] for c in CAVEATS] == sorted((c["kind"] for c in CAVEATS), key=ORDER.index)

# --- The contest --------------------------------------------------------------

EVERYONE = {"kind": "always"}
contest = {
    "schemaVersion": 2,
    "id": "tspota",
    "name": "Texas State Parks on the Air (TSPOTA)",
    # Not `program`: the dashboard reads that family as POTA, which has no score.
    "family": "domestic",
    "sponsor": "Lake Area Amateur Radio Klub, K5LRK",
    "notes": NOTES,
    "caveats": CAVEATS,
    "schedule": [{"start": START, "end": END}],
    "potaProgram": True,
    # "Use the standard POTA exchange." The rules name no CQ.
    "cqLabel": "POTA",
    "enrichFromCallbook": True,
    # Every band the app knows but the four the rules leave out.
    "bands": ["160m", "80m", "40m", "20m", "15m", "10m", "6m", "2m", "1.25m", "70cm", "33cm", "23cm"],
    "modeClasses": ["phone", "cw", "digital"],
    "tokenSets": [{"id": "tspotaParks", "term": "park", "termPlural": "parks",
                   "tokens": [{"abbr": ref, "name": name} for ref, name in PARKS]}],
    "sides": [{"id": "all", "label": "Everyone", "predicate": EVERYONE, "workedPredicate": EVERYONE}],
    # The state is the POTA row's own field: "should", so nothing waits on it.
    "exchange": [{"id": "rst", "kind": "rst", "sentBy": {"all": {}}}],
    "multipliers": [
        {"id": "park", "term": "park worked", "termPlural": "parks worked", "resolvers": [],
         "counting": {"all": "once"}, "roster": "tspotaParks"},
        {"id": "parkActivated", "term": "park activated", "termPlural": "parks activated", "resolvers": [],
         "counting": {"all": "once"}, "layout": "workedOnly"},
    ],
    "parks": {
        "set": "tspotaParks", "workedClass": "park", "activatedClass": "parkActivated",
        "activationMinQSOs": 10,
        "bonuses": [
            # "more than three (3) parks"
            {"id": "activatedFour", "label": "Activate more than three parks", "kind": "parksActivated",
             "count": 4, "points": 50},
            {"id": "sameCallThree", "label": "Work one activator in three parks", "kind": "sameCallParks",
             "count": 3, "points": 50},
        ],
    },
    "points": [{"when": [{"modeClass": ["cw"]}], "points": 2}, {"points": 1}],
    "dupe": {"scope": "bandMode", "perMyPark": True, "perTheirPark": True, "digitalByMode": True},
    "bonuses": [{"type": "workStation", "call": "K5LRK", "points": 5, "scope": "once"}],
    "scoreFactors": {
        "powerAddend": {"QRP": 3, "LOW": 2, "HIGH": 1},
        "declaredBonuses": [{"id": "photo", "label": "Activator: entrance-sign photo and note sent with the log",
                             "points": 50}],
    },
    "categories": {
        "operator": ["SINGLE-OP", "MULTI-OP"],
        "power": ["HIGH", "LOW", "QRP"],
        "transmitter": ["ONE", "UNLIMITED"],
    },
    "cabrillo": {"contest": "TSPOTA", "location": "state", "submittable": False},
}

with open(OUT, "w", encoding="utf-8") as f:
    json.dump(contest, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(f"wrote {os.path.normpath(OUT)}: {START} to {END}; {len(PARKS)} parks; notes {len(NOTES)} characters, "
      f"{len(CAVEATS)} caveats")
