import XCTest
@testable import QSOPartyLogger

final class RTTYMultiReceiverTests: XCTestCase {
    private let rate = 24_000.0
    private let line = "CQ RU KE5CW KE5CW TEST"
    private let other = "W1AW 599 CT KE5CW"

    /// Feeds `samples` in `chunk`s, keeping each burst's latest state, in the
    /// order bursts were first seen.
    private final class Collector {
        var bursts: [UUID: RTTYBurst] = [:]
        var order: [UUID] = []
        var list: [RTTYBurst] { order.map { bursts[$0]! } }

        func take(_ changed: [RTTYBurst]) {
            for burst in changed {
                if bursts[burst.id] == nil { order.append(burst.id) }
                bursts[burst.id] = burst
            }
        }
    }

    private func noise(seconds: Double, seed: UInt64) -> [Float] {
        RTTYBench.noise(VoiceAudio.silence(seconds: seconds, sampleRate: rate), snrDB: 10, seed: seed).samples
    }

    private func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    func testStandardIsTheFirstSettingAndTheOthersDiffer() {
        XCTAssertEqual(RTTYMultiReceiver.settings.first, .standard)
        XCTAssertEqual(RTTYMultiReceiver.settings.count, 3)
        XCTAssertTrue(RTTYMultiReceiver.settings.contains(.flutter))
        XCTAssertTrue(RTTYMultiReceiver.settings.contains(.selective))
        XCTAssertEqual(Set(RTTYMultiReceiver.settings.map { "\($0)" }).count, 3)
    }

    /// The burst stays open while the squelch is, and for a second after it
    /// shuts; then it is complete.
    func testABurstCompletesOnceTheSquelchHasBeenShutForASecond() {
        let receiver = RTTYMultiReceiver(sampleRate: rate)
        let collector = Collector()
        let clip = RTTYSender.clip(for: line, sampleRate: rate).samples
        collector.take(receiver.process(clip))
        XCTAssertTrue(receiver.isSquelchOpen)
        let tail = noise(seconds: 4, seed: 41)
        let step = 240    // 10 ms
        var shutAt: Int?
        var completeAt: Int?
        var n = 0
        while n < tail.count {
            collector.take(receiver.process(Array(tail[n..<(n + step)])))
            n += step
            if shutAt == nil && !receiver.isSquelchOpen { shutAt = n }
            if receiver.isSquelchOpen { shutAt = nil }
            if completeAt == nil, collector.list.first?.isComplete == true { completeAt = n }
        }
        XCTAssertEqual(collector.list.count, 1)
        guard let shut = shutAt, let complete = completeAt else {
            return XCTFail("squelch shut at \(String(describing: shutAt)), complete at \(String(describing: completeAt))")
        }
        let seconds = Double(complete - shut) / rate
        XCTAssertGreaterThanOrEqual(seconds, 1 - 0.011, "complete \(seconds) s after the squelch shut")
        XCTAssertLessThanOrEqual(seconds, 1.05, "complete \(seconds) s after the squelch shut")
        XCTAssertEqual(trimmed(collector.list[0].text), line)
    }

    func testTwoTransmissionsTwoSecondsApartAreTwoBursts() {
        let receiver = RTTYMultiReceiver(sampleRate: rate)
        let collector = Collector()
        let first = RTTYSender.clip(for: line, sampleRate: rate).samples
        let second = RTTYSender.clip(for: other, sampleRate: rate).samples
        let audio = first + noise(seconds: 2, seed: 42) + second + noise(seconds: 2, seed: 43)
        var n = 0
        while n < audio.count {
            let end = min(audio.count, n + 4096)
            collector.take(receiver.process(Array(audio[n..<end])))
            n = end
        }
        let bursts = collector.list
        XCTAssertEqual(bursts.count, 2, bursts.map(\.text).debugDescription)
        guard bursts.count == 2 else { return }
        XCTAssertEqual(trimmed(bursts[0].text), line)
        XCTAssertEqual(trimmed(bursts[1].text), other)
        XCTAssertTrue(bursts[0].isComplete)
        XCTAssertLessThan(bursts[0].startedAt, bursts[1].startedAt)
        // Its first character: the carriage return after four idles.
        XCTAssertEqual(bursts[1].startedAt, Double(first.count) / rate + 2 + 4 * 7.5 / RTTYTiming.baud, accuracy: 0.01)
    }

    func testMergedOutputDoesNotDependOnChunkSize() {
        let audio = RTTYSender.clip(for: line, sampleRate: rate).samples + noise(seconds: 2, seed: 44)
        var texts: [[String]] = []
        for chunk in [1, 333, 4096] {
            let receiver = RTTYMultiReceiver(sampleRate: rate)
            let collector = Collector()
            var n = 0
            while n < audio.count {
                let end = min(audio.count, n + chunk)
                collector.take(receiver.process(Array(audio[n..<end])))
                n = end
            }
            texts.append(collector.list.map(\.text) + collector.list.map { "\($0.startedAt) \($0.isComplete)" })
        }
        XCTAssertEqual(texts[0], texts[1])
        XCTAssertEqual(texts[1], texts[2])
    }

    func testOffsetIsThePrintingSettingsWhileTheSquelchIsOpen() {
        for shift in [40.0, -40.0] {
            let tones = RTTYTones(mark: 2125 + shift, space: 2295 + shift)
            let clip = RTTYSender.clip(for: RTTYBench.text, sampleRate: rate, tones: tones)
            let receiver = RTTYMultiReceiver(sampleRate: rate)
            _ = receiver.process(Array(clip.samples.prefix(Int(20 * rate))))
            XCTAssertTrue(receiver.isSquelchOpen)
            XCTAssertEqual(receiver.offsetHz, shift, accuracy: 5, "shift \(shift)")
        }
    }

    func testAlternatesAreTheOtherSettingsTextWhereItDiffers() {
        let receiver = RTTYMultiReceiver(sampleRate: rate)
        let collector = Collector()
        collector.take(receiver.process(RTTYSender.clip(for: line, sampleRate: rate).samples + noise(seconds: 2, seed: 45)))
        guard let burst = collector.list.first else { return XCTFail("no burst") }
        // Clean: every setting copies it alike, so nothing differs.
        XCTAssertEqual(burst.alternates, [])
        XCTAssertFalse(burst.alternates.contains(burst.text))
    }

    func testSpectrumOfACleanSignalPeaksInTheBinsHoldingTheTones() {
        let receiver = RTTYMultiReceiver(sampleRate: rate)
        // Hold mark, then space, long enough for each to fill the window:
        // the spectrum shows both when both are in it, so feed a character
        // stream and look at the average.
        let clip = RTTYSender.clip(for: "RYRYRYRYRYRYRYRYRYRY", sampleRate: rate).samples
        var total = [Float](repeating: 0, count: 64)
        var looks = 0
        var n = 0
        while n + 2400 <= clip.count {
            _ = receiver.process(Array(clip[n..<(n + 2400)]))
            n += 2400
            let s = receiver.spectrum(bins: 64)
            XCTAssertEqual(s.count, 64)
            for i in 0..<64 { total[i] += pow(10, s[i] / 10) }
            looks += 1
        }
        XCTAssertGreaterThan(looks, 5)
        let markBin = RTTYMultiReceiver.spectrumBin(of: 2125, bins: 64, tones: .lowerSideband)
        let spaceBin = RTTYMultiReceiver.spectrumBin(of: 2295, bins: 64, tones: .lowerSideband)
        XCTAssertNotEqual(markBin, spaceBin)
        let ranked = total.indices.sorted { total[$0] > total[$1] }
        XCTAssertEqual(Set(ranked.prefix(2)), [markBin, spaceBin], "bins \(ranked.prefix(4))")
        // And they are peaks, well above the bins between them.
        let middle = (markBin + spaceBin) / 2
        XCTAssertGreaterThan(total[markBin], 10 * total[middle])
        XCTAssertGreaterThan(total[spaceBin], 10 * total[middle])
        XCTAssertEqual(receiver.spectrum(bins: 0), [])
    }

    func testResetForgetsTheBurstAndTheSquelch() {
        let receiver = RTTYMultiReceiver(sampleRate: rate)
        _ = receiver.process(RTTYSender.clip(for: line, sampleRate: rate).samples)
        XCTAssertTrue(receiver.isSquelchOpen)
        receiver.reset()
        XCTAssertFalse(receiver.isSquelchOpen)
        XCTAssertEqual(receiver.offsetHz, 0)
        let changed = receiver.process(RTTYSender.clip(for: other, sampleRate: rate).samples + noise(seconds: 2, seed: 46))
        XCTAssertEqual(changed.count, 1)
        XCTAssertEqual(trimmed(changed.first?.text ?? ""), other)
    }

    /// Three receivers on 24 kHz audio must run well under real time. The
    /// ratio is printed for the report (a Debug, unoptimised build).
    func testThreeSettingsRunWellUnderRealTime() {
        let clip = RTTYBench.noise(RTTYSender.clip(for: RTTYBench.text, sampleRate: rate), snrDB: 0, seed: 47)
        let receiver = RTTYMultiReceiver(sampleRate: rate)
        let started = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        var n = 0
        while n < clip.samples.count {
            let end = min(clip.samples.count, n + 2400)
            _ = receiver.process(Array(clip.samples[n..<end]))
            n = end
        }
        let elapsed = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - started) / 1e9
        let ratio = elapsed / clip.duration
        print(String(format: "RTTY multi-receiver: %.2f s for %.1f s of 24 kHz audio, ratio %.4f (CPU s per audio s)",
                     elapsed, clip.duration, ratio))
        XCTAssertLessThan(ratio, 0.25)
    }
}
