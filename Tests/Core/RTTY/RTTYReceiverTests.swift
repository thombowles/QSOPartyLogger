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
    /// strong one, 0.3 s or 1 s after it, sent with four lead idles, one, or
    /// only its CR LF; its text is exact, from every setting and merged.
    /// Started cold (no idles, no line break), at most its first character
    /// may be wrong.
    func testAWeakStationRightAfterAStrongOneIsCopiedExactly() {
        let rate = 24_000.0
        let strongText = "CQ RU KE5CW KE5CW TEST", weakText = "W1AW 599 CT KE5CW"
        let strong = RTTYSender.clip(for: strongText, sampleRate: rate).samples
        let leads: [(String, [Float])] = [
            ("4 idles", RTTYBench.clip(for: weakText, sampleRate: rate, stopBits: 1.5, leadIdles: 4).samples),
            ("1 idle", RTTYBench.clip(for: weakText, sampleRate: rate, stopBits: 1.5, leadIdles: 1).samples),
            ("CR LF only", RTTYBench.clip(for: weakText, sampleRate: rate, stopBits: 1.5, leadIdles: 0).samples),
            ("cold", RTTYBench.clip(for: weakText, sampleRate: rate, stopBits: 1.5, leadIdles: 0, framed: false).samples),
        ]
        for (lead, weak) in leads {
            for (db, gap) in [(20.0, 0.3), (30.0, 0.3), (20.0, 1.0), (30.0, 1.0)] {
                for seed: UInt64 in [77, 78, 79] {
                    let g = Float(pow(10, db / 20))
                    let samples = [Float](repeating: 0, count: Int(rate)) + strong.map { $0 * g }
                        + [Float](repeating: 0, count: Int(gap * rate)) + weak + [Float](repeating: 0, count: Int(2 * rate))
                    // 0 dB for the weak station (unit sine, power ½).
                    let audio = RTTYBench.noise(VoiceAudio(sampleRate: rate, samples: samples), snrDB: 0, seed: seed, signalPower: 0.5)
                    for (who, text) in copies(audio) {
                        let label = "\(who): \(lead), \(db) dB weaker, \(gap) s after, seed \(seed): \(text)"
                        if lead == "cold" {
                            XCTAssertTrue(text.hasPrefix(strongText + " "), label)
                            let rest = text.dropFirst(strongText.count + 1)
                            XCTAssertTrue(rest == weakText[...] || rest.dropFirst() == weakText.dropFirst()
                                          || rest == weakText.dropFirst(), label)
                        } else {
                            XCTAssertEqual(text, strongText + " " + weakText, label)
                        }
                    }
                }
            }
        }
    }

    /// Other senders: one stop bit, two, and hand-typed text with a random
    /// pause of up to 0.3 s after each character. Clean and at 0 and +6 dB,
    /// every setting and the merge copy them exactly.
    func testOneAndTwoStopBitsAndHandTypedTextAreCopiedExactly() {
        let rate = 24_000.0
        let text = RTTYBench.lines[0..<6].joined(separator: " ")
        let senders: [(String, VoiceAudio)] = [
            ("1 stop bit", RTTYBench.clip(for: text, sampleRate: rate, stopBits: 1)),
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

    /// The stop length is learnt per station, not carried from one to the
    /// next: two stop bits, then 1 s later one stop bit with a single lead
    /// idle (and the other way round), clean and at +6 dB, exact for every
    /// setting and the merge.
    func testTheStopLengthIsLearntAfreshForEachStation() {
        let rate = 24_000.0
        let first = RTTYBench.lines[0..<3].joined(separator: " "), second = RTTYBench.lines[3..<6].joined(separator: " ")
        for (a, b) in [(2.0, 1.0), (1.0, 2.0)] {
            let one = RTTYBench.clip(for: first, sampleRate: rate, stopBits: a).samples
            let two = RTTYBench.clip(for: second, sampleRate: rate, stopBits: b, leadIdles: 1).samples
            let samples = [Float](repeating: 0, count: Int(rate)) + one + [Float](repeating: 0, count: Int(rate))
                + two + [Float](repeating: 0, count: Int(2 * rate))
            let clean = VoiceAudio(sampleRate: rate, samples: samples)
            for (label, audio) in [("clean", clean), ("+6 dB", RTTYBench.noise(clean, snrDB: 6, seed: 35, signalPower: 0.5))] {
                for (who, copied) in copies(audio) {
                    XCTAssertEqual(copied, first + " " + second, "\(a) then \(b) stop bits, \(label), \(who)")
                }
            }
        }
    }

    /// The stop length one station taught does not reach the next through
    /// the noise between them: a station with two stop bits, 1 s of noise,
    /// then one with one stop bit or 1.5, sent with one lead idle or only
    /// its CR LF, all at +6 dB and at 0 dB. The second station is exact
    /// from its first word (and the first station too), for every setting
    /// and the merge.
    func testALearntStopLengthDoesNotReachTheNextStationThroughNoise() {
        let rate = 24_000.0
        let first = RTTYBench.lines[0..<3].joined(separator: " "), second = "K0RF 599 0012 KE5CW"
        let one = RTTYBench.clip(for: first, sampleRate: rate, stopBits: 2).samples
        let pause = [Float](repeating: 0, count: Int(rate))
        for stop in [1.0, 1.5] {
            for idles in [1, 0] {
                let two = RTTYBench.clip(for: second, sampleRate: rate, stopBits: stop, leadIdles: idles).samples
                let clean = VoiceAudio(sampleRate: rate, samples: pause + one + pause + two + pause + pause)
                for snr in [6.0, 0] {
                    for seed: UInt64 in [140, 141, 142, 143] {
                        let audio = RTTYBench.noise(clean, snrDB: snr, seed: seed, signalPower: 0.5)
                        for (who, text) in copies(audio) {
                            XCTAssertEqual(text, first + " " + second,
                                           "2 then \(stop) stop bits, \(idles) idle, \(snr) dB, seed \(seed), \(who)")
                        }
                    }
                }
            }
        }
    }

    /// A station that ends in figures with no space after ("599 05", CR
    /// LF), and 0.3 s, 0.5 s or 1 s after its carrier drops one that sends
    /// CR LF and its callsign with no letters shift and no idles: the
    /// callsign prints in letters, clean and at +6 dB, for every setting
    /// and the merge.
    func testANewStationAfterOneEndingInFiguresPrintsInLetters() {
        let rate = 24_000.0
        let one = RTTYBench.clip(for: "\r\nTU 599 05\r\n", sampleRate: rate, stopBits: 1.5, framed: false).samples
        let two = RTTYBench.clip(for: "\r\nW1AW W1AW", sampleRate: rate, stopBits: 1.5, leadIdles: 0, framed: false).samples
        XCTAssertFalse(Baudot.encode("\r\nW1AW W1AW").first == Baudot.letters, "the second station sends no LTRS first")
        for gap in [0.3, 0.5, 1.0] {
            let samples = [Float](repeating: 0, count: Int(rate)) + one + [Float](repeating: 0, count: Int(gap * rate))
                + two + [Float](repeating: 0, count: Int(2 * rate))
            let clean = VoiceAudio(sampleRate: rate, samples: samples)
            for (label, audio) in [("clean", clean), ("+6 dB", RTTYBench.noise(clean, snrDB: 6, seed: 36, signalPower: 0.5))] {
                for (who, copied) in copies(audio) {
                    XCTAssertEqual(copied, "TU 599 05 W1AW W1AW", "\(gap) s after, \(label), \(who)")
                }
            }
        }
    }

    /// A new station's own shift code stands. Station one ends in figures
    /// ("599 05"). A third of a second later station two keys up, sends
    /// LTRS three bits off station one's character clock, pauses four and
    /// a half bits, and sends CR LF and its callsign — so its second
    /// character falls on station one's clock, by chance. A second
    /// character on the fallen
    /// station's clock is taken for that station back from a fade and
    /// given its shift back; not over a LTRS or FIGS heard since the
    /// carrier fell. The callsign prints in letters, clean and at +6 dB,
    /// for every setting and the merge.
    func testAShiftCodeHeardAfterACarrierFellIsNotOverriddenByTheFallenStationsShift() {
        let rate = 24_000.0
        let bit = 1 / RTTYTiming.baud
        let one = RTTYBench.clip(for: "\r\nTU 599 05", sampleRate: rate, stopBits: 1.5, framed: false).samples
        // Station one's last start bit is 7.5 bits before its clip ends.
        // Station two's LTRS starts 15 bits of silence and 3 bits of mark
        // later: 18 bits, two periods and three bits. Its CR starts 7.5
        // + 4.5 bits after that: 30 bits, four periods.
        let two = RTTYBench.clip(for: "\r\nW1AW W1AW", sampleRate: rate, stopBits: 1.5, leadIdles: 1, framed: false,
                                 leadMark: 3 * bit, pauses: [0: 4.5 * bit]).samples
        let samples = [Float](repeating: 0, count: Int(rate)) + one
            + [Float](repeating: 0, count: Int((15 * bit * rate).rounded()))
            + two + [Float](repeating: 0, count: Int(2 * rate))
        let clean = VoiceAudio(sampleRate: rate, samples: samples)
        for (label, audio) in [("clean", clean), ("+6 dB", RTTYBench.noise(clean, snrDB: 6, seed: 39, signalPower: 0.5))] {
            for (who, copied) in copies(audio) {
                XCTAssertEqual(copied, "TU 599 05 W1AW W1AW", "\(label), \(who)")
            }
        }
    }

    /// A station in figures that fades in the middle of a run of them —
    /// the mark tone, the space tone or both, 40 dB down for 200, 300 or
    /// 400 ms — and comes back is still that station, in figures: what was
    /// sent before the fade is exact, what prints of the run from the fade
    /// on is in figures (the fade costs characters, and misreads some; it
    /// does not cost the shift), and the rest of the over is exact. One
    /// character may be framed in what the fade left of one and print as
    /// a letter; no more. At +12 and +6 dB, for every setting and the
    /// merge.
    func testAStationInFiguresComesBackFromAFadeInFigures() {
        let rate = 24_000.0
        let run = "0123456789"
        let line = "KE5CW 599 \(run) \(run) TU"
        let clip = RTTYSender.clip(for: line, sampleRate: rate)
        let character = RTTYTiming.bitsPerCharacter / RTTYTiming.baud
        // The code that is the first run's "0": after the lead idles, CR LF
        // and "KE5CW 599 " with its shifts.
        let zero = RTTYSender.leadIdles + Baudot.encode("\r\nKE5CW 599 0").count - 1
        for tone in ["mark", "space", "both"] {
            for ms in [200.0, 300, 400] {
                for digit in [2, 5] {
                    var samples = clip.samples
                    let from = Int((Double(zero + digit) + 0.3) * character * rate), n = Int(ms / 1000 * rate)
                    let cut = VoiceAudio(sampleRate: rate, samples: Array(samples[from..<(from + n)]))
                    let faded = tone == "both" ? cut.scaled(by: 0.01)
                        : RTTYBench.attenuate(cut, tone: tone == "mark" ? RTTYTones.lowerSideband.mark : RTTYTones.lowerSideband.space, byDB: 40)
                    for i in 0..<n { samples[from + i] = faded.samples[i] }
                    let clean = VoiceAudio(sampleRate: rate, samples: [Float](repeating: 0, count: Int(rate)) + samples
                                           + [Float](repeating: 0, count: Int(2 * rate)))
                    for (snr, seed) in [(12.0, UInt64(37)), (6, 38)] {
                        let audio = RTTYBench.noise(clean, snrDB: snr, seed: seed, signalPower: 0.5)
                        for (who, text) in copies(audio) {
                            let label = "\(tone) \(ms) ms in the \(digit), \(snr) dB, \(who): \(text)"
                            let head = "KE5CW 599 " + run.prefix(digit), tail = " \(run) TU"
                            guard text.hasPrefix(head), text.hasSuffix(tail), text.count >= head.count + tail.count else {
                                XCTFail(label)
                                continue
                            }
                            // What printed of the run from the faded digit on.
                            let back = text.dropFirst(head.count).dropLast(tail.count)
                            XCTAssertLessThanOrEqual(back.filter(\.isLetter).count, 1, label)
                            XCTAssertLessThanOrEqual(back.count, run.count - digit, label)
                        }
                    }
                }
            }
        }
    }

    /// CW keyed on the mark or the space tone at 20 or 30 wpm, and a
    /// carrier on the mark tone, each in noise 10 dB under it for 30 s:
    /// nothing prints, from any setting or the merge. (The squelch may
    /// open for a moment on a keying edge in the noise; no character
    /// passes.)
    func testCWAndACarrierOnATonePrintNothingInNoise() {
        let rate = 24_000.0
        let count = Int(30 * rate)
        var inputs: [(String, VoiceAudio)] = []
        for hz in [RTTYTones.lowerSideband.mark, RTTYTones.lowerSideband.space] {
            for wpm in [20.0, 30] {
                let key = Self.morseKeying(wpm: wpm, seconds: 30, rate: rate)
                let cw = key.enumerated().map { $0.element * Float(sin(2 * Double.pi * hz * Double($0.offset) / rate)) }
                inputs.append(("CW \(Int(hz)) Hz \(Int(wpm)) wpm", RTTYBench.noise(VoiceAudio(sampleRate: rate, samples: cw),
                                                                                  snrDB: 10, seed: 9, signalPower: 0.5)))
            }
        }
        let carrier = (0..<count).map { Float(sin(2 * Double.pi * RTTYTones.lowerSideband.mark * Double($0) / rate)) }
        inputs.append(("carrier", RTTYBench.noise(VoiceAudio(sampleRate: rate, samples: carrier), snrDB: 10, seed: 10, signalPower: 0.5)))
        for (name, audio) in inputs {
            for (who, text) in copies(audio) { XCTAssertEqual(text, "", "\(name) in noise, \(who)") }
        }
    }

    /// A tone that goes on past an over — a carrier on the mark or the
    /// space tone, or CW keyed on either at 20 or 30 wpm, starting during
    /// the over's last character or 200 ms after it, for 30 s: nothing
    /// prints after the over's text, for every setting and the merge, and
    /// the squelch is shut within `toneBound(_:)` of the tone starting and
    /// stays shut.
    func testATonePastAnOverPrintsNothingAndShutsTheSquelch() {
        let rate = 24_000.0
        let line = "CQ RU KE5CW KE5CW TEST"
        let over = RTTYSender.clip(for: line, sampleRate: rate).samples
        let character = RTTYTiming.bitsPerCharacter / RTTYTiming.baud
        let lead = Int(rate)
        for hz in [RTTYTones.lowerSideband.mark, RTTYTones.lowerSideband.space] {
            for wpm in [0.0, 20, 30] {
                for after in [-character / 2, 0.2] {
                    let toneStart = Double(lead + over.count) / rate + after
                    let key = wpm > 0 ? Self.morseKeying(wpm: wpm, seconds: 30, rate: rate) : [Float](repeating: 1, count: Int(30 * rate))
                    let first = Int(toneStart * rate)
                    var samples = [Float](repeating: 0, count: first + key.count + Int(rate))
                    for (i, s) in over.enumerated() { samples[lead + i] += s }
                    for (i, k) in key.enumerated() where k > 0 {
                        samples[first + i] += k * Float(sin(2 * Double.pi * hz * Double(first + i) / rate))
                    }
                    let label = "\(Int(hz)) Hz, \(wpm == 0 ? "carrier" : "CW \(Int(wpm)) wpm"), from \(after) s"
                    var worst = 0.0
                    for settings in RTTYMultiReceiver.settings {
                        let receiver = RTTYReceiver(sampleRate: rate, settings: settings)
                        var out: [RTTYCharacter] = []
                        var lastOpen = 0.0
                        var start = 0
                        while start < samples.count {
                            let end = min(samples.count, start + 2400)
                            out += receiver.process(Array(samples[start..<end]))
                            if receiver.isSquelchOpen { lastOpen = Double(end) / rate }
                            start = end
                        }
                        let text = RTTYBench.words(RTTYBench.text(of: out))
                        XCTAssertTrue(Self.onlyTheOver(text, line, overlapped: after < 0), "\(label): text \(text)")
                        XCTAssertLessThanOrEqual(lastOpen - toneStart, Self.toneBound(settings), "\(label): squelch")
                        worst = max(worst, lastOpen - toneStart)
                    }
                    let multi = RTTYMultiReceiver(sampleRate: rate)
                    var bursts: [UUID: RTTYBurst] = [:]
                    var order: [UUID] = []
                    var lastOpen = 0.0
                    var start = 0
                    while start < samples.count {
                        let end = min(samples.count, start + 2400)
                        for burst in multi.process(Array(samples[start..<end])) {
                            if bursts[burst.id] == nil { order.append(burst.id) }
                            bursts[burst.id] = burst
                        }
                        if multi.isSquelchOpen { lastOpen = Double(end) / rate }
                        start = end
                    }
                    let merged = RTTYBench.words(RTTYBench.text(of: order.flatMap { bursts[$0]!.characters }))
                    XCTAssertTrue(Self.onlyTheOver(merged, line, overlapped: after < 0), "\(label): merged \(merged)")
                    let bound = RTTYMultiReceiver.settings.map(Self.toneBound).max() ?? 0
                    XCTAssertLessThanOrEqual(lastOpen - toneStart, bound, "\(label): any squelch")
                    print(String(format: "RTTY tone past an over: %@ — squelch shut %.2f s after the tone began", label, max(worst, lastOpen - toneStart)))
                }
            }
        }
    }

    /// The same after a hand-typed over — several words with up to 0.3 s of
    /// mark after each character, so the receiver has taken it for a typist
    /// and stopped asking for tone levels at a start bit's edge. After it:
    /// the band noise coming on (at +6 and 0 dB, exact), the over itself in
    /// noise at +10 to 0 dB (nothing past it), and a carrier or CW at 20
    /// wpm on the mark or the space tone, starting inside the over's last
    /// character or 0.2 s after it, for 10 s, in noise 10 dB under it.
    /// Exactly the over's text prints, nothing after it, for every setting
    /// and the merge, over three typing seeds.
    func testNothingPrintsAfterAHandTypedOver() {
        let rate = 24_000.0
        let line = RTTYBench.lines[0..<3].joined(separator: " ")
        let character = RTTYTiming.bitsPerCharacter / RTTYTiming.baud
        let lead = [Float](repeating: 0, count: Int(rate))
        for typing: UInt64 in [31, 61, 62] {
            let over = RTTYBench.clip(for: line, sampleRate: rate, stopBits: 1.5, gapSeed: typing).samples
            // The noise going on after a clean over, at +6 and 0 dB. (The
            // tone cases below put the over itself in noise. A long over in
            // noise at +6 or 0 dB can take a bit error inside it — seen:
            // KE5CW as KO5CW, CT as CO — which is the channel, not something
            // printed after the over.)
            let tail = VoiceAudio.silence(seconds: 5, sampleRate: rate)
            for (snr, seed) in [(6.0, UInt64(160)), (0, 161)] {
                let noiseAfter = RTTYBench.noise(tail, snrDB: snr, seed: seed + typing, signalPower: 0.5)
                let audio = VoiceAudio(sampleRate: rate, samples: lead + over + noiseAfter.samples)
                for (who, text) in copies(audio) {
                    XCTAssertEqual(text, line, "typing \(typing), clean, then noise at \(snr) dB, \(who)")
                }
            }
            // The over itself in the noise, at the neighbouring test's levels
            // and +6 and 0 dB: a character inside it may be misread, but
            // nothing prints past it — no more characters than the over and
            // the same number of words.
            for (snr, seed) in [(10.0, UInt64(180)), (6, 181), (3, 182), (0, 183)] {
                let audio = RTTYBench.noise(VoiceAudio(sampleRate: rate, samples: lead + over + tail.samples),
                                            snrDB: snr, seed: seed + typing, signalPower: 0.5)
                for (who, text) in copies(audio) {
                    let label = "typing \(typing), in noise at \(snr) dB, \(who): \(text)"
                    XCTAssertLessThanOrEqual(text.count, line.count, label)
                    XCTAssertEqual(text.split(separator: " ").count, line.split(separator: " ").count, label)
                }
            }
            // A tone past it.
            for hz in [RTTYTones.lowerSideband.mark, RTTYTones.lowerSideband.space] {
                for wpm in [0.0, 20] {
                    for after in [-character / 2, 0.2] {
                        let first = lead.count + over.count + Int(after * rate)
                        let key = wpm > 0 ? Self.morseKeying(wpm: wpm, seconds: 10, rate: rate)
                            : [Float](repeating: 1, count: Int(10 * rate))
                        var samples = [Float](repeating: 0, count: first + key.count + Int(rate))
                        for (i, s) in over.enumerated() { samples[lead.count + i] += s }
                        for (i, k) in key.enumerated() where k > 0 {
                            samples[first + i] += k * Float(sin(2 * Double.pi * hz * Double(first + i) / rate))
                        }
                        let audio = RTTYBench.noise(VoiceAudio(sampleRate: rate, samples: samples),
                                                    snrDB: 10, seed: 170 + typing, signalPower: 0.5)
                        let label = "typing \(typing), \(Int(hz)) Hz \(wpm == 0 ? "carrier" : "CW \(Int(wpm)) wpm") from \(after) s"
                        for (who, text) in copies(audio) {
                            XCTAssertTrue(Self.onlyTheOver(text, line, overlapped: after < 0), "\(label), \(who): \(text)")
                        }
                    }
                }
            }
        }
    }

    /// Whether `text` is the over's `line` and nothing after it. When the
    /// tone began inside the over's last character (the sender's closing
    /// space), that character is two signals at once and may print as
    /// something else — in its own place, not after it.
    static func onlyTheOver(_ text: String, _ line: String, overlapped: Bool) -> Bool {
        if text == line { return true }
        return overlapped && text.count == line.count + 1 && text.hasPrefix(line) && text.last != " "
    }

    /// How long after a steady tone begins the squelch must be shut: the
    /// one-tone hold, plus the time the over takes to leave the setting's
    /// envelope window, plus a quarter second of the squelch's own reading.
    static func toneBound(_ settings: RTTYReceiverSettings) -> Double {
        RTTYReceiver.oneToneHoldSeconds
            + (settings.envelopeLookAheadBits + settings.envelopeLookBehindBits) / RTTYTiming.baud + 0.25
    }

    /// 0/1 keying of "CQ TEST DE KE5CW " repeated in Morse at `wpm` (dot
    /// 1.2/wpm s), with 4 ms linear edges, `seconds` long.
    static func morseKeying(wpm: Double, seconds: Double, rate: Double) -> [Float] {
        let code: [Character: String] = ["C": "-.-.", "Q": "--.-", "T": "-", "E": ".", "S": "...", "D": "-..",
                                         "K": "-.-", "5": ".....", "W": ".--"]
        var units: [Bool] = []
        for c in "CQ TEST DE KE5CW " {
            if c == " " { units += [false, false, false, false]; continue }
            for (i, e) in (code[c] ?? "").enumerated() {
                if i > 0 { units.append(false) }
                units += [Bool](repeating: true, count: e == "-" ? 3 : 1)
            }
            units += [false, false, false]
        }
        let dot = Int(1.2 / wpm * rate), edge = Int(0.004 * rate)
        var key = [Float](repeating: 0, count: Int(seconds * rate))
        var n = 0
        while n < key.count {
            for on in units {
                if on {
                    for i in 0..<dot where n + i < key.count {
                        key[n + i] = Float(min(1, Double(min(i, dot - i)) / Double(edge)))
                    }
                }
                n += dot
                if n >= key.count { break }
            }
        }
        return key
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
