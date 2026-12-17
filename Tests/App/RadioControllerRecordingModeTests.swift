import XCTest
@testable import QSOPartyLogger

/// A phone recording is played, and the radio keyed around it, only while the
/// radio reports a voice mode (the operator, 2026-12-17: "Build the gate";
/// Article 11 as amended that day). Every road a recording takes — a sound
/// card keyed over CAT, a sound card and the radio's VOX, the radio's own
/// audio stream — is refused in CW, in a data mode and before any mode is
/// reported, with the reason in words that say what to change; a mode change
/// under a recording on the air takes it off and unkeys once. Over fakes: no
/// audio device is opened and no radio is keyed.
@MainActor
final class RadioControllerRecordingModeTests: XCTestCase {

    typealias FakePlayer = RadioControllerRecordingTests.FakePlayer
    typealias CATDriver = RadioControllerRTTYSoundCardTests.CATDriver
    typealias VOXOnlyDriver = RadioControllerRTTYSoundCardTests.VOXOnlyDriver
    typealias StreamDriver = RadioControllerRTTYSendTests.StreamDriver
    typealias FakeOutput = VoicePlayerSequenceTests.FakeOutput
    typealias ManualScheduler = VoicePlayerSequenceTests.ManualScheduler

    static let dial = 14_250_000
    private let clip = VoiceAudio(sampleRate: 48_000, samples: [0.5, 0.25])

    /// A scratch suite, never the operator's preferences: output "codec",
    /// PTT as given.
    private func makeSettings(ptt: VoicePTTMode = .radioCommand) -> AppSettings {
        let suite = "RadioControllerRecordingModeTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let s = AppSettings(defaults: defaults)
        s.radioID = "elecraft-k3"
        s.portPath = "/dev/null"
        s.voiceOutputDeviceUID = "codec"
        s.voicePTT = ptt
        s.voicePTTLeadMs = 120
        s.voiceLevel = 0.6
        return s
    }

    private func connect(_ driver: any RadioDriver, settings: AppSettings,
                         player: @escaping () -> any VoicePlaying) -> RadioController {
        let radio = RadioController()
        radio.makeDriver = { _ in driver }
        radio.resolveOutputDevice = { $0 == "codec" ? "USB Audio CODEC" : nil }
        radio.audioInputDeviceID = { _ in nil }
        radio.watchAudioDevices = { _ in NSObject() }
        radio.makeVoicePlayer = player
        radio.connect(settings: settings)
        addTeardownBlock { @MainActor in radio.disconnect() }
        return radio
    }

    private func report(_ radio: RadioController, _ mode: String) {
        radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: mode, isTransmitting: false))
    }

    private func settle(until condition: @escaping @MainActor () -> Bool) async {
        for _ in 0..<50 where !condition() {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    // MARK: The reason

    func testTheReasonSaysWhatToChange() {
        XCTAssertEqual(
            RadioController.recordingModeReason(rawMode: "CW"),
            "The radio is in CW — recordings are sent in a voice mode. Type SSB, AM or FM in the call field to select one.")
        XCTAssertEqual(
            RadioController.recordingModeReason(rawMode: "RTTY"),
            "The radio is in RTTY — recordings are sent in a voice mode. Type SSB, AM or FM in the call field to select one.")
        XCTAssertEqual(RadioController.recordingModeReason(rawMode: nil),
                       RadioController.recordingModeNotReportedReason)
        XCTAssertEqual(RadioController.recordingModeNotReportedReason,
                       "The radio has not said which mode it is in yet — recordings are sent only in a voice mode.")
        for voice in ["USB", "LSB", "AM", "FM", "usb"] {
            XCTAssertNil(RadioController.recordingModeReason(rawMode: voice), voice)
        }
    }

    // MARK: A sound card keyed over CAT

    func testInCWARecordingIsNeitherPlayedNorKeyed() {
        let driver = CATDriver()
        let player = FakePlayer()
        let radio = connect(driver, settings: makeSettings(), player: { player })
        report(radio, "CW")
        XCTAssertEqual(radio.voicePathStatus, .readyOverDevice(name: "USB Audio CODEC"),
                       "the road itself is set up; the mode is what withholds it")
        XCTAssertEqual(radio.recordingModeUnreadyReason, RadioController.recordingModeReason(rawMode: "CW"))
        XCTAssertFalse(radio.recordingsCanKey)

        radio.playRecording(clip, caption: "M1 CQ", settings: makeSettings())
        XCTAssertTrue(player.plays.isEmpty, "no audio leaves the Mac")
        XCTAssertEqual(driver.keys, [], "the radio is not keyed")
        XCTAssertNil(radio.nowSending)
        XCTAssertFalse(radio.isVoicePlaying)
    }

    func testInADataModeARecordingIsNeitherPlayedNorKeyed() {
        let driver = CATDriver()
        let player = FakePlayer()
        let radio = connect(driver, settings: makeSettings(), player: { player })
        report(radio, "RTTY")
        XCTAssertEqual(radio.recordingModeUnreadyReason, RadioController.recordingModeReason(rawMode: "RTTY"))
        radio.playRecording(clip, caption: "M1 CQ", settings: makeSettings())
        XCTAssertTrue(player.plays.isEmpty)
        XCTAssertEqual(driver.keys, [])
        XCTAssertNil(radio.nowSending)
    }

    func testBeforeAnyModeIsReportedARecordingIsNeitherPlayedNorKeyed() {
        let driver = CATDriver()
        let player = FakePlayer()
        let radio = connect(driver, settings: makeSettings(), player: { player })
        XCTAssertNil(radio.radioState, "precondition: nothing reported yet")
        XCTAssertEqual(radio.recordingModeUnreadyReason, RadioController.recordingModeNotReportedReason)
        radio.playRecording(clip, caption: "M1 CQ", settings: makeSettings())
        XCTAssertTrue(player.plays.isEmpty)
        XCTAssertEqual(driver.keys, [])
        XCTAssertNil(radio.nowSending)
    }

    func testInEachVoiceModeTheRecordingPlaysAndKeys() {
        for mode in ["USB", "LSB", "AM", "FM"] {
            let driver = CATDriver()
            let player = FakePlayer()
            let settings = makeSettings()
            let radio = connect(driver, settings: settings, player: { player })
            report(radio, mode)
            XCTAssertNil(radio.recordingModeUnreadyReason, mode)
            XCTAssertTrue(radio.recordingsCanKey, mode)
            radio.playRecording(clip, caption: "M1 CQ", settings: settings)
            XCTAssertEqual(player.plays.count, 1, mode)
            XCTAssertEqual(player.plays.first?.keysRadio, true, "\(mode): the player keys through the driver")
            XCTAssertEqual(radio.nowSending, "M1 CQ", mode)
        }
    }

    /// The road's own reason comes first: a path with no device says to
    /// choose one, and the mode adds nothing to it.
    func testAPathNotSetUpKeepsItsOwnReason() {
        let settings = makeSettings()
        settings.voiceOutputDeviceUID = nil
        let radio = connect(CATDriver(), settings: settings, player: { FakePlayer() })
        report(radio, "CW")
        XCTAssertEqual(radio.voicePathStatus, .notReady(reason: RadioController.chooseOutputReason))
        XCTAssertNil(radio.recordingModeUnreadyReason)
        XCTAssertFalse(radio.recordingsCanKey)
    }

    // MARK: A sound card and the radio's VOX

    /// VOX keys on the audio itself, so withholding the key means playing
    /// nothing at all.
    func testOnVOXNoAudioLeavesTheMacOutsideAVoiceMode() {
        let player = FakePlayer()
        let settings = makeSettings(ptt: .vox)
        let radio = connect(VOXOnlyDriver(), settings: settings, player: { player })
        report(radio, "CW")
        XCTAssertEqual(radio.voicePathStatus, .readyOverDevice(name: "USB Audio CODEC"))
        radio.playRecording(clip, caption: "M1 CQ", settings: settings)
        XCTAssertTrue(player.plays.isEmpty)
        report(radio, "USB")
        radio.playRecording(clip, caption: "M1 CQ", settings: settings)
        XCTAssertEqual(player.plays.count, 1)
        XCTAssertEqual(player.plays.first?.keysRadio, false, "VOX: no key closure")
    }

    // MARK: The radio's own audio stream

    func testTheStreamCarriesNothingOutsideAVoiceMode() {
        let driver = StreamDriver()
        let settings = makeSettings()
        let radio = connect(driver, settings: settings, player: { FakePlayer() })
        XCTAssertEqual(radio.voicePathStatus, .readyOverNetwork)
        radio.playRecording(clip, caption: "M1 CQ", settings: settings)
        report(radio, "CW")
        radio.playRecording(clip, caption: "M1 CQ", settings: settings)
        report(radio, "RTTY")
        radio.playRecording(clip, caption: "M1 CQ", settings: settings)
        XCTAssertFalse(driver.calls.contains(.transmit), "calls: \(driver.calls)")
        XCTAssertFalse(driver.keyed)

        report(radio, "LSB")
        radio.playRecording(clip, caption: "M1 CQ", settings: settings)
        XCTAssertEqual(driver.calls.filter { $0 == .transmit }.count, 1)
    }

    // MARK: The mode changes under a recording on the air

    /// The real player, so the unkey is the one the player writes: once.
    func testAModeChangeMidRecordingStopsItAndUnkeysOnce() async {
        let driver = CATDriver()
        let out = FakeOutput(), clock = ManualScheduler(), watchdog = ManualScheduler()
        let settings = makeSettings()
        let radio = connect(driver, settings: settings, player: {
            VoicePlayer(output: out, schedule: clock.schedule, watchdog: watchdog.schedule)
        })
        report(radio, "USB")
        radio.playRecording(clip, caption: "M1 CQ", settings: settings)
        XCTAssertEqual(driver.keys, [true])
        clock.fireNext()                                     // the lead: the clip starts
        XCTAssertEqual(out.started.count, 1)

        report(radio, "CW")
        XCTAssertEqual(driver.keys, [true, false], "unkeyed at once")
        XCTAssertEqual(out.stops, 1, "the audio stops")
        XCTAssertFalse(radio.isVoicePlaying)
        XCTAssertNil(radio.nowSending)

        report(radio, "CW")
        report(radio, "RTTY")
        out.completion?(true)
        await settle { false }
        XCTAssertEqual(driver.keys, [true, false], "once, whatever follows")
        XCTAssertEqual(out.stops, 1)
        XCTAssertNil(radio.nowSending)
    }

    func testAModeChangeMidStreamStopsTheStreamOnce() async {
        let driver = StreamDriver()
        let settings = makeSettings()
        let radio = connect(driver, settings: settings, player: { FakePlayer() })
        report(radio, "USB")
        radio.playRecording(clip, caption: "M1 CQ", settings: settings)
        XCTAssertTrue(driver.keyed)
        report(radio, "RTTY")
        XCTAssertFalse(driver.keyed)
        XCTAssertEqual(driver.calls, [.transmit, .stopTransmit])
        report(radio, "CW")
        await settle { false }
        XCTAssertEqual(driver.calls, [.transmit, .stopTransmit], "once")
        XCTAssertFalse(radio.isVoicePlaying)
        XCTAssertNil(radio.nowSending)
    }

    /// One voice mode for another is still a voice mode: the recording plays on.
    func testAChangeBetweenVoiceModesLeavesTheRecordingOnTheAir() {
        let driver = CATDriver()
        let player = FakePlayer()
        let settings = makeSettings()
        let radio = connect(driver, settings: settings, player: { player })
        report(radio, "USB")
        radio.playRecording(clip, caption: "M1 CQ", settings: settings)
        report(radio, "LSB")
        report(radio, "AM")
        XCTAssertEqual(player.stops, 0)
        XCTAssertTrue(radio.isVoicePlaying)
        XCTAssertEqual(radio.nowSending, "M1 CQ")
    }

    // MARK: No radio

    /// With no radio connected nothing is different from before the gate: no
    /// reason, and nothing played.
    func testWithNoRadioConnectedNothingChanges() {
        let radio = RadioController()
        let player = FakePlayer()
        radio.makeVoicePlayer = { player }
        XCTAssertNil(radio.recordingModeUnreadyReason)
        XCTAssertEqual(radio.voicePathStatus, .unsupported)
        radio.playRecording(clip, caption: "M1 CQ", settings: makeSettings())
        XCTAssertTrue(player.plays.isEmpty)
        XCTAssertNil(radio.nowSending)
    }
}
