import XCTest
@testable import QSOPartyLogger

/// The RTTY pane's model (design 2026-12-09, "Receive audio"): it starts the
/// radio's receive stream when the pane shows and stops it when the pane
/// goes, decodes off the main actor, and publishes one line per transmission
/// and the calls heard. Driven here by a fake radio and synthesized RTTY —
/// no hardware, no audio device.
@MainActor
final class RTTYStoreTests: XCTestCase {

    typealias Driver = RadioControllerRTTYTests.RTTYDriver

    private let rate = 24_000.0

    /// A store showing the pane on `driver`, this station KE5CW.
    private func receiving(_ driver: Driver, lists: RTTYCallLists = RTTYCallLists(myCall: "KE5CW")) -> RTTYStore {
        let store = RTTYStore()
        store.callLists = lists
        store.update(showing: true, source: .audio(driver, tones: .lowerSideband), reason: nil)
        return store
    }

    /// `text` sent as RTTY, then `tail` seconds of noise so the transmission
    /// completes, fed as a radio would — in packets.
    private func send(_ text: String, to driver: Driver, tail: Double = 2, seed: UInt64 = 7) {
        var samples = RTTYSender.clip(for: text, sampleRate: rate).samples
        if tail > 0 {
            samples += RTTYBench.noise(VoiceAudio.silence(seconds: tail, sampleRate: rate),
                                       snrDB: 10, seed: seed).samples
        }
        let packet = 1024
        var n = 0
        while n < samples.count {
            driver.onReceiveAudio?(Array(samples[n..<min(samples.count, n + packet)]))
            n += packet
        }
    }

    /// Lets every hop already queued for the main actor run.
    private func drainMain() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { done.resume() }
        }
    }

    private func words(_ s: String) -> String {
        s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    // MARK: The stream

    func testShowingThePaneStartsTheStreamOnceAndWaitsForAudio() {
        let driver = Driver()
        let store = receiving(driver)
        XCTAssertEqual(driver.receiveStarts, 1)
        XCTAssertNotNil(driver.onReceiveAudio)
        XCTAssertEqual(store.status, .notReady(RTTYStore.waitingReason))
        // The same radio again: nothing new.
        store.update(showing: true, source: .audio(driver, tones: .lowerSideband), reason: nil)
        XCTAssertEqual(driver.receiveStarts, 1)
        XCTAssertEqual(driver.receiveStops, 0)
    }

    /// The tones belong to the source as it is offered: the same object with
    /// other tones is a new receiver, stopped and started again, listening
    /// for the new ones.
    func testTheSameSourceWithOtherTonesIsAttachedAgain() {
        let driver = Driver()
        let store = receiving(driver)
        store.update(showing: true, source: .audio(driver, tones: RTTYTones(mark: 2295, space: 2125)), reason: nil)
        XCTAssertEqual(driver.receiveStops, 1)
        XCTAssertEqual(driver.receiveStarts, 2)
        XCTAssertEqual(store.tones.mark, 2295)
    }

    /// Receive audio that comes from no radio at all — a sound card, say.
    private final class FakeAudio: ReceiveAudioSource, @unchecked Sendable {
        let receiveSampleRate = 48_000.0
        var onReceiveAudio: (@Sendable ([Float]) -> Void)?
        var onReceiveAudioEvent: (@Sendable (ReceiveAudioEvent) -> Void)?
        var starts = 0
        func startReceiveAudio() { starts += 1 }
        func stopReceiveAudio() {}
    }

    func testASourceThatIsNotARadioIsHeard() async {
        let audio = FakeAudio()
        XCTAssertFalse((audio as AnyObject) is any RadioDriver)
        let store = RTTYStore()
        store.callLists = RTTYCallLists(myCall: "KE5CW")
        store.update(showing: true, source: .audio(audio, tones: .lowerSideband), reason: nil)
        XCTAssertEqual(audio.starts, 1)
        let rate = audio.receiveSampleRate
        let samples = RTTYSender.clip(for: "CQ RU K5ZD K5ZD CQ", sampleRate: rate).samples
            + RTTYBench.noise(VoiceAudio.silence(seconds: 2, sampleRate: rate), snrDB: 10, seed: 7).samples
        var n = 0
        while n < samples.count {
            audio.onReceiveAudio?(Array(samples[n..<min(samples.count, n + 1024)]))
            n += 1024
        }
        await store.settle()
        XCTAssertEqual(store.lines.count, 1)
        XCTAssertEqual(store.heard.map(\.call), ["K5ZD"])
    }

    /// A key outlives its source — the store keeps the failed one's — so a
    /// new source must never be taken for a freed one that lay at the same
    /// address, or it would never be started.
    func testAFreedSourcesKeyIsNeverANewOnes() {
        var previous: AnyHashable?
        for _ in 0..<500 {
            let key = RTTYStore.Source.audio(FakeAudio(), tones: .lowerSideband).key
            if let previous { XCTAssertNotEqual(key, previous) }
            previous = key
        }
    }

    func testAHiddenPaneStartsNothing() {
        let driver = Driver()
        let store = RTTYStore()
        store.update(showing: false, source: .audio(driver, tones: .lowerSideband), reason: "the station's digital mode is FT8")
        XCTAssertEqual(store.status, .hidden)
        XCTAssertEqual(driver.receiveStarts, 0)
        XCTAssertNil(driver.onReceiveAudio)
    }

    func testThePaneWithoutReceiveAudioSaysWhy() {
        let store = RTTYStore()
        store.update(showing: true, source: nil, reason: nil)
        XCTAssertEqual(store.status, .notReady(RTTYStore.noReceiveAudioReason))
    }

    // MARK: Decoding

    func testASynthesizedCQIsOneLineAndItsCallIsHeard() async {
        let driver = Driver()
        let store = receiving(driver)
        send("CQ RU K5ZD K5ZD CQ", to: driver)
        await store.settle()
        XCTAssertEqual(store.status, .receiving)
        XCTAssertEqual(store.lines.count, 1)
        XCTAssertEqual(words(store.lines.first?.text ?? ""), "CQ RU K5ZD K5ZD CQ")
        XCTAssertEqual(store.lines.first?.isOwn, false)
        XCTAssertEqual(store.heard.map(\.call), ["K5ZD"])
    }

    func testNothingIsAddedWhileThisStationTransmits() async {
        let driver = Driver()
        let store = receiving(driver)
        store.setTransmitting(true)
        send("CQ RU K5ZD K5ZD CQ", to: driver)
        await store.settle()
        XCTAssertTrue(store.lines.isEmpty)
        XCTAssertTrue(store.heard.isEmpty)
        // And after: decoding resumes.
        store.setTransmitting(false)
        send("CQ RU N6RO N6RO CQ", to: driver)
        await store.settle()
        XCTAssertEqual(store.heard.map(\.call), ["N6RO"])
    }

    func testHeardIsOneEntryPerCallNewestFirst() async {
        let driver = Driver()
        let store = receiving(driver)
        send("K5ZD K5ZD", to: driver, seed: 1)
        send("N6RO N6RO", to: driver, seed: 2)
        send("K5ZD K5ZD", to: driver, seed: 3)
        await store.settle()
        XCTAssertEqual(store.lines.count, 3)
        XCTAssertEqual(store.heard.map(\.call), ["K5ZD", "N6RO"])
    }

    func testHeardKeepsTheTenNewest() async {
        let calls = ["W1AW", "K1AR", "K5ZD", "N6RO", "W0YK", "K9YC", "N2IC", "W7AY", "K3LR", "W2GD", "K4XS"]
        let driver = Driver()
        let store = receiving(driver)
        send(calls.map { "\($0) \($0)" }.joined(separator: " "), to: driver)
        await store.settle()
        XCTAssertEqual(store.heard.count, RTTYStore.heardLimit)
        XCTAssertEqual(store.heard.map(\.call), Array(calls.reversed().prefix(10)))
    }

    func testThisStationsOwnCallIsNeverHeard() async {
        let driver = Driver()
        let store = receiving(driver)
        send("K5ZD K5ZD DE KE5CW KE5CW", to: driver)
        await store.settle()
        XCTAssertEqual(store.heard.map(\.call), ["K5ZD"])
    }

    func testAListedCallIsMarkedSo() async {
        let driver = Driver()
        var lists = RTTYCallLists(myCall: "KE5CW")
        lists.superCheck = ["K5ZD"]
        let store = receiving(driver, lists: lists)
        send("CQ RU K5ZD K5ZD CQ", to: driver)
        send("CQ RU N6RO N6RO CQ", to: driver)
        await store.settle()
        XCTAssertEqual(store.heard.first { $0.call == "K5ZD" }?.isListed, true)
        XCTAssertEqual(store.heard.first { $0.call == "N6RO" }?.isListed, false)
    }

    /// While a signal is there the offset means something; with the squelch
    /// shut it does not, and the pane never says "On tune".
    func testOnTuneOnlyWhileTheSquelchIsOpen() async {
        let driver = Driver()
        let store = receiving(driver)
        send("CQ RU K5ZD K5ZD CQ", to: driver, tail: 0)
        await store.settle()
        XCTAssertTrue(store.isSquelchOpen)
        XCTAssertLessThanOrEqual(abs(store.offsetHz), RTTYStore.onTuneHz)
        XCTAssertTrue(store.isOnTune)
        XCTAssertEqual(store.spectrum.count, RTTYStore.spectrumBins)
        send("", to: driver, tail: 3)
        await store.settle()
        XCTAssertFalse(store.isSquelchOpen)
        XCTAssertFalse(store.isOnTune)
    }

    /// A reading from before this station transmitted is not the signal
    /// after it: the squelch shuts and the offset clears when the
    /// transmission starts, so Align is refused until a fresh reading
    /// arrives — and a reading delivered during the pause is not taken.
    func testTheTuningReadingIsClearedWhenThisStationTransmits() async {
        let driver = Driver()
        let store = receiving(driver)
        send("CQ RU K5ZD K5ZD CQ", to: driver, tail: 0)
        await store.settle()
        XCTAssertTrue(store.isSquelchOpen, "precondition: a reading")
        store.setTransmitting(true)
        XCTAssertFalse(store.isSquelchOpen)
        XCTAssertEqual(store.offsetHz, 0)
        // Audio the pipeline had before the pause, delivered during it.
        send("RYRYRYRY", to: driver, tail: 0)
        await store.settle()
        XCTAssertFalse(store.isSquelchOpen, "nothing is read while transmitting")
        store.setTransmitting(false)
        XCTAssertFalse(store.isSquelchOpen, "shut until a fresh reading — Align says no signal")
        XCTAssertEqual(store.offsetHz, 0)
    }

    // MARK: Stopping

    func testLeavingRTTYStopsTheStreamAndClearsTheCallsHeard() async {
        let driver = Driver()
        let store = receiving(driver)
        send("CQ RU K5ZD K5ZD CQ", to: driver)
        await store.settle()
        XCTAssertFalse(store.heard.isEmpty)
        store.update(showing: false, source: nil, reason: "the station's digital mode is FT8")
        XCTAssertEqual(driver.receiveStops, 1)
        XCTAssertNil(driver.onReceiveAudio)
        XCTAssertNil(driver.onReceiveAudioEvent)
        XCTAssertEqual(store.status, .hidden)
        XCTAssertTrue(store.heard.isEmpty)
        XCTAssertFalse(store.isOnTune)
    }

    /// The seam's own sequence on a disconnect: the controller forgets the
    /// relation, the pane follows it away, and the stream is stopped.
    func testADisconnectStopsTheStreamAndClearsTheCallsHeard() async {
        let driver = Driver()
        driver.rttyDialRelation = .markBelowDial(hz: 2125)
        let radio = RadioController()
        radio.makeDriver = { _ in driver }
        let settings = AppSettings(defaults: Preferences.store)
        settings.radioID = "elecraft-k3"
        settings.portPath = "/dev/null"
        radio.connect(settings: settings)
        radio.driverDidReportState(RadioState(frequencyHz: 14_087_125, rawMode: "RTTY",
                                              isTransmitting: false, dataSideband: .lower))
        let store = RTTYStore()
        store.update(showing: radio.rttyPaneShows, source: radio.rttyReceiveSource, reason: nil)
        XCTAssertEqual(driver.receiveStarts, 1)
        send("CQ RU K5ZD K5ZD CQ", to: driver)
        await store.settle()
        XCTAssertEqual(store.heard.map(\.call), ["K5ZD"])

        radio.disconnect()
        store.update(showing: radio.rttyPaneShows, source: radio.rttyReceiveSource,
                     reason: radio.rttyPaneHiddenReason)
        XCTAssertEqual(driver.receiveStops, 1)
        XCTAssertEqual(store.status, .hidden)
        XCTAssertTrue(store.heard.isEmpty)
    }

    func testAFailedStreamIsNotReadyWithTheDriversWords() async {
        let driver = Driver()
        let store = receiving(driver)
        driver.onReceiveAudioEvent?(.started)
        driver.onReceiveAudioEvent?(.failed("The radio refused the receive stream: no DAX channel free"))
        await drainMain()
        XCTAssertEqual(store.status, .notReady("The radio refused the receive stream: no DAX channel free"))
        XCTAssertNil(driver.onReceiveAudio)
    }

    /// A stream the radio failed is not started again by the next update
    /// with the same radio: a server that always sends what the app cannot
    /// use would otherwise fail again on every one. The words stay on show.
    func testAFailedStreamIsNotRestartedOnEveryUpdate() async {
        let driver = Driver()
        let store = receiving(driver)
        driver.onReceiveAudioEvent?(.failed("The TCI server sent receive audio in a form this app cannot read"))
        await drainMain()
        for _ in 0..<3 {
            store.update(showing: true, source: .audio(driver, tones: .lowerSideband), reason: nil)
        }
        XCTAssertEqual(driver.receiveStarts, 1)
        XCTAssertEqual(store.status, .notReady("The TCI server sent receive audio in a form this app cannot read"))
        XCTAssertNil(driver.onReceiveAudio)
    }

    /// What can fix it starts it again: the pane hidden and shown, or
    /// another radio.
    func testAFailedStreamStartsAgainWhenThePaneIsShownAgain() async {
        let driver = Driver()
        let store = receiving(driver)
        driver.onReceiveAudioEvent?(.failed("no"))
        await drainMain()
        store.update(showing: false, source: nil, reason: "the radio is not in the data mode RTTY uses on it")
        store.update(showing: true, source: .audio(driver, tones: .lowerSideband), reason: nil)
        XCTAssertEqual(driver.receiveStarts, 2)
        XCTAssertEqual(store.status, .notReady(RTTYStore.waitingReason))

        driver.onReceiveAudioEvent?(.failed("no"))
        await drainMain()
        let other = Driver()
        store.update(showing: true, source: .audio(other, tones: .lowerSideband), reason: nil)
        XCTAssertEqual(other.receiveStarts, 1, "another radio is started")
    }

    /// A start cut off by a disconnect: `.stopped` with no `.started`.
    func testAStopWithNoStartBeforeItIsAccepted() async {
        let driver = Driver()
        let store = receiving(driver)
        let stopped = driver.onReceiveAudioEvent
        stopped?(.stopped)
        await drainMain()
        XCTAssertEqual(store.status, .notReady(RTTYStore.stoppedReason))
        // Showing again on the same radio starts it again.
        store.update(showing: true, source: .audio(driver, tones: .lowerSideband), reason: nil)
        XCTAssertEqual(driver.receiveStarts, 2)
    }

    /// Words from a stream already let go change nothing.
    func testAnOldStreamsEventsAreIgnored() async {
        let driver = Driver()
        let store = receiving(driver)
        let old = driver.onReceiveAudioEvent
        store.update(showing: false, source: nil, reason: "left RTTY")
        store.update(showing: true, source: .audio(driver, tones: .lowerSideband), reason: nil)
        old?(.failed("stale"))
        await drainMain()
        XCTAssertEqual(store.status, .notReady(RTTYStore.waitingReason))
    }

    // MARK: Receive audio going quiet

    /// A clock the test turns by hand.
    private final class Clock { var now = Date(timeIntervalSince1970: 1_800_000_000) }

    private func receivingWithClock(_ driver: Driver) async -> (RTTYStore, Clock) {
        let clock = Clock()
        let store = receiving(driver)
        store.now = { clock.now }
        send("CQ RU K5ZD K5ZD CQ", to: driver)
        await store.settle()
        store.checkForStall()
        XCTAssertEqual(store.status, .receiving)
        return (store, clock)
    }

    /// "Receiving" only while samples arrive: a radio that goes quiet without
    /// a word is said to have gone quiet.
    func testReceiveAudioThatStopsArrivingIsSaid() async {
        let driver = Driver()
        let (store, clock) = await receivingWithClock(driver)
        clock.now += 1
        store.checkForStall()
        XCTAssertEqual(store.status, .receiving, "a second is not a stall")
        clock.now += 2
        store.checkForStall()
        XCTAssertEqual(store.status, .notReady(RTTYStore.stallReason))
    }

    func testReceiveAudioResumingIsReceivingAgain() async {
        let driver = Driver()
        let (store, clock) = await receivingWithClock(driver)
        clock.now += 3
        store.checkForStall()
        XCTAssertEqual(store.status, .notReady(RTTYStore.stallReason))
        send("CQ RU N6RO N6RO CQ", to: driver)
        await store.settle()
        store.checkForStall()
        XCTAssertEqual(store.status, .receiving)
    }

    /// The measure is samples arriving, not text published: quiet audio
    /// that decodes to nothing keeps the pane receiving.
    func testQuietAudioStillArrivingIsNotAStall() async {
        let driver = Driver()
        let (store, clock) = await receivingWithClock(driver)
        for _ in 0..<5 {
            clock.now += 1
            driver.onReceiveAudio?([Float](repeating: 0, count: 1024))
            store.checkForStall()
        }
        XCTAssertEqual(store.status, .receiving)
    }

    /// A transmit pause the app made, however long and whether or not the
    /// radio sends audio meanwhile, is not the radio going quiet; the clock
    /// starts again when it ends.
    func testATransmitPauseLongerThanTheTimeoutIsNotAStall() async {
        let driver = Driver()
        let (store, clock) = await receivingWithClock(driver)
        store.setTransmitting(true)
        clock.now += 10
        store.checkForStall()
        XCTAssertEqual(store.status, .receiving)
        store.setTransmitting(false)
        clock.now += 1
        store.checkForStall()
        XCTAssertEqual(store.status, .receiving, "the clock restarts when transmitting ends")
        clock.now += 2
        store.checkForStall()
        XCTAssertEqual(store.status, .notReady(RTTYStore.stallReason), "then silence is a stall again")
    }

    // MARK: Clearing twice

    /// A transmission open across two clears (two QSYs beyond the tuning
    /// tolerance, say — a logged contact clears only its own call) still
    /// adds no call after the second.
    func testASecondClearKeepsAnOpenBurstSpent() async {
        let driver = Driver()
        let store = receiving(driver)
        let samples = RTTYSender.clip(for: "K5ZD K5ZD CQ CQ CQ CQ TEST TEST TEST", sampleRate: rate).samples
            + RTTYBench.noise(VoiceAudio.silence(seconds: 2, sampleRate: rate), snrDB: 10, seed: 9).samples
        let first = Int(3.5 * rate), second = Int(4.5 * rate)
        driver.onReceiveAudio?(Array(samples[0..<first]))
        await store.settle()
        XCTAssertEqual(store.heard.map(\.call), ["K5ZD"])
        store.clearHeard()
        driver.onReceiveAudio?(Array(samples[first..<second]))
        await store.settle()
        store.clearHeard()
        driver.onReceiveAudio?(Array(samples[second...]))
        await store.settle()
        XCTAssertEqual(store.lines.count, 1, "one transmission throughout")
        XCTAssertTrue(store.heard.isEmpty, "heard \(store.heard.map(\.call))")
    }

    // MARK: QSY

    func testAQSYBeyondTheToleranceEmptiesTheCallsHeard() async {
        let driver = Driver()
        let store = receiving(driver)
        store.tuned(toHz: 14_085_000, toleranceHz: 50)
        send("CQ RU K5ZD K5ZD CQ", to: driver)
        await store.settle()
        store.tuned(toHz: 14_085_040, toleranceHz: 50)
        XCTAssertEqual(store.heard.map(\.call), ["K5ZD"], "within the tolerance")
        store.tuned(toHz: 14_085_200, toleranceHz: 50)
        XCTAssertTrue(store.heard.isEmpty)
    }

    // MARK: Lines

    func testOwnSendsAreLinesOfTheirOwn() {
        let store = RTTYStore()
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        store.noteSent("K5ZD 599 TX TX", at: at)
        XCTAssertEqual(store.lines.count, 1)
        XCTAssertEqual(store.lines[0].text, "K5ZD 599 TX TX")
        XCTAssertTrue(store.lines[0].isOwn)
        XCTAssertEqual(store.lines[0].time, at)
    }

    func testLinesCapAtTwoThousand() {
        let store = RTTYStore()
        for i in 0..<2100 { store.noteSent("line \(i)", at: Date()) }
        XCTAssertEqual(store.lines.count, RTTYStore.lineLimit)
        XCTAssertEqual(store.lines.first?.text, "line 100")
        XCTAssertEqual(store.lines.last?.text, "line 2099")
    }

    // MARK: The lists

    func testAListedCallIsFoundInsideGarbage() {
        var lists = RTTYCallLists()
        lists.spots = ["K5ZD"]
        XCTAssertEqual(lists.listedCalls(in: "XQK5ZDPL"), ["K5ZD"])
        XCTAssertEqual(lists.listedCalls(in: "XQK"), [])
        XCTAssertTrue(lists.isListed("K5ZD"))
        XCTAssertFalse(lists.isListed("N6RO"))
    }

    func testEachListCounts() {
        for keyPath in [\RTTYCallLists.superCheck, \.callHistory, \.log, \.spots] {
            var lists = RTTYCallLists()
            lists[keyPath: keyPath] = ["N6RO"]
            XCTAssertTrue(lists.isListed("N6RO"), "\(keyPath)")
        }
    }
}
