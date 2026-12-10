# RTTY contest message practice (banked)

Fetched 2026-12-10. This file is the authority for the RTTY message defaults
(`MessageSets.rttyDefaults`, `Sources/Core/Models/MessageSets.swift`) and the
strings pinned in `Tests/Core/RTTYMessageSetTests.swift`. Messages are quoted
exactly as the slides print them; the macros in them are the source program's
(WriteLog), not this app's.

## Sources

| Source | URL | Fetched | How read |
| --- | --- | --- | --- |
| Ed Muns, W0YK / P49X, "Tips to Improve Your RTTY Contest Performance", Contest University, 15 May 2025 (49 slides) | https://contestuniversity.com/wp-content/uploads/2025/05/Pg-32.-Tips-to-Improve-Your-RTTY-Contest-Performance-W0YK.pdf | 2026-12-10 | **On the page**: slides 1–30 read as rendered slide images. Slides 31–49 (call sign queueing, decoders, multiple streams — the deck's agenda, slide 3) were not read. |
| rttycontesting.com, "WriteLog RTTY Messages" (linked from slide 23) | https://www.rttycontesting.com/tutorials/messages/ | 2026-12-10 | Through a summarising fetcher only — corroboration, not authority. |
| rttycontesting.com, "ARRL RTTY Roundup Messages" | https://www.rttycontesting.com/tutorials/messages-arrlru/ | 2026-12-10 | Through a summarising fetcher only — corroboration, not authority. |

The design (`docs/superpowers/specs/2026-12-09-rtty-built-in-modem-design.md`,
Sources) names W0YK's CTU 2025 and 2018 decks. The 2018 deck ("Pursuing RTTY
Contesting to the Limit") was not re-read for this file: every message form
used below is on the 2025 deck's pages.

## W0YK, CTU 2025 — what the slides say

**Slide 22, "Messages — basic sequence"** (NW6P running, AA5AU S&P; "[call]
optional"):

    RU NW6P NW6P CQ
    AA5AU AA5AU
    AA5AU 599 CA CA
    [NW6P] TU 599 LA LA
    [AA5AU] TU NW6P CQ

**Slide 23, "Messages — ARRL RTTY RoundUp"** — the bullets, verbatim: "Short,
as with CW/SSB", "No extraneous info", "599, not 5NN (or, ENN)", "Serial
number twice", "Space (not hyphen)", "Omit 'DE'", "RTTY chars (%R, %E)",
"Modular". The slide shows two of his own WriteLog key sets (P49X):

| Key | First set | Key | Second set |
| --- | --- | --- | --- |
| F02 | `%RRU P49X P49X CQ %O%E` | GRAVE | `%RCQ RU P49X P49X P49X CQ %O%E` |
| F03 | `DE P49X %E` | F03 | `QSL LOTW OR W0YK %E` |
| QUARE | `P49X %E` | F04 | `%R%C %E` |
| F05 | `%R%C 599 %N %N %E` | QUARE | `%RTU 599 %N %N %L%E` |
| F06 | `%RTU P49X CQ %O%E` | SLASH | `%RKB P49X CQ %L%O%E` |
| F07 | `%RQRV %ZR.1 %E` | F07 | `%RQRV %ZS.1 %E` |
| COLON | `%R%C TU, NOW %L%E` | F08 | `%R%C KB, NOW%L` |
| F09 | `%RAGN %E` | F09 | `%RQRZ %E` |
| F10 | `%RNR? %E` | F10 | `%RQTH? %E` |
| F11 | `%R%N %E` | F11 | `%RCALL? %E` |

(`%C` is the other station's call and `%N` the serial number — P49X is a DX
station in the Roundup, so his exchange is a number.)

**Slide 24, "Messages — formatting"**, labels the parts of `%RRU P49X P49X CQ
%O%E`: `%R` is "CR/LF", `%O` "Clear RIT", `%E` "Receive". The message text
starts after a new line and ends with a space before the end-of-transmission
macro.

**Slide 20, UOS**: "Should Space or Hyphen delimit exchange elements?"
(`599 1234 1234 or 599-1234-1234`); recommendation: "Turn on both RX & TX UOS
and use Space delimiters".

**Slide 26, "RTTY Considerations"**: "serial number repeat"; "RTTY established
practice — 'CQ' at end of CQ message".

**Slide 27** (a receive-screen example): `WPX P49X P49X CQ` — the contest's
word leads the CQ in other contests too.

## rttycontesting.com — corroboration (summarised fetch)

Generic CQ `%RCQ YOURCALL YOURCALL CQ %E`, with the note that the first "CQ"
"can be replaced with something like 'RU'"; "Always put the 'CQ' at the end
of the message followed by a space". Run exchange `%R%C 599 LA LA %E`, "Always
only send RST once", DX sends the serial number in place of the state.
Confirmation `%RTU YOURCALL CQ %E` — "Always send 'TU' as the first thing in
your confirmation message". Answering a CQ: `%RYOURCALL YOURCALL %E`. S&P
exchange `%R599 LA LA %E` ("There is no reason to send the callsign of the
station you are working"). No "DE", no "K"/"BK"; every message ends with a
space.

## What the app uses

Stored without framing: the new line before a message and the space after it
are the sender's (design, "### Messages"), so the defaults carry neither.
`<word>` is the contest's CQ word (`cqLabel`, `RU` for the Roundup) or `CQ`
where it has none; `<exch>` is what the station's side sends apart from the
report — `{EXCH}` (state/province) for W/VE, `{SERIAL}` for DX in the Roundup.

| Key | Run | From | S&P | From |
| --- | --- | --- | --- | --- |
| F1 | `<word> {MYCALL} {MYCALL} CQ` | s.22 `RU NW6P NW6P CQ`, s.23 F02 | `{MYCALL} {MYCALL}` | s.22 `AA5AU AA5AU` |
| F2 | `{CALL} {RST} <exch> <exch>` | s.22 `AA5AU 599 CA CA`, s.23 F05 | `TU {RST} <exch> <exch>` | s.22 `TU 599 LA LA`, s.23 QUARE (second set) |
| F3 | `TU {MYCALL} CQ` | s.23 F06, s.22 (call optional) | `<exch> <exch>` | **the app's own.** The repeat on request is s.23 F11 `%R%N %E`, which sends it once; sending it twice is this app's reading of s.23 "Serial number twice" (rttycontesting's repeat, `LA LA`, is twice too — corroboration only) |
| F4 | `{MYCALL}` | s.23 QUARE `P49X %E` | `{MYCALL}` | the same |
| F5 | `AGN` | s.23 F09 | `AGN` | the same |
| F6 | `CALL?` | s.23 F11 (second set) | — | |
| F7 | `QRZ` | s.23 F09 (second set) | — | |
| F8 | — | | — | |

`{RST}` expands to `599` on a digital mode and is never cut there.

What is **the app's own**, not the source's (labelled so in the README and in
`MessageSets.rttyDefaults`):

- **A multi-element exchange repeated as a group.** Where an exchange has more
  than one element besides the report, the group is repeated as a whole. The
  source shows only one-element exchanges.
- **S&P F3 sends the exchange twice** (the F3 row above).
- **The leading `CQ` where a contest has no word of its own** — `CQ {MYCALL}
  {MYCALL} CQ`. Derived: the deck's second-set GRAVE key (s.23, `CQ RU P49X
  P49X P49X CQ`) leads with `CQ`, and s.26 puts "'CQ' at end of CQ message";
  the exact form is on no slide read (rttycontesting's generic CQ has it —
  corroboration only).
- **The special-event CQ.** The special-event contest's word is `{EVENT}`, the
  log's event name, so its CQ is `{EVENT} {MYCALL} {MYCALL} CQ`; with no
  event name the macro takes its gap with it and the CQ is `{MYCALL} {MYCALL}
  CQ`, with no leading word at all (pinned by
  `RTTYMessageSetTests.testTheSpecialEventCQAsBuilt`).
