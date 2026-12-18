import SwiftUI
import XCTest
@testable import QSOPartyLogger

/// The whole receive passband, for a radio with wide audio and no panadapter
/// (bench, 2026-12-18: "It's hard to dial in on a signal."): the store
/// publishes it and the RTTY signals in it, ⌥⌘↑ / ⌥⌘↓ and a click retune the
/// radio onto one, and Align takes the nearest when the decoder has none.
@MainActor
final class RTTYPassbandTests: XCTestCase {

    typealias Driver = RadioControllerRTTYTests.RTTYDriver
    typealias StreamDriver = RadioControllerRTTYSendTests.StreamDriver

    private let rate = 24_000.0
    /// Upper sideband's pair, as the QMX states it: centre 2210 Hz.
    private let tones = RTTYTones(mark: 2295, space: 2125)
    private let passband = 150.0...3200.0

    private func at(_ hz: Double) -> RTTYPassbandSignal { RTTYPassbandSignal(centreHz: hz, strengthDB: 20) }

    // MARK: The store

    private func receiving(_ driver: Driver, passband: ClosedRange<Double>?) -> RTTYStore {
        let store = RTTYStore()
        store.callLists = RTTYCallLists(myCall: "KE5CW")
        store.update(showing: true, source: .audio(driver, tones: tones, passband: passband), reason: nil)
        return store
    }

    /// RTTY signals centred at each of `centres`, with a little noise, fed
    /// in packets as a radio would.
    private func send(centres: [Double], to driver: Driver) {
        let text = "CQ RU K5ZD K5ZD TEST CQ RU K5ZD K5ZD TEST"
        let clips = centres.map {
            RTTYSender.clip(for: text, sampleRate: rate,
                            tones: RTTYTones(mark: $0 + 85, space: $0 - 85)).samples
        }
        let count = clips.map(\.count).min() ?? 0
        let hiss = RTTYBench.noise(VoiceAudio.silence(seconds: Double(count) / rate, sampleRate: rate),
                                   snrDB: 30, seed: 3).samples
        let samples = (0..<count).map { i in clips.reduce(hiss[i]) { $0 + $1[i] * 0.2 } }
        var n = 0
        while n < samples.count {
            driver.onReceiveAudio?(Array(samples[n..<min(samples.count, n + 1024)]))
            n += 1024
        }
    }

    func testARadioThatStatesItsPassbandHasItShownAndSearched() async {
        let driver = Driver()
        let store = receiving(driver, passband: passband)
        XCTAssertEqual(store.passband, passband)
        send(centres: [900, 2210], to: driver)
        await store.settle()
        XCTAssertEqual(store.passbandLevels.count, RTTYStore.passbandBins)
        XCTAssertEqual(store.signals.count, 2)
        XCTAssertEqual(store.signals.first?.centreHz ?? 0, 900, accuracy: 8)
        XCTAssertEqual(store.signals.last?.centreHz ?? 0, 2210, accuracy: 8)
    }

    func testARadioThatStatesNoneHasNoStripAndNoSignals() async {
        let driver = Driver()
        let store = receiving(driver, passband: nil)
        send(centres: [900, 2210], to: driver)
        await store.settle()
        XCTAssertNil(store.passband)
        XCTAssertTrue(store.passbandLevels.isEmpty)
        XCTAssertTrue(store.signals.isEmpty)
        XCTAssertFalse(store.spectrum.isEmpty, "the tuning display around the tones is as it was")
    }

    /// After any move of the dial the passband is another stretch of the
    /// band: what was found is forgotten at once, and found again from audio
    /// heard there.
    func testAQSYForgetsThePassbandUntilItIsHeardAgain() async {
        let driver = Driver()
        let store = receiving(driver, passband: passband)
        store.tuned(toHz: 14_081_705, toleranceHz: 50)
        send(centres: [900], to: driver)
        await store.settle()
        XCTAssertEqual(store.signals.count, 1)

        store.tuned(toHz: 14_081_715, toleranceHz: 50)
        XCTAssertTrue(store.signals.isEmpty)
        XCTAssertTrue(store.passbandLevels.isEmpty)
        await store.settle()
        XCTAssertTrue(store.signals.isEmpty, "a reading made before the move is not taken")

        send(centres: [1500], to: driver)
        await store.settle()
        XCTAssertEqual(store.signals.count, 1)
        XCTAssertEqual(store.signals.first?.centreHz ?? 0, 1500, accuracy: 8)
    }

    /// A jump just commanded: the signals found are forgotten before the
    /// radio reports its new dial, so a second press cannot jump twice.
    func testARetuneCommandedForgetsThePassbandAtOnce() async {
        let driver = Driver()
        let store = receiving(driver, passband: passband)
        send(centres: [900], to: driver)
        await store.settle()
        XCTAssertEqual(store.signals.count, 1)
        store.passbandMoved()
        XCTAssertTrue(store.signals.isEmpty)
        await store.settle()
        XCTAssertTrue(store.signals.isEmpty)
        send(centres: [2210], to: driver)
        await store.settle()
        XCTAssertEqual(store.signals.first?.centreHz ?? 0, 2210, accuracy: 8)
    }

    func testTheSameDialAgainForgetsNothing() async {
        let driver = Driver()
        let store = receiving(driver, passband: passband)
        store.tuned(toHz: 14_081_705, toleranceHz: 50)
        send(centres: [900], to: driver)
        await store.settle()
        store.tuned(toHz: 14_081_705, toleranceHz: 50)
        XCTAssertEqual(store.signals.count, 1)
    }

    func testTransmittingForgetsThePassband() async {
        let driver = Driver()
        let store = receiving(driver, passband: passband)
        send(centres: [900], to: driver)
        await store.settle()
        XCTAssertEqual(store.signals.count, 1)
        store.setTransmitting(true)
        XCTAssertTrue(store.signals.isEmpty)
        XCTAssertTrue(store.passbandLevels.isEmpty)
    }

    func testThePassbandGoesWithThePane() async {
        let driver = Driver()
        let store = receiving(driver, passband: passband)
        send(centres: [900], to: driver)
        await store.settle()
        store.update(showing: false, source: nil, reason: nil)
        XCTAssertNil(store.passband)
        XCTAssertTrue(store.signals.isEmpty)
    }

    func testTheSameSourceWithAnotherPassbandIsAnotherReceiver() {
        let driver = Driver()
        XCTAssertNotEqual(RTTYStore.Source.audio(driver, tones: tones, passband: passband).key,
                          RTTYStore.Source.audio(driver, tones: tones).key)
        XCTAssertEqual(RTTYStore.Source.audio(driver, tones: tones, passband: passband).key,
                       RTTYStore.Source.audio(driver, tones: tones, passband: passband).key)
    }

    // MARK: The radio: jumping

    static let dial = 14_081_705
    /// The mark an upper-sideband radio at `dial` shows.
    static let mark = dial + 2295

    private final class WideDriver: RTTYTonesCapable, @unchecked Sendable {
        var onStateChange: (@Sendable (RadioState) -> Void)?
        var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
        var rttyDialRelation: RTTYDialRelation? = .markAboveDial(hz: 2295)
        var rttyTones = RTTYTones(mark: 2295, space: 2125)
        var rttyReceivePassbandHz: ClosedRange<Double>? = 150.0...3200.0
        var frequencies: [Int] = []
        func start(transport: any SerialTransport) {}
        func stop() {}
        func setFrequency(hz: Int) { frequencies.append(hz) }
        func setMode(rawMode: String) {}
        func setKeyerSpeed(wpm: Int) {}
    }

    private func rig(_ driver: WideDriver = WideDriver()) -> (radio: RadioController, driver: WideDriver) {
        let radio = RadioController()
        radio.makeDriver = { _ in driver }
        radio.resolveOutputDevice = { _ in nil }
        radio.rttyStore = RTTYStore()
        let settings = AppSettings(defaults: Preferences.store)
        settings.radioID = "elecraft-k3"
        settings.portPath = "/dev/null"
        settings.voiceOutputDeviceUID = nil
        radio.connect(settings: settings)
        radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "RTTY",
                                              isTransmitting: false, dataSideband: .upper))
        XCTAssertTrue(radio.rttyPaneShows, "precondition: the pane shows")
        XCTAssertEqual(radio.radioState?.frequencyHz, Self.mark, "precondition: the mark is shown")
        addTeardownBlock { @MainActor in radio.disconnect() }
        return (radio, driver)
    }

    /// On upper sideband a signal 300 Hz higher in the audio is 300 Hz up
    /// the band: the mark and the dial both go up by 300.
    func testJumpUpTunesTheNextSignalUpTheBandOntoTheMarkers() {
        let r = rig()
        let signals = [at(900), at(2215), at(2510), at(3000)]
        XCTAssertEqual(r.radio.jumpRTTY(.up, signals: signals, tones: tones),
                       .tuned(fromHz: Self.mark, toHz: Self.mark + 300))
        XCTAssertEqual(r.driver.frequencies, [Self.dial + 300])
    }

    func testJumpDownTunesTheNextSignalDownTheBand() {
        let r = rig()
        let signals = [at(900), at(1910), at(2215), at(2510)]
        XCTAssertEqual(r.radio.jumpRTTY(.down, signals: signals, tones: tones),
                       .tuned(fromHz: Self.mark, toHz: Self.mark - 300))
        XCTAssertEqual(r.driver.frequencies, [Self.dial - 300])
    }

    /// On lower sideband the audio runs down the band: up the band is the
    /// next signal lower in the audio, and the mark goes up.
    func testJumpUpOnLowerSidebandGoesDownTheAudio() {
        let driver = WideDriver()
        driver.rttyDialRelation = .markBelowDial(hz: 2125)
        driver.rttyTones = .lowerSideband
        let radio = RadioController()
        radio.makeDriver = { _ in driver }
        radio.resolveOutputDevice = { _ in nil }
        radio.rttyStore = RTTYStore()
        let settings = AppSettings(defaults: Preferences.store)
        settings.radioID = "elecraft-k3"
        settings.portPath = "/dev/null"
        radio.connect(settings: settings)
        radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "RTTY",
                                              isTransmitting: false, dataSideband: .lower))
        addTeardownBlock { @MainActor in radio.disconnect() }
        let mark = Self.dial - 2125
        XCTAssertEqual(radio.jumpRTTY(.up, signals: [at(1910), at(2510)], tones: .lowerSideband),
                       .tuned(fromHz: mark, toHz: mark + 300))
        XCTAssertEqual(driver.frequencies, [Self.dial + 300])
    }

    func testJumpWithNoneThatWayIsRefusedAndSendsNothing() {
        let r = rig()
        XCTAssertEqual(r.radio.jumpRTTY(.up, signals: [at(900), at(2215)], tones: tones),
                       .refused(RadioController.jumpNoneUpReason))
        XCTAssertEqual(r.radio.jumpRTTY(.down, signals: [at(2215), at(3000)], tones: tones),
                       .refused(RadioController.jumpNoneDownReason))
        XCTAssertEqual(r.radio.jumpRTTY(.up, signals: [], tones: tones),
                       .refused(RadioController.jumpNoneUpReason))
        XCTAssertTrue(r.driver.frequencies.isEmpty)
    }

    func testJumpIsRefusedOnARadioThatStatesNoPassband() {
        let driver = WideDriver()
        driver.rttyReceivePassbandHz = nil
        let r = rig(driver)
        XCTAssertEqual(r.radio.jumpRTTY(.up, signals: [at(2510)], tones: tones),
                       .refused(RadioController.jumpNoPassbandReason))
        XCTAssertTrue(r.driver.frequencies.isEmpty)
    }

    func testJumpIsRefusedOutsideRTTY() {
        let r = rig()
        r.radio.disconnect()
        XCTAssertEqual(r.radio.jumpRTTY(.up, signals: [at(2510)], tones: tones),
                       .refused(RadioController.alignNotRTTYReason))
    }

    func testAClickOnAFoundSignalTakesThatSignal() {
        let r = rig()
        // 60 Hz off the signal's centre: still that signal.
        XCTAssertEqual(r.radio.jumpRTTY(toAudioHz: 1260, signals: [at(1200), at(2510)], tones: tones),
                       .tuned(fromHz: Self.mark, toHz: Self.mark - 1010))
        XCTAssertEqual(r.driver.frequencies, [Self.dial - 1010])
    }

    func testAClickOnNothingFoundPutsThatSpotBetweenTheMarkers() {
        let r = rig()
        XCTAssertEqual(r.radio.jumpRTTY(toAudioHz: 1700, signals: [at(1200)], tones: tones),
                       .tuned(fromHz: Self.mark, toHz: Self.mark - 510))
    }

    func testTheRadioStatesItsPassbandInTheSourceItOffers() throws {
        let r = rig()
        XCTAssertNil(r.radio.rttyReceiveSource, "no stream and no sound card chosen: nothing to hear from")
        XCTAssertEqual((r.driver as any RTTYTonesCapable).rttyReceivePassbandHz, 150.0...3200.0)
    }

    // MARK: Align takes the nearest when the decoder has none

    func testAlignWithTheSquelchShutTakesTheNearestFoundSignal() {
        let r = rig()
        let outcome = r.radio.alignRTTY(squelchOpen: false, offsetHz: 0,
                                        signals: [at(900), at(2010), at(3000)], tones: tones)
        XCTAssertEqual(outcome, .tuned(fromHz: Self.mark, toHz: Self.mark - 200))
        XCTAssertEqual(r.driver.frequencies, [Self.dial - 200])
    }

    /// With the decoder on a signal Align is what it was: the decoder's own
    /// offset, whatever else is in the passband.
    func testAlignWithTheSquelchOpenIsTheDecodersOffset() {
        let r = rig()
        let outcome = r.radio.alignRTTY(squelchOpen: true, offsetHz: 23.6, signals: [at(900)], tones: tones)
        XCTAssertEqual(outcome, .tuned(fromHz: Self.mark, toHz: Self.mark + 24))
    }

    func testAlignWithTheSquelchShutAndNothingFoundIsRefusedAsBefore() {
        let r = rig()
        XCTAssertEqual(r.radio.alignRTTY(squelchOpen: false, offsetHz: 0, signals: [], tones: tones),
                       .refused(RadioController.alignNoSignalReason))
        XCTAssertTrue(r.driver.frequencies.isEmpty)
    }

    func testAudioRunsUpOnTheUpperSidebandAndDownOnTheLower() {
        XCTAssertEqual(RadioController.audioRunsUp(.markAboveDial(hz: 2295)), true)
        XCTAssertEqual(RadioController.audioRunsUp(.markBelowDial(hz: 2125)), false)
        XCTAssertEqual(RadioController.audioRunsUp(.markIsDial(audio: .upper)), true)
        XCTAssertEqual(RadioController.audioRunsUp(.markIsDial(audio: .lower)), false)
        XCTAssertNil(RadioController.audioRunsUp(.markIsDial(audio: nil)))
    }

    // MARK: Keys

    func testOptionCommandArrowsJumpWhileThePaneShows() {
        let up = KeyMonitorGate.response(keyCode: 126, command: true, option: true, focus: .document,
                                         repeatRunning: false, rttyPaneLive: true)
        XCTAssertEqual(up.action, .jumpRTTYSignal(.up))
        XCTAssertTrue(up.consumesEvent)
        let down = KeyMonitorGate.response(keyCode: 125, command: true, option: true, focus: .document,
                                           repeatRunning: false, rttyPaneLive: true)
        XCTAssertEqual(down.action, .jumpRTTYSignal(.down))
    }

    /// Outside RTTY ⌥ changes nothing: the pair steps spots as it did.
    func testOptionCommandArrowsStepSpotsOutsideRTTY() {
        let up = KeyMonitorGate.response(keyCode: 126, command: true, option: true, focus: .document,
                                         repeatRunning: false)
        XCTAssertEqual(up.action, .nextSpot)
        let down = KeyMonitorGate.response(keyCode: 125, command: true, option: true, focus: .document,
                                           repeatRunning: false)
        XCTAssertEqual(down.action, .previousSpot)
    }

    func testShiftStillWalksTheCallsHeardAndPlainStepsSpots() {
        let shifted = KeyMonitorGate.response(keyCode: 126, command: true, shift: true, option: true,
                                              focus: .document, repeatRunning: false, rttyPaneLive: true)
        XCTAssertEqual(shifted.action, .moveHeardSelection(by: -1))
        let plain = KeyMonitorGate.response(keyCode: 126, command: true, focus: .document,
                                            repeatRunning: false, rttyPaneLive: true)
        XCTAssertEqual(plain.action, .nextSpot)
    }

    func testTheJumpKeysAreNamedForTheKeyTraceAndTheHints() {
        XCTAssertEqual(KeyDiagnostics.describe(.jumpRTTYSignal(.up)), "next RTTY signal up")
        XCTAssertEqual(KeyDiagnostics.describe(.jumpRTTYSignal(.down)), "next RTTY signal down")
        XCTAssertTrue(ShortcutLegend.items.contains { $0.keys == "⌥⌘↑ ⌥⌘↓" })
    }

    // MARK: The strip

    func testTheStripDrawsUpTheBandToTheRight() {
        XCTAssertEqual(RTTYPassbandView.fraction(of: 150, passband: passband, runsUp: true), 0)
        XCTAssertEqual(RTTYPassbandView.fraction(of: 3200, passband: passband, runsUp: true), 1)
        XCTAssertEqual(RTTYPassbandView.fraction(of: 150, passband: passband, runsUp: false), 1)
        XCTAssertEqual(RTTYPassbandView.hz(at: 0.25, passband: passband, runsUp: true), 912.5, accuracy: 0.001)
        XCTAssertEqual(RTTYPassbandView.hz(at: 0.25, passband: passband, runsUp: false), 2437.5, accuracy: 0.001)
        XCTAssertTrue(RTTYPane.runsUp(.markAboveDial(hz: 2295)))
        XCTAssertFalse(RTTYPane.runsUp(.markBelowDial(hz: 2125)))
        XCTAssertTrue(RTTYPane.runsUp(nil))
    }

    /// Noise is a low line and a signal stands on it: the floor (the median
    /// column) is drawn a little above the bottom, 25 dB over it is the
    /// top, and a stronger signal raises the top with it.
    func testTheStripIsScaledFromItsFloor() {
        var levels = [Float](repeating: -80, count: 100)
        var scale = RTTYPassbandView.scale(for: levels)
        XCTAssertEqual(scale.bottom, -83)
        XCTAssertEqual(scale.top, -55)
        levels[40] = -20
        scale = RTTYPassbandView.scale(for: levels)
        XCTAssertEqual(scale.bottom, -83)
        XCTAssertEqual(scale.top, -20)
        XCTAssertEqual(RTTYPassbandView.scale(for: []).top, 1)
    }

    func testTheStripSaysHowManySignalsItFound() {
        XCTAssertEqual(RTTYPassbandView.accessibilityValue([]), "No RTTY signal found")
        XCTAssertEqual(RTTYPassbandView.accessibilityValue([at(900)]), "1 RTTY signal found")
        XCTAssertEqual(RTTYPassbandView.accessibilityValue([at(900), at(2000)]), "2 RTTY signals found")
    }

    /// The strip takes room in the pane, and the window's floor is what it
    /// is without it (`RTTYPaneTests.testThePaneShowingKeepsTheWindowsFloor`).
    func testTheStripKeepsTheWindowsFloor() {
        func minimum<V: View>(of view: V) -> CGSize {
            NSHostingController(rootView: view).sizeThatFits(in: .zero)
        }
        let plain = RTTYStore()
        plain.update(showing: true, source: .audio(Driver(), tones: tones), reason: nil)
        let wide = RTTYStore()
        wide.update(showing: true, source: .audio(Driver(), tones: tones, passband: passband), reason: nil)
        addTeardownBlock { @MainActor in
            plain.update(showing: false, source: nil, reason: nil)
            wide.update(showing: false, source: nil, reason: nil)
        }
        func pane(_ store: RTTYStore) -> RTTYPane {
            RTTYPane(store: store, radio: RadioController(), status: { _ in .unworked })
        }
        // In its own row at most — in the header's row where that is wide
        // enough, and then the pane is a few points taller, not a row.
        XCTAssertLessThanOrEqual(minimum(of: pane(wide)).height - minimum(of: pane(plain)).height,
                                 RTTYPassbandView.height + 4.5, "the strip and its spacing")
        XCTAssertLessThanOrEqual(minimum(of: pane(wide)).width, 560 - 24)
        let window = minimum(of: MainView(document: LogDocument(), rttyStore: wide))
        XCTAssertLessThanOrEqual(window.width, 560, "minimum with the strip \(window)")
        XCTAssertLessThanOrEqual(window.height, 360, "minimum with the strip \(window)")
    }
}
