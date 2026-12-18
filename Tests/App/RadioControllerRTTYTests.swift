import XCTest
@testable import QSOPartyLogger

/// In RTTY the frequency shown, logged, spotted and tuned to is the mark
/// (design 2026-12-09, "The mark frequency"). A radio in an audio data mode
/// reports its dial; the driver states how the two relate, and the one
/// conversion in `RadioController` applies both ways — state coming in, and
/// every QSY going out — only while the RTTY pane shows. Outside it nothing
/// changes.
@MainActor
final class RadioControllerRTTYTests: XCTestCase {

    /// A radio whose relation to the mark the test sets, recording every
    /// frequency it is told and every receive start and stop.
    final class RTTYDriver: ReceiveAudioCapable, RTTYTonesCapable, @unchecked Sendable {
        var onStateChange: (@Sendable (RadioState) -> Void)?
        var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
        var onReceiveAudio: (@Sendable ([Float]) -> Void)?
        var onReceiveAudioEvent: (@Sendable (ReceiveAudioEvent) -> Void)?
        var rttyDialRelation: RTTYDialRelation?
        var rttyTones: RTTYTones = .lowerSideband
        var receiveSampleRate = 24_000.0
        var frequencies: [Int] = []
        var receiveStarts = 0
        var receiveStops = 0
        func start(transport: any SerialTransport) {}
        func stop() {}
        func setFrequency(hz: Int) { frequencies.append(hz) }
        func setMode(rawMode: String) {}
        func setKeyerSpeed(wpm: Int) {}
        func startReceiveAudio() { receiveStarts += 1 }
        func stopReceiveAudio() { receiveStops += 1 }
    }

    static let lower = RTTYDialRelation.markBelowDial(hz: 2125)
    static let dial = 14_087_125
    static let mark = 14_085_000

    private func makeSettings() -> AppSettings {
        let s = AppSettings(defaults: Preferences.store)
        s.radioID = "elecraft-k3"
        s.portPath = "/dev/null"
        return s
    }

    /// Connected to `driver`, which has reported `dialHz` in `rawMode`.
    private func connected(to driver: RTTYDriver, dialHz: Int = dial, rawMode: String = "RTTY",
                           sideband: DataSideband? = .lower) -> RadioController {
        let radio = RadioController()
        radio.makeDriver = { _ in driver }
        radio.connect(settings: makeSettings())
        XCTAssertTrue(radio.isConnected)
        radio.driverDidReportState(RadioState(frequencyHz: dialHz, rawMode: rawMode,
                                              isTransmitting: false, dataSideband: sideband))
        return radio
    }

    // MARK: The conversion

    func testTheMarkIsTheDialLessTheToneOnTheLowerSideband() {
        XCTAssertEqual(RadioController.markHz(dialHz: Self.dial, relation: Self.lower), Self.mark)
        XCTAssertEqual(RadioController.dialHz(markHz: Self.mark, relation: Self.lower), Self.dial)
    }

    func testTheMarkIsTheDialPlusTheToneOnTheUpperSideband() {
        let upper = RTTYDialRelation.markAboveDial(hz: 915)
        XCTAssertEqual(RadioController.markHz(dialHz: Self.dial, relation: upper), Self.dial + 915)
        XCTAssertEqual(RadioController.dialHz(markHz: Self.dial + 915, relation: upper), Self.dial)
    }

    func testARadioThatShowsTheMarkIsLeftAsItIs() {
        for relation: RTTYDialRelation in [.markIsDial(audio: nil), .markIsDial(audio: .lower), .markIsDial(audio: .upper)] {
            XCTAssertEqual(RadioController.markHz(dialHz: Self.dial, relation: relation), Self.dial)
            XCTAssertEqual(RadioController.dialHz(markHz: Self.dial, relation: relation), Self.dial)
        }
    }

    /// A radio that shows the mark: the number shown is the number it
    /// reported, and a typed QSY sends the number typed.
    func testWhenTheRadioShowsTheMarkTheShownNumberIsTheReportedOne() {
        let driver = RTTYDriver()
        driver.rttyDialRelation = .markIsDial(audio: .lower)
        let radio = connected(to: driver, dialHz: Self.mark)
        defer { radio.disconnect() }
        XCTAssertTrue(radio.rttyPaneShows)
        XCTAssertEqual(radio.radioState?.frequencyHz, Self.mark)
        XCTAssertEqual(radio.shownHz(forDialHz: Self.mark), Self.mark)
        radio.setFrequency(kHz: 14_085.0)
        XCTAssertEqual(driver.frequencies, [Self.mark])
    }

    func testEveryRelationRoundTrips() {
        let relations: [RTTYDialRelation] = [.markIsDial(audio: nil), .markIsDial(audio: .lower),
                                             .markBelowDial(hz: 2125), .markAboveDial(hz: 2125)]
        for relation in relations {
            for hz in [1_800_000, 7_085_000, 14_087_125, 28_085_000] {
                XCTAssertEqual(RadioController.dialHz(markHz: RadioController.markHz(dialHz: hz, relation: relation),
                                                      relation: relation), hz, "\(relation) at \(hz)")
            }
        }
    }

    // MARK: While the pane shows

    /// What the radio bar shows, the log takes (`frequencyKHz`), the spot
    /// sheet and the band map read: all `radioState`, all the mark.
    func testTheStateIsTheMarkWhileThePaneShows() {
        let driver = RTTYDriver()
        driver.rttyDialRelation = Self.lower
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        XCTAssertTrue(radio.rttyPaneShows)
        XCTAssertNil(radio.rttyPaneHiddenReason)
        XCTAssertEqual(radio.radioState?.frequencyHz, Self.mark)
        XCTAssertEqual(radio.radioState?.frequencyKHz, 14_085)
        XCTAssertEqual(radio.radioState?.band, .m20)
        XCTAssertEqual(radio.radioState?.rawMode, "RTTY")
    }

    /// A typed QSY, a spot click, a band-map click and ⌘J all arrive as
    /// `setFrequency(kHz:)` with the mark: the radio is sent the dial.
    func testSetFrequencySendsTheDialForAMark() {
        let driver = RTTYDriver()
        driver.rttyDialRelation = Self.lower
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        radio.setFrequency(kHz: 14_085.0)
        XCTAssertEqual(driver.frequencies, [Self.mark + 2125])
    }

    /// ⇧⌘← / ⇧⌘→ move the mark by 100 Hz and send its dial.
    func testANudgeMovesTheMarkAndSendsTheDial() {
        let driver = RTTYDriver()
        driver.rttyDialRelation = Self.lower
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        XCTAssertEqual(radio.nudgeFrequency(byHz: 100), Self.mark + 100)
        XCTAssertEqual(driver.frequencies, [Self.dial + 100])
        // A second press inside the window builds on the first mark.
        XCTAssertEqual(radio.nudgeFrequency(byHz: 100), Self.mark + 200)
        XCTAssertEqual(driver.frequencies, [Self.dial + 100, Self.dial + 200])
    }

    // MARK: Outside it, nothing changes

    /// The upper data mode (FT8's): no relation, so the dial is the frequency
    /// both ways.
    func testInTheUpperDataModeNothingChanges() {
        let driver = RTTYDriver()
        driver.rttyDialRelation = nil
        let radio = connected(to: driver, sideband: .upper)
        defer { radio.disconnect() }
        XCTAssertFalse(radio.rttyPaneShows)
        XCTAssertEqual(radio.rttyPaneHiddenReason, "the radio is not in the data mode RTTY uses on it")
        XCTAssertEqual(radio.radioState?.frequencyHz, Self.dial)
        radio.setFrequency(kHz: 14_074.0)
        XCTAssertEqual(driver.frequencies, [14_074_000])
        XCTAssertEqual(radio.nudgeFrequency(byHz: 100, now: Date().addingTimeInterval(10)), Self.dial + 100)
    }

    /// The station's digital mode FT8 with the radio in the lower data mode.
    func testWithTheDigitalModeFT8NothingChanges() {
        let driver = RTTYDriver()
        driver.rttyDialRelation = Self.lower
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        radio.digitalRawMode = "FT8"
        XCTAssertFalse(radio.rttyPaneShows)
        XCTAssertEqual(radio.rttyPaneHiddenReason, "the station's digital mode is FT8")
        XCTAssertEqual(radio.radioState?.frequencyHz, Self.dial)
        radio.setFrequency(kHz: 14_074.0)
        XCTAssertEqual(driver.frequencies, [14_074_000])
    }

    /// The WSJT-X link up: WSJT-X may hold the radio, and the relay must hear
    /// the dial.
    func testWithTheLinkUpNothingChanges() {
        let driver = RTTYDriver()
        driver.rttyDialRelation = Self.lower
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        radio.digitalLinkIsUp = true
        XCTAssertFalse(radio.rttyPaneShows)
        XCTAssertEqual(radio.rttyPaneHiddenReason, "the WSJT-X link is running")
        XCTAssertEqual(radio.radioState?.frequencyHz, Self.dial)
        XCTAssertEqual(radio.reckonedFrequencyHz(now: Date()), Self.dial)
        radio.setFrequency(kHz: 14_080.0)
        XCTAssertEqual(driver.frequencies, [14_080_000])
    }

    /// A radio that makes no statement about RTTY (no `RTTYTonesCapable`)
    /// in its data mode: no pane, the dial as reported.
    func testARadioWithNoRelationIsUnchanged() {
        let driver = RadioControllerRelayedTransmitTests.KeyableDriver()
        let radio = RadioController()
        radio.makeDriver = { _ in driver }
        radio.connect(settings: makeSettings())
        defer { radio.disconnect() }
        radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "RTTY", isTransmitting: false))
        XCTAssertFalse(radio.rttyPaneShows)
        XCTAssertEqual(radio.radioState?.frequencyHz, Self.dial)
        radio.setFrequency(kHz: 14_085.0)
        XCTAssertEqual(driver.frequencies, [14_085_000])
    }

    /// The relation is read with each state report: the radio leaving the
    /// lower data mode takes the pane and the conversion away at once.
    func testLeavingTheDataModeEndsTheConversion() {
        let driver = RTTYDriver()
        driver.rttyDialRelation = Self.lower
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        XCTAssertEqual(radio.radioState?.frequencyHz, Self.mark)
        driver.rttyDialRelation = nil
        radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "CW", isTransmitting: false))
        XCTAssertFalse(radio.rttyPaneShows)
        XCTAssertEqual(radio.radioState?.frequencyHz, Self.dial)
    }

    func testDisconnectingForgetsTheRelation() {
        let driver = RTTYDriver()
        driver.rttyDialRelation = Self.lower
        let radio = connected(to: driver)
        radio.disconnect()
        XCTAssertNil(radio.rttyDialRelation)
        XCTAssertFalse(radio.rttyPaneShows)
        XCTAssertEqual(radio.rttyPaneHiddenReason, "no radio connected")
        XCTAssertNil(radio.radioState)
    }

    /// Connecting, and the pane being able to show, start nothing: the
    /// controller never opens a receive stream itself (Article 11).
    func testNothingStartsReceiveAudioButThePane() {
        let driver = RTTYDriver()
        driver.rttyDialRelation = Self.lower
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        XCTAssertTrue(radio.rttyPaneShows)
        XCTAssertEqual(driver.receiveStarts, 0)
        XCTAssertEqual(radio.rttyReceiveSource?.key,
                       RTTYStore.Source.audio(driver, tones: .lowerSideband).key)
    }

    // MARK: A change of meaning is not a QSY

    /// The pane going (here: the digital mode changed) while the last QSY's
    /// target is still the nudge base: the base follows into dial space, so
    /// the nudge moves the radio by 100 Hz, not by 2125.
    func testANudgeAfterThePaneGoesMovesTheRadioByTheNudge() {
        let driver = RTTYDriver()
        driver.rttyDialRelation = Self.lower
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        radio.setFrequency(kHz: 14_085.0)
        XCTAssertEqual(driver.frequencies, [Self.dial])
        radio.digitalRawMode = "FT8"
        XCTAssertEqual(radio.nudgeFrequency(byHz: 100), Self.dial + 100)
        XCTAssertEqual(driver.frequencies, [Self.dial, Self.dial + 100])
    }

    /// The radio changing from a mode where the mark is below the dial to
    /// one that shows the mark, at the same reported number: the pane stays,
    /// the receive stream is not restarted, the number shown becomes the
    /// reported one, and the nudge base is re-anchored so a nudge moves the
    /// radio by the nudge.
    func testAChangeOfRelationKindKeepsThePaneAndReanchors() {
        let driver = RTTYDriver()
        driver.rttyDialRelation = Self.lower
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        radio.setFrequency(kHz: 14_085.0)
        XCTAssertEqual(driver.frequencies, [Self.dial])
        XCTAssertEqual(radio.radioState?.frequencyHz, Self.mark)
        driver.rttyDialRelation = .markIsDial(audio: .lower)
        radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "RTTY", isTransmitting: false))
        XCTAssertTrue(radio.rttyPaneShows)
        XCTAssertEqual(radio.radioState?.frequencyHz, Self.dial, "the mark is now the reported number")
        XCTAssertEqual(driver.receiveStops, 0)
        XCTAssertEqual(radio.nudgeFrequency(byHz: 100), Self.dial + 100)
        XCTAssertEqual(driver.frequencies, [Self.dial, Self.dial + 100])
        // And back.
        driver.rttyDialRelation = Self.lower
        radio.driverDidReportState(RadioState(frequencyHz: Self.dial + 100, rawMode: "RTTY", isTransmitting: false))
        XCTAssertTrue(radio.rttyPaneShows)
        XCTAssertEqual(radio.radioState?.frequencyHz, Self.dial + 100 - 2125)
        XCTAssertEqual(radio.nudgeFrequency(byHz: 100), Self.dial + 200 - 2125)
        XCTAssertEqual(driver.frequencies, [Self.dial, Self.dial + 100, Self.dial + 200])
    }

    /// And the other way: the pane appearing turns the base into the mark.
    func testANudgeAfterThePaneAppearsMovesTheRadioByTheNudge() {
        let driver = RTTYDriver()
        driver.rttyDialRelation = Self.lower
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        radio.digitalLinkIsUp = true
        radio.setFrequency(kHz: 14_087.125)
        XCTAssertEqual(driver.frequencies, [Self.dial])
        radio.digitalLinkIsUp = false
        XCTAssertEqual(radio.nudgeFrequency(byHz: 100), Self.mark + 100)
        XCTAssertEqual(driver.frequencies, [Self.dial, Self.dial + 100])
    }

    /// The relation itself appearing with a state report re-anchors too.
    func testANudgeAfterTheRelationAppearsMovesTheRadioByTheNudge() {
        let driver = RTTYDriver()
        let radio = connected(to: driver, sideband: .upper)
        defer { radio.disconnect() }
        radio.setFrequency(kHz: 14_087.125)
        driver.rttyDialRelation = Self.lower
        radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "RTTY",
                                              isTransmitting: false, dataSideband: .lower))
        XCTAssertTrue(radio.rttyPaneShows)
        XCTAssertEqual(radio.nudgeFrequency(byHz: 100), Self.mark + 100)
        XCTAssertEqual(driver.frequencies, [Self.dial, Self.dial + 100])
    }

    /// What the pane measures a QSY in — the dial — does not move when the
    /// pane comes and goes; the shown number does.
    func testTheDialDoesNotMoveWhenTheMeaningChanges() {
        let driver = RTTYDriver()
        driver.rttyDialRelation = Self.lower
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        XCTAssertEqual(radio.reportedFrequencyHz, Self.dial)
        radio.digitalLinkIsUp = true
        XCTAssertEqual(radio.radioState?.frequencyHz, Self.dial)
        XCTAssertEqual(radio.reportedFrequencyHz, Self.dial)
        radio.digitalLinkIsUp = false
        radio.digitalRawMode = "PSK31"
        XCTAssertEqual(radio.reportedFrequencyHz, Self.dial)
        radio.digitalRawMode = "RTTY"
        XCTAssertEqual(radio.radioState?.frequencyHz, Self.mark)
        XCTAssertEqual(radio.reportedFrequencyHz, Self.dial)
    }

    // MARK: Heard through a sound card (Task 4 of stage 3)

    /// A radio that states its RTTY tones but hands over no audio stream —
    /// heard, if at all, through a sound card the operator picks.
    final class TonesOnlyDriver: RTTYTonesCapable, @unchecked Sendable {
        var onStateChange: (@Sendable (RadioState) -> Void)?
        var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
        var rttyDialRelation: RTTYDialRelation? = .markBelowDial(hz: 2125)
        var rttyTones = RTTYTones(mark: 2125, space: 2295)
        func start(transport: any SerialTransport) {}
        func stop() {}
        func setFrequency(hz: Int) {}
        func setMode(rawMode: String) {}
        func setKeyerSpeed(wpm: Int) {}
    }

    /// A radio with neither: no tones stated, no stream.
    final class PlainDriver: RadioDriver, @unchecked Sendable {
        var onStateChange: (@Sendable (RadioState) -> Void)?
        var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
        func start(transport: any SerialTransport) {}
        func stop() {}
        func setFrequency(hz: Int) {}
        func setMode(rawMode: String) {}
        func setKeyerSpeed(wpm: Int) {}
    }

    /// The Mac's audio device list, as the test has it.
    final class FakeDevices {
        var present: Set<String> = []
        /// The number CoreAudio gives a present device; 1 unless set — a
        /// device enumerated again (a replug) gets a new one.
        var ids: [String: UInt32] = [:]
        func id(of uid: String) -> UInt32? { present.contains(uid) ? ids[uid] ?? 1 : nil }
        var built: [String] = []
        var watches = 0
        var onChange: (@MainActor @Sendable () -> Void)?
        /// What the controller holds while it watches; let go, it stops.
        final class Token {}
        weak var token: Token?

        /// The list changed.
        @MainActor func change() { onChange?() }
        var watching: Bool { token != nil }
    }

    /// A scratch suite, never the operator's preferences.
    private func soundCardSettings(uid: String?) -> AppSettings {
        let suite = "RadioControllerRTTYTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let s = AppSettings(defaults: defaults)
        s.radioID = "elecraft-k3"
        s.portPath = "/dev/null"
        s.rttyInputDeviceUID = uid
        return s
    }

    /// Connected to `driver` with sound-card sources built by `make` (by
    /// default a fake that records nothing) and the device list `devices`.
    private func connected(to driver: any RadioDriver, settings: AppSettings, devices: FakeDevices,
                           make: ((String) -> any ReceiveAudioSource)? = nil) -> RadioController {
        let radio = RadioController()
        radio.makeDriver = { _ in driver }
        radio.makeSoundCardReceive = { uid in
            devices.built.append(uid)
            return make?(uid) ?? SoundCardReceiveAudio(deviceUID: uid, input: SoundCardReceiveAudioTests.FakeInput())
        }
        radio.audioInputDeviceID = { devices.id(of: $0) }
        radio.watchAudioDevices = { onChange in
            devices.watches += 1
            devices.onChange = onChange
            let token = FakeDevices.Token()
            devices.token = token
            return token
        }
        radio.connect(settings: settings)
        XCTAssertTrue(radio.isConnected)
        radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "RTTY",
                                              isTransmitting: false, dataSideband: .lower))
        return radio
    }

    func testARadioWithAStreamNeverGetsASoundCardSource() {
        let driver = RTTYDriver()
        driver.rttyDialRelation = Self.lower
        let devices = FakeDevices()
        devices.present = ["codec"]
        let radio = connected(to: driver, settings: soundCardSettings(uid: "codec"), devices: devices)
        defer { radio.disconnect() }
        XCTAssertEqual(devices.built, [])
        XCTAssertFalse(radio.rttyHearsThroughASoundCard)
        XCTAssertEqual(radio.rttyReceiveSource?.key, RTTYStore.Source.audio(driver, tones: .lowerSideband).key)
        XCTAssertNil(radio.rttyReceiveUnreadyReason)
    }

    func testARadioThatStatesTonesAndHasNoStreamIsHeardThroughTheChosenDevice() throws {
        let driver = TonesOnlyDriver()
        driver.rttyTones = RTTYTones(mark: 2295, space: 2125)
        let devices = FakeDevices()
        devices.present = ["codec"]
        let radio = connected(to: driver, settings: soundCardSettings(uid: "codec"), devices: devices)
        defer { radio.disconnect() }
        XCTAssertTrue(radio.rttyHearsThroughASoundCard)
        XCTAssertEqual(devices.built, ["codec"])
        guard case .audio(let source, let tones, _) = try XCTUnwrap(radio.rttyReceiveSource) else { return }
        XCTAssertEqual((source as? SoundCardReceiveAudio)?.deviceUID, "codec")
        XCTAssertEqual(tones.mark, 2295)
        XCTAssertEqual(tones.space, 2125)
        XCTAssertNil(radio.rttyReceiveUnreadyReason)
        // The same device again builds nothing new.
        radio.refreshRTTYPath(settings: soundCardSettings(uid: "codec"))
        XCTAssertEqual(devices.built, ["codec"])
    }

    func testNoDeviceChosenSaysSoAndStartsNothing() {
        let devices = FakeDevices()
        devices.present = ["codec"]
        let radio = connected(to: TonesOnlyDriver(), settings: soundCardSettings(uid: nil), devices: devices)
        defer { radio.disconnect() }
        XCTAssertTrue(radio.rttyHearsThroughASoundCard)
        XCTAssertNil(radio.rttyReceiveSource)
        XCTAssertEqual(radio.rttyReceiveUnreadyReason,
                       "Choose the radio's receive audio device — Messages (⇧⌘Y), RTTY tab.")
        XCTAssertEqual(devices.built, [])
        XCTAssertEqual(devices.watches, 0)
    }

    func testChangingTheDeviceReplacesTheSource() throws {
        let devices = FakeDevices()
        devices.present = ["codec", "other"]
        let settings = soundCardSettings(uid: "codec")
        let radio = connected(to: TonesOnlyDriver(), settings: settings, devices: devices)
        defer { radio.disconnect() }
        let before = try XCTUnwrap(radio.rttyReceiveSource?.key)
        settings.rttyInputDeviceUID = "other"
        radio.refreshRTTYPath(settings: settings)
        XCTAssertEqual(devices.built, ["codec", "other"])
        XCTAssertNotEqual(radio.rttyReceiveSource?.key, before)
        settings.rttyInputDeviceUID = nil
        radio.refreshRTTYPath(settings: settings)
        XCTAssertNil(radio.rttyReceiveSource)
        XCTAssertNotNil(radio.rttyReceiveUnreadyReason)
        XCTAssertFalse(devices.watching, "nothing chosen, nothing watched")
    }

    /// After a `.failed`, a refresh with the same device builds a new object,
    /// so the store's failed key no longer matches and it is started.
    func testAReappearingDeviceIsStartedAgainOnRefresh() throws {
        let devices = FakeDevices()
        devices.present = ["codec"]
        let settings = soundCardSettings(uid: "codec")
        let radio = connected(to: TonesOnlyDriver(), settings: settings, devices: devices)
        defer { radio.disconnect() }
        let first = try XCTUnwrap(radio.rttyReceiveSource?.key)
        devices.present = []
        devices.change()
        XCTAssertEqual(devices.built, ["codec"], "gone: nothing to build")
        devices.present = ["codec"]
        devices.change()
        XCTAssertEqual(devices.built, ["codec", "codec"])
        XCTAssertNotEqual(radio.rttyReceiveSource?.key, first)
        // Another device coming or going, with this one there throughout,
        // builds nothing.
        devices.present = ["codec", "headphones"]
        devices.change()
        XCTAssertEqual(devices.built, ["codec", "codec"])
    }

    /// A device absent when the radio connected is built for as it arrives.
    func testADeviceAbsentAtConnectIsHeardWhenItArrives() {
        let devices = FakeDevices()
        let radio = connected(to: TonesOnlyDriver(), settings: soundCardSettings(uid: "codec"), devices: devices)
        defer { radio.disconnect() }
        XCTAssertEqual(devices.built, ["codec"])
        devices.present = ["codec"]
        devices.change()
        XCTAssertEqual(devices.built, ["codec", "codec"])
    }

    /// Review Focus 1, end to end: the codec unplugged mid-contest, the pane
    /// says so, the codec returns, and decoding resumes — with no reconnect
    /// and no toggling of the pane. The pane's part is played as `RTTYPane`
    /// plays it: offering the radio's source whenever its key changes.
    func testAReplugResumesDecodingWithoutReconnecting() async throws {
        let input = SoundCardReceiveAudioTests.FakeInput()
        let devices = FakeDevices()
        devices.present = ["codec"]
        let radio = connected(to: TonesOnlyDriver(), settings: soundCardSettings(uid: "codec"), devices: devices,
                              make: { SoundCardReceiveAudio(deviceUID: $0, input: input) })
        defer { radio.disconnect() }
        let store = RTTYStore()
        store.callLists = RTTYCallLists(myCall: "KE5CW")
        func follow() {
            store.update(showing: radio.rttyPaneShows, source: radio.rttyReceiveSource,
                         reason: radio.rttyReceiveUnreadyReason)
        }
        func drain() async {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                DispatchQueue.main.async { done.resume() }
            }
        }
        follow()
        XCTAssertEqual(input.starts, ["codec"])

        input.change(.deviceGone)
        devices.present = []
        devices.change()
        await drain()
        follow()
        XCTAssertEqual(store.status, .notReady(SoundCardReceiveAudio.wentAwayReason))
        XCTAssertEqual(input.starts.count, 1, "not asked again while it is gone")

        devices.present = ["codec"]
        devices.change()
        follow()
        XCTAssertEqual(input.starts.count, 2, "started again on its return")
        let samples = RTTYSender.clip(for: "CQ RU K5ZD K5ZD CQ", sampleRate: 48_000).samples
            + RTTYBench.noise(VoiceAudio.silence(seconds: 2, sampleRate: 48_000), snrDB: 10, seed: 7).samples
        var n = 0
        while n < samples.count {
            input.deliver(Array(samples[n..<min(samples.count, n + 1024)]))
            n += 1024
        }
        await store.settle()
        XCTAssertEqual(store.heard.map(\.call), ["K5ZD"])
        store.update(showing: false, source: nil, reason: "test over")
    }

    /// What the pane does: offer the radio's source whenever it changes.
    private func follow(_ store: RTTYStore, _ radio: RadioController) {
        store.update(showing: radio.rttyPaneShows, source: radio.rttyReceiveSource,
                     reason: radio.rttyPaneShows ? radio.rttyReceiveUnreadyReason : radio.rttyPaneHiddenReason)
    }

    /// The store hears of a failure through the main queue.
    private func drainMain() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { done.resume() }
        }
    }

    /// Review Important 3, scenario B: the capture fails (here a reopen
    /// that could not open) while the device never leaves the list. The next
    /// change to the list — any device coming or going — builds a new source,
    /// and the pane hears again.
    func testASourceThatFailedWithItsDeviceListedIsBuiltAgainOnTheNextListChange() async throws {
        let input = SoundCardReceiveAudioTests.FakeInput()
        let devices = FakeDevices()
        devices.present = ["codec"]
        let radio = connected(to: TonesOnlyDriver(), settings: soundCardSettings(uid: "codec"), devices: devices,
                              make: { SoundCardReceiveAudio(deviceUID: $0, input: input) })
        defer { radio.disconnect() }
        let store = RTTYStore()
        follow(store, radio)
        XCTAssertEqual(input.starts.count, 1)

        input.rateAtStart = nil
        input.failure = NSError(domain: "com.apple.coreaudio.avfaudio", code: -10868)
        input.change(.engineReconfigured)
        await drainMain()
        follow(store, radio)
        XCTAssertEqual(store.status, .notReady(SoundCardReceiveAudio.couldNotOpenReason))
        XCTAssertEqual(input.starts.count, 2, "the reopen was tried, and failed")

        input.rateAtStart = 48_000
        devices.present = ["codec", "headphones"]
        devices.change()
        follow(store, radio)
        XCTAssertEqual(devices.built, ["codec", "codec"], "a new source for the failed one")
        XCTAssertEqual(input.starts.count, 3, "and the pane starts it")
        XCTAssertEqual(store.status, .notReady(RTTYStore.waitingReason))

        // Working again, a further change builds nothing.
        devices.present = ["codec"]
        devices.change()
        XCTAssertEqual(devices.built, ["codec", "codec"])
        store.update(showing: false, source: nil, reason: "test over")
    }

    /// Review Minor 3: a capture that gave up after too many reopens — two
    /// deliberate rate changes in ten seconds — with its device listed all
    /// the while and no device coming or going. Once its window has passed a
    /// new source is built, and the pane, offering whatever the radio
    /// offers, starts it: no toggling of the pane.
    func testACaptureThatGaveUpIsBuiltAgainOnceItsWindowHasPassed() async throws {
        let input = SoundCardReceiveAudioTests.FakeInput()
        let now = SoundCardReceiveAudioTests.Clock()
        let later = SoundCardReceiveAudioTests.Later()
        let devices = FakeDevices()
        devices.present = ["codec"]
        let radio = connected(to: TonesOnlyDriver(), settings: soundCardSettings(uid: "codec"), devices: devices,
                              make: { SoundCardReceiveAudio(deviceUID: $0, input: input, clock: { now.t },
                                                            after: later.schedule) })
        defer { radio.disconnect() }
        let store = RTTYStore()
        follow(store, radio)
        for t in [0.5, 1.0, 1.5, 2.0] {
            now.t = t
            input.change(.sampleRateChanged)
        }
        await drainMain()
        follow(store, radio)
        XCTAssertEqual(store.status, .notReady(SoundCardReceiveAudio.couldNotOpenReason))
        XCTAssertEqual(input.starts.count, 4)
        XCTAssertEqual(devices.built, ["codec"])

        now.t = 12
        later.fireAll()
        for _ in 0..<5 { await drainMain() }
        follow(store, radio)
        XCTAssertEqual(devices.built, ["codec", "codec"], "a new source once the window passed")
        XCTAssertEqual(input.starts.count, 5, "and the pane starts it")
        XCTAssertEqual(store.status, .notReady(RTTYStore.waitingReason))
        store.update(showing: false, source: nil, reason: "test over")
    }

    /// Review Important 3, scenario A: a fast hub reset, both list callbacks
    /// read after the device is back — it is never seen absent, but it comes
    /// back under a new number. That is a new source.
    func testADeviceBackUnderANewNumberIsBuiltAgainWithoutBeingSeenGone() {
        let devices = FakeDevices()
        devices.present = ["codec"]
        let radio = connected(to: TonesOnlyDriver(), settings: soundCardSettings(uid: "codec"), devices: devices)
        defer { radio.disconnect() }
        devices.ids["codec"] = 2
        devices.change()
        devices.change()
        XCTAssertEqual(devices.built, ["codec", "codec"], "once, for the new number")
    }

    // MARK: ⌥⌘I stepping (review Minor 8)

    /// Settles the picker by hand: the blocks the controller asked to run
    /// once stepping rests.
    final class Settles {
        var pending: [@MainActor @Sendable () -> Void] = []
        @MainActor func fireAll() { let all = pending; pending = []; all.forEach { $0() } }
    }

    private func stepping(_ radio: RadioController, _ settings: AppSettings, through uids: [String?],
                          store: RTTYStore, settles: Settles) {
        for uid in uids {
            settings.rttyInputDeviceUID = uid
            radio.rttyInputDeviceDidChange(settings: settings)
            follow(store, radio)
        }
    }

    /// Stepping with the pane hidden opens nothing — the capture opens only
    /// while the pane shows (Article 11) — and builds only the device it
    /// settles on.
    func testSteppingThroughInputsWithThePaneHiddenOpensNothing() {
        let input = SoundCardReceiveAudioTests.FakeInput()
        let devices = FakeDevices()
        devices.present = ["mic", "a", "b"]
        let settings = soundCardSettings(uid: nil)
        let radio = connected(to: TonesOnlyDriver(), settings: settings, devices: devices,
                              make: { SoundCardReceiveAudio(deviceUID: $0, input: input) })
        defer { radio.disconnect() }
        let settles = Settles()
        radio.rttyInputSettle = { settles.pending.append($0) }
        radio.digitalRawMode = "FT8"
        XCTAssertFalse(radio.rttyPaneShows, "precondition: the pane is hidden")
        let store = RTTYStore()
        stepping(radio, settings, through: ["mic", "a", "b"], store: store, settles: settles)
        settles.fireAll()
        follow(store, radio)
        XCTAssertEqual(input.starts, [], "nothing opened")
        XCTAssertEqual(devices.built, ["b"], "only the device it settled on")
    }

    /// With the pane showing, stepping past the Mac's microphone to a codec
    /// opens only the codec, once stepping rests — never each device passed.
    func testSteppingWithThePaneShowingOpensOnlyTheDeviceItSettlesOn() {
        let input = SoundCardReceiveAudioTests.FakeInput()
        let devices = FakeDevices()
        devices.present = ["mic", "a", "b"]
        let settings = soundCardSettings(uid: nil)
        let radio = connected(to: TonesOnlyDriver(), settings: settings, devices: devices,
                              make: { SoundCardReceiveAudio(deviceUID: $0, input: input) })
        defer { radio.disconnect() }
        let settles = Settles()
        radio.rttyInputSettle = { settles.pending.append($0) }
        let store = RTTYStore()
        follow(store, radio)
        stepping(radio, settings, through: ["mic", "a", "b"], store: store, settles: settles)
        XCTAssertEqual(input.starts, [], "nothing while stepping")
        settles.fireAll()
        follow(store, radio)
        XCTAssertEqual(input.starts, ["b"])
        XCTAssertEqual(devices.built, ["b"])
        store.update(showing: false, source: nil, reason: "test over")
    }

    // MARK: Microphone access (final review Important 3)

    /// Not yet asked: connecting and choosing the input ask nothing while
    /// the pane is hidden. The pane showing — the operator's own act — asks
    /// once, and access given starts the audio with no hiding and showing.
    func testAccessIsAskedOnlyWhenThePaneShowsAndTheAudioStartsOnceGiven() {
        let input = SoundCardReceiveAudioTests.FakeInput()
        input.permission = .notAsked
        let devices = FakeDevices()
        devices.present = ["codec"]
        let radio = connected(to: TonesOnlyDriver(), settings: soundCardSettings(uid: "codec"), devices: devices,
                              make: { SoundCardReceiveAudio(deviceUID: $0, input: input) })
        defer { radio.disconnect() }
        radio.digitalRawMode = "FT8"
        let store = RTTYStore()
        follow(store, radio)
        XCTAssertFalse(radio.rttyPaneShows, "precondition: the pane is hidden")
        XCTAssertEqual(devices.built, ["codec"], "precondition: the source is built")
        XCTAssertEqual(input.requests, 0, "no prompt while the pane is hidden")

        radio.digitalRawMode = "RTTY"
        follow(store, radio)
        XCTAssertTrue(radio.rttyPaneShows)
        XCTAssertEqual(input.requests, 1, "asked when the pane shows")
        XCTAssertEqual(input.starts, [])
        follow(store, radio)
        XCTAssertEqual(input.requests, 1, "asked once")

        input.answer(true)
        XCTAssertEqual(input.starts, ["codec"], "the audio starts by itself")
        XCTAssertEqual(store.status, .notReady(RTTYStore.waitingReason))
        store.update(showing: false, source: nil, reason: "test over")
    }

    /// Refused at the prompt: the pane says where to allow it; nothing opens.
    func testAccessRefusedAtThePromptPutsItsSentenceInThePane() async {
        let input = SoundCardReceiveAudioTests.FakeInput()
        input.permission = .notAsked
        let devices = FakeDevices()
        devices.present = ["codec"]
        let radio = connected(to: TonesOnlyDriver(), settings: soundCardSettings(uid: "codec"), devices: devices,
                              make: { SoundCardReceiveAudio(deviceUID: $0, input: input) })
        defer { radio.disconnect() }
        let store = RTTYStore()
        follow(store, radio)
        XCTAssertEqual(input.requests, 1)
        input.answer(false)
        await drainMain()
        XCTAssertEqual(input.starts, [])
        XCTAssertEqual(store.status, .notReady(SoundCardReceiveAudio.accessDeniedReason))
        store.update(showing: false, source: nil, reason: "test over")
    }

    func testADisconnectLetsTheSourceGo() {
        let devices = FakeDevices()
        devices.present = ["codec"]
        let radio = connected(to: TonesOnlyDriver(), settings: soundCardSettings(uid: "codec"), devices: devices)
        XCTAssertNotNil(radio.rttyReceiveSource)
        XCTAssertTrue(devices.watching)
        radio.disconnect()
        XCTAssertNil(radio.rttyReceiveSource)
        XCTAssertFalse(radio.rttyHearsThroughASoundCard)
        XCTAssertNil(radio.rttyReceiveUnreadyReason)
        XCTAssertFalse(devices.watching, "the device list is no longer watched")
    }

    /// A radio that states no tones (the K3 before its own RTTY work) gets
    /// no source and no picker.
    func testARadioThatStatesNoTonesGetsNothing() {
        let devices = FakeDevices()
        devices.present = ["codec"]
        let radio = connected(to: PlainDriver(), settings: soundCardSettings(uid: "codec"), devices: devices)
        defer { radio.disconnect() }
        XCTAssertFalse(radio.rttyHearsThroughASoundCard)
        XCTAssertNil(radio.rttyReceiveSource)
        XCTAssertNil(radio.rttyReceiveUnreadyReason)
        XCTAssertEqual(devices.built, [])
    }

    // MARK: The link

    /// The link tells the radio while it runs — listening, linked, or lost —
    /// and not once it is stopped.
    func testTheLinkRunningIsTheLinkUp() async {
        let h = DigitalLinkHarness()
        XCTAssertFalse(h.radio.digitalLinkIsUp)
        h.link.start(.init())
        XCTAssertEqual(h.link.phase, .listening)
        XCTAssertTrue(h.radio.digitalLinkIsUp)
        await h.datagram(WSJTXWire.heartbeat())
        XCTAssertEqual(h.link.phase, .linked)
        XCTAssertTrue(h.radio.digitalLinkIsUp)
        h.link.stop()
        XCTAssertEqual(h.link.phase, .off)
        XCTAssertFalse(h.radio.digitalLinkIsUp)
    }

    func testALinkThatFailedToListenIsNotUp() {
        XCTAssertFalse(DigitalLink.isUp(.failed("port taken")))
        XCTAssertFalse(DigitalLink.isUp(.off))
        XCTAssertTrue(DigitalLink.isUp(.lost))
    }
}
