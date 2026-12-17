import XCTest
@testable import QSOPartyLogger

/// RTTY sent as tones this app makes, down the road a recording takes — the
/// radio's own audio stream (design 2026-12-09, "Transmit"; Article 11 as
/// amended 2026-12-09). Over a fake stream that records every call and keys
/// only between `transmitAudio` and its terminal event, as the protocol
/// promises: these tests are the proof that the app keys only when asked and
/// that every stop takes the clip off the air, empties the queue and leaves
/// the pane decoding again.
@MainActor
final class RadioControllerRTTYSendTests: XCTestCase {

    /// A radio in the lower data mode that takes transmit audio over its own
    /// connection. `keyed` is what the real driver would be: on from
    /// `transmitAudio` until it reports a terminal event.
    final class StreamDriver: AudioStreamTransmitCapable, RTTYTonesCapable, @unchecked Sendable {
        enum Call: Equatable {
            case transmit
            case stopTransmit
            case driverStop
        }
        var onStateChange: (@Sendable (RadioState) -> Void)?
        var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
        var onTransmitAudioEvent: (@Sendable (_ play: Int, TransmitAudioEvent) -> Void)?
        var transmitAudioTranscript: [String] = []
        var rttyDialRelation: RTTYDialRelation? = .markBelowDial(hz: 2125)
        var rttyTones = RTTYTones.lowerSideband
        var rttyUnreadyReason: String?
        var transmitSampleRate = 24_000.0
        var calls: [Call] = []
        var clips: [VoiceAudio] = []
        /// The number the app gave each play, in order.
        var plays: [Int] = []
        var keyed = false
        var frequencies: [Int] = []
        var modes: [String] = []

        func start(transport: any SerialTransport) {}
        func stop() { calls.append(.driverStop) }
        func setFrequency(hz: Int) { frequencies.append(hz) }
        func setMode(rawMode: String) { modes.append(rawMode) }
        func setKeyerSpeed(wpm: Int) {}

        func transmitAudio(_ audio: VoiceAudio, play: Int) {
            calls.append(.transmit)
            clips.append(audio)
            plays.append(play)
            keyed = true
        }

        /// As the real driver: a stop with something in flight unkeys, then
        /// reports `.stopped` under the stopped play's number; with nothing
        /// in flight it says nothing.
        func stopTransmitAudio() {
            calls.append(.stopTransmit)
            guard keyed else { return }
            keyed = false
            onTransmitAudioEvent?(plays.last ?? 0, .stopped)
        }

        /// What the radio reports about the latest play. A terminal event
        /// comes after the unkey.
        func emit(_ event: TransmitAudioEvent) {
            if event != .started { keyed = false }
            onTransmitAudioEvent?(plays.last ?? 0, event)
        }
    }

    static let dial = 14_087_125

    private func makeSettings() -> AppSettings {
        let s = AppSettings(defaults: Preferences.store)
        s.radioID = "elecraft-k3"
        s.portPath = "/dev/null"
        s.voiceOutputDeviceUID = nil
        // Pinned: on a radio with no stream RTTY now takes the recordings'
        // path, which VOX left here by another test would change.
        s.voicePTT = .radioCommand
        s.rttyLevel = 0.25
        return s
    }

    private struct Rig {
        let radio: RadioController
        let driver: StreamDriver
        let store: RTTYStore
        let settings: AppSettings
    }

    /// Connected to a stream radio in the lower data mode, the station in
    /// RTTY: the pane shows and the path is ready.
    private func rig(_ driver: StreamDriver = StreamDriver()) -> Rig {
        let radio = RadioController()
        radio.makeDriver = { _ in driver }
        radio.resolveOutputDevice = { _ in nil }
        let store = RTTYStore()
        radio.rttyStore = store
        let settings = makeSettings()
        radio.connect(settings: settings)
        radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "RTTY",
                                              isTransmitting: false, dataSideband: .lower))
        XCTAssertTrue(radio.rttyPaneShows, "precondition: the pane shows")
        addTeardownBlock { @MainActor in radio.disconnect() }
        return Rig(radio: radio, driver: driver, store: store, settings: settings)
    }

    /// The driver's events hop to the main actor through a Task.
    private func settle(until condition: @escaping @MainActor () -> Bool = { false }) async {
        for _ in 0..<20 where !condition() {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    private func expectedClip(_ text: String, _ rig: Rig, level: Float = 0.25) -> VoiceAudio {
        RTTYSender.clip(for: text, sampleRate: rig.driver.transmitSampleRate, tones: rig.driver.rttyTones)
            .scaled(by: level)
    }

    /// Off the air and back to decoding: nothing keyed, nothing queued,
    /// nothing waiting.
    private func assertIdle(_ rig: Rig, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(rig.driver.keyed, "\(what): the radio is unkeyed", file: file, line: line)
        XCTAssertFalse(rig.store.isTransmitting, "\(what): the pane decodes again", file: file, line: line)
        XCTAssertFalse(rig.radio.rttyIsSending, "\(what): nothing on the air", file: file, line: line)
        XCTAssertFalse(rig.radio.rttyHasQueued, "\(what): the queue is empty", file: file, line: line)
        XCTAssertNil(rig.radio.nowSending, "\(what): the TX badge is down", file: file, line: line)
    }

    // MARK: Ready, and why not

    /// RTTY needs the stream and the RTTY relation — not a phone output
    /// device, not a recording, not a PTT choice.
    func testReadyWithNoPhoneOutputDeviceChosen() {
        let r = rig()
        XCTAssertNil(r.settings.voiceOutputDeviceUID)
        XCTAssertEqual(r.radio.rttyStatus, .ready)
        r.settings.voicePTT = .vox
        r.radio.refreshVoicePath(settings: r.settings)
        XCTAssertEqual(r.radio.rttyStatus, .ready)
    }

    func testNotReadySaysWhy() {
        let radio = RadioController()
        XCTAssertEqual(radio.rttyStatus, .notReady(reason: RadioController.rttyNoRadioReason))

        // A radio that states the relation but takes no audio from the Mac.
        let receiveOnly = RadioControllerRTTYTests.RTTYDriver()
        receiveOnly.rttyDialRelation = .markBelowDial(hz: 2125)
        radio.makeDriver = { _ in receiveOnly }
        radio.connect(settings: makeSettings())
        radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "RTTY", isTransmitting: false))
        XCTAssertEqual(radio.rttyStatus, .notReady(reason: RadioController.rttyNoStreamReason))
        radio.disconnect()

        let r = rig()
        r.radio.digitalRawMode = "FT8"
        XCTAssertEqual(r.radio.rttyStatus.reason, "The station's digital mode is FT8 — type RTTY to send RTTY.")
        r.radio.digitalRawMode = "RTTY"
        r.radio.digitalLinkIsUp = true
        XCTAssertEqual(r.radio.rttyStatus.reason, "The WSJT-X link is running and may hold the radio.")
        r.radio.digitalLinkIsUp = false
        r.driver.rttyDialRelation = nil
        r.radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "RTTY", isTransmitting: false))
        XCTAssertEqual(r.radio.rttyStatus.reason,
                       "The radio is not in the data mode RTTY uses on it — type RTTY to put it there.")
    }

    /// A radio in an RTTY mode whose driver withholds the relation and says
    /// why: that is what the F-keys and the pane's log are told, not "type
    /// RTTY", which would change nothing.
    func testTheDriversOwnReasonIsShownWhenItWithholdsTheRelation() {
        let r = rig()
        let why = "The radio's settings do not suit this app's modem — change them on the radio."
        r.driver.rttyDialRelation = nil
        r.driver.rttyUnreadyReason = why
        r.radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "RTTY", isTransmitting: false))
        XCTAssertFalse(r.radio.rttyPaneShows)
        XCTAssertEqual(r.radio.rttyStatus.reason, why)
        XCTAssertEqual(r.radio.rttyPaneHiddenReason, why)
        r.radio.sendRTTY("CQ KE5CW CQ", settings: r.settings)
        XCTAssertTrue(r.driver.calls.isEmpty, "nothing keyed")
    }

    /// A reason stated alongside a relation is ignored: the path is ready.
    func testAReasonWithARelationChangesNothing() {
        let driver = StreamDriver()
        driver.rttyUnreadyReason = "stale"
        let r = rig(driver)
        XCTAssertEqual(r.radio.rttyStatus, .ready)
        XCTAssertNil(r.radio.rttyPaneHiddenReason)
    }

    // MARK: The send sequence

    /// One message: the stream is handed the sender's clip, made at the
    /// stream's own rate with the radio's tones and scaled by the RTTY level;
    /// the pane shows the line behind `›` and stops decoding until the
    /// radio's real end. The driver keys, leads, plays and unkeys; the app
    /// makes exactly one call.
    func testASendHandsTheStreamTheClipAndEndsOnTheRealFinish() async {
        let driver = StreamDriver()
        driver.rttyTones = RTTYTones(mark: 1000, space: 1170)
        driver.transmitSampleRate = 48_000
        let r = rig(driver)
        r.settings.rttyLevel = 0.3

        r.radio.sendRTTY("cq ke5cw ke5cw cq", settings: r.settings)

        XCTAssertEqual(driver.calls, [.transmit])
        XCTAssertEqual(driver.clips, [expectedClip("cq ke5cw ke5cw cq", r, level: 0.3)])
        XCTAssertEqual(driver.clips.first?.sampleRate, 48_000)
        XCTAssertTrue(driver.keyed)
        XCTAssertTrue(r.store.isTransmitting, "decoding pauses for the whole transmission")
        XCTAssertEqual(r.store.lines.last?.text, "CQ KE5CW KE5CW CQ", "what went out, as it went out")
        XCTAssertEqual(r.store.lines.last?.isOwn, true)
        XCTAssertEqual(r.radio.nowSending, "CQ KE5CW KE5CW CQ")
        XCTAssertTrue(r.radio.rttyIsSending)

        driver.emit(.started)
        await settle()
        XCTAssertTrue(r.store.isTransmitting, ".started is not the end")

        driver.emit(.finished)
        await settle { !r.radio.rttyIsSending }
        assertIdle(r, "after .finished")
        XCTAssertEqual(driver.calls, [.transmit], "nothing more is sent to the radio")
        XCTAssertNil(r.radio.lastError)
    }

    /// A second message during the first waits for the first's real end,
    /// then goes out at once; the pane stays paused across the gap.
    func testASecondSendIsQueuedAndStartsOnFinished() async {
        let r = rig()
        r.radio.sendRTTY("CQ KE5CW CQ", settings: r.settings)
        r.radio.sendRTTY("W6ABC 599 TX TX", settings: r.settings)
        XCTAssertEqual(r.driver.calls, [.transmit], "the first is not interrupted")
        XCTAssertTrue(r.radio.rttyHasQueued)
        XCTAssertEqual(r.store.lines.map(\.text), ["CQ KE5CW CQ"], "the queued line shows when it goes")

        r.driver.emit(.finished)
        await settle { r.driver.calls.count == 2 }
        XCTAssertEqual(r.driver.calls, [.transmit, .transmit])
        XCTAssertEqual(r.driver.clips.last, expectedClip("W6ABC 599 TX TX", r))
        XCTAssertEqual(r.store.lines.map(\.text), ["CQ KE5CW CQ", "W6ABC 599 TX TX"])
        XCTAssertTrue(r.store.isTransmitting, "no gap in the pause between the two")
        XCTAssertFalse(r.radio.rttyHasQueued)

        r.driver.emit(.finished)
        await settle { !r.radio.rttyIsSending }
        assertIdle(r, "after the second .finished")
    }

    /// A queued message is sent only if the path is still ready when the one
    /// before it ends; otherwise it is dropped, nothing more reaches the
    /// radio, and whoever waits is told the send did not finish.
    func testAQueuedMessageNoLongerSendableIsDropped() async {
        let r = rig()
        r.radio.sendRTTY("CQ KE5CW CQ", settings: r.settings)
        r.radio.sendRTTY("W6ABC 599 TX TX", settings: r.settings)
        var end: RTTYSendEnd?
        let waiter = Task { @MainActor in end = await r.radio.waitUntilRTTYIdle() }
        await settle()
        r.radio.rttyStatusForcedForTesting = .notReady(reason: "gone")
        r.driver.emit(.finished)
        await settle { end != nil }
        await waiter.value
        XCTAssertEqual(r.driver.calls, [.transmit], "the queued message never went")
        XCTAssertEqual(end, .notFinished)
        assertIdle(r, "after the dropped queue")
        XCTAssertEqual(r.store.lines.map(\.text), ["CQ KE5CW CQ"])
    }

    /// One message waits, at most: a newer one replaces it.
    func testANewerQueuedMessageReplacesTheOneWaiting() async {
        let r = rig()
        r.radio.sendRTTY("CQ KE5CW CQ", settings: r.settings)
        r.radio.sendRTTY("W6ABC 599 TX TX", settings: r.settings)
        r.radio.sendRTTY("AGN AGN", settings: r.settings)
        r.driver.emit(.finished)
        await settle { r.driver.calls.count == 2 }
        XCTAssertEqual(r.driver.clips.count, 2)
        XCTAssertEqual(r.driver.clips.last, expectedClip("AGN AGN", r))
        XCTAssertEqual(r.store.lines.map(\.text), ["CQ KE5CW CQ", "AGN AGN"])
    }

    // MARK: Stops

    /// Esc: the clip comes off the air, the queue is emptied, the radio is
    /// unkeyed, the pane decodes again — and the queued message never goes.
    func testAbortStopsTheClipAndEmptiesTheQueue() async {
        let r = rig()
        r.radio.sendRTTY("CQ KE5CW CQ", settings: r.settings)
        r.radio.sendRTTY("W6ABC 599 TX TX", settings: r.settings)
        r.radio.abortTransmission(settings: r.settings)
        XCTAssertEqual(r.driver.calls, [.transmit, .stopTransmit])
        assertIdle(r, "after Esc")
        // The driver's own late word changes nothing and starts nothing.
        r.driver.emit(.finished)
        await settle()
        XCTAssertEqual(r.driver.calls, [.transmit, .stopTransmit])
        assertIdle(r, "after a late event")
    }

    /// Every event the design names as a stop, mid-message with one queued.
    /// Each must take the clip off the air, empty the queue, unkey, and
    /// leave the pane decoding — and nothing may start afterwards.
    func testEveryStopEventTakesTheMessageOffTheAir() async {
        let stops: [(String, @MainActor (Rig) -> Void)] = [
            ("Esc", { $0.radio.abortTransmission(settings: $0.settings) }),
            ("the digital mode changed", { $0.radio.digitalRawMode = "FT8" }),
            ("the WSJT-X link started", { $0.radio.digitalLinkIsUp = true }),
            ("the radio left the data mode (the pane goes)", { r in
                r.driver.rttyDialRelation = nil
                r.radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "USB",
                                                        isTransmitting: false))
            }),
            ("the radio changed RTTY mode (the relation changed kind, the pane stays)", { r in
                r.driver.rttyDialRelation = .markIsDial(audio: .lower)
                r.radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "RTTY",
                                                        isTransmitting: false))
                XCTAssertTrue(r.radio.rttyPaneShows)
            }),
            ("a typed QSY", { $0.radio.setFrequency(kHz: 14_090.0) }),
            ("a VFO nudge", { $0.radio.nudgeFrequency(byHz: 100) }),
            ("a typed mode", { $0.radio.setMode(rawMode: "CW") }),
            ("a disconnect", { $0.radio.disconnect() }),
            ("the transport dropped", { $0.radio.transportDidDisconnect(reason: "reset") }),
            ("a log window closed", { r in
                r.radio.windowDidOpen()
                r.radio.windowDidOpen()
                r.radio.windowDidClose()
                XCTAssertTrue(r.radio.isConnected, "another window still holds the radio")
            }),
            ("the app is quitting", { $0.radio.applicationWillTerminate() }),
        ]
        for (name, stop) in stops {
            let r = rig()
            r.radio.sendRTTY("CQ KE5CW CQ", settings: r.settings)
            r.radio.sendRTTY("W6ABC 599 TX TX", settings: r.settings)
            stop(r)
            XCTAssertEqual(r.driver.calls.prefix(2), [.transmit, .stopTransmit],
                           "\(name): the clip is stopped before anything else reaches the radio")
            assertIdle(r, name)
            r.driver.emit(.finished)
            await settle()
            XCTAssertEqual(r.driver.calls.filter { $0 == .transmit }.count, 1, "\(name): the queued message never goes")
            assertIdle(r, "\(name), after a late event")
        }
    }

    /// The stream breaking mid-message: the driver has unkeyed; the app drops
    /// the queue, decodes again, and says so inline (the radio bar's line).
    func testAStreamFailureMidMessageUnkeysAndSaysSo() async {
        let r = rig()
        r.radio.sendRTTY("CQ KE5CW CQ", settings: r.settings)
        r.radio.sendRTTY("W6ABC 599 TX TX", settings: r.settings)
        r.driver.emit(.started)
        r.driver.emit(.failed("the radio removed the stream"))
        await settle { !r.radio.rttyIsSending }
        assertIdle(r, "after .failed")
        XCTAssertEqual(r.driver.calls, [.transmit], "the queued message is not tried on a broken stream")
        XCTAssertEqual(r.radio.lastError?.summary, "RTTY message not sent")
        XCTAssertTrue(r.radio.lastError?.detail.contains("the radio removed the stream") ?? false)
    }

    /// A late event from a message that was stopped must not end the one
    /// sent after it.
    func testAStaleEventFromAStoppedMessageIsIgnored() async {
        let r = rig()
        r.radio.sendRTTY("CQ KE5CW CQ", settings: r.settings)
        r.radio.abortTransmission(settings: r.settings)   // the fake reports .stopped here
        r.radio.sendRTTY("W6ABC 599 TX TX", settings: r.settings)
        await settle()
        XCTAssertTrue(r.radio.rttyIsSending)
        XCTAssertTrue(r.store.isTransmitting)
        XCTAssertTrue(r.driver.keyed)
    }

    /// A repeat CQ or a queued F-key: the message before ends, the next goes
    /// out, and a `.stopped` from the one before reaches the app only now.
    /// It is that message's, not the one on the air: the message on the air
    /// keeps going and the one queued behind it still goes.
    func testALateStopFromTheMessageBeforeDoesNotEndTheNext() async {
        let r = rig()
        r.radio.sendRTTY("CQ KE5CW CQ", settings: r.settings)              // A
        r.radio.sendRTTY("W6ABC 599 TX TX", settings: r.settings)          // B, queued
        r.driver.emit(.finished)                                            // A ends, B goes
        await settle { r.driver.calls.count == 2 }
        XCTAssertEqual(r.driver.calls, [.transmit, .transmit], "precondition: B is on the air")
        r.radio.sendRTTY("TU KE5CW", settings: r.settings)                 // C, queued behind B
        XCTAssertTrue(r.radio.rttyHasQueued, "precondition: C waits")

        // A's own late `.stopped`, under A's number.
        XCTAssertEqual(r.driver.plays.count, 2)
        XCTAssertNotEqual(r.driver.plays[0], r.driver.plays[1], "each message has its own number")
        r.driver.onTransmitAudioEvent?(r.driver.plays[0], .stopped)
        await settle { !r.radio.rttyIsSending }
        XCTAssertTrue(r.radio.rttyIsSending, "B is still sending")
        XCTAssertTrue(r.store.isTransmitting, "the pane is still paused for B")
        XCTAssertTrue(r.radio.rttyHasQueued, "C is not dropped")
        XCTAssertEqual(r.radio.nowSending, "W6ABC 599 TX TX")

        // B's real end: C goes.
        r.driver.emit(.finished)
        await settle { r.driver.calls.count == 3 }
        XCTAssertEqual(r.driver.calls, [.transmit, .transmit, .transmit])
        XCTAssertEqual(r.driver.clips.last, expectedClip("TU KE5CW", r))
    }

    /// The race the final review found: a message ends by itself, its driver
    /// clears its play — so a stop finds nothing in flight — and the next
    /// message starts before the old play's `.finished` reaches the app.
    /// That `.finished` used to be stamped when it was emitted, and so ended
    /// the new message's bookkeeping while it was keyed; it now names the old
    /// play and is ignored. Either way Esc must reach the stream and take it
    /// down.
    func testEscReachesTheStreamAfterALateFinishedFromTheMessageBefore() async {
        let r = rig()
        r.radio.sendRTTY("CQ KE5CW CQ", settings: r.settings)
        // The first play has ended in the driver; its `.finished` is not out yet.
        r.driver.keyed = false
        r.radio.abortTransmission(settings: r.settings)        // an F-key's abort: nothing in flight
        r.radio.sendRTTY("W6ABC 599 TX TX", settings: r.settings)
        XCTAssertTrue(r.driver.keyed, "precondition: the new message is keyed")
        // The old play's `.finished`, arriving now, under the old play's number.
        r.driver.onTransmitAudioEvent?(r.driver.plays[0], .finished)
        await settle { !r.radio.rttyIsSending }
        XCTAssertTrue(r.driver.keyed, "precondition: the radio still sends the new message")

        r.radio.abortTransmission(settings: r.settings)
        XCTAssertEqual(r.driver.calls.last, .stopTransmit, "Esc reached the stream")
        await settle()
        assertIdle(r, "after Esc")
    }

    // MARK: Refusals

    /// Text that encodes to nothing — or to nothing but spaces and line
    /// breaks — keys nothing, and says nothing in the pane.
    func testTextThatEncodesToNothingKeysNothing() {
        let r = rig()
        r.radio.sendRTTY("[[ é ]]", settings: r.settings)
        r.radio.sendRTTY("", settings: r.settings)
        r.radio.sendRTTY("  \r\n ", settings: r.settings)
        XCTAssertTrue(r.driver.calls.isEmpty)
        XCTAssertTrue(r.store.lines.isEmpty)
        assertIdle(r, "nothing sendable")
    }

    /// Not ready: nothing at all reaches the radio — no tones, no keyer, no
    /// phone path.
    func testNotReadySendsNothing() {
        let r = rig()
        r.radio.digitalRawMode = "FT8"
        r.radio.sendRTTY("CQ KE5CW CQ", settings: r.settings)
        XCTAssertTrue(r.driver.calls.isEmpty)
        assertIdle(r, "not ready")

        let radio = RadioController()
        radio.rttyStore = r.store
        radio.sendRTTY("CQ KE5CW CQ", settings: r.settings)
        XCTAssertNil(radio.nowSending)
        XCTAssertTrue(r.store.lines.isEmpty)
    }

    // MARK: Level

    /// The level the stream is given never exceeds its own ceiling, which is
    /// below full scale, whatever the preference holds.
    func testTheLevelIsBoundedBelowFullScale() {
        let r = rig()
        r.settings.rttyLevel = 7
        r.radio.sendRTTY("RYRYRYRY", settings: r.settings)
        let peak = r.driver.clips.first?.samples.map(abs).max() ?? 0
        XCTAssertLessThanOrEqual(peak, Float(AppSettings.rttyLevelRange.upperBound) + 1e-6)
        XCTAssertLessThan(AppSettings.rttyLevelRange.upperBound, 1, "the control cannot reach full scale")
        XCTAssertEqual(r.driver.clips.first, expectedClip("RYRYRYRY", r, level: Float(AppSettings.rttyLevelRange.upperBound)))
    }

    /// A new setting with a default: launch reads it without writing it, and
    /// a hand-edited value out of range is clamped.
    func testTheLevelDefaultsWithoutBeingWritten() throws {
        let suite = "RadioControllerRTTYSendTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.rttyLevel, 0.25)
        XCTAssertNil(defaults.object(forKey: "rttyLevel"), "launch writes nothing")
        defaults.set(9.0, forKey: "rttyLevel")
        XCTAssertEqual(AppSettings(defaults: defaults).rttyLevel, AppSettings.rttyLevelRange.upperBound)
    }

    // MARK: Repeat CQ

    /// The repeat loop waits on this: it returns on the radio's real end, not
    /// on an estimate.
    func testWaitingForTheEndReturnsOnTheRealFinished() async {
        let r = rig()
        let idle = await r.radio.waitUntilRTTYIdle()   // nothing on the air: at once
        XCTAssertEqual(idle, .notFinished, "nothing was sent, so nothing finished")

        r.radio.sendRTTY("CQ KE5CW CQ", settings: r.settings)
        var ended = false
        var end: RTTYSendEnd?
        let waiter = Task { @MainActor in
            end = await r.radio.waitUntilRTTYIdle()
            ended = true
        }
        await settle()
        XCTAssertFalse(ended, "still on the air")
        r.driver.emit(.started)
        await settle()
        XCTAssertFalse(ended, ".started is not the end")
        r.driver.emit(.finished)
        await settle { ended }
        XCTAssertTrue(ended)
        XCTAssertEqual(end, .finished)
        await waiter.value
    }

    /// A stop ends the wait too, so a loop never hangs on a message that
    /// will never finish — and says it did not finish.
    func testAStopEndsTheWait() async {
        let r = rig()
        r.radio.sendRTTY("CQ KE5CW CQ", settings: r.settings)
        var ended = false
        var end: RTTYSendEnd?
        let waiter = Task { @MainActor in
            end = await r.radio.waitUntilRTTYIdle()
            ended = true
        }
        await settle()
        r.radio.abortTransmission(settings: r.settings)
        await settle { ended }
        XCTAssertTrue(ended)
        XCTAssertEqual(end, .notFinished)
        await waiter.value
    }

    // MARK: The repeat loop (`RTTYRepeatLoop`)

    /// A loop over the rig: each pass sends the CQ the way the window does;
    /// the gap is recorded, not slept, and the loop stays armed until a test
    /// disarms it.
    @MainActor
    private final class LoopProbe {
        var armed = true
        var pauses: [TimeInterval] = []
        var ending: RTTYRepeatLoop.Ending?
    }

    private func startLoop(_ r: Rig, _ probe: LoopProbe, interval: TimeInterval = 0.05) -> Task<Void, Never> {
        Task { @MainActor in
            probe.ending = await RTTYRepeatLoop.run(
                radio: r.radio,
                send: { r.radio.sendRTTY("CQ KE5CW KE5CW CQ", settings: r.settings) },
                interval: { interval },
                armed: { probe.armed },
                pause: {
                    probe.pauses.append($0)
                    // A bound, so a loop that wrongly carries on ends the test
                    // rather than spinning.
                    if probe.pauses.count >= 3 { probe.armed = false }
                })
        }
    }

    /// Give the loop a bounded moment to end by itself, then cancel it: a
    /// loop that wrongly sends again and waits on that CQ fails the test
    /// instead of hanging it.
    private func finish(_ loop: Task<Void, Never>, _ probe: LoopProbe) async {
        await settle { probe.ending != nil }
        loop.cancel()
        await loop.value
    }

    private func transmits(_ r: Rig) -> Int { r.driver.calls.filter { $0 == .transmit }.count }

    /// The radio's own finish: exactly one more CQ, after the interval.
    func testRepeatSendsTheNextCQOnlyAfterARealFinish() async {
        let r = rig()
        let probe = LoopProbe()
        let loop = startLoop(r, probe)
        await settle { self.transmits(r) == 1 }
        XCTAssertEqual(transmits(r), 1)
        XCTAssertTrue(probe.pauses.isEmpty, "no gap until the CQ ends")
        r.driver.emit(.finished)
        await settle { self.transmits(r) == 2 }
        XCTAssertEqual(transmits(r), 2, "exactly one more CQ")
        XCTAssertEqual(probe.pauses, [0.05], "after the interval")
        probe.armed = false
        r.driver.emit(.finished)
        await finish(loop, probe)
        XCTAssertEqual(probe.ending, .disarmed)
        XCTAssertEqual(transmits(r), 2)
    }

    /// The stream failing mid-CQ ends the repeat: no second CQ, the reason
    /// stays in the radio bar.
    func testRepeatEndsWhenTheCQFails() async {
        let r = rig()
        let probe = LoopProbe()
        let loop = startLoop(r, probe)
        await settle { self.transmits(r) == 1 }
        r.driver.emit(.failed("the radio removed the stream"))
        await finish(loop, probe)
        XCTAssertEqual(probe.ending, .sendDidNotFinish)
        XCTAssertEqual(transmits(r), 1, "a broken stream is not re-tried")
        XCTAssertTrue(probe.pauses.isEmpty)
        XCTAssertEqual(r.radio.lastError?.summary, "RTTY message not sent", "the reason stays on screen")
    }

    /// The radio stopping the CQ itself ends the repeat.
    func testRepeatEndsWhenTheRadioStopsTheCQ() async {
        let r = rig()
        let probe = LoopProbe()
        let loop = startLoop(r, probe)
        await settle { self.transmits(r) == 1 }
        r.driver.emit(.stopped)
        await finish(loop, probe)
        XCTAssertEqual(probe.ending, .sendDidNotFinish)
        XCTAssertEqual(transmits(r), 1)
        XCTAssertTrue(probe.pauses.isEmpty)
    }

    /// A stop from another source — a QSY command — ends the repeat.
    func testRepeatEndsWhenAQSYStopsTheCQ() async {
        let r = rig()
        let probe = LoopProbe()
        let loop = startLoop(r, probe)
        await settle { self.transmits(r) == 1 }
        r.radio.setFrequency(kHz: 14_090.0)
        await finish(loop, probe)
        XCTAssertEqual(probe.ending, .sendDidNotFinish)
        XCTAssertEqual(r.driver.calls, [.transmit, .stopTransmit])
        XCTAssertTrue(probe.pauses.isEmpty)
    }

    /// A pass whose send is refused (the path not ready at that moment) ends
    /// the repeat at once — no further passes.
    func testRepeatEndsWhenTheSendIsRefused() async {
        let r = rig()
        r.radio.digitalRawMode = "FT8"
        let probe = LoopProbe()
        await finish(startLoop(r, probe), probe)
        XCTAssertEqual(probe.ending, .sendDidNotFinish)
        XCTAssertTrue(r.driver.calls.isEmpty)
        XCTAssertTrue(probe.pauses.isEmpty)
    }

    func testOnlyARealFinishRepeats() {
        XCTAssertTrue(RTTYRepeatLoop.repeatsAfter(.finished))
        XCTAssertFalse(RTTYRepeatLoop.repeatsAfter(.notFinished))
    }

    // MARK: The test message

    func testTheTestMessageIsRYsAndTheOwnCall() {
        XCTAssertEqual(RadioController.rttyTestText(myCall: "ke5cw"), "RYRYRYRY KE5CW")
        XCTAssertEqual(RadioController.rttyTestText(myCall: "  "), "RYRYRYRY")
    }

    // MARK: Align (⇧⌘T; design "Tuning")

    /// With the squelch open, the shown mark moves by the offset rounded to
    /// 1 Hz — on lower sideband down the band for a signal higher in the
    /// audio — and the dial commanded is that mark's.
    func testAlignTunesTheSignalOntoTheMarkers() {
        let r = rig()
        let mark = Self.dial - 2125
        XCTAssertEqual(r.radio.radioState?.frequencyHz, mark, "precondition: the mark is shown")
        let outcome = r.radio.alignRTTY(squelchOpen: true, offsetHz: 23.6)
        XCTAssertEqual(outcome, .tuned(fromHz: mark, toHz: mark - 24))
        XCTAssertEqual(r.driver.frequencies, [Self.dial - 24], "the dial for that mark")
        XCTAssertTrue(r.driver.calls.isEmpty, "nothing keyed")
    }

    /// A radio that shows the mark and says its audio runs on the lower
    /// sideband: Align moves the shown mark down by the offset, and that
    /// number is what the radio is sent.
    func testAlignWhereTheMarkIsTheDialOnTheLowerSense() {
        let driver = StreamDriver()
        driver.rttyDialRelation = .markIsDial(audio: .lower)
        let r = rig(driver)
        XCTAssertEqual(r.radio.radioState?.frequencyHz, Self.dial, "precondition: the dial is the mark")
        XCTAssertEqual(r.radio.alignRTTY(squelchOpen: true, offsetHz: 23.6),
                       .tuned(fromHz: Self.dial, toHz: Self.dial - 24))
        XCTAssertEqual(r.driver.frequencies, [Self.dial - 24])
        XCTAssertTrue(r.driver.calls.isEmpty, "nothing keyed")
    }

    func testAlignWhereTheMarkIsTheDialOnTheUpperSense() {
        let driver = StreamDriver()
        driver.rttyDialRelation = .markIsDial(audio: .upper)
        let r = rig(driver)
        XCTAssertEqual(r.radio.alignRTTY(squelchOpen: true, offsetHz: 23.6),
                       .tuned(fromHz: Self.dial, toHz: Self.dial + 24))
        XCTAssertEqual(r.driver.frequencies, [Self.dial + 24])
    }

    /// Where the radio shows the mark and does not say which way its audio
    /// runs, Align cannot know which way to move: refused, nothing sent.
    func testAlignWhereTheMarkIsTheDialWithNoStatedSenseIsRefused() {
        let driver = StreamDriver()
        driver.rttyDialRelation = .markIsDial(audio: nil)
        let r = rig(driver)
        XCTAssertEqual(r.radio.alignRTTY(squelchOpen: true, offsetHz: 23.6),
                       .refused(RadioController.alignUnknownSenseReason))
        XCTAssertTrue(r.driver.frequencies.isEmpty)
    }

    func testAlignDoesNothingWithTheSquelchShut() {
        let r = rig()
        XCTAssertEqual(r.radio.alignRTTY(squelchOpen: false, offsetHz: 23.6),
                       .refused(RadioController.alignNoSignalReason))
        XCTAssertTrue(r.driver.frequencies.isEmpty)
    }

    func testAlignDoesNothingOnTune() {
        let r = rig()
        XCTAssertEqual(r.radio.alignRTTY(squelchOpen: true, offsetHz: 0.4),
                       .refused(RadioController.alignOnTuneReason))
        XCTAssertTrue(r.driver.frequencies.isEmpty)
    }

    /// Every QSY stops a message on the air, so Align mid-message is refused
    /// and the message goes on, keyed, untouched.
    func testAlignMidMessageLeavesTheMessageAlone() {
        let r = rig()
        r.radio.sendRTTY("CQ RU KE5CW KE5CW", settings: r.settings)
        XCTAssertTrue(r.radio.rttyIsSending)
        XCTAssertEqual(r.radio.alignRTTY(squelchOpen: true, offsetHz: 23.6),
                       .refused(RadioController.alignSendingReason))
        XCTAssertTrue(r.driver.frequencies.isEmpty, "no QSY")
        XCTAssertEqual(r.driver.calls, [.transmit], "the message is not stopped")
        XCTAssertTrue(r.driver.keyed)
        XCTAssertTrue(r.radio.rttyIsSending)
    }

    func testAlignOutsideRTTYIsRefused() {
        let radio = RadioController()
        XCTAssertEqual(radio.alignRTTY(squelchOpen: true, offsetHz: 23.6),
                       .refused(RadioController.alignNotRTTYReason))
    }
}
