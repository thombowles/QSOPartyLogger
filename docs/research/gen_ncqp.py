#!/usr/bin/env python3
"""Generate ncqp.json from the North Carolina QSO Party Committee's own documents.

Sources (committed alongside this script, so the run is reproducible):
  ncqp_rules_2027.txt      — pdftotext -layout of Rules_2027_261115a.pdf,
                             "Updated 11/07/2026", fetched 2026-12-02, the live
                             file identical 2026-12-30. THE AUTHORITY.
  ncqp_rules_2026.txt      — the 2026 edition. Read only for the ten county
                             codes it prints in plain text; see below.
  ncqp_abbreviations.html  — pdftohtml -c of NCQP_Abbreviations_221121.pdf, the
                             sponsor's official county sheet. THIS is what the
                             counties are parsed from; see below.
  ncqp_counties.txt        — pdftotext of the same sheet, committed for auditing
                             but NOT parsed (the plain text loses the colour).
  ncqp_rules.md            — full rules research; the rest fetched 2026-07-26

THE COUNTY ABBREVIATION IS ENCODED BY COLOUR, NOT BY CASE. The sponsor's sheet
prints each county name with its code picked out in dark red, and says so:
"(Abbreviation in dark red capital letters: i.e. CAPS)". So CABarrus is CAB,
GRahaM is GRM, DaViDson is DVD.

CASE ALONE IS NOT SUFFICIENT AND ONE COUNTY PROVES IT: "NEW Hanover" has a
capital H, so a case-based parse yields NEWH. The colour shows NEW in #cc0000
and " Hanover" in black - the code is NEW, and every code here is three letters.

The cross-check: the 2026 RULES PDF prints ten codes in plain text, for that
year's "Rarest of NC" counties - CAB GRM VAN MAC DAV CUR PAM ALL PER CAS - and
all ten must agree with the colour reading. That is asserted below.

THE RAREST-OF-NC SCORING IS GONE FROM THE 2027 RULES, both halves of it: no 10X
counties, no five-county sweep. In its place the rules have six bonus stations
(N4H N4I N4K N4E N4N N4C, 50 points each, 200 more for all six) and 100 points
for each county a Mobile or Portable activates. The numbers are PARSED OUT OF THE
RULES TEXT rather than typed (Article 2).

THE SELF-ACTIVATION MULTIPLIER ships as of 2026-08-04 - every NC
station counts the county it operates from, fixed stations included, and a
county both sat in and worked counts once. See ncqp_rules.md section 14.

EVERY SCORING RULE OF THIS PARTY IS THEREFORE EXPRESSED. What keeps it partial
is no longer a scoring gap at all: the Cabrillo CONTEST value comes from the
WA7BNM registry rather than the committee, whose rules omit the header. See the
notes field.

Usage:  python3 gen_ncqp.py        (run from docs/research/)
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "Resources", "Parties", "ncqp.json")
RULES = os.path.join(HERE, "ncqp_rules_2027.txt")
RULES_2026 = os.path.join(HERE, "ncqp_rules_2026.txt")
ABBR_HTML = os.path.join(HERE, "ncqp_abbreviations.html")
COUNTIES_TXT = os.path.join(HERE, "ncqp_counties.txt")


def read(path):
    s = open(path, encoding="utf-8", errors="replace").read()
    for a, b in [("’", "'"), ("‘", "'"), ("“", '"'), ("”", '"'), ("–", "-"), ("—", "-")]:
        s = s.replace(a, b)
    return s


# Without its '#' provenance lines.
rules = re.sub(r"\s+", " ", "\n".join(
    line for line in read(RULES).splitlines() if not line.startswith("#")))
rules_2026 = re.sub(r"\s+", " ", read(RULES_2026))
html = read(ABBR_HTML)

# --- Which CSS classes are dark red (#cc0000)? pdftohtml emits one class per
# font/colour combination, so resolve them rather than assuming a class name. ---
red_classes = set()
for cls, body in re.findall(r"\.(ft\d+)\s*\{([^}]*)\}", html):
    if re.search(r"color:\s*#cc0000", body, re.I):
        red_classes.add(cls)
assert red_classes, "no #cc0000 class found - the sponsor's sheet is no longer colour-coded"

# --- Every positioned run, with its row (top), column (left), class and text. ---
#
# The CODE comes from here (the colour is the authority). The NAME does not:
# pdftohtml pads every run with &#160; on both sides, so a run boundary inside a
# word ("CAB" + "arrus") is indistinguishable from the real space in
# "NEW Hanover". The names are therefore taken from the plain-text extraction
# below, and the two orderings are zipped.
RUN = re.compile(
    r'<p style="position:absolute;top:(\d+)px;left:(\d+)px;[^"]*"\s*class="(ft\d+)">(.*?)</p>',
    re.S,
)
runs = []
for top, left, cls, text in RUN.findall(html):
    text = re.sub(r"<[^>]+>", "", text).replace("&#160;", " ").replace("&nbsp;", " ")
    text = text.replace("&amp;", "&").strip()
    if text:
        runs.append((int(top), int(left), cls, text))

# The states/provinces table follows the counties; cut at its heading.
heading = [r for r in runs if "Additional Multipliers" in r[3]]
cutoff = heading[0][0] if heading else 10 ** 9

by_row = {}
for top, left, cls, text in runs:
    if top < cutoff:
        by_row.setdefault(top, []).append((left, cls, text))

abbrs = []
for top in sorted(by_row):
    ordered = sorted(by_row[top])
    # Only rows carrying the sheet's "___" check-off blanks are table rows. This
    # excludes the title block - whose subtitle "(Abbreviation in dark red
    # capital letters: i.e. CAPS)" puts CAPS in the same red and would otherwise
    # parse as a 101st county.
    markers = sum(1 for _, _, text in ordered if set(text) == {"_"})
    if markers == 0:
        continue
    assert markers == 4, f"row at top={top} has {markers} blanks, expected 4 counties"
    segment, segments = [], []
    for left, cls, text in ordered:
        if set(text) == {"_"}:
            if segment:
                segments.append(segment)
            segment = []
        else:
            segment.append((cls, text))
    if segment:
        segments.append(segment)
    for seg in segments:
        code = "".join(t for c, t in seg if c in red_classes).replace(" ", "")
        # NOTE: a segment whose code equals its whole text is NOT junk - Lee is
        # printed "LEE" entirely in red, because the county's name IS its code.
        if code:
            abbrs.append(code)

# --- Names, from the plain-text extraction, in the same row-major order. ---
names = []
county_text = read(COUNTIES_TXT).split("Additional Multipliers")[0]
for line in county_text.splitlines():
    if "___" not in line:
        continue
    for part in line.split("___")[1:]:
        part = " ".join(part.split())
        if part:
            names.append(part)

assert len(abbrs) == len(names) == 100, \
    f"colour gave {len(abbrs)} codes, text gave {len(names)} names - the sheet's layout moved"

counties = {}
for code, name in zip(abbrs, names):
    # Sanity: every red letter must be one of the name's capitals, in order.
    caps = [c for c in name if c.isupper()]
    assert list(code) == [c for c in caps if True][:len(code)] or set(code) <= set(caps), \
        f"code {code!r} is not drawn from the capitals of {name!r}"
    if code in counties and counties[code] != name:
        sys.exit(f"NCQP conflicting names for {code}: {counties[code]!r} vs {name!r}")
    counties[code] = name


def proper(raw):
    """The sheet's capitalisation is a code, not orthography."""
    out = raw.title()
    # "MCDowell".title() -> "Mcdowell"; the county is McDowell. Only one such name.
    out = re.sub(r"\bMc([a-z])", lambda m: "Mc" + m.group(1).upper(), out)
    return out


counties = {a: proper(n) for a, n in counties.items()}

assert len(counties) == 100, f"expected 100 NC counties, got {len(counties)}: {sorted(counties)}"
assert len(set(counties.values())) == 100, "NC county names not unique"
assert {len(a) for a in counties} == {3}, \
    f"NC codes should be uniformly 3 letters, got {sorted({len(a) for a in counties})}"
assert "100 North Carolina Counties" in rules, "the sponsor's own county count changed"

# THE CROSS-CHECK: the 2026 rules PDF prints these ten codes in plain text. They must
# agree with what the colour reading produced, or one of the two sources moved.
RAREST = {
    "CAB": "Cabarrus", "GRM": "Graham", "VAN": "Vance", "MAC": "Macon",
    "DAV": "Davie", "CUR": "Currituck", "PAM": "Pamlico", "ALL": "Alleghany",
    "PER": "Person", "CAS": "Caswell",
}
for abbr, name in RAREST.items():
    assert counties.get(abbr) == name, \
        f"rarest-county cross-check failed: {abbr} is {counties.get(abbr)!r}, rules say {name}"
    assert f"{name} {abbr}" in rules_2026, \
        f"the 2026 rules no longer print '{name} {abbr}' in the Rarest of NC table"

# The colour reading's own hard cases. NEW is the one that case alone gets wrong.
for abbr, name in [
    ("NEW", "New Hanover"),   # capital H is BLACK; a case parse would say NEWH
    ("DVD", "Davidson"),      # three non-adjacent capitals in one word
    ("PEQ", "Perquimans"), ("WLK", "Wilkes"), ("MCD", "McDowell"),
    ("GRA", "Granville"),     # NOT Graham, which is GRM
    # The sponsor's sheet misspells Chowan as "Chowen". Shipped as printed, the
    # same call the repo makes for NHQP's "Merrimac"; the CODE is unaffected, and
    # this assertion is what stops someone "correcting" it later.
    ("CHO", "Chowen"), ("CHA", "Chatham"), ("CHE", "Cherokee"),
    ("ALA", "Alamance"), ("ALE", "Alexander"),
    ("WIL", "Wilson"), ("LEE", "Lee"), ("POL", "Polk"),
]:
    assert counties.get(abbr) == name, f"{abbr} should be {name!r}, got {counties.get(abbr)!r}"
assert "NEWH" not in counties, "New Hanover is NEW - the H is black, not part of the code"

# 99 of the 100 names match the real North Carolina county list exactly, which is
# an independent check on the whole parse. The one that does not is the sponsor's
# own typo, asserted here so a future corrected sheet is noticed rather than
# silently absorbed.
assert counties["CHO"] == "Chowen", \
    "the sponsor appears to have fixed its Chowan/Chowen typo - update the notes"
assert "CHOwen" in read(COUNTIES_TXT), "the typo is no longer in the source sheet"

# --- Bands: stated as a list plus an explicit exclusion. ---
BANDS = ["80m", "40m", "20m", "15m", "10m", "6m", "2m"]
assert "Operate on 80/75, 40, 20, 15, 10, 6, and 2 meters. No 160, WARC, or above 2 meters" \
    in rules, "the band sentence changed - re-read it"
assert "160m" not in BANDS, "NCQP explicitly excludes 160 m"
for excluded in ["160m", "60m", "30m", "17m", "12m", "1.25m", "70cm"]:
    assert excluded not in BANDS

# --- The rule sentences this file encodes. ---
for quote in [
    "1500 UTC February 28 to 0100 UTC March 1, 2027",
    "(10 am to 8 pm EST on February 28, 2027)",
    "North Carolina (NC) stations work everyone, send call sign and NC county",
    "Send call sign and state/province or \"DX\"",
    "Sending signal report (i.e., 59) is optional",
    "Stations outside of North Carolina (Non-NC) work NC stations only",
    "Phone - 2 points each",
    "CW - 3 points each",
    "Digital - 5 points each",
    "Work 100 North Carolina Counties, 49 other US States plus DC, 13 Canadian Provinces/Territories",
    "plus one DX. 164 total possible",
    "Count each multiplier worked only once across all modes, bands, and operating location",
    "A maximum of two counties may be worked simultaneously",
    "A two county QSO must be logged as separate QSOs with two lines in the log",
    "NC stations may include the county from which operation takes place in the Multiplier count",
    # The threshold half of the same rule. It is what `minCount: 1` encodes, and
    # the only half of the sentence that can discriminate one county from
    # another, so a revision dropping it must not pass silently.
    "each county activated where at least one QSO was completed",
]:
    assert quote in rules, f"the 2027 rules no longer contain: {quote!r}"

assert "Updated 11/07/2026" in rules, \
    "this is not the 11/07/2026 revision - re-verify every rule before shipping it"

# --- Modes: FT8 and FT4 are barred by name (excludedModes). ---
#
# "Digital - Except for FT-8/4 as noted below in Weak Signal Showcase, all other
# digital modes are allowed and considered one mode. (Note: QSO's made using
# FT-8/4 should not be included.)" FT8 and FT4 have their own, separately scored
# event, and the sponsor says twice that they stay out of this one. Every other
# digital mode is one mode here, so the list is exactly the two it names.
EXCLUDED_MODES = ["FT8", "FT4"]
for edition, text in [("2026", rules_2026), ("2027", rules)]:
    for quote in [
        "Except for FT-8/4 as noted below in Weak Signal Showcase, all other digital modes "
        "are allowed and considered one mode",
        "QSO's made using FT-8/4 should not be included",
        "DO NOT INCLUDE FT-8/4 QSOS in the regular Cabrillo log",
        "Only weak-signal (FT8/FT4) digital QSOs are included in this competition",
        "weak-signal QSOs may only appear in the Weak Signal Showcase log",
    ]:
        assert quote in text, f"the {edition} rules no longer contain: {quote!r}"

# The sponsor's stated multiplier total must equal what the schema produces:
# 100 counties + 50 state-class tokens (51 accepted, less the home state NC)
# + 13 provinces + 1 DX = 164.
assert 100 + (51 - 1) + 13 + 1 == 164, "the multiplier arithmetic no longer reconciles"

# --- The points and the bonuses, PARSED rather than typed (Article 2). ---
NUMBER = re.compile(r"(\w+) - (\d+) points each")
POINTS = {m.group(1).lower(): int(m.group(2)) for m in NUMBER.finditer(rules)}
assert POINTS == {"phone": 2, "cw": 3, "digital": 5}, \
    f"the QSO points changed: {POINTS} - re-read the rules before shipping"
assert "Rarest of NC" not in rules and "10X" not in rules, "the rare counties are back - read the rules again"

# "The call signs will be: N4H, N4I, N4K, N4E, N4N, N4C."
STATIONS = re.search(r"The call signs will be: ([^.]+)\.", rules).group(1).split(", ")
assert len(STATIONS) == 6 and "".join(c[-1] for c in STATIONS) == "HIKENC", STATIONS
# "Earn 50 points each during NCQP for working these bonus stations. (300
# possible). In addition, 200 extra bonus points will be awarded for working a
# sweep of all six. (Maximum 500 points.)" - 300 and 500 fix the scope: once each.
EACH = int(re.search(r"Earn (\d+) points each during NCQP for working these bonus stations", rules).group(1))
SWEEP = int(re.search(r"(\d+) extra bonus points will be awarded for working a sweep of all six", rules).group(1))
assert f"({EACH * 6} possible)" in rules and f"(Maximum {EACH * 6 + SWEEP} points.)" in rules
# "Note to Mobiles and Portables only: 100 bonus points will be awarded
# additionally for each county activated where at least one QSO was completed."
ACTIVATED = int(re.search(r"Note to Mobiles and Portables only: (\d+) bonus points will be awarded "
                          r"additionally for each county activated where at least one QSO was completed", rules).group(1))
assert "Add bonus points to score (as applicable) after the multiplication" in rules

ncqp = {
    "schemaVersion": 1,
    "id": "ncqp",
    "name": "North Carolina QSO Party",
    # The rules enumerate the CATEGORY-* headers and omit CONTEST:, so this rests
    # on the WA7BNM registry (Article 1's codified exception).
    "cabrilloContest": "NC-QSO-PARTY",
    "homeState": "NC",
    "countyAbbrLength": 3,
    # "80/75, 40, 20, 15, 10, 6, and 2 meters. No 160, WARC, or above 2 meters."
    # The only bundled party that runs 80 m and up while excluding 160.
    "validBands": BANDS,
    # "Phone - 2 / CW - 3 / Digital - 5" - the ONLY bundled party where digital
    # outscores CW. FT8/FT4 are excluded from this contest entirely; they belong
    # to the separate Weak Signal Showcase. See notes.
    "points": {"phone": 2, "cw": 3, "digital": 5},
    "dupeScope": "bandMode",
    "multipliers": {
        # "100 North Carolina Counties, 49 other US States plus DC, 13 Canadian
        # Provinces/Territories ..., plus one DX. 164 total possible."
        "inState": {
            "classes": ["county", "state", "province", "dx"],
            # "49 OTHER US States" - not North Carolina.
            "homeStateCountsViaCounty": False,
            # "Count each multiplier worked only once across all modes, bands,
            # and operating location."
            "countScope": "once",
            # "plus ONE DX" falls out of dxStyle "token"; no numeric cap needed.
            #
            # "Note: NC stations may include the county from which operation
            # takes place in the Multiplier count regardless of whether any QSOs
            # are logged from that same county. This includes Mobile and
            # Portable stations where operations may take place in more than one
            # county. In that case this provision is applied to each county
            # activated where at least one QSO was completed."
            "activatedCountyMultiplier": {
                # "each county activated where AT LEAST ONE QSO was completed" -
                # the sponsor's own threshold, and the only one of the two
                # sentences that can discriminate. "Regardless of whether any
                # QSOs are logged" would be minCount 0, which behaves
                # identically here: a county the operator logged nothing from
                # leaves no trace in the log to count.
                "minCount": 1,
                "countUnit": "qsos",
                # Same scope as everything else this party counts.
                "countScope": "once",
                # "NC STATIONS may include the county from which operation takes
                # place" - every NC entrant, with Mobile and Portable called out
                # as the multi-county case rather than as the qualifying set. So
                # this is NOT a roving-category rule, and a fixed NC station
                # counts the county it sits in.
                "categories": ["FIXED", "MOBILE", "PORTABLE", "ROVER", "EXPEDITION", "SCHOOL"],
                # BY ARITHMETIC, not by a clause. The sponsor prints "164 total
                # possible", which is exactly 100 counties + 50 state-class
                # tokens + 13 provinces + 1 DX; if a station's own county could
                # count on top of working it the ceiling would be 165. So the
                # activated county is part of the 100, not extra.
                "notOtherwiseWorked": True,
            },
        },
        # "Non-NC participants: Work 100 North Carolina Counties."
        "outState": {
            "classes": ["county"],
            "homeStateCountsViaCounty": False,
            "countScope": "once",
        },
    },
    # The six Mountain-to-Sea Trail stations, once each, 200 more for all six;
    # and the county-activation bonus, which names Mobiles and Portables only (an
    # Expedition stays in one place).
    "bonuses": [{"type": "workStation", "call": c, "points": EACH, "scope": "once"} for c in STATIONS] + [
        {"type": "stationSweep", "calls": STATIONS, "points": SWEEP},
        {"type": "activatedCountyCount", "minQSOs": 1, "points": ACTIVATED,
         "categories": ["MOBILE", "PORTABLE"]},
    ],
    # 'Send call sign and state/province or "DX"'; "Any location not listed above
    # is considered DX. This includes US Territories, Mexican provinces, and DXCC
    # countries" - and all of it is worth exactly one multiplier.
    "dxStyle": "token",
    # Phone, CW and digital - every digital mode but FT8 and FT4, which belong
    # to the Weak Signal Showcase. The engine voids a row in either, and the
    # pickers and typed commands do not offer them.
    "allowedModes": ["phone", "cw", "digital"],
    "excludedModes": EXCLUDED_MODES,
    # "DO NOT INCLUDE FT-8/4 QSOS in the regular Cabrillo log", so the Cabrillo
    # file leaves them out; the ADIF keeps them. Added 2026-12-02.
    "cabrilloOmitsExcludedModes": True,
    # "A maximum of two counties may be worked simultaneously under this provision."
    "maxSimultaneousCounties": 2,
    # "Sending signal report (i.e., 59) is optional", and the definition of a
    # valid QSO omits it: "date, time, mode, call sign, and location".
    "exchangeIncludesRST": False,
    # "Stations outside of North Carolina (Non-NC) work NC stations only."
    "outStateWorksHomeStationsOnly": True,
    # "1500 UTC February 28 to 0100 UTC March 1, 2027" - printed as a round instant,
    # with no last-minute notation to resolve. Sunday only, like ILQP.
    "schedule": [{"start": "2027-02-28T15:00:00Z", "end": "2027-03-01T01:00:00Z"}],
    "counties": [{"abbr": a, "name": n} for a, n in sorted(counties.items(), key=lambda kv: kv[1])],
    "hubSpots": {
        "tableURL": "http://qsopartyhub.com/ncqp-table.php",
        "postURL": "http://qsopartyhub.com/ncqp-spots.php",
    },
    "notes": (
        "verified: partial - rules from the North Carolina QSO Party Committee's official 2027 "
        "PDF ('2027 North Carolina QSO Party Contest Rules', Updated 11/07/2026), fetched "
        "2026-12-02 and identical to the live file on 2026-12-30, and the sponsor's official "
        "county abbreviation sheet, read 2026-07-26. Ten hours, 1500Z to 0100Z, SUNDAY 28 FEBRUARY "
        "2027 - a Sunday-only party like ILQP, and the day after South Carolina's starts. "
"THE COUNTY CODES ARE ENCODED BY COLOUR, NOT BY CASE. The sponsor's sheet prints each "
        "county name with its code picked out in dark red - 'Abbreviation in dark red capital "
        "letters' - so CABarrus is CAB, GRahaM is GRM and DaViDson is DVD. CASE ALONE IS NOT "
        "ENOUGH AND ONE COUNTY PROVES IT: 'NEW Hanover' has a capital H, so reading the capitals "
        "gives NEWH, while the colour shows NEW in dark red and ' Hanover' in black. The code is "
        "NEW and every code here is three letters. gen_ncqp.py therefore parses the colour and "
        "cross-checks the ten codes the 2026 rules print in plain text. Watch DVD Davidson "
        "against DAV Davie - two different counties one letter apart. Also GRM Graham vs "
        "GRA Granville, PEQ Perquimans vs PER Person, and WLK Wilkes vs WIL Wilson. "
        "Phone 2 points, CW 3, DIGITAL 5 - the only bundled party where digital outscores CW. "
        "FT8 AND FT4 ARE NOT PART OF THIS CONTEST: they belong to the separate Weak Signal "
        "Showcase, which is scored on its own, submitted as its own ADIF file, and multiplied by "
        "grid squares rather than counties. The rules say 'DO NOT INCLUDE FT-8/4 QSOS in the "
        "regular Cabrillo log'. This app bars both: the mode pickers leave them out, typing FT8 "
        "or FT4 is refused, and the radio bar warns while the next contact would be logged in "
        "one of them. A contact logged in either anyway earns no points and works no county, "
        "and the Cabrillo export leaves it out, as the rules ask, while the ADIF export keeps "
        "it; Showcase contacts go to the sponsor through its separate form. "
        "Multipliers count ONCE overall - not per band, not per mode. NC stations count the 100 "
        "counties, '49 other US States' (not North Carolina), DC, the 13 provinces and "
        "territories and ONE DX for any and all DX worked, which is the sponsor's stated 164 "
        "maximum and is exactly what this app produces. Everyone else counts the 100 NC counties. "
        "The exchange is CALL SIGN AND LOCATION with NO SIGNAL REPORT - 'Sending signal report "
        "(i.e., 59) is optional' - the third party after MDC and MNQP to drop it, and unlike MNQP "
        "nothing replaces it, so nothing is missing from the log. County lines pay two counties, "
        "logged as two separate lines, which is what this app writes; the sponsor delegates the "
        "definition of a county border to MARAC's county-hunter rules by reference. "
        "NEW FOR 2027: THE 'RAREST OF NC' COUNTIES ARE GONE - no county pays 10X and there is no "
        "five-county sweep. A log made under the 2026 rules scores lower if it is opened now. "
        "SIX BONUS STATIONS instead, N4H N4I N4K N4E N4N N4C, for the Mountain-to-Sea Trail's 50th "
        "anniversary: 'Earn 50 points each during NCQP for working these bonus stations. (300 "
        "possible). In addition, 200 extra bonus points will be awarded for working a sweep of all "
        "six. (Maximum 500 points.)' And 'Mobiles and Portables only: 100 bonus points will be "
        "awarded additionally for each county activated where at least one QSO was completed'. All "
        "three are added after the multiplication; gen_ncqp.py parses the numbers from the rules. "
        "EVERY NC STATION COUNTS THE COUNTY IT OPERATES FROM. 'NC stations may include the county "
        "from which operation takes place in the Multiplier count regardless of whether any QSOs "
        "are logged from that same county. This includes Mobile and Portable stations where "
        "operations may take place in more than one county. In that case this provision is "
        "applied to each county activated where at least one QSO was completed.' The app now "
        "counts it, for FIXED ENTRANTS TOO - the rule says 'NC stations', naming Mobile and "
        "Portable only as the multi-county case, so this is not a roving-category rule and NCQP "
        "is the only one of the five parties with this rule where a fixed station gains a "
        "multiplier from it. A county that was also WORKED counts once, not twice: the sponsor's "
        "printed '164 total possible' is exactly 100 counties + 50 state-class tokens + 13 "
        "provinces + 1 DX, so a ceiling of 165 is not available. OUT-OF-STATE ENTRANTS ARE "
        "UNAFFECTED. "
        "Every scoring rule of this party ships. Logs are due by March 9, 2027, through the "
        "sponsor's website only. "
        "OPEN QUESTION (why this is partial): (1) THE CABRILLO CONTEST VALUE IS NOT THE "
        "SPONSOR'S. NC-QSO-PARTY comes from the WA7BNM contest registry - the rules enumerate the "
        "CATEGORY headers an entrant must set and omit CONTEST: entirely, so the one header that "
        "decides which contest the log is filed under traces to a third party rather than to the "
        "committee. No rule of scoring is in doubt, and nothing here changes a score. Confirm the "
        "header against the sponsor's own robot or a published sample log before submitting, and "
        "verify the score against the sponsor's own when results are posted at "
        "http://www.ncqsoparty.org."
    ),
}

with open(OUT, "w", encoding="utf-8") as f:
    json.dump(ncqp, f, indent=2, ensure_ascii=False)
    f.write("\n")

print(f"ncqp.json: {len(counties)} counties, uniform 3-letter codes read FROM COLOUR")
print(f"  cross-check: all 10 'Rarest of NC' codes agree with the rules PDF's plain text")
print(f"  NEW Hanover -> NEW (the capital H is black; a case parse would say NEWH)")
print(f"  points: phone 2, CW 3, digital 5 - the only party where digital beats CW")
print(f"  multipliers: once overall; in-state 100+50+13+1 = 164 (sponsor's own total)")
print(f"  bands: {len(BANDS)} - 80 m up, 160 m explicitly excluded")
print(f"  modes: phone, CW, digital; barred by name: {', '.join(EXCLUDED_MODES)} (2026 and 2027 rules)")
print(f"  schedule: 1 window, 10 h Sunday-only (1500Z -> 0100Z, 28 Feb - 1 Mar 2027)")
print(f"  bonuses: {' '.join(STATIONS)} at {EACH} each, {SWEEP} for all six; {ACTIVATED} per county activated")
print(f"  activation mults: every NC station, minCount 1, once, forfeited if worked")
print(f"  NOT shipped: nothing - every scoring rule of this party is expressed")
