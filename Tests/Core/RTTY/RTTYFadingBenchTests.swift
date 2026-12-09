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
    /// more — the two so a small cell is not failed by one stray character.
    static let measured: [String: [(standard: Int, merged: Int)]] = [
        //              −6 dB       0 dB      +6 dB     +12 dB    +18 dB
        "none":     [(8, 8),     (2, 2),    (0, 0),   (0, 0),   (0, 0)],
        "good":     [(146, 126), (24, 24),  (0, 0),   (2, 2),   (0, 0)],
        "moderate": [(126, 123), (42, 29),  (13, 14), (10, 3),  (14, 2)],
        "poor":     [(130, 105), (60, 39),  (39, 17), (34, 21), (37, 13)],
    ]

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
                XCTAssertLessThanOrEqual(merged, rates[0] + 0.005,
                                         "\(channel) \(snr) dB: merged \(merged) worse than standard \(rates[0])")
                guard let pinned = Self.measured[channel.description], pinned.count == Self.snrs.count else {
                    XCTFail("no floor pinned for \(channel)")
                    continue
                }
                func floor(_ measured: Int) -> Double { max(1.2 * Double(measured), Double(measured + 2)) }
                XCTAssertLessThanOrEqual(Double(standardErrors), floor(pinned[k].standard), "\(channel) \(snr) dB standard")
                XCTAssertLessThanOrEqual(Double(mergedErrors), floor(pinned[k].merged), "\(channel) \(snr) dB merged")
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
