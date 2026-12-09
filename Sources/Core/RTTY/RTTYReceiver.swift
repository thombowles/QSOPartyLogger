import Accelerate
import Foundation

/// One character the receiver printed.
struct RTTYCharacter: Equatable, Sendable {
    var character: Character
    /// 0…1: the weakest of its seven bit decisions, measured against a clean
    /// bit at the current envelope.
    var confidence: Float
    /// Seconds of audio, from the receiver's first sample (or its last
    /// `reset`), to the leading edge of the character's start bit.
    var time: TimeInterval
}

/// A pure RTTY demodulator: audio samples in, characters out. No device, no
/// clock but the samples' own.
///
/// Written from W7AY's published design (`docs/research/w7ay_rtty_demodulators.md`);
/// no other decoder's code was read.
///
/// 1. The audio is resampled to 12 kHz (an anti-alias FIR and linear
///    interpolation). The mark and the space tone, each moved by the tracked
///    tuning error, are mixed to complex baseband and low-passed — by default
///    with the 22 ms rectangle, the matched filter, as a running sum of 264
///    samples — and read every 8 samples (1500 Hz, 33 per bit). A raised
///    cosine on 8-sample sums is the alternative. Each channel is detected as
///    |z|: no limiter, no AGC.
/// 2. The envelope path runs `envelopeLookAheadBits` ahead of the decision.
///    In a window from that far ahead to `envelopeLookBehindBits` behind, the
///    mark envelope is the mean of the mark channel where it is the louder,
///    the mark noise floor its mean where it is not; the same for space.
///    (W7AY gives the look-ahead, not the estimator: the conditional means
///    are this builder's.)
/// 3. The decision variable is W7AY's optimal ATC with clipping (or the
///    linear form, or none, as set).
/// 4. A character starts where the decision crosses from mark to space. Its
///    timing moves to the mean of all its transitions' zero crossings (on the
///    unclipped, linearly corrected discriminator), then leans on where the
///    characters before it say it should be — unless it reads cleaner timed
///    on its own (a second stop bit, a typist's pause). The start bit must be
///    space and the stop bit mark, and the tones must have been there through
///    the character (`characterLevel`), or nothing is printed — so noise does
///    not print in the time the squelch takes to shut after a transmission.
///    A character out of step with the one before must also clear a
///    confidence floor and read as space a quarter bit either side of its
///    start bit's centre, so a misframe among the idles does not print.
/// 5. Tuning error: while the squelch is shut a bank of mark/space pairs every
///    10 Hz across the tracking range finds the signal; once open, each good
///    character's phase turn across same-tone bit pairs corrects the offset.
/// 6. The squelch opens on contrast — how much of the two channels' level is
///    one tone or the other rather than both — needs both tones present, and
///    needs the tones to be a real part of the input, so noise, a carrier or
///    a tone elsewhere in the passband print nothing. Once open it holds
///    through one steady tone (mark held between typed characters) for at
///    most a second, then shuts; a closure returns the shift to letters, as
///    a space or a line break does.
/// 7. Each character's confidence is its weakest bit's soft value.
///
/// Deterministic and independent of how the samples are chunked; nothing is
/// allocated per sample. Non-finite samples are taken as silence.
final class RTTYReceiver {
    static let internalRate = 12_000.0
    private static let blockLength = 8
    private static let blockRate = internalRate / Double(blockLength)
    private static let gridStep = 10.0
    /// The tones must hold at least this share of the input's power (−40 dB).
    private static let inBandFloor = 1e-4

    let sampleRate: Double
    let tones: RTTYTones
    let settings: RTTYReceiverSettings

    // MARK: Fixed at init

    private let step: Double              // input samples per 12 kHz sample
    private let taps: UnsafeMutablePointer<Float>   // anti-alias FIR
    private let tapCount: Int
    private let inputDelay: Double        // seconds, the anti-alias FIR
    private let historyLength: Int
    private let bit: Double               // blocks per bit
    private let boxSamples: Int           // 12 kHz samples in the 22 ms rectangle
    private let rcTaps: [Double]          // empty for the matched filter
    private let edgeLag: Double           // 12 kHz samples from a start bit's edge to its sample
    private let lookAhead: Int
    private let window: Int
    private let capacity: Int
    private let mask: Int
    private let nominalMark: (re: Double, im: Double)
    private let nominalSpace: (re: Double, im: Double)
    private let grid: [Double]
    private let gridRotation: [(re: Double, im: Double)]
    private let range: Double
    private let timingGain: Double
    private let trackingGain: Double
    private let characterLevel: Double
    private let riseHoldBlocks: Double
    /// Time constant of the remembered signal level (`tonesPresent`).
    private static let riseHoldSeconds = 0.5
    /// The weakest-bit confidence a character must have to print when it is
    /// not in step with the one before it — the over's first character, the
    /// first after a fade, or every character typed by hand. Noise framed as
    /// a character just before an over begins or just after it ends sits near
    /// zero (measured 0.01–0.03); a character in step prints whatever its
    /// confidence.
    private static let unframedConfidence = 0.1
    /// A character not in step must also be framed on a start bit: the
    /// threshold-corrected decision a quarter bit either side of the start
    /// bit's centre is space by at least this much of its scale. A misframe
    /// inside the lead idles has a "start bit" that is half mark — measured:
    /// the stray "M" before an over at 0 dB had confidence 0.21, enough for
    /// the floor above, and fails this. The decision, not the raw tones, so
    /// a start bit whose space tone is deep in a selective fade still counts.
    private static let startBitSpace = 0.3
    /// A character this much of a bit or more late against the lattice is
    /// also timed from its own crossing, and the framing that reads cleaner
    /// by `retimeMargin` (mean soft value, 0…1) is kept: two stop bits, or a
    /// typist's pause shorter than half a bit.
    private static let retimeLate = 0.25
    private static let retimeMargin = 0.15
    /// Once open, the squelch holds through a window of one steady tone for
    /// at most this long (seconds), then shuts. A typist's pause is mark,
    /// and the bench's hand-typed pauses are at most 0.3 s; the flutter
    /// setting's whole window is 0.22 s, so a 0.3 s pause fills it with one
    /// tone. One second covers every pause the bench sends with margin, and
    /// shuts the squelch on a carrier or keyed CW left on the frequency after
    /// an over (measured 2026-12-09: shut 1.45–1.84 s after the tone began,
    /// the bound plus the window the over takes to leave).
    static let oneToneHoldSeconds = 1.0
    /// A character's own tones, beside the decision: the start bit's mark is
    /// no more than this times its space, and the stop bit's space no more
    /// than this times its mark. A carrier on the mark tone after an over
    /// makes a "start bit" that is all mark.
    private static let toneRatio = 2.0
    /// A character framed on its own (out of step), or in step after one that
    /// printed nothing, also needs its start bit's space and its stop bit's
    /// mark at least this far (of the held signal level) above the noise
    /// floor: CW keyed on either tone after an over has key-up gaps of
    /// silence that the decision reads as a start or stop bit. Not asked of
    /// characters running in step — measured 2026-12-09, asking it of every
    /// character lost 13–24 characters a cell on the moderate and poor paths.
    private static let toneFloor = 0.05
    /// A character framed on its start bit at this confidence or better,
    /// whose tones pass against the window's own level but not the held
    /// level, prints and releases the hold: a weak station answering a
    /// strong one with one lead idle, or only its CR LF.
    private static let releaseConfidence = 0.3
    /// Characters further apart than this (seconds) start a new over: the
    /// stop length is learnt afresh.
    private static let newOverSeconds = 1.0
    /// Votes a stop length needs, running, to become the period.
    private static let stopVotes = 2
    private var lostRun = 0
    private var oneToneSince: Double?
    private var voteClass = 0.0
    private var votes = 0

    // MARK: State

    private var heldRise = 0.0
    private var heldRiseAt = 0.0

    private let history: UnsafeMutablePointer<Float>   // doubled ring
    private var historyWrite = 0
    private var inputCount: Int64 = 0
    private var internalCount: Int64 = 0
    private var inputPower = 0.0

    private var offset = 0.0
    private var markRotation = (re: 1.0, im: 0.0)
    private var spaceRotation = (re: 1.0, im: 0.0)
    private var markPhasor = (re: 1.0, im: 0.0)       // tone + offset
    private var spacePhasor = (re: 1.0, im: 0.0)
    private var nominalMarkPhasor = (re: 1.0, im: 0.0)    // tone alone, for the bank
    private var nominalSpacePhasor = (re: 1.0, im: 0.0)

    // The rectangle: 264 mixed samples per component (mark re, mark im, space
    // re, space im) and their running sums.
    private let box: UnsafeMutablePointer<Double>
    private var boxWrite = 0
    private var boxSum = (markRe: 0.0, markIm: 0.0, spaceRe: 0.0, spaceIm: 0.0)

    // 8-sample sums: the offset pair (for the raised cosine) and the nominal
    // pair (for the bank).
    private var blockFill = 0
    private var blockCount: Int64 = 0
    private var sumMark = (re: 0.0, im: 0.0), sumSpace = (re: 0.0, im: 0.0)
    private var sumNominalMark = (re: 0.0, im: 0.0), sumNominalSpace = (re: 0.0, im: 0.0)

    private var gridPhasor: [(re: Double, im: Double)] = []
    private var gridMark: [(re: Double, im: Double)] = []
    private var gridSpace: [(re: Double, im: Double)] = []
    private var gridMarkEnergy: [Double] = []
    private var gridSpaceEnergy: [Double] = []
    private var gridScore: [Double] = []

    private var rcMarkRe: [Double] = []       // doubled delay lines
    private var rcMarkIm: [Double] = []
    private var rcSpaceRe: [Double] = []
    private var rcSpaceIm: [Double] = []
    private var rcWrite = 0

    // Per block, rings of `capacity`.
    private var zMark: [Double] = []          // re, im interleaved
    private var zSpace: [Double] = []
    private var magMark: [Double] = []
    private var magSpace: [Double] = []
    private var offsetAt: [Double] = []
    private var decision: [Double] = []
    private var linear: [Double] = []
    private var scale: [Double] = []

    private var sums = WindowSums()

    private var squelchOpen = false
    private var baudot = Baudot.Decoder()

    private var huntCursor: Int64 = 0
    private var armed = false
    private var pendingCrossing: Double?
    private var lastStart: Double?
    private var period = 0.0

    private var output: [RTTYCharacter] = []

    /// `sampleRate` is the input's; a rate below 4 kHz or not finite is taken
    /// as 12 kHz (and `sampleRate` then says so) rather than trapping.
    init(sampleRate: Double, tones: RTTYTones = .lowerSideband,
         settings: RTTYReceiverSettings = .standard) {
        let rate = sampleRate.isFinite && sampleRate >= 4000 ? sampleRate : Self.internalRate
        self.sampleRate = rate
        self.tones = tones
        self.settings = settings
        step = rate / Self.internalRate

        // Anti-alias: pass to 3 kHz, gone by 9 kHz, so nothing folds onto the
        // tones at 12 kHz. Blackman-windowed sinc, cut at 6 kHz.
        let fir: [Float]
        if rate > Self.internalRate {
            let cutoff = 6000 / rate
            var n = Int((5.5 * rate / 6000).rounded(.up))
            if n % 2 == 0 { n += 1 }
            let m = Double(n - 1) / 2
            var h = (0..<n).map { i -> Double in
                let x = Double(i) - m
                let sinc = x == 0 ? 2 * cutoff : sin(2 * Double.pi * cutoff * x) / (Double.pi * x)
                let w = 0.42 - 0.5 * cos(2 * Double.pi * Double(i) / Double(n - 1))
                    + 0.08 * cos(4 * Double.pi * Double(i) / Double(n - 1))
                return sinc * w
            }
            let total = h.reduce(0, +)
            h = h.map { $0 / total }
            fir = h.map { Float($0) }
            inputDelay = m / rate
        } else {
            fir = [1]
            inputDelay = 0
        }
        tapCount = fir.count
        taps = .allocate(capacity: fir.count)
        taps.initialize(from: fir, count: fir.count)
        historyLength = fir.count + 4
        history = .allocate(capacity: 2 * historyLength)
        history.initialize(repeating: 0, count: 2 * historyLength)

        let bit = Self.blockRate / RTTYTiming.baud
        self.bit = bit
        let boxSamples = Int((Self.internalRate / RTTYTiming.baud).rounded())
        self.boxSamples = boxSamples
        box = .allocate(capacity: 4 * boxSamples)
        box.initialize(repeating: 0, count: 4 * boxSamples)
        switch settings.filter {
        case .matched:
            rcTaps = []
            // Read at block s (sample 8s + 7), the rectangle spans the 264
            // samples ending there: a bit is whole in it when it ends there.
            edgeLag = Double(boxSamples - Self.blockLength)
        case .raisedCosine(let rolloff):
            let beta = max(0, min(1, rolloff.isFinite ? rolloff : 1))
            let half = Int((2 * bit).rounded())
            var h = (0...(2 * half)).map { k -> Double in
                let x = Double(k - half) / bit
                let sinc = x == 0 ? 1 : sin(Double.pi * x) / (Double.pi * x)
                let d = 1 - (2 * beta * x) * (2 * beta * x)
                if abs(d) < 1e-9 { return Double.pi / 4 * (sin(Double.pi / (2 * beta)) / (Double.pi / (2 * beta))) }
                return sinc * cos(Double.pi * beta * x) / d
            }
            let total = h.reduce(0, +)
            h = h.map { $0 / total }
            rcTaps = h
            // Centred `half` blocks back, on 8-sample sums centred 3.5 into
            // their block: a bit peaks when its middle is there.
            edgeLag = Double(Self.blockLength * half) - 3.5 + Double(Self.blockLength) * bit / 2
        }

        func blocks(_ bits: Double, _ fallback: Double) -> Int {
            Int((max(0, min(40, bits.isFinite ? bits : fallback)) * bit).rounded())
        }
        let ahead = blocks(settings.envelopeLookAheadBits, 12)
        lookAhead = ahead
        window = ahead + blocks(settings.envelopeLookBehindBits, 24) + 1
        var c = 64
        riseHoldBlocks = Self.riseHoldSeconds * Self.blockRate
        while c < window + Int(12 * bit) + 64 { c <<= 1 }
        capacity = c
        mask = c - 1

        nominalMark = Self.rotation(hz: tones.mark, rate: Self.internalRate)
        nominalSpace = Self.rotation(hz: tones.space, rate: Self.internalRate)
        let range = max(0, min(200, settings.trackingRangeHz.isFinite ? settings.trackingRangeHz : 60))
        self.range = range
        let steps = Int((range / Self.gridStep).rounded(.down))
        let grid = (-steps...steps).map { Double($0) * Self.gridStep }
        self.grid = grid
        gridRotation = grid.map { Self.rotation(hz: $0, rate: Self.blockRate) }
        func unit(_ x: Double, _ fallback: Double) -> Double { x.isFinite ? max(0, min(1, x)) : fallback }
        timingGain = unit(settings.characterTimingGain, 0.25)
        trackingGain = unit(settings.trackingGain, 0.3)
        characterLevel = unit(settings.characterLevel, 0.3)
        reset()
    }

    deinit {
        taps.deallocate()
        history.deallocate()
        box.deallocate()
    }

    /// One sample's turn of a phasor running at −`hz`.
    private static func rotation(hz: Double, rate: Double) -> (re: Double, im: Double) {
        (cos(-2 * Double.pi * hz / rate), sin(-2 * Double.pi * hz / rate))
    }

    /// The tuning error being followed, in Hz: positive when the signal is
    /// higher in the audio than the receiver's tones.
    var offsetHz: Double { offset }

    var isSquelchOpen: Bool { squelchOpen }

    func reset() {
        history.update(repeating: 0, count: 2 * historyLength)
        historyWrite = 0
        inputCount = 0
        internalCount = 0
        inputPower = 0
        setOffset(0)
        markPhasor = (1, 0); spacePhasor = (1, 0)
        nominalMarkPhasor = (1, 0); nominalSpacePhasor = (1, 0)
        box.update(repeating: 0, count: 4 * boxSamples)
        boxWrite = 0
        boxSum = (0, 0, 0, 0)
        blockFill = 0
        blockCount = 0
        sumMark = (0, 0); sumSpace = (0, 0); sumNominalMark = (0, 0); sumNominalSpace = (0, 0)
        gridPhasor = grid.map { _ in (1, 0) }
        gridMark = grid.map { _ in (0, 0) }
        gridSpace = grid.map { _ in (0, 0) }
        gridMarkEnergy = grid.map { _ in 0 }
        gridSpaceEnergy = grid.map { _ in 0 }
        gridScore = grid.map { _ in 0 }
        rcMarkRe = [Double](repeating: 0, count: 2 * rcTaps.count)
        rcMarkIm = rcMarkRe; rcSpaceRe = rcMarkRe; rcSpaceIm = rcMarkRe
        rcWrite = 0
        zMark = [Double](repeating: 0, count: 2 * capacity)
        zSpace = zMark
        magMark = [Double](repeating: 0, count: capacity)
        magSpace = magMark; offsetAt = magMark; decision = magMark; linear = magMark; scale = magMark
        sums = WindowSums()
        squelchOpen = false
        baudot = Baudot.Decoder()
        huntCursor = 0
        armed = false
        pendingCrossing = nil
        lastStart = nil
        heldRise = 0
        heldRiseAt = 0
        oneToneSince = nil
        lostRun = 0
        resetPeriod()
        output = []
    }

    /// Back to the nominal 1.5 stop bits, for a new station.
    private func resetPeriod() {
        period = RTTYTiming.bitsPerCharacter * bit
        voteClass = 0
        votes = 0
    }

    func process(_ samples: [Float]) -> [RTTYCharacter] {
        samples.withUnsafeBufferPointer { buffer in
            for x in buffer { input(x.isFinite ? max(-1000, min(1000, x)) : 0) }
        }
        guard !output.isEmpty else { return [] }
        let printed = output
        output.removeAll(keepingCapacity: true)
        return printed
    }

    // MARK: 1. Resample to 12 kHz

    private func input(_ x: Float) {
        history[historyWrite] = x
        history[historyWrite + historyLength] = x
        historyWrite += 1
        if historyWrite == historyLength { historyWrite = 0 }
        let newest = inputCount
        inputCount += 1
        while true {
            let position = Double(internalCount) * step
            let i = Int64(position.rounded(.down))
            let f = position - Double(i)
            let y: Float
            if f == 0 {
                guard i <= newest else { return }
                y = filtered(at: i, newest: newest)
            } else {
                guard i + 1 <= newest else { return }
                y = Float(1 - f) * filtered(at: i, newest: newest) + Float(f) * filtered(at: i + 1, newest: newest)
            }
            internalCount += 1
            mix(Double(y))
        }
    }

    /// The anti-alias filter's output at input sample `k` (one of the last two).
    private func filtered(at k: Int64, newest n: Int64) -> Float {
        if tapCount == 1 { return history[historyWrite + Int(k - n) + historyLength - 1] }
        var result: Float = 0
        vDSP_dotpr(history + (historyWrite + Int(k - n) + historyLength - tapCount), 1,
                   taps, 1, &result, vDSP_Length(tapCount))
        return result
    }

    // MARK: Mix to baseband, the rectangle, blocks of 8

    private func mix(_ y: Double) {
        inputPower += (y * y - inputPower) / 6000
        let mr = y * markPhasor.re, mi = y * markPhasor.im
        let sr = y * spacePhasor.re, si = y * spacePhasor.im
        markPhasor = Self.rotate(markPhasor, markRotation)
        spacePhasor = Self.rotate(spacePhasor, spaceRotation)

        let n = boxSamples, w = boxWrite
        boxSum.markRe += mr - box[w]; box[w] = mr
        boxSum.markIm += mi - box[n + w]; box[n + w] = mi
        boxSum.spaceRe += sr - box[2 * n + w]; box[2 * n + w] = sr
        boxSum.spaceIm += si - box[3 * n + w]; box[3 * n + w] = si
        boxWrite = w + 1 == n ? 0 : w + 1

        if !rcTaps.isEmpty {
            sumMark.re += mr; sumMark.im += mi; sumSpace.re += sr; sumSpace.im += si
        }
        if !squelchOpen {
            sumNominalMark.re += y * nominalMarkPhasor.re; sumNominalMark.im += y * nominalMarkPhasor.im
            sumNominalSpace.re += y * nominalSpacePhasor.re; sumNominalSpace.im += y * nominalSpacePhasor.im
        }
        nominalMarkPhasor = Self.rotate(nominalMarkPhasor, nominalMark)
        nominalSpacePhasor = Self.rotate(nominalSpacePhasor, nominalSpace)

        blockFill += 1
        guard blockFill == Self.blockLength else { return }
        blockFill = 0
        markPhasor = Self.normalised(markPhasor)
        spacePhasor = Self.normalised(spacePhasor)
        nominalMarkPhasor = Self.normalised(nominalMarkPhasor)
        nominalSpacePhasor = Self.normalised(nominalSpacePhasor)
        if internalCount & 0xFFFF == 0 { resumBox() }
        block()
    }

    /// The running sums again from the samples, so rounding never builds up.
    private func resumBox() {
        let n = boxSamples
        boxSum = (0, 0, 0, 0)
        for k in 0..<n {
            boxSum.markRe += box[k]; boxSum.markIm += box[n + k]
            boxSum.spaceRe += box[2 * n + k]; boxSum.spaceIm += box[3 * n + k]
        }
    }

    private static func rotate(_ a: (re: Double, im: Double), _ b: (re: Double, im: Double)) -> (re: Double, im: Double) {
        (a.re * b.re - a.im * b.im, a.re * b.im + a.im * b.re)
    }

    private static func normalised(_ a: (re: Double, im: Double)) -> (re: Double, im: Double) {
        let r = (a.re * a.re + a.im * a.im).squareRoot()
        return r > 0 ? (a.re / r, a.im / r) : (1, 0)
    }

    private func setOffset(_ hz: Double) {
        offset = max(-range, min(range, hz))
        markRotation = Self.rotation(hz: tones.mark + offset, rate: Self.internalRate)
        spaceRotation = Self.rotation(hz: tones.space + offset, rate: Self.internalRate)
    }

    // MARK: Per block (1500 Hz)

    private func block() {
        let b = blockCount
        blockCount += 1

        if !squelchOpen { listen() }

        let fm: (re: Double, im: Double), fs: (re: Double, im: Double)
        if rcTaps.isEmpty {
            let n = Double(boxSamples)
            fm = (boxSum.markRe / n, boxSum.markIm / n)
            fs = (boxSum.spaceRe / n, boxSum.spaceIm / n)
        } else {
            (fm, fs) = raisedCosine()
        }

        let r = Int(b & Int64(mask))
        zMark[2 * r] = fm.re; zMark[2 * r + 1] = fm.im
        zSpace[2 * r] = fs.re; zSpace[2 * r + 1] = fs.im
        magMark[r] = (fm.re * fm.re + fm.im * fm.im).squareRoot()
        magSpace[r] = (fs.re * fs.re + fs.im * fs.im).squareRoot()
        offsetAt[r] = offset

        sums.add(magMark[r], magSpace[r])
        let leaving = b - Int64(window)
        if leaving >= 0 {
            let l = Int(leaving & Int64(mask))
            sums.remove(magMark[l], magSpace[l])
        }
        if b & 4095 == 4095 { recomputeSums(through: b) }

        if b >= Int64(lookAhead) { decide(at: b - Int64(lookAhead)) }
        if !squelchOpen && b & 15 == 0 { acquire() }
    }

    /// The acquisition bank, fed while the squelch is shut: each nominal pair
    /// shifted by its grid offset, a one-pole low-pass of about 25 Hz, and its
    /// energy over about 0.1 s.
    private func listen() {
        let k = Double(Self.blockLength)
        let mark = (re: sumNominalMark.re / k, im: sumNominalMark.im / k)
        let space = (re: sumNominalSpace.re / k, im: sumNominalSpace.im / k)
        sumNominalMark = (0, 0); sumNominalSpace = (0, 0)
        let a = 0.1, e = 1.0 / 150
        for c in grid.indices {
            let p = gridPhasor[c]
            let zm = Self.rotate(mark, p), zs = Self.rotate(space, p)
            gridMark[c].re += a * (zm.re - gridMark[c].re); gridMark[c].im += a * (zm.im - gridMark[c].im)
            gridSpace[c].re += a * (zs.re - gridSpace[c].re); gridSpace[c].im += a * (zs.im - gridSpace[c].im)
            gridMarkEnergy[c] += e * (gridMark[c].re * gridMark[c].re + gridMark[c].im * gridMark[c].im - gridMarkEnergy[c])
            gridSpaceEnergy[c] += e * (gridSpace[c].re * gridSpace[c].re + gridSpace[c].im * gridSpace[c].im - gridSpaceEnergy[c])
            gridPhasor[c] = Self.normalised(Self.rotate(p, gridRotation[c]))
        }
    }

    private func raisedCosine() -> ((re: Double, im: Double), (re: Double, im: Double)) {
        let k = Double(Self.blockLength), n = rcTaps.count
        let values = (sumMark.re / k, sumMark.im / k, sumSpace.re / k, sumSpace.im / k)
        sumMark = (0, 0); sumSpace = (0, 0)
        rcMarkRe[rcWrite] = values.0; rcMarkRe[rcWrite + n] = values.0
        rcMarkIm[rcWrite] = values.1; rcMarkIm[rcWrite + n] = values.1
        rcSpaceRe[rcWrite] = values.2; rcSpaceRe[rcWrite + n] = values.2
        rcSpaceIm[rcWrite] = values.3; rcSpaceIm[rcWrite + n] = values.3
        rcWrite += 1
        if rcWrite == n { rcWrite = 0 }
        // Oldest first from rcWrite; the taps are symmetric.
        return ((Self.dot(rcMarkRe, from: rcWrite, rcTaps), Self.dot(rcMarkIm, from: rcWrite, rcTaps)),
                (Self.dot(rcSpaceRe, from: rcWrite, rcTaps), Self.dot(rcSpaceIm, from: rcWrite, rcTaps)))
    }

    private static func dot(_ line: [Double], from start: Int, _ taps: [Double]) -> Double {
        var result = 0.0
        line.withUnsafeBufferPointer { l in
            taps.withUnsafeBufferPointer { h in
                vDSP_dotprD(l.baseAddress! + start, 1, h.baseAddress!, 1, &result, vDSP_Length(h.count))
            }
        }
        return result
    }

    private func recomputeSums(through b: Int64) {
        sums = WindowSums()
        let first = max(0, b - Int64(window) + 1)
        for i in first...b {
            let r = Int(i & Int64(mask))
            sums.add(magMark[r], magSpace[r])
        }
    }

    // MARK: 2–3, 6. Envelopes, threshold correction, squelch

    private func decide(at t: Int64) {
        let r = Int(t & Int64(mask))
        let me = sums.markOn.mean, mf = sums.markOff.mean
        let se = sums.spaceOn.mean, sf = sums.spaceOff.mean
        let nf = (mf + sf) / 2
        var m = magMark[r], s = magSpace[r]
        linear[r] = m - s - 0.5 * (me - se)
        let v: Double, unit: Double
        switch settings.threshold {
        case .fixed:
            v = m - s
            unit = max(0, (me + se) / 2 - nf)
        case .linearATC:
            v = linear[r]
            unit = max(0, (me + se) / 2 - nf)
        case .optimalATC:
            let mc = max(me, nf), sc = max(se, nf)
            m = min(max(m, nf), mc)
            s = min(max(s, nf), sc)
            let dm = mc - nf, ds = sc - nf
            v = (m - nf) * dm - (s - nf) * ds - 0.5 * (dm * dm - ds * ds)
            unit = 0.5 * (dm * dm + ds * ds)
        }
        decision[r] = v
        scale[r] = unit

        let tonal = sums.markExcess + sums.spaceExcess
        let contrast = sums.total > 0 ? tonal / sums.total : 0
        let balance = tonal > 0 ? min(sums.markExcess, sums.spaceExcess) / tonal : 0
        let level = max(me, se)
        let inBand = inputPower > 0 && level * level >= Self.inBandFloor * inputPower
        let wasOpen = squelchOpen
        if squelchOpen {
            // Once open, a window of one steady tone holds it open — a
            // typist's pause is mark — but only for `oneToneHoldSeconds`: a
            // carrier or keyed CW left on the frequency shuts it.
            let markRise = sums.markOn.mean - sums.markOff.mean
            let spaceRise = sums.spaceOn.mean - sums.spaceOff.mean
            let oneTone = min(markRise, spaceRise) < 0.1 * max(markRise, spaceRise)
            if !oneTone { oneToneSince = nil } else if oneToneSince == nil { oneToneSince = Double(t) }
            let held = oneToneSince.map { Double(t) - $0 < Self.oneToneHoldSeconds * Self.blockRate } ?? true
            squelchOpen = inBand && contrast >= settings.squelchClose && held
        } else {
            squelchOpen = inBand && contrast >= settings.squelchOpen && balance >= 0.05
            oneToneSince = nil
        }
        // A closure ends the shift: whoever comes next starts in letters.
        // (The stop length is not reset here but on a new over — see
        // `newOverSeconds`: measured 2026-12-09, resetting it on every
        // closure, which a fade also makes, cost two-stop text 4 more errors
        // on the moderate path at +12 dB.)
        if wasOpen && !squelchOpen { baudot.reset() }

        frame(through: t)
    }

    // MARK: 4–5, 7. Characters, tuning, confidence

    private static func interpolate(_ ring: [Double], _ mask: Int, at x: Double) -> Double {
        guard x >= 0 else { return 0 }
        let i = Int64(x.rounded(.down))
        let f = x - Double(i)
        let a = ring[Int(i & Int64(mask))]
        guard f > 0 else { return a }
        return a * (1 - f) + ring[Int((i + 1) & Int64(mask))] * f
    }

    private func value(at x: Double) -> Double { Self.interpolate(decision, mask, at: x) }

    /// Where the unclipped, linearly corrected discriminator crosses zero
    /// (going `rising`) nearest to `expected`, within `reach`; nil if it
    /// does not. It crosses halfway between bits whatever the decision
    /// variable's clipping does to the tops of the bits.
    private func transition(near expected: Double, reach: Double, rising: Bool) -> Double? {
        let lo = Int64((expected - reach).rounded(.down)), hi = Int64((expected + reach).rounded(.up))
        guard lo >= 1 else { return nil }
        var best: Double?
        var previous = linear[Int(lo & Int64(mask))]
        for i in (lo + 1)...hi {
            let v = linear[Int(i & Int64(mask))]
            if rising ? (previous <= 0 && v > 0) : (previous > 0 && v <= 0) {
                let x = Double(i - 1) + previous / (previous - v)
                if best.map({ abs(x - expected) < abs($0 - expected) }) ?? true { best = x }
            }
            previous = v
        }
        return best
    }

    private func frame(through t: Int64) {
        while true {
            if let crossing = pendingCrossing {
                // Room for the timing to move the start up to about a bit
                // later and for the transition search past the stop.
                guard Double(t) >= crossing + 8 * bit + 2 else { return }
                pendingCrossing = nil
                character(after: crossing)
                continue
            }
            while huntCursor <= t {
                let v = decision[Int(huntCursor & Int64(mask))]
                if armed && v <= 0 {
                    let before = decision[Int((huntCursor - 1) & Int64(mask))]
                    let fraction = before - v > 0 ? before / (before - v) : 0
                    pendingCrossing = Double(huntCursor - 1) + fraction
                    armed = false
                    break
                }
                if v > 0 { armed = true }
                huntCursor += 1
            }
            if pendingCrossing == nil { return }
        }
    }

    /// Moves `start` to the mean of the character's transitions (the start
    /// edge included), each found within `reach` of where `start` puts it.
    private func refined(_ start: Double, reach: Double) -> Double {
        var bits = Bits()
        for j in 0...6 { bits[j] = value(at: start + Double(j) * bit) > 0 }
        var shift = 0.0, count = 0
        for j in 0...6 where j == 0 || bits[j] != bits[j - 1] {
            let expected = start + (Double(j) - 0.5) * bit
            if let x = transition(near: expected, reach: reach, rising: j > 0 && bits[j]) {
                shift += x - expected
                count += 1
            }
        }
        return count > 0 ? start + shift / Double(count) : start
    }

    private func character(after crossing: Double) {
        // Timing. Characters sent back to back come at a steady period: when
        // this start bit falls within half a bit of where the last character
        // says it should, the character is in step, its own transitions are
        // looked for close to that, and they move it only part of the way.
        // Otherwise it is timed from its crossing and its own transitions.
        var start = crossing + bit / 2
        var inStep = false
        let own = ownTiming(crossing)
        let previous = lastStart
        // A new over learns its stop length afresh (`learnStop`).
        if let last = previous, own - last > Self.newOverSeconds * Self.blockRate { resetPeriod() }
        if let last = lastStart, abs(start - (last + period)) <= bit / 2 {
            let predicted = last + period
            let error = max(-bit / 4, min(bit / 4, refined(predicted, reach: bit / 3) - predicted))
            start = predicted + timingGain * error
            period = max(7 * bit, min(9 * bit, period + 0.2 * timingGain * error))
            inStep = true
            if abs(crossing + bit / 2 - predicted) > Self.retimeLate * bit {
                // Late against the lattice — a second stop bit, or a short
                // pause — or early — one stop bit against a lattice of 1.5:
                // time it from its own crossing too, and keep that if it
                // reads clearly cleaner.
                if clarity(own) > clarity(start) + Self.retimeMargin { start = own }
            }
        } else {
            start = own
        }
        var (bits, code, confidence) = read(start)
        if inStep && (bits[0] || !bits[6]) {
            // The lattice framed no character here; if the character's own
            // crossing frames one, it is a character out of step (a pause
            // that moved it less than half a bit), not a lost one.
            let again = read(own)
            if !again.bits[0], again.bits[6] {
                start = own
                (bits, code, confidence) = again
                inStep = false
            }
        }
        armed = false
        guard !bits[0], bits[6] else {
            if inStep {
                // A character where one was due, its start or stop bit lost:
                // print nothing, but keep step rather than hunt inside it.
                huntCursor = Int64((start + 6 * bit).rounded(.down))
                lostRun += 1
                lastStart = start
            } else {
                // Not a character: hunt again just past this crossing.
                huntCursor = Int64(crossing.rounded(.down)) + 1
            }
            return
        }
        huntCursor = Int64((start + 6 * bit).rounded(.down))
        lastStart = start
        if let last = previous { learnStop((own - last) / bit) }
        // In step, a character prints if the tones are there. Out of step it
        // must also be framed on a real start bit, and not be noise: see
        // `unframedConfidence` and `startBitSpace`. A character in step after
        // one that printed nothing is held to the out-of-step tone floor
        // (`toneFloor`): a run of misframes in step with the first.
        let framedOnStart = confidence >= Self.unframedConfidence
            && soft(start - bit / 4) <= -Self.startBitSpace
            && soft(start + bit / 4) <= -Self.startBitSpace
        let trusted = inStep && lostRun == 0
        guard squelchOpen,
              tonesPresent(from: start, confidence: confidence, framedOnStart: framedOnStart, trusted: trusted),
              inStep || framedOnStart else {
            lostRun += 1
            return
        }
        lostRun = 0
        track(start: start, bits: bits)
        if let printed = baudot.decode(code) {
            let edge = start * Double(Self.blockLength) - edgeLag
            let time = max(0, edge / Self.internalRate - inputDelay)
            output.append(RTTYCharacter(character: printed, confidence: Float(confidence), time: time))
        }
    }

    /// The stop length, learnt per station: a spacing of 7, 7.5 or 8 bits
    /// between consecutive characters' own start bits (1, 1.5 or 2 stop
    /// bits), seen `stopVotes` times running and not the period's, becomes the
    /// period.
    private func learnStop(_ spacing: Double) {
        guard let c = [7.0, 7.5, 8.0].first(where: { abs(spacing - $0) <= 0.125 }) else { return }
        if abs(c * bit - period) < bit / 4 { votes = 0; return }
        if c == voteClass { votes += 1 } else { voteClass = c; votes = 1 }
        if votes >= Self.stopVotes { period = c * bit; votes = 0 }
    }

    /// A start bit's centre timed from its own crossing and transitions.
    private func ownTiming(_ crossing: Double) -> Double {
        var start = crossing + bit / 2
        for _ in 0..<2 {
            start = max(crossing, min(crossing + bit, refined(start, reach: bit / 2)))
        }
        return start
    }

    /// The seven bits read from a start bit centred at `start`: the bits
    /// (true is mark), the five-bit code, and the weakest bit's soft value.
    private func read(_ start: Double) -> (bits: Bits, code: UInt8, confidence: Double) {
        var bits = Bits()
        var code: UInt8 = 0
        var confidence = 1.0
        for j in 0...6 {
            let x = start + Double(j) * bit
            let v = value(at: x)
            bits[j] = v > 0
            let unit = scale[Int(Int64(x.rounded()) & Int64(mask))]
            confidence = min(confidence, unit > 0 ? min(1, abs(v) / unit) : 0)
            if (1...5).contains(j) && v > 0 { code |= 1 << UInt8(j - 1) }
        }
        return (bits, code, confidence)
    }

    /// The threshold-corrected decision at block `x` against its scale
    /// (mark positive).
    private func soft(_ x: Double) -> Double {
        let unit = scale[Int(Int64(x.rounded()) & Int64(mask))]
        return unit > 0 ? value(at: x) / unit : 0
    }


    /// Whether the tones were there through the character starting at
    /// `start`: over its whole start-to-stop span the louder channel's mean
    /// is at least `characterLevel` of the way from the noise floor up to the
    /// signal's level, and over its start bit at least half that. Noise
    /// framed as a character after an over ends, while the squelch is still
    /// open, fails the span; noise framed as a start bit just before an over
    /// begins fails the start bit. (Half, for one bit: a whole-level test on
    /// a single bit drops real characters in deep noise.)
    ///
    /// The signal's level is the envelope window's, or — when that is lower —
    /// the level the signal last had, fading with a time constant of
    /// `riseHoldSeconds`: a few tenths of a second after an over ends the
    /// window holds mostly noise, whose own "envelope" the noise would pass.
    /// Half a second is short beside the bench's fades (measured: no faded
    /// cell got worse by more than one character). It is also why a station
    /// answering right after a much stronger one can lose its first
    /// character: measured 2026-12-09, a 0 dB station 0.3 s or 1 s after one
    /// 20 or 30 dB stronger copies exactly (the sender's four lead idles
    /// cover the hold); 40 dB stronger and 0.3 s after, its first character
    /// is lost on every setting. A 0.25 s hold keeps that character but lets
    /// noise after a strong over print again ("V", "F" at 20–40 dB), so the
    /// hold stays at 0.5 s — and a character framed on its start bit with
    /// `releaseConfidence` that passes against the window's own level
    /// releases it (measured 2026-12-09: with one lead idle or only CR LF,
    /// 30 dB weaker and 0.3 s after, the first letter was lost on 17 of 48
    /// copies without the release, on none with it).
    ///
    /// The tones are also checked one at a time (`toneRatio`, and for a
    /// character not `trusted` — out of step, or after one that printed
    /// nothing — `toneFloor`): a carrier or keyed CW after an over.
    private func tonesPresent(from start: Double, confidence: Double, framedOnStart: Bool, trusted: Bool) -> Bool {
        let nf = (sums.markOff.mean + sums.spaceOff.mean) / 2
        let rise = max(0, (sums.markOn.mean + sums.spaceOn.mean) / 2 - nf)
        let elapsed = max(0, start - heldRiseAt)
        heldRise = max(rise, heldRise * exp(-elapsed / riseHoldBlocks))
        heldRiseAt = max(heldRiseAt, start)
        let startTones = toneMeans(from: start - bit / 4, to: start + bit / 4)
        let stopTones = toneMeans(from: start + 5.75 * bit, to: start + 6.25 * bit)
        func passes(_ reference: Double) -> Bool {
            let floor = nf + characterLevel / 2 * reference
            guard startTones.mark <= Self.toneRatio * startTones.space,
                  stopTones.space <= Self.toneRatio * stopTones.mark else { return false }
            if !trusted {
                let toneFloor = nf + Self.toneFloor * min(reference, rise)
                guard startTones.space >= toneFloor, stopTones.mark >= toneFloor else { return false }
            }
            return meanLevel(from: start, to: start + 6 * bit) >= nf + characterLevel * reference
                && meanLevel(from: start - bit / 2, to: start + bit / 2) >= floor
        }
        if passes(heldRise) { return true }
        if framedOnStart, confidence >= Self.releaseConfidence, rise >= nf, passes(rise) {
            heldRise = rise
            return true
        }
        return false
    }

    /// The mark and space channels' means from block `a` to `b`.
    private func toneMeans(from a: Double, to b: Double) -> (mark: Double, space: Double) {
        let first = Int64(a.rounded()), last = Int64(b.rounded())
        guard last >= first else { return (0, 0) }
        var mark = 0.0, space = 0.0
        for i in first...last {
            let r = Int(i & Int64(mask))
            mark += magMark[r]
            space += magSpace[r]
        }
        let n = Double(last - first + 1)
        return (mark / n, space / n)
    }

    /// How cleanly a character framed from `start` reads: the mean, over its
    /// seven bits, of each bit's soft value against the scale (0…1).
    private func clarity(_ start: Double) -> Double {
        var total = 0.0
        for j in 0...6 {
            let x = start + Double(j) * bit
            let unit = scale[Int(Int64(x.rounded()) & Int64(mask))]
            total += unit > 0 ? min(1, abs(value(at: x)) / unit) : 0
        }
        return total / 7
    }

    /// The louder channel's mean from block `a` to block `b`.
    private func meanLevel(from a: Double, to b: Double) -> Double {
        let first = Int64(a.rounded()), last = Int64(b.rounded())
        guard last >= first else { return 0 }
        var total = 0.0
        for i in first...last {
            let r = Int(i & Int64(mask))
            total += max(magMark[r], magSpace[r])
        }
        return total / Double(last - first + 1)
    }

    /// Tuning from a good character: the phase turned across each pair of
    /// adjacent bits on one tone, half a bit apart, in that tone's channel.
    private func track(start: Double, bits: Bits) {
        let d = Int64((bit / 2).rounded())
        var sum = (re: 0.0, im: 0.0)
        for j in 1...6 where bits[j] == bits[j - 1] {
            let n = Int64((start + Double(j) * bit).rounded())
            let z = bits[j] ? zMark : zSpace
            let a = Int(n & Int64(mask)), p = Int((n - d) & Int64(mask))
            // z[n] · conj(z[n − d])
            sum.re += z[2 * a] * z[2 * p] + z[2 * a + 1] * z[2 * p + 1]
            sum.im += z[2 * a + 1] * z[2 * p] - z[2 * a] * z[2 * p + 1]
        }
        guard sum.re != 0 || sum.im != 0 else { return }
        let error = atan2(sum.im, sum.re) * Self.blockRate / (2 * Double.pi * Double(d))
        let was = offsetAt[Int(Int64(start.rounded()) & Int64(mask))]
        setOffset(offset + trackingGain * (was + error - offset))
    }

    /// While the squelch is shut: move to the grid pair holding the most
    /// two-tone energy, refined between neighbours.
    private func acquire() {
        var best = -1, bestScore = 0.0
        for c in grid.indices {
            gridScore[c] = (gridMarkEnergy[c] * gridSpaceEnergy[c]).squareRoot()
            if gridScore[c] > bestScore { bestScore = gridScore[c]; best = c }
        }
        guard best >= 0, bestScore > 1e-18 else { return }
        var hz = grid[best]
        if best > 0, best < grid.count - 1 {
            let l = gridScore[best - 1], c = gridScore[best], r = gridScore[best + 1]
            let curvature = l - 2 * c + r
            if curvature < 0 { hz += max(-0.5, min(0.5, 0.5 * (l - r) / curvature)) * Self.gridStep }
        }
        setOffset(hz)
    }
}

/// A character's seven bit decisions, start bit first, without an allocation.
private struct Bits {
    private var mask: UInt8 = 0

    subscript(j: Int) -> Bool {
        get { mask & (1 << UInt8(j)) != 0 }
        set { if newValue { mask |= 1 << UInt8(j) } else { mask &= ~(1 << UInt8(j)) } }
    }
}

/// Running sums over the envelope window: each channel's mean where it is the
/// louder (its envelope) and where it is not (its noise floor), and how much
/// of the level is one tone over the other (the squelch's contrast).
private struct WindowSums {
    struct Mean {
        var sum = 0.0
        var count = 0
        var mean: Double { count > 0 ? sum / Double(count) : 0 }
    }

    var markOn = Mean(), markOff = Mean(), spaceOn = Mean(), spaceOff = Mean()
    var markExcess = 0.0, spaceExcess = 0.0, total = 0.0

    mutating func add(_ m: Double, _ s: Double) { apply(m, s, 1) }
    mutating func remove(_ m: Double, _ s: Double) { apply(m, s, -1) }

    private mutating func apply(_ m: Double, _ s: Double, _ sign: Int) {
        let w = Double(sign)
        if m > s {
            markOn.sum += w * m; markOn.count += sign
            spaceOff.sum += w * s; spaceOff.count += sign
            markExcess += w * (m - s)
        } else if s > m {
            spaceOn.sum += w * s; spaceOn.count += sign
            markOff.sum += w * m; markOff.count += sign
            spaceExcess += w * (s - m)
        } else {
            markOff.sum += w * m; markOff.count += sign
            spaceOff.sum += w * s; spaceOff.count += sign
        }
        total += w * (m + s)
    }
}
