# TCI — sources for `TCIRadioDriver`

Fetched 2026-12-03. Article 1: every command, byte and behaviour in the driver
traces to one of these.

## 1. The protocol

**TCI Protocol 2.1**, Expert Electronics ("Expert Group" LLC, Taganrog),
September 2026.

- Repository: `github.com/ExpertSDR3/TCI`, commit `6cbccdd7` (2026-10-22,
  "The protocol has been updated to version 2.1."), file `TCI Protocol 2.1.pdf`.
- Banked whole as [`tci_protocol_2_1.pdf`](tci_protocol_2_1.pdf), with
  `pdftotext -layout` output as [`tci_protocol_2_1.txt`](tci_protocol_2_1.txt)
  so a line can be cited.
- The document's own notice (page 1, "Obligations and Conditions") grants
  permission "to use, copy, modify, merge, publish, distribute" provided the
  copyright notice and the permission notice are kept. Both are in the banked
  files, unaltered.

What the driver takes from it, by section:

| Used for | Section |
| --- | --- |
| Command shape: name, `:`, `,`, `;`; case does not matter; invalid is ignored | 3.1 |
| Server pushes every change; clients need not poll | 3.1 |
| `cw_macros`, the `<` `>` `|` meanings, the reserved-character replacements, `cw_terminal`, `cw_macros_stop` | 3.2.1, 3.2.2 |
| The `Stream` block header, `StreamType`, `SampleType`; `length` counts real samples across channels; `TX_CHRONO` asks, `TX_AUDIO_STREAM` answers | 3.4 |
| `PROTOCOL`, `DEVICE`, `TRX_COUNT`, `MODULATIONS_LIST`, `READY` | 4.1 |
| `VFO`, `MODULATION`, `TRX` (with the `tci` source for a phone message; with no source — the examples `TRX:0,true;` and `TRX:0,false;` — for a linked program that brings its own audio), `CW_MACROS_SPEED`, `CW_KEYER_SPEED` | 4.2 |
| `AUDIO_SAMPLERATE`, `AUDIO_START`, `AUDIO_STOP` — for a phone message and, since 2026-12-15, for receive audio | 4.3 |
| `DIGL_OFFSET` — read once at `ready`; for a server other than AetherSDR the relation to the mark is stated only with no answer yet, or 0 (below, *The mark*) | 4.2 |
| `RX_AUDIO_STREAM` blocks and the DIGL/DIGU complex-versus-real rule (below, *Receive audio*) | 3.4 |
| Empty arguments are discarded; a logical argument is true for `true` or `1`; unknown commands get no reply | 4.7 |

### Receive audio (read 2026-12-15)

For `ReceiveAudioCapable` — the built-in RTTY modem's receive audio. Read from
the banked text on 2026-12-15; nothing re-fetched.

| What the document says | Where |
| --- | --- |
| The `Stream` header carries `receiver`, `sample_rate`, `format`, `length`, `type`, `channels`; `RX_AUDIO_STREAM = 1` is "Receiver audio stream"; `SampleType` `INT16 = 0`, `INT24 = 1`, `INT32 = 2`, `FLOAT32 = 3`; the struct ends in a fixed `uint8_t data[16384]` | 3.4 (text lines 399–438) |
| `length` is "the number of real samples" across the channels, so frames are `length / channels` (said of the IQ stream; the receive audio stream "completely duplicates the IQ stream" apart from what a client may set) | 3.4 (441–452) |
| The receive audio stream's channel count, sample format and samples per packet are the client's to set | 3.4 (447–452) |
| "When DIGL/DIGU modes are selected, a complex signal will be transmitted if the number of channels is 2, but if the number of channels is 1 then it's going to be a real signal" | 3.4 (454–455) |
| The packet counter is "kept separately for the RX audio stream and the TX_CHRONO stream and is reset when switching between TX and RX" | 3.4 (417–420) |
| Unidirectional commands control "parameters unique to each client, such as enabling audio streaming" | 3.3 (389–390) |
| `AUDIO_SAMPLERATE:<hz>;` — 8, 12, 24 or 48 kHz; "applies to the receiver and the transmitter audio streams of this client"; an unsupported value is ignored | 4.3 (1545–1565) |
| `AUDIO_START:<receiver>;` "Start LF audio stream"; `AUDIO_STOP:<receiver>;` "Stop LF audio stream" — one command each, per receiver, for the client's audio; nothing separates a receive stream from a transmit one | 4.3 (1597–1617) |
| `AUDIO_STREAM_SAMPLE_TYPE` default float32; `AUDIO_STREAM_CHANNELS` 1 or 2, default 2; `AUDIO_STREAM_SAMPLES` 100–2048, 2048 at 48 kHz by default | 4.3 (1738–1815) |

What the driver does with it: on the pane's start, `audio_samplerate:48000;`
then `audio_start:<followed receiver>;` and nothing else (sample type and
channels left at the document's defaults, float32 and 2); a block whose
`type` is 1 and whose `receiver` is the one asked for is read by
`TCIAudioFrame.rxMono` — 48 kHz, float32, 1 or 2 channels, a whole number of
frames, the payload holding `length` samples (bytes after them ignored, for
the padded struct) — and anything else is refused with words, once, and the
stream stopped. Because `AUDIO_START`/`AUDIO_STOP` are one stream per
receiver, a play that ends while the pane listens on that receiver unkeys and
does not send `audio_stop`; the stream follows the focus, but not off a
receiver a keyed play holds.

### The mark, and `DIGL_OFFSET` (read 2026-12-15)

For `RTTYTonesCapable`. Read from the banked text on 2026-12-15.

| What the document says | Where |
| --- | --- |
| `DIGL_OFFSET` — "Adjust the frequency offset for DIGL mode"; set `DIGL_OFFSET:arg1;`, read `DIGL_OFFSET;`, reply `DIGL_OFFSET:arg1;`; "arg1 — offset frequency, Hz"; "The range of values is from 0 Hz up to 4 kHz"; bidirectional control; examples `DIGL_OFFSET:1500;` | 4.2 (text lines 1406–1419) |
| `DIGU_OFFSET` — the same for DIGU; example `DIGU_OFFSET:2200;` | 4.2 (1422–1437) |
| Both added in TCI 1.9, 29 July 2022 | Document Control (46–54) |
| `DIGL`, `DIGU` are mode names in `MODULATION` examples; the server's `MODULATIONS_LIST` names what it offers | 4.1, 4.2 |

**What it does not say:** whether a non-zero `DIGL_OFFSET` moves the `VFO`
the server reports in DIGL away from the suppressed carrier — that is, what
the offset is an offset *of*. So the driver states the mark 2125 Hz below the
reported dial in `digl` only while no offset has been reported, or 0; any
other value withholds the relation, with a reason naming the offset
(`TCIRadioDriver.diglOffsetReason`). Since 2026-12-15 the driver asks for it:
the read form `DIGL_OFFSET;` (`TCIProtocol.readDIGLOffset`) is written once,
at `ready`, beside the speed read — a read, which keys nothing (Article 11).
Until an answer arrives the relation is stated as at 0, so a server that never
answers keeps the pane; a value the server volunteers later is taken the same
way. **Open question:** what a non-zero offset means for the reported dial —
and whether AetherSDR answers the read at all, which was not read.

The relation belongs to the followed receiver: focus on a receiver whose
frequency and mode are not known yet states none (not the previous
receiver's), and the link going down — a close frame, or a stream that
cannot be read — clears it, as `stop()` does.

Nor does the document say where the mark is in a server's own `rtty` mode.
For a server other than AetherSDR the driver states no relation there and
tells the operator to type `RTTY`, which selects `digl`.

### The server's own RTTY mode — AetherSDR (read 2026-12-15)

Read after the first trial on the air (2026-12-15): AetherSDR answered the
offset read with `digl_offset:2210;`, the guard above withheld the relation,
and no pane showed; and the operator's standing decision (2026-12-10) is that
a Flex uses its own RTTY mode. AetherSDR commit `0bd3a8f373`, fetched
2026-12-15 as text without line numbers, so cited by function. Only the
first part of `TciServer.cpp` was read verbatim.

| Fact the driver relies on | Where |
| --- | --- |
| The radio's mode `RTTY` is reported as `rtty`, and a client's `rtty` sets the slice's mode to `RTTY`; `DIGL` ↔ `digl`, `DIGU` ↔ `digu` | `TciProtocol.cpp`, `smartsdrToTci`, `tciToSmartSDR`, `cmdModulation` |
| `vfo` is the slice's frequency rounded to Hz — no DIGL offset, RTTY mark or CW pitch added or subtracted, in the initial state or in an answer | `TciProtocol.cpp`, `cmdVfo` and the initial-state burst |
| `digl_offset;` is answered with the slice's own DIGL offset (the handler's body was read in summary, not verbatim) | `TciProtocol.cpp`, `cmdDiglOffset` |
| No command with `rtty` in its name exists: the radio's `rtty_mark` / `rtty_shift` cannot be read or set over TCI | `TciProtocol.cpp`, `handleCommand` dispatch |
| A receive block's header carries the receiver number of the client's own numbering, and a client that asked for one receiver gets only that one's | `TciIoWorker.cpp`, `encodeRxAudio`, `receivePcm` |
| Receive blocks are the stereo pair when two channels are asked for; there is no branch on the mode | `TciIoWorker.cpp`, `encodeRxAudio` |

What follows, in the driver, for a server whose `device` line says
`AetherSDR`:

- The mode word `RTTY` sends `rtty` when the server lists it, `digl`
  otherwise.
- Reported `rtty`: the frequency is the mark (`.markIsDial(audio: .lower)`) —
  what the direct FlexRadio driver states in that mode
  (`flex_rtty_mode.md`). **`verified: partial`:** the direct driver states it
  only when the radio's `rtty_mark` and `rtty_shift` are 2125 and 170; over
  TCI they cannot be read and are taken as those defaults.
- Reported `digl`: the mark is 2125 Hz below the dial whatever
  `digl_offset` says, as the direct driver has it.

### Transmit audio is chopped by AetherSDR 26.12.2 (on the air, 2026-12-15 and 2026-12-17)

Two recordings made in AetherSDR of the operator's own transmissions over
TCI — an RTTY message (2026-12-15) and a 1 kHz phone recording
(2026-12-17) — measured in 1 ms and 5 ms steps: audio for 22 ms (sometimes
43), silence for 21 ms (sometimes 42), throughout; 2.48 s of tone against
2.37 s of silence in the RTTY message, whose length was not stretched. 21.33
ms is one `TX_CHRONO` block. The same RTTY message over the direct FlexRadio
connection had no such gaps. The driver answered every request (the play
ended in the clip's own length), with both channels the same.

AetherSDR's log on those days counts blocks from its DAX audio bridge
arriving at the full real-time rate whether or not anything plays into its
"AetherSDR TX" device (`AudioEngine: DAX TX audio dropped before the radio,
reason=no_tx_context … blocks_in=…`, about 187 a second, while in receive),
and logs no drop during the TCI transmissions. AetherSDR issue #7827 (opened
2026-12-12, open) describes that bridge's silent blocks interleaved with a
TCI client's packets; its fix, pull request #7829, was open and unreleased on
2026-12-17 (latest release 26.12.3). Issue and pull request were read in
summary, not line by line; the reporter is on Linux, and that the Mac's case
is the same fault is an inference from the log lines above.

Nothing in the driver changes for it. **Not explained:** the operator saw no
power out at all on those transmissions.

**The way round it (2026-12-17):** AetherSDR's DAX Audio applet set to *DAX:
Disabled*, with *TX stream: Selected* left as it is. AetherSDR's DAX page
(`docs/user/docs/dax-virtual-audio.md`, main, read 2026-12-17): that button
"starts or stops local virtual audio routing", the TX stream toggle "does
not start or stop the local bridge", and "TCI and built-in audio sources can
use the stream with the local bridge disabled." The operator then sent the
1 kHz recording over TCI and reported it clean — by ear; no recording of
that transmission was made or measured. That the bridge was the second
source is therefore confirmed by the remedy working, not by a count.

**Not read:** whether the two channels of a receive block are the same
audio; which audio a receiver's stream is tapped from (the constructor's
comment says the per-slice tap bypasses the speaker's gain and mute); the
rest of `handleTrxRequest`. **Untried on the air:** receive and transmit in
`rtty` over TCI.

**Explicitly partial — receive audio** (all three open, **untried on the
air**):

- **Whether the first channel of a two-channel stream in DIGL/DIGU is the
  audio.** 3.4 says the two-channel stream is "a complex signal" there and
  does not say whether that is the audio with its quadrature beside it (the
  first channel then being the audio itself) or something else. The driver
  takes the first of each pair. `verified: partial` until a real RTTY signal
  through a server decodes; asking for one channel
  (`AUDIO_STREAM_CHANNELS:1;`, which 3.4 says gives "a real signal") is the
  remedy if it does not, left out for now because 4.3 does not say whether
  that setting also changes the layout a `TX_CHRONO` asks for.
- **Whether a server stamps receive blocks with the receiver asked for.** The
  header has a `receiver` field (3.4) and the driver drops a block for any
  other receiver. AetherSDR's own receive-audio code was not read; its
  transmit requests carry the keyed number (above). If AetherSDR stamps
  receive blocks otherwise, nothing reaches the pane: the transcript says
  `receive audio for receiver <n> while following <m>: dropped`, once. After
  50 such blocks with none for the followed receiver, the driver ends the
  stream with "The TCI server is sending receive audio for receiver <n>, not
  receiver <m> which this app follows." (50 is the driver's own number, about
  a second at 4.3's default block size).
- **What a second `AUDIO_START` on a stream already running does.** A play
  with the pane showing sends the same three commands as one without it, so
  the stream gets an `audio_start` it already has. The document does not say;
  the driver relies on it changing nothing.
- **Whether `AUDIO_SAMPLERATE` sent again while transmitting disturbs the
  transmit stream.** Starting receive while a message is going out sends
  `audio_samplerate:48000;` — the rate already in force — and 4.3 says the
  rate "applies to the receiver and the transmitter audio streams of this
  client". The document does not say whether setting the same rate
  mid-transmission resets or interrupts the `TX_CHRONO` requests.
- **Nothing here was captured from a running server.** The receive blocks in
  `TCIRadioDriverTests` are built from 3.4's struct.

Two places where the document is silent, stated so nobody assumes:

- **Byte order of the `Stream` header** is not given. The driver writes and
  reads little-endian, which is what every host a TCI server runs on uses.
- **Whether a speed set applies to macro text already being sent** is not
  given. Section 3.2.1 documents only the in-text `<` and `>`.

## 2. WebSocket framing

**RFC 6455**, *The WebSocket Protocol* (IETF, December 2011). §1.3 and §4.1
(opening handshake and `Sec-WebSocket-Accept`), §5.2 (frame layout), §5.3
(client masking), §5.4 (fragmentation), §5.5 (close, ping, pong), §5.7
(examples — quoted byte for byte in `TCIWebSocketTests`).

## 3. AetherSDR's TCI server

The server this driver is written and checked against. Repository
`github.com/aethersdr/AetherSDR`, commit `0bd3a8f373` (2026-12-02). AetherSDR
installed on the development Mac: 26.12.1.

AetherSDR is GPL-3.0. Its pages and source are therefore **cited by path and
line with short quotations, not copied here.** Re-fetch at the commit to audit.

User documentation, `docs/user/docs/tci-server.md`:

- Listens on port **50001**; clients connect to `ws://localhost:50001`.
- The init burst "announces `device:AetherSDR;` and
  `protocol:ExpertSDR3,2.1;`, followed by the full radio state and `ready;`".
- "`trx` keys **the receiver the client named**."
- "**Every refused PTT is answered with `trx:<n>,false;`**".
- On FlexRadio, a TCI transmit-audio request "requires AetherSDR's **TX
  stream** to be **Selected** in **DAX Audio**".
- `cw_macros_delay` "is unsupported".
- The older extensions, `active_slice` among them, "work without the enable".
- Known issues: a client that dies while holding PTT leaves the radio keyed
  until TCP gives up (#5985); TCI transmit audio passes through the microphone
  chain (#5844); the port listens on every interface with no password (#5296).

`docs/user/docs/generated/tci-commands.md` lists the command names the server
recognises; every command the driver sends is on it.

Source, for what the pages do not say:

| Fact the driver relies on | Where |
| --- | --- |
| Order and spelling of the initial state; `start;` then `ready;` last | `src/core/TciProtocol.cpp` 361–556 |
| `modulations_list:usb,lsb,cw,cwr,am,sam,dsb,fm,nfm,digu,digl,rtty;` | `TciProtocol.cpp` 397 |
| `active_slice:<trx>,<letter>;` is in the initial state and broadcast on every focus change | `TciProtocol.cpp` 519–528; `src/core/TciServer.cpp` 984–1008 |
| A speed read is answered; a set is relayed to the *other* clients only | `TciProtocol.cpp` 1170–1194, 1795–1810; `TciServer.cpp` 1900–1908 |
| **No speed line in the initial state, and nothing pushes one**: power and tune changes are hooked to a broadcast, CW speed is not | `TciProtocol.cpp` 361–556; `TciServer.cpp` 372–384 |
| A frequency or mode set comes back to the client that sent it, as the frequency the radio actually reached — so the driver keeps no copy of what it asked for and shows only what the server says | `TciServer.cpp` 2096–2103 (`vfo`), 3573–3587 and 3665–3668 (slice changes broadcast to every client), 4047–4056 |
| `cw_macros` text is the tail of the arguments joined with `,`; the spec's `^ ~ *` replacements are **not** converted back | `TciProtocol.cpp` 1716–1739 |
| `cw_macros` is sent on the radio's transmit slice whatever receiver is named | `TciServer.cpp` 5792–5822 |
| The server pings a client silent for 5 s and aborts one silent for 15 s; a pong counts as heard | `src/core/TciKeepAlive.h`; `src/core/TciIoWorker.cpp` 284 |
| `TX_CHRONO` is a 64-byte header with no payload, always 48000 Hz, format 3 (float32), length 2048, 2 channels | `TciIoWorker.cpp` 938–954 |
| A refused key is answered `trx:<n>,false;` to the requester | `TciServer.cpp` 2900–2909 |
| A key request made while the radio is transmitting for someone else gets no reply; one made while it is still transmitting for the *same* client is answered `trx:<n>,true;` and not acted on | `TciServer.cpp` 3051–3061 |
| A client's own unkey is confirmed with `trx:<n>,false;` to every client, the sender included — at once if the radio is already in receive, otherwise when the radio reports it. Only then does the audio request stream stop and transmit ownership clear. So a play asked for right after an unkey is held until that line arrives (or one second passes), and that line is never read as a refusal | `TciServer.cpp` 3011–3034, 6063–6078 |
| An unkey from a client that does not hold transmit changes nothing and is answered with the radio's actual state under the number the client used — which can be `true` under one receiver's number followed by `false` under another's, so the TX badge is one flag, not one per receiver | `TciServer.cpp` 2984–2996, 5778–5785 |
| A frequency and a mode each have a read form that is answered (`vfo:<trx>,0;`, `modulation:<trx>;`), and nothing is answered for a receiver that does not exist yet; the initial state names no receiver when AetherSDR has no radio | `TciProtocol.cpp` 638–639, 779–791, 406–495 |
| The first TCI audio transmission on a Flex can have to create AetherSDR's DAX TX stream first, and "on a slow link, such as SmartLink, that first transmission can time out" in a client that waits one second; the driver waits two | AetherSDR's TCI Server page, *WSJT-X* section |

### Keying for a linked program (read 2026-12-07)

For `ProgramTransmitCapable` — WSJT-X reaching the radio through the app, its
audio going to AetherSDR's own audio devices. Same commit, `0bd3a8f373`, read
again on 2026-12-07 through a text fetch that carries no line numbers, so
these are cited by function name.

| Fact the driver relies on | Where |
| --- | --- |
| A third argument is optional and taken as given, lower-cased | `TciProtocol.cpp`, `parseTrxRequest` |
| A key with no source is an audio key on a digital mode (DIGU, DIGL, RTTY, FreeDV) and a plain PTT on any other; `tci` and `dax` are always audio keys | `TciServer.cpp`, `trxWantsAudio` |
| An audio key turns on the DAX transmit mode, makes sure of the DAX TX stream, and — once the radio confirms transmit — starts the `TX_CHRONO` requests to the client that keyed. The driver does not answer them for a program's key | `TciServer.cpp`, `prepareTxAudio`, `onRadioTransmittingChanged` |
| Accepting a key sends nothing; the radio's confirmation is `trx:<n>,true;` to every client, and its return to receive `trx:<n>,false;` to every client | `TciServer.cpp`, `broadcastActualTxState` |
| A refusal is `trx:<n>,false;` to the requester. Among the reasons: the DAX transmit stream is not permitted, another client holds transmit, transmit is inhibited, the receiver is not this session's, and no confirmation of transmit from the radio within 1250 ms | `TciServer.cpp`, `refuse` and its callers |
| A client that disconnects while it holds transmit has its transmit aborted | `TciServer.cpp`, `onClientDisconnected` → `abortTciPtt` |

AetherSDR's TCI Server page, *WSJT-X* section, describes a different
arrangement: WSJT-X's rig `Expert Electronics (TCI)`, network server
`localhost:50001`, PTT method CAT — WSJT-X "takes CAT, PTT **and audio** over
TCI". That needs nothing from this driver; the README names it as the
alternative.

## Explicitly partial

- **Which audio goes out under a program's key is unproven.** The source read
  on 2026-12-07 shows TCI audio blocks feeding the DAX TX stream
  (`TciIoWorker::txPcmReady` → `AudioEngine::feedDaxTxAudio`). Whether audio
  played into AetherSDR's TX audio device feeds the same stream while a TCI
  client holds the key — which is what a program's key depends on — is in
  files that were not read (`RadioModel`, `AudioEngine`). The bench answers
  it, into a dummy load.
- **Whether `abortTciPtt` reaches the radio as an unkey was not read** — it
  calls the model (`abortProducerPtt`), whose source was not fetched. The
  page's known issue (#5985) is about a client that dies *without* closing
  its connection.

- **Radio-side speed changes are read, not pushed, on AetherSDR 26.12.1.** The
  spec says of `CW_KEYER_SPEED`: "The server sends the current speed on
  connection and on every change." AetherSDR does neither, so the driver reads
  `cw_macros_speed;` once a second. A server that follows the spec is heard at
  once.
- **Nothing here was captured from a running server.** The initial-state
  fixture in `TCIRadioDriverTests` is constructed from the source lines above.
- **The audio block header's byte order is not in the spec.** Section 3.4 gives
  the `Stream` struct and no order; AetherSDR's `src/core/TciAudioHeader.h`
  calls it "native-endian". `TCIAudioFrame` reads and writes little-endian.
- **The driver does not match a `TX_CHRONO` to the receiver it keyed.**
  AetherSDR stamps the request with the number the client keyed with
  (`TciServer.cpp` 3182, 3229, 6033 → `TciIoWorker.cpp` 938–954), so matching
  would work there; the spec does not promise it of every server, there is
  one transmitter, and a mismatch would leave a keyed radio with no audio. So
  any request for audio while a keyed message is going out is answered, with
  the number the request carried.
- **A stream that stops asking is the driver's own rule.** Neither source says
  what a client should do when `TX_CHRONO` stops arriving mid-message; the
  driver unkeys after two seconds without one.
- **Phone messages over SmartLink are untried.** AetherSDR's pages say TCI
  transmit audio rides its DAX TX stream; they do not say that stream is
  carried over a SmartLink connection.
