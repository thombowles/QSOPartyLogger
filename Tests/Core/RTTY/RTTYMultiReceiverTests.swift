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

    /// On the upper sideband the mark is the higher tone. The modem sends and
    /// reads that way round when it is told the tones, at either rate.
    func testTheMarkAboveTheSpaceIsSentAndReadBack() {
        let upper = RTTYTones(mark: 2295, space: 2125)
        let over = "CQ RU K5ZD K5ZD CQ"
        for sampleRate in [24_000.0, 48_000.0] {
            let clip = RTTYSender.clip(for: over, sampleRate: sampleRate, tones: upper).samples
            let receiver = RTTYMultiReceiver(sampleRate: sampleRate, tones: upper)
            let collector = Collector()
            collector.take(receiver.process(clip))
            collector.take(receiver.process([Float](repeating: 0, count: Int(2 * sampleRate))))
            XCTAssertEqual(collector.list.map { trimmed($0.text) }, [over], "rate \(sampleRate)")
            // The same audio read with the tones the other way round is not it.
            let reversed = RTTYMultiReceiver(sampleRate: sampleRate, tones: .lowerSideband)
            let wrong = Collector()
            wrong.take(reversed.process(clip))
            wrong.take(reversed.process([Float](repeating: 0, count: Int(2 * sampleRate))))
            XCTAssertFalse(wrong.list.map { trimmed($0.text) }.contains(over), "rate \(sampleRate)")
        }
    }

    /// Tones low in the audio — a mark at 915 Hz with the space 170 Hz above
    /// it, where a radio's own RTTY filter may sit — are sent and read back
    /// as the usual pair is, at either rate, and are not read by a receiver
    /// told the usual pair.
    func testTonesLowInTheAudioAreSentAndReadBack() {
        let low = RTTYTones(mark: 915, space: 1085)
        let over = "CQ RU K5ZD K5ZD CQ"
        for sampleRate in [24_000.0, 48_000.0] {
            let clip = RTTYSender.clip(for: over, sampleRate: sampleRate, tones: low).samples
            let receiver = RTTYMultiReceiver(sampleRate: sampleRate, tones: low)
            let collector = Collector()
            collector.take(receiver.process(clip))
            collector.take(receiver.process([Float](repeating: 0, count: Int(2 * sampleRate))))
            XCTAssertEqual(collector.list.map { trimmed($0.text) }, [over], "rate \(sampleRate)")
            let usual = RTTYMultiReceiver(sampleRate: sampleRate, tones: .lowerSideband)
            let wrong = Collector()
            wrong.take(usual.process(clip))
            wrong.take(usual.process([Float](repeating: 0, count: Int(2 * sampleRate))))
            XCTAssertFalse(wrong.list.map { trimmed($0.text) }.contains(over), "rate \(sampleRate)")
        }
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

    /// When a setting other than the standard is shown, the offset is that
    /// setting's: overs 40 Hz high through the poor path, where the shorter
    /// windows win some overs.
    func testOffsetFollowsANonStandardSettingWhenItIsShown() {
        let tones = RTTYTones(mark: 2165, space: 2335)
        var samples: [Float] = []
        var signal: [Float] = []
        for over in RTTYFadingBenchTests.overs {
            let clip = RTTYSender.clip(for: over, sampleRate: rate, tones: tones).samples
            samples += clip + [Float](repeating: 0, count: Int(2 * rate))
            signal += clip
        }
        let power = RTTYBench.power(of: VoiceAudio(sampleRate: rate, samples: signal))
        let faded = RTTYBench.fade(VoiceAudio(sampleRate: rate, samples: samples), path: .poor, seed: 523)
        let noisy = RTTYBench.noise(faded, snrDB: 12, seed: 61, signalPower: power).samples
        let receiver = RTTYMultiReceiver(sampleRate: rate)
        var shownOffsets: [Double] = []
        var n = 0
        while n < noisy.count {
            let end = min(noisy.count, n + 2400)
            _ = receiver.process(Array(noisy[n..<end]))
            n = end
            let shown = receiver.shownSetting
            XCTAssertEqual(receiver.offsetHz, receiver.settingOffsetsHz[shown])
            if receiver.isSquelchOpen && shown != 0 { shownOffsets.append(receiver.offsetHz) }
        }
        XCTAssertGreaterThan(shownOffsets.count, 10, "no over showed another setting")
        // Through the poor path the offset wanders with the fades; most of
        // the time it is near the signal.
        let near = shownOffsets.filter { abs($0 - 40) <= 10 }.count
        XCTAssertGreaterThan(Double(near), 0.5 * Double(shownOffsets.count), "\(shownOffsets)")
    }

    func testNoiseMakesNoBurstsAndNeverOpensTheSquelch() {
        let silence = VoiceAudio.silence(seconds: 30, sampleRate: rate)
        var inputs: [(String, [Float])] = []
        for seed: UInt64 in [71, 72] {
            inputs.append(("white \(seed)", RTTYBench.noise(silence, snrDB: 0, seed: seed).samples))
            inputs.append(("passband \(seed)", RTTYBench.passbandNoise(seconds: 30, sampleRate: rate, seed: seed).samples))
        }
        for (name, samples) in inputs {
            let receiver = RTTYMultiReceiver(sampleRate: rate)
            var bursts: [RTTYBurst] = []
            var n = 0
            var opened = false
            while n < samples.count {
                let end = min(samples.count, n + 2400)
                bursts += receiver.process(Array(samples[n..<end]))
                opened = opened || receiver.isSquelchOpen
                n = end
            }
            XCTAssertEqual(bursts, [], name)
            XCTAssertFalse(opened, name)
        }
    }

    /// A short over after seconds of noise, with the sender's four idles
    /// ahead of it, with one, and with none (other software may send none).
    /// With at least one idle the text is exact, from every setting alone and
    /// merged. With none, the over's first character — the carriage return
    /// the sender puts first — has only noise before its start bit, so its
    /// leading edge may be misplaced and it may print as one wrong letter
    /// (measured: "H", whose code differs from CR's by one bit shift); the
    /// pinned bound, for the standard setting and merged, is the over itself
    /// exact after at most that one character. (The flutter setting alone,
    /// with no idles, was measured once framing the whole over out of step at
    /// 0 dB — characters back to back give it no idle to re-find the start
    /// bits — so it is held to nothing here; the merge must not choose it.)
    func testAShortOverAfterNoiseIsCopiedExactlyWithFourOneOrNoIdles() {
        let over = "W1AW 599 CT KE5CW"
        let full = RTTYSender.clip(for: over, sampleRate: rate).samples
        let idle = RTTYTiming.bitsPerCharacter / RTTYTiming.baud * rate
        for idles in [4, 1, 0] {
            let clip = Array(full[Int((Double(RTTYSender.leadIdles - idles) * idle).rounded())...])
            let power = RTTYBench.power(of: VoiceAudio(sampleRate: rate, samples: clip))
            let audio = VoiceAudio(sampleRate: rate, samples: [Float](repeating: 0, count: Int(2.5 * rate)) + clip
                                   + [Float](repeating: 0, count: Int(2 * rate)))
            for snr in [0.0, 3, 6] {
                for seed: UInt64 in [80, 81, 82, 83] {
                    let noisy = RTTYBench.noise(audio, snrDB: snr, seed: seed * 100 + UInt64(snr) * 10 + UInt64(idles),
                                                signalPower: power)
                    let name = "\(idles) idles, \(snr) dB, seed \(seed)"
                    var copies = RTTYMultiReceiver.settings.enumerated().map { ("setting \($0.offset)", RTTYBench.decode(noisy, settings: $0.element)) }
                    copies.append(("merged", RTTYBench.decodeMerged(noisy)))
                    for (who, got) in copies {
                        let text = RTTYBench.words(got)
                        if idles > 0 {
                            XCTAssertEqual(text, over, "\(who), \(name)")
                        } else if who == "setting 0" || who == "merged" {
                            // At most the first character wrong.
                            XCTAssertTrue(text == over || (text.hasSuffix(" " + over) && text.count <= over.count + 2),
                                          "\(who), \(name): \(got.debugDescription)")
                        }
                    }
                }
            }
        }
    }

    /// Ten minutes of back-to-back overs (half a second apart, so the squelch
    /// never shuts for a second), fed in 0.1 s slices; every burst's latest
    /// state, in order of first appearance, and the CPU each minute took.
    private func run(_ samples: [Float], maxBurstSeconds: TimeInterval = RTTYMultiReceiver.maxBurstSeconds)
        -> (bursts: [RTTYBurst], perMinute: [Double]) {
        let receiver = RTTYMultiReceiver(sampleRate: rate, maxBurstSeconds: maxBurstSeconds)
        let collector = Collector()
        var perMinute: [Double] = []
        let minute = Int(60 * rate)
        var n = 0
        while n < samples.count {
            let started = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            let stop = min(samples.count, n + minute)
            while n < stop {
                let end = min(stop, n + 2400)
                collector.take(receiver.process(Array(samples[n..<end])))
                n = end
            }
            perMinute.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - started) / 1e9 / 60)
        }
        collector.take(receiver.process([Float](repeating: 0, count: Int(3 * rate))))
        return (collector.list, perMinute)
    }

    private func continuousTraffic(seconds: Double) -> (samples: [Float], sent: String) {
        var samples: [Float] = []
        var sent: [String] = []
        var line = 0
        while Double(samples.count) < seconds * rate {
            let text = RTTYBench.lines[line % RTTYBench.lines.count]
            samples += RTTYSender.clip(for: text, sampleRate: rate).samples
            samples += [Float](repeating: 0, count: Int(0.5 * rate))
            sent.append(text)
            line += 1
        }
        return (samples, sent.joined(separator: " "))
    }

    /// Bursts are cut by time, at a space: every setting's characters go to
    /// one side of the cut or the other by their own timing, so nothing at a
    /// cut is lost or doubled, and no word is split across two bursts.
    func testTenMinutesOfContinuousTrafficIsCutAtSpacesAndStaysBounded() {
        let (samples, sent) = continuousTraffic(seconds: 600)
        let (bursts, perMinute) = run(samples)
        print(String(format: "RTTY multi-receiver, 10 min continuous: %d bursts; CPU per audio second, first minute %.4f, last minute %.4f",
                     bursts.count, perMinute.first ?? 0, perMinute.last ?? 0))
        XCTAssertGreaterThanOrEqual(bursts.count, 9)
        XCTAssertTrue(bursts.allSatisfy(\.isComplete))
        for burst in bursts {
            let span = (burst.characters.last?.time ?? 0) - (burst.characters.first?.time ?? 0)
            XCTAssertLessThanOrEqual(span, RTTYMultiReceiver.maxBurstSeconds + 1, "a burst ran \(span) s")
        }
        XCTAssertEqual(RTTYBench.words(bursts.map(\.text).joined()), sent)
        for k in bursts.indices.dropLast() {
            let end = bursts[k].text.last, start = bursts[k + 1].text.first
            XCTAssertTrue(end?.isWhitespace == true || start?.isWhitespace == true,
                          "burst \(k) ends …\(bursts[k].text.suffix(12).debugDescription), next begins \(bursts[k + 1].text.prefix(12).debugDescription)…")
        }
        XCTAssertLessThan(perMinute.last!, 1.5 * perMinute.first! + 0.002)
    }

    /// The same at +6 dB: cutting costs no copy — the error rate equals one
    /// endless burst's.
    func testCuttingBurstsCostsNoCopyInNoise() {
        let (clean, sent) = continuousTraffic(seconds: 600)
        let noisy = RTTYBench.noise(VoiceAudio(sampleRate: rate, samples: clean), snrDB: 6, seed: 91, signalPower: 0.5).samples
        let cut = run(noisy).bursts
        let endless = run(noisy, maxBurstSeconds: .infinity).bursts
        XCTAssertEqual(endless.count, 1)
        XCTAssertGreaterThanOrEqual(cut.count, 9)
        let cutRate = RTTYBench.errorRate(sent: sent, received: RTTYBench.words(cut.map(\.text).joined()))
        let endlessRate = RTTYBench.errorRate(sent: sent, received: RTTYBench.words(endless.map(\.text).joined()))
        print(String(format: "RTTY multi-receiver, 10 min at +6 dB: cut %.5f, one burst %.5f", cutRate, endlessRate))
        XCTAssertEqual(cutRate, endlessRate, accuracy: 1e-9)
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
