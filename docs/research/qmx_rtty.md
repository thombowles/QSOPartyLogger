# QMX: RTTY heard through the radio's sound card — verified: partial

Written 2026-12-17 for `QRPLabsQMXDriver` (plan
`docs/superpowers/plans/2026-12-17-rtty-stage-3-sound-card-and-elecraft.md`,
Task 7a). Every quotation below is from a banked file; nothing was fetched for
this note (the change was made with no network), and nothing was tried on a
radio.

## Sources

- **QMX CAT programming manual, firmware 1_04_004** — banked in full as
  [`qmx_cat_1_04_004.txt`](qmx_cat_1_04_004.txt) (fetched 2026-08-09).
- **QMX operating manual, firmware 1_04_004** — the passages RTTY rests on,
  banked by [`gen_rtty_manual_excerpts.py`](gen_rtty_manual_excerpts.py) as
  [`qmx_operation_1_04_004_digi_excerpts.txt`](qmx_operation_1_04_004_digi_excerpts.txt)
  (fetched 2026-12-17; extended the same day with the Digi menu, the SSB
  input, the mode characters, IQ mode, the sound card's format and Input
  Analysis).
- **The design**, `docs/superpowers/specs/2026-12-09-rtty-built-in-modem-design.md`,
  "Where the mark is": "**QMX**: upper sideband, so the mark is the higher
  tone and mark = dial + mark tone."

## What the driver does

| | Source |
| --- | --- |
| Asks `Q1;` on every poll (`IF;KS;Q1;`), never sets it, never with a carriage return | CAT manual, `Q1`: "Get sideband; 0 = USB, 1 = LSB"; the introduction: "CAT commands never contain a carriage return" |
| Reads `Q10;` as upper and `Q11;` as lower; anything else changes nothing | **inferred, open item 6**: the CAT manual gives the values ("0 = USB, 1 = LSB") and shows no `Q1` reply; the `<command><value>;` shape is taken from the other Gets it does show (`SR`: "an answer of SR1; indicates…") |
| An `IF` reading mode 8 (SWR Tune) withdraws the relation at once, and the last loggable state is reported again without its sideband | CAT manual, `MD`: 8 "activates SWR Tune mode" — not Digi mode |
| Reports the sideband in its state while `IF` reads mode 6, so a sideband change alone reaches the app | — (the app reads the relation on each state) |
| States the mark 2295 Hz above the dial, tones mark 2295 / space 2125 Hz, only in mode 6 with the sideband read upper | the design; CAT manual, `TA`: "The actual transmission RF frequency is the USB Dial frequency plus the specified audio frequency" — on the upper sideband a higher tone is a higher frequency, and the mark is the higher frequency (design, "the amateur convention") |
| Mode 6 on the lower sideband, or mode 9: no relation, and the operator is told what to set | CAT manual, `MD`: "6 (FSK)… 9 (FSR/FSK Reverse)"; operating manual, Digi menu, "Sideband": "Normally Upper Sideband (USB) is used for all digital modes, and is the default setting" |
| Mode 6 with no `Q1` answer yet: no relation, and says the sideband is not known | — |
| No tones are sent to it, by any key (`rttySendRefusal`) | Task 7's bench gate, below |

Checked by test before this was written (`RTTYMultiReceiverTests.testTheMarkAboveTheSpaceIsSentAndReadBack`):
the app's modem sends and reads back "CQ RU K5ZD K5ZD CQ" with the mark above
the space, at 24 and 48 kHz. Green on its first run; the modem needed no
change.

## What the operator sets to try it

On the QMX (operating manual, firmware 1_04_004, as banked):

1. **Digi mode** — "Press the VOL knob to change the mode on QMX." (operating
   manual, section 6); with *Mode as Char* set to YES the display shows
   "D: Digi mode". The app also asks for it when `RTTY` is typed
   (`MD6;`).
2. **Digi menu › Sideband: USB** — the default ("Normally Upper Sideband (USB)
   is used for all digital modes, and is the default setting").
3. **IQ Mode: DISABLED** (the default) — "IQ Mode is not suitable for use with
   WSJT-X and other Digi mode programs": in IQ mode the sound card carries the
   raw I and Q channels, not audio.
4. **Digi menu › VOX: OFF** (the default). Nothing in the app sends to a QMX
   yet, and with VOX on "any system sounds on your PC, if the PC is configured
   to deliver these to the QMX USB sound card, will operate the transmitter".

In the app:

1. Radio: QRP Labs QMX, its USB serial port (as for CW).
2. Type `RTTY` (the station's digital mode).
3. Messages (`⇧⌘Y`) › RTTY › **Radio audio in**: the QMX's USB sound card
   ("24-bit Stereo 48ksps USB sound card", operating manual, USB serial
   ports). It appears in macOS's device list under whatever name the radio
   gives it; this note does not know that name.

## Open — named, not guessed

1. **That `IF`'s mode digit 6 is the display's Digi mode.** The CAT manual
   names 6 "FSK" and speaks of "Digi mode" elsewhere (`FW`: "Returns 3200 in
   Digi mode"; `TA`: "In Digi mode"), and never says the two are one. The
   driver already sent `MD6;` for `RTTY` and `DIGI` before this change. The
   first connection in Digi mode answers it.
2. **Which sound-card channel carries the receiver.** The card is stereo; the
   manual says what IQ mode puts on the two channels and not what Digi mode
   does. The app decodes the first channel (as for every sound card).
3. **Sending (Task 7b) waits for a bench.** The operating manual's Digi menu:
   "Minimum samples … a value of 480 specifies a minimum 0.01 second audio
   measurement period. In other words, there will be 100 measurements of the
   audio frequency, per second". A 45.45-baud bit is 22 ms, so about two
   measurements fall in each bit; whether the transmitted RTTY decodes is the
   bench in the plan: a second receiver, a dummy load, this station's
   `RYRYRYRY` sent as tones into the QMX. Not done. Until it passes the
   driver refuses tones (`rttySendRefusal`), and no CAT key for a sound card
   (`TransmitControlCapable`) is offered — which would also make phone
   recordings playable through a QMX.
4. **Firmware after 1_04_004** was not looked for (no network in this change).
   qrp-labs.com stamps the revision into the manual's URL; check it before 7b.
5. **Real-signal decode** of a QMX's receive audio is untried on the air.
6. **The shape of the `Q1` reply.** The CAT manual says what `Q1`'s value
   means ("Get sideband; 0 = USB, 1 = LSB") and never prints a reply. The
   driver reads `Q10;` and `Q11;`, the shape the manual shows for other
   Gets (`SR`: "an answer of SR1; indicates…"); that it is `Q1`'s too is an
   inference. If a real QMX answers otherwise (padded, say, or with no
   value), the driver reads no sideband for ever, and the pane stays hidden
   with *The QMX has not said which sideband its Digi mode is on…* — which
   is what to look for. The first connection in Digi mode answers it: the
   reply is in the unified log, or a serial monitor shows it.
7. **Phone recordings through a QMX under VOX.** Nothing in this change
   offers a QMX a CAT key for a recording, but the app's phone path plays a
   recording to any radio under *VOX* with an output chosen — a QMX
   included, with its Digi menu's VOX on. That predates this change and
   has not been tried; the operator's question 6 in the plan.

## Bench record

None yet.
