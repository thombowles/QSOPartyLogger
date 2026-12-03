# TCI radio — design

2026-12-03. Status: awaiting approval.

## Intent

Tom operates the Flex three ways. Local and over VPN, the logger talks to the
radio directly (SmartSDR TCP/IP API, port 4992) and everything works. Over
**SmartLink** it cannot: the logger has no SmartLink client, so it has no radio.

AetherSDR does have one, and it runs a **TCI server** (WebSocket, port 50001)
on the same Mac. So when remote: AetherSDR holds the SmartLink connection, and
the logger connects to AetherSDR over TCI.

Success is parity with the direct connection, through AetherSDR: live
frequency, mode and TX badge; QSY and mode changes from the logger; CW messages
with Esc and live speed; WPM sync both ways; phone messages.

## Goals

- A new radio in the picker that reaches any TCI server, with AetherSDR as the
  one it is written and checked against.
- CAT in and out, CW by text, phone messages as transmit audio over the same
  socket.
- Switching between the direct Flex entry and the TCI entry is one pick, not a
  retype of host and port.

## Non-goals

- Receive audio, IQ, panadapter spots, RIT/XIT, split, tune, drive.
- A SmartLink client inside the logger.
- `wss://` or any authentication (TCI has none).
- Driving more than one receiver at a time.

## Anti-goals

- Transmitting because the app connected. No `trx`, no `audio_start`, no CW
  until a key asks (Article 11).
- Any radio or vendor name, or the number 50001, in `Sources/App` or
  `Sources/UI` (Article 10).
- A malformed or truncated frame taking the app down (Article 13).
- A phone key that keys the radio and sends silence without saying why.

## Sources (Article 1)

| What | Source | Fetched |
| --- | --- | --- |
| The protocol | *TCI Protocol 2.1*, Expert Electronics, September 2026 — `github.com/ExpertSDR3/TCI`, commit `6cbccdd7` | 2026-12-03 |
| WebSocket framing | RFC 6455 | cited by section |
| What AetherSDR's server does | `docs/user/docs/tci-server.md` and `generated/tci-commands.md` in `github.com/aethersdr/AetherSDR`, commit `0bd3a8f373` | 2026-12-03 |
| Server details the page omits | AetherSDR's own source at the same commit (`src/core/TciProtocol.cpp`, `TciIoWorker.cpp`, `TciKeepAlive.h`, `TciAudioHeader.h`), cited by file and line, not copied (GPL-3.0) | 2026-12-03 |

The spec PDF, its extracted text, and the two AetherSDR pages are banked in
`docs/research/` in the radio's commit. AetherSDR installed here is 26.12.1.

## Approaches

1. **Picked — the driver speaks WebSocket itself over the existing TCP
   transport.** RFC 6455 client framing is small and fully specified. The
   radio stays inside `Sources/Hardware/Radio/`, the host/port fields and
   connection validation work unchanged, and every byte is asserted over the
   mock transport, including the RFC's own example vectors.
2. **Apple's WebSocket stack as a new transport kind.** Framing someone else
   maintains, but it needs a new `Connection` case, a second transport protocol
   (messages, not bytes) and controller changes, and the tests would stop at
   message level. More moving parts for no behaviour an operator would see.
3. **SmartLink inside the logger.** Removes AetherSDR from the path, but means
   Flex account sign-in, TLS and UDP hole-punching here. Far larger, and it
   duplicates what AetherSDR already does well.

Tom handed over the how; approach 1 is Claude's call.

## Design

### The radio

`RadioDescriptor` id `tci`, shown as **TCI (AetherSDR, ExpertSDR3)**,
`.network(defaultPort: 50001)`, `supportsDirectKeying: false`. The driver is
`TCIRadioDriver: InternalKeyerDriver`, and gains
`AudioStreamTransmitCapable` in the voice commit.

Files, all under `Sources/Hardware/Radio/`:

- `TCIWebSocket.swift` — handshake request, `Sec-WebSocket-Accept` check,
  masked client frames, an incremental decoder that survives split and
  coalesced TCP reads, fragmentation, ping, pong, close.
- `TCIProtocol.swift` — pure command builders and parsers, mode mapping, CW
  text escaping.
- `TCIRadioDriver.swift` — the driver.
- `TCIAudioFrame.swift` — the 64-byte stream header (voice commit).

Tests: `Tests/Hardware/TCIWebSocketTests.swift`, `TCIRadioDriverTests.swift`.

### Connecting

`start(transport:)` writes the HTTP Upgrade request and nothing else. The
driver accepts only `101` with the correct `Sec-WebSocket-Accept`; anything
else leaves the radio silent, and connection validation reports it (below).

After the upgrade the server sends its state unasked and pushes every change,
so there is **no polling**. Text frames are split on `;`; names are
case-insensitive; unknown commands are ignored.

The server pings an idle client after 5 s and drops one silent for 15 s
(`TciKeepAlive.h`). The driver answers every ping with a pong carrying the same
payload, and answers a close with a close.

### Which receiver

The driver follows **the slice that has focus in AetherSDR**, the same way the
direct driver follows the active slice. AetherSDR announces it as
`active_slice:<trx>,<letter>;` in the initial state and on every focus change,
without being asked. A server that never sends it is followed on receiver 0.
Always channel 0 (VFO A). Commands go to the followed receiver.

### State in

- `vfo:<trx>,0,<hz>;` → frequency.
- `modulation:<trx>,<name>;` → mode. `usb`, `lsb`, `cw`, `am`, `fm` as
  themselves; `cwr` → CW; `nfm` → FM; `digu`, `digl`, `rtty` → RTTY; anything
  else upper-cased and passed through, as the direct driver does.
- `trx:<trx>,true|false;` → the TX badge is on while any receiver reports true.
- `cw_macros_speed:<wpm>;` or `cw_keyer_speed:<wpm>;` → `onKeyerSpeedChange`.
- `modulations_list:…;` is remembered.

**Speed syncs both ways, and on AetherSDR the radio-to-logger half is by
asking.** The spec says of `CW_KEYER_SPEED` that "the server sends the current
speed on connection and on every change". AetherSDR at this commit does
neither: its initial state carries no speed line, and its server hooks power
and tune changes to a broadcast but not CW speed (`TciProtocol.cpp` 361–556,
1170–1194, 1795–1810; `TciServer.cpp` 374–382). It does answer a read. So the
driver reads `cw_macros_speed;` after `ready;` and then **once a second** while
connected, and also takes any push a spec-conforming server sends. A speed
changed in AetherSDR's window reaches the logger within a second.

One guard: for one second after the logger's own speed set, a read reply is
ignored. AetherSDR applies a set on its next event-loop turn, so a read that
crosses it would otherwise bounce the logger back to the old speed.

This is the one thing the driver polls for. Everything else is pushed.

`RadioState` is published once the followed receiver has both a frequency and a
mode, and again on any change.

### Commands out

- `setFrequency` → `vfo:<trx>,0,<hz>;`
- `setMode` → `modulation:<trx>,<name>;`. `SSB` resolves to the conventional
  sideband by the same rule the other drivers use. RTTY and DIGI → `digu`. A
  name the server did not list in `modulations_list` is not sent.
- `setKeyerSpeed` → `cw_macros_speed:<wpm>;` and `cw_keyer_speed:<wpm>;`,
  immediately. The spec keeps them as two settings; AetherSDR maps both to one.

### CW

Text to the radio's keyer: `cw_macros:<trx>,<text>;`, stopped with
`cw_macros_stop;`. Terminal mode is never enabled, so the radio returns to
receive when the text ends.

The spec reserves `:` `,` `;` and gives replacements for them (`^` `~` `*`)
that the server is to convert back. AetherSDR does not convert them back
(`TciProtocol.cpp` 1716–1739), so a replacement would go on the air as the
wrong character or be dropped. The driver therefore **strips** all three, which
is safe on every server and costs no contest message anything. The spec also
gives `<`, `>` and `|` a meaning inside macro text (speed down, speed up, run
letters together); the driver strips those too, so a stray character cannot
change the speed on the air. Claude's call.

AetherSDR sends `cw_macros` text on the radio's transmit slice whatever
receiver the command names (`TciServer.cpp` 5792–5822), as the direct
connection's CW does.

Mid-message speed: the driver sends the new speed at once. The spec does not
say whether a set applies to text already being sent — it documents only the
in-text `<` and `>`. The README says so rather than promising it (Article 13).

### Phone messages (second commit)

`AudioStreamTransmitCapable`, 48 kHz. On a play, and not before:

1. `audio_samplerate:48000;`
2. `audio_start:<trx>;` — the spec makes the TCI source conditional on the
   audio stream being enabled.
3. `trx:<trx>,true,tci;`

The server then sends `TX_CHRONO` frames, each asking for a number of samples.
The driver answers each with one `TX_AUDIO_STREAM` frame of exactly that many,
in the layout **that chrono header states**, zero-filled past the end of the
clip. The header's `length` counts samples across all channels (spec 3.4), and
AetherSDR always asks for 2048 float32 samples in two channels at 48 kHz
(`TciIoWorker.cpp` 938–954), so the mono clip goes out interleaved with both
channels the same. A header the driver cannot answer — a rate other than
48 kHz, a format other than float32 — fails the play. `.started` fires on the
first audio frame. At the end of the clip: `trx:<trx>,false;`, then
`audio_stop:<trx>;`, then `.finished`.

- A `trx:<trx>,false;` answer to the key request is a refusal. AetherSDR sends
  it when its TX stream is not selected in DAX Audio, or another client holds
  PTT. The play fails with that reason and nothing is keyed.
- No confirmation or no `TX_CHRONO` within 2 s fails the play and unkeys.
  This also covers a key request made while something else is transmitting,
  which AetherSDR does not answer at all (`TciServer.cpp` 3054–3061).
- Esc sends `trx:<trx>,false;` at once and reports `.stopped`.
- A WebSocket close from the server mid-play reports `.failed`. A TCP drop is
  not the driver's to see: the controller already tears the connection down
  and shows "Connection lost" (`RadioController` 425–432).
- Receive-audio frames that arrive while the stream is started are discarded.
- A transcript of what was sent and heard is kept, as on the direct driver.

### Not answering (Article 14)

A TCP connect to a Mac where AetherSDR's TCI server is off is refused or
silent. The existing message says to check power and cable, which is the wrong
advice here. The descriptor gains an optional hint the controller appends, so
the TCI entry can say: *enable the TCI server in AetherSDR and check the port*.
No radio name enters the app layer.

### Host and port per radio

Today one host and one port are shared by every network radio, so switching
between the direct Flex and TCI would mean retyping both each time, which is
exactly the switch this feature exists for. The app remembers a host and port
**per radio**. Picking a radio fills the fields with its own saved pair, or
with the descriptor's defaults: the TCI entry defaults to `localhost` and
50001. The currently saved pair migrates to the radio currently selected.

### Stop

`stop()` unkeys a play in flight, sends a WebSocket close, and clears state. It
is idempotent.

## Commits, in order

1. **Hardware widening, no radio.** `NetworkTransport` exposes its port (the
   `Host` header needs it); `RadioDescriptor` gains the optional not-answering
   hint and an optional default host. Existing radios unchanged.
2. **App: host and port remembered per radio.** With migration and tests.
3. **The TCI radio.** WebSocket, driver, CAT, CW, tests, banked research,
   README, PROVENANCE, test count. Constitution's Article 10 grep learns the
   new names.
4. **TCI phone messages.** Audio frames, the streaming path, tests, README.

## Verification

- Unit tests over the mock transport: RFC 6455's example handshake and frames,
  the spec's example command strings, a real initial-state capture if Tom
  allows one, split and truncated frames, the never-keys-on-connect session,
  the exact bytes for QSY, mode, speed, CW, stop, key, unkey, and every
  failure of a play.
- Full suite and a build, command and output reported.
- On the air, by Tom, local first and then over SmartLink: frequency and mode
  follow, QSY from a spot, a CW message, Esc, speed change, a phone message.

## Open risks, stated

- **Phone messages over SmartLink are unproven.** AetherSDR's pages say TCI
  transmit audio rides its DAX TX stream; they do not say that stream is
  carried over a SmartLink connection. It can only be settled on the air. If
  AetherSDR refuses the key, the logger shows the reason.
- **With two slices open, CW and phone can leave on different slices.** CW
  text goes out on the radio's transmit slice; a phone message keys the slice
  that has focus, because `trx` keys the receiver it names. With one slice, or
  with focus on the transmit slice, they are the same. README note.
- **AetherSDR runs TCI transmit audio through the mic chain** (its issue
  5844): the mic profile, MIC level and PROC shape the recording. README note.
- **The TCI port has no password** and listens on every interface (its issue
  5296). README note.
- **A client that vanishes while keyed leaves the radio keyed** until TCP
  gives up (its issue 5985). On `localhost` a crash closes the socket and
  AetherSDR unkeys; the exposure is a logger on another machine.

## Left to the builder

- Exact transcript wording and timer values other than the 2 s confirm.
- Whether `.finished` waits for the server's `trx:<trx>,false;` or follows the
  driver's own unkey.
- Internal structure of the frame decoder.

## As built — where the code differs from the above (2026-12-03)

Found while building and in the one whole-branch review; each has a test.

- **A message asked for right after an unkey is held, not keyed.** AetherSDR
  confirms a client's own unkey with `trx:<trx>,false;` once the radio is in
  receive and does not act on a new key before then. The design's rule that
  `trx:<trx>,false;` before any audio request is a refusal read that
  confirmation as one. The driver waits for it (at most a second), ignores
  the old stream's requests meanwhile, and withdraws the key whenever it
  gives a message up. `.finished` still follows the driver's own unkey.
- **A stream that stops asking is unkeyed too**, not only one that never
  starts: the 2 s timer keeps running as a watchdog.
- **Any request for audio is answered while a keyed message is going out**,
  whichever receiver number it carries.
- **The TX badge is one flag**, set and cleared by any receiver's `trx` line.
- **Frequency and mode are asked for when missing** (`vfo:<trx>,0;`,
  `modulation:<trx>;`) on the once-a-second timer — AetherSDR with no radio
  yet names no receiver in its initial state. So speed is no longer the only
  thing ever asked for.
- **The initial state can publish receiver 0 for an instant** before
  `active_slice` arrives.
- **AetherSDR's two pages are cited, not banked** — they are GPL-3.0.
- An IPv6 host literal is bracketed in the `Host` header.
