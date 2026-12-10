import XCTest
@testable import QSOPartyLogger

final class RTTYSenderTests: XCTestCase {
    private let bit = 1 / RTTYTiming.baud
    private var charTime: Double { RTTYTiming.bitsPerCharacter * bit }

    func testFramedAddsLineBreakAndTrailingSpace() {
        XCTAssertEqual(RTTYSender.framed("CQ"), "\r\nCQ ")
    }

    func testDurationIsCharactersTimesSevenAndAHalfBits() {
        for rate in [24_000.0, 48_000.0] {
            let clip = RTTYSender.clip(for: "CQ TEST 599", sampleRate: rate)
            let characters = RTTYSender.leadIdles + Baudot.encode(RTTYSender.framed("CQ TEST 599")).count
            let expected = Double(characters) * 7.5 / 45.45
            XCTAssertEqual(clip.duration, expected, accuracy: 1 / rate, "rate \(rate)")
            XCTAssertEqual(clip.sampleRate, rate)
        }
    }

    func testPeakIsUnitAndPhaseIsContinuousAcrossEveryBit() {
        for rate in [24_000.0, 48_000.0] {
            let s = RTTYSender.clip(for: "CQ TEST DE KE5CW 5NN 123", sampleRate: rate).samples
            let peak = s.map { abs($0) }.max() ?? 0
            XCTAssertLessThanOrEqual(peak, 1)
            XCTAssertGreaterThan(peak, 0.99)
            let limit = Float(2 * Double.pi * 2295 / rate) + 1e-4
            var worst: Float = 0
            for n in 0..<(s.count - 1) { worst = max(worst, abs(s[n + 1] - s[n])) }
            XCTAssertLessThanOrEqual(worst, limit, "rate \(rate)")
        }
    }

    /// Frequency between the first and last upward zero crossing in a window,
    /// each interpolated, so the answer is not limited to whole samples.
    private func frequency(of s: [Float], rate: Double, from t0: Double, to t1: Double) -> Double {
        var crossings: [Double] = []
        let lo = max(1, Int(t0 * rate)), hi = min(s.count - 1, Int(t1 * rate))
        for n in lo..<hi where s[n - 1] < 0 && s[n] >= 0 {
            crossings.append((Double(n - 1) + Double(-s[n - 1] / (s[n] - s[n - 1]))) / rate)
        }
        XCTAssertGreaterThan(crossings.count, 20)
        return Double(crossings.count - 1) / (crossings.last! - crossings.first!)
    }

    func testMarkStretchIs2125AndSpaceStretchIs2295() {
        for rate in [24_000.0, 48_000.0] {
            let s = RTTYSender.clip(for: "E", sampleRate: rate).samples
            // A lead idle: start (space), then data and stop all mark.
            let idle = 1 * charTime
            XCTAssertEqual(frequency(of: s, rate: rate, from: idle + 1.2 * bit, to: idle + 7.3 * bit),
                           2125, accuracy: 2, "mark, rate \(rate)")
            // The seventh character is E (after 4 idles, CR, LF): start 0, then 1 0 0 0 0.
            let e = Double(RTTYSender.leadIdles + 2) * charTime
            XCTAssertEqual(frequency(of: s, rate: rate, from: e + 2.2 * bit, to: e + 5.8 * bit),
                           2295, accuracy: 2, "space, rate \(rate)")
        }
    }

    func testNothingSendableIsAnEmptyClip() {
        XCTAssertTrue(RTTYSender.clip(for: "", sampleRate: 48_000).isEmpty)
        XCTAssertTrue(RTTYSender.clip(for: "\u{1F600}", sampleRate: 48_000).isEmpty)
    }

    /// A rate that is not a positive number gives an empty clip — never a
    /// trap on a negative sample count, never a clip of nonsense.
    func testANonPositiveRateIsAnEmptyClip() {
        for rate in [0, -24_000, .nan, .infinity] as [Double] {
            XCTAssertTrue(RTTYSender.clip(for: "RYRYRYRY", sampleRate: rate).isEmpty, "\(rate)")
        }
    }
}
