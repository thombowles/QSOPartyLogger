#!/usr/bin/env python3
"""Generate Resources/Parties/wrt.json — the Weekly RTTY Test (WRT).

Per CONSTITUTION.md Article 2 nothing here is recalled: every rule sentence
the party depends on is asserted against the banked sponsor text before the
file is written, so a drifted rules page cannot regenerate this party.

WHAT IS UNUSUAL HERE, so the next reader is not surprised:

1. THERE ARE NO DATES IN THE FILE. The sponsor prints a standing formula
   ("Held every Thursday night, 0145-0215Z (Friday UTC)") and nothing else -
   no table, no exceptions. It ships as one `weeklySessions` entry and no
   `schedule` (Article 19 as amended 2026-12-07).

2. THE FIRST DIGITAL-ONLY PARTY. "we will hold a half-hour RTTY Contest":
   `allowedModes: ["digital"]`, and the digital modes this app offers besides
   RTTY are barred by name (`excludedModes`), so the pickers offer RTTY alone.

3. THE RULES PAGE NAMES NO DUPE RULE. Read as once per band - the page's own
   "similar to ... CWT" (once per band), its NAQP advice (once per band and
   mode, one mode here), and the sponsor's own N1MM module (`DupeType =2`,
   "Each band" in N1MM's documentation) all agree - and shipped as OPEN
   QUESTION 1 with a ruleInference caveat, because no sentence says it.

4. THE MULTIPLIER IS THE CALLSIGN, ONCE. "Each unique call (once per
   session) is a multiplier" - the CWT's shape, `classes: ["callsign"]`,
   `countScope: "once"`.

5. A VE STATION'S "STATE" IS ITS PROVINCE (OPEN QUESTION 2). "W/VE - Name and
   State" - a Canadian station has no state, and 784 calls in the N1MM call
   history file carry a province. The literal DX is accepted too, though the
   sponsor asks for a prefix: nothing counts the element.

Sources (all banked, all fetched 2026-12-10):

  wrt_rules_2026.txt          radiosport.world/wrt.html
  wrt_udc_2024.txt            radiosport.world/WRT.udc - behaviour reference only
  n1mm_udc_editor_2026.txt    N1MM's reading of the module's keys - reference only
  wrt_wa7bnm_2026.txt         contestcalendar.com ref 753 and its Cabrillo name

  See wrt_rules.md.

Run:  python3 docs/research/gen_wrt.py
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


rules = read("wrt_rules_2026.txt")
udc = read("wrt_udc_2024.txt")
n1mm = read("n1mm_udc_editor_2026.txt")
wa7bnm = read("wrt_wa7bnm_2026.txt")

# ------------------------------------------------------------------ the rules
for quote in [
    "WRT, the Weekly RTTY Test",
    "starting Thursday evening Jan 4th (Friday Morning UTC) from 0145-0215Z we will hold "
    "a half-hour RTTY Contest.",
    "Rules are similar to the highly successful Wednesday CWT - notably unique callsigns "
    "are a multiplier.",
    "This standard format 30 minute RTTY test",
    "Held every Thursday night, 0145-0215Z (Friday UTC)",
    "Everyone Works Everyone",
    "Each unique call (once per session) is a multiplier",
    "1 Point per QSO",
    "10, 15, 20, 40, and 80 Meter bands",
    "100 Watt (Low-Power) and 5 Watt (QRP) Categories.",
    "Suggested Frequencies 3.585-3.590, 7.083-7.090, 14.083-14.090, 21.083-21.090, and "
    "28.083-28.090 MHz",
    "Exchange W/VE - Name and State DX - Name and Country Prefix",
    "N1MM users can use the WRT UDC module. (Most recently revised January 4, 2024).",
    "For other loggers without WRT support, we suggest using the NAQP contest. Ignore the "
    "logger's multiplier count; instead manually count unique callsigns per session for the "
    "multiplier.",
    "Report your results on 3830scores.com",
    "WRT Organizers: N3QE Tim Shoppa and WV4P Ron Koenig",
]:
    assert quote in rules, f"rules no longer print: {quote!r}"

BANDS = ["80m", "40m", "20m", "15m", "10m"]

# What the page does NOT say - each absence is a reading in the notes below,
# and a page that starts saying it must be read again.
lower = rules.lower()
assert "dupe" not in lower and "once per band" not in lower and "worked once" not in lower, \
    "rules now state a dupe rule - replace OPEN QUESTION 1 with the sponsor's sentence"
assert "province" not in lower, "rules now name provinces - replace OPEN QUESTION 2"
assert "CONTEST:" not in rules, "rules now print a Cabrillo header - drop the WA7BNM citation"
assert "RST" not in rules and "599" not in rules, "rules now mention a report"
assert "serial" not in lower, "rules now mention a serial number"
assert "bonus" not in lower, "rules now mention a bonus"
assert "160" not in rules, "rules now mention 160 m"
assert "high power" not in lower and "1500" not in rules, "rules now name a high-power class"
assert "except" not in lower and "holiday" not in lower and "cancel" not in lower, \
    "rules now name an exception to the weekly session"
assert "CQ " not in rules, "rules now name a CQ - set cqLabel"

# ------------------------------------------- the sponsor's own N1MM module
# Behaviour reference only (Article 1): read for the dupe rule the page does
# not state, and for agreement on the rest.
for quote in [
    "Revision =1.0.2",
    "LastUpdate =2024-01-04",
    "Name =WRT",
    "CabrilloName =WRT",
    "Mode =RTTY",
    "DupeType =2",
    "Multiplier1Name =CallSign",
    "PointsPerContact =1",
    "IsMultPer = 4",
    "NumMults = 1",
    "DefaultContestExchange =Name State",
    "SpecialInstructions = Report Score to 3830",
]:
    assert quote in udc, f"module no longer reads: {quote!r}"
# Empty keys, as the module sets them: no power multiplier, no bonus points.
assert "PowerMult = ZoneType =" in udc, "module now carries a power multiplier"
assert "BonusPoints = BonusPoints2 = DoNotCountMultOnlyFor" in udc, "module now carries a bonus"

# N1MM's documentation of the two keys the module sets.
assert "2 = Each band (stations may be worked once on each band - default value)" in n1mm
assert "4 OncePerContest" in n1mm

# ----------------------------------------------------------- the registry page
assert "Weekly RTTY Test | WRT |" in wa7bnm and "ref=753" in wa7bnm
for quote in ["Mode: RTTY", "Bands: 80, 40, 20, 15, 10m", "Classes: Single-Op (QRP/Low)",
              "Exchange: Name + (state/province/country)", "Work stations: Once per band",
              "QSO Points: 1 point per QSO", "Multipliers: Each callsign once",
              "Cabrillo name: WRT"]:
    assert quote in wa7bnm, f"WA7BNM page no longer reads: {quote!r}"

# ------------------------------------------------------------------ assembly
OQ_DUPE = (
    "THE RULES PAGE NAMES NO DUPE RULE - READ AS ONCE PER BAND. The page says nothing about "
    "working a station twice. Three things point the same way: the page's own 'Rules are "
    "similar to the highly successful Wednesday CWT', whose rule is 'work a station once per "
    "band only'; its advice to other loggers, 'we suggest using the NAQP contest', whose rule "
    "is once per band and mode, one mode here; and the sponsor's own N1MM module, "
    "WRT.udc revision 1.0.2, which sets DupeType 2 - 'Each band (stations may be worked once "
    "on each band)' in N1MM's documentation. So a station is one point per band, and a "
    "second contact on the same band is a dupe. A logger file is not the sponsor's rule "
    "(Article 1), so this stays a reading until the page says it."
)

OQ_PROVINCE = (
    "A VE STATION'S 'STATE' IS READ AS ITS PROVINCE. The exchange is 'W/VE - Name and State', "
    "and a Canadian station has no state; the thirteen provinces and territories are "
    "accepted, for the station worked and for you in Contest Setup. The N1MM call history "
    "file agrees - 784 of its 3,460 calls carry a province (WRT-075.txt, 2026-10-29). "
    "Nothing counts this element, so the reading costs no score either way."
)

KL_DUPE = (
    "A STATION LOGGED TWICE ON ONE BAND WITH TWO DIFFERENT EXCHANGES COUNTS AS TWO "
    "CONTACTS. This app's dupe check reads the received exchange as part of the contact - it "
    "has to, for a county mobile in a QSO party - so W1AW logged on 20 m as CT and logged "
    "again on 20 m as MA is two points here and one under a once-per-band rule. The "
    "multiplier is not affected: a callsign counts once. If the first copy was wrong, "
    "correct that row instead of logging the station again."
)

KL_SESSIONS = (
    "THE APP KNOWS THE STANDING SESSION ONLY - Friday 0145-0215Z, Thursday evening in North "
    "America. The page prints no dates and no exceptions; if a week is moved or dropped, the "
    "sponsor's announcement is what to follow. The categories are '100 Watt (Low-Power) and "
    "5 Watt (QRP)'; Contest Setup also offers High, which this contest does not have - "
    "choose Low or QRP."
)

KL_PREFIX = (
    "A DX PREFIX MUST BE ONE THE ARRL DXCC LIST PRINTS - OTHERWISE TYPE DX. The list prints "
    "Russia's prefixes with their call-area digit, so UA3 validates and a bare UA or R9 does "
    "not; it prints Brazil's and Venezuela's without one, so PY and YV validate and PY2 and "
    "YV5 do not. Of the nine prefixes in the N1MM call history file (WRT-075.txt), those two "
    "are refused, and KP4, YV, VP9, CM, HH, KP2 and VP5 validate. In Contest Setup a DX "
    "entrant's own location takes DX but not a country prefix. Nothing counts this element, "
    "so typing the list's form, or DX, costs nothing."
)

NOTES = (
    "Rules from the sponsor's own page: 'WRT, the Weekly RTTY Test', radiosport.world/wrt.html "
    "(organizers N3QE and WV4P), fetched 2026-12-10 and read verbatim; no revision marker is "
    "printed (server Last-Modified 2025-09-04). NOT A STATE QSO PARTY: a half-hour RTTY "
    "contest, 'similar to the highly successful Wednesday CWT', absent from the State QSO "
    "Party Challenge. A STANDING WEEKLY CONTEST, NO DATES: 'Held every Thursday night, "
    "0145-0215Z (Friday UTC)' - shipped as one weekly session, Friday 0145Z for 30 minutes, "
    "and each session is its own entry in the history because the sponsor counts 'per "
    "session'. THE EXCHANGE IS A NAME AND ONE MORE ELEMENT - no RST, no serial: 'W/VE - Name "
    "and State', 'DX - Name and Country Prefix'. The literal DX is accepted too, although "
    "the sponsor asks for a prefix: nothing counts this element, and a log has to take what "
    "a station sent. The sponsor prints no table of states; the 50 states and DC are "
    "accepted. Every entrant sends the same shape ('Everyone Works Everyone'), so there is "
    "no home region. RTTY ONLY: 'we will hold a half-hour RTTY Contest' - FT8, FT4 and PSK31 "
    "are refused. ONE POINT PER CONTACT ('1 Point per QSO'). THE MULTIPLIER IS EVERY "
    "DIFFERENT CALLSIGN WORKED, COUNTED ONCE: 'Each unique call (once per session) is a "
    "multiplier' - and to other loggers, 'manually count unique callsigns per session for "
    "the multiplier'. The name, the state and the prefix count for nothing. NO bonus "
    "stations, NO final-score multipliers; '100 Watt (Low-Power) and 5 Watt (QRP) "
    "Categories' are entry classes. Bands 80/40/20/15/10 m ('10, 15, 20, 40, and 80 Meter "
    "bands'); the suggested frequencies are a suggestion. NO LOG IS SUBMITTED: 'Report your "
    "results on 3830scores.com'. The Cabrillo CONTEST header WRT is the WA7BNM registry's "
    "(Article 1 exception - the rules page prints no token), the same name the sponsor's own "
    "N1MM module writes; the export is for your own records. CALL HISTORY: the N1MM "
    "listing's WRT file prefills the name and the state, province or prefix by callsign - a "
    "helping file; log what you copy. verified: partial - every rule is the sponsor's "
    "sentence but two readings, each marked below. Nothing may follow the last marked item "
    "below: the caveats pass (gen_caveats.py) copies each item's body from the notes, and a "
    "trailing paragraph would ride along into the last caveat's detail. "
    f"OPEN QUESTION 1: {OQ_DUPE} "
    f"OPEN QUESTION 2: {OQ_PROVINCE} "
    f"KNOWN LIMITATION 3: {KL_DUPE} "
    f"KNOWN LIMITATION 4: {KL_SESSIONS} "
    f"KNOWN LIMITATION 5: {KL_PREFIX}"
)

# One rule for every entrant - "Each unique call (once per session) is a
# multiplier" names no side - so the two sides are the same sentence, not a
# copy made for convenience (Article 16).
RULE = {
    "classes": ["callsign"],
    "homeStateCountsViaCounty": False,
    "countScope": "once",
}

CAVEATS = [
    {
        "kind": "ruleInference",
        "summary": "The rules page names no dupe rule; read as once per band, as the CWT it "
                   "follows, the NAQP it suggests and the sponsor's own N1MM module all count.",
        "detail": OQ_DUPE,
    },
    {
        "kind": "ruleInference",
        "summary": "A VE station's 'State' is read as its province - Canada has no states, and "
                   "the call history file shows the provinces sent.",
        "detail": OQ_PROVINCE,
    },
    {
        "kind": "scoreAffecting",
        "summary": "A station logged twice on one band with two different exchanges counts as "
                   "two contacts - correct the first row instead.",
        "detail": KL_DUPE,
    },
    {
        "kind": "cosmetic",
        "summary": "Only the standing Friday 0145Z session is known. Setup offers High power, "
                   "which this contest does not have - choose Low (100 W) or QRP (5 W).",
        "detail": KL_SESSIONS,
    },
    {
        "kind": "cosmetic",
        "summary": "A DX prefix must be in the DXCC list's own form - UA, R9, PY2 and YV5 are "
                   "refused; type UA3, PY, YV or DX. Nothing counts the element.",
        "detail": KL_PREFIX,
    },
]

party = {
    "schemaVersion": 1,
    "id": "wrt",
    "name": "Weekly RTTY Test (WRT)",
    "cabrilloContest": "WRT",
    "homeState": "NA",
    "countyAbbrLength": 2,
    "validBands": BANDS,
    "points": {"phone": 1, "cw": 1, "digital": 1},
    "dupeScope": "bandMode",
    "multipliers": {"inState": dict(RULE), "outState": dict(RULE)},
    "bonuses": [],
    "dxStyle": "prefix",
    "acceptsDXToken": True,
    "allowedModes": ["digital"],
    "excludedModes": ["FT8", "FT4", "PSK31"],
    "maxSimultaneousCounties": 1,
    "hasHomeRegion": False,
    "exchangeIncludesRST": False,
    "exchangeIncludesName": True,
    "weeklySessions": [
        {"weekday": "friday", "startUTC": "0145", "minutes": 30},
    ],
    "counties": [],
    "notes": NOTES,
    "caveats": CAVEATS,
}

for caveat in party["caveats"]:
    assert caveat["detail"] in party["notes"], "caveat detail not in notes"
assert party["notes"].count("OPEN QUESTION") == 2
assert party["notes"].count("KNOWN LIMITATION") == 3
assert len(re.findall(r"(?i)open questions?|known limitations?", party["notes"])) == 5, \
    "a marker phrase appears outside the marked items - gen_caveats would split on it"
assert "verified: partial" in party["notes"]

# gen_callhistory.py owns the callHistory block; keep the one already there
# so running this script alone does not drop it.
path = os.path.join(PARTIES, "wrt.json")
if os.path.exists(path):
    with open(path, encoding="utf-8") as f:
        previous = json.load(f)
    if "callHistory" in previous:
        party["callHistory"] = previous["callHistory"]

with open(path, "w", encoding="utf-8") as f:
    json.dump(party, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(f"wrote {path}: {len(BANDS)} bands, {len(party['weeklySessions'])} weekly session")
print("OK: rules, module, N1MM and registry quotes present; the page names no dupe rule "
      "and no province, as the notes say.")
