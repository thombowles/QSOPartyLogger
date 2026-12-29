# Special Event Station log — banked sources

Fetched 2026-12-03. N1MM, other loggers and model recall were not consulted
for any field name or rule below.

**The log type itself has no sponsor and no rules.** "Special Event Station"
is a general log for operating an event callsign; it is not any one event.
What is banked here is (1) the ADIF definitions its export follows, and (2)
one event's operator guidelines — the example the log was built for — as
evidence of what an event coordinator asks of a logger. Nothing in (2) is
enforced by the app.

## 1. ADIF 3.1.4 specification

`https://adif.org/314/ADIF_314.htm` — page title "Released ADIF Version 3.1.4,
updated 2022/12/06" (fetched 2026-12-03; the rows below were read from the
page's QSO Fields table itself, not from a summary).

| Field | Data type | Description, verbatim |
| --- | --- | --- |
| `STATION_CALLSIGN` | String | "the logging station's callsign (the callsign used over the air) if STATION_CALLSIGN is absent, OPERATOR shall be treated as both the logging station's callsign and the logging operator's callsign" |
| `OPERATOR` | String | "the logging operator's callsign if STATION_CALLSIGN is absent, OPERATOR shall be treated as both the logging station's callsign and the logging operator's callsign" |
| `OWNER_CALLSIGN` | String | "the callsign of the owner of the station used to log the contact (the callsign of the OPERATOR's host) if OWNER_CALLSIGN is absent, STATION_CALLSIGN shall be treated as both the logging station's callsign and the callsign of the owner of the station" |
| `MY_STATE` | Enumeration (Primary Administrative Subdivision, function of MY_DXCC field's value) | "the code for the logging station's Primary Administrative Subdivision (e.g. US State, JA Island, VE Province)" |
| `MY_CNTY` | Enumeration (Secondary Administrative Subdivision, function of MY_DXCC field's value) | "the logging station's Secondary Administrative Subdivision (e.g. US county, JA Gun), in the specified format" |
| `MY_GRIDSQUARE` | GridSquare | "the logging station's 2-character, 4-character, 6-character, or 8-character Maidenhead Grid Square For 10 or 12 character locators, store the first 8 characters in MY_GRIDSQUARE and the additional 2 or 4 characters in the MY_GRIDSQUARE_EXT field" |
| `MY_CQ_ZONE` | PositiveInteger | "the logging station's CQ Zone in the range 1 to 40 (inclusive)" |
| `MY_ITU_ZONE` | PositiveInteger | "the logging station's ITU zone in the range 1 to 90 (inclusive)" |
| `CONTEST_ID` | String | "QSO Contest Identifier use enumeration values for interoperability" |
| `STATE` | Enumeration (Primary Administrative Subdivision, function of DXCC field's value) | "the code for the contacted station's Primary Administrative Subdivision (e.g. US State, JA Island, VE Province)" |
| `CNTY` | Enumeration (Secondary Administrative Subdivision, function of DXCC field's value) | "the contacted station's Secondary Administrative Subdivision (e.g. US county, JA Gun), in the specified format" |

The "specified format" for a US county, from the Secondary Administrative
Subdivision table's U.S. Counties row: "<Two-letter state abbr.> COMMA
<county name>", example "MA,Middlesex → Massachusetts state, Middlesex
county".

What the export takes from this:

- `STATION_CALLSIGN` is the call on the air — the event's. `OPERATOR` is the
  person. They are different fields for exactly this case, and a record with
  `OPERATOR` set to the event call would name the wrong person.
- `MY_STATE` is written when the station's State / province is a US state
  (50 + DC) or one of the 13 Canadian provinces and territories — the two
  lists the app carries — and omitted for anything else, since the field is
  an enumeration and the profile's is free text.
- `MY_CNTY` is written `ST,County` from the station's State and the County
  typed in Contest Setup, under a US state only: the format quoted above is
  the U.S. Counties row's, and no other country's was read. The county is
  **not validated** against ADIF's enumeration — it is written as typed,
  upper-cased.
- `CONTEST_ID` is a contest identifier. A special event is not a contest, so
  the field is not written for this log.
- `OWNER_CALLSIGN` is not written (see open question 2 below).

## 2. ARRL WAS-250 W1AW/Portable operator guidelines (the example)

*Operating W1AW/Portable (0-9, KG/KH/KL/KP, etc), Guidelines for 2026 United
States Semiquincentennial ARRL WAS-250 Worked All States Award.*
PDF metadata: author "Jahnke, Bart, W9JJ", created 2025-11-11.
Fetched 2026-12-03 from
`https://w1sye.org/wp-content/uploads/2025/11/2026-WAS-250-W1AW-Portable-Operator-Guidelines-002.pdf`
(a club's copy of the ARRL document; the ARRL event page is
`https://www.arrl.org/america250-was`). Banked beside this file as
`2026-WAS-250-W1AW-Portable-Operator-Guidelines-002.pdf`
(SHA-256 `2bb501a5e016845bc84ed007e9a6db31300795ec9a361a2b94f5e3f2bc93eacf`).

Quoted from the PDF:

- Logging: "it is important that logging be done by computer using ADIF
  format"; "Commonly used logging software such as N1MMLogger+ is
  recommended, but any software that will generate an ADIF-formatted file is
  acceptable."
- Station data: "Ensure that each band/mode operating station is prepared to
  supply ALL station data in every QSO line (such as county, grid square,
  CQ/ITU zones, etc.)"
- Upload: "ARRL HQ will perform the ADIF file uploads to LoTW, as only we
  have the LoTW call sign certificates to sign and upload W1AW logs."
- The upload form's fields: "Call sign used" (example `W1AW/7`), "Call sign
  of station location used", "Call signs of operators"; then "State or
  Territory", "County", "Grid Square", "CQ Zone", "ITU Zone", with the note
  "The location of your station (county, grid, zones, etc) will be included
  in every QSO line of your ADIF log file."
- On the air: "Calling 'CQ WAS-250' is a great way to draw attention."
- Bands: "Activity is encouraged on as many bands (including WARC band) from
  2200 Meters LF through all of HF; all of VHF/UHF/SHF, all of the Microwave
  bands and via Light (excluding 60 Meters)".
- Week: "beginning midweek on a Wednesday at 0000 UTC and running through
  the following Tuesday at 2359 UTC".

The guidelines say nothing about self-spotting, about which call to use on a
cluster, or about duplicate contacts.

## 3. ARRL America250 WAS, W1AW/portable endorsement (the states list)

Fetched 2026-12-23. What `Resources/Data/was250.json` and the sidebar's W1AW
STATES section rest on.

- **Award page**, `https://www.arrl.org/america250-was`; the sentences relied
  on are in `was250_award_2026-12-23.txt`. The endorsement is "Contacting
  W1AW/Portable stations in all 50 States." Contacts are made "during 2026",
  on any band "(except 60 Meters)".
- **State schedule**, `America250-WAS-State-Schedule.pdf` linked from that page
  (PDF dated 2026-12-22, SHA-256
  `c9605b8c9cda9d4d3b2a8f75b277c5ab7bffa28e706ffb3f539d764455fa4fc4`). Its state
  and callsign columns are in `was250_schedule_2026-12-22.tsv`. The PDF also
  prints the coordinators' e-mail addresses and phone numbers; those were left
  out on purpose. All fifty states are listed for 0000 UTC December 23 through
  2359 UTC December 31, 2026.
- **How a call is read.** That schedule's calls name their state, except
  `W1AW/6`, `W1AW/KL7` and `W1AW/KH6`, which are listed for one state each.
  Earlier in 2026 stations signed the district alone, so the logged State
  answers, and only if it is a state of that district by the same schedule.

Two readings are this app's own. W1AW at headquarters, with no suffix, is not
counted for Connecticut, because the endorsement says portable stations. A
`W1AW/1` contact whose State was filled in from the callbook reads as
Connecticut, W1AW's own address, and the app cannot tell that from a typed CT.

## 4. ARRL WAS rules (why the app never answers by itself)

*ARRL WAS Rules*, November 2022,
`https://www.arrl.org/files/file/Awards/WAS_Rules_Nov_2022.pdf`, fetched
2026-12-29 (SHA-256
`7aba3032d52a0f9baef09306e6c926b95f0e76c95a3ccc243e0b9bfa8d466f8c`). Rule 3:
"Each claimed contact must include contemporaneous direct initiation by the
operator on both sides of the contact."

So a needed W1AW station heard on FT8 is put in front of the operator, and
answered only on the operator's own press. That the America250 award follows
rule 3 is this app's reading; its own page does not mention automation.

## Open questions

1. **One ADIF file, or one per band and mode?** The guidelines speak of "Your
   individual band/mode ADIF-formatted log files" of each station. Whether
   ARRL's upload utility accepts one file covering several bands and modes is
   not stated; the utility itself was not exercised (its link "should not be
   shared with anyone who doesn't need it"). The app writes one file. The
   operator's state coordinator can say.
2. **"Call sign of station location used"** is typed into ARRL's form at
   upload. The app does not record it. If it is ever wanted in the file,
   `OWNER_CALLSIGN` is ADIF's field for it.
3. **Is the w1sye.org copy current?** The file name carries "-002"; ARRL's
   own page links a schedule and an announcement but this session did not
   find the guidelines on arrl.org directly. Re-fetch from the coordinator
   before relying on a detail that matters.
