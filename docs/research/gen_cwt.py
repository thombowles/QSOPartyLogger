#!/usr/bin/env python3
"""Generate Resources/Parties/cwt.json — the CWops Test (CWT).

Per CONSTITUTION.md Article 2 nothing here is recalled: every rule sentence
the party depends on is asserted against the banked sponsor text before the
file is written, so a drifted rules page cannot regenerate this party.

WHAT IS UNUSUAL HERE, so the next reader is not surprised:

1. THERE ARE NO DATES IN THE FILE. The sponsor prints a standing formula
   ("Every Wednesday at 1300 - 1400z and 1900 - 2000z, and every Thursday at
   0300 - 0400z and 0700 - 0800z") and adds "The exact dates for CWT each week
   are posted in the above table". The table is therefore rebuilt here from
   the formula and compared cell by cell, and the sponsor's own calendar file
   is checked to be four weekly events with no exception dates. For 2026 the
   calendar file is the formula exactly, and the table is the formula in
   every cell but one: May's first week is printed "7-8", a Thursday and a
   Friday, where the Wednesday and Thursday were the 6th and 7th (the next
   row reads "13-14", and the calendar file has the 6th). Read as a
   misprint, asserted as exactly that one cell, and named in the notes. The
   formula ships as `weeklySessions` and no `schedule` (Article 19 as
   amended 2026-12-07).

2. ONE ELEMENT, TWO READINGS. "Just send your First Name and CWops member
   number. Non-members will send First Name, and State, Province, or DX
   Country prefix." Ships as `locationAcceptsMemberNumber: true` on an
   ordinary location element with `dxStyle: "prefix"`.

3. CWA IS A DECLARED TOKEN. "CW Academy students exchange: CWA, in place of
   State, Province or DX Country prefix." It rides `dxTokenAliases`, the
   field FQP's R1/R2/R3 use. Nothing counts it.

4. THE MULTIPLIER IS THE CALLSIGN, ONCE. "multiply total points by the number
   of unique callsigns worked" — the sponsor's own example, 75 QSOs with 40
   different callsigns = 3000, is replayed below.

5. THE LITERAL DX IS ACCEPTED TOO, though the sponsor asks for a prefix:
   nothing counts this element, and a log has to take what a station sent.
   It is also the way out for the one prefix shape the DXCC list refuses -
   a bare Russian UA or R9 (KNOWN LIMITATION 3).

Sources (all banked, all fetched 2026-12-07):

  cwt_rules_2026.txt              cwops.org/cwops-tests/
  cwt_calendar_2026.ics           cwops.org/wp-content/uploads/2026/02/CWOPSCWT2026.ics
  weekly_tests_cabnames_2026.txt  contestcalendar.com/cabnames.php
  n1mm_weekly_tests_2026.txt      N1MM Logger+ notes - behaviour reference only

  See cwt_rules.md.

Run:  python3 docs/research/gen_cwt.py
Then: python3 docs/research/gen_callhistory.py && python3 docs/research/gen_caveats.py
"""

import json
import os
import re
from datetime import date, timedelta

HERE = os.path.dirname(os.path.abspath(__file__))
PARTIES = os.path.join(HERE, "..", "..", "Resources", "Parties")


def read(name):
    with open(os.path.join(HERE, name), encoding="utf-8") as f:
        s = f.read()
    for a, b in [("’", "'"), ("‘", "'"), ("“", '"'), ("”", '"'),
                 ("–", "-"), ("—", "-"), (" ", " ")]:
        s = s.replace(a, b)
    return re.sub(r"\s+", " ", s)


rules = read("cwt_rules_2026.txt")
cabnames = read("weekly_tests_cabnames_2026.txt")
n1mm = read("n1mm_weekly_tests_2026.txt")
with open(os.path.join(HERE, "cwt_calendar_2026.ics"), encoding="utf-8") as f:
    ics = f.read().replace("\r\n", "\n")

# ------------------------------------------------------------------ the rules
for quote in [
    "CWops Tests (CWT) Please refer all inquiries to CWT Manager",
    "CWops Tests, or CWTs, are 60 minutes in duration and held on Wednesday and Thursday "
    "every week. There are now four events each week",
    "Six bands are used - 10, 15, 20, 40, 80 and 160m.",
    "Suggested frequencies are from 28 to 45 kHz from the band edges. However, this range "
    "should not be considered a limit",
    "Every Wednesday at 1300 - 1400z and 1900 - 2000z, and every Thursday at 0300 - 0400z "
    "and 0700 - 0800z.",
    "Note: The exact dates for CWT each week are posted in the above table.",
    'Call "CQ CWT". Exchange: Just send your First Name and CWops member number. '
    "Non-members will send First Name, and State, Province, or DX Country prefix.",
    "CW Academy students exchange: CWA, in place of State, Province or DX Country prefix.",
    'The CW Academy student should select "Academy Single OP" under class when logging '
    "results on 3830",
    "counting 1 point per QSO (work a station once per band only) and multiply total "
    "points by the number of unique callsigns worked.",
    "If you had 75 QSOs with 40 different callsigns, your score is 75 x 40 = 3000 points.",
    "State which power class: QRP, LP, HP. If applicable, check the SO2R and/or Remote "
    "operation checkbox(es).",
    "Packet, Skimmer, and Reverse Beacon systems are allowed, as is self-spotting.",
    "Report results by time segment: CWT-1300, CWT-1900, CWT-0300 or CWT-0700.",
]:
    assert quote in rules, f"rules no longer print: {quote!r}"

BANDS = ["160m", "80m", "40m", "20m", "15m", "10m"]

# The sponsor's own example, replayed: points x unique calls.
assert 75 * 40 == 3000

# Nothing in the rules names a report, a serial number or a Cabrillo header.
assert "CONTEST:" not in rules, "rules now print a Cabrillo header - drop the WA7BNM citation"
assert "RST" not in rules and "599" not in rules, "rules now mention a report"
assert "serial" not in rules.lower(), "rules now mention a serial number"

# ------------------------------------------- "the exact dates ... in the table"
# The table, rebuilt from the formula: every Wednesday-Thursday pair of 2026,
# a cell per pair under the month it falls in (a pair that straddles a month
# end is one day in each month).
YEAR = 2026
cells = {m: [] for m in range(1, 13)}
day = date(YEAR, 1, 1)
while day.year == YEAR:
    if day.weekday() == 2:                       # Wednesday
        thu = day + timedelta(days=1)
        if thu.month == day.month and thu.year == YEAR:
            cells[day.month].append(f"{day.day}-{thu.day}")
        else:
            cells[day.month].append(str(day.day))
            if thu.year == YEAR:
                cells[thu.month].append(str(thu.day))
    elif day.weekday() == 3 and day == date(YEAR, 1, 1):
        cells[1].append("1")                     # its Wednesday was last year
    day += timedelta(days=1)

expected = f"{YEAR} CWops Test (CWT) Schedule Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec"
for week in range(1, 6):
    row = [cells[m][week - 1] for m in range(1, 13) if len(cells[m]) >= week]
    expected += f" Week {week} " + " ".join(row)
expected += " [https://cwops.org/wp-content/uploads/2026/02/CWOPSCWT2026.ics]"

# ONE CELL OF THE SPONSOR'S TABLE IS NOT THE FORMULA. May's first week is
# printed "7-8" - a Thursday and a Friday - where the formula, the table's
# own next row ("13-14") and the sponsor's calendar file all put the
# Wednesday and Thursday on the 6th and 7th. Asserted as exactly this one
# cell, so a second difference - or a correction - stops the generator.
assert cells[5][0] == "6-7" and date(YEAR, 5, 7).weekday() == 3
MISPRINT = ("Week 1 1 4-5 4-5 1-2 6-7 3-4", "Week 1 1 4-5 4-5 1-2 7-8 3-4")
assert expected.count(MISPRINT[0]) == 1
assert expected not in rules, "the sponsor corrected the May cell - drop the misprint note"
assert expected.replace(*MISPRINT) in rules, (
    "the sponsor's table of exact dates differs from the weekly formula in more than "
    "the one known cell - read it, and ship the difference as a caveat or a schedule"
)
SESSIONS_IN_YEAR = sum(
    2 for d in range(365) if (date(YEAR, 1, 1) + timedelta(days=d)).weekday() in (2, 3)
)

# The sponsor's calendar file: four weekly events, an hour each, to year end,
# with no exception dates.
events = re.findall(r"BEGIN:VEVENT\n(.*?)END:VEVENT", ics, flags=re.S)
got = sorted(
    (re.search(r"DTSTART:(\S+)", e).group(1), re.search(r"DTEND:(\S+)", e).group(1),
     re.search(r"RRULE:(\S+)", e).group(1))
    for e in events
)
assert got == [
    ("20260101T030000Z", "20260101T040000Z", "FREQ=WEEKLY;BYDAY=TH;UNTIL=20261231T235900Z"),
    ("20260101T070000Z", "20260101T080000Z", "FREQ=WEEKLY;BYDAY=TH;UNTIL=20261231T235900Z"),
    ("20260107T130000Z", "20260107T140000Z", "FREQ=WEEKLY;BYDAY=WE;UNTIL=20261231T235900Z"),
    ("20260107T190000Z", "20260107T200000Z", "FREQ=WEEKLY;BYDAY=WE;UNTIL=20261231T235900Z"),
], f"calendar file drifted: {got}"
assert "EXDATE" not in ics and "RDATE" not in ics, "calendar file now carries exceptions"

# ----------------------------------------------------------- the registry page
assert "CWops Test (CWT) | CW-OPS |" in cabnames and "ref=498" in cabnames

# Behaviour reference: N1MM's one field for the second element, and its
# call history lookup of the number.
for quote in [
    "CWops Mini CWT Several 1-hour mini-contests each week. Each 1-hour segment is a "
    "separate contest.",
    "Log Type: CWOPS",
    "Name and membership number (members - e.g. Fred 1234)",
    "Name and state/province/country (non-members - e.g. Wilma NY)",
    "Call history lookup for member numbers in the Sect or Exch1 field of the call history "
    "file is supported.",
]:
    assert quote in n1mm, f"N1MM note no longer prints: {quote!r}"

# ------------------------------------------------------------------ assembly
CAVEAT_DUPE = (
    "A STATION LOGGED TWICE ON ONE BAND WITH TWO DIFFERENT EXCHANGES COUNTS AS TWO "
    "CONTACTS. The sponsor counts a station 'once per band only'. This app's dupe check "
    "reads the received exchange as part of the contact - it has to, for a county mobile "
    "in a QSO party - so K1RV logged on 20 m as 2381 and logged again on 20 m as MA is two "
    "points here and one for the sponsor. The multiplier is not affected: a callsign "
    "counts once. If the first copy was wrong, correct that row instead of logging the "
    "station again."
)

CAVEAT_SESSIONS = (
    "THE APP KNOWS THE STANDING SESSIONS ONLY - Wednesday 1300-1400Z and 1900-2000Z, "
    "Thursday 0300-0400Z and 0700-0800Z. The sponsor adds 'The exact dates for CWT each "
    "week are posted in the above table'; its 2026 calendar file is the formula exactly, "
    "and its 2026 table is the formula with no week missing and one cell different - May's "
    "first week is printed '7-8', a Thursday and a Friday, where the Wednesday and Thursday "
    "were the 6th and 7th; read as a misprint (gen_cwt.py rebuilds the table and compares "
    "it). No later year's table has been read. Not modelled: the CW Academy class (a student "
    "'should select Academy Single OP under class when logging results on 3830') and the "
    "SO2R and Remote check-boxes, which are choices on the 3830 form with no Cabrillo "
    "field."
)

CAVEAT_RUSSIA = (
    "A BARE RUSSIAN PREFIX IS REFUSED - TYPE UA3, UA9 OR DX. A DX country prefix is checked "
    "against the ARRL DXCC list, which prints Russia's prefixes with their call-area digit "
    "(UA1, UA3, UA4, UA6 for European Russia; UA2 for Kaliningrad; UA8, UA9, UA0 for Asiatic "
    "Russia), so UA3 validates and a bare UA or R9 does not. Of the 3,113 calls with a value "
    "in the N1MM call history file of 2026-12-04, four carry one (UA three times, R9 once); "
    "every other country prefix in that file validates. Nothing counts this element, so "
    "typing the prefix with its digit, or DX, costs nothing."
)

NOTES = (
    "Rules from the sponsor's own page: 'CWops Tests (CWT)', The CW Operators Club, "
    "cwops.org/cwops-tests/, with its 2026 schedule table and the 2026 calendar file it "
    "links (CWOPSCWT2026.ics); fetched 2026-12-07 and read verbatim. No revision marker is "
    "printed. NOT A STATE QSO PARTY: a one-hour CW contest, absent from the State QSO Party "
    "Challenge. A STANDING WEEKLY CONTEST, NO DATES: 'Every Wednesday at 1300 - 1400z and "
    "1900 - 2000z, and every Thursday at 0300 - 0400z and 0700 - 0800z' - shipped as four "
    "weekly sessions, and each session is its own entry in the history because the sponsor "
    "takes a score per session ('Report results by time segment: CWT-1300, CWT-1900, "
    "CWT-0300 or CWT-0700'). THE EXCHANGE IS A NAME AND ONE MORE ELEMENT - no RST, no "
    "serial: 'Just send your First Name and CWops member number. Non-members will send "
    "First Name, and State, Province, or DX Country prefix.' So the location field takes a "
    "member number (one to five digits) as well as a state, a province or a DX country "
    "prefix, both for the station worked and for you in Contest Setup; N1MM's CWOPS window "
    "has the same single 'Nr or S/P/C' field. 'CW Academy students exchange: CWA, in place "
    "of State, Province or DX Country prefix' - CWA is accepted as a declared token. The "
    "literal DX is accepted too, although the sponsor asks for a prefix: nothing counts "
    "this element, and a log has to take what a station sent. The sponsor prints no table "
    "of states or provinces; the 50 states, DC and the thirteen provinces and territories "
    "are accepted. Every entrant sends the same shape, so there is no home region. CW "
    "ONLY, ONE POINT PER CONTACT, stations worked once per band ('counting 1 point per QSO "
    "(work a station once per band only)'). THE MULTIPLIER IS EVERY DIFFERENT CALLSIGN "
    "WORKED, COUNTED ONCE across all bands: 'multiply total points by the number of unique "
    "callsigns worked. If you had 75 QSOs with 40 different callsigns, your score is 75 x "
    "40 = 3000 points.' The member number, the state and the prefix count for nothing. NO "
    "bonus stations, NO final-score multipliers; QRP, LP and HP are entry classes, for "
    "which the rules print no wattages. Bands 160/80/40/20/15/10 m; the '28 to 45 kHz from "
    "the band edges' range is a suggestion. Spotting is unrestricted ('Packet, Skimmer, "
    "and Reverse Beacon systems are allowed, as is self-spotting'). The default CQ is the "
    "sponsor's: 'Call \"CQ CWT\"'. NO LOG IS SUBMITTED: scores go to 3830scores.com within "
    "48 hours; the Cabrillo CONTEST header CW-OPS is the WA7BNM registry's (Article 1 "
    "exception - the sponsor prints no token), the export is for your own records, and "
    "when your own exchange is a member number its LOCATION line is your station "
    "profile's state, because a number is not a place. CALL HISTORY: the N1MM listing's "
    "CWOPS file prefills the name and the number (or the place) by callsign - a helping "
    "file; log what you copy. Nothing may follow the last marked item below: the caveats "
    "pass (gen_caveats.py) copies each item's body from the notes, and a trailing "
    "paragraph would ride along into the last caveat's detail. "
    f"KNOWN LIMITATION 1: {CAVEAT_DUPE} "
    f"KNOWN LIMITATION 2: {CAVEAT_SESSIONS} "
    f"KNOWN LIMITATION 3: {CAVEAT_RUSSIA}"
)

# One rule for every entrant - the sponsor's sentence names no side, member or
# not - so the two sides are the same sentence, not a copy made for
# convenience (Article 16).
RULE = {
    "classes": ["callsign"],
    "homeStateCountsViaCounty": False,
    "countScope": "once",
}

party = {
    "schemaVersion": 1,
    "id": "cwt",
    "name": "CWops Test (CWT)",
    "cabrilloContest": "CW-OPS",
    "homeState": "NA",
    "countyAbbrLength": 2,
    "validBands": BANDS,
    "points": {"phone": 1, "cw": 1, "digital": 1},
    "dupeScope": "bandMode",
    "multipliers": {"inState": dict(RULE), "outState": dict(RULE)},
    "bonuses": [],
    "dxStyle": "prefix",
    "acceptsDXToken": True,
    "dxTokenAliases": ["CWA"],
    "allowedModes": ["cw"],
    "maxSimultaneousCounties": 1,
    "hasHomeRegion": False,
    "exchangeIncludesRST": False,
    "exchangeIncludesName": True,
    "locationAcceptsMemberNumber": True,
    "cqLabel": "CWT",
    "weeklySessions": [
        {"weekday": "wednesday", "startUTC": "1300", "minutes": 60},
        {"weekday": "wednesday", "startUTC": "1900", "minutes": 60},
        {"weekday": "thursday", "startUTC": "0300", "minutes": 60},
        {"weekday": "thursday", "startUTC": "0700", "minutes": 60},
    ],
    "counties": [],
    "notes": NOTES,
    "caveats": [
        {
            "kind": "scoreAffecting",
            "summary": "A station logged twice on one band with two different exchanges "
                       "counts as two contacts - correct the first row instead.",
            "detail": CAVEAT_DUPE,
        },
        {
            "kind": "cosmetic",
            "summary": "Only the standing Wednesday and Thursday sessions are known. The "
                       "Academy class and the SO2R and Remote boxes are 3830 form choices.",
            "detail": CAVEAT_SESSIONS,
        },
        {
            "kind": "cosmetic",
            "summary": "A bare Russian prefix (UA, R9) is refused - the DXCC list prints "
                       "Russia's by call area. Type UA3, UA9 or DX; nothing counts the "
                       "element.",
            "detail": CAVEAT_RUSSIA,
        },
    ],
}

for caveat in party["caveats"]:
    assert caveat["detail"] in party["notes"], "caveat detail not in notes"
assert party["notes"].count("KNOWN LIMITATION") == 3
assert "OPEN QUESTION" not in party["notes"]
assert "verified: partial" not in party["notes"].lower(), \
    "CWT is fully verified - the marker must not appear"

# gen_callhistory.py owns the callHistory block; keep the one already there
# so running this script alone does not drop it.
path = os.path.join(PARTIES, "cwt.json")
if os.path.exists(path):
    with open(path, encoding="utf-8") as f:
        previous = json.load(f)
    if "callHistory" in previous:
        party["callHistory"] = previous["callHistory"]

with open(path, "w", encoding="utf-8") as f:
    json.dump(party, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(f"wrote {path}: {len(BANDS)} bands, {len(party['weeklySessions'])} weekly sessions")
print(f"OK: rules, registry and N1MM quotes present; the {YEAR} table is the weekly "
      f"formula ({SESSIONS_IN_YEAR} sessions) but for the one known May cell, and the "
      f"calendar file is four weekly events.")
