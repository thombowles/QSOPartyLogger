import XCTest
@testable import QSOPartyLogger

/// Receive audio from a sound card the operator picks (Article 11, "RTTY", as
/// amended 2026-12-17): the device is opened once when asked and never at
/// build time, its samples are passed on as they arrive, and every way it
/// fails — absent, at another rate, gone mid-contest — is said in words and
/// stops the capture. Driven by a fake input: no audio device is opened.
final class SoundCardReceiveAudioTests: XCTestCase {

    /// Stands in for `EngineAudioInput`.
    final class FakeInput: AudioInput, @unchecked Sendable {
        private let lock = NSLock()
        /// What `sampleRate(deviceUID:)` answers; nil = the device is absent.
        var rateAtInit: Double? = 48_000
        /// What `start` returns; nil = it throws, the device not found.
        var rateAtStart: Double? = 48_000
        private(set) var rateQueries: [String] = []
        private(set) var starts: [String] = []
        private(set) var stops = 0
        private var onSamples: (@Sendable ([Float]) -> Void)?
        private var onLost: (@Sendable (String) -> Void)?

        func sampleRate(deviceUID: String) -> Double? {
            lock.withLock { rateQueries.append(deviceUID) }
            return rateAtInit
        }

        func start(deviceUID: String, onSamples: @escaping @Sendable ([Float]) -> Void,
                   onLost: @escaping @Sendable (String) -> Void) throws -> Double {
            lock.withLock { starts.append(deviceUID) }
            guard let rateAtStart else { throw AudioInputError.deviceNotFound(deviceUID) }
            lock.withLock {
                self.onSamples = onSamples
                self.onLost = onLost
            }
            return rateAtStart
        }

        func stop() { lock.withLock { stops += 1 } }

        /// What the device delivers, whether or not the capture still wants it.
        func deliver(_ samples: [Float]) { lock.withLock { onSamples }?(samples) }
        func lose(_ why: String) { lock.withLock { onLost }?(why) }
    }

    /// What the source reported, from any thread.
    final class Reports: @unchecked Sendable {
        private let lock = NSLock()
        private var _events: [ReceiveAudioEvent] = []
        private var _samples: [[Float]] = []
        func add(_ event: ReceiveAudioEvent) { lock.withLock { _events.append(event) } }
        func add(_ samples: [Float]) { lock.withLock { _samples.append(samples) } }
        var events: [ReceiveAudioEvent] { lock.withLock { _events } }
        var samples: [[Float]] { lock.withLock { _samples } }
    }

    private func make(_ input: FakeInput, uid: String = "codec") -> (SoundCardReceiveAudio, Reports) {
        let source = SoundCardReceiveAudio(deviceUID: uid, input: input)
        let reports = Reports()
        source.onReceiveAudio = { reports.add($0) }
        source.onReceiveAudioEvent = { reports.add($0) }
        return (source, reports)
    }

    func testNothingOpensAtInit() {
        let input = FakeInput()
        let (source, reports) = make(input)
        XCTAssertEqual(input.rateQueries, ["codec"])
        XCTAssertEqual(input.starts, [])
        XCTAssertEqual(input.stops, 0)
        XCTAssertEqual(source.receiveSampleRate, 48_000)
        XCTAssertEqual(reports.events, [])
    }

    /// The device's own rate is the promise; an absent device promises 48 kHz
    /// so a pipeline can still be built, and the start then fails with words.
    func testTheRateIsTheDevicesAndFortyEightKilohertzWhenItIsAbsent() {
        let input = FakeInput()
        input.rateAtInit = 44_100
        XCTAssertEqual(SoundCardReceiveAudio(deviceUID: "codec", input: input).receiveSampleRate, 44_100)
        input.rateAtInit = nil
        XCTAssertEqual(SoundCardReceiveAudio(deviceUID: "codec", input: input).receiveSampleRate, 48_000)
    }

    func testStartingOpensTheChosenDeviceOnceAndReportsStarted() {
        let input = FakeInput()
        let (source, reports) = make(input, uid: "AppleUSBAudioEngine:codec")
        source.startReceiveAudio()
        XCTAssertEqual(input.starts, ["AppleUSBAudioEngine:codec"])
        XCTAssertEqual(reports.events, [.started])
        source.startReceiveAudio()
        XCTAssertEqual(input.starts.count, 1, "a second start does nothing")
        XCTAssertEqual(reports.events, [.started])
    }

    func testSamplesAreDeliveredAsTheyArrive() {
        let input = FakeInput()
        let (source, reports) = make(input)
        source.startReceiveAudio()
        input.deliver([0.1, 0.2])
        input.deliver([0.3])
        XCTAssertEqual(reports.samples, [[0.1, 0.2], [0.3]])
    }

    func testAMissingDeviceFailsWithWords() {
        let input = FakeInput()
        input.rateAtStart = nil
        let (source, reports) = make(input)
        source.startReceiveAudio()
        XCTAssertEqual(reports.events, [.failed(SoundCardReceiveAudio.notConnectedReason)])
        XCTAssertEqual(SoundCardReceiveAudio.notConnectedReason,
                       "The audio device for the radio's receive audio is not connected.")
        input.deliver([0.1])
        XCTAssertEqual(reports.samples, [])
    }

    func testARateOtherThanTheOnePromisedFailsWithWords() {
        let input = FakeInput()
        input.rateAtInit = 44_100
        input.rateAtStart = 48_000
        let (source, reports) = make(input)
        source.startReceiveAudio()
        XCTAssertEqual(reports.events, [.failed(
            "The radio's receive audio device changed its sample rate (48000 Hz, was 44100). Show the pane again to use it.")])
        XCTAssertEqual(input.stops, 1)
        input.deliver([0.1])
        XCTAssertEqual(reports.samples, [])
    }

    /// Review Focus 1: a USB codec unplugged mid-contest.
    func testADeviceThatGoesAwayFailsOnceAndStopsTheCapture() {
        let input = FakeInput()
        let (source, reports) = make(input)
        source.startReceiveAudio()
        input.deliver([0.1])
        input.lose("configuration changed")
        input.lose("configuration changed")
        XCTAssertEqual(reports.events, [.started, .failed("The radio's receive audio device went away.")])
        XCTAssertEqual(input.stops, 1)
        input.deliver([0.2])
        XCTAssertEqual(reports.samples, [[0.1]])
        // Asked to stop afterwards, it has nothing left to stop.
        source.stopReceiveAudio()
        XCTAssertEqual(input.stops, 1)
        XCTAssertEqual(reports.events.count, 2)
    }

    func testStoppingStopsTheCaptureAndReportsStopped() {
        let input = FakeInput()
        let (source, reports) = make(input)
        source.stopReceiveAudio()
        XCTAssertEqual(input.stops, 0, "stopping when not started does nothing")
        XCTAssertEqual(reports.events, [])
        source.startReceiveAudio()
        source.stopReceiveAudio()
        XCTAssertEqual(input.stops, 1)
        XCTAssertEqual(reports.events, [.started, .stopped])
        input.deliver([0.1])
        XCTAssertEqual(reports.samples, [])
        // And it can be started again.
        source.startReceiveAudio()
        XCTAssertEqual(input.starts.count, 2)
        XCTAssertEqual(reports.events, [.started, .stopped, .started])
    }

    /// A late word from a capture already stopped changes nothing.
    func testALossAfterStoppingIsIgnored() {
        let input = FakeInput()
        let (source, reports) = make(input)
        source.startReceiveAudio()
        source.stopReceiveAudio()
        input.lose("configuration changed")
        XCTAssertEqual(reports.events, [.started, .stopped])
        XCTAssertEqual(input.stops, 1)
    }
}
