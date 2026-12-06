import XCTest
@testable import QSOPartyLogger

/// A transmit the app relays for a linked program (Article 11, amended
/// 2026-12-06): keyed only by an explicit call, never by connecting; Esc and
/// a disconnect end it before the driver goes; unkeying when nothing is held
/// sends nothing; and anything else the app puts on the air takes the key
/// from it, so a held key never outlives its owner.
///
/// The harness is `RadioControllerRecordingTests`' — a serial radio on
/// `/dev/null` — with `makeDriver` handing in a fake that records every
/// `setTransmit`, since a real driver's bytes vanish into `/dev/null`.
@MainActor
final class RadioControllerRelayedTransmitTests: XCTestCase {

    /// Keyable over CAT: records what it was told.
    final class KeyableDriver: TransmitControlCapable, @unchecked Sendable {
        var onStateChange: (@Sendable (RadioState) -> Void)?
        var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
        var transmits: [Bool] = []
        var frequencies: [Int] = []
        func start(transport: any SerialTransport) {}
        func stop() {}
        func setFrequency(hz: Int) { frequencies.append(hz) }
        func setMode(rawMode: String) {}
        func setKeyerSpeed(wpm: Int) {}
        func setTransmit(_ on: Bool) { transmits.append(on) }
    }

    /// A radio the app cannot key over CAT.
    final class PlainDriver: RadioDriver, @unchecked Sendable {
        var onStateChange: (@Sendable (RadioState) -> Void)?
        var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
        func start(transport: any SerialTransport) {}
        func stop() {}
        func setFrequency(hz: Int) {}
        func setMode(rawMode: String) {}
        func setKeyerSpeed(wpm: Int) {}
    }

    private func makeSettings() -> AppSettings {
        let s = AppSettings(defaults: Preferences.store)
        s.radioID = "elecraft-k3"
        s.portPath = "/dev/null"
        s.voiceOutputDeviceUID = "codec"
        s.voicePTT = .vox
        s.voiceLevel = 0.5
        s.voicePTTLeadMs = 90
        return s
    }

    private let clip = VoiceAudio(sampleRate: 48_000, samples: [0.5, 0.25])

    /// A controller connected to `driver`, with the player and device seams
    /// faked the way `RadioControllerRecordingTests` fakes them.
    private func connected(to driver: any RadioDriver,
                           player: RadioControllerRecordingTests.FakePlayer = .init(),
                           settings: AppSettings? = nil) -> RadioController {
        let radio = RadioController()
        radio.makeDriver = { _ in driver }
        radio.makeVoicePlayer = { player }
        radio.resolveOutputDevice = { _ in "USB Audio CODEC" }
        radio.connect(settings: settings ?? makeSettings())
        XCTAssertTrue(radio.isConnected)
        return radio
    }

    // MARK: Keying

    func testKeysAndUnkeysThroughTheDriver() {
        let driver = KeyableDriver()
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        XCTAssertTrue(radio.canRelayTransmit)

        XCTAssertTrue(radio.setRelayedTransmit(true, label: "WSJT-X"))
        XCTAssertEqual(driver.transmits, [true])
        XCTAssertTrue(radio.isTransmitting)
        XCTAssertEqual(radio.nowSending, "WSJT-X")
        XCTAssertEqual(radio.relayedTransmitLabel, "WSJT-X")

        XCTAssertTrue(radio.setRelayedTransmit(false, label: "WSJT-X"))
        XCTAssertEqual(driver.transmits, [true, false])
        XCTAssertNil(radio.nowSending)
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertFalse(radio.isTransmitting)
    }

    func testConnectingKeysNothing() {
        let driver = KeyableDriver()
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        XCTAssertEqual(driver.transmits, [], "no TX on connect (Article 11)")
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertNil(radio.nowSending)
    }

    func testASecondKeyWhileHeldSendsNothingMore() {
        let driver = KeyableDriver()
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        radio.setRelayedTransmit(true, label: "WSJT-X")
        XCTAssertTrue(radio.setRelayedTransmit(true, label: "WSJT-X"))
        XCTAssertEqual(driver.transmits, [true])
    }

    func testNoRadioReturnsFalse() {
        let radio = RadioController()
        XCTAssertFalse(radio.canRelayTransmit)
        XCTAssertFalse(radio.setRelayedTransmit(true, label: "WSJT-X"))
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertNil(radio.nowSending)
        XCTAssertFalse(radio.isTransmitting)
    }

    func testDriverWithoutTransmitControlReturnsFalseAndSendsNothing() {
        let radio = connected(to: PlainDriver())
        defer { radio.disconnect() }
        XCTAssertFalse(radio.canRelayTransmit)
        XCTAssertFalse(radio.setRelayedTransmit(true, label: "WSJT-X"))
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertNil(radio.nowSending)
    }

    func testUnkeyWhenNotHeldSendsNothing() {
        let driver = KeyableDriver()
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        XCTAssertTrue(radio.setRelayedTransmit(false, label: "WSJT-X"))
        XCTAssertEqual(driver.transmits, [])
    }

    // MARK: What ends it

    func testAbortTransmissionUnkeys() {
        let driver = KeyableDriver()
        let settings = makeSettings()
        let radio = connected(to: driver, settings: settings)
        defer { radio.disconnect() }
        radio.setRelayedTransmit(true, label: "WSJT-X")
        radio.abortTransmission(settings: settings)
        XCTAssertEqual(driver.transmits, [true, false])
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertNil(radio.nowSending)
    }

    func testAbortWithNothingHeldSendsNoUnkey() {
        let driver = KeyableDriver()
        let settings = makeSettings()
        let radio = connected(to: driver, settings: settings)
        defer { radio.disconnect() }
        radio.abortTransmission(settings: settings)
        XCTAssertEqual(driver.transmits, [])
    }

    func testDisconnectUnkeysBeforeTheDriverGoes() {
        let driver = KeyableDriver()
        let radio = connected(to: driver)
        radio.setRelayedTransmit(true, label: "WSJT-X")
        radio.disconnect()
        XCTAssertEqual(driver.transmits, [true, false])
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertNil(radio.nowSending)
    }

    /// A CW message the operator sends takes the key: the relayed transmit is
    /// unkeyed first, so the badge never shows CW over a key nobody owns.
    func testACWSendEndsTheRelayedTransmit() {
        let driver = KeyableDriver()
        let settings = makeSettings()
        let radio = connected(to: driver, settings: settings)
        defer { radio.disconnect() }
        radio.setRelayedTransmit(true, label: "WSJT-X")
        radio.sendCW("CQ TEST", settings: settings)
        XCTAssertEqual(driver.transmits, [true, false])
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertEqual(radio.nowSending, "CQ TEST")
    }

    func testARecordingPlayEndsTheRelayedTransmit() {
        let driver = KeyableDriver()
        let player = RadioControllerRecordingTests.FakePlayer()
        let settings = makeSettings()
        let radio = connected(to: driver, player: player, settings: settings)
        defer { radio.disconnect() }
        radio.setRelayedTransmit(true, label: "WSJT-X")
        radio.playRecording(clip, caption: "M1 CQ", settings: settings)
        XCTAssertEqual(driver.transmits, [true, false])
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertEqual(radio.nowSending, "M1 CQ")
        XCTAssertEqual(player.plays.count, 1)
    }

    /// The other direction: a relayed key takes over from a recording on the
    /// air, which is stopped (and unkeys) before the relay keys.
    func testARelayedKeyStopsARecordingOnTheAir() {
        let driver = KeyableDriver()
        let player = RadioControllerRecordingTests.FakePlayer()
        let settings = makeSettings()
        let radio = connected(to: driver, player: player, settings: settings)
        defer { radio.disconnect() }
        radio.playRecording(clip, caption: "M1 CQ", settings: settings)
        radio.setRelayedTransmit(true, label: "WSJT-X")
        XCTAssertEqual(player.stops, 1)
        XCTAssertFalse(radio.isVoicePlaying)
        XCTAssertEqual(radio.nowSending, "WSJT-X")
        XCTAssertEqual(driver.transmits, [true])
    }

    /// With a relayed transmit never requested, the recordings path still
    /// picks its own keying — the assertion
    /// `RadioControllerRecordingTests.testRadioCommandPTTIsReadyOnADriverThatKeysOverCAT`
    /// makes, re-run on a driver this file's harness supplies.
    func testAVoiceRecordingStillPicksItsOwnPath() {
        let driver = KeyableDriver()
        let player = RadioControllerRecordingTests.FakePlayer()
        let settings = makeSettings()
        settings.voicePTT = .radioCommand
        let radio = connected(to: driver, player: player, settings: settings)
        defer { radio.disconnect() }
        XCTAssertEqual(radio.voicePathStatus, .readyOverDevice(name: "USB Audio CODEC"))
        radio.playRecording(clip, caption: "M1 CQ", settings: settings)
        XCTAssertEqual(player.plays.count, 1)
        XCTAssertTrue(player.plays[0].keysRadio, "radio command: the player keys through the driver")
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertEqual(driver.transmits, [], "the app itself keyed nothing; the player owns the key")
    }

    // MARK: Where the radio is

    func testReckonedFrequencyPrefersAFreshCommand() {
        let driver = KeyableDriver()
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        radio.driverDidReportState(RadioState(frequencyHz: 14_074_000, rawMode: "USB", isTransmitting: false))
        let issued = Date()
        radio.setFrequency(kHz: 14074.055)
        XCTAssertEqual(driver.frequencies, [14_074_055])
        XCTAssertEqual(radio.reckonedFrequencyHz(now: issued), 14_074_055)
        XCTAssertEqual(radio.reckonedFrequencyHz(now: issued.addingTimeInterval(RadioController.nudgeWindow + 1)),
                       14_074_000)
    }

    func testReckonedFrequencyIsNilWithNoRadio() {
        let driver = KeyableDriver()
        let radio = connected(to: driver)
        radio.driverDidReportState(RadioState(frequencyHz: 14_074_000, rawMode: "USB", isTransmitting: false))
        radio.setFrequency(kHz: 14074.055)
        radio.disconnect()
        XCTAssertNil(radio.reckonedFrequencyHz(now: Date()), "the link does not invent a frequency")
    }
}
