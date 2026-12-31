#!/usr/bin/env python3
"""Generate idqp.json from the Idaho QSO Party's own documents.

Sources (committed alongside this script, so the run is reproducible):
  idqp_rules_2027.txt — text of https://idahoqsoparty.org/rules.htm, fetched
                        2026-12-30, dated for March 2027. THE AUTHORITY.
  idqp_counties.txt   — text of https://idahoqsoparty.org/MAPcountylist.htm,
                        "MAP & LIST of the 44 Idaho Counties"
  idqp_rules.md       — full rules research; the rest fetched 2026-07-26

Sponsor: Idaho QSO Party Contest Committee ("The SPUD RUN"), idahoqso@gmail.com.

RETRIEVAL NOTE: the county page 403s a plain fetch. It needs a browser
User-Agent AND a Referer of https://idahoqsoparty.org/ .

THE SATURDAY START IS NOT PRINTED. The date block still has a literal "xxxxZ"
where it should be. The other three instants are printed and right for 2027:
03:59Z on the 14th, 1400Z on the 14th, 01:59Z on the 15th. "ON THE AIR 12 Hours"
under each day gives 1600Z.

WATCH THE CLOCK CHANGE. US daylight time starts Sunday 14 March 2027, the second
day of the contest, so on Saturday the printed "EsT 12 noon" is 1700Z and
"11:59pm" is 0459Z, an hour later than the printed 03:59Z. The Z time is shipped
because it is the one the log is kept in; an open question in the notes.

WHAT DELIBERATELY DOES NOT SHIP, both verified and both unrepresentable:
  * "ALL QRP QSO's count 5 points" - PointsTable is keyed by mode alone and knows
    nothing of the entrant's power class. A QRP entrant is understated 2.5-5x.
  * the dormant-county bonus, which pays 500 OR 1000 OR 1500 depending which
    county, from a separately published list that changes yearly.

Usage:  python3 gen_idqp.py        (run from docs/research/)
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "Resources", "Parties", "idqp.json")
RULES = os.path.join(HERE, "idqp_rules_2027.txt")
COUNTIES = os.path.join(HERE, "idqp_counties.txt")


def read(path):
    s = open(path, encoding="utf-8", errors="replace").read()
    for a, b in [("’", "'"), ("‘", "'"), ("“", '"'), ("”", '"'),
                 ("–", "-"), ("—", "-"), (" ", " "), ("�", "")]:
        s = s.replace(a, b)
    return s


raw_rules = read(RULES)
rules = re.sub(r"\s+", " ", raw_rules)
counties_txt = read(COUNTIES)

# --- Counties: the sponsor's page lays them out as a table, so the text comes
# out as "ABBR" then "Name" - sometimes on one line, sometimes split. Collect
# every 3-letter code followed by a capitalised name. ---
body = counties_txt.split("Counties")[-1]
counties = {}
for abbr, name in re.findall(r"\b([A-Z]{3})\s+([A-Z][a-z]+(?: [A-Z][a-z]+)?)\b", body):
    name = " ".join(name.split())
    if abbr in counties and counties[abbr] != name:
        sys.exit(f"IDQP conflicting names for {abbr}: {counties[abbr]!r} vs {name!r}")
    counties[abbr] = name

assert len(counties) == 44, f"expected 44 ID counties, got {len(counties)}: {sorted(counties)}"
assert len(set(counties.values())) == 44, "ID county names not unique"
assert {len(a) for a in counties} == {3}, "ID codes are uniformly 3 letters"
assert "44 Idaho" in counties_txt, "the sponsor's own county count changed"
assert "the number of Idaho counties (44 total) is the multiplier" in rules

# THE B CLUSTER IS THE WORST IN THE REPO: ten counties begin with B, and BON is
# not a code at all, because Bonner and Bonneville would both claim it.
for abbr, name in [
    ("BAN", "Bannock"), ("BEA", "Bear Lake"), ("BEN", "Benewah"),
    ("BIN", "Bingham"), ("BLA", "Blaine"), ("BOI", "Boise"),
    ("BNR", "Bonner"), ("BNV", "Bonneville"),   # neither is BON
    ("BOU", "Boundary"), ("BUT", "Butte"),
    ("CAM", "Camas"), ("CAN", "Canyon"), ("CAR", "Caribou"), ("CAS", "Cassia"),
    ("CLA", "Clark"), ("CLE", "Clearwater"), ("CUS", "Custer"),
    ("LAT", "Latah"), ("LEM", "Lemhi"), ("LEW", "Lewis"), ("LIN", "Lincoln"),
    ("NEZ", "Nez Perce"), ("TWI", "Twin Falls"),     # two words each
    ("IDA", "Idaho"),      # the county, distinct from the never-sent ID token
    ("KOO", "Kootenai"), ("JEF", "Jefferson"), ("OWY", "Owyhee"),
]:
    assert counties.get(abbr) == name, f"{abbr} should be {name!r}, got {counties.get(abbr)!r}"
assert "BON" not in counties, \
    "BON is not an Idaho code - Bonner is BNR and Bonneville is BNV"
assert len([a for a in counties if a.startswith("B")]) == 10, \
    "the B cluster should be ten counties"

# --- Bands: "only 160 - 80 - 40 - 20 - 15 - 10 meters", stated twice. ---
BANDS = ["160m", "80m", "40m", "20m", "15m", "10m"]
assert "only 160 - 80 - 40 - 20 - 15 - 10 meters" in rules, "the band sentence changed"
assert rules.count("only 160 - 80 - 40 - 20 - 15 - 10 meters") >= 2, \
    "the sponsor states the band list twice; one of them is gone"
for excluded in ["60m", "30m", "17m", "12m", "6m", "2m", "1.25m", "70cm"]:
    assert excluded not in BANDS, f"{excluded} is not an IDQP band - HF only"

# --- The rule sentences this file encodes. ---
for quote in [
    # Contest period: the formula and the durations. NOT the printed dates.
    "Always the second full weekend of March",
    "Daylight time kicked in",
    # Exchange
    "Idaho stations send your counties three letter abbreviation",
    "W/VE stations (including KH6/KL7) send your state or province",
    "DX stations (including KH2/KP4, etc.) send your DXCC prefix/country",
    "the RST is no longer part of the contest",
    "you are not scored on RST reports",
    # Points
    "Each phone QSO counts as one point",
    "Each CW and Digital QSO counts as two points",
    # Multipliers
    "count each US state (including Idaho), Canada province, and DXCC country",
    "A multiplier is counted once per mode, regardless of the number of bands on which it is worked",
    "For non-Idaho stations: Idaho counties are multipliers",
    "An Idaho county multiplier will be counted once per mode",
    # County lines
    "Idaho stations on a county line may be claimed as a QSO and a multiplier from each county "
    "(2 QSO's and 2 multipliers)",
    # Dupes and modes
    "Stations may be worked once per mode, per band",
    "No cross-mode contacts are allowed",
    "FT-8 is incompatible with our exchange, so No FT-8 type modes",
    # Logs
    "ALL Logs must be Cabrillo files",
]:
    assert quote in rules, f"the rules no longer contain: {quote!r}"

# The QRP rate and the dormant-county bonus, whose counties are on their own page.
assert "ALL QRP QSO's count 5 points" in rules, \
    "the QRP points rule changed - revisit pointRules"
assert "Bonus Points for activating dormant counties" in rules and \
    "500 bonus points (or 1000) (or 1500)" in rules, \
    "the dormant-county bonus changed - revisit the bonuses"
assert "MORE THAN 10 contacts" in rules
dormant_page = open(os.path.join(HERE, "idqp_dormant_2027.txt"), encoding="utf-8").read()
assert "County\t2027 Bonus" in dormant_page, "the list is not 2027's"
assert "makes 10 valid QSO's" in dormant_page
DORMANT = {}
for code, value in re.findall(r"^([A-Z]{3})\t(\d+)$", dormant_page, re.M):
    DORMANT.setdefault(int(value), []).append(code)
assert {v: len(c) for v, c in DORMANT.items()} == {500: 20, 1000: 5}, DORMANT
assert all(c in counties for codes in DORMANT.values() for c in codes)

# --- Modes: FT8 and FT4 barred by name (excludedModes). ---
#
# "D. Digital only, these include any digital mode that requires operator input,
# FT-8 is incompatible with our exchange, so No FT-8 type modes". The ban is on
# the TYPE, and the reason given - an exchange the mode's fixed messages cannot
# carry - is FT4's as much as FT8's, so both are barred; every other digital mode
# the app names (RTTY, PSK31) takes operator input. Re-read 2026-12-02 against the
# live rules page (Last-Modified 2026-03-25), which still says it word for word.
EXCLUDED_MODES = ["FT8", "FT4"]
assert "these include any digital mode that requires operator input, FT-8 is incompatible " \
    "with our exchange, so No FT-8 type modes" in rules, "the digital-mode sentence changed"

# The date block. The Saturday start is a literal placeholder; if it is ever
# filled in, use it.
for printed in [
    "The IDQP starts Saturday, March 13",
    "xxxxZ (13/March/2027 GMT) EsT 12 noon (Saturday morning, local time, USA)",
    "END TIME FOR SATURDAY is 03:59Z (14/March/2027, GMT) EsT 11:59pm midnight",
    "START TIME FOR SUNDAY 1400Z (14/March/2027, GMT) EDT 10 AM",
    "END TIME FOR SUNDAY is 01:59Z (15/March/2027, GMT) EDT 9:59 PM",
]:
    assert printed in rules, f"the date block changed: {printed!r} - RE-READ IT and re-derive the schedule"
# ...and the length that gives the missing start.
for anchor in ["03:59Z", "1400Z", "01:59Z", "12 Hours"]:
    assert anchor in rules, f"the date block no longer prints {anchor!r}"

idqp = {
    "schemaVersion": 1,
    "id": "idqp",
    "name": "Idaho QSO Party",
    # The rules require Cabrillo but print no CONTEST: token anywhere;
    # WA7BNM registry (Article 1's codified exception).
    "cabrilloContest": "ID-QSO-PARTY",
    "homeState": "ID",
    "countyAbbrLength": 3,
    # "only 160 - 80 - 40 - 20 - 15 - 10 meters" - HF only, no WARC, no VHF.
    "validBands": BANDS,
    # "Each phone QSO counts as one point. Each CW and Digital QSO counts as two."
    # "ALL QRP QSO's count 5 points. voice, CW, digital."
    "points": {"phone": 1, "cw": 2, "digital": 2},
    "pointRules": [{"when": [{"entrantPower": ["QRP"]}], "points": 5}],
    # "Stations may be worked once per mode, per band."
    "dupeScope": "bandMode",
    "multipliers": {
        # "count each US state (including Idaho), Canada province, and DXCC
        # country as 'a' (one) multiplier."
        "inState": {
            "classes": ["county", "state", "province", "dx"],
            # "each US state (INCLUDING IDAHO)" - stated outright, as SCQP does,
            # and Idaho stations send a county so the token ID is never received.
            "homeStateCountsViaCounty": True,
            # "A multiplier is counted once per mode, regardless of the number of
            # bands on which it is worked."
            "countScope": "perMode",
            # The sponsor counts DXCC entities individually -- see the
            # multiplier quote in the notes. Resolved against the ARRL
            # DXCC List (Resources/DXCC, generated by gen_dxcc.py).
            "dxCountsEntities": True,
        },
        # "For non-Idaho stations: Idaho counties are multipliers ... counted
        # once per mode, regardless of the number of bands."
        "outState": {
            "classes": ["county"],
            "homeStateCountsViaCounty": False,
            "countScope": "perMode",
        },
    },
    # "Any Expedition or Rover or a home station residing in a county ... will get
    # 500 bonus points (or 1000) (or 1500) (see list) if they make MORE THAN 10
    # contacts": one rule for each value on the 2027 list.
    "bonuses": [
        {"type": "activatedCountyCount", "minQSOs": 11, "points": value, "counties": sorted(codes),
         "categories": ["FIXED", "MOBILE", "PORTABLE", "ROVER", "EXPEDITION"]}
        for value, codes in sorted(DORMANT.items())
    ],
    # "DX stations send your DXCC prefix/country", and Idaho stations count DXCC
    # countries individually.
    "dxStyle": "prefix",
    # Phone, CW and digital - "any digital mode that requires operator input",
    # so "No FT-8 type modes": FT8 and FT4 are barred by name (see above).
    "allowedModes": ["phone", "cw", "digital"],
    "excludedModes": EXCLUDED_MODES,
    # A contact in a mode the sponsor rules out is not a contest QSO, so the
    # Cabrillo file leaves it out; the ADIF keeps it. Added 2026-12-02.
    "cabrilloOmitsExcludedModes": True,
    # "may be claimed as a QSO and a multiplier from each county (2 QSO's and 2
    # multipliers)."
    "maxSimultaneousCounties": 2,
    # "the RST is no longer part of the contest ... you are not scored on RST
    # reports." The exchange is a county, or a state/province, or a DX prefix.
    "exchangeIncludesRST": False,
    # Inferred rather than stated - see notes and idqp_rules.md section 13.
    "outStateWorksHomeStationsOnly": True,
    # Three of the four instants are printed. The Saturday start is "xxxxZ", and
    # comes from "ON THE AIR 12 Hours" before the printed 03:59Z.
    "schedule": [
        {"start": "2027-03-13T16:00:00Z", "end": "2027-03-14T04:00:00Z"},
        {"start": "2027-03-14T14:00:00Z", "end": "2027-03-15T02:00:00Z"},
    ],
    "counties": [{"abbr": a, "name": n} for a, n in sorted(counties.items(), key=lambda kv: kv[1])],
    "hubSpots": {
        "tableURL": "http://qsopartyhub.com/idqp-table.php",
        "postURL": "http://qsopartyhub.com/idqp-spots.php",
    },
    "notes": (
        "verified: partial - rules from the Idaho QSO Party's own pages, "
        "https://idahoqsoparty.org/rules.htm and its 'MAP & LIST of the 44 Idaho Counties', the "
        "rules read 2026-12-30 with their March 2027 dates. The scoring is the 2026 party's, "
        "unchanged. Sponsor contact idahoqso@gmail.com; logs to "
        "https://idqp.contesting.com/idqpsubmitlog.php, Cabrillo required. Known as THE SPUD RUN. "
        "Idaho is also one of the seven states of the 7th Call Area QSO Party, so this county list "
        "is reusable when 7QP is built. "
        "THE SATURDAY START IS WORKED OUT, NOT PRINTED. The sponsor's date block has a literal "
        "'xxxxZ' where it should be. The other three times are printed: Saturday ends at 03:59Z on "
        "14 March 2027, Sunday runs from 1400Z to 01:59Z. 'ON THE AIR 12 Hours' under each day "
        "puts the Saturday start at 1600Z. "
        "THE EXCHANGE CARRIES NO SIGNAL REPORT - 'the RST is no longer part of the contest ... you "
        "are not scored on RST reports' - the fourth party after MDC, MNQP and NCQP to drop it. "
        "Idaho stations send a county code and nothing else; W/VE stations send a state or "
        "province, with ALASKA AND HAWAII COUNTING AS W/VE; DX stations send a DXCC prefix, with "
        "GUAM AND PUERTO RICO COUNTING AS DX. Phone 1 point, CW and digital 2. Multipliers count "
        "ONCE PER MODE on both sides - not per band. Idaho stations count all 50 states INCLUDING "
        "IDAHO, the provinces and DXCC countries individually with no cap; everyone else counts "
        "the 44 Idaho counties. Idaho itself is reachable only through a county, which the sponsor "
        "states outright. County lines pay '2 QSO's and 2 multipliers', logged as separate lines, "
        "which is what this app writes; county lines are defined by County Hunter rules, by "
        "reference. Six bands, 160 m through 10 m, stated twice. "
        "FT8 AND FT4 ARE BARRED, AND THIS APP BARS THEM. The sponsor's digital modes are those "
        "'that require operator input', and it gives the reason for the ban - 'FT-8 is "
        "incompatible with our exchange, so No FT-8 type modes' - since the exchange is a county "
        "abbreviation; FT4 is the same type. The mode pickers leave the two out, typing FT8 or "
        "FT4 is refused, and the radio bar warns while the next contact would be logged in one "
        "of them. A contact logged in either anyway earns no points and no multiplier, and the "
        "Cabrillo export leaves it out, while the ADIF export keeps it. "
        "QRP QSOs PAY 5 POINTS IN EVERY MODE (pointRules, 2026-12-31): 'ALL QRP QSO's count 5 "
        "points. voice, CW, digital.' That is read as QSOs made BY a QRP station, since a "
        "worked station's power is in no exchange. THE DORMANT-COUNTY BONUS IS PAID FROM THE "
        "SPONSOR'S 2027 LIST: 'Any Expedition or Rover or a home station' that activates a "
        "county no one activated in the previous year or years earns its listed 500 or 1000 "
        "points; 1500 is possible and on no county this year. The rules want MORE THAN 10 "
        "contacts and the list's own page says '10 valid QSO's', so eleven are asked for, "
        "which satisfies both. The list changes every year: idqp_dormant_2027.txt. "
        "Cabrillo CONTEST value ID-QSO-PARTY per the WA7BNM registry - the rules require Cabrillo "
        "but print no header token. Counties are 44 with uniform 3-letter codes, and THE B CLUSTER "
        "IS THE WORST IN THIS APP: ten counties begin with B and BON IS NOT A CODE AT ALL, because "
        "Bonner (BNR) and Bonneville (BNV) would both claim it. Watch also BAN Bannock, BEA Bear "
        "Lake, BEN Benewah, BIN Bingham, BLA Blaine, BOI Boise, BOU Boundary and BUT Butte; the "
        "four Ca counties CAM Camas, CAN Canyon, CAR Caribou and CAS Cassia; CLA Clark against CLE "
        "Clearwater; and the four L counties LAT Latah, LEM Lemhi, LEW Lewis and LIN Lincoln. IDA "
        "is Idaho COUNTY, distinct from the ID state token, which is never sent. "
        "OPEN QUESTIONS (why this is partial): (1) THE SATURDAY START. US "
        "daylight time begins on Sunday 14 March 2027, so the page's Saturday local times, noon to "
        "11:59 pm Eastern, are 1700Z to 0459Z, an hour later than its own printed 03:59Z. The Z "
        "time is used here. One email to idahoqso@gmail.com would settle it. (2) Whether "
        "stations outside Idaho may work only Idaho stations. The objective and the multiplier "
        "rules both point that way but no sentence forbids other contacts outright, unlike MNQP "
        "and NCQP; the restriction ships ON, as for six other parties, so a stray non-Idaho "
        "contact is visibly flagged NO CREDIT rather than silently scored. (3) Whether an Idaho "
        "station counts a received Idaho county as a multiplier in its own right, on top of the "
        "Idaho state multiplier it yields; the county classes ship on for in-state entrants, which "
        "is the reading that makes the received token meaningful. (4) 'Multiply QSO x Mode "
        "multiplier x Mults' in the final-score rule uses a term defined nowhere else; read as a "
        "restatement of the once-per-mode multiplier scope, which is how this app behaves. (5) "
        "Whether ten contacts or eleven earn the dormant-county bonus."
    ),
}

with open(OUT, "w", encoding="utf-8") as f:
    json.dump(idqp, f, indent=2, ensure_ascii=False)
    f.write("\n")

print(f"idqp.json: {len(counties)} counties, uniform 3-letter codes")
print(f"  B cluster: 10 counties, and BON is not a code (Bonner BNR, Bonneville BNV)")
print(f"  points: phone 1, CW/digital 2; multipliers ONCE PER MODE both sides")
print(f"  exchange carries NO signal report; DX sends a prefix, uncapped")
print(f"  bands: {len(BANDS)} - 160 m through 10 m, stated twice")
print(f"  schedule: three printed instants; the Saturday start is 12 h before its printed end")
print(f"    2 windows, 12 h + 12 h = 24 h 13-15 March 2027")
print(f"  NOT shipped: QRP 5-point rule, tiered dormant-county bonus")
