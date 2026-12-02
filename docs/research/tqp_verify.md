# Texas QSO Party 2026 — Rules Verification (fetched 2026-07-23)

Sources:
- RULES: https://www.txqp.net/index.php/rules/operating-rules (raw HTML fetched via curl; quotes verbatim)
- DATES: https://www.txqp.net/index.php/rules/contest-dates
- ROBOT: https://txqp.contesting.com/ (placeholder as of Last-Modified 2026-07-22)
- CABNAME: https://www.contestcalendar.com/contestdetails.php?ref=133 (WA7BNM)

## Dates (2026) — CONFIRMED
DATES page: "2026 CONTEST DATES Saturday September 19 ... Saturday September 19: 1400Z to SEP 20 0200Z and Sunday September 20: 1400Z to 2000Z". Matches the State QSO Party Challenge calendar values given.

## Bands — CONFIRMED
RULES: "Operation on all Amateur bands is permitted, except on 60 meters, 30 meters, 17 meters and 12 meters."
So 160m IS in; VHF/UHF IS in (suggested freqs: "VHF—50.200 MHz and 144.200 MHz"); WARC 30/17/12 excluded, plus 60m.

## Points by mode — CONFIRMED (both TX and non-TX stations)
RULES: "Count two (2) points per phone QSO with any station." / "Count three (3) points per CW and other digital mode QSOs with any station." (Non-TX section: same 2/3, "with any Texas station".)
Digital includes RTTY/JT65/FT8: "For duping purposes, all digital sub modes are considered to be the same mode (Digital). So, working a fixed given station on RTTY and again on JT65 or FT8 on the same band will result in credit for one QSO."
New 2026 note: "Digital modes must be capable of sending and receiving the full contest exchange. A special fork of WSJT-X that supports this for FT-4/8 will be released prior to the 2026 TQP."

## Dupe rule — CONFIRMED
RULES: "Stations may be worked only once per band per mode for QSO count." / "Texas mobiles may be worked only once per band per mode from each county for QSO count."

## Multipliers — CONFIRMED
TX stations: "the number of states worked (not including Texas) plus the number of Texas counties worked plus each Canadian province worked (13 total) plus each DXCC country worked excluding USA, Canada, Alaska and Hawaii." (states max = 49; also "Washington DC QSOs count as Maryland contacts.")
Non-TX: "Your multiplier is the number of Texas counties worked. The maximum possible multiplier is 254."
Counted once: "Multipliers are counted once for the QSO Party. For example, if you work NC on SSB and on CW that counts as one multiplier."

## Mobile bonus (worked-mobile bonus, TX and non-TX chasers) — CONFIRMED
RULES: "Add five hundred (500) bonus points to your FINAL SCORE for each Texas mobile worked in five (5) different counties regardless of band or mode. If you work the same Texas mobile in five (5) additional counties, you add an additional five hundred (500) bonus points ... However, for bonus points you can only count one (1) contact per county per mobile."

## Texas mobiles' own bonus — UNCLEAR (site text garbled)
RULES (verbatim, garbled mid-sentence): "Texas Mobiles—Add one thousand (1000) points to your FINAL SCORE per every county covered with at least five non-duplicate Add five hundred (500) bonus points..." — reads as 1000 pts per county activated with >=5 non-dupe QSOs, but the sentence is truncated into a copy-paste of the 500-pt text. Do not hard-code without committee confirmation.

## Other bonuses — CONFIRMED (none)
No bonus stations, no 1x1 bonus anywhere on the rules page. Only the 500-pt mobile bonus (and garbled TX-mobile 1000-pt clause) exist.

## County-line — CONFIRMED (no stated max)
RULES: "If a Texas mobile and/or a portable station is on a county line or junction between 2 or more Texas counties, a separate QSO and exchange must be logged for each county worked (e.g. SSB: NM5G 59 HARR, 59 MGMY)." No numeric cap stated; station "must have visual contact with a county line marker."

## Log submission / Cabrillo — CONFIRMED name, robot spec UNCLEAR
RULES: "NEW FOR 2026: E-mail and paper log submissions will no longer be accepted. Logs must be submmitted [sic] online at https://txqp.contesting.com/ (site coming soon)." Deadline: "within two weeks following contest end date." Club aggregate: "club name and call sign must be identified in the header section of each stations Cabrillo log."
CONTEST header: WA7BNM (ref=133): "Cabrillo name: TXQP" / "Cabrillo name aliases: TX-QSO-PARTY". The robot site itself is still a placeholder ("Future home of the Texas QSO Party log handling web site"), so its accepted values are not yet published — TXQP is the safe export value (what N1MM/N3FJP produce).

## Update 2026-12-02 — bands re-confirmed on the rebuilt site

The Joomla URL above now redirects (301) to `/rules/operating-rules/`, which
returns 404. txqp.net has been rebuilt on WordPress, and its Rules page,
https://www.txqp.net/?page_id=23, is banked verbatim as
[`tqp_rules_2026.txt`](tqp_rules_2026.txt) (the site records the page as created
2026-08-03 and last modified 2026-09-17, two days before the 2026 running). It
repeats the band sentence word for word: "Operation on all Amateur bands is
permitted, except on 60 meters, 30 meters, 17 meters and 12 meters." `tqp.json`
now lists every band the app has but those four: 1.25 m, 70 cm, 33 cm and
23 cm joined on 2026-12-02. The band list is no longer unconfirmed.

The point, multiplier, dupe and bonus sentences also read as they did on
2026-07-25. A word-by-word comparison against `tqp_operating_rules.txt` turned up
these other differences. They are recorded here for the current-year
re-verification and are **not acted on** by the band commit:

- The Digital Only categories (`TX DIG SO`, `NTX DIG SO`, "New for 2026") are
  gone. The modes sentence now excepts only "the CW Only and Phone Only
  categories".
- The digital dupe example drops "or FT8", and "A special fork of WSJT-X that
  supports this for FT-4/8 will be released prior to the 2026 TQP." is gone.
  "Digital modes must be capable of sending and receiving the full contest
  exchange." remains.
- Suggested frequencies: "VHF—50.200 MHz and 144.200 MHz" is replaced by CW
  "+/- 50.090 MHz, +/- 144.050" and phone "50.120 – 50.150 MHz".
- Added: "Note: The spirit of the mobile category is for vehicle-based *or*
  non-permanent stations who work from multiple counties during the event."
- "(site coming soon)" is gone from the log-submission sentence.
