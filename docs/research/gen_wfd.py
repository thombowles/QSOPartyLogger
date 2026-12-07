#!/usr/bin/env python3
"""Generate Resources/Contests/wfd.json — Winter Field Day, the 2027 running.

Per CONSTITUTION.md Article 2 nothing here is recalled: every rule sentence
the file depends on is asserted against the banked sponsor text before the
file is written, and every list in it — the thirteen objectives and their
Objective Multipliers, the barred WSJT modes, the four category letters, the
band list — is parsed out of that text, so a drifted rules page cannot
regenerate this contest.

WHAT IS UNUSUAL HERE, so the next reader is not surprised:

1. A SCHEMA-2 CONTEST FILE, NOT A PARTY. The output is `ContestDefinition`'s
   own JSON under Resources/Contests/, not a `PartyDefinition`: the exchange
   is a class token and a location, there is no home region, and the score
   has a factor the party schema has no word for.

2. NO MULTIPLIERS FROM CONTACTS. "Total score = (total QSO points) x (OM+1)".
   OM is the sum of the Objective Multipliers of the objectives the entrant
   claims — `scoreFactors.objectives`, thirteen of them for 2027, parsed from
   the rules body AND from the PDF's Event Summary sheet, which must agree
   line for line (count 13, sum 34). `sideRules.all.multiplierFloor` is 1
   because the engine's total is `factor x (points x multipliers) + bonuses`
   and a contest with no multiplier class would otherwise multiply by zero.

3. ONE OBJECTIVE IMPLIES ANOTHER. "Achieving this objective qualifies you for
   the 'Operate station equipment on alternative power' objective" — said of
   "Operate 100% on alternative power". The schema has no implication, so
   the entrant claims both; the notes say so.

4. THE BARRED MODES ARE A LIST THE SPONSOR PRINTS. "WSJT modes include: FT2,
   FST4, FT4, FT8, JT4, JT9, JT65, Q65, MSK144, WSPR, FST4W, and Echo." They
   become `excludedRawModes`; the three mode groups stay.

5. THE DATE IS CHECKED TWICE (Article 19). The sponsor's formula, "the 4th
   full weekend in January", is computed for 2027 and compared with the
   printed "January 23rd and 24th"; the printed start and end are compared
   with the printed "30-hour operational period".

6. THE 2026 RULES ARE READ TOO (Article 20), only to assert the diff the
   notes and wfd_rules.md state: two satellite objectives gone, three new,
   one re-valued, FT2 added to the barred list.

Sources (banked beside this file):

  wfd_rules_2027.txt  winterfieldday.org/sop.php + /downloads/2027-rules-v3.pdf
                      ("Version 3, 04 OCT 2026"), the home page and
                      resources.php — fetched 2026-12-07
  wfd_rules_2027.pdf  the PDF itself
  wfd_rules_2026.txt  the 2026 rules ("V3 9.8.25") — fetched 2026-08-17

  See wfd_rules.md.

Run:  python3 docs/research/gen_wfd.py
"""

import json
import os
import re
import sys
from datetime import date, datetime, timedelta, timezone

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import contest_callhistory  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from extract_caveats import items  # noqa: E402  (Article 2: caveat detail is copied, never retyped)

ROOT = os.path.join(HERE, "..", "..")
OUT = os.path.join(ROOT, "Resources", "Contests", "wfd.json")
YEAR = 2027


def read(name):
    with open(os.path.join(HERE, name), encoding="utf-8") as f:
        return f.read()


def flat(text):
    """Whitespace-collapsed, so a sentence wrapped by pdftotext still matches."""
    return " ".join(text.split())


def section(raw, n):
    """The text of banked section [n]: from its banner to the next banner."""
    marks = list(re.finditer(r"^===== \[(\d+)\] .*=====\s*$", raw, re.M))
    for i, m in enumerate(marks):
        if int(m.group(1)) == n:
            end = marks[i + 1].start() if i + 1 < len(marks) else len(raw)
            return raw[m.end():end]
    raise AssertionError(f"no section [{n}]")


RAW = read("wfd_rules_2027.txt")
HTML = section(RAW, 1)          # the Quill delta's text: one paragraph per line
PDF = section(RAW, 2)           # pdftotext -layout of 2027-rules-v3.pdf
HOME = section(RAW, 3)
HTML_FLAT, PDF_FLAT = flat(HTML), flat(PDF)

# --- edition markers ---------------------------------------------------------
assert "Version 3, 04 OCT 2026" in PDF_FLAT, "PDF edition marker moved"
assert "WFDA Presents the 2027 Winter Field Day Event!" in HTML_FLAT
assert "Notable changes for Winter Field Day 2027" in HTML_FLAT and "Notable changes for Winter Field Day 2027" in PDF_FLAT


def quote(sentence):
    """A sponsor sentence, asserted present in BOTH the HTML and the PDF text."""
    assert sentence in HTML_FLAT, f"not in the HTML rules: {sentence!r}"
    assert sentence in PDF_FLAT, f"not in the PDF rules: {sentence!r}"
    return sentence


# --- the rule sentences the file depends on -----------------------------------
Q_PERIOD = quote(
    "Winter Field Day is held the 4th full weekend in January. For 2027, it will be held on January 23rd and 24th. "
    "The 30-hour operational period starts at 1600 UTC on Saturday (11 am EST), the 23rd, and ends at 21:59 UTC on "
    "Sunday, the 24th (4:59 pm EST).")
Q_EXCHANGE = quote(
    "The designated Winter Field Day exchange includes your callsign, a category letter, a class number, and a "
    "location identifier.")
Q_LOCATION = quote(
    "US and Canadian stations will use the ARRL / RAC Section as designated by those organizations. Mexico stations "
    "will use MX. All other stations will use DX.")
Q_EXAMPLES = quote(
    "If you have two stations and you are mobile in East Pennsylvania, you are 2M EPA. One station at home in Georgia "
    "would be 1H GA. Four stations outdoors in West Texas would be 4O WTX. Six stations indoors in Minnesota would be "
    "6I MN.")
Q_BANDS = quote("All Amateur bands may be used except 12, 17, 30, and 60 meters.")
Q_GROUPS = quote("Modes are combined into three groups: CW, Phone, and Digital.")
Q_GROUP_MEMBERS = quote(
    "CW includes CW and MCW. Phone includes SSB, AM, FM, DMR, C4FM, and all other amateur radio voice modes. If the "
    "result is voice, it’s Phone.")
Q_POINTS = quote(
    "Phone contacts count as one point each, and all CW and digital modes count as two points each. You may only "
    "contact other field day stations once per band-mode combination, for a maximum of three times per band.")
Q_K4FUN = quote(
    "So K4FUN may be contacted on 20m using Phone, CW, and Digital for a total of five Points (one point for Phone, "
    "two points for CW, and two points for Digital).")
Q_FORMULA = quote("Total score = (total QSO points) x (OM+1) The +1 is for participating.")
Q_OM = quote(
    "We will add 1 to your objective multiplier, so you still get your QSO points if you do not complete any "
    "objectives. To calculate your overall score, we will take your OM+1 and multiply that number by your total QSO "
    "points.")
Q_IMPLIES = quote(
    "Achieving this objective qualifies you for the “Operate station equipment on alternative power” objective.")
Q_POWER = quote("All stations are limited to a maximum of 100 Watts PEP at the final transmitter.")
Q_QRP = quote(
    "Operating on QRP means every station in your Winter Field Day operation is using 10 watts or less on Phone or 5 "
    "watts or less on CW or Digital for the entire time you choose to operate during the event.")
Q_SUBMIT = quote(
    "submit your log onto our website by filling in the form and uploading a Cabrillo or ADIF file containing the "
    "proper exchange data. Logs must be submitted by 23:59 UTC on March 1st.")
Q_REJECT = quote("The main body must follow this format or we will reject your log:")
Q_ADIF_MIN = quote("The fields below are the absolute minimum needed for WFD.")
Q_SPOT = quote("Spotting: You may spot yourself and others only via amateur RF.")
Q_SOLICIT = quote("QSOs may be solicited only over amateur RF during the event.")
Q_CREDIT = quote(
    "You may only claim credit for contacts that are on one band, one mode, simplex, and made directly to the "
    "receiving station. Cross-band, repeated, relayed, meshed, and/or internet-linked contacts do not count. Do not "
    "log any such contacts.")
Q_SAME = quote(
    "Your Class, Category, and Location Identifiers must remain the same throughout the whole event")
Q_END = quote("END-OF-LOG: (add a space after the colon)")
for line in ["CONTEST: WFD", "X-EXCHANGE: 3O", "LOCATION: AL (ARRL/RAC Section) or MX (Mexico) or DX (All other entities)",
             "CATEGORY-POWER: QRP (≤5W DIG/CW or ≤10W PH) or LOW (≤100W)",
             "QSO: 14070 DG 2027-01-23 2131 K4SCO 3O AL N2WFD 1H WI",
             "QSO: 28000 CW 2027-01-24 1701 K4SCO 3O AL W4NRR 2M MO",
             "<CLASS:2>1H <MODE:4>RTTY <ARRL_SECT:3>EMA <EOR>"]:
    quote(line)
CABRILLO_QSO_EXAMPLE = "QSO: 14070 DG 2027-01-23 2131 K4SCO 3O AL N2WFD 1H WI"

# --- the schedule: the printed date against the printed formula (Article 19) ---
m = re.search(r"For (\d{4}), it will be held on January (\d+)(?:st|nd|rd|th) and (\d+)(?:st|nd|rd|th)\. The (\d+)-hour "
              r"operational period starts at (\d{2})(\d{2}) UTC on Saturday \(11 am EST\), the (\d+)(?:st|nd|rd|th), and "
              r"ends at (\d{2}):(\d{2}) UTC on Sunday, the (\d+)(?:st|nd|rd|th)", HTML_FLAT)
assert m, "the Operational Period sentence changed shape"
year, sat, sun, hours, sh, sm_, sat2, eh, em, sun2 = (int(g) for g in m.groups())
assert year == YEAR and (sat, sun) == (sat2, sun2) == (23, 24), (year, sat, sun, sat2, sun2)
START = datetime(year, 1, sat, sh, sm_, tzinfo=timezone.utc)
LAST_MINUTE = datetime(year, 1, sun, eh, em, tzinfo=timezone.utc)
END = LAST_MINUTE + timedelta(minutes=1)        # "ends at 21:59" names the last minute
assert (START.hour, START.minute, LAST_MINUTE.hour, LAST_MINUTE.minute) == (16, 0, 21, 59)
assert END - START == timedelta(hours=hours) == timedelta(hours=30), "printed times are not the printed 30 hours"
assert START.weekday() == 5 and LAST_MINUTE.weekday() == 6, "printed dates are not a Saturday and a Sunday"


def full_weekends(y, month):
    """Saturdays whose Sunday is in the same month — the month's full weekends."""
    d = date(y, month, 1)
    out = []
    while d.month == month:
        if d.weekday() == 5 and (d + timedelta(days=1)).month == month:
            out.append(d)
        d += timedelta(days=1)
    return out


WEEKENDS = full_weekends(YEAR, 1)
assert WEEKENDS[3] == START.date(), f"the 4th full weekend of January {YEAR} is {WEEKENDS[3]}, the rules print {START.date()}"
assert WEEKENDS[-1] != WEEKENDS[3], "in 2027 the 4th and the last full weekend differ — the point of the 2027 wording"
assert "January 23rd & 24th, 2027" in flat(HOME) and "4th full weekend of January" in flat(HOME)

# --- category letters ---------------------------------------------------------
opts = HTML[HTML.index("Category Options:"):HTML.index("Location Identifier:")]
LETTERS = re.findall(r"^([A-Z]) - (Home station|Indoor station|Outdoor station|Mobile / Mobile Stationary):", opts, re.M)
assert [l for l, _ in LETTERS] == ["H", "I", "O", "M"], LETTERS
for example in re.findall(r"\b(\d+)([A-Z]) (?:EPA|GA|WTX|MN)\b", Q_EXAMPLES):
    assert example[1] in {l for l, _ in LETTERS}, example

# --- the barred WSJT modes ----------------------------------------------------
m = re.search(r"WSJT modes include: (.+?)\. These modes do not pass emergency traffic effectively", HTML_FLAT)
assert m, "the WSJT footnote changed shape"
WSJT = [w.strip().upper() for w in re.split(r",\s*(?:and\s+)?", m.group(1)) if w.strip()]
assert len(WSJT) == 12 and len(set(WSJT)) == 12, WSJT
assert WSJT == ["FT2", "FST4", "FT4", "FT8", "JT4", "JT9", "JT65", "Q65", "MSK144", "WSPR", "FST4W", "ECHO"], WSJT
assert quote("All modes, except WSJT modes1, may be used.")

# --- bands: the app's own list less the four the sponsor bars -----------------
m = re.search(r"All Amateur bands may be used except ([\d, and]+) meters\.", Q_BANDS)
BARRED_METERS = {int(n) for n in re.findall(r"\d+", m.group(1))}
assert BARRED_METERS == {12, 17, 30, 60}, BARRED_METERS
with open(os.path.join(ROOT, "Sources", "Core", "Models", "Band.swift"), encoding="utf-8") as f:
    APP_BANDS = re.findall(r'^\s*case \w+ = "([\d.]+c?m)"\s*$', f.read(), re.M)
assert len(APP_BANDS) == 16, APP_BANDS
BANDS = [b for b in APP_BANDS if not (re.fullmatch(r"\d+m", b) and int(b[:-1]) in BARRED_METERS)]
assert len(BANDS) == 12 and len(APP_BANDS) - len(BANDS) == 4, BANDS
assert BANDS == ["160m", "80m", "40m", "20m", "15m", "10m", "6m", "2m", "1.25m", "70cm", "33cm", "23cm"], BANDS

# --- the objectives -----------------------------------------------------------
# id -> the sponsor's own heading, which must lead the paragraph. Ids are keys a
# log stores (`ContestLog.selectedObjectives`), so they are authored here and
# must never be renamed; everything else is parsed.
OBJECTIVE_IDS = [
    ("altPowerEquipment", "Operate station equipment on alternative power"),
    ("altPower100", "Operate 100% on alternative power"),
    ("awayFromHome", "Operate away from home"),
    ("multipleAntennas", "Deploy and make at least one contact on multiple antennas"),
    ("sstvImage", "Send and receive the WFD SSTV image"),
    ("crossBandRepeater", "Set up and make at least three contacts on a cross-band repeater"),
    ("winlinkEmail", "Send and receive at least one Winlink email"),
    ("bulletin", "Copy the Winter Field Day Bulletin"),
    ("sixBands", "Make three contacts on at least six (6) different bands"),
    ("twelveBands", "Make three contacts on at least twelve (12) different bands"),
    ("multipleModes", "Use multiple modes"),
    ("qrp", "Operate the event QRP"),
    ("sixHours", "Operate six continuous hours during the event"),
]


def objectives(html_section):
    """(heading, OM) for every paragraph that ends 'OM xN', in page order."""
    start = html_section.index("Objective & Multipliers:")
    end = html_section.index("When you submit your log, we will ask you to select your completed objectives")
    out = []
    for line in html_section[start:end].splitlines():
        line = re.sub(r"\s*\[INDENT:\d+\]\s*$", "", line.strip())      # the 2026 conversion's list markers
        mm = re.match(r"^(?P<title>[^:]{5,90}?)\d?:\s.*\bOM ?x ?(?P<om>\d+)$", line)
        if mm:
            out.append((mm.group("title").strip(), int(mm.group("om"))))
    return out


PARSED = objectives(HTML)
assert len(PARSED) == 13, f"expected 13 objectives, got {len(PARSED)}: {PARSED}"
assert sum(om for _, om in PARSED) == 34, PARSED
assert [t for t, _ in PARSED] == [t for _, t in OBJECTIVE_IDS], [t for t, _ in PARSED]
# The paragraph count is not taken on trust: every "OM x" in the body is one of them.
body = HTML[HTML.index("Objective & Multipliers:"):HTML.index("When you submit your log, we will ask you")]
assert len(re.findall(r"\bOM ?x ?\d+", body)) == 13

# The PDF's Event Summary sheet prints the same thirteen with their values.
sheet = PDF[PDF.index("Complete Objective"):PDF.index("Your objective multiplier (OM)")]
SHEET = [(mm.group(1).strip(), int(mm.group(2))) for mm in re.finditer(r"^\s*_{4,}\s+(.+?)\s{2,}(\d+)\s*$", sheet, re.M)]
assert len(SHEET) == 13 and sum(v for _, v in SHEET) == 34, SHEET
assert [v for _, v in SHEET] == [om for _, om in PARSED], "Event Summary sheet and rules body disagree on an OM"

OBJECTIVES = [{"id": oid, "label": title, "om": om} for (oid, _), (title, om) in zip(OBJECTIVE_IDS, PARSED)]
assert len({o["id"] for o in OBJECTIVES}) == 13
OM_BY_ID = {o["id"]: o["om"] for o in OBJECTIVES}

# --- the diff against the 2026 edition (Article 20) ---------------------------
RAW_2026 = read("wfd_rules_2026.txt")
HTML_2026 = section(RAW_2026, 1)
OLD = objectives(HTML_2026)
assert len(OLD) == 12 and sum(om for _, om in OLD) == 32, OLD
old_titles, new_titles = [t for t, _ in OLD], [t for t, _ in PARSED]
GONE = [t for t in old_titles if t not in new_titles]
NEW = [t for t in new_titles if t not in old_titles]
assert GONE == ["Make an FM satellite contact", "Make a SSB or CW satellite contact",
                "Copy the Winter Field Day Special Bulletin"], GONE
assert NEW == ["Operate station equipment on alternative power", "Send and receive the WFD SSTV image",
               "Set up and make at least three contacts on a cross-band repeater",
               "Copy the Winter Field Day Bulletin"], NEW           # the bulletin was renamed, not added
assert dict(OLD)["Operate 100% on alternative power"] == 1 and OM_BY_ID["altPower100"] == 2
for title, om in OLD:
    if title in new_titles and title != "Operate 100% on alternative power":
        assert dict(PARSED)[title] == om, f"{title}: OM changed {om} -> {dict(PARSED)[title]}"
assert dict(OLD)["Copy the Winter Field Day Special Bulletin"] == OM_BY_ID["bulletin"] == 1
old_wsjt = re.search(r"WSJT modes include (.+?)\. These modes", flat(HTML_2026)).group(1)
OLD_WSJT = [w.strip().upper() for w in re.split(r",\s*(?:and\s+)?", old_wsjt) if w.strip()]
assert [w for w in WSJT if w not in OLD_WSJT] == ["FT2"] and all(w in WSJT for w in OLD_WSJT), OLD_WSJT
assert "Winter Field Day is held the last full weekend in January." in flat(section(RAW_2026, 2))
assert "Winter Field Day is held the 4th full weekend in January." in flat(HTML_2026)
assert "X-EXCHANGE: 2M (we do not use this data for WFD)" in flat(HTML_2026)
assert "(we do not use this data for WFD)" not in HTML_FLAT
Q_CQ_2026 = "You: CQ WFD K4SCO"
assert Q_CQ_2026 in HTML_2026.splitlines() or any(l.strip() == Q_CQ_2026 for l in HTML_2026.splitlines())
assert "CQ WFD" not in HTML_FLAT and "CQ WFD" not in PDF_FLAT, "the 2027 edition now prints an on-air sample: read it"

# --- notes ---------------------------------------------------------------------
OBJECTIVE_LIST = "; ".join(f"{o['label']} (OM x{o['om']})" for o in OBJECTIVES)
BAND_WORDS = "160, 80, 40, 20, 15, 10, 6 and 2 m, 1.25 m, and 70, 33 and 23 cm"

NOTES = (
    "Rules from the sponsor's own page: 'WFDA Presents the 2027 Winter Field Day Event!', Winter Field Day "
    "Association, winterfieldday.org/sop.php, and the rules PDF it links (winterfieldday.org/downloads/2027-rules-v3.pdf, "
    "cover 'Version 3, 04 OCT 2026', Last-Modified 2026-10-04); both fetched 2026-12-07 and read verbatim, and the two "
    "carry the same rules text word for word. Research: docs/research/wfd_rules.md; generated by docs/research/gen_wfd.py. "
    "verified: partial - every rule below is the sponsor's printed text; what is open or not modelled is listed at the end. "
    "NOT A STATE QSO PARTY, and the sponsor says not a contest: 'We consider Winter Field Day an Operating Event'. "
    f"WHEN: '{Q_PERIOD}' Shipped as {START:%Y-%m-%d %H:%M}Z to {END:%Y-%m-%d %H:%M}Z: 21:59 names the last minute and the "
    "period is the printed 30 hours. The formula and the printed dates agree - in January 2027 the 4th full weekend is "
    "the 23rd and 24th, and it is not the last one. "
    f"THE EXCHANGE HAS NO RST: '{Q_EXCHANGE}' The class number and the category letter are sent as one token, number "
    "first - the sponsor's examples are 2M EPA, 1H GA, 4O WTX and 6I MN - and the letters are H (Home), I (Indoor), "
    f"O (Outdoor) and M (Mobile / Mobile Stationary). LOCATION: '{Q_LOCATION}' The sections are the 85 of ARRL's own list. "
    f"BANDS: '{Q_BANDS}' Of the bands this app knows that leaves {BAND_WORDS}. "
    f"MODES: '{Q_GROUPS}' Everything is allowed 'except WSJT modes', which the sponsor lists: 'WSJT modes include: FT2, "
    "FST4, FT4, FT8, JT4, JT9, JT65, Q65, MSK144, WSPR, FST4W, and Echo.' A contact logged in one of those twelve is an "
    "invalid-mode row and earns nothing. "
    f"POINTS AND DUPES: '{Q_POINTS}' "
    "NO MULTIPLIERS FROM CONTACTS - THE SCORE IS QSO POINTS x (OM + 1): "
    f"'{Q_FORMULA}' OM is the sum of the Objective Multipliers of the objectives claimed for the log; with none "
    f"claimed the factor is 1. The thirteen for 2027 (together 34): {OBJECTIVE_LIST}. "
    f"WHAT COUNTS: '{Q_CREDIT}' '{Q_SAME}' - the log's own class and location go out with every contact. "
    f"POWER: '{Q_POWER}' QRP is an objective, not a class: '{Q_QRP}' The Cabrillo CATEGORY-POWER is QRP or LOW. "
    f"SPOTTING IS BY RADIO ONLY: '{Q_SPOT}' '{Q_SOLICIT}' Send no cluster, hub or web spot for this event. "
    f"SUBMISSION: '{Q_SUBMIT}' The Cabrillo CONTEST header WFD and the shape of the QSO line - frequency, mode, date, "
    "time, your call, your class, your location, their call, their class, their location - are the sponsor's own "
    f"example ('{CABRILLO_QSO_EXAMPLE}'); the ADIF carries CALL, QSO_DATE, TIME_ON, BAND, CLASS, MODE and ARRL_SECT, "
    "which the sponsor calls 'the absolute minimum needed for WFD'. The Cabrillo file carries the example's "
    f"'X-EXCHANGE:' line with your own class, and ends as the sponsor asks: '{Q_END}'. "
    f"THE DEFAULT CQ, CQ WFD, is the 2026 edition's own sample ('{Q_CQ_2026}'); the 2027 edition prints no on-air "
    "examples. "
    "CHANGED SINCE THE 2026 RULES ('V3 9.8.25', fetched 2026-08-17, docs/research/wfd_rules_2026.txt): 'Satellite "
    "objectives are gone' - 'Make an FM satellite contact' (OM x2) and 'Make a SSB or CW satellite contact' (OM x3) "
    "are no longer objectives; three are new - 'Operate station equipment on alternative power' (OM x1), 'Send and "
    "receive the WFD SSTV image' (OM x2) and 'Set up and make at least three contacts on a cross-band repeater' "
    "(OM x3); 'Operate 100% on alternative power' went from OM x1, with 'Lights and HVAC are exceptions', to OM x2, "
    "with 'lights, HVAC, and other appliances' on alternative power; FT2 joined the barred WSJT modes; and the 2026 "
    "PDF's 'last full weekend in January' is 'the 4th full weekend' throughout the 2027 rules. The points, the "
    "dupe rule, the bands, the category letters and the other nine Objective Multipliers are unchanged. "
    "Nothing may follow the last marked item below: each caveat's detail is copied from its item. "
    "OPEN QUESTION 1: THE CABRILLO FILE CARRIES LINES THE SPONSOR'S EXAMPLE DOES NOT SHOW. The sponsor's Cabrillo "
    f"example is printed under '{Q_REJECT}'. This app's file has every line of that example it has a value for - "
    "the X-EXCHANGE line with your class among them - and also the lines of an ordinary Cabrillo header: CREATED-BY, "
    "SOAPBOX and the CATEGORY lines. The 2026 edition said of each CATEGORY line '(we do not use this data for "
    "WFD)'; the 2027 edition dropped those words, so whether the 2027 upload minds them is not stated. The mode "
    "column is this app's usual Cabrillo word - CW, PH, FM, RY or DG - where the 2027 examples show only DG and CW; "
    "the 2026 edition listed 'CW, PH, FM, RY, DG' as valid and the 2027 edition has no such list. The ADIF export "
    "carries all seven fields the sponsor requires, and the sponsor takes either file. "
    "KNOWN LIMITATION 2: A CONTACT ON 12, 17, 30 OR 60 M IS SCORED IF IT IS LOGGED. "
    f"'{Q_BANDS}' Nothing in the score voids a row on a band the contest does not run - that has never been checked "
    "for any contest in this app - so such a contact earns its one or two points here and nothing from the sponsor. "
    "Do not log Winter Field Day contacts on those four bands. "
    "KNOWN LIMITATION 3: A DMR, C4FM OR MCW CONTACT IS FILED UNDER DIGITAL. "
    f"'{Q_GROUP_MEMBERS}' This app files CW under CW, SSB, USB, LSB, AM and FM under Phone, and every other mode word "
    "under Digital. A contact whose mode is logged as DMR or C4FM therefore earns two points in the Digital group "
    "where the sponsor gives one in the Phone group, and an MCW contact counts apart from a CW contact with the same "
    "station on the same band. Log a digital-voice contact under a Phone mode and an MCW contact as CW. "
    "KNOWN LIMITATION 4: THE OBJECTIVES ARE YOURS TO CLAIM - THE APP CHECKS NONE OF THEM, AND ONE BRINGS ANOTHER. "
    "'When you submit your log, we will ask you to select your completed objectives.' The app multiplies by the "
    "objectives claimed for the log; it does not look in the log for the ones a log could show (three contacts on six or "
    "twelve bands, more than one mode). Of 'Operate 100% on alternative power' the sponsor says "
    f"'{Q_IMPLIES}' - tick both, for OM 1 + 2; the app does not tick the second for you. "
    "OPEN QUESTION 5: A STATION SENDING YT CANNOT BE LOGGED AS YT. The rules say 'the ARRL / RAC Section as "
    "designated by those organizations'. The sponsor's resources page (fetched 2026-12-07), beside its link to "
    "ARRL's section list, says 'Note new RAC section YT, valid since July 2025.' ARRL's list (fetched the same day) "
    "still prints 85 sections with Territories as TER and no YT. This app accepts ARRL's 85, MX and DX; which "
    "token the sponsor's log check wants for a Yukon station is not stated. "
    "KNOWN LIMITATION 6: BANDS THIS APP DOES NOT KNOW CANNOT BE LOGGED. The sponsor allows every amateur band but "
    "four; this app knows sixteen bands from 160 m to 23 cm, twelve of them allowed here. A contact on 2200 m, "
    "630 m or anything above 23 cm has no band to be logged on, so 'Make three contacts on at least twelve (12) "
    "different bands' takes every one of the twelve."
)
assert "verified: partial" in NOTES
MARKED = items(NOTES)
assert [(kind, first) for kind, _, first, _ in MARKED] == [
    ("OPEN QUESTION", "THE CABRILLO FILE CARRIES LINES THE SPONSOR'S EXAMPLE DOES NOT SHOW."),
    ("KNOWN LIMITATION", "A CONTACT ON 12, 17, 30 OR 60 M IS SCORED IF IT IS LOGGED."),
    ("KNOWN LIMITATION", "A DMR, C4FM OR MCW CONTACT IS FILED UNDER DIGITAL."),
    ("KNOWN LIMITATION", "THE OBJECTIVES ARE YOURS TO CLAIM - THE APP CHECKS NONE OF THEM, AND ONE BRINGS ANOTHER."),
    ("OPEN QUESTION", "A STATION SENDING YT CANNOT BE LOGGED AS YT."),
    ("KNOWN LIMITATION", "BANDS THIS APP DOES NOT KNOW CANNOT BE LOGGED."),
], [(kind, first) for kind, _, first, _ in MARKED]

# kind and summary are judgement and authored; detail is the item's own body.
CAVEAT_KINDS = [
    ("ruleInference", "The Cabrillo file carries ordinary header lines (CATEGORY, SOAPBOX) the sponsor's example does not show; the ADIF is the alternative."),
    ("scoreAffecting", "A contact logged on 12, 17, 30 or 60 m is scored here; the sponsor bars those bands."),
    ("scoreAffecting", "A contact logged as DMR, C4FM or MCW is filed under Digital; the sponsor files voice under Phone and MCW under CW."),
    ("cosmetic", "Objectives are claimed by hand; the app checks none. Operating 100% on alternative power earns the station-equipment objective too - claim both."),
    ("ruleInference", "Sections are ARRL's 85, where Yukon is in TER; the sponsor's resources page mentions a new RAC section YT."),
    ("cosmetic", "Contacts on 2200 m, 630 m or above 23 cm cannot be logged - the app has no such bands."),
]
assert len(CAVEAT_KINDS) == len(MARKED)
CAVEATS = [{"kind": kind, "summary": summary, "detail": body}
           for (kind, summary), (_, _, _, body) in zip(CAVEAT_KINDS, MARKED)]
for c in CAVEATS:
    assert c["detail"] in NOTES
SEVERITY = ["exportBlocking", "scoreAffecting", "ruleInference", "provenance", "cosmetic"]
CAVEATS.sort(key=lambda c: SEVERITY.index(c["kind"]))        # stable: most severe first, notes order within a kind


def iso(dt):
    return dt.strftime("%Y-%m-%dT%H:%M:%SZ")


CONTEST = {
    "schemaVersion": 2,
    "id": "wfd",
    "name": "Winter Field Day",
    "family": "fieldDay",
    "sponsor": "Winter Field Day Association (WFDA), winterfieldday.org",
    "cqLabel": "WFD",
    "schedule": [{"start": iso(START), "end": iso(END)}],
    "bands": BANDS,
    "modeClasses": ["phone", "cw", "digital"],
    "excludedRawModes": WSJT,
    "tokenSets": [
        {"id": "mexico", "term": "MX", "termPlural": "MX", "tokens": [{"abbr": "MX", "name": "Mexico"}]},
    ],
    "sides": [
        {"id": "all", "label": "Everyone", "predicate": {"kind": "always"}, "workedPredicate": {"kind": "always"}},
    ],
    "exchange": [
        {"id": "class", "kind": "classToken", "label": "Class", "sentBy": {"all": {}}, "fixed": True,
         "letters": [l for l, _ in LETTERS], "minNumber": 1, "cabrilloWidth": 3,
         "prefill": ["callHistory", "stationMemory"]},
        {"id": "section", "kind": "token", "label": "Section", "shortLabel": "Sect",
         "sentBy": {"all": {"sets": ["sections", "mexico", "dxToken"]}}, "fixed": True, "cabrilloWidth": 3,
         "prefill": ["callHistory", "stationMemory"]},
    ],
    "multipliers": [],
    "points": [
        {"when": [{"modeClass": ["phone"]}], "points": 1},
        {"points": 2},
    ],
    "dupe": {"scope": "bandMode"},
    "sideRules": {"all": {"multiplierFloor": 1}},
    "scoreFactors": {"objectives": OBJECTIVES},
    "categories": {"power": ["QRP", "LOW"]},
    # The sponsor's own body: `X-EXCHANGE: 3O` (the entrant's class) and "END-OF-LOG: (add a space after the colon)".
    "cabrillo": {"contest": "WFD", "location": "section", "categoryMode": "MIXED",
                 "exchangeHeader": "class", "endOfLogSpace": True},
    "notes": NOTES,
    "caveats": CAVEATS,
}

# The sponsor's own arithmetic, replayed on the data about to be written.
points = {"phone": 1, "cw": 2, "digital": 2}
assert sum(points.values()) == 5, "K4FUN on 20 m in all three groups is five points"
assert (1 + sum(OM_BY_ID.values())) == 35
assert (1 + OM_BY_ID["altPowerEquipment"] + OM_BY_ID["altPower100"]) == 4

# The N1MM community's call history file (hint data, never a rule - banked in
# n1mm_contest_callhistory_verify.json): its Sect column is the section. Its
# class column (Exch1) is empty in every row, so the class is offered from
# this log and earlier logs only.
CONTEST["sources"] = {
    "callHistory": contest_callhistory.source("wfd", {"section": ["Sect"]}, CONTEST["exchange"]),
}

with open(OUT, "w", encoding="utf-8") as f:
    json.dump(CONTEST, f, indent=2, ensure_ascii=False)
    f.write("\n")

print(f"wrote {os.path.relpath(OUT, ROOT)}")
print(f"  window   {iso(START)} .. {iso(END)}  ({hours} h; 4th full weekend of January {YEAR})")
print(f"  bands    {len(BANDS)}: {' '.join(BANDS)}")
print(f"  barred   {len(WSJT)}: {' '.join(WSJT)}")
print(f"  letters  {' '.join(l for l, _ in LETTERS)}")
print(f"  objectives {len(OBJECTIVES)}, OM sum {sum(OM_BY_ID.values())}")
for o in OBJECTIVES:
    print(f"    x{o['om']}  {o['id']:<18} {o['label']}")
print(f"  2026 -> 2027: gone {GONE[:2]}; new {NEW[:3]}; 100% alt power x1 -> x2; bulletin renamed; +FT2")
print(f"  caveats  {[c['kind'] for c in CAVEATS]}")
print(f"  {contest_callhistory.describe('wfd')}")
