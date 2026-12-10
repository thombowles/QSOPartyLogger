import XCTest
@testable import QSOPartyLogger

/// The fading bench: the bench text through noise alone and through the
/// ITU-R F.520-2 good, moderate and poor two-path channels
/// (`docs/research/itu_r_f520_2.md`), decoded by each receiver setting alone
/// and by the multi-receiver's merge. The measured table is
/// `docs/research/rtty_bench_2026-12.md`.
final class RTTYFadingBenchTests: XCTestCase {
    static let rate = 24_000.0
    /// Mean SNR in 3 kHz (the unfaded signal's power over the noise's).
    static let snrs: [Double] = [-6, 0, 6, 12, 18]

    /// The first 24 lines of the bench text, sent as 12 overs of two lines
    /// each with 2 s of noise between them — contest traffic, where the
    /// merge chooses a setting for each over.
    static let overs: [String] = stride(from: 0, to: 24, by: 2).map {
        RTTYBench.lines[$0] + " " + RTTYBench.lines[$0 + 1]
    }
    static let text = overs.joined(separator: " ")
    static let gap = 2.0

    /// The overs' audio, each followed by `gap` of silence, and the power of
    /// the signal alone (what the SNR is stated against).
    static func audio() -> (VoiceAudio, signalPower: Double) {
        var samples: [Float] = []
        var signal: [Float] = []
        for over in overs {
            let clip = RTTYSender.clip(for: over, sampleRate: rate).samples
            samples += clip + [Float](repeating: 0, count: Int(gap * rate))
            signal += clip
        }
        return (VoiceAudio(sampleRate: rate, samples: samples), RTTYBench.power(of: VoiceAudio(sampleRate: rate, samples: signal)))
    }

    static func score(_ received: String) -> Double {
        RTTYBench.errorRate(sent: text, received: RTTYBench.words(received))
    }

    enum Channel: Hashable, CustomStringConvertible {
        case none
        case faded(RTTYBench.Path)

        static let all: [Channel] = [.none, .faded(.good), .faded(.moderate), .faded(.poor)]

        var description: String {
            switch self {
            case .none: "none"
            case .faded(let path): "\(path)"
            }
        }

        var seed: UInt64 {
            switch self {
            case .none: 0
            case .faded(.good): 1
            case .faded(.moderate): 2
            case .faded(.poor): 3
            }
        }
    }

    /// Regression floors: the errors (edit distance against `text`) measured
    /// 2026-12-09 for the standard setting alone and for the merge, by
    /// channel, in the order of `snrs`. A cell may not exceed its measured
    /// count by more than 20 % (relative) or two characters, whichever is
    /// more — the two so a small cell is not failed by one misread
    /// character in a fade. A cell measured at zero has no slack: it stays
    /// at zero (the `none` column from 0 dB up must be clean).
    static let measured: [String: [(standard: Int, merged: Int)]] = [
        //              −6 dB       0 dB      +6 dB     +12 dB    +18 dB
        "none":     [(6, 6),     (0, 0),    (0, 0),   (0, 0),   (0, 0)],
        "good":     [(146, 124), (25, 25),  (0, 0),   (0, 0),   (0, 0)],
        "moderate": [(125, 119), (39, 25),  (13, 5),  (10, 5),  (13, 3)],
        "poor":     [(137, 100), (56, 32),  (41, 8),  (33, 8),  (38, 7)],
    ]


    /// The floors for hand-typed text through fades
    /// (`testOtherSendersThroughFades…`), by path and SNR (+6, +12 dB),
    /// measured 2026-12-09. Senders with one or two stop bits have no floor
    /// of their own: they are held to within one percentage point of this
    /// app's own sending in every cell.
    static let otherMeasured: [String: [(standard: Int, merged: Int)]] = [
        "hand good":       [(6, 6),   (3, 2)],
        "hand moderate":   [(38, 18), (33, 2)],
    ]

    /// Cells over their floor or bound after fix round 5 (2026-12-09),
    /// pinned as hard ceilings at the measured count (ruling R9): no slack,
    /// one error more fails. What each was traded for is written beside the
    /// tables in `docs/research/rtty_bench_2026-12.md`.
    static let ceilings: [String: Int] = [
        // The merge showed the selective setting's copy (8), not the
        // flutter one's (5): against round 2's 5, floor 7.
        "moderate 6 merged": 8,
        // One stop bit against a lattice of 1.5: two fades each misframe a
        // short run before the stop length is learnt again (own sending 0).
        "1 stop good 6 standard": 6,
        "1 stop good 6 merged": 6,
        // Two stop bits. Three of the 14 are the stop length being learnt
        // again after a fade (a receiver told the stop length copies 11);
        // the rest is where this realisation's fades fall: own sending's 3
        // here is the lowest of twelve realisations (mean 8.9; two stop
        // bits 14.3, told the stop length 10.1). The variant that takes
        // this cell to 11 costs the poor path three characters (round 5).
        "2 stop moderate 12 standard": 14,
        // Hand-typed: a typist's characters are on no clock, so after a
        // fade that drops the carrier the receiver cannot know the station
        // for the same one, and starts it in letters (ruling R7): seven of
        // the 14 are figures printed as letters. Keeping the shift gives 11
        // and breaks the new-station-in-letters test (ruling R11).
        "hand moderate 12 merged": 14,
    ]

    /// Cells where the merge is more than half a point behind the standard
    /// setting alone, pinned at the merge's measured count (ruling R9). No
    /// fading at −6 dB: the standard setting's errors fell from 6 to 2 in
    /// round 4 and the merge's from 6 to 4 — the flutter setting's copy of
    /// one over, which scores higher.
    static let mergeCeilings: [String: Int] = ["none -6": 4]

    /// Asserts a cell: against its hard ceiling if it has one, else `bound`.
    static func assertCell(_ key: String, _ errors: Int, else bound: () -> Void) {
        if let ceiling = ceilings[key] {
            XCTAssertLessThanOrEqual(errors, ceiling, "\(key): over its hard ceiling")
        } else {
            bound()
        }
    }

    static func floor(_ measured: Int) -> Double { measured == 0 ? 0 : max(1.2 * Double(measured), Double(measured + 2)) }

    func testFadingBench() {
        let (clip, signal) = Self.audio()
        let settings: [(String, RTTYReceiverSettings)] = [("standard", .standard), ("flutter", .flutter), ("selective", .selective)]
        let count = Double(Self.text.count)
        var table = "RTTY fading bench (24 kHz; \(Self.overs.count) overs, \(Self.text.count) characters per cell; character error rate, %)\n"
        table += "channel    SNR    standard  flutter  selective  merged   (errors: standard, merged)\n"
        for channel in Channel.all {
            let channelled: VoiceAudio
            switch channel {
            case .none: channelled = clip
            case .faded(let path): channelled = RTTYBench.fade(clip, path: path, seed: 520 + channel.seed)
            }
            for (k, snr) in Self.snrs.enumerated() {
                let seed = 9000 + channel.seed * 100 + UInt64(snr + 50)
                let noisy = RTTYBench.noise(channelled, snrDB: snr, seed: seed, signalPower: signal)
                let rates = settings.map { Self.score(RTTYBench.decode(noisy, settings: $0.1)) }
                let merged = Self.score(RTTYBench.decodeMerged(noisy))
                let standardErrors = Int((rates[0] * count).rounded()), mergedErrors = Int((merged * count).rounded())
                table += channel.description.padding(toLength: 9, withPad: " ", startingAt: 0)
                    + String(format: " %+4.0f dB  %7.2f  %7.2f  %9.2f  %6.2f   (%d, %d)\n",
                             snr, 100 * rates[0], 100 * rates[1], 100 * rates[2], 100 * merged, standardErrors, mergedErrors)
                if let ceiling = Self.mergeCeilings["\(channel) \(Int(snr))"] {
                    XCTAssertLessThanOrEqual(mergedErrors, ceiling, "\(channel) \(snr) dB: merged over its hard ceiling")
                } else {
                    XCTAssertLessThanOrEqual(merged, rates[0] + 0.005,
                                             "\(channel) \(snr) dB: merged \(merged) worse than standard \(rates[0])")
                }
                guard let pinned = Self.measured[channel.description], pinned.count == Self.snrs.count else {
                    XCTFail("no floor pinned for \(channel)")
                    continue
                }
                if channel == .none && snr >= 0 {
                    XCTAssertEqual(standardErrors, 0, "no fading, \(snr) dB: standard")
                    XCTAssertEqual(mergedErrors, 0, "no fading, \(snr) dB: merged")
                }
                Self.assertCell("\(channel) \(Int(snr)) standard", standardErrors) {
                    XCTAssertLessThanOrEqual(Double(standardErrors), Self.floor(pinned[k].standard), "\(channel) \(snr) dB standard")
                }
                Self.assertCell("\(channel) \(Int(snr)) merged", mergedErrors) {
                    XCTAssertLessThanOrEqual(Double(mergedErrors), Self.floor(pinned[k].merged), "\(channel) \(snr) dB merged")
                }
            }
        }
        print(table)
    }

    /// The bench's overs as another sender sends them — `stopBits` stop
    /// bits, or hand-typed (`RTTYBench.clip(for:sampleRate:stopBits:gapSeed:)`)
    /// — with the same 2 s between overs, and the signal's power.
    static func otherAudio(stopBits: Double, handTyped: Bool) -> (VoiceAudio, signalPower: Double) {
        var samples: [Float] = []
        var signal: [Float] = []
        for (i, over) in overs.enumerated() {
            let clip = RTTYBench.clip(for: over, sampleRate: rate, stopBits: stopBits,
                                      gapSeed: handTyped ? 300 + UInt64(i) : nil).samples
            samples += clip + [Float](repeating: 0, count: Int(gap * rate))
            signal += clip
        }
        return (VoiceAudio(sampleRate: rate, samples: samples), RTTYBench.power(of: VoiceAudio(sampleRate: rate, samples: signal)))
    }

    /// One stop bit, two, and hand-typed text through the good and moderate
    /// paths at +6 and +12 dB, beside this app's own sending (1.5 stop bits)
    /// in the same cell. One and two stop bits: no worse than own sending by
    /// more than one percentage point (3.5 characters a cell), alone and
    /// merged, in every cell but the three with a hard ceiling (`ceilings`).
    /// Hand-typed text is pinned to its measured counts (`otherMeasured`,
    /// and `ceilings` for the one cell over them): a character after a pause
    /// is framed on its own, without the lattice that carries back-to-back
    /// characters through a fade, and that residue is accepted (ruling R7).
    func testOtherSendersThroughFadesBesideTheBenchsOwn() {
        let count = Double(Self.text.count)
        let (clip, signal) = Self.audio()
        var table = "RTTY fading bench, other senders (character error rate, %: standard, merged)\n"
        for (name, stop, hand) in [("1 stop", 1.0, false), ("2 stop", 2.0, false), ("hand", 1.5, true)] {
            let (other, otherSignal) = Self.otherAudio(stopBits: stop, handTyped: hand)
            for channel in [Channel.faded(.good), .faded(.moderate)] {
                guard case .faded(let path) = channel else { continue }
                let pinned = Self.otherMeasured["\(name) \(channel)"]
                if hand && pinned == nil { XCTFail("no floor pinned for \(name) \(channel)") }
                for (k, snr) in [6.0, 12].enumerated() {
                    let seed = 9000 + channel.seed * 100 + UInt64(snr + 50)
                    let own = RTTYBench.noise(RTTYBench.fade(clip, path: path, seed: 520 + channel.seed),
                                              snrDB: snr, seed: seed, signalPower: signal)
                    let theirs = RTTYBench.noise(RTTYBench.fade(other, path: path, seed: 520 + channel.seed),
                                                 snrDB: snr, seed: seed, signalPower: otherSignal)
                    let ownRates = (Self.score(RTTYBench.decode(own, settings: .standard)), Self.score(RTTYBench.decodeMerged(own)))
                    let rates = (Self.score(RTTYBench.decode(theirs, settings: .standard)), Self.score(RTTYBench.decodeMerged(theirs)))
                    func met(_ a: Double, _ b: Double) -> String { a <= b + 0.01 ? "met" : "NOT met" }
                    table += String(format: "%-7@ %-9@ %+3.0f dB  %6.2f %6.2f   (own sending %6.2f %6.2f; 1 pp: %@, %@)\n",
                                    name, channel.description, snr, 100 * rates.0, 100 * rates.1, 100 * ownRates.0, 100 * ownRates.1,
                                    met(rates.0, ownRates.0), met(rates.1, ownRates.1))
                    let key = "\(name) \(channel) \(Int(snr))"
                    let errors = (Int((rates.0 * count).rounded()), Int((rates.1 * count).rounded()))
                    if let pinned {
                        Self.assertCell(key + " standard", errors.0) {
                            XCTAssertLessThanOrEqual(Double(errors.0), Self.floor(pinned[k].standard), "\(name) \(channel) \(snr) dB standard")
                        }
                        Self.assertCell(key + " merged", errors.1) {
                            XCTAssertLessThanOrEqual(Double(errors.1), Self.floor(pinned[k].merged), "\(name) \(channel) \(snr) dB merged")
                        }
                    } else {
                        Self.assertCell(key + " standard", errors.0) {
                            XCTAssertLessThanOrEqual(rates.0, ownRates.0 + 0.01, "\(name) \(channel) \(snr) dB standard")
                        }
                        Self.assertCell(key + " merged", errors.1) {
                            XCTAssertLessThanOrEqual(rates.1, ownRates.1 + 0.01, "\(name) \(channel) \(snr) dB merged")
                        }
                    }
                }
            }
        }
        print(table)
    }


    /// The channel itself: mean power kept, the paths really fade, and the
    /// poor path fades faster than the good one.
    func testFadingChannelKeepsMeanPowerAndFadesAtItsSpread() {
        let rate = 8000.0
        let tone = VoiceAudio(sampleRate: rate,
                              samples: (0..<Int(300 * rate)).map { Float(sin(2 * Double.pi * 2125 * Double($0) / rate)) })
        func envelope(_ a: VoiceAudio) -> [Double] {
            // RMS per 10 ms.
            stride(from: 0, to: a.samples.count - 80, by: 80).map { i in
                (a.samples[i..<(i + 80)].reduce(0.0) { $0 + Double($1) * Double($1) } / 80).squareRoot()
            }
        }
        var crossings: [RTTYBench.Path: Int] = [:]
        for path in RTTYBench.Path.allCases {
            let faded = RTTYBench.fade(tone, path: path, seed: 7)
            XCTAssertEqual(RTTYBench.power(of: faded) / RTTYBench.power(of: tone), 1, accuracy: 0.35, "\(path)")
            XCTAssertEqual(faded, RTTYBench.fade(tone, path: path, seed: 7), "\(path) is deterministic")
            let e = envelope(faded)
            let mean = e.reduce(0, +) / Double(e.count)
            // Deep fades happen: 10 dB under the mean.
            XCTAssertLessThan(e.min()!, mean * 0.316, "\(path)")
            var count = 0
            for i in 1..<e.count where (e[i - 1] < mean) != (e[i] < mean) { count += 1 }
            crossings[path] = count
        }
        XCTAssertGreaterThan(crossings[.moderate]!, 2 * crossings[.good]!)
        XCTAssertGreaterThan(crossings[.poor]!, crossings[.moderate]!)
    }
}
