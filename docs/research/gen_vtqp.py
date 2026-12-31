#!/usr/bin/env python3
"""Generate vtqp.json from the Vermont QSO Party sponsor's own two documents.

Sources (committed alongside this script, so the run is reproducible):
  vtqp_rules_2027.txt — textutil -convert txt of https://www.ranv.org/vtqso.doc,
                        "VERMONT QSO PARTY RULES", footer "30-OCT-2026".
                        THIS IS THE AUTHORITY.
  vtqp_page_2027.txt  — text of https://www.ranv.org/vtqso.html, page-dated
                        October 30 2026. The sponsor calls it a summary and
                        points at the .doc; it is used here only for the county
                        NAMES (the .doc prints abbreviations only), the end of
                        the period (the .doc misprints it) and the approved club.
  vtqp_rules.md       — full rules research, 2026 edition, with the 2027 changes
                        at its end; both files above fetched 2026-12-30

Sponsor: Radio Amateurs of Northern Vermont (RANV). Manager: W1SJ, w1sj@arrl.net.

The two documents cross-check each other on the county list: names come from the
page's table, and the resulting abbreviation set must equal the .doc's own
sentence "14 Vermont Counties: ADD, BEN, ...". Neither is trusted alone.

THE POWER MULTIPLIER SHIPS, x1.5 AND ALL. Rule 7(D)(1) pays QRP x2, low power
x1.5 and high power x1, and until 2026-07-28 ScoreMultipliers was [String: Int],
so nothing shipped at all: {QRP:2, LOW:1, HIGH:1} would have under-scored every
low-power entrant by 33% while looking correct. ScoreFactor made the factor an
exact fraction and this was the first party to want it.

GRID SQUARES AND THE CLUB STATION SHIP TOO, since 2026-12-31: `gridExchange`
with a third of the squares for Vermont entrants, and `multiplierStations`.

Usage:  python3 gen_vtqp.py        (run from docs/research/)
"""
import json
import os
import re
import sys
from datetime import date

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "Resources", "Parties", "vtqp.json")
RULES = os.path.join(HERE, "vtqp_rules_2027.txt")
PAGE = os.path.join(HERE, "vtqp_page_2027.txt")


def read(path):
    s = open(path, encoding="utf-8").read()
    return s.replace("’", "'").replace("“", '"').replace("”", '"')


rules = re.sub(r"\s+", " ", read(RULES))
page_raw = read(PAGE)
page = re.sub(r"\s+", " ", page_raw)

# --- Counties: the page's ABBR / NAME table, one cell per line in the text,
# bounded by the sponsor's own note under it. ---
block = re.search(r"VERMONT COUNTIES(.*?)1\. Take care", page_raw, re.S)
if not block:
    sys.exit("VTQP: the county table is gone from the sponsor's page — re-read it")

counties = {}
for abbr, name in re.findall(r"^([A-Z]{3})\n([A-Z][A-Z ]+?)$", block.group(1), re.M):
    name = " ".join(w.capitalize() for w in name.split())
    if abbr in counties and counties[abbr] != name:
        sys.exit(f"VTQP conflicting names for {abbr}: {counties[abbr]!r} vs {name!r}")
    counties[abbr] = name

assert len(counties) == 14, f"expected 14 VT counties, got {len(counties)}: {sorted(counties)}"
assert len(set(counties.values())) == 14, "VT county names not unique"
assert {len(a) for a in counties} == {3}, "VT abbreviations are uniformly 3 letters"

# The .doc states the abbreviations itself. Requiring the two sponsor documents
# to agree is the strongest cross-check available without a machine-readable file.
DOC_SENTENCE = ("14 Vermont Counties: ADD, BEN, CAL, CHI, ESS, FRA, GRA, LAM, "
                "ORA, ORL, RUT, WAS, WNH, WNS.")
assert DOC_SENTENCE in rules, \
    "the official rules' own county sentence changed — re-read vtqp_rules_2027.txt"
doc_abbrs = set(DOC_SENTENCE.split(":")[1].replace(".", "").replace(" ", "").split(","))
assert doc_abbrs == set(counties), \
    f"page table and rules sentence disagree: {doc_abbrs ^ set(counties)}"

# The sponsor names its own worst trap, which makes it the best spot check:
# "Take care to not mix up WiNdHam (WNH) and WiNdSor (WNS)!!"
assert "WiNdHam (WNH) and WiNdSor (WNS)" in page, "the sponsor's own trap note is gone"
for abbr, name in [
    ("WNH", "Windham"), ("WNS", "Windsor"),   # neither is the naive WIN
    ("GRA", "Grand Isle"),                    # NOT "Grand Island" — see rules.md 13
    ("CHI", "Chittenden"), ("CAL", "Caledonia"), ("LAM", "Lamoille"),
    ("ORA", "Orange"), ("ORL", "Orleans"),    # ORA/ORL are one letter apart
    ("ESS", "Essex"), ("FRA", "Franklin"), ("BEN", "Bennington"),
    ("ADD", "Addison"), ("RUT", "Rutland"), ("WAS", "Washington"),
]:
    assert counties.get(abbr) == name, f"{abbr} should be {name}, got {counties.get(abbr)!r}"

# --- Bands. This party publishes no band list: one prohibition and one blanket
# permission. See vtqp_rules.md section 10 for why 30/17/12 are IN (explicitly
# allowed for FT8/FT4, and validBands is not mode-scoped) and 60 m is OUT.
# "VHF and UHF frequencies are allowed" names no upper bound, so every VHF/UHF
# band the app has is IN: 33 cm (902 MHz) and 23 cm (1.24 GHz) are UHF, which
# runs to 3 GHz, and joined on 2026-12-02 once the app had them. ---
BANDS = ["160m", "80m", "40m", "30m", "20m", "17m", "15m", "12m", "10m",
         "6m", "2m", "1.25m", "70cm", "33cm", "23cm"]
assert ("Use of 30, 17 and 12 meters are prohibited except when operating FT8/FT4"
        in rules), "the WARC sentence changed — re-read it before trusting BANDS"
assert "VHF and UHF frequencies are allowed, but repeaters may not be used" in rules
assert "60m" not in BANDS, "60 m is excluded as an open question, not silently included"
# 60 m is excluded because the sponsor never mentions it. Assert that silence, so
# that a future edition adding 60 m fails here instead of passing unnoticed.
_freq_section = rules.split("8) Frequencies:")[1].split("9) Miscellaneous")[0]
assert "60 meter" not in _freq_section and "60m" not in _freq_section, \
    "the sponsor now says something about 60 m — re-read section 8 and revisit BANDS"

# --- The rule sentences this file encodes, quoted from the official .doc. ---
for quote in [
    # 2 Date/Time
    "will start at 0000 UTC on February 6, 2027",
    "Friday, February 5 and an end time of 7:00 PM EST on Sunday",
    "This is a 48 hour period",
    "The Vermont QSO Party will be held on the first full weekend of February",
    # 6 Exchange
    "Vermont stations send signal report and Vermont county",
    "W/VE stations (including Alaska and Hawaii) send signal report and state or province",
    "DX stations (including U.S. Territories) send signal report",
    "Properly configured contest software will determine the DXCC country and list the official prefix",
    # 7(A) Points
    "Phone contact is worth 1 point",
    "CW contact is worth 3 points",
    "RTTY contact is worth 2 points",
    "Digital contact is worth 2 points",
    # 7(B) Multipliers
    "DC is counted as MD",
    "13 Canadian Provinces and Territories (per RAC listing): AB, BC, MB, NB, NL, NS, NT, NU, ON, PE, QC, SK, YT",
    "U.S., Canada, Alaska and Hawaii will not count as DXCC multipliers",
    "A multiplier can be counted only once per mode, regardless of the number of bands on which it is worked",
    "For Non-Vermont stations: Vermont Counties and Vermont Club Stations",
    # 7(B)(c) county line
    "may be claimed as a QSO and a multiplier from each county (2 QSO's and 2 multipliers)",
    # 9(D) dupes
    "Stations may be worked once per mode, per band",
    # 1 objective / out-of-state scope
    "Stations outside Vermont work Vermont stations. Stations within Vermont work everyone",
    # 7(B)(f), new in the 2027 edition
    "An FT8 or FT4 contact cannot count for county multiplier credit",
    # 10(A)
    "(February 21, 2027 at 7PM EST)",
    "Contest logs with FT8 or FT4 contacts must be in ADIF format and are uploaded separately",
]:
    assert quote in rules, f"official rules no longer contain: {quote!r}"

# The power multiplier is real, is fractional, and SHIPS. If either assertion
# fails the sponsor changed the factors, which is the moment to change
# scoreMultipliers below to match — a wrong factor is a wrong score.
assert "multiply your score by 1.5" in rules, \
    "the x1.5 low-power multiplier changed — update scoreMultipliers"
assert "If all QSO's were made using 5W or less, multiply your score by 2" in rules

# The end of the period. The .doc prints "2400 UTC on February 8, 2027" and
# "Sunday, February 8, 2027", but February 8 2027 is a Monday, and it also says
# "This is a 48 hour period" and "7:00 PM EST on Sunday". The page has it right.
assert "0000 UTC Saturday February 6 and will end" in page.replace(",", ""), "the page's start changed"
assert "2400 UTC Sunday February 7" in page.replace(",", ""), "the page's end changed"
assert date(2027, 2, 6).weekday() == 5 and date(2027, 2, 7).weekday() == 6

# W1AW/1 paid a bonus in 2026 only (America250/YOTC). It left with the 2027 rules.
assert "W1AW" not in rules and "W1AW" not in page, "W1AW/1 is back - read what it pays"

# The approved club multiplier, which this app cannot model (see notes).
assert "Club multiplier for 2027: W1NVT" in page, "the approved club call changed"

HOME_GRIDS = ["FN34", "FN33", "FN32", "FN44", "FN35"]
assert f"which is a maximum of 5: ({', '.join(HOME_GRIDS)})" in rules
assert "dividing by 3, and rounding down" in rules
assert "An FT8 or FT4 contact cannot count for county multiplier credit." in rules
assert "All digital modes (WSJTx) count as a single mode." in rules
assert "RTTY is considered a legacy mode and is not part of this digital group" in page

vtqp = {
    "schemaVersion": 1,
    "id": "vtqp",
    "name": "Vermont QSO Party",
    # Rule 10(A) requires Cabrillo but neither document prints a CONTEST: token;
    # WA7BNM registry entry 236 (Article 1's codified exception).
    "cabrilloContest": "VT-QSO-PARTY",
    "homeState": "VT",
    "countyAbbrLength": 3,
    # No band list is published: 30/17/12 prohibited except FT8/FT4, VHF+UHF
    # allowed, "any frequency allowed by their license" otherwise. See rules.md 10.
    "validBands": BANDS,
    # "Phone 1 point ... CW 3 points ... RTTY 2 points ... Digital 2 points".
    # RTTY and WSJT-X pay alike, so four sponsor modes collapse into three mode
    # classes with no loss of points accuracy. CW at 3 is the highest in the repo.
    "points": {"phone": 1, "cw": 3, "digital": 2},
    # "Stations may be worked once per mode, per band", and RTTY "is not part of
    # this digital group".
    "dupeScope": "bandMode",
    "modeGroups": [{"id": "rtty", "label": "RTTY", "rawModes": ["RTTY"]}],
    # Rule 7(B)(f): FT8 and FT4 send a grid square, and these five are Vermont's.
    "gridExchange": {"rawModes": ["FT8", "FT4"], "homeGrids": HOME_GRIDS},
    # Rule 7(B)(e); the page names the call each year.
    "multiplierStations": ["W1NVT"],
    # "Use of 30, 17 and 12 meters are prohibited except when operating FT8/FT4"
    "bandRawModes": {band: ["FT8", "FT4"] for band in ("30m", "17m", "12m")},
    "multipliers": {
        # "For Vermont stations, the multipliers are: U.S. States, Canadian
        # Provinces, DXCC Countries, Vermont Counties and Vermont Club Stations."
        "inState": {
            "classes": ["county", "state", "province", "dx", "grid", "club"],
            # "totaling up the number of grid squares worked, dividing by 3, and
            # rounding down"
            "gridShare": {"per": 3},
            # The sponsor counts DXCC entities individually -- see the
            # multiplier quote in the notes. Resolved against the ARRL
            # DXCC List (Resources/DXCC, generated by gen_dxcc.py).
            "dxCountsEntities": True,
            # Not stated, and no multiplier total to settle it by arithmetic. VT
            # stations send a county, so the token VT is never received. Shipped
            # NOT counting, as for NHQP, MEQP, SDQP and ILQP. Open question.
            "homeStateCountsViaCounty": False,
            # "only once per mode, regardless of the number of bands"
            "countScope": "perMode",
            # No DX cap is stated on either side.
        },
        # "For Non-Vermont stations: Vermont Counties and Vermont Club Stations."
        "outState": {
            "classes": ["county", "grid", "club"],
            "homeStateCountsViaCounty": False,
            "countScope": "perMode",
        },
    },
    # None in the 2027 rules. W1AW/1's +2 per QSO was a 2026-only rule.
    "bonuses": [],
    # DX sends only a report, but the sponsor has the software supply the country
    # and rule 10(C) requires the logged exchange to carry the DXCC prefix, which
    # is what makes each entity a separate multiplier for VT entrants.
    "dxStyle": "prefix",
    # "Entrants may use any combination of modes" (rule 5).
    "allowedModes": ["phone", "cw", "digital"],
    # "2 QSO's and 2 multipliers" — the sponsor states the number outright.
    "maxSimultaneousCounties": 2,
    # "DC is counted as MD" — rule 7(B)(a).
    "stateAliases": {"DC": "MD"},
    # Every exchange form carries a signal report.
    "exchangeIncludesRST": True,
    # "Stations outside Vermont work Vermont stations." Stated outright, twice.
    "outStateWorksHomeStationsOnly": True,
    # Rule 7(D)(1), verbatim: "If all QSO's were made using 5W or less, multiply
    # your score by 2 / ... more than 5W and less than or equal to 150W output,
    # multiply your score by 1.5 / ... more than 150W, multiply your score by 1".
    # THE 1.5 IS THE POINT: it is why ScoreFactor exists. Rule 4 makes an
    # unmarked log high power. The sponsor states no rounding rule for the
    # resulting fraction; the app rounds down, once, per rules_md §8.
    "scoreMultipliers": {"power": {"QRP": 2, "LOW": 1.5, "HIGH": 1}},
    # "0000 UTC Saturday February 6 and will end 2400 UTC Sunday February 7",
    # "a 48 hour period". 2400Z Feb 7 is 0000Z Feb 8. Longest window of any
    # bundled party.
    "schedule": [{"start": "2027-02-06T00:00:00Z", "end": "2027-02-08T00:00:00Z"}],
    "counties": [{"abbr": a, "name": n} for a, n in sorted(counties.items(), key=lambda kv: kv[1])],
    "hubSpots": {
        "tableURL": "http://qsopartyhub.com/vtqp-table.php",
        "postURL": "http://qsopartyhub.com/vtqp-spots.php",
    },
    "notes": (
        "verified: partial - rules from the sponsor's OFFICIAL 2027 document, "
        "https://www.ranv.org/vtqso.doc ('VERMONT QSO PARTY RULES', footer 30-OCT-2026), "
        "read 2026-12-30, plus the RANV summary page "
        "https://www.ranv.org/vtqso.html (page-dated October 30, 2026) for the county NAMES and "
        "the approved club. The page says outright that it is a summary and that the .doc "
        "carries the specific rules, so the .doc is the authority throughout. Sponsor: Radio "
        "Amateurs of Northern Vermont; Contest Manager W1SJ, w1sj@arrl.net. 48 hours "
        "in one window, 0000Z Sat 6 Feb to 2400Z Sun 7 Feb 2027, the longest window of any "
        "bundled party. The .doc misprints the end as February 8, a Monday in 2027; its own "
        "'This is a 48 hour period' and '7:00 PM EST on Sunday', and the page's '2400 UTC Sunday "
        "February 7', settle it. NEW FOR 2027: the W1AW/1 bonus is gone, a single operator "
        "transmitting on two frequencies at once is a multi-operator entry, and FT8 and FT4 "
        "contacts earn no county multiplier. Phone "
        "1 point, CW 3 - the highest CW value of any bundled party - RTTY 2 and digital 2. "
        "Multipliers count ONCE PER MODE on both sides. Vermont stations count US states, "
        "Canadian provinces, DXCC countries, the 14 VT counties and approved VT club stations; "
        "everyone else counts VT counties and VT club stations only. The province list is the "
        "standard 13 with the standard NL spelling, read and confirmed rather than assumed. 'DC "
        "is counted as MD', so DC logs and credits Maryland. Alaska and Hawaii are W/VE here and "
        "send AK/HI - they are explicitly NOT DXCC multipliers. County lines pay '2 QSO's and 2 "
        "multipliers'; enter them as ADD/CHI and the app writes the two separate log lines the "
        "sponsor asks for. Stations outside Vermont work Vermont stations only, stated outright "
        "in rule 1 and repeated on the page. No band list is published - 30, 17 and 12 m are "
        "prohibited EXCEPT for FT8/FT4 on named frequencies, VHF and UHF are allowed, and any "
        "other licensed frequency is permitted. THE POWER MULTIPLIER IS APPLIED IN FULL, "
        "INCLUDING ITS HALF. Rule 7(D)(1): QRP (5W or less) x2, LOW POWER (over 5W to 150W) "
        "x1.5, high power x1, and rule 7(D) gives the formula as 'Final Score = Total Points X "
        "Total Multipliers X Power Multiplier'. The x1.5 shipped once the score factor became an "
        "exact fraction on 2026-07-28; before that this party shipped no power multiplier at all "
        "rather than a wrong whole number. THE SPONSOR STATES NO ROUNDING RULE FOR A FRACTIONAL "
        "FINAL SCORE - its only rounding instruction anywhere is rule 7(B)(f), on a fractional "
        "multiplier count, 'dividing by 3, and rounding down' - so this app rounds DOWN, once, "
        "on the whole points x multipliers product, which is the sponsor's own idiom and the "
        "direction that cannot overstate a claimed score. Rule 4: 'Logs not showing power output "
        "category will be listed as high power.' RTTY IS A MODE APART FROM FT8 (modeGroups, "
        "2026-12-31): 'RTTY is considered a legacy mode and is not part of this digital "
        "group', and 'All digital modes (WSJTx) count as a single mode'. FT8 AND FT4 COUNT "
        "GRID SQUARES, NOT COUNTIES OR STATES (gridExchange): Vermont entrants count the "
        "squares worked divided by 3 and rounded down, entrants outside Vermont count the five "
        "Vermont squares, FN34, FN33, FN32, FN44 and FN35, and 'An FT8 or FT4 contact cannot "
        "count for county multiplier credit'. A station whose square is one of the five is "
        "taken to be in Vermont. THE APPROVED CLUB STATION IS A MULTIPLIER once per mode on "
        "both sides, W1NVT for 2027. 30, 17 AND 12 M TAKE FT8 AND FT4 ONLY (bandRawModes); the "
        "app does not hold a contact to the named frequencies. Cabrillo CONTEST "
        "value VT-QSO-PARTY per the WA7BNM registry, entry 236 - the rules require Cabrillo but "
        "print no header token. Digital contacts are submitted separately as ADIF, not Cabrillo. "
        "Logs go to https://www.b4h.net/vtqp/vtqpsubmitlog.php by 2027-02-21 7PM EST; the page says "
        "2359Z that day, the earlier of the two. Counties "
        "are 14 with uniform 3-letter codes, the smallest county list of any bundled party. The "
        "sponsor names its own worst trap and the generator asserts it: 'Take care to not mix up "
        "WiNdHam (WNH) and WiNdSor (WNS)!!' - neither is the naive WIN. GRA is Grand Isle, not "
        "'Grand Island', which appears only in an operating-schedule note. OPEN QUESTIONS (why this is partial): (1) Whether Vermont itself counts as a "
        "state multiplier for Vermont entrants is not stated, and there is no stated multiplier "
        "total to settle it by arithmetic; shipped as NOT counting, the same call as NHQP, MEQP, "
        "SDQP and ILQP. (2) Whether 60 m is legal here. The rules prohibit only 30, 17 and 12 m "
        "and otherwise permit 'any frequency allowed by their license', which would admit 60 m, "
        "but the sponsor never lists it, suggests no frequency for it, and US 60 m is five fixed "
        "channels. Excluded rather than silently included. Confirm (1) and (2) with the "
        "Contest Manager at w1sj@arrl.net "
        "before submitting a log."
    ),
}

with open(OUT, "w", encoding="utf-8") as f:
    json.dump(vtqp, f, indent=2, ensure_ascii=False)
    f.write("\n")

print(f"vtqp.json: {len(counties)} counties, uniform 3-letter codes")
print(f"  cross-check: page table == rules sentence ({len(doc_abbrs)} abbreviations)")
print(f"  points: phone 1, CW 3 (highest in repo), RTTY/digital 2")
print(f"  multipliers: perMode both sides; in-state county+state+province+dx, out-of-state county")
print(f"  bands: {len(BANDS)} - no published list; 30/17/12 in for FT8/FT4, 60 m out (open question)")
print(f"  bonus: none (W1AW/1 was 2026 only)")
print(f"  schedule: 1 window, 48 h (0000Z 6 Feb -> 0000Z 8 Feb 2027) - longest in repo")
print(f"  power mult: QRP x2 / LOW x1.5 / HIGH x1 - rule 7(D)(1), applied in full")
print("  FT8/FT4 count grids (a third of them inside Vermont); W1NVT is a multiplier")
