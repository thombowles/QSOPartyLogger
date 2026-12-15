# RTTY stage 2 — TCI, and hardening before the Roundup — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The built-in RTTY modem works through a TCI server (receive, mark frequency, send), and two faults left open on the path the Roundup will use are closed.

**Architecture:** `TCIRadioDriver` gains the two capabilities the Flex driver already has — `ReceiveAudioCapable` and `RTTYTonesCapable` — so `RTTYStore` and `RadioController` need no radio-specific change. Before that, two radio-free changes: every transmit-audio event names the play it belongs to, and the call finder accepts three-character prefixes.

**Tech Stack:** Swift 6, macOS 15, XCTest, XcodeGen. No new dependency.

**Spec:** `docs/superpowers/specs/2026-12-09-rtty-built-in-modem-design.md` — "Receive audio" (TCI bullet), "The mark frequency" (Flex and TCI bullet), "Commits, in order" steps 9 and 11, "Open risks" 5 and 6. Deferred items: the list in that design's amendments and in the stage 1 review (per-play token; 3DA0-style prefixes).

## Global Constraints

- `docs/CONSTITUTION.md` governs. Article 1: every TCI command, stream field and server behaviour cites a banked source with a fetch date (`docs/research/tci_protocol_2_1.txt`, `docs/research/tci_sources.md`), or the claim is written `verified: partial` with the open question named. Nothing from memory.
- Article 6: one radio per commit. A `tci:` commit touches only `Sources/Hardware/Radio/TCI*.swift`, its tests, docs and README. Radio-free commits are prefixed `RTTY:`.
- Article 8: README (features, keyboard table where it changes, test count) and `docs/PROVENANCE.md` change in the same commit as the behaviour.
- Article 10: nothing in `Sources/App` or `Sources/UI` names a radio or branches on one. Before each commit: `grep -rn -i "tci\|flex\|aether" Sources/App Sources/UI` shows no new line.
- Article 11: a receive stream keys nothing; nothing starts on connect — no `audio_start`, no `trx`, until the pane shows or an F-key asks.
- Tones: mark 2125 Hz, space 2295 Hz, 45.45 baud, 170 Hz shift, lower sideband (`RTTYTones.lowerSideband`). Mark = dial − 2125 Hz in `DIGL`.
- TCI audio: 48 000 Hz, float32, header little-endian, 16 × UInt32 (`TCIAudioFrame`).
- Tests run only under `PRODUCT_BUNDLE_IDENTIFIER=org.b5n.QSOPartyLogger.rttystage2` with `-derivedDataPath build/DerivedData` inside this worktree, `set -o pipefail`, and only after the controller says the operator has allowed a run. Never while another `xcodebuild` is running. Read the built host's `CFBundleIdentifier` back before `test-without-building`.
- No heredocs, `$(…)` or multi-line `sed` in Bash; `git add` by path; `xcodegen generate` after adding a file.
- A regression test is shown red first (revert the fix, see the real symptom, restore).
- Commit messages end with `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`.

## Review Focus

1. **A message ends while receive audio is wanted.** Today the unkey sends `audio_stop`. The pane must keep decoding after every message — task 3 tests it.
2. **The operator moves focus to another receiver while the pane shows.** Audio must follow the followed receiver, and frames for another receiver must not be decoded — task 3.
3. **The server sends receive audio in a layout the app cannot use** (not 48 kHz, not float32, zero or odd length). The operator gets words, not noise in the decoder — task 3.
4. **The radio is put in the server's `rtty` mode by hand** (a Flex behind AetherSDR). The app must not state a mark relation it has no source for — task 4.
5. **A late `.stopped` from the message before** arrives after the next message started (repeat CQ, a queued F-key). It must not end the new one — task 2.

---

### Task 1: The call finder accepts a three-character prefix

**Files:**
- Modify: `Sources/Core/RTTY/RTTYCallFinder.swift` (`baseCallPattern`, the doc comment above `isShapedCall`)
- Test: `Tests/Core/RTTY/RTTYCallFinderTests.swift`
- Modify: `README.md` (test count)

**Interfaces:**
- Consumes: nothing new.
- Produces: no API change.

- [ ] **Step 1: Failing tests.** `testADigitAndTwoLettersIsAPrefix`: a burst `"CQ RU 3DA0RU 3DA0RU CQ"` with an entity check that accepts `3DA` yields `3DA0RU`. `testAThreeCharacterPrefixStillNeedsAnEntity`: the same burst with an entity check that refuses everything yields nothing. `testAReportAndStateAreNotACall`: `"599TX"`, `"5NN001"`, `"599 0123"` yield nothing with an entity check that accepts everything.
- [ ] **Step 2: Run them; the first fails with no call found.**
- [ ] **Step 3:** widen the prefix alternative to also take one digit followed by two letters (`[0-9][A-Z]{2}`), nothing else. The entity check stays the gate.
- [ ] **Step 4: Run `RTTYCallFinderTests` and `RTTYCallsHeardTests`; all pass.**
- [ ] **Step 5: Commit** `RTTY: a call with a digit-and-two-letter prefix is heard`.

### Task 2: Every transmit-audio event names its play

**Files:**
- Modify: `Sources/Hardware/Voice/VoiceTransports.swift` (`AudioStreamTransmitCapable`)
- Modify: `Sources/Hardware/Radio/FlexRadioDriver.swift`, `Sources/Hardware/Radio/TCIRadioDriver.swift` (mechanical: carry the number)
- Modify: `Sources/App/RadioController.swift` (`playRecording`, `sendRTTY`'s start, `recordingDidReport`)
- Test: `Tests/App/RadioControllerRTTYSendTests.swift`, the fakes that conform to the protocol, `Tests/Hardware/FlexRadioDriverTests.swift`, `Tests/Hardware/TCIRadioDriverTests.swift`

This is a structural commit (Article 4): the protocol's shape changes, both conformers change mechanically in the same commit, and no radio's behaviour on the wire changes — the driver test suites' transcripts must be byte-identical before and after.

**Interfaces:**
- Produces, replacing the old pair:
  - `func transmitAudio(_ audio: VoiceAudio, play: Int)` — `play` is the caller's number for this message.
  - `var onTransmitAudioEvent: (@Sendable (_ play: Int, TransmitAudioEvent) -> Void)? { get set }` — every event carries the number given to the play it is about, including a `.stopped` for the play a new call displaced and a `.failed` raised inside `transmitAudio` itself.
  - `stopTransmitAudio()` unchanged; its `.stopped` carries the stopped play's number.
- `RadioController` issues the numbers (one counter for recordings and RTTY) and drops an event whose number is not the play in flight, logging one line (`voice` category).

- [ ] **Step 1: Failing test** `testALateStopFromTheMessageBeforeDoesNotEndTheNext` in `RadioControllerRTTYSendTests`: send message A; send B so that B is on the air; deliver `(A's number, .stopped)`; assert B is still sending and a queued message is not dropped. With today's code (event with no number) B ends.
- [ ] **Step 2: See it fail for that reason.**
- [ ] **Step 3: Change the protocol, the two drivers, the fakes and the controller.** Drivers store the number on their play record and pass it out with each event; no command, timer or packet changes.
- [ ] **Step 4:** the new test passes; add `testAPlayDisplacedByANewOneReportsItsOwnNumber` to each driver's tests (start play 1, start play 2: the `.stopped` carries 1). Full `FlexRadioDriverTests`, `TCIRadioDriverTests`, `RadioController*Tests` pass.
- [ ] **Step 5: Commit** `RTTY: a transmit-audio event names the message it belongs to` (README test count; design doc's deferred list marks this done).

### Task 3: TCI — receive audio

**Files:**
- Modify: `Sources/Hardware/Radio/TCIRadioDriver.swift` (conform to `ReceiveAudioCapable`), `Sources/Hardware/Radio/TCIAudioFrame.swift` (read an `RX_AUDIO_STREAM` block)
- Test: `Tests/Hardware/TCIRadioDriverTests.swift`, `Tests/Hardware/TCIAudioFrameTests.swift`
- Modify: `docs/research/tci_sources.md`, `docs/PROVENANCE.md`, `README.md`

**Interfaces:**
- Consumes: `ReceiveAudioCapable`, `ReceiveAudioEvent` (`VoiceTransports.swift`); `TCIAudioFrame.parseHeader`, `StreamType.rxAudio`.
- Produces: `TCIAudioFrame.rxMono(_ data: Data, header: Header) -> [Float]?` — nil unless 48 000 Hz, float32, 1 or 2 channels, `0 < length ≤ maxLength`, `length % channels == 0` and the payload holds `length` samples; for two channels the first of each pair. `TCIRadioDriver.receiveSampleRate == 48_000`.

Before code: read section 3.4 and 4.3 of `docs/research/tci_protocol_2_1.txt` and bank in `tci_sources.md` (with section numbers, today's date) what the document says of `RX_AUDIO_STREAM`, of what `AUDIO_START`/`AUDIO_STOP` start and stop, and of the channel layout in `DIGL`/`DIGU`. What the document does not say (whether a two-channel stream in a digital mode is I/Q) is written as an open question, and the first-channel choice as `verified: partial`.

Behaviour, each with a test against the fake transport the existing TCI tests use:

- [ ] `testNothingIsAskedForOnConnect` — after `ready`, no `audio_start` has been written.
- [ ] `testStartingReceiveAsksForAudioOnTheFollowedReceiver` — writes `audio_samplerate:48000;` then `audio_start:<followed>;`; a second `startReceiveAudio()` writes nothing.
- [ ] `testReceiveFramesAreDelivered` — an `RX_AUDIO_STREAM` block for the followed receiver reaches `onReceiveAudio` as mono; the first one raises `.started` once.
- [ ] `testFramesForAnotherReceiverAreDropped`.
- [ ] `testAnUnusableFrameFailsWithWords` — 44 100 Hz (and a non-float format) raises `.failed` naming the rate and format, once, and delivers nothing.
- [ ] `testAMessageEndingKeepsReceiveAudio` — receive on; a play runs to its end: no `audio_stop` is written, and frames still deliver. And `testAMessageWithNoReceiveStillStopsAudio` — the present behaviour, unchanged.
- [ ] `testStoppingReceiveDuringAMessageLeavesTheMessage` — `stopReceiveAudio()` mid-play writes no `audio_stop` until the play ends.
- [ ] `testFocusMovingMovesTheAudio` — `active_slice` to another receiver while receiving: `audio_stop:<old>;` then `audio_start:<new>;` (not while a play holds the old receiver keyed — then after it).
- [ ] `testTheServerClosingStopsReceive` — `.failed` with the reason, and a later `startReceiveAudio()` on a down link reports `.failed("Not connected to the TCI server.")`.
- [ ] `testStoppingReceiveStopsAudio` — writes `audio_stop:<n>;`, raises `.stopped`; stopping when not started does neither.
- [ ] Transmit requests (`TX_CHRONO`) are still answered exactly as before while receive runs — rerun the existing play tests with receive on (`testAPlayWithReceiveOnIsAnsweredTheSame`).
- [ ] Run the TCI suites; Article 10 grep; commit `tci: receive audio for the built-in RTTY modem`.

### Task 4: TCI — `RTTY` is the lower data mode, and the mark

**Files:**
- Modify: `Sources/Hardware/Radio/TCIProtocol.swift` (`tciName(forAppMode:)`, `appRawMode`), `Sources/Hardware/Radio/TCIRadioDriver.swift` (conform to `RTTYTonesCapable`)
- Test: `Tests/Hardware/TCIProtocolTests.swift`, `Tests/Hardware/TCIRadioDriverTests.swift`
- Modify: `docs/research/tci_sources.md`, `docs/PROVENANCE.md`, `README.md`, the design doc ("The mark frequency": TCI done; risk 6 answered for TCI)

**Interfaces:**
- Consumes: `RTTYTonesCapable`, `RTTYDialRelation`, `RTTYTones.lowerSideband`. Follow the shape of the Flex commit `011004e` for how the driver remembers the server's own mode name beside the app's raw mode.
- Produces:
  - app mode `RTTY` → `digl`; `DIGI` → `digu` (unchanged). If the server's list lacks `digl`, `RTTY` sends nothing, as for any mode not offered.
  - followed receiver reported `digl` → `rttyDialRelation == .markBelowDial(hz: 2125)`, `rttyTones == .lowerSideband`.
  - reported `digu` → relation nil, no reason (it is FT8's mode).
  - reported `rtty` → relation nil and `rttyUnreadyReason == "Over TCI this app's RTTY uses the lower data mode. Type RTTY in the call field to select it."`
  - any other mode → nil, nil.
  - The linked-program path: confirm from `Sources/App/DigitalLink*.swift` and its tests that WSJT-X's mode requests still reach `digu`; a test pins it (`testTheLinkedProgramsDataModeIsStillUpper`).

Before code: read what the banked document says of `DIGL_OFFSET`/`DIGU_OFFSET` (section number into `tci_sources.md`). If the document says a non-zero `digl_offset` moves the reported `vfo` relative to the suppressed carrier, the driver reads `digl_offset` and withholds the relation with a reason naming the setting when it is not 0; if the document does not settle it, bank that as an open question and state the relation only for an offset of 0 or never reported — say which in the commit and the README.

- [ ] Tests first for each line under "Produces", plus `testTheRelationFollowsTheFollowedReceiver` (focus moves from a `digl` receiver to a `usb` one: relation goes nil) — red, then green.
- [ ] README, in the RTTY section: over TCI the pane shows in `DIGL`; typing `RTTY` selects it; the frequency shown is the mark, 2125 Hz below the dial; through AetherSDR on a Flex the DAX Audio **TX stream** toggle must read **Selected** for TCI (banked, `tci_sources.md`), the opposite of the direct connection; transmit audio there passes through the microphone chain, so processing must be off — **not yet tried on the air**.
- [ ] Run the TCI suites and `RadioControllerRTTY*Tests`; Article 10 grep; commit `tci: RTTY is the lower data mode, and the frequency shown is the mark`.

### Task 5: Whole suite, and the record

- [ ] With the operator's leave: `xcodegen generate`, `build-for-testing` under the alternate identifier, identifier read back, `test-without-building` for the whole suite. Record `Executed N tests … 0 failures` in the report; README's count equals N.
- [ ] Delete `build/DerivedData`.
- [ ] Design doc: a dated note under "Commits, in order" — steps 9 and 11 done, what is still unproven on the air (risk 5; first-channel choice; tone sense through the server).
