# KX3 / KX2 RTTY: the radio's own modem over CAT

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
| The sub-mode is read only in DATA | `DT;` is added to the poll while `IF` shows mode 6 or 9 | G5 `DT`, as above. This is open question 5 |
| The decode is read only while the RTTY pane shows | `TB;` is added to the poll | G5 `TB`: "TBtrrs; … rr is the count of received CW/data characters available (00-40) … After … responds … clears the RX count" |
| Keyed or not | `TQ;` is added to the poll while a message is out | G5 `TQ`: "TQ0;/TQ1;", "the preferred way to check RX/TX status" |
| Text goes out as data | `KY <up to 24>;`, then `KY;` when more is queued; the next packet waits for `KY0;` | G5 `TT`: "see the KY <text>; command for sending ASCII data as CW, RTTY, or PSK31"; G5 `KY`: "0 to 24 characters". This is the same pacing CW uses (`kx_cw_keying.md`) |
| `TX;` is never written for text | — | G5 `TX`: "Applies to all modes except direct data, i.e. FSK-D and PSK-D … TX command is ignored in these modes" |
| Started | the first `TQ1;`, or a `TB` with `t > 0` | G5 `TB`: "t is the count of buffered CW/data characters remaining to be sent (from KY packets)"; KX2 B2: VOX is always on in FSK-D |
| Finished | after the start, with every packet handed over: a `TB` with `t = 0`, then `TQ0;` | G5 `TB` and `TQ`. KX2 B2: "a 4-second 'idle time' … each time you stop sending. At the end of this period, the receiver is re-enabled." |
| Esc | the queue is dropped, then `KY \u{04};RX;`, and `.stopped` is reported once | G5 `KY`: "^D (EOT, ASCII 04) Quickly terminates transmission; use with CW-to-DATA"; G5 `RX`: "Terminates transmit in all modes" |
| Never started within 4 polls (2 s) of the first packet | `RX;`, then `.failed("The radio took the text and did not transmit.")` | Plan Task 12 |
| Never ended | after its characters at 45.45 baud (7.5 bits each) plus 10 s: `KY \u{04};RX;`, then `.failed` | Review Focus 5. The 10 s margin covers the 4 s idle time, the 2 s start deadline and the polls |
| Leaving FSK D mid-message | the rest is dropped, `RX;` is written, then `.failed` naming the mode | Review Focus 4. Each packet is also checked against the mode before it is handed over |
| CW is never handed over in DATA, and never while modem text is queued | — | G5 `KY` ^D "use with CW-to-DATA": in DATA, `KY` text goes out as data |
| The mark is the dial | `.markIsDial(audio: nil)` in FSK D | **Inference.** This is open question 6 |

The modem is never chosen as a fallback, and connecting writes nothing for it:
no mode, no `DT`, no `TB`, no `KY` packet and no `TX`. The radio has one RTTY
road, so `selectTextModem` changes nothing.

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
8. **`MENU:ALT MD`** reverses the sideband ("The sideband can be reversed").
   It cannot be read over CAT. A reversed radio would decode and send
   inverted RTTY, and the app cannot know.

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
