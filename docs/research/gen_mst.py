#!/usr/bin/env python3
"""Generate Resources/Parties/mst.json — the ICWC Medium Speed Test.

Per CONSTITUTION.md Article 2 nothing here is recalled: every rule sentence
the party depends on is asserted against the banked sponsor text before the
file is written, so a drifted rules page cannot regenerate this party.

WHAT IS UNUSUAL HERE, so the next reader is not surprised:

1. THERE ARE NO DATES. The sponsor prints a standing formula ("Every Monday:
   1300-1400Z and 1900-2000Z / Every Tuesday: 0300-0400Z"), which ships as
   `weeklySessions` and no `schedule` (Article 19 as amended 2026-12-07).

2. THE EXCHANGE HAS NO LOCATION. "Exchange: Name and QSO serial number" is
   the whole sentence, and the next line of the page is "Scoring:" — asserted
   below, so a state or a report cannot creep in unnoticed. Ships as
   `exchangeIncludesLocation: false`.

3. THE NAME IS SENT FIRST. The sponsor's order, and the WA7BNM summary's
   ("Name + QSO No."); N1MM's contest file lists its entry fields the other
   way round ("Serial Nr+Name"). `nameBeforeSerial: true` orders the default
   messages; the entry row keeps number-then-name.

4. THE MULTIPLIER IS THE CALLSIGN, ONCE. "multiplying total points by the
   number of unique callsigns worked" — and the sponsor's own example, 75
   QSOs "on all bands" with 40 unique calls = 3000, is replayed below.

5. THE CALL HISTORY FILE IS BORROWED. The N1MM listing carried
   ICWC-MST-055.txt on 2026-07-27 and carries no ICWC or MST file on
   2026-12-07, so - at KE5CW's request, 2026-12-07 - the party reads the
   CWT's CWOPS file for its Name column and nothing else (gen_callhistory.py
   maps `mst` to it). Said in the notes and in a caveat: it is another
   contest's roster.

Sources (all banked, all fetched 2026-12-07):

  mst_rules_2026.txt              internationalcwcouncil.org/mst-contest/
  mst_wa7bnm_2026.txt             contestcalendar.com/contestdetails.php?ref=720
  weekly_tests_cabnames_2026.txt  contestcalendar.com/cabnames.php
  n1mm_weekly_tests_2026.txt      N1MM Logger+ notes - behaviour reference only

  See mst_rules.md.

Run:  python3 docs/research/gen_mst.py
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


rules = read("mst_rules_2026.txt")
wa7bnm = read("mst_wa7bnm_2026.txt")
cabnames = read("weekly_tests_cabnames_2026.txt")
n1mm = read("n1mm_weekly_tests_2026.txt")

# ------------------------------------------------------------------ the rules
for quote in [
    "MST Contest [https://internationalcwcouncil.org/author/nverdi/] NVerdi2024-01-10T16:21:01+00:00",
    "a contest called the MST (Medium Speed Test) to help populate the CW bands",
    "Times: Every Monday: 1300-1400Z and 1900-2000Z Every Tuesday: 0300-0400Z",
    "Please keep speeds at 20-25wpm and be willing to reduce your speed on request.",
    "Power Levels: QRP (5W or less), LP (6W-100W), HP (Over 100W- maximum allowed for your station)",
    "160m: 1812-1828",
    "80m: 3528-3550",
    "7028-7050 in IARU region 2 (The Americas)",
    "20m: 14028-14050",
    "15m: 21028-21050",
    "10m: 28028-28050",
    "respect the QRP frequency of 7030 +/- 0.5khz where any running station (calling CQ) "
    "should be at 5 watts maximum",
    # The whole exchange: the sentence, and the line that follows it.
    "Exchange: Name and QSO serial number Scoring:",
    "3830scores.com website without logs. Keep logs available in your station.",
    "counting 1 point per QSO (work a station once per band only) and multiplying total "
    "points by the number of unique callsigns worked.",
    "If you had 75 QSOs on all bands with 40 unique call signs, your score is 75 x 40 = 3000.",
    "State which power class: QRP, LP, HP and check SO2R and/or remote operation if applicable.",
]:
    assert quote in rules, f"rules no longer print: {quote!r}"

# No band the page does not list: six lines, no WARC, no 6 m.
BANDS = ["160m", "80m", "40m", "20m", "15m", "10m"]
listed = re.findall(r"(?<![0-9])([0-9]+m):", rules)
assert listed == BANDS, f"rules now list {listed}"

# The sponsor's own example, replayed: points x unique calls, calls counted
# once across "all bands".
assert 75 * 40 == 3000

# Nothing in the rules names a CQ, a Cabrillo header or a report.
assert "CONTEST:" not in rules, "rules now print a Cabrillo header - drop the WA7BNM citation"
assert "RST" not in rules and "599" not in rules, "rules now mention a report"

# ----------------------------------------------------------- the registry page
for quote in [
    "Exchange: Name + QSO No.",
    "Work stations: Once per band",
    "QSO Points: 1 point per QSO",
    "Multipliers: Each call once",
    "Classes: Single Op (QRP/Low/High)",
    "Cabrillo name: ICWC-MST",
    "Mail logs to: (none)",
]:
    assert quote in wa7bnm, f"WA7BNM no longer prints: {quote!r}"
assert "ICWC Medium Speed Test | ICWC-MST |" in cabnames and "ref=720" in cabnames

# Behaviour reference: N1MM's contest file collects the number first.
assert "ICWC MST Every Monday 1300-1400 and 1900-2000UTC, Tuesday 0300-0400Z. " \
       "Exchange: Serial Nr+Name." in n1mm

# ------------------------------------------------------------------ assembly
CAVEAT_SESSIONS = (
    "THE APP KNOWS THE STANDING SESSIONS ONLY - Monday 1300-1400Z and 1900-2000Z, Tuesday "
    "0300-0400Z - and does not police how they are run. Not modelled: the 20-25 WPM band "
    "('Please keep speeds at 20-25wpm and be willing to reduce your speed on request' - the "
    "keyer speed is yours to set), the 7030 kHz request ('any running station (calling CQ) "
    "should be at 5 watts maximum'), and the SO2R and remote check-boxes, which are choices "
    "on the 3830 form with no Cabrillo field."
)

CAVEAT_NAMES = (
    "NAMES ARE PREFILLED FROM THE CWT'S CALL HISTORY FILE, BECAUSE THE MST HAS NONE OF ITS "
    "OWN. The N1MM listing carried ICWC-MST-055.txt on 2026-07-27 and carries no ICWC or "
    "MST file on 2026-12-07, so this contest reads the CWOPS file - the CWops Test's roster, "
    "many of the same operators - for the name alone; that file's member number or place "
    "is ignored. A station that is in neither your log nor that file gets no name offered, "
    "and an offered name is a hint: log the name you copy. If an ICWC-MST file returns, the "
    "mapping in gen_callhistory.py is the one line to change."
)

NOTES = (
    "Rules from the sponsor's own page: 'MST Contest', International CW Council, "
    "internationalcwcouncil.org/mst-contest/ (page timestamp 2024-01-10); fetched "
    "2026-12-07 and read verbatim. NOT A STATE QSO PARTY: a one-hour CW contest at 20-25 "
    "WPM, absent from the State QSO Party Challenge. A STANDING WEEKLY CONTEST, NO DATES: "
    "'Every Monday: 1300-1400Z and 1900-2000Z / Every Tuesday: 0300-0400Z' - shipped as "
    "weekly sessions, and each session is its own entry in the history because a score is "
    "posted per session. THE EXCHANGE IS A NAME AND A QSO NUMBER AND NOTHING ELSE - "
    "'Exchange: Name and QSO serial number' - no RST and NO LOCATION OF ANY KIND, so the "
    "entry row has no exchange field and Contest Setup asks for no location. The name is "
    "sent first (the sponsor's order, and the WA7BNM summary's 'Name + QSO No.'), which the "
    "default messages follow; the entry row collects the number first, then the name, as "
    "N1MM's contest file does. Every entrant sends the same shape, so there is no home "
    "region. CW ONLY, ONE POINT PER CONTACT, stations worked once per band ('counting 1 "
    "point per QSO (work a station once per band only)'). THE MULTIPLIER IS EVERY DIFFERENT "
    "CALLSIGN WORKED, COUNTED ONCE across all bands: 'multiplying total points by the "
    "number of unique callsigns worked. Example: If you had 75 QSOs on all bands with 40 "
    "unique call signs, your score is 75 x 40 = 3000.' NO bonus stations, NO final-score "
    "multipliers; QRP (5 W or less), LP (6-100 W) and HP are entry classes. Bands "
    "160/80/40/20/15/10 m; the kHz ranges the sponsor prints are band-plan guidance. The "
    "default CQ is CQ MST - the sponsor prints no CQ wording, and the contest's own name is "
    "what is sent on the air. NO LOG IS SUBMITTED: scores go to 3830scores.com 'without "
    "logs'; the Cabrillo CONTEST header ICWC-MST is the WA7BNM registry's (Article 1 "
    "exception - the sponsor prints no token), the export is for your own records, and its "
    "LOCATION line is your station profile's state because the contest exchanges none. "
    "CALL HISTORY IS BORROWED: names are prefilled from the N1MM listing's CWOPS file (the "
    "CWT's), read for the name alone; a name copied earlier in the same log outranks it. "
    "Nothing may follow the last marked "
    "item below: the caveats pass (gen_caveats.py) copies each item's body from the notes, "
    "and a trailing paragraph would ride along into the last caveat's detail. "
    f"KNOWN LIMITATION 1: {CAVEAT_SESSIONS} "
    f"KNOWN LIMITATION 2: {CAVEAT_NAMES}"
)

# One rule for every entrant - the sponsor's sentence names no side - so the
# two sides are the same sentence, not a copy made for convenience (Article 16).
RULE = {
    "classes": ["callsign"],
    "homeStateCountsViaCounty": False,
    "countScope": "once",
}

party = {
    "schemaVersion": 1,
    "id": "mst",
    "name": "ICWC Medium Speed Test",
    "cabrilloContest": "ICWC-MST",
    "homeState": "NA",
    "countyAbbrLength": 2,
    "validBands": BANDS,
    "points": {"phone": 1, "cw": 1, "digital": 1},
    "dupeScope": "bandMode",
    "multipliers": {"inState": dict(RULE), "outState": dict(RULE)},
    "bonuses": [],
    "allowedModes": ["cw"],
    "maxSimultaneousCounties": 1,
    "hasHomeRegion": False,
    "exchangeIncludesRST": False,
    "exchangeIncludesSerial": True,
    "exchangeIncludesName": True,
    "exchangeIncludesLocation": False,
    "nameBeforeSerial": True,
    "cqLabel": "MST",
    "weeklySessions": [
        {"weekday": "monday", "startUTC": "1300", "minutes": 60},
        {"weekday": "monday", "startUTC": "1900", "minutes": 60},
        {"weekday": "tuesday", "startUTC": "0300", "minutes": 60},
    ],
    "counties": [],
    "notes": NOTES,
    "caveats": [
        {
            "kind": "cosmetic",
            "summary": "Only the standing Monday and Tuesday sessions are known. The "
                       "20-25 WPM band and the 5 W request on 7030 kHz are yours to keep.",
            "detail": CAVEAT_SESSIONS,
        },
        {
            "kind": "cosmetic",
            "summary": "Names are prefilled from the CWT's call history file - the MST has "
                       "none of its own upstream. A hint only: log the name you copy.",
            "detail": CAVEAT_NAMES,
        },
    ],
}

for caveat in party["caveats"]:
    assert caveat["detail"] in party["notes"], "caveat detail not in notes"
assert party["notes"].count("KNOWN LIMITATION") == 2
assert "OPEN QUESTION" not in party["notes"]
assert "verified: partial" not in party["notes"].lower(), \
    "MST is fully verified - the marker must not appear"

# gen_callhistory.py owns the callHistory block; keep the one already there
# so running this script alone does not drop it.
path = os.path.join(PARTIES, "mst.json")
if os.path.exists(path):
    with open(path, encoding="utf-8") as f:
        previous = json.load(f)
    if "callHistory" in previous:
        party["callHistory"] = previous["callHistory"]

with open(path, "w", encoding="utf-8") as f:
    json.dump(party, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(f"wrote {path}: {len(BANDS)} bands, {len(party['weeklySessions'])} weekly sessions")
print("OK: rules and registry quotes present; the exchange sentence is followed by 'Scoring:'.")
