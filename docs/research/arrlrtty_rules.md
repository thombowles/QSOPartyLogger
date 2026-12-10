# ARRL RTTY Roundup — Rules Research

Banked 2026-12-09 for the 2027 running (2–3 January). **Not a State QSO
Party**: a worldwide RTTY contest on five HF bands, entered here as a v2
contest file (`Resources/Contests/arrlrtty.json`, family `dx`). Article 15's
fourteen sections are kept, in order; the two that only a party has (county
lines, a county list) say what stands in their place.

Raw sources, beside this file: `arrlrtty_rules_2027.txt` (seven blocks, `[1]`
to `[7]` below, each with its URL, fetch date and printed revision).
Generator: `gen_arrlrtty.py`. Every sentence quoted here is asserted against
that file by the generator before the JSON is written.

## 1. Sponsor / sources

ARRL — the American Radio Relay League, Contest Program. Queries:
`contests@arrl.org`, 860-594-0232.

| Source | URL | Revision as printed | Fetched |
| --- | --- | --- | --- |
| **The rules** — "ARRL RTTY Roundup Contest Rules" `[1]` | `https://contests.arrl.org/ContestRules/RTTY-RU-Rules.pdf`, linked from `https://www.arrl.org/rtty-roundup` as "Click Here for the Complete ARRL RTTY Roundup Rules (PDF)" | page footer "Version 3.0b"; PDF title "ARRL RTTY Roundup Rules v3.0b"; HTTP Last-Modified Thu, 22 Aug 2024 14:15:11 GMT; 996091 bytes, sha256 `87c9f003…fe1ce`; inside it "Entry Categories … Version 1.5 – 25 Aug 2022", "Rules for Entry Version 1.2 – 15 Jul 2022", "Log Submission Rules Version 1.01 – 30 April 2020", "Definitions and Glossary Version 1.06 – 15 Jul 2022" | 2026-12-09 |
| ARRL's RTTY Roundup page `[2]` | `https://www.arrl.org/rtty-roundup` | none printed | 2026-12-09 |
| Contest portal `[3]` | `https://contests.arrl.org/rttyru/` | "Version: 1.5.1, Revised: August 16, 2023" | 2026-12-09 |
| ARRL contest calendar `[4]` | `https://contests.arrl.org/calendar.php` | "Version: 1.5.2, Revised: July 9, 2025" | 2026-12-09 |
| ARRL Contest Multipliers List `[5]` | `https://contests.arrl.org/contestmultipliers.php?a=usa`, `?a=ve` | "Version: 1.2.0, Revised: May 12, 2023" | 2026-12-09 |
| Log upload form `[6]` | `https://contest-log-submission.arrl.org/index.php?eid=6` | "Version: 3.13.2, Revised: December 1, 2026" | 2026-12-09 |
| Four logs of the 2026 running the sponsor publishes `[7]` | `https://contests.arrl.org/showpubliclog.php?cn=rttyru&yr=2026&call=` K0AD, DL1QW, KL7AC, KH6ZM | — | 2026-12-09 |
| WA7BNM Cabrillo name registry (corroboration only) | `docs/research/cabrillo_v3_spec_2025.txt` | — | 2025 bank |

**How the PDF was read.** WebFetch fetched it (its summariser could not read
a compressed PDF, and kept the server's bytes); `pdftotext -layout` turned
those bytes into the text in block `[1]`. The PDF itself is not committed —
its sha256 is, in the bank's index and in the generator's assertions.

**One revision is served.** Unlike the 10-Meter Contest, the arrl.org page
links the contests.arrl.org PDF itself; no newer revision was found.
Version 3.0b dates from August 2024 and carries no year: the dates for 2027
come from the portal and the calendar (section 2).

Log submission: "Upload your log at contest-log-submission.arrl.org no later
than SEVEN (7) days after the contest is over at 2359 UTC." The portal prints
"Logs due: 2359Z Jan 10".

## 2. Dates and times for 2027, in UTC

> First full weekend of January (but never on January 1)
> Contest Period: Begins 1800 UTC Saturday and runs through 2359 UTC Sunday.

January 2027 begins on a Friday, so its first full weekend is Saturday the
2nd and Sunday the 3rd, neither of them the 1st. The portal prints the same —
"2027: 1800Z, Jan 2 - 2359Z, Jan 3 | Logs due: 2359Z Jan 10" — and so does the
calendar's RTTY RU row ("Jan 2-3"). The generator computes the formula and
asserts both pages agree with it.

| | UTC |
| --- | --- |
| Start | 2027-01-02 18:00:00 (Saturday) |
| End | 2027-01-03 23:59:59 (Sunday) — shipped as the exclusive instant 2027-01-04 00:00:00 |

30 hours, asserted.

### Operating time

> Single-Op stations may operate for 24 hours out of the 30-hour contest
> period. Multioperator stations may operate the entire 30 hours.

> 1.1 … The operating period begins with the first contact, after which each
> off time must be at least 30 minutes long until 24 hours have been
> completed. …
> 1.2 Off time must be taken in one or two breaks that are at least 30
> minutes long.
> 1.3 After 24 hours of operating time is reached, Single Operator stations
> may continue to make and log QSOs but they will not count toward the final
> score, there is no penalty for including those contacts in a submitted
> log, and the station contacted is eligible to receive credit for the
> contact. See the ARRL RTTY Roundup web page for more information about the
> off-time rule.

The page rule 1.3 points to (`[2]`) says how the checker reads a log:

> The log checking software will count the 2 longest breaks in your log and
> use those as the 2 off-times. Additional breaks, and breaks shorter than 30
> minutes are ignored. The time before your first QSO and the time after your
> last QSO don't count as these two off-times.
>
> The log checking process will check your QSOs and calculate your score over
> the first 24 hours of operating time.
>
> If you take several 30-minute off-times, even if they total 6 hours or more,
> only the first two will be counted toward the 6 hours of required off-time.

And the glossary: "Off Time: A period during which no contacts are logged.
Unless otherwise specified, to count as off time, there must be at least 30
consecutive minutes in the log without a contact."

Modelled as `operatingTime: { maxMinutes: 1440, minOffMinutes: 30,
appliesTo: { operator: SINGLE-OP }, maxOffPeriods: 2 }`:

- **Single operators only.** `appliesTo` the Cabrillo `SINGLE-OP`, which is
  both Single Operator and Single Operator Unlimited (the assisted axis is
  separate). A `MULTI-OP` log has no limit.
- **Two breaks.** No key expressed "count only the N longest breaks", so
  `maxOffPeriods` was added for this contest, additively, in its own commit
  with no contest in it (Article 4): nil — every other contest — credits
  every break of the minimum or more, as before. With 2, the two longest
  gaps of 30 empty minutes or more in the whole log are off time and every
  other gap is time on the air. Of two equal gaps the earlier is taken, which
  is the page's "only the first two will be counted".
- **From the first contact; past 24 hours.** The engine measures from the
  first row and marks rows past the limit out of time: logged, exported,
  worth nothing — rule 1.3 exactly. No open question remains here (the
  10-Meter Contest's rules are silent on it; these are not).

## 3. Exchange

> 4.2.1 W/VE stations send a signal report and their state or province. (See
> the ARRL Contest Multipliers List for a list of abbreviations.)
> 4.2.2 DX stations send a signal report and serial number beginning with 1.

The rules' two examples: `K9CT 599 CT` answered `599 IL`; `WK6I 599 428`
answered `599 CA` (JH3HHT, a DX station, sends 428).

Who is W/VE — the glossary: "W/VE stations: stations operating in the United
States and District of Columbia with the exception of Alaska and Hawaii, and
stations operating within the Canadian provinces and territories with the
exception of the DXCC entities St Paul Island and Sable Island." "DX
Stations: Any non-W/VE station."

| Kind of station | Sends | In the file |
| --- | --- | --- |
| United States (not Alaska, not Hawaii) and Canada (not St. Paul, not Sable) | RST + state or province | side `wve` (`dxccIn [291, 1]`), element `location`, sets `states`, `provinces` |
| Everyone else — Alaska, Hawaii, St. Paul, Sable, every DXCC entity | RST + serial number from 1 | side `dx` (`always`, listed last), element `serial` |

The sponsor's published 2026 logs bear the Alaska and Hawaii reading out:
KL7AC and KH6ZM send serial numbers (`KL7AC 599 1`, `KH6ZM 599 1`) and say
`LOCATION: DX`.

Three elements: `rst` (both sides), `location` (kind `token`, sent by `wve`,
fixed, offered from station memory), `serial` (kind `serial`, sent by `dx`,
counting from the log's own `nextSerial`, which starts at 1).

A complete contact needs the whole exchange:

> OPRG.1. Call signs and exchange information must be sent, received,
> acknowledged, and logged correctly for a complete contact.
> LGCK.3. Contacts with an incorrectly received exchange are removed with no
> additional scoring penalty.

The file marks `serial` `required`, but the engine never requires a received
number in any contest (`ContestDefinition.missingRequiredReceived` skips
`.serial`): a DX row with the number left empty scores its point and its
multiplier, where the sponsor removes it — **KNOWN LIMITATION 3**, a
`scoreAffecting` caveat. A W/VE row without its state or province earns
nothing, as it should. Pinned by
`testADXRowWithoutItsNumberStillScoresKnownLimitation3`; the engine change
belongs in its own contest-free commit.

## 4. QSO points by mode

> 5.1 QSO points: Each contact counts for one (1) point.

One mode only:

> 2.2 Use only the Radioteletype (RTTY) mode.
> Log QSOs with the RY (RTTY) mode abbreviation.
> NOTE: Only contacts using Radioteletype (RTTY) mode are allowed. The new
> ARRL International Digital Contest has been created as an event in which
> participants using digital modes (excluding RTTY) may compete. (`[2]`)
> … using the radioteletype mode (Baudot RTTY only) on 80, 40, 20, 15, and 10
> meter bands. (`[3]`)

**The Roundup is RTTY only.** The task brief for this work expected "a
digital contest, not RTTY-only"; every sponsor source above says otherwise,
and the sponsor wins (Article 1). Modelled as `modeClasses: ["digital"]` with
`allowedRawModes: ["RTTY"]` — an existing key, documented for exactly this
("a RTTY-only contest"): a PSK31, FT8 or CW row is an invalid-mode row,
counted in `invalidModeCount`, never a zero-point contact. The Cabrillo
exporter codes the raw mode RTTY as `RY` ("2.4 In the Cabrillo formatted log,
contacts must be coded as RY (RTTY).").

The glossary's definition reads wider — "RTTY (mode): Any mode defined as
"RTTY" in the FCC Part 97 rules (§97.3(c)(7))" — while the portal says
"Baudot RTTY only". **OPEN QUESTION 3**, a `ruleInference` caveat.

## 5. Dupe rule

> 2.3 Contact each station only once per band.

The page: "Stations may be worked once per band, regardless of mode."
`dupe: { scope: band }`, not location-sensitive. "LGCK.1. Duplicate contacts
are removed with no additional scoring penalty."

## 6. Multipliers

> 5.2.1 Multipliers count only once, not once per band.
> 5.2.2 All Stations count DXCC entities (Except USA and Canada), US states
> plus the District of Columbia, and Canadian Provinces and Territories plus
> Labrador. (See the ARRL Contest Multipliers List.) Hawaii (KH6) and Alaska
> (KL7) count as DXCC entities.

And on page 2: "Each multiplier counts once, not once per band."

**The counting sentence** is 5.2.1, "count only once, not once per band" —
`once` for the log. 5.2.2 is the qualifying sentence (what is a multiplier);
it says "All Stations", so **there is one rule for every entrant** and both
sides count the same three classes the same way (Article 16's asymmetry does
not arise in the counting, only in the exchange).

| Class | Value | Scope |
| --- | --- | --- |
| `country` | the DXCC entity of the worked **callsign**, through cty (`list: arrlViaCTY`), except the United States (291) and Canada (1), and except a `/MM` or `/AM` call | once, both sides |
| `state` | the received `location`, when it is one of the 49 | once, both sides |
| `province` | the received `location`, when it is one of the 14 | once, both sides |

Alaska and Hawaii are entities of their own in the bundled tables (6, 110),
outside the `[291, 1]` exclusion: a KL7 contact is a DXCC multiplier, never a
state. St. Paul (252) and Sable (211) likewise.

Maritime and aeronautical mobiles: "OPRG.5.1. In contests in which DX
stations may be worked by W/VE stations, contacts with aeronautical mobile
and maritime mobile stations outside the US and Canada count for contact
credit only." — `unlessSuffix: ["MM", "AM"]` on the entity resolver. A
`W1ABC/MM` is read by its callsign as W/VE: **OPEN QUESTION 2**.

## 7. Bonus stations and bonus points

**NONE.** The rules name no bonus station and award no bonus points.

## 8. Final-score multipliers

**NONE.** "5.3 Final score equals the total QSO points times the total
multipliers contacted." No power, category or overlay factor. The rules
print no worked example.

## 9. County-line / multi-county rules

Not applicable — no station gives more than one location. In its place: who
is on which side is decided by the callsign through cty (section 3).

## 10. Valid bands

> 2.1 Use only the 3.5, 7, 14, 21, and 28 MHz bands.

`bands: ["80m", "40m", "20m", "15m", "10m"]`. No 160 m, no WARC bands.

## 11. Categories

> Categories: Single Operator in all power categories; Single Operator
> Unlimited in all power categories. Multioperator-Single, -Two, and
> Multitransmitter –see Special Rules and HF Categories for power categories.
> 3.4 Multioperator-Single Transmitter (LP and HP), -Two Transmitter (HP), and
> Multitransmitter (HP).

The category table (Version 1.5): Single Operator (QRP, LP, HP; no spotting),
Single Operator Unlimited (QRP, LP, HP; spotting), MS (LP, HP; 10 band
changes per clock hour), M2 (HP; 6 per transmitter), MM (HP), Checklog. The
upload form asks power ("5W or less / 100W or less / More than 100W"), one
operator or more, spotting yes or no, and "What transmitter category are you
entering? One Two Unlimited".

| Cabrillo header | Values offered |
| --- | --- |
| `CATEGORY-OPERATOR` | `SINGLE-OP`, `MULTI-OP`, `CHECKLOG` |
| `CATEGORY-ASSISTED` | `NON-ASSISTED`, `ASSISTED` (Unlimited) |
| `CATEGORY-POWER` | `HIGH`, `LOW`, `QRP` |
| `CATEGORY-BAND` | `ALL` (no single-band category) |
| `CATEGORY-MODE` | `RTTY`, pinned (the published logs all say `RTTY`) |
| `CATEGORY-TRANSMITTER` | `ONE`, `TWO`, `UNLIMITED` |

The Limited Antennas Overlay ("Any Single Operator or Single Operator
Unlimited entrant can enter using the Limited Antennas Overlay.") is a tick
on the upload form; no Cabrillo word is published for it, so none is
offered — **OPEN QUESTION 1**. Not enforced: which power classes a
multi-operator category may enter ("HCAT.3.2.3. Power sub-categories include
Low Power (MSLP) and High Power (MSHP)."; the category summary gives MS no
QRP and M2 and MM High Power only) — part of **KNOWN LIMITATION 2**.

## 12. Cabrillo `CONTEST:` header

**`ARRL-RTTY`.** Authority, in order:

1. The logs the sponsor accepted and publishes: all four banked (K0AD,
   DL1QW, KL7AC, KH6ZM, 2026) say `CONTEST: ARRL-RTTY`.
2. WA7BNM's registry agrees ("217 | ARRL RTTY Roundup | ARRL-RTTY"), as
   corroboration only.

The rules designate the format ("ELOG.1. The official ARRL format for
electronic logs is the Cabrillo format (wwrof.org/cabrillo).") but WWROF's
header specification lists no name for this contest.

The QSO lines the sponsor's robot took — the app's lines match these, column
for column, in `ARRLRTTYRoundupTests`:

```text
QSO: 14110 RY 2026-01-03 1812 K0AD 599 MN W5AP 599 CO
QSO: 14110 RY 2026-01-03 1911 K0AD 599 MN EA8BW 599 0266
QSO: 14095 RY 2026-01-03 2110 DL1QW 599 1 NR4M 599 VA 0
QSO: 7039 RY 2026-01-03 2118 DL1QW 599 5 HA8WY 599 116 0
QSO: 28112 RY 2026-01-03 1931 KL7AC 599 2 N6QEK/KL7 599 0002
QSO: 14083 RY 2026-01-03 1821 KH6ZM 599 1 VE7FI 599 BC
```

Each line carries the sender's one item and the receiver's one item; the
app's line has a column for each element the entrant may receive (`location`
and `serial`), the one not sent left blank — whitespace-delimited, like the
ARRL DX files. The transmitter column: DL1QW's log has one (`0`), K0AD's
none; the M2 rule (ELOG.5) wants it, so the file writes it (`0`) —
KNOWN LIMITATION 2.

`LOCATION:` — "Location During Contest: Select ARRL/RAC sections or DX" on
the upload form; the published logs say `MN` (K0AD) and `DX` (the other
three). The file writes the section Contest Setup asks a W/VE entrant for,
and `DX` otherwise — KNOWN LIMITATION 1.

## 13. Token lists (in place of a county list)

Generated by `gen_arrlrtty.py` from the banked Multipliers List pages, with
hard count assertions; nothing typed. The two pages are asserted equal to the
same pages banked for the ARRL DX Contest on 2026-12-07
(`arrldx_rules_2027.txt`).

| Set | Count | Abbreviation | Source |
| --- | --- | --- | --- |
| `states` | 49 | 2 letters | the list's 51 rows less Alaska and Hawaii, which are DX here |
| `provinces` | 14 | 2 letters | the list's 14 rows, Labrador (`LB`) beside Newfoundland (`NF`) |

Anomalies, flagged so nobody "fixes" them:

- **DC is a multiplier** ("US states plus the District of Columbia").
- **Labrador is its own multiplier**, `LB` ("Canadian Provinces and
  Territories plus Labrador"); there is no `NL`, and the file refuses it.
- **AK and HI are not tokens.** An Alaskan or Hawaiian sends a serial number
  and is a DXCC entity.
- "Yukon Territories" is the sponsor's spelling; `YT` is unaffected.

## 14. Engine shapes to watch

1. **A schema key was needed** — `OperatingTimeRule.maxOffPeriods` (section 2),
   in its own commit before this contest, with a test that no other bundled
   contest sets it and the golden corpus unchanged.
2. **RTTY only through `allowedRawModes`.** The engine compares the raw mode
   upper-cased (`ScoreEngine.classify`); the mode picker offers only `RTTY`
   (`ContestOffer.modes`). A row logged from a decoder as anything else is
   not a contact here.
3. **Two sides, one count.** The exchange differs by side; the multipliers
   do not. The log must name its side: Contest Setup offers the callsign's
   (`ContestEntryForm.defaultSide`: KE5CW and VE3ABC `wve`; KL7AA, KH6AA and
   DL1AA `dx`). A log with an undeclared side id resolves to the last-listed
   side, `dx` — it scores the same (no pairing; every multiplier counts once
   for everyone) but its Cabrillo sent column is a serial, not a state.
4. **A serial that counts.** Unlike the 10-Meter file (one fixed field), a
   DX entrant here sends the log's own `nextSerial`; the tests pin `1`, `2`,
   `3` for a DX entrant and no serial for a W/VE one.
5. **The entity comes from the callsign through cty** (`arrlViaCTY`), as in
   the other ARRL files; nothing ties it to what was received.
6. **Not enforced:** the band-change limits of MS and M2; the power classes a
   multi-operator category may enter; the overlay; "During off time,
   operators may not listen to contest activity."

## 15. Call history and station memory (hints, not rules)

Not from the sponsor, and never a rule (Constitution, Article 1).

- **The N1MM community's file is not mapped.** The listing, read with
  WebFetch on 2026-12-09 (168 files), carries `ARRLRTTY_2027-002.txt`, listed
  2026-01-07. Its header, columns and record count have not been read and are
  not banked in `n1mm_contest_callhistory_verify.json` (a scripted fetch of
  the listing was refused on 2026-12-07, and nothing was downloaded here), so
  `contest_callhistory.source` cannot vouch for a mapping and the file
  carries no `sources.callHistory`. Nor is it recorded as having no file: it
  has one. To add it: read the file, bank its record, and add
  `{"location": [<its state column>]}` to the generator.
- **Your own logs.** A W/VE station's state or province is offered from this
  log (worked on another band), an earlier running, or any contest where you
  copied it (`prefill: ["callHistory", "stationMemory"]` on `location`).
- **A serial number is never offered.** It is the `serial` element, which
  has no prefill.
