#!/usr/bin/env python3
"""Generate Resources/Contests/arrldxcw.json and arrldxssb.json — the ARRL
International DX Contest, CW and Phone.

Per CONSTITUTION.md Article 2 nothing here is recalled: every rule sentence
the files depend on is asserted against the banked sponsor text before either
file is written, the state and province list is parsed from the sponsor's own
Multipliers List and cross-checked against the sponsor's paper checklist, and
the dates are computed from the sponsor's formula and compared with the dates
the sponsor prints (Article 19). A drifted bank cannot regenerate these files.

ONE TEMPLATE, TWO FILES. The sponsor publishes one rules document for both
weekends ("One contest period is CW-only and one is Phone-only"), so both
files come out of `build()` below and the script asserts that they differ in
exactly these key paths and no others:

    id, name, modeClasses, schedule, cabrillo.contest, cabrillo.categoryMode,
    notes (the mode's own sentences: the formula, the dates, the portal URL)

WHAT IS UNUSUAL HERE, so the next reader is not surprised:

1. TWO SIDES THAT RECEIVE DIFFERENT THINGS. "W/VE stations send a signal
   report and their state or province ... DX stations send a signal report
   and power as a number or abbreviation." A W/VE entrant's row holds a power
   (`power`), a DX entrant's a state or province (`location`). `pairing`
   makes W/VE-to-W/VE and DX-to-DX contacts out of scope, never zero-point.

2. ALASKA AND HAWAII ARE DX. "Hawaii (KH6), Alaska (KL7), St. Paul Is. (CY9),
   and Sable Is. (CYØ) stations participate as DX stations." So the state
   set is the Multipliers List's 51 rows less AK and HI: 48 states and DC.
   The side predicate lists the two W/VE entity codes (291, 1), which leaves
   110, 6, 252 and 211 on the DX side without naming them.

3. NEWFOUNDLAND AND LABRADOR ARE TWO. "although VO1 and VO2 are officially a
   single province, they are counted separately in this contest by reason of
   tradition" — NF and LB, 14 Canadian multipliers, 63 in all.

4. THE CHECKLIST AND THE LIST DISAGREE ON TWO SPELLINGS. The paper summary
   sheet ("Rev 03/2022") prints PEI and NWT; the Multipliers List ("Revised:
   May 12, 2023") prints PE and NT. Rule 4.2.1 names the list, so the list
   ships and the script asserts that these two are the only differences.

5. THE W/VE MULTIPLIER READS cty.csv, NOT THE ARRL LIST'S PREFIX RANGES
   (`list: arrlViaCTY`). The ARRL list is the authority for what an entity
   is, but its printed ranges do not place real contest callsigns — RU1A,
   the rules' own example call, resolves to nothing, and an AH6 lands in the
   United States. cty.csv places them, and `arrlViaCTY` credits each of its
   six records that are not DXCC entities (Sicily, African Italy, Shetland,
   Bear Island, European Turkey, 4U1V) as the DXCC entity whose code it
   carries — where `arrlPlusWAE`, CQ WW's list, would count each as its own
   multiplier. See arrldx_rules.md, section 14.

Sources (all banked beside this script):

  arrldx_rules_2026.txt   rules v2.0, arrl.org/arrl-dx, the Multipliers List,
                          the paper summary sheets and log sheet, the Cabrillo
                          specification pages, the upload form (2026-08-17)
  arrldx_rules_v2.0.pdf   the rules PDF itself (sha256 checked below)
  arrldx_rules_2027.txt   the 2027 portal pages, calendar and Multipliers
                          List, the PDF re-fetch record (2026-12-07)

  See arrldx_rules.md.

Run:  python3 docs/research/gen_arrldx.py
"""

import hashlib
import json
import os
import re
import sys
from datetime import date, datetime, timedelta, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import contest_callhistory  # noqa: E402

CONTESTS = os.path.normpath(os.path.join(HERE, "..", "..", "Resources", "Contests"))

BANKED = "2026-08-17"
REFETCHED = "2026-12-07"
YEAR = 2027


def read(name):
    with open(os.path.join(HERE, name), encoding="utf-8") as f:
        return f.read()


def squash(text):
    return re.sub(r"\s+", " ", text)


def section(text, start, end=None):
    """The text from the line that starts with `start` up to the next `end` marker.

    `end` is matched anywhere, not only at a line start: pdftotext leaves a
    form feed in front of the marker that follows a PDF's last page."""
    a = text.index("\n" + start) + 1
    b = text.index(end, a + len(start)) if end else len(text)
    return text[a:b]


BANK_2026 = read("arrldx_rules_2026.txt")
BANK_2027 = read("arrldx_rules_2027.txt")

RULES = section(BANK_2026, "[1] https://contests.arrl.org/ContestRules/DX-Rules.pdf", "[2] https://www.arrl.org/arrl-dx")
RULES_FLAT = squash(RULES)
CABRILLO_FLAT = squash(section(BANK_2026, "[7] WWROF Cabrillo specification", "[8] https://contest-log-submission"))


def quote(sentence, source=RULES_FLAT):
    """A sponsor sentence, returned only if the bank still carries it."""
    assert squash(sentence) in source, f"sponsor sentence not in the bank: {sentence!r}"
    return sentence


# ---------------------------------------------------------------------------
# 1. The rules document is the one banked, and it has not changed.
# ---------------------------------------------------------------------------

assert "ARRL International DX Contest Rules Version 2.0" in RULES_FLAT
PDF_SHA = "bd87f1b3f635c4cd25c8d80f4b0ca06dca0a4a0f10c819289634492ae1fefee9"
with open(os.path.join(HERE, "arrldx_rules_v2.0.pdf"), "rb") as f:
    assert hashlib.sha256(f.read()).hexdigest() == PDF_SHA, "the banked rules PDF is not the one this script was written against"
assert PDF_SHA in BANK_2027 and f"UNCHANGED AS OF {REFETCHED}" in BANK_2027, "the re-fetch record is missing"
assert "Mon, 03 Mar 2025 16:56:12 GMT" in BANK_2026 and "Mon, 03 Mar 2025 16:56:12 GMT" in BANK_2027

# Every sentence the files stand on, in the sponsor's words.
Q_PERIOD = quote("Contest Period: Begins 0000 UTC Saturday and runs through 2359 UTC Sunday.")
Q_NO_TIME_LIMIT = quote("There are no operating time restrictions in any category.")
Q_BANDS = quote("Use only the 1.8, 3.5, 7, 14, 21, and 28 MHz bands.")
Q_MODES = quote("Use only CW during the CW weekend and Phone during the Phone weekend.")
Q_MODE_CREDIT = quote("Contacts count for contest credit only on CW during the CW weekend and only on Phone during the Phone weekend.")
Q_PAIRING = quote("W/VE stations may only contact DX stations. DX stations may only contact W/VE stations.")
Q_AS_DX = quote("Hawaii (KH6), Alaska (KL7), St. Paul Is. (CY9), and Sable Is. (CYØ) stations participate as DX stations.")
Q_ONCE_PER_BAND = quote("Contact each station only once per band.")
Q_WVE_SENDS = quote("W/VE stations send a signal report and their state or province.")
Q_LIST_NAMED = quote("(See the ARRL Contest Multipliers List for a list of abbreviations.)")
Q_DX_SENDS = quote("DX stations send a signal report and power as a number or abbreviation.")
Q_POINTS = quote("QSO points: Each contact counts for three (3) points.")
Q_MULT_SCOPE = quote("Multipliers count once per band.")
Q_WVE_MULTS = quote("W/VE stations count DXCC entities (except USA and Canada)")
Q_DX_MULTS = quote("DX stations count US states, the District of Columbia (DC), and Canadian Provinces and Territories plus Labrador (LB).")
Q_VO = quote("although VO1 and VO2 are officially a single province, they are counted separately in this contest by reason of tradition.")
Q_KH6_KL7 = quote("Hawaii (KH6) and Alaska (KL7) count as DXCC entities.")
Q_FINAL = quote("Final score equals the total QSO points times the total multipliers contacted.")
Q_CALLS = quote("Call signs must indicate the DXCC entity of operation.")
Q_MOBILES = quote("In contests in which DX stations may be worked by W/VE stations, contacts with aeronautical mobile and maritime mobile stations outside the US and Canada count for contact credit only.")
Q_SINGLE_BAND = quote("Only contacts from the band of entry are counted towards the final score. Contacts from other bands will be used for log-checking but will not result in log-checking penalties.")
Q_SINGLE_BAND_LOG = quote("If contacts are made on other bands, they must be included in the log.")
Q_OVERLAY = quote("Any Single Operator, Single Operator Unlimited, Single Operator Single Band or Single Operator Unlimited Single Band entrant can enter using the Limited Antennas Overlay.")
Q_MS_CHANGES = quote("Multioperator, Single Transmitter stations are limited to ten (10) band changes per clock hour")
Q_M2_CHANGES = quote("Multioperator, Two Transmitter stations are limited to six (6) band changes per clock hour per transmitter.")
Q_M2_LOG = quote("Multioperator, Two Transmitter (M2) category logs must indicate which transmitter makes each contact in the log.")
Q_DEADLINE = quote("Logs are due SEVEN (7) days after the event is over at 2359 UTC.")
Q_CABRILLO = quote("The official ARRL format for electronic logs is the Cabrillo format (wwrof.org/cabrillo).")
Q_WVE_DEFINED = quote("W/VE stations: stations operating in the United States and District of Columbia with the exception of Alaska and Hawaii, and stations operating within the Canadian provinces and territories with the exception of the DXCC entities St Paul Island and Sable Island.")
# The rules' two sample contacts: the only power words the sponsor prints.
quote("Answer: 59 KW")
quote("CQer: N2IC 599 500")
quote("Answer: 599 NM")

# The Cabrillo specification the rules designate (ELOG.1), not the sponsor's own page.
Q_LOCATION = quote("For USA and Canada stations LOCATION must be the ARRL section abbreviation. For foreign stations LOCATION must be ‘DX’.", CABRILLO_FLAT)
Q_TEMPLATE = quote("QSO: 3799 PH 1999-03-06 0711 HC8N 59 700 W1AW 59 CT 0", CABRILLO_FLAT)
quote("QSO: freq mo date time call rst exch call rst exch t", CABRILLO_FLAT)
OVERLAY_TOKENS = ["CLASSIC", "ROOKIE", "TB-WIRES", "YOUTH", "NOVICE-TECH", "YL"]
assert squash("CATEGORY-OVERLAY: " + " ".join(OVERLAY_TOKENS)) in CABRILLO_FLAT, "the specification's overlay list moved"
for token in ("ARRL-DX-CW", "ARRL-DX-SSB"):
    assert re.search(rf"(?m)^{token}$", BANK_2026), f"{token} is not in the Cabrillo specification's CONTEST list"
# The paper summary sheets name the three transmitter classes in Cabrillo's own words.
assert "Number of Transmitters used: One" in squash(BANK_2026) and "Two Unlimited" in squash(BANK_2026)
# The upload form asks for the overlay itself (seen on the 160 Meter form; the DX form was not being served).
assert "Click on any overlay categories that describe your operation:\nLimited Antennas (see rules)" in BANK_2027
assert "Log Submission - 160M Contest" in BANK_2027


# ---------------------------------------------------------------------------
# 2. Dates: the formula, and what the sponsor prints (Article 19).
# ---------------------------------------------------------------------------

def full_weekend(year, month, nth):
    """The Saturday of the nth weekend whose Saturday and Sunday both fall in the month."""
    day, seen = date(year, month, 1), 0
    while True:
        if day.weekday() == 5 and (day + timedelta(days=1)).month == month:
            seen += 1
            if seen == nth:
                return day
        day += timedelta(days=1)


def portal(marker_from, marker_to):
    return section(BANK_2027, marker_from, marker_to)


CALENDAR = portal("[C] https://contests.arrl.org/calendar.php", "[D] https://contests.arrl.org/contestmultipliers.php")
header = next(line for line in CALENDAR.split("\n") if line.startswith("Contest\t"))
assert [c.strip() for c in header.split("\t")][:3] == ["Contest", "2026", str(YEAR)], header


def calendar_cell(label):
    row = next(line for line in CALENDAR.split("\n") if line.startswith(label + " \t"))
    return [c.strip() for c in row.split("\t")][2]


def window(mode):
    saturday = full_weekend(YEAR, mode["month"], mode["nth"])
    sunday = saturday + timedelta(days=1)
    due = sunday + timedelta(days=7)
    assert saturday.weekday() == 5 and sunday.month == saturday.month
    page = portal(mode["portalFrom"], mode["portalTo"])
    printed = f"{YEAR}: 0000Z, {saturday:%b} {saturday.day} - 2359Z, {sunday:%b} {sunday.day}"
    assert printed in page, f"the portal does not print {printed!r}: formula and printed date disagree"
    printed_due = f"Logs due: 2359Z {due:%b} {due.day}"
    assert printed_due in page, f"the portal does not print {printed_due!r}"
    cell = f"{saturday:%b} {saturday.day}-{sunday.day}"
    assert calendar_cell(mode["calendarRow"]) == cell, (calendar_cell(mode["calendarRow"]), cell)
    quote(mode["formula"])
    start = datetime(saturday.year, saturday.month, saturday.day, tzinfo=timezone.utc)
    # "runs through 2359 UTC Sunday": the 2359 minute is inside, so the window
    # closes at 2400 — the repo's convention for every "2359Z" ending.
    end = start + timedelta(days=2)
    return {"saturday": saturday, "sunday": sunday, "due": due, "printed": printed, "printedDue": printed_due,
            "cell": cell, "start": start, "end": end}


# ---------------------------------------------------------------------------
# 3. The state and province list.
# ---------------------------------------------------------------------------

def multiplier_rows(bank, marker, heading, last_abbr):
    """(name, abbr) rows of one Multipliers List page, as printed."""
    text = bank[bank.index(marker):]
    lines = text.split("\n")
    start = next(i for i, line in enumerate(lines) if line.strip() == heading)
    rows = []
    for line in lines[start + 1:]:
        cells = [c.strip() for c in line.split("\t") if c.strip()]
        if len(cells) != 2 or not re.fullmatch(r"[A-Z]{2}", cells[1]):
            break
        rows.append((cells[0], cells[1]))
    assert rows and rows[-1][1] == last_abbr, (heading, rows[-1:] if rows else None)
    return rows


USA = multiplier_rows(BANK_2027, "--- ?a=usa ---", "United States", "WY")
CANADA = multiplier_rows(BANK_2027, "--- ?a=ve ---", "Canada", "YT")
# Unchanged since the first bank (Article 20: a moved list is a recorded diff, not a silent one).
assert USA == multiplier_rows(BANK_2026, "--- ?a=usa ---", "United States", "WY"), "the US list changed between banks"
assert CANADA == multiplier_rows(BANK_2026, "--- ?a=ve ---", "Canada", "YT"), "the Canadian list changed between banks"
assert "Version: 1.2.0, Revised: May 12, 2023" in section(BANK_2027, "--- ?a=usa ---", "--- ?a=ve ---")

assert len(USA) == 51, f"expected 50 states + DC, got {len(USA)}"
assert len({a for _, a in USA}) == 51 and len({n for n, _ in USA}) == 51
assert len(CANADA) == 14, f"expected 14 Canadian rows (NF and LB separate), got {len(CANADA)}: {CANADA}"
assert len({a for _, a in CANADA}) == 14
assert ("Labrador (VO2)", "LB") in CANADA and ("Newfoundland and Labrador (VO1/VO2)", "NF") in CANADA

# Alaska and Hawaii are DX stations here (Q_AS_DX, Q_WVE_DEFINED): never sent, never counted.
AS_DX = {"AK": "Alaska", "HI": "Hawaii"}
for abbr, name in AS_DX.items():
    assert (name, abbr) in USA
STATES = [(n, a) for n, a in USA if a not in AS_DX]
assert len(STATES) == 49 and ("District of Columbia", "DC") in STATES, "48 states + DC"
PROVINCES = list(CANADA)
ROSTER = len(STATES) + len(PROVINCES)
assert ROSTER == 63, f"expected 63 DX-side multipliers, got {ROSTER}"
assert not {a for _, a in STATES} & {a for _, a in PROVINCES}, "a token is in both sets"

# The sponsor's paper checklist (the DX entrant's summary sheet) — the same 63.
SHEET = section(BANK_2026, "--- https://www.arrl.org/files/file/Contest%20Forms/dxcw-non-wve%202022.pdf ---",
                "--- https://www.arrl.org/files/file/Contest%20Forms/dxcw-wve%202022.pdf ---")
grid = SHEET[SHEET.index("160   80   40   20   15   10"):]
CHECKLIST = []
for line in grid.split("\n")[1:]:
    for name, abbr in re.findall(r"([A-Za-z][A-Za-z0-9.,Ø ]*?)\s+([A-Z]{2,3})(?=\s|$)", line):
        name = re.sub(r"^(V[EOY][0-9Ø],?\s+)+", "", name).strip()
        CHECKLIST.append((name, abbr))
assert len(CHECKLIST) == 63, f"expected 63 checklist rows, got {len(CHECKLIST)}: {CHECKLIST}"
# The checklist's two spellings the list does not use; nothing else may differ.
SHEET_SPELLINGS = {"PEI": "PE", "NWT": "NT"}
sheet_abbrs = {a for _, a in CHECKLIST}
list_abbrs = {a for _, a in STATES} | {a for _, a in PROVINCES}
assert sheet_abbrs - list_abbrs == set(SHEET_SPELLINGS), sheet_abbrs - list_abbrs
assert list_abbrs - sheet_abbrs == set(SHEET_SPELLINGS.values()), list_abbrs - sheet_abbrs
assert {SHEET_SPELLINGS.get(a, a) for a in sheet_abbrs} == list_abbrs
# The 49 state rows agree name for name; the checklist has neither Alaska nor Hawaii.
assert {(n, a) for n, a in CHECKLIST if a in {x for _, x in STATES}} == set(STATES)
assert not sheet_abbrs & set(AS_DX)
assert ("Newfoundland", "NF") in CHECKLIST and ("Labrador", "LB") in CHECKLIST


def token_set(set_id, term, plural, rows):
    return {"id": set_id, "term": term, "termPlural": plural,
            "tokens": [{"abbr": abbr, "name": name} for name, abbr in sorted(rows, key=lambda r: r[1])]}


# ---------------------------------------------------------------------------
# 4. The marked items. Mode-neutral, so the twins' caveats are identical.
#    `detail` of each caveat is one of these bodies, copied (Article 3).
# ---------------------------------------------------------------------------

KL_SINGLE_BAND = (
    "A SINGLE-BAND ENTRANT'S SCORE COUNTS EVERY BAND IN THE LOG. '" + Q_SINGLE_BAND + "' (HCAT.3.5), and "
    "'" + Q_SINGLE_BAND_LOG + "' (HCAT.3.1). The app scores every row whatever CATEGORY-BAND says, so a "
    "single-band entry that also logged other bands shows, and claims, more than the sponsor will "
    "compute. All-band entrants are unaffected."
)
KL_LOCATION = (
    "A W/VE ENTRANT'S CABRILLO LOCATION LINE IS THE SECTION CONTEST SETUP IS GIVEN. The Cabrillo "
    "specification the rules designate says '" + Q_LOCATION + "' The exchange carries a state or "
    "province, not a section - Texas alone is three sections - so Contest Setup asks a W/VE entrant for "
    "the ARRL/RAC section beside the state or province sent, and the exporter writes it. A log whose "
    "Setup was never given one says DX; the sponsor's upload form also asks for 'Location During "
    "Contest'. DX entrants are unaffected: DX is their value."
)
KL_MULTI_OP = (
    "THE TRANSMITTER COLUMN IS ALWAYS 0 AND BAND CHANGES ARE NOT COUNTED. '" + Q_M2_LOG + "' (ELOG.5); "
    "this app runs one radio and writes 0 on every QSO line, the single-transmitter value of the "
    "specification's own template. Nor does it count the limits on band changes: '" + Q_MS_CHANGES + "' "
    "and '" + Q_M2_CHANGES + "' Single-operator entries are unaffected."
)
OQ_POWER = (
    "WHICH POWER WORDS, BESIDES A NUMBER, K AND KW? '" + Q_DX_SENDS + "' The rules' two sample contacts "
    "send 'KW' and '500' and no other abbreviation is named. The app accepts a whole number, alone or "
    "followed by W, K or KW, and a bare K or KW; QRP, a decimal such as 1.5K, a cut number such as 1TT "
    "and any other word are refused at entry, and are logged as the number they mean."
)
OQ_OVERLAY = (
    "THE LIMITED ANTENNAS OVERLAY HAS NO PUBLISHED CABRILLO TOKEN. '" + Q_OVERLAY + "' Neither the rules, "
    "the sponsor's pages nor the CATEGORY-OVERLAY list of the Cabrillo specification they designate ("
    + ", ".join(OVERLAY_TOKENS) + ") gives a token for it, so the app offers no overlay and writes no "
    "CATEGORY-OVERLAY line. The sponsor's upload form asks the question itself - 'Click on any overlay "
    "categories that describe your operation: Limited Antennas (see rules)' - as served on " + REFETCHED +
    " for the 160 Meter contest; the DX form was not being served and is unconfirmed. Claim the overlay "
    "on the upload form."
)
OQ_MOBILE = (
    "A MARITIME OR AERONAUTICAL MOBILE WITH A US OR CANADIAN CALLSIGN. '" + Q_MOBILES +
    "' (OPRG.5.1). The app reads a station's side from its callsign, the way the sponsor requires a "
    "callsign to be read ('" + Q_CALLS + "'), and a /MM or /AM suffix says nothing of where the ship is: "
    "DL1ABC/MM is a DX station that pays its three points and no multiplier, exactly as the rule says, "
    "but W1ABC/MM is read as a W/VE station - out of scope for a W/VE entrant, where the sponsor may "
    "credit the contact, and for a DX entrant an ordinary W/VE contact. The rules do not say what such a "
    "station sends or how it is credited."
)

KNOWN_LIMITATIONS = [KL_SINGLE_BAND, KL_LOCATION, KL_MULTI_OP]
OPEN_QUESTIONS = [OQ_POWER, OQ_OVERLAY, OQ_MOBILE]
MARKED = "".join(f" KNOWN LIMITATION {i}: {body}" for i, body in enumerate(KNOWN_LIMITATIONS, 1)) \
    + "".join(f" OPEN QUESTION {i}: {body}" for i, body in enumerate(OPEN_QUESTIONS, 1))

CAVEATS = [
    {"kind": "scoreAffecting",
     "summary": "Single-band entrants: the score counts every band in the log, not only the band of entry.",
     "detail": KL_SINGLE_BAND},
    {"kind": "ruleInference",
     "summary": "A received power is a whole number (alone or with W, K or KW), K or KW - log QRP, 1TT "
                "or 1.5K as the number.",
     "detail": OQ_POWER},
    {"kind": "ruleInference",
     "summary": "No Limited Antennas overlay line is written - claim the overlay on ARRL's upload form.",
     "detail": OQ_OVERLAY},
    {"kind": "ruleInference",
     "summary": "A /MM or /AM station with a US or Canadian callsign is treated as a W/VE station.",
     "detail": OQ_MOBILE},
    {"kind": "cosmetic",
     "summary": "Multi-operator entries: the transmitter column is always 0 and band changes are not "
                "counted.",
     "detail": KL_MULTI_OP},
    {"kind": "cosmetic",
     "summary": "W/VE entrants: the Cabrillo LOCATION line is the ARRL/RAC section you give Contest "
                "Setup; with none given it says DX.",
     "detail": KL_LOCATION},
]


# ---------------------------------------------------------------------------
# 5. The template.
# ---------------------------------------------------------------------------

MODES = [
    {
        "id": "arrldxcw", "name": "ARRL International DX Contest, CW", "modeClass": "cw",
        "cabrillo": "ARRL-DX-CW", "categoryMode": "CW", "word": "CW", "weekend": "CW-only",
        "formula": "CW: Third full weekend in February", "month": 2, "nth": 3,
        "portalURL": "https://contests.arrl.org/dxcw/", "calendarRow": "DX CW",
        "portalFrom": "[A] https://contests.arrl.org/dxcw/", "portalTo": "[B] https://contests.arrl.org/dxph/",
        "twin": "arrldxssb",
    },
    {
        "id": "arrldxssb", "name": "ARRL International DX Contest, Phone", "modeClass": "phone",
        "cabrillo": "ARRL-DX-SSB", "categoryMode": "SSB", "word": "Phone", "weekend": "Phone-only",
        "formula": "Phone: First full weekend in March", "month": 3, "nth": 1,
        "portalURL": "https://contests.arrl.org/dxph/", "calendarRow": "DX Phone",
        "portalFrom": "[B] https://contests.arrl.org/dxph/", "portalTo": "[C] https://contests.arrl.org/calendar.php",
        "twin": "arrldxcw",
    },
]
quote("One contest period is CW-only and one is Phone-only.")

# The N1MM community's call history file for each weekend, by the columns
# that carry each piece of the exchange (hint data, never a rule - banked in
# n1mm_contest_callhistory_verify.json, read through contest_callhistory.py).
# A W/VE row of the file has a State, a DX row a Power; the file's second
# !!Order!! line drops the Power column for the W/VE rows under it.
CALL_HISTORY = {
    "arrldxcw": {"location": ["State"], "power": ["Power"]},
    "arrldxssb": {"location": ["State"], "power": ["Power"]},
}

WVE_CODES = [291, 1]  # ADIF/DXCC entity codes: United States of America, Canada


def iso(moment):
    return moment.strftime("%Y-%m-%dT%H:%M:%SZ")


def notes(mode, w):
    return (
        f"ARRL International DX Contest, {mode['word']} - the {mode['weekend']} weekend of a contest whose "
        "one rules document governs both: 'ARRL International DX Contest Rules', 'Version 2.0' "
        "('Categories ... Version 2.0 - 04 Jan 2024'), https://contests.arrl.org/ContestRules/DX-Rules.pdf, "
        f"HTTP Last-Modified 3 March 2025, fetched {BANKED} and re-fetched byte-identical on {REFETCHED}. "
        f"The {YEAR} dates are the sponsor's own page {mode['portalURL']} and calendar "
        f"(https://contests.arrl.org/calendar.php), fetched {REFETCHED}; the state and province list is the "
        "ARRL Contest Multipliers List the rules name (https://contests.arrl.org/contestmultipliers.php, "
        f"'Revised: May 12, 2023', fetched {REFETCHED}). This file and {mode['twin']}.json are generated "
        "from one template by docs/research/gen_arrldx.py and differ in mode, name, dates and Cabrillo "
        "contest name only; research in docs/research/arrldx_rules.md. "
        "verified: partial - every rule below is in the sponsor's own words and current; partial for the "
        "three things the sponsor's text does not settle and the three this app cannot yet do, each marked "
        "at the end. "
        f"WINDOW: '{mode['formula']}', '{Q_PERIOD}' The sponsor prints '{w['printed']}' and the calendar "
        f"'{w['cell']}', which is the weekend the formula gives (Article 19): 0000 UTC {w['saturday'].day} "
        f"{w['saturday']:%B} to 2400 UTC {w['sunday'].day} {w['sunday']:%B} {YEAR}. '{Q_NO_TIME_LIMIT}' "
        f"'{w['printedDue']}' - '{Q_DEADLINE}' - at contest-log-submission.arrl.org. "
        f"TWO SIDES: '{Q_PAIRING} {Q_AS_DX}' A contact inside one side is out of scope - no points, no "
        "multiplier, and not a dupe - never a zero-point row. A worked station's side is its callsign's "
        f"(cty.csv; the United States and Canada are W/VE, everything else is DX): '{Q_CALLS}' "
        f"EXCHANGE: '{Q_WVE_SENDS}' '{Q_DX_SENDS}' So a W/VE entrant's row holds a report and a power, a DX "
        "entrant's a report and a state or province. "
        f"POINTS: '{Q_POINTS}' "
        f"MULTIPLIERS: '{Q_MULT_SCOPE}' '{Q_WVE_MULTS}'; '{Q_KH6_KL7}' The entity is the worked callsign's, "
        "found through cty.csv; that file's six records that are not DXCC entities - Sicily, African Italy, "
        "Shetland, Bear Island, European Turkey and the Vienna International Centre - are credited as the "
        "DXCC entity they belong to (Italy, Italy, Scotland, Svalbard, Turkey, Austria), never as "
        f"multipliers of their own. '{Q_DX_MULTS}' - {ROSTER} on each band: "
        f"the list's {len(USA)} United States rows less Alaska and Hawaii, which are DX here, so "
        f"{len(STATES) - 1} states and DC, and {len(PROVINCES)} Canadian rows, '{Q_VO}' (NF and LB). DC IS ITS "
        "OWN MULTIPLIER. The abbreviations are the Multipliers List's; the sponsor's paper checklist ('Rev "
        "03/2022') prints PEI and NWT where the list prints PE and NT, the rules name the list, and the "
        "checklist's two spellings are refused at entry. "
        f"DUPES: '{Q_ONCE_PER_BAND}' BANDS: '{Q_BANDS}' MODE: '{Q_MODE_CREDIT}' - a row in any other mode is "
        "an invalid-mode row, not a zero-point one. "
        f"MOBILES: '{Q_MOBILES}' - a /MM or /AM call pays its three points and no "
        "multiplier. "
        f"NO bonus stations and NO final-score multiplier: '{Q_FINAL}' "
        f"CABRILLO: CONTEST is {mode['cabrillo']}, from the CONTEST list of the specification the rules "
        f"designate ('{Q_CABRILLO}'), whose own example line is this contest's: '{Q_TEMPLATE}'. "
        "Nothing may follow the last marked item below: each caveat's detail is one item's body, copied."
        + MARKED
    )


def build(mode):
    w = window(mode)
    contest = {
        "schemaVersion": 2,
        "id": mode["id"],
        "name": mode["name"],
        "family": "dx",
        "sponsor": "American Radio Relay League (ARRL), contests.arrl.org",
        "schedule": [{"start": iso(w["start"]), "end": iso(w["end"])}],
        "bands": ["160m", "80m", "40m", "20m", "15m", "10m"],
        "modeClasses": [mode["modeClass"]],
        "tokenSets": [
            token_set("states", "state", "states", STATES),
            token_set("provinces", "province", "provinces", PROVINCES),
        ],
        # First match wins: a callsign in the United States or Canada is W/VE,
        # everything else — Alaska, Hawaii, St. Paul and Sable among it — is DX.
        "sides": [
            {"id": "wve", "label": "W/VE",
             "predicate": {"kind": "dxccIn", "codes": WVE_CODES},
             "workedPredicate": {"kind": "dxccIn", "codes": WVE_CODES}},
            {"id": "dx", "label": "DX (including KH6, KL7, CY9 and CY0)",
             "predicate": {"kind": "always"}, "workedPredicate": {"kind": "always"}},
        ],
        "exchange": [
            {"id": "rst", "kind": "rst", "sentBy": {"wve": {}, "dx": {}}, "cabrilloWidth": 3},
            {"id": "location", "kind": "token", "label": "State/Province", "shortLabel": "St/Pr",
             "sentBy": {"wve": {"sets": ["states", "provinces"]}},
             "fixed": True, "cabrilloWidth": 6, "prefill": ["callHistory", "stationMemory"]},
            {"id": "power", "kind": "power", "label": "Power", "shortLabel": "Pwr",
             "sentBy": {"dx": {}},
             "fixed": True, "cabrilloWidth": 6, "prefill": ["callHistory", "stationMemory"]},
        ],
        "multipliers": [
            {"id": "country", "term": "DXCC entity", "termPlural": "DXCC entities",
             "resolvers": [{"kind": "dxccEntity", "from": "callsign", "list": "arrlViaCTY",
                            "exclude": WVE_CODES, "unlessSuffix": ["MM", "AM"]}],
             "counting": {"wve": "perBand"}, "layout": "workedOnly"},
            {"id": "state", "term": "state", "termPlural": "states",
             "resolvers": [{"kind": "receivedToken", "element": "location", "set": "states"}],
             "counting": {"dx": "perBand"}, "roster": "states"},
            {"id": "province", "term": "province", "termPlural": "provinces",
             "resolvers": [{"kind": "receivedToken", "element": "location", "set": "provinces"}],
             "counting": {"dx": "perBand"}, "roster": "provinces"},
        ],
        "points": [{"points": 3}],
        "dupe": {"scope": "band"},
        "pairing": {"wve": ["dx"], "dx": ["wve"]},
        "categories": {
            "operator": ["SINGLE-OP", "MULTI-OP", "CHECKLOG"],
            "assisted": ["NON-ASSISTED", "ASSISTED"],
            "power": ["HIGH", "LOW", "QRP"],
            "band": ["ALL", "160M", "80M", "40M", "20M", "15M", "10M"],
            "transmitter": ["ONE", "TWO", "UNLIMITED"],
        },
        "cabrillo": {"contest": mode["cabrillo"], "location": "section", "transmitterColumn": True,
                     "categoryMode": mode["categoryMode"]},
        "notes": notes(mode, w),
        "caveats": CAVEATS,
    }
    if mode["id"] in CALL_HISTORY:
        contest["sources"] = {
            "callHistory": contest_callhistory.source(mode["id"], CALL_HISTORY[mode["id"]], contest["exchange"]),
        }
    check(contest, mode, w)
    return contest, w


def check(contest, mode, w):
    text = contest["notes"]
    assert "verified: partial" in text
    # Case-insensitively too: the app's readers find the first marker that way,
    # so the prose above the marked items must never spell one out.
    assert text.count("KNOWN LIMITATION") == text.upper().count("KNOWN LIMITATION") == len(KNOWN_LIMITATIONS) == 3
    assert text.count("OPEN QUESTION") == text.upper().count("OPEN QUESTION") == len(OPEN_QUESTIONS) == 3
    assert f"fetched {REFETCHED}" in text and f"fetched {BANKED}" in text
    for caveat in contest["caveats"]:
        assert caveat["detail"] in text, "caveat detail is not copied from the notes"
    assert len({c["detail"] for c in contest["caveats"]}) == len(contest["caveats"]) == len(KNOWN_LIMITATIONS) + len(OPEN_QUESTIONS)
    assert text.endswith(OPEN_QUESTIONS[-1]), "something follows the last marked item"
    kinds = [c["kind"] for c in contest["caveats"]]
    order = ["exportBlocking", "scoreAffecting", "ruleInference", "provenance", "cosmetic"]
    assert kinds == sorted(kinds, key=order.index), "caveats are listed most severe first"
    tokens = [t["abbr"] for s in contest["tokenSets"] for t in s["tokens"]]
    assert len(tokens) == len(set(tokens)) == ROSTER
    assert contest["schedule"] == [{"start": iso(w["start"]), "end": iso(w["end"])}]
    assert w["end"] - w["start"] == timedelta(hours=48)
    assert re.fullmatch(r"[A-Z0-9-]{1,32}", contest["cabrillo"]["contest"])


def differing_paths(a, b, prefix=""):
    if isinstance(a, dict) and isinstance(b, dict):
        out = []
        for key in sorted(set(a) | set(b)):
            path = f"{prefix}.{key}" if prefix else key
            if key not in a or key not in b:
                out.append(path)
            else:
                out += differing_paths(a[key], b[key], path)
        return out
    return [] if a == b else [prefix]


built = [build(mode) for mode in MODES]
(cw, cw_window), (ssb, ssb_window) = built
# Each weekend names its own call history file: same columns, its own prefix and token.
TWIN_DIFFERENCES = ["cabrillo.categoryMode", "cabrillo.contest", "id", "modeClasses", "name", "notes", "schedule",
                    "sources.callHistory.filePrefix", "sources.callHistory.token"]
assert differing_paths(cw, ssb) == TWIN_DIFFERENCES, differing_paths(cw, ssb)
assert cw["notes"][cw["notes"].index(" KNOWN LIMITATION 1:"):] == ssb["notes"][ssb["notes"].index(" KNOWN LIMITATION 1:"):]
# The formula's own answers for the target year, said once more in plain numbers.
assert (cw_window["saturday"], cw_window["sunday"]) == (date(2027, 2, 20), date(2027, 2, 21))
assert (ssb_window["saturday"], ssb_window["sunday"]) == (date(2027, 3, 6), date(2027, 3, 7))
assert (cw_window["due"], ssb_window["due"]) == (date(2027, 2, 28), date(2027, 3, 14))

os.makedirs(CONTESTS, exist_ok=True)
for contest, w in built:
    path = os.path.join(CONTESTS, contest["id"] + ".json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(contest, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(f"wrote {path}: {contest['schedule'][0]['start']} to {contest['schedule'][0]['end']}, "
          f"{len(contest['bands'])} bands, {contest['modeClasses'][0]}, {contest['cabrillo']['contest']}")
print(f"OK: rules v2.0 unchanged (sha256 {PDF_SHA[:12]}...); formula and printed dates agree for {YEAR}; "
      f"{len(STATES) - 1} states + DC and {len(PROVINCES)} Canadian rows = {ROSTER}, equal to the paper "
      f"checklist but for PEI/NWT; the twins differ only in {', '.join(TWIN_DIFFERENCES)}.")
