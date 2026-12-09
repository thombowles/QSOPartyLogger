import XCTest
@testable import QSOPartyLogger

final class RTTYReceiverTests: XCTestCase {
    private let text = RTTYBench.text

    func testBenchTextIsLongContestTrafficTheCodeCanCarry() {
        XCTAssertGreaterThanOrEqual(text.count, 900)
        XCTAssertEqual(Baudot.unsendable(in: text), [])
        for word in ["CQ", "599", "TU", "TX", "KE5CW"] { XCTAssertTrue(text.contains(word), word) }
    }

    func testErrorRateIsEditDistanceOverSent() {
        XCTAssertEqual(RTTYBench.errorRate(sent: "ABCD", received: "ABCD"), 0)
        XCTAssertEqual(RTTYBench.errorRate(sent: "ABCD", received: "ACD"), 0.25)   // one slip, not three
        XCTAssertEqual(RTTYBench.errorRate(sent: "ABCD", received: "AXBCD"), 0.25)
        XCTAssertEqual(RTTYBench.errorRate(sent: "ABCD", received: ""), 1)
    }

    // MARK: Clean loopback

    func testCleanLoopbackDecodesExactlyAtEitherRateInAnyChunkSize() {
        for rate in [24_000.0, 48_000.0] {
            let clip = RTTYSender.clip(for: text, sampleRate: rate)
            var outputs: [[RTTYCharacter]] = []
            for chunk in [1, 128, 4096] {
                let receiver = RTTYReceiver(sampleRate: rate)
                let out = RTTYBench.feed(receiver, clip.samples, chunk: chunk)
                    + receiver.process([Float](repeating: 0, count: Int(rate)))
                outputs.append(out)
                XCTAssertEqual(RTTYBench.errorRate(sent: text, received: RTTYBench.text(of: out)), 0,
                               "rate \(rate) chunk \(chunk)")
            }
            XCTAssertEqual(outputs[0], outputs[1], "rate \(rate): chunks of 1 and 128 differ")
            XCTAssertEqual(outputs[1], outputs[2], "rate \(rate): chunks of 128 and 4096 differ")
            if let first = outputs[2].first {
                // The first character the receiver prints is the carriage
                // return after the four idles: 4 × 7.5 bits in.
                XCTAssertEqual(first.time, 4 * 7.5 / RTTYTiming.baud, accuracy: 0.005, "rate \(rate)")
                XCTAssertGreaterThan(first.confidence, 0.8)
                XCTAssertLessThanOrEqual(first.confidence, 1)
            }
        }
    }

    func testSquelchIsOpenOnACleanSignal() {
        let receiver = RTTYReceiver(sampleRate: 24_000)
        let clip = RTTYSender.clip(for: "CQ RU KE5CW KE5CW TEST CQ RU KE5CW", sampleRate: 24_000)
        _ = receiver.process(clip.samples)
        XCTAssertTrue(receiver.isSquelchOpen)
    }

    // MARK: Tuning

    func testFollowsATuningErrorOfFortyHzEitherWay() {
        for shift in [40.0, -40.0] {
            let tones = RTTYTones(mark: 2125 + shift, space: 2295 + shift)
            let clip = RTTYSender.clip(for: text, sampleRate: 24_000, tones: tones)
            let receiver = RTTYReceiver(sampleRate: 24_000)
            var out = RTTYBench.feed(receiver, clip.samples, chunk: 4096)
            XCTAssertEqual(receiver.offsetHz, shift, accuracy: 5, "shift \(shift)")
            out += receiver.process([Float](repeating: 0, count: 24_000))
            XCTAssertEqual(RTTYBench.errorRate(sent: text, received: RTTYBench.text(of: out)), 0, "shift \(shift)")
        }
    }

    // MARK: Squelch: nothing in, nothing out

    /// For every setting the multi-receiver runs: the squelch never opens and
    /// nothing prints.
    private func assertPrintsNothing(_ samples: [Float], rate: Double, _ name: String) {
        for (index, settings) in RTTYMultiReceiver.settings.enumerated() {
            let receiver = RTTYReceiver(sampleRate: rate, settings: settings)
            var printed: [RTTYCharacter] = []
            var start = 0
            while start < samples.count {
                let end = min(samples.count, start + 4096)
                printed += receiver.process(Array(samples[start..<end]))
                XCTAssertFalse(receiver.isSquelchOpen, "\(name), setting \(index): squelch opened at \(Double(end) / rate) s")
                if receiver.isSquelchOpen { break }
                start = end
            }
            XCTAssertEqual(printed.count, 0,
                           "\(name), setting \(index): printed \(String(printed.map(\.character)).debugDescription)")
        }
    }

    func testNoiseSilenceACarrierAndAKeyedToneEachPrintNothing() {
        let rate = 24_000.0
        let count = Int(30 * rate)
        let silence = VoiceAudio.silence(seconds: 30, sampleRate: rate)
        assertPrintsNothing(silence.samples, rate: rate, "silence")
        for seed: UInt64 in [1, 2] {
            assertPrintsNothing(RTTYBench.noise(silence, snrDB: 0, seed: seed).samples, rate: rate, "noise \(seed)")
        }
        let carrier = (0..<count).map { Float(sin(2 * Double.pi * 2125 * Double($0) / rate)) }
        assertPrintsNothing(carrier, rate: rate, "2125 Hz carrier")
        // 700 Hz keyed on and off in a 20 wpm dot rhythm with a varying pattern.
        var g = Gaussian(seed: 7)
        let dot = Int(0.06 * rate)
        var keyed = [Float](repeating: 0, count: count)
        var n = 0
        while n < count {
            let on = g.next() > 0
            let length = dot * (g.next() > 0.5 ? 3 : 1)
            for i in n..<min(count, n + length) where on {
                keyed[i] = Float(sin(2 * Double.pi * 700 * Double(i) / rate))
            }
            n += length
        }
        assertPrintsNothing(keyed, rate: rate, "700 Hz keyed")
    }

    func testPassbandNoisePrintsNothing() {
        for seed: UInt64 in [3, 4] {
            let noise = RTTYBench.passbandNoise(seconds: 30, sampleRate: 24_000, seed: seed)
            assertPrintsNothing(noise.samples, rate: 24_000, "300–2700 Hz noise \(seed)")
        }
    }


    /// Every setting's text, and the merge's (whitespace runs taken as one
    /// space), for `audio`.
    private func copies(_ audio: VoiceAudio) -> [(String, String)] {
        RTTYMultiReceiver.settings.enumerated().map { ("setting \($0.offset)", RTTYBench.words(RTTYBench.decode(audio, settings: $0.element))) }
            + [("merged", RTTYBench.words(RTTYBench.decodeMerged(audio)))]
    }

    /// When a transmission ends and the band noise goes on, nothing prints
    /// after the last character sent, though the squelch takes a while to
    /// shut (measured before the fix: a trailing "T" at +10 dB, "M" at 0 dB)
    /// — for every setting and for the merge.
    func testNothingPrintsAfterATransmissionWhenTheNoiseGoesOn() {
        let rate = 24_000.0
        let line = "CQ RU KE5CW KE5CW TEST W1AW 599 CT"
        let clip = RTTYSender.clip(for: line, sampleRate: rate)
        let signal = RTTYBench.power(of: clip)
        let tail = VoiceAudio.silence(seconds: 5, sampleRate: rate)
        for (seed, snr) in [(UInt64(50), 10.0), (51, 6), (52, 3), (53, 0), (55, 6), (56, 3), (57, 0), (58, 0)] {
            // A clean transmission, then band noise.
            let noiseAfter = RTTYBench.noise(tail, snrDB: snr, seed: seed, signalPower: signal)
            let clean = VoiceAudio(sampleRate: rate, samples: clip.samples + noiseAfter.samples)
            for (who, text) in copies(clean) { XCTAssertEqual(text, line, "\(who): clean, then noise at \(snr) dB") }
            // The transmission itself in the same noise.
            let both = RTTYBench.noise(VoiceAudio(sampleRate: rate, samples: clip.samples + tail.samples),
                                       snrDB: snr, seed: seed + 100, signalPower: signal)
            for (who, text) in copies(both) { XCTAssertEqual(text, line, "\(who): in noise at \(snr) dB") }
        }
        // In band-shaped noise as well.
        let band = RTTYBench.passbandNoise(seconds: 5, sampleRate: rate, seed: 54)
        let shaped = VoiceAudio(sampleRate: rate, samples: clip.samples + band.samples.map { $0 * 0.5 })
        for (who, text) in copies(shaped) { XCTAssertEqual(text, line, "\(who): then 300–2700 Hz noise") }
    }

    /// The commonest thing in a contest: a strong station's over ends and,
    /// within a few hundred milliseconds, a much weaker one answers on the
    /// same frequency. The weak one (0 dB SNR) is 20 or 30 dB below the
    /// strong one, 0.3 s or 1 s after it, with the sender's four idles; its
    /// text is exact, from every setting and merged.
    func testAWeakStationRightAfterAStrongOneIsCopiedExactly() {
        let rate = 24_000.0
        let strongText = "CQ RU KE5CW KE5CW TEST", weakText = "W1AW 599 CT KE5CW"
        let strong = RTTYSender.clip(for: strongText, sampleRate: rate).samples
        let weak = RTTYSender.clip(for: weakText, sampleRate: rate).samples
        for (db, gap) in [(20.0, 0.3), (30.0, 0.3), (20.0, 1.0), (30.0, 1.0)] {
            for seed: UInt64 in [77, 78, 79] {
                let g = Float(pow(10, db / 20))
                let samples = [Float](repeating: 0, count: Int(rate)) + strong.map { $0 * g }
                    + [Float](repeating: 0, count: Int(gap * rate)) + weak + [Float](repeating: 0, count: Int(2 * rate))
                // 0 dB for the weak station (unit sine, power ½).
                let audio = RTTYBench.noise(VoiceAudio(sampleRate: rate, samples: samples), snrDB: 0, seed: seed, signalPower: 0.5)
                for (who, text) in copies(audio) {
                    XCTAssertEqual(text, strongText + " " + weakText, "\(who): \(db) dB weaker, \(gap) s after, seed \(seed)")
                }
            }
        }
    }

    /// Other senders: two stop bits, and hand-typed text with a random pause
    /// of up to 0.3 s after each character. Clean and at 0 and +6 dB, every
    /// setting and the merge copy them exactly.
    func testTwoStopBitsAndHandTypedTextAreCopiedExactly() {
        let rate = 24_000.0
        let text = RTTYBench.lines[0..<6].joined(separator: " ")
        let senders: [(String, VoiceAudio)] = [
            ("2 stop bits", RTTYBench.clip(for: text, sampleRate: rate, stopBits: 2)),
            ("hand-typed", RTTYBench.clip(for: text, sampleRate: rate, stopBits: 1.5, gapSeed: 31)),
        ]
        for (name, clip) in senders {
            let signal = RTTYBench.power(of: clip)
            let padded = VoiceAudio(sampleRate: rate, samples: [Float](repeating: 0, count: Int(rate)) + clip.samples
                                    + [Float](repeating: 0, count: Int(2 * rate)))
            var cases: [(String, VoiceAudio)] = [("clean", padded)]
            for (snr, seed) in [(0.0, UInt64(33)), (6, 34)] {
                cases.append(("\(snr) dB", RTTYBench.noise(padded, snrDB: snr, seed: seed, signalPower: signal)))
            }
            for (label, audio) in cases {
                for (who, copied) in copies(audio) { XCTAssertEqual(copied, text, "\(name), \(label), \(who)") }
            }
        }
    }


    func testEmptyNaNAndInfinityDoNotTrapOrPoisonTheReceiver() {
        let receiver = RTTYReceiver(sampleRate: 24_000)
        XCTAssertEqual(receiver.process([]), [])
        _ = receiver.process([.nan, .infinity, -.infinity, .nan, .greatestFiniteMagnitude, -.greatestFiniteMagnitude])
        _ = receiver.process([Float](repeating: .nan, count: 10_000))
        XCTAssertFalse(receiver.offsetHz.isNaN)
        let line = "CQ RU KE5CW KE5CW TEST"
        let clip = RTTYSender.clip(for: line, sampleRate: 24_000)
        let out = receiver.process(clip.samples) + receiver.process([Float](repeating: 0, count: 24_000))
        XCTAssertEqual(RTTYBench.errorRate(sent: line, received: RTTYBench.text(of: out)), 0)
        XCTAssertTrue(out.allSatisfy { $0.confidence.isFinite && $0.time.isFinite })
        receiver.reset()
        XCTAssertEqual(receiver.offsetHz, 0)
        XCTAssertFalse(receiver.isSquelchOpen)
    }

    func testOtherSampleRatesAndTheRaisedCosineFilterDecodeACleanSignal() {
        let line = "CQ RU KE5CW KE5CW TEST W1AW 599 CT"
        for rate in [12_000.0, 44_100.0] {
            let clip = RTTYSender.clip(for: line, sampleRate: rate)
            XCTAssertEqual(RTTYBench.errorRate(sent: line, received: RTTYBench.decode(clip, settings: .standard)), 0,
                           "rate \(rate)")
        }
        var raised = RTTYReceiverSettings.standard
        raised.filter = .raisedCosine(rolloff: 1)
        let clip = RTTYSender.clip(for: line, sampleRate: 24_000)
        XCTAssertEqual(RTTYBench.errorRate(sent: line, received: RTTYBench.decode(clip, settings: raised)), 0)
    }

    // MARK: Noise bench

    /// Character error rate against SNR in 3 kHz, measured against ideal
    /// non-coherent FSK. The receiver must be within 1 dB of the theory:
    /// at each SNR, no worse than the theory 1 dB lower. Where the theory
    /// expects errors at all (−8 to −6 dB) the rate is pooled over four noise
    /// seeds (about 3700 characters), so one unlucky seed neither passes nor
    /// fails it; at −8 and −7 dB both the measured rate and the theory are
    /// well above zero, so there the 1 dB claim is a real comparison.
    func testNoiseBenchIsWithinOneDBOfNonCoherentFSK() {
        let clip = RTTYSender.clip(for: text, sampleRate: 24_000)
        var table = "RTTY noise bench (24 kHz, matched filter, optimal ATC; character error rate by edit distance)\n"
        table += "SNR(3k)  chars  measured   theory     theory-1dB\n"
        for snr in [-8.0, -7, -6, -3, 0, 3, 6] {
            let seeds: [UInt64] = snr <= -6 ? [100, 101, 102, 103] : [100]
            var errors = 0.0
            for seed in seeds {
                let noisy = RTTYBench.noise(clip, snrDB: snr, seed: seed + UInt64(snr + 10) * 1000)
                errors += RTTYBench.errorRate(sent: text, received: RTTYBench.decode(noisy, settings: .standard))
                    * Double(text.count)
            }
            let characters = seeds.count * text.count
            let measured = errors / Double(characters)
            let theory = RTTYBench.theoreticalCharacterErrorRate(snrDB: snr)
            let bound = RTTYBench.theoreticalCharacterErrorRate(snrDB: snr - 1)
            table += String(format: "%+5.0f dB  %5d  %.5f    %.2e   %.2e\n", snr, characters, measured, theory, bound)
            XCTAssertLessThanOrEqual(measured, bound, "SNR \(snr) dB")
        }
        print(table)
    }

    /// One tone 10 dB down (selective fading, held still), SNR measured on
    /// the weakened signal. At the SNR where the optimal correction makes
    /// about 2 % errors, a fixed threshold makes at least five times as many,
    /// and is still worse 4 dB higher up. (Measured 2026-12-09, two seeds
    /// pooled: optimal ATC reaches 2 % near −6.5 dB, linear near −5.5 dB,
    /// fixed near +0.5 dB — W7AY reports about 5.7 dB for linear over none
    /// and about 1 dB more for optimal.)
    static let atcBenchSNR = -6.5

    func testThresholdCorrectionBeatsAFixedThresholdWithOneToneTenDBDown() {
        let clip = RTTYBench.attenuate(RTTYSender.clip(for: text, sampleRate: 24_000), tone: 2125, byDB: 10)
        var fixed = RTTYReceiverSettings.standard
        fixed.threshold = .fixed
        func rate(_ snr: Double, _ settings: RTTYReceiverSettings) -> Double {
            [UInt64(200), 201].reduce(0.0) { sum, seed in
                sum + RTTYBench.errorRate(sent: text, received: RTTYBench.decode(
                    RTTYBench.noise(clip, snrDB: snr, seed: seed), settings: settings)) / 2
            }
        }
        let snr = Self.atcBenchSNR
        let optimal = rate(snr, .standard)
        let fixedSame = rate(snr, fixed)
        let fixedHigher = rate(snr + 4, fixed)
        print(String(format: "RTTY ATC bench, mark −10 dB: optimal ATC %.4f at %+.1f dB; fixed %.4f at %+.1f dB, %.4f at %+.1f dB",
                     optimal, snr, fixedSame, snr, fixedHigher, snr + 4))
        XCTAssertGreaterThan(optimal, 0.005, "the bench SNR should sit near 2 % errors")
        XCTAssertLessThan(optimal, 0.05, "the bench SNR should sit near 2 % errors")
        XCTAssertGreaterThanOrEqual(fixedSame, 5 * optimal)
        XCTAssertGreaterThanOrEqual(fixedHigher, optimal)
    }
}
