# RTTY with a built-in modem — design

2026-12-09. Status: **awaiting the operator's approval.** Nothing is built.

## Intent

Make RTTY a first-class mode of this logger: the app decodes it, sends it, and
presents it inside the log window, with no second program and no audio routing
to set up. The operator's words: "it needs to be easy and intuitive to use and
be world class experience."

The first event is the **ARRL RTTY Roundup, 2–3 January 2027**, on a
**FlexRadio**. Everything in this document is ordered to make that weekend
work, and the rest follows it.

Why a modem of our own: on the Mac there is no strong RTTY decoder to lean on.
RUMlogNG calls its internal modem "a basic RTTY program… its ability to decode
signals under challenging conditions isn't the best"; SkookumLogger uses the
radio's encoder; MacLoggerDX hands off to fldigi. The Windows decoders the top
operators run (MMTTY, 2Tone, GRITTY) do not exist here.

## Goals

1. **RTTY works when the mode is RTTY.** A receive pane appears in the log
   window; F-keys, Enter-sends-message, repeat CQ and Esc behave as on CW.
2. **A decoder good enough to contest with**, measured before it is trusted
   (see Verification), running several settings at once behind one pane.
3. **Calls are found for the operator**: recognised, coloured the way the band
   map colours spots, offered as a ghost call, taken by key or click.
4. **The exchange is read for the operator** from the text after the call,
   against the contest's own exchange, and offered — never silently logged.
5. **The logged, displayed and spotted frequency is the mark frequency**, on
   every radio.
6. **Every supported radio gets RTTY**, each by a path its maker documents.
   Flex and TCI first; the Elecraft family by the radio's own modem over CAT;
   the QMX and the K3/K3S app decoder by sound card.
7. **The ARRL RTTY Roundup is a bundled contest** in time for 2 January.

## Non-goals (first release)

- **Free typing to the other station** (keyboard-to-keyboard chat, a transmit
  type-ahead window). Messages are the F-keys.
- **Several decoder windows side by side.** The settings run in parallel and
  are merged; the operator sees one pane.
- **A reverse (upside-down) switch**, 75 baud, other shifts, PSK31.
- **Bit-level combining of repeated calls** (GRITTY's method). The first
  release compares repeats character by character; the bit-level version is a
  later step that the decoder's per-bit values make possible.
- **A wideband skimmer** that decodes every RTTY signal in the passband and
  fills the band map. Possible later from DAX IQ or TCI IQ.
- **Changing the radio's receive filter for the operator.** The README says
  what to set (about 500 Hz around the tones, no twin-peak filter, slow or no
  AGC — W0YK 2018, 2Tone manual).
- **FSK keyed on a serial control line.** Only the K3 has an FSK input, it is
  a TTL pin on the ACC connector rather than DTR/RTS, and the FT232R cannot
  make 45.45 baud 5-bit characters in hardware (datasheet v1.04: "7 or 8 data
  bits", minimum 183.1 baud).

## Anti-goals

- **A call put in the call field that the operator did not take.** The ghost
  call suggests; Space, Enter, a key or a click takes. (Operator, 2026-12-09:
  "Keep the ghost call.")
- **A call refused because no list has it.** Super-check-partial raises
  confidence; it never vetoes a new or special-event call.
- **Garbage printed on noise**, or a call invented from it.
- **A transmission that cannot be stopped, or that does not end.** Esc stops
  it mid-character and the radio unkeys; a message cannot leave the radio
  keyed.
- **Keying because the pane opened.** Receive audio may start with the pane;
  nothing transmits until an F-key, Enter under ESM or repeat CQ asks.
- **A radio's name in `Sources/App` or `Sources/UI`** (Article 10).
- **Copied decoder code.** fldigi is GPLv3-or-later, MMTTY is LGPL Windows
  code, cocoaModem is CC BY-NC. The decoder is written from published
  formulas.

## Sources (Article 1)

Read on 2026-12-09 unless a bank date is given. Items marked *re-read* were
read through a summarising fetcher and must be read again on the page, and
banked under `docs/research/`, before any code relies on them.

| What | Source | State |
| --- | --- | --- |
| Elecraft `KY`, `TB`, `TBX`, `TT`, `DT`, `MD`, `TX` | K3S/K3/KX3/KX2 Programmer's Reference rev G5, `docs/research/k3_programmers_reference_g5.txt` | banked, read directly |
| Flex `stream create type=dax_rx dax_channel=<n>`, `client udpport`, slice `dax=`, `rtty_mark` | SmartSDR TCP/IP API wiki, `docs/research/flex_smartsdr_tcpip_api_voice.txt` | banked; the receive packet's format is **not** banked |
| Flex DAX audio: 24 ksps, stereo float32, DIGU "just upconversion" | FlexRadio staff answer, `docs/research/flex_dax_audio_format_staff_answer.txt` | banked |
| TCI receive audio stream, `AUDIO_START`, `AUDIO_SAMPLERATE`, DIGL/DIGU complex-versus-real rule, `DIGL_OFFSET` | TCI Protocol 2.1, `docs/research/tci_protocol_2_1.txt` | banked, read directly |
| QMX Digi mode, `TA`, `MD6` | QMX CAT 1.04_004, operating manual excerpts, `docs/research/qmx_*` | banked |
| Demodulator design: limiterless mark/space channels, matched and raised-cosine filters, ATC formulas | W7AY, "RTTY Demodulators" and "ATC", w7ay.net/site/Technical | *re-read*, bank |
| Why ATC, diddle | W7AY via aa5au.com/rtty/diddles-by-w7ay | *re-read* |
| N1MM Digital Interface behaviour (click, grab list, Insert, pause, macros, colours) | n1mmwp.hamdocs.com, Digital Modes, Function Keys, Keyboard Shortcuts | *re-read*, bank |
| Message practice, AFC/NET advice, stacking | W0YK, Contest University 2025 and 2018 decks | *re-read*, bank |
| GRITTY behaviour (confidence dimming, repeat combining) | dxatlas.com/Gritty | *re-read* |
| Channel model for the bench | ITU-R F.520-2 (good and moderate paths; poor is recalled, confirm) | *re-read*, bank |
| US-TTY figures table | Wikipedia "Baudot code" only — **not authority**; find a primary table | open |
| ARRL RTTY Roundup rules | arrl.org/rtty-roundup | not yet banked — its own research (below) |
| FT232R limits | FTDI datasheet v1.04 via a mirror | context only |

## Approaches

1. **A built-in modem** — a decoder and tone generator in Swift, fed by the
   audio paths the app has. *Chosen by the operator, 2026-12-09.* No second
   program, licence-clean, and the only route that allows parallel settings,
   per-character confidence and a pane inside the log window.
2. **A link to fldigi** over its XML-RPC port, as the app links to WSJT-X.
   Least work, and what RUMlogNG and MacLoggerDX do. It costs a second app,
   audio routing, one decoder, and no confidence information.
3. **The radio's own encoder and decoder only.** Small, but Elecraft only,
   with the radio's decoder. Kept as the Elecraft path *inside* approach 1
   (operator, 2026-12-09: "for kx2 and kx3 they send decoded text over cat…
   rumlog does it this way today. K3 may also do it this way").

Embedding an existing decoder was dropped on licence grounds, and control-line
FSK on hardware grounds (both under Non-goals and Anti-goals).

## Design

Unless marked **(operator)**, each choice below is the author's call and is
listed again under "Calls made for the operator to check".

### What the operator sees

The pane is **inside the log window, directly above the entry row**
**(operator: "I like the built in panel")**. It has no show/hide key of its
own in the first release. When it shows:

- The station's digital mode is RTTY, the radio is in the data mode RTTY
  uses on it (the lower one on Flex and TCI), and the WSJT-X link is not up:
  the pane shows and receive audio starts.
- The station's digital mode is RTTY but the radio is in its *other* data
  mode: no pane and no stream. The station's digital mode starts at "RTTY"
  and is not persisted, so this is what an FT8 operator who never typed
  `FT8` sees — nothing changes for them. Typing `RTTY` in the call field
  puts the radio in the RTTY data mode, and the pane follows.
- For this the Flex and TCI drivers must report which data mode the radio is
  in; today both report the upper and the lower alike as "RTTY". How that is
  carried in `RadioState` without disturbing logging is the builder's, in
  the driver commits (10, 11).

```
 14.085.20  RTTY  Run                      ▁▂█▂▁▂█▂▁  mark · space   On tune
 ─────────────────────────────────────────────────────────────────────────────
 18:04  CQ RU [K5ZD] K5ZD CQ
 18:04  W1AW W1AW                                   (grey: dupe)
 18:05  qz v [N6RO] N6RO                            (dim: uncertain text)
 18:05  › N6RO 599 TX TX                            (what this station sent)
 18:05  TU 599 CA CA
 ─────────────────────────────────────────────────────────────────────────────
 Calls heard  [N6RO] [K5ZD] W1AW           ⇧⌘↑ ⇧⌘↓ move · ⇧⌘Return take
 ─────────────────────────────────────────────────────────────────────────────
 Call [N6RO    ]  Sent [599]  Rcvd [599]  State [CA]   ← offered, in blue
 F1 CQ  F2 Exch  F3 TU  F4 My call  F5 His call  F6 B4  F7 Exch again  F8 Agn?
```

- **Text.** Each transmission heard is a line with its time. What this station
  sent is shown in its own colour with a leading `›`. Characters the decoder
  was unsure of are dimmed (app decoder only). The pane keeps about 2000 lines
  and **does not scroll while a call is selected**; held lines appear when the
  selection is released.
- **Calls heard.** The last ten calls recognised, newest first, coloured by
  the same status the band map gives a spot (new multiplier, new station,
  dupe). A call that only has the right shape and context, and is on no list,
  carries a mark saying so. Nothing is added while this station transmits. A
  call leaves the row when it is logged, and the row empties on a QSY beyond
  the tuning tolerance.
- **Keys.** `⇧⌘↑` / `⇧⌘↓` move the selection through the calls heard and
  `⇧⌘Return` takes the selected call into the call field. These are the keys
  the WSJT-X decode list uses; they go to the RTTY pane whenever it is
  showing. Focus never leaves the entry row (Article 7).
- **Ghost call (operator).** With the call field empty, the best call heard is
  drawn as the ghost call the entry row already has (`EntryState.callFrame`)
  and is taken by Space, or by Enter under ESM, exactly as a spot under the
  VFO is today. `callFrame` is a `Spot?`, so it is widened to carry a heard
  call, or a `Spot` is made from one — the builder's choice. "Best" means: a new multiplier first, then a new station,
  newest first; never a dupe; never this station's own call. A call heard in
  the last 30 seconds outranks a spot under the VFO.
- **Click.** A click on a call, in the text or in the row, does what
  `⇧⌘Return` does. A click on any other word offers it to the exchange field
  it fits, by the contest's exchange — not to wherever the cursor is.
- **Exchange offered.** Once the call field holds a call, the text that
  station sends is matched against the contest's exchange
  (`ContestEntryForm`), and what fits is put in the fields in the offered
  colour. It becomes the entry when the operator logs or tabs through it, and
  is replaced the moment they type. Where an element wants a number or a
  report and the text holds letters that are its figure-shift twins (`TOO` for
  `599`), the corrected reading is what is offered.
- **Tuning.** A small spectrum of the audio around the two tones with the mark
  and space markers on it, and a badge that reads "On tune" when both peaks
  sit on the markers. The decoder follows a signal up to ±60 Hz off on
  receive; **the transmit frequency never moves by itself**. One key ("Align")
  retunes the radio so the signal sits on the markers; the builder picks a
  free key against the README table.
- **Not ready is said, never guessed.** No radio, no receive audio, a stream
  the radio refused: the pane says which, the F-keys are inert with the
  reason in their tooltip (as the phone keys are today), and nothing falls
  back to another path by itself.

### The modem (`Sources/Core/RTTY/`, pure)

No audio device, no socket, no radio: samples in, text out, and text in,
samples out. All of it is tested without hardware (Article 5).

**Code.** 45.45 baud, 170 Hz shift, one start bit, five data bits, 1.5 stop
bits on transmit; on receive a stop of one bit or more is accepted. Letters
and figures shifts, with **unshift-on-space on by default for both receive and
transmit**: the sender re-sends the figures shift after a space when figures
follow. The figures table is US-TTY, from a primary source to be found
(Sources). Characters with no code are dropped from a message and the Messages
editor says so.

**Sender.** A phase-continuous two-tone generator that turns a message into
one `VoiceAudio` clip at the rate the transport asks for. Every message is
framed by the sender, not by the operator's text: a short run of idle
"letters" characters so the far decoder is in step, a new line, the text, one
trailing space. Because a message is a clip with an end, a transmission cannot
be left keyed.

**Receiver.** Written from W7AY's published design:

1. Resample to 12 kHz; mix the mark and the space tone each to baseband as a
   complex pair; low-pass each with the matched filter for a 22 ms bit (and a
   raised-cosine alternative). No limiter, no dependence on the radio's AGC.
2. Envelope of each channel, a noise-floor tracker, and an envelope tracker
   that looks about a dozen bits ahead.
3. Automatic threshold correction — W7AY's "optimal" form, with the linear
   form kept for comparison — so that one tone fading does not lose the
   character.
4. Character timing from the start bit, sampled at mid-bit on an oversampled
   stream, with the stop bit checked.
5. Frequency tracking of about ±60 Hz, updated only on characters that passed
   the stop-bit check.
6. A squelch on signal-to-noise, so noise prints nothing.
7. The bit decisions are kept as soft values; each character carries a
   confidence made from its bits.

**Settings in parallel.** The same audio runs through several receiver
settings at once — a standard one, one with fast trackers for flutter, one
tuned for selective fading. For each transmission heard, the pane shows the
text of the setting with the best confidence; call recognition reads the
output of all of them. How transmissions are delimited and aligned is left to
the builder, bounded by the bench: the merged result may not be worse than the
standard setting alone on any bench condition.

**Calls** (`RTTYCallFinder`, pure). A call is recognised when it passes the
first two tests; the others raise or repair it.

1. *Shape*: built like a callsign, and its prefix resolves to an entity in the
   country file (`CTYTable`).
2. *Context*: sent twice in one transmission, or next to `CQ`, `DE`, `TEST` or
   the contest's CQ word, or followed by something shaped like the exchange.
3. *Repeats*: two differing copies in one transmission are settled character
   by character, preferring the copy a list knows.
4. *Lists*: super-check-partial, the contest's call history, the log, cluster
   spots. A listed call of four or more characters is also found inside
   garbage. A list never rejects a call that passed tests 1 and 2.

**Exchange** (`RTTYExchangeReader`, pure). Given the contest's exchange
elements for the station in the call field and the words heard after its
call, returns the element values that fit, with figure/letter repair where an
element is numeric.

### The bench

Decoder quality is a number, produced by a test, before any on-air claim.

- **Method.** Synthesize a known text with the sender; pass it through a
  channel; decode; score the character error rate by alignment against the
  text. The channel is seeded noise at a stated signal-to-noise ratio in
  3 kHz, alone and with a two-path fading model at the ITU-R F.520 good and
  moderate (and, once confirmed, poor) settings, plus one tone 10 dB down.
- **Targets.** In noise alone, within 1 dB of the textbook error rate for
  non-coherent FSK. With one tone 10 dB down, the threshold correction must
  show the gain W7AY reports (about 5–6 dB at 2 % errors). The fading results
  are reported to the operator as a table, and then pinned as floors so a
  later change cannot quietly make the decoder worse.
- **Off-air audio.** The five recordings on the GRITTY demo page are a useful
  check, but their licence is unknown: they are fetched by a script into a
  local folder for a manual run and are **not** committed.
- **Parity with 2Tone is not claimed.** Its internals are unpublished and it
  does not run here. The claim this design makes is the bench table.

### Receive audio

A driver whose radio can hand the app its receive audio says so with a new
capability protocol (working name `ReceiveAudioCapable`): start, stop, a
sample rate, a callback delivering mono `Float` samples, and a failure with
words for the operator. Widening the protocol surface is its own commit with
no radio in it (Article 4, Article 10).

- **Flex.** `stream create type=dax_rx dax_channel=<n>` after `client
  udpport`, with the active slice's `dax=<n>`. The stream arrives on the UDP
  port the driver registered, so the driver needs a socket it can listen on,
  where today it only sends. **The receive packet's format must be banked
  from FlexLib before any parsing is written** (Article 12), the way the
  transmit packet's was; the staff answer gives 24 ksps stereo float32 for
  the native stream and nothing here assumes more. Which DAX channel to use
  when the slice has none, and how not to take one another program is using,
  is a bench question (Open risks).
- **TCI.** `AUDIO_START` already brings receive frames, which the driver
  drops today; they are parsed and delivered instead. In DIGL/DIGU a
  two-channel stream is complex, so the driver takes the real part (or asks
  for one channel, if that does not disturb the transmit side — builder,
  against the spec and AetherSDR).
- **Sound card** (after the Roundup). A CoreAudio input the operator picks,
  for the K3, K3S and QMX, through the engine the voice recorder already
  uses.

The app side is one store (working name `RTTYStore`, beside `VoiceStore`) that
owns the receiver, takes samples from whichever source the connected radio
offers, runs the decoding off the main thread, and publishes lines, calls
heard and the tuning spectrum. Decoding pauses while this station transmits.

Receive audio starts when the pane shows and stops when it goes. That needs
Article 11 amended (below): a receive stream is not a transmission and keys
nothing.

### Transmit

An RTTY message is rendered to a clip and sent down the road a recording
already takes — `RadioController.playRecording`: the audio stream on a Flex
(`AudioStreamTransmitCapable`), the same on TCI, the sound card with CAT
keying where a driver is `TransmitControlCapable`. Esc is the existing abort;
the end of the message is the transport's own `finished`. Nothing new keys a
radio.

- **What happens today, and changes.** Only Enter-sends-message is off in the
  digital class (`EntryFlow.esmDrivesReturn`). An F-key in a digital mode
  falls through to `.cw(text)` (`EntryFlow.transmission(at:)`), and
  `MainView.transmit` hands it to `radio.sendCW` — the CW message goes out
  through the keyer. That is a defect this work removes: in RTTY the key
  sends the RTTY message; in FT8, FT4 and PSK31 it is inert, with the reason.
  The tests for "inert" start red. The send dispatch lives in
  `Sources/UI/MainView.swift` (`transmit`, `sent`, the repeat loop) as well
  as `EntryFlow.Transmission`, so step 14 touches both.
- A second F-key during a message is queued and sent when the first ends.
  `playRecording` replaces the clip in flight today ("a voice keyer
  interrupts"), so the queue is new, and RTTY-only.
- **Amended 2026-12-15 — each transmit-audio event names its play** (left
  open by stage 1; done). `transmitAudio(_:play:)` takes the caller's number
  and every event carries it back, so a late `.stopped` or `.finished` from
  the message before — a repeat CQ, a queued F-key — is ignored rather than
  ending the message on the air. `RadioController` issues the numbers (one
  counter for recordings and RTTY) and logs each event it drops (`voice`).
- **RTTY readiness is its own**, not the phone path's: its own level setting
  and its own ready/not-ready status, so a missing phone recording device or
  a phone PTT choice never disables RTTY on a stream radio. On sound-card
  radios (after the Roundup) the output device is shared with phone and the
  level is not.
- A "send a test" button in the Messages editor; the README says to set the
  level for no ALC.

### Messages

Each contest gains an RTTY message set beside its CW and phone sets, stored
and remembered the same way (`ContestLog.messages`, `MessageMemory`) —
additive, so every existing log and party file reads as before (Article 4).
The Messages editor gains an RTTY tab. Defaults follow the practice W0YK and
rttycontesting.com teach: own call twice, the exchange twice, `599` once and
never `5NN`, no `DE`, `CQ` at the end of the CQ message, spaces not hyphens.
The framing (new line first, one trailing space) is the sender's, so a message
cannot be written without it. The tokens are the ones CW messages use.

### The mark frequency

In RTTY the frequency that is shown, logged, spotted and tuned to is the mark.
A radio in an audio data mode reports its suppressed carrier instead, so the
conversion lives in one place, in `RadioController`, and applies both ways —
state coming in, and a QSY or a spot click going out — only while the app's
own tones are the RTTY path. The driver states its relation to the mark for
the mode the radio is in at that moment — it is not a per-driver constant —
and the app layer names no radio.

- **Amended 2026-12-10 — Flex: the radio's own RTTY mode.** On the
  operator's instruction ("Make it tune the radio to RTTY mode"), typing
  `RTTY` on a Flex selects the radio's `RTTY` mode, not `DIGL`. FlexRadio
  staff state that in it "The RTTY Mark is an IF shift of the Slice Receiver
  indicated frequency" — the slice shows the mark — and that mark and shift
  default to 2125 and 170 Hz, the tones the app already makes, sent over DAX
  as before. The driver states `markIsDial(audio: .lower)`: no arithmetic,
  and Align moves the mark down for a signal higher in the audio. The tone
  sense is **verified: partial** — no FlexRadio statement gives it; lower
  sideband is taken and is to be confirmed on a live signal. A mark or shift
  other than 2125 / 170 on the radio states no relation (the receive
  pipeline does not follow a change while the pane shows). `DIGL` picked by
  hand keeps the relation below. Sources:
  [`docs/research/flex_rtty_mode.md`](../../research/flex_rtty_mode.md). The
  paragraph below is the design as first written; its "avoids the Flex's own
  `rtty` mode" no longer holds for the Flex.
- **Flex and TCI: lower-sideband data mode, mark 2125 Hz, space 2295 Hz.**
  This is the amateur convention (mark is the higher radio frequency), it is
  what the TCI spec's `DIGL_OFFSET` exists for, and it avoids the Flex's own
  `rtty` mode, whose tone sense is unconfirmed. Mark = dial − 2125 Hz. Both
  drivers map the mode word `RTTY` to the upper data mode today; each changes
  to the lower one in its own commit (Article 9). FT8, FT4 and PSK31 already
  travel as `DIGI` and stay on the upper mode.
  *(2026-12-15 — TCI done: `RTTY` sends `digl`, and the driver states
  `markBelowDial(2125)` while the followed receiver is in it, but only with
  no `DIGL_OFFSET` reported or 0; the driver reads it once at `ready`. TCI 2.1 4.2 has the setting and does not
  say whether it moves the reported frequency, so this is an open question,
  in `docs/research/tci_sources.md`. A server's own `rtty` mode states no
  relation and tells the operator to type `RTTY`. `DIGI` stays `digu`. Not
  yet tried on the air.)*
- **Elecraft in FSK D or AFSK A**: the radio already shows the mark.
- **QMX**: upper sideband, so the mark is the higher tone and mark = dial +
  mark tone.

### The Elecraft radios' own modem (after the Roundup)

On the K3, K3S, KX3 and KX2 the default RTTY path is the radio's modem over
the CAT cable (operator). A new capability (working name `TextModemCapable`)
on those two drivers:

- enter RTTY with `MD6;` then `DT2;` (FSK D);
- send with `KY` — up to 24 characters a command, fed as the radio's buffer
  drains; `TX;` is ignored in this mode and `KY` keys by itself;
- receive by polling `TB;` a few times a second (up to 40 characters a poll;
  `TT1;` is not used, because `TB` "must be used rather than TT if a P3
  panadapter is attached");
- Esc sends `^D` (ASCII 04, "quickly terminates transmission") and `RX;`;
- a message has ended when `TB`'s transmit count reaches zero and `TQ` reads
  receive.

Its text feeds the same pane, calls, ghost call, click and exchange reading.
Two things are absent on this path and the pane does not pretend otherwise:
dimmed uncertain characters, and anything else that needs per-bit confidence.
The reference does not list the characters `KY` accepts in RTTY; that is a
bench check before the default messages for this path are fixed (Article 3).

On a K3 or K3S with audio connected, the app's decoder is an option the
operator chooses; the app never switches between the two by itself. This is
the same shape as phone messages: recordings or the radio's memories, chosen,
never fallen back to.

### The constitution

Article 11 is amended, in its own commit before any behaviour, to say:

- RTTY is sent either as tones this app makes, down the path a recording
  takes, or by the radio's own modem where it has one. A radio has one
  default; where it has both, the operator chooses and the app never falls
  back.
- A receive audio stream may start when the operator is in RTTY. It is not a
  transmission, it keys nothing, and it stops when the pane goes or the radio
  disconnects.
- "Never key on connect" is unchanged.

Article 13's table gains the two new capabilities and their test floors.

### Where the code goes

| Path | Contents |
| --- | --- |
| `Sources/Core/RTTY/` | code table, sender, receiver, settings merge, call finder, exchange reader, channel model for the bench |
| `Sources/Hardware/Radio/` | the capability protocols; per-driver receive audio; mode mapping and mark relation |
| `Sources/App/` | `RTTYStore`; `RadioController`'s mark conversion and RTTY send |
| `Sources/UI/` | the pane, through one of `MainView`'s opaque seams (the left pane's type-checker budget is already spent) |
| `Resources/Contests/` | `arrlrtty.json`, generated |
| `docs/research/` | every source above marked bank |

### The ARRL RTTY Roundup

A contest of its own, in its own commit, from ARRL's rules page banked and
dated, with a generator beside `gen_arrl10m.py`. Nothing about its rules is
stated in this design from memory. The research must settle, in the sponsor's
words: the exchange each side sends, what counts as a multiplier and whether
it counts once or per band, points, operating time, categories and the
Cabrillo contest name. If a rule needs a schema key the model lacks, the key
goes in first, additively, in a commit with no contest in it.

## Commits, in order

Each behaviour commit carries its README, keyboard table, test count and
provenance (Article 6).

1. Article 11 and 13 amended for RTTY.
2. `Core/RTTY`: code table and unshift-on-space.
3. `Core/RTTY`: sender.
4. `Core/RTTY`: receiver, one setting, with the noise bench.
5. `Core/RTTY`: fading channel, the parallel settings and their merge; bench
   table recorded.
6. `Core/RTTY`: call finder and exchange reader.
7. Capability protocol for receive audio — no radio.
8. Flex: receive audio (FlexLib excerpts banked first).
9. TCI: receive audio.
10. Flex: `RTTY` is the lower data mode; mark relation. *(Amended
    2026-12-10: on the operator's instruction `RTTY` is now the radio's own
    `RTTY` mode, where the slice shows the mark — see "The mark frequency".)*
11. TCI: the same.
12. `RTTYStore`, the mark conversion, and the pane — receive only.
    **First build for the operator to try on the air.**
13. RTTY message set and editor tab (additive).
14. Send: `EntryFlow`, ESM, repeat CQ, Esc, level and test button.
    **Second build to try.**
15. Calls heard keys, ghost call, click, offered exchange.

*(Amended 2026-12-17: stage 3 — sound-card receive and send for the radios
with no audio stream of their own, and the Elecraft radios' own modems — was
built on 2026-12-17 under its own plan,
[`2026-12-17-rtty-stage-3-sound-card-and-elecraft.md`](../plans/2026-12-17-rtty-stage-3-sound-card-and-elecraft.md),
in the order QMX, KX, K3, each plan task carrying an "as built" note where it
deviated. Two things remain open: which road is a K3's default (as built, the
radio's own modem — the operator's to confirm or overturn, as is the K3's
`DIGI` now ending `MD6;DT0;MD6;`), and the bench — nothing of stage 3 has
been tried on the air.)*

**The Roundup is run on the direct Flex connection** (operator, 2026-12-09:
"Directly"). So the TCI commits (9 and 11) leave the critical path and follow
the second build; the direct driver gets the bench effort. Assumed, not yet
confirmed by the operator: a GUI client and possibly another DAX user are
running beside the app, so the receive stream must not take a DAX channel
that is in use; and a small log-only diagnostic build goes to the operator
right after step 8 to settle the receive packet, the channel choice and
lower-data-mode transmit on his radio, rather than waiting for step 12.

**The ARRL RTTY Roundup contest** (research banked, generator, contest file,
tests) depends on none of the above and is done alongside, no later than step
12: without it nothing can be logged on 2 January.

**If time runs short**, the floor for the Roundup is receive, send and the
contest file. Step 15 is what gives way: calls would be typed from the pane.
If the bench at step 5 is not good enough, the operator is told then; no
fldigi link is built on speculation.

After the Roundup, one radio a commit: sound-card receive and the K3/K3S app
decoder; the QMX; the Elecraft text modem on the K3 driver, then on the KX
driver; then CQ WPX RTTY (13–14 February) and NAQP RTTY (27–28 February) as
contests; then bit-level repeat combining.

## Verification

By test, build and log (Article 8); the operator looks at the screen himself.

- The bench table, from a test run, reported with its command.
- Exact bytes over mock transports for every new radio command, with a
  malformed packet in each (Article 13).
- The send sequence over the fake player and fake stream: lead, play, end,
  unkey; abort at every point; nothing sent when not ready.
- `EntryFlow` tests for what an F-key puts on the air in RTTY, and that FT8
  and FT4 stay inert.
- The mark conversion both ways, per driver relation.
- Everything the path does is traced to the unified log, category `rtty`.
- Test runs use an alternate bundle identifier, so a run does not close the
  operator's running copy.
- **On the air, by the operator**, receive first: any RTTY signal, and the
  Weekly RTTY Test (Fridays 0145–0215 UTC, per the WA7BNM calendar —
  confirm). The app is never connected to his radio for a test without his
  word.

## Open risks, stated

1. **Time.** Twenty-four days, with holidays in them. Steps 1–12 are the
   critical path; if the decoder's bench is not good by step 5, the Roundup
   is at risk and the operator hears so then, not on 1 January.
2. **Decoder quality on real signals** is unknown until step 12 is on the
   air. The bench is necessary, not sufficient (memory: validate against live
   traffic).
3. **Flex receive packets** are not yet banked, and the DAX channel choice
   may collide with another program using DAX.
4. **Flex in the lower data mode**: that DAX transmit audio in that mode is
   plain up-conversion, as the staff answer says of the upper one, must be
   confirmed on the radio — an inverted or processed signal would be
   unreadable at the far end. *(2026-12-10: typing `RTTY` now selects the
   radio's own `RTTY` mode, so the same check applies to that mode, whose
   tone sense is itself unconfirmed — `docs/research/flex_rtty_mode.md`;
   `DIGL` picked by hand still carries this risk as written.)*
5. **TCI through AetherSDR**: its own documentation says transmit audio
   "passes through the mic chain". Compression or equalisation there would
   distort the tones; the bench check is a second receiver decoding this
   station.
6. **The mode word `RTTY` moving to the lower data mode** changes what an
   operator gets who left the digital mode at its default and uses another
   program's upper-sideband mode directly. The WSJT-X link sets its own mode;
   the builder confirms nothing else relied on the old mapping. *(2026-12-10:
   on the Flex the mode word now moves to the radio's own `RTTY` mode
   instead — the same question, with WSJT-X's RTTY-R going there too.)*
   *(2026-12-15, TCI: answered. In the app, only the typed mode word and
   WSJT-X's `RTTY-R` through the Commander relay (`CommanderMode.radioMode`)
   reach the driver as `RTTY`, and both now mean `digl`. WSJT-X's data
   modes (`DATA-U`, `DATA-L`) and FT8, FT4 and PSK31 reach it as `DIGI` and
   stay on `digu`, pinned by `testTheLinkedProgramsDataModeIsStillUpper`.
   Someone who used another program in the server's upper data mode while
   the app's digital mode was `RTTY` now gets `digl` when typing `RTTY`;
   nothing in the app relied on the old mapping.)*
7. **The Roundup's multiplier rule** may need a schema key (counted once
   across bands).
8. **The US-TTY table** has no primary source banked yet.
9. **`KY`'s RTTY character set** on the Elecraft radios is undocumented.
10. **QMX at 45 baud**: its tone measurement runs about 100 times a second by
    default, which may smear bit edges. An inference, to be checked on the
    radio before the QMX commit.

## Left to the builder

- Names of types and protocols; file layout inside `Core/RTTY`.
- Filter lengths, tracker time constants, the squelch threshold and the three
  settings' parameters — whatever the bench says is best.
- How transmissions are delimited and merged across settings.
- The Align key; the look of the unlisted-call mark; exact colours, taken
  from the band map's.
- Whether a queued second message is joined to the first or sent after it.
- Poll rate for `TB`.

## Calls made for the operator to check

1. The pane follows the mode and has no show/hide key.
2. `⇧⌘↑` / `⇧⌘↓` / `⇧⌘Return` are shared with the WSJT-X list and go to the
   RTTY pane when it shows.
3. The ghost prefers a new multiplier, then a new station; a call heard in
   the last 30 seconds outranks a spot under the VFO.
4. A call is recognised on shape and context alone; lists only help.
5. The exchange is offered in the fields, not logged by itself.
6. The decoder follows a signal on receive; transmit never moves; one Align
   key.
7. The sender frames every message; the operator's text holds only the words.
8. Flex and TCI use the lower data mode with 2125/2295 Hz, not the Flex's
   `rtty` mode. *(Overturned for the Flex by the operator 2026-12-10:
   `RTTY` selects the radio's `RTTY` mode, mark 2125 / shift 170, the
   slice showing the mark; TCI unchanged.)*
9. On the Elecraft radios the radio's modem is the default and the app's
   decoder the option.
10. RTTY has its own transmit level.
11. Free typing, a reverse switch and side-by-side decoders are left out of
    the first release.
