import XCTest
@testable import QSOPartyLogger

/// The receive audio heard on this Mac (⇧⌘H, 2026-12-20): off until asked
/// for, played only while there is receive audio, and never on the device the
/// radio's transmit audio goes out on. Driven by a fake output — no audio
/// device is opened.
@MainActor
final class RTTYMonitorTests: XCTestCase {

    private final class Output: ReceiveAudioMonitoring, @unchecked Sendable {
        var outputDeviceUID: String? = "mac-speakers"
        var failsToStart = false
        var rates: [Double] = []
        var stops = 0
        var played = 0
        var onStopped: (@Sendable () -> Void)?
        private var open = false

        struct Failure: Error {}

        func start(sampleRate: Double, onStopped: @escaping @Sendable () -> Void) throws {
            if failsToStart { throw Failure() }
            rates.append(sampleRate)
            self.onStopped = onStopped
            open = true
        }

        func play(_ samples: [Float]) { if open { played += samples.count } }

        func stop() {
            stops += 1
            open = false
        }
    }

    private final class Audio: ReceiveAudioSource, @unchecked Sendable {
        let receiveSampleRate = 48_000.0
        var onReceiveAudio: (@Sendable ([Float]) -> Void)?
        var onReceiveAudioEvent: (@Sendable (ReceiveAudioEvent) -> Void)?
        func startReceiveAudio() {}
        func stopReceiveAudio() {}
    }

    private func store(_ output: Output, radioOut: String? = "radio-card") -> RTTYStore {
        let store = RTTYStore()
        store.monitorOutput = output
        store.radioOutputUID = radioOut
        return store
    }

    private func show(_ store: RTTYStore, _ audio: Audio) {
        store.update(showing: true, source: .audio(audio, tones: .lowerSideband), reason: nil)
    }

    private func drainMain() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { done.resume() }
        }
    }

    func testNothingIsPlayedUntilAskedFor() {
        let output = Output()
        let audio = Audio()
        let store = store(output)
        show(store, audio)
        audio.onReceiveAudio?([0.1, 0.2])
        XCTAssertEqual(store.monitor, .off)
        XCTAssertTrue(output.rates.isEmpty)
        XCTAssertEqual(output.played, 0)
    }

    func testAskedForItPlaysWhatTheSourceDeliversAtItsRate() {
        let output = Output()
        let audio = Audio()
        let store = store(output)
        show(store, audio)
        store.toggleMonitor()
        XCTAssertEqual(store.monitor, .on)
        XCTAssertEqual(output.rates, [48_000])
        audio.onReceiveAudio?([0.1, 0.2, 0.3])
        XCTAssertEqual(output.played, 3)
    }

    func testASecondPressTurnsItOff() {
        let output = Output()
        let audio = Audio()
        let store = store(output)
        show(store, audio)
        store.toggleMonitor()
        store.toggleMonitor()
        XCTAssertEqual(store.monitor, .off)
        XCTAssertEqual(output.stops, 1)
        audio.onReceiveAudio?([0.1])
        XCTAssertEqual(output.played, 0)
    }

    /// The Mac's output being the radio's transmit device would put receive
    /// audio into the radio: refused, in words, and nothing is opened.
    func testItIsNeverPlayedOnTheRadiosOwnOutput() {
        let output = Output()
        output.outputDeviceUID = "radio-card"
        let store = store(output)
        show(store, Audio())
        store.toggleMonitor()
        XCTAssertEqual(store.monitor, .unavailable(RTTYStore.monitorSameDeviceReason))
        XCTAssertTrue(output.rates.isEmpty)
    }

    /// The radio's output chosen afterwards, onto the device being played on.
    func testChoosingTheMacsOutputForTheRadioStopsIt() {
        let output = Output()
        let store = store(output)
        show(store, Audio())
        store.toggleMonitor()
        store.radioOutputUID = "mac-speakers"
        XCTAssertEqual(store.monitor, .unavailable(RTTYStore.monitorSameDeviceReason))
        XCTAssertEqual(output.stops, 1)
        store.radioOutputUID = "radio-card"
        XCTAssertEqual(store.monitor, .on)
    }

    func testAMacWithNoOutputSaysSo() {
        let output = Output()
        output.outputDeviceUID = nil
        let store = store(output)
        show(store, Audio())
        store.toggleMonitor()
        XCTAssertEqual(store.monitor, .unavailable(RTTYStore.monitorNoOutputReason))
    }

    func testAnOutputThatWillNotOpenSaysSo() {
        let output = Output()
        output.failsToStart = true
        let store = store(output)
        show(store, Audio())
        store.toggleMonitor()
        XCTAssertEqual(store.monitor, .unavailable(RTTYStore.monitorFailedReason))
    }

    /// Asked for before there is audio, it waits, and plays once there is;
    /// the pane going stops it, and coming back starts it again.
    func testItFollowsTheReceiveAudio() {
        let output = Output()
        let store = store(output)
        store.update(showing: true, source: nil, reason: "No input chosen")
        store.toggleMonitor()
        XCTAssertEqual(store.monitor, .unavailable(RTTYStore.monitorWaitingReason))
        show(store, Audio())
        XCTAssertEqual(store.monitor, .on)
        store.update(showing: false, source: nil, reason: nil)
        XCTAssertNotEqual(store.monitor, .on)
        XCTAssertEqual(output.stops, 1)
        show(store, Audio())
        XCTAssertEqual(store.monitor, .on)
        XCTAssertEqual(output.rates.count, 2)
    }

    func testTheRadiosOwnModemHasNoAudioToPlay() {
        let output = Output()
        let store = store(output)
        store.update(showing: true, source: .text(RTTYStoreTests.TextModem()), reason: nil)
        store.toggleMonitor()
        XCTAssertEqual(store.monitor, .unavailable(RTTYStore.monitorNoAudioReason))
        XCTAssertTrue(output.rates.isEmpty)
    }

    /// The Mac's output changed under it: opened again on the new one —
    /// unless the new one is the radio's.
    func testTheMacsOutputChangingIsLookedAtAgain() async {
        let output = Output()
        let store = store(output)
        show(store, Audio())
        store.toggleMonitor()
        output.onStopped?()
        await drainMain()
        XCTAssertEqual(store.monitor, .on)
        XCTAssertEqual(output.rates.count, 2)
        output.outputDeviceUID = "radio-card"
        output.onStopped?()
        await drainMain()
        XCTAssertEqual(store.monitor, .unavailable(RTTYStore.monitorSameDeviceReason))
        XCTAssertEqual(output.rates.count, 2)
    }

    func testAnOutputThatWillNotSettleIsGivenUp() async {
        let output = Output()
        let store = store(output)
        show(store, Audio())
        store.toggleMonitor()
        for _ in 0...RTTYStore.monitorReopenLimit {
            output.onStopped?()
            await drainMain()
        }
        XCTAssertEqual(store.monitor, .unavailable(RTTYStore.monitorFailedReason))
        XCTAssertEqual(output.rates.count, 1 + RTTYStore.monitorReopenLimit)
    }

    // MARK: The key and the button

    func testShiftCommandHTogglesItWhileThePaneShows() {
        let shown = KeyMonitorGate.response(keyCode: 4, command: true, shift: true, focus: .document,
                                            repeatRunning: false, rttyPaneLive: true)
        XCTAssertEqual(shown.action, .toggleRTTYMonitor)
        XCTAssertTrue(shown.consumesEvent)
    }

    /// Outside RTTY the key is not ours; ⌘H and ⌥⌘H never are.
    func testTheKeyPassesThroughOutsideRTTYAndWithoutShift() {
        let hidden = KeyMonitorGate.response(keyCode: 4, command: true, shift: true, focus: .document,
                                             repeatRunning: false)
        XCTAssertNil(hidden.action)
        XCTAssertFalse(hidden.consumesEvent)
        for (shift, option) in [(false, false), (false, true), (true, true)] {
            let response = KeyMonitorGate.response(keyCode: 4, command: true, shift: shift, option: option,
                                                   focus: .document, repeatRunning: false, rttyPaneLive: true)
            XCTAssertNil(response.action)
            XCTAssertFalse(response.consumesEvent)
        }
    }

    /// A shortcut, so a running repeat CQ is left on the air.
    func testTheKeyLeavesARunningRepeatAlone() {
        let response = KeyMonitorGate.response(keyCode: 4, command: true, shift: true, focus: .document,
                                               repeatRunning: true, rttyPaneLive: true)
        XCTAssertFalse(response.stopsRepeat)
        XCTAssertFalse(response.abortsTransmission)
    }

    func testTheKeyIsNamedForTheKeyTraceAndTheHints() {
        XCTAssertEqual(KeyDiagnostics.describe(.toggleRTTYMonitor), "hear RTTY receive audio")
        XCTAssertTrue(ShortcutLegend.items.contains { $0.keys == "⇧⌘H" })
    }

    func testTheButtonShowsOffOnAndWhyNot() {
        XCTAssertEqual(RTTYPaneHeader.monitorSymbol(.off), "speaker.slash")
        XCTAssertEqual(RTTYPaneHeader.monitorSymbol(.on), "speaker.wave.2.fill")
        XCTAssertEqual(RTTYPaneHeader.monitorSymbol(.unavailable("x")), "speaker.badge.exclamationmark")
        XCTAssertTrue(RTTYPaneHeader.monitorIsRefused(.unavailable("x")))
        XCTAssertFalse(RTTYPaneHeader.monitorIsRefused(.on))
        XCTAssertTrue(RTTYPaneHeader.monitorHelp(.off).contains("⇧⌘H"))
        XCTAssertTrue(RTTYPaneHeader.monitorHelp(.unavailable(RTTYStore.monitorSameDeviceReason))
            .hasPrefix(RTTYStore.monitorSameDeviceReason))
        XCTAssertEqual(RTTYPaneHeader.monitorValue(.unavailable("why")), "why")
    }
}
