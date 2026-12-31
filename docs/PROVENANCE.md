# Data provenance

Every rule, county list, band list, date and CAT byte in this app traces to a
named official source with a fetch date — [Article 1 of the
constitution](CONSTITUTION.md). This file is that audit trail: what was read,
when, which generator turned it into data, and what each generator asserts.

Per-party behaviour and known limitations are in [PARTIES.md](PARTIES.md).

- QRP Labs QMX+ / QMX CAT: the **QMX CAT programming manual, firmware
  1_04_004** (qrp-labs.com/images/qmx/manuals/cat_1_04_004.pdf,
  `Last-Modified` Thu 23 Jul 2026 19:53:36 GMT, fetched 2026-08-09), banked
  verbatim as [`qmx_cat_1_04_004.txt`](research/qmx_cat_1_04_004.txt) because
  qrp-labs.com stamps the firmware revision into the URL and replaces it each
  release. Its own revision history dates this one "1_04_004 23-Jul-2026"
  while every page footer still reads 1_04_003; the title page and the history
  agree, so 1_04_004 is what `QRPLabsQMXDriver` cites. `IF`, `FA`, `MD`, `KY`,
  `AI`, `RX` and the 80-character `KY` buffer arithmetic all come from it.
  Two values it does *not* print come from named sources it names itself:
  `KS`'s three-digit field width from the **Kenwood TS-480 PC control
  reference** (kenwood.com/i/products/info/amateur/ts_480/pdf/ts_480_pc.pdf,
  `KSP1P1P1;`, 010–060 WPM), which the CAT manual links and declares itself a
  subset of; and the keying, port and baud behaviour from the **QMX operating
  manual, firmware 1_04_004** (same fetch date), banked as the five passages
  the code cites in
  [`qmx_operation_1_04_004_excerpts.txt`](research/qmx_operation_1_04_004_excerpts.txt)
  — "Key from USB DTR" (why `supportsDirectKeying` is true), "PTT from DTR"
  (why the README tells you to leave the PTT line off), the AUX-jack baud list,
  and the statement that baud "is irrelevant to the USB Virtual COM Port".
  Nothing here traces to hamlib, N1MM, or a forum post. The same manual is why
  the driver sends no `KY` at all: "Keying via the DTR signal works in
  straight-key mode independently of the main keyer", so a QMX has key lines
  and is keyed directly and only directly ([Article 11](CONSTITUTION.md)). It
  is also why the README's setup note is emphatic — the CW menu's
  "Key from USB DTR" lists "None (default)", so an out-of-the-box QMX will not
  key until the operator changes it.

- Elecraft K3S / K3 / KX3 / KX2 CAT: the **Programmer's Reference, Rev. G5,
  Feb. 20, 2019** (ftp.elecraft.com/KX2/Manuals Downloads/K3S&K3&KX3&KX2 Pgmrs
  Ref, G5.pdf, `Last-Modified` Mon 08 Sep 2025 21:52:03 GMT, fetched
  2026-08-09), banked verbatim as
  [`k3_programmers_reference_g5.txt`](research/k3_programmers_reference_g5.txt).
  G5 is what elecraft.com's Programmer's Reference Manuals page currently
  links; the archived **Rev. F2, July 24, 2015** that `ElecraftK3Driver` also
  cites is unchanged for every command the driver speaks. `IF`, `FA`, `MD`,
  `KS` and `AI` come from it. Two facts here decide behaviour elsewhere:
  `KS`'s field is "008-050 (8-50 WPM)", which is exactly the app's clamp; and
  the `KY` entry is the authority for CW speed being changeable mid-message —
  "If * is a W (for "wait"), processing of any following host commands will be
  delayed until the current message has been sent. This is useful when a KY
  command is followed by other commands that may have side-effects, e.g., KS
  (keyer speed)." The blank form the driver used therefore let a following
  `KS` land on a message already sending, and `KYW` is documented as the way
  to *opt out* of that. The app no longer sends `KY` to a K3 at all
  ([Article 11](CONSTITUTION.md)), but that sentence is why the constitution
  forbids any future driver adopting a deferred-side-effect form.

- FlexRadio 6000/8000 CAT: the **SmartSDR TCP/IP API** wiki in FlexRadio's own
  GitHub organisation (github.com/flexradio/smartsdr-api-docs), which
  flexradio.com/api points to, fetched 2026-08-09 as raw markdown and banked as
  [`flex_smartsdr_tcpip_api_cw.txt`](research/flex_smartsdr_tcpip_api_cw.txt) —
  the `TCPIP-cw` and `TCPIP-cwx` pages whole, because the wiki carries no
  revision number or date to cite instead. The keyer speed command is
  `cw wpm <speed>`, printed identically on both pages; every *other* verb on
  the cwx page is `cwx ...`, and WPM alone is not, which is how the driver came
  to emit a `cwx wpm` that no radio ever answered. **Explicitly partial
  ([Article 3](CONSTITUTION.md)):** the `cwx ... wpm=<n>` status format that
  `FlexRadioDriver.parseCWXSpeed` reads appears on neither page, nor on the
  wiki's `SmartSDR-Status-Responses` page, which does not mention `cwx` at all.
  That parser predates this entry and is still unverified against an official
  source — front-panel speed sync from a Flex is the one radio capability in
  this app resting on nothing banked. A second gap the same file documents and
  the driver does not yet honour: `cwx send` specifies spaces be replaced with
  `0x7F`, and `cmdSendCW` sends them literally.

- TCI (a radio reached through a TCI server — AetherSDR, ExpertSDR3): the
  protocol is **TCI Protocol 2.1**, Expert Electronics, September 2026, from
  github.com/ExpertSDR3/TCI at commit `6cbccdd7`, fetched 2026-12-03 and banked
  whole as [`tci_protocol_2_1.pdf`](research/tci_protocol_2_1.pdf) with its
  text as [`tci_protocol_2_1.txt`](research/tci_protocol_2_1.txt); its own
  notice permits the copy. WebSocket framing is RFC 6455, whose §5.7 examples
  the tests quote byte for byte. The server the driver is written against is
  **AetherSDR** (github.com/aethersdr/AetherSDR at commit `0bd3a8f373`,
  2026-12-02; 26.12.1 installed): its TCI Server page, its generated command
  list, and — for what those pages do not say — its own source. AetherSDR is
  GPL-3.0, so it is cited by path and line in
  [`tci_sources.md`](research/tci_sources.md) rather than copied. **Explicitly
  partial ([Article 3](CONSTITUTION.md)):** the spec says the server sends the
  CW speed "on connection and on every change"; AetherSDR 26.12.1 does neither,
  so `TCIRadioDriver` reads `cw_macros_speed;` once a second instead of waiting
  for a push. The spec does not say whether a speed set reaches macro text
  already sending, and gives no byte order for the audio block header (the
  driver uses little-endian, as AetherSDR's `TciAudioHeader.h` does). Phone
  messages answer the server's `TX_CHRONO` requests in the layout each one
  states — AetherSDR always asks for 2048 float32 samples in two channels at
  48 kHz (`TciIoWorker.cpp` 938–954), refuses a key with `trx:<n>,false;`
  (`TciServer.cpp` 2903–2909), does not answer one made while the radio is
  transmitting for someone else, and answers `trx:<n>,true;` without acting
  on one made while it is still transmitting for the same client (3051–3061).
  It confirms a client's own unkey with `trx:<n>,false;` once the radio is in
  receive (3011–3034, 6063–6078), so the driver holds a message asked for in
  that window until the confirmation comes rather than read it as a refusal.
  **Whether AetherSDR carries that audio over SmartLink is untried**.
  Receive audio for the built-in RTTY modem (2026-12-15) is the banked
  document alone: `AUDIO_SAMPLERATE` and `AUDIO_START`/`AUDIO_STOP` (4.3), the
  `RX_AUDIO_STREAM` block and its layout (3.4), and 3.4's rule that in
  DIGL/DIGU a two-channel stream is complex and a one-channel stream real.
  **Explicitly partial:** the document does not say whether the first channel
  of that complex stream is the audio — the driver takes it — nor what a
  second `AUDIO_START` on a running stream does, and AetherSDR's receive-audio
  code (which receiver number it stamps on a block) was not read; see
  [`tci_sources.md`](research/tci_sources.md), *Receive audio*. Ending the
  stream with words after 50 blocks for another receiver and none for the
  followed one is the driver's own rule, not the document's. The mode
  word `RTTY` selects `digl`, the document's own name, and the mark is
  stated as 2125 Hz below the reported dial there (2026-12-15). That is the
  app's own tones, from the design, not a claim of the document's. The
  document has `DIGL_OFFSET` (4.2, 0–4 kHz) and **does not say whether a
  non-zero offset moves the reported frequency**, so the driver reads it once
  at `ready` (4.2's read form, `DIGL_OFFSET;`) and states the relation only
  until an answer arrives, or with 0 — an open question, as is where the
  mark is in a server's own `rtty` mode (no relation stated there). **Both
  are answered for AetherSDR, from its source (read 2026-12-15, after the
  first trial on the air showed `digl_offset:2210;` and no pane):** its
  `rtty` is the FlexRadio's RTTY mode, its `vfo` is the slice's frequency
  with nothing added, and its `digl_offset` is the slice's own setting. So
  for a server that names itself `device:AetherSDR;` the mode word `RTTY`
  selects `rtty`, the frequency reported there is the mark, and a DIGL offset
  withholds nothing. `verified: partial`: TCI cannot read the radio's
  `rtty_mark` / `rtty_shift`, so the driver takes the radio's defaults (2125,
  170) where the direct driver reads them. AetherSDR does not convert the spec's `^ ~ *`
  replacements back, so the driver removes `: , ;` from CW text rather than
  replacing them. **Nothing was captured from a running server or tried on the
  air** when this was written: the initial-state fixture is constructed from
  the cited source lines.
- TCI voice modes (2026-12-17, for the recordings gate): the names are TCI
  2.1's `MODULATION` / `MODULATIONS_LIST` examples (`AM`, `LSB`, `USB`, `FM`,
  `NFM`) and AetherSDR's `modulations_list:usb,lsb,cw,cwr,am,sam,dsb,fm,nfm,digu,digl,rtty;`
  (`TciProtocol.cpp` 397, [`tci_sources.md`](research/tci_sources.md)).
  `usb`, `lsb`, `am`, `fm`, `nfm` and `sam` are voice modes — `sam` as AM,
  read as the same radio's "Synchronous Amplitude Modulation"
  ([`flex_smartsdr_supported_modes.txt`](research/flex_smartsdr_supported_modes.txt)),
  so the direct Flex connection and TCI agree. `dsb` has no banked meaning
  and `wfm` no banked source: both pass through, and are refused.

- skeeter (NJQRP Skeeter Hunt): rules from W2LJ's blog page
  (w2lj.blogspot.com/p/njqrp-skeeter-hunt.html, the current 15th-Annual/2026
  edition), fetched 2026-08-04 and banked as
  [`skeeter_rules_2026.txt`](research/skeeter_rules_2026.txt); the qsl.net
  "Official NJQRP Skeeter Hunt Webpage" still carried the 2025 edition the
  same day ([`skeeter_qslnet_page_2025.txt`](research/skeeter_qslnet_page_2025.txt)),
  every rule identical but the date. The **score formula is nowhere printed**
  and its authority is the sponsor's own 2025 final scoreboard
  ([`skeeter_scoreboard_2025.csv`](research/skeeter_scoreboard_2025.csv)):
  [`gen_skeeter.py`](research/gen_skeeter.py) re-derives
  (3·Skeeter + 2·QRP + 1·QRO) × S/P/Cs × class + bonus and asserts it exact
  on all 112 scored rows, plus named rows including KE5CW's own. The 2026
  roster sheet (banked as
  [`skeeter_roster_2026.csv`](research/skeeter_roster_2026.csv), 187 numbers
  at fetch) is **live and its document id changes each season**, so the app
  discovers it from the blog page at use time. The WA7BNM registry has no
  Cabrillo name and the sponsor accepts no log files — `SKEETER-HUNT` is
  this app's own header. Research write-up:
  [`skeeter_rules.md`](research/skeeter_rules.md).

- fobb (ARS Flight of the Bumblebees): rules from the sponsor's own page
  (ars-qrp.com/FOBB/FOBB.html), fetched 2026-08-10 and banked as
  [`fobb_rules_2026.txt`](research/fobb_rules_2026.txt). One page carries
  both annual runnings; at fetch it was headed for the Fall event
  ("Sunday, September 20, 2026"), and its only revision marker is a
  "Last Updated : 27JUL26" footer — it is edited in place, so **re-check
  before each running**. Its HTML `<title>` still reads 2024: never take a
  date from it. The **July running's printed date** comes from the Internet
  Archive's capture of the same URL three days before that event (snapshot
  20260723202047, "Sunday, July 26, 2026"), banked as
  [`fobb_rules_2026_july_wayback.txt`](research/fobb_rules_2026_july_wayback.txt);
  every rule is identical between the two captures. The score formula **is**
  printed, and is additionally corroborated by the results venue the rules
  designate by name: all 90 rows of the July 2026 claimed scores at
  3830scores.com (`editionscores.php?arg=RvJxJizV77DLxU`, fetched
  2026-08-10, banked as
  [`fobb_3830_claimed_2026-07.csv`](research/fobb_3830_claimed_2026-07.csv))
  satisfy Contacts × Bumblebees × 3 exactly, and
  [`gen_fobb.py`](research/gen_fobb.py) re-verifies them. The Bumblebee
  roster is the sponsor's self-serve report at a **stable** URL
  (ars-qrp.com/FOBB/Process_Get_All_By_Number.php, fetched 2026-08-10,
  banked as [`fobb_roster_page_2026-07.html`](research/fobb_roster_page_2026-07.html)
  and [`fobb_roster_2026-07.csv`](research/fobb_roster_2026-07.csv) — 234
  numbers, of which 233 carry a callsign), so no discovery hop is needed;
  numbers are reissued per event. The WA7BNM registry has no Cabrillo name
  (checked 2026-08-10) and the sponsor accepts no log files at all —
  `ARS-FOBB` is this app's own header. Research write-up:
  [`fobb_rules.md`](research/fobb_rules.md).
- sst (K1USN Slow Speed Test): rules, FAQ and 3830 guide from the K1USN
  Radio Club's own published documents, embedded in k1usn.com/sst_rules.html,
  sst_faq.html and sst_3830scores.html; fetched 2026-12-07 and banked as
  [`sst_rules_2026.txt`](research/sst_rules_2026.txt),
  [`sst_faq_2026.txt`](research/sst_faq_2026.txt) and
  [`sst_3830_guide_2026.txt`](research/sst_3830_guide_2026.txt), with the
  SST page itself ([`sst_page_2026.txt`](research/sst_page_2026.txt)). Two
  facts exist only as images inside those documents and are banked as
  images: the sample log that shows multipliers counting per band
  ([`sst_sample_log_2026.png`](research/sst_sample_log_2026.png)) and the
  14-row province table
  ([`sst_provinces_table_2026.png`](research/sst_provinces_table_2026.png));
  [`gen_sst.py`](research/gen_sst.py) carries both as transcriptions, tied
  to the surrounding text by assertion, and replays the sample log to the
  sponsor's 7 + 3 multipliers and 120 points. The schedule is the sponsor's
  standing formula, not a list of dates. Cabrillo name `K1USNSST` from the
  WA7BNM registry
  ([`weekly_tests_cabnames_2026.txt`](research/weekly_tests_cabnames_2026.txt),
  fetched 2026-12-07) — the sponsor takes no logs. N1MM Logger+'s notes on
  the sponsor's contest file are banked as behaviour reference only
  ([`n1mm_weekly_tests_2026.txt`](research/n1mm_weekly_tests_2026.txt)); its
  call history file `K1USNSST-067.txt` (listed 2026-10-27) declares
  `# K1USNSST` and was read to see what Alaska, Hawaii and Newfoundland
  stations actually send. Research write-up:
  [`sst_rules.md`](research/sst_rules.md).
- mst (ICWC Medium Speed Test): rules from the International CW Council's
  own page, internationalcwcouncil.org/mst-contest/ (page timestamp
  2024-01-10); fetched 2026-12-07 and banked as
  [`mst_rules_2026.txt`](research/mst_rules_2026.txt).
  [`gen_mst.py`](research/gen_mst.py) asserts every rule sentence against
  it, including that the exchange sentence is followed directly by
  "Scoring:" — there is no location or report to miss. The schedule is the
  sponsor's standing formula, not a list of dates. Cabrillo name `ICWC-MST`
  from the WA7BNM registry
  ([`weekly_tests_cabnames_2026.txt`](research/weekly_tests_cabnames_2026.txt))
  — the sponsor takes no logs — and the registry's own page for the contest
  ([`mst_wa7bnm_2026.txt`](research/mst_wa7bnm_2026.txt), contest 720,
  fetched 2026-12-07) is banked as a second reading of the exchange order
  ("Name + QSO No.") and the multiplier ("Each call once"). N1MM Logger+'s
  note on the sponsor's contest file is behaviour reference only
  ([`n1mm_weekly_tests_2026.txt`](research/n1mm_weekly_tests_2026.txt)).
  No call history file of its own: the N1MM listing carried
  `ICWC-MST-055.txt` on 2026-07-27 and none on 2026-12-07 (searched live
  for ICWC, MST and Medium; the old pages answer 404). At KE5CW's request
  the contest borrows the CWT's `CWOPS` file for its Name column only —
  hint data, never rule authority. Research write-up:
  [`mst_rules.md`](research/mst_rules.md).
- cwt (CWops Test): rules from The CW Operators Club's own page,
  cwops.org/cwops-tests/ (no revision marker; it carries the "2026 CWops
  Test (CWT) Schedule" table); fetched 2026-12-07 and banked as
  [`cwt_rules_2026.txt`](research/cwt_rules_2026.txt). The sponsor's 2026
  calendar file, linked from that page (`CWOPSCWT2026.ics`), is banked as
  [`cwt_calendar_2026.ics`](research/cwt_calendar_2026.ics).
  [`gen_cwt.py`](research/gen_cwt.py) asserts every rule sentence, rebuilds
  the schedule table from the weekly formula and compares it cell by cell
  — one cell differs, May week 1, printed "7-8" for 6–7, asserted as the
  only difference — and checks the calendar file is four weekly events with
  no exception dates. The schedule shipped is the sponsor's standing
  formula, not a list of dates. Cabrillo name `CW-OPS` from the WA7BNM
  registry
  ([`weekly_tests_cabnames_2026.txt`](research/weekly_tests_cabnames_2026.txt),
  contest 498) — the sponsor takes no logs. N1MM Logger+'s notes on its
  CWOPS log type are behaviour reference only
  ([`n1mm_weekly_tests_2026.txt`](research/n1mm_weekly_tests_2026.txt)):
  the single "Nr or S/P/C" field is its shape. Call history: the N1MM
  listing's `CWOPS_4047.txt` (listed 2026-12-04), downloaded and verified
  to declare `# CWOPS` by `gen_callhistory.py`; the file itself is not
  bundled — the app fetches the current one. Research write-up:
  [`cwt_rules.md`](research/cwt_rules.md).
- wrt (Weekly RTTY Test): rules from the organizers' own page (N3QE and
  WV4P), "WRT, the Weekly RTTY Test", radiosport.world/wrt.html (no
  revision marker; HTTP Last-Modified Thu, 04 Sep 2025 19:53:09 GMT),
  fetched 2026-12-10 and banked as
  [`wrt_rules_2026.txt`](research/wrt_rules_2026.txt).
  [`gen_wrt.py`](research/gen_wrt.py) asserts every rule sentence against
  it, and asserts the page's silences the notes rely on — no dupe rule, no
  province, no high power, no 160 m. The schedule is the sponsor's standing
  formula ("Held every Thursday night, 0145-0215Z (Friday UTC)"), not a list
  of dates. The organizers' own N1MM module, `WRT.udc` (revision 1.0.2,
  2024-01-04, linked from the page), is banked as
  [`wrt_udc_2024.txt`](research/wrt_udc_2024.txt) with the author's e-mail
  address left out, and N1MM's documentation of its keys as
  [`n1mm_udc_editor_2026.txt`](research/n1mm_udc_editor_2026.txt) —
  behaviour reference only, read for the dupe rule the page leaves unsaid
  (`DupeType =2`, once per band), which the party records as an inference.
  Cabrillo name `WRT` from the WA7BNM registry, contest 753
  ([`wrt_wa7bnm_2026.txt`](research/wrt_wa7bnm_2026.txt), fetched
  2026-12-10) — the sponsor takes no logs. Call history: the N1MM
  listing's `WRT-075.txt` (listed 2026-10-29), downloaded and verified to
  declare `# WRT` by `gen_callhistory.py`; not bundled — the app fetches
  the current one. Research write-up: [`wrt_rules.md`](research/wrt_rules.md).
- arrl10m (ARRL 10-Meter Contest): rules from ARRL's own document, "ARRL
  10-Meter Contest Rules", Version 2.0 (arrl.org, linked from
  arrl.org/10-meter; HTTP Last-Modified 24 Jul 2026), fetched 2026-12-07 and
  banked as [`arrl10m_rules_v2.0.pdf`](research/arrl10m_rules_v2.0.pdf) with
  its text in [`arrl10m_rules_2026.txt`](research/arrl10m_rules_2026.txt). It
  supersedes the Version 1.3b still served at
  contests.arrl.org/ContestRules/10M-Rules.pdf; no scoring, exchange,
  multiplier, operating-time or category sentence differs. States, provinces
  and Mexican states are ARRL's Contest Multipliers List
  (contests.arrl.org/contestmultipliers.php, "Version: 1.2.0, Revised: May
  12, 2023", fetched 2026-12-07,
  [`arrl10m_multipliers_2026.txt`](research/arrl10m_multipliers_2026.txt)),
  **generated** by [`gen_arrl10m.py`](research/gen_arrl10m.py) with hard
  counts: 51 states with DC, 14 provinces and territories, 32 Mexican
  states. Dates: the rules' formula, the contest portal and ARRL's calendar
  agree. Cabrillo name `ARRL-10` and the `LOCATION:` rule from WWROF's
  Cabrillo header specification, which the rules designate
  ([`cabrillo_v3_header_spec.txt`](research/cabrillo_v3_header_spec.txt)),
  and from a log the sponsor publishes. That US, Canadian, Mexican, Alaskan
  and Hawaiian stations are never DXCC entities is read from ARRL's 2025
  results by [`arrl10m_results_probe.py`](research/arrl10m_results_probe.py),
  not from a rule sentence — recorded as a rule inference. DXCC entities are
  found through the bundled `cty.dat`. Research write-up:
  [`arrl10m_rules.md`](research/arrl10m_rules.md).
- arrlrtty (ARRL RTTY Roundup): rules from ARRL's own document, "ARRL RTTY
  Roundup Contest Rules", Version 3.0b
  (contests.arrl.org/ContestRules/RTTY-RU-Rules.pdf, linked from
  arrl.org/rtty-roundup; HTTP Last-Modified 22 Aug 2024, 996091 bytes,
  sha256 87c9f0032e6ce502b4ae94d47b397a9a34c49a3eafdb5a50fc226694696fe1ce),
  with that page's off-time paragraphs, the contest portal, ARRL's contest
  calendar, the upload form and ARRL's Contest Multipliers List ("Version:
  1.2.0, Revised: May 12, 2023"), all fetched 2026-12-09 and banked as
  text — no PDF — in
  [`arrlrtty_rules_2027.txt`](research/arrlrtty_rules_2027.txt). States
  and provinces are **generated** by
  [`gen_arrlrtty.py`](research/gen_arrlrtty.py) with hard counts (48 states
  and DC, the list's 51 less Alaska and Hawaii; 14 provinces and
  territories), asserted equal to the same list banked for the DX contest;
  the generator asserts every quoted sentence. Dates: the rules' formula,
  the portal and the calendar agree. Cabrillo name `ARRL-RTTY` from four
  2026 logs the sponsor publishes (K0AD, DL1QW, KL7AC, KH6ZM, banked in
  block 7) and WA7BNM's registry
  ([`cabrillo_v3_spec_2025.txt`](research/cabrillo_v3_spec_2025.txt));
  WWROF's specification names none. That only the two longest breaks are
  off time is the sponsor's RTTY Roundup page, not the rules PDF. DXCC
  entities are found through the bundled `cty.dat`. No call history file
  is mapped: `ARRLRTTY_2027-002.txt` is on the N1MM listing (listed
  2026-01-07), not yet read or banked. Research write-up:
  [`arrlrtty_rules.md`](research/arrlrtty_rules.md).
- cqwpxrtty (CQ WPX RTTY Contest): rules, dates, log format and contest name
  from the sponsor's own site (cqwpxrtty.com, `/rules.htm`, `/cabrillo.htm`
  and `/logs.htm`), all fetched 2026-12-22 and banked as text with each
  page's sha256 in
  [`cqwpxrtty_rules_2027.txt`](research/cqwpxrtty_rules_2027.txt). **The rules
  page still carried the 2026 edition on that date**; the 2027 dates are the
  home page's, and the generator checks its formula ("second full weekend of
  February") against all four years the sponsor prints. The generator,
  [`gen_cqwpxrtty.py`](research/gen_cqwpxrtty.py), asserts every quoted
  sentence, and that the prefix rule is word for word the one
  `WPXPrefix.swift` was written from
  ([`cqwpx_rules_2026.txt`](research/cqwpx_rules_2026.txt)). Countries and
  continents are found through the bundled `cty.dat`. No token list and no
  call history file. Research write-up:
  [`cqwpxrtty_rules.md`](research/cqwpxrtty_rules.md).
- tspota (Texas State Parks on the Air): rules, dates, FAQ and park directory
  from the sponsor's own site (tspota.org, Lake Area Amateur Radio Klub), all
  fetched 2026-12-22 Texas time and banked as text with each page's sha256 in
  [`tspota_rules_2027.txt`](research/tspota_rules_2027.txt) and
  [`tspota_parks.tsv`](research/tspota_parks.tsv). **The rules document is dated
  2025-04-24 and prints the 2026 weekend**; the 2027 dates are the home page's,
  and the generator checks the about page's formula against both years. The
  generator, [`gen_tspota.py`](research/gen_tspota.py), asserts every quoted
  sentence and exactly 80 parks. The ten contacts that activate a park are
  POTA's rule ([`pota/SOURCES.md`](research/pota/SOURCES.md)), which TSPOTA
  adopts without printing. Research write-up:
  [`tspota_rules.md`](research/tspota_rules.md).
- wfd (Winter Field Day): rules from the Winter Field Day Association's own
  page (winterfieldday.org/sop.php) and the rules PDF it links
  (`2027-rules-v3.pdf`, cover "Version 3, 04 OCT 2026", Last-Modified
  2026-10-04), both fetched 2026-12-07 and banked as
  [`wfd_rules_2027.txt`](research/wfd_rules_2027.txt) and
  [`wfd_rules_2027.pdf`](research/wfd_rules_2027.pdf); the two carry the
  same rules text word for word. [`gen_wfd.py`](research/gen_wfd.py)
  asserts every quoted sentence against the banked text; the section list
  is the bundled ARRL/RAC list, with `MX` and `DX` beside it. The Cabrillo
  shape — `CONTEST: WFD`, the
  `X-EXCHANGE:` header line and `END-OF-LOG: ` with its trailing space — is
  the sponsor's own example log. Research write-up:
  [`wfd_rules.md`](research/wfd_rules.md).
- arrldxcw and arrldxssb (ARRL International DX Contest, CW and Phone): one
  rules document governs both — "ARRL International DX Contest Rules",
  Version 2.0 (contests.arrl.org/ContestRules/DX-Rules.pdf, HTTP
  Last-Modified 3 March 2025), fetched 2026-08-17 and re-fetched
  byte-identical on 2026-12-07, banked in
  [`arrldx_rules_2026.txt`](research/arrldx_rules_2026.txt). The 2027 dates
  are the sponsor's contest pages and calendar, and the states and
  provinces ARRL's Contest Multipliers List ("Revised: May 12, 2023"), all
  fetched 2026-12-07 and banked in
  [`arrldx_rules_2027.txt`](research/arrldx_rules_2027.txt). Both files are **generated** from one template by
  [`gen_arrldx.py`](research/gen_arrldx.py), which asserts every quoted
  sentence and the list counts, and differ in mode, name, dates and Cabrillo
  name only (`ARRL-DX-CW`, `ARRL-DX-SSB`, from WWROF's Cabrillo header
  specification). DXCC entities are found through the bundled `cty.dat`,
  each record resolved to its DXCC entity. Research write-up:
  [`arrldx_rules.md`](research/arrldx_rules.md).
- arrlfd (ARRL Field Day): rules from ARRL's own document, "ARRL Field Day
  2026 Rules", footer "Revised 4/2026"
  (contests.arrl.org/ContestRules/Field-Day-Rules.pdf, Last-Modified
  2026-06-11), fetched 2026-12-07 — the same bytes as the copy fetched
  2026-08-17 with the FAQ, the Field Day packet, the summary sheet and the
  web-app entry form (field-day.arrl.org/fdentry.php, "Version: 1.18.3,
  Revised: July 6, 2025"). The 2027 date is ARRL's contest calendar
  ("Version: 1.5.2, Revised: July 9, 2025"), fetched 2026-12-07; **the 2027
  rules are not published**, so the file is the 2026 edition on the 2027
  date and says so. Banked as
  [`arrlfd_rules_2027.txt`](research/arrlfd_rules_2027.txt);
  [`gen_arrlfd.py`](research/gen_arrlfd.py) asserts every quoted sentence
  and the bonus table. Research write-up:
  [`arrlfd_rules.md`](research/arrlfd_rules.md).
- arrlsscw and arrlssssb (ARRL November Sweepstakes, CW and Phone): one
  rules text governs both — "ARRL November Sweepstakes Rules", Version 2.2
  (contests.arrl.org/ContestRules/SS-Rules.pdf, HTTP Last-Modified
  2026-11-05), read with ARRL's contest calendar (Version 1.5.2), the W/VE
  section list (Version 1.2.0, May 12, 2023), the 2026 Sweepstakes package
  and the Sweepstakes templates on ARRL's Cabrillo tutorial page; all
  fetched 2026-12-07 and banked in
  [`arrlss_rules_2027.txt`](research/arrlss_rules_2027.txt). Version 2.2
  changed no scoring, exchange, dupe or operating-time rule from Version
  2.1 (the earlier banked text,
  [`arrlss_rules_2026.txt`](research/arrlss_rules_2026.txt)): paper logs
  ended and the category list was reworded. The Cabrillo line — each call
  once, with the sent call standing as the exchange's callsign — is the
  sponsor's template. Research write-up:
  [`arrlss_rules.md`](research/arrlss_rules.md).
- arrl160 (ARRL 160-Meter Contest): rules from ARRL's own document, "ARRL
  160-Meter Contest Rules", Version 1.2b
  (contests.arrl.org/ContestRules/160M-Rules.pdf, HTTP Last-Modified
  2024-08-22) — the edition current on 2026-12-07; ARRL had published
  nothing dated for 2027. Fetched 2026-12-07 with the contest page, the
  portal, the calendar, the Contest Multipliers List, the 2020 summary
  sheet, the upload form, the 2025 results database and two logs the
  sponsor publishes, all banked in
  [`arrl160_rules_2027.txt`](research/arrl160_rules_2027.txt);
  [`gen_arrl160.py`](research/gen_arrl160.py) asserts every quoted sentence
  against it. The December 2027 window is the rules' formula and the
  calendar's printed dates. That a DX entrant's contacts score 2 points and
  that the US and Canada are never DXCC multipliers are read from the
  summary sheet, the results and a published log — recorded as a rule
  inference. Research write-up:
  [`arrl160_rules.md`](research/arrl160_rules.md).
- Cabrillo V3 header values — the `CATEGORY-*` enumerations (including
  `CATEGORY-ASSISTED`), the `OPERATORS:` `@host` convention, and
  `GRID-LOCATOR:` — from the WWROF Cabrillo specification
  (wwrof.org/cabrillo, fetched 2026-07-28), banked in
  [`docs/research/cabrillo_v3_headers.md`](research/cabrillo_v3_headers.md)
  with KE5CW's own January 2026 NAQP CW submission (N1MM) as the reference
  log. The NAQP rule 5/6 → `CATEGORY-*` mapping (SO / SOA / M2, QRP / Low /
  check log) is recorded in
  [`docs/research/naqpcw_rules.md`](research/naqpcw_rules.md) §11; team
  competition stays out of the log by rule 14's own words.
- Call history: file format from the N1MM Logger+ documentation
  (n1mmwp.hamdocs.com/setup/call-history/, fetched 2026-07-28); the 45-party
  prefix mapping generated by
  [`docs/research/gen_callhistory.py`](research/gen_callhistory.py) from
  the full 504-file listing scraped the same day, each mapped file downloaded
  and its own `# QSOPARTY` declaration verified (whitespace-blind — Ohio's
  writes `QSO PARTY OH`). Banked inventory, per-party verification and
  mechanics in [`docs/research/n1mm_callhistory.md`](research/n1mm_callhistory.md).
  **Hint data only, never rule authority** (constitution Article 1): nothing
  from these files reaches scoring, and every value is re-parsed by the
  party's own rules before being offered. The files the ARRL contests and
  Winter Field Day read, and which column of each holds which piece of the
  exchange, are banked in
  [`docs/research/n1mm_contest_callhistory_verify.json`](research/n1mm_contest_callhistory_verify.json)
  (listing and files read in a browser 2026-12-07; no file was saved) and
  written into each contest file by its own
  generator through
  [`docs/research/contest_callhistory.py`](research/contest_callhistory.py),
  which refuses a mapping the banked record does not bear out.
- Super check partial: `MASTER.SCP` from supercheckpartial.com (HTTPS,
  `Last-Modified` verified against the file's own `# Release` stamp;
  observed 2026-08-04, release 2026.07.31, 50,021 calls). Downloaded and
  cached by the app itself — never bundled, never hand-fetched — and
  re-checked daily by HEAD. Server behavior and file shape banked in
  [`docs/research/scp_masterfile.md`](research/scp_masterfile.md).
  **Hint data only, never rule authority** (constitution Article 1):
  nothing from it reaches scoring, validation, or export.
- Sending QSOs to RUMlogNG: every element of the N1MM `contactinfo`,
  `contactreplace` and `contactdelete` packets, their order, the 10 Hz
  frequency unit, the band token, the 32-hex-character ID and the
  delete-then-replace edit sequence come from the N1MM Logger+ **"External
  UDP Messages"** page (n1mmwp.hamdocs.com/appendices/external-udp-broadcasts/,
  fetched 2026-09-07); what RUMlogNG's *QSOs received from N1MM* listener
  is comes from RUMlogNG's own documentation, version history (5.0: "Real
  time import from other loggers in N1MM format") and its author's forum
  packet (dl2rum.de, fetched 2026-09-07), which also supplies the two
  trailing elements RUMlogNG itself sends (`dxcc`, `my_gridsquare`). Banked
  with quotes in
  [`docs/research/n1mm-udp-contactinfo.md`](research/n1mm-udp-contactinfo.md).
  Two spellings on N1MM's page (`exchangel`, `ismultiplierl`) are emitted
  with the digit, on the evidence recorded there. The `app` element says
  `N1MM` because RUMlogNG 6.5.1 saves nothing else — established by
  experiment against the running app on 2026-09-07 and recorded in the same
  file, with the listener's own messages from its binary strings. No other
  logger's code was read for a byte.
- NAQP CW + SSB: rules from NCJ's own "Rules: 2027 North American QSO Party
  (CW/SSB/RTTY)" (ncjweb.com, printed NCJ Oct/Nov 2026; the same file as NAQP
  RTTY's below, compared byte for byte with the live one on 2026-12-30), the
  official paper log form whose Multiplier Check List is the country list, and
  the ARRL DXCC List (January 2026 edition) that NAQP rules 3 and 11 designate
  by name for entity definitions — those two fetched 2026-07-27. Built from the
  2026 edition until 2026-12-30. Both parties' countries
  generated by one run of
  [`docs/research/gen_naqp.py`](research/gen_naqp.py) from the committed
  checklist + ARRL texts — never hand-typed — and asserted identical.
  Cabrillo headers `NAQP-CW` / `NAQP-SSB` from the WA7BNM registry (entries
  218 and 229), the one value the sponsor does not print. **Not State QSO
  Party Challenge contests**, by the Challenge's own approved list and
  KE5CW's requirement. **No home region** (`hasHomeRegion: false`, 2026-07-28):
  rule 10 gives every North American entrant the same exchange, so setup asks
  one location question — your state, province, NA country code, or DX — and
  the export carries exactly what you entered.
- NAQP RTTY: rules from NCJ's "Rules: 2027 North American QSO Party
  (CW/SSB/RTTY)" (ncjweb.com, printed NCJ Oct/Nov 2026), fetched 2026-12-22 and
  banked as [`naqp_rules_2027.pdf`](research/naqp_rules_2027.pdf). The PDF is
  page images; its text was read by the Mac's own text recognition
  ([`ocr_pdf.swift`](research/ocr_pdf.swift)) and checked against the pages.
  Countries come from the same [`gen_naqp.py`](research/gen_naqp.py) run as CW
  and SSB. Cabrillo header `NAQP-RTTY` from the wwrof.org specification that
  rule 15 names. Call history: `NAQPRTTY.txt` (listed 2026-08-20), downloaded
  2026-12-22 and verified to declare `# NAQPRTTY` by `gen_callhistory.py`; not
  bundled. Research: [`naqprtty_rules.md`](research/naqprtty_rules.md).
- KSQP: rules + county abbreviations fetched from ksqsoparty.org (2026 rules
  PDF, official mults PDF) on 2026-07-23. County JSON generated by script
  from the official file — never hand-typed. **FT4 and FT8 are kept out of the
  regular log by name** (`excludedModes`, 2026-12-02), from miscellaneous rule
  16: "Don’t include FT4/8 contacts in your regular KSQP log." The Cabrillo
  file leaves them out, as that sentence asks (`cabrilloOmitsExcludedModes`,
  the same day). The category itself is one `cosmetic` caveat (2026-12-02),
  its detail quoting rule 16 and the ENTRIES line "Only one entry per call
  sign is allowed plus one FT4/8 entry". Re-read that day: the 2026 PDF
  (Last-Modified 2026-07-18) extracts to the banked
  [`ksqp_rules_2026.txt`](research/ksqp_rules_2026.txt) unchanged, and no
  2027 edition is posted. `gen_parties.py` cannot run (its source files were
  never committed), so `ksqp.json` is edited directly and the generator's
  KSQP entry updated to match it.
- TQP: rules from txqp.net; counties from the official `txcounty.zip`
  (2014 revision, current as of fetch). Marked `verified: partial` — confirm
  current-year details before submitting. The band list is confirmed: "Operation
  on all Amateur bands is permitted, except on 60 meters, 30 meters, 17 meters
  and 12 meters." It appears in the 2026-07-25 capture and, word for word, on
  the sponsor's rebuilt Rules page (txqp.net/?page_id=23, last modified
  2026-09-17), banked as [`tqp_rules_2026.txt`](research/tqp_rules_2026.txt) on
  2026-12-02. So 1.25 m, 70 cm, 33 cm and 23 cm joined that day: 12 bands.
- MDC: rules + Table 1 entities from the sponsor's official PDF
  ("The Fun Contest Maryland-DC QSO Party Rules", rev. 06 AUG 2024 v.5,
  w3vpr.org) fetched 2026-07-23, sponsor page re-checked 2026-07-24. Entities
  generated from the committed rules text by
  [`docs/research/gen_mdc.py`](research/gen_mdc.py) — never hand-typed.
  The sponsor has not published 2026 dates; the Aug 8 window is derived from
  the rules' "second Saturday in August" formula and cross-checked against two
  calendars.
- HQP: rules read verbatim from hawaiiqsoparty.org/rules-page/ and the home page on
  2026-12-30 ([`hqp_rules_2027.txt`](research/hqp_rules_2027.txt),
  [`hqp_home_2027.txt`](research/hqp_home_2027.txt)). District abbreviations exist
  only on the sponsor's multiplier map (`docs/research/multmap_all.png`),
  transcribed to [`hqp_districts.tsv`](research/hqp_districts.tsv) and generated by
  [`gen_hqp.py`](research/gen_hqp.py). Rule 1 used to contradict itself on the
  start; it now says "1600 UTC", which is what the app shipped. It prints the year
  as 2026 beside 2027's days, and the home page says "August 21-22, 2027". District
  lines are from the home page's common questions.
- OhQP: rules from ohqp.org (read 2026-07-23 and again 2026-12-30, headed "Next
  OhQP Sat 28 Aug 2027", [`ohqp_page_2027.txt`](research/ohqp_page_2027.txt));
  counties generated by [`gen_ohqp.py`](research/gen_ohqp.py) from the
  sponsor's official multiplier list, which states "these abbreviations must be
  used … this list trumps all other lists". The generator asserts the rules'
  stated 150-multiplier total, which independently confirms the county count and
  Ohio's exclusion from the state list. Two sponsor typos ("Auglaze",
  "VanWert") are corrected in the display name with the abbreviations kept
  verbatim. The sponsor states it ignores Cabrillo headers entirely, so the
  `MRRC-OHQP` CONTEST value comes from WA7BNM's registry.
- TnQP: rules from the Tennessee Contest Group's posted document at tnqp.org
  (read 2026-07-23, page re-checked 2026-07-24 — still the same embedded DOCX,
  no 2026 revision announced). Counties generated by
  [`gen_tnqp.py`](research/gen_tnqp.py) from the sponsor's official
  abbreviation PDF; `HARD` is Hardeman and `HARN` is Hardin, asserted in the
  generator. Cabrillo `TN-QSO-PARTY` comes from the sponsor's own Cabrillo
  template. TnQP's self-activation *multiplier* for TN mobiles — distinct from
  the 500-point bonus, and counted **once** rather than per band on the
  sponsor's own singular "one multiplier" — has been modeled since 2026-08-04.
  `verified: partial` — built from the document titled for 2025. **The 2026
  rules** (a PDF created 2026-08-27, now embedded on tnqp.org/rules/) **were
  banked on 2026-12-02** as
  [`tnqp_rules_2026.txt`](research/tnqp_rules_2026.txt), the party's first raw
  sponsor capture, and the generator asserts the band sentence, the county
  table and the contest window against it. All three are unchanged, and 33 cm
  and 23 cm joined the list under "All amateur bands are valid" (12 bands). The
  K4TCG bonus now reads "for each QSO (one per band/mode)". That differs from
  this app's per-QSO credit only when K4TCG is mobile, and it stays an open
  question until the rest of the 2026 edition is re-read.
- COQP: rules from coloradoqsoparty.org (captured 2026-07-23, re-fetched
  verbatim 2026-07-24); the page dates its own revision "July 15, 2026".
  Counties generated by [`gen_coqp.py`](research/gen_coqp.py) from the
  sponsor's official abbreviation page, with the lookalike groups
  (`MON`/`MOT`/`MOF`/`MOR`, `LAK`/`LAP`/`LAR`/`LAA`, `ELP`/`ELB`,
  `SAG`/`SAJ`/`SAM`, `KIO`/`KIC`, `RIB`/`RIG`) asserted. The generator also
  asserts the rules' in-state ceiling of 128 mults per mode, which is what
  establishes that Colorado counts as a state multiplier earned via a county.
- NJQP: rules from the Burlington County Radio Club's official 2026 page
  (version `2026rev0.5`, captured 2026-07-23, re-read live 2026-07-24).
  **The sponsor's date contradicts the State QSO Party Challenge calendar** —
  the sponsor says Sep 12, the calendar said Sep 19, and WA7BNM agreed with the
  sponsor; Article 19 gives the sponsor authority. The multiplier tables exist
  only as images, committed as `docs/research/njqp_mults_*.png` and transcribed
  to [`njqp_counties.tsv`](research/njqp_counties.tsv).
- IAQP: rules from w0yl.com/IAQP (captured 2026-07-23, re-checked live
  2026-07-24). Counties generated by
  [`gen_iaqp.py`](research/gen_iaqp.py) from the sponsor's official county
  list, which pins 32 abbreviations by name because Iowa's codes cluster so
  badly. The 2026 edition of the page ("There are no rule changes for 2026.")
  was banked as [`iaqp_page_2026.txt`](research/iaqp_page_2026.txt) on
  2026-12-02. A word-by-word comparison with the 2025 capture found no rule
  changed, and the generator now asserts its band, scoring, exchange and date
  sentences. Bands: everything but 60, 30, 17 and 12 m, so 33 cm and 23 cm
  joined on 2026-12-02. `verified: partial` — no rule says whether stations
  outside Iowa may work only Iowa stations.
- NHQP: rules from w1wqm.org (revision "August 19, 2025", the one carrying the
  2026 dates), read verbatim 2026-07-24. The generator asserts the rules' own
  stated figures — a 50-multiplier out-of-state ceiling (10 counties × 5 bands)
  and a 22-hour total across two windows. NH stations may count "up to 10 DXCC
  country" while every DX station sends the same literal token "DX" — the
  entity is resolved from the **worked callsign** against the ARRL list below,
  so ten entities count ten and `dxMultCap` finally binds. Out-of-state
  entrants are unaffected either way — DX is not one of their multiplier
  classes.
- ALQP: the **2026 rules page** (alabamacontestgroup.org/aqp/rules/, fetched
  2026-07-25, extracted to [`alqp_rules_2026.txt`](research/alqp_rules_2026.txt))
  states it as the party Object — "Stations outside of Alabama make contact with
  Alabama amateur radio stations and as many Alabama counties as possible" —
  with out-of-state multipliers capped at "Maximum of 67 Alabama counties".
  Resolved as for the other aim-not-prohibition parties; analysis in
  [`alqp_out_of_state_credit.md`](research/alqp_out_of_state_credit.md).
  The short `/aqp-rules/` path 404s; the rules are at `/aqp/rules/`.
- KSQP: the **2026 rules PDF** (ksqsoparty.org, fetched 2026-07-25, extracted to
  [`ksqp_rules_2026.txt`](research/ksqp_rules_2026.txt)) states the
  restriction as the party's OBJECT and names both sides — "Stations outside of
  Kansas work as many Kansas stations in as many Kansas counties as possible.
  Stations in Kansas work everyone" — with the multiplier table capping
  non-Kansas entrants at "105 Kansas county multipliers". Resolved as for the
  other aim-not-prohibition parties; analysis in
  [`ksqp_out_of_state_credit.md`](research/ksqp_out_of_state_credit.md).
  That PDF also carries an **FT4/8 category**. Since 2026-12-02 its two modes
  are barred from the regular log (above); the category itself, with its
  separate log and count-only scoring, is not modelled.
- TQP: the **operating rules** at txqp.net (fetched 2026-07-25, extracted to
  [`tqp_operating_rules.txt`](research/tqp_operating_rules.txt)) write the
  out-of-state restriction into the QSO points rule itself — a non-Texas station
  counts points only "with any Texas station" — so a non-Texas entrant earns
  nothing for working another non-Texas station. Best-evidenced instance of that
  rule in the catalogue after MDC 10b; analysis in
  [`tqp_out_of_state_credit.md`](research/tqp_out_of_state_credit.md). Note
  `txqp.net/rules/` 404s; the rules lived under the Joomla `index.php` path
  until the site was rebuilt. That path now redirects to a 404 as well, and the
  rules are at `txqp.net/?page_id=23` (see
  [`tqp_verify.md`](research/tqp_verify.md), update of 2026-12-02).
- **DXCC entities, all parties.** `Resources/DXCC/dxcc_entities.json` is the
  **ARRL DXCC List, Current Entities, January 2026 Edition**
  (`www2.arrl.org/files/file/DXCC/DXCC_Current.pdf`, fetched 2026-07-27),
  generated by [`gen_dxcc.py`](research/gen_dxcc.py) from the
  committed text — never hand-typed. NAQP rules 3 and 11 designate that list by
  name and `gen_naqp.py` already reads the same file, so no new source is
  introduced. The generator asserts the document's **own stated total of 340
  entities**, expands its prefix ranges to 739 keys, and strips the footnote
  digits glued to prefixes (`TR32`, `BS711`, `9G7`) using the NOTES section's
  own `(TR)`/`(BS7)`/`(9G)` attributions rather than by eye.

  **22 of the 35 parties that count DX set `dxCountsEntities`.** The other 13
  grant exactly one DX multiplier in their sponsors' own words — OhQP's
  multipliers end "and 1 DX", MnQP gives "1 multiplier for working a DX
  station", NCQP "only one 'DX' multiplier … representing all DX worked" — so
  the flag is opt-in per party, and a party whose rules nobody has re-read with
  this question in mind keeps scoring exactly as before.

  **A DX multiplier is labelled by its prefix and identified by its entity.**
  `DL1ABC` reads as `DL`, because that is what an operator recognises — but
  Germany's ARRL row is `DA`–`DR`, so `DL` and `DJ` are one country and only
  the entity code can say so. The ARRL list designates no primary among a
  row's prefixes; its rows begin `DA`, `7J`, `OU` and `AX` where an operator
  reads `DL`, `JA`, `OZ` and `VK`. That field exists only in **AD1C's
  `cty.dat`** (`country-files.com/bigcty/cty.dat`, released 2026-08-03, fetched
  2026-08-04), which
  N1MM uses the same way — *"PA will be the the prefix shown in the multiplier
  window"*.

  **The app checks this for you** — at launch and at every contest load,
  throttled to once a day, so six logs in an afternoon still make one small
  request. It is a HEAD comparing one date; the ~350 KB body is fetched only
  when that date has moved, and a newer file takes effect at the **next
  launch** rather than mid-contest. Failure is silent and the labels in
  service stay. **It can only move a label:** a new DXCC entity does not
  arrive this way, because entities come from the ARRL list and still need a
  generator run and a release — which is the point, since those are the
  changes that move a score.

  For the repo's own copy, `python3 docs/research/gen_dxcc.py --check`
  compares and downloads nothing; `--fetch` takes a newer one and restamps
  the `cty.dat.version` sidecar, which exists because the file carries no
  version of its own.

  So `cty.dat` is a **second codified source, confined to that one field**
  (constitution Article 1, amended 2026-08-04). It only ever *chooses among*
  the prefixes the ARRL list already gives, and `gen_dxcc.py` asserts every
  label is one of that entity's own ARRL prefixes — so each label resolves
  back through the table to the entity it names, and nothing `cty.dat`
  supplies reaches scoring. 313 of the 339 labels are its primary outright;
  the rest are the ARRL key its primary pointed at, where `cty.dat` is more
  specific (`CE0Y` → `CE0`) or shaped differently (`JD/o` → `JD1`).

  **Resolution follows N1MM's split, which is prior art for behaviour and never
  for a rule:** the exchange field says which *location* was sent and the
  callsign says which *entity* sent it. N1MM matches the entity from the call
  against its country file, and its manual states the exchange half flatly —
  "There is a check on provinces and states, no check on countries". So a
  received prefix names the entity where the sponsor's exchange carries one,
  the worked callsign names it where the exchange is the literal `DX`, and a
  token that is *both* a state code and a prefix is decided by the callsign —
  but only when the call resolves to that very same entity, so `PA0AAA` sending
  `PA` is the Netherlands while `W3XYZ` sending it is Pennsylvania. A US or
  Canadian call never flips the reading, which is what keeps Alberta's `AB` a
  province even though it falls inside the ARRL list's US block `AA-AK`.

  **This replaced a shape guess.** Any token matching no county, state or
  section used to be *guessed* at as a DXCC prefix — a prefix can be almost any
  short string, and there was no table to check against. The guess had been
  narrowed to run only where DX was a multiplier class for the operator's role,
  which left it in place for *in-state* entrants on those parties. It is gone
  for everyone: `SAF` and the grid square `EM42` are errors again (note `EM`
  alone *is* Ukraine's, which is why shape was never a safe test), and the
  multiplier-class gate went with it — so North Dakota can log the DX country
  its rules ask for even though DX earns it nothing.

  **What the source cannot settle, recorded rather than papered over.**
  Spratly Is. (entity 247) has **no prefix at all** in the ARRL PDF's own text
  layer — verified against the committed PDF directly — so no callsign resolves
  to it. Fourteen prefix blocks are shared by several entities *in the ARRL list
  itself* (`FO` is Clipperton *and* French Polynesia *and* Austral *and*
  Marquesas; `VP6` is Pitcairn *and* Ducie); each resolves to one designated
  entity, with the losers named in `mergedPrefixes`, and the generator fails if
  the set ever changes. France's `TO` and `TX` pools are shared across five and
  three entities, so they resolve to nothing rather than to a guess. And the
  source prints `VP0`, not VP8, for the four South Atlantic entities.
- Salmon Run: rules from salmonrun.wwdxc.org ("Updated – July 22, 2024",
  re-read verbatim 2026-07-24); 2026 dates from the site-wide sidebar. Counties
  generated by [`gen_warun.py`](research/gen_warun.py), which asserts the
  mixed 3/4 abbreviation lengths and the rules' in-state ceiling of 111
  (39 + 49 + 13 + 10). A DXCC prefix equal to a US state or province code —
  `PA` (Netherlands), `ON` (Belgium), `OK` (Czech Republic), `LA` (Norway) —
  used to be read as the state, which could leave the 10-DXCC allowance
  under-used; the **worked callsign decides** now. This also delivers what the
  rules ask and the definition used to list as not modelled: claimed prefixes
  are matched against the current ARRL DXCC Entities List.
- MEQP: rules from the Wireless Society of Southern Maine's official PDF
  (ws1sm.com/Images/Maine_QSO_Party_Rules.pdf, title block "2026 Official
  Rules") **and** rules page (ws1sm.com/MEQP.html), both read verbatim
  2026-07-24 — the two are not redundant, since the Canadian province list and
  the DC→MD note appear only on the page and the county-line rule only in the
  PDF. Counties and the 14 province tokens are parsed out of the committed
  source text by [`gen_meqp.py`](research/gen_meqp.py); nothing is retyped.
  The sponsor publishes no multiplier ceiling, so the per-band-**and**-mode
  scope is verified against the sponsor's **own published results** instead: the
  2024 winner's 494,834 points on 1,212 QSOs factors only as 1,234 × 401, and
  401 multipliers is unreachable from a pool counted once or per mode. Those
  same numbers confirm the points rule (1,234 points on 1,212 QSOs = exactly 22
  two-point Maine contacts). The PDF's contest-period line misprints the year as
  2025; its own title block, its Oct 12 2026 deadline, the "last full weekend in
  September" formula, and the fact that 2025-09-26 was a Friday all settle it.
  DXCC entities are multipliers for every entrant, uncapped, counted once per
  band *and* per mode — and all of them used to collapse into one, which made
  this the largest single scoring gap in the catalogue. The entity now comes
  from the **worked callsign** against the ARRL list above.
- CQP: rules from NCCC's official page and PDF (cqp.org/Rules.html and
  cqp.org/pdf/CQP_2026_Rules.pdf, both stamped "Last Update: 19-July-2026 at
  1500 UTC"), plus cqp.org/cqp_multipliers.html, which alone carries the county
  table, the DC→MD fold and the "1st CA county counts as CA" rule. Read verbatim
  2026-07-24. Counties are verified **twice** by
  [`gen_cqp.py`](research/gen_cqp.py): parsed from the sponsor's table, then
  re-derived from the sponsor's own published abbreviation formula and asserted
  to match. **Rule change for 2026:** phone QSOs went from 2 points to 3, marked
  "**NEW in 2026**" by the sponsor; a full diff against the still-published 2025
  revision (Last Update 05-July-2025) shows it is the only substantive change.
  The exchange is "QSO number and 4-letter county abbreviation" and carries no
  RST; the QSO numbers reach Cabrillo's exchange columns, which is what CQP's log
  checker reads. Per the sponsor, county-line counties are sent "in a single
  exchange", so a county-line contact carries **one** number however many rows it
  logs.
- AZQP: rules from azqp.org/rules and the rules PDF linked there, read verbatim
  2026-07-24. `verified: partial` — **both are still the 2025 revision** (headed
  "2025 Arizona QSO Party", footer "Rev: 2501 6/23/2025"), so a 2026 rule change
  would not be visible; re-check before Oct 10. The **date** is not in doubt: the
  sponsor's site-wide banner gives "1500z Oct 10 to 0500z Oct 11, 2026 (UTC)",
  which agrees with the rules' own formula "2nd October Saturday, 8 AM to 10 PM
  (AZ)" — Arizona keeps MST year round, so 8 AM is 1500Z and 10 PM is 0500Z. The
  generator asserts both of the sponsor's multiplier totals, `(50 + 13 + DXCC) ×
  2` in-state and `15 × 6 × 2 = 180` out-of-state, which between them pin the
  county count, the band count and the mode count. County names and codes are
  published on two different pages as parallel lists, never paired, so
  [`gen_azqp.py`](research/gen_azqp.py) verifies the positional pairing
  three ways — same codes in the same order from both sources, names
  alphabetical, and every code a subsequence of its county name (`CNO` ⊂
  `COCONINO`, `SCZ` ⊂ `SANTACRUZ`).
- PAQP: rules from the PA QSO Party Association's official PDF
  (paqso.org/files/PAQSO_Rules.pdf, 13 pages, footer "Revision: 08/19/25"), plus
  the sponsor's two official abbreviation PDFs — 67 counties and 85 ARRL/RAC
  sections — all read verbatim 2026-07-24. Both lists are parsed from the
  committed source text by [`gen_paqp.py`](research/gen_paqp.py) with hard
  count assertions, and the rules state both counts independently (rule 10.b's
  "67 PA Counties", rule 16.a's "The 14 Canadian Sections"). `verified: partial`
  for two reasons: the rules are still the 2025 revision, and **the 2026 bonus
  station is unannounced**. Its value is not in doubt — the 2025 station N3XF
  published "1796 QSO's which results in 359,200 bonus points", exactly 200 per
  QSO — but shipping last year's call would credit a phantom bonus, so none
  ships. The **dates** are settled: the sponsor's banner says Oct 10 & 11 2026,
  the rules' own formula is "Always the 2nd Full Weekend in October", and their
  EDT parentheticals (1600Z = 1200EDT, 0400Z = midnight, …) still hold in 2026.
  **Known limitation:** the rules permit 630 m, 2200 m and microwave, which
  `Band` cannot express above 23 cm, so those QSOs cannot be logged; the sponsor
  itself describes typical activity as 160 m through 2 m. 33 cm and 23 cm
  joined on 2026-12-02. **Update 2026-12-02:** the same URL now serves the 2026
  edition (14 pages, "Revision: 09/20/26"), banked as
  [`paqp_rules_2026.txt`](research/paqp_rules_2026.txt) and asserted by the
  generator for rules 3.a/3.b (word for word as in 2025) and the 2026 window.
  Nothing else in it is read into the definition yet: 5.i, the 9.j team
  competition, and the 2026 bonus station, "the Pottstown Area Amateur Radio
  Club (PAARC), callsign K3ZMC" (11.d). That station is recorded, not shipped,
  and its caveat is now a scoring one.
- SDQP: rules from the Prairie Dog Amateur Radio Club's current page
  (sdqsoparty.com, headed "October 10 & 11, 2026"), read verbatim 2026-07-24.
  **Provenance hazard worth knowing:** the domain serves *two* rule pages — the
  root is current, while `/23-2/` is a stale WordPress copy still headed "2022
  CONTEST RULES" and still linked from search results. Nothing scoring-related
  differs between them, so this is not a rule change; the current page adds the
  explicit no-digital clause, a worked score example, and fuller bonus wording.
  Counties are generated by [`gen_sdqp.py`](research/gen_sdqp.py), which
  asserts the mixed 3/4 lengths, that `DAY` is the only 3-letter code, and that
  the band list matches the sponsor's own suggested-frequency table row for row.
- NYQP: rules from the Rochester (NY) DX Association's official PDF ("2025 New
  York QSO Party", footer "v1.2 FINAL 2025-10-01"), read verbatim 2026-07-24, with
  the 62 county **codes cross-checked against the sponsor's own CSV** while the
  **names** come from the PDF's table — [`gen_nyqp.py`](research/gen_nyqp.py)
  asserts the two sets agree exactly. The sponsor also states its Cabrillo
  `CONTEST:` value and its in-state multiplier maximum, both of which the
  generator asserts (50 + 62 + 13 = 125), and its `LOCATION:` guidance, which the
  generator asserts in both editions with both sample headers' `LOCATION: MON`:
  "For fixed stations in New York, use your NYQP-approved three-letter county
  abbreviation" (`cabrilloInStateLocation: "county"`, 2026-12-02; before then an
  in-state header read `NY`). The 2026 date was first settled by the
  formula printed in the document's own title block ("Third Saturday in
  October") plus its EDT parentheticals. **The 2026 edition**, "2026 New York QSO
  Party Rules v1.1 2026-09-25", was banked 2026-12-02 as
  [`nyqp_rules_2026.txt`](research/nyqp_rules_2026.txt) with its URL, dates and
  sha256, and compared word for word: it states that date and changes no rule the
  definition encodes (dates, category and overlay wording, the Rookie year and the
  club definition differ; `nyqp_rules.md` §15). The generator asserts its band
  sentence, sample log rows, date, window and lack of any bonus. `verified:
  partial` — whether stations outside New York may work only New York stations is
  inferred. **Two readings worth knowing:** 60 m is included because the rules
  exclude only 30/17/12 m, which no other bundled party does; and the sponsor's
  sample log contains 902 MHz, 1.2 GHz and 10 GHz QSOs. The first two are 33 cm
  and 23 cm, in the band list since 2026-12-02; `Band` cannot express 10 GHz, so
  those contacts cannot be logged.
- ILQP: rules from the Western Illinois ARC's official PDF ("Announcing the 2025
  Illinois QSO Party") plus the club's official county abbreviation PDF, both read
  verbatim 2026-07-24. **A secondary source was wrong and it mattered:** a web
  search reported that ILQP awards "one extra multiplier for every eight QSOs made
  with the same Illinois county". No such rule is in the sponsor's rules, and
  taking it on trust would have inflated every ILQP score —
  [`gen_ilqp.py`](research/gen_ilqp.py) asserts the phrase is still absent.
  The generator also asserts the two abbreviation traps the rules name themselves,
  `WHIT`/`WTSD` and `MASN`/`MACN`; that second pair settles a conflict between two
  sponsor documents, since the site's FAQ says Macon is `MCON` while the county
  list and the rules both say `MACN`. *Retrieval note:* the 2025 rules PDF is on
  page 2 of the site's file browser, which paginates in JavaScript with no link
  href. **FT4 and FT8 are barred by name** (`excludedModes`, 2026-12-02): "FT4
  and FT8 contacts will receive no contact credit. Other digital modes are
  encouraged." Since such a contact cannot make "a log entry conforming to ILQP
  log submission rules", the sponsor's own reason, the Cabrillo file leaves it
  out (`cabrilloOmitsExcludedModes`, the same day). **The 2026 edition** ("Announcing the 2026 Illinois QSO Party",
  posted 2026-10-05, `w9awe.org/download/91/2026/2230/…`, reached through the
  download plugin's file list because the page's browser no longer renders) was
  banked and adopted the same day as
  [`ilqp_rules_2026.txt`](research/ilqp_rules_2026.txt), with its URL and sha256:
  it prints the date the formula had given and changes no encoded rule
  ([`ilqp_rules.md`](research/ilqp_rules.md) §1 lists the differences).
- VTQP: **the 2027 edition since 2026-12-30** (same two addresses, footer
  `30-OCT-2026`, page dated October 30 2026, banked as
  [`vtqp_rules_2027.txt`](research/vtqp_rules_2027.txt) and
  [`vtqp_page_2027.txt`](research/vtqp_page_2027.txt)): the W1AW/1 bonus is gone and
  FT8/FT4 contacts earn no county. First built from the Radio Amateurs of
  Northern Vermont's **official 2026 rules document** (`ranv.org/vtqso.doc`, titled "VERMONT QSO Party Rules", created
  2026-01-13, footer `13-JAN-2026`) with the RANV summary page
  (`ranv.org/vtqso.html`, page-dated January 31 2026) alongside it, both read
  verbatim 2026-07-26, and re-read 2026-07-28 for the rounding question below.
  The page says outright that it is a summary and that the
  `.doc` carries the specific rules, so the `.doc` is the authority; the page
  supplies only the county **names**, since the `.doc` prints abbreviations only.
  [`gen_vtqp.py`](research/gen_vtqp.py) makes the two documents check each
  other — names parsed from the page's table, and the resulting abbreviation set
  asserted equal to the `.doc`'s own sentence "14 Vermont Counties: ADD, BEN, …".
  It also asserts the sponsor's own trap note ("Take care to not mix up WiNdHam
  (WNH) and WiNdSor (WNS)!!") and that `GRA` is Grand Isle, not the "Grand Island"
  that appears in one operating-schedule line. **This is the first party in the
  repo built entirely from a current-year rules document since MEQP** — nothing
  here rests on a stale edition. **The power multiplier of rule 7(D)(1) — QRP
  ×2, low power ×1.5, high ×1 — is applied in full since 2026-07-28**, when the
  score factor became an exact fraction; before that this party shipped no power
  multiplier rather than a wrong whole number. **The sponsor states no rounding
  rule for a fractional final score**, and its only rounding instruction
  anywhere is rule 7(B)(f)'s grid-square count, *"dividing by 3, and rounding
  down"* — so this app rounds **down**, once, on the points × multipliers
  product, following the sponsor's own idiom and taking the direction that
  cannot overstate a claimed score. `verified: partial` all the same, because
  three verified rules cannot be expressed — RTTY and FT8 sharing one mode class
  where the sponsor counts two, 30/17/12 m shipping as fully valid when the
  sponsor allows them for FT8/FT4 only, and two absent multiplier kinds
  (approved club stations `W1NVT`, and grid squares). Two genuine unknowns are open: whether Vermont is a state multiplier for
  Vermont entrants, and whether 60 m is legal. **Bands re-read 2026-12-02** in
  the 2027 edition of the same `.doc` (footer `30-OCT-2026`): rule 8's "VHF and
  UHF frequencies are allowed" is unchanged and names no upper bound, so 33 cm
  and 23 cm — both UHF — joined the list once the app had them (15 bands).
- MNQP: rules from the Minnesota Wireless Association's **2027** document,
  `MNQP_2027_Contest_Rules_A.pdf`, footer `June 8, 2026`, fetched 2026-07-26 and
  identical to the live file on 2026-12-30, with the sponsor's official county
  multiplier list PDF and its main page
  ([`mnqp_page_2027.txt`](research/mnqp_page_2027.txt), "Saturday, February 6th,
  2027"). Counties are generated by [`gen_mnqp.py`](research/gen_mnqp.py), which
  parses the sponsor's list **twice** — the PDF prints all 87 alphabetically by
  county *and* alphabetically by designator — and requires the two orderings to
  agree. Until 2026-12-30 the party was the 2026 edition (`rev 31`), recovered from
  the Wayback Machine because the live site had already moved to 2027. *Retrieval
  note:* w0aa.org 404s its own PDFs unless the request carries a `Referer` of
  `https://www.w0aa.org/mnqp-rules/`.
- BCQP: rules from the Orca DX and Contest Club's own 2027 page
  (`orcadxcc.org/bcqp_rules.html`, "February 6-7, 2027"), with its official
  multiplier list and its FAQ (`Updated: Dec. 1, 2026`), read 2026-12-30, and its
  score summary sheet, read 2026-07-26. **The sponsor
  prints its own Cabrillo `CONTEST:` value**, so unlike almost every other
  bundled party this one does not rest on the WA7BNM registry. **Reading the FAQ
  was not optional:** three rules appear nowhere else — DX contacts earn points
  but no multiplier, "There is no power multiple", and there is no official
  mobile or rover category — and the first of those would have handed a BC entrant a
  phantom multiplier on every band and mode. The FAQ's two worked scoring
  examples are asserted arithmetically by
  [`gen_bcqp.py`](research/gen_bcqp.py), which also pins the sponsor's three
  own misspellings (`Shuwswap`, `Okangan`, `Richmond Center`) so nobody corrects
  them, and asserts the retired district code `NWB` is absent. `verified: partial`
  — see the BC-as-a-multiplier question above, plus one export note: ADIF's `cnty`
  field is written `BC,<district>`, which is well formed but meaningless for a
  region that has no counties. Cabrillo, the format the sponsor requires, is
  unaffected.
- SCQP: rules from the SCQP Team's official 2026 PDF, header `SOUTH CAROLINA QSO
  PARTY RULES (rev. 2.2.26)`, read verbatim 2026-07-26 and still the current one
  on 2026-12-30, when the home page
  ([`scqp_page_2027.txt`](research/scqp_page_2027.txt)) announces February 27,
  2027. The cleanest source of
  the run: one current-year document carries the rules, the 46 counties, the
  states, the provinces **and** the sponsor's own Cabrillo `CONTEST:` value, so
  nothing rests on an archive, a secondary page or a registry. **The filename
  lies and the revision line does not** — the PDF is served as
  `SCQPRULES2024_0126.pdf`, which reads like a 2024 document, while its header
  says `rev. 2.2.26` and its contents carry the 2026 dates and bonus stations.
  That is the mirror image of MNQP, whose filename was honestly 2027 while the
  trap was that the sponsor no longer published the year being built. Between
  them: never take a year from a URL.
  [`gen_scqp.py`](research/gen_scqp.py) asserts all four of the sponsor's
  point sentences, because the pay-by-who-was-worked shape is the easiest thing
  here to get backwards — and, since 2026-08-04, all three sentences of the
  county-activation multiplier, so a revision that moves its threshold or its
  scope fails the generator rather than scoring on last year's reading.
- NCQP: rules from the North Carolina QSO Party Committee's official 2027 PDF
  (`Rules_2027_261115a.pdf`, "Updated 11/07/2026", fetched 2026-12-02 and banked as
  [`ncqp_rules_2027.txt`](research/ncqp_rules_2027.txt); the live file is identical
  on 2026-12-30) plus the sponsor's county abbreviation sheet, read 2026-07-26. **The abbreviation is encoded by colour, not by case** —
  the sheet prints each county name with its code in dark red and says so — so
  [`gen_ncqp.py`](research/gen_ncqp.py) parses `pdftohtml -c` output and
  takes the `#cc0000` runs as the code, while taking the *names* from the plain
  text (pdftohtml pads every run, making a mid-word boundary indistinguishable
  from the real space in "New Hanover"). The cross-check is the 2026 rules PDF, which
  prints ten codes in plain text for that year's "Rarest of NC" counties; all ten
  agree.
  Independent validation: 99 of the 100 names match the real North Carolina
  county list exactly, and the hundredth is the sponsor's own typo — the sheet
  spells Chowan "Chowen", which ships as printed and is asserted, the same call
  the repo makes for NHQP's "Merrimac". The **bonuses are parsed, not
  typed**: the six 2027 station calls, their 50 points, the 200 for all six and the
  100 per activated county are read out of the sponsor's own sentences, and checked
  against its printed "300 possible" and "Maximum 500 points". The 2026 edition's
  10× counties and five-county sweep are gone from the rules and from the party.
  The generator likewise asserts the
  sentences behind the self-activation multiplier, including "each county
  activated where at least one QSO was completed". What keeps NCQP
  `verified: partial` is no longer a scoring gap at all: the Cabrillo
  `CONTEST:` value is the WA7BNM registry's, because the rules enumerate the
  `CATEGORY` headers an entrant must set and omit `CONTEST:` entirely.
  **FT8 and FT4 are barred by name** (`excludedModes`, 2026-12-02): "Except for
  FT-8/4 as noted below in Weak Signal Showcase, all other digital modes are
  allowed" and "DO NOT INCLUDE FT-8/4 QSOS in the regular Cabrillo log". The
  generator asserts both in the 2026 and the 2027 rules. The second
  sentence is why the Cabrillo file leaves such a row out
  (`cabrilloOmitsExcludedModes`, the same day; the ADIF keeps it).
- OKQP: rules from the sponsor's official 2026 PDF (`k5cm.com/okqp2026rules.pdf`)
  with its county locator page and its own 2026 summary, read verbatim
  2026-07-26. **The first search result for this party is the 2003 rules** —
  `qsl.net/okdxa/OKQP.htm`, headline "2003 Oklahoma QSO Party", still live — and
  it is wrong in four scoring dimensions: it says the exchange carries a QSO
  *number* (2026: a signal report), that *nine* Canadian provinces count (13),
  that 160 m is a contest band (80 m and up now), and it has no mobile activation
  bonus at all. Reaching the real rules took three hops, via the log robot at
  `okqp.contesting.com`. [`gen_okqp.py`](research/gen_okqp.py) pins all four
  2026 values, and asserts the sponsor's own list of confusable abbreviations
  verbatim. *A schedule note worth keeping:* the sponsor's local anchors ("9 to 9
  on Saturday, 9 to 5 on Sunday") only land under **CDT** — its remark that "DST
  does NOT start on this weekend" means daylight time began the weekend *before*,
  not that Oklahoma is on standard time. **FT8 and FT4 are barred by name**
  (`excludedModes`, 2026-12-02): the summary's "Only PSK, RTTY and JS8Call are
  allowed as digital contacts. Just to be clear, no FT8 or FT4." and the rules'
  "No FT8/FT4", all asserted by the generator. A contact the sponsor rules out is
  not a contest QSO, so the Cabrillo file leaves it out
  (`cabrilloOmitsExcludedModes`, the same day; the ADIF keeps it). Re-read that
  day against the live documents: the rules PDF (Last-Modified 2026-03-14)
  extracts to the banked text unchanged, and the summary frame (Last-Modified
  2026-08-13) still says both sentences.
- IDQP: rules from the Idaho QSO Party's own pages, the rules page re-read
  2026-12-30 with its March 2027 dates
  ([`idqp_rules_2027.txt`](research/idqp_rules_2027.txt)). **The Saturday start is
  worked out rather than printed**: the date block has a literal `xxxxZ` there,
  and [`gen_idqp.py`](research/gen_idqp.py) takes the twelve hours the page states
  back from its printed 03:59Z end. The other three instants are printed. It
  asserts the placeholder is still present, so a corrected page is noticed. *Retrieval note:* the
  county page 403s a plain fetch and needs both a browser User-Agent and a
  Referer. **FT8 and FT4 are barred by name** (`excludedModes`, 2026-12-02)
  under rule 5D, "any digital mode that requires operator input, FT-8 is
  incompatible with our exchange, so No FT-8 type modes", which the generator
  asserts whole, and the Cabrillo file leaves such a row out
  (`cabrilloOmitsExcludedModes`, the same day).
- WIQP: rules from the West Allis Radio Amateur Club's 2026 page, with the
  sponsor's official Multiplier List and its Cabrillo guide, read verbatim
  2026-07-26. The 2027 date is from the contest's home page, fetched 2026-12-30
  ([`wiqp_page_2027.txt`](research/wiqp_page_2027.txt)), when the rules page was
  unchanged and still headed 2026. **The Cabrillo guide was not optional reading:** the rules say
  non-Wisconsin stations send "State or Province or Country", which reads like a
  DX prefix, while the sponsor's own worked example logs `DL6QK` as the literal
  token `DX` — so reading only the rules page would have shipped the wrong
  `dxStyle` and rejected the sponsor's own sample line. The same example confirms
  the exchange carries no signal report, and the guide prints the `CONTEST:`
  value. DC appears **nowhere in the rules** and only in the multiplier list, as
  the single row `MD Maryland/(D.C.)`. **The POWER LEVEL table — QRP ×2, low
  power ×1.5, high ×1 — is applied in full since 2026-07-28**, and its SCORING
  section states the order this app computes outright: *"Then multiply by Power
  Level multiplier. Then multiply by your multiplier count under MULTIPLIERS.
  Finally, add your bonus points."* **The sponsor states no rounding rule
  anywhere** — none of the three documents contains any rounding language, and
  all three were searched for it on 2026-07-28 — so a fractional total is
  rounded **down**, once, on the points × multipliers product: the direction
  that cannot overstate a claimed score, and the same rule Vermont gets, where
  the sponsor does at least round its own fractions down. *Retrieval note:*
  warac.org 403s a plain fetch of its multiplier page and needs both a browser
  User-Agent and a Referer. **Bands re-read 2026-12-02** (page still headed
  2026, `last-modified` 2026-02-01, BANDS section unchanged): 33 cm and 23 cm
  joined the list once the app had them, on the strength of the sponsor's own
  do-not-use calling frequencies 906.50 and 1294.50 MHz (12 bands). **FT8 and
  FT4 are barred by name** (`excludedModes`, 2026-12-02) under "CW, Phone and
  Digital (RTTY, PSK, Olivia, Feld-Hell). FT8/FT4 QSO's are not accepted.",
  which the generator asserts; the same day's re-read found the page's text
  unchanged. A QSO that is "not accepted" is not a contest QSO, so the
  Cabrillo file leaves it out (`cabrilloOmitsExcludedModes`, the same day; the
  ADIF keeps it).
- VAQP: rules from the Sterling Park Amateur Radio Club's official 2027 PDF
  ([`vaqp_rules_2027.txt`](research/vaqp_rules_2027.txt)), read verbatim
  2026-12-30, and its entity list. The 2027 rules drop the 50-point bonus
  stations; everything else is as in 2026. **Its entity list is 95
  counties and 38 independent cities**, and four names — Fairfax, Franklin,
  Richmond, Roanoke — belong to both a county and a city, so this is the first
  bundled party whose county *names* are not unique.
  [`gen_vaqp.py`](research/gen_vaqp.py) reads the sponsor's asterisk to tell
  them apart and renders cities as `Name (City)`; it explicitly pins that the
  "code ends in X" convention is **not** a city test, since `FFX` is Fairfax
  County. **Bands re-read 2026-12-02** (2026 PDF): "160 meters and up, except no
  WARC band QSO's permitted" is open at the top, so 33 cm and 23 cm joined the
  list once the app had them (12 bands).
- LAQP: rules from the Louisiana Contest Club's own pages, read verbatim
  2026-07-26. Rule 2 still carries the 2025 running; the date is from the FUTURE
  DATES list on the sponsor's home page, fetched 2026-12-30
  ([`laqp_page_2027.txt`](research/laqp_page_2027.txt)): "1400Z, Apr 3 to 0200Z,
  Apr 4, 2027". [`gen_laqp.py`](research/gen_laqp.py) asserts rule 2 still shows
  2025, so a new edition is noticed.
- MSQP: rules from the Vicksburg ARC's official "2026 MS QSO PARTY RULES" PDF and
  the sponsor's County Check List, read verbatim 2026-07-26, and still
  the current ones on 2026-12-30. The 2027 date is from the ARRL Mississippi
  Section's calendar ([`msqp_page_2027.txt`](research/msqp_page_2027.txt)): "Apr 3,
  9:00 am - 9:00 pm, 2027 Mississippi QSO Party". **The first bundled party that treats FT4/FT8 as a
  first-class mode**, which is where all four of its limitations come from — most
  sharply that a grid square is not merely uncounted but **silently accepted as a
  phantom DX multiplier**, since DX stations here send a country prefix and
  `EM42` looks like one. *(A test written to assert the grid would be rejected
  failed, which is how that was found.)* *Retrieval note:* arrlmiss.org 404s a
  plain fetch of its own PDFs and needs both a browser User-Agent and a Referer.
- MOQP: rules from BEARS-St. Louis's official "2026 Missouri QSO Party Rules"
  PDF and the sponsor's Missouri County Listing, read verbatim 2026-07-26.
  The 2027 date is from its home page, fetched 2026-12-30
  ([`moqp_page_2027.txt`](research/moqp_page_2027.txt)): "The 2027 Missouri QSO
  Party April 3 and 4, 2027". The rules it links are still 2026's. *Retrieval note:* the site's own "2026
  MOQP Rules" link 403s; the identical file is served from a different path, and
  a session stopping at the advertised link would have fallen back to the 2025
  edition, which is still the top search result. **FT8 and FT4 are barred by
  name** (`excludedModes`, 2026-12-02) under rule 8, "FT4/FT8 or similar modes
  that do not allow free text sending will not be allowed", which the generator
  now asserts with rule 7's "Any digital mode contact counts as a valid QSO for
  digital". A contact in a mode that "will not be allowed" is not a contest
  QSO, and entries go in "electronically in Cabrillo format", so the Cabrillo
  file leaves it out (`cabrilloOmitsExcludedModes`, the same day; the ADIF
  keeps it). Re-read that day: the w0ma.org PDF (Last-Modified 2026-02-23)
  extracts to the banked text unchanged. The sponsor's page there now forwards
  to its own site, `moqp.org`, whose "2026 MOQP Rules" link 404s; no 2027
  edition is posted.
- NMQP: rules from the New Mexico QSO Party's own "2026 New Mexico QSO Party
  Form Packet" (last modified 09 April 2026), read verbatim 2026-07-26. It is
  still the packet the site links on 2026-12-30; the 2027 date is on the home page
  ([`nmqp_page_2027.txt`](research/nmqp_page_2027.txt)). The W1AW/5 bonus is out,
  because the packet marks it "new, for 2026 only". The `DX` decision comes from the packet's log
  specification and sample log (`LY2ZZ 599 DX`) rather than the prose rule that
  says "DXCC entity" — the field on the wire is what this app parses, and the
  sponsor's own scorer reads the same field.
- GQP: rules, dates and the 159-county list all from the sponsors' own site
  (gaqsoparty.com — South East Contest Club and Southeastern DX Club), read
  verbatim 2026-07-26. **Entirely first-party, with no inference needed for the
  dates**: the rules give the formula and the home page states the 2026 dates
  outright. The county list is parsed twice — from the live HTML table and from
  the page's own nine-year-old printable PDF — and the two are required to
  agree, which they do on all 159. Two open questions are recorded rather than
  guessed away: the sponsor never states which bands are legal (only suggested
  frequencies), and never caps simultaneous counties (it defers to MARAC).
- NDQP: rules, the 53-county list and the Canadian abbreviations all from the
  ARRL North Dakota Section's own "2026 ND QSO Party Rules" PDF (Last-Modified
  2026-03-06), read verbatim 2026-07-26. The sponsor here is a **section, not a
  club** — the ND Section Manager runs it directly, and there is no separate
  contest site. **Its Canadian list is parsed rather than typed**, because it is
  not the app's: `NF` + `LB` instead of `NL`, and no Nunavut. The Cabrillo
  `CONTEST:` header is the one thing not from the sponsor — five pages ask for
  Cabrillo logs without ever naming the header — so `ND-QSO-PARTY` comes from
  WA7BNM's Cabrillo Names table under Article 1's exception. **FT8 is barred by
  name** (`excludedModes`, 2026-12-02) under "Digital = (RTTY/PSK), NO FT8",
  and a contact in the mode the rules bar is not a contest QSO, so the Cabrillo
  file leaves an FT8 row out (`cabrilloOmitsExcludedModes`, the same day; the
  ADIF keeps it). FT4 is not named anywhere in the rules, which the generator
  asserts, so it stays offered, and written, and is recorded as an open question
  (the mode spec's default).
  Re-read that day: the PDF at the same URL (still Last-Modified 2026-03-06)
  extracts to the banked text unchanged, and the section's home page shows no
  2027 rules.
- MiQP: the 2027 rules and multiplier list from the Mad River Radio Club's own
  site, read verbatim 2026-07-26 and unchanged on 2026-12-30
  ([`miqp_page_2027.txt`](research/miqp_page_2027.txt)), headed "Next MiQP Sat 17
  Apr 2027". The archived 2026 edition is **banked and diffed by the generator**. Exactly
  one sentence differs: the 2027 rules add "+ 1 District of Columbia" to the
  multiplier list. That reads like a scoring change and is not one — the rules
  defer to the Official List of Mults twice in both editions, and the list
  archived four days before the 2026 contest already carried DC. The rules name
  no year at all, and their formula reproduces the sponsor's own stated 2027
  date exactly, which verifies the reading better than any calendar could.
- OQP: rules from Contest Club Ontario's own site and the multiplier list from
  its `OQPMultList.pdf`, read verbatim 2026-07-26. **The site rolled forward to
  2027 but the rules did not** — the landing page advertises the 30th Annual OQP
  while `rules.htm` is still the 2026 edition, byte-identical to the archived
  copy of 2026-05-04 and unchanged on 2026-12-30. The 2027 dates that ship are
  the landing page's. The generator asserts that split *and* diffs the 2025
  edition against it, confirming every item on the sponsor's own change list:
  phone went from 1 point to 2, VE3RHQ joined the bonus stations, a 250 m
  county-line definition arrived, and **two hours moved from Saturday night to
  Sunday** — so any pre-2026 source is wrong about both the times and the
  points. *Retrieval note:* the spot hub serves Ontario as `onqp`, not `oqp`;
  the obvious URL 404s.
- QCQP: rules from Club Radio Amateur de l'Outaouais, read verbatim 2026-07-26
  in **both language editions** — which is a real second source, not a second
  fetch, and the generator requires them to agree on all 17 region codes. They
  do, and they **disagree about Canada**: the English calls `NT` "Northern
  Territories" (not a Canadian entity) where the French correctly says
  "Territoires du Nord-Ouest", and both then add a fourteenth row, `NWT`, for
  the same territory — a row the French page left untranslated, which is the
  tell that it was appended late. All fourteen ship as printed, since refusing
  one would block a legal exchange. The home page flags the 2026 hours as new,
  so a pre-2026 source has the wrong window.
- NEQP: rules from the Nebraska QSO Party Committee's own site, read verbatim
  2026-07-26. **Two retrieval traps, both banked.** `nebraskaqsoparty.org` has
  the obvious name and is a GoDaddy content farm — generic prose, no rules, no
  dates, no county list, outbound links to a law firm and Nielsen radio
  ratings; it is banked as a *counter-example* so a later session recognises it.
  The sponsor is the `.com`, whose current rules sit at
  `…/f/rules-for-2022-nebraska-qso-party` because it edits one post in place,
  and whose body is absent from both the HTML and the site's own feeds.
  **The sponsor also contradicts itself about the start hour**: 1400 UTC is 9 AM
  CDT, but the rules gloss it "8:00 AM CDT" — WA7BNM trusted the local times and
  publishes 1300Z. The sponsor's own UTC ships, per Article 19, recorded as an
  open question. **Bands re-read 2026-12-02** (same post, still titled for
  2026): "All VHF/UHF bands are allowed" is unchanged, so 33 cm and 23 cm —
  both UHF — joined the list once the app had them (12 bands). **FT8 and FT4
  are barred by name** (`excludedModes`, re-read the same day): "Digital (RTTY,
  PSK, and other digital modes, but not FT8/FT4)" for the regularly scored
  contest, with "a separate log with FT8/FT4 QSOs" for the grid-square
  competition. The generator asserts both sentences. Since such a contact
  belongs in that separate log, the regular Cabrillo file leaves it out
  (`cabrilloOmitsExcludedModes`, the same day; the ADIF keeps it).
- DEQP: rules from the First State Amateur Radio Club's newest edition,
  `fsarc.org/qsoparty/rules-2024.html` (`rules-2025` and `rules-2026` 404),
  read verbatim 2026-07-26; the full record, including the redirect chain that
  lands two editions short, is [`deqp_rules.md`](research/deqp_rules.md).
  **Bands re-read 2026-12-02** (still the 2024 edition, text unchanged):
  "All HF bands excluding WARC bands" and "any band and mode 6 meters and up",
  so 33 cm and 23 cm joined the list once the app had them (12 bands). The 2027
  date is the rules' "First full weekend in May"; it and the hours are on the New
  England QSO Party's page, fetched 2026-12-30, which shares the weekend: "May 1-2,
  2027", "Delaware QSO Party (17Z Saturday through 2359Z Sunday)".
- 7QP: rules and the State/County list from the 7QP consortium's own site
  (`7qp.org/new/Page.asp?content=rules`, coordinated by the Central Oregon DX
  Club), read verbatim 2026-07-26 — headed "2026 Rules", dated 02/09/2026; the
  full record is [`sevenqp_rules.md`](research/sevenqp_rules.md). The Cabrillo
  `CONTEST:` header comes from WA7BNM under Article 1's exception. **WSJT modes
  are barred by name** (`excludedModes` FT8 and FT4, 2026-12-02): "WSJT modes
  do not support the 7QP exchange, so are not allowed". A contact in a mode
  that is "not allowed" is not a contest QSO, so 7QP's own Cabrillo file leaves
  it out (`cabrilloOmitsExcludedModes`, the same day; the ADIF keeps it). Re-read
  that day: the rules are unchanged, the footer now reads "Site last updated
  on: September 10, 2026", and no 2027 edition is posted, nor on 2026-12-30. The
  2027 date is the rules' "first Saturday in May", confirmed by the New England
  QSO Party's page, which prints "May 1-2, 2027" and lists 7QP on that weekend.
- KYQP: the Kentucky Contest Group's 2027 rules, headed "(Draft, we welcome your
  comments!)", from kyqsoparty.org/rules, read verbatim 2026-12-30
  ([`kyqp_rules_2027.txt`](research/kyqp_rules_2027.txt)). Nothing the app scores
  differs from the page of 2026-07-26. The start may still move to 10 or 11 AM
  EDT. The full record is [`kyqp_rules.md`](research/kyqp_rules.md).
- INQP: rules and county list from the Hoosier DX and Contest Club's own site,
  read verbatim 2026-07-26, still headed 2026 on 2026-12-30; the home page has the
  2027 date, "May 1-2, 2027"
  ([`inqp_page_2027.txt`](research/inqp_page_2027.txt)). The full record is
  [`inqp_rules.md`](research/inqp_rules.md).
- New England QSO Party: rules and the 68-multiplier list from neqp.org, read
  verbatim 2026-07-26 and unchanged on 2026-12-30 ("Last updated 4/27/2026"); the
  home page has the 2027 date and both legs
  ([`newenglandqp_page_2027.txt`](research/newenglandqp_page_2027.txt)). The full
  record is [`newenglandqp_rules.md`](research/newenglandqp_rules.md).
- IN7QPNE (the combined May-weekend entry) has no sponsor of its own: its
  counties, bands and modes are generated from the four bundled member
  definitions by [`gen_in7qpne.py`](research/gen_in7qpne.py), and the shared
  log rests on the New England rules' own sentence permitting it. Its bands are
  the members' union, so 33 cm and 23 cm arrived with Delaware's on 2026-12-02;
  its window follows the members', May 1–2, 2027, and the generator asserts all four
  share it. The generator now walks every band the app has and asserts no member band
  can fall out of the union.
- FQP: rules, both county lists, the Cabrillo specification and the Spelling Bee
  calls all from the Florida Contest Group's own site, read verbatim
  2026-07-26 — **the first party in six whose Cabrillo header needs no WA7BNM
  exception**, because the sponsor publishes its own spec, and it says
  `FCG-FQP`. The county list is parsed twice, from the live table and the
  printable PDF, and required to agree; they do on all 67 once one typographic
  difference is normalised. *Retrieval note:* the spot hub serves Florida as
  `flqp`, not `fqp`. *The 2027 date* is the rules' "Starts the last Saturday of
  April" and the home page's own countdown to 2027-04-24 16:00Z, which agree
  ([`fqp_countdown_2027.txt`](research/fqp_countdown_2027.txt), 2026-12-30); the
  rules still name 2026's dates. That hub prefix is the third party after California and Ontario where the hub
  prefix is not the party id.
- POTA support — the ADIF 3.1.4 `POTA_REF`/`MY_POTA_REF` fields and the
  POTARef grammar (adif.org/314/ADIF_314.htm), POTA's own ADIF and
  park-to-park references (docs.pota.app), and the park list served by
  `api.pota.app/program/parks/US` (12,938 parks; `HEAD` answers 403, which
  is why the client re-downloads weekly rather than probing freshness). All
  verified 2026-08-05 and banked verbatim in
  [`research/pota/SOURCES.md`](research/pota/SOURCES.md). The export
  duplicates a record per park pair because POTA's park-to-park page
  requires it for n-fer credit, not because ADIF asks for it — ADIF's own
  field is a comma list.
- POTA spotting — the contract of `POST api.pota.app/spot` is taken from
  pota.app's own "Add Spot" form (`SpotForm` in the site's bundle: the seven
  JSON keys, no authentication, its callsign and reference regexes and its
  "Frequency in kHz (> 1000)" rule, the response being the board's list),
  because POTA's documentation describes the page and not the API — the same
  standard the hub's form markup is held to. Fetched 2026-08-15, quoted
  verbatim with live-board observations in
  [`research/pota/SOURCES.md`](research/pota/SOURCES.md) § "POTA spot API".
  No test post was made; a live send is confirmed by the response and two
  follow-up reads. The same `GET /spot/activator` list (row shape banked
  verbatim there, with the five-row fixture) is read back every minute as
  the band map's POTA hunting feed — `HEAD` is refused, so each poll is a
  plain GET.
- The POTA mode's rules — the 10-QSO single-UTC-day validity sentence, the
  required log fields, and "A separate log must be submitted for each park
  of the multi-park simultaneous activation"
  (docs.pota.app/docs/rules.html), and the submission file naming with its
  multi-state example `W8MSC@US-4239-20181231-US-MI.adi`
  (docs.pota.app/docs/activator_reference/submitting_logs.html) — both
  fetched 2026-08-25 and quoted verbatim in
  [`research/pota/SOURCES.md`](research/pota/SOURCES.md) § "POTA rules for
  the dedicated mode". Whether duplicate contacts count toward the ten is
  not published; the validity meter counts the stricter unique form and the
  open question is recorded there.
- The Special Event Station log — **has no sponsor and no rules of its
  own.** It is a general log for operating an event callsign, not any one
  event, so nothing in `Resources/Contests/specialevent.json` is a sponsor's
  rule: every band and mode is allowed, every contact is zero points, and a
  dupe is one call per band and mode, flagged and never blocked — the app's
  own choices, stated as such. What is sourced is what its export writes:
  the ADIF 3.1.4 definitions of `STATION_CALLSIGN` ("the callsign used over
  the air"), `OPERATOR`, `MY_STATE`, `MY_CNTY`, `MY_GRIDSQUARE`,
  `MY_CQ_ZONE`, `MY_ITU_ZONE` and `CONTEST_ID`, read verbatim from the QSO
  Fields table of adif.org/314/ADIF_314.htm (fetched 2026-12-03). The
  example the log was built for — ARRL's WAS-250 W1AW/Portable operator
  guidelines (W9JJ, PDF dated 2025-11-11, fetched 2026-12-03 from a club's
  copy and banked with its SHA-256) — is quoted as evidence of what an
  event coordinator asks of a logger, and is not enforced. Both, with three
  open questions (one ADIF file or one per band and mode; the "call sign of
  station location used"; whether the banked copy is ARRL's current one),
  are in [`research/specialevent/SOURCES.md`](research/specialevent/SOURCES.md).
- The W1AW states list in a Special Event Station log — the fifty
  callsigns are read by `gen_was250.py` from ARRL's *W1AW Portable Schedule -
  America250 WAS* (PDF dated 2026-12-22); the 2026 window, the 60 m exclusion
  and "Contacting W1AW/Portable stations in all 50 States" are from
  arrl.org/america250-was. Both fetched 2026-12-23, in section 3 of the same
  SOURCES.md. The list counts contacts; ARRL's credit is LoTW's.
- Callsign lookup — the QRZ XML Interface Specification v1.34 (the live
  server stamps 1.36; the version attribute is read as data), its
  session-key contract ("no guaranteed lifetime", cache-and-reuse, the
  `Session Timeout` and 24-hour `Connection refused` semantics), the
  non-subscriber Message, and the `country`-is-QSL-address /
  `land`-is-entity distinction (qrz.com/docs/xml/current_spec.html); and
  HamQTH's XML callbook — the one-hour session sentence, the required
  `prg` parameter and its error strings (hamqth.com/developers.php). Both
  fetched 2026-08-25, quoted verbatim in
  [`research/callbook/SOURCES.md`](research/callbook/SOURCES.md). QRZ's
  free-tier field set is officially unenumerated — recorded there as an
  open question; the app assumes nothing about it.
- DX cluster spotting — the `DX` command from the DXSpider User Manual v1.51
  ("frequency is in kilohertz"; "The callout will also be sent to you as
  proof of receipt", which is why the node's echo is the confirmation) and
  the AR-Cluster manual's DX page ("DX frequency callsign misc-info"). Both
  fetched 2026-08-15 and quoted in
  [`research/dxcluster-dx-command.md`](research/dxcluster-dx-command.md).
  Neither states a remarks length, so none is enforced.
- Band edges and ADIF band strings: the ADIF 3.1.4 Band Enumeration
  (adif.org/314/ADIF_314.htm), read 2026-07-24, cross-checked against
  47 CFR §97.301(a). Default per-band frequencies — used only for Cabrillo rows
  logged without CAT data — are the ARRL band plan's calling frequencies
  (arrl.org/band-plan, same date). 1.25 m is 222–225 MHz only: the US 219–220
  MHz point-to-point digital allocation is outside the ADIF band and is
  deliberately not loggable.
  33 cm (902–928 MHz) and 23 cm (1240–1300 MHz) come from the same ADIF table,
  read 2026-09-19; their default frequencies are the ARRL plan's weak-signal
  calling frequencies, 902.100 and 1296.100
  ([`research/band_plan_sources.md`](research/band_plan_sources.md), Source 5).
- Cabrillo's frequency column at 50 MHz and up is the band designator — `50`,
  `144`, `222`, `432`, `902`, `1.2G` — from the Cabrillo v3 QSO template ("freq is
  frequency or band", banked in
  [`research/cabrillo_qso_templates.txt`](research/cabrillo_qso_templates.txt)),
  which New York's own sample log confirms row for row. ADIF modes and submodes
  (FT4 under MFSK, PSK31 under PSK) are from the ADIF 3.1.4 enumerations, banked
  in [`research/adif_314_modes.md`](research/adif_314_modes.md).
- Band plan (the CW→phone crossovers that drive automatic mode switching):
  **47 CFR §97.305(c)**, the authorized-emission-types table, read 2026-07-25
  via Cornell LII because ecfr.gov 302-redirects to an interstitial;
  **§97.301(a)** for the one boundary §97.305(c) names without a number
  (80 m is 3.500–3.600 and 75 m 3.600–4.000 in ITU Region 2, so the crossover
  is 3600 kHz); and the **ARRL band plan** (arrl.org/band-plan, same date) for
  160 m alone, where §97.305(c) permits phone band-wide and so supplies no
  crossover — the plan reads "1.843-2.000 SSB, SSTV and other wideband modes".
  Excerpts banked in
  [`band_plan_sources.md`](research/band_plan_sources.md). The
  emission-type edges are used deliberately in place of §97.301(a)'s stricter
  license-class phone edges: the logger does not know the operator's class, and
  putting a radio in SSB is not itself an unlawful act. 30 m has an RTTY/data
  row and no phone row, so it is treated as CW throughout; 60 m, 1.25 m and
  70 cm have no defensible CW/phone split, and the mode is left alone there —
  on 60 m throughout, on 1.25 m and 70 cm below their FM edge, with one
  exception: FM, which the plan itself selects above that edge, is taken back
  to SSB below it.
  This table is **separate from the spot mode-inference table** in
  `SpotFilter`, on purpose — that one guesses what mode a cluster spot is in
  and is allowed to be wrong, this one decides what mode your radio is put in
  and is not.
  Where FM begins on 10 m, 6 m, 2 m, 1.25 m and 70 cm is the ARRL band plan's,
  by one stated rule — Source 6 of the same file.
- DC is accepted as a loggable state token (counted with states); strictly,
  KSQP rules enumerate 50 states — sponsors' checkers accept DC.
- State QSO Party Challenge: rules from the official 2026 PDF
  (stateqsoparty.com, fetched 2026-07-25, committed verbatim in
  `docs/research/`), scoring formula and award levels quoted in
  [`sqp_challenge_rules.md`](research/sqp_challenge_rules.md). The
  approved-contest resource is **generated** by
  [`gen_sqp_challenge.py`](research/gen_sqp_challenge.py) from the
  challenge's own calendar (fetched 2026-07-24) and homepage list (read
  2026-07-25), with hard assertions: 47 contests, 61 windows, 44 mapped to
  bundled parties. **Maine QSO Party is not on the 2026 approved list**
  (verified twice), so the dashboard shows MEQP logs but excludes them from
  challenge scoring, saying so. The calendar's NJQP row is known-wrong
  (Sep 19; the sponsor says Sep 12) — bundled sponsor schedules always
  supersede calendar dates, which are used only for parties this app has no
  rules for, labeled as calendar-sourced.

## Radio protocols — Elecraft voice memories

Extracted and reasoned about in
[`docs/research/k3_voice_keyer.md`](research/k3_voice_keyer.md). All fetched
2026-08-09.

- **K3S/K3/KX3/KX2 Programmer's Reference, Rev. G5, Feb. 20 2019** —
  <https://ftp.elecraft.com/KX2/Manuals%20Downloads/K3S&K3&KX3&KX2%20Pgmrs%20Ref,%20G5.pdf>
  Authority for every command byte and switch code: `SWT`/`SWH` Tables 7, 8 and
  8A, `RX`, `IC` Table 4, `OM`. The same revision the driver already cited for
  `IF`/`FA`/`MD`/`KS`/`KY`. Its `OM` entry reserves the K3's trailing dashes
  "for future module letters and product ID", which is why `parseOM` will not
  read a recorder-equipped K3 as a KX however those bytes are filled.
- **K3 Owner's Manual, Rev. D10** —
  <https://ftp.elecraft.com/K3/Manuals%20Downloads/E740107%20K3%20Owner's%20man%20D10.pdf>
  Front-panel semantics: what M1–M4 mean, and the `CONFIG:KDVR3` note that
  playing a transmit message asserts PTT by itself.
- **KDVR3 Option Installation, Rev. C** —
  <https://ftp.elecraft.com/K3S/Manuals%20Downloads/E740130%20KDVR3%20Option%20Installation%20Rev%20C.pdf>
  Authority for the K3's memory count: 2 banks of 4.
- **KX3 Owner's Manual, Rev. C5** —
  <https://ftp.elecraft.com/KX3/Manuals%20Downloads/E740163%20KX3%20Owner's%20man%20Rev%20C5.pdf>
  Two memories; played by tapping MSG then the digit.
- **KX2 Owner's Manual, Rev. B2** —
  <https://ftp.elecraft.com/KX2/Manuals%20Downloads/KX2%20owner's%20man%20B2.pdf>
  Identical two-memory behaviour.

The reference alone was not enough: it gives the switch codes but never says
what a switch *means*, and documents no memory counts at all. Selecting a KX
memory needs both — the owner's manual for the two-keystroke sequence, the
reference for each keystroke's code.

The N1MM Logger+ manual was read for interaction precedent and is cited in the
research file. Per Article 1 it is authority for nothing here, and no byte in
the driver comes from it.

## Radio protocols — keying a KX3 / KX2 over CAT

Why the portables are a separate radio in the catalogue, keyed through their own
keyer rather than on a control line. Reasoned about in
[`docs/research/kx_cw_keying.md`](research/kx_cw_keying.md), which also inventories
the KX-specific commands across the reference.

- **K3S/K3/KX3/KX2 Programmer's Reference, Rev. G5, Feb. 20 2019** (the revision
  the drivers already cite, banked in full as
  [`k3_programmers_reference_g5.txt`](research/k3_programmers_reference_g5.txt))
  — authority for every byte `ElecraftKXDriver` sends: `KY *[text];` ("0 to 24
  characters", and the `W` form that "will be delayed until the current message
  has been sent … e.g., KS (keyer speed)" — which is why the plain form is
  used); `KY;` answering "`KYn;` where n is 0 (CW text buffer not full) or 1
  (buffer full)"; `KS`; `RX;`. It is also the authority for the *absence* that
  drives the whole design: `CONFIG:PTT-KEY` appears in the K3's menu table
  (Table 5) and in neither KX table (6 and 6A). And its `TBX` entry — "GET only;
  KX3/KX2 only", counting characters "from KY packets" — is what establishes
  that a KX2 executes `KY` at all.
- **KX2 Owner's Manual, Rev. B2** —
  <https://ftp.elecraft.com/KX2/Manuals%20Downloads/KX2%20owner's%20man%20B2.pdf>
  (`Last-Modified` Mon 27 Mar 2023 18:52:53 GMT). Fetched 2026-08-22 and now
  **banked**, by script, as
  [`kx2_owners_b2_excerpts.txt`](research/kx2_owners_b2_excerpts.txt): the ACC
  jack pinout (tip = RX data, ring 1 = TX data, ring 2 = key *out*, sleeve =
  gnd), the KEY jack, and `MENU:CW KEY1` — whose `HAND` setting makes the KEY
  jack "an input for an external keying device (keyer, computer, etc.)", the
  sentence that establishes a KX *can* be line-keyed, just not over the cable
  the app opens.
- **KX3 Owner's Manual, Rev. C5** —
  <https://ftp.elecraft.com/KX3/Manuals%20Downloads/E740163%20KX3%20Owner's%20man%20Rev%20C5.pdf>
  (`Last-Modified` Thu 16 Nov 2017 01:06:57 GMT). Fetched 2026-08-22, banked as
  [`kx3_owners_c5_excerpts.txt`](research/kx3_owners_c5_excerpts.txt). Identical
  `CW KEY1` wording; ACC1 is the CAT port and ACC2 a keyline *output* plus a
  GPIO that can be a PTT input but never a CW key.

Both excerpt files are sliced out of `pdftotext -layout` output by
[`gen_kx_excerpts.py`](research/gen_kx_excerpts.py), with a fingerprint assertion
per passage, so no line of either was typed by hand (Article 2).

Two secondary sources were read, and neither is authority for anything
(Article 1). **RUMlogNG**'s documentation
(<https://dl2rum.de/RUMlogNG/docs/en/pages/CAT-CW.html>, fetched 2026-08-22) says
it keys such radios through "a CW keyer that can be controlled via the CAT
protocol" — the operator's pointer, and it named the mechanism to go and read in
the Programmer's Reference. **digirig.net** (fetched 2026-08-22) documents that a
Digirig Mobile's CAT port carries *either* TxD/RxD *or* RTS/DTR keying drivers,
set by solder jumpers that "can not be changed operationally" — which is why the
station this was written for has no control line reaching the radio at all.

## Radio protocols — Elecraft transmit control and line input

For recordings made on the Mac and played through a sound card into the radio
(Article 11 as amended 2026-08-15). Reasoned about in
[`docs/research/voice_transports.md`](research/voice_transports.md).

- **K3S/K3/KX3/KX2 Programmer's Reference, Rev. G5, Feb. 20 2019** (the
  revision the driver already cites, banked in full as
  [`k3_programmers_reference_g5.txt`](research/k3_programmers_reference_g5.txt))
  — authority for `TX;` ("Same as activating PTT or using the XMIT switch") and
  `RX;` ("Terminates transmit in all modes, including message play"), the two
  bytes `ElecraftK3Driver.setTransmit` sends. Fetched 2026-08-09.
- **K3 Owner's Manual, Rev. D10** (Aug. 24 2011) —
  <https://ftp.elecraft.com/K3/Manuals%20Downloads/E740107%20K3%20Owner's%20man%20D10.pdf>
  Fetched 2026-08-15; the passages the README's wiring steps rest on are banked
  as [`k3_owners_d10_voice_excerpts.txt`](research/k3_owners_d10_voice_excerpts.txt):
  LINE IN "should be connected to your computer's soundcard output",
  `MAIN:MIC SEL` = LINE IN or `MIC+LIN` ON, and the sound-card level "6 to 10 dB
  below the level at which the sound card's output stage starts clipping".
  The K3S, KX3 and KX2 manuals were **not** read for their audio input; the
  README says so rather than describing a jack it has not seen.

## Radio protocols — Flex transmit audio (DAX)

For recordings made on the Mac and streamed to a FLEX-6000/8000 as its own
transmit audio (Article 11 as amended 2026-08-15). Reasoned about, with the
open questions a bench has yet to answer, in
[`docs/research/voice_transports.md`](research/voice_transports.md). All
fetched 2026-08-15.

- **SmartSDR TCP/IP API wiki** — <https://github.com/flexradio/smartsdr-api-docs/wiki>
  (FlexRadio Systems' own GitHub organisation), pages `SmartSDR-TCPIP-API`,
  `SmartSDR-Ethernet-API`, `TCPIP-client`, `TCPIP-stream`, `TCPIP-dax`,
  `TCPIP-transmit`, `TCPIP-xmit`, `TCPIP-slice`, `TCPIP-sub`, `Boolean-State`,
  `SmartSDR-Status-Responses`, `Known-API-Responses`, banked whole as
  [`flex_smartsdr_tcpip_api_voice.txt`](research/flex_smartsdr_tcpip_api_voice.txt)
  (the wiki carries no revision or date). Authority for every command
  `FlexRadioDriver`'s transmit-audio path sends — `client udpport`, `dax audio
  set … tx=1`, `stream create type=dax_tx`, `stream remove`, `transmit set
  dax=`, `xmit`, `sub dax all` — the `R<seq>|<hex>|<message>` reply format, the
  reply codes it names for the operator, and UDP port 4991 for VITA-49.
- **FlexLib API v3.2.37** (FlexRadio Systems, © 2012-2017; `DAXTXAudioStream.cs`,
  `Radio.cs`, `Slice.cs`, `Vita/*.cs`), read from the versioned copy at
  github.com/KevinSShaffer/JJFlexRadio (`FlexLib_API_v3.2.37/`) — the
  manufacturer's own client, and the only primary source for the packet a
  client sends *to* the radio. Banked as constants and line numbers, not code,
  in [`flexlib_3_2_37_dax_tx_excerpts.txt`](research/flexlib_3_2_37_dax_tx_excerpts.txt):
  header bits, OUI `0x001C2D`, information class `0x534C`, packet class
  `0x03E3`, 128 stereo float32 frames per packet, 263 words, sequence mod 16,
  big-endian throughout — `FlexDAXPacketizer` byte for byte
  (`FlexDAXPacketizerTests`).
- **FlexRadio Community, Steve-N5AC (Community Manager, admin), September 2014**
  — <https://community.flexradio.com/discussion/6346756/what-are-the-audio-stream-specifications-for-dax-and-how-do-they-compare-to-vac-in-the-3000-5000>
  Authority for the sample rate (24 ksps) and format (stereo IEEE-754 float32,
  0 dBFS = 1.0) of DAX audio over the API, quoted in
  [`flex_dax_audio_format_staff_answer.txt`](research/flex_dax_audio_format_staff_answer.txt).

Two working third-party clients (nDAX, FT8CN) were read as **hints only** for
the order in which the wiki's commands are issued; no byte comes from either,
and `voice_transports.md` says where they were consulted.

- **WSJT-X UDP message protocol** (FT8/FT4 link): `Network/NetworkMessage.hpp`
  from the WSJT-X source repository (sourceforge.net/p/wsjt/wsjtx, master,
  fetched 2026-12-06), banked unchanged as
  [`NetworkMessage.hpp`](research/wsjtx/NetworkMessage.hpp). Its leading
  comment is the protocol's own definition: the magic number, schema
  negotiation, every message's field list and type numbers, and which
  Configure fields mean "no change". `WSJTXMessage` follows it field for
  field. The Qt wire forms (`bool`, `QByteArray`, `QTime`, `QDate`,
  `QDateTime`) are in
  [`qt-datastream-format.md`](research/wsjtx/qt-datastream-format.md): Qt's
  documentation page lists the types but prints no layouts, so they come from
  qtbase 5.15's own `qdatastream.cpp` and `qdatetime.cpp` (fetched
  2026-12-06). `QColor`, which Highlight Callsign carries, is from qtbase
  5.15's `qcolor.cpp` (its stream operators, `invalidate()`, `setRgb`) and
  `qcolor.h` (the `Spec` enum), fetched 2026-12-06, in the same file; which
  of its two wire forms WSJT-X's stream versions take is read from qtbase
  5.15's `qdatastream.h` (the `Version` enum's values), banked unchanged as
  [`qdatastream.h`](research/wsjtx/qdatastream.h), fetched 2026-12-06. The
  highlight colours themselves are the band map's system grey, red and blue
  as AppKit reports them in the light appearance (`SpotStatus.highlight`).
  Nothing was captured from a running WSJT-X.
- **DX Lab Commander protocol, WSJT-X's side** (FT8/FT4 radio link):
  `Transceiver/DXLabSuiteCommanderTransceiver.cpp` and `.hpp` from the WSJT-X
  source repository (sourceforge.net/p/wsjt/wsjtx, master, fetched 2026-12-06),
  banked unchanged as
  [`DXLabSuiteCommanderTransceiver.cpp`](research/wsjtx/DXLabSuiteCommanderTransceiver.cpp).
  Every command literal WSJT-X writes (`CmdGetFreq`, `CmdGetTXFreq`,
  `CmdSendSplit`, `CmdSendMode`, `CmdSendTx`, `CmdTX`, `CmdRX`, `CmdSetFreq`,
  `CmdSetFreqMode`, `CmdSetMode`, `CmdQSXSplit`, `CmdSplit`), the
  `<name:len>value` parameter tokens, the reply tags it accepts (`CmdFreq`,
  `CmdTXFreq`, `CmdSplit`, `CmdMode`, `CmdTX` with `ON`/`OFF`), its mode names
  (`map_mode`, `get_mode`) and its frequency form (kHz, three decimals, read
  back with the C locale) are from that file. `CommanderProtocol` follows it.
  Nothing was captured from a running WSJT-X or Commander.
- **WSJT-X's logging settings and the decode list's contact line**: WSJT-X
  3.0.2's own source (github.com/WSJTX/wsjtx, tag v3.0.2 — `widgets/logqso.cpp`,
  `widgets/mainwindow.cpp`, `Configuration.ui`, `Configuration.cpp`, read
  2026-12-07), recorded as facts with line numbers in
  [`wsjtx_3_0_2_logging_and_status_excerpts.txt`](research/wsjtx/wsjtx_3_0_2_logging_and_status_excerpts.txt).
  From it: that a plain FT8 contact is logged without WSJT-X's Log QSO window
  only with **Log automatically** on and **Contesting only** off (the README's
  and the Setup pane's instruction); that Status's Tx Message is the message
  being or last transmitted, `TUNE` while tuning; and the shapes of the
  standard messages `DigitalProgress` names (grid, report, `R` + report,
  `RR73`/`RRR`, `73`). A message of any other shape is shown unnamed.
- **Answering a needed station's CQ**: what WSJT-X 3.0.2 does with a Reply, and
  that it takes a compound call such as `W1AW/5TX` whole, from its own source
  (tag v3.0.2, read 2026-12-29), recorded in
  [`wsjtx_3_0_2_reply_excerpts.txt`](research/wsjtx/wsjtx_3_0_2_reply_excerpts.txt).
  That the app waits for the operator's press is ARRL's WAS rule 3, quoted in
  [`SOURCES.md`](research/specialevent/SOURCES.md) section 4.
- **Several WSJT-X at once**: that each sends its application name as its id,
  `WSJT-X`, or `WSJT-X - <rig name>` when started with `--rig-name`, is WSJT-X
  3.0.2's own source (tag v3.0.2, read 2026-12-29): `main.cpp` lines 142–153 and
  206, and `widgets/mainwindow.cpp` line 549. That an AetherSDR rigctl port is
  bound to one slice and makes it the transmit slice when keyed is AetherSDR's
  source (tag v26.12.4, read 2026-12-29): `src/core/CatPort.cpp` line 203, and
  `RigctlProtocol::cmdSetPtt` in `src/core/RigctlProtocol.cpp`. Observed
  2026-12-29 with two running (WSJT-X 3.0.2, AetherSDR, FLEX-6400): both linked,
  one decoding 14.074 MHz and the other 7.074. No answer from the second was
  observed.
- **What Setup says for each slice**: AetherSDR's user guide at tag v26.12.4
  (read 2026-12-29), `docs/user/docs/wsjt-x-integration.md` — the slice in DIGU,
  Rig `Hamlib NET rigctl`, a Network Server of `127.0.0.1` and the CAT port, PTT
  `CAT`, Input `AetherSDR DAX 1` and Output `AetherSDR TX`, and for a WSJT-X per
  slice its example of ports 4532 and 4533 on slices A and B with DAX 1 and 2.
  Its `cat-control.md` says the ports are the operator's to assign, so they are
  fields in Setup. The heartbeat's 15 s is `NetworkMessage.hpp`, `pulse`. That
  macOS ignores the arguments a sandboxed app passes to a program it opens is
  Apple's `NSWorkspace.h` (macOS SDK, on `NSWorkspaceOpenConfiguration
  .arguments`).
- **Starting a WSJT-X with a rig name**: that a script runs outside a sandboxed
  app's sandbox when the operator has put it in the app's Application Scripts
  folder, which the app may read and not write, is Apple's `NSUserScriptTask.h`
  (macOS SDK, read 2026-12-29). Tried 2026-12-29 on macOS with throwaway
  programs: a sandboxed app ran such a script, the program it opened received
  `--rig-name=SliceB`, the same argument given through `NSWorkspace` did not
  arrive, and writing to the folder was refused. Used with WSJT-X
  3.0.2 on 2026-12-30: the operator reported that Connect started both slices'.

## Radio protocols — Flex RTTY mode

Typing `RTTY` selects the radio's own RTTY mode (`slice set <n> mode=RTTY`,
since 2026-12-10, on the operator's instruction; before, the lower data mode
`DIGL`, which still works when picked by hand). All fetched 2026-12-10 and
quoted in [`flex_rtty_mode.md`](research/flex_rtty_mode.md), **verified:
partial**:

- **SmartSDR TCP/IP API wiki, `TCPIP-slice`** —
  <https://github.com/flexradio/smartsdr-api-docs/wiki/TCPIP-slice>: the
  `rtty_mark` (0-4000 Hz) and `rtty_shift` (0-2000 Hz) set parameters, read as
  status keys under the same names (the page lists no RTTY status keys; the
  operator's radio reported them under these names on the bench,
  2026-12-10). The app never sets them.
- **SmartSDR-Supported-Modes** — `rtty`, "Special DIGU mode for ASFK RTTY"
  ([`flex_smartsdr_supported_modes.txt`](research/flex_smartsdr_supported_modes.txt)).
- **FlexRadio Community, Mike-VA3MW (FlexRadio Employee / Administrator),
  February 2019 and September 2021, and Tim W4TME (FlexRadio Employee /
  Administrator), October 2015**: the slice's indicated frequency is the mark;
  mark and shift default to 2125 and 170 Hz; transmit audio comes over DAX;
  `DIGL` is the alternative. Authority for `RTTYDialRelation.markIsDial` and
  the 2125 / 170 defaults in `FlexRadioDriver`.
- **Silent transmit: another program's DAX transmit stream** — the operator's
  bench, 2026-12-10 (Flex with AetherSDR as the GUI client, builds 4458c0f and
  ae9fb8f): with AetherSDR's DAX Audio **TX stream** toggle at *Selected* the
  radio keyed for this app and put out 0 W; at *Not selected* it put out
  power. The README's instruction rests on this bench. Agreeing with it, the
  GUI program's own documentation (AetherSDR,
  `docs/user/docs/dax-virtual-audio.md`, and its issue 7407 — not FlexRadio's),
  read 2026-12-10 through a summarising fetch tool, to be re-read before it is
  relied on. Quoted in [`flex_rtty_mode.md`](research/flex_rtty_mode.md).

Open: where the mark sits in the audio and the tone sense (the app takes the
mark at 2125 Hz, lower sideband — confirmed only when a tuned signal decodes)
and the mode token's case.

## Radio protocols — Flex voice modes (2026-12-17)

Which slice modes are voice modes for the recordings gate
(`FlexRadioDriver.appRawMode`), from **SmartSDR-Supported-Modes**
([`flex_smartsdr_supported_modes.txt`](research/flex_smartsdr_supported_modes.txt),
fetched 2026-12-09): `usb` "Upper sideband" → USB, `lsb` "Lower sideband" →
LSB, `am` "Amplitude Modulation" and `sam` "Synchronous Amplitude Modulation"
→ AM, `fm` "Narrow band frequency modulation (5kHz)" and `nfm` "Narrow band
frequency modulation (3kHz)" → FM. Not voice: `cw`, `digl`, `digu`, `rtty`,
`dfm` "Digital frequency modulation", and the `fdv` waveform. `DSB` is not on
the page: it is left as the radio names it, and refused. A slice whose mode
the radio has not yet said is not published (review G1, 2026-12-17; it was
published as USB). How SmartSDR reports a slice whose status arrives without a
mode is not documented on the banked pages.

## Message defaults — RTTY

- **The RTTY message set's defaults** (`MessageSets.rttyDefaults`, the
  Messages editor's RTTY tab): Ed Muns W0YK's "Tips to Improve Your RTTY
  Contest Performance" (Contest University, 15 May 2025,
  contestuniversity.com), slides 20, 22–24, 26 and 27, read on the page
  2026-12-10 — the basic sequence (`RU NW6P NW6P CQ`, `AA5AU AA5AU`, `AA5AU
  599 CA CA`, `[NW6P] TU 599 LA LA`, `[AA5AU] TU NW6P CQ`), his own Roundup
  keys, and "599, not 5NN", "Serial number twice", "Space (not hyphen)",
  "Omit 'DE'", "'CQ' at end of CQ message". rttycontesting.com's WriteLog
  and Roundup message pages, read through a summarising fetcher the same day,
  agree and are corroboration only. Banked, with every message quoted and the
  slide each default comes from, in
  [`rtty_message_practice.md`](research/rtty_message_practice.md). No party
  or contest file carries the defaults: they reach a log through a fallback
  worked out from the contest's CQ word and the exchange its side sends.

## Radio protocols — RTTY on the Elecraft radios and the QMX (sources banked; the QMX built on them below)

Fetched 2026-12-17 from the makers' own sites and sliced, never retyped, by
[`gen_rtty_manual_excerpts.py`](research/gen_rtty_manual_excerpts.py), which
asserts a fingerprint in every passage:

- **K3 Owner's Manual, Rev. D10** —
  [`k3_owners_d10_data_excerpts.txt`](research/k3_owners_d10_data_excerpts.txt):
  LINE IN / LINE OUT; the data modes, where in AFSK A "The VFO displays the
  RTTY mark frequency, and LSB is “normal”" and FSK D "is identical to AFSK A,
  except that Direct modulation is used"; text decode and CW-to-DATA.
- **K3S Owner's Manual, Rev. A1** —
  [`k3s_owners_a1_data_excerpts.txt`](research/k3s_owners_a1_data_excerpts.txt):
  the same, plus the USB port's built-in sound card and that a plug in
  LINE IN overrides it.
- **KX2 Owner's Manual, Rev. B2** and **KX3 Owner's Manual, Rev. C5** —
  [`kx2_owners_b2_data_excerpts.txt`](research/kx2_owners_b2_data_excerpts.txt),
  [`kx3_owners_c5_data_excerpts.txt`](research/kx3_owners_c5_data_excerpts.txt):
  FSK D, and AFSK A where "The VFO is tuned to the mark frequency. Lower
  sideband is the default."
- **QMX operating manual, firmware 1_04_004** —
  [`qmx_operation_1_04_004_digi_excerpts.txt`](research/qmx_operation_1_04_004_digi_excerpts.txt):
  the USB sound card and serial port, Digi mode's sideband setting (upper by
  default), and that FSK signals want Digi mode. Extended 2026-12-17 (same
  PDF, same script) with the rest of the Digi menu (VOX, the rise and fall
  thresholds, "Minimum samples" — "there will be 100 measurements of the
  audio frequency, per second" — discard, TX shift), the SSB menu's audio
  input, the mode characters ("D: Digi mode"), IQ mode, the sound card's
  format ("24-bit Stereo 48ksps"), and the Input Analysis demonstration of
  100 frequency measurements a second.

The CAT commands (`MD`, `DT`, `KY`, `TB`, `TT`, `TQ`) are in the Programmer's
Reference, Rev. G5, banked in full already; G5 was still the current revision
on Elecraft's page on 2026-12-17. Not answered by any of these, and left to
the bench: how a `KY` message ends in FSK D, which characters `KY` sends in
RTTY, whether `TB` echoes sent text, and whether the mark and shift setting
can be read over CAT.

## Radio protocols — KX3 / KX2 RTTY, the radio's own modem (2026-12-17)

`ElecraftKXDriver` conforms to `TextModemCapable`. The radio sends and reads
RTTY in DATA, sub-mode FSK D. The app hands it text over the one CAT cable and
reads back the decode. There are no tones and no sound card. Every fact and
every open question is in [`kx_rtty.md`](research/kx_rtty.md), which is
**verified: partial**. The note was written without a radio, so none of it
has been tried on the air.

- **Programmer's Reference, Rev. G5**, banked in full. The bytes and the
  wording behind them:
  - `MD6;` then `DT2;` selects FSK D: "Use DT only when the transceiver is in
    DATA mode". `DT;` is polled only there.
  - `KY` packets of 0 to 24 characters carry the text. `TT` says "see the KY
    <text>; command for sending ASCII data as CW, RTTY, or PSK31".
  - `TB` gives the transmit count and the received text, and `TQ` says
    keyed or not.
  - `TX` "is ignored in these modes", so it is never written for text.
  - Esc writes `^D` ("Quickly terminates transmission; use with CW-to-DATA")
    and then `RX;` ("Terminates transmit in all modes").
  - Whether a KX's `IF` carries the sub-mode is unsettled ("K3 \*"), so the
    `IF` digit is not read.
  - `MD` "9 (DATA-REV)", which `IF`'s mode field reports ("operating mode
    (see MD command)"): the modem's mode is DATA (6) with `DT2`, and in 9 it
    is withheld and sends nothing. The reversed pair is AFSK A/FSK D (`MD`,
    note 2), and `MD6` selects DATA normal.
  - In DATA the poll asks `DT;` before `KY;`, and every modem packet with
    more behind it ends `IF;DT;KY;`: a packet is released only after a mode
    read newer than the packet before it (Review Focus 4) — an `IF`, a
    `DT` and a `KY0;` each answering a query written after that packet.
    The session places every reply by the query it answers, since the radio
    answers in the order asked; a `TB` or `TQ` asked before the last
    packet can neither lower the count the bound covers nor end the message
    (review Important 1 and Minor 3, 2026-12-17).
  - `MD` note 2 pairs "the K3's data sub-modes" for norm/rev, so `MD6;`
    normalises only the pair in effect when it lands; whether a KX pairs
    them the same way is not banked, and `MD6;DT2;` is kept (kx_rtty.md,
    question 10).
  - `TB`'s `t` "can be 0-9; if there are more than 9 characters remaining to
    be sent, then t will be 9", and "After the K3 responds to a TB command,
    it clears the RX count to zero" — so the first `TB` after the pane shows
    is the flush, and is dropped.
  - `KS` "nnn is 008-050": the slowest speed a message's bound assumes
    before the radio reports one.
- **KX2 Owner's Manual, Rev. B2, and KX3 Owner's Manual, Rev. C5** — the data
  excerpts banked above:
  - FSK D: "Tap DATA … rotate OFS/B", and "Hold TEXT to turn on text decode".
  - "170 Hz shift … 45 baud".
  - The 4-second idle time after sending, which a message's bound allows for.
  - "VOX is always ON in PSK-D and FSK-D modes" (KX2 B2 excerpt, line 146).

Open, and named in the note with the bench steps that settle each one:

- How a `KY` message ends in FSK D.
- Whether `^D` jumps the queue.
- Which characters `KY` sends in RTTY. The modem is handed only A–Z, 0–9,
  space and `/ ? . , -`.
- Whether `TB` echoes sent text. Nothing read while keyed is taken as
  received.
- Whether a KX's `IF` carries the sub-mode.
- What the VFO shows in FSK D. It is taken to be the mark, as the manuals
  say for AFSK A.
- Whether `MENU:ALT MD` ("The sideband can be reversed") is DATA-REV, so
  that `IF` reads 9. DATA-REV itself is readable over CAT (G5 `MD`); an
  earlier text here said the reversal could not be read at all, which no
  banked source says.
- Whether `KY` text in FSK D leaves at 45.45 baud or at the keyer speed. G5
  heads `KY` "CW or CW-to-DATA Keying from Text". A message's bound allows
  the larger of the two times, armed again on each sign of progress.
- The `KY` buffer's size, and whether `RX;` or a mode change empties it
  (question 11, the K3 review's I2, 2026-12-17). So a mode change
  mid-message is claimed only to stop the app handing over more, and is
  answered with `RX;` alone: `KY ^D;` is not written to a radio that has
  left FSK D, G5 saying of `^D` only "use with CW-to-DATA". The start
  deadline runs from the first packet (the K3 review's K2); a first packet
  that never goes fails with what the radio said.

## Radio protocols — KX3 / KX2 RTTY, this app's tones in AFSK A (2026-12-18)

`ElecraftKXDriver` also conforms to `RTTYTonesCapable`: a second road beside
the radio's own modem, chosen by the operator and never fallen back to. The
radio is in DATA, sub-mode AFSK A, heard at its PHONES jack and sent tones at
its MIC jack through a sound card, keyed by `TX;`/`RX;`. Every fact and open
question is in [`kx_rtty.md`](research/kx_rtty.md) (**verified: partial**;
untried on a radio).

- **Programmer's Reference, Rev. G5**: `DT` "1 (AFSK A)" after `MD6;`; `TX`
  "Applies to all modes except direct data, i.e. FSK-D and PSK-D".
- **KX2 Owner's Manual, Rev. B2**, and **KX3 Owner's Manual, Rev. C5** — the
  same two PDFs fetched 2026-12-17; further passages sliced from them on
  2026-12-18 by `gen_rtty_manual_excerpts.py` into
  [`kx2_owners_b2_data_excerpts.txt`](research/kx2_owners_b2_data_excerpts.txt)
  and [`kx3_owners_c5_data_excerpts.txt`](research/kx3_owners_c5_data_excerpts.txt):
  - "For audio-based RTTY, you can also use AFSK A mode … The VFO is tuned
    to the mark frequency. Lower sideband is the default."
  - `MENU:ALT MD`: "AFSK A and FSK D use LSB. ALT selects the other sideband
    (data reverse)".
  - `MENU:PITCH`: "In FSK-D mode (RTTY), the mark tone is 915 Hz (fixed)".
  - `MENU:VOX MD` and the alert *CONNECT DATA IN TO MIC JACK*.
  - KX3 C5, PITCH: "Mark or center pitch is shown in some data modes."

Open, and named in the note with the bench steps that settle each:

- The AFSK A mark tone. The app's tones are 915 / 1085 Hz, **inferred** from
  FSK D's stated 915 Hz and "Like FSK D, AFSK A provides a dual-passband
  RTTY filter"; no banked source states it for AFSK A.
- The receive level at the PHONES jack, which follows the AF gain knob.
- Whether `TX;` keys the radio in AFSK A with VOX off for data.

## Radio protocols — QMX RTTY, heard (2026-12-17)

`QRPLabsQMXDriver` states RTTY tones and is heard through the QMX's own USB
sound card, chosen as **Radio audio in**; nothing was sent to it until the
next section. Each fact,
and each open question, in [`qmx_rtty.md`](research/qmx_rtty.md),
**verified: partial**:

- **QMX CAT programming manual, firmware 1_04_004** (banked in full):
  `Q1` "Get sideband; 0 = USB, 1 = LSB" — asked on every poll, never set;
  `MD` "6 (FSK)… 9 (FSR/FSK Reverse)", and 8 "activates SWR Tune mode", which
  withdraws the relation; `TA` "The actual transmission RF
  frequency is the USB Dial frequency plus the specified audio frequency" —
  the sense the mark arithmetic rests on.
- **QMX operating manual, firmware 1_04_004** (the excerpts above): Digi
  menu "Sideband", "Normally Upper Sideband (USB) is used for all digital
  modes" — the words the operator is shown on the lower sideband.
- **The design (2026-12-09)**: "QMX: upper sideband, so the mark is the
  higher tone and mark = dial + mark tone", so the tones are mark 2295 Hz,
  space 2125 Hz, and the mark is 2295 Hz above the dial. The modem was shown
  by test to send and read that way round (`RTTYMultiReceiverTests`).

Open, and named in the research file: the shape of the `Q1` reply — the
manual prints none, and `Q10;` / `Q11;` is inferred from the Gets it does
show (`SR`: "an answer of SR1; indicates…"); that `IF`'s mode digit 6 is what the
radio's own display calls Digi mode; which of the sound card's two channels
carries the receiver; and whether a QMX can send 45.45-baud RTTY at all
from tones it measures about 100 times a second — the bench that sending
waits for. No firmware after 1_04_004 was looked for (no network in this
change).

## Radio protocols — QMX: RTTY tones and phone recordings sent, keyed over CAT (2026-12-17)

`QRPLabsQMXDriver` is `TransmitControlCapable`: this app's RTTY tones and its
phone recordings are played into the QMX's USB sound card and the radio is
keyed around them over CAT. The operator asked for both on 2026-12-17 ("both
for QMX"), before the bench the plan gated it on, which could not run until
the code existed. **verified: partial** — neither is tried on the air; the
bench and what to do if it fails are in [`qmx_rtty.md`](research/qmx_rtty.md)
and the README.

- **QMX CAT programming manual, firmware 1_04_004** (banked in full): `TX`
  "Command TX; immediately puts the radio into transmit mode. It is
  equivalent to TQ1;"; `RX` "Command RX; immediately puts the radio into
  receive mode. It is equivalent to TQ0;" — the key and the unkey, the
  bytes the driver already sent for a linked program, which now go through
  the one CAT key; `QB` "if in transmit mode, if there is no CAT command for
  a specified timeout, QMX automatically returns to receive mode" — why the
  twice-a-second poll matters while keyed.
- **QMX operating manual, firmware 1_04_004**
  ([`qmx_operation_1_04_004_digi_excerpts.txt`](research/qmx_operation_1_04_004_digi_excerpts.txt)):
  the USB connector, "both a USB sound card (24-bit 110dB 48ksps) and a
  Virtual COM Serial port"; Digi menu "VOX" — OFF "requires a CAT command
  from the PC host application … in order to enable the transmitter", ON
  lets "Any incoming audio from the PC … operate the Transmit/Receive
  switch", and "If using VOX, you will also need to disable the CAT timeout
  feature"; "the transceiver must be put into DIGI mode before attempting
  digital transmissions … otherwise they're just ignored"; SSB menu
  "Input" — "USB: The QMX built-in USB soundcard receiving audio from a host
  PC", and "Auto", which routes the microphone "unless the transceiver is
  switched into transmit by a TX; or TQ1; CAT command". USB Audio menu "PTT
  from DTR" ([`qmx_operation_1_04_004_excerpts.txt`](research/qmx_operation_1_04_004_excerpts.txt),
  passage 2): "the same effect as pressing the actual PTT key".

Not banked, and said so in the README rather than written from memory:
whether the QMX has VOX for its SSB modes; the menu passage the Digi VOX text
points to for the CAT timeout; any drive level for a computer's audio.
The linked program's own key (`ProgramTransmitCapable`) is gone from this
driver: Article 11 keys a radio that has `TransmitControlCapable` for a
linked program through that, and the controller already did
(`RadioController.keyRelay`), so it would have been a second path nothing
called. The bytes WSJT-X's transmit produces are unchanged.

## Radio protocols — Elecraft RTTY: the K3 with this app's modem, AFSK A (2026-12-17)

`ElecraftK3Driver` is `RTTYTonesCapable`: the K3 in DATA with the AFSK A
sub-mode, heard through LINE OUT into a sound card and sent this app's tones
into LINE IN, keyed with the `TX;`/`RX;` recordings already use.
**verified: partial** — not tried on the air; the table, the open questions
and the bench are in [`k3_rtty.md`](research/k3_rtty.md).

- **Programmer's Reference, Rev. G5** (banked in full): `DT` "0 (DATA A),
  1 (AFSK A), 2 (FSK D), or 3 (PSK D)", "Use DT only when the transceiver is
  in DATA mode" — `RTTY` is `MD6;DT1;MD6;` (the trailing `MD6;`: `MD` note
  2, "The norm/rev conditions for the K3's data sub-modes are handled in two
  pairs", so DATA after the sub-mode sets its own pair normal — review
  Minor 2, 2026-12-17), and a linked program's `DIGI` is
  `MD6;DT0;MD6;` (it was `MD6;`, then `MD6;DT0;`; the trailing `MD6;`, on the
  same note-2 grounds, sets the DATA A/PSK D pair normal — fix 6 review,
  Minor 3, 2026-12-17); `IF` field `d`, "K3 Extended RSP format (K31):
  DATA sub-mode, if applicable", read at index 34 — and "Basic RSP format:
  always 0", why `K31;` is asked again on the first `IF`, and written again
  (at most twice) when an `IF` asked after RTTY's `MD6;DT1;`/`DT2;` still
  reads DATA with `d` 0 (review Minor 1, 2026-12-17); `MD` "9
  (DATA-REV)", withheld; `TX` "Applies to all modes except direct data, i.e.
  FSK-D and PSK-D … the TX command is ignored in these modes", why FSK D and
  PSK D are withheld.
- **K3 Owner's Manual, Rev. D10**
  ([`k3_owners_d10_data_excerpts.txt`](research/k3_owners_d10_data_excerpts.txt)):
  AFSK A "The VFO displays the RTTY mark frequency, and LSB is “normal”" —
  the relation `.markIsDial(audio: .lower)` and the tones 2125 / 2295; DATA A
  "displays the suppressed-carrier frequency"; LINE OUT "Normally, the left
  channel is main receiver audio … post-AGC but pre-AF-gain" — so on a K3 the
  first channel the capture decodes is the main receiver; `CONFIG:LIN OUT`,
  `MAIN:MIC SEL`, and setting the MIC level by the ALC meter in AFSK A.
- **K3S Owner's Manual, Rev. A1**
  ([`k3s_owners_a1_data_excerpts.txt`](research/k3s_owners_a1_data_excerpts.txt)):
  the USB port's "line-level audio input/output (audio is digitized by the
  KIO3B’s USB interface)", with `CONFIG:RS232` on USB. Described in the
  README from the manual alone; no K3S tried.

Not banked, and said so: whether the mark/shift setting ("Hold PITCH to view
and change the received mark tone and shift") can be read over CAT — G5 has
no such command — and whether 2125 Hz is among its choices (D10 names only
"The lowest mark tone selection (915 Hz)"). The README asks for mark 2125,
shift 170. `ElecraftProtocol` and the KX driver are unchanged.

## Radio protocols — Elecraft RTTY: the K3's own modem, FSK D over `KY` / `TB` (2026-12-17)

`ElecraftK3Driver` is also `TextModemCapable`: the K3 in DATA with the FSK D
sub-mode, text handed over as `KY` packets and the decode read with `TB`,
beside the app's AFSK A road and chosen, never fallen back to. **The radio's
own modem is the default road** (design call 9); before this commit a K3 had
only the app's road. **verified: partial** — not tried on the air; the table,
open questions 5–13 and the bench are in [`k3_rtty.md`](research/k3_rtty.md).

- **Programmer's Reference, Rev. G5** (banked in full): `DT` "2 (FSK D)" —
  `RTTY` is `MD6;DT2;MD6;` on this road and `MD6;DT1;MD6;` on the app's; `IF` field
  `d` read at index 34, so an `IF` is a full mode read and no `DT;` is polled;
  `KY` "[text] is 0 to 24 characters", "KYn; where n is 0 (CW text buffer not
  full) or 1 (buffer full)", the blank form never `KYW`, "^D (EOT, ASCII 04)
  Quickly terminates transmission; use with CW-to-DATA" (Esc and the bound
  write `KY ^D;RX;`), and its prosign and command characters, which are never
  handed over; `TB` "rr is the count of received CW/data characters available
  (00-40)", "if there are more than 9 characters remaining to be sent, then t
  will be 9", "After the K3 responds to a TB command, it clears the RX count";
  `TT` "TB must be used rather than TT if a P3 panadapter is attached" — so
  `TT1;` is never written; `TQ` for the start and the end; `TX` "Applies to
  all modes except direct data, i.e. FSK-D and PSK-D" — so `TX;` is never
  written for text; `RX` "Terminates transmit in all modes"; `MD` "9
  (DATA-REV)" and note 2's "AFSK A/FSK D" pair — DATA-REV refused; `KS`
  "008-050" — the bound's slowest speed. Every reply is read against the
  query it answers (the radio answers in the order asked): a packet is
  released only by an `IF` and a `KY0;` asked after the packet before it,
  and a `TB` or `TQ` asked before the last packet can neither lower the
  count the bound covers nor end the message (review Important 1 and Minor
  3, 2026-12-17).
- **K3 Owner's Manual, Rev. D10**
  ([`k3_owners_d10_data_excerpts.txt`](research/k3_owners_d10_data_excerpts.txt)):
  "FSK D is identical to AFSK A, except that Direct modulation is used, via
  FSK IN, ASCII, or the keyer paddle … The text decoder can be used in this
  mode" — the dial taken as the mark, `.markIsDial(audio: nil)`; "To send,
  insert text into a “KY” command"; "Hold TEXT DEC, then select ON" — the
  README's step, since the app does not turn decode on; "the K3 will remain in
  a data idle state for about 4 seconds before dropping" — an empty buffer
  while keyed is not the end, and the bound's 10 s margin covers it; "send BT,
  which is not transmitted as data" — `=` (BT in `KY`) is not handed over.
- **K3S Owner's Manual, Rev. A1**
  ([`k3s_owners_a1_data_excerpts.txt`](research/k3s_owners_a1_data_excerpts.txt)):
  "Use VFO A to choose a data rate for AFSK A/FSK D (45/75 bps)" — 45 is
  assumed, and unconfirmed for the K3, whose D10 says only that "The DATA MD
  display also shows the data speed in bps on VFO A" (review K5; the README
  says so); ". . - - " (IMmediately exit) "is not transmitted as data" — not
  used.
- **The start deadline** (review K2, 2026-12-17): four polls from the first
  packet, not from the key; a first packet that never goes fails four polls
  after the key with what the radio said (`KY1;` asked after the key — the
  buffer full; a fresh `IF` in FSK D with no room; or no fresh mode read).
  No source sets the four polls; it is this app's.

Not banked, and said so: how a message ends in FSK D (`TQ` and `TB`'s `t`
through the idle), whether `^D` jumps a full buffer, which characters `KY`
sends in RTTY, whether `TB` echoes sent text, whether `KY` text goes at 45.45
baud or at the keyer speed, whether the mark/shift is readable over CAT, the
`KY` buffer's size and whether `RX;` or a mode change empties it (question
13, review I2: so a mode change mid-message is claimed only to stop the app
handing over more, and is answered with `RX;` alone — `KY ^D;` is not written
to a radio that has left FSK D, G5 saying of `^D` only "use with
CW-to-DATA"), and the K3S. The queue, its single end, the bound and the fresh-mode gate are
duplicated from `ElecraftKXDriver`, which is unchanged; a later `elecraft:`
commit may fold the two. The tests' `MockSerialTransport.isPoll` now takes a
poll with `TB;` and no `KY;` (the K3's, while the pane shows) as a poll.
