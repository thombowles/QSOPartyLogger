import XCTest
@testable import QSOPartyLogger

/// RTTY on a radio with no audio stream of its own: the tones this app makes
/// go out through a sound card, keyed the way a phone recording is — CAT PTT
/// around them, or VOX — sharing the recordings' output device, PTT choice
/// and lead, never their level (design 2026-12-09, "Transmit"; Article 11 as
/// amended 2026-12-09). Over a fake player and a fake driver that records
/// every key: no audio device is opened and nothing is keyed but by a send.
@MainActor
final class RadioControllerRTTYSoundCardTests: XCTestCase {

    typealias FakePlayer = RadioControllerRecordingTests.FakePlayer

    /// A radio keyed over CAT that states its RTTY tones and hands over no
    /// audio stream.
    final class CATDriver: TransmitControlCapable, RTTYTonesCapable, @unchecked Sendable {
        private let lock = NSLock()
        var onStateChange: (@Sendable (RadioState) -> Void)?
        var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
        var rttyDialRelation: RTTYDialRelation? = .markBelowDial(hz: 2125)
        var rttyTones = RTTYTones.lowerSideband
        var rttySendRefusal: String?
        var rttyToneLevel: Double?
        private var _keys: [Bool] = []
        var keys: [Bool] { lock.withLock { _keys } }
        func start(transport: any SerialTransport) {}
        func stop() {}
        func setFrequency(hz: Int) {}
        func setMode(rawMode: String) {}
        func setKeyerSpeed(wpm: Int) {}
        func setTransmit(_ on: Bool) { lock.withLock { _keys.append(on) } }
    }

    /// A radio that states its tones and can be keyed by nothing but VOX.
    final class VOXOnlyDriver: RTTYTonesCapable, @unchecked Sendable {
        var onStateChange: (@Sendable (RadioState) -> Void)?
        var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
        var rttyDialRelation: RTTYDialRelation? = .markBelowDial(hz: 2125)
        var rttyTones = RTTYTones.lowerSideband
        var rttySendRefusal: String?
        var rttyUnreadyReason: String?
        func start(transport: any SerialTransport) {}
        func stop() {}
        func setFrequency(hz: Int) {}
        func setMode(rawMode: String) {}
        func setKeyerSpeed(wpm: Int) {}
    }

    static let dial = 14_087_125

    private struct Rig {
        let radio: RadioController
        let store: RTTYStore
        let settings: AppSettings
        /// Every player the controller built, in order.
        let players: Players
    }

    final class Players {
        var all: [FakePlayer] = []
        var last: FakePlayer? { all.last }
    }

    /// A scratch suite, never the operator's preferences: output "codec",
    /// PTT over CAT, lead 120 ms, RTTY level 25 %, phone level 60 %.
    private func makeSettings() -> AppSettings {
        let suite = "RadioControllerRTTYSoundCardTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let s = AppSettings(defaults: defaults)
        s.radioID = "elecraft-k3"
        s.portPath = "/dev/null"
        s.voiceOutputDeviceUID = "codec"
        s.voicePTT = .radioCommand
        s.voicePTTLeadMs = 120
        s.voiceLevel = 0.6
        s.rttyLevel = 0.25
        return s
    }

    /// Connected to `driver`, in the lower data mode, the station in RTTY:
    /// the pane shows.
    private func rig(_ driver: any RadioDriver = CATDriver(), settings: AppSettings? = nil) -> Rig {
        let radio = RadioController()
        radio.makeDriver = { _ in driver }
        radio.resolveOutputDevice = { $0 == "codec" ? "USB Audio CODEC" : nil }
        radio.audioInputDeviceID = { _ in nil }
        radio.watchAudioDevices = { _ in NSObject() }
        let players = Players()
        radio.makeVoicePlayer = {
            let player = FakePlayer()
            players.all.append(player)
            return player
        }
        let store = RTTYStore()
        radio.rttyStore = store
        let settings = settings ?? makeSettings()
        radio.connect(settings: settings)
        radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "RTTY",
                                              isTransmitting: false, dataSideband: .lower))
        XCTAssertTrue(radio.rttyPaneShows, "precondition: the pane shows")
        addTeardownBlock { @MainActor in radio.disconnect() }
        return Rig(radio: radio, store: store, settings: settings, players: players)
    }

    /// The player's events hop to the main actor through a Task.
    private func settle(until condition: @escaping @MainActor () -> Bool) async {
        for _ in 0..<50 where !condition() {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    // MARK: Ready, and why not

    func testReadyOnASoundCardRadioWithAnOutputChosen() {
        let r = rig()
        XCTAssertEqual(r.radio.voicePathStatus, .readyOverDevice(name: "USB Audio CODEC"))
        XCTAssertEqual(r.radio.rttyStatus, .ready)
        // The phone source is not consulted.
        r.settings.phoneMessageSource = .radioMemories
        r.radio.refreshVoicePath(settings: r.settings)
        XCTAssertEqual(r.radio.rttyStatus, .ready)
    }

    func testNoOutputChosenSaysSo() {
        let settings = makeSettings()
        settings.voiceOutputDeviceUID = nil
        let r = rig(settings: settings)
        XCTAssertEqual(r.radio.rttyStatus, .notReady(reason: RadioController.chooseOutputReason))
        r.radio.sendRTTY("CQ", settings: r.settings)
        XCTAssertTrue(r.players.all.isEmpty, "nothing is played")
    }

    func testVOXIsAWayToKey() {
        let settings = makeSettings()
        settings.voicePTT = .vox
        let r = rig(VOXOnlyDriver(), settings: settings)
        XCTAssertEqual(r.radio.rttyStatus, .ready)
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        XCTAssertEqual(r.players.all.count, 1)
        XCTAssertNil(r.players.last?.keyRadio, "VOX: nothing keys the radio")
        XCTAssertFalse(r.players.last?.plays.first?.keysRadio ?? true)
    }

    /// A radio that states tones, keyed by nothing the app has, with PTT
    /// over CAT chosen: no way to key it.
    func testARadioThatCannotBeKeyedTakesNoTones() {
        let r = rig(VOXOnlyDriver())
        XCTAssertEqual(r.radio.rttyStatus, .notReady(reason: "This radio takes no RTTY tones from this Mac."))
        XCTAssertEqual(RadioController.rttyNoStreamReason, "This radio takes no RTTY tones from this Mac.")
    }

    /// Review Minor 4: one predicate decides the sound-card road, for the
    /// send as for the RTTY tab's rows. A radio that hands over its receive
    /// audio but takes no transmit stream is not a sound-card radio: with
    /// VOX and an output chosen it still takes no tones through the Mac's
    /// sound card, and the tab shows it no device rows.
    func testARadioThatHandsOverItsReceiveAudioNeverSendsThroughASoundCard() {
        let settings = makeSettings()
        settings.voicePTT = .vox
        let driver = RadioControllerRTTYTests.RTTYDriver()
        driver.rttyDialRelation = .markBelowDial(hz: 2125)
        let r = rig(driver, settings: settings)
        XCTAssertFalse(r.radio.rttyHearsThroughASoundCard, "no rows on the RTTY tab")
        XCTAssertEqual(r.radio.rttyStatus, .notReady(reason: RadioController.rttyNoStreamReason))
        r.radio.sendRTTY("CQ", settings: r.settings)
        XCTAssertTrue(r.players.all.isEmpty, "nothing played through the Mac")
    }

    /// A radio heard through a sound card whose driver refuses tones —
    /// sending through it not yet proven on the air — takes none by any key:
    /// not by VOX with an output chosen, not by CAT. Its words are the
    /// reason, and the pane still shows.
    func testARadioThatRefusesTonesTakesNoneByVOXOrCAT() {
        let why = "Sending RTTY through this radio is not tried yet."
        let settings = makeSettings()
        settings.voicePTT = .vox
        let vox = VOXOnlyDriver()
        vox.rttySendRefusal = why
        let r = rig(vox, settings: settings)
        XCTAssertEqual(r.radio.voicePathStatus, .readyOverDevice(name: "USB Audio CODEC"),
                       "precondition: the sound-card road is otherwise ready")
        XCTAssertTrue(r.radio.rttyHearsThroughASoundCard, "it is still heard")
        XCTAssertTrue(r.radio.rttyPaneShows)
        XCTAssertEqual(r.radio.rttyStatus, .notReady(reason: why))
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        XCTAssertTrue(r.players.all.isEmpty, "nothing played toward the radio")

        let cat = CATDriver()
        cat.rttySendRefusal = why
        let c = rig(cat)
        XCTAssertEqual(c.radio.rttyStatus, .notReady(reason: why))
        c.radio.sendRTTY("CQ TEST", settings: c.settings)
        XCTAssertTrue(c.players.all.isEmpty)
        XCTAssertEqual(cat.keys, [], "nothing keyed")
    }

    /// Review Important 1: a radio that refuses tones and is also on a
    /// setting its relation cannot be stated on (the wrong sideband, say)
    /// gives the setting to change first — that is what the operator can do
    /// now. The refusal is said only once the radio is otherwise ready.
    func testARefusingRadioOnTheWrongSettingSaysWhatToChangeFirst() {
        let refusal = "Sending RTTY through this radio is not tried yet."
        let change = "Set the radio's sideband to USB."
        let settings = makeSettings()
        settings.voicePTT = .vox
        let vox = VOXOnlyDriver()
        vox.rttySendRefusal = refusal
        let r = rig(vox, settings: settings)
        vox.rttyDialRelation = nil
        vox.rttyUnreadyReason = change
        r.radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "RTTY",
                                                isTransmitting: false, dataSideband: .lower))
        XCTAssertFalse(r.radio.rttyPaneShows, "precondition: the relation is withheld")
        XCTAssertEqual(r.radio.rttyStatus, .notReady(reason: change))
        vox.rttyDialRelation = .markBelowDial(hz: 2125)
        vox.rttyUnreadyReason = nil
        r.radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "RTTY",
                                                isTransmitting: false, dataSideband: .lower))
        XCTAssertEqual(r.radio.rttyStatus, .notReady(reason: refusal), "otherwise ready: the refusal")
    }

    /// The default says nothing: a driver that never refuses sends as before.
    func testADriverThatSaysNothingRefusesNothing() {
        XCTAssertNil((VOXOnlyDriver() as any RTTYTonesCapable).rttySendRefusal)
        let settings = makeSettings()
        settings.voicePTT = .vox
        let r = rig(VOXOnlyDriver(), settings: settings)
        XCTAssertEqual(r.radio.rttyStatus, .ready)
    }

    // MARK: Sending

    /// A radio that keys on the tones' level is given the level it states,
    /// not the operator's — whose range stops at half of full scale, below
    /// what such a radio keys at (a QMX flashed its "E", 2026-12-17).
    func testARadioThatStatesItsLevelIsSentThatLevel() throws {
        let driver = CATDriver()
        driver.rttyToneLevel = 0.9
        let r = rig(driver)
        XCTAssertEqual(r.radio.rttyRadioLevel, 0.9)
        r.radio.sendRTTY("CQ TEST KE5CW", settings: r.settings)
        let play = try XCTUnwrap(r.players.last?.plays.first)
        XCTAssertEqual(play.audio, RTTYSender.clip(for: "CQ TEST KE5CW", sampleRate: 48_000, tones: .lowerSideband)
            .scaled(by: 0.9))
        XCTAssertEqual(RTTYSendControls.radioLevelText(0.9), "90 %, set for this radio")
    }

    /// Every other radio: the operator's level, as before.
    func testARadioThatStatesNoLevelHasNone() {
        XCTAssertNil((VOXOnlyDriver() as any RTTYTonesCapable).rttyToneLevel)
        XCTAssertNil(rig().radio.rttyRadioLevel)
    }

    func testASendPlaysTonesAtTheDevicesRateAndKeysOverCAT() throws {
        let driver = CATDriver()
        let r = rig(driver)
        r.radio.sendRTTY("CQ TEST KE5CW", settings: r.settings)
        let player = try XCTUnwrap(r.players.last)
        let play = try XCTUnwrap(player.plays.first)
        XCTAssertEqual(play.audio, RTTYSender.clip(for: "CQ TEST KE5CW", sampleRate: 48_000, tones: .lowerSideband)
            .scaled(by: 0.25))
        XCTAssertEqual(play.gain, 1, "the level is in the clip, not the phone level")
        XCTAssertEqual(play.deviceUID, "codec")
        XCTAssertEqual(play.leadMs, 120)
        XCTAssertEqual(play.tailMs, 100)
        XCTAssertTrue(play.keysRadio)
        XCTAssertEqual(driver.keys, [], "the player keys, not the send")
        player.keyRadio?(true)
        player.keyRadio?(false)
        XCTAssertEqual(driver.keys, [true, false])
        XCTAssertTrue(r.radio.rttyIsSending)
        XCTAssertTrue(r.store.isTransmitting)
        XCTAssertEqual(r.radio.nowSending, "CQ TEST KE5CW")
    }

    /// The radio's own tones: what the driver states, not the default pair.
    func testTheDriversTonesAreTheOnesMade() throws {
        let driver = CATDriver()
        driver.rttyTones = RTTYTones(mark: 2295, space: 2125)
        let r = rig(driver)
        r.radio.sendRTTY("RY", settings: r.settings)
        let play = try XCTUnwrap(r.players.last?.plays.first)
        XCTAssertEqual(play.audio, RTTYSender.clip(for: "RY", sampleRate: 48_000, tones: driver.rttyTones).scaled(by: 0.25))
    }

    func testTheMessageEndsOnThePlayersRealFinish() async throws {
        let r = rig()
        r.radio.sendRTTY("CQ", settings: r.settings)
        let player = try XCTUnwrap(r.players.last)
        player.onEvent?(.started)
        await settle { false }
        XCTAssertTrue(r.radio.rttyIsSending, "started is not the end")
        player.onEvent?(.finished)
        await settle { !r.radio.rttyIsSending }
        XCTAssertFalse(r.radio.rttyIsSending)
        XCTAssertFalse(r.store.isTransmitting)
        XCTAssertNil(r.radio.nowSending)
    }

    /// A queued message goes on the first one's real end, with the output,
    /// PTT and lead in force when it was asked for.
    func testASecondSendWaitsAndStartsOnFinished() async throws {
        let r = rig()
        r.radio.sendRTTY("CQ", settings: r.settings)
        r.settings.voicePTTLeadMs = 300
        r.radio.sendRTTY("TU", settings: r.settings)
        r.settings.voicePTTLeadMs = 50
        XCTAssertEqual(r.players.all.count, 1)
        XCTAssertTrue(r.radio.rttyHasQueued)
        r.players.last?.onEvent?(.finished)
        await settle { r.players.all.count == 2 }
        let second = try XCTUnwrap(r.players.last?.plays.first)
        XCTAssertEqual(second.audio, RTTYSender.clip(for: "TU", sampleRate: 48_000, tones: .lowerSideband).scaled(by: 0.25))
        XCTAssertEqual(second.leadMs, 300, "the lead in force when it was asked for")
        XCTAssertFalse(r.radio.rttyHasQueued)
        XCTAssertTrue(r.radio.rttyIsSending)
    }

    /// Review Minor 9: the queued message keeps the output device and PTT,
    /// not only the lead, in force when its key was pressed.
    func testAQueuedSendKeepsTheDeviceAndPTTItWasAskedWith() async throws {
        let driver = CATDriver()
        let r = rig(driver)
        r.radio.sendRTTY("CQ", settings: r.settings)
        r.radio.sendRTTY("TU", settings: r.settings)        // asked for: codec, over CAT
        r.settings.voiceOutputDeviceUID = "other"
        r.settings.voicePTT = .vox
        r.players.last?.onEvent?(.finished)
        await settle { r.players.all.count == 2 }
        let second = try XCTUnwrap(r.players.last?.plays.first)
        XCTAssertEqual(second.deviceUID, "codec", "the output in force when it was asked for")
        XCTAssertTrue(second.keysRadio, "keyed over CAT, as asked for")
        r.players.last?.keyRadio?(true)
        XCTAssertEqual(driver.keys, [true])
    }

    /// Review Minor 9: the player fails on this road (the output device
    /// gone, or the watchdog finding it so). The radio is unkeyed — the
    /// player does that before it reports — the waiting message is dropped,
    /// the radio bar says why, and whoever waits (repeat CQ) moves on.
    func testAPlayerFailureEndsTheMessageDropsTheQueueAndSaysWhy() async throws {
        let driver = CATDriver()
        let r = rig(driver)
        r.radio.sendRTTY("CQ", settings: r.settings)
        r.radio.sendRTTY("TU", settings: r.settings)
        let player = try XCTUnwrap(r.players.last)
        player.keyRadio?(true)
        player.onEvent?(.started)
        let waiting = Task { await r.radio.waitUntilRTTYIdle() }
        await settle { false }
        // What VoicePlayer does on a failure: unkey, then report.
        player.keyRadio?(false)
        player.onEvent?(.failed(VoicePlayer.outputLostReason))
        let end = await waiting.value
        XCTAssertEqual(end, .notFinished)
        XCTAssertEqual(driver.keys, [true, false])
        XCTAssertFalse(r.radio.rttyIsSending)
        XCTAssertFalse(r.radio.rttyHasQueued, "the waiting message is dropped")
        XCTAssertFalse(r.store.isTransmitting, "the pane decodes again")
        XCTAssertNil(r.radio.nowSending)
        XCTAssertEqual(r.players.all.count, 1, "the waiting message never played")
        XCTAssertEqual(r.radio.lastError?.summary, "RTTY message not sent")
        XCTAssertEqual(r.radio.lastError?.detail,
                       "The RTTY message did not go out, and the radio is unkeyed: The radio's audio output went away.")
    }

    func testEscStopsThePlayerAndEmptiesTheQueue() throws {
        let r = rig()
        r.radio.sendRTTY("CQ", settings: r.settings)
        r.radio.sendRTTY("TU", settings: r.settings)
        let player = try XCTUnwrap(r.players.last)
        r.radio.abortTransmission(settings: r.settings)
        XCTAssertEqual(player.stops, 1)
        XCTAssertFalse(r.radio.rttyIsSending)
        XCTAssertFalse(r.radio.rttyHasQueued)
        XCTAssertFalse(r.store.isTransmitting)
        XCTAssertNil(r.radio.nowSending)
        XCTAssertEqual(r.players.all.count, 1, "nothing else played")
    }

    /// The message before, stopped, reports its stop late: the one on the
    /// air now is not ended by it.
    func testALateStopFromTheMessageBeforeIsIgnored() async throws {
        let r = rig()
        r.radio.sendRTTY("CQ", settings: r.settings)
        let first = try XCTUnwrap(r.players.last)
        r.radio.abortTransmission(settings: r.settings)
        r.radio.sendRTTY("TU", settings: r.settings)
        XCTAssertEqual(r.players.all.count, 2)
        first.onEvent?(.stopped)
        first.onEvent?(.finished)
        await settle { false }
        XCTAssertTrue(r.radio.rttyIsSending)
        XCTAssertEqual(r.radio.nowSending, "TU")
    }

    // MARK: Beside recordings

    func testARecordingTakesTheKeyFromRTTY() async throws {
        let r = rig()
        r.radio.sendRTTY("CQ", settings: r.settings)
        let rtty = try XCTUnwrap(r.players.last)
        // A recording keys only in a voice mode; this fake states its RTTY
        // relation in any mode, so the tones stay up.
        RadioControllerRecordingTests.inAVoiceMode(r.radio)
        r.radio.playRecording(VoiceAudio(sampleRate: 48_000, samples: [0.5, 0.25]),
                              caption: "M1 CQ", settings: r.settings)
        XCTAssertEqual(rtty.stops, 1, "the tones stop")
        XCTAssertFalse(r.radio.rttyIsSending)
        XCTAssertFalse(r.store.isTransmitting)
        XCTAssertEqual(r.players.all.count, 2)
        let recording = try XCTUnwrap(r.players.last?.plays.first)
        XCTAssertEqual(recording.gain, 0.6, "the recording plays at the phone level")
        XCTAssertEqual(r.radio.nowSending, "M1 CQ")
        XCTAssertTrue(r.radio.isVoicePlaying)
    }

    /// RTTY's player is its own: its late word does not end a recording
    /// playing since, and an RTTY message is not ended by the recordings'
    /// bookkeeping.
    func testRTTYDoesNotEndARecordingsBookkeeping() async throws {
        let r = rig()
        r.radio.sendRTTY("CQ", settings: r.settings)
        let rtty = try XCTUnwrap(r.players.last)
        // A recording's late word, while RTTY is on the air: RTTY stays.
        r.radio.recordingDidReport(.finished, generation: 0)
        XCTAssertTrue(r.radio.rttyIsSending)
        XCTAssertEqual(rtty.stops, 0)

        rtty.onEvent?(.finished)
        await settle { !r.radio.rttyIsSending }
        // A recording keys only in a voice mode; this fake states its RTTY
        // relation in any mode, so the tones stay up.
        RadioControllerRecordingTests.inAVoiceMode(r.radio)
        r.radio.playRecording(VoiceAudio(sampleRate: 48_000, samples: [0.5]), caption: "M2 TU", settings: r.settings)
        rtty.onEvent?(.stopped)
        rtty.onEvent?(.finished)
        await settle { false }
        XCTAssertTrue(r.radio.isVoicePlaying, "the recording plays on")
        XCTAssertEqual(r.radio.nowSending, "M2 TU")
        XCTAssertEqual(r.players.all.last?.stops, 0)
    }

    // MARK: Never by itself

    func testNothingIsPlayedOnConnectOrWhenThePaneShows() {
        let driver = CATDriver()
        let r = rig(driver)
        r.store.update(showing: true, source: r.radio.rttyReceiveSource, reason: r.radio.rttyReceiveUnreadyReason)
        r.radio.refreshVoicePath(settings: r.settings)
        r.radio.refreshRTTYPath(settings: r.settings)
        XCTAssertTrue(r.players.all.isEmpty)
        XCTAssertEqual(driver.keys, [])
        XCTAssertFalse(r.radio.rttyIsSending)
        r.store.update(showing: false, source: nil, reason: "test over")
    }
}
