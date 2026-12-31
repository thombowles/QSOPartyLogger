#!/usr/bin/env python3
"""Generate Resources/Contests/arrl10m.json - the ARRL 10-Meter Contest.

Sources, all banked beside this script (fetched 2026-12-07):
  arrl10m_rules_2026.txt        the rules (Version 2.0) and the pages around
                                them: ARRL's 10 Meter page, the contest portal,
                                the contest calendar, the log upload form, a
                                log the sponsor accepted and publishes
  arrl10m_multipliers_2026.txt  the ARRL Contest Multipliers List - the United
                                States, Canada and Mexico pages
  cabrillo_v3_header_spec.txt   WWROF's Cabrillo header specification, which
                                the rules designate (ELOG.1)
  n1mm_contest_callhistory_verify.json
                                the N1MM community's call history file for
                                this contest, as its listing and the file
                                showed it (hint data, never a rule - read
                                through contest_callhistory.py, which refuses
                                a column the banked record does not bear out)

Nothing is typed here that exists in a file (Constitution, Article 2): the
three token lists are parsed from the banked Multipliers List with hard count
assertions (51, 14, 32), and every rule sentence this file relies on is
asserted against the banked rules text before the JSON is written, so a new
revision that changes one stops the generator rather than shipping a stale
rule.

The whole file is written. Run from anywhere:

    python3 docs/research/gen_arrl10m.py

Research write-up: arrl10m_rules.md. The DXCC-entity reading (no entity for a
station that gives a state or province) is the sponsor's own results, not the
rules text: arrl10m_results_probe.py.
"""

import datetime
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import contest_callhistory  # noqa: E402
OUT = os.path.join(HERE, "..", "..", "Resources", "Contests", "arrl10m.json")
FETCHED = "2026-12-07"


def flat(text):
    """One line, plain quotes and dashes, single spaces - for sentence checks."""
    for a, b in (("‘", "'"), ("’", "'"), ("“", '"'), ("”", '"'),
                 ("–", "-"), ("—", "-"), ("\xa0", " ")):
        text = text.replace(a, b)
    return re.sub(r"\s+", " ", text)


with open(os.path.join(HERE, "arrl10m_rules_2026.txt"), encoding="utf-8") as f:
    RULES = flat(f.read())
with open(os.path.join(HERE, "arrl10m_multipliers_2026.txt"), encoding="utf-8") as f:
    MULT_RAW = f.read()
with open(os.path.join(HERE, "cabrillo_v3_header_spec.txt"), encoding="utf-8") as f:
    CABRILLO_SPEC = flat(f.read())


def sponsor(sentence):
    """A sentence of the banked sources, returned as written here once found there."""
    assert flat(sentence) in RULES, f"not in the banked rules: {sentence}"
    return sentence


# --- The sponsor's sentences this file is built on ---------------------------

assert "ARRL 10-Meter Contest Rules Version 2.0 Page 1 of 10" in RULES
assert "HTTP Last-Modified: Fri, 24 Jul 2026" in RULES
S_PERIOD = sponsor("Second full weekend in December. Begins 0000 UTC Saturday and runs through 2359 UTC Sunday.")
S_TIME = sponsor("Operate for a maximum of 36 hours out of the 48-hour period. Off times must be at least 30 minutes long.")
S_BAND = sponsor("Use only the 28-MHz band. Both Phone and CW may be used. Contact stations only once per mode.")
S_EXCHANGE = sponsor(
    'All stations send a signal report. W/VE stations, including Alaska and Hawaii) send their state or province. '
    '(District of Columbia stations send "DC".) Mexican stations send their state or province. DX stations send a '
    "serial number. Maritime mobile stations send their ITU Region (1, 2 or 3).")
S_POINTS = sponsor("Each phone contact counts for two (2) QSO points. Each CW contact counts for four (4) QSO points.")
S_FINAL = sponsor(
    "To calculate your final score, multiply the total QSO points by the number of US states (plus the District of "
    "Columbia), Canadian Provinces and Territories, Mexican states, DXCC entities, and ITU regions you contacted.")
S_PER_MODE = sponsor("Each multiplier counts once on phone and once on CW.")
S_LOCATIONS = sponsor(
    "5.2.2 W/VE and Mexican states, the District of Columbia (DC), and Canadian Provinces and Territories plus Labrador.")
S_AK_HI = sponsor("5.2.2.1 Hawaii (KH6) and Alaska (KL7) count as US states.")
S_AK_HI_US = sponsor("Hawaii (KH6) and Alaska (KL7) operate as US stations and not DX stations.")
S_ENTITIES = sponsor("5.2.3 DXCC entities 5.2.4 ITU regions")
S_SCORE = sponsor("5.3 Final score equals the total QSO points times the total multipliers contacted.")
S_CW_BELOW = sponsor("6.2 CW contacts must take place below 28.3 MHz.")
S_CALLSIGNS = sponsor("6.3 Call signs must indicate the DXCC entity of operation.")
S_MULTIOP = sponsor("3.3 Multioperator stations may only enter as Mixed-Mode.")
S_SINGLE_MODES = sponsor(
    "3.2 Single Operator and Single Operator Unlimited stations may enter as Mixed-Mode, CW-Only, or Phone-Only in "
    "any power category.")
S_MOBILES = sponsor(
    "contacts with aeronautical mobile and maritime mobile stations outside the US and Canada count for contact "
    "credit only.")
S_DUPES = sponsor("LGCK.1. Duplicate contacts are removed with no additional scoring penalty.")
S_CABRILLO = sponsor("ELOG.1. The official ARRL format for electronic logs is the Cabrillo format (wwrof.org/cabrillo).")
S_PORTAL = sponsor("2026: 0000Z, Dec 12 - 2359Z, Dec 13")
S_CALENDAR = sponsor("10M | Dec 12-13 | Dec 11-12")  # the 2026 and 2027 columns
S_FORM_LOCATION = sponsor("Location During Contest:Select ARRL/RAC sections, Mexican states or DX")
S_FORM_MODES = sponsor("Mixed CW Only Phone Only")
S_FORM_OVERLAY = sponsor("Limited Antennas (see rules)")
S_EXAMPLE = sponsor(
    "KA1RWY makes 2235 contacts including 1305 phone QSOs, and 930 CW QSOs, for a total of 6330 QSO points. On "
    "phone, she works 49 states, 10 Canadian provinces, 3 Mexican states, 20 DXCC entities and a maritime mobile "
    "station in Region 2 for a total of 49+10+3+20+1 = 83 phone multipliers. On CW she works 30 states, 8 Canadian "
    "provinces, 1 Mexican state, and 18 DXCC entities for a total of 30+8+1+18 = 57 CW multipliers. Her final score "
    "= 6330 QSO points x (83+57) multipliers = 6330 x 140 = 886,200 points.")

# The sponsor's worked example, by the points and formula above.
PHONE_POINTS, CW_POINTS = 2, 4
assert 1305 + 930 == 2235 and 1305 * PHONE_POINTS + 930 * CW_POINTS == 6330
assert 49 + 10 + 3 + 20 + 1 == 83 and 30 + 8 + 1 + 18 == 57 and 6330 * (83 + 57) == 886200

# The Cabrillo name: WWROF's header specification (which ELOG.1 designates)
# lists it, a log the sponsor accepted carries it, WA7BNM's registry agrees.
CABRILLO_CONTEST = "ARRL-10"
assert " ARRL-10 " in CABRILLO_SPEC
sponsor("CONTEST: ARRL-10")
sponsor("199 | ARRL 10-Meter Contest | ARRL-10 |")
S_SPEC_LOCATION = "For USA and Canada stations LOCATION must be the ARRL section abbreviation."
assert flat(S_SPEC_LOCATION) in CABRILLO_SPEC
S_SPEC_FOREIGN = "For foreign stations LOCATION must be"
assert flat(S_SPEC_FOREIGN) in CABRILLO_SPEC
sponsor("LOCATION: STX")
# The QSO line the sponsor's robot took: frequency, mode, date, time, call,
# report, exchange, call, report, exchange - a state, a serial, a Mexican state.
for line in ("QSO: 28000 PH 2025-12-13 0001 K5TR 59 TX N7GND 59 OR",
             "QSO: 28000 PH 2025-12-13 0001 K5TR 59 TX SJ2W 59 72",
             "QSO: 28000 PH 2025-12-13 0033 K5TR 59 TX XE1ZTW 59 EMX"):
    sponsor(line)

# --- The dates: the formula, and the two pages that print them ----------------

def second_full_weekend(year):
    day = datetime.date(year, 12, 1)
    while day.weekday() != 5:  # the first Saturday of December; its Sunday is in December too
        day += datetime.timedelta(days=1)
    first = day + datetime.timedelta(days=7)
    return first, first + datetime.timedelta(days=1)


# The portal still prints 2026, and the calendar both years; the formula gives
# all three.
YEAR = 2027
past, past_sunday = second_full_weekend(YEAR - 1)
saturday, sunday = second_full_weekend(YEAR)
assert (saturday, sunday) == (datetime.date(2027, 12, 11), datetime.date(2027, 12, 12))
assert f"{YEAR - 1}: 0000Z, Dec {past.day} - 2359Z, Dec {past_sunday.day}" == S_PORTAL
assert f"10M | Dec {past.day}-{past_sunday.day} | Dec {saturday.day}-{sunday.day}" == S_CALENDAR
# "Through 2359 UTC Sunday" is the whole of that minute: the window ends at
# 0000 UTC Monday, exclusive (the app's schedule convention).
START = f"{saturday.isoformat()}T00:00:00Z"
END = f"{(sunday + datetime.timedelta(days=1)).isoformat()}T00:00:00Z"

# --- The token lists ----------------------------------------------------------

blocks = MULT_RAW.split("# SOURCE: ")[1:]
assert [b.split("\n", 1)[0] for b in blocks] == [
    "https://contests.arrl.org/contestmultipliers.php?a=usa",
    "https://contests.arrl.org/contestmultipliers.php?a=ve",
    "https://contests.arrl.org/contestmultipliers.php?a=xe",
]
for b in blocks:
    assert "PAGE VERSION AS PRINTED: Version: 1.2.0, Revised: May 12, 2023" in b


def clean(name):
    return re.sub(r"\s+", " ", name.replace("\xa0", " ")).strip()


def one_row_per_token(block, width):
    """`Name | AB |` rows - the United States and Canada pages."""
    out = []
    for line in block.splitlines():
        m = re.match(r"^(.+?)\s*\|\s*([A-Z]{%d})\s*\|\s*$" % width, line.replace("\xa0", " "))
        if m:
            out.append({"abbr": m.group(2), "name": clean(m.group(1))})
    return out


def name_then_abbr(block):
    """The Mexico page prints the name and the abbreviation in separate rows."""
    cells = [clean(l.rstrip().rstrip("|")) for l in block.splitlines() if l.rstrip().endswith("|")]
    cells = [c for c in cells if c]
    start = cells.index("México") + 1
    cells = cells[start:]
    assert len(cells) % 2 == 0, cells
    out = []
    for name, abbr in zip(cells[0::2], cells[1::2]):
        assert re.fullmatch(r"[A-Z]{3}", abbr), (name, abbr)
        assert not re.fullmatch(r"[A-Z]{3}", name), (name, abbr)
        out.append({"abbr": abbr, "name": name})
    return out


states = one_row_per_token(blocks[0], 2)
provinces = one_row_per_token(blocks[1], 2)
mexican = name_then_abbr(blocks[2])


def abbrs(tokens):
    return [t["abbr"] for t in tokens]


def name_of(tokens, abbr):
    return next(t["name"] for t in tokens if t["abbr"] == abbr)


# Hard counts (Article 2), each also checked against the page's own table.
assert len(states) == 51 and len(set(abbrs(states))) == 51, len(states)
assert len(provinces) == 14 and len(set(abbrs(provinces))) == 14, len(provinces)
assert len(mexican) == 32 and len(set(abbrs(mexican))) == 32, len(mexican)
assert "These are the names of the 32 Mexican multipliers used in the ARRL 10-Meter Contest" in MULT_RAW
for block, tokens in zip(blocks, (states, provinces, mexican)):
    assert sorted(re.findall(r"\|\s*([A-Z]{2,3})\s*\|", block)) == sorted(abbrs(tokens))
# The irregular ones.
assert name_of(states, "DC") == "District of Columbia"
assert name_of(states, "AK") == "Alaska" and name_of(states, "HI") == "Hawaii"
assert name_of(provinces, "LB") == "Labrador (VO2)"
assert name_of(provinces, "NF") == "Newfoundland and Labrador (VO1/VO2)"
assert "NL" not in abbrs(provinces)
assert name_of(mexican, "CMX") == "Ciudad de México" and name_of(mexican, "EMX") == "Estado de México"
assert name_of(mexican, "CHI") == "Chiapas" and name_of(mexican, "CHH") == "Chihuahua"
assert name_of(mexican, "BAC") == "Baja California" and name_of(mexican, "BCS") == "Baja California Sur"
assert name_of(mexican, "QRO") == "Querétaro" and name_of(mexican, "QUI") == "Quintana Roo"
# One field takes all three lists and a serial number: no token may be in two
# lists, and none may read as a number.
everything = abbrs(states) + abbrs(provinces) + abbrs(mexican)
assert len(set(everything)) == 51 + 14 + 32
assert not any(t.isdigit() for t in everything)

# --- Notes --------------------------------------------------------------------

# DXCC entity codes (ADIF numbers, as the bundled tables carry them) of the
# stations that give a state or province instead of an entity.
USA, CANADA, ALASKA, HAWAII, MEXICO = 291, 1, 6, 110, 50

HEAD = (
    "verified: partial - ARRL 10-Meter Contest, 2027 running: 0000 UTC Saturday 11 December through 2359 UTC Sunday "
    "12 December 2027. Rules: 'ARRL 10-Meter Contest Rules', Version 2.0 "
    "(https://www.arrl.org/files/file/Contest%20Rules%20PDFs/2026/10%20Meter%20Rules%20v%202_0%20-%202026.pdf, "
    f"linked from https://www.arrl.org/10-meter; HTTP Last-Modified 24 Jul 2026; fetched {FETCHED}). It supersedes "
    "the Version 1.3b still served at contests.arrl.org/ContestRules/10M-Rules.pdf; no scoring, exchange, "
    "multiplier, operating-time or category sentence differs between the two. Token lists: ARRL Contest Multipliers "
    "List (contests.arrl.org/contestmultipliers.php?a=usa, ?a=ve and ?a=xe; 'Version: 1.2.0, Revised: May 12, "
    f"2023'; fetched {FETCHED}), generated by docs/research/gen_arrl10m.py: 51 states with DC, 14 provinces and "
    "territories with Labrador (LB) beside NF, 32 Mexican states. Dates: the rules' formula ('Second full weekend "
    f"in December') and ARRL's contest calendar ('Dec 11-12' under 2027) agree; the rules are 2026's. Cabrillo CONTEST: "
    "ARRL-10, from WWROF's Cabrillo header specification, which the rules designate, and from the logs the sponsor "
    "publishes. Research: docs/research/arrl10m_rules.md; raw sources: docs/research/arrl10m_rules_2026.txt and "
    "arrl10m_multipliers_2026.txt."
)

MODELLED = (
    f"AS MODELLED: 10 m only, phone and CW. Phone 2 points, CW 4 ('{S_POINTS}'). A station counts once per mode "
    f"('Contact stations only once per mode'). Multipliers count once per mode ('{S_PER_MODE}'): states and DC, "
    "provinces and territories, Mexican states, DXCC entities. Exchange: a signal report and, in one field, a state "
    "or province (W/VE, Alaska and Hawaii with them), a Mexican state, or a serial number (everyone else). At most "
    f"36 hours of the 48, off times of 30 minutes or more ('{S_TIME}'). Score = QSO points x multipliers. The "
    "sponsor's example (KA1RWY: 1305 phone and 930 CW contacts, 6330 points, 83 + 57 multipliers, 886,200) is "
    "checked by the generator and reproduced at scale by the tests."
)

INFERENCE = (
    "RULE INFERENCE: The United States, Canada, Mexico, Alaska and Hawaii are never counted as DXCC entities; their "
    "stations give a state or province and that is the multiplier. The rules list 'DXCC entities' and do not say "
    f"so (only '{S_AK_HI[8:]}'). The reading is taken from the sponsor's own 2025 results: published logs that log "
    "checking left untouched score exactly this way and not the other - KT7P and W7ES for Mexico; KG5UNK, W7ES and "
    "N6DHZ for Alaska and Hawaii; those four and W5JCC for the United States and Canada "
    "(docs/research/arrl10m_results_probe.py; table in arrl10m_rules.md)."
)

OPEN_1 = (
    "OPEN QUESTION 1: Contacts logged after 36 hours of operating are scored here as worth nothing and stay in the "
    "Cabrillo file. The rules set the limit and do not say what becomes of a contact past it."
)

LIMIT_1 = (
    "KNOWN LIMITATION 1: The Cabrillo LOCATION: line is the ARRL/RAC section entered in Contest Setup, beside the "
    f"state or province sent ('{S_SPEC_LOCATION}'; the sponsor's copy of K5TR's 2025 log says LOCATION: STX). A "
    "Mexican station is asked for a section too and has none: DX is taken there, which is what the Cabrillo "
    f"specification asks of a station outside the United States and Canada ('{S_SPEC_FOREIGN}' DX), where ARRL's "
    f"upload form offers its Mexican state ('{S_FORM_LOCATION}'). A station outside all three gets DX without "
    "being asked."
)

LIMIT_2 = (
    "KNOWN LIMITATION 2: A station outside the United States, Canada and Mexico cannot enter with this file: it "
    "sends a serial number that counts up with each contact, and the one exchange field holds a fixed value. "
    "Contacts WITH such stations are logged and scored in full."
)

LIMIT_3 = (
    "KNOWN LIMITATION 3: ITU regions are not counted. A maritime mobile sends its ITU Region (1, 2 or 3) and each "
    "region is a multiplier on each mode ('5.2.4 ITU regions'); here a /MM contact earns its points and no "
    "multiplier, because the region's digit cannot be told from a serial number, so a log with maritime mobiles in "
    "it scores up to 3 multipliers a mode low. A /MM or /AM call earns no DXCC entity, which is the rule "
    f"('{S_MOBILES}')."
)

LIMIT_4 = (
    "KNOWN LIMITATION 4: A DXCC entity is read from the callsign through the bundled cty.dat table, whatever was "
    f"received. The rules go by the callsign ('{S_CALLSIGNS[4:]}'); cty.dat goes by it too, except for the calls it "
    "lists one by one as being somewhere other than their prefix says, and those count where cty.dat puts them. Of "
    "the 613 serial-sending calls in the sponsor-published 2025 log of K5TR that is one - KP4WW, which cty.dat "
    "puts in the United States, so it earns no entity - and none of that log's 79 entities is lost. A DX call "
    "that sent a state earns the state and its entity both."
)

LIMIT_5 = (
    f"KNOWN LIMITATION 5: Not checked: that CW contacts are below 28.3 MHz ('{S_CW_BELOW[4:]}'); that a "
    "multioperator entry is Mixed-Mode and not QRP; that a CW-Only or Phone-Only entry holds one mode "
    "(CATEGORY-MODE: follows the modes in the log). The Limited Antennas overlay and the youth box are ticks on "
    "ARRL's upload form, not lines this app writes. NL is refused: the sponsor's list has NF ('Newfoundland and "
    "Labrador (VO1/VO2)') and LB ('Labrador (VO2)')."
)

NOTES = " ".join([HEAD, MODELLED, INFERENCE, "OPEN QUESTIONS:", OPEN_1,
                  "KNOWN LIMITATIONS:", LIMIT_1, LIMIT_2, LIMIT_3, LIMIT_4, LIMIT_5])

# Typed caveats (Article 3). `summary` is authored; `detail` is the prose
# above, the same string object - never retyped.
CAVEATS = [
    {"kind": "exportBlocking",
     "summary": "Outside the US, Canada and Mexico this log cannot be entered: the serial number sent does not count up",
     "detail": LIMIT_2},
    {"kind": "scoreAffecting",
     "summary": "ITU regions are not counted: a maritime mobile earns points and no multiplier",
     "detail": LIMIT_3},
    {"kind": "ruleInference",
     "summary": "A DXCC entity is where cty.dat puts the callsign, which for a few calls is not where the prefix "
                "says; a DX call that sent a state earns both",
     "detail": LIMIT_4},
    {"kind": "ruleInference",
     "summary": "US, Canadian, Mexican, Alaskan and Hawaiian stations count as states and provinces, never as DXCC "
                "entities: read from ARRL's 2025 results, not the rules text",
     "detail": INFERENCE},
    {"kind": "ruleInference",
     "summary": "Contacts after 36 hours of operating score nothing and stay in the log",
     "detail": OPEN_1},
    {"kind": "cosmetic",
     "summary": "Not checked: CW below 28.3 MHz and the mode-category rules; Limited Antennas is a tick on ARRL's "
                "upload form",
     "detail": LIMIT_5},
    {"kind": "cosmetic",
     "summary": "Cabrillo LOCATION: is the ARRL/RAC section you give Contest Setup; a Mexican station enters DX "
                "there, not its state",
     "detail": LIMIT_1},
]
for c in CAVEATS:
    assert c["detail"] in NOTES
assert NOTES.startswith("verified: partial")

# --- The contest --------------------------------------------------------------

HOME = {"kind": "dxccIn", "codes": [USA, CANADA, ALASKA, HAWAII]}
MEXICAN = {"kind": "dxccIn", "codes": [MEXICO]}
ANYONE = {"kind": "always"}
SIDES = ["wve", "xe", "dx"]
PER_MODE = {side: "perMode" for side in SIDES}


def received(class_id, term, plural, set_id):
    return {"id": class_id, "term": term, "termPlural": plural,
            "resolvers": [{"kind": "receivedToken", "element": "location", "set": set_id}],
            "counting": PER_MODE, "roster": set_id, "layout": "tokens"}


contest = {
    "schemaVersion": 2,
    "id": "arrl10m",
    "name": "ARRL 10-Meter Contest",
    "family": "dx",
    "sponsor": "ARRL",
    "notes": NOTES,
    "caveats": CAVEATS,
    "schedule": [{"start": START, "end": END}],
    "bands": ["10m"],
    "modeClasses": ["phone", "cw"],
    "tokenSets": [
        {"id": "states", "term": "state", "termPlural": "states", "tokens": states},
        {"id": "provinces", "term": "province", "termPlural": "provinces", "tokens": provinces},
        {"id": "mexicanStates", "term": "Mexican state", "termPlural": "Mexican states", "tokens": mexican},
    ],
    # Who sends what. First match wins, so `dx` - everyone else - is last.
    "sides": [
        {"id": "wve", "label": "United States and Canada", "predicate": HOME, "workedPredicate": HOME},
        {"id": "xe", "label": "Mexico", "predicate": MEXICAN, "workedPredicate": MEXICAN},
        {"id": "dx", "label": "DX", "predicate": ANYONE, "workedPredicate": ANYONE},
    ],
    "exchange": [
        {"id": "rst", "kind": "rst", "sentBy": {side: {} for side in SIDES}},
        # One field: the sponsor's log line carries one column after the
        # report - a state, a province, a Mexican state or a serial number.
        {"id": "location", "kind": "token", "label": "State, province or serial", "shortLabel": "Exch",
         "sentBy": {"wve": {"sets": ["states", "provinces"]},
                    "xe": {"sets": ["mexicanStates"]},
                    "dx": {"sets": ["memberNumber"]}},
         "fixed": True, "required": True, "cabrilloWidth": 6,
         # A state, a province or a Mexican state is the station's to keep,
         # so it may be offered: from this log (phone, then CW), an earlier
         # log, or the call history file. A DX station's serial number is
         # never offered - ContestPrefill refuses a bare number in a place
         # field (testAStateIsOfferedAndASerialNumberNeverIs).
         "prefill": ["callHistory", "stationMemory"]},
    ],
    "multipliers": [
        received("state", "state", "states", "states"),
        received("province", "province", "provinces", "provinces"),
        received("mexicanState", "Mexican state", "Mexican states", "mexicanStates"),
        {"id": "country", "term": "DXCC entity", "termPlural": "DXCC entities",
         # The DXCC list, found through cty: the bundled ARRL roster prints
         # too few prefixes to place a callsign (arrl10m_rules.md, section 14).
         "resolvers": [{"kind": "dxccEntity", "from": "callsign", "list": "arrlViaCTY",
                        "exclude": [USA, CANADA, ALASKA, HAWAII, MEXICO], "unlessSuffix": ["MM", "AM"]}],
         "counting": PER_MODE, "layout": "workedOnly"},
    ],
    "points": [
        {"when": [{"modeClass": ["cw"]}], "points": CW_POINTS},
        {"points": PHONE_POINTS},
    ],
    "dupe": {"scope": "bandMode", "locationSensitive": False},
    "operatingTime": {"maxMinutes": 36 * 60, "minOffMinutes": 30},
    "categories": {
        "operator": ["SINGLE-OP", "MULTI-OP", "CHECKLOG"],
        "assisted": ["NON-ASSISTED", "ASSISTED"],
        "power": ["HIGH", "LOW", "QRP"],
        "band": ["10M"],
        "mode": ["MIXED", "CW", "SSB"],
        "transmitter": ["ONE"],
    },
    "cabrillo": {"contest": CABRILLO_CONTEST, "location": "section"},
}

# The N1MM call history file: one column after the call, State, which is this
# contest's one field. A hint, offered only where the field's own validator
# takes it - nothing here reaches the score.
contest["sources"] = {
    "callHistory": contest_callhistory.source("arrl10m", {"location": ["State"]}, contest["exchange"]),
}

with open(OUT, "w", encoding="utf-8") as f:
    json.dump(contest, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(f"wrote {os.path.normpath(OUT)}: {len(states)} states, {len(provinces)} provinces, {len(mexican)} Mexican "
      f"states; {START} to {END}; notes {len(NOTES)} characters, {len(CAVEATS)} caveats; "
      f"{contest_callhistory.describe('arrl10m')}")
