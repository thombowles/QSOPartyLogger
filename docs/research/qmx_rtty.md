# QMX: RTTY heard and sent, and phone recordings sent, through the radio's sound card — verified: partial

Written 2026-12-17 for `QRPLabsQMXDriver` (plan
`docs/superpowers/plans/2026-12-17-rtty-stage-3-sound-card-and-elecraft.md`,
Task 7a), and extended the same day for Task 7b: the CAT key
(`TransmitControlCapable`) for RTTY tones and phone recordings, which the
operator asked for — "both for QMX" — before the bench below. Every
quotation below is from a banked file; nothing was fetched for this note (the
changes were made with no network), and nothing was tried on a radio.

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
| ~~No tones are sent to it, by any key (`rttySendRefusal`)~~ — withdrawn in 7b (2026-12-17): tones are sent, untried on the air | the operator, 2026-12-17: "both for QMX" |
| `TX;` keys the radio around a message played into its USB sound card — RTTY tones, a phone recording, a linked program's audio — and `RX;` unkeys it; each once (keying while keyed, or unkeying with nothing held, writes nothing); a key still held when the port closes is unkeyed first; nothing on connect | CAT manual, `TX`: "Command TX; immediately puts the radio into transmit mode. It is equivalent to TQ1;"; `RX`: "Command RX; immediately puts the radio into receive mode. It is equivalent to TQ0;" |
| No separate key for a linked program (`ProgramTransmitCapable` removed) | Article 11: a radio that has `TransmitControlCapable` is keyed for a linked program through it; `RadioController.keyRelay` already chose it first |
| Never sends `TA`, so never the manual's shaped key-up (`TA0;`, ~5 ms, `RX;`) | CAT manual, `TA`: that sequence is for tones the host sets with `TA`; here the audio has stopped (the player's 100 ms tail) before `RX;` |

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
4. **Digi menu › VOX** — for each keying choice in the app (7b):
   - App PTT *Radio command*: **OFF** (the default). "The default setting
     “OFF” requires a CAT command from the PC host application (WSJT-X for
     example) in order to enable the transmitter." With it ON, "any system
     sounds on your PC, if the PC is configured to deliver these to the QMX
     USB sound card, will operate the transmitter".
   - App PTT *VOX*: **ON** — "Any incoming audio from the PC will then
     operate the Transmit/Receive switch and be transmitted. When the audio
     stops, QMX will switch back to Receive automatically." The manual adds
     "If using VOX, you will also need to disable the CAT timeout feature
     (see below)"; the passage it points to is not banked. Its CAT switch is
     `QB` ("Get/Set CAT timeout enable mode"), which the app never sends.

For a **phone recording** (7b) the radio is in an SSB mode, USB or LSB, not
Digi mode:

5. **SSB menu › Input: USB** — "The QMX built-in USB soundcard receiving
   audio from a host PC" — or **Auto**: "audio is always routed from the
   external microphone … unless the transceiver is switched into transmit by
   a TX; or TQ1; CAT command", which the app's *Radio command* PTT sends.
   The banked page prints *Ext. mic* under the setting's name, which takes
   the microphone. Whether the QMX has VOX in its SSB modes is **not banked**
   (the VOX banked is the Digi menu's, "relevant to the PC/QMX interface
   during Digital mode operations"), so the README says to key recordings by
   *Radio command*.
6. **USB Audio menu › PTT from DTR: None** (its default) — "Activating PTT
   via the DTR signal has the same effect as pressing the actual PTT key";
   on the port the CW key uses, it would press PTT with every CW element.

In the app:

1. Radio: QRP Labs QMX, its USB serial port (as for CW).
2. Type `RTTY` (the station's digital mode).
3. Messages (`⇧⌘Y`) › RTTY › **Radio audio in**: the QMX's USB sound card
   ("24-bit Stereo 48ksps USB sound card", operating manual, USB serial
   ports). It appears in macOS's device list under whatever name the radio
   gives it; this note does not know that name.
4. To send (7b): Messages › Phone (or the RTTY tab's top row) › **Radio audio
   out**: the same card; **PTT**: *Radio command* (or *VOX*, with item 4's
   radio setting — PTT is shared by recordings and RTTY, so it changes both);
   **Lead**: as for any radio (Phone tab). RTTY level on the RTTY tab, the
   recordings' level on the Phone tab.

## Open — named, not guessed

1. **That `IF`'s mode digit 6 is the display's Digi mode.** The CAT manual
   names 6 "FSK" and speaks of "Digi mode" elsewhere (`FW`: "Returns 3200 in
   Digi mode"; `TA`: "In Digi mode"), and never says the two are one. The
   driver already sent `MD6;` for `RTTY` and `DIGI` before this change. The
   first connection in Digi mode answers it.
2. **Which sound-card channel carries the receiver.** The card is stereo; the
   manual says what IQ mode puts on the two channels and not what Digi mode
   does. The app decodes the first channel (as for every sound card).
3. **Sending is untried on the air — the bench.** The operating manual's Digi menu:
   "Minimum samples … a value of 480 specifies a minimum 0.01 second audio
   measurement period. In other words, there will be 100 measurements of the
   audio frequency, per second". A 45.45-baud bit is 22 ms, so about two
   measurements fall in each bit; whether the transmitted RTTY decodes is the
   bench in the plan: a second receiver, a dummy load, this station's
   `RYRYRYRY` sent as tones into the QMX. Not done. *Amended 2026-12-17
   (7b):* the operator asked for sending first — "both for QMX" — and the
   bench could not run before code that sends existed, so the driver now
   refuses nothing and conforms to `TransmitControlCapable`; tones and
   phone recordings both go out, **untried on the air**. The bench, and
   what to do if it fails, are under *Bench record* below.
4. **Firmware after 1_04_004** was not looked for (no network in this change).
   qrp-labs.com stamps the revision into the manual's URL; check it before 7b.
   *7b (2026-12-17) was built without that check, again with no network;
   it is still to do, and `TX`, `RX`, `QB` and the Digi and SSB menus are
   the entries to compare.*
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
7. **Phone recordings through a QMX.** *Answered 2026-12-17:* the operator
   asked for them ("both for QMX"), keyed over CAT (7b). Untried on the
   air. Under *VOX* the banked manual documents only the Digi menu's VOX;
   VOX in the SSB modes is not banked.
8. **Whether `RX;` mid-audio splatters.** The app never sends the CAT
   manual's shaped key-up (`TA0;`, a wait, `RX;`), which is for tones set
   with `TA`. Its own audio has ended a 100 ms tail before `RX;`; on `Esc`
   the audio and the key stop together. Whether the QMX shapes that key-up
   from sound-card audio is not in the banked text.

## Bench record

**2026-12-17, first try (KE5CW's QMX, trial build at ebe166e).** Read from
the app's unified log (`rtty` category) and the operator's report.

- `Q1;` was answered and `IF` mode 6 read as Digi: the pane showed and the
  send was allowed (open questions 1 and 6 hold so far; the reply's bytes
  were not captured).
- **Send:** 17 characters, 4.62 s of tones at 48 000 Hz, level 0.50 (the
  operator's level control's top), `TX;` … `RX;`. The radio's display
  flashed **E** — operating manual 1_04_004: "A Flashing inverted/normal ‘E’
  indicates in digital mode, that the PC volume is insufficient" — and the
  Digi menu's Rise threshold is "80 … a percentage signal level of maximum,
  above which the transmitter will be keyed down". Nothing was decoded
  anywhere; whether RF left the radio was not measured. *Change:* the driver
  states `rttyToneLevel` 0.95 and the app sends at it. Whether 95 % clears
  the E is the next try; the Mac's output volume for the device was not read.
- **Receive:** the capture opened at 48 000 Hz, and about 80 ms later the
  engine posted a configuration change and stopped; reopened three times in
  a row the same way, then *could not be opened*, every ten seconds (39
  times). *Change:* the same engine is started again in place. Whether that
  settles on this device is the next try.

**2026-12-17, second and third tries (same radio, trial builds on the
uncommitted fixes).** From the unified log and the operator's words.

- **Receive settled:** opened at 48 000 Hz, one configuration change 80–136 ms
  later, "started again in place", then `receiving` with no further change —
  twice, on two launches.
- **Send at 0.95:** `send: 14 characters, 3.80 s of tones at 48000 Hz, level
  0.95, through a sound card`, started and finished. The operator: "It
  works". (The try before it still went at 0.50 — a second bound in the send
  path — and still flashed E.) *Not recorded:* what decoded it, if anything
  but the radio's own display and power reading; the second-receiver
  `RYRYRYRY` decode this file's bench asks for is still to be written down.
- The Mac reported the device's two output channels muted
  (`kAudioDevicePropertyMute` = 1) before and after the send that worked, so
  that reading does not mean silence on this device.
- **Receive filter:** the operator finds it too wide. Operating manual
  1_04_004, CW passband: "The “None” option disables the CW filter completely
  and the audio filter remains the default 150-3200Hz wide filter used for
  Digital modes"; the narrow filters are CW's, centred 500 to 950 Hz. No
  narrower filter for Digi mode is named in the manual or the CAT manual.

**2026-12-18 (same radio).** Asked what was too wide, the operator: "It's
hard to dial in on a signal." The log of that sitting has dozens of bursts
of two to six characters with no call, and one Align refused ("no signal:
the squelch is shut") — a signal more than 60 Hz off the markers, which is
further than the decoder or Align reach, on a radio with only a knob to
close the distance. The filter cannot be narrowed, so the driver now states
it (`rttyReceivePassbandHz`, 150–3200 Hz, the manual's words above) and the
app shows the whole of it with the RTTY signals in it found, and retunes to
one by key or click. *Not yet tried on the radio:* whether the brackets land
on real signals, whether a jump puts one on tune, and how the strip reads
on a crowded band.

None yet.

**The bench that settles sending (design risk 10).** Dummy load on the QMX;
a second receiver (or a WebSDR, or another radio and decoder) tuned to copy
RTTY at 45.45 baud, 170 Hz shift, on the QMX's transmit frequency.

1. QMX in Digi mode, Digi menu › Sideband USB, VOX OFF, IQ Mode off, low
   power. App connected, PTT *Radio command*, **Radio audio out** and **Radio
   audio in** both the QMX's sound card. The level is the driver's (95 % of
   full scale, bench record below); the Mac's output volume for the QMX's
   sound card at full.
2. Type `RTTY`; the RTTY pane shows, the frequency it shows is the dial plus
   2295 Hz. Set the second receiver's mark there (or its dial so its decoder
   sees 2295 / 2125 Hz with the mark higher).
3. Messages › RTTY › **Send a test** (`⌥⌘T`): `RYRYRYRY` and the station's
   call, keyed `TX;` … `RX;`. The unified log's `rtty` category records the
   send.
4. Record here: what the second receiver printed; the RTTY level; the QMX's
   Digi menu values (Rise 80, Fall 60, Minimum cycles 1, Minimum samples
   480, Discard 1 by default); whether the radio returned to receive at the
   end and at `Esc`.
5. **If it decodes cleanly,** repeat at the level used on the air and with a
   long message (a CQ repeated), and then try a phone recording in USB with
   SSB menu › Input on USB or Auto, listening on the second receiver.
6. **If it does not decode** (garbled, or nothing): do not send RTTY
   through the QMX on the air. Try once with Digi menu › Minimum samples at
   240 — the manual's own example of a faster measurement ("an even
   smoother transition could be made, by setting the “Minimum samples”
   parameter to 240 samples") — and record both results here. If neither
   decodes, the driver goes back to refusing tones (`rttySendRefusal`, with
   the words what was tried) in a `qrplabs-qmx:` commit of its own, and the
   README says the QMX receives RTTY only. Phone recordings are a separate
   result and are not withdrawn by an RTTY failure.
