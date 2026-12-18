import XCTest
@testable import QSOPartyLogger

final class RTTYPassbandScopeTests: XCTestCase {
    private let rate = 48_000.0
    private let passband = 150.0...3200.0
    private let text = "CQ RU KE5CW KE5CW TEST CQ RU KE5CW KE5CW TEST"

    /// An RTTY signal whose tones sit `centre ∓ 85` Hz, mark above space as
    /// an upper-sideband radio hears it, at `gain`.
    private func signal(centre: Double, gain: Float = 0.2) -> [Float] {
        let tones = RTTYTones(mark: centre + 85, space: centre - 85)
        return RTTYSender.clip(for: text, sampleRate: rate, tones: tones).samples.map { $0 * gain }
    }

    private func mixed(_ parts: [[Float]], noiseSeed: UInt64 = 7, noiseGain: Float = 0.01) -> [Float] {
        let count = parts.map(\.count).min() ?? 0
        let hiss = RTTYBench.passbandNoise(seconds: Double(count) / rate, sampleRate: rate, seed: noiseSeed).samples
        let peak = hiss.map { abs($0) }.max() ?? 1
        return (0..<count).map { i in
            parts.reduce(Float(0)) { $0 + $1[i] } + (i < hiss.count ? hiss[i] / max(peak, 1e-6) * noiseGain : 0)
        }
    }

    private func scope() -> RTTYPassbandScope {
        RTTYPassbandScope(sampleRate: rate, passband: passband, shiftHz: 170)
    }

    func testOneSignalIsFoundAtItsCentre() {
        let s = scope()
        s.process(mixed([signal(centre: 1200)]))
        let found = s.signals()
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(try XCTUnwrap(found.first).centreHz, 1200, accuracy: 8)
        XCTAssertGreaterThan(try XCTUnwrap(found.first).strengthDB, RTTYPassbandScope.minimumStrengthDB)
    }

    func testThreeSignalsAcrossThePassbandAreFoundLowestFirst() {
        let s = scope()
        s.process(mixed([signal(centre: 600), signal(centre: 1500, gain: 0.05), signal(centre: 2800)]))
        let centres = s.signals().map(\.centreHz)
        XCTAssertEqual(centres.count, 3)
        for (found, sent) in zip(centres, [600.0, 1500, 2800]) {
            XCTAssertEqual(found, sent, accuracy: 8)
        }
    }

    func testNoiseAloneHoldsNoSignal() {
        for seed in UInt64(1)...5 {
            let s = scope()
            s.process(RTTYBench.passbandNoise(seconds: 4, sampleRate: rate, seed: seed).samples)
            XCTAssertEqual(s.signals(), [], "seed \(seed)")
        }
    }

    func testOneSteadyCarrierIsNotASignal() {
        let s = scope()
        let carrier = (0..<Int(rate * 3)).map { Float(0.2 * sin(2 * Double.pi * 1000 * Double($0) / rate)) }
        s.process(mixed([carrier]))
        XCTAssertEqual(s.signals(), [])
    }

    /// Two carriers the shift apart with as much between them are a hump,
    /// not a pair of tones.
    func testABroadHumpIsNotASignal() {
        let s = scope()
        let tones = stride(from: 1000.0, through: 1180, by: 10).map { hz in
            (0..<Int(rate * 3)).map { Float(0.05 * sin(2 * Double.pi * hz * Double($0) / rate + hz)) }
        }
        s.process(mixed(tones))
        XCTAssertEqual(s.signals(), [])
    }

    func testTheSignalsDoNotDependOnChunkSize() {
        let samples = mixed([signal(centre: 900), signal(centre: 2000)])
        let whole = scope()
        whole.process(samples)
        let pieces = scope()
        var i = 0
        while i < samples.count {
            let n = min(317, samples.count - i)
            pieces.process(Array(samples[i..<(i + n)]))
            i += n
        }
        XCTAssertEqual(whole.signals(), pieces.signals())
        XCTAssertEqual(whole.levels(bins: 64), pieces.levels(bins: 64))
    }

    func testResetForgetsTheSpectrumAndTheSignals() {
        let s = scope()
        s.process(mixed([signal(centre: 1200)]))
        XCTAssertTrue(s.hasSpectrum)
        s.reset()
        XCTAssertFalse(s.hasSpectrum)
        XCTAssertEqual(s.signals(), [])
        XCTAssertEqual(s.levels(bins: 64), [])
    }

    /// A signal gone for two seconds is no longer found, however strong it was.
    func testASignalThatStopsFadesFromTheList() {
        let s = scope()
        s.process(mixed([signal(centre: 1200)]))
        XCTAssertEqual(s.signals().count, 1)
        s.process(mixed([[Float](repeating: 0, count: Int(rate * 2))], noiseSeed: 9))
        XCTAssertEqual(s.signals(), [])
    }

    func testLevelsPeakInTheColumnsHoldingTheTones() {
        let s = scope()
        s.process(mixed([signal(centre: 1200)]))
        let bins = 305  // 10 Hz a column
        let levels = s.levels(bins: bins)
        XCTAssertEqual(levels.count, bins)
        let width = RTTYPassbandScope.columnWidth(bins: bins, passband: passband)
        func hz(_ column: Int) -> Double { passband.lowerBound + (Double(column) + 0.5) * width }
        // The strongest column in each half of the signal is its tone there.
        let lower = levels.indices.filter { hz($0) < 1200 }.max { levels[$0] < levels[$1] }!
        let upper = levels.indices.filter { hz($0) >= 1200 }.max { levels[$0] < levels[$1] }!
        XCTAssertEqual(hz(lower), 1115, accuracy: 20)
        XCTAssertEqual(hz(upper), 1285, accuracy: 20)
        // And midway between them is well down on both.
        let middle = levels.indices.min { abs(hz($0) - 1200) < abs(hz($1) - 1200) }!
        XCTAssertLessThan(levels[middle], min(levels[lower], levels[upper]) - 10)
    }

    func testNothingToShowBeforeAFrameOfAudio() {
        let s = scope()
        s.process([Float](repeating: 0, count: 100))
        XCTAssertEqual(s.levels(bins: 64), [])
        XCTAssertEqual(s.signals(), [])
    }

    func testAPassbandBeyondTheSampleRateIsClamped() {
        let s = RTTYPassbandScope(sampleRate: 8000, passband: 150...6000, shiftHz: 170)
        XCTAssertLessThan(s.passband.upperBound, 4000)
        s.process([Float](repeating: 0, count: 8000))
        XCTAssertEqual(s.levels(bins: 32).count, 32)
    }

    func testPositionAndFrequencyAreEachOthersInverse() {
        XCTAssertEqual(RTTYPassbandScope.position(of: 150, in: passband), 0)
        XCTAssertEqual(RTTYPassbandScope.position(of: 3200, in: passband), 1)
        XCTAssertEqual(RTTYPassbandScope.position(of: 9000, in: passband), 1)
        XCTAssertEqual(RTTYPassbandScope.hz(at: RTTYPassbandScope.position(of: 2210, in: passband), in: passband),
                       2210, accuracy: 0.001)
    }

    // MARK: Picking

    private let qmxTones = RTTYTones(mark: 2295, space: 2125)  // centre 2210

    private func at(_ hz: Double) -> RTTYPassbandSignal { RTTYPassbandSignal(centreHz: hz, strengthDB: 20) }

    func testOffsetIsFromTheMidpointOfTheTones() {
        XCTAssertEqual(at(2510).offsetHz(from: qmxTones), 300)
        XCTAssertEqual(at(1910).offsetHz(from: .lowerSideband), -300)
    }

    func testNearestIsTheSignalClosestToTheMarkers() {
        let signals = [at(700), at(2000), at(2900)]
        XCTAssertEqual(RTTYPassbandSignal.pick(.nearest, from: signals, tones: qmxTones, audioRunsUp: true), at(2000))
        XCTAssertNil(RTTYPassbandSignal.pick(.nearest, from: [], tones: qmxTones, audioRunsUp: true))
    }

    func testUpAndDownSkipTheSignalOnTheMarkers() {
        let signals = [at(700), at(2000), at(2215), at(2600), at(2900)]
        XCTAssertEqual(RTTYPassbandSignal.pick(.up, from: signals, tones: qmxTones, audioRunsUp: true), at(2600))
        XCTAssertEqual(RTTYPassbandSignal.pick(.down, from: signals, tones: qmxTones, audioRunsUp: true), at(2000))
    }

    /// On lower sideband higher in the audio is lower on the band.
    func testUpTheBandIsDownTheAudioOnLowerSideband() {
        let signals = [at(700), at(2000), at(2600)]
        XCTAssertEqual(RTTYPassbandSignal.pick(.up, from: signals, tones: .lowerSideband, audioRunsUp: false), at(2000))
        XCTAssertEqual(RTTYPassbandSignal.pick(.down, from: signals, tones: .lowerSideband, audioRunsUp: false), at(2600))
    }

    func testNoneThatWayIsNil() {
        XCTAssertNil(RTTYPassbandSignal.pick(.up, from: [at(700), at(2215)], tones: qmxTones, audioRunsUp: true))
        XCTAssertNil(RTTYPassbandSignal.pick(.down, from: [at(2215), at(2900)], tones: qmxTones, audioRunsUp: true))
    }

    func testAClickTakesTheSignalWithinHalfTheShift() {
        let signals = [at(700), at(2000)]
        XCTAssertEqual(RTTYPassbandSignal.nearest(to: 1920, in: signals), at(2000))
        XCTAssertEqual(RTTYPassbandSignal.nearest(to: 780, in: signals), at(700))
        XCTAssertNil(RTTYPassbandSignal.nearest(to: 1400, in: signals))
    }
}
