#!/usr/bin/env python3
"""Generate Resources/Contests/arrlsscw.json and arrlssssb.json - the ARRL
November Sweepstakes, CW and Phone, for the 2027 running.

Per CONSTITUTION.md Article 2 nothing here is typed that exists in a file: the
precedence letters, bands, points, operating-time numbers, dates, Cabrillo
names, category tokens, section list and W/VE entity codes are each parsed out
of a banked source and asserted. What IS authored here is the mapping from
the sponsor's words to the schema, and the notes.

WHAT IS UNUSUAL HERE, so the next reader is not surprised:

1. ONE TEMPLATE, TWO FILES. The sponsor writes one rules text for both
   weekends. `contest()` builds both files and `assert_twins()` fails unless
   they differ in exactly: id, name, modeClasses, cabrillo.contest,
   cabrillo.categoryMode (the mode's Cabrillo word, from the sponsor's own
   templates) and schedule. The notes and caveats speak of the pair and are
   byte-identical in both.

2. THE EXCHANGE'S CALL SIGN IS DECLARED, AND HAS NO CABRILLO COLUMN. The rules
   list five pieces and all five are elements, in send order: serial,
   precedence, call (`callEcho`), check, section. The entry row and the
   messages read the element - `{EXCH}` keys the station's own call between
   precedence and check - but the sponsor's QSO line carries each call once,
   in the column every Cabrillo line already has. So both files set
   `cabrillo.callEchoColumn: false`, and `columns()` counts the fields the
   exporter will write and `main()` asserts them equal to the sponsor's
   template: dropping that key, or DECLARE_CALL_ECHO without it, fails loudly
   (16 fields against the template's 14).

3. THE SECTION LIST IS THE APP'S BUILT-IN `sections` SET, not a copy. The list
   re-fetched for 2027 is compared with Resources/Data/arrl_sections.json and
   must be the same 85 abbreviations.

4. W/VE IS A LIST OF DXCC ENTITY CODES, read from the ARRL DXCC list by prefix
   column. Which entities belong is an inference (the notes' item 2), and one
   code - Guantanamo Bay - is there because of how the app's country file
   resolves KG4 callsigns, not because a sponsor sentence names it.

5. THE PRECEDENCE TABLE IS IN SCHEMA ORDER, NOT THE SPONSOR'S. School Club
   leads because its Cabrillo header is otherwise a Multioperator High Power
   one; the first matching row wins.

Sources (all in this directory): arrlss_rules_2027.txt (documents [1]-[8]),
arrl_dxcc_current_2026.txt. Write-up: arrlss_rules.md.

Run:  python3 docs/research/gen_arrlss.py
"""

import datetime
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import contest_callhistory  # noqa: E402
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
CONTESTS = os.path.join(ROOT, "Resources", "Contests")
YEAR = 2027
FETCHED = "2026-12-07"

# See the module docstring, item 2. The element is declared; the Cabrillo line
# gives it no column of its own (CabrilloSpec.callEchoColumn).
DECLARE_CALL_ECHO = True
CALL_ECHO_COLUMN = False


def read(*parts):
    with open(os.path.join(*parts), encoding="utf-8") as f:
        return f.read()


def ascii_quotes(s):
    for a, b in [("’", "'"), ("‘", "'"), ("“", '"'), ("”", '"'),
                 ("–", "-"), ("—", "-"), (" ", " "), ("Ø", "0")]:
        s = s.replace(a, b)
    return s


def flat(s):
    """Whitespace collapsed, typographic quotes and dashes made ASCII."""
    return re.sub(r"\s+", " ", ascii_quotes(s)).strip()


# ------------------------------------------------------------------ the bank

BANK = read(HERE, "arrlss_rules_2027.txt")
RULE = "=" * 100


def document(n):
    """The body of document [n]: between its ruled title and the next rule."""
    lines = BANK.split("\n")
    for i in range(1, len(lines) - 1):
        if lines[i].startswith(f"[{n}] ") and lines[i - 1] == RULE and lines[i + 1] == RULE:
            body = []
            for line in lines[i + 2:]:
                if line == RULE:
                    break
                body.append(line)
            return "\n".join(body)
    raise AssertionError(f"document [{n}] not found in the bank")


RULES = document(1)
RULES_FLAT = flat(RULES)
PAGE_FLAT = flat(document(2))
PORTAL_FLAT = flat(document(3))
CALENDAR = document(4)
PACKAGE_FLAT = flat(document(5))
SECTIONS_DOC = document(6)
TUTORIAL = ascii_quotes(document(7))
M160_FLAT = flat(document(8))


def must(phrase, text=None, what="rules v2.2"):
    """A sponsor sentence the generated rules lean on, present verbatim."""
    text = RULES_FLAT if text is None else text
    assert flat(phrase) in text, f"{what} no longer say: {phrase!r}"
    return flat(phrase)


# The revision this generator was written against.
assert RULES.count("Version 2.2") == 10, "rules footer is not 'Version 2.2' on all 10 pages"

# ------------------------------------------------------------------- bands

MHZ_BAND = {"1.8": "160m", "3.5": "80m", "7": "40m", "14": "20m", "21": "15m", "28": "10m"}
m = re.search(r"Use only the ([\d., and]+) MHz bands\.", RULES_FLAT)
assert m, "the bands sentence moved"
BANDS = [MHZ_BAND[x] for x in re.findall(r"\d+(?:\.\d+)?", m.group(1))]
assert BANDS == ["160m", "80m", "40m", "20m", "15m", "10m"], BANDS
must("Use only CW during the CW weekend and Phone during the Phone weekend.")
must("6.1 There are no limitations on band changes in any category.")

# ------------------------------------------------------------------ points

m = re.search(r"Each contact counts for (\d+) QSO points\.", RULES_FLAT)
assert m, "the scoring sentence moved"
POINTS = int(m.group(1))
assert POINTS == 2
must("5.1 QSO points: Each contact counts for two (2) points.")
must("5.2 Multipliers: ARRL/RAC Sections. (See the ARRL Contest Multipliers List.)")
must("5.3 Final score equals the total QSO points times the total multipliers contacted.")
must("multiply the total QSO points by the number of ARRL and RAC sections you contacted")

# -------------------------------------------------------------------- dupes

must("Each station may be contacted only once, regardless of band.")
must("W/VE stations may only contact other W/VE stations for contest credit.")

# ----------------------------------------------------------- operating time

m = re.search(r"All stations may operate no more than (\d+) of the (\d+) hours, including listening and transmitting\. "
              r"Off times must be at least (\d+) minutes long\.", RULES_FLAT)
assert m, "Special Rule 1.1 moved"
MAX_HOURS, PERIOD_HOURS, MIN_OFF = int(m.group(1)), int(m.group(2)), int(m.group(3))
assert (MAX_HOURS, PERIOD_HOURS, MIN_OFF) == (24, 30, 30)
must("Contacts logged after 24 hours of operation will not be counted toward the final score, there is no penalty for "
     "including those contacts in a submitted log")
must("Off Time: A period during which no contacts are logged.")
OFF_EXAMPLE = must("If your last QSO before the break is at 0114, then the next QSO should not resume until 0145 or later.",
                   PACKAGE_FLAT, "the package")
must('the period in a log without contacts in minutes 0115 through 0144 (30 consecutive "empty" minutes) counts as off time',
     PACKAGE_FLAT, "the package")
must("a minimum of 30 consecutive minutes without operating (seconds are ignored)", PACKAGE_FLAT, "the package")

# ----------------------------------------------------------------- exchange

must("The following five pieces of information must be sent in each contact: the sequential serial number of the contact, "
     "your precedence (type of station - A, B, Q, M, S, or U - see the Special Rules), your call sign, your check (the last "
     "two digits of the year the operator or station was first licensed), and the abbreviation for your ARRL or RAC section.")
must("Your call sign must be included in the exchange transmitted to the other station.")
must("4.4.2 The same Check must be sent throughout the contest.")
must("Exchange example: 123 B K5OT 65 STX", PACKAGE_FLAT, "the package")

# Rule 4.2: each letter, and the categories it stands for.
m = re.search(r"4\.2 Precedence (.*?) 4\.3 Your call sign", RULES_FLAT)
assert m, "Special Rule 4.2 moved"
PRECEDENCE_TEXT = dict(re.findall(r'"([A-Z])" for (.*?)(?= "[A-Z]" for |$)', m.group(1)))
LETTERS = re.findall(r'"([A-Z])" for ', m.group(1))
assert LETTERS == ["Q", "A", "B", "U", "M", "S"], LETTERS

# The sponsor's category names -> the Cabrillo axes that select them. The
# header tokens are the sponsor's own (document [7]'s templates, checked below).
CATEGORY_AXES = [
    ("School Club", "S", {"station": "SCHOOL"}),
    ("Multioperator, Low Power", "M", {"operator": "MULTI-OP", "power": "LOW"}),
    ("Multioperator, High Power", "M", {"operator": "MULTI-OP", "power": "HIGH"}),
    ("Single Operator Unlimited, QRP", "U", {"operator": "SINGLE-OP", "assisted": "ASSISTED", "power": "QRP"}),
    ("Single Operator Unlimited, Low Power", "U", {"operator": "SINGLE-OP", "assisted": "ASSISTED", "power": "LOW"}),
    ("Single Operator Unlimited, High Power", "U", {"operator": "SINGLE-OP", "assisted": "ASSISTED", "power": "HIGH"}),
    ("Single Operator, QRP", "Q", {"operator": "SINGLE-OP", "assisted": "NON-ASSISTED", "power": "QRP"}),
    ("Single Operator, Low Power", "A", {"operator": "SINGLE-OP", "assisted": "NON-ASSISTED", "power": "LOW"}),
    ("Single Operator, High Power", "B", {"operator": "SINGLE-OP", "assisted": "NON-ASSISTED", "power": "HIGH"}),
]
for name, letter, _ in CATEGORY_AXES:
    owners = [l for l, text in PRECEDENCE_TEXT.items() if name in text]
    assert owners == [letter], f"rule 4.2 gives {name!r} to {owners}, expected {letter}"
# ...and rule 4.2 names nothing the table lacks: strike each known name
# (longest first) and nothing but joining words may remain.
for letter, text in PRECEDENCE_TEXT.items():
    rest = text
    for name in sorted((n for n, l, _ in CATEGORY_AXES if l == letter), key=len, reverse=True):
        rest = rest.replace(name, "")
    assert re.fullmatch(r"[\s,]*(and|or)?[\s,]*", rest), f"rule 4.2 {letter}: unmapped category text {rest!r}"
assert len(CATEGORY_AXES) == 9
must("Multioperator, Single No Yes Yes Yes Transmitter")  # the Entry Categories table: no Multioperator QRP

PRECEDENCE_TABLE = [{"when": when, "value": letter} for _, letter, when in CATEGORY_AXES]

# ---------------------------------------------------------------- sections

must("These are the names of the 85 W/VE sections used in ARRL contests", flat(SECTIONS_DOC), "the section list")
FETCHED_SECTIONS = re.findall(r"^\s*([A-Z]{2,3})\s*\|\s*$", SECTIONS_DOC, flags=re.M)
BUNDLED = json.loads(read(ROOT, "Resources", "Data", "arrl_sections.json"))
assert BUNDLED["id"] == "sections"
BUNDLED_SECTIONS = [t["abbr"] for t in BUNDLED["tokens"]]
assert len(FETCHED_SECTIONS) == 85 and len(set(FETCHED_SECTIONS)) == 85, len(FETCHED_SECTIONS)
assert set(FETCHED_SECTIONS) == set(BUNDLED_SECTIONS), set(FETCHED_SECTIONS) ^ set(BUNDLED_SECTIONS)
assert len(BUNDLED_SECTIONS) == 85
assert not BUNDLED.get("aliases"), "the built-in sections set grew aliases; re-read rule 4.5 before shipping them"
SECTION_WIDTH = max(len(s) for s in BUNDLED_SECTIONS)
assert SECTION_WIDTH == 3 and min(len(s) for s in BUNDLED_SECTIONS) == 2

# --------------------------------------------------------- Cabrillo templates

assert "CW TEMPLATES" in TUTORIAL and "PHONE TEMPLATES" in TUTORIAL and "QSO DATA TEMPLATE:" in TUTORIAL
cw_part, rest = TUTORIAL.split("CW TEMPLATES", 1)[1].split("PHONE TEMPLATES", 1)
ph_part, qso_part = rest.split("QSO DATA TEMPLATE:", 1)


def header_values(part, key):
    return sorted(set(re.findall(rf"^{key}: (\S+)\s*$", part, flags=re.M)))


def only(values):
    assert len(values) == 1, values
    return values[0]


CABRILLO = {"cw": only(header_values(cw_part, "CONTEST")), "phone": only(header_values(ph_part, "CONTEST"))}
CATEGORY_MODE = {"cw": only(header_values(cw_part, "CATEGORY-MODE")), "phone": only(header_values(ph_part, "CATEGORY-MODE"))}
assert CABRILLO == {"cw": "ARRL-SS-CW", "phone": "ARRL-SS-SSB"}, CABRILLO
assert CATEGORY_MODE == {"cw": "CW", "phone": "SSB"}, CATEGORY_MODE

AXES = {"operator": "CATEGORY-OPERATOR", "assisted": "CATEGORY-ASSISTED", "power": "CATEGORY-POWER",
        "transmitter": "CATEGORY-TRANSMITTER", "station": "CATEGORY-STATION", "band": "CATEGORY-BAND"}
TEMPLATE_TOKENS = {axis: header_values(cw_part, key) for axis, key in AXES.items()}
assert TEMPLATE_TOKENS == {axis: header_values(ph_part, key) for axis, key in AXES.items()}, "CW and Phone templates differ"
assert TEMPLATE_TOKENS == {
    "operator": ["MULTI-OP", "SINGLE-OP"], "assisted": ["ASSISTED", "NON-ASSISTED"], "power": ["HIGH", "LOW", "QRP"],
    "transmitter": ["ONE"], "station": ["FIXED", "SCHOOL"], "band": ["ALL"],
}, TEMPLATE_TOKENS
# Every axis value the precedence table reads is a token the sponsor prints.
for row in PRECEDENCE_TABLE:
    for axis, value in row["when"].items():
        assert value in TEMPLATE_TOKENS[axis], (axis, value)
must("Checklog n/a n/a")  # the Entry Categories table's last row

# The app's own order for each axis (StationProfile's enums); CHECKLOG is the rules' row, not a template.
CATEGORIES = {
    "operator": ["SINGLE-OP", "MULTI-OP", "CHECKLOG"],
    "assisted": ["NON-ASSISTED", "ASSISTED"],
    "power": ["HIGH", "LOW", "QRP"],
    "transmitter": ["ONE"],
    "station": ["FIXED", "SCHOOL"],
    "band": ["ALL"],
}
for axis, tokens in CATEGORIES.items():
    assert set(tokens) - {"CHECKLOG"} == set(TEMPLATE_TOKENS[axis]), axis

QSO_TEMPLATE = flat(next(l for l in qso_part.split("\n") if l.startswith("QSO:")))
assert QSO_TEMPLATE == "QSO: 14000 CW 2009-11-07 2100 W1AW 1 M 38 CT K8MM 1 Q 92 MI", QSO_TEMPLATE
must("B= Mode. In the CW Sweepstakes, use CW; in the Phone Sweepstakes, use PH.", flat(TUTORIAL), "the tutorial")

# ------------------------------------------------------------------ schedule

must("CW: First full weekend in November Phone: Third full weekend in November "
     "Contest Period: Begins 2100 UTC Saturday and runs through 0259 UTC Monday.")
must("All dates are maintained in the ARRL contest calendar")


def cells(line):
    return [c.replace("&nbsp;", "").strip() for c in re.findall(r"<t[hd]>([^<]*)", line)]


cal_rows = {}
for line in CALENDAR.split("\n"):
    c = cells(line)
    if c and c[0] in ("Contest", "SS CW", "SS Phone"):
        cal_rows[c[0]] = c
assert set(cal_rows) == {"Contest", "SS CW", "SS Phone"}, cal_rows.keys()
COLUMN = cal_rows["Contest"].index(str(YEAR))
PRINTED = {"cw": cal_rows["SS CW"][COLUMN], "phone": cal_rows["SS Phone"][COLUMN]}
assert PRINTED == {"cw": "Nov 6-8", "phone": "Nov 20-22"}, PRINTED

UTC = datetime.timezone.utc


def full_weekend(nth):
    """The nth Saturday of November whose Sunday is also in November."""
    saturdays = [d for d in range(1, 30) if datetime.date(YEAR, 11, d).weekday() == 5]
    return saturdays[nth - 1]


def window(mode, nth):
    m = re.fullmatch(r"Nov (\d+)-(\d+)", PRINTED[mode])
    first, last = int(m.group(1)), int(m.group(2))
    saturday = full_weekend(nth)
    # Article 19: the formula and the printed dates must agree.
    assert first == saturday, f"{mode}: calendar prints Nov {first}, the formula gives Nov {saturday}"
    assert last == saturday + 2, f"{mode}: calendar ends Nov {last}, Monday is Nov {saturday + 2}"
    start = datetime.datetime(YEAR, 11, saturday, 21, 0, tzinfo=UTC)
    # "runs through 0259 UTC Monday": minute 0259 is in, so the first instant
    # after the contest is 0300 - the repo's exclusive end.
    end = datetime.datetime(YEAR, 11, saturday + 2, 3, 0, tzinfo=UTC)
    assert start.weekday() == 5 and end.weekday() == 0
    assert end - start == datetime.timedelta(hours=PERIOD_HOURS)
    iso = "%Y-%m-%dT%H:%M:%SZ"
    return {"start": start.strftime(iso), "end": end.strftime(iso)}


SCHEDULE = {"cw": [window("cw", 1)], "phone": [window("phone", 3)]}
assert SCHEDULE["cw"] == [{"start": "2027-11-06T21:00:00Z", "end": "2027-11-08T03:00:00Z"}]
assert SCHEDULE["phone"] == [{"start": "2027-11-20T21:00:00Z", "end": "2027-11-22T03:00:00Z"}]
# What the notes' item 1 says is still true of the sponsor's other pages.
assert "2027" not in PORTAL_FLAT, "the per-contest pages now print 2027: re-read them and retire OPEN QUESTION 1's first half"
assert "2027" not in PAGE_FLAT, "the Sweepstakes page now speaks of 2027: re-read it"
must("NOTE: No Changes to Sweepstakes Multipliers for 2026.", PAGE_FLAT, "the Sweepstakes page")

# --------------------------------------------------------------- W/VE codes

DXCC = read(HERE, "arrl_dxcc_current_2026.txt")
assert "January 2026 Edition" in DXCC
ENTITIES = []  # (prefix cell, name, code)
for line in DXCC.split("\n"):
    # prefix cell (absent for Spratly), entity name, continent, zones, code
    m = re.match(r"^\s*(?:(\S.*?)\s{2,})?(\S.*?)\s+(AF|AN|AS|EU|NA|OC|SA)(?:/[A-Z]{2})?\s+[\d(].*?\s(\d{3})\s*$", line)
    if m:
        ENTITIES.append((m.group(1) or "", m.group(2).strip(), int(m.group(4))))
assert len(ENTITIES) == 340, len(ENTITIES)  # "Current Entities Total: 340"


def by_name(name):
    return only([code for _, n, code in ENTITIES if n == name])


def by_prefix(pattern):
    return [code for prefix, _, code in ENTITIES if re.match(pattern, prefix)]


must("Stations in the United States and Canada (including territories and possessions)")
must("(Exception - See the Special Rules for Sweepstakes and the 160 Meter Contest regarding US possessions and territories.)")
must("with the exception of the DXCC entities St. Paul Island and Sable Island")
must("Alaska (KL7 - AK) and Hawaii (KH6 - PAC), the Caribbean US possessions (KP1-KP5 - PR or VI), and all of the Pacific "
     "Ocean territories (KH0-KH9 - PAC) participate as W/VE stations and count as ARRL sections.", M160_FLAT, "the 160 Meter rules")

NAMED = [by_name("United States of America"), by_name("Canada"), by_name("Alaska"), by_name("Hawaii")]
assert NAMED == [291, 1, 6, 110], NAMED
CARIBBEAN = by_prefix(r"KP[1-5]")
PACIFIC = by_prefix(r"KH[0-9]")
assert sorted(CARIBBEAN) == [43, 182, 202, 285], CARIBBEAN
assert sorted(PACIFIC) == [9, 20, 103, 110, 123, 138, 166, 174, 197, 297, 515], PACIFIC
SPONSOR_CODES = set(NAMED) | set(CARIBBEAN) | set(PACIFIC)
assert len(SPONSOR_CODES) == 18
# Not a sponsor sentence: see the notes' item 2 and arrlss_rules.md section 3.
GUANTANAMO = only(by_prefix(r"KG4"))
assert GUANTANAMO == 105
EXCLUDED = by_prefix(r"CY[09]")
assert sorted(EXCLUDED) == [211, 252]
WVE_CODES = sorted(SPONSOR_CODES | {GUANTANAMO})
assert len(WVE_CODES) == 19 and not set(WVE_CODES) & set(EXCLUDED)

# Every code must exist in the country file the engine matches callsigns with,
# and that file must still give the bare KG4 prefix to Guantanamo.
CTY_CODES = {}
for line in read(ROOT, "Resources", "CTY", "cty.csv").split("\n"):
    fields = line.split(",")
    if len(fields) > 9 and fields[2].lstrip("-").isdigit():
        CTY_CODES[int(fields[2])] = fields[9]
for code in WVE_CODES + EXCLUDED:
    assert code in CTY_CODES, f"cty.csv has no record for DXCC entity {code}"
assert "KG4" in CTY_CODES[GUANTANAMO].split(), "cty.csv no longer lists the bare KG4 prefix under Guantanamo: re-read item 2"

# ----------------------------------------------------------------- CQ label

must('stations calling "CQ SS" on CW or "CQ Sweepstakes" on Phone', PACKAGE_FLAT, "the package")
CQ_LABEL = "SS"

# ------------------------------------------------------------------- notes

PREAMBLE = (
    "Rules from the sponsor's own text: 'ARRL November Sweepstakes Rules', Version 2.2 "
    "(contests.arrl.org/ContestRules/SS-Rules.pdf, HTTP Last-Modified 2026-11-05), read with the ARRL contest calendar "
    "(Version 1.5.2), the W/VE section list (Version 1.2.0, May 12, 2023), the 2026 Sweepstakes package and the Sweepstakes "
    f"templates on ARRL's Cabrillo tutorial page; all fetched {FETCHED} and read verbatim (docs/research/arrlss_rules.md, "
    "arrlss_rules_2027.txt). verified: partial - the numbered items below say what is unconfirmed and what the app cannot do. "
    "Version 2.2 changed no scoring, exchange, dupe or operating-time rule from Version 2.1: paper logs ended and the "
    "category list was reworded. NOT A STATE QSO PARTY. TWO CONTESTS, ONE RULES TEXT: 'CW: First full weekend in November', "
    "'Phone: Third full weekend in November', each 'Begins 2100 UTC Saturday and runs through 0259 UTC Monday' - "
    "CW 2027-11-06 2100Z to 2027-11-08 0259Z, Phone 2027-11-20 2100Z to 2027-11-22 0259Z (the calendar's 'Nov 6-8' and "
    "'Nov 20-22'). 'Use only CW during the CW weekend and Phone during the Phone weekend': each weekend is its own log, and "
    "a contact in the other mode is not a contest contact. THE EXCHANGE HAS FIVE PIECES AND NO RST: 'the sequential serial "
    "number of the contact, your precedence (type of station - A, B, Q, M, S, or U - see the Special Rules), your call sign, "
    "your check (the last two digits of the year the operator or station was first licensed), and the abbreviation for your "
    "ARRL or RAC section' - 'Exchange example: 123 B K5OT 65 STX'. The log keeps the number, the precedence, the check and "
    "the section for each contact; the call sign is the contact's call, and your own goes out in your exchange message "
    "between your precedence and your check. YOUR PRECEDENCE FOLLOWS YOUR CATEGORY: Q single "
    "operator QRP, A single operator low power, B single operator high power, U single operator unlimited at any power, "
    "M multioperator at low or high power, S school club. 'The same Check must be sent throughout the contest.' TWO POINTS "
    "PER CONTACT, AND THE MULTIPLIER IS EACH ARRL/RAC SECTION, COUNTED ONCE: 'multiply the total QSO points by the number of "
    "ARRL and RAC sections you contacted' - 85 sections, the Territories (TER) one of them. EACH STATION ONCE, WHATEVER THE "
    "BAND: 'Each station may be contacted only once, regardless of band.' Bands 160/80/40/20/15/10 m, and 'There are no "
    "limitations on band changes in any category.' NO bonus points and NO final-score multipliers. 24 OF THE 30 HOURS: 'All "
    "stations may operate no more than 24 of the 30 hours, including listening and transmitting. Off times must be at least "
    "30 minutes long.' A gap is off time when it holds 30 empty minutes - '" + OFF_EXAMPLE + "' 'Contacts logged after 24 "
    "hours of operation will not be counted toward the final score, there is no penalty for including those contacts in a "
    "submitted log': they stay in the Cabrillo file, unscored, and the file carries an OFFTIME line for each credited break. "
    "ONLY W/VE STATIONS COUNT: 'W/VE stations may only contact other W/VE stations for contest credit.' A contact with any "
    "other callsign is kept and exported and earns nothing. CABRILLO: CONTEST ARRL-SS-CW or ARRL-SS-SSB and CATEGORY-MODE CW "
    "or SSB, from the sponsor's own templates; LOCATION is your section; logs are due seven days after the contest, by upload "
    "only ('Paper logs are not accepted'). The default CQ is the sponsor's: 'stations calling \"CQ SS\" on CW or \"CQ "
    "Sweepstakes\" on Phone'. Nothing may follow the last marked item below: each caveat's detail is that item's body, "
    "copied by gen_arrlss.py."
)

# (marker, caveat kind, the app-side one-line summary, the body). The body's
# first sentence is the operator's headline.
ITEMS = [
    ("OPEN QUESTION", "provenance",
     "The 2027 dates are from ARRL's calendar alone and no 2027 section-list note exists yet - re-read the rules before the contest.",
     "THE 2027 DATES ARE PRINTED ON THE SPONSOR'S CALENDAR ONLY, AND NOTHING HAS BEEN ANNOUNCED FOR 2027 ABOUT THE SECTION "
     "LIST. The rules give the formula ('First full weekend in November', 'Third full weekend in November') and say 'All "
     "dates are maintained in the ARRL contest calendar'; the calendar prints 'Nov 6-8' and 'Nov 20-22' for 2027, and the "
     "formula gives the same two weekends. On " + FETCHED + " the sponsor's own contest pages (contests.arrl.org/sscw/ and "
     "/ssph/) still printed only the 2026 windows, and the Sweepstakes page still read 'NOTE: No Changes to Sweepstakes "
     "Multipliers for 2026.' The 85-section list of May 12, 2023 is what ships. Re-read the rules, the Sweepstakes page and "
     "the section list before the 2027 contests."),
    ("OPEN QUESTION", "ruleInference",
     "Which callsigns count as W/VE is inferred: US, Canada, Alaska, Hawaii and the KP1-KP5 / KH0-KH9 possessions (and KG4).",
     "WHICH CALLSIGNS COUNT AS W/VE IS AN INFERENCE - THE SWEEPSTAKES RULES PRINT NO LIST. Counted: the United States, "
     "Canada, Alaska, Hawaii and the US possessions signing KP1-KP5 and KH0-KH9. Not counted: everything else, St. Paul "
     "Island (CY9) and Sable Island (CY0) included. The rules say 'Stations in the United States and Canada (including "
     "territories and possessions)'; their glossary defines W/VE stations without Alaska, Hawaii or the possessions and then "
     "adds '(Exception - See the Special Rules for Sweepstakes and the 160 Meter Contest regarding US possessions and "
     "territories.)', and the Sweepstakes Special Rules say nothing on the subject. The section list has AK, PAC, PR and VI, "
     "and the same sponsor's 160 Meter rules do enumerate - 'Alaska (KL7 - AK) and Hawaii (KH6 - PAC), the Caribbean US "
     "possessions (KP1-KP5 - PR or VI), and all of the Pacific Ocean territories (KH0-KH9 - PAC) participate as W/VE "
     "stations' - which is the reading used here. A station is placed by its callsign in the app's country file, so a "
     "station signing a callsign that does not show where it is can be misplaced. Guantanamo Bay (KG4) is counted too, "
     "though no sponsor sentence names it: the country file gives every KG4 callsign to Guantanamo, and leaving it out "
     "would drop every stateside KG4 contact."),
    ("KNOWN LIMITATION", "scoreAffecting",
     "A DX or wrong-mode contact logged during a break does not end the break here; the sponsor's 24-hour cutoff may fall earlier.",
     "A LOGGED CONTACT THAT EARNS NO CREDIT DOES NOT INTERRUPT A BREAK, SO THE 24-HOUR CUTOFF CAN FALL LATER HERE THAN IN "
     "THE SPONSOR'S CHECK. The sponsor: 'Off Time: A period during which no contacts are logged.' This app measures "
     "operating time over the contacts that count, so a DX station or a wrong-mode contact logged in the middle of an "
     "otherwise empty half hour leaves that half hour credited as off time, and the OFFTIME line is written across it - "
     "while the contact itself is in the Cabrillo file for the sponsor to see. If you log such a contact during a break, "
     "the operated time shown here is short by that break, and contacts scored near the end may lie past the sponsor's 24 "
     "hours."),
    ("OPEN QUESTION", "ruleInference",
     "Operated time is counted from each operating stretch's first contact to its last; the sponsor prints no rule for it.",
     "HOW THE 24 HOURS ARE ADDED UP IS THIS APP'S READING: THE MINUTES FROM THE FIRST CONTACT OF EACH STRETCH OF OPERATING "
     "TO ITS LAST. The sponsor prints the arithmetic for off time only ('minutes 0115 through 0144 (30 consecutive \"empty\" "
     "minutes) counts as off time'; 'seconds are ignored') and none for the time on. Contacts at 0100 and 0114 followed by "
     "a break are 14 minutes here; counting every clock minute that holds a contact would make 15, so each stretch can run "
     "up to a minute in your favour, and a contact exactly 24 hours 0 minutes in still counts. 'Including listening and "
     "transmitting': time spent listening before the first contact of a stretch or after its last cannot be seen in a log. "
     "Stop a few minutes short of the app's 24:00 if the margin matters."),
    ("KNOWN LIMITATION", "cosmetic",
     "The Limited Antennas Overlay cannot be claimed in the Cabrillo file: the sponsor prints no CATEGORY-OVERLAY word for it.",
     "THE LIMITED ANTENNAS OVERLAY CANNOT BE CLAIMED IN THE CABRILLO FILE. 'Any Single Operator or Single Operator "
     "Unlimited entrant can enter using the Limited Antennas Overlay', but no sponsor document read - the rules, the "
     "Sweepstakes page, the package, the Cabrillo tutorial, the upload form - prints a CATEGORY-OVERLAY word for it, so "
     "Contest Setup offers none. If you enter the overlay, ask the sponsor how to claim it (contests@arrl.org)."),
    ("KNOWN LIMITATION", "cosmetic",
     "An FM contact is written with mode FM; the sponsor's template says PH for the Phone Sweepstakes.",
     "AN FM CONTACT IS WRITTEN WITH MODE FM, WHERE THE SPONSOR'S TEMPLATE SAYS PH. 'In the CW Sweepstakes, use CW; in the "
     "Phone Sweepstakes, use PH.' SSB and AM contacts are written PH; a contact logged as FM (on 10 m) is written FM, the "
     "Cabrillo specification's own word for it. It scores the same here; the sponsor's log checker has not been tried "
     "with it."),
]

# The quotations inside the items that nothing above has already checked.
must("Any Single Operator or Single Operator Unlimited entrant can enter using the Limited Antennas Overlay")
must("Paper logs are not accepted")

NOTES = PREAMBLE + "".join(f" {marker} {i}: {body}" for i, (marker, _, _, body) in enumerate(ITEMS, 1))
CAVEATS = [{"kind": kind, "summary": summary, "detail": body} for _, kind, summary, body in ITEMS]

assert NOTES.isascii(), [c for c in NOTES if not c.isascii()]
assert NOTES.count("verified: partial") == 1
assert len(re.findall(r"OPEN QUESTION|KNOWN LIMITATION", NOTES)) == len(ITEMS), "a marker phrase leaked into the prose"
for _, kind, summary, body in ITEMS:
    assert kind in ("exportBlocking", "scoreAffecting", "ruleInference", "provenance", "cosmetic")
    assert body in NOTES and summary.isascii()
    headline = body[:re.search(r"[.?!]", body).end()]
    assert headline == headline.upper() and len(headline) > 30, f"headline is not one upper-case sentence: {headline!r}"
assert NOTES.endswith(ITEMS[-1][3])

# ----------------------------------------------------------------- contests

SIDE = "wve"


# The N1MM community's call history file for each weekend, by the columns
# that carry each piece of the exchange (hint data, never a rule - banked in
# n1mm_contest_callhistory_verify.json, read through contest_callhistory.py).
# A weekend named here also says its check and section may be offered: both
# are the station's to keep - the year first licensed, and where it is. The
# number is never offered, nor the precedence, which follows this year's
# power; the file's precedence column (Exch1) is all but empty and unmapped.
CALL_HISTORY = {
    "arrlsscw": {"section": ["Sect"], "check": ["CK"]},
    "arrlssssb": {"section": ["Sect"], "check": ["CK"]},
}
OFFERED = ["callHistory", "stationMemory"]


def exchange(offered):
    sent = {SIDE: {}}
    elements = [
        {"id": "serial", "kind": "serial", "label": "Nr", "sentBy": sent, "fixed": False, "cabrilloWidth": 4},
        {"id": "precedence", "kind": "precedence", "label": "Prec", "sentBy": sent, "fixed": True, "letters": LETTERS,
         "derived": {"kind": "categoryTable", "table": PRECEDENCE_TABLE}},
    ]
    if DECLARE_CALL_ECHO:
        elements.append({"id": "call", "kind": "callEcho", "label": "Call", "sentBy": sent})
    elements += [
        {"id": "check", "kind": "check", "label": "Check", "shortLabel": "Ck", "sentBy": sent, "fixed": True},
        {"id": "section", "kind": "token", "label": "Section", "shortLabel": "Sec", "sentBy": {SIDE: {"sets": ["sections"]}},
         "fixed": True, "cabrilloWidth": SECTION_WIDTH},
    ]
    if offered:
        for element in elements[-2:]:
            element["prefill"] = OFFERED
    return elements


def contest(cid, name, mode):
    predicate = {"kind": "dxccIn", "codes": WVE_CODES}
    c = {
        "schemaVersion": 2,
        "id": cid,
        "name": name,
        "family": "domestic",
        "sponsor": "ARRL",
        "cqLabel": CQ_LABEL,
        "cabrillo": {"contest": CABRILLO[mode], "location": "section", "serialSequence": "contest",
                     "categoryMode": CATEGORY_MODE[mode], "callEchoColumn": CALL_ECHO_COLUMN},
        "schedule": SCHEDULE[mode],
        "bands": BANDS,
        "modeClasses": [mode],
        "tokenSets": [],
        "sides": [{"id": SIDE, "label": "W/VE", "predicate": predicate, "workedPredicate": predicate}],
        "exchange": exchange(cid in CALL_HISTORY),
        "multipliers": [{
            "id": "section", "term": "section",
            "resolvers": [{"kind": "receivedToken", "element": "section", "set": "sections"}],
            "counting": {SIDE: "once"}, "roster": "sections",
        }],
        "points": [{"points": POINTS}],
        "dupe": {"scope": "contest", "locationSensitive": False},
        "operatingTime": {"maxMinutes": MAX_HOURS * 60, "minOffMinutes": MIN_OFF},
        "categories": CATEGORIES,
        "notes": NOTES,
        "caveats": CAVEATS,
    }
    if cid in CALL_HISTORY:
        c["sources"] = {"callHistory": contest_callhistory.source(cid, CALL_HISTORY[cid], c["exchange"])}
    return c


def columns(c):
    """Fields in this contest's Cabrillo QSO line after 'QSO:' - the exporter
    writes freq, mode, date, time, my call, one column per sent element, their
    call, one per received element. A callEcho is a column of its own unless
    the contest says `cabrillo.callEchoColumn: false` (the exporter's default
    is true), in which case the call column the line already has stands for
    it."""
    echo_column = c["cabrillo"].get("callEchoColumn", True)
    per_side = sum(1 for e in c["exchange"] if e["kind"] != "callEcho" or echo_column)
    return 4 + 1 + per_side + 1 + per_side


def assert_twins(a, b):
    differing = {k for k in a if a[k] != b[k]}
    assert set(a) == set(b)
    assert differing == {"id", "name", "modeClasses", "cabrillo", "schedule", "sources"}, differing
    # Each weekend names its own call history file: same columns, its own prefix and token.
    ha, hb = a["sources"]["callHistory"], b["sources"]["callHistory"]
    assert {k for k in ha if ha[k] != hb[k]} == {"filePrefix", "token"} and set(ha) == set(hb)
    assert {k for k in a["cabrillo"] if a["cabrillo"][k] != b["cabrillo"][k]} == {"contest", "categoryMode"}


def write(c):
    path = os.path.join(CONTESTS, c["id"] + ".json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(c, f, indent=2, ensure_ascii=False)
        f.write("\n")
    return path


def main():
    cw = contest("arrlsscw", "ARRL November Sweepstakes, CW", "cw")
    ssb = contest("arrlssssb", "ARRL November Sweepstakes, Phone", "phone")
    assert_twins(cw, ssb)
    for c in (cw, ssb):
        template_fields = len(QSO_TEMPLATE.split()) - 1
        assert columns(c) == template_fields, (
            f"{c['id']}: the QSO line would have {columns(c)} fields, the sponsor's template has {template_fields} "
            f"({QSO_TEMPLATE!r}) - a callEcho element with a column of its own writes each call twice")
        assert c["operatingTime"] == {"maxMinutes": 1440, "minOffMinutes": 30}
        # The sponsor's order: 'the sequential serial number ..., your precedence ..., your call sign, your check ...,
        # and the abbreviation for your ARRL or RAC section' (asserted against the rules text above).
        assert [(e["id"], e["kind"]) for e in c["exchange"]] == [
            ("serial", "serial"), ("precedence", "precedence"), ("call", "callEcho"), ("check", "check"),
            ("section", "token")]
        assert c["cabrillo"]["callEchoColumn"] is False
        assert len(c["exchange"][1]["derived"]["table"]) == 9
        print(write(c), f"- {len(BUNDLED_SECTIONS)} sections, {len(WVE_CODES)} W/VE entity codes, "
              f"{c['schedule'][0]['start']} to {c['schedule'][0]['end']}")


if __name__ == "__main__":
    main()
