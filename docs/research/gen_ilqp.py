#!/usr/bin/env python3
"""Generate ilqp.json from the sponsor's own rules and county PDFs.

Sources (committed alongside this script, so the run is reproducible):
  ilqp_rules_2026.txt  — pdftotext -layout of "Announcing the 2026 Illinois QSO
                         Party", w9awe.org/download/91/2026/2230/..., fetched
                         2026-12-02 with its URL and sha256 in a '#' header
  ilqp_rules_2025.txt  — the 2025 edition the definition was first built from,
                         w9awe.org/download/86/2025/2064/...; kept for history
  ilqp_counties.txt    — pdftotext -layout of "ILQP Counties & Abbreviations",
                         w9awe.org/download/68/ilqp/1919/...
  ilqp_page.txt        — text of https://w9awe.org/ilqp/, which carries the
                         "Sunday the third full weekend of October" formula
  ilqp_rules.md        — full rules research; the 2025 files fetched 2026-07-24

RETRIEVAL NOTE: the 2025 rules PDF sat on PAGE 2 of the site's file browser,
which paginates in JavaScript with no href on the "Next" control, so a plain
fetch of w9awe.org/ilqp/ never reveals it. By 2026-12-02 the browser no longer
rendered at all; the 2026 PDF was found through the download plugin's own JSON
file list (ilqp_rules.md §1).

A web search claimed ILQP awards "one extra multiplier for every eight QSOs made
with the same Illinois county". THAT RULE IS NOT IN THE SPONSOR'S RULES and would
have inflated every score. See ilqp_rules.md §1 — Article 1 in action.

The party ships verified: partial, for two inferences. See ilqp_rules.md §14.

Usage:  python3 gen_ilqp.py        (run from docs/research/)
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "Resources", "Parties", "ilqp.json")
RULES = os.path.join(HERE, "ilqp_rules_2026.txt")
COUNTIES = os.path.join(HERE, "ilqp_counties.txt")
PAGE = os.path.join(HERE, "ilqp_page.txt")


def read(path):
    return open(path, encoding="utf-8").read().replace("’", "'").replace("“", '"').replace("”", '"')


# The banked edition's '#' provenance header is not the sponsor's text.
rules = re.sub(r"\s+", " ", "\n".join(l for l in read(RULES).splitlines() if not l.startswith("#")))
page = re.sub(r"\s+", " ", read(PAGE))
counties_txt = read(COUNTIES)

# --- Counties: three "Name ABBR" columns per row, with single-letter group
# headers ("A Adams ADAM") that must be stripped off the name. ---
counties = {}
for name, abbr in re.findall(r"([A-Z][A-Za-z.'\s]*?[a-z.])\s{2,}([A-Z]{3,4})(?=\s|$)", counties_txt):
    name = re.sub(r"^[A-Z]\s+", "", name.strip())
    if abbr in counties and counties[abbr] != name:
        sys.exit(f"ILQP conflicting names for {abbr}: {counties[abbr]!r} vs {name!r}")
    counties.setdefault(abbr, name)

assert len(counties) == 102, f"expected 102 IL counties, got {len(counties)}: {sorted(counties)}"
assert len(set(counties.values())) == 102, "IL county names not unique"

# "Each Illinois county has an established 4 letter abbreviation (Lee County
# excepted)" — so LEE is the only 3-letter code, and the rules say so.
lengths = sorted({len(a) for a in counties})
assert lengths == [3, 4], f"expected 3- and 4-letter abbreviations, got {lengths}"
assert [a for a in counties if len(a) == 3] == ["LEE"], \
    "Lee should be the only 3-letter code — re-read the source"
assert "4 letter abbreviation (Lee County excepted)" in rules, \
    "the rules' own note about Lee is gone"

# The rules name their own worst traps; assert both pairs. The Mason/Macon pair
# also settles a conflict with the website FAQ, which says MCON for Macon while
# the county list and the rules both say MACN. See ilqp_rules.md §13.
assert "White (WHIT) and Whiteside (WTSD)" in rules
assert "Mason (MASN) and Macon (MACN)" in rules
for abbr, name in [
    ("WHIT", "White"), ("WTSD", "Whiteside"),
    ("MASN", "Mason"), ("MACN", "Macon"),
    ("LEE", "Lee"),
    ("BURO", "Bureau"), ("CHRS", "Christian"),
    ("CLRK", "Clark"), ("CLAY", "Clay"), ("CLNT", "Clinton"),
    ("DEKA", "DeKalb"), ("DEWT", "DeWitt"), ("DUPG", "DuPage"),
    ("EFFG", "Effingham"), ("JODA", "JoDaviess"), ("LASA", "LaSalle"),
    ("LIVG", "Livingston"), ("MCPN", "Macoupin"), ("MADN", "Madison"),
    ("MSHL", "Marshall"), ("MSSC", "Massac"), ("MCDN", "McDonough"),
    ("ROCK", "Rock Island"), ("SCHY", "Schuyler"), ("SCLA", "St. Clair"),
    ("STEP", "Stephenson"), ("TAZW", "Tazewell"),
]:
    assert counties.get(abbr) == name, f"{abbr} should be {name}, got {counties.get(abbr)!r}"

# --- Bands: "160 through 2 meters, excluding WARC bands (60, 30, 17 and 12
# meters)". The sponsor counts 60 m among the WARC bands, which is loose, but the
# exclusion is unambiguous. "through 2 meters" caps the list at 2 m. ---
BANDS = ["160m", "80m", "40m", "20m", "15m", "10m", "6m", "2m"]
assert "160 through 2 meters, excluding WARC bands (60, 30, 17 and 12 meters)" in rules, \
    "the band sentence changed — re-read the source"
for excluded in ["60m", "30m", "17m", "12m", "1.25m", "70cm"]:
    assert excluded not in BANDS

# --- The rule sentences this file encodes. ---
for quote in [
    "IL stations give RS/T and county; others give RS/T and state, province or country",
    "Phone QSO: 1 point; CW/digital QSO 2 points",
    "Stations may be worked once per band and mode (phone and CW/digital)",
    "IL stations multiply points by the sum of IL counties, US states, VE provinces and DXCC countries (maximum 5) worked",
    "Non-IL stations multiply points by the number of IL counties worked",
    "count as 2/3/4 counties and 2/3/4 QSOs",
    "FT4 and FT8 contacts will receive no contact credit",
    "any entrant contacting these stations will have a 100 point bonus added to the final score",
    "Total of 200 points possible",
]:
    assert quote in rules, f"rules text no longer contains: {quote!r}"

# The two bonus callsigns are the club's own, unlike PAQP's rotating station,
# and the 2026 edition says both were on the air that year.
assert "W9AWE" in rules and "W9OAB" in rules, "the bonus callsigns changed"
assert "Both of these calls will be used during the 2026 event" in rules

# The 2026 edition, adopted 2026-12-02. It prints the date that the formula on
# the sponsor's page gave before it was posted, and a word diff against the 2025
# edition finds no change to a rule encoded here (ilqp_rules.md §1).
assert "Announcing the 2026 Illinois QSO Party" in rules, \
    "the rules PDF is no longer the 2026 edition — re-verify and revisit the partial marker"
assert "1700 UTC October 18, 2026 to 0100 UTC October 19, 2026" in rules
assert "Sunday the third full weekend of October" in page, \
    "the formula is gone from the sponsor's page — re-read it before dating 2027"

# The multiplier bonus a secondary source invented must not be in the rules.
assert "eight QSOs" not in rules and "every eight" not in rules, \
    "a per-eight-QSOs multiplier rule now exists — see ilqp_rules.md §1 and model it"

# --- Modes: FT8 and FT4 barred by name (excludedModes). ---
#
# "Due to the complexity of creating a log entry conforming to ILQP log
# submission rules, FT4 and FT8 contacts will receive no contact credit. Other
# digital modes are encouraged." So RTTY and PSK31 stay. Word for word in the
# 2025 and 2026 editions; see ilqp_rules.md §4.
EXCLUDED_MODES = ["FT8", "FT4"]
assert "FT4 and FT8 contacts will receive no contact credit. Other digital modes are encouraged." \
    in rules, "the digital-modes note changed - re-read the modes"

# --- The 2027 date, from the sponsor's own page, fetched 2026-12-30.
# The rules are still 2026's, and give the hours, 1700 to 0100 UTC. ---
date_page = re.sub(r"\s+", " ", open(os.path.join(HERE, "ilqp_page_2027.txt"), encoding="utf-8").read())
assert 'Next Date for the ILQP : October 17, 2027' in date_page, \
    "the sponsor's 2027 date moved - re-derive the schedule"

ilqp = {
    "schemaVersion": 1,
    "id": "ilqp",
    "name": "Illinois QSO Party",
    # Sponsor prefers but does not require Cabrillo and prints no CONTEST: token;
    # WA7BNM registry (Article 1 exception).
    "cabrilloContest": "IL-QSO-PARTY",
    "homeState": "IL",
    # Mixed 3/4 — countyAbbrLengths reports both; this is the entry hint.
    "countyAbbrLength": 4,
    # "160 through 2 meters, excluding WARC bands (60, 30, 17 and 12 meters)"
    "validBands": BANDS,
    # "Phone QSO: 1 point; CW/digital QSO 2 points."
    "points": {"phone": 1, "cw": 2, "digital": 2},
    # "Stations may be worked once per band and mode (phone and CW/digital)".
    # NOTE the sponsor's mode split is TWO-WAY; this app keys on three mode
    # classes, so a CW + digital pair on one band is not flagged as a dupe. See
    # notes and ilqp_rules.md §5.
    "dupeScope": "bandMode",
    "multipliers": {
        # "IL stations multiply points by the sum of IL counties, US states, VE
        # provinces and DXCC countries (maximum 5) worked."
        "inState": {
            "classes": ["county", "state", "province", "dx"],
            # Never stated that an IL county also yields the IL state multiplier,
            # and IL stations send a county so the token IL is never received.
            # No in-state maximum to settle it by arithmetic.
            "homeStateCountsViaCounty": False,
            "countScope": "once",
            # "(maximum 5)" — honourable here, because DX sends a prefix.
            "dxMultCap": 5,
            # The sponsor counts DXCC entities individually -- see the
            # multiplier quote in the notes. Resolved against the ARRL
            # DXCC List (Resources/DXCC, generated by gen_dxcc.py).
            "dxCountsEntities": True,
        },
        # "Non-IL stations multiply points by the number of IL counties worked."
        "outState": {
            "classes": ["county"],
            "homeStateCountsViaCounty": False,
            "countScope": "once",
        },
    },
    # "NEW FOR 2025/2026 BONUS STATIONS!! ... W9AWE (the historical call) and
    # W9OAB ... any entrant contacting these stations will have a 100 point bonus
    # added to the final score. Total of 200 points possible." Two fixed club
    # calls, so unlike PAQP's rotating station they ship; 200 total fixes the
    # scope at once per station.
    "bonuses": [
        {"type": "workStation", "call": "W9AWE", "points": 100, "scope": "once"},
        {"type": "workStation", "call": "W9OAB", "points": 100, "scope": "once"},
    ],
    # "others give RS/T and state, province or country" — in-state counts DXCC
    # countries separately, so the prefix is what distinguishes them.
    "dxStyle": "prefix",
    # Phone and CW/digital are all legal, less FT4 and FT8, which "will receive
    # no contact credit" (see the asserts above).
    "allowedModes": ["phone", "cw", "digital"],
    "excludedModes": EXCLUDED_MODES,
    # Such a contact cannot make "a log entry conforming to ILQP log submission
    # rules", which is the sponsor's reason for the bar, so the Cabrillo file
    # leaves it out; the ADIF keeps it. Added 2026-12-02.
    "cabrilloOmitsExcludedModes": True,
    # "Contacts with/by stations at the border of 2/3/4 counties count as 2/3/4
    # counties and 2/3/4 QSOs." Stated numerically, and the FAQ discusses three-
    # and four-county corners at length.
    "maxSimultaneousCounties": 4,
    # No DC rule is stated, so no alias is invented.
    # "IL stations give RS/T and county"
    "exchangeIncludesRST": True,
    # Not stated either way; shipped on with an open question, as for six other
    # parties.
    "outStateWorksHomeStationsOnly": True,
    # "1700 UTC October 18, 2026 to 0100 UTC October 19, 2026" — the 2026
    # edition's own date, which the sponsor page's "Sunday the third full weekend
    # of October" had already given. Eight hours, the shortest window and the
    # only Sunday-only party here.
    "schedule": [{"start": "2027-10-17T17:00:00Z", "end": "2027-10-18T01:00:00Z"}],
    "counties": [{"abbr": a, "name": n} for a, n in sorted(counties.items(), key=lambda kv: kv[1])],
    "notes": (
        "verified: partial — rules from the Western Illinois Amateur Radio Club's official PDF "
        "('Announcing the 2026 Illinois QSO Party', posted 2026-10-05 and banked 2026-12-02 as "
        "ilqp_rules_2026.txt) and the club's official county abbreviation PDF, read verbatim "
        "2026-07-24. The definition was first built from the 2025 edition that day; word for "
        "word, the 2026 edition changes no rule it encodes - only the date, which the formula on "
        "the ILQP page had already given, the bonus stations' heading ('NEW FOR 2025/2026') and "
        "W9AWE's mode (now 'TBD'), the QRP wording ('5 watts CW/DIGITAL or 10 watts SSB'), the "
        "log deadline (November 4, 2026) and a shorter abbreviation paragraph. "
        "THE 2027 DATE is the ILQP page's: 'Next Date for the ILQP : October 17, 2027', with the "
        "2026 rules' hours. "
        "PROVENANCE NOTE WORTH KEEPING: a web search reported that ILQP awards 'one extra "
        "multiplier for every eight QSOs made with the same Illinois county'. NO SUCH RULE IS IN "
        "THE SPONSOR'S RULES - the multiplier paragraph is a plain sum with a DX cap - and taking "
        "it on trust would have inflated every ILQP score. The generator asserts the phrase is "
        "still absent. Retrieval note: the 2025 rules PDF sat on page 2 of the site's file "
        "browser, which paginates in JavaScript with no link href, so a plain fetch of "
        "w9awe.org/ilqp/ never reveals it; by December 2026 the browser did not render at all, "
        "and the 2026 PDF was found through the download plugin's own file list. "
        "Phone 1 point, CW and digital 2. IL stations count IL counties + US states + VE "
        "provinces + DXCC countries with a cap of FIVE DX entities, all counted ONCE; non-IL "
        "stations count the 102 IL counties, once each. 'Canada, KH6 and KL7 do not count as DX "
        "entities', which is how this app already treats them - provinces and states "
        "respectively. Eight bands, 160 m through 2 m; note the sponsor counts 60 m among the "
        "'WARC bands' it excludes, which is loose but unambiguous, and the opposite of NYQP, "
        "which includes 60 m by excluding only three bands. County corners count 2, 3 or 4 "
        "counties as 2, 3 or 4 QSOs, stated numerically, so the county-line limit is four; county "
        "lines formed by waterways may not be activated. Both club callsigns, W9AWE and W9OAB, "
        "pay a 100-point bonus once each for a maximum of 200, and 'Both of these calls will be "
        "used during the 2026 event'. "
        "FT8 AND FT4 EARN NO CREDIT, AND THIS APP BARS THEM: 'FT4 and FT8 contacts will receive "
        "no contact credit. Other digital modes are encouraged.' So RTTY and PSK31 stay. The "
        "mode pickers leave FT8 and FT4 out, typing either is refused, and the radio bar warns "
        "while the next contact would be logged in one of them. A contact logged in either "
        "anyway earns no points and no multiplier, as the sponsor would score it, and the "
        "Cabrillo export leaves it out, while the ADIF export keeps it. Both editions give "
        "the bar word for word, after the same reason: 'Due to the complexity of creating a "
        "log entry conforming to ILQP log submission rules'. "
        "No final-score multiplier; power classes and the new Unlimited class decide awards only, "
        "and the high/low boundary moved to 100 W for 2025 (it was 200 W). Cabrillo CONTEST value "
        "IL-QSO-PARTY per WA7BNM; the sponsor prefers Cabrillo but explicitly accepts an Excel or "
        "hand-written paper log, and prints no header token. Counties are 102 with MIXED 3- AND "
        "4-CHARACTER abbreviations - the rules say 'Each Illinois county has an established 4 "
        "letter abbreviation (Lee County excepted)', so LEE is the only 3-letter code. The rules "
        "name their own worst traps and the generator asserts both pairs: 'White (WHIT) and "
        "Whiteside (WTSD)' and 'Mason (MASN) and Macon (MACN)'. That second pair also settles a "
        "conflict between two sponsor documents - the website FAQ says Macon should be MCON, "
        "while the county list and the rules both say MACN, so MACN ships. "
        "KNOWN LIMITATION 1 - DUPES ACROSS CW AND DIGITAL ARE NOT FLAGGED. The sponsor's mode "
        "split is TWO-WAY: 'Stations may be worked once per band and mode (phone and CW/digital)'. "
        "This app keys dupes on three mode classes, so working one station on CW and again on "
        "RTTY on the same band shows as two valid QSOs when ILQP counts the second as a "
        "duplicate. Multipliers are unaffected - they count once regardless - and the sponsor's "
        "stated penalty is loss of the QSO with no further deduction, but the extra QSO points "
        "will not survive adjudication. "
        "OPEN QUESTIONS (why this is partial): (1) Whether Illinois itself counts as a state "
        "multiplier for IL entrants is not stated, and there is no in-state maximum to settle it "
        "by arithmetic; shipped as NOT counting, the same call as NHQP, MEQP and SDQP. (2) No "
        "rule states whether stations outside Illinois may work only Illinois stations; "
        "out-of-state multipliers are IL counties only, and the restriction ships ON as for six "
        "other parties, so a stray non-IL contact is visibly flagged NO CREDIT. Confirm both "
        "with the sponsor (n9jf@arrl.net) before submitting a log."
    ),
}

with open(OUT, "w", encoding="utf-8") as f:
    json.dump(ilqp, f, indent=2, ensure_ascii=False)
    f.write("\n")

print(f"ilqp.json: {len(counties)} counties, lengths {lengths} (LEE is the only 3)")
print(f"  out-of-state ceiling: {len(counties)} counties, counted once")
print(f"  in-state: counties + states + provinces + DXCC capped at 5, counted once")
print(f"  bands: {len(BANDS)} — 160 m through 2 m, 60/30/17/12 excluded")
print(f"  bonuses: W9AWE +100 and W9OAB +100, once each (200 max)")
print(f"  schedule: 1 window, 8 h Sunday-only (1700Z 18 Oct -> 0100Z 19 Oct 2026)")
