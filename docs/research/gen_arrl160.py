#!/usr/bin/env python3
"""Generate Resources/Contests/arrl160.json — the ARRL 160-Meter Contest.

Per CONSTITUTION.md Article 2 nothing here is recalled: every rule sentence
the file depends on is asserted against the banked sponsor text before the
file is written, the W/VE entity codes are read out of the bundled ARRL DXCC
List, and the window is worked out from the sponsor's formula and compared
with the sponsor's printed date. A drifted source stops the run.

This is a v2 contest file (`ContestDefinition`'s own Codable form), not a
party: it lives in Resources/Contests/, and gen_caveats.py, gen_hub_map.py
and gen_callhistory.py — which own blocks of Resources/Parties/*.json — do
not touch it. Its caveats are written here.

WHAT IS UNUSUAL HERE, so the next reader is not surprised:

1. THE W/VE SIDE IS EIGHTEEN DXCC ENTITIES, NOT TWO. Rule 2.1.1: "Alaska
   (KL7 – AK) and Hawaii (KH6 – PAC), the Caribbean US possessions (KP1-KP5 -
   PR or VI), and all of the Pacific Ocean territories (KHØ-KH9 – PAC)
   participate as W/VE stations and count as ARRL sections." The codes are
   selected from Resources/DXCC/dxcc_entities.json by exactly those prefix
   ranges and asserted, by name, against the banked ARRL list. Guantanamo Bay
   (KG4) is in no range and stays DX; St. Paul (CY9) and Sable (CY0) are DX in
   the rules' own glossary.

2. A DX STATION'S ROW HAS NO SECTION, AND THAT IS A COMPLETE EXCHANGE. "W/VE
   stations send a signal report and their ARRL/RAC Section. DX stations send
   a signal report." The `section` element is `sentBy` the W/VE side only, so
   it is required of a W/VE station and not asked of a DX one.

3. A DX ENTRANT'S CONTACTS ARE WORTH 2, NOT 5. Rule 5.1.2 ("Each contact with
   a DX station counts five (5) points") reads, alone, as if it might cover
   both ends. The sponsor's summary sheet says "Count 2 points for W/VE QSO, 5
   points for DX", and the sponsor's 2025 results database settles it: all 97
   DX entries score a whole multiple of 2 x multipliers, 58 of them exactly
   2 x QSOs x multipliers, and none more. The figures are banked and asserted
   below.

4. THE UNITED STATES AND CANADA ARE NEVER DXCC MULTIPLIERS. The rules say
   W/VE count "ARRL/RAC Sections ... plus DXCC entities" without saying which.
   A log the sponsor publishes (K1EO, 2025) has 17 sections, Canadian ones
   among them, and one DX station; the sponsor lists it at 18 multipliers.
   Banked and asserted below.

5. THE DATE IS NEXT YEAR'S. The 2026 running ended the day before the fetch;
   the window shipped is December 2027's, from the rules' formula and the
   calendar's printed "Dec 3-5", which are checked against each other for
   every year the calendar prints.

Sources (all banked in arrl160_rules_2027.txt, all fetched 2026-12-07; see
arrl160_rules.md):

  [1] contests.arrl.org/ContestRules/160M-Rules.pdf    Version 1.2b
  [2] www.arrl.org/160-meter
  [3] contests.arrl.org/160m/
  [4] contests.arrl.org/calendar.php                   Version 1.5.2
  [5] contests.arrl.org/contestmultipliers.php?a=wve   the 85 sections
  [6] 160 Meter Summary 12-2020.pdf                    Rev 12-2020
  [7] contest-log-submission.arrl.org/index.php?eid=20
  [8] arrl-160-2025.tsv                                the 2025 results
  [9] two logs the sponsor publishes (K1EO, 4U1UN)

Run:  python3 docs/research/gen_arrl160.py
"""

import json
import os
import re
import sys
from datetime import date, datetime, timedelta, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import contest_callhistory  # noqa: E402
ROOT = os.path.join(HERE, "..", "..")
SOURCE = os.path.join(HERE, "arrl160_rules_2027.txt")
DXCC_TEXT = os.path.join(HERE, "arrl_dxcc_current_2026.txt")
CABRILLO_SPEC = os.path.join(HERE, "cabrillo_v3_header_spec.txt")
DXCC_JSON = os.path.join(ROOT, "Resources", "DXCC", "dxcc_entities.json")
CTY_CSV = os.path.join(ROOT, "Resources", "CTY", "cty.csv")
SECTIONS_JSON = os.path.join(ROOT, "Resources", "Data", "arrl_sections.json")
OUT = os.path.join(ROOT, "Resources", "Contests", "arrl160.json")

YEAR = 2027
FETCHED = "2026-12-07"


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


raw = read(SOURCE)
flat = re.sub(r"\s+", " ", raw)


def block(n):
    """The body of document [n] in the banked file."""
    bar = "=" * 98
    parts = raw.split(bar + "\n")
    for i, part in enumerate(parts):
        if part.startswith(f"[{n}] "):
            return parts[i + 1]
    raise AssertionError(f"document [{n}] not found in the banked file")


def said(sentence, where=None):
    """Assert the sponsor printed this sentence (whitespace-insensitive)."""
    haystack = flat if where is None else re.sub(r"\s+", " ", block(where))
    needle = re.sub(r"\s+", " ", sentence)
    assert needle in haystack, f"sponsor text no longer says: {sentence!r}"
    return sentence


# ---------------------------------------------------------------------------
# The rules, sentence by sentence ([1] unless marked)
# ---------------------------------------------------------------------------

said("ARRL 160-Meter Contest Rules Version 1.2b", 1)
said("For amateurs worldwide to exchange information with W/VE amateurs on 160-meter CW.", 1)
FORMULA = said("First full weekend in December. Begins 2200 UTC Friday and runs through 1559 UTC Sunday.", 1)
said("There is no operating time limitation in any category", 1)
said("All stations may operate the entire 42-hour period.", 1)
said("Use only CW on the 1.8 MHz band.", 1)
said("2.3 Use only the 1.8 MHz band.", 1)
said("2.4 Use only the CW mode.", 1)
said("W/VE stations may contact any other station. DX stations may only contact W/VE stations.", 1)
said("2.1 W/VE stations may contact other W/VE and DX stations for contest credit.", 1)
said("2.2 DX stations may only contact W/VE stations for contest credit.", 1)
said("DX-to-DX QSOs do not count for contest credit.", 2)
RULE_2_1_1 = said(
    "2.1.1 Alaska (KL7 – AK) and Hawaii (KH6 – PAC), the Caribbean US possessions (KP1-KP5 - PR or VI), "
    "and all of the Pacific Ocean territories (KHØ-KH9 – PAC) participate as W/VE stations and count as ARRL sections.", 1)
said("Stations located in overseas and non-contiguous US Territories count only as ARRL sections and may be "
     "contacted by DX stations.", 1)
said("These stations can work BOTH domestic stations (US and VE) as well as DX stations.", 1)
said("W/VE stations send a signal report and their ARRL/RAC Section. DX stations send a signal report.", 1)
said("4.2 W/VE stations also send their ARRL/RAC Section.", 1)
RULE_4_3 = said("Maritime mobile (and aeronautical mobile stations if outside W/VE) also send their ITU region (1-3)", 1)
said("5.1.1 Each contact between W/VE stations counts for two (2) QSO points.", 1)
said("5.1.2 Each contact with a DX station counts five (5) points.", 1)
SUMMARY_POINTS = said("Count 2 points for W/VE QSO, 5 points for DX", 6)
said("5.2.1 W/VE stations count ARRL/RAC Sections plus the Northern Territories (see the ARRL Contest "
     "Multipliers List) plus DXCC entities.", 1)
said("5.2.2 DX stations count ARRL/RAC Sections.", 1)
said("5.3 Final score equals the total QSO points times the total multipliers contacted.", 1)
said("There are no changes to the list of 85 multipliers (as used in Sweepstakes and Field Day).", 2)
said("Canadian stations located in Yukon, Northwest Territories and Nunavut should continue to send TER "
     "(Territories) as their section.", 2)
said("contacts with aeronautical mobile and maritime mobile stations outside the US and Canada count for "
     "contact credit only.", 1)
said("LGCK.1. Duplicate contacts are removed with no additional scoring penalty.", 1)
said("DX Stations: Any non-W/VE station. This includes US possessions and territories in the Caribbean and "
     "Pacific and St. Paul Island (CY9) and Sable Island (CYØ).", 1)
said("Categories: Single Operator, Single Operator Unlimited, and Multioperator, Single Transmitter.", 1)
said("Limited Antennas Overlay: Any Single Operator or Single Operator Unlimited entrant can enter using "
     "the Limited Antennas Overlay.", 1)
said("HCAT.3.4. Power sub-categories include Low Power (MSLP) and High Power (MSHP).", 1)
said("ELOG.1. The official ARRL format for electronic logs is the Cabrillo format (wwrof.org/cabrillo).", 1)
said("CQing Station: CQ TEST DE W1AW", 1)
said("There are no special operating restrictions", 1)

# The upload form: where an entrant is, and the one overlay.
said("[option DX] Outside US/Canada", 7)
FORM_OVERLAY = said("{input LIMITED} Limited Antennas (see rules)", 7)

# ---------------------------------------------------------------------------
# The Cabrillo name: the sponsor's own results database and published logs
# ---------------------------------------------------------------------------

CONTEST = "ARRL-160"
results = block(8)
assert results.splitlines()[1].split("\t")[0] == "cabrillo_id", "results header row moved"
assert all(line.split("\t")[0] == CONTEST for line in results.splitlines()[2:11]), "a results row is not ARRL-160"
said("every row's 'cabrillo_id' is ARRL-160", 8)
assert block(9).count(f"CONTEST: {CONTEST}") == 2, "the two published logs' headers"
# …and it is one of the names the format the rules designate lists.
assert re.search(r"^\s*▪\s*ARRL-160\s*$", read(CABRILLO_SPEC), flags=re.M), "ARRL-160 not in the Cabrillo header spec"

# ---------------------------------------------------------------------------
# What a DX entrant's contact is worth, and what is a DXCC multiplier
# ---------------------------------------------------------------------------

said("entries: 1085; with an empty 'section' and a 'dxcc' value (DX entrants): 97; with a 'section' (W/VE entrants): 988", 8)
said("DX entrants whose score is exactly 2 x qso x mult: 58", 8)
said("DX entrants whose score is above 2 x qso x mult: 0", 8)
said("DX entrants whose score is a whole multiple of 2 x mult: all 97", 8)
# Replay the banked DX rows: score = 2 x credited contacts x multipliers.
for line in results.splitlines()[2:11]:
    f = line.split("\t")
    call, section, score, qso, mult = f[2], f[5], int(f[7]), int(f[8]), int(f[9])
    if not section:
        assert score % (2 * mult) == 0 and score <= 2 * qso * mult, f"{call}: not 2 points a contact"
    else:
        assert score % mult == 0 and 2 <= score // mult <= 5 * qso, f"{call}: outside 2..5 points a contact"
# K1EO, the worked example for the multiplier question.
k1eo = next(l.split("\t") for l in results.splitlines() if l.split("\t")[2:3] == ["K1EO"])
assert (k1eo[5], int(k1eo[7]), int(k1eo[8]), int(k1eo[9])) == ("EMA", 954, 25, 18)
assert (24 * 2 + 1 * 5) * (17 + 1) == 954
said("QSO: 1831 CW 2025-12-07 0755 K1EO 599 EMA PJ2T 599", 9)
said("25 QSO lines; 24 carry a received section (11 fields) and 1 — PJ2T — carries none (10 fields); 17 distinct sections", 9)

# ---------------------------------------------------------------------------
# The 85 sections: today's page against the bundled set
# ---------------------------------------------------------------------------

said("These are the names of the 85 W/VE sections used in ARRL contests, along with their standard abbreviations.", 5)
cells = [c.strip(" |") for c in block(5).splitlines()]
cells = [c for c in cells if c]
page_abbrs = [c for i, c in enumerate(cells) if re.fullmatch(r"[A-Z]{2,3}", c) and i > 0]
assert len(page_abbrs) == 85, f"expected 85 sections on the page, got {len(page_abbrs)}"
assert len(set(page_abbrs)) == 85, "section abbreviations not unique"
bundled = json.loads(read(SECTIONS_JSON))
bundled_abbrs = [t["abbr"] for t in bundled["tokens"]]
assert bundled["id"] == "sections" and len(bundled_abbrs) == 85
assert page_abbrs == bundled_abbrs, (
    "the Contest Multipliers List has changed since arrl_sections.json was generated: "
    f"{sorted(set(page_abbrs) ^ set(bundled_abbrs))}")
# Every section rule 2.1.1 names is one of them, and the upload form offers the same 85 plus DX.
assert {"AK", "PAC", "PR", "VI", "TER"} <= set(bundled_abbrs)
form_options = re.findall(r"\[option ([A-Z]{2,3})\]", block(7))
assert form_options[0] == "DX" and sorted(form_options[1:]) == sorted(bundled_abbrs), "upload form's location list"

# ---------------------------------------------------------------------------
# The W/VE side's entities, from the bundled ARRL DXCC List
# ---------------------------------------------------------------------------

dxcc = json.loads(read(DXCC_JSON))
assert dxcc["source"] == "ARRL DXCC List, Current Entities, January 2026 Edition", dxcc["source"]


def entities_with(pattern):
    return [e for e in dxcc["entities"] if any(re.fullmatch(pattern, p) for p in e["prefixes"])]


# "W/VE", then rule 2.1.1's four groups, each by the prefixes the rule prints.
groups = [
    ("the United States", entities_with(r"K")),           # the row "K,W,N, AA-AK"
    ("Canada", entities_with(r"VE")),
    ("Alaska (KL7)", entities_with(r"KL")),
    ("the Caribbean US possessions (KP1-KP5)", entities_with(r"KP[1-5]")),
    ("Hawaii and the Pacific territories (KH0-KH9)", entities_with(r"KH[0-9][A-Z]?")),
]
assert [len(found) for _, found in groups] == [1, 1, 1, 4, 11], [(n, len(f)) for n, f in groups]
wve = {e["code"]: e["name"] for _, found in groups for e in found}
EXPECTED_WVE = {
    "291": "United States of America", "001": "Canada", "006": "Alaska", "110": "Hawaii",
    "182": "Navassa I.", "285": "Virgin Is.", "202": "Puerto Rico", "043": "Desecheo I.",
    "166": "Mariana Is.", "020": "Baker & Howland Is.", "103": "Guam", "123": "Johnston I.",
    "174": "Midway I.", "197": "Palmyra & Jarvis Is.", "138": "Kure I.", "009": "American Samoa",
    "515": "Swains I.", "297": "Wake I.",
}
assert wve == EXPECTED_WVE, f"W/VE entities differ: {sorted(set(wve.items()) ^ set(EXPECTED_WVE.items()))}"
assert len(wve) == 18
# Each is a row of the banked ARRL list, under that code.
dxcc_text = read(DXCC_TEXT)
for code, name in wve.items():
    assert re.search(rf"{re.escape(name)}\s+(NA|OC)\s+\S+\s+\S+\s+{code}\b", dxcc_text), f"{name} {code} not in the ARRL list"
# The neighbours the rules leave on the DX side.
STAYS_DX = {"105": "Guantanamo Bay", "211": "Sable I.", "252": "St. Paul I."}
for code, name in STAYS_DX.items():
    assert code not in wve
    assert any(e["code"] == code and e["name"] == name for e in dxcc["entities"]), name
WVE_CODES = sorted(int(code) for code in wve)
assert WVE_CODES == [1, 6, 9, 20, 43, 103, 110, 123, 138, 166, 174, 182, 197, 202, 285, 291, 297, 515]
# The side predicates read the country file's codes (CTYTable): every one of
# these must be a code that file carries, and the three DX neighbours too.
cty_codes = set()
for line in read(CTY_CSV).splitlines():
    fields = line.split(",")
    if len(fields) >= 10 and fields[-8].isdigit():
        cty_codes.add(int(fields[-8]))
missing = [c for c in WVE_CODES + [int(c) for c in STAYS_DX] if c not in cty_codes]
assert not missing, f"cty.csv has no record with ADIF code {missing}"

# ---------------------------------------------------------------------------
# The window: the rules' formula against the calendar's printed dates
# ---------------------------------------------------------------------------


def running(year):
    """Friday before December's first full weekend, and that weekend's Sunday."""
    saturday = next(date(year, 12, d) for d in range(1, 8) if date(year, 12, d).weekday() == 5)
    return saturday - timedelta(days=1), saturday + timedelta(days=1)


def printed(friday, sunday):
    if friday.month == sunday.month:
        return f"{friday:%b} {friday.day}-{sunday.day}"
    return f"{friday:%b} {friday.day}-{sunday:%b} {sunday.day}"


calendar = block(4)
assert "Contest | 2026 | 2027 | 2028 | 2029 | 2030 | 2031 |" in calendar
row = next(l for l in calendar.splitlines() if l.startswith("160M "))
cells = [c.strip() for c in row.split("|")]
assert cells[1] == printed(*running(2026)) == "Dec 4-6", cells
# Past the 2027 column the page's cells are parted by no-break spaces, not bars.
assert re.split(r"[\s ]+(?=[A-Z-])", cells[2])[0] == printed(*running(YEAR)) == "Dec 3-5", cells
# The later years' cells arrive run together by the tag stripping; each
# year's own rendering must still be there, piece by piece.
for year in range(2026, 2032):
    for piece in re.findall(r"[A-Z][a-z]{2} \d+|-(?:[A-Z][a-z]{2} )?\d+", printed(*running(year))):
        assert piece in row, f"{year}: the calendar does not print {piece!r} for {printed(*running(year))!r}"
# The portal still shows the running that had just ended; the formula gives it too.
said("2026: 2200Z, Dec 4 - 1559Z, Dec 6", 3)
assert running(2026) == (date(2026, 12, 4), date(2026, 12, 6))

friday, sunday = running(YEAR)
assert (friday, sunday) == (date(2027, 12, 3), date(2027, 12, 5))
assert friday.weekday() == 4 and sunday.weekday() == 6
start = datetime(friday.year, friday.month, friday.day, 22, 0, tzinfo=timezone.utc)
# "runs through 1559 UTC Sunday": the last minute is 1559, so the window
# closes at 1600 — the convention every schedule in the catalogue follows.
end = datetime(sunday.year, sunday.month, sunday.day, 16, 0, tzinfo=timezone.utc)
assert end - start == timedelta(hours=42), "rule 1.1: the entire 42-hour period"


def iso(moment):
    return moment.strftime("%Y-%m-%dT%H:%M:%SZ")


# ---------------------------------------------------------------------------
# Notes and caveats
# ---------------------------------------------------------------------------

NOTE_POINTS = (
    "POINTS: 5 for a W/VE entrant's contact with a DX station ('Each contact with a DX station counts five (5) "
    "points'), 2 for every other contact - rule 5.1.1 for W/VE to W/VE, and for a DX entrant the sponsor's summary "
    f"sheet ('{SUMMARY_POINTS}') and its 2025 results database, where all 97 DX entries score a whole multiple of "
    "2 x multipliers and none scores more than 2 x QSOs x multipliers. MULTIPLIERS, each once: W/VE count the 85 "
    "ARRL/RAC sections plus DXCC entities, and the 18 W/VE entities never count as entities - a 2025 log the "
    "sponsor publishes (K1EO) has 17 sections, Canadian ones among them, and one DX station, and the sponsor lists "
    "it at 18 multipliers; DX count sections only.")

OPEN_1 = (
    "OPEN QUESTION 1: Are the rules unchanged for December 2027? The rules read are Version 1.2b (HTTP "
    f"Last-Modified 2024-08-22), the document current on {FETCHED}, the day after the 2026 running ended; ARRL had "
    "published nothing dated for 2027. Re-fetch the PDF and the calendar before the running.")

OPEN_2 = (
    "OPEN QUESTION 2: What should a DX entrant's Cabrillo QSO line look like? The sponsor publishes no QSO-line "
    "template. This app writes a DX entrant's sent exchange as the report alone, and leaves the exchange column of "
    "a DX station worked empty. A W/VE log written the second way was accepted and scored in 2025 (K1EO's line for "
    "PJ2T), but the one DX entrant's log examined (4U1UN) carried a filler in the sent column, so the DX entrant's "
    "line is unconfirmed against ARRL's robot.")

OPEN_3 = (
    "OPEN QUESTION 3: Is there a Cabrillo header value for the Limited Antennas overlay? The rules define the "
    "overlay and the upload form has a 'Limited Antennas (see rules)' checkbox, but neither they nor the Cabrillo "
    "specification's CATEGORY-OVERLAY list names a header value, so Contest Setup offers no overlay here: claim it "
    "on the upload form, which also takes the entry category from its own power, operator and assistance questions "
    "rather than from the header.")

LIMIT_1 = (
    "KNOWN LIMITATION 1: A station is W/VE or DX by its callsign alone, so a stateside KG4 call is scored as "
    "Guantanamo Bay. KG4 with a one- or three-letter suffix is an ordinary United States call - K1EO's 2025 log has "
    "KG4W sending VA, which the sponsor scored as a W/VE contact - but the country table gives every KG4 call to "
    "Guantanamo Bay: a W/VE entrant gets 5 points and a KG4 entity for it where the sponsor gives 2 points, and a "
    "DX entrant gets no credit for it at all. The section it sent is still logged, exported and counted. The model "
    "takes one test per side; this contest needs 'sent a section, or signs from one of these entities'.")

LIMIT_2 = (
    "KNOWN LIMITATION 2: A maritime or aeronautical mobile's ITU region cannot be logged. Rule 4.3: "
    f"'{RULE_4_3}'. There is no field for it. A /MM or /AM signing a DX call logs with an empty exchange and "
    "scores as the sponsor scores it (5 points, no multiplier: 'count for contact credit only'), but its Cabrillo "
    "line lacks the region; one signing a W/VE call is asked for a section it did not send, so it earns no credit "
    "and is left out of the Cabrillo file.")

notes = " ".join([
    f"ARRL 160-Meter Contest, the December {YEAR} running. verified: partial - the rules are the sponsor's 'ARRL "
    "160-Meter Contest Rules' PDF, Version 1.2b (contests.arrl.org/ContestRules/160M-Rules.pdf, HTTP Last-Modified "
    f"2024-08-22), the rules document current on {FETCHED}; ARRL had published nothing dated for {YEAR}. Fetched "
    f"{FETCHED} together with the contest page (arrl.org/160-meter), the portal, the calendar, the Contest "
    "Multipliers List, the 2020 summary sheet, the upload form, the 2025 results database and two logs the sponsor "
    "publishes; all banked in docs/research/arrl160_rules_2027.txt, written up in docs/research/arrl160_rules.md, "
    "and this file is generated from them by docs/research/gen_arrl160.py.",
    f"DATES: the rules give the formula '{FORMULA}', the calendar (Version 1.5.2, Revised July 9, 2025) prints "
    f"{YEAR} as '{printed(friday, sunday)}', and the two agree for every year the calendar prints (2026-2031). "
    f"The window is {iso(start)} to {iso(end)}: 'through 1559' closes at 1600, the rules' 'entire 42-hour period'. "
    "CW only, 1.8 MHz only, no operating time limit.",
    "SIDES: W/VE is the United States and Canada and, by rule 2.1.1, Alaska, Hawaii, the Caribbean US possessions "
    "KP1-KP5 and the Pacific territories KH0-KH9, which 'participate as W/VE stations and count as ARRL sections' "
    f"- {len(WVE_CODES)} DXCC entities, taken by code from the ARRL DXCC List (January 2026 Edition). Guantanamo "
    "Bay (KG4), St. Paul (CY9) and Sable (CY0) are DX. W/VE may work anyone; DX may work only W/VE.",
    "EXCHANGE: W/VE send a report and their ARRL/RAC section; DX send a report only, so a DX station's row has no "
    "section and is complete without one.",
    NOTE_POINTS,
    "Maritime and aeronautical mobiles outside the US and Canada give contact credit and no multiplier (OPRG.5.1). "
    "No bonuses, no score factors. Dupes: one band and one mode, so a station counts once.",
    f"Cabrillo CONTEST: {CONTEST} - the 'cabrillo_id' of the sponsor's own results database and the header of the "
    "logs it publishes; LOCATION is the section, or DX ('Outside US/Canada' on the upload form).",
    OPEN_1, OPEN_2, OPEN_3, LIMIT_1, LIMIT_2,
])

caveats = [
    {
        "kind": "scoreAffecting",
        "summary": "A stateside KG4 call (KG4W) is scored as Guantanamo Bay: 5 points and an entity for a W/VE "
                   "entrant where ARRL gives 2 points, and no credit for a DX entrant.",
        "detail": LIMIT_1,
    },
    {
        "kind": "scoreAffecting",
        "summary": "No field for a maritime or aeronautical mobile's ITU region; one signing a W/VE call earns "
                   "no credit and is left out of the Cabrillo file.",
        "detail": LIMIT_2,
    },
    {
        "kind": "ruleInference",
        "summary": "A DX entrant's contacts score 2 points, and the United States and Canada are never DXCC "
                   "multipliers: read from ARRL's summary sheet, 2025 results and a published log, not from a "
                   "rule sentence.",
        "detail": NOTE_POINTS,
    },
    {
        "kind": "ruleInference",
        "summary": "DX entrants: the Cabrillo line carries the report alone as the sent exchange. ARRL "
                   "publishes no template to check that against.",
        "detail": OPEN_2,
    },
    {
        "kind": "provenance",
        "summary": f"Rules read are Version 1.2b, the edition current on {FETCHED}. Re-check before December {YEAR}.",
        "detail": OPEN_1,
    },
    {
        "kind": "cosmetic",
        "summary": "Limited Antennas overlay: no Cabrillo header value is published. Claim it on ARRL's upload form.",
        "detail": OPEN_3,
    },
]

for caveat in caveats:
    assert caveat["detail"] in notes, "caveat detail not in notes"
assert "verified: partial" in notes
assert notes.count("OPEN QUESTION") == 3 and notes.count("KNOWN LIMITATION") == 2
# `operatorAlerts` cuts each item at its first '.', '?' or '!': the headline
# must be a whole sentence with no earlier full stop in it.
for item in (OPEN_1, OPEN_2, OPEN_3, LIMIT_1, LIMIT_2):
    headline = re.match(r"(?:OPEN QUESTION|KNOWN LIMITATION) \d: ([^.?!]*[.?!])", item).group(1)
    assert len(headline.split()) >= 6, f"headline cut short: {headline!r}"

# ---------------------------------------------------------------------------
# The contest
# ---------------------------------------------------------------------------

wve_predicate = {"kind": "dxccIn", "codes": WVE_CODES}

contest = {
    "schemaVersion": 2,
    "id": "arrl160",
    "name": "ARRL 160-Meter Contest",
    "family": "dx",
    "sponsor": "American Radio Relay League (ARRL)",
    "cabrillo": {"contest": CONTEST, "location": "section", "categoryMode": "CW"},
    "bands": ["160m"],
    "modeClasses": ["cw"],
    # First match wins: a callsign in none of the eighteen entities is DX.
    "sides": [
        {"id": "wve", "label": "W/VE", "predicate": wve_predicate, "workedPredicate": wve_predicate},
        {"id": "dx", "label": "DX", "predicate": {"kind": "always"}, "workedPredicate": {"kind": "always"}},
    ],
    "exchange": [
        {"id": "rst", "kind": "rst", "sentBy": {"wve": {}, "dx": {}}},
        # Sent by W/VE only: required of a W/VE station, never asked of a DX one.
        {"id": "section", "kind": "token", "label": "Section", "shortLabel": "Sec",
         "sentBy": {"wve": {"sets": ["sections"]}},
         "fixed": True, "required": True, "prefill": ["callHistory", "stationMemory"]},
    ],
    "multipliers": [
        {"id": "section", "term": "section", "termPlural": "sections",
         "resolvers": [{"kind": "receivedToken", "element": "section", "set": "sections"}],
         "counting": {"wve": "once", "dx": "once"}, "roster": "sections"},
        # W/VE only. The eighteen W/VE entities "count only as ARRL sections";
        # /MM and /AM "count for contact credit only".
        {"id": "dx", "term": "DXCC entity", "termPlural": "DXCC entities",
         "resolvers": [{"kind": "dxccEntity", "from": "callsign", "list": "arrlViaCTY",
                        "exclude": WVE_CODES, "unlessSuffix": ["MM", "AM"]}],
         "counting": {"wve": "once"}, "layout": "workedOnly"},
    ],
    "points": [
        {"when": [{"side": ["wve"], "workedSide": ["dx"]}], "points": 5},
        {"points": 2},
    ],
    "dupe": {"scope": "band", "locationSensitive": False},
    "pairing": {"dx": ["wve"]},
    "categories": {
        "operator": ["SINGLE-OP", "MULTI-OP", "CHECKLOG"],
        "assisted": ["NON-ASSISTED", "ASSISTED"],
        "power": ["HIGH", "LOW", "QRP"],
        "mode": ["CW"],
        "transmitter": ["ONE"],
    },
    "schedule": [{"start": iso(start), "end": iso(end)}],
    "notes": notes,
    "caveats": caveats,
}

# The N1MM community's call history file (hint data, never a rule - banked in
# n1mm_contest_callhistory_verify.json): one column after the call, Exch1,
# which holds the section a W/VE station sends.
contest["sources"] = {
    "callHistory": contest_callhistory.source("arrl160", {"section": ["Exch1"]}, contest["exchange"]),
}

with open(OUT, "w", encoding="utf-8") as f:
    json.dump(contest, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(f"wrote {os.path.normpath(OUT)}: {iso(start)} to {iso(end)}, {len(WVE_CODES)} W/VE entities, "
      f"{len(bundled_abbrs)} sections; {contest_callhistory.describe('arrl160')}")
print("OK: rule sentences, results figures and published-log lines present; the calendar's "
      f"{YEAR} date is the formula's; the Contest Multipliers List is the bundled 85.")
