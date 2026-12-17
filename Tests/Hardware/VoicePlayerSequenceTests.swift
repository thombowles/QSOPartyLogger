import XCTest
@testable import QSOPartyLogger

/// The lead → play → tail → unkey sequence, and abort at every point, driven
/// through a fake output and a hand-cranked scheduler. No audio device.
final class VoicePlayerSequenceTests: XCTestCase {

    final class FakeOutput: AudioOutput, @unchecked Sendable {
        var started: [(audio: VoiceAudio, device: String?, gain: Float)] = []
        var stops = 0
        var failStart = false
        var completion: (@Sendable (Bool) -> Void)?
        var presentationLatencyMs = 0

        func start(_ audio: VoiceAudio, deviceUID: String?, gain: Float,
                   completion: @escaping @Sendable (Bool) -> Void) throws {
            if failStart {
                throw NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "no device"])
            }
            started.append((audio, deviceUID, gain))
            self.completion = completion
        }

        func stop() { stops += 1 }
    }

    /// Captures scheduled blocks so the test decides when time passes.
    final class ManualScheduler: @unchecked Sendable {
        var pending: [(ms: Int, block: @Sendable () -> Void)] = []
        func schedule(_ ms: Int, _ block: @escaping @Sendable () -> Void) { pending.append((ms, block)) }
        func fireNext() { let p = pending.removeFirst(); p.block() }
    }

    /// Everything the player reports, gathered on one object the closures
    /// can capture (they are `@Sendable`, so no local `var`).
    final class Log: @unchecked Sendable {
        var keys: [Bool] = []
        var events: [TransmitAudioEvent] = []
    }

    private let clip = VoiceAudio(sampleRate: 48_000, samples: [0.1, 0.2])

    /// The watchdog's timers, held apart from the lead and tail so the tests
    /// above step the sequence exactly as before.
    private var watchdog = ManualScheduler()

    private func make() -> (VoicePlayer, FakeOutput, ManualScheduler, Log) {
        let out = FakeOutput()
        let clock = ManualScheduler()
        watchdog = ManualScheduler()
        let player = VoicePlayer(output: out, schedule: clock.schedule, watchdog: watchdog.schedule)
        return (player, out, clock, Log())
    }

    func testFullSequenceKeysLeadsPlaysTailsUnkeys() {
        let (player, out, clock, log) = make()
        player.play(clip, deviceUID: "dev", gain: 0.6, keyRadio: { log.keys.append($0) },
                    leadMs: 120, tailMs: 100) { log.events.append($0) }

        XCTAssertEqual(log.keys, [true], "keyed at once")
        XCTAssertTrue(out.started.isEmpty, "no audio during the lead")
        XCTAssertEqual(clock.pending.first?.ms, 120)
        clock.fireNext()
        XCTAssertEqual(out.started.count, 1)
        XCTAssertEqual(out.started[0].device, "dev")
        XCTAssertEqual(out.started[0].gain, 0.6)
        XCTAssertEqual(log.events, [.started])
        out.completion?(true)                       // last sample left the device
        XCTAssertEqual(clock.pending.first?.ms, 100)
        XCTAssertEqual(log.keys, [true], "still keyed through the tail")
        clock.fireNext()
        XCTAssertEqual(log.keys, [true, false])
        XCTAssertEqual(log.events, [.started, .finished])
    }

    func testVOXNeverKeysAndHasNoLeadOrTail() {
        let (player, out, clock, log) = make()
        player.play(clip, deviceUID: nil, gain: 1, keyRadio: nil, leadMs: 120, tailMs: 100) { log.events.append($0) }
        XCTAssertEqual(out.started.count, 1, "no lead without a radio to key")
        XCTAssertTrue(clock.pending.isEmpty)
        out.completion?(true)
        XCTAssertEqual(log.events, [.started, .finished], "no tail either")
    }

    func testStopDuringLeadUnkeysAndNeverPlays() {
        let (player, out, clock, log) = make()
        player.play(clip, deviceUID: nil, gain: 1, keyRadio: { log.keys.append($0) },
                    leadMs: 120, tailMs: 100) { log.events.append($0) }
        player.stop()
        XCTAssertEqual(log.keys, [true, false])
        XCTAssertEqual(log.events, [.stopped])
        clock.fireNext()                              // the stale lead timer fires
        XCTAssertTrue(out.started.isEmpty, "a cancelled lead must not start audio")
        XCTAssertEqual(log.events, [.stopped], "and reports nothing more")
    }

    func testStopMidClipUnkeysAtOnceAndSkipsTheTail() {
        let (player, out, clock, log) = make()
        player.play(clip, deviceUID: nil, gain: 1, keyRadio: { log.keys.append($0) },
                    leadMs: 0, tailMs: 100) { log.events.append($0) }
        XCTAssertTrue(clock.pending.isEmpty, "a zero lead starts at once")
        XCTAssertEqual(log.events, [.started])
        player.stop()
        XCTAssertEqual(out.stops, 1)
        XCTAssertEqual(log.keys, [true, false])
        XCTAssertEqual(log.events, [.started, .stopped])
        out.completion?(false)                         // the output reports the interrupted end
        XCTAssertEqual(log.events, [.started, .stopped], "no second terminal event")
    }

    func testStartFailureUnkeysAndReportsTheReason() {
        let (player, out, clock, log) = make()
        out.failStart = true
        player.play(clip, deviceUID: nil, gain: 1, keyRadio: { log.keys.append($0) },
                    leadMs: 10, tailMs: 0) { log.events.append($0) }
        clock.fireNext()
        XCTAssertEqual(log.keys, [true, false])
        XCTAssertEqual(log.events, [.failed("no device")])
    }

    func testSecondPlayReplacesTheFirst() {
        let (player, out, clock, log) = make()
        let second = Log()
        player.play(clip, deviceUID: nil, gain: 1, keyRadio: nil, leadMs: 0, tailMs: 0) { log.events.append($0) }
        XCTAssertEqual(log.events, [.started])
        player.play(clip, deviceUID: nil, gain: 1, keyRadio: nil, leadMs: 0, tailMs: 0) { second.events.append($0) }
        XCTAssertEqual(log.events, [.started, .stopped])
        XCTAssertEqual(out.stops, 1)
        XCTAssertEqual(second.events, [.started])
        XCTAssertTrue(clock.pending.isEmpty)
        out.completion?(true)
        XCTAssertEqual(second.events, [.started, .finished])
        XCTAssertEqual(log.events, [.started, .stopped], "the first play's completion never leaks")
    }

    // MARK: The watchdog — an output that never says its last sample left

    /// 100 ms of audio at 48 kHz.
    private let tenthOfASecond = VoiceAudio(sampleRate: 48_000, samples: [Float](repeating: 0.1, count: 4800))

    /// The output device pulled mid-message: its completion never comes. Past
    /// the clip, its tail and a second, the player stops the output, unkeys
    /// and says so — the radio is never left keyed with nothing to end it.
    func testAnOutputThatNeverFinishesIsStoppedUnkeyedAndFailed() {
        let (player, out, clock, log) = make()
        player.play(tenthOfASecond, deviceUID: "dev", gain: 1, keyRadio: { log.keys.append($0) },
                    leadMs: 120, tailMs: 100) { log.events.append($0) }
        XCTAssertTrue(watchdog.pending.isEmpty, "not armed during the lead")
        clock.fireNext()
        XCTAssertEqual(log.events, [.started])
        XCTAssertEqual(watchdog.pending.map(\.ms), [100 + 100 + 1000], "clip + tail + 1 s")
        watchdog.fireNext()
        XCTAssertEqual(out.stops, 1, "the output is stopped")
        XCTAssertEqual(log.keys, [true, false], "and the radio unkeyed")
        XCTAssertEqual(log.events, [.started, .failed(VoicePlayer.outputLostReason)])
        XCTAssertEqual(VoicePlayer.outputLostReason, "The radio's audio output went away.")
        out.completion?(true)                           // a completion after all
        XCTAssertTrue(clock.pending.isEmpty, "no tail for a play already over")
        XCTAssertEqual(log.events, [.started, .failed(VoicePlayer.outputLostReason)])
    }

    /// VOX has no tail, so the watchdog waits the clip and a second.
    func testUnderVOXTheWatchdogWaitsNoTail() {
        let (player, out, _, log) = make()
        player.play(tenthOfASecond, deviceUID: nil, gain: 1, keyRadio: nil, leadMs: 120, tailMs: 100) {
            log.events.append($0)
        }
        XCTAssertEqual(watchdog.pending.map(\.ms), [100 + 1000])
        watchdog.fireNext()
        XCTAssertEqual(out.stops, 1)
        XCTAssertEqual(log.events, [.started, .failed(VoicePlayer.outputLostReason)])
    }

    /// Review Minor 2: an output that presents its samples late (Bluetooth,
    /// AirPlay — a second or two behind) reports its last sample late too, so
    /// the watchdog waits that latency as well, read once the output started.
    func testTheWatchdogWaitsOutTheOutputsLatency() {
        let (player, out, clock, log) = make()
        out.presentationLatencyMs = 1800
        player.play(tenthOfASecond, deviceUID: "dev", gain: 1, keyRadio: { log.keys.append($0) },
                    leadMs: 120, tailMs: 100) { log.events.append($0) }
        clock.fireNext()
        XCTAssertEqual(watchdog.pending.map(\.ms), [100 + 100 + 1000 + 1800], "clip + tail + 1 s + latency")
        out.completion?(true)                           // the last sample, 1.8 s late
        watchdog.fireNext()
        clock.fireNext()
        XCTAssertEqual(log.events, [.started, .finished])
    }

    /// A play whose last sample left in time is never failed — in its tail,
    /// or after it.
    func testAPlayThatFinishedIsNeverFailedByTheWatchdog() {
        let (player, out, clock, log) = make()
        player.play(tenthOfASecond, deviceUID: nil, gain: 1, keyRadio: { log.keys.append($0) },
                    leadMs: 0, tailMs: 100) { log.events.append($0) }
        out.completion?(true)
        watchdog.fireNext()                             // late, mid-tail
        XCTAssertEqual(log.events, [.started])
        XCTAssertEqual(log.keys, [true], "still keyed through the tail")
        clock.fireNext()
        XCTAssertEqual(log.events, [.started, .finished])
        XCTAssertEqual(log.keys, [true, false])
        XCTAssertEqual(out.stops, 0)
    }

    /// A stopped play's watchdog, and one from a play replaced, do nothing.
    func testAStoppedOrReplacedPlaysWatchdogIsQuiet() {
        let (player, out, _, log) = make()
        let second = Log()
        player.play(tenthOfASecond, deviceUID: nil, gain: 1, keyRadio: nil, leadMs: 0, tailMs: 0) { log.events.append($0) }
        player.play(tenthOfASecond, deviceUID: nil, gain: 1, keyRadio: nil, leadMs: 0, tailMs: 0) { second.events.append($0) }
        XCTAssertEqual(watchdog.pending.count, 2)
        watchdog.fireNext()                             // the first play's
        XCTAssertEqual(log.events, [.started, .stopped])
        XCTAssertEqual(second.events, [.started], "the play on now is untouched")
        XCTAssertEqual(out.stops, 1, "only the replacing stop")
        player.stop()
        watchdog.fireNext()
        XCTAssertEqual(second.events, [.started, .stopped])
    }

    /// Review Minor 7: the words a failed play reports reach the radio bar,
    /// so a missing output device is said without its UID (the log has it).
    func testAMissingOutputDeviceIsSaidWithoutItsUID() {
        let words = EngineAudioOutput.OutputError.deviceNotFound("AppleUSBAudioEngine:C-Media:1234").localizedDescription
        XCTAssertEqual(words, "The radio's audio output device is not connected.")
        XCTAssertFalse(words.contains("AppleUSBAudioEngine"))
    }

    func testStopWithNothingPlayingIsQuiet() {
        let (player, out, _, _) = make()
        player.stop()
        XCTAssertEqual(out.stops, 0)
    }
}
