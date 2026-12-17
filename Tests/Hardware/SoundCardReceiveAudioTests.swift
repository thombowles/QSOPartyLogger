import XCTest
@testable import QSOPartyLogger

/// Receive audio from a sound card the operator picks (Article 11, "RTTY", as
/// amended 2026-12-17): the device is opened once when asked and never at
/// build time, its samples are passed on as they arrive at the rate promised,
/// and every way it fails — absent, refusing, with no input, access off, gone
/// mid-contest — is said in fixed words and stops the capture. A change that
/// is not the device going (another device appearing, the device's rate
/// moving) restarts the capture and says nothing. Driven by a fake input: no
/// audio device is opened and no real permission prompt is raised.
final class SoundCardReceiveAudioTests: XCTestCase {

    /// Stands in for `EngineAudioInput`.
    final class FakeInput: AudioInput, @unchecked Sendable {
        private let lock = NSLock()
        var permission: AudioInputPermission = .allowed
        /// What `sampleRate(deviceUID:)` answers; nil = the device is absent.
        var rateAtInit: Double? = 48_000
        /// What `start` returns; nil = it throws `failure`.
        var rateAtStart: Double? = 48_000
        var failure: any Error = AudioInputError.deviceNotFound("AppleUSBAudioEngine:codec")
        /// Fired from inside `start`, before it returns — a change that
        /// arrives while the capture is still opening.
        var changeDuringStart: AudioInputChange?
        /// The device leaves the list as `start` is tried — gone between the
        /// look that found it and the open.
        var vanishOnStart = false
        private(set) var rateQueries: [String] = []
        private(set) var starts: [String] = []
        private(set) var stops = 0
        private var onSamples: (@Sendable ([Float]) -> Void)?
        private var onChange: (@Sendable (AudioInputChange) -> Void)?

        func sampleRate(deviceUID: String) -> Double? {
            lock.withLock { rateQueries.append(deviceUID) }
            return rateAtInit
        }

        func start(deviceUID: String, onSamples: @escaping @Sendable ([Float]) -> Void,
                   onChange: @escaping @Sendable (AudioInputChange) -> Void) throws -> Double {
            lock.withLock { starts.append(deviceUID) }
            if vanishOnStart { rateAtInit = nil }
            guard let rateAtStart else { throw failure }
            lock.withLock {
                self.onSamples = onSamples
                self.onChange = onChange
            }
            if let change = changeDuringStart {
                changeDuringStart = nil
                onChange(change)
            }
            return rateAtStart
        }

        func stop() { lock.withLock { stops += 1 } }

        /// Every time the operator would have been asked; the answer waits
        /// for `answer(_:)`. No real prompt is raised.
        private(set) var requests = 0
        private var pendingAnswers: [@Sendable (Bool) -> Void] = []

        func requestPermission(_ answer: @escaping @Sendable (Bool) -> Void) {
            lock.withLock {
                requests += 1
                pendingAnswers.append(answer)
            }
        }

        /// The operator answers the prompt: macOS records it, then says so.
        func answer(_ granted: Bool) {
            permission = granted ? .allowed : .denied
            let answers: [@Sendable (Bool) -> Void] = lock.withLock {
                defer { pendingAnswers = [] }
                return pendingAnswers
            }
            answers.forEach { $0(granted) }
        }

        /// What the device delivers, whether or not the capture still wants it.
        func deliver(_ samples: [Float]) { lock.withLock { onSamples }?(samples) }
        func change(_ change: AudioInputChange) { lock.withLock { onChange }?(change) }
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

    // MARK: Failing to open, in fixed words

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

    /// Present, but it would not be made the capture's device: not "not
    /// connected", which would claim what is not so.
    func testADeviceThatRefusesToBeSelectedSaysSo() {
        let input = FakeInput()
        input.rateAtStart = nil
        input.failure = AudioInputError.deviceRefused("AppleUSBAudioEngine:codec", -10851)
        let (source, reports) = make(input)
        source.startReceiveAudio()
        XCTAssertEqual(reports.events, [.failed(SoundCardReceiveAudio.refusedReason)])
        XCTAssertEqual(SoundCardReceiveAudio.refusedReason,
                       "The radio's receive audio device is connected but would not open for listening.")
    }

    func testADeviceWithNoInputSaysSo() {
        let input = FakeInput()
        input.rateAtStart = nil
        input.failure = AudioInputError.noInput("AppleUSBAudioEngine:codec")
        let (source, reports) = make(input)
        source.startReceiveAudio()
        XCTAssertEqual(reports.events, [.failed(SoundCardReceiveAudio.noInputReason)])
        XCTAssertEqual(SoundCardReceiveAudio.noInputReason,
                       "The device chosen for the radio's receive audio has no input — choose the one the radio's audio goes into.")
    }

    /// Whatever else went wrong is said in one fixed sentence: never the
    /// device's UID, never CoreAudio's own text.
    func testAnyOtherFailureIsOneFixedSentence() {
        let input = FakeInput()
        input.rateAtStart = nil
        input.failure = NSError(domain: "com.apple.coreaudio.avfaudio", code: -10868)
        let (source, reports) = make(input, uid: "AppleUSBAudioEngine:codec")
        source.startReceiveAudio()
        XCTAssertEqual(reports.events, [.failed(SoundCardReceiveAudio.couldNotOpenReason)])
        XCTAssertEqual(SoundCardReceiveAudio.couldNotOpenReason,
                       "The radio's receive audio device could not be opened.")
        for event in reports.events {
            guard case .failed(let words) = event else { continue }
            XCTAssertFalse(words.contains("AppleUSBAudioEngine"))
            XCTAssertFalse(words.contains("-10868"))
        }
    }

    /// Access off: the device is never opened, and the words say where to
    /// turn it on. Read, never asked — asking shows a prompt.
    func testMicrophoneAccessOffSaysWhereToAllowItAndOpensNothing() {
        let input = FakeInput()
        input.permission = .denied
        let (source, reports) = make(input)
        source.startReceiveAudio()
        XCTAssertEqual(input.starts, [])
        XCTAssertEqual(reports.events, [.failed(SoundCardReceiveAudio.accessDeniedReason)])
        XCTAssertEqual(SoundCardReceiveAudio.accessDeniedReason,
                       "This app may not hear audio inputs. Allow it in System Settings › Privacy & Security › Microphone, then show the pane again.")

        let restricted = FakeInput()
        restricted.permission = .restricted
        let (other, otherReports) = make(restricted)
        other.startReceiveAudio()
        XCTAssertEqual(restricted.starts, [])
        XCTAssertEqual(otherReports.events, [.failed(SoundCardReceiveAudio.accessRestrictedReason)])
    }

    /// Final review Important 3: not yet asked, a start asks the operator
    /// once — as the recorder does — and opens nothing until the answer.
    /// Given, the device opens by itself: the pane need not be shown again.
    func testAccessNotYetAskedIsAskedOnceAndTheDeviceOpensWhenGiven() {
        let input = FakeInput()
        input.permission = .notAsked
        let (source, reports) = make(input)
        XCTAssertEqual(input.requests, 0, "building the source asks nothing")
        source.startReceiveAudio()
        XCTAssertEqual(input.requests, 1)
        XCTAssertEqual(input.starts, [], "nothing opened before the answer")
        XCTAssertEqual(reports.events, [])
        source.startReceiveAudio()
        XCTAssertEqual(input.requests, 1, "asked once")
        input.answer(true)
        XCTAssertEqual(input.starts, ["codec"])
        XCTAssertEqual(reports.events, [.started])
        input.deliver([0.1])
        XCTAssertEqual(reports.samples, [[0.1]])
    }

    /// Refused at the prompt: the sentence that says where to allow it, and
    /// nothing opened.
    func testAccessRefusedAtThePromptSaysWhereToAllowItAndOpensNothing() {
        let input = FakeInput()
        input.permission = .notAsked
        let (source, reports) = make(input)
        source.startReceiveAudio()
        input.answer(false)
        XCTAssertEqual(input.starts, [])
        XCTAssertEqual(reports.events, [.failed(SoundCardReceiveAudio.accessDeniedReason)])
        XCTAssertTrue(source.hasFailed)
    }

    /// Stopped (the pane hidden) before the operator answered: the answer
    /// opens nothing. Shown again while the prompt is still up, it is not
    /// asked a second time, and the answer opens the capture that waits.
    func testAnAnswerAfterTheStopOpensNothingAndAStartWhileAskingAsksNoMore() {
        let input = FakeInput()
        input.permission = .notAsked
        let (source, reports) = make(input)
        source.startReceiveAudio()
        source.stopReceiveAudio()
        source.startReceiveAudio()
        XCTAssertEqual(input.requests, 1, "the prompt still up is not raised again")
        input.answer(true)
        XCTAssertEqual(input.starts, ["codec"], "the capture that waits opens, once")
        XCTAssertEqual(reports.events, [.stopped, .started])

        let other = FakeInput()
        other.permission = .notAsked
        let (stopped, stoppedReports) = make(other)
        stopped.startReceiveAudio()
        stopped.stopReceiveAudio()
        other.answer(true)
        XCTAssertEqual(other.starts, [], "an answer after the stop opens nothing")
        XCTAssertEqual(stoppedReports.events, [.stopped])
    }

    /// Already allowed, or already refused: never asked.
    func testAccessAlreadyDecidedIsNeverAsked() {
        for permission in [AudioInputPermission.allowed, .denied, .restricted] {
            let input = FakeInput()
            input.permission = permission
            let (source, _) = make(input)
            source.startReceiveAudio()
            XCTAssertEqual(input.requests, 0, "\(permission)")
        }
    }

    // MARK: The rate

    /// A device that opens at a rate other than the one promised is heard
    /// anyway, converted to the promised rate — nothing for the operator to do.
    func testARateOtherThanTheOnePromisedIsConvertedToIt() {
        let input = FakeInput()
        input.rateAtInit = 44_100
        input.rateAtStart = 48_000
        let (source, reports) = make(input)
        source.startReceiveAudio()
        XCTAssertEqual(reports.events, [.started])
        XCTAssertEqual(input.stops, 0)
        input.deliver([Float](repeating: 0.5, count: 4800))
        let delivered = reports.samples.reduce(0) { $0 + $1.count }
        XCTAssertEqual(Double(delivered), 4410, accuracy: 2)
    }

    /// The device's rate moved under a running capture: it is opened again at
    /// the new rate and decoding goes on at the promised one, unannounced.
    func testARateChangeRestartsTheCaptureAndKeepsTheRatePromised() {
        let input = FakeInput()
        let (source, reports) = make(input)
        source.startReceiveAudio()
        input.rateAtInit = 44_100
        input.rateAtStart = 44_100
        input.change(.sampleRateChanged)
        XCTAssertEqual(reports.events, [.started])
        XCTAssertEqual(input.starts.count, 2)
        XCTAssertEqual(input.stops, 1)
        XCTAssertEqual(source.receiveSampleRate, 48_000)
        input.deliver([Float](repeating: 0.5, count: 4410))
        let delivered = reports.samples.reduce(0) { $0 + $1.count }
        XCTAssertEqual(Double(delivered), 4800, accuracy: 2)
    }

    /// A tone keeps its shape through the conversion, block after block.
    func testTheConversionFollowsAToneAcrossBlocks() {
        let from = 44_100.0, to = 48_000.0, hz = 2125.0
        let tone = (0..<44_100).map { Float(sin(2 * .pi * hz * Double($0) / from)) }
        let whole = StreamResampler(from: from, to: to)
        let once = whole.process(tone)
        let pieces = StreamResampler(from: from, to: to)
        var inPieces: [Float] = []
        var n = 0
        for size in [1, 7, 512, 1000, 3] where n < tone.count {
            inPieces += pieces.process(Array(tone[n..<min(tone.count, n + size)]))
            n += size
        }
        inPieces += pieces.process(Array(tone[n...]))
        XCTAssertEqual(inPieces.count, once.count, "the blocks it comes in change nothing")
        let apart = zip(inPieces, once).map { abs($0 - $1) }.max() ?? 0
        XCTAssertLessThan(apart, 1e-4, "beyond the rounding of where each sample falls")
        XCTAssertEqual(Double(once.count), 48_000, accuracy: 2)
        var worst: Float = 0
        for (i, value) in once.enumerated() {
            worst = max(worst, abs(value - Float(sin(2 * .pi * hz * Double(i) / to))))
        }
        XCTAssertLessThan(worst, 0.02)
    }

    // MARK: The device going, and a change that is not that

    /// Review Focus 1: a USB codec unplugged mid-contest.
    func testADeviceThatDiesIsReportedOnceAndStopsTheCapture() {
        let input = FakeInput()
        let (source, reports) = make(input)
        source.startReceiveAudio()
        input.deliver([0.1])
        input.change(.deviceGone)
        input.change(.deviceGone)
        XCTAssertEqual(reports.events, [.started, .failed("The radio's receive audio device went away.")])
        XCTAssertEqual(input.stops, 1)
        input.deliver([0.2])
        XCTAssertEqual(reports.samples, [[0.1]])
        // Asked to stop afterwards, it has nothing left to stop.
        source.stopReceiveAudio()
        XCTAssertEqual(input.stops, 1)
        XCTAssertEqual(reports.events.count, 2)
    }

    /// Headphones connecting, another program's output appearing: the
    /// engine's configuration changed, the chosen device did not go. The
    /// capture is opened again and nothing is said.
    func testAnUnrelatedChangeIsNotALoss() {
        let input = FakeInput()
        let (source, reports) = make(input)
        source.startReceiveAudio()
        input.change(.engineReconfigured)
        XCTAssertEqual(reports.events, [.started])
        XCTAssertEqual(input.starts.count, 2)
        input.deliver([0.4])
        XCTAssertEqual(reports.samples, [[0.4]])
    }

    /// The engine stopped and, looked at again, the device is not there.
    func testAChangeThatLeavesTheDeviceAbsentIsALoss() {
        let input = FakeInput()
        let (source, reports) = make(input)
        source.startReceiveAudio()
        input.rateAtInit = nil
        input.change(.engineReconfigured)
        XCTAssertEqual(reports.events, [.started, .failed(SoundCardReceiveAudio.wentAwayReason)])
        XCTAssertEqual(input.starts.count, 1)
    }

    /// The reopen after a change fails because the device is leaving as it
    /// is opened: it went away — not "could not be opened".
    func testAReopenThatFailsAsTheDeviceGoesSaysItWentAway() {
        let input = FakeInput()
        let (source, reports) = make(input)
        source.startReceiveAudio()
        input.rateAtStart = nil
        input.failure = NSError(domain: "com.apple.coreaudio.avfaudio", code: -10868)
        input.vanishOnStart = true
        input.change(.engineReconfigured)
        XCTAssertEqual(input.starts.count, 2, "it was tried again")
        XCTAssertEqual(reports.events, [.started, .failed(SoundCardReceiveAudio.wentAwayReason)])
        XCTAssertTrue(source.hasFailed)
    }

    /// A reopen that fails with the device still listed could not be opened.
    func testAReopenThatFailsWithTheDeviceListedCouldNotBeOpened() {
        let input = FakeInput()
        let (source, reports) = make(input)
        source.startReceiveAudio()
        input.rateAtStart = nil
        input.failure = NSError(domain: "com.apple.coreaudio.avfaudio", code: -10868)
        input.change(.engineReconfigured)
        XCTAssertEqual(reports.events, [.started, .failed(SoundCardReceiveAudio.couldNotOpenReason)])
    }

    /// Review Important 2: an engine that keeps reconfiguring itself is
    /// reopened at most three times in ten seconds; the next change fails the
    /// capture in words, stops it, and is logged — no restart storm.
    func testACaptureThatKeepsReopeningGivesUpInWords() {
        let input = FakeInput()
        let now = Clock()
        let source = SoundCardReceiveAudio(deviceUID: "codec", input: input, clock: { now.t })
        let reports = Reports()
        source.onReceiveAudioEvent = { reports.add($0) }
        source.onReceiveAudio = { reports.add($0) }
        source.startReceiveAudio()
        for t in [0.5, 1.0, 1.5] {
            now.t = t
            input.change(.engineReconfigured)
        }
        XCTAssertEqual(input.starts.count, 4, "three reopens")
        XCTAssertEqual(reports.events, [.started])
        XCTAssertFalse(source.hasFailed)
        now.t = 2.0
        input.change(.engineReconfigured)
        XCTAssertEqual(input.starts.count, 4, "not a fourth")
        XCTAssertEqual(input.stops, 4, "the capture is stopped")
        XCTAssertEqual(reports.events, [.started, .failed(SoundCardReceiveAudio.couldNotOpenReason)])
        XCTAssertTrue(source.hasFailed)
        input.deliver([0.1])
        XCTAssertEqual(reports.samples, [])
        // Started again (the pane shown again), it has its full allowance.
        source.startReceiveAudio()
        XCTAssertFalse(source.hasFailed)
        now.t = 2.5
        input.change(.engineReconfigured)
        XCTAssertEqual(input.starts.count, 6)
        XCTAssertEqual(reports.events.last, .started)
    }

    /// Timers the test fires by hand.
    final class Later: @unchecked Sendable {
        private let lock = NSLock()
        private var _pending: [(seconds: TimeInterval, block: @Sendable () -> Void)] = []
        var pending: [TimeInterval] { lock.withLock { _pending.map(\.seconds) } }
        func schedule(_ seconds: TimeInterval, _ block: @escaping @Sendable () -> Void) {
            lock.withLock { _pending.append((seconds, block)) }
        }
        func fireAll() {
            let all = lock.withLock { defer { _pending = [] }; return _pending }
            all.forEach { $0.block() }
        }
    }

    /// Counts a word.
    final class Count: @unchecked Sendable {
        private let lock = NSLock()
        private var _n = 0
        var n: Int { lock.withLock { _n } }
        func add() { lock.withLock { _n += 1 } }
    }

    /// Review Minor 3: a capture that gave up — a deliberate rate change in
    /// Audio MIDI Setup can post two changes, and two such changes in ten
    /// seconds use up the allowance — is not given up for good. Once its
    /// window has passed it says it may be tried again, once, so the app can
    /// build a new one with no toggling of the pane.
    func testACaptureThatGaveUpSaysItMayBeTriedAgainOnceItsWindowHasPassed() {
        let input = FakeInput()
        let now = Clock()
        let later = Later()
        let source = SoundCardReceiveAudio(deviceUID: "codec", input: input, clock: { now.t },
                                           after: later.schedule)
        let mayTry = Count()
        source.onMayTryAgain = { mayTry.add() }
        source.startReceiveAudio()
        for t in [0.5, 1.0, 1.5, 2.0] {
            now.t = t
            input.change(.sampleRateChanged)
        }
        XCTAssertTrue(source.hasFailed, "precondition: it gave up")
        XCTAssertEqual(later.pending, [SoundCardReceiveAudio.reopenWindow], "a word due once the window has passed")
        XCTAssertEqual(mayTry.n, 0, "not before")
        later.fireAll()
        XCTAssertEqual(mayTry.n, 1)
        later.fireAll()
        XCTAssertEqual(mayTry.n, 1, "once")
    }

    /// Started again before the window passed, it has nothing to say then.
    func testACaptureStartedAgainBeforeItsWindowPassedSaysNothing() {
        let input = FakeInput()
        let now = Clock()
        let later = Later()
        let source = SoundCardReceiveAudio(deviceUID: "codec", input: input, clock: { now.t },
                                           after: later.schedule)
        let mayTry = Count()
        source.onMayTryAgain = { mayTry.add() }
        source.startReceiveAudio()
        for t in [0.5, 1.0, 1.5, 2.0] {
            now.t = t
            input.change(.engineReconfigured)
        }
        source.startReceiveAudio()
        later.fireAll()
        XCTAssertEqual(mayTry.n, 0)
        // A loss that is not a storm waits for the device list, as before.
        input.change(.deviceGone)
        XCTAssertTrue(later.pending.isEmpty)
    }

    /// Reopens spread out over time are each fine: the window slides.
    func testReopensSpreadOverTimeAreNotAStorm() {
        let input = FakeInput()
        let now = Clock()
        let source = SoundCardReceiveAudio(deviceUID: "codec", input: input, clock: { now.t })
        let reports = Reports()
        source.onReceiveAudioEvent = { reports.add($0) }
        source.startReceiveAudio()
        for t in stride(from: 4.0, through: 40.0, by: 4.0) {
            now.t = t
            input.change(.engineReconfigured)
        }
        XCTAssertEqual(input.starts.count, 11)
        XCTAssertEqual(reports.events, [.started])
    }

    /// Whether the capture failed, as the app reads it on a device-list
    /// change: set by a failure, cleared by a start.
    func testAFailureIsRememberedUntilTheNextStart() {
        let input = FakeInput()
        let (source, _) = make(input)
        XCTAssertFalse(source.hasFailed)
        source.startReceiveAudio()
        input.change(.deviceGone)
        XCTAssertTrue(source.hasFailed)
        source.startReceiveAudio()
        XCTAssertFalse(source.hasFailed)
        input.rateAtStart = nil
        source.stopReceiveAudio()
        source.startReceiveAudio()
        XCTAssertTrue(source.hasFailed, "a start that fails")
    }

    /// A clock the test turns.
    final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var _t: TimeInterval = 0
        var t: TimeInterval {
            get { lock.withLock { _t } }
            set { lock.withLock { _t = newValue } }
        }
    }

    /// A change heard while the capture was still opening is looked at once
    /// it is open.
    func testAChangeDuringTheStartIsLookedAtOnceOpen() {
        let input = FakeInput()
        input.changeDuringStart = .engineReconfigured
        let (source, reports) = make(input)
        source.startReceiveAudio()
        XCTAssertEqual(reports.events, [.started])
        XCTAssertEqual(input.starts.count, 2)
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
        input.change(.deviceGone)
        input.change(.engineReconfigured)
        XCTAssertEqual(reports.events, [.started, .stopped])
        XCTAssertEqual(input.stops, 1)
        XCTAssertEqual(input.starts.count, 1)
    }

    /// A source let go while its capture runs closes the device.
    func testASourceFreedWhileRunningStopsTheCapture() {
        let input = FakeInput()
        var source: SoundCardReceiveAudio? = SoundCardReceiveAudio(deviceUID: "codec", input: input)
        source?.startReceiveAudio()
        XCTAssertEqual(input.stops, 0)
        source = nil
        XCTAssertEqual(input.stops, 1)
        // One never started is freed without touching the device.
        var idle: SoundCardReceiveAudio? = SoundCardReceiveAudio(deviceUID: "codec", input: input)
        XCTAssertNotNil(idle)
        idle = nil
        XCTAssertEqual(input.stops, 1)
    }
}
