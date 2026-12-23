# FT8 and FT4 through WSJT-X — design

2026-12-06. Status: approved by Tom 2026-12-06, with option (b) of the
scoring decision ("Go with b").

## Intent

Make FT8 and FT4 contacts from QSO Party Logger. WSJT-X does the decoding,
sequencing and transmit audio; the app is its radio, shows who is calling CQ
and what each call is worth to the open log, answers a CQ from the keyboard,
and logs every contact WSJT-X completes — the way N1MM Logger+ wraps WSJT-X.

Tom's decisions, in his words or by his pick:

- "it should use wsjtx in the background but be fully controlable in the
  qsoparty logger app" — the request.
- N1MM's model (option 1 of three, 2026-12-06), after the WSJT-X protocol turned
  out not to allow full control: the app launches WSJT-X, acts as its radio,
  shows a keyboard-driven decode list with dupe and multiplier colours, answers
  CQs and logs automatically; the WSJT-X window is where CQ is called and the
  waterfall is seen.
- "Day one, as received" — an FT8 contact lands in a party log from the first
  build, carrying exactly what WSJT-X received and nothing invented.

Everything else below is my call, marked as such.

## Goals

1. One radio connection. WSJT-X reaches the radio through the app, so any
   radio the app can key works, serial ones included.
2. A decode list in the app: stations calling CQ, coloured by what the open
   log says about them, answered from the keyboard without leaving the entry
   row.
3. Every contact WSJT-X logs is appended to the open log, with no typing.
4. Esc in the app stops a WSJT-X transmission.
5. Tests run with no WSJT-X, no socket and no radio.

## Non-goals (day one)

- Calling CQ, enabling Tx, choosing a Tx message or the Tx audio offset from
  the app. WSJT-X's protocol has no message for any of them (Sources, 1).
- Hiding the WSJT-X window. It is the operating surface for running.
- Modelling any sponsor's FT8 exchange. That is per-party work, one party per
  commit, after this lands (Constitution Part III).
- Hopping bands to FT8 watering holes from the app. Bands are changed in
  WSJT-X's band menu, or by typing a frequency in the app as today.
- JTDX, WSJT-X Improved, a second WSJT-X for a second radio, multicast,
  rig split.

## Anti-goals

- **A row that claims more than was received.** No county from call history,
  no state from a grid, no serial that was never sent. (Amended 2026-12-23 at the
  owner's request: the station's park is filled in from a pota.app spot no more
  than 30 minutes old, and the contact line says where it came from.)
- **A radio left keyed.** If WSJT-X, its connection, or the app's window goes
  away while the app is holding PTT for it, the radio is unkeyed at once.
- **The entry row taken over.** N1MM copies WSJT-X's DX call into the Entry
  window and then forbids typing there. This app leaves its entry row alone:
  CW and phone logging keep working with WSJT-X running.
- **A colour that promises credit the log will not give.**

## Sources (Article 1)

1. **WSJT-X `Network/NetworkMessage.hpp`**, master, fetched 2026-12-06 from
   sourceforge.net/p/wsjt/wsjtx. The UDP protocol: magic `0xadbccbda`, schema 3
   (QDataStream Qt_5_4, fall back to 2), message types 0–16 and their fields.
   Inbound to WSJT-X: Heartbeat, Clear, Reply, Close, Replay, HaltTx, FreeText,
   Location, HighlightCallsign, SwitchConfiguration, Configure, AnnotationInfo.
   Nothing inbound sets the dial frequency, enables Tx, picks Tx1–Tx6, calls CQ
   or sets Tx DF. Reply acts only on a decode that is a CQ or QRZ.
2. **WSJT-X `Transceiver/DXLabSuiteCommanderTransceiver.cpp` / `.hpp`**, master,
   fetched 2026-12-06. WSJT-X is a TCP client, default `127.0.0.1:52002`. The
   full command and reply set is in "The radio link" below.
3. **Installed WSJT-X 3.0.2** (`/Applications/wsjtx.app`, bundle id
   `org.k1jt.wsjtx`): the binary's own strings confirm `--rig-name`; Tom's
   settings show UDP `127.0.0.1:2237`, Accept UDP Requests on, AutoLog on.
4. **macOS SDK `NSWorkspace.h`**: `OpenConfiguration.arguments` — "If the
   calling process is sandboxed, the value of this property is ignored."
5. **Qt "Serializing Qt Data Types"** — for `bool` and `QColor` on the wire. To
   be fetched and banked by the builder before the first codec test; the
   WSJT-X header defers to it.
6. **N1MM Logger+ manual**, "The WSJT Decode List Window" and "Digital Modes"
   (n1mmwp.hamdocs.com, pages dated 2022), fetched 2026-12-06. Reference for the
   *workflow* only. It is not authority for any protocol byte or contest rule.

Open provenance, to close before code that depends on it: the bank copies of
1, 2 and 5 go in `docs/research/wsjtx/` with fetch dates, and
`docs/PROVENANCE.md` gains their rows.

## Approaches

**What the operator gets** — three were put to Tom:

1. N1MM's model. **Picked.**
2. WSJT-X hidden, hunt only. Never calls CQ.
3. WSJT-X hidden, the app pressing its buttons through macOS accessibility.
   Covers CQ; fragile, needs an Accessibility grant, breaks when WSJT-X
   changes its window.

**How WSJT-X reaches the radio** — my call:

- **A. The app answers as DX Lab Suite Commander. Chosen.** It is what N1MM
  does, WSJT-X's client is two small source files with every byte visible, and
  the whole exchange is six queries and six commands.
- B. The app answers as Hamlib `rigctld`. Tom's WSJT-X is set to that today,
  but the client is all of Hamlib's net backend, with a `dump_state` handshake
  far larger than Commander's protocol.
- **C. WSJT-X keeps its own radio connection and the app only listens. Also
  supported, from day one** (see "WSJT-X on its own radio connection"). It
  needs a radio with two CAT doors, which is what an SDR program is — and it
  is how Tom's WSJT-X is set up today, so the first build runs on his station
  with nothing in WSJT-X changed. N1MM's manual documents the same
  arrangement for such radios.

A is for a radio with one door. C is for a radio with two. The app does not
ask which: it listens on both sockets and uses what WSJT-X connects to.

**How WSJT-X is started** — my call, and a change from what I told Tom:

- `--rig-name`, a separately-configured copy as N1MM uses, **cannot be done**:
  the app is sandboxed and macOS drops launch arguments (Sources, 4).
- **Chosen:** the app launches plain WSJT-X and, over UDP, asks it to switch
  to a named WSJT-X *configuration* (`SwitchConfiguration`), switching back
  when it lets go. Tom creates that configuration once in WSJT-X.

## Design

### What the operator sees

A panel beside the log window, toggled with **⇧⌘F**, built like the band map
panel (an `NSPanel`, frame and shown-state remembered):

```
 WSJT-X  FT8  14.074  ·  Tx off  ·  DX —            [linked]
 Texas QSO Party: FT8 contacts log as received and earn no credit
 ───────────────────────────────────────────────────────────────
  UTC     dB   DF    Call      Grid   Message
  1842   -07  1250   K1ABC     FN42   CQ K1ABC FN42
  1842   -15   780   W9XYZ     EN52   CQ POTA W9XYZ EN52      worked
  1842:15 +02  2100  VE3AAA    FN03   CQ VE3AAA FN03
```

- **Only stations calling CQ or QRZ** — the only lines WSJT-X will act on.
- **Newest period on top; alternate periods shaded** so last period's calls
  read as last period's.
- **Colour**, the band map's three: grey for worked, blue for workable, red
  for a new multiplier. See "Colouring".
- **Header line**: WSJT-X's mode, dial frequency, Tx enabled / transmitting,
  DX call and the Tx message, straight from its Status message.
- **Notice line**: what the open log will make of an FT8 contact, before the
  call is made. It reuses the radio bar's "FT8 not valid for …" for a barred
  mode, and says "log as received and earn no credit" for a party whose FT8
  exchange is not modelled.

The panel never takes the keyboard, exactly like the band map panel
(`becomesKeyOnlyIfNeeded`): the cursor stays in the entry row, plain Return
and the arrows keep their meaning there, and CW and phone logging carry on
with the list open. The list is driven by chords from the log window, the way
⌘↑ and ⌘↓ walk the band map (Article 7), all through `KeyMonitorGate`:

| Key | Does |
| --- | --- |
| ⇧⌘F | Show or hide the decode list; starts the link on first show |
| ⇧⌘↑ ⇧⌘↓ | Move the selection through the list |
| ⇧⌘Return | Answer the selected CQ (WSJT-X `Reply`) |
| Esc | As today, and also stops a WSJT-X transmission: `HaltTx`, and unkey if the app holds PTT |
| ⌥⌘F | Bring the WSJT-X window forward (to call CQ, see the waterfall) |
| `FT8` / `FT4` in the call field | As today, and also switches WSJT-X's mode (`Configure`) |

A double-click on a row answers it too. The chords are mine; all were free on
2026-12-06.

Setup lives in a popover from the panel, like the RUMlog pane: UDP port
(default 2237), radio-link port (default 52002), the WSJT-X configuration name
to switch to (blank: leave WSJT-X's configuration alone), and a short checklist
of the WSJT-X settings the link needs, each ticked or not from what the app
can actually observe:

- Reporting › UDP Server `127.0.0.1` and the port; Accept UDP Requests on —
  ticked when a Heartbeat arrives.
- Radio, one of two. *Through this app:* Rig "DX Lab Suite Commander",
  Network Server `127.0.0.1:52002`, PTT CAT, Split "Fake It" or "None" —
  ticked when WSJT-X connects and polls. *On its own connection:* nothing to
  set; the panel reads "WSJT-X is using its own radio connection".
- Reporting › "Log automatically" on and "Contesting only" off (as built,
  R25; the design said "Log automatically" or "Prompt me to log QSO") —
  cannot be observed; stated, never ticked (Article 3).
- General › "Double-click on call sets Tx enable" — cannot be observed;
  stated. Without it, Return selects the station and Tx is enabled in WSJT-X.

Errors are inline in the panel with the detail in a tooltip, never a modal.

### Starting and stopping

- First show of the panel: if `org.k1jt.wsjtx` is not running, launch it
  with `NSWorkspace.openApplication`, not activated, so the keyboard stays in
  the logger. If it is already running, use it as it is.
- On the first Heartbeat, remember WSJT-X's instance id. On the first Status,
  remember its configuration name; if a configuration is set in the popover
  and differs, send `SwitchConfiguration`.
- Letting go — the panel's "Disconnect", the last log window closing, or the
  app quitting: unkey if holding PTT, switch WSJT-X back to the configuration
  it was found in, and send `Close` only if this app launched it.
- One link for the app, like `RadioController.shared`. The log window that
  shows the panel is the one contacts are logged to; showing it from another
  tab moves it there.

### The UDP link

A listener on `127.0.0.1:<port>`. The app is the server in WSJT-X's terms:
it never sends first, and it answers to the address each datagram came from.

- **In:** Heartbeat (liveness; link is "lost" after three missed 15 s
  pulses), Status, Decode, Clear (drop the list — WSJT-X says old decodes can
  no longer be replied to), QSOLogged, Close. Everything else is ignored,
  including LoggedADIF, which repeats QSOLogged.
- **Out:** Reply, HaltTx, Configure (mode only; every other field "no
  change"), SwitchConfiguration, Close, and HighlightCallsign in the last
  commit.
- Schema: decode 2 and 3; send the lower of 3 and what the Heartbeat offers.
- A Reply must echo the decode's time, snr, delta time, delta frequency, mode
  and message exactly, so the list keeps each decode's original fields.
- A datagram with the wrong magic, an unknown type or a short body is counted
  and dropped. It never traps.
- A second WSJT-X instance on the same port is ignored, and the panel says so.
- The port already in use (JTAlert, GridTracker, another logger): the panel
  says the port is taken and names the setting. No retry loop.

### The radio link

A TCP listener on `127.0.0.1:<port>`, one client at a time, speaking
Commander's protocol as WSJT-X's client sends it (Sources, 2).

Queries, each answered at once:

| WSJT-X sends | The app answers |
| --- | --- |
| `<command:10>CmdGetFreq<parameters:0>` | `<CmdFreq:N>` + kHz, 3 decimals, no group separator |
| `<command:12>CmdGetTXFreq<parameters:0>` | `<CmdTXFreq:N>` + the same frequency |
| `<command:12>CmdSendSplit<parameters:0>` | `<CmdSplit:3>OFF`, always |
| `<command:11>CmdSendMode<parameters:0>` | `<CmdMode:N>` + mode, table below |
| `<command:9>CmdSendTx<parameters:0>` | `<CmdTX:N>` + `ON` or `OFF` |

Commands, never answered:

| WSJT-X sends | The app does |
| --- | --- |
| `CmdSetFreq` with `<xcvrfreq:M>F` | `RadioController.setFrequency` |
| `CmdSetFreqMode` with `<xcvrfreq>`, `<xcvrmode>` | frequency, then mode |
| `CmdSetMode` with `<1:K>MODE` | `RadioController.setMode` |
| `CmdTX` / `CmdRX` | key / unkey, see "Keying" |
| `CmdQSXSplit`, `CmdSplit` | nothing; the panel says WSJT-X asked for rig split and names "Fake It" |

Details that decide whether it works:

- **Frequency in.** WSJT-X writes kHz with exactly three decimals in the
  user's locale (`14,074.000` or `14.074,000`), possibly space-padded. Every
  digit, with everything else dropped, is the frequency in Hz. No locale
  parsing.
- **Frequency out.** WSJT-X reads the reply with the C locale. `14074.000`
  parses under it without question.
- **The commanded frequency outranks the poll.** At startup WSJT-X sets a test
  frequency 55 Hz off, reads it back two seconds later, and restores it. The
  radio's own poll can lag that. `CmdGetFreq` answers from the frequency this
  link last commanded while that command is fresher than the poll, the rule
  `RadioController.nudgeBase` already follows.
- **Modes.** In: `USB`, `LSB`, `CW`, `CW-R`, `AM`, `FM`, `RTTY`, `RTTY-R` go
  to the radio by name; `DATA-U` and `DATA-L` go as the data mode
  (`ModeCatalog.dataModeToken`). Out: the radio's `USB`, `LSB`, `CW`, `AM`,
  `FM` by name; its data mode (every driver's "RTTY") as `DATA-U`; anything
  else as `USB`, because an unknown word makes WSJT-X raise an error.
- **A partial read is a partial command.** Bytes are buffered until a whole
  `<command:…><parameters:N>` plus N bytes is in hand.
- **No radio connected:** `CmdGetFreq` gets no answer, WSJT-X reports its own
  rig error, and the panel says the radio is not connected. The link does not
  invent a frequency.
- The Commander link is not a radio in `RadioRegistry` and adds no driver.
  Nothing radio-specific enters `Sources/App` or `Sources/UI` (Article 10).

### WSJT-X on its own radio connection

When WSJT-X never connects to the radio link, nothing is wrong. WSJT-X is
doing its own CAT, PTT and audio, as it does standalone.

- The decode list, Return-to-answer, `HaltTx`, mode switching and logging all
  work over UDP alone.
- The app relays nothing and holds no PTT. Esc sends `HaltTx` and that is all.
- The band a decode or a contact belongs to always comes from WSJT-X — its
  Status dial frequency, its QSOLogged Tx frequency — never from the app's
  radio. That is true in both arrangements, so the two can never disagree in
  the log.
- The panel's header says which arrangement is in force. It is a state, not
  an error, and it has its own tests and README paragraph.

### Keying

Applies only when WSJT-X is connected to the radio link.

`RadioController` gains one call for a transmit the app relays rather than
plays: key or unkey through the driver's `TransmitControlCapable`.

- A radio whose driver has it (the Elecraft pair today) is keyed on `CmdTX`
  and unkeyed on `CmdRX`. `CmdSendTx` answers from what the link asked for,
  so WSJT-X's one-second confirmation loop is not hostage to poll lag.
- A radio whose driver does not: `CmdTX` does nothing, `CmdSendTx` answers
  `OFF`, WSJT-X reports that PTT did not respond, and the panel says "This
  radio cannot be keyed from the app — set WSJT-X's PTT to VOX". Inert, with
  the reason (Article 11's rule for a source that is not ready).
- The app unkeys, without being asked, when: Esc is pressed; WSJT-X's TCP
  connection drops; Heartbeats are lost; the link is let go; the radio
  disconnects.
- It keys only on `CmdTX` from the connected WSJT-X. Never on connect, never
  on launch.
- The TX badge shows "WSJT-X" while the link holds PTT.

**Constitution, Article 11 — amendment proposed with this design.** The
article lists who may ask the app to key: an F-key, Return under ESM, repeat
CQ, the editor's play-to-radio. This adds a fifth, in these words:

> a transmit request from the digital-mode program linked to this app, relayed
> through the app, which Esc stops and which ends the moment that program's
> connection does.

Approving this document approves that amendment.

**Radios, one per commit (Article 9), after the link itself:**

- The network SDR radios key only inside their own audio stream today, and
  they are the radios with two doors: they run "on their own connection" and
  need nothing. Routing them through the app instead is optional later work —
  each would gain `TransmitControlCapable` in its own commit, with the bytes
  quoted from its banked reference, a test that the phone path still picks
  the stream, and **an answer from the bench on which transmit audio source
  the key-on command selects** when WSJT-X's audio arrives through the
  program's virtual sound device. The wrong source puts a dead carrier or the
  microphone on the air. Not part of this design's first landing.
- The radio with no CAT transmit command stays inert, as above.

### Colouring

**A decode is coloured by the row that would actually be logged.** The app
builds the probe row an answered CQ would become — this call, WSJT-X's band
and mode, the decode's grid, and nothing else received — and asks the engine
about that row:

- **Grey** — the probe is a dupe under the log's own dupe rule.
- **Red** — the probe is a valid row and
  `ScoreEngine.wouldAddMultiplier(received:call:…)` says it adds a multiplier.
- **Blue** — everything else.

This is deliberately *not* the band map's path. The band map looks a station's
county up in `StationMemory` and call history, because a CW or phone contact
will copy that county on the air. An FT8 contact will not, so a remembered
county must not turn a decode red. Red therefore appears only where the
multiplier comes from what FT8 carries — the callsign today, a grid once a
party's rules model one — and never in a log that bars the mode. No code is
lifted out of `BandMapModel`.

The last commit pushes the same three colours into WSJT-X's Band Activity
pane with `HighlightCallsign`, as N1MM does.

### Logging

On `QSOLogged`, one row is appended to the panel's log with
`LogDocument.append`, on that window's undo manager, so ⌘Z removes it like
any contact. RUMlog broadcast, linked copies and the live score follow from
the document's own observer, as they do for a typed contact.

| Row field | From QSOLogged |
| --- | --- |
| `call` | DX call |
| `timestampUTC` | Date & Time Off |
| `band`, `freqKHz` | Tx frequency |
| `rawMode` | Mode (`FT8`, `FT4`) |
| `sent[rst]` | Report sent |
| `rcvd[rst]` | Report received |
| `rcvd[grid]` | DX grid, when not empty |
| `notes` | WSJT-X's Exchange sent / received strings, verbatim, when it supplies any (its special operating activities). Never matched against the log's exchange: that is the per-party modelling this design defers |
| my side | What a typed contact carries about *this* station: `myPotaRefs`, the sent location (one row per county on a county line, sharing a `groupID`), `posture` |

- `grid` is a new received-exchange key. Scoring ignores it until a party's
  rules say otherwise. ADIF export writes it as `GRIDSQUARE`; no existing
  export fixture holds one, so the fixtures stay byte-identical.
- "Invent nothing" is about the other station. No county, state or name is
  looked up for them, and no serial is assigned, because none went out on the
  air. This station's own facts are stamped as always — a POTA activation
  counts its contacts by `myPotaRefs`.
- The row can be completed by hand in Edit Contact.

**What the row scores.** The engine before this work, read from
`PartyLowering.sides` and `CabrilloExporter.columns`:

| Log | A row with no received exchange |
| --- | --- |
| POTA, special event | Valid contact. Nothing more was ever required. |
| Party that bars FT8 | **INVALID MODE**, no points. |
| Party, entrant outside the state | **NO CREDIT** — the worked station is not a county of the party. |
| Party, entrant inside the state; single-side contests | **Counted, with full digital points and no multiplier** — the row reads as an out-of-state station. Cabrillo writes the line with blanks where the exchange belongs. |

The last row is what Tom's decision changes. See "Decided: a row missing its
exchange" below.
- Time Off is my call: it is when the contact was completed, which is when a
  typed contact is stamped.
- The same QSOLogged delivered twice (same call, time off, mode and Tx
  frequency) is logged once.
- A QSOLogged that arrives with no log window attached is not dropped
  silently: the panel keeps it listed as "not logged — no log open".

### Sandbox

- `com.apple.security.network.server` is added to the entitlements and
  `project.yml`. Both listeners bind loopback only.
- `NSLocalNetworkUsageDescription` gains WSJT-X.
- Launching is `NSWorkspace.openApplication`; no `Process`, no Apple Events.

### Where the code goes

| Path | Contents |
| --- | --- |
| `Sources/Core/Digital/` | `WSJTXMessage` (decode and encode, pure), `CommanderProtocol` (parse and format, pure), `DecodeList` (the list's model: CQ filter, periods, max lines) |
| `Sources/Core/Spotting/` | The call verdict lifted from `BandMapModel` |
| `Sources/Hardware/Network/` | `UDPListening` and `TCPServing` protocols with their socket implementations, beside `UDPSending` |
| `Sources/App/` | `DigitalLink` — `@MainActor @Observable`, owns both listeners behind injectable factories, the launch, the relay to `RadioController`, and logging |
| `Sources/UI/` | `DecodeListPanel`, its settings popover |

## Decided: a row missing its exchange

A party row with no received exchange, logged by an entrant inside the state,
was counted (table above). Two ways were put to Tom:

- (a) Leave the engine alone. The claimed score includes those contacts and
  the Cabrillo file carries lines with blanks.
- **(b) A row missing a required received element earns no credit, in every
  contest, and is left out of the Cabrillo file; ADIF keeps it. Picked by
  Tom, 2026-12-06.** A general engine rule in its own party-free commit
  (Article 4, rule 10). The golden corpus and the export fixtures are
  expected not to move; if either does, the commit stops and the diff goes to
  Tom.

With (b), every party gives an as-received FT8 row no credit until its FT8
exchange is modelled, so the notice line reads the same in all of them.

## Commits, in order

1. Entitlement and the two listener primitives, with tests over loopback-free
   fakes.
2. `WSJTXMessage` codec — bytes quoted in the tests.
3. `CommanderProtocol` codec — strings quoted in the tests.
4. `RadioController`: the relayed-transmit call. Constitution Article 11
   amendment in this commit.
5. Engine: a row missing a required received element earns no credit and
   stays out of Cabrillo (Tom's decision, option b).
6. `DigitalLink`, logging, the decode list panel, keys, README — the feature,
   in both radio arrangements.
7. `HighlightCallsign` colour push.

Docs ride with 6: README feature section, keyboard table, test count, the
one-time WSJT-X setup; `PROVENANCE.md` rows ride with 2 and 3.

## Verification

- Unit tests, no network: both codecs against quoted bytes, including a
  truncated datagram and a split TCP read; the relay against a recording radio
  seam; every unkey trigger; logging into a POTA log, a party log, a
  barred-mode party log and a dupe; double delivery; the colour rule for each
  of those logs.
- `xcodebuild test` — command and summary reported.
- **Bench, with Tom, before commit 6 is polished** — three things only a live
  WSJT-X 3.0.2 can show:
  1. WSJT-X follows the app when the app moves the radio. Inferred, not read.
  2. `SwitchConfiguration` keeps the UDP link up across the switch.
  3. Real datagrams match the codec: a few seconds captured from the running
     WSJT-X become test fixtures.
  Tom's WSJT-X is running now on its own radio connection; nothing touches it
  until he says so. The first bench is that arrangement, unchanged: decode
  list, answer, halt, log. The radio link is benched second, on a radio with
  one CAT door, with WSJT-X switched to the Commander rig.

## Open risks, stated

- **Risk 1 above** decides whether typing a frequency in the app moves
  WSJT-X. If it does not, bands are changed in WSJT-X only; nothing else in
  the design depends on it.
- **UDP port sharing.** One program can hold 2237. If RUMlogNG or another
  listener already takes WSJT-X's datagrams on this Mac, one of them moves.
- **WSJT-X and RUMlogNG both logging** the same contact — WSJT-X directly and
  this app's broadcast — would double it in RUMlogNG. The README says which
  to turn off.
- **Qt wire formats for `bool` and `QColor`** are not yet read from Qt's own
  page (Sources, 5).
- **The N1MM pages are from 2022.** They shaped the workflow, not the bytes.

## Left to the builder

- Decode list length and whether worked stations are hidden or greyed by
  default.
- The panel's exact layout and its place in `KeyMonitorGate`.
- Names: `DigitalLink`, `DecodeList` and the rest are placeholders.
- Whether the Commander parser tolerates commands WSJT-X does not send today.

## As built

What the build settled that this design said differently or left open. Each
line gives what the spec said, what was built, and why. The rulings were made
during the build; their full text is in the build's progress log.

**The owner's two decisions.**

- **"When in doubt, check what N1MM does"** (Tom, 2026-12-06). The N1MM
  manual (n1mmwp.hamdocs.com, read 2026-12-06) is the reference for workflow
  questions this spec left open. It shaped R9, R10 and R12 below.
- **The received serial is exempt from rule (b).** The spec's rule (b) above
  gives no credit to a row missing any required received element. As built,
  a serial never counts as missing — any element of kind `.serial`, whatever
  its id. Why: N1MM's Log Window page says missing or duplicated serial
  numbers do not matter, and the entry row already accepts a contact without
  one. Tom's option (b) itself stands for every other element; N1MM is silent
  on how a forced contact scores.

**Rulings.**

- **R1 — Reply bytes.** The plan's Reply test compared "bytes after the type
  field". Built: it compares the bytes after the *id* — time through
  lowConfidence, then one modifiers byte. Why: the banked
  `NetworkMessage.hpp` is the authority, and a Reply carries the id first.
- **R2 — The 5 s timer.** The plan listed it under a later task. Built inside
  `DigitalLink.start`, behind an injectable scheduler so tests call `tick()`
  directly. Why: the timer belongs to the file that owns it.
- **R3 — Order of work.** The highlight push was built before the bench with
  Tom, so every task that needed no radio was done before the stop for him.
- **R4 — Commander lengths.** The plan said declared lengths are byte counts.
  Built: they count UTF-16 units of the decoded text. Why: the banked
  `DXLabSuiteCommanderTransceiver.cpp` writes `QString::size()` and sends
  UTF-8, so a multibyte group separator makes bytes outnumber units.
- **R5 — `CmdSendTx`.** The spec's Keying text answers from what the link
  asked for. Built: answered from what the radio holds
  (`relayedTransmitLabel`). Why: the operator's own message takes the key,
  so the link's own flag could report ON for a key that was dropped.
- **R6 — Late decodes.** The spec said only "newest period first". Built: a
  decode up to 2 minutes behind the newest listed period joins its period;
  anything else is the newest and goes on top; an older decode never
  replaces a newer one for the same call. Why: a live decode is never buried.
- **R7 — An empty mode is refused.** A contact with no mode is kept
  unlogged, not logged as FT8. Why: FT8 would be a guess.
- **R8 — UDP reporting is required to transmit through the app.** The
  spec's Keying text did not tie keying to the heartbeat. Built: a transmit
  request keys only while WSJT-X's UDP heartbeats are arriving. Why: the
  heartbeat is the dead man's handle. Without it, the unkey on heartbeat loss
  would be undone by the next `CmdTX`. The README says so.
- **R9 — Hiding the list never stops logging.** N1MM logs a WSJT-X contact
  whether or not its decode window shows, and Tom said to follow N1MM.
- **R10 — The list follows its window.** The panel shows only while its
  window is the visible one, as the band map does. Ownership moves only by
  ⇧⌘F in another window. When the owning window goes, the link stops, even
  with other logs open. Why: a link with no log behind it must not run
  unseen.
- **R11 — The panel names its log** ("Logging to …") and pins contacts it
  could not log above the decodes, with call and reason only; the full
  contact is in WSJT-X's own log.
- **R12 — The link starts only when asked.** The first build restored a shown
  list when a log window opened, which started the link and could launch
  WSJT-X unasked. Built: the link starts, and WSJT-X is launched, only on ⇧⌘F
  or Connect. Only the list's position and size are remembered; the old
  "shown" setting is never read. Why: N1MM starts WSJT-X only from its own
  menu item and describes no automatic start.
- **R13 — Strict Commander framing.** The spec left open whether the parser
  tolerates what WSJT-X does not send. Built: at every command boundary the
  bytes must begin `<command:`, followed at once by `<parameters:`. Anything
  else — an HTTP request, a stray byte, a header that does not parse, a tail
  past the buffer limit — yields nothing from that read and drops the
  connection, unkeying first. Why: WSJT-X writes one whole command per
  write and nothing between them, and this closes the route by which a web
  page's request could carry `CmdTX` to the radio.
- **R14 — Disconnect also hides the list.** ⇧⌘F stays a pure toggle: hidden
  becomes shown and connected, shown becomes hidden. **Help › Disconnect
  WSJT-X** gives Disconnect a keyboard path (Article 9).
- **R15 — Local processes are trusted.** See below.
- **R18 — No radio: refuse at once.** The first build answered nothing to a
  frequency or mode query while the app had no radio. On the bench
  (2026-12-06) WSJT-X's Commander client waited two minutes for that reply —
  four 30 s reads, `command_with_reply` in the banked source — and Test CAT
  showed nothing meanwhile. Built: on such a query the link closes the
  connection, so WSJT-X reports a rig error at once. Nothing is invented.
  Cost if wrong: WSJT-X shows its rig-error box, after its one automatic
  retry, whenever the app's radio is not connected.
- **R19 — `CmdSplit off` is not a split request.** WSJT-X writes `CmdSplit`
  with `off` on every mode change when its Split is None or Fake It
  (`do_tx_frequency (0, …)` in the banked source, lines 239–242). The first
  build read every `CmdSplit` as a request for split and raised the panel's
  split warning, which told an operator already on None to change it (bench,
  2026-12-07). Built: `off` is its own request, raises nothing, and answers a
  warning a real split request raised. The link also logs, at notice level,
  the frequency and the mode it answers each time either changes — the polls
  themselves stay at debug — because that bench's log could not show what
  WSJT-X had been told.
- **R20 — A TCI radio is keyed for WSJT-X by its own key, not as a CAT
  radio.** "Keying" above sketched a network SDR radio gaining
  `TransmitControlCapable`. Built instead: a third capability,
  `ProgramTransmitCapable` — key and unkey for a program that brings its own
  audio, plus a report when the radio would not key or left transmit — which
  the TCI driver has and `RadioController` uses for the relayed transmit when
  the driver has no `TransmitControlCapable`. Why: Article 11 gives a radio
  exactly one path for a recording, and `TransmitControlCapable` *is* the
  sound-card path, so adding it would have given a TCI radio two; and a TCI
  server answers a key it refuses, which `setTransmit` has no way to carry.
  The bytes are TCI 2.1 §4.2's `TRX:0,true;` and `TRX:0,false;`, with no
  audio source. On a refusal or a drop out of transmit the link closes
  WSJT-X's connection (as R18) — WSJT-X asks whether the radio is
  transmitting only in the second after `CmdTX`, so an `OFF` afterwards
  would never be read — and the panel carries the driver's reason. The
  panel's advice for a radio that cannot be keyed at all now names WSJT-X's
  own radio connection beside VOX. **Unproven, and the bench's to answer:**
  which audio the radio transmits when keyed this way. AetherSDR's source
  (`trxWantsAudio`, `TciServer.cpp` at 0bd3a8f373, read 2026-12-07) takes a
  key with no source on a digital mode down its DAX transmit path and starts
  asking this connection for audio, which the driver does not answer; whether
  the audio WSJT-X plays into AetherSDR's TX device is what then goes out was
  not determined from the source. Dummy load first.
- **R21 — A QMX is keyed for WSJT-X with its own `TX;` and `RX;`.** After
  R20 the one serial radio the app could not key for WSJT-X was the QMX — a
  radio with one CAT port, which the app holds, so WSJT-X could not transmit
  on it at all. Built: the QMX driver is `ProgramTransmitCapable`. The bytes
  are the QMX CAT programming manual's (firmware 1_04_004): "Command TX;
  immediately puts the radio into transmit mode", "Command RX; immediately
  puts the radio into receive mode". Sent once each, only on WSJT-X's
  request; `RX;` again from `stop()` if a key is still held; nothing on
  connect. Not `TransmitControlCapable`: that is the sound-card path for a
  recording, and nobody has benched a phone message on a QMX. **Not built:**
  a report when the radio leaves transmit under the key. The only sign is
  the `IF` status digit, and the manual does not say what it reads between
  `TX;` and the first audio in Digi mode; a wrong reading would end every
  transmission. So a QMX that drops out (SWR protection) is not reported to
  WSJT-X. A guard test now requires every serial radio in the registry to be
  keyable for a linked program. After this the only supported radio WSJT-X
  cannot be keyed on through the app is a Flex connected to directly.
  **Unproven on the air.**
- **R22 — A Flex connected to directly is keyed for WSJT-X with `xmit 1` and
  `xmit 0`; every radio is now keyable.** The operator, 2026-12-07: "so even
  flex will use this qsoparty translator, correct? I want every supported
  radio to work this way when wsjtx mode is in use." Built: the Flex driver
  is `ProgramTransmitCapable`. The bytes are the SmartSDR TCP/IP API wiki's
  `xmit` page (banked, `flex_smartsdr_tcpip_api_voice.txt` [7]). Only the
  key is sent — no stream, no socket, and `transmit set dax` is left as the
  operator set it, because the audio is WSJT-X's own, through FlexRadio's
  DAX program. A non-zero reply to that `xmit 1` is a refusal, reported with
  the wiki's meaning for the code. The radio's interlock status ends the key
  when it reads `TX_FAULT`, `TIMEOUT`, `NOT_READY` or `STUCK_INPUT`, or —
  once `TRANSMITTING` has been seen under this key — any state on the way
  back to receive; before that, those states are the tail of an earlier
  unkey and are ignored. A lost key is withdrawn with `xmit 0` and the link
  closes WSJT-X's connection, as R20. **Not built:** a time limit on a radio
  that accepts the key and never reports transmit — if interlock status did
  not reach this client, a limit would end every transmission. The registry
  guard now covers every radio, not only serial ones, and the panel's advice
  for a radio that cannot be keyed no longer sends WSJT-X to its own radio
  connection. **Unproven on the air**, including that DAX audio from
  another client is what goes out under this client's `xmit 1`.
- **R23 — The decode list floats.** The operator, 2026-12-07, after the
  first contact made through the list: "make the wsjtx window in qsoparty
  logger show in the front. currently it hides behind other windows". The
  panel's level is `.floating` (it was the log window's, like the band map),
  still with `hidesOnDeactivate` off: above ordinary windows of this app and
  of others — WSJT-X's included — whichever program is in front. It still
  never takes the keyboard, still goes with its log window (a deselected
  tab, a minimised window) and ⇧⌘F still puts it away. Not built: a choice
  between floating and not; the band map is unchanged.
- **R24 — A contact line under the header.** Same message: "show some
  indication of mid-qso status in the wsjtx window". `DigitalProgress`
  (Core, pure) words it from three things WSJT-X itself reports, and nothing
  else: its Status (DX call, Tx enabled, transmitting, Tx watchdog, and the
  Tx Message — the message being or last transmitted, `TUNE` while tuning);
  the decodes whose first word is this station's call, kept one per sender
  (16 senders); and QSO Logged. Transmitting: what is going out and to whom.
  Between transmissions: what was last sent and the newest message that
  station sent back, with its time, or "no reply yet". A DX call whose
  message has not gone out yet is "next", never "called". Logged: said in
  green — orange when it is in no log here — until the DX call moves to
  another station or a transmission begins that is not to the logged one.
  Only the standard messages' shapes are named (WSJT-X's `genStdMsgs`); a
  contest exchange or free text is shown as sent, unnamed. N1MM's decode
  list has no such line; this one is the operator's ask, built from
  WSJT-X's own reports. The header is unchanged.
- **R25 — "Log automatically" needs "Contesting only" off.** Same message:
  "remind me the setting to make the qso get automatically logged …
  currently it's set to pop up a window, which I don't prefer." The README
  and the Setup pane said *Log automatically (or Prompt me to log QSO)*,
  which is what his WSJT-X was set to and is exactly the pop-up. WSJT-X
  3.0.2's source (`logqso.cpp` 352–362, banked as line-numbered facts in
  `docs/research/wsjtx/wsjtx_3_0_2_logging_and_status_excerpts.txt`): with
  no special operating activity the Log QSO window accepts itself only when
  *Log automatically* is on **and** *Contesting only* — on by default — is
  off. Both texts now say so. The UDP protocol has no inbound message that
  logs a contact, so the app cannot press OK for him. The checklist item
  stays unticked: the app cannot see either box.

**First bench session, 2026-12-06 (a radio reached through an SDR program,
over TCI).** Seen in the two programs' logs: the port-in-use message, the
launch, the configuration switch, the frequency and mode commands and a Reply
all worked. Every transmit was refused, as designed for a radio the app
cannot key over CAT, and nothing went on the air. What the design did not
foresee is what WSJT-X does next: it reports "Transceiver did not respond to
PTT On/Off quickly enough", reopens the rig, and under Fake It the radio is
left where the transmit shift put it, which WSJT-X then reads back as its
dial frequency (14.074 became 14.0745, then 14.07353). The panel's advice to
use VOX does not help a radio whose audio arrives over the network. Open:
whether the app should key such a radio for WSJT-X.

**Second bench session, 2026-12-07 (same radio).** The operator asked for
CAT and PTT through the app on this radio, which answers the question above:
R20. The logs showed the radio link itself healthy — WSJT-X connected,
polled twice a second and was answered, with its PTT on VOX and so never
asking for the key. Two things the log turned up became R19. One it could
not settle: after WSJT-X's start-up test set the radio 55 Hz up and back,
later connections skipped that test, which they do only when the frequency
answered does not end in a zero; the answers were not logged then and are
now. AetherSDR's rigctl port, refused the night before, was listening again.

**Third bench session, 2026-12-07 (same radio, the app on its TCI server,
WSJT-X through the app).** With WSJT-X's PTT method on CAT, Test PTT keyed
the radio through the app (`CmdTX` → keyed → `CmdRX` → unkeyed in the log, no
refusal), and the operator then made a contact from the decode list: "it
works. I made a qso from the wsjtx indow in qsoparty logger." That is R20
proven on the air on this radio, audio included. Two things WSJT-X does on
its own account looked like faults and are not: Test PTT is greyed unless
the PTT method is CAT, and Test CAT takes about five seconds a press with
this rig type and queues presses. His three asks from that session are
R23–R25; he tried the build with them the same morning — "works great" — and
asked for the branch to be merged. Still for the bench: quit while keyed, a contact logged into a
background tab, RUMlogNG single or double logging, FT8↔FT4, and the QMX and
direct-Flex keys.

**What the radio link is for — the operator, 2026-12-07:** "the whole idea is
that wsjtx doesn't take up another connection to the radio by connecting to
qsoparty logger as an intermetiate. for some radios (not flex/aethersdr) they
only allow one connection." And: "the idea is that qsoparty logger should
have a translator so that wsjtx connects to it over the dx commander suite
protocol, and then translates into whatever kind of radio commands for the
radio qsoparty logger is connected to." So *through this app* is the arrangement, not one
of two equals: the app holds the radio's one connection and WSJT-X is its
client. WSJT-X on its own radio connection stays supported for a radio that
takes a second one, and is no answer for one that does not. The README leads
with it accordingly, and a radio the app cannot key for WSJT-X is a gap to
close in that radio's driver, one radio per commit.

**Both listeners are loopback-only and accept bytes from any local process.**
The UDP listener and the radio-link TCP server bind 127.0.0.1. Any program
running on this Mac can send them heartbeats and contacts, or connect to the
radio link. The final review's verdict was that this is acceptable for
loopback-only listeners once the Commander parser's leading-garbage route
was closed (R13, built). A same-user process that wants to write rows into
the owning log could write the log file itself.

**On quitting with the radio keyed for WSJT-X,** the app unkeys and then
brings the link's radio down before it exits. Every radio that can be keyed
over CAT is a serial radio, and closing a serial port runs behind its queued
writes, so the unkey has been written to the port before the process can
exit. A test guards that every CAT-keyable radio stays serial.

A radio keyed by its driver's own program key (R20) is reached over the
network, where a close does not wait for what was written. There, a
disconnect made while the key is held waits up to 200 ms for the transport
to hand the unkey to the system before closing it; tests hold the order
(unkey, driver stop, wait, close) and that every such radio gets a transport
that can be waited on. *Not proven:* that AetherSDR acts on that unkey before
the connection closes — though its source ends a transmit held by a client
that disconnects (`onClientDisconnected` → `abortTciPtt`, read 2026-12-07),
and its page says a client that dies *without* closing leaves the radio keyed
until the connection times out. Also for the bench, into a dummy load.

*Not proven:* that those bytes leave the Mac. The port is opened
non-blocking, and the kernel's close of a non-blocking terminal discards
output still queued rather than waiting for it; nothing waits for the output
queue to empty before the close. The window is a few bytes written
milliseconds earlier, and it is narrower than before this work (there was no
quit handling at all), but it is open. It is the first item for the bench:
quit while keyed, into a dummy load. The candidate fix, if the bench shows the
radio left keyed, is a bounded wait for the port's output queue to empty
before the close (R16).

**Order on Disconnect and on quit.** Nothing reaches the radio before the
unkey, but the unkey is not the first thing sent: the highlight clears (up to
100 loopback datagrams to WSJT-X) go first. Recorded as a follow-up.

**Qt's wire formats for `bool` and `QColor`** (Open risks, above) are now read
from Qt's own `qdatastream.h`, banked in `docs/research/wsjtx/`.
