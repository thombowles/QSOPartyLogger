# RTTY stage 3 — sound card, K3/K3S, QMX, and the Elecraft radios' own modem — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** RTTY works on the radios that hand the app no audio stream of their own: the built-in modem hears a K3/K3S and a QMX through a sound card the operator picks and sends its tones the way a phone recording goes; and the K3, K3S, KX3 and KX2 can instead use their own modem over CAT, feeding the same pane — chosen by the operator, never fallen back to.

**Architecture:** Receive audio stops being something only a driver can supply: `ReceiveAudioSource` is split out of `ReceiveAudioCapable`, and a CoreAudio capture in `Sources/Hardware/Voice/` conforms to it, so the sound card stays app-side and no driver learns about audio devices (Article 10). `RTTYStore` takes one `Source` value — audio with its tones, later text — instead of a driver. `RadioController.sendRTTY` gains a second road for tones (the `VoicePlaying` sound-card player keyed through `TransmitControlCapable`) and a third for text (`TextModemCapable`), all three reporting the same `TransmitAudioEvent`s under the same play numbers, so the queue, Esc, repeat CQ and the pane's pause are untouched. Each radio then states facts in its own commit.

**Tech Stack:** Swift 6, macOS 15, XCTest, XcodeGen, AVFAudio/CoreAudio (already linked). No new dependency.

**Spec:** `docs/superpowers/specs/2026-12-09-rtty-built-in-modem-design.md` — "Receive audio" (Sound card bullet), "Transmit" (last-but-one bullet: sound-card radios share the output device, not the level), "The mark frequency" (Elecraft and QMX bullets), "The Elecraft radios' own modem (after the Roundup)", "Commits, in order" (last paragraph), "Open risks" 9 and 10, "Left to the builder" (poll rate for `TB`).

## Order of execution (amended 2026-12-17, operator: "do K3 last")

The operator will bench all three — a KX2 (Digirig with the KX2 cable set), a
QMX, and a K3 (USB-C to DB9 for CAT, audio wiring still to be worked out with
him) — and wants the K3 last. Tasks are therefore run in this order, numbers
unchanged: **1, 2, 3, 4, 5** (radio-free and the sound card), **7** (QMX),
**8, 9, 10, 11** (the text modem, radio-free and the shared Elecraft wire),
**13** (KX3 / KX2 — the radio's own modem), then **6** (K3 / K3S with the
app's modem) and **12** (K3 / K3S — the radio's own modem). Task 13 was
written to follow Task 12: whatever Task 12 was to add to code the two
Elecraft drivers share is built in Task 11 or Task 13 instead, and Task 12
then consumes it. The K3's default path (question 4 below) is not decided
until Task 12. Working out each radio's cabling with the operator, from the
maker's manuals, is part of that radio's bench gate.

## Global Constraints

- `docs/CONSTITUTION.md` governs. Article 1: every CAT byte, mode digit and statement about what a radio's displayed frequency means cites a banked source with revision and fetch date, or is written `verified: partial` with the open question named. Nothing from memory. Banked today: `docs/research/k3_programmers_reference_g5.txt` (Rev. G5, fetched 2026-08-09), `docs/research/k3_owners_d10_voice_excerpts.txt` (voice and LINE IN only), `docs/research/kx2_owners_b2_excerpts.txt`, `docs/research/kx3_owners_c5_excerpts.txt`, `docs/research/qmx_cat_1_04_004.txt` (full), `docs/research/qmx_operation_1_04_004_excerpts.txt` (five passages only). Anything else is "to bank before code".
- Articles 4 and 10: a protocol or app-layer change is its own commit with no radio in it, prefixed `RTTY:`. Article 9: one radio per commit, prefixed with the registry id — `elecraft-k3:`, `elecraft-kx:`, `qrplabs-qmx:`. Code shared by the two Elecraft drivers (`ElecraftSession`, `ElecraftProtocol`) changes in its own commit, prefixed `elecraft:`, with both drivers' test transcripts byte-identical before and after.
- Article 6: README (features, wiring, keyboard table where it changes, the test count on the "**N unit tests**" line — 5161 today) and `docs/PROVENANCE.md` change in the same commit as the behaviour.
- Article 10: nothing in `Sources/App` or `Sources/UI` names a radio, a mode letter of one maker, or a device. Before each commit the constitution's grep returns no new line: `grep -rniE "k3|kx3|kx2|flex|icom|yaesu|kenwood|elecraft|ci-v|aether|expertsdr|sunsdr|\btci\b" Sources/App Sources/UI | grep -vE ':[0-9]+: *(//|\*)' | grep -vE ':[0-9]+: *case [A-Za-z]+ = "'`. Add `qmx|afsk|fsk d` to the pattern by eye for this stage.
- Article 11: never key on connect — no `TX;`, no `KY`, no tone, until an F-key, Return under ESM, repeat CQ or the editor's test button asks. A receive capture and a `TB;` poll key nothing. RTTY paths are chosen, never fallen back to: a path that is not ready leaves the keys inert with the reason.
- Tones, verbatim: 45.45 baud, 170 Hz shift, mark 2125 Hz / space 2295 Hz, lower sideband (`RTTYTones.lowerSideband`, `RTTYTiming.baud`).
- Running tests. First `pgrep -fl xcodebuild` and `pgrep -fl QSOPartyLogger`: if either shows a process, stop and tell the controller. Never two `xcodebuild`s at once. `set -o pipefail`. `xcodegen generate` after adding a file. Then `xcodebuild build-for-testing -project QSOPartyLogger.xcodeproj -scheme QSOPartyLogger -destination 'platform=macOS' -derivedDataPath build/DerivedData PRODUCT_BUNDLE_IDENTIFIER=org.b5n.QSOPartyLogger.rttystage3`; read the built host's `CFBundleIdentifier` back (`/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' build/DerivedData/Build/Products/Debug/QSOPartyLogger.app/Contents/Info.plist`) and continue only if it is `org.b5n.QSOPartyLogger.rttystage3`; then `xcodebuild test-without-building` with the same arguments and `-only-testing:QSOPartyLoggerTests/<Class>` for the classes the task names. Targeted classes only — the controller runs the whole suite (Task 14).
- Never launch the GUI app. Never open a serial port or an audio device outside the tests' fakes (`MockSerialTransport`, `FakeInput`, `FakePlayer`). Never connect to the operator's radio without his word.
- No heredocs, `$(…)` or multi-line `sed` in Bash; `git add` by path.
- A regression test is shown red first.
- Commit messages end with `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`.

## Review Focus

1. **The sound device goes away mid-contest** (a USB codec unplugged, a hub reset) and comes back. The pane must say so in words, and audio must return without reconnecting the radio — Tasks 3 and 4.
2. **The radio is not where the app thinks it is.** A K3 left in FSK D or DATA REV while the app's tones are chosen ignores `TX;` (G5: "Applies to all modes except direct data"), so the app would play a message into a radio in receive; and a `K31;` lost at connect makes `IF`'s sub-mode digit read 0 for ever. The driver must withhold the relation, so the keys are inert with the reason — Task 6.
3. **FT8 after RTTY.** Once typing `RTTY` selects a data sub-mode, the linked program's `DIGI` must select its own again, or WSJT-X transmits in the RTTY sub-mode — Task 6.
4. **The radio leaves its modem's mode while text is still queued** (the operator taps MODE during a long message). A `KY` packet handed over then is CW from the radio's keyer, on a radio the app keys only on a control line (Article 11). Every packet is gated on the mode last reported — Tasks 12 and 13.
5. **A modem message that never ends, or is stopped with text still in the radio's buffer.** The app must not sit "sending" for ever, must not report an end while the radio is keyed, and Esc must drop what is queued here and send the radio's own terminate — Task 12.

---

### Task 1: The constitution says what stage 3 builds

**Files:**
- Modify: `docs/CONSTITUTION.md` (Article 11 "RTTY", Article 13 table and its direct-keying paragraph; a dated amendment note)

**Interfaces:** none. Docs only, in its own commit (the stage 1 precedent: design commit 1).

- [ ] Article 11, "RTTY": add that a radio with no audio stream of its own is heard through a sound-card input the operator picks; that capture belongs to the app, not to a driver, opens only while the RTTY pane shows, keys nothing, and never defaults to a device (the Mac's microphone is never the radio).
- [ ] Article 13: replace the reserved `TextModemCapable` row with its floor — the exact bytes to enter the mode, to send (packet size and pacing), to read text, to stop; a received-text response holding a semicolon; a truncated one; a message refused outside the modem's mode; the real end of a message; all over a mock transport.
- [ ] Article 13, the paragraph "A direct-keying driver proves on the wire that it never sends its radio's keyer-text command": add that where the same command carries text to the radio's data modem, the driver proves it is written only while the radio reports the modem's mode, and never in a CW session (`testDriverNeverSendsKY` unchanged, plus the Task 12 tests).
- [ ] Amendment note dated today with the case that forced it (this plan).
- [ ] Commit `RTTY: the constitution covers sound-card receive and the text modem's test floor`.

### Task 2: A receive source need not be a radio

**Files:**
- Modify: `Sources/Hardware/Voice/VoiceTransports.swift`
- Modify: `Sources/App/RTTYStore.swift` (`update`, `attach`, `source`, `failedSource`), `Sources/App/RadioController.swift` (`receiveAudioSource`), `Sources/UI/RTTYPane.swift` (`follow`, `sourceKey`)
- Test: `Tests/App/RTTYStoreTests.swift`, `Tests/App/RadioControllerRTTYTests.swift` (mechanical), `README.md` (test count)

Structural (Article 4): no radio's bytes change; `FlexRadioDriverTests` and `TCIRadioDriverTests` pass untouched.

**Interfaces:**
- Consumes: `ReceiveAudioCapable`, `ReceiveAudioEvent`, `RTTYTones`.
- Produces:
  - `protocol ReceiveAudioSource: AnyObject` — `receiveSampleRate`, `startReceiveAudio()`, `stopReceiveAudio()`, `onReceiveAudio`, `onReceiveAudioEvent`, exactly the five members `ReceiveAudioCapable` has today, moved up with their comments.
  - `protocol ReceiveAudioCapable: RadioDriver, ReceiveAudioSource {}`.
  - `enum RTTYStore.Source { case audio(any ReceiveAudioSource, tones: RTTYTones) }` with `var key: AnyHashable` (the object's identity and the tones).
  - `func update(showing: Bool, source: Source?, reason: String?)` replacing `update(showing:radio:reason:)`. The tones come from the caller; the store no longer casts its source to `RTTYTonesCapable`.
  - `RadioController.rttyReceiveSource: RTTYStore.Source?` — today `(driver as? any ReceiveAudioCapable)` with `(driver as? any RTTYTonesCapable)?.rttyTones ?? .lowerSideband`. `receiveAudioSource` is removed; `RTTYPane.sourceKey` reads `rttyReceiveSource?.key`.

- [ ] **Step 1: Failing test** `testTheSameSourceWithOtherTonesIsAttachedAgain` in `RTTYStoreTests`: show on a fake with `.lowerSideband`, then update with the same object and `RTTYTones(mark: 2295, space: 2125)`: `receiveStops == 1`, `receiveStarts == 2`, `store.tones.mark == 2295`.
- [ ] **Step 2:** `testASourceThatIsNotARadioIsHeard`: a fake `ReceiveAudioSource` that is not a `RadioDriver`, fed `RTTYSender.clip(for: "CQ RU K5ZD K5ZD CQ", sampleRate: 48_000)` plus noise, yields one line and `K5ZD` in `heard`.
- [ ] **Step 3:** make the change; update the existing calls mechanically (`update(showing: true, source: .audio(driver, tones: .lowerSideband), reason: nil)`).
- [ ] **Step 4:** `RTTYStoreTests`, `RTTYCallsHeardTests`, `RadioControllerRTTYTests`, `RadioControllerRTTYSendTests` pass.
- [ ] **Step 5: Commit** `RTTY: a receive source need not be a radio, and its tones come with it`.

### Task 3: Sound-card receive

**Files:**
- Create: `Sources/Hardware/Voice/SoundCardReceiveAudio.swift`
- Modify: `Sources/Hardware/Voice/AudioDevices.swift` (one read-only helper), `project.yml` (`NSMicrophoneUsageDescription` text), then `xcodegen generate`
- Test: create `Tests/Hardware/SoundCardReceiveAudioTests.swift`
- Modify: `README.md` (test count)

**Interfaces:**
- Consumes: `ReceiveAudioSource`, `ReceiveAudioEvent`, `AudioDevices.deviceID(uid:)`; the shape of `AudioOutput`/`EngineAudioOutput` and `EngineVoiceRecorder` (thin engine adapter behind a protocol, everything decidable in the tested class).
- Produces:
  - `protocol AudioInput: AnyObject` — `func sampleRate(deviceUID: String) -> Double?` (nil when the device is absent); `func start(deviceUID: String, onSamples: @escaping @Sendable ([Float]) -> Void, onLost: @escaping @Sendable (String) -> Void) throws -> Double` (the rate the samples really arrive at); `func stop()`.
  - `final class SoundCardReceiveAudio: ReceiveAudioSource, @unchecked Sendable` — `init(deviceUID: String, input: any AudioInput = EngineAudioInput())`; `receiveSampleRate` is the device's rate read at `init` (48 000 when the device is absent, so a pipeline can still be built and the start then fails with words).
  - `final class EngineAudioInput: AudioInput` — `AVAudioEngine` input tap on the chosen device, the first channel only, and `AVAudioEngineConfigurationChange` reported through `onLost`. Not unit-tested, like `EngineAudioOutput`.
  - `AudioDevices.inputSampleRate(uid: String) -> Double?` (`kAudioDevicePropertyNominalSampleRate`; reads a property, opens nothing).
  - Failure words: `"The audio device for the radio's receive audio is not connected."`, ~~`"The radio's receive audio device changed its sample rate (<n> Hz, was <m>). Show the pane again to use it."`~~, `"The radio's receive audio device went away."`
    > **Amended 2026-12-17 (review fixes, commit 4e5bec1).** The sample-rate sentence is struck: a rate other than the one promised no longer fails. The capture restarts on a rate change and converts whatever rate the device delivers to the rate promised at `init` (`StreamResampler`), so decoding carries on with nothing for the operator to do. The test below became `testARateOtherThanTheOnePromisedIsConvertedToIt`.

Before code: the first-channel choice. A stereo line output may carry two receivers; mixing them would hand the decoder two signals. Nothing banked says what a K3's LINE OUT carries on each channel (Task 6 banks it). Until then the choice is `verified: partial`, stated in the file's header comment and the README.

- [ ] `testStartingOpensTheChosenDeviceOnceAndReportsStarted` — one `start` on the fake with the UID given; `.started` once; a second `startReceiveAudio()` does nothing.
- [ ] `testSamplesAreDeliveredAsTheyArrive`.
- [ ] `testAMissingDeviceFailsWithWords` — the fake throws; `.failed` with the first string above; nothing delivered.
- [ ] ~~`testARateOtherThanTheOnePromisedFailsWithWords` — the fake reports 44 100 at `init` and returns 48 000 from `start`: `.failed` naming both, the fake stopped, nothing delivered.~~ (Struck 2026-12-17: capture now restarts and converts — see the amendment above.)
- [ ] `testADeviceThatGoesAwayFailsOnceAndStopsTheCapture` (Review Focus 1) — the fake calls `onLost`: one `.failed`, `stop` called on the fake, later samples dropped.
- [ ] `testStoppingStopsTheCaptureAndReportsStopped`; stopping when not started does neither.
- [ ] `testNothingOpensAtInit` — building the source calls only `sampleRate(deviceUID:)`.
- [ ] `project.yml`: the usage string becomes "Voice messages are recorded here and played to your radio; in RTTY the radio's receive audio is decoded here." Regenerate.
- [ ] Run `SoundCardReceiveAudioTests`; commit `RTTY: receive audio from a sound card the operator picks`.

### Task 4: The app picks the input, and says when it has none

**Files:**
- Modify: `Sources/App/AppSettings.swift`, `Sources/App/RadioController.swift`, `Sources/UI/RTTYPane.swift` (`follow`), `Sources/UI/RTTYMessagesPane.swift` (device row), `Sources/UI/MainView.swift` (the `onChange` beside the voice ones, line ~498)
- Test: `Tests/App/RadioControllerRTTYTests.swift`, `Tests/App/VoiceSettingsTests.swift` (or a new `RTTYSettingsTests`), `Tests/UI` test that measures the RTTY tab's width (`RTTYMessagesPaneTests`)
- Modify: `README.md` (RTTY section: "Radios heard through a sound card"; test count)

**Interfaces:**
- Consumes: `SoundCardReceiveAudio`, `RTTYStore.Source`, `AudioDevices.inputDevices()`, the pattern of `refreshVoicePath(settings:)` and `makeVoicePlayer`/`resolveOutputDevice` (injectable closures on the controller).
- Produces:
  - `AppSettings.rttyInputDeviceUID: String?` — key `"rttyInputDeviceUID"`, nil = not chosen. Never the system default.
  - `RadioController.makeSoundCardReceive: (String) -> any ReceiveAudioSource` (default builds `SoundCardReceiveAudio`).
  - `RadioController.refreshRTTYPath(settings: AppSettings)` — called at connect and from the view when `rttyInputDeviceUID` changes. Builds a sound-card source exactly when the driver states RTTY tones (`RTTYTonesCapable`) and is not `ReceiveAudioCapable`, and a device is chosen; a different UID builds a new object (so `sourceKey` changes and the pane follows); disconnect drops it.
  - `rttyReceiveSource` returns the driver's stream, else that source, else nil.
  - `RadioController.rttyReceiveUnreadyReason: String?` — `"Choose the radio's receive audio device — Messages (⇧⌘Y), RTTY tab."` when the driver states tones, has no stream and no device is chosen; `RTTYPane.follow` passes it as `reason` while the pane shows.
  - RTTY tab: a "Radio audio in" picker ("Not chosen" + input devices), shown only when `radio.rttyHearsThroughASoundCard`; reachable by Tab.

- [ ] `testARadioWithAStreamNeverGetsASoundCardSource` — `RTTYDriver` (stream) with a device chosen: the source is the driver.
- [ ] `testARadioThatStatesTonesAndHasNoStreamIsHeardThroughTheChosenDevice` — a fake `RTTYTonesCapable` driver without receive audio, `rttyInputDeviceUID = "codec"`: `makeSoundCardReceive` called once with `"codec"`; `rttyReceiveSource` carries the driver's tones.
- [ ] `testNoDeviceChosenSaysSoAndStartsNothing` — reason string above; the factory never called.
- [ ] `testChangingTheDeviceReplacesTheSource`, `testAReappearingDeviceIsStartedAgainOnRefresh` (Review Focus 1: after a `.failed`, `refreshRTTYPath` with the same UID builds a new object, so `failedSource` no longer matches and the store starts it).
- [ ] `testADisconnectLetsTheSourceGo`.
- [ ] `testARadioThatStatesNoTonesGetsNothing` — the K3 as it is today: no source, no picker (`rttyHearsThroughASoundCard == false`).
- [ ] Settings round trip for the new key; the RTTY tab still fits the editor's 560-point floor with the row showing.
- [ ] Article 10 grep; commit `RTTY: the receive audio device is chosen in the RTTY tab, never guessed`.
- *Amended 2026-12-17, as built (7704b3b, 024dc9b):* no MainView `onChange` for the input — it broke the `radioBar` type-checker budget; the picker refreshes the path itself, as connect does. "Radio audio in" shares the Run / S&P row, because a row of its own measured 591 pt against the 560 floor. **⌥⌘I** (a hidden button) steps Not chosen → each input → Not chosen, for a keyboard path without Full Keyboard Access; stepping settles before a source is built, so a device only stepped past is never opened. A chosen but absent device shows *Not connected* and keeps the choice. Recovery never depends on seeing the device go: the list watcher builds a new source when the device is back, listed under a new number, or its capture failed (024dc9b). Later (final review Important 3): the capture asks for microphone access when the pane first shows with an input chosen, and opens on the answer.

### Task 5: Tones through a sound card, keyed the way a recording is

**Files:**
- Modify: `Sources/App/RadioController.swift` (`rttyStatus`, `rttyNoStreamReason`, `sendRTTY`, `startRTTY`, `stopRTTY`, `rttyQueued`)
- Modify: `Sources/UI/RTTYMessagesPane.swift` (show the shared "Radio audio out" and PTT rows on a sound-card radio)
- Test: create `Tests/App/RadioControllerRTTYSoundCardTests.swift`; `Tests/App/RadioControllerRTTYSendTests.swift` unchanged and green
- Modify: `README.md` ("Sending RTTY": sound-card radios; test count)

**Interfaces:**
- Consumes: `VoicePlaying.play(_:deviceUID:gain:keyRadio:leadMs:tailMs:onEvent:)`, `TransmitControlCapable.setTransmit`, `voicePathStatus`, `AppSettings.voiceOutputDeviceUID` / `voicePTT` / `voicePTTLeadMs` / `rttyLevel`, `AudioFileIO.recordingSampleRate` (48 000), `RTTYSender.clip(for:sampleRate:tones:)`, `recordingDidReport(_:generation:)`.
- Produces:
  - `rttyStatus`: with a stream, as today. Without one, on a driver that states tones: ready when `voicePathStatus` is `.readyOverDevice`; `.notReady(reason: chooseOutputReason)` when it is `.notReady`; otherwise `"This radio takes no RTTY tones from this Mac."` (the old "in this build…" wording goes). The phone source setting and the microphone are never consulted.
  - `startRTTY` on the sound-card road: a clip at 48 000 Hz with the driver's tones, scaled by `rttyLevel`, played with gain 1, `keyRadio` as `playRecording` builds it, lead `voicePTTLeadMs`, tail 100 ms, under a play number from the shared counter; events arrive through `recordingDidReport`. Its own handle (`rttyPlayer`), so the recordings' bookkeeping never ends an RTTY message.
  - A queued message carries the device, PTT mode and lead in force when it was asked for, as it carries the level.
  - `stopRTTY` stops `rttyPlayer` (which unkeys before it reports).

Decision recorded: on a sound-card radio RTTY shares the output device, PTT mode and lead with phone (design: "the output device is shared with phone and the level is not").

- [ ] `testReadyOnASoundCardRadioWithAnOutputChosen`, `testNoOutputChosenSaysSo`, `testVOXIsAWayToKey` (`voicePTT == .vox`: ready, `keyRadio` nil).
- [ ] `testASendPlaysTonesAtTheDevicesRateAndKeysOverCAT` — `FakePlayer` gets a clip equal to `RTTYSender.clip(for: text, sampleRate: 48_000, tones: .lowerSideband).scaled(by: 0.25)`, gain 1, lead from settings; calling the captured `keyRadio(true)` reaches the fake driver's `setTransmit(true)`.
- [ ] `testTheMessageEndsOnThePlayersRealFinish`, `testASecondSendWaitsAndStartsOnFinished`, `testEscStopsThePlayerAndEmptiesTheQueue`, `testALateStopFromTheMessageBeforeIsIgnored`.
- [ ] `testARecordingTakesTheKeyFromRTTY` and `testRTTYDoesNotEndARecordingsBookkeeping`.
- [ ] `testNothingIsPlayedOnConnectOrWhenThePaneShows`.
- [ ] Run both RTTY send classes and `RadioControllerRecordingTests`; Article 10 grep; commit `RTTY: tones go out through a sound card, keyed as a recording is`.
- *Amended 2026-12-17, as built (64efb5b, 9010aa8, d78c1eb):* `RadioControllerRTTYSendTests.makeSettings` pins `voicePTT = .radioCommand` (the plan said that file stays unchanged), since VOX left in the shared test preferences would otherwise change its expected reason. Radio audio out and PTT sit on the RTTY tab's top row, beside the tabs, for the same 560 floor; the lead is set on the Phone tab only. `RTTYTonesCapable.rttySendRefusal` (default nil) was added radio-free so a radio heard but not proven to send takes no tones by CAT or VOX (9010aa8). The player's watchdog waits the output's reported latency on top of clip, tail and 1 s (d78c1eb).

### Task 6: K3 / K3S — RTTY with the app's modem

**Files:**
- Modify: `Sources/Hardware/Radio/ElecraftK3Driver.swift` (conform to `RTTYTonesCapable`; own mode builder; re-send `K31;`)
- Test: `Tests/Hardware/K3ProtocolTests.swift`, `Tests/Hardware/RadioRegistryTests.swift`
- Create: `docs/research/k3_rtty.md`, `docs/research/k3_owners_d10_data_excerpts.txt`
- Modify: `docs/PROVENANCE.md` ("Radio protocols — Elecraft RTTY"), `README.md` (K3 RTTY wiring and settings; "The frequency is the mark" gains this radio; test count)

`ElecraftProtocol` and `ElecraftKXDriver` are not touched: the KX sends `MD6;` for `RTTY` exactly as before.

**Interfaces:**
- Consumes: `RTTYTonesCapable`, `RTTYDialRelation`, `RTTYTones.lowerSideband`, `ElecraftProtocol.parseIF`, `ElecraftProtocol.setupCommands` (`K31;` is already in it).
- Produces (banked in G5 — `DT`: "0 (DATA A), 1 (AFSK A), 2 (FSK D), or 3 (PSK D)", "Use DT only when the transceiver is in DATA mode"; `IF`: field `d`, "K3 Extended RSP format (K31): DATA sub-mode", at index 34 of the response; `TX`: "Applies to all modes except direct data, i.e. FSK-D and PSK-D"):
  - `enum ElecraftK3Driver.DataSubMode: Character { case dataA = "0", afskA = "1", fskD = "2", pskD = "3" }`
  - `static func dataSubMode(inIF response: String) -> DataSubMode?` — nil for a response shorter than 35 characters.
  - `static func cmdSetMode(rawMode: String, frequencyHz: Int) -> String?` — `RTTY` → `"MD6;DT1;"`; `DIGI` → `"MD6;DT0;"` (Review Focus 3); every other mode as `ElecraftProtocol.cmdSetMode`.
  - `rttyDialRelation`: mode digit `6` and sub-mode AFSK A → `.markIsDial(audio: .lower)`; anything else nil. `rttyTones == .lowerSideband`.
  - `rttyUnreadyReason`: mode `6` and sub-mode not AFSK A → `"This app's RTTY tones need the radio's AFSK A data mode. Type RTTY in the call field to select it."`; mode `9` → `"The radio is in DATA REV, which turns the tones over. Type RTTY in the call field to select the normal sense."`; otherwise nil.
  - On the first `IF`, `K31;` is written again beside the `OM;` re-ask (the same lost-at-start window the driver already documents for `OM`).

**Before code — to bank (network, with the controller's leave), then stop and report if any answer is not in the maker's words:**
1. **K3 Owner's Manual, Rev. D10** (the URL is already in `docs/PROVENANCE.md`; only its voice and LINE IN pages are banked). Excerpt with `pdftotext -layout` into `k3_owners_d10_data_excerpts.txt`: the data-mode section describing DATA A, AFSK A, FSK D and PSK D; what the VFO shows in AFSK A and FSK D (the design's "the radio already shows the mark" has **no banked source** — this is the sentence the relation rests on); which sideband AFSK A uses and what DATA REV does to it; the mark and shift setting (how it is chosen, its values, its default); the LINE OUT jack and its level setting, and what each channel carries; VOX and PTT in audio data modes; the receive filter advice.
2. **K3S Owner's Manual** — not read at all (`k3_owners_d10_voice_excerpts.txt` says so). Its audio connections for a computer, and whether any of the above differs. If it is not read, the README says the K3S is untested and points at its manual, as it does for voice today.
3. Whether the radio's mark setting can be read over CAT. G5 has no command named for it; `IS` reports "the AF center frequency" which "in CW or DATA modes will also vary with PITCH". If the manual and a bench read of `IS;` (with the operator's leave) show the mark is recoverable, the driver withholds the relation with a reason when it is not 2125 — as the Flex driver does for `rtty_mark`. If not, the relation is `verified: partial`, and the README tells the operator to set mark 2125 Hz and shift 170 Hz.
4. Check elecraft.com for a Programmer's Reference later than G5; cite both if `DT`, `IF`, `MD` or `TX` changed (Article 12).

- [ ] `testTheDataSubModeIsReadFromIF` — an `IF` with mode `6` and `d` of `0`…`3`; a 31-character `IF` gives nil.
- [ ] `testRTTYSelectsDataThenAFSKA` — `setMode(rawMode: "RTTY")` writes exactly `MD6;DT1;`, in that order.
- [ ] `testTheLinkedProgramsDataModeIsDataAAgain` (Review Focus 3) — `setMode(rawMode: "DIGI")` writes `MD6;DT0;`.
- [ ] `testCWAndSidebandsAreSentAsBefore` — `CW`, `USB`, `LSB`, `SSB` at 7 and 14 MHz, `AM`, `FM` byte-identical to today.
- [ ] `testInAFSKATheFrequencyShownIsTheMark` — relation `.markIsDial(audio: .lower)`, tones 2125 / 2295, reason nil.
- [ ] `testInFSKDTheAppsTonesAreWithheldWithTheReason`, `testInDataATheyAreWithheld`, `testInDataRevTheyAreWithheld` (Review Focus 2) — relation nil and the strings above.
- [ ] `testOutsideDataThereIsNoRelationAndNoReason` — CW, USB.
- [ ] `testExtendedModeIsAskedAgainOnTheFirstIF` (Review Focus 2) — the bytes after the first `IF` contain `K31;` once; a second `IF` adds none.
- [ ] `testAnIFTooShortToCarryTheSubModeStatesNothing` — the malformed case: relation nil, no trap.
- [ ] `testTheRelationFollowsTheRadio` — AFSK A then a front-panel change to FSK D: stated, then withdrawn.
- [ ] `testDriverNeverSendsKY`, `testSetTransmitOnWritesTXAndOffWritesRX` unchanged and green.
- [ ] `RadioRegistryTests`: rename `testFlexAndTCIReceiveAudioAndStateRTTYTones`; receiving stays `["flex-6000", "tci"]`, stating becomes `["elecraft-k3", "flex-6000", "tci"]`.
- [ ] README: wiring (the radio's line output to the Mac input chosen as "Radio audio in"; the Mac output chosen as "Radio audio out" to LINE IN, `MAIN:MIC SEL` as for recordings — banked, D10 p. 30); type `RTTY`; the radio shows the mark; set mark 2125 / shift 170; level for no ALC; **not yet tried on the air**; the K3S line as banked or as untested.
- [ ] Run `K3ProtocolTests`, `KXProtocolTests` (must be untouched), `RadioRegistryTests`; commit `elecraft-k3: RTTY with the app's modem — AFSK A, heard and sent through a sound card`.
- *Amended 2026-12-17, as built (c0d5782; bytes revised in 1e84163, 71b0075, d892e3b):* `DataSubMode` is the family's `ElecraftDataSubMode` (an Int enum), not a new Character enum, and `dataSubMode(inIF:)` requires the `IF` prefix and a digit 0–3. The registry list is `["elecraft-k3", "qrplabs-qmx", "flex-6000", "tci"]` (the QMX landed first). DATA with the sub-mode unsaid has its own reason, and `K31;` is asked again after RTTY with the first `OM;` (71b0075). The mode bytes differ from the plan: `RTTY` ends with `MD6;` again (`MD6;DT1;MD6;` here, `MD6;DT2;MD6;` once Task 12 made FSK D the default) so the sub-mode's own norm/rev pair is normal, and `DIGI` became `MD6;DT0;MD6;` (d892e3b) — **both await the operator's word** (questions 4 and 7). The README cites D10 for the K3's left channel being the main receiver.

### Task 7: QMX — heard, the mark stated, and (bench-gated) sent

Two commits for one radio; the second is made only after a bench.

**Files:**
- Modify: `Sources/Hardware/Radio/QRPLabsQMXDriver.swift`
- Test: `Tests/Hardware/QMXProtocolTests.swift`, `Tests/Hardware/RadioRegistryTests.swift`; possibly `Tests/Core/RTTY/RTTYReceiverTests.swift`
- Create: `docs/research/qmx_rtty.md`; extend `docs/research/qmx_operation_1_04_004_excerpts.txt`
- Modify: `docs/PROVENANCE.md`, `README.md`

**Interfaces:**
- Consumes: `RTTYTonesCapable`; banked in `qmx_cat_1_04_004.txt`: `MD` "6 (FSK)… 9 (FSR/FSK Reverse)"; `Q1` "Get sideband; 0 = USB, 1 = LSB"; `TA` "The actual transmission RF frequency is the USB Dial frequency plus the specified audio frequency"; `TX`/`RX`; `Q9` IQ mode; `Q3`–`Q8` ("see description elsewhere in this manual" — elsewhere is not banked).
- Produces (7a):
  - `rttyTones == RTTYTones(mark: 2295, space: 2125)` and `rttyDialRelation == .markAboveDial(hz: 2295)` while `IF` reports mode `6` and the sideband last read is upper (design: "upper sideband, so the mark is the higher tone and mark = dial + mark tone").
  - `Q1;` joins the poll; lower sideband or mode `9` → relation nil with `rttyUnreadyReason` `"This app's RTTY uses the radio's Digi mode on the upper sideband."` plus what to set, in the manual's menu words once banked.
- Produces (7b, only if the bench passes): `TransmitControlCapable` (`setTransmit`: `TX;` / `RX;`), replacing nothing — `ProgramTransmitCapable` stays for the linked program.

**Before code — to bank:**
1. **QMX operating manual, firmware 1_04_004** — the full text is not banked, only five passages. Excerpt: Digi mode (what the radio does with audio from the USB sound card on transmit; whether one tone at a time is all it sends; VOX and `TX;` in Digi mode); the USB sound card (sample rate, channels, what the receive channels carry); the Digi-interface parameters `Q4`–`Q8` name; the sideband setting; the SSB transmission source (`SS`). Check qrp-labs.com for a firmware after 1_04_004 and cite the one read.
2. Design risk 10 stands unbanked: "its tone measurement runs about 100 times a second by default, which may smear bit edges" is an inference. 22 ms bits against that measurement is what 7b's bench decides.
3. In Core, confirm the modem works with the mark above the space: `RTTYSender.clip` and `RTTYMultiReceiver` with `RTTYTones(mark: 2295, space: 2125)` round-trip `"CQ RU K5ZD K5ZD CQ"`. If that test is red, the fix is its own `RTTY:` commit before this task.

- [ ] 7a tests: `testInDigiOnTheUpperSidebandTheMarkIsAboveTheDial` (relation and tones above); `testTheSidebandIsAskedFor` (`Q1;` in the poll bytes, no carriage return anywhere — `testNothingWrittenToTheTransportContainsACarriageReturn` still green); `testOnTheLowerSidebandNothingIsStated`; `testASidebandNeverReportedStatesNothing`; `testAMalformedSidebandReplyIsSurvived`; `testSWRTuneIsStillNeverAMode`.
- [ ] 7a: `RadioRegistryTests` stating list gains `qrplabs-qmx`. README: QMX heard through its USB sound card (chosen as "Radio audio in"); the mark is 2295 Hz above the dial; the F-keys are inert with the reason until 7b. Commit `qrplabs-qmx: RTTY is heard through the radio's sound card, and the mark is stated`.
- *Amended 2026-12-17, as built:* item 3's check is `RTTYMultiReceiverTests.testTheMarkAboveTheSpaceIsSentAndReadBack`, green first time. "Inert until 7b" did not hold for VOX — a radio that states tones and has no CAT key was ready to send under PTT *VOX* with an output chosen — so a radio-free commit first added `RTTYTonesCapable.rttySendRefusal` (default nil), and the QMX states it until the bench. Two tests beyond the list: `testOutsideDigiNothingIsStated`, `testTonesAreRefusedUntilSendingIsTriedOnTheAir`. In Digi mode with no `Q1` answer yet the driver gives its own reason (the sideband is not known). The extended excerpts went into `qmx_operation_1_04_004_digi_excerpts.txt`, the file the generator writes, not the older `qmx_operation_1_04_004_excerpts.txt`.
- [ ] **Bench gate (operator's word, dummy load):** a second receiver decodes this station's `RYRYRYRY` sent as tones into the QMX. Record the result in `qmx_rtty.md`. If it does not decode, stop: 7b is not built, the README says the QMX receives only, and the operator is told.
- [ ] 7b tests: `testSetTransmitWritesTXAndRX`; `testConnectingNeitherKeysNorUnkeys` green; `testTheDriverIsKeyedForAProgramAndOffersNoPathForARecording` is rewritten on purpose — its comment says "a phone-message path nobody has benched on a QMX", and conforming to `TransmitControlCapable` makes phone recordings playable through this radio too (see the operator questions). Commit `qrplabs-qmx: RTTY tones are sent through the radio's sound card, keyed over CAT`.
- *Amended 2026-12-17, as built:* 7b was built **before** its bench, on the operator's answer to question 6 — "both for QMX": the CAT key serves RTTY tones and phone recordings — because the bench cannot run until code that sends through a QMX exists. The README and `qmx_rtty.md` say sending RTTY and recordings through a QMX is **untried on the air** (`verified: partial`), name the bench (a second receiver copying this station's `RYRYRYRY` sent as tones through the QMX into a dummy load; design risk 10), and say what to do if it does not decode: no RTTY through the QMX on the air, one retry at Digi menu › Minimum samples 240, then a `qrplabs-qmx:` commit restoring `rttySendRefusal`. Two deviations, following the code and the constitution: the driver's `ProgramTransmitCapable` goes (Article 11 and the protocol's own doc key a `TransmitControlCapable` radio for a linked program through `setTransmit`, and `RadioController.keyRelay` already did, so it would have been a second path nothing called — the bytes are the same `TX;`/`RX;`); and `testTonesAreRefusedUntilSendingIsTriedOnTheAir` is rewritten on purpose as `testTonesAreSentThoughUntriedOnTheAir`. The RX-on-every-exit bytes are tested end to end through the controller and the real player (`QMXKeyedAroundAMessageTests`).

### Task 8: The text-modem capability — no radio

**Files:**
- Modify: `Sources/Hardware/Voice/VoiceTransports.swift`
- Test: `Tests/Hardware/RadioRegistryTests.swift`
- Modify: `README.md` (test count)

**Interfaces:**
- Produces:

```swift
protocol TextModemCapable: RadioDriver {
    /// Which of the radio's RTTY roads the operator chose. For a driver that
    /// also states RTTY tones, this decides what the mode word RTTY selects
    /// and which relation is stated. A driver with only the modem ignores false.
    func selectTextModem(_ on: Bool)
    /// Stated while the radio is in the mode its modem sends and reads RTTY in.
    var textModemDialRelation: RTTYDialRelation? { get }
    /// Why it is withheld, in words saying what to change; default nil.
    var textModemUnreadyReason: String? { get }
    func startTextReceive()
    func stopTextReceive()
    var onTextReceived: (@Sendable (String) -> Void)? { get set }
    /// One at a time. Every event names its play; `.finished` is the radio's
    /// own end, after it has left transmit.
    func sendText(_ text: String, play: Int)
    func stopText()
    var onTextSendEvent: (@Sendable (_ play: Int, TransmitAudioEvent) -> Void)? { get set }
    /// The characters of `text` the modem will not be handed.
    func textModemUnsendable(in text: String) -> [Character]
}
```

- [ ] `testNoRadioHasATextModemYet` — no descriptor's driver conforms; each radio task changes this list for itself.
- [ ] Commit `RTTY: a radio's own modem is a capability of its driver`.

### Task 9: Text from a radio's modem reaches the pane

**Files:**
- Create: `Sources/Core/RTTY/RTTYTextBurster.swift`
- Modify: `Sources/App/RTTYStore.swift` (`Source` gains `.text(any TextModemCapable)`; a text path beside the pipeline), `Sources/UI/RTTYPane.swift` (no tuning strip on this path)
- Test: create `Tests/Core/RTTY/RTTYTextBursterTests.swift`; `Tests/App/RTTYStoreTests.swift`
- Modify: `README.md` (pane: what is absent on a radio's own modem; test count)

**Interfaces:**
- Consumes: `RTTYBurst`, `RTTYCharacter`, `RTTYStore.receive(_:)` (the existing entry the call finder, ghost and exchange reader already hang from), `RTTYMultiReceiver.hangTime` (1 s) and `maxBurstSeconds` (60 s).
- Produces:
  - `struct RTTYTextBurster` — `mutating func add(_ text: String, at: Date) -> [RTTYBurst]` and `mutating func tick(at: Date) -> [RTTYBurst]`; a burst opens at the first character, is rewritten under one id as text arrives, completes after 1 s with none, and is cut at a space after 60 s. Every character's confidence is 1.
  - `RTTYStore.hasTuning: Bool` — false on a text source; the pane then draws no spectrum and no "On tune" badge. Align is already refused where the relation's audio sense is nil (`alignUnknownSenseReason`).
  - Status on a text source: `.receiving` from `startTextReceive()`; the audio stall check does not run.

- [ ] Burster: `testTextArrivingInPiecesIsOneBurst`, `testASecondOfSilenceCompletesIt`, `testAnHourOfNoiseIsCutAtSpaces`, `testEveryCharacterIsFullyConfident`, `testAnEmptyPieceChangesNothing`.
- [ ] Store: `testTextFromTheRadiosModemIsALineAndItsCallIsHeard` (`"CQ RU K5ZD K5ZD CQ"` in three pieces → one line, `K5ZD` heard); `testNothingIsTakenWhileThisStationTransmits`; `testNoCharacterIsDimmedAndThereIsNoTuning`; `testLeavingRTTYStopsTheTextPoll` (`stopTextReceive` once); `testASourceChangingFromTextToAudioIsAttachedAgain`.
- [ ] Commit `RTTY: text from a radio's own modem feeds the same pane`.
- *Amended 2026-12-17, as built (14f71e4):* `checkTextForQuiet()` is internal, not private, so tests can tick it; the store's stall timer calls it too. Otherwise as planned.

### Task 10: Sending through a radio's modem, and the choice

**Files:**
- Create: `Sources/Core/RTTY/RTTYModemChoice.swift`
- Modify: `Sources/App/AppSettings.swift`, `Sources/App/RadioController.swift` (`connect` wiring, `refreshRTTYPath`, `driverDidReportState`, `rttyStatus`, `startRTTY`, `stopRTTY`, `rttyReceiveSource`), `Sources/UI/RTTYMessagesPane.swift` (the picker), `Sources/UI/MainView.swift` (`onChange`)
- Test: create `Tests/App/RadioControllerRTTYModemTests.swift`; `Tests/App/EntryFlowTests.swift`
- Modify: `README.md` ("Sending RTTY": the two modems, the choice, what is absent; keyboard table if the picker gains a key; test count)

The phone choice is the shape followed: `PhoneMessageSource` (`Sources/Core/Voice/PhoneMessageSource.swift`), `AppSettings.phoneMessageSource`, the segmented picker `VoiceMessagesPane.sourceRow`, resolved in one place (`MainView.phoneSource`).

**Interfaces:**
- Consumes: `TextModemCapable`, `RTTYTonesCapable`, `recordingDidReport(_:generation:)`, `rttyQueued`, `RTTYRepeatLoop`, `EntryFlow.Context.rtty`.
- Produces:
  - `enum RTTYModemChoice: String, Codable, CaseIterable, Sendable { case radioModem, appModem }`; `AppSettings.rttyModemChoice`, key `"rttyModemChoice"`, default `.radioModem` (design call 9).
  - `RadioController.rttyOffersBothModems: Bool` — the driver is both `TextModemCapable` and `RTTYTonesCapable`. Only then does the choice apply and the picker show; a radio with one modem has nothing to pick.
  - `RadioController.rttyUsesRadioModem: Bool` — a text modem and no tones, or both and the choice says so. `refreshRTTYPath` calls `selectTextModem` with it at connect and whenever the setting changes.
  - `rttyDialRelation` is read from `textModemDialRelation` or `rttyDialRelation` by that one switch; `rttyDriverUnreadyReason` likewise.
  - `rttyStatus` on the modem road: ready when the relation is stated; no device, no level, no PTT consulted.
  - `startRTTY` on the modem road: `sendText(shownText, play: generation)`; `stopRTTY` → `stopText()`; events through `recordingDidReport`.
  - `rttyReceiveSource` → `.text(driver)` on the modem road.
  - Changing the choice never commands the radio: the relation goes, the pane goes with the driver's reason ("Type RTTY…"), and a message on the air is stopped by the existing `stopRTTYIfThePaneWent`.
  - Picker text: "RTTY is sent and read by" — "The radio's own modem" / "This app's modem". No maker's mode name in the app layer.

- [ ] `testARadioWithOnlyAModemUsesItWhateverTheSettingSays`, `testARadioWithOnlyTonesUsesThemWhateverTheSettingSays`, `testARadioWithBothFollowsTheSetting`, `testTheChoiceStartsOnTheRadiosModem`.
- [ ] `testTheDriverIsToldTheChoiceAtConnectAndOnChange`.
- [ ] `testASendHandsTheModemTheTextAndEndsOnItsRealFinish`; `testASecondSendWaitsAndStartsOnFinished`; `testEscStopsTheTextAndEmptiesTheQueue`; `testALateEventFromTheMessageBeforeIsIgnored`.
- [ ] `testAModemNotInItsModeLeavesTheKeysInertWithTheDriversWords` — and no tones are played: `FakePlayer` untouched (never a fallback).
- [ ] `testTonesNotReadyNeverSendsThroughTheModem` — the mirror.
- [ ] `testChangingTheChoiceMidMessageStopsItAndCommandsNoMode`.
- [ ] `EntryFlowTests`: an F-key in RTTY with the modem road ready is `.rtty(text:)`; ESM drives Return; FT8 stays `.silent`.
- [ ] Article 10 grep; commit `RTTY: the radio's own modem or this app's — chosen in the RTTY tab, never fallen back to`.
- *Amended 2026-12-17, as built (bd13d54, 48dd857):* no MainView `onChange` (the type-checker budget again); the picker refreshes the path itself. It sits on the editor's title row, shown only on the RTTY tab of a radio offering both roads, because a row of its own broke the 560 floor; the title is now one line, truncated at the tail. Its key is **⌥⌘O** (⌥⌘M and ⌥⌘D are macOS's). The driver is told the road at connect and again only when it changes; changing the road always stops a message on the air. Each road has its own refusal — `rttySendRefusal` for the tones, `TextModemCapable.textModemSendRefusal` (added in 48dd857, default nil) for the radio's modem — and neither stops the other.

### Task 11: The Elecraft wire reads buffered text by its count

**Files:**
- Modify: `Sources/Hardware/Radio/ElecraftSession.swift` (`ingest`; an extra poll string), `Sources/Hardware/Radio/ElecraftProtocol.swift`, `Sources/Hardware/Radio/ElecraftKXDriver.swift` (only to call the moved `chunks`)
- Test: `Tests/Hardware/K3ProtocolTests.swift`, `Tests/Hardware/KXProtocolTests.swift`
- Modify: `README.md` (test count), `docs/research/kx_cw_keying.md` (pointer to the new doc)

Structural: neither driver polls `TB` yet, so no radio's bytes change; both suites' transcripts are identical before and after.

**Interfaces (banked, G5):**
- `TB`: "RSP format: TBtrrs; where t is the count of buffered CW/data characters remaining to be sent… t can be 0-9; if there are more than 9… t will be 9… rr is the count of received CW/data characters available (00-40)… semicolons—which are legal for text decode in some data modes—can appear in the text string… After the K3 responds to a TB command, it clears the RX count."
- `TQ`: "TQ0; (receive mode) or TQ1; (transmit mode)".
- `KY`: "0 to 24 characters"; `^D (EOT, ASCII 04) Quickly terminates transmission; use with CW-to-DATA`; `<` "Puts the K3 into TX TEST mode", `>`, `@`.
- Produces:
  - `ElecraftProtocol.cmdPollText = "TB;"`, `cmdPollTransmit = "TQ;"`, `cmdEndOfText = "KY \u{04};"`, `cmdSetDataSubMode(_:)`.
  - `static func parseTB(_ response: String) -> (pending: Int, text: String)?` — nil unless `rr` characters follow the count.
  - `static func parseTQ(_ response: String) -> Bool?`.
  - `static func kyChunks(for text: String) -> [String]` (moved from `ElecraftKXDriver.chunks`), and `static func modemText(_ text: String) -> String` — upper case; `;`, `<`, `>`, `@`, the six prosign characters and every control character removed.
  - `ElecraftSession`: a buffer beginning `TB` and three digits is cut after `5 + rr` characters and its closing `;`, not at the first `;`; `func setExtraPoll(_ commands: String)` appended to each poll.

- [ ] `testATextReplyHoldingASemicolonIsOneResponse` — `TB003A;B;` followed by `IF…;`: two responses, the first with text `A;B`.
- [ ] `testATextReplySplitAcrossReadsWaitsForItsCount`; `testATruncatedCountIsDroppedNotGrown` (the 4096 guard still holds).
- [ ] `testParseTB` — `TB000;` → (0, ""); `TB912CQ CQ DE W1AW;` hand-counted; `TB0X;` nil.
- [ ] `testParseTQ`; `testModemTextNeverCarriesTestModeOrASemicolon`; the chunk tests still pass from their new home.
- [ ] Commit `elecraft: the session reads a text reply by its count` (precedent: `refactor: ElecraftProtocol and ElecraftSession, so two drivers can share one wire`).
- *Amended 2026-12-17, as built (93a649c, 0962bc7; later 1cdb9af, dbf5b1d):* the chunk tests did not move — they stay in `KXProtocolTests`, unedited, through forwarders on `ElecraftKXDriver`, with a new test that the two cut identical packets. The buffer is unicode scalars, one per Latin-1 byte (Swift merges CR LF into one `Character`); a malformed count falls back to the old cut at the first `;`; a count above forty is no count (0962bc7). Added beyond the list: `ElecraftDataSubMode`, `DT;` and `parseDT`, the text-reply header helpers, `modemCommandCharacters`, `pollString`, `endOfNextResponse(in:)`. Later the session tags each reply with the query it answers, in the order written (1cdb9af), and a reply gives up every query asked before its own, `?;` answers the oldest, and one answering nothing owed is never fresh (dbf5b1d); `write` holds a lock across the transport write for that count.

### Task 12: K3 / K3S — the radio's own modem

**Files:**
- Modify: `Sources/Hardware/Radio/ElecraftK3Driver.swift` (conform to `TextModemCapable`)
- Test: `Tests/Hardware/K3ProtocolTests.swift`, `Tests/Hardware/RadioRegistryTests.swift`
- Modify: `docs/research/k3_rtty.md`, `docs/PROVENANCE.md`, `README.md` (K3 RTTY: two modems, the default, what the radio's modem lacks; test count)

**Interfaces:**
- Consumes: Task 11's builders and parsers; `DataSubMode`; design: "`MD6;` then `DT2;`", "`KY` — up to 24 characters a command, fed as the radio's buffer drains", "`TX;` is ignored in this mode", "polling `TB;` a few times a second… `TT1;` is not used", "Esc sends `^D`… and `RX;`", "ended when `TB`'s transmit count reaches zero and `TQ` reads receive".
- Produces:
  - `selectTextModem(true)` (the default): `RTTY` → `MD6;DT2;`, and `rttyDialRelation` is nil while it holds. `selectTextModem(false)`: Task 6's behaviour exactly.
  - `textModemDialRelation`: mode `6`, sub-mode FSK D → `.markIsDial(audio: nil)`. Otherwise nil with `textModemUnreadyReason` `"The radio's own modem sends RTTY in FSK D. Type RTTY in the call field to select it."`
  - `startTextReceive()` → `session.setExtraPoll("TB;")`; `stopTextReceive()` clears it. While a message is in flight the extra poll is `TB;TQ;`.
  - `sendText`: refused with `.failed("The radio is not in the mode its modem sends in.")` and **no byte written** unless the last `IF` shows FSK D. Otherwise `KY <packet>;KY;` per packet, the next on `KY0;` — and before each packet the mode is checked again (Review Focus 4): out of FSK D drops the queue, writes `RX;`, reports `.failed`.
  - `.started` on the first `TQ1;` or a `TB` with `t > 0`. `.finished` when, after that, a `TB` shows `t == 0` with nothing queued here and the next `TQ` reads `0`. A reply already in flight when the text was handed over cannot end it.
  - Never started within 4 polls of the first packet → `RX;` and `.failed("The radio took the text and did not transmit.")`. Still keyed 4 polls after `t == 0` → `KY \u{04};RX;` and `.failed` (Review Focus 5).
  - `stopText()`: the queue dropped, `KY \u{04};RX;` written, `.stopped` under the play's number.

**Before code — to bank and to bench (dummy load, operator's word), results into `k3_rtty.md`; each unanswered one ships as an `OPEN QUESTION` under `verified: partial`:**
1. From the Owner's Manual (Task 6's excerpts): FSK D described; that the VFO shows the mark there; how a message sent from text returns the radio to receive.
2. Bench: does the radio leave transmit by itself when the `KY` buffer empties in FSK D, or must the last packet end in `^D`? The bytes the tests pin are whichever the bench shows.
3. Bench: is `^D` acted on at once, or after the text ahead of it? (The KX file already records that `RX` is not documented to empty the buffer.)
4. Bench: which characters `KY` sends in RTTY (design risk 9) — until then `modemText` is the conservative set and the README says so.
5. Bench: does `TB` return this station's own text while it transmits? (The store drops text while transmitting either way.)
6. `MD6;DT2;` selects FSK D; that FSK D is at 45.45 baud and 170 Hz there is a radio setting — its name from the manual, into the README.

- [ ] `testRTTYSelectsDataThenFSKDWhenTheRadiosModemIsChosen`; `testWithTheAppsModemChosenRTTYStillSelectsAFSKA`.
- [ ] `testInFSKDTheModemStatesTheMarkIsTheDial`; `testInAFSKATheModemIsWithheldWithTheReason`; `testTheTwoRelationsAreNeverBothStated`.
- [ ] `testNothingIsPolledForTextUntilAsked` — a connected session's bytes hold no `TB;`; after `startTextReceive()` each poll does; `TT1;` never appears.
- [ ] `testReceivedTextIsDelivered` — `TB005CQ RU;` → `"CQ RU"`; `TB000;` delivers nothing.
- [ ] `testAMessageGoesOutInPacketsOfTwentyFourAsTheBufferDrains` — a 60-character message: three `KY ` packets, none over 24, the second only after `KY0;`.
- [ ] `testTextIsRefusedOutsideTheModemsModeAndNoKYIsWritten` — in CW: `.failed`, and the transport's bytes contain no `KY`.
- [ ] `testLeavingTheModeMidMessageDropsTheRestAndWritesNoKY` (Review Focus 4).
- [ ] `testTheMessageEndsWhenTheCountIsZeroAndTheRadioIsInReceive`; `testAPollAnsweredBeforeTheTextDoesNotEndTheMessage`; `testACountOfZeroWhileStillKeyedIsNotTheEnd`.
- [ ] `testAMessageThatNeverStartsFailsAndUnkeys`; `testAMessageThatNeverLeavesTransmitIsTerminatedAndFails` (Review Focus 5).
- [ ] `testStopDropsTheQueueAndWritesEndOfTextThenRX` — exact bytes `KY \u{04};RX;`; `.stopped` carries the play's number.
- [ ] `testAPlayDisplacedByANewOneReportsItsOwnNumber`.
- [ ] `testTXIsNeverWrittenForText`; `testDriverNeverSendsKY` (the CW session) unchanged and green.
- [ ] A truncated `TB` mid-message is survived.
- [ ] `RadioRegistryTests.testNoRadioHasATextModemYet` becomes the list `["elecraft-k3"]`.
- [ ] README: on this radio the radio's own modem is now what `RTTY` selects by default — a change from Task 6, said plainly; the choice is in the RTTY tab; on the radio's modem there are no dimmed characters, no tuning display and no Align; **not yet tried on the air**.
- [ ] Commit `elecraft-k3: the radio's own RTTY modem over CAT, beside the app's`.
- *Amended 2026-12-17, as built (0c9b568, then 2645c32, 383c4b5, 215f869, 216f5f4):* the queue, the end, the bound and the mode gate are copied from the KX driver (~300 lines; a later `elecraft:` tidy can fold them). The end bound is the KX's — characters at 45.45 baud or keyer speed, re-armed on progress — not "4 polls"; a 2 s deadline from the first packet is kept for a message that never starts (215f869). Each packet waits for a mode read newer than the packet before (2645c32), the poll gains `KY;` while a message is out, and leaving FSK D mid-message writes `RX;` and claims only that the app hands over nothing more (383c4b5). The default road is the radio's own modem (operator question 4 open). The two pieces of work this plan never had are recorded here: the recordings gate — a recording keys only in a voice mode (c0957a6, `voice:`; the K3's `IF` modes reach it in 216f5f4) — and the Flex/TCI mode mapping that gate needed (b228b81 `flex-6000:` SAM and NFM are voice modes, and no slice is published before the radio says its mode; acdde99 `tci:` `sam` is AM).

### Task 13: KX3 / KX2 — the radio's own modem

**Files:**
- Modify: `Sources/Hardware/Radio/ElecraftKXDriver.swift` (conform to `TextModemCapable`; not `RTTYTonesCapable`)
- Modify: `docs/research/gen_kx_excerpts.py` and the two excerpt files it writes (Article 2: extended by the generator, with its fingerprint assertion, not by hand)
- Test: `Tests/Hardware/KXProtocolTests.swift`, `Tests/Hardware/RadioRegistryTests.swift`
- Modify: `docs/research/kx_cw_keying.md` or a new `kx_rtty.md`, `docs/PROVENANCE.md`, `README.md`

**Interfaces:**
- Consumes: Task 11; the driver's existing `pendingChunks` / `pump()` / `parseKY` pacing — one queue serves CW and modem text, so the two can never interleave.
- Produces: as Task 12 for the modem road, with these differences. `selectTextModem(false)` changes nothing (this radio offers one RTTY road). `RTTY` → `MD6;DT2;`; `DIGI` stays `MD6;`. The data sub-mode is read with `DT;` added to the poll while the mode is `6`, not from `IF`.

**Before code:**
1. Why `DT;`: G5's Table 1 lists `K3` without the "not applicable to KX3/KX2" mark, but the entry is headed "K3 * (Command Mode…)" with it. Whether a KX's `IF` carries the sub-mode digit is therefore not settled by the banked text. `DT` GET is documented for all four radios ("Use DT only when the transceiver is in DATA mode"). Record this as an open question; do not parse `IF`'s digit here.
2. `TBX` is not parsed: the banked entry prints its response prefix two ways (`kx_cw_keying.md`, "Pacing"). `TB`'s single digit and `KY;` are enough.
3. From the KX3 (Rev. C5) and KX2 (Rev. B2) Owner's Manuals, through the generator: the data-mode section (FSK D, text decode, what the VFO shows); already banked: "VOX is always ON in PSK-D and FSK-D modes; PTT is not…" (KX2 B2 excerpt, line 146).
4. The same four bench questions as Task 12, on a KX, with the operator's word.

- [ ] Mirror Task 12's tests under KX names, plus: `testTheSubModeIsAskedForOnlyInData` (`DT;` in the poll only while `IF` shows mode `6`); `testAModemMessageAndCWNeverInterleave`; `testSelectingTheAppsModemChangesNothing`; `testTheLinkedProgramsDataModeIsUnchanged` (`DIGI` → `MD6;` alone); `testDriverNeverSendsTheDeferringKYWForm` green.
- [ ] `RadioRegistryTests`: the text-modem list becomes `["elecraft-k3", "elecraft-kx"]`; the tones list is unchanged.
- [ ] README: KX3 / KX2 RTTY is the radio's own modem over the one CAT cable; nothing to wire; what the pane lacks; **not yet tried on the air**.
- [ ] Commit `elecraft-kx: the radio's own RTTY modem over CAT`.
- *Amended 2026-12-17, as built (9d0af47, 5bab92f, 72ff771, 283b970; later 7173215):* built **before** Task 12, so the text-modem registry list was `["elecraft-kx"]` first (test renamed `testTheRadiosWithATextModem`) and Task 12 added the K3. Task 12's "keyed 4 polls after t == 0" would fail every KX message (the radio idles 4 s after sending), so the whole-message bound replaced it, with a 2 s never-started timer. A new play while one is on the air is refused under its own number rather than displacing it. Typing `RTTY` sends `MD6;DT2;` (FSK D) and `DIGI` stays `MD6;` alone, as planned; DATA-REV is refused; every packet waits for a fresh mode (5bab92f). The data-mode excerpts were already banked by `gen_rtty_manual_excerpts.py`, so no generator changed. The mark is taken as the dial in FSK D — an inference, open question 6. CW is still sent before the first `IF` answers; in DATA it is refused, and since 7173215 the refusal is said in the radio bar (*CW message not sent*) rather than dropped without a word.

### Task 14: Whole suite, and the record

- [ ] With the operator's leave: `xcodegen generate`, `build-for-testing` under `org.b5n.QSOPartyLogger.rttystage3`, identifier read back, `test-without-building` for the whole suite. Record `Executed N tests … 0 failures`; the README's count equals N.
- [ ] Delete `build/DerivedData`.
- [ ] Design doc: a dated note under "Commits, in order" — what of the after-the-Roundup list is done, and what is unproven on the air (K3 tone sense and mark setting; QMX transmit; every bench question of Tasks 12 and 13; the first-channel choice). Risks 9 and 10 answered or restated.
- [ ] `docs/CONSTITUTION.md` Article 13: confirm each new driver meets the `TextModemCapable` row as written in Task 1.

---

## Questions only the operator can answer

1. **Which radios will be on the bench, and in what order?** K3 or K3S (they may differ in audio connections — the K3S manual has not been read), KX2 or KX3, a QMX or QMX+. Tasks 7b, 12 and 13 each stop at a bench gate.
2. **K3 audio wiring.** What carries receive audio to the Mac and transmit audio back — a USB audio interface on LINE OUT / LINE IN, the radio's own USB if a K3S? Is a sub receiver fitted (the capture takes the first channel only)?
3. **The K3's mark and shift setting** — is it 2125 / 170 today, and may the README simply tell you to keep it there if it cannot be read over CAT?
4. **The default on a K3 flips at Task 12** from the app's modem (the only one after Task 6) to the radio's own (design call 9). Confirm that is wanted, or say the K3 should start on the app's modem.
5. **RTTY on a sound-card radio shares phone's output device, PTT mode and lead** (Task 5). Is VOX keying for RTTY acceptable, or should RTTY always key over CAT?
6. **QMX phone recordings.** Giving the QMX a CAT key around a sound-card message (Task 7b) also makes phone recordings playable through it, which a test today forbids on purpose ("a phone-message path nobody has benched on a QMX"). Wanted, or should the QMX send RTTY only?
7. **`DIGI` on a K3 will now send `DT0;`** (DATA A) so FT8 through WSJT-X is not left in the RTTY sub-mode. Does your FT8 setup on the K3 use DATA A?
8. **Leave to fetch** the K3, K3S, KX3 and KX2 Owner's Manuals and the QMX operating manual, and to check for a Programmer's Reference after G5 and QMX firmware after 1_04_004.

## What I could not determine from the repo

- **That an Elecraft radio shows the mark in AFSK A or FSK D.** The design states it; no banked file does. The Programmer's Reference G5 is silent on what the VFO means in any data sub-mode, and the only Owner's Manual excerpts banked are the voice and LINE IN pages. Tasks 6, 12 and 13 rest on it and must not ship arithmetic from memory.
- **The sideband and tone sense of AFSK A**, what DATA REV does to it, and whether the mark/shift setting is readable over CAT (`IS` is the only candidate in G5).
- **What a K3's LINE OUT carries per channel**, its level setting, and anything about the K3S's audio.
- **Whether `IF` on a KX carries the data sub-mode** — G5 marks `K3` inconsistently (Task 13 avoids the question with `DT;`).
- **How a `KY` message in FSK D ends** (by itself, or by `^D`), whether `^D` jumps the queue, which characters `KY` sends in RTTY, and whether `TB` echoes sent text. All four are bench questions.
- **Everything about the QMX's Digi mode beyond the CAT manual**: the operating manual is banked as five passages on keying and ports. How transmit audio is turned into RF, the USB sound card's format, and the 100-per-second measurement in design risk 10 are unbanked.
- **Whether the modem decodes with the mark above the space** (QMX, upper sideband) — I read the sender and receiver signatures, not a test of reversed tones; Task 7 checks before code.
- **The exact test names in `Tests/UI`** for the RTTY tab's width (`RTTYMessagesPaneTests` is named in a source comment; I did not open the file), and whether `VoiceSettingsTests` is the right home for the new settings keys.
- **Nothing was built or run.** Every signature above was read from source in the worktree at `496c1c2`; no test was executed and no network was used.

