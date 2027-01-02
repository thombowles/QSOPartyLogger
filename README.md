# KE5CW Contest Logger

A Mac-native contest logger for state QSO parties. It knows every party's own
rules — counties, points, multipliers, bonus stations — so the score in the
sidebar is the score you claim. County lines log the way sponsors ask for them,
CW keys straight off the serial port, and spots arrive with the county attached.
It also runs the ARRL 10-Meter, 160-Meter, International DX and November
Sweepstakes contests, the ARRL RTTY Roundup, the CQ WPX RTTY Contest, ARRL Field
Day and Winter Field Day, each from its sponsor's own rules
([below](#arrl-contests-cq-wpx-rtty-and-winter-field-day)), and
[Texas State Parks on the Air](#texas-state-parks-on-the-air-tspota).

Everything is reachable from the keyboard: logging, QSY, mode changes, messages
and spot-hopping all happen without leaving the entry field.

Requires macOS 15 or later. SwiftUI, Swift 6. Built for KE5CW.

This was QSO Party Logger until December 2026. Only the name changed: an
installed copy updates in place, and your logs, settings and folders are where
they were, under the old name (`QSOPartyLogger`).

---

## Quick start

1. **New log** → Contest Setup opens. Pick your party, enter your callsign, and
   say where you are operating from.
2. Optional: pick your radio in the radio bar (Elecraft K3 family or QRP Labs
   QMX on serial, FlexRadio 6000/8000 over the network — directly, or through
   AetherSDR's TCI server when the radio is reached over SmartLink) and hit
   **Connect**.
3. Optional: click the toolbar antenna to connect a DX cluster, and ⌘B for the
   band map.
4. Type a call, press **Space**, type the exchange, press **Return**. That's a
   QSO.
5. **⌘E** exports ADIF, **⇧⌘E** exports Cabrillo, whenever you're ready.
6. Optional: the **RUMlog** toolbar button sends every QSO to RUMlogNG as you
   log it, so the contest never needs importing.

The log saves itself. Every QSO change is written straight to disk, so a crash
never costs contacts.

## Supported parties

All 55 below are bundled, each built from the sponsor's own rules — with the
official county list wherever the party has one. **Every US state and regional
QSO party running from 2026-07-24 through 2026-12-31 is included**, and the
season's earlier parties are in as well; three parties remain to be added, plus
the Canadian Prairies, which is blocked because its districts are published
only as images. Two four-hour QRP sprints — the NJQRP Skeeter Hunt and the ARS
Flight of the Bumblebees — join the three NAQPs as the catalogue's non-state
contests, and so do four standing weekly ones: the K1USN Slow Speed Test, an
hour of CW at 20 WPM or less, twice a week; the ICWC Medium Speed Test, an
hour at 20–25 WPM, three times a week; the CWops Test (CWT), an hour
with no speed limit, four times a week; and the Weekly RTTY Test (WRT), half
an hour of RTTY every Thursday evening. A weekly contest has
no dates to ship — the app carries the sponsor's formula, Contest Setup shows
the next session, and each session you work is its own entry in the history.
The MST's exchange is a name and a QSO number with no location at all, so
its entry row has no exchange field and Contest Setup asks for no location.
The CWT's is a name and one more element — a CWops member number for a
member, a state, province or DX country prefix for everyone else — so its
one exchange field, labelled **Nr or S/P/C**, takes either, and so does
Contest Setup for your own. The WRT's is a name and a state, province or DX
country prefix, and it runs RTTY alone: every mode picker offers RTTY and
nothing else, and an FT8, FT4 or PSK31 contact is logged but earns nothing.
Its rules page names no dupe rule; the app counts a station once per band,
as the CWT it follows does.

Dates are the UTC start of each running, 2026 unless a year is given: each
party moves to 2027 when its sponsor prints the date. "12 h each" means two
separate runnings of that length.

| Party | Dates | Window | Multipliers |
| --- | --- | --- | --- |
| North American QSO Party, CW | Jan 9 + Aug 7, 2027 | 12 h each | 47 NA entities |
| North American QSO Party, SSB | Jan 16 + Aug 21, 2027 | 12 h each | 47 NA entities |
| North American QSO Party, RTTY | Feb 27 + Jul 17, 2027 | 12 h each | 47 NA entities |
| Vermont QSO Party | Feb 6, 2027 | 48 h | 14 counties |
| Minnesota QSO Party | Feb 6, 2027 | 10 h | 87 counties |
| British Columbia QSO Party | Feb 6, 2027 | 20 h | 43 districts |
| South Carolina QSO Party | Feb 27, 2027 | 11 h | 46 counties |
| North Carolina QSO Party | Feb 28, 2027 | 10 h | 100 counties |
| Oklahoma QSO Party | Mar 14 | 20 h | 77 counties |
| Idaho QSO Party | Mar 13, 2027 | 24 h | 44 counties |
| Wisconsin QSO Party | Mar 14, 2027 | 7 h | 72 counties |
| Virginia QSO Party | Mar 20, 2027 | 26 h | 133 counties + cities |
| Louisiana QSO Party | Apr 3, 2027 | 12 h | 64 parishes |
| Mississippi QSO Party | Apr 3, 2027 | 12 h | 82 counties |
| Missouri QSO Party | Apr 3, 2027 | 20 h | 115 counties |
| New Mexico QSO Party | Apr 10, 2027 | 12 h | 33 counties |
| Georgia QSO Party | Apr 11 | 20 h | 159 counties |
| North Dakota QSO Party | Apr 11 | 24 h | 53 counties |
| Michigan QSO Party | Apr 17, 2027 | 12 h | 83 counties |
| Ontario QSO Party | Apr 17, 2027 | 17 h | 50 areas |
| Quebec QSO Party | Apr 19 | 11 h | 17 regions |
| Nebraska QSO Party | Apr 25 | 36 h | 93 counties |
| Florida QSO Party | Apr 24, 2027 | 20 h | 67 counties |
| **Combined:** Indiana + 7QP + New England + Delaware | May 1, 2027 | 35 h | 422 codes, 16 states |
| 7th Call Area QSO Party | May 1, 2027 | 18 h | 259 counties |
| Indiana QSO Party | May 1, 2027 | 12 h | 92 counties |
| Delaware QSO Party | May 1, 2027 | 31 h | 3 counties |
| New England QSO Party | May 1, 2027 | 20 h | 68 counties |
| Arkansas QSO Party | May 16 | 12 h | 75 counties |
| Kentucky QSO Party | Jun 5, 2027 | 12 h | 120 counties |
| Alabama QSO Party | Jul 25 | 12 h | 67 counties |
| ARS Flight of the Bumblebees | Jul 26 + Sep 20 | 4 h each | Bumblebees worked |
| Maryland-DC QSO Party | Aug 8 | 14 h | 25 jurisdictions |
| NJQRP Skeeter Hunt | Aug 16 | 4 h | S/P/Cs |
| Hawaii QSO Party | Aug 21, 2027 | 36 h | 14 districts |
| Ohio QSO Party | Aug 28, 2027 | 12 h | 88 counties |
| Kansas QSO Party | Aug 29 | 18 h | 105 counties |
| Tennessee QSO Party | Sep 5, 2027 | 10 h | 95 counties |
| Colorado QSO Party | Sep 11, 2027 | 14 h | 64 counties |
| New Jersey QSO Party | Sep 18, 2027 | 12 h | 21 counties |
| Iowa QSO Party | Sep 18, 2027 | 12 h | 99 counties |
| Texas QSO Party | Sep 19 | 18 h | 254 counties |
| New Hampshire QSO Party | Sep 19 | 22 h | 10 counties |
| Washington Salmon Run | Sep 19 | 23 h | 39 counties |
| Maine QSO Party | Sep 25, 2027 | 24 h | 16 counties |
| California QSO Party | Oct 3 | 30 h | 58 counties |
| Arizona QSO Party | Oct 9, 2027 | 14 h | 15 counties |
| Pennsylvania QSO Party | Oct 9, 2027 | 21 h | 67 counties |
| South Dakota QSO Party | Oct 9, 2027 | 24 h | 66 counties |
| New York QSO Party | Oct 17 | 12 h | 62 counties |
| Illinois QSO Party | Oct 17, 2027 | 8 h | 102 counties |
| K1USN Slow Speed Test (SST) | weekly — Mon 0000Z, Fri 2000Z | 1 h each | states, provinces + DXCC countries, per band |
| ICWC Medium Speed Test (MST) | weekly — Mon 1300Z + 1900Z, Tue 0300Z | 1 h each | every different callsign, once |
| CWops Test (CWT) | weekly — Wed 1300Z + 1900Z, Thu 0300Z + 0700Z | 1 h each | every different callsign, once |
| Weekly RTTY Test (WRT) | weekly — Fri 0145Z (Thu evening in the US) | 30 min | every different callsign, once |

**Two things worth knowing before you enter.** Where the app's score can't match
the sponsor's, Contest Setup says so *before* the contest starts; no
party needs that today. Pennsylvania's bonus station is named only in late
summer, so its *Bonus Stations* list starts empty, for you to type the call into.
And the combined May weekend is one log for four contests: it
shows **what each of the four would count and score**, by that sponsor's own
rules, and no single total, because there isn't one.

Per-party detail — what's unusual about each, and every known limitation — is in
[docs/PARTIES.md](docs/PARTIES.md). Sources and fetch dates are in
[docs/PROVENANCE.md](docs/PROVENANCE.md).

## ARRL contests, CQ WPX RTTY and Winter Field Day

Beside the parties, the app carries contests whose exchange is not "a report
and a place" — each built from its sponsor's own rules, like a party, and
each chosen in Contest Setup from the same list. Their dates are the next
running the sponsor has announced.

| Contest | Next running (UTC) | Window | You copy | Multipliers |
| --- | --- | --- | --- | --- |
| ARRL 10-Meter Contest | Dec 11–12, 2027 | 0000Z Sat – 2359Z Sun; 36 of the 48 hours | RS(T) + state or province (W/VE), Mexican state (XE), or serial number (DX) | States + DC, provinces, Mexican states, DXCC entities and maritime mobiles' ITU regions — each once on phone and once on CW |
| ARRL RTTY Roundup | Jan 2–3, 2027 | 1800Z Sat – 2359Z Sun; 24 of the 30 hours single-op, in at most two breaks | RST + state or province (W/VE) or serial number (DX) — RTTY only | States + DC, provinces and DXCC entities, each once for the whole contest |
| Winter Field Day | Jan 23–24, 2027 | 1600Z Sat – 2159Z Sun | Class (`3O`) + ARRL/RAC section, `MX` or `DX` | None — QSO points × (objectives claimed + 1) |
| CQ WPX RTTY Contest | Feb 13–14, 2027 | 0000Z Sat – 2359Z Sun; 30 of the 48 hours single-op, breaks of an hour or more | RST + serial number, from everyone — RTTY only | Callsign prefixes (`W1`, `DL2`, `PA0`), each once for the whole contest |
| ARRL International DX Contest, CW | Feb 20–21, 2027 | 0000Z Sat – 2359Z Sun | RST + state or province (from W/VE) or power (from DX) | W/VE: DXCC entities per band. DX: states and provinces per band |
| ARRL International DX Contest, Phone | Mar 6–7, 2027 | 0000Z Sat – 2359Z Sun | RS + state or province (from W/VE) or power (from DX) | As the CW weekend |
| ARRL Field Day | Jun 26–27, 2027 | 1800Z Sat – 2059Z Sun | Class (`3A`) + ARRL/RAC section or `DX` | None — QSO points × power multiplier, plus the bonus points you claim |
| ARRL November Sweepstakes, CW | Nov 6–8, 2027 | 2100Z Sat – 0259Z Mon; 24 of the 30 hours | Serial number, precedence, their call, check, section | ARRL/RAC sections, once — 85 for a clean sweep |
| ARRL November Sweepstakes, Phone | Nov 20–22, 2027 | 2100Z Sat – 0259Z Mon; 24 of the 30 hours | As the CW weekend | As the CW weekend |
| ARRL 160-Meter Contest | Dec 3–5, 2027 | 2200Z Fri – 1559Z Sun | RST + ARRL/RAC section (from W/VE); RST alone (from DX) | ARRL/RAC sections, once; a W/VE entrant adds DXCC entities |

**The entry row has one field per piece of the exchange**, in the order it
is sent on the air, so each piece is checked as what it is — a Sweepstakes
check is two digits, a Field Day class is a number and a letter — and an
unreadable one is ringed in red where you typed it, with the reason in its
tooltip. The row asks only for what the station in the call field sends:
in the 160-Meter Contest a W/VE call sends a section and a DX call only a
report, so with a DX call in the row the Section field is dimmed (Tab still
reaches it) and nothing waits on it. `Space` walks the required fields in air
order and returns to the call; `Tab` walks every field; `Return` logs, under
the same Enter-sends-message rules as a party. A station you can log but earn
nothing from — W/VE working W/VE in the ARRL DX Contest — says so beside
the row, in the contest's own words, and still logs.

**What a station sends is offered, never assumed.** Work a station on a
second band or mode and the pieces of its exchange that stay the same —
section, state or province, class, check, power — are already in their
fields, in grey, from your earlier contact. A station you logged in an
earlier running of the same contest gets the same from that log, and a state
or section you copied in any other contest carries into a field that takes
one (a QSO party's county never does). Where the contest names an N1MM call
history file, what the file lists comes last, and the row says **log what
you copy**. Every piece is offered only where the contest's own check
accepts it, and only into a field you have not typed in; a QSO number is
never offered, and neither is a Sweepstakes precedence, which follows this
year's power. Typing in a field makes its text yours, an offer leaves with
the call it was for, and nothing offered reaches the log until you log it.

**Contest Setup asks for what you send.** Which side you are on (W/VE or DX)
follows your callsign until you choose otherwise; then one field per piece
of your own exchange — section, check, class, power — checked the same way.
Sweepstakes' precedence is worked out from your category (Q, A, B, U, M),
and typing one over it wins, which is how a school club sends S. Field Day's
power multiplier and bonus claims, and Winter Field Day's objectives, are
set there too and reach the score. Until Setup has everything you send, the
row says what is missing and nothing logs.

**Bonus stations are a list you can change.** Where a contest pays extra for
working a station, Contest Setup has a *Bonus Stations* section, already filled
in with the calls and points the sponsor published. Change a call or its points,
add one with **⌥⌘B**, or clear a call to take it off; *Use the Sponsor's List*
puts it back. A new row starts with the points that contest's stations pay, and
the line under the list says how they count. The score, the sidebar and the
Advisor follow your list from then on. It belongs to that log alone, and a log
whose list you never touched keeps the sponsor's.

**Messages.** `{EXCH}` keys everything you set once in Setup, in send order,
with your own call where the exchange carries it — `A KE5CW 71 NTX` in
Sweepstakes, `3A NTX` on Field Day — and the default F-key messages are
built from what your side sends: `{RST} {EXCH}` in the DX, 10-Meter and
160-Meter contests and from a W/VE station in the RTTY Roundup (`{RST}
{SERIAL}` from a DX one, after `CQ RU`), `{RST} {SERIAL}` in CQ WPX RTTY,
`{SERIAL} {EXCH}` in Sweepstakes, `{EXCH}` alone on Field Day.

**The log, the score and the files.** The log table's exchange columns show
what was sent and received, piece by piece; Edit Contact (`⌘E`) has the same
fields as the row; the sidebar counts each kind of multiplier the way the
contest counts it — per band, per mode, or once; the band and mode pickers
offer only what the contest allows; and Cabrillo and ADIF are written from
the contest's own exchange. What each contest cannot yet express is listed,
contest by contest, in [docs/PARTIES.md](docs/PARTIES.md) and shown in
orange in Contest Setup before you start. Not yet for these contests:
logging them from WSJT-X.

## Keyboard reference

Press **⌘/** (or Help › Keyboard Shortcut Hints) and every button wears its key
as a small badge — the toolbar, the message row, Log, WPM, the sidebar, the
editors — while a legend under the message buttons lists the keys that have no
button and shows the last key the app received. Press ⌘/ again to hide them.

| Keys | Action |
| --- | --- |
| `Enter` | Log the QSO (or send the next ESM message, or run a typed QSY command). In the empty call field under ESM with a ghost call showing, take it — call and county — and call him; in RTTY while running, a call heard as the ghost is not taken and Return sends the CQ |
| `Space` | In an empty call field showing a ghost call — a spot under the VFO, or in RTTY a call heard: take it (call and county) and stay put. Otherwise cycle Call → Exchange → Call — via QSO number and Name ahead of the exchange, and the member number/power (Skeeter #, BB #) after it, where the party uses them. Signal reports are stepped over |
| `Tab` | Walk every field, reports included — landing in one selects the S digit, so 599 → 579 is one keystroke |
| `Space` in an ARRL contest or Winter Field Day | Walk the required fields the station in the call field sends, in air order — Sweepstakes: Nr → Prec → Check → Section — then back to the call. Reports are stepped over; a field that station does not send is skipped (`Tab` still reaches it) |
| `Tab` to **P2P park(s)** | During a POTA activation, the other station's park reference(s). Deliberately outside the `Space` cycle — most contacts aren't park-to-park — so `Space` from it returns to the call |
| `F12` | Wipe the entry fields and start over |
| `F1`–`F8` | Send the message in that slot (Run or S&P set) — CW text on CW; on phone, the voice memory recorded on this Mac (or the radio's own, if that source is chosen); in RTTY, the RTTY set's text as [RTTY tones](#sending-rtty). The button shows what it will send: the expanded text, or `M4 AGN?`. A second key during a recording replaces it; during an RTTY message it waits for that message to end. In FT8, FT4 and PSK31 the keys send nothing, and the line under them says so |
| `⌥F1`–`⌥F8` | Open the Messages editor on that key, ready to edit — the CW text on CW, the phone tab on phone, the RTTY tab in RTTY. Right-clicking the button opens it at once — no menu between. Works on an empty slot, which is the one you most want to fill |
| `Esc` | Abort instantly — a CW message mid-character, a recording mid-playback (audio stops and the radio unkeys together), an RTTY message (the tones stop, the radio unkeys, and a message waiting behind it is dropped), or a voice memory — stop repeat-CQ, close an open sheet (except while an RTTY message is on the air or waiting: then Esc in a sheet stops the message and leaves the sheet open, and the next Esc closes it) — or, in the park picker's search box, clear it and close the results. Whenever the WSJT-X link is up, it also stops WSJT-X's transmission (its HaltTx, and the radio unkeyed if the app holds it for WSJT-X), even an Esc that closes a sheet. With the RTTY pane showing it then also lets go of a call picked in the calls heard, and the held text appears |
| `⇧⌘V` | Open the Messages editor on the Phone tab — the voice recorder |
| `⇧⌘Y` | Open the Messages editor on the RTTY tab — this contest's RTTY messages |
| `⌥⌘I` | In the RTTY tab, for a radio heard through a sound card: step **Radio audio in** to the next input device, and after the last back to *Not chosen* — the device is used once stepping pauses, so one stepped past is never opened |
| `⌥⌘O` | In the RTTY tab, on a radio with its own RTTY modem and a way to take this app's tones: switch **RTTY is sent and read by** between *The radio's own modem* and *This app's modem*. Commands nothing on the radio |
| `⌥⌘T` | In the RTTY tab: send a test — `RYRYRYRY` and your call, as RTTY, the way an F-key sends it (into a dummy load). `Esc` stops it, and the editor stays open |
| `⌘1`–`⌘8` | In the Phone tab: record memory M1–M8; the same key (or the button) stops. Stops by itself at 30 s |
| `⌥⌘1`–`⌥⌘8` | In the Phone tab: play memory M1–M8 back on the Mac (not the radio) |
| `↑` / `↓` | In the park picker: move through the results; `Return` adds the highlighted park |
| Any key but a shortcut | While repeat-CQ is running: pause the loop and abort the CQ on the air, then do the key's own job. The mode stays armed (the button turns orange, `Repeat CQ ⏸`) — `F1`, the CQ button or ESM's `Return` start it repeating again. Shortcuts — every `⌘` chord (`⌘=`, `⌘B`, `⌘↑`, `⌘R`, `⇧⌘S`…) and `F12` — do their job and leave the CQ alone; only `⌘Esc` and a `⌘F-key` still stop it |
| `⌘=` / `⌘-` | CW speed ±1 WPM — takes effect mid-message (syncs to the radio) |
| `⇧⌘=` / `⇧⌘-` | CW speed ±2 WPM (`⇧⌘=` is `⌘+`) |
| `⌘↓` / `⌘↑` | Tune to the previous / next unworked spot on the band — `⌘↑` goes up the band map |
| `⌘G` / `⇧⌘G` | Tune to the next multiplier you still need that somebody has spotted, up / down in frequency and across bands — the ones [marked red in the score sidebar](#needed-multipliers-on-the-air) |
| `⇧⌘←` / `⇧⌘→` | Nudge the VFO down / up 100 Hz (a burst of presses adds up; disconnected, the band-map cursor moves instead) |
| `⌘R` | Toggle Run / Search & Pounce (the knob also switches: off the CQ frequency → S&P, back onto it → Run) |
| `⌘J` | Jump back to your CQ run frequency |
| `⌘B` | Toggle the band map window — remembered: a log opened next time brings the map back if it was up, where it was |
| `⇧⌘B` | Bolt the band map to the side of its log window — it moves, raises and hides with the window and can't be dragged off — or set it free. Bolting opens the map if it's closed |
| `⇧⌘F` | Show / hide the WSJT-X decode list — the first show starts the link (and WSJT-X, if it isn't running); contacts WSJT-X logs go to this window's log. Hiding it doesn't stop logging; pressed in another window, it moves the list there. Only the list's position and size are remembered: nothing opens, and WSJT-X is never started, until ⇧⌘F or Connect. After **Help › Disconnect WSJT-X** one ⇧⌘F shows the list and connects again |
| `⇧⌘↑` / `⇧⌘↓` | With the RTTY pane showing: move the selection through its calls heard (the first press picks the newest), and hold the text still while a call is selected. Otherwise: move the selection through the decode list, from the log window — the list never takes the keyboard |
| `⇧⌘Return` | With the RTTY pane showing: put the selected call heard in the call field — a click on a call does the same; with nothing selected, take the ghost call if it is a call heard (never a spot's), in Run or S&P. Keys nothing. Otherwise: answer the selected CQ in the decode list (WSJT-X's Reply) — a double-click on the row does the same |
| `⌥⌘Return` | With the decode list on screen: answer the needed station it puts forward (WSJT-X's Reply), whatever is selected — the **Answer** button does the same |
| `⇧⌘T` | RTTY: Align — retune so the signal heard sits on the mark and space markers. Nothing with no signal (the reading is cleared while this station transmits, so just after a message Align waits for a fresh one), while a message is on the air, or outside RTTY. Not `⇧⌥⌘T` |
| `⇧⌘H` | RTTY: hear the receive audio on this Mac's sound output — on or off (also the speaker button in the pane). Refused, with the reason on the button, when the Mac's output is the device the radio's transmit audio goes out on. Nothing outside RTTY |
| `⌥⌘↑` / `⌥⌘↓` | RTTY, on a radio whose whole receive passband is shown: retune to the next RTTY signal found up / down the band, so it sits on the markers. Your transmit frequency moves with the radio. Nothing with no signal that way, while a message is on the air, or on a radio with no wide strip. Outside RTTY the pair steps spots, as `⌘↑` / `⌘↓` |
| `⌥⌘F` | Bring the WSJT-X window forward — to call CQ or watch the waterfall |
| `FT8` / `FT4` in the call field | As before, and with the WSJT-X link up also switches WSJT-X's mode |
| `⇧⌘S` | Spot — yourself in Run, the call field in S&P — to the DX cluster, the QSO Party Hub and POTA, whichever apply, from one sheet |
| `⌘1` / `⌘2` / `⌘3` | In the spot sheet: tick or untick the cluster / the hub / POTA; `Return` posts to every ticked network at once |
| `⇧⌘R` | Restore the default messages (Messages editor) — the party's CW set, the phone mapping, and the contest's RTTY set for your side |
| `⌘E` / `⇧⌘E` | Export ADIF / Cabrillo |
| `⌥⌘E` | Export for POTA — one submission file per park, named `CALL@PARK-YYYYMMDD.adi` (shown when the log has your park set) |
| `⇧⌘L` | Send the whole log to RUMlogNG again — every row, oldest first, paced (the RUMlog toolbar popover turns the live feed on and says what has left this Mac); pressing it while a send runs stops it |
| `⌥⌘L` | Copy contacts from out-of-state logs into the open in-state log — on or off (also *Help › Copy Contacts to In-State Logs*); the line under the entry row says which way it went |
| `⌃O`, or `OPON` in the call field | Sign on as the operator — who is at the key, apart from the callsign on the air ([below](#who-is-operating)) |
| `⇧⌘O` | The logs folder: see, change or open it, or move this log into it ([below](#files-and-export)) |
| `⌥⌘K` | In the Multi-Op Network pane: include [N1MM Logger+ stations](#n1mm-logger-stations), or stop |
| `⌥⌘N` | The Multi-Op Network pane: keep one log with the other stations ([below](#a-multi-op-network)). In a new log's Contest Setup, *Join a Multi-Op Network…* |
| `⌥⌘B` | In Contest Setup: add a bonus station, where the contest has them |
| `⇧⌘M` | Expand / collapse every multiplier list in the score sidebar |
| `⌃⌘S` | Show / hide the score sidebar — hidden, the window shrinks to about 560 points wide and the station strip shows the total |
| `⌃Tab` / `⌃⇧Tab` | Next / previous contest tab — every open log is a tab of one window (also in the Window menu, with *Move Tab to New Window* and *Merge All Windows*) |
| `⇧⌘C` | Copy the score summary as text (also on the score card's right-click menu) |
| `⇧⌘A` | Collapse / expand the Advisor |
| `⌥⌘A` | Toggle what the Advisor optimises: Score ↔ QSOs |
| `⌘A` | Select every row in the log (`⇧`-click for a range, `⌘`-click for scattered rows) |
| `⌘.` | Dismiss the spots-already-used badge for this sitting |
| `⌥⌘U` | Check for [updates](#updates) now (also in the app menu) — opens a window, so not a key for mid-contest |
| `⌘/` | Shortcut hints on / off (also Help › Keyboard Shortcut Hints): every button wears its key, and a legend under the message buttons lists the keys that have no button, with a "last key" readout of what the app received |
| `14025`, `7.040`, `146.52`, `40M`, `222`, `902`, `1296`, `CW`, `SSB`, `FM`, `AM`, `RTTY`, `FT8`, `FT4`, `PSK31` in the call field | QSY, change band, change mode — `SSB` picks the band's conventional sideband (LSB below 10 MHz, USB above, USB on 60 m). A typed mode sticks with no radio connected too |

In the Contest Dashboard (**⌘⇧D**): `⌘[` / `⌘]` change year, `⌘R` re-reads the
logs folder, `Return` opens the selected contest's or POTA outing's log,
`⌘E` / `⇧⌘E` export a contest's log, and `⌘1`–`⌘6` show/hide each widget
(also the toolbar Widgets menu) so the dashboard shows exactly what you want.

While repeat-CQ is running, **any key but a shortcut does what `Esc` does**: the
loop pauses and the CQ on the air comes down mid-character, so the moment you
start typing his call you are not talking over him. A key that has its own job
still does it, after the abort — `F2` replaces the CQ with the exchange, `F1`
starts the CQ over — and an ordinary letter still lands in the call field.
Shortcuts are the exception: changing speed with `⌘=`, stepping spots, opening
the band map or the spot sheet, `⌘R`, `F12` — none of them is answering anyone,
so the CQ keeps going (only `⌘Esc` and a `⌘F-key` still stop it). Repeat CQ is a
*mode*, the way N1MM's Alt+R is: clicking it on arms it and keys nothing —
`F1`, the CQ button or ESM's `Return` start the loop — and pausing leaves it
armed (the button turns orange, `Repeat CQ ⏸`), so after the QSO `F1` starts it
repeating again from the top — no click on the toggle between contacts.
Leaving Run (`⌘R`, or the knob), a CW ⇄ phone change and a disconnect pause
the loop the same way and leave the mode on, so back in Run the toggle is where
you left it. Only the toggle itself turns the mode off. **Repeat CQ never
loops in silence**, on CW, phone or RTTY: when `F1` comes to nothing at the
start, nothing is sent and the loop does not start; when a later pass finds
it has come to nothing — a CW message that expands to nothing, a phone slot
with no recording or memory behind it, the phone keys withheld — the loop
pauses, armed, rather than wait out the interval and try again; `F1` starts
it again. With repeat off nothing
is cut short: typing the next call while an `F2` exchange goes out lets the
exchange finish.

These keys belong to the log window with focus. While a sheet is open it owns
the keyboard — `F1`–`F8` do not transmit, so revising F2 and pressing it never
keys the old message. `Esc` still aborts CW instantly either way.

**If the F-keys do nothing but the buttons work**, the keyboard is almost
certainly sending its F row as media keys — brightness, Mission Control,
backlight — which never reach the logger as `F1`–`F12`. The app tells you when
that happens: a line under the message buttons names what arrived ("F1 arrived
as Brightness ▼ …") with the fix. Keychron and most third-party boards in Mac
mode default to multimedia on the F row; hold `fn`+`X`+`L` for 4 s to lock it
to function keys (older firmware: `fn`+`K`+`C` for 3 s), or press `fn` with the
key. Apple keyboards: System Settings › Keyboard › Keyboard Shortcuts… ›
Function Keys. Every key the app rules on is also traced to the unified log —
`log show --predicate 'subsystem == "org.b5n.QSOPartyLogger"' --last 10m` shows
the key code, which window had focus, and what the app did with it.

## Logging

- **County lines, N1MM style.** Type `LIN/AND` (up to 4 counties) and each
  county becomes its own log row, which is what sponsors require. The rows share
  a group marker, so they edit and delete together. Use `/` or `,` — space is
  not a separator, because Space moves the cursor.
- **County validation** against each party's official list, with suggestions for
  typos (`LNI` → `LIN`). The check follows where *you* are operating from, so an
  out-of-state entrant is checked against what they can actually receive.
- **Two logs beside a panadapter.** The window shrinks to about 560 × 360
  points with the score sidebar hidden (**⌃⌘S**, or the toolbar's Score
  button), and about 820 wide with it. Narrower than its rows need, the F-key
  row and the entry row fold onto extra lines instead of clipping; at the sizes
  you use today nothing moves.
- **Contest Setup opens in the middle of the screen**, not hung from the
  log window as a sheet, so a window pushed against the bottom of the display
  never cuts off its Save button. It is modal like a sheet — Esc cancels,
  Return saves — and it can be dragged.
- **Every contest is a tab.** A second log opens as a tab of the window you
  have, not a second window: **⌃Tab** / **⌃⇧Tab** switch, the tab bar's **+**
  starts a new log, and a tab can be dragged out into its own window (or merged
  back, from the Window menu). Each tab keeps its own band map; the map of the
  tab in front is the one on screen. The dashboard stays a window of its own.
- **One contact, every log it counts in.** On a weekend with several parties
  running — Texas and Washington's Salmon Run share one in September — open
  your own state's party in-state and the others out-of-state. A contact
  logged in an out-of-state tab is also logged in the in-state tab as its
  state: the Salmon Run's `KING` becomes `WA` in the Texas log, with your
  Texas county as the sent exchange. The copy follows its original: **⌘Z** or
  a delete in the tab where the contact was logged removes both, and a
  corrected call, band, mode, time or report in *either* tab corrects both.
  A line under the entry row says what happened — `Also logged in TQP as WA`
  — or why nothing was copied: already worked there on that band and mode,
  the in-state party off the air at that moment, a band or mode it does not
  run, an exchange that needs a serial number or a name nobody copied, or an
  in-state log that is from another date (last weekend's, left open as a
  tab, is never written into). An edit that takes a copy out — the time
  moved outside the in-state party's hours — says so, and undoing that edit
  puts the copy back. The line always describes the last thing you did: if
  it says nothing, nothing was copied.
  ⌘Z in the in-state tab only undoes what you did in that tab, never a copy;
  to drop a copy alone, delete its row there. Contacts logged while the
  in-state log was closed are not caught up, and both rows still go to
  RUMlogNG. **⌥⌘L** turns it off and on (also *Help › Copy Contacts to
  In-State Logs*).
- **The window comes back where you left it.** Its position and size are
  saved on every move and resize, and the first log of the next run opens
  right there — placed before it is shown, not shown and then moved (a later
  one opens as a tab, so it is already there). So does
  the band map: whether it was up (**⌘B**, or its close button) and where it
  was are remembered, and the next log opened brings it back, bolted if it
  was. ⌘B in one tab shows or hides the map in every tab, like bolting does.
  A frame left on a monitor that is no longer plugged in is ignored, and the
  system places the window instead.
- **Serial-number exchanges.** Where a party sends a QSO number instead of a
  report, the entry bar shows yours (pre-filled) and a field for theirs. A
  county-line contact is one contact and carries one number. Deleting a QSO
  never renumbers the rest.
- **The log shows the exchange you actually ran.** Ten of the bundled parties
  send no signal report at all, and the Sent and Rcvd columns follow each one:
  `TOM TX` for a name party (NAQP, MNQP), `1 SCLA` for a number party (CQP,
  PAQP, VAQP), the location alone for MDC, IdQP, NCQP and WIQP, and `599 MRN`
  everywhere a report is genuinely exchanged.
- **Run vs Search & Pounce follows your location** — an in-state log opens in
  Run, an out-of-state log in S&P. The mode is stored in the log, so reopening
  mid-contest puts you back where you were.
- **Worked before.** Type or tune to a call already in the log and a table
  appears listing every prior contact — band, mode, time, what they sent. The
  entry for the band and mode you're on right now is bold and orange: nothing
  left to work here.
- **Exchange pre-fill.** Work someone on a new band and their county is already
  in the field, from your last contact with them or from a previous contest's
  log in your logs folder. Pre-filled text is greyed until you type over it, and it
  withdraws itself if the call changes. A county only carries over within the
  same sponsor's party, since `JEF` means different things in Colorado and
  Kansas.
- **Copied, not lost.** A station you can hear but who can't hear you costs you
  an exchange. Move to the next spot and the field clears — but what you copied
  stays under their call, and comes back when you land on them again. Fixing a
  typo never costs the exchange underneath it.
- **ESM (Enter Sends Message)**, toggled right on the message row. **The call
  field never logs**: while the cursor is there, Return only ever calls, however
  complete the row looks. Move to the exchange and the same Return logs and
  sends your report. Sitting on an exchange that matches nothing, Return sends
  **AGN?** — they're already talking to you. A POTA or special event row has
  no exchange to copy, so any field off the call — the reports, the State, the
  park — is the same move: Return there logs and sends **TU** running (your
  report in S&P), unless the park won't parse. The F-key Return will send next
  is outlined.
- **RST pre-filled** (599/59 by mode) after every contact.
- **Fixing rows in bulk.** Select a range of log rows (`⇧`-click, `⌘`-click,
  `⌘A`) and right-click → **Edit N Contacts…** to change one field across all of
  them: band, mode, the location you were sending, and — where the party's
  exchange carries them — the name or member number you sent. That's the rover's
  fix for twenty contacts logged from the county you left half an hour ago. One
  ⌘Z puts them all back.

  What the *other* station sent is never edited in bulk. Their county, their
  name, their number are a different fact per station, and there is no one
  correct value across fifteen of them — those stay on the single-row editor.
  County-line rows are held back from a location change too, and the sheet says
  how many: your two counties collapsed onto one would leave two identical rows.

### Who is operating

The **station callsign** is the call on the air: Contest Setup's, the one
`{MYCALL}` sends and the entry goes in under. The **operator** is the person at
the key. They are kept apart the way N1MM keeps them: press **⌃O**, or type
`OPON` in the call field and press Return, then type your call — or click your
name among those who have already operated this log, listed with their contact
counts. Every contact logged on this Mac from then on carries your call, until
someone else signs on or you sign off.

The operator is shown beside the station callsign in a multi-operator, shared or
special event log, and in orange as **Sign on** while nobody has. A
single-operator log shows nothing and is saved exactly as before.

**On a multi-op network a contact cannot be logged until somebody signs on.** The
Return that would have logged it opens the sign-on instead. The contact stays in the
entry row, nothing goes on the air for it, and the next Return logs it. One
made in WSJT-X is over before the app hears of it, so it is logged, and the strip
asks for its operator.

- The sign-on belongs to this log on this Mac. It survives a restart, and never
  carries over to another log or another Mac.
- Forgot to sign on? Select the contacts in the log, right-click › *Edit
  Contacts…*, and change **Operator**. One contact at a time works too. The log
  grows an **Op** column as soon as a contact names an operator.
- **Your voice and your messages come with you.** Sign on and the phone keys play
  your recordings and the F-keys send your messages, CW, phone and RTTY; the
  next operator gets theirs. Messages (⇧⌘V for the recordings) then shows and
  changes only your own, and says whose it is showing.
  - Until you change the messages you send the station's, and a correction to
    those reaches you. *Use the Station's* (⌥⌘R) goes back to them.
  - A memory you have not recorded plays the station's. Its row is marked
    *station's*, and a line under the F-keys says which keys those are. If you
    have given that memory another name, the key stays silent instead.
  - If the station's recordings are your voice, *Copy from another party… ›
    The station's recordings* makes them yours.
  - The station's set is used while nobody has signed on, and by whoever signs on
    with the station's own callsign, which is also how it is edited.
  - They are kept in `Voice` and `Messages` under `By operator`, one folder per
    callsign. They reach another Mac only through a shared logs folder, not
    over the team network, so on somebody else's Mac record or import them again.
- ADIF writes each contact's own `OPERATOR` beside `STATION_CALLSIGN`. Cabrillo's
  `OPERATORS:` line is the list in Contest Setup, plus anyone else who logged a
  contact. A contact with no operator is credited as it always was.

### A multi-op network

Several Macs can keep one log. On each, press **⌥⌘N**, then Return. Those in the
same contest with the same station callsign find each other. There is no code to type. Every Mac holds the whole log, so dupes,
multipliers, score and the next serial number are the team's. Your operator
callsign can wait until you log a contact.

- **How many stations**: there is no limit in the app. Each is connected to every
  other, and none is in charge, so any of them can go off without stopping the
  rest. The tests run twelve simulated stations. With more than four others, the
  sidebar gives each station that needs no attention one line.
- **Joining with a new log**: choose *Join a Multi-Op Network…* in Contest Setup. The
  log takes the network's Contest Setup by itself; your name, email and address stay
  your own. A log with no contacts that is in another contest has a button to
  join instead. Its file is renamed to match, unless you named it yourself, and so is
  one still named for a contest it no longer holds.
  Setting up a new multi-operator entry opens the network pane when you
  save, and the operator popover (⌃O) has a link to it.
- **On Tailscale, another VPN, or Wi-Fi that keeps devices apart**, Macs cannot
  find each other: discovery is multicast, which those do not carry. *Copy
  Address* (⌥⌘C) copies this Mac's address, to paste under *Connect by IP address* on
  the other. Tailscale names work there too, one to a row; several pasted at once become several rows. One
  is enough while that station is up, because it introduces the others. Each row
  says which station answered, or that none did.
  - A Tailscale run as `tailscaled --tun=userspace-networking` gives the Mac no
    address the app can see, and does not let it reach out. The address shown is then
    the local one, so type that Mac's Tailscale address on the others.
- **Transmitter** is asked only in a contest whose Cabrillo has a column for it
  (ARRL DX, ARRL RTTY Roundup, CQ WPX RTTY): which of the entry's two
  transmitters this Mac is at. *First* writes 0, *Second* writes 1.
- **At the top of the sidebar**, every station: its name, operator, band, mode
  and frequency, Run or S&P, and whether its log is in step with yours. One on
  your band and mode is pointed out. One that drops off stays listed, with the
  time it was last heard.
- **A Mac set up differently is not connected**, in every contest. No contact crosses
  until the two agree, and both say why ("is not connected: it sends KIN, not GOV; has
  Power HIGH, not LOW"). They connect by themselves once one is changed, and each is
  then given what it missed. What must match is everything the entry sends (county,
  state, section, class, check, precedence, member number), which side of the contest
  it is on, every category, the entry class and the parks. A name must match only in
  the contests whose rules ask for one name throughout (the NAQPs and Minnesota). Free
  to differ: the operators, and the bonuses and objectives claimed. In a special event
  log, whose stations are in many places, only the event has to match.
- **A mobile crossing a county line, or a station changing parks, changes every Mac.** Until
  the last one is changed the Macs are apart, and then they catch up. Contacts already
  logged keep what was sent.
- **Losing the network loses nothing.** Each Mac keeps logging, and they catch up
  when it returns, edits and deletions included. If two people changed the same
  contact, the later change stands.
- **Serial numbers** are held per station from the moment a call is typed, so two
  stations do not send the same one. While the network is down they can, and both
  numbers stand, because both went out on the air.
- Stations join only in the same contest with the same station callsign, and never
  with a log from another time. The pane says which it is.
- Clocks more than two seconds apart are pointed out and keep nobody out: a clock that
  drifts in the middle of a contest must not cut a station off.
- **Nothing else keeps anybody out.** While a log is on the network, anyone who can
  reach this Mac and has this app can join by setting the same contest and callsign,
  and can then read, change and delete its contacts. Your name, email and address are
  not sent. Leave the network when you are on Wi-Fi you share with strangers.
- **Beside versions 1.15 to 1.17**, which ask for a network code: type `KE5C-WLOG`
  as the code there, or update them. With any other code they cannot join, and
  the pane says so.
- `⌘Z` takes back only what this Mac did. A contact goes to RUMlogNG, and to a
  linked in-state log, from the Mac that logged it.
- A log on the network rejoins by itself when reopened within three days of its last
  contact. After that it waits to be asked.
- **Each Mac keeps its own file.** If two Macs open one file from iCloud Drive
  and put it on the network, the one that came later goes on in a file of its own, named for
  that Mac, and says so. The network keeps the two in step; iCloud must not try to
  as well. Without a logs folder chosen the app cannot do this and asks for a
  *Save As*. The dashboard counts the contest once and lists the other file as a
  copy.
- macOS asks once whether the app may find devices on the local network.

#### N1MM Logger+ stations

Windows stations running N1MM Logger+ can be on the same log. In the Multi-Op
Network pane tick **Include N1MM Logger+ stations** (⌥⌘K), on every Mac. In N1MM
open *Window › Network Status* and turn on its networked-computer mode. The
stations find each other on the local network and are listed with the Macs.

- Use the same contest and station callsign on both sides, and set the PCs'
  clocks. Contacts, edits and deletions go both ways, and whoever was away is
  brought up to date on return, which can take half a minute.
- **Every contest that comes with this app works.** One you add from a file of your
  own stays between Macs, and the pane says so.
- N1MM and this app spell some places differently: Newfoundland, the Northwest
  Territories, DC in the parties that count it as Maryland, a DX station, Lanai in
  Hawaii. Each side shows its own spelling. A second park on one contact in Texas State
  Parks, and the state in a special event log, stay on the Macs.
- In N1MM pick the same party in its QSO party setup, and check that it has you
  inside or outside the state as you are.
- **A station set up differently is not connected.** No contact crosses either way until
  the two agree, and its row says what to change. Each side keeps what it logs meanwhile
  and is then given what it missed. The two still tell each other how they are set up, so
  that it is seen when they agree. N1MM does not keep anyone out for a category; it shows
  a warning about the Mac. **Two N1MM stations set up differently still share contacts with
  each other**, and the Mac cannot stop that.
- **With N1MM as it comes, the Mac checks** the contest, the callsign, and the Operator and
  Transmitter categories. In a QSO party it also checks the county of a station whose
  Station category is Rover, Mobile or Expedition, because N1MM sends it with each
  contact. After a county is put right in N1MM, that station's next contact shows it.
- **In Texas State Parks** N1MM asks for no transmitter category and offers no MULTI-OP. Its
  MULTI-ONE, MULTI-TWO, MULTI-MULTI, MULTI-LIMITED and MULTI-UNLIMITED all match MULTI-OP
  here. A new log there has SINGLE-OP-ASSISTED, which keeps nobody out: it is listed to
  compare by eye.
- **Compare the rest by eye.** N1MM keeps to itself what a Fixed station sends (class and
  section, or county), its park, and its power, assisted and Station categories. Nobody is
  kept out for what N1MM does not say. Such a station has a hollow check and "compare
  setup by eye", and the network pane (⌥⌘N) lists what to compare.
- **Optional: have N1MM send its whole setup to the Mac.** In N1MM open *Config › Configure
  Ports › Broadcast Data*, tick *Contacts* and *Score*, leave *All Computers* off, and send
  both to the address the Mac's network pane shows (this Mac's, with `:12070`). The Mac
  then checks its categories within seconds, and what it sends after N1MM's next
  contact. With several Macs, give N1MM each one's address, with a space between.
- **Points give a station on the other side of the contest away**, with no setting: N1MM
  counts a contact that earns none from this Mac's side, such as a Texas station worked
  in the Kansas QSO Party while this Mac is set up in Texas. The row says so in orange and
  the station stays connected, because that is a sign and not proof. It cannot show the
  reverse, a Mac in the state and N1MM outside it.
- **At a park, compare the park by eye, with or without the broadcast.** N1MM does not
  say which park it is at, so the Mac keeps a new N1MM contact as made from the
  Mac's own (*My POTA park* in Contest Setup). Set it before the first contact. A
  station at another park needs its park corrected in the Mac's log.
- **Every N1MM station must run the same version**, as N1MM itself demands. The Mac goes by
  the one most of them run, and a station with another is not connected.
- Give every computer a name of its own. The pane says so when an N1MM computer has
  this Mac's.
- A contact from N1MM is kept as sent from the county N1MM gives with it. Where N1MM
  gives none, it is kept as sent from the Mac's own, and the Mac's Cabrillo and ADIF say
  so.
- N1MM keeps the points and multiplier marks it is sent, and stations can come to
  differ in the marks after a correction: in N1MM use *Tools › Rescore Current
  Contest* before you read a final score there. In POTA, Texas State Parks and a special event log the
  Mac's contacts carry no points.
- **A contact logged on an N1MM station can be deleted only there.** That is N1MM's
  rule: it ignores a deletion from anyone else. The Mac says which station to
  ask. Anyone can correct any contact.
- **An N1MM station hands over only what was logged on it.** A Mac that joins late,
  or with a new log, does not get the contacts of an N1MM station that has left,
  nor does N1MM say that any are missing: bring that station back on for a
  moment. Contacts logged on Macs come from any Mac.
- **One N1MM log for each contest and callsign.** N1MM tells the others its contest and
  callsign, not which log it has open, and it keeps a contact in one log only. A new,
  empty log under the same callsign can ask for the contacts logged on Macs, and they
  then leave the old one. A log under another callsign gets nothing.
- A contact deleted in N1MM while a Mac was off the network stays on the Mac,
  whose station list says that the station *no longer has* it. You can then
  delete it on the Mac too.
- Stay on the network while correcting contacts N1MM already has: what you
  change after switching the network off, or in an app since restarted, may
  reach N1MM as a second contact.
- N1MM's network is not encrypted, and it does not cross a VPN. It is off until you tick it.
- What is known of N1MM's format was recorded from two real stations running
  N1MM 1.0.11545 ([what was seen](docs/research/n1mm-station-network.md)). The Mac
  announces whatever version it hears, so another version may differ.

### Modes and bands

The Mode picker, Edit Contact and the bulk editor offer **CW, SSB, FM, AM, RTTY,
FT8, FT4 and PSK31** — the modes the bundled sponsors' rules actually name — kept
to the classes the contest runs. FM and AM are phone, as the sponsors say in so
many words (Colorado: "CW and Phone (SSB, AM, FM)"), so they score, dupe and
multiply as phone and export as what they are: Cabrillo `FM` for FM, `PH` for AM.

- **No radio needed.** Type `FM` in the call field, or pick it, and the next
  contact is logged FM — the hand-held on 146.55 has no CAT to say so.
- **Edit Contact never rewrites a mode you did not touch.** A `USB` row from the
  radio shows `USB`, and saving a corrected call leaves it `USB`. The band
  picker keeps the same promise.
- **A band the party's file does not list still shows.** Type `432.15` with no
  radio in a party whose file stops at 2 m and the Band picker reads `70cm`,
  with the bar's "70cm not valid for Arkansas QSO Party" note beside it — the
  same note it shows when a connected radio sits there — rather than going
  blank. What you asked for happens, and the party's opinion is said out loud.
- **With a radio connected, digital is what you say it is.** A radio reports one
  data mode whatever the sound card is sending, so the app logs *your* digital
  mode — one setting for the station, shared by every contest tab: `RTTY` until
  you type `FT8`, `FT4` or `PSK31` (or `RTTY` to go back). The radio bar shows
  the mode the next contact will be logged in, and the radio is put in its data
  mode for all of them. It matters at the end: Cabrillo says `RY` for RTTY and
  `DG` for every other digital mode. That holds in every contest: a party that
  bars your digital mode does not swap it for one it allows (see below).
- **Type VHF the way you say it.** `146.52`, `446.0`, `223.5` are QSYs. Below
  100 a decimal has always meant MHz (`14.025`), and above it a number is still
  kHz first (`1825.5` is 160 m), so nothing you already type changes meaning.
- **33 cm and 23 cm** join 6 m, 2 m, 1.25 m and 70 cm — `33CM` or `902`, `23CM`
  or `1296`, `902.1`, `1296.1`. POTA takes every band and mode the app knows, as
  its rules say ("All Bands and Modes available to the participants…"), and a
  test keeps it that way. A log holding a 33 cm or 23 cm contact will not open
  in a build older than this one.
- **Cabrillo at 50 MHz and up carries the band, not the frequency** — `50`,
  `144`, `222`, `432`, `902`, `1.2G` — which is the Cabrillo specification's rule
  and what New York's sample log shows. ADIF writes FT4 and PSK31 the way ADIF
  3.1.4 defines them, as submodes of MFSK and PSK.
- **A mode the sponsor bars is not offered, and earns nothing.** A party file can
  name the raw modes its rules rule out — `"excludedModes": ["FT8", "FT4"]` for
  a sponsor that says "no FT8 or FT4". The pickers leave them out, a typed `FT8`
  is refused with a note in the radio bar, and a row in a barred mode is an
  invalid-mode row — no points, no multipliers — exactly like a row in a mode
  class the contest does not run. The typed path follows one rule for both: a
  mode is accepted exactly when the Mode picker would offer it, so `RTTY` in a
  party with no digital class is refused with the same note, where it used to
  be applied and logged as rows worth nothing. The radio's own mode knob is
  still there for operating outside the contest on purpose. The bundled
  parties that bar modes by name: Idaho, Illinois, Kansas, Missouri, Nebraska,
  North Carolina, Oklahoma, Wisconsin and the 7th Call Area (FT8 and FT4), and
  North Dakota (FT8 alone — its rules never name FT4, so FT4 stays offered and
  the party records it as an open question). Kansas gives FT4 and FT8 an entry
  of their own, with a separate log the app does not model, and asks that they
  stay out of the regular log, which is what its bar and its Cabrillo file do.
  The combined Indiana + 7QP + New England + Delaware log
  bars nothing, since Delaware admits FT8, but its per-sponsor lines leave a
  barred contact out of that sponsor's count. A party whose sponsor wants those
  contacts out of the log, not just unscored, can also leave them out of its
  Cabrillo file (`cabrilloOmitsExcludedModes`); the ADIF keeps every row. All
  ten bundled parties that bar a mode do, each on its own sponsor's words, so
  a stray FT8 row no longer turns a CW entry's `CATEGORY-MODE:` into `MIXED`.
- **A barred digital mode is logged as declared, and the bar says so.** With
  `FT8` as the station's digital mode in a party that bars it, a contact is
  logged FT8 and earns nothing, which is what those sponsors' rules say. It is
  not quietly scored and exported as RTTY. For as long as FT8 is what the next
  contact will be logged in, the radio bar reads "FT8 not valid for …", the
  way it does for a band. Type `RTTY` or `PSK31` to change it. The same note
  shows for a radio sitting in any mode the contest does not run, such as USB
  during NAQP CW.

### RTTY with the built-in modem

With the station's digital mode `RTTY` (the default — type `RTTY` in the call
field to go back to it) and a radio whose receive audio the app can take, the
log window grows a pane **directly above the entry row**, and the F-keys, ESM's
Return and Repeat CQ send the RTTY messages as tones the app makes
([Sending RTTY](#sending-rtty)). Nothing in the pane itself transmits.

- **When it shows.** The radio is in the mode RTTY uses on it (on a Flex, its
  own `RTTY` mode — typing `RTTY` puts it there, directly or through
  AetherSDR's TCI server — or `DIGL` picked by hand; through any other TCI
  server, `DIGL` — typing `RTTY` puts it there), and the WSJT-X link is not
  running.
  Type `FT8`, put the radio in another mode, or start the decode list (⇧⌘F),
  and the pane goes, the receive stream stops and the calls heard are emptied.
  An FT8 operator who never types `RTTY` never sees it. There is no key to show
  or hide it; while it shows, the decode list's three keys work its calls
  heard, and ⇧⌘T aligns (below). The keyboard never leaves the entry row.
- **The frequency is the mark.** While the pane shows, the frequency in the
  radio bar, on the band map, in every contact logged, in every spot sent and
  in the CQ memory (⌘J) is the **mark**. On a Flex in its `RTTY` mode the
  radio shows the mark itself, so the number in the app is the number in
  SmartSDR (or AetherSDR, over TCI), with no arithmetic; so it is on a K3 in
  AFSK A, whose VFO "displays the RTTY mark frequency" (Owner's Manual D10),
  and in FSK D, which D10 calls "identical to AFSK A" but for its modulation;
  in `DIGL` — on a Flex or over TCI — the mark is 2125 Hz below the dial.
  Every way the app tunes the radio — a typed QSY, a spot or band-map click,
  ⌘↑/⌘↓, ⌘J, ⇧⌘←/⇧⌘→ — takes a mark and sends the frequency that puts the mark
  there. Outside RTTY nothing changes: the frequency is the dial, as before.
  Coming from a phone or CW mode into the radio's `RTTY` mode the number
  shown does not jump: the radio's number is the mark. In `DIGL` it does: the pane coming changes the number shown by
  2125 Hz with the radio unmoved — so a frequency you typed before it came was
  a dial and is now shown 2.125 kHz away as the mark; type the QSY with the
  pane showing to land the mark on it.
- **The text.** Each transmission heard is a line with its UTC time.
  Characters the decoder was unsure of are dimmed; calls heard are in the band
  map's colours. What this station sends shows in its own colour behind a
  `›`, in upper case and without what RTTY cannot carry, as it goes out. The
  pane keeps the last 2000 lines.
- **Calls heard.** The last ten calls recognised, newest first, one entry per
  call, in the band map's colours — red a new multiplier, blue a new station,
  grey worked. A call on no list (super check partial, the contest's call
  history file, the log, spots) and recognised only by its shape and where it
  was sent carries a `?`. Your own call is never listed. Nothing is added while
  the radio transmits, and the row empties on a QSY of more than the digital
  tuning tolerance (Setup) from where the calls were heard. A call leaves the
  row when you log it — that call only.
- **Picking a call heard.** **⇧⌘↓ / ⇧⌘↑** move a selection through the row
  (the first press picks the newest; it stops at either end) and
  **⇧⌘Return** puts the selected call in the call field — the decode list's
  keys, which go to the pane whenever it shows. With nothing selected,
  ⇧⌘Return takes the ghost call when it is a call heard, Running or Searching,
  as Space does; never a spot's ghost, and never over a call already in the
  field. It keys nothing. While a call is selected the
  text holds still so it cannot scroll away; decoding carries on underneath,
  and everything held appears, in order, when the selection is let go: by
  taking the call, by `Esc` (which still aborts whatever is on the air first),
  by logging a contact, or by the call leaving the row.
- **The ghost call.** With the call field empty, the best call heard is drawn
  in it as a ghost — a new multiplier first, then a new station, newest first;
  never a dupe, never your own call. It is only a suggestion: nothing is put in
  the call field until you take it. Searching, it behaves exactly as a spot
  under the VFO does — **Space** takes it, and so does Return under ESM — and a
  call heard in the last 30 seconds is shown ahead of the spot under the VFO.
  **Running, the ghost is a call heard since your last transmission ended,
  Space takes it, and Return in an empty call field still sends your CQ.** It
  is not tied to the band map's ghost-call option, which is for spots.
- **Click.** A click on a call heard — in the text or in the row — does what
  ⇧⌘Return does. A click on any other word offers it to the exchange field it
  fits (a state in State/Province, a number in Nr); a word that fits no field
  does nothing. A click never takes the keyboard from the entry row.
- **Exchange offered.** With a call in the field, what that station sends next
  is read against the contest's exchange and put in the fields **in blue** —
  `TOO` read as `599`, a number sent in letters as its figures. CW's cut
  numbers are not read (`AN` is not a report), and a `73` right after the
  report is a DX station's number, while one after the exchange is a sign-off. Typing in a field
  makes it yours, and so does tabbing through it — Tab, ⇧Tab, or Space moving on
  out of it turns the blue to ordinary text — and no later transmission writes
  over it; a field you never visited stays an offer. Logging takes what is
  there. Heard off the air ranks above what the app already knew of the
  station (grey: this log, earlier logs, the call history file) and below
  anything you typed. A new call in the field takes the offer back. This is for
  contests that are their own exchange spec, the Roundup among them.
- **Known limit: two log windows in RTTY.** The pane is shared: its call
  lists (super check partial, call history, the log) come from whichever
  window refreshed them last, and a transmission with no call recognised in it
  is offered into every window whose entry row holds a call.
- **Tuning.** The header shows the mark, a small spectrum of the audio around
  the two tones with a marker on each, and — while a signal is there — how far
  it is off them. The badge reads **On tune** within 10 Hz, **Receiving** while
  audio is arriving, or says in so many words why nothing is being decoded: no
  receive audio from this radio, still waiting for the radio's audio, or the
  radio's own reason for refusing the stream (hover for all of it). A stream
  the radio refused or broke off is not asked for again by itself: the reason
  stays until the pane goes and comes back (another mode, then `RTTY`) or the
  radio is connected again. The decoder follows a signal up to 60 Hz off; your transmit frequency never moves
  by itself. **⇧⌘T (Align)** retunes the radio so the signal sits on the
  markers — the mark moved by the offset shown, to the hertz. It does nothing
  with no signal, while a message is on the air (any QSY would stop it), or
  already on tune; each press and each refusal is in the log (category
  `rtty`). An Align moves at most 60 Hz, inside the default digital tuning
  tolerance (300 Hz), so Run stays Run.
- **The whole passband, for a radio with no panadapter.** The decoder and
  Align reach 60 Hz; getting a signal that close by ear, with a knob, across
  three kilohertz of audio, is the hard part ("It's hard to dial in on a
  signal", on the bench, 2026-12-18). Where the radio's driver states the
  audio it passes in its RTTY mode — wide, fixed, and no panadapter to tune
  by — the pane shows all of it in a strip in the header's own row (in a row
  under it where the window is too narrow for that), scaled from the
  passband's floor so noise is a low line and a signal stands on it: up the
  band to the right, the two markers where the decoder listens, and a green bracket
  over every RTTY signal the app finds (two tones the shift apart, each 8 dB
  over the passband's floor, with a dip between; the mean of the last
  second, so a signal that stops is gone a second later). **⌥⌘↑ / ⌥⌘↓**
  retune the radio to the next found signal up or down the band; a **click**
  on the strip takes the signal clicked, or puts the spot clicked between
  the markers where none was found; and **⇧⌘T**, when the decoder has no
  signal, takes the nearest found one instead of doing nothing — then trims
  as before once the decoder is on it. All three are you moving the radio:
  the transmit frequency goes with it, nothing retunes by itself, none of
  them acts while a message is on the air, and each press is in the log
  (category `rtty`). Any move of the dial clears the strip until it has
  heard the new place (about a fifth of a second). A jump beyond the digital
  tuning tolerance ends Run and clears the calls heard, as any QSY does. A
  radio whose driver states no passband — one with a panadapter, or a filter
  the operator sets — has no strip, and these keys do nothing there.
- **Hear it on the Mac.** **⇧⌘H**, or the speaker button in the pane's
  header, plays the receive audio the pane is decoding on the Mac's own sound
  output — for a radio whose phones jack is taken by the sound card's cable,
  which silences its speaker. Off every time the app starts; set how loud
  with the Mac's volume. It plays on the Mac's default output and nowhere
  else, and it is refused, with the reason on the button (orange, in its
  tooltip), when that output is the very device the radio's transmit audio
  goes out on: receive audio must never go back into the radio. What your own
  transmission sounds like there is whatever the radio hands back while it
  sends. The two devices run on different clocks, so a block is dropped now
  and then rather than let the sound fall behind — a faint click, not a
  fault. With the radio's own modem there is no audio, and the button is not
  shown. Never tried on the air (built 2026-12-20).
- **Text from the radio's own modem.** Where the radio's own modem reads RTTY
  and hands the app its text, that text fills the same pane: one line per
  transmission (a line ends after a second with no text, and one that runs a
  minute is cut at a space), the same calls heard, ghost call, clicks and
  exchange offered. Two things are absent there, and the pane does not pretend
  otherwise: no character is dimmed — the radio hands over characters, not
  the bits the app's decoder weighs — and there is no tuning display, no
  offset and no **On tune**. The badge reads **Receiving** from the moment the
  app starts reading the radio's text. Text the radio prints while this
  station transmits is not taken.

**RTTY messages.** Messages → **RTTY** (⇧⌘Y) holds a third set of F1–F8
texts, Run and Search & Pounce, beside the CW and phone sets — stored in the log
file and remembered per contest the same way; in RTTY the F-keys send them.
Until you edit them they are the contest's defaults for your side,
following the practice W0YK teaches (Contest University 2025, banked in
[`docs/research/rtty_message_practice.md`](docs/research/rtty_message_practice.md)):
the contest's word, your call twice and `CQ` last (`RU KE5CW KE5CW CQ` in the
Roundup); the report once and the exchange twice (`AA5AU 599 TX TX` from a
W/VE station, `AA5AU 599 12 12` from a DX one); `TU KE5CW CQ`; `KE5CW KE5CW`
to answer a CQ and `TU 599 TX TX` to give the exchange; `599` never `5NN`, no
`DE`, spaces not hyphens. Some of the defaults are **this app's own**, not
W0YK's: an exchange of more than one element besides the report is repeated
as a group; S&P F3 sends the exchange twice; a contest with no word of its
own leads with `CQ` (`CQ KE5CW KE5CW CQ` — derived from his practice, not on
his slides); and a special-event log's CQ puts the event's name where the
word goes, with no leading word at all when the log has no event name. The
macros are the CW ones. A message is stored without the new line it starts on
or the space it ends with — those are the sender's. Lower case goes out as
upper case; a character RTTY cannot send at all (`[`, `é`, …) is listed in
orange under its field as you type — nothing stops the typing, and it is left
out when sent. A log that never touches its RTTY set writes nothing new to its
file; an edited set is saved under one new `rtty` key, which a build from
before this one ignores (and drops if it saves the log).

**What to set on the radio.** Nothing beyond what the app does itself on a
Flex: typing `RTTY` selects the radio's own `RTTY` mode, and the receive stream
needs no DAX program (see [Connecting a Flex](#connecting-a-flex)). In that
mode the frequency SmartSDR shows and the frequency the app shows are the same
— the mark. **Leave the radio's RTTY Mark at 2125 and Shift at 170** (its
defaults, and the tones the app makes): the app never changes them, and while
the radio reports any other mark or shift the pane does not show and nothing
is sent — an F-key, ESM or **Send a test** is refused with, for example, *The
radio's RTTY Mark is 915 Hz and Shift 170 Hz; this app's modem needs Mark 2125
and Shift 170 — set them on the radio.* (the same words are in the log,
category `rtty`). The pane shows, and RTTY can be sent, only once the radio
has accepted the mode command or reported the mode itself — about one round
trip after you type `RTTY`. If the radio refuses the command, the app goes
back to the last mode the radio is known to be in, logs the refusal there
too, and a refused `RTTY` mode is reported in so many words (*The radio
refused its RTTY mode (0x…). Select RTTY or DIGL on the radio.*). Tune so the signal's two peaks sit on
the pane's markers. `DIGL` picked by hand still works — there the mark is
2125 Hz below the dial, and the slice's filter must pass both tones, 2125 and
2295 Hz below it. Typing `RTTY` while the radio is in `DIGL` moves it into
its `RTTY` mode; whether the radio keeps the slice's number across that
switch — and so whether the signal you were on is still tuned — is not yet
confirmed. **No other program on the radio may have its own DAX transmit
stream selected** — in AetherSDR, the DAX Audio applet's **TX stream** toggle
must read **Not selected** — or the radio keys for each message and puts out
no power, which the app does not see (see [Connecting a
Flex](#connecting-a-flex)). On a Flex with AetherSDR as the GUI (2026-12-10),
receive audio arrives and a message transmits. *Not yet confirmed on the
air:* a real signal's decode, which way Align moves, and which way the radio's
`RTTY` mode runs its tones
([`docs/research/flex_rtty_mode.md`](docs/research/flex_rtty_mode.md)) — the
app takes lower sideband; if nothing decodes on a clean signal, or Align moves
the wrong way, that is the line to change.

**Over TCI (AetherSDR, ExpertSDR3).** Receive audio is TCI's own audio stream
for the slice that has focus, asked for when the pane shows and stopped when
it goes. It follows a focus change, though not while a message is going out
on the old slice (then afterwards), and it is left running when a message
ends, so decoding carries on. FT8 and a linked WSJT-X stay on `DIGU`, with no
pane. Which mode RTTY uses depends on the server:

- **Through AetherSDR, the radio's own `RTTY` mode** (since 2026-12-15, on
  the operator's word: the first trial selected `DIGL` and showed no pane).
  Typing `RTTY` selects it, the pane shows, and the frequency shown is the
  radio's own number — the mark — exactly as on the direct connection.
  AetherSDR's TCI `rtty` is the FlexRadio's RTTY mode and it reports the
  slice's frequency unchanged
  ([`docs/research/tci_sources.md`](docs/research/tci_sources.md), *The
  server's own RTTY mode*). **TCI has no command that reads the radio's RTTY
  mark and shift**, so the app takes them as the radio's defaults, 2125 and
  170 Hz: if they were changed in SmartSDR or AetherSDR, set them back — over
  TCI the app cannot see that they differ and nothing will decode. `DIGL`
  picked by hand also shows the pane, with the mark 2125 Hz below the dial;
  the radio's DIGL offset (2210 Hz out of the box) changes nothing, because
  AetherSDR reports the slice's frequency whatever the offset.
- **Through any other server, `DIGL`.** Typing `RTTY` selects it (a server
  that does not list `DIGL` is sent nothing), and the mark is 2125 Hz below
  the dial. That server's own `RTTY` mode, picked by hand, shows no pane: the
  app does not know where the mark is in it, and an F-key, ESM or **Send a
  test** is refused with *Over TCI this app's RTTY uses the lower data mode.
  Type RTTY in the call field to select it.* (the same words are in the log,
  category `rtty`). If such a server reports a `DIGL` offset other than 0,
  the pane does not show either, and the refusal names the offset and asks
  for it at 0: the TCI document does not say how that offset moves the
  frequency the server reports. The app asks for the offset once, when it
  connects (a read, which keys nothing); until an answer comes the pane shows
  as it would at 0.

Through AetherSDR on a Flex:

- **The DAX Audio applet's TX stream toggle must read *Selected*** for TCI —
  AetherSDR carries TCI transmit audio on it and refuses to key without it
  ([`docs/research/tci_sources.md`](docs/research/tci_sources.md)). That is
  the **opposite** of the direct connection above, where it must read *Not
  selected*.
- **Transmit audio passes through AetherSDR's microphone chain**, so turn
  processing (PROC, equaliser, compression) off for RTTY — anything there
  distorts the tones.

**To transmit over TCI through AetherSDR, set its DAX Audio applet to *DAX:
Disabled*** (and leave **TX stream: Selected**). With DAX enabled, AetherSDR
26.12.2 chops every TCI transmission — an RTTY message and a phone recording
alike reached the radio as 21 ms of audio, 21 ms of silence, about half of it
missing (recorded 2026-12-15 and 2026-12-17). Its local DAX audio bridge
feeds the transmit stream at the same time as the TCI audio (AetherSDR issue
#7827, open, fix not in 26.12.3); the app answers every audio request and
cannot work round it. With the bridge disabled the operator's transmission
was clean (2026-12-17, by ear — no recording was measured). While DAX is
disabled, programs that use the *AetherSDR DAX* and *AetherSDR TX* audio
devices pass no audio, so turn it back on for those. The direct connection
needs none of this ([`docs/research/tci_sources.md`](docs/research/tci_sources.md)).
Selecting the mode and the pane showing were seen on the air (and found the
two faults fixed above); a real signal's decode is still untried — and four
questions in the receive path are open until the air
settles them:

- In `DIGL` the TCI document says a two-channel audio stream is "a complex
  signal", and does not say which channel is the audio; AetherSDR's source
  has no mode branch there and sends its stereo pair. The app takes the
  first. If a clean signal does not decode, this is the first thing to check.
- Audio blocks stamped with a receiver number other than the slice the app
  follows are dropped. If AetherSDR stamps them otherwise, nothing reaches
  the pane, and the Phone tab's *Details — what the radio said* shows
  `receive audio for receiver <n> while following <m>: dropped`, once. After
  about a second of audio with none for the followed slice, the pane says *The
  TCI server is sending receive audio for receiver <n>, not receiver <m>
  which this app follows.*
- Starting the pane while a message is going out sends the audio rate again
  (the same 48 kHz) mid-transmission. The TCI document does not say whether
  that disturbs the transmit audio.
- A message sent while the pane shows asks for the audio stream again
  (`audio_start`) although it is already running — the same commands as a
  message with no pane. The TCI document does not say what a second start
  does; the app assumes it changes nothing.

**Radios heard through a sound card.** A radio that states its RTTY tones but
hands the app no audio stream of its own is heard through a sound-card input
you pick: Messages → **RTTY** (`⇧⌘Y`), **Radio audio in**, beside Run / Search
& Pounce — shown only while such a radio is connected. It starts *Not
chosen*, and until you choose one the pane says *Choose the radio's receive
audio device — Messages (⇧⌘Y), RTTY tab.* From the keyboard `⌥⌘I` steps to
the next input device and, after the last, back to *Not chosen* (with Full
Keyboard Access, `Tab` reaches the menu too). The device is put to use once
stepping pauses, so a device only stepped past — the Mac's own microphone
among them — is never opened on the way, and macOS is not prompted for it.
A device chosen but unplugged keeps its place as *Not connected*, in this
menu and in **Radio audio out** alike, and both menus follow devices as they
are plugged in and out. Today the QMX (through its own USB sound card) and
the K3 (its LINE OUT into a sound card — see *RTTY through a K3*) are the
radios heard this way. The capture is the app's, not the
radio driver's: it opens only while the pane shows, keys nothing, and is never
the Mac's default input, because the Mac's microphone is never the radio.
**Unplugged and plugged back in** (a USB codec pulled, a hub reset), the pane
says the device went away; when it is listed again the app hears it again by
itself — no reconnecting the radio, no leaving and re-entering RTTY. That
does not depend on the app having seen it gone: the next change to the Mac's
device list builds the capture anew whenever the device is listed under a new
number (enumerated again, as a fast hub reset does), or is listed but its
capture had failed.
When the capture cannot run the pane says why, in one of these sentences, and
the capture stops (the device's own name and CoreAudio's detail go to the
log, category `rtty`):

- *The audio device for the radio's receive audio is not connected.*
- *The radio's receive audio device went away.* — the device itself reported
  it was gone mid-contest (a USB codec unplugged, a hub reset).
- *The radio's receive audio device is connected but would not open for
  listening.*
- *The device chosen for the radio's receive audio has no input — choose the
  one the radio's audio goes into.*
- *The radio's receive audio device could not be opened.* — anything else,
  including a capture that had to be reopened more than three times in ten
  seconds (see below).
- *This app may not hear audio inputs. Allow it in System Settings › Privacy &
  Security › Microphone, then show the pane again.* (or, where a profile or
  Screen Time restricts it, that audio inputs are restricted on this Mac).

Anything else that changes under the capture is not a loss: another device
appearing (headphones connecting), or the device's sample rate being changed
(in Audio MIDI Setup or by another program), reopens the capture by itself
and decoding carries on — up to three times in ten seconds; a capture that
keeps being reopened is stopped with *could not be opened* rather than left
to chop the decoding, and ten seconds later the app opens the device again
by itself, with nothing to toggle (one rate change can count twice, so two
in quick succession are enough to stop it). An engine that says its
configuration changed just after it starts — every open of a QMX's sound
card did, on the bench, 2026-12-17, which stopped the capture each time — is
started again in place, twice at most, before that counts as a change. Audio at a rate other than the one the device had
when the pane opened is converted to it. *Known limit:* that conversion is
linear with no anti-alias filter, so where the device's rate was raised
after the pane opened (48 kHz to 96 kHz, say) whatever it carries above half
the old rate folds into what the decoder hears — unproven on the air. The
app asks no device for a rate, so this happens only when the rate is changed
under it. **Only the device's first channel is decoded** — a
stereo line output may carry two receivers, and mixing them would hand the
decoder two signals. On a K3 that is the main receiver: "Normally, the left
channel is main receiver audio" (Owner's Manual D10). *Not yet confirmed* for
any other radio: nothing banked says which channel its line output puts its
main receiver on, so the first channel is a choice, not a fact (`verified:
partial`). **Microphone access is asked for when you act, never on its
own:** for recordings when you first record, for RTTY when the RTTY pane
first shows with an input chosen — never on connecting the radio and never
while ⌥⌘I steps past devices. Nothing is opened until you answer; *Allow*
starts the receive audio by itself (no need to hide and show the pane), and
*Don't Allow* puts the sentence above in the pane. An ad-hoc build loses the
grant each time it is rebuilt, so this is the usual first run after one.

#### Sending RTTY

In RTTY an F-key sends that slot of the RTTY set — macros expanded as for CW,
lower case as upper case, anything RTTY cannot carry left out — as 45.45-baud,
170 Hz-shift tones the app makes (mark 2125 Hz, space 2295 Hz in the audio —
on a Flex, the radio's `RTTY` mode's default mark and shift). They go to the radio the way a phone recording does: over the radio's
own network audio stream, which keys the radio, plays the tones with its short
lead of silence, and unkeys at their end (on a Flex, the DAX transmit stream
described under [Connecting a Flex](#connecting-a-flex) — the same checks apply
if it keys and nothing is heard). Nothing keys on connect, or because the pane
opened; only a key, ESM's Return, Repeat CQ or the Messages editor's **Send a test** (`⌥⌘T`) sends.

**Through a sound card.** A radio with no audio stream of its own that states
its RTTY tones (the QMX, untried on the air — see *Playing recordings and
RTTY tones through a QMX*; the K3 in AFSK A with *This app's modem* chosen,
untried on the air — see *RTTY through a K3*; each other radio comes in its
own commit) is sent
the tones the way a phone recording goes to it: played into the **Radio audio
out** device, keyed by **PTT** — *Radio command* keys it over CAT for the
tones, with the recordings' lead of silence before them and 100 ms after;
*VOX* leaves the keying to the radio. Output, PTT and lead are the Phone
tab's, shared with recordings (the RTTY tab shows the output and PTT too, on
its top row; the lead is set on the Phone tab); the **level is not** — the
tones go at the RTTY level, never the phone level. A message waiting behind
another goes with the output, PTT and lead in force when its key was
pressed. With no output chosen the keys go blank with *Choose the radio's
audio output in Messages → Phone.*; the phone source setting and the
microphone play no part. Only a radio heard through a sound card is sent
through one — a radio that hands over its receive audio never has its tones
played through the Mac, whatever the Phone tab holds. **If the output device
goes away mid-message** and the Mac never says the last sample left, the app
ends the message itself a second after it should have ended (plus the
device's own output latency): the tones stop,
the radio is unkeyed, a waiting message is dropped, Repeat CQ pauses, and the
radio bar says *RTTY message not sent* — *The radio's audio output went
away.* (A phone recording played through a sound card is ended the same way.)
A missing output device is named in those words without its system ID, which
goes to the log.

**Through the radio's own modem.** A radio whose own modem takes text over
CAT, sends it as RTTY itself and hands back what it reads is sent the text: no
tones, no output device, no level, no PTT — the radio keys itself. (The KX3 / KX2 is the first radio wired this way —
see *Elecraft KX3 / KX2* under radios — and the K3 / K3S the second; both
have it beside the app's tones — see *RTTY through a K3*; each other radio
comes in its own commit.) What goes is what the
pane shows behind `›`: upper case, without what RTTY cannot carry, and without
any character that radio's modem is not handed — the note under an RTTY field
in the Messages editor names those too (*The radio's modem won't send …*)
while that modem is the one in use. The queue, `Esc`, Repeat CQ and
every stop below work as they do for tones, and a message ends at the radio's
own word that it is back in receive. A radio that has both its own modem and
a way to take this app's tones offers the choice in the Messages editor's RTTY
tab, on its title row (there only; the other tabs keep the whole title) —
**RTTY is sent and read by** *The radio's own modem*
(the default) or *This app's modem* (`⌥⌘O` switches). The two segments
stand alone on the row; the words *RTTY is sent and read by* are the
picker's tooltip and its VoiceOver label, which leaves the title the room.
One sends and reads; the
other is never used in its place. Choosing commands nothing on the radio: the
pane goes, with the radio's own words for what to change (typically: type
`RTTY` in the call field), and a message on the air on the old choice comes
down. On the radio's own modem the RTTY tab shows no audio device rows: there
is no sound card to hear or send through. A road not yet proven to send is
refused on its own: a radio whose tones are not yet tried on the air still
sends through its own modem, and a radio whose modem is not yet tried still
takes this app's tones — each refusal stops its own road only, and the app
never sends down the other road in its place. Text the radio's modem hands
back goes into the pane's lines as it comes; a line break in it ends a word
as a space does, and no other control character is shown.

- **While a message goes out** the pane stops decoding and adds no call heard,
  the message appears behind `›`, and the TX badge shows it. Decoding resumes
  at the radio's own end of the message.
- **A second key during a message** waits, and goes the moment the first ends.
  One message waits at most: a third key replaces the one waiting.
- **What stops it.** `Esc`; leaving RTTY — typing `FT8`, the radio leaving its
  data mode, the WSJT-X link starting, the pane going; a QSY or mode change
  (typed, a spot or band-map click, `⌘J`, `⇧⌘←`/`⇧⌘→`); a disconnect; a log
  window closing; quitting the app; a CW, phone or WSJT-X transmission taking
  the radio. Each one stops the tones, unkeys, drops a message waiting, and
  lets the pane decode again. If the stream breaks mid-message the radio is
  unkeyed, the waiting message is dropped, and the radio bar says *RTTY message
  not sent* with the radio's reason.
- **Enter (ESM)** sends the RTTY messages in RTTY exactly as it sends CW
  messages on CW. **Repeat CQ** repeats the RTTY CQ, and times its gap from
  the radio's own end of each CQ, never an estimate. A CQ that does not
  finish on the air — it failed, the radio or a stop took it off, or the path
  was not ready to send it — pauses the repeat rather than trying again, and
  a failure's reason stays in the radio bar; F1 starts it again.
- **Not ready, nothing is sent** — never CW, never a phone recording, never
  anything else. The keys go blank and the line under them says why: no radio,
  *This radio takes no RTTY tones from this Mac.* (a radio with neither its
  own network audio stream nor stated tones and a way to key it through a
  sound card), no radio
  audio output chosen on a sound-card radio, the digital mode is not RTTY,
  the WSJT-X link is running, or the radio is not in the data mode RTTY uses
  on it — on a QMX, Digi mode on the upper sideband; on a K3, DATA with the
  AFSK A sub-mode, not DATA REV. A radio whose driver
  refuses tones not yet proven on the air (none does today) says so in its
  own words — after any setting on the radio it needs changed first, which
  is said first — and is sent no tones by any key — not by *Radio command*,
  not by *VOX* with an output chosen. Enter is then the plain log key it is
  in the other digital modes.
- **FT8, FT4 and PSK31**: the F-keys send nothing (WSJT-X makes its own
  messages), and the line under them says so. Before this build they keyed
  the CW message.

**The level, and a test.** The RTTY tab of the Messages editor has its own
**RTTY level** — the tones' peak as a share of full scale, 25 % to start, and
never more than 50 %, so no setting clips them — and **Send a test** (`⌥⌘T`),
which sends `RYRYRYRY` and your call through the same path as an F-key. It is
greyed, with the reason beside it, while RTTY cannot be sent. From the
keyboard, `Tab` past F8 to the level's percent box and type the level (0 to
50); the slider beside it follows. `Esc` during the test stops it and leaves
the editor open with your edits; a second `Esc` closes it. Set the level
into a dummy load (or with the power down): raise the app's level, or the
radio's own transmit audio level, until full power comes out with **no ALC**,
and stop there. RTTY is a constant-amplitude signal at full duty for the
whole message, so more drive only adds splatter and heat. Check what goes out
on a second receiver or decoder before the first contest: it has not yet
been confirmed that the radio passes these tones through unaltered in its
lower data mode (the design's open risk 4) — nor, since 2026-12-10, in the
radio's own `RTTY` mode, which typing `RTTY` now selects on a Flex.

What the pane did is in the unified log:
`/usr/bin/log show --last 30m --predicate 'subsystem == "org.b5n.QSOPartyLogger" && category == "rtty"'`
— the pane shown or hidden and why, the stream started, stopped or failed,
each completed transmission's length and the calls found in it, each QSY's
mark and dial, and each message sent: its length, how many seconds of tones at
what rate and level, queued, started, finished, aborted (and why) or failed,
and every refusal with its reason. On a Flex with AetherSDR as the GUI
(2026-12-10), receive audio arrived and messages transmitted; a real signal's
decode is not yet confirmed.

### FT8 and FT4 with WSJT-X

The app works alongside WSJT-X, the way N1MM Logger+ does. WSJT-X decodes, runs
the QSO sequence and makes the transmit audio. The app lists who is calling CQ,
colours each caller by what the open log would make of the contact, answers a
CQ from the keyboard, and logs every contact WSJT-X completes. You do not type
anything. First used on the air on 2026-12-07, with WSJT-X 3.0.2 and a
FlexRadio reached through AetherSDR's TCI server: a contact answered from the
decode list, keyed through the app and logged. Every part is also covered by
tests that run without WSJT-X, and each part below says what is still untried.

- **⇧⌘F** shows the **decode list**, a panel beside the log window. The first
  time, it starts the link, and launches WSJT-X in the background if it isn't
  running. Nothing else does: opening a log window never starts the link or
  WSJT-X, and only the list's position and size are remembered. The list shows only stations calling CQ or QRZ, because those are
  the only lines WSJT-X will answer. The newest period is on top and alternate
  periods are shaded. Each call is coloured like the band map: grey if already
  worked, red if it would be a new multiplier, blue for everything else. The
  colour is worked out from the row that would actually be logged, so a
  county the app remembers for a call never turns it red. The header shows
  WSJT-X's mode, dial frequency, Tx state and DX call. A line under it says
  what the open log will do with an FT8 contact before you make one.
- **The list stays in front.** It floats over ordinary windows — the log
  window it sits beside, and WSJT-X's — and stays up while another program is
  in front, so it is never lost behind the waterfall. ⇧⌘F puts it away.
- **A needed station calling CQ is put in front of you.** When a red station
  starts calling, the Mac plays a sound and a line above the list names it:
  *NEEDED W1AW/5TX new state TX -12 dB 1852:15*. **⌥⌘Return**, or the line's
  **Answer** button, answers that CQ, whatever is selected in the list. **The app
  never answers by itself:** nothing goes to WSJT-X until you press. Answering
  drops any contact WSJT-X is in the middle of. With several calling, the first
  one heard stays first and the line counts the rest. A station goes from the
  line two minutes after its last CQ, when WSJT-X changes band or is already
  calling it, or once it is logged, and rings again only after going quiet that
  long. It helps where the list can show red: an event log
  [chasing W1AW states](#a-special-event-station-log), and TSPOTA. A QSO party's
  county is never in a CQ, so it stays silent there. The sound plays at the
  Mac's alert volume on the output chosen for sound effects; **Sound when a
  needed station calls CQ**, in the link's Setup, turns it off. Not yet tried
  with a running WSJT-X.
- **The contact line**, under the header, says where the contact in progress
  stands, from what WSJT-X itself reports: red **TRANSMITTING** with what is
  going out and to whom (*sending K1ABC a report · K1ABC KE5CW -12*); between
  transmissions, what was last sent and the newest thing that station sent
  back (*Receiving · sent K1ABC a report · heard 1852:15: KE5CW K1ABC R-09*,
  or *no reply from K1ABC yet*); after a CQ, *listening for a caller*; with Tx
  off, the DX call; and, in green, **K1ABC logged** once WSJT-X logs the
  contact — orange if it could not go into a log here — until WSJT-X starts on
  something else. The standard messages are named (calling, report, R +
  report, RR73/RRR, 73); a contest exchange or free text is shown as sent,
  unnamed. WSJT-X's Tx watchdog stopping the transmitter is said there too.
  The words carry it; the colour only repeats them.
- **The same colours appear in WSJT-X's own Band Activity pane,** so you see
  them next to the waterfall: each listed caller's lines get a grey, red or
  blue background with black text, which reads the same in a light or dark
  pane. A colour is sent to WSJT-X only when it changes, a caller who drops
  off the list is cleared, and no more than 100 are held at once (WSJT-X's
  own guidance). Nothing is coloured until a log is open. Disconnecting
  clears them. The colours have not yet been confirmed by eye in a running
  WSJT-X.
- **The list never takes the keyboard.** The cursor stays in the entry row,
  and CW and phone logging carry on with the list open. **⇧⌘↑ / ⇧⌘↓** move the
  selection. **⇧⌘Return** answers the selected CQ, as a double-click in
  WSJT-X's Band Activity would. A double-click on a row does the same.
- **Esc** does everything it did before. Whenever the link is up, it also
  stops WSJT-X's transmission, even an Esc that only closes a sheet.
- **Typing `FT8` or `FT4`** in the call field also switches WSJT-X's mode.
- **⌥⌘F** brings the WSJT-X window forward. Calling CQ, enabling Tx, choosing
  a Tx message and watching the waterfall all still happen there. WSJT-X's
  protocol has no message that lets another program do them.
- **Contacts are logged to the window that holds the list.** A line under
  the header names that log (*Logging to …*). ⇧⌘F in another window or tab
  moves the list there, and nothing else does. ⌘Z removes a logged contact
  like any other. With the RUMlog feed on, RUMlogNG gets it as it gets a
  typed contact. No linked copy is made: a linked copy goes by the county
  received, and a WSJT-X contact carries none.
- **Hiding the list does not stop logging.** ⇧⌘F or the panel's close button
  only takes the panel away. WSJT-X's contacts keep going into the same log,
  as N1MM Logger+ logs them whether or not its decode list is open. The panel
  also goes with its window: it hides while its tab is not the one in front,
  or while the window is minimised, and comes back with the window.
- **Closing the window that holds the list ends the link,** even with other
  logs open. WSJT-X is let go just as by Disconnect (below). Press ⇧⌘F in
  another window to start it again there.
- **A contact that could not be logged** is pinned at the top of the panel,
  newest first, with only its call and the reason (for example, a log whose
  contest rules are not installed). The full contact is in WSJT-X's own log.

**What a contact carries and scores.** A contact arrives with exactly what
WSJT-X received: the report each way, and the grid when there was one. Nothing
else is looked up or filled in from memory, except the park (next paragraph): no
county, no state, no name, no serial number that never went out on the air. In a **POTA** or **Special Event** log
it counts normally. In a **QSO party** it is logged but flagged **NO CREDIT**,
because the party's exchange (county or state, name) never arrived. It is left
out of the Cabrillo file and kept in the ADIF. A missing QSO number on its own
never costs a contact its credit. The notice line says all this before you
call. In a party that bars FT8 it reads "FT8 not valid for …", the same note
as the radio bar's. The row can be completed by hand in Edit Contact.

**The park comes from pota.app.** FT8 and FT4 have no room for a park, so when
the station was spotted on pota.app in the last 30 minutes, on any band or mode,
the row takes the park of its latest spot, and the contact line says so:
*K1ABC logged at US-3051 (pota.app)*. This works in a POTA log, in TSPOTA, and in
a QSO party with POTA spots turned on. In TSPOTA it also colours a caller at a
park you need red. `W5AAA` matches a spot for `W5AAA/P`. No park is filled in when
the latest spot says QRT and the contact began after it, or when nobody has
spotted the station yet; add it in Edit Contact. The park is the spotter's claim,
not something you copied: an activator who has moved without a new spot gets the
old one.

**WSJT-X reaches the radio through this app.** That is the arrangement the
link is built for. The app is a translator: WSJT-X talks to it in DX Lab
Suite Commander's protocol, and the app turns each request — frequency, mode,
transmit, receive — into the commands of whatever radio it is connected to.
The app holds the one connection to the radio and WSJT-X is a client of the
app, so the radio is never asked for a second connection — which a radio on
a serial port does not have to give. A radio that does take
several (an SDR program's) can also be left to WSJT-X directly; the app works
with both and does not ask which one you use. The header says which one is in
force.

- **Through this app.** In WSJT-X: Settings › Radio, Rig **DX Lab Suite
  Commander**, Network Server **127.0.0.1:52002**, PTT method **CAT**, Split
  **Fake It** or **None**. WSJT-X then tunes the radio the app is connected
  to, and keys it — every supported radio: the Elecraft K3 family, the
  KX2/KX3 and the QRP Labs QMX over CAT, a Flex connected to directly, and a
  radio reached through a TCI server such as AetherSDR. The app keys only
  when WSJT-X asks, and unkeys at once on Esc, or if WSJT-X's connection
  drops, its reports stop, or the link is let go. Connect the
  radio in the app before WSJT-X: with no radio the app closes WSJT-X's
  connection at once and WSJT-X reports a rig error.
  **A TCI radio (AetherSDR):** only the key goes through the app. WSJT-X's
  audio goes to the SDR program's own audio devices — in WSJT-X's Audio
  settings, AetherSDR's DAX receive device as Input and its TX device as
  Output — so put the radio in its data mode (WSJT-X's Mode **Data/Pkt** does
  it) and enable the TX stream in AetherSDR's DAX Audio. If the SDR program
  refuses the key, or the radio drops out of transmit, the app closes
  WSJT-X's connection so that WSJT-X stops and says so, and the list gives
  the reason. *Proven on the air 2026-12-07* on a FlexRadio through AetherSDR,
  with that audio routing: a contact made and logged. Not yet tried: quitting
  the app while it holds the key.
  **A QMX:** the key is the radio's own `TX;` and `RX;` (QMX CAT programming
  manual, firmware 1_04_004). WSJT-X's audio goes to the QMX's USB sound
  card, chosen in WSJT-X's Audio settings, and WSJT-X's Mode **Data/Pkt**
  puts the radio in its Digi mode. The app is not told if the radio leaves
  transmit by itself (its SWR protection, say). *Not yet proven on the air* —
  dummy load first.
  **A Flex connected to directly:** the key is the radio's own `xmit 1` and
  `xmit 0` (SmartSDR TCP/IP API). WSJT-X's audio reaches the radio through
  FlexRadio's own DAX program — its DAX transmit device as WSJT-X's Output —
  with DAX chosen as the transmit source in SmartSDR; the app sends the key
  and leaves that setting alone. If the radio refuses the key, or its
  interlock leaves transmit under it (a fault, the transmit timeout, MOX
  released elsewhere), the app closes WSJT-X's connection so that WSJT-X
  stops and says so, and the list gives the radio's reason. *Not yet proven
  on the air* — dummy load first.
  **Test CAT** in WSJT-X takes about five seconds with this rig type and
  moves the VFO 55 Hz and back while it measures the radio's tuning step;
  press it once and wait.
- **On its own radio connection.** Nothing changes in WSJT-X's Radio settings.
  WSJT-X does its own CAT, PTT and audio, as it does standalone, and the app
  hears it over UDP only. This needs a radio that takes a second connection,
  which an SDR program gives you — AetherSDR's own documentation, for one,
  sets WSJT-X's rig to **Expert Electronics (TCI)** at `localhost:50001`. The
  header reads *WSJT-X is using its own radio connection*. The app keys
  nothing, and Esc sends WSJT-X its HaltTx.

**Several slices at once.** WSJT-X decodes one receiver, so run one for each
slice; the app links to every WSJT-X that reports to its UDP port, up to eight.
On 2026-12-29 two were linked at once on a FlexRadio through AetherSDR, decoding
20 and 40 meters. Answering from the second is not yet proven on the air.

- **One list.** The decodes are shown together with a **Band** column, each
  coloured by what the log needs on its own band. The header has a line for each
  WSJT-X. The needed-station line covers them all and names the band. A station
  heard on two bands is two rows.
- **Answering** goes to the WSJT-X that heard the station. Every other one is
  told to stop transmitting first, because the radio has one transmitter. **Esc**
  stops them all. If Tx is enabled in two at once, the list says so.
- **Every contact is logged,** whichever WSJT-X made it.
- **Setup, slice by slice.** Raise **Slices to monitor** in Setup and each slice
  gets a group of its own: whether its WSJT-X is running and reporting, with its
  frequency, and the exact values for its Reporting, Radio and Audio settings. An
  item is ticked only when WSJT-X's reports show it. You enter the values in
  WSJT-X; the app cannot read or change another program's settings. Enter each
  slice's **CAT port** as your SDR program lists it, 4532 and 4533 to begin with,
  and the instructions follow.
- **Running but not heard.** If a WSJT-X has been running for 20 seconds and
  nothing from it arrives, the list and Setup name it and say which setting to
  change. A UDP Server set to a network address, for instance, never reaches the
  app.
- **Starting them all from Connect.** Each WSJT-X past the first is started with
  a rig name, `SliceB` and so on, which gives it settings of its own. macOS drops
  that name when a sandboxed app opens a program, so there is one step to do once
  on each Mac: in Setup, **Copy Setup Command and Open Terminal**, then ⌘V and
  Return. That puts a script named `start-wsjtx` in
  `~/Library/Application Scripts/org.b5n.QSOPartyLogger`, a folder whose scripts
  the app can run but not change. The script runs outside the app's sandbox; it
  accepts `SliceB` to `SliceH` and only starts WSJT-X. Delete it to undo this.
- **What Connect then does.** With no WSJT-X open, ⇧⌘F starts one for each slice.
  With some open, the missing ones follow after about 20 seconds, once every open
  one has been heard. One you quit stays quit until you connect again. A slice
  added while connected has a **Start** button in Setup. Disconnect closes the
  ones the app started and leaves the others open. Used on
  2026-12-30 to start two, one for each slice of a FLEX-6400.
- **Without the script,** ⇧⌘F starts only the plain WSJT-X. Setup gives the
  command that starts each other one from Terminal:
  `open -n /Applications/wsjtx.app --args --rig-name=SliceB`.
- **Its settings.** The same UDP server and port as the first; its slice's own
  DAX channel as Input; and its own CAT port. In AetherSDR each CAT port belongs
  to one slice and moves transmit to that slice when it is keyed, so WSJT-X's rig
  is **Hamlib NET rigctl** at `127.0.0.1` and that port.
- **The plain WSJT-X** — the one with no rig name — is the only one that can use
  the app as its radio, that the app switches to a configuration, and that a
  typed `FT8` or `FT4` changes. ⌥⌘F brings forward whichever macOS lists
  first.
- **Give the plain one a CAT port too.** Through AetherSDR, the app's own radio
  follows the slice you pick there. With the plain WSJT-X using the app as its
  radio, picking the other slice would move it to that slice's frequency and
  transmit there. The app refuses to key when it sees that, and says so. With its
  own CAT port, the plain WSJT-X stays on its slice whichever one you pick.

**One-time WSJT-X settings, for either way:** Settings › Reporting › **UDP
Server 127.0.0.1**, port **2237**, **Accept UDP requests** on. UDP reporting
has to be on for WSJT-X to transmit through the app at all: the app keys the
radio only while WSJT-X's UDP reports are arriving. **To have every contact
logged without WSJT-X asking:** on the same Reporting page turn **Log
automatically** on and **Contesting only** — the box beside it — **off**.
*Contesting only* is on by default, and with it on WSJT-X logs by itself only
in its special operating activities; for an ordinary FT8 contact it puts up
its Log QSO window and waits for OK, as it does with *Prompt me to log QSO*.
(Read from WSJT-X 3.0.2's source; nothing in its UDP protocol lets another
program press that OK.) Either way, a contact reaches this app's log the
moment WSJT-X logs it. If you want a single click there
to start calling, also turn on General › **Double-click on call sets Tx
enable**. Without it, ⇧⌘Return selects the station and you enable Tx in
WSJT-X.

**Setup** is the gear on the list, or **Help › WSJT-X Link Setup…** from the
keyboard, which shows the list first if it is hidden. Opening Setup never
starts the link or WSJT-X by itself, so a port can be changed before
**Connect**. It holds the UDP port,
the radio-link port, an optional WSJT-X *configuration* to switch to while
linked, and how many slices to monitor; WSJT-X is switched back on letting go.
Return applies changes to the first three, and the slices and their CAT ports
are kept as you change them. The
checklist there ticks an item only once the link has seen it working. The two
settings it cannot see are listed without a tick. **Disconnect** — the button
in Setup, or **Help › Disconnect WSJT-X** from the keyboard — lets go of
WSJT-X: its configuration is put back, and it is closed if the app opened it.
It also hides the list, so the next ⇧⌘F shows it and connects again. WSJT-X
is let go the same way when the window holding the list closes, when the last
log window closes, and when the app quits; on quitting, the app sends the
unkey to a radio it was keying for WSJT-X and disconnects it before exiting
(not yet tried on a radio).
Errors appear beside the setting they concern, never as an alert. For
example, a UDP port another program already holds is named with the setting
to change. JTAlert, GridTracker and RUMlogNG can all want port 2237, and only
one program at a time can have it.

**RUMlogNG.** If RUMlogNG also gets contacts directly from WSJT-X, through its
own UDP listener or WSJT-X's secondary UDP server, every FT8 contact reaches
it twice: once from WSJT-X and once from this app's broadcast. Turn one off:
either the direct path (RUMlogNG's WSJT-X listener, or WSJT-X's secondary
UDP server), or this app's feed (**Send QSOs as they are logged** in the
**RUMlog** toolbar pane). Keeping this app's feed is the better choice,
because its copy carries the contest in its Note.

If RUMlogNG is itself listening for WSJT-X on the same UDP port (2237 by
default), this app cannot open that port and says so beside the UDP port
setting. Either stop RUMlogNG listening for WSJT-X, or give WSJT-X and this app
a different port; RUMlogNG then gets each contact once, from this app's own
broadcast.

Everything the link does is traced to the unified log, category `digital` —
`/usr/bin/log show --predicate 'subsystem == "org.b5n.QSOPartyLogger" && category == "digital"' --last 10m`
shows it starting, WSJT-X's heartbeat arriving or going silent, each reply and
halt sent, each contact appended or refused with its reason, and the radio
link's commands and every unkey with its cause. (zsh shadows `log`, so give the
full path.)

## Scoring

The score sidebar shows a running total, a QSOs-by-band/mode matrix, the full
multiplier checklist and bonus status — all computed from the active party's own
rules. Points by mode, multiplier scope (once, per band, per mode, or both),
bonus stations, mobile activation bonuses, power and station-category
multipliers, and 1×1 word trackers where the sponsor runs one. Dupes are flagged
but kept, because sponsors want them in the log. A **NEW MULT** badge appears
before you log. The log list's **Pts** column is what the engine paid each row —
the same breakdown the sidebar totals, so a Skeeter Hunt row reads 3, 2 or 1 by
the number or power it sent, and a dupe reads 0. Hide the sidebar with **⌃⌘S**
when the window has to be small — the station strip carries the total meanwhile.

- **A contact missing part of its exchange earns nothing.** A contact whose
  received exchange lacks an element the contest requires — an in-state
  entrant's row with no location, a name party's row with no name — is flagged
  **NO CREDIT** and left out of the Cabrillo file; the ADIF keeps it. A missing
  QSO number alone does not cost the contact its credit (as in N1MM: missing
  serial numbers "do not matter"), and a report never counts.

Each party names its own multiplier class, so NAQP counts *NA entities*, BCQP
*districts* and QCQP *regions* — nothing says "county" at a party that doesn't
have any.

**Copying the summary.** Right-click the score card — or press **⇧⌘C** — to put
the whole summary on the clipboard as fixed-width text, shaped after N1MM's
Score window: the band-by-mode matrix, the score components, the Skeeter/QRP/QRO
split where a party has one, and each sponsor's own QSO count and score for a combined
entry. That's the block a summary email or a 3830 post wants. Every figure comes
from the same breakdown the sidebar draws, under the same labels, so the paste
and the screen can't disagree.

### Rate

Beside the score, on the same lines, four figures in QSOs per hour:

| | |
| --- | --- |
| **Last 10** | Across the last ten QSOs, measured to *now* — so it falls away while you are off the air instead of reporting a run that has already died |
| **60 min** | Contacts in the trailing hour. A count, not a projection, and the one figure that reaches zero when the band does |
| **Hour** | This UTC clock hour so far, and where it lands at the current pace — `15→39` |
| **On air** | Averaged across time in the chair, breaks of 30 minutes or more excluded, so an overnight does not halve it |

Short windows are counted in QSOs and long ones in minutes on purpose: a
ten-QSO window always holds data and widens itself when things go quiet, while
only a clock-based window can fall to zero. Anything the log cannot yet support
reads `—` rather than a confident number — two contacts ten seconds apart are
not 120/hr. Dupes and out-of-scope contacts are excluded, so rate and the QSO
count beside it always agree.

### Operating time

Where a contest limits how long you may operate (the RTTY Roundup's 24 hours, CQ
WPX RTTY's 30, the NAQPs' 10, Sweepstakes, the 10 Meter Contest and Field Day's
24-hour class), the score card adds the hours you have **used** and have
**left**, counted from your first contact. The Roundup also shows its **breaks**,
since only two count.

The figures answer one question: if you work a station now, does it count? So
time used runs on through a pause. After five quiet minutes the card names the
UTC time at which the pause becomes off time, and from then the pause is given
back. The time left turns orange in the last hour and red at the limit, when
more contacts won't score. A multi-operator entry in a contest that limits only
single operators shows nothing, and a finished log keeps its final figures.

### The Advisor

The app measures nearly everything a contest decision needs — four rate
windows, the exact worked-multiplier set, spots with counties on them, every
bonus rule and operating window. The Advisor, at the top of the score sidebar,
is the part that *reads* them back to you.

**It states facts, never orders.** The line on screen is a true sentence about
your own data — "Run fading: 18/hr last 10, down from 46 the past hour" — and
whatever usually pays lives in the tooltip. It is silent whenever it has
nothing true to say, which is most of a contest, and it never logs, never keys
and never moves the radio.

| | |
| --- | --- |
| **Run health** | Your run has halved against its own trailing hour, and held there for three minutes. Fires at 0.5×, clears at 0.75×, so it cannot flap |
| **Move calls** | Where the next hour is, and in which posture: every band and both Run and S&P, ranked by workable spots, needed multipliers, your own measured rate there, and — for a run — how the sky is likely treating that band. A working run is never interrupted |
| **Needed multipliers** | Unworked counties on the air right now, each a chip that tunes the radio and drops the call in the entry bar, exactly as a band-map click does |
| **Bonus stations** | The party's own bonus call while it is still earnable, naming what remains — "W7DX worked on CW — Phone bonus open" — with its frequency when somebody has spotted it |
| **Operating windows** | The last two hours of a window counting down, the next one's opening time between them, and silence after the last one closes |

**Score, or QSOs** (**⌥⌘A**, shown in the header). Score prices a new
multiplier heavily, because it multiplies everything. QSOs prices every valid
contact the same, which is what the State QSO Party Challenge pays — there a
needed county is worth exactly one QSO. One census, two yardsticks: the same
band map can recommend the
multiplier-rich band under Score and the busy one under QSOs. The setting is
global, because a Challenge season is a season rather than a log.

**The sky, honestly.** Sunrise, sunset and the gray line come from your grid
square and NOAA's own solar equations, checked against the US Naval
Observatory. Solar flux and the planetary K index come from NOAA SWPC, at most
once an hour, cached so a contest that opens offline still starts with what was
last true. All of it is *tendency, not measurement*: a spot you can see always
outranks it, the wording always says "usually", and the observation time is
always named. No grid, no network, or a reading over six hours old, and the
Advisor simply runs on what it can see.

A **NON-ASSISTED** entry never receives a spot at all, so every spot-derived
line is silent for it by construction — what remains is your own log and the
terminator, which are nobody's assistance. Right-click the header to silence
any single kind, or the Advisor entirely; **⇧⌘A** collapses it.

### The multiplier checklist

Every class the party counts is drawn whole — worked *and* still needed — so the
sidebar answers "what am I missing", not just "what have I done". NAQP shows all
50 states plus DC, the 13 provinces and the sponsor's 47 NA entities from the
first contact of the weekend.

Where a party counts a multiplier more than once, each chip carries a strip of
blocks beneath it, one per band, filled as that band is worked — N1MM's
Multipliers window in a 270pt column. A chip only goes fully green once every
band is done, so it can never read "worked" while five multipliers remain on it.
Hover any chip for what's still needed. **⇧⌘M** expands or collapses every list
at once, and each party remembers what you left collapsed.

The lists come from the party definition, so they are exactly what that sponsor
credits: a party that aliases DC to Maryland never lists DC as its own chip, a
home state reachable only through its counties is still listed, and OhQP shows
11 provinces where NAQP shows 13. Two tests drive every roster token of every
bundled party through the scorer in both directions to keep the checklist and
the score from ever disagreeing.

DX is the one class with no checklist — 340 entities is not a roster to chase —
so worked entities are listed as text.

### Needed multipliers on the air

When somebody spots a station that would give you a multiplier you still need,
that multiplier is outlined in red in its list, in every contest that counts
multipliers. **Click it and the radio goes there**, with the call in the entry
row, as a band-map click does. N1MM's Multipliers window is the model; this goes
further where it could.

- **Which station.** This band and mode first, then this band, then this mode,
  then anywhere. Among equals, a location the spot or the callsign proves comes
  before one looked up, then the newest spot. **Click again** while the radio is
  still there and it goes to the next station for the same multiplier.
- **What the colours say.** A strong outline is a station on the band you are on,
  a faint one a station on another band. Where a multiplier counts per band or
  per mode, the block it would fill turns red.
- **Hover** for every station good for it — frequency, mode, and where its
  location came from when the spot didn't say: this log, an earlier log, or the
  call history file. **Right-click** to pick one of them.
- **Lists with no checklist** — DXCC entities, WPX prefixes, a party's DX — show
  the spotted ones you need as chips, this band's first, forty at most. Every
  heading counts its own (*3 spotted*), so a collapsed list still tells you.
- **⌘G** / **⇧⌘G** tunes to the next / previous one from the keyboard, up or down
  in frequency, across bands, with the sidebar shown or hidden.

A station whose location nobody knows marks nothing; it is never guessed. The
band map's filters apply here too, except *Hide worked stations*: a rover or a
park activator worked before may be somewhere you still need. A spot whose
comment names a mode the contest doesn't count is left out. Lists kept for
awards, and the W1AW states, aren't multipliers and aren't marked.

### DX entities

Where a sponsor counts DXCC entities one by one, they are counted one by one:
22 of the 35 parties that count DX say so in their own words, and the other 13
grant a single DX multiplier, which is also what their rules say. Entities come
from the **ARRL DXCC List**, so `DL1ABC` and `DJ2XYZ` are one Germany, and the
Maine, New Hampshire and Salmon Run allowances that used to collapse into one
multiplier now count in full.

The entity is read from the received prefix where the sponsor's exchange
carries one, and from the **worked callsign** where the exchange is the bare
word `DX` — the same split N1MM makes. A token that is both a state code and a
prefix is decided by the callsign, so `PA0AAA` is the Netherlands and `W3XYZ`
is Pennsylvania. Nothing is guessed from a token's shape any more: a mistyped
county is an error again.

Each entity is labelled with the prefix an operator would recognise, and the
app checks that label list for you — once a day at most, at launch or contest
load, taking effect at the next launch rather than mid-contest. It can only
change a label, never a score.

For the combined May weekend the sidebar breaks down **QSOs by party** —
Indiana, 7QP, New England, Delaware — each with its own score, its
counties-worked count and a ✓ once it clears the Challenge's two-QSO bar. The counts and scores are
each sponsor's own rules applied to its own contacts, and the Cabrillo file
claims no score, because four sponsors read it: the four don't run the same bands and
modes, so two digital Indiana contacts are logged, exported, and worth zero to
Indiana. Contacts a sponsor ignores are shown as ignored, not dropped, and the
county grid groups by contest and then by state.

## Radio control and CW

**Elecraft K3 / K3S** over serial at 4800–38400 baud, with live frequency, mode
and TX polling, and the band stamped onto each QSO. The app asks which model
answered and what options are fitted, so it knows how many voice memories the
rig actually has before it offers you any. RTTY has two roads, and you pick
one: **the radio's own modem** in FSK D over the CAT cable — **the default** —
or a sound card with the app's modem, in AFSK A. See *RTTY through a K3*
(neither yet tried on the air).

**Elecraft KX3 / KX2** over the ACC jack, at the same rates and with the same
live polling and the same two on-board voice memories. They are a separate
entry in the radio menu, and not for tidiness: **a KX is keyed through its own
keyer over CAT**, because its ACC jack carries no key line for the app to use —
tip is receive data, ring 1 is transmit data, and the only keying pin, ring 2,
is a key *output* for driving an amplifier. Everything the app promises about
CW survives that (speed still changes mid-message, Esc still stops the
transmission); what changes is that the radio does the element timing. See
*Keying a KX2 or KX3* below.

**RTTY on a KX3 / KX2 has two roads, and you pick one** in the Messages
editor's RTTY tab — **RTTY is sent and read by** *The radio's own modem* (the
default) or *This app's modem* (`⌥⌘O`). One is used; the other is never used
in its place.

**This app's modem, through a sound card, in AFSK A. Not yet tried on the
air** (`verified: partial`; [`docs/research/kx_rtty.md`](docs/research/kx_rtty.md)).

- **Wiring** (KX2 Owner's Manual B2): the sound card's output to the radio's
  **MIC** jack, and the radio's **PHONES** jack to the sound card's input,
  beside the CAT cable. A Digirig with its KX2 cables is both. The plug in
  PHONES silences the radio's speaker: **⇧⌘H** plays the receive audio on
  the Mac instead.
- **In the app:** *This app's modem*, the sound card as **Radio audio in**
  and **Radio audio out**, **PTT** on *Radio command* (the app sends `TX;`
  and `RX;` around each message). Typing `RTTY` then sends `MD6;DT1;` — DATA
  with the **AFSK A** sub-mode — and the pane shows.
- **The frequency shown is the mark**: in AFSK A "The VFO is tuned to the
  mark frequency. Lower sideband is the default."
- **The tones are 915 / 1085 Hz**, and that is an inference. The manual gives
  915 Hz as the mark for FSK D ("the mark tone is 915 Hz (fixed)") and says
  AFSK A has the same kind of dual-passband RTTY filter; it does not state
  the AFSK A mark. In AFSK A, press **PITCH** on the radio: if it shows a
  mark other than 915, this road will not decode or send where the dial
  says — use the radio's own modem, and note what you saw.
- **Levels.** Receive audio follows the radio's AF gain knob. For transmit
  the manual asks for "no more than 4 to 5 bars of ALC indication", set with
  the RTTY level and the radio's MIC gain, at "5.0 watts or lower".
- **No wide passband strip here.** AFSK A's receive filter is the radio's
  narrow RTTY filter, so the pane shows only the audio around the tones;
  tune by the pane's tuning display, Align (`⇧⌘T`) and the radio's own CWT.
- **Withheld, with the reason**, in FSK D, PSK D and DATA A (*This app's
  RTTY tones need the radio's AFSK A data mode. Type RTTY in the call field
  to select it.*) and in DATA REV.

**The radio's own modem uses the same one CAT cable.
There is nothing to wire and no sound card to choose.**

- **The radio's side.** Typing `RTTY` sends `MD6;DT2;`, which puts the radio
  in DATA with the FSK D sub-mode. That is the radio's own RTTY, which the
  manuals give as a 170 Hz shift at 45 baud.
- **Text decode.** Hold **TEXT** on the radio to turn it on; the app does not
  turn it on for you.
- **Sideband.** Leave `MENU:ALT MD` normal. A radio that reports DATA-REV
  (`IF` mode 9) shows no pane and sends nothing, with *The radio is in DATA
  REV, which turns FSK D over. Type RTTY in the call field to select DATA
  again, or set MENU:ALT MD back to normal on the radio.* Whether ALT MD is
  what makes the radio report DATA-REV is untried; if it is not, a reversed
  sideband sends and reads inverted and the app cannot tell.
- **Sending.** The pane's messages go to the radio as text, in packets of 24
  characters or fewer. The radio keys itself. Each packet, the first among
  them, goes only after the radio has answered a fresh mode read (`IF;DT;KY;`)
  asked after the packet before it — a poll already on its way when a
  packet went counts for nothing — so after a mode change mid-message the
  app hands over nothing more. What the radio already holds is open: how
  much its buffer takes is not in the programmer's reference, so a whole
  message may already be in it.
- **Esc** sends the radio's end-of-text (`^D`) and `RX;`.
- **When a message ends.** It ends when the radio says its buffer is empty
  and it is back in receive, each asked after the last packet went. If it
  never keys (2 s after its first packet; a first packet that never goes
  fails 2 s after the send, saying whether the radio's buffer stayed full or
  its mode was not confirmed), or stays keyed well past the
  time its characters take, it is stopped and the radio bar says why. "The
  time its characters take" is the longer of 45.45 baud (shifts counted) and
  CW at the radio's keyer speed, counted again from each sign of progress —
  whether the radio sends `KY` text at its keyer speed is untried.
- **Reading.** The app reads the radio's decode only while the RTTY pane
  shows, and only in FSK D. The first read after the pane shows holds what
  the radio decoded before it, and is dropped rather than shown as new.
- **Characters.** The radio is handed only letters, figures, the space and
  `/ ? . , -`, and the Messages editor names anything else as left out.
- **CW and RTTY.** CW is not sent while the radio is in DATA — a CW
  F-key there leaves the radio alone and the radio bar says *CW message not
  sent*, with the reason: *The radio is in DATA, where its keyer sends text
  as data, not CW. Change its mode to CW.* — and a
  message's text is handed over only in FSK D. If the radio leaves FSK D
  mid-message, the app hands it nothing more, writes `RX;` (not the `^D`
  Esc sends, which would go in a `KY` to a radio no longer in FSK D), and
  the send reports why. **Whether the radio still sends text it already
  holds — as CW, if it is now in CW — is open**, and on the bench list.
  *Known limit:* until the
  radio's first answer after connecting (about 0.2 s) the app does not know
  its mode, so CW sent in that moment to a radio left in FSK D goes out as
  RTTY.
- **What the pane lacks.** There are no dimmed characters, no tuning display
  and no Align; the frequency shown is the radio's dial, taken as the mark.

All of this is **not yet tried on the air**. What rests on which source, and
what is still open, is in
[`docs/research/kx_rtty.md`](docs/research/kx_rtty.md) (`verified: partial`):
how a message ends, whether `^D` jumps the queue, which characters go, whether
the radio echoes its own text, what the dial shows in FSK D, whether ALT MD
reads as DATA-REV, whether `KY` text goes at 45.45 baud or at the keyer
speed, and the `KY` buffer's size and what empties it.

**QRP Labs QMX+ / QMX** over its USB serial port — the whole series, since they
share one CAT manual. Same live frequency, mode and TX polling. The rig has no
FM and its `MD8` is not a mode but SWR Tune, so nothing you can type into the
mode field will key it into a tune-up. **RTTY is heard and sent through the
radio's own USB sound card**: in Digi mode on the upper sideband the app
decodes the QMX through that card, chosen as **Radio audio in** on the
Messages editor's RTTY tab, and the frequency shown, logged and spotted is
the mark, 2295 Hz above the radio's dial (the app reads the sideband with
`Q1;` on every poll, and never sets it). The F-keys send this app's tones —
the mark the higher tone, 2295 Hz, the space 2125 Hz — into the same card,
chosen as **Radio audio out**, keyed over CAT with `TX;` before the lead and
`RX;` after the tail, as a recording is (*Playing recordings and RTTY tones
through a QMX*, below). **Phone recordings** go out the same way. SWR Tune
takes the pane down while it runs. On the lower sideband, or in FSK Reverse,
the pane stays hidden and the keys say
*This app's RTTY uses the radio's Digi mode on the upper sideband. On the QMX
set Digi menu › Sideband to USB, and use Digi mode, not FSK Reverse.* Leave
the QMX's IQ Mode off (it puts raw I and Q on the sound card, not audio).

*Untried on the air* (`verified: partial`): no real signal has yet been
decoded through a QMX; no RTTY and no recording has yet been sent through
one; and the shape of its `Q1;` reply is inferred, not printed in its CAT
manual — if the pane stays hidden saying the QMX *has not said which sideband
its Digi mode is on*, that inference is what failed. The operator asked for
sending before the bench that proves it (2026-12-17). The bench: on a dummy
load, a second receiver decodes this station's `RYRYRYRY` sent as tones
through the QMX (**Send a test**, `⌥⌘T`). The worry it settles is the
radio's own: in Digi mode a QMX measures the audio tone it is fed and
transmits that frequency, about 100 measurements a second by its manual's
default, against a 22 ms RTTY bit. **If the second receiver does not
decode,** do not send RTTY through the QMX on the air — copy what it does
print (garbled, or nothing), the QMX's Digi menu settings, and the RTTY
level, into [`docs/research/qmx_rtty.md`](docs/research/qmx_rtty.md)'s bench
record, and the app goes back to refusing tones for this radio in a commit
of its own. What rests on what, and what is still open, is in that file.
**The level is the radio's, not yours:** in Digi mode a QMX keys on the level
of the audio it is fed (Digi menu › Rise threshold, 80 % of maximum by
default) and flashes an **E** on its display when "the PC volume is
insufficient". The RTTY level stops at 50 %, which keyed nothing and flashed
that E on the bench (2026-12-17), so for this radio the tones go at 95 % of
full scale and the RTTY tab shows *95 %, set for this radio* where the level
control would be. The Mac's own output volume for the QMX's sound card still
counts: set it to full in Audio MIDI Setup. Output power is set on the radio.
**Tuning one in:** in Digi mode the QMX's receive filter is fixed at
150–3200 Hz (its narrow filters are CW's), and it has no panadapter, so the
RTTY pane shows that whole passband with every RTTY signal in it bracketed:
**⌥⌘↑ / ⌥⌘↓** step to the next one up or down the band, a click takes one,
and **⇧⌘T** takes the nearest. The logger's frequency is the mark; the QMX's
own display reads 2295 Hz lower, its dial.

**FlexRadio 6000 / 8000** over TCP/IP (SmartSDR API, port 4992). Push-based
slice status — no polling — with CW through the radio's CWX keyer,
bidirectional WPM sync, and phone messages streamed to the radio as its own
transmit audio (DAX) over the same connection.

**TCI** — a radio reached through the SDR program that holds it, on that
program's TCI port (AetherSDR's server, port 50001). This is the way to a Flex
over **SmartLink**: the radio's own network API does not cross SmartLink, so
AetherSDR holds that connection and the logger talks to AetherSDR. Pushed
frequency, mode and TX — no polling — QSY and mode set, CW through the
server's macro keyer, WPM sync in both directions, and phone messages sent as
transmit audio over the same connection. See *Connecting through AetherSDR
(TCI)*.

Opening a contest file reconnects the last radio you used, and every connect
*validates* that the radio actually answers rather than letting a dead link
surface mid-pileup. The connection is the app's, not the window's: a second log
window shares the radio rather than opening the port again — every window's
radio bar shows the same frequency, badge and status, Connect and Disconnect in
any of them act on the one radio, and the port is released when the last log
window closes. Connection status lives in the radio bar, not in popups: it
reads "Waiting for radio…" while the link proves out, then shows the live
frequency — or warns **Radio not answering** in orange, with the details one
tooltip away. The button offers **Disconnect** only once the radio has answered;
an unproven link gets **Cancel**.

**CW keying.** A radio with key lines is keyed directly: DTR/RTS line keying
with sub-millisecond software timing (8–50 WPM, optional PTT line with lead and
tail). That is the only path on those radios — it is what lets **Esc** cut a
message mid-character and **⌘=** / **⌘-** change speed *while the message is
still going out*, rather than on the next one. A radio whose control link
carries no key line — the Flex, a radio behind a TCI server, and a
**KX3 / KX2** on its ACC jack — keys through its own keyer instead, and the app hands it text rather than edges.
Each radio does one or the other; there is nothing to choose and no setting to
get wrong.

> **Set your radio's key line up before the contest, not during it.** On the
> radios that are keyed directly there is no fallback, and keying is one-way —
> the radio never reports that it is ignoring the line. On a **QMX** set
> CW menu → *Key from USB DTR* to **USB 1**; it ships as *None* and will sit
> there silently until you do. On a **K3**, set CONFIG:PTT-KEY to map DTR.
> A **KX3 / KX2** needs nothing set up: it is keyed over the CAT cable you
> already have.

**To revise a key, right-click it** (the editor opens at once — there is no menu to pick from) — or press **⌥F1**–**⌥F8**. Either opens the
Messages editor on that key with the caret already in it, on the tab the mode
calls for: the CW text on CW, the Phone tab on phone. An empty slot works too,
which is the one most worth filling.

F1–F8 messages support `{MYCALL} {CALL} {RST} {SERIAL} {NAME} {EXCH}
{MEMBER} {MYPARK} {EVENT}` and default to the active party's own exchange shape — a serial party
sends `{SERIAL}` where the report would go, a name party sends `{NAME}`, and a
QRP-sprint party trails the location with `{MEMBER}`, which keys `NR 13` for a
member number and `5W` verbatim for a power. `{MYPARK}` is your own POTA park
reference(s); `{EVENT}` is the log's event name, and nothing — not even a gap —
when the log has none. The editor
warns you, with a one-key fix (⇧⌘R), when a message contradicts its party's
exchange. Optional cut numbers (599 → 5NN, 40 → 4T). **Esc aborts instantly.**
Messages are stored in the log file *and* remembered per party: save a set for
the Skeeter Hunt and next year's Skeeter Hunt log starts from it, while a NAQP
log gets NAQP's — a set you never touched follows whichever party Contest Setup
picks, and one you edited in that log is left alone. The remembered sets are
files, one per party, in your logs folder's `Messages` subfolder — beside
the recordings' `Voice`, once you have chosen a folder — so other Macs that
have the folder start from the same set; sets saved before the folder was chosen move there by
themselves, and with no folder they stay in this Mac's Application Support.

**Phone keys play voice messages you record on the Mac.** Open Messages →
Phone (⇧⌘V) and record eight memories — `M1 CQ`, `M2 Exch`, `M3 TU`, `M4
AGN?` by default — straight from the microphone: ⌘1–⌘8 record and stop (30 s
maximum), ⌥⌘1–⌥⌘8 play a memory back on the Mac, and each row shows its
waveform and length. Leading and trailing silence are trimmed off
automatically — the start is where your voice reaches 25 dB under the clip's
own peak, so a breath before the first word is trimmed too, with 120 ms kept
either side; ✂ opens a trim editor with a big waveform, two handles, a **Gain**
slider (±20 dB), Auto-trim and Normalize, and everything is non-destructive.
Import a WAV or any audio file instead, or **Copy from another party…** to fill
the memories every party shares — TU, AGN?, 73 and your call — and re-record
only CQ and the exchange. Recordings are kept **per party** and save the moment
the red button stops (names and F-key mappings save with the sheet). ⇢ Radio
plays a memory to the radio exactly as the F-key will, so the level can be set
against the radio's ALC meter with the Level slider.

**Silent phone keys say why.** When every phone F-key would be silent — the
radio hasn't reported its voice memories, the recorder option isn't fitted, the
Mac-recordings path isn't set up, the radio isn't in a voice mode, or no
recordings exist for this party — a
one-line notice under the message row names the blocker and the fix, instead of
a row of bare dashes and an ESM that quietly stands down.

**They live in your logs folder.** Once you have chosen one (`⇧⌘O`),
recordings are kept in its `Voice` subfolder — one folder per party. In a folder
that iCloud Drive or Dropbox syncs, your other Macs have the same messages,
and next year's Texas QSO Party finds this year's. Recordings made before a
folder was chosen move there by themselves the next time the tab loads. With
no folder chosen they stay in this Mac's Application Support, and the tab says
so. The CW message sets remembered per party live beside them, in the folder's
`Messages` subfolder, under the same rules.

On the air the F-keys, ESM, `Esc` and Repeat CQ behave exactly as on CW: the TX
badge shows the caption while the clip plays and clears at the real end, `Esc`
stops the audio and unkeys the same instant, Repeat CQ times itself off the
clip's actual end, and a second F-key during a message **replaces** it — what a
voice keyer does, and what you want when a station answers mid-CQ. Two paths
carry the audio, and the driver decides which:

- **Through a sound card** (Elecraft, QRP Labs QMX): the Mac plays into an
  audio device you pick — the radio's USB codec or an interface into its line
  input — and keys the radio over CAT (`TX;`/`RX;`) with an adjustable lead,
  or leaves keying to VOX. See *Playing recordings through a K3* and *Playing
  recordings and RTTY tones through a QMX* below (the QMX untried on the
  air). If the device goes
  away mid-clip and the Mac never says the clip ended, the app ends it itself
  a second after it should have (plus the device's own output latency — a
  Bluetooth or AirPlay output can be a second or two behind, and is waited
  for): the radio is unkeyed and the radio bar says
  *Voice message not sent* — *The radio's audio output went away.*
- **Over the network** (Flex): the app streams the audio to the radio itself and
  keys it for each message. Nothing to wire; see *Connecting a Flex* — or, for
  a radio reached through AetherSDR, *Connecting through AetherSDR (TCI)*,
  where the audio goes to AetherSDR over the same connection as everything
  else.

Nothing keys the radio until an F-key, Return under ESM, Repeat CQ or ⇢ Radio
asks. If the path isn't ready — no output device chosen, the radio refused the
stream — the phone keys stay inert with the reason in their tooltip and in the
Phone tab, and never fall back to a different source on their own.

**A recording goes out only while the radio says it is in a voice mode** —
USB, LSB, AM or FM. In CW, in a data mode (RTTY) or before the radio has
reported a mode at all, a recording is not played and the radio is not keyed —
not over CAT, not by a stream, and not by VOX, because no audio leaves the
Mac. The control you pressed says why and what to change: the message row's
notice (*Phone keys send nothing: The radio is in CW — recordings are sent in
a voice mode. Type SSB, AM or FM in the call field to select one.*), and in
the Phone tab the sentence under the rows and ⇢ Radio's tooltip, with ⇢ Radio
dimmed. A recording already on the air when the radio leaves its voice mode is
stopped and the radio unkeyed, once. Repeat CQ does not loop in silence: with
the phone keys withheld it does not start, and a pass that finds nothing to
send pauses it, armed — F1 starts it again (the same rule as on CW; see
the keyboard section). This holds on every
road — F-keys, ESM, Repeat CQ, ⇢ Radio — and touches nothing else: playing a
memory on the Mac (⌥⌘1–⌥⌘8), the radio's own voice memories, CW and RTTY are
as before, and with no radio connected nothing has changed. The mode read is
the one the radio reports for what it receives — a K3's VFO A, a Flex's active
slice, the TCI receiver followed — because no radio here reports a separate
transmit mode to the app, so in split, or with transmit on another slice, put
the transmit side in a voice mode yourself.

**The radio's own voice memories remain an option.** Where the radio reports
some (8 on a K3 with the KDVR3 recorder fitted, 2 on a KX3 or KX2), the Phone
tab offers *Phone messages play from: Recordings on this Mac / The radio's
voice memories*. On the radio's memories the app only plays: record them from
the front panel, and three things the app cannot see are whether a memory holds
a recording at all, whether you have re-recorded one since naming it, and
whether an M1–M4 button has been reassigned as a programmable function switch.
Reaching memories 5–8 changes the radio's message bank and leaves it there; the
Phone tab shows which bank the radio is in.

### Wiring a K3 for direct keying

1. Connect the K3's RS-232 port (or KUSB adapter) to the Mac.
2. On the K3, set `CONFIG:PTT-KEY` (menu 103) to `RTS-DTR` — PTT on RTS, CW key
   on DTR. That's what the app expects: it keys DTR, and leaves RTS alone
   unless PTT is switched on.
3. In the app: pick the port, 38400 baud, **Connect**. Both lines are deasserted
   at open, so the rig never keys on connect.

No extra interface needed — the same single-cable setup N1MM uses.

### Playing recordings through a K3

The K3's rear-panel **LINE IN** jack "should be connected to your computer's
soundcard output" (Owner's Manual D10) — a USB audio interface, or the Mac's
headphone jack, into LINE IN.

1. On the K3, set `MAIN:MIC SEL` to **LINE IN** — or leave the microphone
   selected and set `MAIN:MIC+LIN` to **ON**, so the mic and the line input are
   both live and you can answer on the mic between recordings.
2. In Messages → Phone, choose that interface as **Radio audio out** and leave
   **PTT** on *Radio command*: the app sends `TX;` before each recording and
   `RX;` after it, with the **Lead** you set (120 ms to start) so the first
   syllable is not clipped. Choose *VOX* instead if you would rather the radio's
   own VOX keyed on the audio.
3. Level: press ⇢ Radio on a memory and watch the ALC meter. The manual asks
   for the sound-card level "6 to 10 dB below the level at which the sound
   card's output stage starts clipping" — the app's **Level** slider is that
   control — and the K3's `MIC` knob (with MIC SEL on LINE IN) sets the line
   input gain.

The K3S, KX3 and KX2 route computer audio differently; their manuals name the
jack and the menu, and the app's side is the same. The radio's own recorder is
still one setting away — *Phone messages play from: The radio's voice memories*.

### RTTY through a K3

**Not yet tried on the air** (`verified: partial`;
[`docs/research/k3_rtty.md`](docs/research/k3_rtty.md)). A K3 has two RTTY
roads, and the Messages editor's RTTY tab picks one: **RTTY is sent and read
by** *The radio's own modem* or *This app's modem* (`⌥⌘O`). One is used; the
other is never used in its place.

**The default is the radio's own modem.** RTTY on a K3 is new in this
release — no earlier build sent or read RTTY on one by either road — so
there is no earlier choice to carry over: the RTTY tab reads *The radio's own
modem* until you choose *This app's modem*. Which road is the default is
yours to overturn.

**The radio's own modem, FSK D.** Nothing to wire beyond the CAT cable, no
sound card. Typing `RTTY` sends `MD6;DT2;MD6;` — DATA, then **FSK D**, then
DATA again, which sets FSK D's own norm/rev pair to normal (G5 `MD`, note 2:
"The norm/rev conditions for the K3's data sub-modes are handled in two pairs
at present"). On the
radio: hold **DATA MD** and check the data rate on VFO A is **45** (the 45/75
bps choice is the K3S manual's, Rev. A1; the K3's own manual says only that
the rate shows on VFO A, so 45 is unconfirmed on a K3); hold **TEXT DEC** and
select **ON** (a **T** appears under the DATA icon — the app does not turn
decode on). No **PITCH** setting is asked for on this road: the radio's own
modem makes and reads the tones, and the dial is taken as the mark whatever
mark is chosen; choose shift 170, contest RTTY's.
The pane's messages go to the radio as text in packets of 24 characters or
fewer, each only after a fresh mode read (`IF;KY;`) asked after the packet
before it, and the radio keys
itself — the app never writes `TX;` for them. The decode is read with `TB;`,
only while the pane shows (never `TT1;`, which a P3 between the Mac and the
radio would break). A message ends when the radio's buffer is empty and it is
back in receive, each asked after the last packet went — the K3 idles keyed "for about 4 seconds" after the last
character (D10), so the end is read late by that much. A message the radio
has not keyed 2 s after its first packet fails with `RX;`; one whose first
packet never goes fails 2 s after the key with what the radio said — its
text buffer stayed full, it was in FSK D but gave no room, or it never
confirmed FSK D. Esc sends the radio's
end-of-text (`^D`) and `RX;`. The radio is handed only letters, figures, the
space and `/ ? . , -`. Outside FSK D the pane withholds itself with *The
radio's own modem sends RTTY in FSK D. Type RTTY in the call field to select
it.*, and in DATA REV with *The radio is in DATA REV, which turns FSK D over.
Type RTTY in the call field to select the normal sense.*; if the radio leaves
FSK D mid-message, the app hands it nothing more, writes `RX;` (never the
`^D` Esc sends, which would go in a `KY` to a radio no longer in FSK D), and
the send says why. **Whether the radio still sends text it already holds is
open** — how much its `KY` buffer takes is not in the programmer's reference,
nor whether `RX;` or the mode change empties it — so text already handed over
may go out in the new mode, as CW if that is CW. **What the pane
lacks on this road:** no dimmed characters, no tuning display and no Align;
the frequency shown is the dial, taken as the mark ("FSK D is identical to
AFSK A, except that Direct modulation is used", D10). Open, and on the bench
list in the research note: how a message ends, whether `^D` jumps the queue,
which characters go, whether the radio echoes its own text, whether `KY` text
goes at 45.45 baud or at the keyer speed, whether the mark/shift can be read,
the `KY` buffer's size and what empties it, and the K3S.

**This app's modem, AFSK A.** The app's modem hears the K3 through a sound
card and sends it tones the same way, in the DATA mode's **AFSK A** sub-mode,
keyed over CAT as recordings are. CAT stays on the RS-232 port (a USB-to-DB9
adapter does).

1. **Wiring** (Owner's Manual D10). The K3's **LINE OUT** to the sound card's
   input: "Normally, the left channel is main receiver audio … post-AGC but
   pre-AF-gain", and the app decodes only the first (left) channel. The sound
   card's output to the K3's **LINE IN**, as for recordings.
2. **On the K3:** `MAIN:MIC SEL` to **LINE IN**; `CONFIG:LIN OUT` around 10
   ("settings above 10 are usually not necessary, and can in some cases cause
   overloading"). Hold **PITCH** in AFSK A and choose **mark 2125 Hz, shift
   170 Hz** — the app assumes exactly that: its tones are 2125 / 2295 Hz,
   and it cannot read the setting over CAT, so it takes it on trust. D10
   says only "For AFSK A or FSK D, hold PITCH and select the desired
   mark/shift setting" and names one choice, "The lowest mark tone
   selection (915 Hz)"; the rest of the list is not banked, so **2125 may
   not be among them**. Check what PITCH offers: if 2125 / 170 is there,
   choose it; if not, this road will not decode or send where the dial says
   (at 915 Hz the app's tones would go out about 1210 Hz from the dial) —
   use the radio's own modem instead, and note the choices you saw. Leave
   the sideband normal (no **REV**).
3. **In the app:** Messages → **RTTY** (`⇧⌘Y`): **RTTY is sent and read by**
   *This app's modem* (`⌥⌘O`), the sound card's input as **Radio audio in**,
   its output as **Radio audio out**, **PTT** on *Radio command*. Type `RTTY`
   in the call field: the app sends `MD6;DT1;MD6;` — DATA, then AFSK A, then
   DATA again so AFSK A's own pair is in the normal sense — and the pane
   shows.
4. **Level:** send a test (`⌥⌘T`) into a dummy load and set the RTTY level so
   the ALC meter barely moves — D10's audio-shift modes need "the MIC level
   [set] while watching the ALC meter".

**The frequency shown is the mark** — in AFSK A "The VFO displays the RTTY mark
frequency, and LSB is “normal”" (D10). The pane withholds itself, with the
reason on the line under the RTTY keys, in FSK D, PSK D and DATA A (*This app's RTTY tones
need the radio's AFSK A data mode. Type RTTY in the call field to select
it.* — in FSK D and PSK D the K3 ignores `TX;`) and in DATA REV (*The radio is
in DATA REV, which turns the tones over. Type RTTY in the call field to select
the normal sense.*). The sub-mode is read from the radio's own reply, so turning
VFO B under DATA MD is followed. That reply says the sub-mode only in the K3's
extended format (`K31;`); if, after you type `RTTY`, the radio still reads DATA
with no sub-mode, the app asks for that format again — twice at most — and
the reason says so (*The K3 has not said it is in AFSK A since RTTY asked for it…*),
ending with what to do if the radio does show AFSK A: disconnect and connect
it. The same holds for FSK D on the radio's own road. WSJT-X's data mode is now
DATA A, then DATA again (`MD6;DT0;MD6;`), so FT8 after RTTY is not left in
AFSK A, nor in a DATA A you last left reversed.

The **K3S** has a USB sound card of its own — "line-level audio input/output
(audio is digitized by the KIO3B's USB interface)" (K3S Owner's Manual A1) —
which would be chosen as both devices with `CONFIG:RS232` on **USB**. That is
from the manual only; no K3S has been tried.

### Keying a KX2 or KX3

**Nothing to wire.** Connect the ACC jack to the Mac — the Elecraft KXUSB cable,
or any RS-232-level adapter — pick the port, choose **Elecraft KX3 / KX2**, and
**Connect**. CW goes out over that same cable, as text handed to the radio's own
keyer, in packets of 24 characters or fewer paced against the radio's own report
of its buffer. `Esc` sends `RX;`, which "terminates transmit in all modes", and
`⌘=` / `⌘-` reach a message that is still going out — the app deliberately uses
the plain `KY` form rather than the `KYW` one, because `KYW` is documented to
defer exactly those following commands.

Why not DTR keying, as on a K3? Because a KX has no `CONFIG:PTT-KEY`. On a K3
that menu routes the serial port's own DTR and RTS to the key line inside the
radio, so one cable does both jobs. A KX2's ACC jack is receive data, transmit
data, a key *output* for an amplifier, and ground — no key input at all.

You *can* key a KX from a control line, and Elecraft says so: `MENU:CW KEY1`
set to **HAND** makes the KEY jack "an input for an external keying device
(keyer, computer, etc.)". That takes a second wire from a keying interface into
KEY, on a second serial port, which the app does not currently drive — and it
buys the app's own element timing rather than the radio's. If you want it,
say so and it can be built; the CAT path needs no hardware you do not already
own.

> One thing to know: on the radio's own keyer, `Esc` ends the *transmission*
> rather than cutting the current character, and the element timing is the
> radio's rather than the app's.

### Wiring a QMX for direct keying

1. Connect the QMX's USB port to the Mac. It appears as a serial port with no
   "QMX" in its name — plug it in and take the newcomer in the list.
2. On the radio, set **CW → Key from USB DTR** to `USB 1` (it ships `None`).
   The port keys as a straight key, independently of the radio's own keyer, so
   the internal keyer can stay in iambic mode for the paddles.
3. Leave **PTT** off in the radio bar. The QMX maps PTT to DTR as well, not to
   RTS, so a PTT line would fight the key line on the same wire.
4. In the app: pick the port, **Connect**. Baud is whatever you like — it is a
   USB virtual port and the rate never reaches the radio. Both control lines
   are deasserted at open, so the rig never keys on connect.

A QMX is keyed from the line and only from the line — there is no fallback to
its own keyer, on this radio or any other with a key line. (An earlier version
offered both and the choice is gone; see *CW keying* above for why.) Chunking
text against a radio's own send buffer is what the app does on a **KX3 / KX2**,
which has no key line to use instead.

### Playing recordings and RTTY tones through a QMX

**Untried on the air** — tones and recordings alike; the bench is under *QRP
Labs QMX+ / QMX* above. Everything here is the QMX operating manual or CAT
programming manual, firmware 1_04_004, as banked in `docs/research`; where the
banked text says nothing, this says so.

One USB-C cable carries it all: the QMX "appears as both a USB sound card
(24-bit 110dB 48ksps) and a Virtual COM Serial port used for CAT control".
In Messages (`⇧⌘Y`), choose that sound card as **Radio audio out** (Phone tab,
or the RTTY tab's top row — the two share it, with **PTT** and the **Lead**)
and as **Radio audio in** (RTTY tab). It appears under whatever name the radio
gives it; plug the radio in and take the newcomer.

| Sending | On the QMX | In the app |
| --- | --- | --- |
| **RTTY**, keyed over CAT | **Digi mode** (type `RTTY`; the app sends `MD6;`) — "the transceiver must be put into DIGI mode before attempting digital transmissions … otherwise they're just ignored". **Digi menu › Sideband: USB** (the default). **Digi menu › VOX: OFF** (the default), which "requires a CAT command from the PC host application … in order to enable the transmitter" | **PTT**: *Radio command*. The app sends `TX;`, the lead, the tones, a 100 ms tail, then `RX;` |
| **RTTY**, keyed by the radio's VOX | Digi mode and Sideband USB as above. **Digi menu › VOX: ON**: "Any incoming audio from the PC will then operate the Transmit/Receive switch" — and so will "any system sounds on your PC", if they reach that card. The manual adds: "If using VOX, you will also need to disable the CAT timeout feature"; the menu passage it points to is not banked (its CAT switch is `QB`, which the app never sends) | **PTT**: *VOX*. The app sends no `TX;` or `RX;` at all |
| **A phone recording**, keyed over CAT | An SSB mode, **USB or LSB** (the mode the contact is in): the Input setting is the SSB exciter's, "the audio to be routed to the SSB exciter for transmission". **SSB menu › Input: USB** — "The QMX built-in USB soundcard receiving audio from a host PC" — or **Auto**, which routes the microphone "unless the transceiver is switched into transmit by a TX; or TQ1; CAT command", then the USB audio. The manual prints *Ext. mic* beside the setting, which feeds the microphone, not the Mac | **PTT**: *Radio command*. `TX;`, the lead, the recording, the tail, `RX;` |
| **A phone recording**, keyed by VOX | Not banked: the VOX the banked manual describes is the Digi menu's, for "Digital mode operations"; whether the QMX has VOX for SSB is not in what is banked. Use *Radio command* | — |

**PTT** is one setting for both (the recordings and the RTTY tones share it),
so choosing *VOX* for one chooses it for the other; on a QMX the two VOX
cases above are not the same radio setting. Leave **USB Audio menu › PTT
from DTR** at *None* (its default): "Activating PTT via the DTR signal has
the same effect as pressing the actual PTT key", so set to the port the CW
key uses it would press PTT whenever the app keys CW.

The **level**: RTTY has its own (Messages → RTTY, 25 % to start); recordings
use the Phone tab's. Neither banked manual gives a drive level for audio from
a computer, so set it into a dummy load while watching the radio's output.
Nothing is ever keyed on
connect or because a pane opened: `TX;` goes only around a message an F-key,
ESM's Return, Repeat CQ, the Phone tab's **⇢ Radio** or **Send a test** asked
for, or around a transmit WSJT-X asks for through the app, and `RX;` follows on
every way it ends — its end, `Esc`, an output that fails or never finishes, a
disconnect. The radio's CAT timeout (CAT manual, `QB`: "if there is no CAT
command for a specified timeout, QMX automatically returns to receive mode")
does not cut a long message short: the app asks `IF;KS;Q1;` twice a second
throughout.

### Connecting a Flex

Radio bar → **FlexRadio 6000/8000 (TCP)** → enter the radio's IP (mDNS names
work) and port 4992 → **Connect**. CW keys through CWX automatically; there are
no control lines to wire. Each network radio in the list remembers its own
address and port, so switching between two of them is one pick, not a retype.

The first connection triggers macOS's **Local Network** permission prompt. Allow
it, or the Flex is unreachable (System Settings → Privacy & Security → Local
Network if you dismissed it). The app keeps retrying while the prompt is up.

**Transverters: change between HF and a transverter band in SmartSDR.** A Flex
reaches 2 m and up through a transverter, and getting onto one means switching
the slice to the transverter port — SmartSDR's band button does that. Once the
slice is there, typed frequencies on that band work (`146.52`, `146.58`). A
typed frequency the slice cannot reach from where it is — 2 m from an HF
antenna, or 14.050 from the transverter — is refused by the radio, and the
app does not yet hear the refusal: the radio bar can show the frequency you
typed while the radio stays put. Verified on the air on a FLEX-6400
(2026-12-01); moving between two transverter bands is untested.

**Phone messages go to the Flex over the same network connection** — the
recordings you make in Messages → Phone are streamed to the radio as its own
transmit audio, and the radio is keyed for each one. There is nothing to wire
and no sound card to pick. On the first message after connecting, the app
registers itself with the radio, opens a DAX transmit stream and **claims
transmit on it** (`stream set … tx=1` — the radio modulates only the one DAX
TX stream that has claimed, and drops packets from every other); nothing is
keyed until the radio reports the stream is the app's and `tx=1`. For each
message it then selects DAX as the radio's transmit audio source — on every
message, whatever the radio last reported (the DAX button in SmartSDR's TX
panel lights while a message plays) — keys, streams the clip with a short lead
and tail of silence, unkeys, and puts the source back so your microphone works
between messages. It puts the source back only when the radio last reported
DAX off (or never reported it): if the radio had turned DAX off without saying
so, DAX is left on after the message. If the radio refuses the key-down, the
message stops, the source is put back, and the radio's reason is shown.
Whichever slice is the transmitter is what goes on the air.

What to check if the radio keys but nothing is heard, or it puts out no power:

- **No other program on the radio may have its own DAX transmit stream
  selected.** If one does, the radio keys for this app's message and puts out
  **no power** — the radio still reports this app's stream as transmitting,
  so the app does not see it and cannot say so. In AetherSDR that is the DAX
  Audio applet's **TX stream** toggle: it must read **Not selected** while
  this app sends. (Found with AetherSDR on the operator's radio, 2026-12-10;
  another program's selected DAX transmit stream is likely to do the same; see
  [`docs/research/flex_rtty_mode.md`](docs/research/flex_rtty_mode.md).)
- **The DAX control panel's own TX channel must be off.** If SmartSDR's DAX
  application (or any other program) has a TX channel enabled, the radio takes
  its transmit audio from *that* stream and silently drops this app's — PTT
  with silence is exactly what that looks like. Turn that program's TX off
  while you use recordings here; you can turn it back on for digital modes
  afterwards.
- MIC level and RF power on the radio must be non-zero, as for a microphone.
- **In RTTY mode, the transmit filter must pass 2125–2295 Hz**, the app's
  mark and space tones.
- Open **Details — what the radio said** at the bottom of the Phone tab: it
  lists every command the app sent for the stream, the radio's replies and
  status lines, and the packet count, and it has a Copy button. If the radio
  refuses the stream, the reason — with the radio's own response code — also
  appears in the radio bar, and nothing is transmitted. The same lines go to
  the unified log —
  `/usr/bin/log show --last 30m --predicate 'subsystem == "org.b5n.QSOPartyLogger" && category == "voice"'`
  — with the radio's `transmit`, `interlock` and `profile` status lines and
  the transmit slice's mode, filter, DAX and RTTY lines verbatim once per
  change, the radio's reply to each key-down and key-up, and a line per
  message stating the transmit slice.

The Level slider is the only level there is on this path (the radio's speech
processor still applies, as it does to a mic).

**Flex RTTY receive needs no DAX program.** The radio's receive audio comes to
the app over the same network connection, for its built-in RTTY decoder: a DAX
receive stream (`stream create type=dax_rx`) at 24 kHz, opened only when the
app asks for it and closed when it stops or the radio disconnects. It keys
nothing. It uses the active slice's own DAX channel; a slice with none is given
the lowest channel no other stream or slice is using, and gets it back (`dax=0`)
when the stream stops — hiding the RTTY pane writes `slice set <n> dax=0`. A
channel the app assigned is the app's: another DAX program that came to rely
on that assignment while the pane showed loses its audio when the pane goes.
The phone messages above and this stream share one
registered UDP port. What happened is in the unified log:
`log show --last 10m --predicate 'subsystem == "org.b5n.QSOPartyLogger" && category == "rtty"'`
shows the radio's reply to the stream, its status line, the channel chosen and
why, and once a second the stream's packets received, samples delivered, and
*dropped* — packets carrying this stream's id that the app could not read
(other streams' packets are not counted at all). If the Mac's socket for the
radio stops working, the stream ends and the RTTY pane says why. On a Flex
with AetherSDR as the GUI, 2026-12-10, the stream delivered about 187 packets a
second with none dropped; a real signal's decode is not yet confirmed.

**Flex data modes.** Which radio mode each mode word selects (names from
FlexRadio's *SmartSDR Supported Modes* page,
`docs/research/flex_smartsdr_supported_modes.txt`):

| You type or WSJT-X asks for | The slice goes to | The frequency shown is |
| --- | --- | --- |
| `RTTY`, or WSJT-X's RTTY-R | `RTTY`, the radio's own RTTY mode ("Special DIGU mode for ASFK RTTY") | the slice's frequency, which in this mode is the RTTY mark |
| `FT8`, `FT4`, `PSK31`, or WSJT-X's Data/Pkt | `DIGU`, digital upper sideband | the radio's dial |
| (none — `DIGL` picked by hand) | `DIGL`, digital lower sideband | the RTTY mark, 2125 Hz below the radio's dial, while the [RTTY pane](#rtty-with-the-built-in-modem) shows; the dial otherwise |

Each is logged as before, as the one data mode `RTTY` (or what you typed for
FT8, FT4 or PSK31). The app makes its own RTTY tones and sends them over DAX
in either RTTY mode. Typing `RTTY` selected `DIGL` until 2026-12-10; FlexRadio
staff say the `RTTY` mode's indicated frequency is the mark, with mark and
shift defaulting to 2125 and 170 Hz
([`docs/research/flex_rtty_mode.md`](docs/research/flex_rtty_mode.md)). The
app never writes the radio's mark or shift; the radio reports them, as
`rtty_mark` and `rtty_shift`. On a Flex with AetherSDR as the GUI
(2026-12-10), receive audio arrives and a message transmits, in `RTTY` and in
`DIGL`. *Not yet confirmed on the air:* a real signal's decode, which way
Align moves, and the `RTTY` mode's tone sense (taken as lower sideband).

**Flex voice modes.** A slice in `USB`, `LSB`, `AM`, `SAM`, `FM` or `NFM` is
in a voice mode: a recording keys there, and a contact logs as USB, LSB, AM
(`SAM` too) or FM (`NFM` too). `CW`, the data modes, `DFM` (digital FM), the
FreeDV waveform and any mode not on FlexRadio's list (`DSB` among them) are
not, and a recording is refused there with the reason. Until the radio has
said a slice's mode the app shows nothing for it — never a guessed USB.

### Connecting through AetherSDR (TCI)

**When to use it.** *Connecting a Flex* above talks to the radio itself, which
works on the radio's own network or over a VPN. It does not work when the
radio is reached over **SmartLink**. There, let AetherSDR hold the SmartLink
connection and connect the logger to AetherSDR instead, over TCI — the
Transceiver Control Interface, a WebSocket that SDR programs offer to other
programs. On the radio's own network either way works.

1. In AetherSDR, turn the TCI server on: the **Enabled** button in the **TCI
   Server** applet, or **Settings → Autostart TCI with AetherSDR**.
2. Radio bar → **TCI (AetherSDR, ExpertSDR3)**. The address starts on
   `localhost` and the port on 50001 — AetherSDR's default, on this Mac. If
   AetherSDR runs on another computer, type that computer's address.
3. **Connect.**

What to expect:

- **The logger follows the slice that has focus in AetherSDR** — click another
  slice there and the radio bar follows it; typed frequencies and mode changes
  go to that slice. Always VFO A.
- **CW goes out on the radio's transmit slice**, whichever slice has focus, as
  it does on the direct connection. The text is handed to the radio's own
  keyer, so **Esc** stops it (`cw_macros_stop`) but there is no key line to
  cut mid-character.
- **Speed syncs both ways.** ⌘= / ⌘- set the radio's speed at once; a speed
  changed in AetherSDR reaches the logger within a second (AetherSDR does not
  announce a speed change, so the logger asks once a second). The TCI document
  does not say whether a new speed applies to text already being sent, so
  whether a mid-message change takes effect on *this* message is the server's
  choice, not the logger's.
- **The characters `: , ; < > |` are removed from CW text** before it is sent.
  The first three are the protocol's own punctuation; the last three change
  the keyer's speed or run letters together inside macro text. No contest
  message needs any of them.
- **Phone messages go over the same connection.** The recordings you make in
  Messages → Phone are sent to AetherSDR as transmit audio, and the radio is
  keyed for each one; there is nothing to wire and no sound card to pick. For
  each message the logger starts TCI's audio stream, keys the slice that has
  focus with TCI as its audio source, and then sends audio only as AetherSDR
  asks for it — a short lead of silence, the clip, a short tail — unkeys, and
  stops the stream (left running while the RTTY pane is listening to it).
  **Esc** unkeys at once. Nothing is keyed until a message asks, and no
  audio stream is opened until a message asks or the RTTY pane shows.
- **RTTY with the built-in modem works over the same connection.** Typing
  `RTTY` selects the radio's own `RTTY` mode on the slice that has focus
  (`DIGL` through a server other than AetherSDR), the pane shows, and the
  frequency shown is the mark. The receive audio is TCI's own audio stream, which
  keys nothing, and messages go out as phone messages do. What to set in
  AetherSDR for it, and the questions still open until it is tried on
  the air, are under [RTTY with the built-in
  modem](#rtty-with-the-built-in-modem), *Over TCI*.
- **Voice modes agree with the direct Flex connection.** A receiver in `usb`,
  `lsb`, `am`, `sam`, `fm` or `nfm` is in a voice mode, where a recording
  keys (`sam` logs as AM, `nfm` as FM); `cw`, `cwr`, the data modes, and
  `dsb` or any other name not banked are not, and a recording is refused
  there with the reason.

For phone messages, in AetherSDR:

- **The TX stream must be *Selected* in DAX Audio.** AetherSDR carries TCI
  transmit audio on its DAX transmit stream and refuses to key for TCI
  without it. The logger then says *The TCI server refused to key* in the
  radio bar and transmits nothing.
- **The mic profile, MIC level and PROC shape the recording**, because
  AetherSDR runs TCI transmit audio through the same chain as a microphone.
  The Level slider in the Phone tab is the logger's own level, ahead of that.
- **With two slices open, a phone message keys the slice that has focus**,
  while CW goes out on the radio's transmit slice. With one slice, or with
  focus on the transmit slice, they are the same slice.
- If a message keys nothing, or keys and is cut short, open **Details — what
  the radio said** at the bottom of the Phone tab: every command sent on this
  path, what the server answered, and how many blocks of audio went out. A
  server that never asks for audio, or stops asking mid-message, is unkeyed
  within a few seconds rather than left transmitting silence.
- **Phone messages over SmartLink are unproven.** AetherSDR's pages say TCI
  transmit audio rides its DAX transmit stream; they do not say that stream
  is carried over a SmartLink connection, and only trying it on the air will
  settle it. If AetherSDR will not key, the logger shows the reason and
  nothing is transmitted.
- **The first message after connecting can fail once on a slow link.**
  AetherSDR may have to create its DAX transmit stream for that first
  message, and its own page says this can time out over SmartLink. The logger
  waits two seconds, then says *The TCI server did not start the transmit
  audio stream*; press the key again — the stream exists by then.
- **A message that interrupts another waits for the radio to drop first.**
  AetherSDR does not act on a new key until the old one has let go, so the
  logger holds the new message until AetherSDR says the radio is in receive
  (at most a second), then keys.

Three things to know:

- **The TCI port has no password**, and AetherSDR listens for it on every
  network interface. Anything that can reach that port on your network can
  tune and key the radio. That is AetherSDR's design, not something the logger
  can change; a firewall rule is the fix if it matters where you operate.
- If the radio bar says **Radio not answering**, either the logger reached
  *a* port but nothing there spoke TCI — the server is off, or the port is
  not the one in the applet — or AetherSDR is running but has no radio of its
  own yet. In that last case nothing needs doing in the logger: it keeps
  asking, and the frequency appears once AetherSDR has its radio.
- Written from the TCI 2.1 document and AetherSDR's own source (26.12.1), and
  tested against both on paper only: **not yet tried against a running
  AetherSDR or on the air**, and not tried at all against ExpertSDR3. See
  [docs/PROVENANCE.md](docs/PROVENANCE.md).

## Spotting and the band map

**⌘B** opens an N1MM-style band map in a window of its own: a vertical
frequency ruler for the current band with spots plotted where they live, a red
VFO marker tracking the radio, and a dashed line marking your run frequency.
Zoom 25/50/100 kHz or the whole band; click a spot to tune and fill the call,
click empty map to QSY. The title bar and the header say which log the map
belongs to (`KSQP — Band Map`), so two tabs' maps are never confused. It is an
ordinary window at the log's own level — behind another app's window when that
is in front, forward with the app, never floating over everything. Where you
put it, and whether it was up, is remembered across runs, and every tab's map
shares that one size and position: move it in one tab and the next tab's map
appears right there. Only the front tab's map is on screen. At the narrowest
width the header folds onto two lines instead of squeezing.

- **Bolt it to the log window** (**⇧⌘B**, or the funnel's **Window** page)
  when you'd rather not place it at all: the map fastens to the side of its own
  log — right by default, left for a window against the screen's right edge —
  moves, raises, minimises and hides with it, and can't be dragged off. Its
  width is yours. Set it free and it stays right where it is.
- **Two feeds, one map.** Connect any DXSpider or AR-Cluster telnet node
  (toolbar antenna icon), optionally automatically when a contest opens. On top
  of that, the app polls [qsopartyhub.com](http://qsopartyhub.com) for the active
  party — and unlike a cluster spot, a hub spot carries the **county**, which is
  the multiplier you're actually chasing. 39 of the 55 bundled parties have a hub
  page. A spot seen on both feeds is one entry.
- **Settings** (funnel button), on three short pages so nothing has to be
  dragged to be read, and it reopens on the page you left. **Spots**: North
  American stations only, North American spotters only, hide worked stations,
  hide RBN/skimmer spots, hub-only, POTA spots in contest logs, offer the
  spotted county, per mode, per band, and how long spots live (5 min – 2 hr),
  with its own **Reset Filters**. **Tuning**: the band plan switch and how the
  map follows the knob, with **Reset Tuning**. **Window**: the label size and
  the bolt. It's a panel, not a menu — tick everything you want in one visit.
  All filters off by default.
- **Worked stations stay visible**, greyed and struck through so you can watch
  the band fill up, and ⌘↓ / ⌘↑ steps straight over them.
- **Rovers stop hiding.** A mobile that changes county is a new contact: work
  them in one county and they grey out, then come back the moment they spot from
  a county you still need.
- **Colours say what a spot is worth** — N1MM's scheme. **Red**: a multiplier
  you still need. **Blue**: unworked, not a multiplier (or nobody knows where
  he is). **Grey**, struck through: worked on this band and mode, or
  superseded. A cluster spot carries no county, so the app looks the call up
  the way the exchange pre-fill does — your log, previous contests, the party's
  call history file — and a red cluster spot is one whose county lands in the
  exchange field the moment you tune to it. The tooltip says where the county
  came from.
- **Stations you worked land on the map** while you're searching, at the
  frequency you worked them, so a station nobody spotted doesn't leave a hole in
  the band. **Running, they don't** — everyone answering your CQ is on your own
  frequency, which the map already marks, so a good run would otherwise bury it
  under a stack of its own callsigns.
- **Stacked spots** fan out sideways into extra columns rather than being shoved
  off frequency. Twenty calls on one frequency show all twenty. Label size is
  adjustable S/M/L/XL for reading across the room.
- **Band-plan-aware mode switching**: tune into the phone segment and the radio
  goes to SSB — the band's conventional sideband, LSB below 10 MHz and USB
  above, USB on 60 m (IARU Region 2 convention) — into the CW segment and it
  goes to CW, and into the FM part of 10 m, 6 m, 2 m, 1.25 m or 70 cm (146.52,
  446.0) and it goes to **FM**; leave FM for 144.200 and it goes back to SSB. It
  only fires when *the app* moves you, so your own VFO knob never changes mode
  mid-QSO. Crossovers come from 47 CFR §97.305(c); where FM begins is the ARRL
  band plan's. 1.25 m and 70 cm have no CW/phone crossover, so below their FM
  edge the mode is left alone — except FM, which is taken back to SSB, so
  following a sponsor's list from 446.550 to 432.150 does not land you on the
  weak-signal segment in FM. Untick **Follow band plan on QSY** to disable.
- **CQ frequency memory**: sending F1 in Run mode remembers your run frequency;
  **⌘J** jumps back to it after an S&P excursion.
- **Run and S&P follow the knob.** Tune more than the leave-Run distance off
  your CQ frequency (1 kHz on CW and digital, 3 kHz on phone) and the mode goes
  to S&P — a QRM dodge inside it keeps you in Run; tune back within the
  tolerance and you're in Run again, F1 ready to CQ. Only a *change* of zone
  acts, so ⌘R is never fought. Leaving Run pauses Repeat CQ and leaves the mode
  armed, so tuning back finds it ready for F1. Both halves are
  N1MM's ("QSYing will switch to S&P mode"; back "within the tuning tolerance
  of the marker, the program will switch automatically to Run mode"), each
  with its own switch on the funnel's **Tuning** page.
- **The call frame — a ghost call.** Searching, the nearest visible spot within
  the tuning tolerance (300 Hz on CW and digital, 1 kHz on phone; settable)
  appears in the empty call field in the map's colour for it. **Space**, or
  **Return** under ESM, takes it — call and county — and that same Return then
  calls him. Type anything and the ghost is just gone. A call the app put there
  (ghost, spot click, ⌘↑/⌘↓) is erased when you tune more than the tolerance
  away without having typed anything; typed text is never touched. Off, or
  the numbers, under **Tuning**.
- **VFO nudge**: **⇧⌘←** / **⇧⌘→** move the radio 100 Hz down / up without
  leaving the entry field — zero-beating a caller, or edging off a neighbour on
  phone. A burst of presses adds up even before the radio has reported back.

Hub spots are hand-posted, so they live longer than cluster spots — 60 minutes
against 15, matching what the hub itself keeps. Hub polling runs once a minute
and only inside the party's operating window.

### If a cluster node won't talk

The connection popover has a **live node window** showing everything the node
says, and a box for typing node commands (`sh/dx 30`, `set/skimmer`, `bye`). If
a node never answers, keeps re-prompting for a login, or accepts you and then
sends nothing, the app says so rather than sitting silently "connected".

The app waits for the node's real login prompt, answers with your contest call,
runs your startup commands (`sh/dx 30` by default, so the band map is populated
the moment you connect) and handles telnet option negotiation, so nodes behind a
real telnetd work. A cluster on the same Mac works the same way — point it at
`localhost` and your feed's port.

Verified end-to-end against `dxc.wa9pie.net:8000` (DXSpider), `dxc.nc7j.com:7373`
(AR-Cluster) and SDC's telnet server on `localhost:7373`. `ve7cc.net:23` accepts
the connection and prints its banner but never answers the login from this
client — use another node if you hit that.

### NON-ASSISTED means no spots

Declare `CATEGORY-ASSISTED: NON-ASSISTED` in Contest Setup and spotting switches
off completely — Connect is disabled, auto-connect doesn't fire, hub polling
stops, and declaring it mid-contest drops the connection and clears network
spots off the map. Sponsors score any spotting-network use as Assisted, so the
app makes the claim true rather than warning you afterwards.

Spotting *outward* (⇧⌘S) to the hub and to POTA, and your own logged contacts on
the band map, stay available: neither is receiving spotting information. The
cluster row of the spot sheet is the one thing that goes dark, because there is
no node to send through — the sheet says so, in the policy's own words. And if
you switch to NON-ASSISTED *after* taking spots, an orange badge says so —
those contacts are already made. Dismiss it with ⌘.; it returns once more at
Cabrillo export, which is never altered or held up.

A [Special Event Station log](#a-special-event-station-log) is not an entry
and declares no category — Contest Setup shows it none — so there is no claim
for a spot to break: its spots always flow, and the badge never appears there.
Switch the same log to a party and the party's claim governs again at once.

### Spotting to the networks (⇧⌘S)

One shortcut, one sheet, every network that applies. Your operating mode
decides who the spot is for:

| Mode | Call field | ⇧⌘S spots |
| --- | --- | --- |
| Run | anything | **you** — your call, the VFO, your counties from the log, your park |
| S&P | `N4RT` | **N4RT** — the VFO, the county you've copied so far, the park from the P2P field |
| S&P | empty | a blank sheet, cursor in the call field |

You can also right-click a spot on the band map, or a row in the log, to spot a
station you worked earlier. The sheet lists three networks under **Send to**,
each with a checkbox (`⌘1`/`⌘2`/`⌘3`), where it goes, and — once ticked —
**exactly what that network will receive**, so nothing that goes out is a
surprise:

| Network | On offer when | What goes out | Confirmed by |
| --- | --- | --- | --- |
| **DX cluster** | a node is connected (so never under NON-ASSISTED) | `DX 7047 KE5CW AL-QSO-PARTY MDSN …` — the party's Cabrillo name and the county in the remarks, then your comment | the node echoing your spot back — DXSpider's own "proof of receipt" |
| **QSO Party Hub** | the party has a hub page | the form's own fields — call, kHz, county, comment, poster | your call appearing on the board at the next poll |
| **POTA** | the log is an activation (your park from Contest Setup); or, for another station, once you type their park on the row | pota.app's own Add-Spot fields — activator, spotter, kHz, one park, mode, comment, and `QSOPartyLogger` as the source | the board's own list, which the post answers with; else two follow-up reads |

The sheet opens from any log, not only a QSO party's. A log with no party — a
dedicated POTA log — offers the cluster and POTA: its cluster remark leads
with the contest's own identifier (`DX 14250 KE5CW POTA …`), the county row
is not drawn, and the hub row says *QSO Party Hub takes QSO party spots only*.
A Special Event Station log is the same, with two differences: the remark
leads with the log's event name (nothing, when it has none), and the spot is
the **event's call, posted by you** — the cluster is signed in as the
operator, so `DX 14250 W1AW/5 WAS-250` goes out and the world reads
`DX de KE5CW: 14250.0 W1AW/5 WAS-250`; on POTA the activator is `W1AW/5` and
the spotter is you.

A network that isn't on offer stays greyed with the reason in place of the
preview — *Not connected — Spots ▸ Connect*, *This party has no page on
qsopartyhub.com*, *Set your park in Contest Setup to spot yourself on POTA*
— so the way to enable it is never a mystery. The ticks are remembered per
network: untick POTA at home and it stays unticked next time POTA is offered,
without touching your hub and cluster habits. `Return` posts to every ticked
network at once; **Post Spot** waits until every ticked network is satisfied,
and an objection is shown under the row it belongs to (a county the party
doesn't have blocks the hub, not the cluster; a bad park blocks POTA alone),
so you fix it or untick it and nothing is skipped silently.

Every send is confirmed first, because the hub's form has no authentication
and submitting twice posts twice, and fanning one press out to three public
boards makes that rule matter more, not less. County lines go out whole
(`MDSN/LIME`), every county is checked against the party's list first, and
nothing is invented — with no radio connected the sheet waits for you to type a
frequency rather than guessing on a public board. An identical spot inside five
minutes is refused by every network; a changed frequency, county or park never
counts as a repeat. Change county in the log and the sheet opens by itself,
pre-filled.

After **Post Spot** the sheet closes and a **receipt capsule** appears in the
station strip, live: `KE5CW 7047 · Cluster — echoed by the node · Hub — on the
board · POTA — on pota.app`. Grey while anything is still in flight (a 200
means *sent*, not *accepted*), green once every network has shown the spot
back, orange the moment one fails — with the network's own words for why
(`pota.app refused the spot: …`, `The spot was sent but hasn't appeared on the
board`) and a **Retry…** that reopens the sheet with only the failed network
ticked. It leaves by itself twelve seconds after the last change (a minute
after a failure) and comes back for a verdict that lands late, such as the
hub's poll two minutes on. The hub, cluster and POTA windows keep the record.

## Call history files

The N1MM community maintains per-contest **call history files** — rosters of
what each station usually sends. N1MM users download them by hand; this app does
it for you. Pick a party and the newest revision is found, verified and cached,
and from then on typing a call puts what the file knows in the entry row before
the station has said anything: county, state, and the operator's name in the
name parties.

- **Automatic and current.** Fresh revisions are uploaded days before each
  contest, so the app searches for the newest matching file rather than using a
  bundled URL, checking at most once a day — or on the **Refresh** button in
  Contest Setup. A toggle turns the feature off.
- **Between seasons is not an error.** The listing's maintainers take a
  season's files down after it (on 10 December 2026 it held no state QSO party
  file at all), so Contest Setup says plainly that no file is listed at the
  moment, keeps any cached copy in use, and checks again the next day. Only a
  real problem — the site unreachable, a page that changed shape, a refused or
  mislabelled download — shows in orange, and only under the contest it
  happened to.
- **Verified before installed.** A download that doesn't declare the active
  party, or that comes back empty or as an access-denied page, is discarded and
  the previous copy stays in service.
- **A hint, never authority.** Every value has to survive the party's own
  exchange parser for your operating role first. Offers rank below your own log
  and above a spot's claim, grey out until you accept them, and the row says
  **log what you copy**. Nothing from these files ever reaches the score.
- 52 of the 55 bundled parties have a source upstream — 50 on the N1MM
  listing (the K1USN SST's file, the WRT's and the CWT's among them — the CWT's
  prefills the member number, or the place, with the name), and two from
  their sponsors'
  own rosters: the NJQRP Skeeter Hunt,
  where each season's Skeeter-number sheet is discovered from the blog page,
  and the Flight of the Bumblebees, whose self-serve Bumblebee numbers come
  straight from the ARS report page (each bee offered under both its bare
  call and its `/BB` form). Both are converted to the same shape. Arizona,
  Maryland-DC and Vermont have none, and simply show no row in Contest Setup.
- **The ARRL contests and Winter Field Day read their own files**, each
  through a column map, because their exchanges have more pieces than a
  place — the app reads the column that holds each piece and offers it
  into that piece's own field:
  - **ARRL 10-Meter** — `ARRL10M`: the state, province or Mexican state.
    (A DX station's serial number is never offered, from the file or from
    your own log.)
  - **Winter Field Day** — `WFD`: the section. (The file's class column is
    empty; a class is offered from your own logs.)
  - **ARRL International DX, CW** — `ARRLDXCW_USDX`: a DX station's power
    when you are W/VE, a W/VE station's state or province when you are DX.
  - **ARRL International DX, Phone** — `ARRLDXSSB_USDX`: the same two
    pieces, from the Phone weekend's own file.
  - **ARRL Field Day** — no file: the N1MM listing carries none, so there
    is no download row in Contest Setup. Class and section are offered from
    your own logs.
  - **ARRL November Sweepstakes, CW** — `SSCW`: the check and the section.
    (Never the number, and never the precedence, which follows this year's
    power.)
  - **ARRL November Sweepstakes, Phone** — `SSSSB`: the check and the
    section, from the Phone weekend's own file.
  - **ARRL 160-Meter** — `ARRL160`: a W/VE station's section.
  - **ARRL RTTY Roundup** — no file yet: the listing carries one, not yet
    read and checked, so there is no download row in Contest Setup. A
    state or province is offered from your own logs; a serial number never.
  - **CQ WPX RTTY** — no file, and nothing for one to offer: the exchange is
    a report and a serial number.
- **The ICWC MST borrows the CWT's file.** Its own N1MM file left the
  listing during 2026, so the MST reads the CWOPS file for names — many of
  the same operators — and ignores that file's number-or-place column. The
  contest's notice says so.

Cached files live in `~/Library/Application Support/QSOPartyLogger/CallHistory/`.

## Super check partial

The community's **MASTER.SCP** — ~50,000 calls distilled from submitted
contest logs — feeds a quiet strip under the entry row: type three or more
characters of a call and every known call containing that fragment appears,
the exact call in bold once it's complete. A busted copy shows itself
as a call the database has never heard of. Purely for the eye — nothing
from it validates, scores, or fills anything.

- **The party's call history joins it.** When the active party has a call
  history file (for the Skeeter Hunt, the roster of Skeeter numbers), its
  calls appear in the same strip **in teal** — first inside each tier, so a
  roster call is never buried behind the database's — and the label counts
  each source (`SCP 12 · HIST 3`). A call in both shows once, teal. The strip
  is live for a cached roster before MASTER.SCP has landed. What N1MM's Check
  window does with panes, one line does with a colour.
- **Zero setup.** The file downloads itself on first launch and is
  re-checked at launch and contest load, at most once a day, by a
  Last-Modified HEAD — the ~360 KB body only moves when a new release is
  actually out. There is nothing to download by hand, ever.
- **An option.** One toggle in Contest Setup (with the cached release,
  call count, and a Refresh button); off means no strip and no network.
- **Verified before installed.** A download that comes back as an error
  page, truncated, or implausibly small is discarded and the previous copy
  stays in service.

The cached file lives in `~/Library/Application Support/QSOPartyLogger/SCP/`.

## Your season

- **Contest Dashboard (⌘⇧D)** — every contest you've logged, one year at a time
  (⌘[ / ⌘]): totals, each claimed score exactly as the sidebar computed it,
  on-air time with breaks excluded, QSO and score charts, and each party's
  year-over-year trend with your personal best flagged. Return reopens a
  contest's log; ⌘E / ⇧⌘E export it without reopening. POTA logs stay out of
  all of it — an outing is not a contest entry — and get their own row of
  cards and their own history list instead. A contest worked from a park —
  KSQP from a state park, the park set in the log's Setup — is both: an entry
  in the contests table, and an outing in the POTA cards and list, counting
  only the contacts made from the park, with the contest's name beside the
  park in the list. A [Special Event Station
  log](#a-special-event-station-log) is **listed, not counted**: it has its
  row in the contests table — `WAS-250 · W1AW/5 · Special Event Station`,
  the event's name and call, with its QSOs, dupes and time and a dash where a
  score would be — so Return opens it and ⌘E exports the coordinator's ADIF,
  but it is somebody else's call on the air and adds nothing to your season
  cards or the Challenge. ⇧⌘E is off for that row and says why: an event log
  enters no contest, so there is no Cabrillo to submit. Two events under one
  call are two rows; the same event saved twice is one entry's duplicates, as
  two files for one party are.
- **POTA season (cards + history list)** — a second row of headline numbers
  for the year's Parks on the Air: activations (valid · short of 10), parks
  activated, POTA QSOs, park-to-park with distinct parks hunted, and
  states · DX. Below the contests, the POTA history list shows one row per
  outing — each `.qplog` is its own outing, even two parks on one day —
  with its parks, each park's name and state once the park list has been
  downloaded (Contest Setup's POTA section), QSOs, activation validity
  (hover for every park-day), P2P, states, DX and time. Return or
  double-click opens the outing's log;
  the per-park POTA submission files are exported from the open log (⌥⌘E).
- **Compose your dashboard** — every widget (season cards, POTA cards, SQP
  Challenge, contests, POTA history, upcoming) shows or hides from the
  toolbar Widgets menu or `⌘1`–`⌘6`, and the choice is remembered.
- **State QSO Party Challenge tracker** — your estimated standing by the
  sponsor's formula (total QSOs × parties entered), with the ≥2-QSO floor and
  the Bronze-to-Diamond ladder. A combined May entry counts as the four contests
  it's made of, worth up to four multipliers. Only contests the Challenge
  counts are listed — POTA and off-list parties live in their own widgets and
  tables instead of greying up the card. It's labelled an
  estimate — the official score comes from what you post to 3830scores.com.
- **Upcoming contests** — everything left this season, soonest first, with an ON
  AIR badge while a window is open, countdowns, and "entered ✓" once you've
  logged it. All 47 Challenge-approved parties are listed. A standing weekly
  contest is always there with its next session, so the list no longer runs
  empty when the season ends.
- **The logs are the history.** The dashboard reads the `.qplog` files in
  your logs folder — nothing is copied anywhere, so it follows you to any Mac
  with no second store to sync, merge or bloat. Each log carries its own
  score, stamped at every save with the rules installed then, so next year's
  rule updates never rewrite this year's history (a log saved by an older
  version is scored with today's rules and the score cell says so). Delete a
  log and it is gone from the dashboard; drag one into a subfolder to keep it
  without counting. Two files for one contest show the later-modified one and
  name the other; a file that won't decode is named and skipped, never
  overwritten; logs iCloud hasn't downloaded yet are counted so an incomplete
  season doesn't read as a small one. (The old `Contest History.qphistory`
  archive is no longer read or written — delete it when you like.)

## Updates

The app keeps itself up to date; new contests and new features arrive the same
way. There is nothing to download or drag after the first install of a version
that has this.

- **It looks each time it opens**, about ten seconds in, and once a day while it
  stays open. It looks at this project's GitHub releases, downloads a newer
  version in the background, and checks its signature. Anything not signed
  with this app's own update key is refused.
- **It installs when you quit.** The app never restarts itself and never opens
  an update window unasked. One grey line under the entry row says a version is
  waiting.
- **Never while you are operating.** No check goes out, and the line stays
  hidden, while a radio is connected, while an open log's contest is running,
  or within two hours of a contact in an open log. The look as the app opens is
  the one exception, for the radio alone: a log window connects the radio by
  itself, so that look goes out with it connected. A running contest or a
  recent contact still holds it until afterwards. An update that was already
  waiting before the contest still installs if you quit during it.
- **Check for Updates… (`⌥⌘U`, in the app menu)** looks now, at any time, and
  is the one thing that opens an update window.
- **The first Developer ID version asks once.** Releases up to 1.11.0 had no
  lasting signature, so the first time a newer one opens, macOS asks whether
  it may use the existing copy's data, and the app does not open until that is
  answered. It is this app's own settings; without them it cannot open. Later
  updates do not ask. Open it once before a contest, not during one.
- **Two Macs, one logs folder:** let both update. A log saved by a newer
  version can be refused by an older one ([below](#files-and-export)); it is
  never damaged.

## Files and export

Each contest is a `.qplog` file (JSON, with undo). New logs auto-save into your
logs folder, which can be any folder. Logs are saved
in the schema-2 shape — each row carries its sent and received exchange as
element maps, and the document carries the entrant's side and fixed exchange.
Every earlier `.qplog` opens unchanged; a log saved by this build needs this
build or later, and a log from a newer build is refused rather than rewritten.

**The logs folder** (`⇧⌘O`, or the toolbar's Logs Folder button) is where new
logs save themselves, and where your recordings, F-key messages and contest
history live. The pane says which folder it is and who else sees it: this Mac
only, iCloud Drive, Dropbox or another service, a server, or a disk that must be
plugged in. It warns when the folder cannot be reached, and a new log that could
not be saved there says so. *Change Folder…* leaves the logs already in the old
one where they are; *Move It Here* moves the log in front. A log you keep
somewhere else is copied into the folder at each save, unless you turn that off.

The toolbar **Export** menu offers both formats:

- **Cabrillo V3** — per-county-line QSO rows, claimed score, and the full entry
  declaration: operator, assisted, power, station and transmitter categories, a
  multi-op `OPERATORS:` list, club, grid locator and address. The QSO line is
  derived from the contest's own exchange spec — a call echo where the exchange
  echoes the call, `CATEGORY-BAND`/`-OVERLAY`/`-TIME` where a contest has them,
  and `OFFTIME:` lines where it has an operating-time limit. Contest Setup
  collects all of it, so a Single Op **Assisted** or Multi-Two entry exports as
  exactly that. Every field there folds to caps as you type — really folds, so
  what the header carries is what the row showed — with one deliberate
  exception: your email address keeps the case you typed it in, since that is
  the one header a sponsor may write back to. `LOCATION:` is your state,
  province or DX, except that New York asks an in-state entrant for "your
  NYQP-approved three-letter county abbreviation": there it is the county of
  your first contact, and the ADIF still names the state.
- **ADIF 3.1.4** — `CNTY`/`MY_CNTY` with full county names,
  `STX_STRING`/`SRX_STRING`, group ids in an `APP_` field, and the POTA
  fields below when the log is an activation; plus `CQZ`/`ITUZ`, `ARRL_SECT`,
  `PRECEDENCE`, `CHECK`, `CLASS`, `GRIDSQUARE`, `TX_PWR` and `DXCC`/`CONT`
  where a contest's exchange carries them. Every record names
  `STATION_CALLSIGN` and `OPERATOR` — the same call in a contest log nobody
  has [signed on to](#who-is-operating), the
  event's call and yours in a [Special Event Station
  log](#a-special-event-station-log), which also writes the station's
  county, grid and zones on every record.

Suggested filenames follow the log ("2026-08-29 KSQP KE5CW.adi"), and the app
declares the ADIF file type so the save panel keeps `.adi` instead of appending
`.txt`.

### Sending QSOs to RUMlogNG

If your station log lives in RUMlogNG, the contest never needs importing.
The **RUMlog** toolbar button opens a small pane: turn on **Send QSOs as
they are logged** and every contact goes to RUMlogNG the moment you press
Return, in the same UDP packets N1MM Logger+ broadcasts — which is what
RUMlogNG's *QSOs received from N1MM* listener saves. Edits and deletions
follow (an edit is N1MM's own delete-then-replace pair, so RUMlogNG's copy
tracks corrections, not just additions), and so does ⌘Z. County-line
contacts arrive as one QSO per county, exactly as they sit in the log and in
the ADIF.

On RUMlogNG's side: Preferences › UDP › **QSOs received from N1MM** → *Save
QSO*, port 12060. The pane's defaults — `127.0.0.1`, `12060` — reach a
RUMlogNG on this Mac; put another Mac's address (or `192.168.1.255` for the
whole subnet) in the Host field to reach one elsewhere, and allow the Local
Network prompt macOS raises the first time.

**⇧⌘L — Send Whole Log Now** resends every row, oldest first, paced so a
two-thousand-QSO log takes about ten seconds and drops nothing. That is the
catch-up for a log made before the feature was on, a RUMlogNG that was not
running, or a doubt — a QSO RUMlogNG already has is a duplicate by its own
rules. Press it again to stop.

The pane's status line says what left this Mac — *Sent W0BH at 14:32:05z to
127.0.0.1:12060 · 12 this session* — and turns orange, in the kernel's own
words, when a packet could not be sent or the host could not be resolved.
UDP carries no reply, so *sent* never means *saved*; RUMlogNG's log is the
check. Every datagram is also traced to the unified log —
`log show --predicate 'subsystem == "org.b5n.QSOPartyLogger"' --last 10m`
shows `contactinfo KD2KW → 127.0.0.1:12060, 1400 bytes sent`, or why it
was refused.

What goes out is N1MM's `contactinfo` packet field for field, from N1MM's
own documentation (banked in
[`docs/research/n1mm-udp-contactinfo.md`](docs/research/n1mm-udp-contactinfo.md)),
down to `<app>N1MM</app>` — RUMlogNG saves nothing that claims otherwise,
verified against 6.5.1: the contest's Cabrillo name, the time in UTC, band, frequency in 10 Hz
units, mode (`SSB` as the band's sideband, since N1MM's vocabulary is
`USB`/`LSB`), reports, serials, the received exchange, section, zone,
precedence, check, the engine's points and new-multiplier flag, Run or S&P,
and a stable ID per row — plus the `dxcc` and `my_gridsquare` elements
RUMlogNG's own broadcast carries. Anything else on the LAN that reads
N1MM's packets (Log4OM, DXKeeper's gateway, MacLoggerDX…) hears the same
feed.

RUMlogNG has no contest field of its own, and its **Note** is the one place
the packet's comment reaches (its name, QTH, power and grid fields take the
matching elements; the contest name, exchange and section are discarded —
found by sending it a marker packet). So every QSO's Note reads the QSO's
own date and the contest, then the exchange each way exactly as the log
table's Sent and Rcvd columns show it — `2026-09-07 Kansas QSO Party ·
Sent 599 TX · Rcvd 599 DEC` — followed by your own note on the row, after
another middle dot, when you wrote one.

**A Special Event Station log sends nothing unless you say so.** Contacts
made as `W1AW/5` are the event callsign's — its coordinator uploads them —
so they stay out of your own logbook even with sending on: nothing as you
log, and nothing from ⇧⌘L. The pane says so where it would otherwise claim
*Ready* — *Special event log — not sent. Turn it on in Contest Setup.* — the
toolbar button stays plain rather than green, and *Send Whole Log Now* is
disabled. The switch is that log's own, in Contest Setup: **Send this log's
contacts to RUMlogNG**, off by default. Turn it on and the packets keep the
two calls apart — `mycall` and `stationprefix` are the event's call,
`operator` is yours — the contest name is the event's, and the Note says
whose contact it was: `2026-12-16 WAS-250 · W1AW/5 op KE5CW · Sent 59 ·
Rcvd 59`. Turning it on sends nothing late; ⇧⌘L catches up what was logged
before. Every other log is unaffected.

## Texas State Parks on the Air (TSPOTA)

Pick **Texas State Parks on the Air (TSPOTA)** in Contest Setup for the Lake
Area Amateur Radio Klub's contest: Apr 17 0000Z to Apr 19 0000Z, 2027, which is
Friday 7 PM to Sunday 7 PM in Texas. The log is a POTA log — the same row, the
same park picker, the same board on the band map, the same **⌥⌘E** — with the
contest's score on top. Set your park to activate; leave it empty to hunt.

- **A contact counts when one of the sponsor's 80 Texas state parks is at
  either end of it.** Anything else stays in the log and earns nothing. So does
  a contact on 60, 30, 17 or 12 m, which the contest leaves out.
- **The score is points × (power + parks worked + parks activated) + bonus.**
  Phone and digital pay 1, CW 2. Power adds 3 for QRP, 2 up to 150 W and 1
  above, from the power category in Contest Setup. A park is activated at ten
  counting contacts in one UTC day.
- **A station counts once per band, mode and park, at both ends**, for the whole
  contest. FT8, FT4 and RTTY are separate modes. The DUPE warning and **NEW
  MULT** follow the park as you type it, and the band map draws a spot red
  while its park is still needed.
- **The sidebar keeps the list**: all 80 parks, worked or not, the parks you
  have activated, what your power adds, and the bonuses — K5LRK (+5), more than
  three parks activated (+50), one activator worked in three parks (+50). The
  entrance-sign photo (+50) is a box in Contest Setup.
- **Send the ADIF.** The sponsor takes nothing else, by April 30, at
  tspota.org. One file for the whole contest will do, since every contact
  carries its parks. POTA wants its own logs as well: **⌥⌘E** writes them.
- **FT8 and FT4 from WSJT-X get their park from pota.app** when the station was
  [spotted there in the last 30 minutes](#ft8-and-ft4-with-wsjt-x). Otherwise
  add the worked park to the row: a hunter's contact earns nothing until you do.

The rules leave some things open, and Contest Setup lists them. Rules, parks and
the reading of each: [`docs/research/tspota_rules.md`](docs/research/tspota_rules.md).

## POTA activations on any contest

Any contest log doubles as a POTA activation log. Contest Setup has a **POTA
Activation** section on every party — set your park(s) there and each contact
is stamped with them as it is logged, so a mid-contest move (or a rove) marks
only the contacts made after it.

- **Find the park by name or number.** The picker searches a cached copy of
  POTA's own US program list — 12,938 parks — and every word has to match, so
  "lake tx" narrows to Texas lakes and "3051" goes straight to Ray Roberts.
  Click into the empty search box and it offers the **parks nearest you**, in
  miles, from either the Mac's location or your grid square. `↑`/`↓` move
  through the results and `Return` adds the highlighted one; `Esc` clears the
  box and closes the list without touching the mouse or the sheet. Typing a
  full reference and pressing Return adds it outright, which is also how you
  enter a park from another program or one too new to be in the list.
- **It works with no signal.** The list is downloaded once — on an explicit
  button, never silently, since it is about 3 MB and most operators are not
  activating — then searched entirely offline and refreshed weekly. POTA's API
  refuses `HEAD` requests, so there is no cheap way to ask "has this changed?";
  a weekly re-download is the honest substitute. A failed refresh keeps the
  copy you have and says so.
- **Your grid square fills itself.** **Locate** beside the grid field asks
  macOS where the Mac is and converts it to a 6-character locator. It fills
  silently on opening Setup only when permission has already been granted —
  the permission dialog only ever appears from that button — and the field
  stays plain text, so no fix just means you type it yourself.
- **Park-to-park.** While a log is an activation, the entry bar grows a **P2P
  park(s)** field for the other station's park. A reference that doesn't parse
  refuses to log, the way an unreadable Skeeter number does — it is what earns
  the credit. Rows carrying one are tagged `P2P` in the log's Flags column, and
  both sides' parks stay editable afterwards (per row in the editor, or across
  a selection with **My POTA park(s)** in the bulk editor).
- **The export is what POTA credits.** Each row becomes one ADIF record per
  (my park × their park) pair, carrying `MY_SIG`/`MY_SIG_INFO`,
  `SIG`/`SIG_INFO`, and ADIF 3.1.4's `MY_POTA_REF`/`POTA_REF`. That duplication
  is POTA's own instruction for n-fers — work a three-fer and the QSO is listed
  three times, one park each — so activation, park-to-park, and n-fer credit
  all survive the upload. A log with no parks exports byte-for-byte as before.
- **Spot yourself on pota.app from the same ⇧⌘S** that spots you to the
  cluster and the hub. While the log is an activation the spot sheet's POTA
  row is on offer, pre-filled with your first park and the radio's mode as
  ADIF spells it (USB → `SSB`), both editable; the post is the one pota.app's
  own Add-Spot form makes, under `QSOPartyLogger` as the source, and the
  receipt says **on pota.app** only once the board's own list shows it. Work a
  park-to-park station and ⇧⌘S in S&P offers to spot *them*, park taken from
  the P2P field. See [Spotting to the networks](#spotting-to-the-networks-s).

The cached park list lives in `~/Library/Application Support/QSOPartyLogger/POTA/`.
Field definitions, upload rules and the spot API's contract are banked in
[`docs/research/pota/SOURCES.md`](docs/research/pota/SOURCES.md).

## A dedicated POTA mode

Everything above rides a contest. For a plain Tuesday activation — no QSO
party, just a park — pick **Parks on the Air (POTA)** at the end of Contest
Setup's picker. It is always on (no schedule), legal on every band the app
knows including WARC and 60 m, and one log kind serves both directions:
set your park(s) and it is an activation; leave them empty and it is a
hunter log. Either way the P2P field is always in the row. An activation
names itself the way its submission file is named —
`2026-08-26-KE5CW@US-1234`, renaming as you pick the park until the
first save — while hunter logs keep the standard dated name. `⇧⌘S` works
here as it does in a party: in Run it spots you to the cluster and — with a
park set — to POTA, and in S&P it spots the station in the call field.

- **The row is POTA-shaped.** Call, the RSTs, **State**, **P2P park(s)**,
  and **Notes** — no county field, because there is no exchange to parse.
  `Space` walks the whole exchange in air order — call → RST S → RST R →
  state → park → call — because a POTA report is real copy, not a
  contest's fixed 59 (Notes is Tab-only, and keeps your own case), and
  the Log button needs only a call. Type a bare park number — `2518` — and it logs
  as `US-2518`; a quiet caption under the field names the park from the
  offline directory as confirmation. A station's park is offered back when
  they call again on the next band — and **an activator hunting you brings
  his park along**: if the call you type is on the POTA board right now,
  the board's park fills the empty P2P field, fresher than any row from
  hours ago. **The State field offers its best guess in grey** — the
  park's own side first (where he is *sitting*, from the directory or the
  ref's `@subdivision`; a straddling park claims nothing), then what he
  sent you earlier this log, then the callbook's home state — and your
  first keystroke takes it over; typed text is never touched. State and
  Notes get their own columns in the POTA log table, are editable per
  row, and export as ADIF `STATE` (your copy outranking the callbook's)
  and `COMMENT`.
- **Dupes follow POTA's clock, not a contest's.** The same station counts
  again on each band, in each mode, on each new UTC day, and from each new
  park when you rove — the warning line and the engine key identically, and
  a dupe is flagged but never blocked from logging.
- **The sidebar counts your activation.** Any log with your park set — the
  dedicated mode or a QSO party worked from a picnic table — shows a
  **POTA panel**: a meter per park toward the ten QSOs that validate an
  activation (unique call × band × mode this UTC day — POTA does not
  publish whether duplicates count, so the meter under-promises), the P2P
  tally, the outing's **states · DX** spread (from the State field, the
  callbook, and the calls via CTY), and a countdown when UTC midnight is
  under two hours away.
- **Export writes what POTA's uploader wants.** **⌥⌘E** (or Export › For
  POTA) writes **one ADIF per park**, named the way their submission page
  recommends — `KE5CW@US-1234-20260825.adi`, multi-state parks appending
  the state after the date — because POTA requires a separate log per park
  for an n-fer. Pick a folder once; Finder shows the files. Cabrillo is
  deliberately not offered for POTA — there is nothing to submit one to.
- **Hunt from the live board.** In a POTA log the band map also carries
  **POTA's own activator board**, refreshed every minute — each spot wearing
  the activator's park in its tooltip. Click one (or step with `⌘↑`/`⌘↓`)
  and the radio QSYs while the call lands in the entry row **and the park
  lands in the P2P field** — the pounce PoLo can't do, because PoLo has no
  radio. Rows the board drops (QRT, expired) leave the map on the next
  refresh. A *party* log can join the hunt too — turn on "POTA spots in
  contest logs" in the band map's filters — but receiving spots is
  assistance, so the same ASSISTED-category rule as every other feed
  applies there; a POTA log has no such category and always hunts.
- **F1 says CQ POTA.** A POTA log's default messages are composed for the
  program — `CQ POTA {MYCALL}`, `{CALL} {RST}` — and a new `{MYPARK}` macro
  expands to your park reference(s) in any message, in any contest, and to
  nothing from home.

Rules provenance — the ten-QSO UTC-day validity, the separate-log-per-park
requirement, and the file naming — is quoted verbatim with fetch dates in
[`docs/research/pota/SOURCES.md`](docs/research/pota/SOURCES.md) § "POTA
rules for the dedicated mode".

## A Special Event Station log

For the week you are somebody else on the air — `W1AW/5` for ARRL's WAS-250,
a club's anniversary call, a 1×1 — pick **Special Event Station** at the end
of Contest Setup's picker, beside POTA. It is a log, not a contest: no
schedule, no score, no sponsor and no rules of its own. Whatever the event
asks of its operators is yours to follow; the app enforces none of it.

- **Two calls, asked for separately.** Contest Setup's Station section
  becomes **Event callsign** — the call on the air — with **Operator (your
  call)** and an optional **Event name** (`WAS-250`) directly under it. Pick
  the log type on a fresh log and your own call moves down to Operator,
  leaving the callsign empty with the cursor in it; pick a party after all
  and both calls come back exactly as they were, a multi-op list included —
  looking changes nothing. Save waits for both calls. The operator is the
  first call in the field; an `@` host station is never taken for one.
  Below the grid square the section also asks for the station's **County**,
  **CQ zone** and **ITU zone** — the facts the export writes on every
  record — and says in orange, under them, when something typed will not
  reach the file: a zone that is not a zone, a state that is not a state or
  province abbreviation, a county with no US state above it. There is no
  Category section: an event log enters nothing.
- **Your own callsign stays yours.** Saving an event log's Setup never makes
  the event's call the one the app remembers — the next new log still opens
  as you, with the grid, county and zones you just typed carried along.
- **Kept out of your own logbook.** With [sending to
  RUMlogNG](#sending-qsos-to-rumlogng) on, an event log still sends nothing
  until its own Setup switch — **Send this log's contacts to RUMlogNG**,
  off by default — says otherwise.
- **Named for the event.** An unsaved log and its export read
  `2026-12-16 WAS-250 W1AW-5` — the event name where a party's id would be
  (`SPECIALEVENT` with no name), and the portable call's `/` written as `-`,
  as saved file names always have been — and the band map's title is
  `WAS-250 — Band Map`. The same `/` rule now holds for any log's default
  name and for POTA's per-park export files
  (`KE5CW-P@US-1234-20260825.adi`). The name is the event log's alone:
  change the log to a party in Contest Setup and the name and the RUMlogNG
  switch are dropped with it (undo brings them back).
- **The row is call, reports, State and Notes.** No exchange field, because
  there is no exchange to parse. `Space` walks call → RST S → RST R → state →
  call — an event's reports are real copy — and Notes is Tab-only and keeps
  your own case. The State field offers its best guess in grey (what the
  station sent you earlier this log, then the callbook's home state), and
  your first keystroke takes it over. State and Notes get their own columns
  in the log table and are editable per row.
- **No score.** Every contact is zero points, by design — so the sidebar's
  card is headed **QSOS** and headlines the contact count where another log
  shows its score, keeps the rate column and a Dupes row, and drops Points,
  Mults and Bonus. Under it, **SPECIAL EVENT** carries the reach so far —
  `12 states · 3 DX`, from the State field, the callbook and the calls — once
  there is something to count. (Worked from a park, the POTA activation
  panel carries that line instead.) In the [dashboard](#your-season) the log
  is listed but never added to your season.
- **Hunting W1AW for America250 WAS?** Log a `W1AW/…` portable station in an
  event log under your own call and the sidebar adds **W1AW STATES**: how many
  of the 50 you have worked, the needed ones by call district, and the worked
  ones. The state comes from the call (`W1AW/5TX`). For a station that signed
  only its district (`W1AW/9`) it comes from the State field, and the section
  says so when that is missing or belongs to another district. It counts 2026
  contacts and leaves out 60 m, W1AW itself, Guam and Puerto Rico, as ARRL's
  endorsement does. States worked in another log go in Contest Setup, in **W1AW
  states from other logs** (`IL VT`), one `Tab` past the event name. ARRL
  credits only what Logbook of The World confirms, which the app cannot see:
  check [america250.arrl.org](https://america250.arrl.org). On FT8 and FT4, a
  `W1AW/…` station calling CQ from a state you still need is red in the
  [decode list](#ft8-and-ft4-with-wsjt-x), marked *new state TX*, with a sound
  and one key to answer. That starts once the log holds a W1AW contact or a state
  from another log.
- **Dupes are flagged, never blocked.** The same station counts once per
  band and mode for the whole log — there is no daily reset, unlike POTA —
  and a dupe still logs if you want it to.
- **Every band and mode the app knows**, WARC and 60 m included. An event's
  own band rules are the operator's to follow — WAS-250's portable
  activations exclude 60 m, for one.
- **F1 calls CQ for the event.** The default messages are `CQ {EVENT}
  {MYCALL}` and `{CALL} {RST}`; `{EVENT}` is the log's event name, and with
  none the message keys plain `CQ W1AW/5`.
- **The cluster knows you as you.** A cluster account is a person's, so the
  node is signed in with the **operator's** call, never the event's — and it
  connects whatever the Category section last said, because an event log
  claims nothing and [spots always
  flow](#non-assisted-means-no-spots). ⇧⌘S in Run spots the event's call on
  your frequency, from you: `DX de KE5CW: 14250.0 W1AW/5 WAS-250`, the event
  name leading the remark. Nothing is ever posted without the sheet and its
  `Return`.

- **⌘E writes the file the event's coordinator needs.** ADIF keeps the two
  calls apart, and so does the export — every record carries both, and the
  station's own facts with them:

  | Field | From |
  | --- | --- |
  | `STATION_CALLSIGN` | the event callsign — the call on the air |
  | `OPERATOR` | you: the first call in the operator field (the callsign when none is named) |
  | `MY_STATE` | the station's state or province |
  | `MY_CNTY` | `ST,County`, from the state and the county typed in Contest Setup (US states only; written as typed, not checked against ADIF's county list) |
  | `MY_GRIDSQUARE` | the station's grid square |
  | `MY_CQ_ZONE`, `MY_ITU_ZONE` | the zones typed in Contest Setup, when they are zones (CQ 1–40, ITU 1–90) |

  Anything left empty is left out. The worked station's State, your Notes
  (`COMMENT`) and the callbook's name, QTH and grid ride as they do for
  POTA. There is no `CONTEST_ID` — a special event is not a contest. The
  app writes the file and stops there: **the event's coordinator uploads
  it, not you and not the app** (ARRL HQ signs and uploads every W1AW
  portable log to LoTW itself). One file covers the whole log; whether a
  given coordinator wants one per band and mode instead is an open
  question recorded with the sources — ask yours.

The log type has no sponsor to cite. What is banked — the ADIF 3.1.4
definitions its export follows and, as the example it was built for, ARRL's
WAS-250 W1AW/Portable operator guidelines — is quoted with fetch dates in
[`docs/research/specialevent/SOURCES.md`](docs/research/specialevent/SOURCES.md).

## Callsign lookup — QRZ and HamQTH

Type a call and a quiet line appears under the entry row: **who they are** —
name, state, grid, and how far and which way (`Bob · MO · EM48ss ·
412 mi ↗ — HamQTH`). It works in every log, and it is **advisory only**: a
lookup never fills an exchange field, because the exchange is what was sent
on the air, not what a database believes. In a **POTA log** the record is
also saved into the QSO as it is logged, so the ADIF carries `NAME`, `QTH`,
`STATE` and `GRIDSQUARE` — on-air data always outranking it where both
exist.

- **Set it up once** from the toolbar's **Lookup** popover: enable QRZ
  and/or HamQTH, enter the username and password, and press **Check** — one
  live login whose verdict lands inline by the button. Checking saves the
  password to your **login keychain**. macOS asks for your Mac password
  before a copy of the app it does not know may read a saved one, once for
  each service: answer **Always Allow** and that copy, and every later
  release, reads it without asking. An ask comes when a log window opens,
  never mid-contest: the keychain is read once per credential per run, so a
  lookup session renewing an hour into a pileup reuses the copy in memory.
  Usernames stay in preferences, passwords never do. With both
  services on, a picker chooses which is
  asked first — HamQTH by default, since it is free and full while a QRZ
  account without the XML subscription returns limited fields.
- **Frugal by design.** A call is looked up only once it looks like one
  (three characters with a digit), after your typing pauses, and every
  answer is cached for a month — so a free tier's daily allowance is spent
  on new calls, never on repeats. QRZ's own session rules are followed to
  the letter (one login, key reused; their 24-hour refusal is honored with
  a day of silence); HamQTH's hour-long session renews itself.
- **Offline, nothing happens** — the line simply does not appear, and
  logging is never delayed or blocked by a lookup in flight.

The cache lives in `~/Library/Application Support/QSOPartyLogger/Callbook/`.
Both services' interface contracts are quoted verbatim in
[`docs/research/callbook/SOURCES.md`](docs/research/callbook/SOURCES.md).

## Adding a party without writing code

Drop a JSON file in `~/Library/Application Support/QSOPartyLogger/Parties/`.
Files there override bundled parties with the same `id`. Malformed files are
reported with the reason, and the app keeps running on the bundled set. See
`Resources/Parties/ksqp.json` for a complete example:

```jsonc
{
  "schemaVersion": 1,
  "id": "mnqp",
  "name": "Minnesota QSO Party",
  "cabrilloContest": "MN-QSO-PARTY",
  "homeState": "MN",
  "countyAbbrLength": 3,
  "validBands": ["160m", "80m", "40m", "20m", "15m", "10m", "6m", "2m"],
  "points": { "phone": 1, "cw": 2, "digital": 2 },
  "dupeScope": "bandMode",
  "multipliers": {
    "inState":  { "classes": ["state", "county", "province", "dx"],
                  "homeStateCountsViaCounty": false, "countScope": "once" },
    "outState": { "classes": ["county"],
                  "homeStateCountsViaCounty": false, "countScope": "once" }
  },
  "bonuses": [
    { "type": "workStation", "call": "W0AA", "points": 100 },
    { "type": "mobileCountyCount", "per": 5, "points": 500 }
  ],
  "oneByOne": null,
  "counties": [ { "abbr": "AIT", "name": "Aitkin" } ],
  "caveats": [
    { "kind": "scoreAffecting",
      "summary": "Score is a floor — rare-county multipliers aren't modelled.",
      "detail": "Optional. The summary is what Contest Setup's tooltip shows." }
  ],
  "notes": "Verify against current-year rules."
}
```

`caveats` never affects scoring. It classifies the gaps between this app and the
sponsor's rules by what they cost you, so that a warning means something:

| kind | means | in Contest Setup |
| --- | --- | --- |
| `exportBlocking` | the log this app writes can't be submitted as-is | its summary, in orange |
| `scoreAffecting` | the app's total will differ from the sponsor's | one line for all of them, details in its tooltip |
| `ruleInference` | the sponsor's text is ambiguous; this app inferred a reading | nothing |
| `provenance` | source stale or archived; re-check before the next running | nothing |
| `cosmetic` | recorded for completeness, no consequence | nothing |

The one line reads "Score is an estimate. The sponsor's final score may differ."
The other kinds, and `notes`, are for whoever maintains the file and are not
shown in the app.

`bonusStationRule` is for a sponsor who pays for a bonus station and has not named
this year's yet: `"bonusStationRule": {"points": 200, "scope": "perQSO"}` gives
Contest Setup an empty list to type it into. Once it is named, put a
`workStation` in `bonuses` and leave this out. The scopes are `workStation`'s:
`once`, `perMode`, `perBandMode`, `perHFBandMode` and `perQSO`.

`excludedModes` names raw modes the sponsor bars *in so many words* while
admitting their class — `"excludedModes": ["FT8", "FT4"]` where the rules say
"no FT8 or FT4". Rows in them score nothing and the pickers do not offer them.
Leave it out unless a sentence bars the mode: a condition such as "digital modes
must carry the full exchange" bars nothing, and neither does a list that merely
says "SSB" where another sponsor says "phone".

`cabrilloOmitsExcludedModes: true` leaves the rows in those modes out of the
Cabrillo file, and a derived `CATEGORY-MODE:` then describes the rows that are
left, so a CW log with a stray FT8 row in it is a CW entry. The claimed score is
the same either way, since such a row scores nothing, and the ADIF file keeps
every row. Set it beside `excludedModes`, and only where a sponsor's sentence
wants those contacts out of the log, as NCQP's "DO NOT INCLUDE FT-8/4 QSOS in
the regular Cabrillo log" does. Without it, every row is written.

`cabrilloInStateLocation: "county"` puts an in-state entrant's county, the one
their first contact sent, in the Cabrillo `LOCATION:` header instead of the
party's state. Set it only where the sponsor asks: NYQP does ("For fixed
stations in New York, use your NYQP-approved three-letter county abbreviation"),
WIQP forbids it ("It should never contain county information"). ADIF's
`MY_STATE` still names the state either way.

One field is worth calling out because **every part of it is required, on
purpose**. Five sponsors give an in-state station a multiplier for each county
it *operates from*, on top of the ones it works, and no two of them agree on
any detail — so a default would be one sponsor's rule silently applied to the
next:

```jsonc
"inState": {
  "classes": ["county", "state", "province", "dx"],
  "activatedCountyMultiplier": {
    "minCount": 10,              // how many before the county counts
    "countUnit": "stations",     // "qsos", or "stations" for distinct calls
    "countScope": "once",        // this multiplier's scope, NOT the side's
    "categories": ["MOBILE", "ROVER", "EXPEDITION"],
    "notOtherwiseWorked": true   // does working the county forfeit it?
  }
}
```

VAQP counts ten *different stations* where MOQP counts fifty *QSOs*; TnQP grants
it **once** while counting worked multipliers per band, so the scope cannot be
inherited; NCQP gives it to **every** in-state entrant, fixed stations included,
so it is not a roving-category rule; and SCQP alone is additive, counting a
county both sat in and worked twice. This is a *multiplier*, distinct from the
per-county `activatedCountyCount` **bonus** — it compounds against every QSO
point in the log rather than being added once at the end.

Adding a party to the bundled set is governed by
[docs/CONSTITUTION.md](docs/CONSTITUTION.md). Read it first.

## Building

```bash
xcodegen generate
xcodebuild -project QSOPartyLogger.xcodeproj -scheme QSOPartyLogger build
xcodebuild test -project QSOPartyLogger.xcodeproj -scheme QSOPartyLogger -destination 'platform=macOS'
```

Requires Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`). `project.yml` is the source of truth — never edit the
`.xcodeproj` by hand. The app icon is drawn in code; rerun
`swift Tools/GenerateAppIcon.swift` after editing it.

**5989 unit tests**, none of which need hardware, a network or a microphone —
no serial port, no cluster, no HTTP. They cover the scoring engine, county data,
the score cache's one-fold-per-change discipline (typing costs microseconds of
engine work at thousands of QSOs — measured baselines live in the suite),
exporters, the K3, QMX, FlexRadio and TCI protocols (the last with its
WebSocket framing, against RFC 6455's own examples) and the connection lifecycle —
including its sharing between log windows — (driven over `/dev/null` as a
stone-deaf serial port), the voice-memory bank
sequence and its refusal to transmit a memory the radio has not confirmed, the
voice recorder's model and DSP and its per-party files, the sound-card keying
sequence (lead, play, tail, unkey — abort at every point, over a fake output),
what the flow puts on the air from a recording, cluster login and telnet handling, call history
parsing and its prefill priority chain, super check partial parsing, matching
(with the party's call history merged in and marked) and its download client,
the per-row points the log list prints, the per-party message memory, the
repeat-CQ rules (the toggle arms, shortcuts leave the loop alone, the mode
survives Run ⇄ S&P), spot parsing and filtering and navigation, the
spotting policy, outgoing spots — which networks are on offer and why not,
the cluster `DX` command byte for byte, pota.app's own form rules and JSON
body, the fan-out dispatcher and its receipt — the N1MM contact packets
RUMlogNG receives, byte for byte, and the paced sender behind them — the log
shared with N1MM stations, against what two real ones were recorded saying
(`Tests/Fixtures/N1MM`) — the band map scale and column
stacking, the bolt that fastens the map to its window, the band plan, typed
QSY commands, what the radio keys at every step of the entry flow, keyer
timing, the logs folder read as history (each log's saved score, duplicate
files, unreadable files, iCloud placeholders), season stats, the SQP
Challenge formula, the upcoming-contest engine, and the Advisor — solar
geometry pinned against the US Naval Observatory, the SWPC parsers against
payloads captured from the live products, and every advisory's own wording.
The general contest model — token sets, sides, exchange elements, multiplier
classes, point rules, the lowering of every bundled party into it, the cty.csv
table, the WPX prefix rule and the exchange validator — is covered by its own
test files under `Tests/Core/`, including a parity oracle against the party
parser on every party whose exchange has a location (54 of the 55). Since the engine switch, the scoring engine, the
Cabrillo and ADIF exporters and the saved score snapshots all run on that
model for every log — a party's rules reach them by being lowered into it —
and two oracles keep them honest: a golden equivalence corpus (every bundled
party, seeded logs on both sides, scored by the engine that shipped before the
switch and reproduced field by field) and byte-identity export fixtures for
eleven party shapes.

Four notes for anyone working in here:

- What goes on the air is decided by
  [`EntryFlow`](Sources/App/EntryFlow.swift), not by the view, so tests can drive
  the real sequences. Two bugs that put both stations out of each other's logs
  survived eight review rounds while this code was private to a SwiftUI `View`.
- The test bundle is hosted inside the app executable, so every preference goes
  through `Preferences.store`, which the test setup points at a throwaway suite.
  A full run leaves your station profile, radio wiring and cluster history
  untouched.
- A field that holds upper case is built with `uppercasingTextField`
  ([`Sources/UI/Uppercasing.swift`](Sources/UI/Uppercasing.swift)) and never with
  a `TextField` over a folding binding. Folding the value alone leaves AppKit's
  field editor holding what was typed while the model holds what will be logged,
  and the next redraw resolves that by replacing the editor's text — which puts
  the caret at the end of the field, mid-word. The pieces are private to that
  file so the two halves cannot be separated again.
- Never rebuild a copy of the app that is running. The process keeps going, but
  the code identity the kernel recorded at launch no longer matches the file, so
  every sandbox service that checks its caller refuses it — the save panel first
  of all, and ⌘E / ⇧⌘E silently do nothing (2026-08-15). The app now checks
  itself before opening a save panel and says so inline, with the remedy: quit
  and reopen. Build to a path nobody is running from (`Tools/make-dmg.sh` uses
  `build/Release`), and install releases in /Applications.

### Making a release

```bash
Tools/release.sh notes.md
```

It builds the version `project.yml` states, signs it, and writes two files:
`KE5CW-Contest-Logger.dmg` and `appcast.xml`, the signed feed installed copies read.
It publishes nothing. **Both files go on every GitHub release**: a latest
release without `appcast.xml` stops every installed copy from finding updates.
`CURRENT_PROJECT_VERSION` must go up each time — it is what the updater
compares.

- The update key's private half is in the login keychain (account
  `QSOPartyLogger`); its public half is `SUPublicEDKey` in `project.yml`. **Back
  it up.** Without it no installed copy can be updated.
- The app is signed with an Apple Developer ID and notarized, through the
  account in Xcode › Settings › Accounts. Apple keeps the certificate, so there
  is none in the keychain and no password to store. If signing fails the script
  stops; `ADHOC=1` asks for an ad-hoc signature instead.
- Every other build, `Tools/make-dmg.sh`'s included, has no feed and never
  updates itself.
- **Sign a trial copy before opening it:** `Tools/sign-trial.sh <app>`
  (`Tools/make-dmg.sh` does it for you). Xcode's own ad-hoc signature is new
  with every build, so to macOS each trial is a stranger, and it asks for the
  Mac password once per saved lookup password. The script signs with your Apple
  Development certificate in a way the next trial and a release both match.

**The name.** People see KE5CW Contest Logger, from
`Resources/Localized/en.lproj/InfoPlist.strings`. The app's file is still
`QSOPartyLogger.app`: Sparkle installs an update over the copy already there and
never renames it, so a renamed file would leave everyone who updates with the
old name in Finder and the Dock. The bundle identifier, the update key, the
`.qplog` type, `Application Support/QSOPartyLogger`, the keychain items, and
what the app calls itself to other programs and websites all stay too, because
something already saved or published is found by each. Exported files name KE5CW
Contest Logger as what wrote them; ADIF's `programid` stays `QSOPartyLogger`,
because the `app_qsopartylogger_…` fields are named after it.

The updater is [Sparkle](https://sparkle-project.org) 2.11.0, the app's one
third-party package, pinned in `project.yml`.

## Adding a radio

Implement `RadioDriver` — see `Sources/Hardware/Radio/ElecraftK3Driver.swift`
for serial polling, `FlexRadioDriver.swift` for push-based TCP, and
`TCIRadioDriver.swift` for a protocol that needs its own framing on top of the
TCP transport (WebSocket, done in the driver's folder) — and append a
`RadioDescriptor` to `RadioRegistry.all`. Its `connection` field decides whether
the radio bar shows a serial port picker or host/port fields. Kenwood-style
ASCII radios share the `IF` field layout — `QRPLabsQMXDriver.swift` is that
case worked through, including what a radio's own manual leaves unsaid; network
radios get `TCPTransport` for free.
[docs/CONSTITUTION.md](docs/CONSTITUTION.md) governs this too.

## More documentation

| Document | Contents |
| --- | --- |
| [docs/PARTIES.md](docs/PARTIES.md) | Every bundled party in detail: what's unusual, what isn't modelled, where it's `verified: partial` |
| [docs/PROVENANCE.md](docs/PROVENANCE.md) | Every source, fetch date and generator behind the rules, counties, band data and Cabrillo headers |
| [docs/CONSTITUTION.md](docs/CONSTITUTION.md) | The rules for adding a party or a radio. Read before doing either |
| [docs/parties/WORKLIST-2026.md](docs/parties/WORKLIST-2026.md) | Per-party status, remaining work, re-verification schedule |
