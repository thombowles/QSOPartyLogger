#!/usr/bin/env python3
"""Generate Resources/Contests/arrlfd.json — ARRL Field Day, the 2027 running.

Per CONSTITUTION.md Article 2 nothing here is recalled: every rule sentence
the file depends on is asserted against the banked ARRL text before the file
is written, and every list in it — the bonuses of rule 7.3 with their points
and caps, the three power multipliers, the class letters, the bands — is
parsed out of that text, so a revised rules document cannot regenerate this
contest unread.

WHAT IS UNUSUAL HERE, so the next reader is not surprised:

1. THE 2027 RULES DO NOT EXIST YET. As fetched 2026-12-07 ARRL's current
   Field Day rules are "ARRL Field Day 2026 Rules", "Revised 4/2026" — the
   same bytes banked on 2026-08-17. What ARRL *has* published for 2027 is the
   date, on its contest calendar. So this file is the 2026 rules on the 2027
   date, it says so (`verified: partial`, a `provenance` caveat), and this
   script asserts both halves: the calendar's 2027 column against the rules'
   own formula, and the re-fetched rules word for word against the August
   fetch.

2. NO MULTIPLIERS FROM CONTACTS. "Scores are based on the total number of QSO
   points times the power multiplier … plus the bonus points." The power
   multiplier is `scoreFactors.entryClasses` — three tiers, lowest first, so a
   log that never chose claims x1 — and `sideRules.all.multiplierFloor` is 1
   because the engine's total is `factor x (points x multipliers) + bonuses`.

3. THE BONUSES ARE A CHECKLIST THE ENTRANT CLAIMS. Rule 7.3's eighteen
   numbered bonuses become nineteen `declaredBonuses` (7.3.13 is two: five
   points per GOTA contact, and the coach). They are "added to the score,
   after the multiplier is applied". Four are counted, three with a cap; the
   GOTA contacts have none ("There is no limit"), and the schema's cap is not
   optional, so it carries one that cannot bind.

4. THE DATE IS CHECKED TWICE (Article 19), and the calendar's column is not
   trusted until every one of its six years matches the formula.

Sources (banked beside this file):

  arrlfd_rules_2027.txt  contests.arrl.org/calendar.php, the re-fetched
                         Field-Day-Rules.pdf, arrl.org/field-day — 2026-12-07
  arrlfd_rules_2026.txt  the full 2026 source set: rules, FAQ, packet, summary
                         sheet, web-app entry form and help — 2026-08-17
  arrlfd_rules_2026.pdf  the rules PDF itself (the same bytes on both dates)

  See arrlfd_rules.md.

Run:  python3 docs/research/gen_arrlfd.py
"""

import json
import os
import re
import sys
from datetime import date, datetime, timedelta, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from extract_caveats import items  # noqa: E402  (Article 2: caveat detail is copied, never retyped)
import contest_callhistory  # noqa: E402

ROOT = os.path.join(HERE, "..", "..")
OUT = os.path.join(ROOT, "Resources", "Contests", "arrlfd.json")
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


RAW = read("arrlfd_rules_2027.txt")
CALENDAR = section(RAW, 1)
RULES = section(RAW, 2)
LANDING = section(RAW, 3)
RULES_FLAT = flat(RULES)

RAW_2026 = read("arrlfd_rules_2026.txt")
RULES_AUGUST = section(RAW_2026, 1)
FAQ = flat(section(RAW_2026, 2))
PACKET_GOTA = flat(section(RAW_2026, 4))
SHEET = section(RAW_2026, 7)
FORM = section(RAW_2026, 10)
HELP = flat(section(RAW_2026, 11))

# --- edition: still the 2026 rules, and the same words as in August ------------
assert RULES.split()[:5] == ["ARRL", "Field", "Day", "2026", "Rules"], RULES.split()[:5]
assert RULES_FLAT.endswith("Revised 4/2026"), RULES_FLAT[-40:]
assert RULES.split() == RULES_AUGUST.split(), "the rules document changed since 2026-08-17: read it, bank it, diff it"
assert "Field Day 2027" not in RULES_FLAT and "2027" not in flat(LANDING), "ARRL has published 2027 rules: read them"
assert "Version: 1.18.3, Revised: July 6, 2025" in FORM


def quote(sentence, text=None):
    """A sponsor sentence, asserted present in the banked text."""
    assert sentence in (RULES_FLAT if text is None else text), f"not in the banked text: {sentence!r}"
    return sentence


# --- the rule sentences the file depends on -----------------------------------
Q_NO_CHANGES = quote("No changes have been made to the rules in the past year.")
Q_ELIGIBLE = quote(
    "Field Day is open to all amateurs in the areas covered by the ARRL/RAC Field Organizations and countries within "
    "IARU Region 2. DX stations residing in other regions may be contacted for credit and may submit entries as "
    "check-logs.")
Q_OBJECT = quote(
    "To work as many stations as possible on the 160-, 80-, 40-, 20-, 15- and 10-Meter HF bands, as well as all bands "
    "50 MHz and above")
Q_DATE = quote(
    "Field Day is ALWAYS the fourth full weekend of June, beginning at 1800 UTC Saturday and ending at 2059 UTC Sunday.")
Q_27 = quote(
    "Class A and B (see below) stations that do not begin setting up until 1800 UTC on Saturday may operate the entire "
    "27-hour Field Day period.")
Q_24 = quote(
    "Stations who begin setting up before 1800 UTC Saturday may work only 24 consecutive hours, commencing when "
    "on-the-air operations begin.")
Q_CLASSIFIED = quote(
    "Field Day entries are classified according to the maximum number of simultaneously transmitted signals, followed "
    "by a designator indicating the nature of their individual or group participation. The minimum number of "
    "transmitters that must be claimed is one (1).")
Q_22A = quote("(i.e. 22 transmitters = 22A)")
Q_EXCHANGE = quote(
    "Stations in ARRL / RAC sections will exchange their Field Day operating Class and ARRL / RAC section.")
Q_EXAMPLE = quote('would send "3A CT" on CW or Digital, or "3 Alpha Connecticut" on Phone.')
Q_DX = quote("DX stations send operating class and the term DX (i.e. 2A DX).")
Q_D = quote("Class D may work all Field Day stations.")
Q_E = quote("Class E may work all Field Day stations.")
Q_MODES = quote(
    "Field Day contacts are allowed using Phone, CW and Digital (non-CW) modes. Stations can be worked once per band "
    "per mode under this rule.")
Q_VOICE = quote("All voice contacts are equivalent.")
Q_DIGITAL = quote("All non-CW digital contacts are equivalent.")
Q_CROSSBAND = quote("Cross-band contacts are not permitted (Satellite QSOs cross-band contacts are exempted).")
Q_REPEATER = quote("No repeater contacts are allowed.")
Q_AUTOMATED = quote("Fully automated contacts are prohibited.")
Q_SCORE = quote(
    "Scores are based on the total number of QSO points times the power multiplier corresponding to the highest power "
    "level under which any contact was made during the Field Day period plus the bonus points.")
Q_POINTS = [quote("7.1.1. Phone contacts count one point each."), quote("7.1.2. CW contacts count two points each."),
            quote("7.1.3. Digital contacts count two points each.")]
Q_LIMIT = quote(
    "Power output for classes A, B and C cannot exceed 500 watts Peak Envelope Power (PEP) transmitter output. Power "
    "output for classes D, E and F cannot exceed 100 watts Peak Envelope Power (PEP) transmitter output.")
Q_721 = quote(
    "If all contacts are made using a power of 5 watts or less and if a power source other than commercial mains or "
    "motor-driven generator is used (batteries, solar cells, water-driven generator), the power multiplier is five (5).")
Q_722 = quote(
    "If all contacts are made using a power of 5 watts or less, but the power source is from a commercial main or from "
    "a motor-driven generator, the power multiplier is 2.")
Q_723 = quote(
    "If any or all contacts are made using an output power up to 100 watts or less, the power multiplier is two (2).")
Q_724 = quote(
    "If any or all contacts are made using an output power greater than 100 watts, the power multiplier is one (1).")
Q_725 = quote(
    "The power multiplier for an entry is determined by the maximum output power used by any transmitter used to "
    "complete any contact during the event.")
Q_AFTER = quote(
    "The following bonus points will be added to the score, after the multiplier is applied, to determine the final "
    "Field Day score.")
Q_PROOF = quote(
    "Bonus points will be applied only when the claim is made on the summary sheet and any proof required accompanies "
    "the entry or is received via email or normal mail delivery.")
Q_GOTA_CREDIT = quote("QSOs made by this station may be claimed for credit by its primary Field Day operation.")
Q_GOTA_CALL = quote("This station must use a different callsign from the primary Field Day station.")
Q_GOTA_NOT_MULTIPLIED = quote("The GOTA station bonus points are not multiplied by the power multiplier")
Q_SATELLITE = quote(
    'Satellite QSOs also count for regular QSO credit. Show them listed separately on the summary sheet as a separate '
    '"band."')
Q_AB = quote("Class AB is eligible for a GOTA station if GOTA requirements are met")
Q_CABRILLO = quote(
    "Cabrillo format log files are NOT required for Field Day entries, but they will be accepted in lieu of the dupe "
    "sheets (but do not constitute an entry unless the web app or a corresponding summary sheet with complete mailed "
    "entry) is also submitted.")
Q_DUPE_SHEET = quote(
    "Complete station logs are NOT required for submission, and ARRL does not use the logs.")
Q_FAQ_DIGITAL = quote(
    "All digital modes can be used during Field Day, provided they can accommodate the Field Day exchange.", FAQ)
Q_FAQ_CHECKLOG = quote(
    "Any submission without a completed summary (either paper or electronic) will be classified as a checklog.", FAQ)
Q_FAQ_SECTION = quote(
    "Give the section in which you are currently located. You may work a station only once per band/mode, even if you "
    "change sections while mobile.", FAQ)
Q_FAQ_BATTERY = quote(
    "To claim the power multiplier of 5, you must be operating QRP (5 watts or less) AND running on a power source "
    "other than commercial mains or a motor-driven generator.", FAQ)
Q_HELP_BATTERY = quote(
    "Class B stations using an output power of 5 watts or less and a power source other than commercial mains or "
    "motor-driven generator will be classified as Class B-Battery.", HELP)
Q_GOTA_FAQ = quote(
    "The QSOs made at the GOTA station will also count toward the total QSO points, but those QSOs will be scored the "
    "same as all other QSOs made by the primary Field Day operation.", PACKET_GOTA)
Q_BARRED = quote("[No Field Day activity is permitted on the 60-, 30-, 17- or 12- Meter HF Bands.]", flat(LANDING))
Q_ANY_MODE = quote("Any mode supporting the Field Day exchange is allowed.", flat(LANDING))
Q_NOT_A_CONTEST = quote("Field Day is not a contest", flat(LANDING))
assert "FD Form" in RAW_2026, "the sponsor's own abbreviation, which the default CQ borrows"

# --- the schedule (Article 19): the calendar's print against the rules' formula -
def full_weekends(y, month):
    """Saturdays whose Sunday is in the same month — the month's full weekends."""
    d = date(y, month, 1)
    out = []
    while d.month == month:
        if d.weekday() == 5 and (d + timedelta(days=1)).month == month:
            out.append(d)
        d += timedelta(days=1)
    return out


header = next(l for l in CALENDAR.splitlines() if l.startswith("Contest |"))
YEARS = [int(y) for y in re.findall(r"\b(20\d{2})\b", header)]
row = next(l for l in CALENDAR.splitlines() if l.startswith("Field Day "))
PRINTED = re.findall(r"Jun (\d+)-(\d+)", row)
assert YEARS == [2026, 2027, 2028, 2029, 2030, 2031] and len(PRINTED) == len(YEARS), (YEARS, PRINTED)
for y, (sat, sun) in zip(YEARS, PRINTED):
    fourth = full_weekends(y, 6)[3]
    assert (fourth.day, fourth.day + 1) == (int(sat), int(sun)), f"{y}: calendar Jun {sat}-{sun}, formula June {fourth.day}"
BY_YEAR = {y: (int(sat), int(sun)) for y, (sat, sun) in zip(YEARS, PRINTED)}
assert BY_YEAR[2026] == (27, 28) and "Field Day 2026 will be held June 27-28." in RULES_FLAT, "the column the rules print"
SAT, SUN = BY_YEAR[YEAR]
assert (SAT, SUN) == (26, 27)

m = re.search(r"beginning at (\d{2})(\d{2}) UTC Saturday and ending at (\d{2})(\d{2}) UTC Sunday", Q_DATE)
sh, sm_, eh, em = (int(g) for g in m.groups())
START = datetime(YEAR, 6, SAT, sh, sm_, tzinfo=timezone.utc)
LAST_MINUTE = datetime(YEAR, 6, SUN, eh, em, tzinfo=timezone.utc)
END = LAST_MINUTE + timedelta(minutes=1)            # "ending at 2059" names the last minute
assert (sh, sm_, eh, em) == (18, 0, 20, 59)
assert END - START == timedelta(hours=27), "the printed hours are not the printed '27-hour Field Day period'"
assert START.weekday() == 5 and LAST_MINUTE.weekday() == 6
m = re.search(r"may work only (\d+) consecutive hours", Q_24)
LIMIT_MINUTES = int(m.group(1)) * 60
PERIOD_MINUTES = int((END - START).total_seconds() // 60)
assert (LIMIT_MINUTES, PERIOD_MINUTES) == (1440, 1620)

# --- class letters --------------------------------------------------------------
LETTERS = re.findall(r"\(Class ([A-Z])\)", RULES_FLAT)
assert LETTERS == ["A", "B", "C", "D", "E", "F"], LETTERS
assert re.findall(r"\(Class ([A-Z]) - Battery\)", RULES_FLAT) == ["A", "B"]
FORM_LETTERS = re.findall(r"^\[radio name=fdclass value=([A-Z])\]", FORM, re.M)
assert FORM_LETTERS == LETTERS, FORM_LETTERS      # the web app offers the same six and no battery letter

# --- bands: the six HF bands the rules name, and everything the app knows at 50 MHz and up
m = re.search(r"on the ([\d\-, and]+)-Meter HF bands, as well as all bands 50 MHz and above", Q_OBJECT)
HF_ALLOWED = {int(n) for n in re.findall(r"\d+", m.group(1))}
assert HF_ALLOWED == {160, 80, 40, 20, 15, 10}, HF_ALLOWED
BARRED = {int(n) for n in re.findall(r"\d+", Q_BARRED)}
assert BARRED == {60, 30, 17, 12}
with open(os.path.join(ROOT, "Sources", "Core", "Models", "Band.swift"), encoding="utf-8") as f:
    APP_BANDS = re.findall(r'^\s*case \w+ = "([\d.]+c?m)"\s*$', f.read(), re.M)
assert len(APP_BANDS) == 16, APP_BANDS


def is_hf(band):
    return re.fullmatch(r"\d+m", band) is not None and int(band[:-1]) >= 10


assert {int(b[:-1]) for b in APP_BANDS if is_hf(b)} == HF_ALLOWED | BARRED, "the app's HF bands are the ten ARRL names"
BANDS = [b for b in APP_BANDS if not is_hf(b) or int(b[:-1]) in HF_ALLOWED]
assert BANDS == ["160m", "80m", "40m", "20m", "15m", "10m", "6m", "2m", "1.25m", "70cm", "33cm", "23cm"], BANDS

# --- the power multiplier: the web app's three choices, the summary sheet's, and rules 7.2.1-7.2.4
FORM_POWER = re.findall(r"^\[radio name=powermult value=(\d)\] (.+?) = (\d)x(?: \((.+)\))?\s*$", FORM, re.M)
assert FORM_POWER == [("5", "5 watts or less and battery powered", "5", ""),
                      ("2", "100 watts or less", "2", ""),
                      ("1", "500 watts or less", "1", "Class A, B or C only")], FORM_POWER
assert "[radio name=powermult value=0] More than 500 watts (will not be listed in the results)" in FORM
SHEET_FLAT = flat(SHEET)
for line in ["___ 5 watts or less and Battery powered = 5", "___ 6 – 100 watts = 2",
             "___ 101 – 500 watts = 1 (class A, B, or C only)"]:
    assert line in SHEET_FLAT, line
for sentence, ending in [(Q_721, "the power multiplier is five (5)."), (Q_722, "the power multiplier is 2."),
                         (Q_723, "the power multiplier is two (2)."), (Q_724, "the power multiplier is one (1).")]:
    assert sentence.endswith(ending), sentence
# ids a log stores (`ContestLog.entryClassID`); lowest factor first, so an unchosen log claims x1.
POWER_IDS = {1: "over100W", 2: "upTo100W", 5: "qrpBattery"}
ENTRY_CLASSES = sorted(
    ({"id": POWER_IDS[int(value)], "label": label + (f" ({note})" if note else ""), "factor": int(factor)}
     for value, label, factor, note in FORM_POWER),
    key=lambda c: c["factor"])
assert [c["factor"] for c in ENTRY_CLASSES] == [1, 2, 5]
assert all(int(v) == int(f) for v, _, f, _ in FORM_POWER)

# --- the bonuses of rule 7.3 -----------------------------------------------------
bonus_text = RULES_FLAT[RULES_FLAT.index("7.3. Bonus Points:"):RULES_FLAT.index("8. Reporting:")]
heads = list(re.finditer(r"(?<![\d.])(?<!Rule )7\.3\.(\d{1,2})\.? (?=[A-Z1])", bonus_text))
assert [int(h.group(1)) for h in heads] == list(range(1, 19)), [h.group(1) for h in heads]
BODIES = {}
for i, h in enumerate(heads):
    end = heads[i + 1].start() if i + 1 < len(heads) else len(bonus_text)
    BODIES[int(h.group(1))] = bonus_text[h.end():end].strip()


def title(n):
    return BODIES[n].split(":", 1)[0].strip()


def points(text):
    m = re.search(r"(\d+)(?:-point| bonus points| points)", text)
    assert m, text[:80]
    return int(m.group(1))


def eligibility(n):
    found = re.findall(r"Available to ([^.]+)\.", BODIES[n])
    assert found, f"7.3.{n} names no classes"
    return found[-1].strip()


# id (a key a log stores in `ContestLog.declaredBonuses`), the rule number, and
# the label of the count for the per-count ones. Everything else is parsed.
BONUS_IDS = [
    ("emergencyPower", 1, "transmitters"), ("mediaPublicity", 2, None), ("publicLocation", 3, None),
    ("publicInformationTable", 4, None), ("messageToSectionManager", 5, None), ("messageHandling", 6, "messages"),
    ("satelliteQSO", 7, None), ("alternatePower", 8, None), ("w1awBulletin", 9, None),
    ("educationalActivity", 10, None), ("electedOfficialVisit", 11, None), ("agencyVisit", 12, None),
    ("gotaContacts", 13, "GOTA contacts"), ("gotaCoach", 13, None), ("webSubmission", 14, None),
    ("youthParticipation", 15, "participants age 18 or younger"), ("socialMedia", 16, None),
    ("safetyOfficer", 17, None), ("siteResponsibilities", 18, None),
]
assert len(BONUS_IDS) == 19 and len({b[0] for b in BONUS_IDS}) == 19

# The counted ones, each from its own sentence.
m = re.search(r"up to a total of (\d+) transmitters \(maximum ([\d,]+) points\.\)", BODIES[1])
TRANSMITTER_CAP = int(m.group(1))
assert TRANSMITTER_CAP == 20 and points(BODIES[1]) * TRANSMITTER_CAP == int(m.group(2).replace(",", "")) == 2000
assert "Twenty (20) transmitters maximum are eligible for the purpose of calculating bonus points (2,000 points maximum)." in RULES_FLAT
m = re.search(r"up to a maximum of (\d+) points \(ten messages\)", BODIES[6])
MESSAGE_CAP = int(m.group(1)) // points(BODIES[6])
assert MESSAGE_CAP == 10
gota_each, gota_coach = BODIES[13].split("7.3.13.2.", 1)
assert gota_each.split("7.3.13.1.", 1)[0].strip() == "GOTA Bonus: Class A and F stations operating a GOTA station may earn the following bonus points:"
m = re.search(r"are worth five \((\d+)\) bonus points, regardless of mode used\. There is no limit to the number of "
              r"contacts a single GOTA operator can make\.", gota_each)
GOTA_EACH = int(m.group(1))
assert GOTA_EACH == 5 and "a single 100-point bonus will be earned" in gota_coach
youth_group, youth_b = BODIES[15].split("7.3.15.2.", 1)
m = re.search(r"A (\d+)-point bonus \(up to a maximum of (\d+) points\) may be earned by any Class A, C, D, E, or F group "
              r"for each participant age 18 or younger", youth_group)
YOUTH_EACH, YOUTH_CAP = int(m.group(1)), int(m.group(2)) // int(m.group(1))
assert (YOUTH_EACH, YOUTH_CAP) == (20, 5)
m = re.search(r"For a 2-person Class B station, a (\d+)-point bonus is earned for each operator age 18 or younger "
              r"\(maximum of (\d+) points\.\)", youth_b)
YOUTH_B_CAP = int(m.group(2)) // int(m.group(1))
assert (int(m.group(1)), YOUTH_B_CAP) == (20, 2)
# "There is no limit": the schema's cap is required, so this one is past any log
# — more than one contact a second for the whole 27 hours.
GOTA_NO_LIMIT = 100_000
assert GOTA_NO_LIMIT > PERIOD_MINUTES * 60

BONUSES, ELIGIBLE = [], {}
for bonus_id, n, count_label in BONUS_IDS:
    if bonus_id == "gotaContacts":
        entry = {"id": bonus_id, "label": "GOTA Bonus: each contact made at the GOTA station", "points": GOTA_EACH,
                 "perCount": {"label": count_label, "max": GOTA_NO_LIMIT}}
        ELIGIBLE[bonus_id] = "Class A and F stations operating a GOTA station"
    elif bonus_id == "gotaCoach":
        entry = {"id": bonus_id, "label": "GOTA Bonus: GOTA Coach", "points": points(gota_coach)}
        ELIGIBLE[bonus_id] = "Class A and F stations operating a GOTA station"
    elif bonus_id == "youthParticipation":
        entry = {"id": bonus_id, "label": title(n), "points": YOUTH_EACH,
                 "perCount": {"label": count_label, "max": YOUTH_CAP}}
        ELIGIBLE[bonus_id] = "Class A, C, D, E, or F; Class B to a maximum of 40 points"
    else:
        entry = {"id": bonus_id, "label": title(n), "points": points(BODIES[n].split(":", 1)[1])}
        if count_label:
            entry["perCount"] = {"label": count_label, "max": {1: TRANSMITTER_CAP, 6: MESSAGE_CAP}[n]}
        ELIGIBLE[bonus_id] = eligibility(n)
    BONUSES.append(entry)

assert len(BONUSES) == 19
FLAT_BONUSES = [b for b in BONUSES if "perCount" not in b]
COUNTED = {b["id"]: (b["points"], b["perCount"]["max"]) for b in BONUSES if "perCount" in b}
assert len(FLAT_BONUSES) == 15 and sum(b["points"] for b in FLAT_BONUSES) == 13 * 100 + 2 * 50 == 1400, FLAT_BONUSES
assert COUNTED == {"emergencyPower": (100, 20), "messageHandling": (10, 10), "gotaContacts": (5, GOTA_NO_LIMIT),
                   "youthParticipation": (20, 5)}, COUNTED
assert [b["label"] for b in BONUSES] == [
    "100% Emergency Power", "Media Publicity", "Public Location", "Public Information Table",
    "Message Origination to Section Manager", "Message Handling", "Satellite QSO", "Alternate Power", "W1AW Bulletin",
    "Educational activity bonus", "Site Visitation by an elected governmental official",
    "Site Visitation by a representative of an agency", "GOTA Bonus: each contact made at the GOTA station",
    "GOTA Bonus: GOTA Coach", "Web submission", "Field Day Youth Participation", "Social Media",
    "Safety Officer Bonus", "Field Day Site Responsibilities Bonus"], [b["label"] for b in BONUSES]
assert ELIGIBLE["safetyOfficer"] == "Class A entries only" and ELIGIBLE["siteResponsibilities"] == "Class B, C, D, E, or F entries"
assert ELIGIBLE["emergencyPower"] == "Classes A, B, C, E, and F" and ELIGIBLE["satelliteQSO"] == "Classes A, B, and F"
# The web app and the summary sheet each list eighteen boxes — one per numbered rule.
assert len(re.findall(r"^\[checkbox name=bonus\[(\d+)\]", FORM, re.M)) == 18
sheet_boxes = SHEET[SHEET.index("15. Bonus points claimed"):SHEET.index("Total Bonus Points Claimed")]
assert len(re.findall(r"^ ___ \S", sheet_boxes, re.M)) == 18, re.findall(r"^ ___ .*", sheet_boxes, re.M)
assert ("Note: Bonus points for satellite QSO, GOTA QSOs and web submission will be automatically determined from "
        "info entered elsewhere on this form.") in FORM

# --- notes ---------------------------------------------------------------------
def bonus_words(b):
    worth = f"{b['points']} each, up to {b['perCount']['max']}" if "perCount" in b and b["id"] != "gotaContacts" \
        else f"{b['points']} each, no limit" if "perCount" in b else str(b["points"])
    return f"{b['label']} ({worth}; {ELIGIBLE[b['id']]})"


BONUS_LIST = "; ".join(bonus_words(b) for b in BONUSES)
POWER_LIST = "; ".join(f"{c['label']} - x{c['factor']}" for c in ENTRY_CLASSES)

NOTES = (
    "Rules from the sponsor's own document: 'ARRL Field Day 2026 Rules', footer 'Revised 4/2026', ARRL, "
    "contests.arrl.org/ContestRules/Field-Day-Rules.pdf (Last-Modified 2026-06-11), fetched 2026-12-07 and read "
    "verbatim; the same bytes as the copy fetched 2026-08-17 with the FAQ, the Field Day packet, the summary sheet "
    "and the web-app entry form (field-day.arrl.org/fdentry.php, 'Version: 1.18.3, Revised: July 6, 2025'). The 2027 "
    "date is ARRL's contest calendar, contests.arrl.org/calendar.php ('Version: 1.5.2, Revised: July 9, 2025'), "
    "fetched 2026-12-07. Research: docs/research/arrlfd_rules.md; generated by docs/research/gen_arrlfd.py. "
    "verified: partial - the rules are the 2026 edition, the 2027 edition is not published, and what is open or not "
    "modelled is listed at the end. "
    f"NOT A STATE QSO PARTY, and ARRL says not a contest: '{Q_NOT_A_CONTEST}'. "
    f"WHEN: '{Q_DATE}' ARRL's calendar prints 'Jun 26-27' for 2027, and June 26-27 is the fourth full weekend of June "
    f"2027. Shipped as {START:%Y-%m-%d %H:%M}Z to {END:%Y-%m-%d %H:%M}Z: 2059 names the last minute, and the period "
    "is the rules' 'entire 27-hour Field Day period'. "
    f"WHO: '{Q_ELIGIBLE}' "
    f"THE EXCHANGE HAS NO RST: '{Q_EXCHANGE}' The example is a station that {Q_EXAMPLE} '{Q_DX}' The class is the "
    f"number of transmitters and a letter, sent as one token: '{Q_CLASSIFIED}' The letters are A (club or non-club "
    "group portable), B (one or two person portable), C (mobile), D (home station, commercial power), E (home "
    f"station, emergency power) and F (emergency operations center). '{Q_D}' '{Q_E}' "
    f"BANDS: '{Q_OBJECT}' - and from ARRL's Field Day page: '{Q_BARRED}' Of the bands this app knows that is 160, 80, "
    "40, 20, 15, 10, 6 and 2 m, 1.25 m, and 70, 33 and 23 cm. "
    f"MODES, POINTS AND DUPES: '{Q_MODES}' '{Q_VOICE}' '{Q_DIGITAL}' Phone contacts count one point each, CW "
    f"contacts two, digital contacts two (7.1). FT8 and FT4 count: '{Q_FAQ_DIGITAL}' '{Q_CROSSBAND}' '{Q_REPEATER}' "
    f"'{Q_AUTOMATED}' A mobile that changes section is still one station: '{Q_FAQ_SECTION}' "
    f"NO MULTIPLIERS FROM CONTACTS - THE SCORE IS QSO POINTS x THE POWER MULTIPLIER, PLUS BONUS POINTS: '{Q_SCORE}' "
    f"THE POWER MULTIPLIER is the entry class chosen for the log, in the web app's words: {POWER_LIST}. "
    "A log that has not chosen is scored x1. The conditions are the rules' own: "
    f"'{Q_721}' '{Q_722}' '{Q_723}' '{Q_724}' '{Q_725}' '{Q_LIMIT}' "
    f"THE BONUS POINTS are the ones claimed for the log: '{Q_AFTER}' '{Q_PROOF}' Rule 7.3's eighteen, with the "
    f"classes each is open to: {BONUS_LIST}. '{Q_GOTA_NOT_MULTIPLIED}'. "
    f"SUBMISSION is ARRL's web app or a mailed summary sheet, not this file: '{Q_CABRILLO}' "
    "THE CABRILLO NAME ARRL-FD is the WA7BNM registry's (contestcalendar.com/cabnames.php, id 57, fetched "
    "2026-08-17); ARRL publishes no Cabrillo template for Field Day, so the QSO line is this app's own - frequency, "
    "mode, date, time, your call, your class, your section, their call, their class, their section. "
    "THE DEFAULT CQ, CQ FD, is not a rule: ARRL prints no CQ call, and FD is its own abbreviation ('FD Form'). "
    f"CHANGED SINCE THE LAST EDITION: nothing - '{Q_NO_CHANGES}' is the 2026 document's first line, and the document "
    "fetched 2026-12-07 is byte for byte the one fetched 2026-08-17. "
    "Nothing may follow the last marked item below: each caveat's detail is copied from its item. "
    "OPEN QUESTION 1: THE 2027 RULES ARE NOT PUBLISHED - THESE ARE THE 2026 RULES ON THE 2027 DATE. As fetched "
    "2026-12-07 ARRL's rules document and its Field Day page still describe the 2026 running; only the contest "
    "calendar carries 2027. The date is safe - the calendar and the rules' 'ALWAYS the fourth full weekend of June' "
    "agree. The bonus list, the power multipliers and the entry deadline are the 2026 ones and must be read again "
    "when ARRL posts the 2027 rules, normally in the spring. "
    "KNOWN LIMITATION 2: THE CABRILLO FILE IS NOT AN ENTRY - THE SUMMARY IS FILLED IN ON ARRL'S WEB APP. "
    f"'{Q_CABRILLO}' '{Q_FAQ_CHECKLOG}' The file this app writes is the list of stations worked that ARRL takes in "
    "place of a dupe sheet. The entry itself - the number of transmitters, the class, the participants, the power "
    "multiplier, the contacts by band and mode, each bonus and its proof - is typed into field-day.arrl.org/fdentry.php "
    "or onto the paper summary sheet. "
    "KNOWN LIMITATION 3: THE BONUS POINTS ARE WHAT YOU CLAIM - THE APP PROVES NONE AND DOES NOT KNOW YOUR CLASS. "
    "Each bonus is open to some classes only, and the app adds whatever is ticked: a Class D station that ticks "
    "'Public Location' is given 100 points ARRL will not give. Youth participation is counted to five participants "
    "(100 points) for every class, where a Class B station's limit is two (40 points). ARRL's web app works out the "
    "satellite, GOTA and web-submission bonuses itself. "
    "KNOWN LIMITATION 4: THE GOTA STATION'S CONTACTS ARE NOT IN THIS LOG. "
    f"'{Q_GOTA_CALL}' '{Q_GOTA_CREDIT}' '{Q_GOTA_FAQ}' A log here has one callsign, so the GOTA station's contacts are "
    "logged somewhere else: their QSO points are missing from this total and must be added on the summary sheet. The "
    "five bonus points each are claimed as a count. "
    "KNOWN LIMITATION 5: A CONTACT ON 60, 30, 17 OR 12 M IS SCORED IF IT IS LOGGED. "
    f"'{Q_BARRED}' Nothing in the score voids a row on a band the contest does not run - that has never been checked "
    "for any contest in this app - so such a contact earns its one or two points here and nothing from ARRL. Do not "
    "log Field Day contacts on those four bands. "
    "KNOWN LIMITATION 6: A DIGITAL-VOICE CONTACT IS FILED UNDER DIGITAL. "
    f"'{Q_VOICE}' This app files CW under CW, SSB, USB, LSB, AM and FM under Phone, and every other mode word under "
    "Digital, so a contact whose mode is logged as DMR or C4FM earns two points in the Digital group where ARRL gives "
    "one in the Phone group. Log a digital-voice contact under a Phone mode. "
    "OPEN QUESTION 7: THE CLASS IS A NUMBER AND ONE LETTER, A TO F - A BATTERY STATION IS LOGGED AS A OR B. Rule 4.2 "
    f"names 'Class A - Battery' and says '{Q_AB}'; rule 4.4 names 'Class B - Battery'. The exchange rule's example is "
    "'3A CT', ARRL's web app offers the six letters and no battery letter, and its help says a station is "
    f"'classified as Class B-Battery' from its power and power source ('{Q_HELP_BATTERY}'). So the battery classes "
    "are read here as listings, not as letters sent on the air, and a class typed as 1AB or 1BB is refused. "
    "OPEN QUESTION 8: THE 24-HOUR LIMIT IS APPLIED ONLY TO A LOG THAT ASKS FOR IT. "
    f"'{Q_27}' '{Q_24}' The app cannot know when a station began setting up, so every log may use all 27 hours "
    "unless its time category is 24-HOURS; then contacts more than 24 hours after the first one are logged and "
    "exported but earn nothing. Whether a home station (Class D or E), which is never set up for Field Day, falls "
    "under the 24-hour sentence is not stated. "
    "KNOWN LIMITATION 9: SATELLITE CONTACTS AND BANDS THIS APP DOES NOT KNOW. "
    f"'{Q_SATELLITE}' This app has no satellite band, so a satellite contact is logged on a band of the pass and is "
    "counted - and checked for dupes - with that band's contacts; and it knows no band above 23 cm, where ARRL "
    "allows 'all bands 50 MHz and above'."
)
assert "verified: partial" in NOTES
MARKED = items(NOTES)
assert [(kind, first) for kind, _, first, _ in MARKED] == [
    ("OPEN QUESTION", "THE 2027 RULES ARE NOT PUBLISHED - THESE ARE THE 2026 RULES ON THE 2027 DATE."),
    ("KNOWN LIMITATION", "THE CABRILLO FILE IS NOT AN ENTRY - THE SUMMARY IS FILLED IN ON ARRL'S WEB APP."),
    ("KNOWN LIMITATION", "THE BONUS POINTS ARE WHAT YOU CLAIM - THE APP PROVES NONE AND DOES NOT KNOW YOUR CLASS."),
    ("KNOWN LIMITATION", "THE GOTA STATION'S CONTACTS ARE NOT IN THIS LOG."),
    ("KNOWN LIMITATION", "A CONTACT ON 60, 30, 17 OR 12 M IS SCORED IF IT IS LOGGED."),
    ("KNOWN LIMITATION", "A DIGITAL-VOICE CONTACT IS FILED UNDER DIGITAL."),
    ("OPEN QUESTION", "THE CLASS IS A NUMBER AND ONE LETTER, A TO F - A BATTERY STATION IS LOGGED AS A OR B."),
    ("OPEN QUESTION", "THE 24-HOUR LIMIT IS APPLIED ONLY TO A LOG THAT ASKS FOR IT."),
    ("KNOWN LIMITATION", "SATELLITE CONTACTS AND BANDS THIS APP DOES NOT KNOW."),
], [(kind, first) for kind, _, first, _ in MARKED]

# kind and summary are judgement and authored; detail is the item's own body.
CAVEAT_KINDS = [
    ("provenance", "These are ARRL's 2026 rules on the 2027 date; the 2027 rules are not published yet."),
    ("exportBlocking", "The Cabrillo file is only the list of stations worked. The entry is the summary filled in on ARRL's web app."),
    ("scoreAffecting", "Bonus points are added as claimed; the app does not check that your class is eligible, and counts youth to five for Class B too."),
    ("scoreAffecting", "The GOTA station's contacts are not in this log; their QSO points are missing from the total."),
    ("scoreAffecting", "A contact logged on 60, 30, 17 or 12 m is scored here; ARRL bars those bands."),
    ("scoreAffecting", "A contact logged as DMR or C4FM is filed under Digital; ARRL counts voice as Phone."),
    ("ruleInference", "The class is a number and one letter A to F; the battery classes are read as listings, not letters."),
    ("ruleInference", "The 24-consecutive-hours limit applies only to a log whose time category is 24-HOURS."),
    ("cosmetic", "There is no satellite band and no band above 23 cm."),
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
    "id": "arrlfd",
    "name": "ARRL Field Day",
    "family": "fieldDay",
    "sponsor": "ARRL, the National Association for Amateur Radio, arrl.org/field-day",
    "cqLabel": "FD",
    "schedule": [{"start": iso(START), "end": iso(END)}],
    "bands": BANDS,
    "modeClasses": ["phone", "cw", "digital"],
    "sides": [
        {"id": "all", "label": "Everyone", "predicate": {"kind": "always"}, "workedPredicate": {"kind": "always"}},
    ],
    "exchange": [
        {"id": "class", "kind": "classToken", "label": "Class", "sentBy": {"all": {}}, "fixed": True,
         "letters": LETTERS, "minNumber": 1, "cabrilloWidth": 3,
         "prefill": ["callHistory", "stationMemory"]},
        {"id": "section", "kind": "token", "label": "Section", "shortLabel": "Sect",
         "sentBy": {"all": {"sets": ["sections", "dxToken"]}}, "fixed": True, "cabrilloWidth": 3,
         "prefill": ["callHistory", "stationMemory"]},
    ],
    "multipliers": [],
    "points": [
        {"when": [{"modeClass": ["phone"]}], "points": 1},
        {"points": 2},
    ],
    "dupe": {"scope": "bandMode"},
    "sideRules": {"all": {"multiplierFloor": 1}},
    "scoreFactors": {"entryClasses": ENTRY_CLASSES, "declaredBonuses": BONUSES},
    "operatingTime": {"maxMinutes": LIMIT_MINUTES, "minOffMinutes": PERIOD_MINUTES, "appliesTo": {"time": "24-HOURS"}},
    "categories": {"power": ["QRP", "LOW", "HIGH"], "time": ["24-HOURS"]},
    "cabrillo": {"contest": "ARRL-FD", "location": "section", "categoryMode": "MIXED"},
    "notes": NOTES,
    "caveats": CAVEATS,
}

# No call history file: the N1MM listing carries none for Field Day (banked in
# n1mm_contest_callhistory_verify.json), so this contest names no source and
# its class and section are offered from this log and earlier logs only. The
# day a file is listed again the bank changes, this assertion stops the
# generator, and the mapping is written here.
NO_CALL_HISTORY = contest_callhistory.absent("arrlfd")
assert "sources" not in CONTEST

with open(OUT, "w", encoding="utf-8") as f:
    json.dump(CONTEST, f, indent=2, ensure_ascii=False)
    f.write("\n")

print(f"wrote {os.path.relpath(OUT, ROOT)}")
print(f"  window   {iso(START)} .. {iso(END)}  (27 h; fourth full weekend of June {YEAR}; calendar 'Jun {SAT}-{SUN}')")
print(f"  bands    {len(BANDS)}: {' '.join(BANDS)}")
print(f"  letters  {' '.join(LETTERS)}")
print(f"  power    {[(c['id'], c['factor'], c['label']) for c in ENTRY_CLASSES]}")
print(f"  bonuses  {len(BONUSES)} (flat {len(FLAT_BONUSES)}, sum {sum(b['points'] for b in FLAT_BONUSES)}; counted {len(COUNTED)})")
for b in BONUSES:
    cap = f" x up to {b['perCount']['max']} {b['perCount']['label']}" if "perCount" in b else ""
    print(f"    {b['points']:>4}{cap:<46} {b['id']:<24} {ELIGIBLE[b['id']]}")
print(f"  caveats  {[c['kind'] for c in CAVEATS]}")
print(f"  call history: none ({NO_CALL_HISTORY.split('.')[0].split('(')[0].strip()})")
