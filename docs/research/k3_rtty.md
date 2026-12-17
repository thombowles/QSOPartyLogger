# K3 / K3S RTTY: this app's modem in AFSK A, and the radio's own in FSK D

**verified: partial.** The bytes come from the Programmer's Reference and the
radio settings from the owner's manuals. Nothing here has been tried on a
radio. The open questions are listed below, with the bench steps that would
settle each one.

Written 2026-12-17 for `ElecraftK3Driver`'s `RTTYTonesCapable` conformance;
the radio's own modem (`TextModemCapable`) is the last section.
The operator's radio is a **K3** (not a K3S): CAT over its RS-232 port
through a USB-to-DB9 adapter, audio through the rear LINE IN / LINE OUT jacks
and an external sound card.

## Sources

- **K3S/K3/KX3/KX2 Programmer's Reference, Rev. G5, Feb. 20 2019.** Banked in
  full as [`k3_programmers_reference_g5.txt`](k3_programmers_reference_g5.txt)
  (fetch details in `kx_cw_keying.md` and PROVENANCE; still the current
  revision on Elecraft's page on 2026-12-17). Lines cited are that file's.
- **K3 Owner's Manual, Rev. D10.** Data-mode and line-jack pages banked as
  [`k3_owners_d10_data_excerpts.txt`](k3_owners_d10_data_excerpts.txt),
  fetched 2026-12-17 and sliced by `gen_rtty_manual_excerpts.py`.
- **K3S Owner's Manual, Rev. A1.** The same pages and the USB sound card,
  banked as [`k3s_owners_a1_data_excerpts.txt`](k3s_owners_a1_data_excerpts.txt),
  fetched 2026-12-17 by the same script.

## What the driver does, and the words it rests on

| Behaviour | Bytes | Source |
| --- | --- | --- |
| `RTTY` selects DATA, then AFSK A, then DATA again | `MD6;DT1;MD6;` | G5 `MD`: "6 (DATA)"; G5 `DT` (lines 477–483): "1 (AFSK A)", "Use DT only when the transceiver is in DATA mode" — so the mode goes first. G5 `MD` note 2 (lines 713–717): "DATA and DATA-REV select the data sub-mode that was last in effect on the present band … The norm/rev conditions for the K3's data sub-modes are handled in two pairs at present: DATA A/PSK D, and AFSK A/FSK D. E.g., if the radio is set up for DATA A mode, alternating between MD6 and MD9 will cause both DATA A and PSK D to be set to the same normal/reverse condition" — so the first `MD6;` sets normal the pair the band was last in (DATA A after FT8), and the `MD6;` after `DT1;` sets AFSK A/FSK D's (review Minor 2, 2026-12-17) |
| `DIGI` (a linked program — WSJT-X) selects DATA, then DATA A, then DATA again | `MD6;DT0;MD6;` | G5 `DT`: "0 (DATA A)". D10 (excerpt lines 182–184): "DATA A (generic data mode, USB) is used in most cases". Without it FT8 after RTTY would be left in AFSK A. The trailing `MD6;` is RTTY's, on the same G5 `MD` note 2 (lines 713–717): after RTTY the first `MD6;` sets normal the AFSK A/FSK D pair, and `DT0;` would bring DATA A up in whatever sense its own pair was last left — reversed, FT8 sent and heard inverted; the second `MD6;` sets DATA A/PSK D normal (fix 6 review, Minor 3). The KX driver's `DIGI` is unchanged (`MD6;`) |
| Every other mode | as before, byte for byte | `ElecraftProtocol.cmdSetMode` |
| The sub-mode is read from `IF` | field `d`, index 34 | G5 `IF` (lines 611–633): "d … K3 Extended RSP format (K31): DATA sub-mode, if applicable (0=DATA A, 1=AFSK A, 2= FSK D, 3=PSK D)". A reply shorter than 35 characters gives no sub-mode |
| `K31;` is asked again on the first `IF`, beside `OM;`, once | `K31;OM;` | G5 `K3` (lines 162–166): "K31, K3 Extended Mode: Enables all K3 command extensions". Under `K30`, `d` is "Basic RSP format: always 0", so a `K31;` lost at connect would read DATA A for the whole session. Nothing else is new on connect (Article 11) |
| `K31;` is written again when RTTY's sub-mode is still unsaid (DATA with `d` 0, or no `d`) | `K31;`, at most twice for each `RTTY` typed | Review Minor 1, the same G5 words: an `IF` asked after `MD6;DT1;` (or `DT2;`) that reads DATA with `d` 0 may be a radio in AFSK A (or FSK D) whose `K31;` was lost. Only an `IF` asked after the sub-mode was written is evidence; `DIGI` asks for DATA A, so is never doubted; nothing is written again without a mode asked for. An `IF` too short to carry `d` is doubted the same way. Meanwhile the reason says *The K3 has not said it is in AFSK A since RTTY asked for it. Its replies may have stopped saying the sub-mode, so the app has asked for them again.* — never that it "reads DATA A", which a short `IF` does not say (fix 6 review, Minor 2), and after the second, *…If the radio shows AFSK A, its replies are not saying the sub-mode: disconnect and connect the radio. If it shows DATA A, type RTTY in the call field.* — true either way, where *Type RTTY to select it* would not be |
| The dial is the mark, in AFSK A | `.markIsDial(audio: .lower)` | D10 (excerpt lines 76–80): "AFSK A also uses Audio-shift transmit, but is optimized for RTTY. The VFO displays the RTTY mark frequency, and LSB is “normal”." |
| The tones | mark 2125 Hz, space 2295 Hz (`RTTYTones.lowerSideband`) | On the lower sideband the lower audio tone is the higher radio frequency, so the mark is the lower tone. The 2125 / 170 setting is taken on trust: open question 1 |
| Keyed over CAT | `TX;` … `RX;` | G5 `TX` (lines 1253–1257): "Same as activating PTT … Applies to all modes except direct data, i.e. FSK-D and PSK-D … the TX command is ignored in these modes". `RX`: "Terminates transmit in all modes" |
| FSK D, PSK D, DATA A: withheld | relation nil; *This app's RTTY tones need the radio's AFSK A data mode. Type RTTY in the call field to select it.* | `TX` is ignored in FSK D and PSK D, so tones would be played into a radio in receive. In DATA A "The VFO displays the suppressed-carrier frequency" (D10), not the mark |
| DATA-REV: withheld | relation nil; *The radio is in DATA REV, which turns the tones over. Type RTTY in the call field to select the normal sense.* | G5 `MD`: "9 (DATA-REV)"; note 2 pairs AFSK A with FSK D for norm/rev, and `MD6;` sets normal the pair of the sub-mode in effect when it lands — which is why RTTY ends `MD6;` after the sub-mode, and why typing RTTY clears this. D10: "If this sideband is considered “data reverse” for the present mode, then REV also appears" |
| DATA with no sub-mode read: withheld | relation nil; *The K3 has not said which data sub-mode it is in …* | A short `IF` |
| A change of mode digit or sub-mode is reported | `onStateChange` | Turning VFO B under DATA MD changes nothing else `IF` carries |

## The sound card (D10, excerpt lines 8–60 and 155–184)

- LINE OUT: "These outputs can be connected to your computer’s soundcard inputs.
  Normally, the left channel is main receiver audio, and the right channel is
  sub receiver audio (if applicable). In this case the outputs are post-AGC
  but pre-AF-gain." The app decodes the first channel only — on a K3, the
  main receiver. This answers, for the K3, the "which channel" question the
  sound-card capture left open.
- "Use CONFIG:LIN OUT to set the level … LIN OUT settings above 10 are
  usually not necessary"; for a modem, "Locate CONFIG:LIN OUT and set it to
  10".
- LINE IN: "should be connected to your computer’s soundcard output. The MIC
  gain control sets the line input level when the MAIN:MIC SEL menu entry is
  set to LINE IN", and "sound card gain should be set 6 to 10 dB below the
  level at which the sound card’s output stage starts clipping".
- "If you’re using an audio-shift transmit mode (LSB, USB, DATA A, or AFSK A),
  you’ll need to set the MIC level while watching the ALC meter."

## The K3S (A1)

"A single USB cable can handle all of these interface requirements: …
line-level audio input/output (audio is digitized by the KIO3B’s USB
interface)", with `CONFIG:RS232` set to `USB`; "If a plug is inserted into
LINE IN at the K3S, this line input will override the USB port’s line-in."
The driver is the same; the README describes the K3S's USB audio from this
manual and says it is untried.

## Open questions

1. **The mark and shift.** "Hold PITCH to view and change the received mark
   tone and shift (AFSK/FSK)" (D10). D10 names only "The lowest mark tone
   selection (915 Hz)"; that 2125 is among the choices is not banked, and G5
   has no command that reads the setting. (`IS` reports "the AF center
   frequency", which "will also vary with PITCH" — not the mark.) *Taken
   here:* the README asks for mark 2125, shift 170; the relation does not
   check it.
2. **Whether `IF`'s `d` follows a front-panel sub-mode change at once.** G5
   says it is "the DATA sub-mode, if applicable"; nothing says when.
3. **ALT and REV.** Whether the sideband swap D10 describes ("You can use ALT
   to switch to the other sideband") makes `IF` read 9. And, from G5's
   example rather than a sentence about `MD6;` issued in DATA, that the
   trailing `MD6;` sets the AFSK A/FSK D pair normal: bench step 6b.
4. **LINE IN level and the ALC** with this app's tones and a particular sound
   card: set on the bench.

## K3 bench (dummy load; the operator's word)

1. Wire LINE OUT → sound card in, sound card out → LINE IN. `MAIN:MIC SEL` =
   LINE IN, `CONFIG:LIN OUT` = 10. Connect the app (Elecraft K3 / K3S, the
   RS-232 port, 38400).
2. Type `RTTY`. The radio should show DATA and AFSK A (hold DATA MD), and the
   pane should show. Read `IF;` in a terminal if in doubt: index 34 is `1`.
3. Hold PITCH: set mark 2125, shift 170 (question 1 — note what the choices
   are; D10 names only "The lowest mark tone selection (915 Hz)", so 2125
   may not be offered, and then this road cannot be used as is).
4. Tune to a known RTTY signal (a W1AW bulletin, a contest). Note whether
   the pane decodes it, and whether the frequency logged for a station is
   its mark (compare a spot).
5. Into a dummy load at low power, send F1 (or Messages › Send a test). On a
   second receiver, copy the tones. Watch ALC; set the RTTY level for barely
   any.
6. Turn VFO B under DATA MD to FSK D: the pane goes with *…need the radio's
   AFSK A data mode…*. Back to AFSK A: it returns (question 2). Tap ALT: note
   whether REV shows and the pane goes with *…DATA REV…* (question 3).
   6b. Leave AFSK A reversed (REV showing), select DATA A on the same band
   (or run FT8), then type `RTTY`: the radio should come up in AFSK A with
   no REV, `IF;` mode digit 6 (question 3).
7. Start WSJT-X through the app: the radio should go to DATA A (`DT0`).
   7b. Leave DATA A reversed (REV showing), type `RTTY`, then start WSJT-X
   through the app: the radio should come up in DATA A with no REV
   (`MD6;DT0;MD6;`, question 3).

## The radio's own modem: FSK D over `KY` / `TB` (second commit, 2026-12-17)

**verified: partial** — written from G5, D10 and A1 alone; not tried on a
radio. `ElecraftK3Driver` is now also `TextModemCapable`. The two roads are
chosen, never fallen back to (Article 11): the operator's *RTTY is sent and
read by* picks one. **The radio's own modem is the default** (design call 9;
`AppSettings.rttyModemChoice` already defaulted to it, and the K3 had only
the app's road until now). That default is the operator's to overturn.

The KX's modem (`kx_rtty.md`) is the worked example. Two things differ. A K3
reads its sub-mode from `IF`'s field `d` under `K31`, so one `IF` is a full
mode read and no `DT;` is polled. Its CW is keyed on a line, so the `KY`
queue is the modem's alone. The queue, the single end, the bound and the
fresh-mode gate are **duplicated** from `ElecraftKXDriver` (that file was not
this commit's to edit); a later `elecraft:` commit may fold them together.

| Behaviour | Bytes | Source |
| --- | --- | --- |
| `RTTY` selects DATA, then FSK D, then DATA again, on this road | `MD6;DT2;MD6;` | G5 `DT`: "2 (FSK D)"; "Use DT only when the transceiver is in DATA mode". The trailing `MD6;` sets the AFSK A/FSK D pair normal (G5 `MD` note 2; see the first table). On the app's road it is `MD6;DT1;MD6;`, and `DIGI` is `MD6;DT0;MD6;` on both. The choice itself writes nothing |
| The dial is the mark, in FSK D | `.markIsDial(audio: nil)` | D10 (excerpt lines 85–92): "FSK D is identical to AFSK A, except that Direct modulation is used, via FSK IN, ASCII, or the keyer paddle … The text decoder can be used in this mode"; AFSK A "displays the RTTY mark frequency" (lines 76–80) |
| Withheld outside FSK D (AFSK A, DATA A, PSK D, CW, a sub-mode not read) | *The radio's own modem sends RTTY in FSK D. Type RTTY in the call field to select it.* | AFSK A is the other road's: the two relations are never both stated, since each needs its own sub-mode |
| Withheld in DATA-REV | *The radio is in DATA REV, which turns FSK D over. Type RTTY in the call field to select the normal sense.* | G5 `MD`: "9 (DATA-REV)"; note 2: "AFSK A/FSK D" share one norm/rev setting |
| Nothing on connect; the poll is the family's | `IF;KS;IC;` | Article 11. `TB;` joins the poll only while the RTTY pane shows; `KY;TB;TQ;` only while a message is out. A K3 that never sends text never sees a `KY` (`testDriverNeverSendsKY`) |
| The decode is read with `TB`, never `TT` | `TB;` | G5 `TB` (lines 1199–1207): "rr is the count of received CW/data characters available (00-40)"; "After the K3 responds to a TB command, it clears the RX count to zero". G5 `TT` (lines 1240–1242): "TB must be used rather than TT if a P3 panadapter is attached" |
| The first `TB` after the pane shows is dropped | — | It holds what the radio decoded before; G5 gives no other way to empty it |
| Nothing read while keyed, while a message of ours is out, or outside FSK D is shown as heard | — | Whether `TB` echoes sent text is open (question 8). In CW, `TB` is the CW decode |
| Text goes as `KY` packets of 24 or fewer | `KY CQ TEST…;` | G5 `KY` (lines 669–673): "[text] is 0 to 24 characters"; the blank form, never `KYW` ("processing of any following host commands will be delayed … e.g., KS"). D10 (lines 107–109): "To send, insert text into a “KY” command (e.g., “KY CQ DE N6KR;”)" |
| Each packet waits for an `IF` newer than the packet before it, then room | `IF;KY;` after each packet with more behind it | G5 `KY`: "KYn; where n is 0 (CW text buffer not full) or 1 (buffer full)". "Newer" is the answer to a query written after that packet: the session places every reply by the query it answers, since the radio answers in the order asked, and a poll already on its way when a packet went releases nothing (review Minor 3). A reply answers the oldest owed query of its kind, and gives up every query written before that one; a `?;` — "If a command cannot respond due to such a condition, the K3 will return “?;”" (G5 lines 120–123) — answers the oldest owed query of any kind. So one lost or refused reply never leaves the matching late while the poll runs, and a reply that answers nothing owed (a duplicate, or one whose query was given up) is never fresh (fix 6 review, Important 1 and Minor 1). So after a mode change mid-message the app hands over nothing more. **What the radio already holds is not known** (question 13): packets go as fast as `KYn` says "not full", the buffer's size is not banked, so a whole message may already be in the radio |
| Leaving FSK D (or going to DATA-REV) mid-message drops what is still here and unkeys; the send says *nothing more was handed to it* | `RX;` alone | G5 `RX` (lines 1083–1084): "Terminates transmit in all modes". Not `KY ^D;` first, as Esc writes: `KY` is written only while the radio reports FSK D, and G5 says of `^D` only "Quickly terminates transmission; use with CW-to-DATA" — nothing of a `KY` holding it in CW, where `KY` is "CW … Keying from Text" (`testLeavingTheModeMidMessageDropsTheRestAndWritesNoKY`). Whether `RX;` empties the buffer is question 13 |
| `TX;` is never written for text | — | G5 `TX` (lines 1253–1257): "Applies to all modes except direct data, i.e. FSK-D and PSK-D. (In these cases, just hit the paddle, send a message, or use a KY<text> packet …)" |
| Started on `TQ1;` or a `TB` count above 0 | `TQ;` | G5 `TQ` (lines 1234–1238) |
| Ended when the count is 0, every packet handed over, and `TQ0;` — both asked after the last packet | — | D10 (lines 301–304): "Whenever you pause, the K3 will remain in a data idle state for about 4 seconds before dropping" — an empty buffer while still keyed is not the end. A `TB000;` or `TQ0;` the radio gave before the last packet reached it ends nothing (review Important 1) |
| Never started 2 s after the first packet: fails | `RX;` | Four polls, armed when the first packet goes (review K2). A first packet that has not gone 2 s after the key fails too, with what the radio said: *The radio's text buffer stayed full*, *…was in FSK D but did not say it had room…*, or *…did not confirm it was in FSK D…* — "nothing was sent" in each |
| Still keyed past its time: stopped, fails | `KY ^D;RX;` | The larger of 45.45 baud (shifts counted) and CW at the last `KS` (8 WPM before one is read), plus 10 s, armed again from each sign of progress. A `TB` count asked before the last packet only keeps or raises what the radio is taken to hold, so the bound never forgets a packet (review Important 1). G5 `KY`: "^D (EOT, ASCII 04) Quickly terminates transmission; use with CW-to-DATA" |
| Esc | `KY ^D;RX;` | as above |
| Characters handed over | letters, figures, space, `/ ? . , -` | G5 `KY` maps `( + = % * !` to prosigns and gives `< > @` meanings of their own; `=` is BT, which D10 says "is not transmitted as data" but extends the idle |

### Open questions (the radio's own modem)

5. **How a message ends in FSK D.** Whether `TQ` reads 1 through the whole
   message and the 4-second idle, and 0 after; whether `TB`'s `t` falls as
   the characters leave. The driver needs both.
6. **Whether `^D` jumps the queue.** G5 says it "Quickly terminates
   transmission"; whether a `KY ^D;` behind a full buffer is acted on at once
   or after the buffer drains is not said. Esc also writes `RX;`.
7. **Which characters `KY` sends in RTTY.** G5 lists the prosign mappings for
   CW; what FSK D does with them, and with the five marks the driver keeps, is
   not said.
8. **Whether `TB` returns this station's own text** while it sends. Nothing
   read while keyed is taken as heard.
9. **Whether `KY` text goes at 45.45 baud or at the keyer speed.** G5 calls
   `KY` "CW or CW-to-DATA Keying from Text"; the bound takes the longer.
   The data rate itself is the operator's — "Use VFO A to choose a data rate
   for AFSK A/FSK D (45/75 bps)" (A1, line 221; D10 lines 108–112: "The DATA
   MD display also shows the data speed in bps on VFO A … select them by
   rotating VFO A") — and 45 is assumed.
10. **Whether the mark and shift can be read over CAT** (question 1 again);
    the decode needs the radio's PITCH setting to match the station heard.
11. **Whether the `. . - -` "IMmediately exit" character** (A1, line 324:
    "This character is not transmitted as data") is reachable over `KY`. The
    driver does not use it; it waits out the 4-second idle.
12. **The K3S.** Unbenched; the same commands are documented for it.
13. **The `KY` buffer: how much it holds, and what empties it** (review I2,
    2026-12-17). G5 gives only "KYn; where n is 0 (CW text buffer not full)
    or 1 (buffer full)" and `TB`'s count, which stops at 9 ("if there are
    more than 9 characters remaining to be sent, then t will be 9"); no
    size. Nor does it say whether `RX;` ("Terminates transmit in all
    modes") or a front-panel mode change purges buffered `KY` text, or
    whether the radio then keys it out in the new mode — as CW from its
    keyer, if the new mode is CW. Until the bench says, a mode change
    mid-message may put up to a whole message on the air in the new mode;
    the app hands over nothing more and writes `RX;`, and claims no more
    than that.
14. **Whether the K3 answers `IF`, `KY`, `TB` or `TQ` with `?;` throughout
    a transmission.** G5 (lines 120–123): "Some commands cannot be safely
    handled when the K3 is in a busy state, such as transmit … If a
    command cannot respond due to such a condition, the K3 will return
    “?;”" — it does not say which. A packet after the first waits for an
    `IF` and a `KY0;` asked after the packet before it; a `?;` answers its
    query and is neither. If the K3 refuses `IF` or `KY` all the while it
    sends, every packet after the first waits until it drops — after its
    4-second idle — so a message longer than one packet goes out in pieces.
    A refused `TB` or `TQ` gives the driver no count and no keyed state
    while it sends; the end is still read from the replies after the drop.
    The driver takes nothing from a `?;` but its place in the order.

### K3 bench — the radio's own modem (dummy load)

1. Connect the app (Elecraft K3 / K3S, the RS-232 port, 38400). Messages ›
   RTTY: *RTTY is sent and read by* **The radio's own modem**.
2. Type `RTTY`. The radio should show DATA, FSK D (hold DATA MD), 45 bps on
   VFO A (the 45/75 choice is A1's, the K3S manual's; note what a K3
   offers). Hold **TEXT DEC** and select **ON**: a **T** appears below the
   DATA icon (D10). Hold PITCH: shift 170; this road needs no particular
   mark — note the marks offered (question 10).
3. Tune a known RTTY signal. The pane should fill with what the radio's own
   decode shows on VFO B (question 10 if it does not).
4. Into a dummy load at low power, send F1 with a 60-character message. Copy
   it on a second receiver. Note how long it takes (question 9 — 45.45 baud
   is about 10 s; 8 WPM would be minutes), whether the radio bar reads the
   end only after the radio drops (question 5), and whether the pane shows
   your own text (question 8).
5. Send `CQ ( + = % * ! / ? . , -` from a Messages field and watch the second
   receiver (question 7; the app leaves out all but `/ ? . , -`).
6. Start a long message and press Esc mid-way: note whether the radio stops at
   once (question 6).
7. Mid-message, tap MODE to CW: the message stops with *…left FSK D…;
   nothing more was handed to it.* Note on the second receiver whether any
   text goes out after the tap, and as what — RTTY, CW, nothing (question
   13). If CW goes out, how much: one packet (24 characters), or the rest
   of the message.
8. Question 13, the buffer's size (the app does not log its writes, so
   this is done by hand): disconnect the app, put the radio in FSK D into
   the dummy load, and from a terminal on the RS-232 port at 38400 send
   `KY ` packets of 24 characters, each followed by `KY;`, until the radio
   answers `KY1;`. The characters sent before it are about what the buffer
   holds. Then send `RX;` and note whether the radio stops at once or sends
   what it holds first; repeat with a front-panel tap of MODE to CW in place
   of `RX;`.
9. Choose *This app's modem* and type `RTTY`: the radio goes to AFSK A
   (`DT1`), and the app's-modem bench above applies.
10. Question 14, by hand: disconnect the app, put the radio in FSK D into
    the dummy load, and from a terminal on the RS-232 port at 38400 send
    `KY ` and 24 characters, then at once, and again every half second
    until the radio drops, `IF;KY;TB;TQ;`. Note which of the four come
    back `?;` while it sends. If `IF` or `KY` do, note too whether a
    60-character message from the app (step 4) goes out whole or in
    pieces with drops between them.
