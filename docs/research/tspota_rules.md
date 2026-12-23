# Texas State Parks on the Air (TSPOTA) — Rules Research

Banked 2026-12-22 (Texas time) for the 2027 running, 16–18 April local. **Not a
State QSO Party**: a contest whose multiplier is the park, entered here as a v2
contest file (`Resources/Contests/tspota.json`, family `domestic`). Article
15's fourteen sections are kept, in order; those that only a party has say what
stands in their place.

Raw sources, beside this file: `tspota_rules_2027.txt` (`[1]` to `[4]` below)
and `tspota_parks.tsv`. Generator: `gen_tspota.py`, which asserts every
sentence the contest file relies on, the 80 parks, and the date formula.

## 1. Sponsor / sources

Lake Area Amateur Radio Klub, K5LRK.

| Source | URL | Revision as printed | Fetched |
| --- | --- | --- | --- |
| **The rules** `[1]` | the Google Doc embedded on `https://www.tspota.org/rules` | "Last modified: 2025-04-24" | 2026-12-22 |
| Home page: dates `[2]` | `https://www.tspota.org/home` | "2027 Contest Period" | 2026-12-22 |
| About: which weekend `[3]` | `https://www.tspota.org/about` | none | 2026-12-22 |
| FAQ: the log uploader `[4]` | `https://www.tspota.org/faq` | none | 2026-12-22 |
| Park directory | the application embedded on `https://www.tspota.org/park-directory` | none | 2026-12-22 |

**The rules are behind the dates.** `[1]` prints the 2026 weekend and a 2025
log deadline; `[2]` prints 2027. **OPEN QUESTION 1**, a `provenance` caveat.
Read `[1]` again before 16 April 2027.

## 2. Dates and times for 2027, in UTC

> Start: Friday, April 16 @ 7:00 PM CDT (Saturday 4/17 00:00 UTC)
> End: Sunday, April 18, 7:00 PM CDT (Monday 4/19 00:00 UTC)

`2027-04-17T00:00:00Z` to `2027-04-19T00:00:00Z`. "Third weekend of April
(Second weekend when Easter falls on the third weekend)" — the generator
computes this and asserts it against 2026 and 2027. "Stations may work the
entire contest period": no operating-time limit.

## 3. Exchange

"Use the standard POTA exchange." Activators send a report, "with or without
the park identifier"; hunters "should transmit a signal report and state", and
"Foreign stations use 'DX' for the state"; park-to-park contacts "should
include the park number"; FT8 and FT4 send a report and a grid.

So `rst` is the one element. The state goes in the POTA row's State field and
the park in its P2P field; neither is required, because the rules say "should".

## 4. QSO points by mode

Phone or digital 1, CW 2.

## 5. Dupe rule

> Stations may be worked once per band per mode per park for QSO count.

> Each mode (FT8, FT4, RTTY, etc.) counts as a separate contact.

`dupe: { scope: bandMode, perMyPark, perTheirPark, digitalByMode }`. No UTC
day: unlike POTA, a station worked on Saturday is a dupe on Sunday. SSB, FM and
AM are one mode, as the points table has them: **OPEN QUESTION 5**.

## 6. Multipliers

| | Hunter | Activator |
| --- | --- | --- |
| "Each unique Texas state park worked" | once | once |
| "Each unique Texas State park activated" | — | once |
| Power, added | QRP 3, LOW 2, HIGH 1 | the same |

- **What activates a park** is not printed; "Successful activation" is.
  "All standard POTA rules apply", and POTA's is ten QSOs from the park in one
  UTC day (`pota/SOURCES.md`). **OPEN QUESTION 2.** The ten are counting
  contacts here, so a dupe is not one of them.
- "Successful activation of two parks doubles the park ACTIVATOR's score before
  bonus points" does not agree with the printed formula, which adds. The
  formula is used. **OPEN QUESTION 3.**
- The rules do not leave out the entrant's own park: worked and activated, it
  is one of each.

## 7. Bonus stations and bonus points

| Points | For | In the app |
| --- | --- | --- |
| 5 | working K5LRK "once per contest" | counted |
| 50 | activating "more than three (3) parks" | counted, at four |
| 50 | "the same Activator call in three (3) different parks" | counted, once |
| 50 | sign photo and a note with the log (activators) | a box in Contest Setup |

## 8. Final-score multipliers

None that scale. Power is inside the brackets:

> Total score = total QSO points X (power multiplier + Texas State Parks worked
> multiplier + Texas State Parks activated multiplier) + bonus points.

Limits: QRP "<= 5 watts CW/Digital, <=10 watts SSB", LOW "<= 150 Watts", HIGH
above. "All designations are on the honor system."

**Checked against a published score.** One 2026 activator log was scored by
these rules and compared with the total the sponsor published. The printed
rules give 1243 points × (2 + 11 + 2) + 55 = 18,700, if the photo bonus was
claimed; the sponsor published 17,093, which is exactly 1311 × 13 + 50. 1311 is
the log's points with its 36 duplicates left in, and 13 is 2 plus eleven parks,
the entrant's own two among them. So the sum in brackets is confirmed, and the
sponsor's scorer looks looser about duplicates and stricter about own parks
than the text. One log cannot say more. **OPEN QUESTION 4**; the app follows
the text.

## 9. County-line / multi-county rules

The equivalent is overlapping parks. The rules do not say whether such a
contact is one or several: **OPEN QUESTION 6**. One contact, every park
credited.

## 10. Valid bands

"all Amateur bands is permitted, except on 60 meters, 30 meters, 17 meters and
12 meters." A contact on one of those four stays in the log, for POTA, and
earns nothing here.

## 11. Categories

SOTXP, MSTXP and MMTXP for activators, SO for hunters. The ADIF carries no
category, so the class is chosen in the sponsor's upload form. Contest Setup
offers operator, transmitters and power; only power reaches the score.

## 12. Cabrillo `CONTEST:` header

None submitted: "ADI/ADIF files are supported for TSPOTA log submission. No
other file types are supported at this time." `submittable: false`. The
Cabrillo registry's name is `TSPOTA`. The upload reads `MY_SIG_INFO` for the
activated park and `SIG_INFO` for the worked one, or the park in the file name
(`KE5CW@US-3051.adif`).

## 13. Token lists (in place of a county list)

80 parks, `US-` references and names, from the directory. All but two are in
US-2983 to US-3061 (US-3007 is not a TSPOTA park); the two are US-3496 Davis
Hill and US-13588 Post Oak Ridge. Fetch the directory again each season.

## 14. Engine shapes to watch

1. **First contest to count parks**, to add power to the multiplier, and to key
   dupes on their park and on the digital mode by name. The schema came in its
   own commit.
2. **A contact counts only with a listed park at one end.** That is the
   hunters' rule in words ("QSO with stations other than Texas State Park
   Activators do not count toward their Total Score") and holds for an
   activator by definition.
3. **Not enforced:** the wattage limits, "fully automated contacts are
   prohibited", "Contacts made through repeaters … are not permitted".
4. **FT8 and FT4** arrive from WSJT-X with no park. A pota.app spot from the last
   30 minutes supplies it; without one it is added by hand: KNOWN LIMITATION 2.
