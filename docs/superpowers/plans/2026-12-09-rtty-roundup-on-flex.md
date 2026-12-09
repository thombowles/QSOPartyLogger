# RTTY for the Roundup on the direct Flex — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Decode, send and log RTTY inside the log window on a directly
connected FlexRadio, with the ARRL RTTY Roundup bundled, by 2 January 2027.

**Architecture:** A pure modem in `Sources/Core/RTTY/` (code table, tone
sender, limiterless ATC receiver run at several settings, call finder,
exchange reader). The Flex driver gains a receive-audio capability
(`dax_rx`); an `RTTYStore` feeds the modem and publishes lines and calls to a
pane above the entry row. Messages are rendered to a `VoiceAudio` clip and
sent down the existing DAX transmit stream.

**Tech Stack:** Swift 6, SwiftUI, Accelerate (vDSP), XCTest, XcodeGen.

**Spec:** `docs/superpowers/specs/2026-12-09-rtty-built-in-modem-design.md`
— read it first; this plan argues from it. `docs/CONSTITUTION.md` governs.

**This is plan 1 of several.** It covers the spec's commits 1–8, 10 and
12–15 plus the Roundup contest. TCI, the sound-card radios, the QMX, the
Elecraft text modem, WPX RTTY and NAQP RTTY each get their own plan after.

## Global Constraints

- 45.45 baud, 170 Hz shift, 1 start / 5 data / 1.5 stop bits sent; a stop of
  one bit or more accepted. Unshift-on-space on for receive and transmit.
- Flex: lower data mode (`DIGL`), mark 2125 Hz, space 2295 Hz, mark = dial −
  2125 Hz. Never the radio's `rtty` mode.
- No radio or maker name in executable code or operator text under
  `Sources/App` or `Sources/UI`; run Article 10's grep before every commit.
- Nothing keys on connect or because the pane opened. A receive stream keys
  nothing.
- No decoder code copied or ported from fldigi, MMTTY or cocoaModem.
- Every source the spec marks *re-read* or *bank* is fetched, read on the
  page, and saved under `docs/research/` with its fetch date in the task
  that first relies on it. A value not found on the page is not used.
- Schema changes are additive; one radio or one contest per commit; README
  (features, keyboard table, test count) in the same commit as behaviour.
- In this worktree: no heredocs, no `$(…)`, no multi-line `sed` in Bash; use
  Edit/Write and small script files. Run `xcodegen generate` after adding
  files.
- Tests: `set -o pipefail` on any piped `xcodebuild`; before a test run check
  `pgrep -x QSOPartyLogger` and, if the app is running, pass an alternate
  `PRODUCT_BUNDLE_IDENTIFIER` so the run does not close it. Trust the log's
  own summary lines.
- Never connect to the operator's radio, and never launch the app, without
  his word. Bench steps marked **(operator)** stop and ask.
- Commit messages end with
  `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`.

## Review Focus

1. **A stream of non-RTTY audio** (noise, CW, FT8, voice, silence, a hot
   carrier): prints nothing and finds no calls. → Task 4, Task 6.
2. **Malformed or foreign UDP packets on the DAX port** (short, wrong class,
   another stream's id, non-finite floats): dropped, never a trap. → Task 8.
3. **Message text with characters RTTY has no code for** (lower case, `@`,
   `é`, tabs, an empty message): upper-cased or dropped, never a trap, and an
   empty result keys nothing. → Task 2, Task 13.
4. **Mode or frequency changing mid-flight** (operator leaves RTTY, QSYs or
   disconnects while a message is sending or while receive is running): the
   message stops and the radio unkeys; the stream stops; no stale calls are
   offered. → Task 11, Task 13.
5. **A call heard that is this station's own, a dupe, or a look-alike of an
   exchange word** (`5NN`, `TU`, `K`, a state code): never the ghost call,
   never taken as a call. → Task 6, Task 14.

---

### Task 1: Constitution — Article 11 and 13 amended for RTTY

**Files:** Modify `docs/CONSTITUTION.md`, `CLAUDE.md` (non-negotiable 5).

- [ ] **Step 1:** In Article 11 add a section "RTTY: tones this app makes, or
  the radio's own modem" stating the three bullets of the spec's "The
  constitution", and a dated `> **Amended 2026-12-09.**` note quoting the
  operator ("Built-in modem"; "for kx2 and kx3 they send decoded text over
  cat…") and linking the spec.
- [ ] **Step 2:** In Article 13's table add rows for `ReceiveAudioCapable`
  (start/stop bytes, a parsed packet, a malformed packet, a refusal — over a
  mock transport) and `TextModemCapable` (reserved; defined in a later plan).
- [ ] **Step 3:** Update `CLAUDE.md` item 5 with one sentence on RTTY.
- [ ] **Step 4:** Commit: `Constitution: Article 11 and 13 amended for RTTY`.

### Task 2: Code table — `Baudot`

**Files:** Create `Sources/Core/RTTY/Baudot.swift`,
`Tests/Core/RTTY/BaudotTests.swift`, `docs/research/rtty_ustty_table.md`.

**Produces:**
```swift
enum Baudot {
    static let letters: UInt8, figures: UInt8          // shift codes
    static func encode(_ text: String, unshiftOnSpace: Bool = true) -> [UInt8]
    static func unsendable(in text: String) -> [Character]
    static func figuresTwin(of word: String) -> String?  // "TOO" → "599"
    static func lettersTwin(of word: String) -> String?  // "599" → "TOO"
    struct Decoder { var unshiftOnSpace = true
        mutating func decode(_ code: UInt8) -> Character?   // nil for shifts
        mutating func reset() }
}
```

- [ ] **Step 1:** Find and bank a primary US-TTY table (not Wikipedia) in
  `rtty_ustty_table.md` with URL and date. If none can be read, stop and
  report; do not type the table from memory.
- [ ] **Step 2:** Failing tests, values checked against the banked table:
  `encode("K5 5")` contains a figures shift before **each** `5` (unshift on
  space) and only one with `unshiftOnSpace: false`; round trip of
  `"CQ RU K5ZD K5ZD CQ"` and `"599 CA"` through `Decoder`;
  `figuresTwin(of: "TOO") == "599"`, `figuresTwin(of: "WPIR") == "2084"`;
  `encode("k5zd") == encode("K5ZD")`; `unsendable(in: "A@é\t") == ["@","é","\t"]`
  and `encode` drops them; `encode("") == []`; a decoder fed all 32 codes in
  both shifts never traps.
- [ ] **Step 3:** Run the tests; expect compile failure.
- [ ] **Step 4:** Implement.
- [ ] **Step 5:** Run; expect pass. `xcodegen generate`; commit
  `RTTY: the five-bit code table and unshift-on-space`.

### Task 3: Sender — `RTTYSender`

**Files:** Create `Sources/Core/RTTY/RTTYSender.swift`,
`Sources/Core/RTTY/RTTYTones.swift`, `Tests/Core/RTTY/RTTYSenderTests.swift`.

**Consumes:** `Baudot.encode`. **Produces:**
```swift
struct RTTYTones: Equatable, Sendable { var mark: Double; var space: Double
    static let lowerSideband = RTTYTones(mark: 2125, space: 2295) }
enum RTTYTiming { static let baud = 45.45; static let stopBits = 1.5 }
enum RTTYSender {
    static let leadIdles = 4                       // letters-shift characters
    static func framed(_ text: String) -> String   // "\r\n" + text + " "
    static func clip(for text: String, sampleRate: Double,
                     tones: RTTYTones = .lowerSideband) -> VoiceAudio
}
```

- [ ] **Step 1:** Failing tests: `framed("CQ") == "\r\nCQ "`; `clip` duration
  equals (lead idles + code count) × 7.5 bits ÷ 45.45 within one sample, at
  24 000 and 48 000 Hz; peak is ≤ 1 and constant-envelope (every sample's
  magnitude trace has no step — assert `abs(s[n+1]-s[n]) ≤ 2π·2295/rate`,
  i.e. phase-continuous); a mark-only stretch measured by zero crossings is
  2125 ± 2 Hz and a space stretch 2295 ± 2 Hz; `clip(for: "")` and a text of
  only unsendable characters are empty clips.
- [ ] **Step 2–4:** Run red, implement (phase accumulator; bit boundaries at
  exact fractional sample times, not rounded per bit), run green.
- [ ] **Step 5:** Commit `RTTY: the tone sender`.

### Task 4: Receiver, one setting, and the noise bench

**Files:** Bank `docs/research/w7ay_rtty_demodulators.md` (filters, ATC
formulas, read on the page). Create `Sources/Core/RTTY/RTTYReceiver.swift`,
`Sources/Core/RTTY/RTTYReceiverSettings.swift`,
`Tests/Core/RTTY/RTTYBench.swift` (test support),
`Tests/Core/RTTY/RTTYReceiverTests.swift`.

**Produces:**
```swift
struct RTTYCharacter: Equatable, Sendable {
    var character: Character; var confidence: Float   // 0…1
    var time: TimeInterval }                          // seconds of audio
struct RTTYReceiverSettings: Equatable, Sendable {    // parameters: builder's
    static let standard: RTTYReceiverSettings }
final class RTTYReceiver {
    init(sampleRate: Double, tones: RTTYTones = .lowerSideband,
         settings: RTTYReceiverSettings = .standard)
    func process(_ samples: [Float]) -> [RTTYCharacter]
    var offsetHz: Double { get }     // tracked tuning error, ±60 max
    var isSquelchOpen: Bool { get }
    func reset()
}
// Tests/Core/RTTY/RTTYBench.swift
enum RTTYBench {
    static let text: String          // ≥ 900 characters, calls and exchanges
    static func noise(_ a: VoiceAudio, snrDB: Double, seed: UInt64) -> VoiceAudio  // SNR in 3 kHz
    static func attenuate(_ a: VoiceAudio, tone: Double, byDB: Double) -> VoiceAudio
    static func errorRate(sent: String, received: String) -> Double  // edit distance ÷ sent.count
    static func decode(_ a: VoiceAudio, settings: RTTYReceiverSettings) -> String
}
```

- [ ] **Step 1:** Failing tests:
  - clean loopback of `RTTYBench.text` at 24 000 and 48 000 Hz decodes with
    error rate 0, fed in chunks of 1, 128 and 4096 samples (same output);
  - the signal shifted +40 Hz and −40 Hz still decodes with error rate 0 and
    `offsetHz` reads within 5 Hz of the shift;
  - 30 s each of seeded noise, silence, a steady 2125 Hz carrier, and a
    700 Hz keyed tone: zero characters out and `isSquelchOpen == false`;
  - `process([])`, NaN and ±inf samples do not trap;
  - noise bench: record the error rate at 3 kHz SNR of −6, −3, 0, +3, +6 dB.
    Assert it is within 1 dB of the non-coherent FSK curve
    (Pb = ½·exp(−Eb/2N0), character error from 7 bits) — compute the
    expected values in the test, not by hand;
  - mark tone attenuated 10 dB at the SNR giving ~2 % errors with ATC:
    optimal ATC must beat a fixed threshold by ≥ 4 dB-equivalent (assert the
    fixed-threshold error rate at that SNR is ≥ 5× higher).
- [ ] **Step 2:** Run red.
- [ ] **Step 3:** Implement per the spec's receiver steps 1–7 from the banked
  W7AY pages. 12 kHz internal rate via `AudioResampler`. Fixed-threshold mode
  exists as a setting only so the ATC test can compare.
- [ ] **Step 4:** Run green. Paste the measured table into the commit message.
- [ ] **Step 5:** Commit `RTTY: the receiver, with its noise bench`.

### Task 5: Fading channel, parallel settings, merge

**Files:** Bank `docs/research/itu_r_f520_2.md`. Create
`Sources/Core/RTTY/RTTYMultiReceiver.swift`; extend `RTTYBench` and
`RTTYReceiverSettings`; `Tests/Core/RTTY/RTTYMultiReceiverTests.swift`,
`Tests/Core/RTTY/RTTYFadingBenchTests.swift`.

**Produces:**
```swift
extension RTTYReceiverSettings { static let flutter, selective: RTTYReceiverSettings }
struct RTTYBurst: Identifiable, Equatable, Sendable {   // one transmission heard
    let id: UUID; var startedAt: TimeInterval
    var characters: [RTTYCharacter]; var isComplete: Bool
    var text: String { get }
    var alternates: [String] }                           // other settings' text
final class RTTYMultiReceiver {
    init(sampleRate: Double, tones: RTTYTones = .lowerSideband)
    func process(_ samples: [Float]) -> [RTTYBurst]      // bursts changed by this call
    var offsetHz: Double { get }; var isSquelchOpen: Bool { get }
    func spectrum(bins: Int) -> [Float]                  // around the tones, for the display
    func reset()
}
extension RTTYBench {
    enum Path { case good, moderate, poor }              // F.520 values, banked
    static func fade(_ a: VoiceAudio, path: Path, seed: UInt64) -> VoiceAudio
}
```

- [ ] **Step 1:** Failing tests: a burst ends (`isComplete`) after squelch
  closes for ≥ 1 s; two transmissions separated by 2 s of noise are two
  bursts; on every bench condition (noise at five SNRs × {none, good,
  moderate, poor}) the merged text's error rate ≤ the standard setting's
  + 0.5 percentage points; `spectrum(bins: 64)` of a clean signal peaks in
  the bins holding 2125 and 2295 Hz.
- [ ] **Step 2–4:** Run red; implement; run green. Then write the measured
  fading table to `docs/research/rtty_bench_2026-12.md` and pin each cell as
  a regression floor (measured + 20 % relative) in
  `RTTYFadingBenchTests`.
- [ ] **Step 5:** Commit `RTTY: settings in parallel, merged, with the fading
  bench`. **Report the table to the operator.** If noise-only is not within
  1 dB of theory, stop here and say so (spec, Open risk 1).

### Task 6: Call finder and exchange reader

**Files:** Create `Sources/Core/RTTY/RTTYCallFinder.swift`,
`Sources/Core/RTTY/RTTYExchangeReader.swift`, tests beside. Read
`Sources/Core/Contests/CTYTable.swift`, `Sources/Core/Engine/ContestEntryForm.swift`
and `Sources/Core/Digital/DecodeList.swift` (`isCall`) first.

**Produces:**
```swift
struct RTTYHeardCall: Equatable, Sendable {
    var call: String; var isListed: Bool; var heardAt: Date }
struct RTTYCallFinder {
    init(myCall: String, entity: @escaping @Sendable (String) -> Bool,     // prefix resolves
         isListed: @escaping @Sendable (String) -> Bool,                    // SCP ∪ history ∪ log ∪ spots
         listedCalls: @escaping @Sendable (String) -> [String],             // listed calls ≥ 4 chars inside a string
         cqWords: Set<String> = ["CQ", "DE", "TEST"])
    func calls(in burst: RTTYBurst, at date: Date) -> [RTTYHeardCall]
}
enum RTTYExchangeReader {
    /// Words heard after `call`, matched to the form's received elements.
    static func read(words: [String], form: ContestEntryForm) -> [String: String]  // element id → value
}
```
(If `ContestEntryForm`'s shape makes a different key type natural, use it and
state it in the commit; Task 14 consumes whatever this returns.)

- [ ] **Step 1:** Failing tests. Calls: `"CQ RU K5ZD K5ZD CQ"` → K5ZD;
  `"W1AW W1AW"` → W1AW (sent twice); `"QZ V N6RO N6RO"` → N6RO;
  a single unlisted call with no context → nothing; a single **listed** call
  space-delimited → found; `"K5ZO K5ZD"` with K5ZD listed → K5ZD only;
  garbage `"XQK5ZDPL"` with K5ZD listed → K5ZD; own call never returned;
  `"TU 599 CA CA"`, `"5NN 5NN"`, `"TX TX"`, `"K K"` → nothing; a call found
  only in `burst.alternates` is still returned; 10 000 random strings → no
  trap and fewer than 1 % yield a call with empty lists.
  Exchange: for a form wanting RST + state, `["599","CA","CA"]` →
  rst 599, state CA; `["TOO","CA"]` → rst 599; for RST + serial,
  `["599","WPIR"]` → serial 2084; words that fit nothing → empty.
- [ ] **Step 2–4:** Red, implement (four layers of the spec), green.
- [ ] **Step 5:** Commit `RTTY: calls recognised and the exchange read`.

### Task 7: Capability — `ReceiveAudioCapable` (no radio)

**Files:** Modify `Sources/Hardware/Voice/VoiceTransports.swift`; test in
`Tests/Hardware/RadioRegistryTests.swift`.

**Produces:**
```swift
enum ReceiveAudioEvent: Equatable, Sendable { case started, stopped, failed(String) }
protocol ReceiveAudioCapable: RadioDriver {
    var receiveSampleRate: Double { get }
    func startReceiveAudio()          // idempotent; keys nothing
    func stopReceiveAudio()
    var onReceiveAudio: (@Sendable ([Float]) -> Void)? { get set }   // mono
    var onReceiveAudioEvent: (@Sendable (ReceiveAudioEvent) -> Void)? { get set }
}
/// What the radio's reported frequency means while it is in the data mode
/// RTTY uses on it, for tones this app makes.
enum RTTYDialRelation: Equatable, Sendable {
    case markIsDial                    // the radio shows the mark
    case markBelowDial(hz: Int)        // lower sideband: mark = dial − hz
    case markAboveDial(hz: Int) }
protocol RTTYTonesCapable: RadioDriver {
    /// nil when the radio is not in the data mode RTTY uses on it.
    var rttyDialRelation: RTTYDialRelation? { get }
    var rttyTones: RTTYTones { get } }
```
- [ ] **Step 1:** Add the protocols with doc comments citing Article 11 as
  amended. No conformances. Build.
- [ ] **Step 2:** Commit `Radio: capabilities for receive audio and RTTY tones`.

### Task 8: Flex — receive audio over `dax_rx`

**Files:** Bank `docs/research/flexlib_dax_rx_excerpts.txt` (FlexLib's
`DAXRXAudioStream` and the VITA receive path: packet class, payload format,
rate, byte order, how the channel is chosen — with file and line numbers, as
`flexlib_3_2_37_dax_tx_excerpts.txt` does). Modify
`Sources/Hardware/Radio/FlexDAXPacketizer.swift`,
`Sources/Hardware/Radio/FlexRadioDriver.swift`; a listening UDP socket beside
`Sources/Hardware/Network/UDPSender.swift` behind a protocol the driver takes
by injection (as `makeUDPSender`); tests in
`Tests/Hardware/FlexDAXPacketizerTests.swift`,
`Tests/Hardware/FlexRadioDriverTests.swift`.

**Produces:** `FlexRadioDriver: ReceiveAudioCapable`;
`FlexDAXPacketizer.receivedSamples(from data: Data, streamID: UInt32) -> [Float]?`.

- [ ] **Step 1:** Bank the excerpts. If the receive format differs from the
  transmit one (e.g. a reduced-bandwidth integer class), the tests below use
  the banked values.
- [ ] **Step 2:** Failing tests: a packet built to the banked layout parses
  to its samples (stereo → mono by the banked rule); short packet, wrong
  OUI/class, another stream's id, NaN payload → `nil`/dropped, no trap;
  `startReceiveAudio()` over the mock transport sends, in order, `client
  udpport <p>` (once per session, shared with transmit), the slice's `dax=`
  only if it is 0, and `stream create type=dax_rx dax_channel=<n>`;
  `stopReceiveAudio()` sends `stream remove <id>` and restores a `dax=` it
  set; a refused create reports `.failed` with the radio's code; start twice
  sends once; nothing in the whole exchange contains `xmit`, `transmit set`
  or `tx=1`; a disconnect stops the stream.
- [ ] **Step 3–4:** Red, implement, green. Channel rule: use the slice's
  channel when non-zero; otherwise the lowest channel no stream status line
  shows in use (`sub dax all` is already sent).
- [ ] **Step 5:** README: Flex RTTY receive needs no DAX program. Commit
  `flex-6000: receive audio over dax_rx`.
- [ ] **Step 6 (operator):** Build a Release copy to `build/Release` and ask
  the operator to connect it and report `log show … category == "rtty"`:
  packets per second, the stream status line, channel chosen. Do not proceed
  to Task 11's on-air step until this is back; other tasks continue.

### Task 9: Flex — `RTTY` is the lower data mode; the mark relation

**Files:** `Sources/Hardware/Radio/FlexRadioDriver.swift`,
`Sources/Hardware/Radio/RadioState.swift`,
`Tests/Hardware/FlexRadioDriverTests.swift`.

**Produces:** `RadioState.dataSideband: DataSideband?` (`.upper`/`.lower`,
nil outside a data mode; additive, default nil); `FlexRadioDriver:
RTTYTonesCapable` returning `.markBelowDial(hz: 2125)` only in `DIGL`.

- [ ] **Step 1:** Failing tests: `setMode(rawMode: "RTTY")` emits the slice
  command for `DIGL`; `"DIGI"` still emits `DIGU`; status `mode=DIGL` →
  `rawMode "RTTY"`, `dataSideband .lower`; `mode=DIGU` → `"RTTY"`, `.upper`
  (logging unchanged); `rttyDialRelation` is nil in DIGU, CW and USB.
- [ ] **Step 2–4:** Red, implement, green. Grep the app for callers that
  relied on `RTTY` → upper (the WSJT-X link, `CommanderProtocol`); they send
  `DIGI`/`DATA-U` — confirm with their tests still green.
- [ ] **Step 5:** README mode table. Commit `flex-6000: RTTY is the lower
  data mode, and the dial's relation to the mark`.

### Task 10: ARRL RTTY Roundup

Independent of Tasks 2–9; do it early. Follow `docs/research/gen_arrl10m.py`,
`arrl10m_rules.md` and the tests the ARRL contests have, exactly.

**Files:** `docs/research/arrlrtty_rules_2027.txt` (page text, dated),
`arrlrtty_rules.md` (each rule quoted with its mapping),
`gen_arrlrtty.py`, `Resources/Contests/arrlrtty.json`, tests and golden
fixtures as for `arrl10m`, README, `docs/PROVENANCE.md`.

- [ ] **Step 1:** Fetch and bank the sponsor's rules. Tabulate, in the
  sponsor's words: exchange per side, multipliers and whether counted once
  or per band, points, operating time, categories, Cabrillo name, dates.
- [ ] **Step 2:** If a rule has no schema key, add the key additively in its
  own commit with no contest in it, with a test that every existing contest
  scores identically (golden corpus unchanged).
- [ ] **Step 3:** Generator, contest file, per-contest test floor, export
  fixtures. Run the generator pipeline in its order (`gen_callhistory`,
  `gen_caveats` after).
- [ ] **Step 4:** Commit `arrlrtty: the ARRL RTTY Roundup`.

### Task 11: `RTTYStore`, the mark conversion, the pane — receive only

**Files:** Create `Sources/App/RTTYStore.swift`,
`Sources/UI/RTTYPane.swift`; modify `Sources/App/RadioController.swift`,
`Sources/UI/MainView.swift` (through one opaque seam — do not add inline to
`leftPane`); tests `Tests/App/RTTYStoreTests.swift`,
`Tests/App/RadioControllerRTTYTests.swift`, `Tests/UI/RTTYPaneTests.swift`.

**Produces:**
```swift
@MainActor @Observable final class RTTYStore {
    enum Status: Equatable { case hidden, receiving, notReady(String) }
    private(set) var status: Status
    private(set) var lines: [RTTYLine]          // ≤ 2000; own sends included
    private(set) var heard: [RTTYHeardCall]     // ≤ 10, newest first, no dupes of a call
    private(set) var spectrum: [Float]; private(set) var offsetHz: Double
    var isOnTune: Bool { get }                  // |offsetHz| ≤ 10 and squelch open
    func update(showing: Bool, radio: (any ReceiveAudioCapable)?, reason: String?)
    func noteSent(_ text: String, at: Date)
    func setTransmitting(_ on: Bool)            // pauses decoding and call grabbing
    func clearHeard()                           // on QSY beyond tolerance, on log
}
struct RTTYLine: Identifiable, Equatable { let id: UUID; var time: Date
    var characters: [RTTYCharacter]; var isOwn: Bool }
extension RadioController {
    var rttyPaneShows: Bool { get }             // digitalRawMode == "RTTY", relation non-nil, link down
    static func markHz(dialHz: Int, relation: RTTYDialRelation) -> Int
    static func dialHz(markHz: Int, relation: RTTYDialRelation) -> Int
}
```
- [ ] **Step 1:** Failing tests: `markHz`/`dialHz` round-trip for the three
  relations (14 087 125 dial, lower 2125 → 14 085 000 mark);
  `radioState.frequencyHz` as published to the UI, the log and spots is the
  mark while `rttyPaneShows`, and `setFrequency(kHz:)` sends dial = mark +
  2125; unchanged otherwise. `rttyPaneShows` false in DIGU, with the WSJT-X
  link up, with digital mode FT8. Store: samples of a synthesized
  `"CQ RU K5ZD K5ZD CQ"` fed through a fake `ReceiveAudioCapable` produce one
  line and K5ZD in `heard`; while `setTransmitting(true)` nothing is added;
  a failed stream → `.notReady` with the driver's words; leaving RTTY or a
  disconnect stops the stream and clears `heard`; `lines` caps at 2000.
  Pane: `NSHostingController.sizeThatFits(in: .zero)` keeps the window's
  560 × 360 floor with the pane showing.
- [ ] **Step 2–4:** Red, implement, green. Decoding runs off the main actor;
  trace to the unified log, category `rtty`, at notice level. Pane: text
  with dimming below confidence 0.5 (constant, builder may tune), own lines
  with `›`, calls coloured by the band map's `SpotStatus` colours, the
  spectrum with two markers, the badge, the not-ready reason.
- [ ] **Step 5:** README: the RTTY section, what to set on the radio. Run the
  whole suite; report the count. Commit `RTTY: the receive pane`.
- [ ] **Step 6 (operator):** Build to `build/Release`; ask the operator to
  try it on any RTTY signal and in the Weekly RTTY Test. **First build.**

### Task 12: RTTY message set and editor tab

**Files:** the message model (find where `ContestLog.messages` is defined),
`Sources/App/MessageMemory.swift`, `Sources/UI/MessagesEditor.swift`, each
contest/party default only via a fallback — no party JSON edited; bank
`docs/research/rtty_message_practice.md` (W0YK decks, re-read).

- [ ] **Step 1:** Failing tests: a log file written before this change
  decodes and re-encodes byte-identically apart from the new optional key;
  a new log's RTTY Run/S&P defaults, expanded for the Roundup, read
  `CQ RU <call> <call> CQ`, `<his> 599 <exch> <exch>`, `<his> TU <call> CQ`,
  `<call> <call>` (exact strings from the banked practice — fix them in the
  test from that file); `MessageMemory` round-trips the RTTY set per contest.
- [ ] **Step 2–4:** Red, implement (additive optional field; editor third
  tab "RTTY"; unsendable characters listed under the field via
  `Baudot.unsendable`), green.
- [ ] **Step 5:** README; commit `Messages: an RTTY set per contest`.

### Task 13: Send

**Files:** `Sources/App/EntryFlow.swift`, `Sources/UI/MainView.swift`
(`transmit`, `sent`, the repeat loop), `Sources/App/RadioController.swift`,
`Sources/App/AppSettings.swift`, `Sources/UI/MessagesEditor.swift`; tests in
`Tests/App/EntryFlowTests.swift`, `Tests/App/RadioControllerRTTYTests.swift`.

**Produces:** `EntryFlow.Transmission.rtty(text: String)`;
`RadioController.sendRTTY(_ text: String, settings: AppSettings)`;
`AppSettings.rttyLevel: Double` (default 0.25); `RadioController.rttyStatus`
(ready / not ready with reason, independent of `voicePathStatus`).

- [ ] **Step 1:** Failing tests (the "inert" ones are red today — an F-key in
  a digital mode currently returns `.cw`): in RTTY with a ready path,
  `transmission(at:)` is `.rtty` with the RTTY set's expanded text; with
  digital mode FT8, FT4 or PSK31 it is `.silent`; `esmDrivesReturn` is true
  in RTTY when ready; `sendRTTY` hands the stream a clip equal to
  `RTTYSender.clip(for: RTTYSender.framed(text), …)` resampled to
  `transmitSampleRate` and scaled by `rttyLevel`, and calls
  `store.noteSent`; a second `sendRTTY` during the first is queued and
  starts on `.finished`; `abortTransmission` stops the clip and empties the
  queue; leaving RTTY, a QSY command or a disconnect mid-message stops it;
  text that encodes to nothing keys nothing; `rttyStatus` is ready with no
  phone output device chosen; repeat CQ times its gap from the real
  `.finished`; nothing goes through `sendCW`.
- [ ] **Step 2–4:** Red, implement, green. "Send a test" button in the RTTY
  tab sends `RYRYRYRY` + own call.
- [ ] **Step 5:** README (features, keyboard table, level advice). Whole
  suite. Commit `RTTY: F-keys, Enter and repeat CQ send`.
- [ ] **Step 6 (operator):** Build; ask the operator to send the test into a
  dummy load and confirm on a second receiver or decoder that it prints
  (spec, Open risks 4). **Second build.**

### Task 14: Calls heard keys, ghost call, click, offered exchange

**Files:** `Sources/App/EntryState.swift`, `Sources/App/EntryFlow.swift`,
`Sources/UI/RTTYPane.swift`, `Sources/UI/EntryBar.swift`,
`Sources/UI/MainView.swift`, `Sources/App/RTTYStore.swift`; tests beside.

- [ ] **Step 1:** Failing tests: with the pane showing, `⇧⌘↓`/`⇧⌘↑` move
  `store.selectedCall` and `⇧⌘Return` fills the call field; with the pane
  hidden the same keys still drive the WSJT-X list; lines do not advance in
  the view model while a call is selected and appear on release; the ghost
  (`callFrame`) is the best heard call — new multiplier, then new station,
  newest first; never a dupe, never own call; a heard call ≤ 30 s old
  outranks a spot under the VFO, an older one does not; Space and Enter
  under ESM take it exactly as a spot's ghost; nothing writes `entry.call`
  by itself; with a call in the field, the next burst's words fill the
  received fields as *offered* via `RTTYExchangeReader`, typing in a field
  replaces the offer, logging accepts it; a click on a call equals
  `⇧⌘Return`; a click on a word offers it to the field it fits; logging a
  call removes it from `heard`; the Align key (pick one free in the README
  table) calls `setFrequency` with mark + `store.offsetHz` rounded to 1 Hz
  when the squelch is open and does nothing when it is closed or a message
  is sending.
- [ ] **Step 2–4:** Red, implement, green. The ghost: make a `Spot` from the
  heard call (source marked as heard) or widen `callFrame` — whichever
  leaves `EntryBar`'s existing ghost tests untouched.
- [ ] **Step 5:** README, keyboard table, shortcut hints (`⌘/`). Whole suite;
  Article 10 grep. Commit `RTTY: calls heard, the ghost call and the offered
  exchange`.

---

## After this plan

Report to the operator: the bench table, the test count, what was and was
not tried on the air, and the open risks still open. Then, each its own
plan: TCI; sound-card receive with the K3/K3S app decoder; QMX; the Elecraft
text modem (K3 driver, then KX driver); CQ WPX RTTY; NAQP RTTY; bit-level
repeat combining.
