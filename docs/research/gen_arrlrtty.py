#!/usr/bin/env python3
"""Generate Resources/Contests/arrlrtty.json - the ARRL RTTY Roundup.

Sources, banked beside this script in arrlrtty_rules_2027.txt (read 2026-12-09):
  [1] the rules, 'ARRL RTTY Roundup Contest Rules', Version 3.0b
  [2] ARRL's RTTY Roundup page, whose off-time paragraphs rule 1.3 points to
  [3] the contest portal, which prints the 2027 running
  [4] ARRL's contest calendar
  [5] the ARRL Contest Multipliers List, United States and Canada
  [6] the log upload form
  [7] four logs of the 2026 running the sponsor accepted and publishes

Nothing is typed here that exists in a file (Constitution, Article 2): the two
token lists are parsed from the banked Multipliers List with hard count
assertions (51 less Alaska and Hawaii = 49, and 14) and checked against the
same pages banked for the ARRL DX Contest two days earlier; every rule
sentence this file relies on is asserted against the banked text before the
JSON is written, so a new revision that changes one stops the generator
rather than shipping a stale rule.

WHAT IS UNUSUAL HERE, so the next reader is not surprised:

1. RTTY ONLY. "Use only the Radioteletype (RTTY) mode." The portal says
   "Baudot RTTY only", and the page sends every other digital mode to the
   International Digital Contest. So the file runs the digital class narrowed
   to the one raw mode, `allowedRawModes: ["RTTY"]`: a PSK31 or FT8 row is an
   invalid-mode row, never a zero-point one.

2. TWO SIDES THAT SEND DIFFERENT THINGS, AND EVERYONE WORKS EVERYONE. "W/VE
   stations send a signal report and their state or province ... DX stations
   send a signal report and serial number beginning with 1." "All stations
   may contact any other station." So `location` is sent by `wve`, `serial`
   by `dx`, there is no pairing, and a DX entrant's serial counts up.

3. ALASKA AND HAWAII ARE DX. "Hawaii (KH6) and Alaska (KL7) count as DXCC
   entities", and the glossary's W/VE stations are the United States "with
   the exception of Alaska and Hawaii". The sponsor's published 2026 logs of
   KL7AC and KH6ZM send serial numbers and say LOCATION: DX. So the state set
   is the list's 51 less AK and HI.

4. MULTIPLIERS ONCE. "Multipliers count only once, not once per band." -
   `once`, on both sides, for all three classes.

5. TWO BREAKS. Single operators: 24 of the 30 hours, and "Off time must be
   taken in one or two breaks". The page says how the checker reads a log
   with more: "The log checking software will count the 2 longest breaks in
   your log and use those as the 2 off-times." That is the schema's
   `maxOffPeriods: 2`, added for this contest in its own commit.

The whole file is written. Run from anywhere:

    python3 docs/research/gen_arrlrtty.py

Research write-up: arrlrtty_rules.md.
"""

import datetime
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
OUT = os.path.join(HERE, "..", "..", "Resources", "Contests", "arrlrtty.json")
FETCHED = "2026-12-09"
YEAR = 2027


def flat(text):
    """One line, plain quotes and dashes, single spaces - for sentence checks."""
    for a, b in (("‘", "'"), ("’", "'"), ("“", '"'), ("”", '"'),
                 ("–", "-"), ("—", "-"), ("\xa0", " ")):
        text = text.replace(a, b)
    return re.sub(r"\s+", " ", text)


with open(os.path.join(HERE, "arrlrtty_rules_2027.txt"), encoding="utf-8") as f:
    BANK = f.read()
RULES = flat(BANK)
with open(os.path.join(HERE, "arrldx_rules_2027.txt"), encoding="utf-8") as f:
    DX_BANK = f.read()
with open(os.path.join(HERE, "cabrillo_v3_spec_2025.txt"), encoding="utf-8") as f:
    REGISTRY = flat(f.read())


def sponsor(sentence):
    """A sentence of the banked sources, returned as written here once found there."""
    assert flat(sentence) in RULES, f"not in the banked rules: {sentence}"
    return sentence


# --- The sponsor's sentences this file is built on ---------------------------

assert "ARRL RTTY Roundup Contest Rules Version 3.0b Page 1 of 10" in RULES
assert "HTTP Last-Modified: Thu, 22 Aug 2024 14:15:11 GMT" in RULES
assert "sha256 87c9f0032e6ce502b4ae94d47b397a9a34c49a3eafdb5a50fc226694696fe1ce" in RULES
S_OBJECTIVE = sponsor(
    "To encourage amateurs worldwide to contact and exchange QSO information with other amateurs using only the "
    "Radioteletype (RTTY) mode on the HF bands.")
S_FORMULA = sponsor("First full weekend of January (but never on January 1)")
S_PERIOD = sponsor("Contest Period: Begins 1800 UTC Saturday and runs through 2359 UTC Sunday.")
S_SINGLE_TIME = sponsor("Single-Op stations may operate for 24 hours out of the 30-hour contest period. "
                        "Multioperator stations may operate the entire 30 hours.")
S_FIRST_CONTACT = sponsor(
    "The operating period begins with the first contact, after which each off time must be at least 30 minutes "
    "long until 24 hours have been completed.")
S_BREAKS = sponsor("Off time must be taken in one or two breaks that are at least 30 minutes long.")
S_AFTER_24 = sponsor(
    "After 24 hours of operating time is reached, Single Operator stations may continue to make and log QSOs but "
    "they will not count toward the final score, there is no penalty for including those contacts in a submitted "
    "log, and the station contacted is eligible to receive credit for the contact.")
S_TWO_LONGEST = sponsor(
    "The log checking software will count the 2 longest breaks in your log and use those as the 2 off-times. "
    "Additional breaks, and breaks shorter than 30 minutes are ignored. The time before your first QSO and the time "
    "after your last QSO don't count as these two off-times.")
S_FIRST_TWO = sponsor(
    "If you take several 30-minute off-times, even if they total 6 hours or more, only the first two will be "
    "counted toward the 6 hours of required off-time.")
S_FIRST_24 = sponsor(
    "The log checking process will check your QSOs and calculate your score over the first 24 hours of operating "
    "time.")
S_BANDS = sponsor("2.1 Use only the 3.5, 7, 14, 21, and 28 MHz bands.")
S_MODE = sponsor("2.2 Use only the Radioteletype (RTTY) mode.")
S_DUPES = sponsor("2.3 Contact each station only once per band.")
S_RY = sponsor("2.4 In the Cabrillo formatted log, contacts must be coded as RY (RTTY).")
S_LOG_RY = sponsor("Log QSOs with the RY (RTTY) mode abbreviation.")
S_ONLY_RTTY = sponsor("NOTE: Only contacts using Radioteletype (RTTY) mode are allowed.")
S_BAUDOT = sponsor("using the radioteletype mode (Baudot RTTY only) on 80, 40, 20, 15, and 10 meter bands.")
S_RTTY_DEF = sponsor("RTTY (mode): Any mode defined as \"RTTY\" in the FCC Part 97 rules (§97.3(c)(7)).")
S_ANYONE = sponsor("Contacts: All stations may contact any other station.")
S_WVE_SENDS = sponsor(
    "4.2.1 W/VE stations send a signal report and their state or province. (See the ARRL Contest Multipliers List "
    "for a list of abbreviations.)")
S_DX_SENDS = sponsor("4.2.2 DX stations send a signal report and serial number beginning with 1.")
S_CQ = sponsor("CQing Station: CQ RU DE W1PY")
S_EXAMPLE_WVE = sponsor("CQer: K9CT 599 CT")
S_EXAMPLE_DX = sponsor("CQer: WK6I 599 428")
S_POINTS = sponsor("5.1 QSO points: Each contact counts for one (1) point.")
S_ONCE = sponsor("5.2.1 Multipliers count only once, not once per band.")
S_SCORING_ONCE = sponsor("Each multiplier counts once, not once per band.")
S_MULTS = sponsor(
    "5.2.2 All Stations count DXCC entities (Except USA and Canada), US states plus the District of Columbia, and "
    "Canadian Provinces and Territories plus Labrador. (See the ARRL Contest Multipliers List.) Hawaii (KH6) and "
    "Alaska (KL7) count as DXCC entities.")
S_FINAL = sponsor("5.3 Final score equals the total QSO points times the total multipliers contacted.")
S_WVE_DEFINED = sponsor(
    "W/VE stations: stations operating in the United States and District of Columbia with the exception of Alaska "
    "and Hawaii, and stations operating within the Canadian provinces and territories with the exception of the "
    "DXCC entities St Paul Island and Sable Island.")
S_DX_DEFINED = sponsor("DX Stations: Any non-W/VE station.")
S_OFF_DEFINED = sponsor(
    "Off Time: A period during which no contacts are logged. Unless otherwise specified, to count as off time, there "
    "must be at least 30 consecutive minutes in the log without a contact.")
S_MOBILES = sponsor(
    "OPRG.5.1. In contests in which DX stations may be worked by W/VE stations, contacts with aeronautical mobile "
    "and maritime mobile stations outside the US and Canada count for contact credit only.")
S_DUPES_REMOVED = sponsor("LGCK.1. Duplicate contacts are removed with no additional scoring penalty.")
S_CABRILLO = sponsor("ELOG.1. The official ARRL format for electronic logs is the Cabrillo format (wwrof.org/cabrillo).")
S_M2_LOG = sponsor(
    "ELOG.5. Multioperator, Two Transmitter (M2) category logs must indicate which transmitter makes each contact "
    "in the log.")
S_MS_CHANGES = sponsor("HCAT.3.2.2. Stations are limited to a maximum of ten (10) band changes during any clock hour.")
S_M2_CHANGES = sponsor("HCAT.3.3.2. Each transmitter is limited to a maximum of Six (6) band changes in any clock hour.")
S_OVERLAY = sponsor(
    "Limited Antennas Overlay: Any Single Operator or Single Operator Unlimited entrant can enter using the Limited "
    "Antennas Overlay.")
S_CATEGORIES = sponsor(
    "3.4 Multioperator-Single Transmitter (LP and HP), -Two Transmitter (HP), and Multitransmitter (HP).")
S_PORTAL = sponsor("2027: 1800Z, Jan 2 - 2359Z, Jan 3 | Logs due: 2359Z Jan 10 |")
S_CALENDAR = sponsor("RTTY RU | Jan 3-4 | Jan 2-3 |")
S_FORM_LOCATION = sponsor("Location During Contest: Select ARRL/RAC sections or DX")
S_FORM_OVERLAY = sponsor("Click on any overlay categories that describe your operation: [checkbox:1] Limited Antennas (see rules)")
S_FORM_TRANSMITTERS = sponsor("What transmitter category are you entering? [radio:1] One [radio:2] Two [radio:U] Unlimited")
S_FORM_POWER = sponsor("[radio:QRP] 5W or less [radio:LOW] 100W or less [radio:HIGH] More than 100W")

# --- The Cabrillo shape: the sponsor's own accepted logs ----------------------

CABRILLO_CONTEST = "ARRL-RTTY"
assert flat(BANK).count("CONTEST: ARRL-RTTY") == 4, "the four published logs all say ARRL-RTTY"
assert "217 | ARRL RTTY Roundup | ARRL-RTTY" in REGISTRY, "WA7BNM's registry, corroboration only"
for line in ("QSO: 14110 RY 2026-01-03 1812 K0AD 599 MN W5AP 599 CO",        # W/VE works W/VE
             "QSO: 14110 RY 2026-01-03 1911 K0AD 599 MN EA8BW 599 0266",     # W/VE works DX
             "QSO: 14095 RY 2026-01-03 2110 DL1QW 599 1 NR4M 599 VA 0",       # DX works W/VE
             "QSO: 7039 RY 2026-01-03 2118 DL1QW 599 5 HA8WY 599 116 0",      # DX works DX
             "QSO: 28112 RY 2026-01-03 1931 KL7AC 599 2 N6QEK/KL7 599 0002",  # Alaska sends a serial
             "QSO: 14083 RY 2026-01-03 1821 KH6ZM 599 1 VE7FI 599 BC"):       # and so does Hawaii
    sponsor(line)
for call in ("KL7AC", "KH6ZM", "DL1QW"):
    block = BANK[BANK.index(f"call={call} "):]
    assert block.split("\n")[4] == "LOCATION: DX", (call, block.split("\n")[4])
sponsor("CALLSIGN: K0AD LOCATION: MN")
sponsor("CATEGORY-MODE: RTTY")

# --- The dates: the formula, and the two pages that print them ----------------

jan1 = datetime.date(YEAR, 1, 1)
saturday = jan1
while not (saturday.weekday() == 5 and saturday != jan1):
    saturday += datetime.timedelta(days=1)
sunday = saturday + datetime.timedelta(days=1)
# "First full weekend of January (but never on January 1)": the first Saturday
# whose Sunday is in January too, and neither of them the 1st.
assert jan1 not in (saturday, sunday) and sunday.month == 1
assert (saturday, sunday) == (datetime.date(2027, 1, 2), datetime.date(2027, 1, 3))
assert f"{YEAR}: 1800Z, Jan {saturday.day} - 2359Z, Jan {sunday.day}" in S_PORTAL
assert f"| Jan {saturday.day}-{sunday.day} |" in S_CALENDAR
DUE = sunday + datetime.timedelta(days=7)
assert f"Logs due: 2359Z Jan {DUE.day}" in S_PORTAL
# "Runs through 2359 UTC Sunday" is the whole of that minute: the window ends
# at 0000 UTC Monday, exclusive (the app's schedule convention).
START = f"{saturday.isoformat()}T18:00:00Z"
END = f"{(sunday + datetime.timedelta(days=1)).isoformat()}T00:00:00Z"
assert (datetime.datetime.fromisoformat(END[:-1]) - datetime.datetime.fromisoformat(START[:-1])
        == datetime.timedelta(hours=30)), "the 30-hour contest period"

# --- The token lists ----------------------------------------------------------


def page(marker, end):
    a = BANK.index(marker)
    return BANK[a:BANK.index(end, a)]


def clean(name):
    return re.sub(r"\s+", " ", name.replace("\xa0", " ")).strip()


def rows(block):
    """`Name | AB |` rows of one Multipliers List page, as printed."""
    out = []
    for line in block.splitlines():
        m = re.match(r"^(.+?)\s*\|\s*([A-Z]{2})\s*\|\s*$", line)
        if m:
            out.append((clean(m.group(1)), m.group(2)))
    return out


USA_PAGE = page("--- ?a=usa ---", "--- ?a=ve ---")
VE_PAGE = page("--- ?a=ve ---", "[6] https://contest-log-submission")
for block in (USA_PAGE, VE_PAGE):
    assert "Version: 1.2.0, Revised: May 12, 2023" in block
USA = rows(USA_PAGE)
CANADA = rows(VE_PAGE)
assert len(USA) == 51 and len({a for _, a in USA}) == 51, len(USA)
assert len(CANADA) == 14 and len({a for _, a in CANADA}) == 14, len(CANADA)
assert sorted(re.findall(r"\|\s*([A-Z]{2})\s*\|", USA_PAGE)) == sorted(a for _, a in USA)
assert sorted(re.findall(r"\|\s*([A-Z]{2})\s*\|", VE_PAGE)) == sorted(a for _, a in CANADA)


def dx_bank_rows(marker, heading, last):
    """The same page as gen_arrldx.py reads it from arrldx_rules_2027.txt (fetched 2026-12-07)."""
    lines = DX_BANK[DX_BANK.index(marker):].split("\n")
    start = next(i for i, line in enumerate(lines) if line.strip() == heading)
    out = []
    for line in lines[start + 1:]:
        cells = [c.strip() for c in line.split("\t") if c.strip()]
        if len(cells) != 2 or not re.fullmatch(r"[A-Z]{2}", cells[1]):
            break
        out.append((clean(cells[0]), cells[1]))
    assert out and out[-1][1] == last
    return out


# Unchanged since it was banked for the ARRL DX Contest two days earlier.
assert USA == dx_bank_rows("--- ?a=usa ---", "United States", "WY"), "the US list moved since 2026-12-07"
assert CANADA == dx_bank_rows("--- ?a=ve ---", "Canada", "YT"), "the Canadian list moved since 2026-12-07"

# Alaska and Hawaii are DX here (S_WVE_DEFINED, S_MULTS): never sent as a state.
AS_DX = {"AK": "Alaska", "HI": "Hawaii"}
for abbr, name in AS_DX.items():
    assert (name, abbr) in USA
STATES = [(n, a) for n, a in USA if a not in AS_DX]
assert len(STATES) == 49 and ("District of Columbia", "DC") in STATES, "48 states and DC"
PROVINCES = list(CANADA)
assert ("Labrador (VO2)", "LB") in PROVINCES and ("Newfoundland and Labrador (VO1/VO2)", "NF") in PROVINCES
assert "NL" not in {a for _, a in PROVINCES}
ROSTER = len(STATES) + len(PROVINCES)
assert ROSTER == 63
assert not {a for _, a in STATES} & {a for _, a in PROVINCES}, "a token is in both sets"


def token_set(set_id, term, plural, pairs):
    return {"id": set_id, "term": term, "termPlural": plural,
            "tokens": [{"abbr": abbr, "name": name} for name, abbr in sorted(pairs, key=lambda r: r[1])]}


# --- Notes --------------------------------------------------------------------

USA_CODE, CANADA_CODE = 291, 1   # ADIF/DXCC entity codes, as the bundled tables carry them
WVE_CODES = [USA_CODE, CANADA_CODE]

HEAD = (
    f"verified: partial - ARRL RTTY Roundup, {YEAR} running: 1800 UTC Saturday {saturday.day} January through 2359 "
    f"UTC Sunday {sunday.day} January {YEAR}. Rules: 'ARRL RTTY Roundup Contest Rules', Version 3.0b "
    "(https://contests.arrl.org/ContestRules/RTTY-RU-Rules.pdf, linked from https://www.arrl.org/rtty-roundup; HTTP "
    f"Last-Modified 22 Aug 2024; fetched {FETCHED}), with the off-time paragraphs of ARRL's RTTY Roundup page that "
    "rule 1.3 points to. Token lists: ARRL Contest Multipliers List (contests.arrl.org/contestmultipliers.php?a=usa "
    f"and ?a=ve; 'Version: 1.2.0, Revised: May 12, 2023'; fetched {FETCHED}), generated by "
    f"docs/research/gen_arrlrtty.py: {len(STATES) - 1} states and DC (the list's 51 less Alaska and Hawaii, which are "
    f"DX here), {len(PROVINCES)} provinces and territories with Labrador (LB) beside NF. Dates: the rules' formula "
    f"('{S_FORMULA}'), the contest portal ('{S_PORTAL.split(' |')[0]}') and ARRL's contest calendar agree. Cabrillo "
    "CONTEST: ARRL-RTTY, from the logs the sponsor accepted and publishes (WA7BNM's registry agrees; WWROF's "
    "specification lists no name for this contest). Research: docs/research/arrlrtty_rules.md; raw sources: "
    "docs/research/arrlrtty_rules_2027.txt."
)

# The same sentences without their rule numbers, for the notes' prose.
Q_BANDS = sponsor("Use only the 3.5, 7, 14, 21, and 28 MHz bands.")
Q_MODE = sponsor("Use only the Radioteletype (RTTY) mode.")
Q_BAUDOT = sponsor("Baudot RTTY only")
Q_POINTS = sponsor("Each contact counts for one (1) point.")
Q_DUPES = sponsor("Contact each station only once per band.")
Q_ANYONE = sponsor("All stations may contact any other station.")
Q_WVE_SENDS = sponsor("W/VE stations send a signal report and their state or province.")
Q_DX_SENDS = sponsor("DX stations send a signal report and serial number beginning with 1.")
Q_ONCE = sponsor("Multipliers count only once, not once per band.")
Q_MOBILES = sponsor(
    "contacts with aeronautical mobile and maritime mobile stations outside the US and Canada count for contact "
    "credit only.")
Q_M2_LOG = sponsor(
    "Multioperator, Two Transmitter (M2) category logs must indicate which transmitter makes each contact in the "
    "log.")
Q_MS_CHANGES = sponsor("Stations are limited to a maximum of ten (10) band changes during any clock hour.")
Q_M2_CHANGES = sponsor("Each transmitter is limited to a maximum of Six (6) band changes in any clock hour.")
Q_FORM_OVERLAY = sponsor("Click on any overlay categories that describe your operation:")
Q_TWO_LONGEST = sponsor(
    "The log checking software will count the 2 longest breaks in your log and use those as the 2 off-times.")
Q_COMPLETE = sponsor(
    "Call signs and exchange information must be sent, received, acknowledged, and logged correctly for a "
    "complete contact.")
Q_REMOVED = sponsor("Contacts with an incorrectly received exchange are removed with no additional scoring penalty.")
Q_MS_POWER = sponsor("Power sub-categories include Low Power (MSLP) and High Power (MSHP).")

MODELLED = (
    f"AS MODELLED: 80, 40, 20, 15 and 10 m ('{Q_BANDS}'), RTTY only ('{Q_MODE}'; the portal: '{Q_BAUDOT}'): a row "
    f"in any other mode, digital or not, is an invalid-mode row. One point a contact ('{Q_POINTS}'); a station "
    f"counts once per band ('{Q_DUPES}'); anyone may work anyone ('{Q_ANYONE}'). Exchange: a report and, from the "
    "United States and Canada, a state or province; from everywhere else - Alaska, Hawaii, St. Paul and Sable "
    f"among it - a serial number that starts at 1 ('{Q_WVE_SENDS}' '{Q_DX_SENDS}'). Multipliers count once for "
    f"the log ('{Q_ONCE}'): DXCC entities from the worked callsign, except the United States and Canada, and none "
    f"for a /MM or /AM ('{Q_MOBILES}'); states and DC; provinces and territories with Labrador. Score = QSO points "
    f"x multipliers. Single operators: 24 of the 30 hours from the first contact ('{S_FIRST_CONTACT}'), and only "
    f"the two longest breaks of 30 minutes or more are off time ('{Q_TWO_LONGEST}' Of equal ones, the earlier: "
    f"'{S_FIRST_TWO}'); contacts after 24 hours stay in the log and earn nothing ('{S_AFTER_24}'). Multioperator "
    "entries have no limit."
)

OPEN_1 = (
    "OPEN QUESTION 1: The Limited Antennas overlay has no published Cabrillo token. "
    f"'{S_OVERLAY}' Neither the rules, the sponsor's pages, nor the CATEGORY-OVERLAY list of the Cabrillo "
    "specification they designate gives one, so the app offers no overlay and writes no CATEGORY-OVERLAY line. The "
    f"upload form asks the question itself ('{Q_FORM_OVERLAY} Limited Antennas (see rules)'): claim it there."
)

OPEN_2 = (
    "OPEN QUESTION 2: A maritime or aeronautical mobile with a US or Canadian callsign. "
    f"'{Q_MOBILES}' The app reads a station's side from its callsign, and a /MM or /AM suffix says nothing of "
    "where the ship is: DL1ABC/MM is a DX station that earns its point and no multiplier, as the rule says, but "
    "W1ABC/MM is read as a W/VE station, whose state or province counts. The rules do not say what such a station "
    "sends."
)

OPEN_3 = (
    f"OPEN QUESTION 3: Which modes are RTTY. The glossary says '{S_RTTY_DEF}', which reads wider than one mode; "
    f"the portal says '{Q_BAUDOT}' and the sponsor's page '{S_ONLY_RTTY}' The app counts the raw mode RTTY only, "
    "which the Cabrillo file codes RY as the rules ask; any other mode logged is not a contest contact here."
)

LIMIT_1 = (
    "KNOWN LIMITATION 1: The Cabrillo LOCATION: line is the ARRL/RAC section entered in Contest Setup, beside the "
    f"state or province sent; the upload form asks the same ('{S_FORM_LOCATION}'), and a DX entrant's is DX. The "
    "sponsor's published 2026 log of K0AD says LOCATION: MN. A log whose Setup was never given a section says DX."
)

LIMIT_2 = (
    "KNOWN LIMITATION 2: The transmitter column is always 0, and band changes are not counted. "
    f"'{Q_M2_LOG}' This app runs one radio and writes 0 on every QSO line, as the sponsor's published DX log of "
    f"DL1QW does. Nor does it count the limits on band changes ('{Q_MS_CHANGES}' '{Q_M2_CHANGES}'), or check "
    f"which power class a multi-operator category may enter ('{Q_MS_POWER}' The sponsor's category summary gives "
    "MS no QRP and M2 and MM High Power only): Contest Setup offers HIGH, LOW and QRP to every category. "
    "Single-operator entries are unaffected."
)

LIMIT_3 = (
    "KNOWN LIMITATION 3: A contact with a DX station whose serial number was not logged still scores. "
    f"'{Q_COMPLETE}' and '{Q_REMOVED}' The app never requires a received serial number, in any contest, so a DX "
    "row with the number left empty earns its point and its multiplier here, and the claimed score can run higher "
    "than the sponsor's. Copy the number on every DX contact; a W/VE row without its state or province earns "
    "nothing, as it should."
)

NOTES = " ".join([HEAD, MODELLED, "OPEN QUESTIONS:", OPEN_1, OPEN_2, OPEN_3,
                  "KNOWN LIMITATIONS:", LIMIT_1, LIMIT_2, LIMIT_3])

# Typed caveats (Article 3), most severe first. `summary` is authored;
# `detail` is the prose above, the same string object - never retyped.
CAVEATS = [
    {"kind": "scoreAffecting",
     "summary": "A DX contact logged without its serial number still scores; the sponsor removes it",
     "detail": LIMIT_3},
    {"kind": "ruleInference",
     "summary": "No Limited Antennas overlay line is written - claim the overlay on ARRL's upload form",
     "detail": OPEN_1},
    {"kind": "ruleInference",
     "summary": "A /MM or /AM station with a US or Canadian callsign is treated as a W/VE station",
     "detail": OPEN_2},
    {"kind": "ruleInference",
     "summary": "Only rows logged as RTTY count; the portal says Baudot RTTY only",
     "detail": OPEN_3},
    {"kind": "cosmetic",
     "summary": "Cabrillo LOCATION: is the ARRL/RAC section you give Contest Setup; with none given it says DX",
     "detail": LIMIT_1},
    {"kind": "cosmetic",
     "summary": "Multi-operator entries: the transmitter column is always 0; band changes and power classes are not checked",
     "detail": LIMIT_2},
]
for c in CAVEATS:
    assert c["detail"] in NOTES
assert len({c["detail"] for c in CAVEATS}) == len(CAVEATS)
assert NOTES.startswith("verified: partial")
assert NOTES.count("OPEN QUESTION") == NOTES.upper().count("OPEN QUESTION") == 4  # the heading and three items
assert NOTES.count("KNOWN LIMITATION") == NOTES.upper().count("KNOWN LIMITATION") == 4
assert NOTES.endswith(LIMIT_3), "something follows the last marked item"
ORDER = ["exportBlocking", "scoreAffecting", "ruleInference", "provenance", "cosmetic"]
assert [c["kind"] for c in CAVEATS] == sorted((c["kind"] for c in CAVEATS), key=ORDER.index)

# --- The contest --------------------------------------------------------------

WVE = {"kind": "dxccIn", "codes": WVE_CODES}
ANYONE = {"kind": "always"}
ONCE = {"wve": "once", "dx": "once"}


def received(class_id, term, plural, set_id):
    return {"id": class_id, "term": term, "termPlural": plural,
            "resolvers": [{"kind": "receivedToken", "element": "location", "set": set_id}],
            "counting": ONCE, "roster": set_id, "layout": "tokens"}


contest = {
    "schemaVersion": 2,
    "id": "arrlrtty",
    "name": "ARRL RTTY Roundup",
    "family": "dx",
    "sponsor": "ARRL",
    "notes": NOTES,
    "caveats": CAVEATS,
    "schedule": [{"start": START, "end": END}],
    "bands": ["80m", "40m", "20m", "15m", "10m"],
    "modeClasses": ["digital"],
    "allowedRawModes": ["RTTY"],
    "cqLabel": "RU",
    "tokenSets": [
        token_set("states", "state", "states", STATES),
        token_set("provinces", "province", "provinces", PROVINCES),
    ],
    # Who sends what. First match wins: the United States and Canada are
    # W/VE; everything else - Alaska, Hawaii, St. Paul and Sable among it - DX.
    "sides": [
        {"id": "wve", "label": "W/VE", "predicate": WVE, "workedPredicate": WVE},
        {"id": "dx", "label": "DX (including KH6, KL7, CY9 and CY0)", "predicate": ANYONE, "workedPredicate": ANYONE},
    ],
    "exchange": [
        {"id": "rst", "kind": "rst", "sentBy": {"wve": {}, "dx": {}}, "cabrilloWidth": 3},
        {"id": "location", "kind": "token", "label": "State/Province", "shortLabel": "St/Pr",
         "sentBy": {"wve": {"sets": ["states", "provinces"]}},
         "fixed": True, "required": True, "cabrilloWidth": 6, "prefill": ["callHistory", "stationMemory"]},
        # "serial number beginning with 1": the log's own count, never offered.
        {"id": "serial", "kind": "serial", "label": "Nr", "sentBy": {"dx": {}},
         "fixed": False, "required": True, "cabrilloWidth": 4},
    ],
    "multipliers": [
        {"id": "country", "term": "DXCC entity", "termPlural": "DXCC entities",
         # The DXCC list, found through cty, as the other ARRL files do it.
         "resolvers": [{"kind": "dxccEntity", "from": "callsign", "list": "arrlViaCTY",
                        "exclude": WVE_CODES, "unlessSuffix": ["MM", "AM"]}],
         "counting": ONCE, "layout": "workedOnly"},
        received("state", "state", "states", "states"),
        received("province", "province", "provinces", "provinces"),
    ],
    "points": [{"points": 1}],
    "dupe": {"scope": "band", "locationSensitive": False},
    "operatingTime": {"maxMinutes": 24 * 60, "minOffMinutes": 30, "appliesTo": {"operator": "SINGLE-OP"},
                      "maxOffPeriods": 2},
    "categories": {
        "operator": ["SINGLE-OP", "MULTI-OP", "CHECKLOG"],
        "assisted": ["NON-ASSISTED", "ASSISTED"],
        "power": ["HIGH", "LOW", "QRP"],
        "band": ["ALL"],
        "mode": ["RTTY"],
        "transmitter": ["ONE", "TWO", "UNLIMITED"],
    },
    "cabrillo": {"contest": CABRILLO_CONTEST, "location": "section", "transmitterColumn": True,
                 "categoryMode": "RTTY"},
}

assert re.fullmatch(r"[A-Z0-9-]{1,32}", contest["cabrillo"]["contest"])
tokens = [t["abbr"] for s in contest["tokenSets"] for t in s["tokens"]]
assert len(tokens) == len(set(tokens)) == ROSTER

with open(OUT, "w", encoding="utf-8") as f:
    json.dump(contest, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(f"wrote {os.path.normpath(OUT)}: {len(STATES) - 1} states + DC and {len(PROVINCES)} provinces = {ROSTER}; "
      f"{START} to {END}; logs due {DUE}; notes {len(NOTES)} characters, {len(CAVEATS)} caveats; "
      "no call history file mapped (see arrlrtty_rules.md, section 15)")
