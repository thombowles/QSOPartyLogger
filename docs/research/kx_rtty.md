# KX3 / KX2 RTTY: the radio's own modem over CAT, and this app's tones

**verified: partial.** The bytes come from the Programmer's Reference. The
radio settings come from the owner's manuals. Nothing here has been tried on
a radio. The open questions are listed below, with the bench steps that would
settle each one.

Written 2026-12-17 for `ElecraftKXDriver`'s `TextModemCapable` conformance.

## Sources

- **K3S/K3/KX3/KX2 Programmer's Reference, Rev. G5, Feb. 20 2019.** Banked in
  full as [`k3_programmers_reference_g5.txt`](k3_programmers_reference_g5.txt).
  Its sources and fetch details are in `kx_cw_keying.md` and PROVENANCE.
- **KX2 Owner's Manual, Rev. B2** and **KX3 Owner's Manual, Rev. C5.** Their
  data-mode pages are banked as
  [`kx2_owners_b2_data_excerpts.txt`](kx2_owners_b2_data_excerpts.txt) and
  [`kx3_owners_c5_data_excerpts.txt`](kx3_owners_c5_data_excerpts.txt).
  Both were fetched on 2026-12-17 and sliced by `gen_rtty_manual_excerpts.py`,
  which asserts a fingerprint in each passage. The plan asked for these
  passages to be added through `gen_kx_excerpts.py`. They were already banked
  by the RTTY excerpt generator, so they were not banked a second time.
- [`kx2_owners_b2_excerpts.txt`](kx2_owners_b2_excerpts.txt), line 146:
  "VOX is always ON in PSK-D and FSK-D modes".

## What the driver does, and the words it rests on

| Behaviour | Bytes | Source |
| --- | --- | --- |
| `RTTY` selects DATA, then FSK D | `MD6;DT2;` | G5 `MD`: "6 (DATA)"; G5 `DT`: "2 (FSK D)", "Use DT only when the transceiver is in DATA mode". KX2 B2: "Tap DATA … rotate OFS/B to select the FSK D sub-mode" |
| `DIGI` (a linked program) leaves the sub-mode alone | `MD6;` | The sub-mode a program uses is the operator's choice |
| The sub-mode is read only in DATA | `DT;` is added to the poll while `IF` shows mode 6 or 9, **before** the poll's `KY;`: `IF;KS;IC;DT;KY;`. Outside DATA the poll is `IF;KS;IC;KY;`, as it always was | G5 `DT`, as above. This is open question 5. The order is Review Focus 4: the buffer's "room" is always read after a fresh mode and sub-mode |
| The modem's mode is DATA (`IF` mode digit 6) with `DT2`, and nothing else | In DATA-REV (`IF` mode digit 9) the relation is withheld with *The radio is in DATA REV, which turns FSK D over. Type RTTY in the call field to select DATA again, or set MENU:ALT MD back to normal on the radio.*, no text is handed over, and a message on the air fails | G5 `MD`: "6 (DATA) … or 9 (DATA-REV)"; note 2: "The norm/rev conditions for the K3's data sub-modes are handled in two pairs at present: DATA A/PSK D, and AFSK A/FSK D". `IF`'s `m` is "operating mode (see MD command)". `MD6` selects DATA normal. KX2 B2: "The sideband can be reversed (MENU:ALT MD)". Whether ALT MD reads as 9 is open question 8 |
| The decode is read only while the RTTY pane shows | `TB;` is added to the poll. The first reply after the pane asks is dropped: it holds what the radio decoded before the pane showed | G5 `TB`: "TBtrrs; … rr is the count of received CW/data characters available (00-40) … After the K3 responds to a TB command, it clears the RX count to zero". G5 gives no other way to empty the buffer, so reading it once is the flush |
| Keyed or not | `TQ;` is added to the poll while a message is out. Its last answer is forgotten when the message ends, however it ends | G5 `TQ`: "TQ0;/TQ1;", "the preferred way to check RX/TX status". A `TQ1;` kept after `TQ;` left the poll would hold back every decode after it (review, Important 1) |
| Text goes out as data | `KY <up to 24>;`, then `IF;DT;KY;` when more is queued. A message's first packet waits for `IF;DT;KY;` too. A packet is released only by an `IF`, then a `DT`, then a `KY0;`, each the answer to a query written after the packet before it: the session places every reply by the query it answers (`ElecraftReply`), and a poll already on its way when a packet went releases nothing, however late it is answered. A reply answers the oldest owed query of its kind, and gives up every query written before that one; a `?;` (G5 lines 120–123: "If a command cannot respond due to such a condition, the K3 will return “?;”") answers the oldest owed query of any kind. So one lost or refused reply never leaves the matching late while the poll runs, and a reply that answers nothing owed (a duplicate, or one whose query was given up) is never fresh (fix 6 review, Important 1 and Minor 1) | G5 `TT`: "see the KY <text>; command for sending ASCII data as CW, RTTY, or PSK31"; G5 `KY`: "0 to 24 characters". The pacing is CW's (`kx_cw_keying.md`). The fresh read is Review Focus 4: when the operator changes mode mid-message, the app hands over nothing more. **What the radio already holds is not known** (question 11): packets go as fast as `KYn` says "not full", and the buffer's size is not banked, so a whole message may already be in the radio |
| `TX;` is never written for text | — | G5 `TX`: "Applies to all modes except direct data, i.e. FSK-D and PSK-D … TX command is ignored in these modes" |
| Started | the first `TQ1;`, or a `TB` with `t > 0` | G5 `TB`: "t is the count of buffered CW/data characters remaining to be sent (from KY packets)"; KX2 B2: VOX is always on in FSK-D |
| Finished | after the start, with every packet handed over: a `TB` with `t = 0`, then `TQ0;`, both asked after the last packet. A `TB000;` or `TQ0;` the radio gave before the last packet reached it ends nothing (review Important 1) | G5 `TB` and `TQ`. KX2 B2: "a 4-second 'idle time' … each time you stop sending. At the end of this period, the receiver is re-enabled." |
| Esc | the queue is dropped, then `KY \u{04};RX;`, and `.stopped` is reported once | G5 `KY`: "^D (EOT, ASCII 04) Quickly terminates transmission; use with CW-to-DATA"; G5 `RX`: "Terminates transmit in all modes" |
| Never started within 4 polls (2 s) of the first packet | `RX;`, then `.failed("The radio took the text and did not transmit.")`. A first packet that has not gone 2 s after the send fails too, with what the radio said: `.failed("The radio's text buffer stayed full; nothing was sent.")`, `…was in FSK D but did not say it had room for the text…`, or `…did not confirm it was in FSK D…` | Plan Task 12; armed from the first packet since the K3 review's K2 (2026-12-17) |
| Never ended | `KY \u{04};RX;`, then `.failed`, once the text not yet seen to leave has had its time plus 10 s. That time is the larger of the code's own (45.45 baud, 7.5 bits a character, every FIGS and LTRS shift counted) and the CW time at the radio's last `KS` (8 WPM until it reports one). The bound is armed again from now each time the message is seen to move: a packet handed over, or `TB`'s `t` changing. A `t` asked before the last packet reached the radio only keeps or raises what the radio is taken to hold, so the bound never forgets a packet (review Important 1) | Review Focus 5, and review Important 2. The 10 s margin covers the 4 s idle time, the 2 s start deadline and the polls. `t` "can be 0-9; if there are more than 9 … t will be 9" (G5), so at 9 the driver counts everything handed over and not yet seen to leave. Which rate the radio keeps is open question 9 |
| Leaving FSK D mid-message, or going to DATA-REV | what is still here is dropped, `RX;` alone is written, then `.failed` naming the mode and saying *nothing more was handed to it* | Review Focus 4. Each packet is also checked against a fresh mode before it is handed over. Not `KY ^D;` first, as Esc writes: modem `KY` is written only while the radio reports FSK D, and G5 says of `^D` only "Quickly terminates transmission; use with CW-to-DATA" — nothing of a `KY` holding it in CW, where a KX keys `KY` text as CW. Whether `RX;` empties the buffer is question 11 |
| CW is never handed over in DATA, and never while modem text is queued | — | G5 `KY` ^D "use with CW-to-DATA": in DATA, `KY` text goes out as data |
| CW sent before the first `IF` | handed over as CW is anywhere: until the first `IF` the driver does not know the radio is in DATA | Known limit (review M6). The first `IF` comes 0.2 s after connecting. A radio left in FSK D sends such CW as RTTY |
| One end per message | Every end (Esc, the bound, the start deadline, the mode, the radio's own) is decided, written and reported under one lock, once; a timer carries its message's own count and ends no other | Review M1 and M2 |
| The mark is the dial | `.markIsDial(audio: nil)` in FSK D | **Inference.** This is open question 6 |

The modem is never chosen as a fallback, and connecting writes nothing for it:
no mode, no `DT`, no `TB`, no `KY` packet and no `TX`. Since 2026-12-18 the
radio has a second road, this app's tones in AFSK A (the section after the
bench steps); `selectTextModem` decides which sub-mode `RTTY` selects, and
writes nothing itself.

## OPEN QUESTIONS

1. **How a `KY` message ends in FSK D.** Does the radio leave transmit by
   itself when the buffer empties, after the 4-second idle time? Or does it
   need `^D` or the "IM" prosign? `KY` cannot send IM: its prosign list is
   `( + = % * !`. *Taken here:* the end is the radio's own `TQ0;` after `t = 0`.
   If that never comes, the bound terminates the message with `^D` and `RX;`
   and reports a failure.
2. **Whether `^D` jumps the queue**, or is acted on only after the text ahead
   of it. Whether `RX;` empties the buffer is also undocumented (`kx_cw_keying.md`,
   question 2). *Taken here:* both are sent, and the app's own queue is
   dropped first.
3. **Which characters `KY` sends in RTTY.** *Taken here:* the modem is handed
   only A–Z, 0–9, the space, and `/ ? . , -`. Each of those marks is both a CW
   character and a Baudot figure, and none is a `KY` command character.
   `textModemUnsendable` names everything else, and the Messages editor shows
   it.
4. **Whether `TB` returns this station's own text while it transmits.**
   *Taken here:* nothing read while keyed (`TQ1`, or `IF`'s TX flag), or while
   one of the app's messages is out, is passed on as received.
5. **Whether a KX's `IF` carries the data sub-mode.** G5's `IF` field d is
   "K3 Extended RSP format (K31): DATA sub-mode". The `K3` entry is headed
   "K3 \*", and the \* marks a command as not applicable to the KX3/KX2.
   *Taken here:* `IF`'s digit is not read. `DT;` asks for the sub-mode, and
   only while in DATA.
6. **What the VFO shows in FSK D.** For AFSK A the manuals say "The VFO is
   tuned to the mark frequency". They say nothing about FSK D. *Taken here:*
   the mark is the dial, as in AFSK A.
7. **The shift and the baud rate.** "The KX2 uses a 170 Hz shift … 45 baud"
   is the manual's statement. Neither can be read over CAT, so the app takes
   the manual's word for both.
8. **Whether `MENU:ALT MD` shows as DATA-REV.** The manual says "The sideband
   can be reversed (MENU:ALT MD)". G5's `MD` lists "9 (DATA-REV)" for every
   radio, and `IF` reports the `MD` digit, so DATA-REV *can* be read over
   CAT, and the driver withholds the modem in it. (An earlier text of this
   note said the reversal could not be read at all; that was not in G5's
   words.) What is not banked is whether ALT MD is that DATA-REV, so that
   `IF` reads 9. If it reads 6, a reversed radio would decode and send
   inverted RTTY and the app could not know. *Taken here:* mode 9 is
   refused; mode 6 is taken as upright.
9. **Whether `KY` text in FSK D goes at 45.45 baud or at the keyer speed.**
   G5 heads `KY` "CW or CW-to-DATA Keying from Text", and the manual's
   CW-to-Data is "When you send CW, the KX2 will convert it to RTTY". So the
   text may pass through the CW keyer at the `KS` speed. Fifty-nine
   characters take about 10 s at 45.45 baud and about 29 s at 20 WPM.
   *Taken here:* a message's bound allows the larger of the two times, and
   is armed again whenever the message is seen to move.
10. **Whether `MD6;DT2;` leaves FSK D in its normal sense.** G5 `MD`, note 2:
   "DATA and DATA-REV select the data sub-mode that was last in effect on
   the present band … The norm/rev conditions for the K3's data sub-modes
   are handled in two pairs at present: DATA A/PSK D, and AFSK A/FSK D. E.g.,
   if the radio is set up for DATA A mode, alternating between MD6 and MD9
   will cause both DATA A and PSK D to be set to the same normal/reverse
   condition." On a K3 that makes `MD6;` normalise only the pair of the
   sub-mode in effect when it lands, so after FT8 in DATA A, `MD6;DT2;`
   could bring FSK D up in whatever sense it was last left (review Minor 2;
   the K3 driver now writes `MD6;` again after the sub-mode). The note names
   "the K3's data sub-modes"; whether a KX pairs its sub-modes the same way,
   or reverses data only through `MENU:ALT MD`, is not banked. *Taken
   here:* the bytes stay `MD6;DT2;`; a radio that then reports DATA-REV
   (`IF` mode 9) is refused with the remedy (type RTTY again, or set ALT MD
   back), and question 8 says whether it would report it. Bench: leave FSK
   D reversed, select DATA A, type `RTTY`, and read `IF;`'s mode digit.
11. **The `KY` buffer: how much it holds, and what empties it** (the K3
    review's I2, 2026-12-17). G5 gives only "KYn; where n is 0 (CW text
    buffer not full) or 1 (buffer full)" and `TB`'s count, which stops at 9;
    no size. Nor does it say whether `RX;` or a mode change purges buffered
    `KY` text, or whether the radio then keys it in the new mode — as CW,
    if the new mode is CW. Until the bench says, a mode change mid-message
    may put up to a whole message on the air in the new mode; the app hands
    over nothing more, writes `RX;`, and claims no more than that. Bench
    step 9.
12. **Whether a KX answers `IF`, `DT`, `KY`, `TB` or `TQ` with `?;`
    throughout a transmission** (the K3 review of fix 6, 2026-12-17). G5
    (lines 120–123): "Some commands cannot be safely handled when the K3 is
    in a busy state, such as transmit … If a command cannot respond due to
    such a condition, the K3 will return “?;”". It names the K3 and does not
    say which commands. A packet after the first waits for an `IF`, a `DT`
    and a `KY0;` asked after the packet before it. A `?;` answers its query
    (the oldest owed) and is none of them. If a KX refuses `IF`, `DT` or `KY`
    all the while it sends, every packet after the first waits until the
    radio drops, after its 4-second idle, so a message longer than one packet
    goes out in pieces. A refused `TB` or `TQ` gives the driver no count and
    no keyed state while it sends. The end is still read from the replies
    after the drop. Bench step 12.

## KX2 bench (dummy load; the operator's word)

Settings on the radio:

1. In `MENU:ALT MD`, leave the sideband normal.
2. Tap **DATA**. Tap **DATA** again and rotate **OFS/B** to **FSK D**, then tap
   to exit.
3. Hold **TEXT** to turn on text decode.

Settings in the app:

1. Choose **Elecraft KX3 / KX2** on the CAT port and connect.
2. Type `RTTY` in the call field. The app sends `MD6;DT2;`.
3. Open the RTTY pane.

Each step settles one open question:

1. **Question 1.** Send a short message (F1). Watch the TX LED and the
   unified log (category `rtty`). Note whether the radio returns to receive by
   itself about 4 s after the text, and whether the log says *finished* or
   *failed*.
2. **Question 2.** Send a long message and press Esc in its first word. Note
   whether transmit stops at once, or only after the queued text.
3. **Question 3.** Send `CQ / ? . , - 0123456789` to a second receiver. Note
   which characters arrive. Then send each refused character alone through
   KX2 Utility's Terminal, not through this app, and note what goes out.
4. **Question 4.** With the pane showing, send a message. Note whether its
   text comes back in the received pane after the app's own end of
   transmission. (The app drops what it reads while keyed, so only text read
   after the end could show.)
5. **Question 5.** With `K31;` in effect, read `IF;` in a terminal in FSK D
   and in AFSK A. Note whether G5's field d (the DATA sub-mode digit) differs.
6. **Question 6.** Tune a known RTTY signal, such as W1AW's RTTY bulletin
   frequency, to clean decode. Compare the dial with the published mark.
7. **CW unchanged.** Type `CW` and send a CW message. It should go out exactly as
   it did before this change. In DATA the driver hands the radio no CW at all,
   and a test proves that.
8. **Question 8.** In FSK D, set `MENU:ALT MD` to reversed. Note whether the
   pane goes and the radio bar says *The radio is in DATA REV…* (`IF` read 9),
   or whether the pane stays (`IF` still read 6). Read `IF;` in a terminal to
   be sure. Set ALT MD back, or type `RTTY`, and note that the pane returns.
9. **A mode change mid-message.** Send a long message (F1 with a CQ of three
   lines), and tap MODE to CW in its first second. Note whether anything goes
   out as CW after the tap, and how many characters of RTTY follow it. The
   app should hand over nothing after the next mode read, and fail the
   message with *The radio left the mode its modem sends in (FSK D)
   mid-message; nothing more was handed to it.* (question 11: how much the
   radio sends after the tap, and as what, is what this step measures — one
   packet of 24 characters, or the rest of the message).
10. **Question 9.** Set the keyer speed to 15 WPM (`KS015;` or the knob).
    Send a 100-character message. Time it with a stopwatch from key-down to
    the TX LED going out, and note whether the app says *finished* or
    *failed*. About 18 s (plus the 4 s idle) is 45.45 baud; about 70 s is the
    keyer speed. Either way the app should say *finished*: a buffer count
    the radio gave before the last packet reached it no longer shortens the
    message's bound (review Important 1).
11. **Question 10.** Select FSK D and set `MENU:ALT MD` reversed; select DATA
    A on the same band; type `RTTY`. Read `IF;` in a terminal: mode digit 6
    means `MD6;DT2;` left FSK D normal, 9 that it came up reversed (the pane
    then says *DATA REV…*, and a second `RTTY` should clear it).
12. **Question 12**, by hand. Disconnect the app. Put the radio in FSK D
    into the dummy load. In KX2 Utility's Terminal (or a terminal on the
    port), send `KY ` and 24 characters. Then send `IF;DT;KY;TB;TQ;` at
    once, and again every half second until the radio drops. Note which of
    the five come back `?;` while it sends. If `IF`, `DT` or `KY` do, also
    send a 60-character message from the app and note whether it goes out
    whole or in pieces, with drops between them.

## This app's modem: tones in AFSK A (2026-12-18)

Added 2026-12-18 for `ElecraftKXDriver`'s `RTTYTonesCapable` conformance,
after the operator's KX2 bench of the radio's own modem ("it shows decoeded
text and the messages were sent to the kx2 via cat") and his asking for an
audio road beside it. **verified: partial**: nothing below has been tried on
a radio.

Sources are the ones above. The owner's-manual passages added for this road
are in the same two excerpt files, sliced by the same generator: KX2 B2
`MENU:ALT MD`, `MENU:PITCH`, `MENU:VOX MD` and the *CONNECT DATA IN TO MIC
JACK* alert; KX3 C5 `PITCH`.

| Behaviour | Bytes | Source |
| --- | --- | --- |
| The road is the operator's choice; the radio's own modem is the default | none: choosing writes nothing | Article 11 as amended 2026-12-09: chosen, never fallen back to. The default matches the K3's |
| `RTTY` on this road selects DATA, then AFSK A | `MD6;DT1;` | G5 `DT`: "1 (AFSK A)", "Use DT only when the transceiver is in DATA mode". KX2 B2: "For audio-based RTTY, you can also use AFSK A mode" |
| The frequency shown is the mark, on the lower sideband | `.markIsDial(audio: .lower)` while `IF` reads mode 6 and `DT;` answers 1 | KX2 B2 and KX3 C5: "The VFO is tuned to the mark frequency. Lower sideband is the default." KX2 B2 `MENU:ALT MD`: "AFSK A and FSK D use LSB" |
| The tones are mark 915 Hz, space 1085 Hz | — | **Inference; question 13.** KX2 B2 `MENU:PITCH`: "In FSK-D mode (RTTY), the mark tone is 915 Hz (fixed)"; "Like FSK D, AFSK A provides a dual-passband RTTY filter"; "The KX2 uses a 170 Hz shift". On the lower sideband the mark, the higher radio frequency, is the lower audio tone |
| Keyed over CAT | `TX;` before the tones, `RX;` after, as for a recording | G5 `TX`: "Applies to all modes except direct data, i.e. FSK-D and PSK-D". KX2 B2 `MENU:VOX MD`: "If VOX is OFF, transmit must be started by tapping XMIT (otherwise known as PTT …)"; "In audio data modes, VOX starts transmit when a computer connected to the mic jack outputs an audio signal" — VOX is the operator's other choice, in the app's PTT picker |
| Withheld in FSK D, PSK D, DATA A, and before `DT` answers | *This app's RTTY tones need the radio's AFSK A data mode. Type RTTY in the call field to select it.* | G5 `TX`, as above: tones would be played into a radio in receive. KX2 B2: DATA A's "Upper sideband is the default", and nothing says its dial is the mark |
| Withheld in DATA-REV | *The radio is in DATA REV, which turns the tones over. Type RTTY in the call field to select DATA again, or set MENU:ALT MD back to normal on the radio.* | KX2 B2 `MENU:ALT MD`: "ALT selects the other sideband (data reverse) for the current data submode, turning on the REV icon". Whether that reads as `IF` mode 9 is question 8 |
| No wide passband is stated, and no level of the radio's own | — | AFSK A's receive filter is the radio's "dual-passband RTTY filter"; the transmitter is driven by the tones' level ("adjust MIC gain for no more than 4 to 5 bars of ALC indication") |
| The radio's own modem is still FSK D alone | no `KY` text in AFSK A, on either road | as above |
| The audio | computer out to the **MIC** jack, **PHONES** jack to computer in | KX2 B2: "Connect your computer's line-audio output to the MIC jack. Connect the KX2's PHONES jack to your computer's line-audio input"; alert *CONNECT DATA IN TO MIC JACK*: "an external audio source must be plugged into the mic jack. This disconnects the internal mic." |

`DIGI` (a linked program) is still `MD6;` alone, so after RTTY on this road
the radio stays in AFSK A until the operator, or the program's own setup,
selects DATA A. That is as it was for FSK D; the K3 driver forces DATA A, and
whether the KX should is the operator's to decide.

### Open, for this road

13. **The AFSK A mark tone.** The manuals give 915 Hz for FSK D only. The
    app's tones are 915 / 1085 Hz on the inference that AFSK A's filter is
    FSK D's. If the radio's mark is elsewhere, the app decodes nothing where
    the radio's own decode reads, and its tones go out off the dial by the
    difference. The radio can say: "Mark or center pitch is shown in some
    data modes" (KX3 C5, PITCH). Bench step A.
14. **The receive level at the PHONES jack.** It follows the AF gain knob;
    the manuals give no fixed-level output on a KX2. Bench step B.
15. **Whether `TX;` keys the radio in AFSK A with `MENU:VOX MD` off for
    data**, as G5 says it should. Bench step C.

### KX2 bench for this road (dummy load; the operator's word)

Wiring: the Digirig's audio out to the KX2's **MIC** jack, the KX2's
**PHONES** jack to the Digirig's audio in, and the CAT cable on ACC as
before. In the app: Messages, RTTY tab, **RTTY is sent and read by** *This
app's modem* (`⌥⌘O`), the Digirig as **Radio audio in** and **Radio audio
out**, **PTT** on *Radio command*. Type `RTTY`: the app sends `MD6;DT1;`.

A. **Question 13.** With the radio showing AFSK A, press **PITCH** (hold
   KYR) and note the mark it shows. Then hold **TEXT** and tune an RTTY
   signal until the radio's own decode reads; note whether the app's pane
   reads the same text at the same dial, with the tuning display's two peaks
   on its markers.
B. **Question 14.** Note the AF gain setting at which the pane's level sits
   mid-scale, and whether the decode holds as the knob moves.
C. **Question 15.** Into the dummy load at 5 W or less ("5.0 watts or lower
   is recommended in all data modes"), send the test (`⌥⌘T`), then F1. Note
   whether the radio keys and unkeys with the message, and set MIC gain for
   "no more than 4 to 5 bars of ALC indication". Have a second receiver read
   it, and note the frequency it reads the mark at against the dial.

### KX2 bench record for this road

- **2026-12-20, receive, no signal.** Radio asked over CAT at 38400 baud:
  `MD6;DT1;` from CW-or-DATA, then `MD;` answered `MD6;` and `DT;` answered
  `DT1;`; `DT0;`, `DT2;` and `DT3;` were each read back the same way. So a
  KX2 takes `DT` for every sub-mode and answers `DT;` in DATA. With the
  Digirig on PHONES and the pane showing (log: "receive audio starting at
  48000 Hz, mark 915 Hz, space 1085 Hz"), the operator's word and his
  picture of the pane: "humps are on the markers" — band noise through the
  AFSK A filter peaks at each of the app's two tones. **Question 13 is
  supported on receive**: the filter sits on 915 / 1085 Hz. `MENU:PITCH`
  read 0.64, the CW sidetone, and says nothing of the mark. Not yet: a
  signal decoded by both the radio and the app at one dial, and any send.
