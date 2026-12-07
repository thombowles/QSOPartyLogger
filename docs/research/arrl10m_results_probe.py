#!/usr/bin/env python3
"""Which stations does ARRL's own scorer give a DXCC-entity multiplier for?

The 10-Meter rules list "DXCC entities" as a multiplier and never say whether
a station that already gives a state or province - a W/VE, a Mexican, an
Alaskan or a Hawaiian - gives its entity as well. The sponsor publishes both
halves of the answer: every entrant's final QSO and multiplier counts
(contests.arrl.org/scores.php) and the log each of them sent in
(contests.arrl.org/showpubliclog.php). This script counts a published log's
multipliers the way arrl10m.json does, and then with each other reading
added, and prints them beside the sponsor's figure:

  H0      states + provinces + Mexican states + the DXCC entities of everyone
          else + a maritime mobile's ITU region   (what arrl10m.json ships,
          bar the ITU region, which it cannot count)
  +XE     H0, and Mexico as an entity on each mode a Mexican call was worked
  +KH/KL  H0, and Alaska and Hawaii as entities likewise
  +W/VE   H0, and the United States and Canada as entities likewise

A log that log checking left untouched (final QSOs == distinct contacts in
the file) decides the question outright: a reading whose column differs from
the sponsor's figure is ruled out. One that lost contacts only bounds it,
because a removed contact can take a multiplier with it.

RESEARCH TOOL, NOT A GENERATOR: it needs the network, writes nothing into
the app, and nothing it prints is a rule. Its output on 2026-12-07 is
banked in arrl10m_rules.md ("What the sponsor's results say").

Entities are resolved by callsign prefix through the bundled cty.csv (the
rules: "Call signs must indicate the DXCC entity of operation"). cty's
exact-callsign entries are consulted for 4U calls - 4U is not one country's
block, and cty files the bare prefix under Italy - and otherwise only where
no prefix matches.

Run:  python3 docs/research/arrl10m_results_probe.py W5JCC KT7P W7ES ...
"""

import html
import os
import re
import sys
import time
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
YEAR = "2025"
UA = {"User-Agent": "Mozilla/5.0"}


def fetch(url, data=None):
    req = urllib.request.Request(url, data=data.encode() if data else None, headers=UA)
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read().decode("utf-8", errors="replace")


def text(page):
    t = re.sub(r"(?is)<(script|style)[^>]*>.*?</\1>", "", page)
    t = re.sub(r"(?i)<br\s*/?>|</p>|</div>|</li>|</tr>|</h\d>|</option>", "\n", t)
    t = re.sub(r"(?i)</t[dh]>", " | ", t)
    t = re.sub(r"<[^>]+>", "", t)
    return "\n".join(l.strip() for l in html.unescape(t).splitlines() if l.strip())


# The three token lists, from the banked Multipliers List.
with open(os.path.join(HERE, "arrl10m_multipliers_2026.txt"), encoding="utf-8") as f:
    sections = f.read().split("# SOURCE: ")[1:]
usa, ve, xe = (set(re.findall(r"\|\s*([A-Z]{2,3})\s*\|", s)) for s in sections)
assert (len(usa), len(ve), len(xe)) == (51, 14, 32)

# cty.csv: prefix -> ADIF entity code, exact calls kept apart.
exact, prefixes = {}, {}
with open(os.path.join(HERE, "..", "..", "Resources", "CTY", "cty.csv"), encoding="utf-8") as f:
    for line in f:
        fields = line.strip().split(",")
        if len(fields) < 10:
            continue
        if len(fields) > 10:
            fields = [fields[0], ",".join(fields[1:len(fields) - 8])] + fields[len(fields) - 8:]
        code = int(fields[2]) if fields[2].strip().isdigit() else 0
        for tok in fields[9].replace(";", "").split():
            table = exact if tok.startswith("=") else prefixes
            tok = re.sub(r"\(.*?\)|\[.*?\]|<.*?>|\{.*?\}|~.*?~", "", tok.lstrip("="))
            table.setdefault(tok.upper(), code)
LONGEST = max(len(p) for p in prefixes)
OPERATING = {"P", "M", "MM", "AM", "A", "B", "QRP", "LH", "BCN", "R", "J"}
USA, CANADA, ALASKA, HAWAII, MEXICO = 291, 1, 6, 110, 50


def entity(call):
    if call.startswith("4U") and call in exact:
        return exact[call]
    part = call
    if "/" in call:
        parts = [p for p in call.split("/") if p and p not in OPERATING and not p.isdigit()]
        if not parts:
            return None
        part = min(parts, key=len)
    for n in range(min(LONGEST, len(part)), 0, -1):
        if part[:n] in prefixes:
            return prefixes[part[:n]]
    return exact.get(call, exact.get(part))


def count(log_text):
    """(QSO lines, distinct contacts, H0, extra for +XE, for +KH/KL, for +W/VE)."""
    lines = [l.split() for l in log_text.splitlines() if l.startswith("QSO:")]
    seen, h0, mexico, akhi, wve = set(), set(), set(), set(), set()
    for f in lines:
        if len(f) < 11:
            continue
        mode = "PH" if f[2] in ("PH", "SSB", "FM", "AM") else f[2]
        call, sent = f[8].upper(), f[10].upper()
        if (call, mode) in seen:
            continue
        seen.add((call, mode))
        if sent in usa or sent in ve or sent in xe:
            h0.add((mode, "location", sent))
        if "/MM" in call:
            if sent in ("1", "2", "3"):
                h0.add((mode, "itu", sent))
            continue
        code = entity(call)
        if code == MEXICO:
            mexico.add(mode)
        elif code in (ALASKA, HAWAII):
            akhi.add((mode, code))
        elif code in (USA, CANADA):
            wve.add((mode, code))
        elif code is not None:
            h0.add((mode, "entity", code))
    return len(lines), len(seen), len(h0), len(mexico), len(akhi), len(wve)


def result(call):
    """(final QSOs, final multipliers) from the sponsor's call search."""
    flat = " ".join(text(fetch("https://contests.arrl.org/scores.php",
                               urllib.parse.urlencode({"eid": 5, "goEvent": 1, "callsign": call}))).split("\n"))
    m = re.search(r"10M\s*\|\s*" + re.escape(call) + r"\s*\|\s*" + YEAR
                  + r"\s*\|[^|]*\|[^|]*\|\s*[\d,]+\s*\|\s*([\d,]+)\s*\|\s*([\d,]+)\s*\|", flat)
    return (int(m.group(1).replace(",", "")), int(m.group(2).replace(",", ""))) if m else None


print(f"{'call':8} {'final':>5} {'mults':>5} | {'lines':>5} {'distinct':>8} | {'H0':>4} {'+XE':>4} {'+KH/KL':>6} {'+W/VE':>5} | reading")
for call in sys.argv[1:]:
    final = result(call)
    time.sleep(1)
    page = fetch(f"https://contests.arrl.org/showpubliclog.php?cn=10m&yr={YEAR}&call=" + urllib.parse.quote(call, safe=""))
    time.sleep(1)
    lines, distinct, h0, mexico, akhi, wve = count(text(page))
    if final is None or lines == 0:
        print(f"{call:8} no result or no public log")
        continue
    qsos, mults = final
    columns = [("H0", h0), ("+XE", h0 + mexico), ("+KH/KL", h0 + akhi), ("+W/VE", h0 + wve)]
    if distinct == qsos:
        fits = [name for name, value in columns if value == mults]
        out = [name for name, value in columns if value != mults]
        reading = "untouched: fits " + (", ".join(fits) or "nothing") + ("; rules out " + ", ".join(out) if out else "")
    else:
        reading = f"{distinct - qsos} removed by log checking: sponsor is {h0 - mults} below H0"
    print(f"{call:8} {qsos:5} {mults:5} | {lines:5} {distinct:8} | {h0:4} {h0 + mexico:4} {h0 + akhi:6} {h0 + wve:5} | {reading}")
