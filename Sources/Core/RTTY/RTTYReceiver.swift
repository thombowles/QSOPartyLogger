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
///    on its own (a second stop bit, a typist's pause). The stop length (1,
///    1.5 or 2 bits) is learnt per station from the spacing of its start
///    bits.
/// 5. Tuning error: until a transmission's first character prints, a bank
///    of mark/space pairs every 10 Hz across the tracking range finds the
///    signal (not while the squelch is open on a station back from a fade);
///    from then on each good character's phase turn across same-tone bit
///    pairs corrects the offset.
/// 6. What prints. The squelch opens on contrast — how much of the two
///    channels' level is one tone or the other rather than both — needs both
///    tones in its window, and needs the tones to be a real part of the
///    input, so noise, a carrier or a tone elsewhere in the passband open
///    nothing. A character prints when it is framed on a start and a stop
///    bit, the squelch was open by its stop bit, both tones were being heard
///    where it began and are in it, and the transmission's carrier is in it
///    (`carrierLevel`). One that is not in step with the station being
///    copied must also stand on a start bit's edge: mark before it, space in
///    it, each at its tone's level.
/// 7. A transmission ends when neither tone has stood at its carrier's
///    level for a character and a half (`watch`, `endTransmission`), or has
///    been one tone for a second (a typist's pause is mark; a carrier or CW
///    is not a pause). From its end the squelch is shut and the envelope
///    window starts again, so nothing prints in the noise after it and a
///    weak station answering a strong one is decided on its own tones. The
///    next station starts in letters with 1.5 stop bits, unless it is the
///    same station back from a fade — on the same character clock.
/// 8. Each character's confidence is its weakest bit's soft value.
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
    private let carrierLevel: Double
    private let characterBlocks: Int      // one character at 1.5 stop bits
    private let halfCharacterBlocks: Int
    private let holdBlocks: Double
    private let frameWait: Double         // blocks from a crossing to its framing

    // The fitted constants of the path from "framed" to "printed" — these,
    // and the settings' `carrierLevel`. Each is one number with one meaning;
    // none undoes another.

    /// The squelch opens when the weaker tone holds at least this share of
    /// what the window has of one tone over the other. Idle characters —
    /// space for one bit in seven and a half — give 0.15, less in a fade;
    /// a carrier, or CW, and its keying's splatter give under 0.02.
    private static let toneBalance = 0.05
    /// One tone is heard beside the other when it stands at a tenth of it
    /// (20 dB) or more: over the last character's worth of audio (`watch`),
    /// and in a character's own bits. The number is a tone's own leakage
    /// into the other channel at a keying edge — 1/(π·170 Hz·22 ms) = 0.085
    /// of its level — rounded up: under that, a tone cannot be told from
    /// the other one's splatter, so a carrier or CW on one tone is one tone.
    private static let oneToneLevel = 0.1
    /// How long a transmission may go on as one tone (a typist's pause is
    /// steady mark) before the squelch shuts on it as a carrier, and how
    /// long a station's clock is remembered after its carrier falls
    /// (`onClock`), in seconds. A typist's pause on the bench is at most
    /// 0.3 s; a carrier or CW left on the frequency after an over shuts the
    /// squelch this long after its first character without a second tone.
    static let oneToneHoldSeconds = 1.0
    /// A character not in step with the station being copied must be framed
    /// on a start bit: the threshold-corrected decision a quarter bit
    /// either side of the start bit's centre is space by at least this much
    /// of its scale. A misframe among idles or inside a character has a
    /// "start bit" that is half mark (measured 2026-12-09: the stray "M"
    /// ahead of an over at 0 dB). The decision, not the raw tones, so a
    /// start bit whose space tone is deep in a selective fade still counts.
    private static let startBitSpace = 0.3
    /// A character this much of a bit or more off the lattice, either way,
    /// is also timed from its own crossing, and the framing that reads
    /// cleaner by `retimeMargin` (mean soft value, 0…1) is kept: one stop
    /// bit or two against a lattice of 1.5, or a typist's short pause.
    private static let retimeLate = 0.25
    private static let retimeMargin = 0.15
    /// How near (bits) two start bits must sit to a whole number of
    /// character periods to be on one clock: the spacings of 7, 7.5 and 8
    /// bits that tell the stop length (`learnStop`), and a character after
    /// a carrier fell against the station before it (`onClock`). An eighth
    /// is half the distance between two stop lengths' spacings, less the
    /// timing's own error.
    private static let clockTolerance = 0.125
    /// Votes a stop length needs, running, to become the period.
    private static let stopVotes = 2
    /// Characters of one transmission accepted out of step in a row (none
    /// in step between them) that say a hand is on the keys: none of its characters will be in step,
    /// and the tone levels at a start bit's edge are no longer asked of
    /// them. As many as a stop length needs. (Measured 2026-12-09, round 5:
    /// with 1, a machine's poor-path cells at −6 dB lose 2 characters; with
    /// 2, none moves.)
    private static let typistVotes = 2

    private var voteClass = 0.0
    private var votes = 0
    /// Characters accepted out of step in a row: back to 0 at a character
    /// accepted in step, at the first character of a transmission (after a
    /// fall, or with no level yet), and on a reset — not a running total.
    private var outOfStep = 0

    // MARK: State

    /// Per block, beside the rings below.
    private static let wasOpen: UInt8 = 1     // the squelch, when the block was decided
    private static let oneTone: UInt8 = 2     // no second tone in the character before it
    private var flags: [UInt8] = []
    /// The last character's worth of audio, newest block last: whether
    /// both tones are in it.
    private var recent = WindowSums()
    /// The oldest block still in the envelope window (`sums`).
    private var windowStart: Int64 = 0
    /// The level the transmission being heard was last copied at (its
    /// stronger tone's, in the last character accepted); nil when no
    /// transmission is. And the last block either channel reached its gate.
    private var level: Double?
    private var lastCarrier: Int64 = 0
    /// Where the one-tone stretch being heard began; nil when both tones
    /// are. And where the first such stretch since a character last
    /// printed began: what the squelch's hold is counted from.
    private var oneToneSince: Int64?
    private var heldSince: Int64?
    private var bothSince: Int64 = 0
    /// Whether the acquisition bank is running (set at each block's end).
    private var listening = true
    /// Where the last transmission's carrier fell (block), until the next
    /// character printed says whether it is the same station.
    private var fellAt: Double?
    /// The window's cut, waiting for the decisions to reach the end (`at`).
    private var cut: (at: Int64, to: Int64)?
    /// The last accepted character's start bit, timed on its own, and
    /// whether the character slot before this one was accepted.
    private var lastOwn: Double?
    private var lastAccepted = false
    /// What the station whose carrier fell had — shift, period, last start
    /// bit — from the first character after the fall, if that was off its
    /// clock, to the second; and whether that first character was LTRS or
    /// FIGS.
    private var fallen: (shift: Baudot.Decoder, period: Double, last: Double, shifted: Bool)?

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
        characterBlocks = Int((RTTYTiming.bitsPerCharacter * bit).rounded())
        halfCharacterBlocks = characterBlocks / 2
        holdBlocks = Self.oneToneHoldSeconds * Self.blockRate
        // A character is framed once its stop bit has been decided — and not
        // before the audio a character and a half past its start has been
        // looked at (`watch`), which a short look-ahead does not yet cover:
        // by then a carrier that fell before it has been found fallen. (Not
        // longer: the envelope window the character is judged in moves on.)
        frameWait = max(8 * bit + 2, Double(characterBlocks + halfCharacterBlocks) + 2 * bit - Double(ahead))
        var c = 64
        while c < max(window, Int(frameWait) + ahead) + Int(12 * bit) + 64 { c <<= 1 }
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
        carrierLevel = unit(settings.carrierLevel, 0.3)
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
        flags = [UInt8](repeating: 0, count: capacity)
        sums = WindowSums()
        recent = WindowSums()
        windowStart = 0
        squelchOpen = false
        baudot = Baudot.Decoder()
        huntCursor = 0
        armed = false
        pendingCrossing = nil
        lastStart = nil
        lastOwn = nil
        fallen = nil
        lastAccepted = false
        outOfStep = 0
        level = nil
        lastCarrier = 0
        oneToneSince = nil
        heldSince = nil
        bothSince = 0
        listening = true
        fellAt = nil
        cut = nil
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
        if listening {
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

        if listening { listen() }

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

        flags[r] = 0

        sums.add(magMark[r], magSpace[r])
        let leaving = b - Int64(window)
        if leaving >= windowStart {
            let l = Int(leaving & Int64(mask))
            sums.remove(magMark[l], magSpace[l])
            windowStart = leaving + 1
        }
        recent.add(magMark[r], magSpace[r])
        let past = b - Int64(characterBlocks)
        if past >= 0 {
            let l = Int(past & Int64(mask))
            recent.remove(magMark[l], magSpace[l])
        }
        if b & 4095 == 4095 { recomputeSums(through: b) }

        watch(at: b)
        if b >= Int64(lookAhead) { decide(at: b - Int64(lookAhead)) }
        // (Measured 2026-12-09: a strong station's onset opened the squelch
        // on the tuning the noise before it had left, and its first
        // character was lost with nothing to correct it. Not after a fall:
        // a station back from a fade is where it was.)
        listening = !squelchOpen || (level == nil && fellAt == nil)
        if listening && b & 15 == 0 { acquire() }
    }

    /// The acquisition bank, fed while the squelch is shut, and while it is
    /// open with no transmission being copied and none just fallen: each
    /// nominal pair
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
        for i in windowStart...b {
            let r = Int(i & Int64(mask))
            sums.add(magMark[r], magSpace[r])
        }
        recent = WindowSums()
        for i in max(0, b - Int64(characterBlocks) + 1)...b {
            let r = Int(i & Int64(mask))
            recent.add(magMark[r], magSpace[r])
        }
    }

    // MARK: 7. The transmission: its carrier, its tones, its end

    /// The envelope window's noise floor: the mean of each channel where it
    /// is not the louder, averaged over the two.
    private var floorLevel: Double { (sums.markOff.mean + sums.spaceOff.mean) / 2 }

    /// The level `share` of the way from the noise floor up to `level`.
    private func gate(_ share: Double, of level: Double) -> Double {
        let floor = floorLevel
        return floor + share * (level - floor)
    }

    /// What a channel must reach for a tone of `level` to be there:
    /// `carrierLevel` of the way up to it from the noise floor.
    private func carrierGate(_ level: Double) -> Double { gate(carrierLevel, of: level) }

    /// Looks at the newest block (ahead of the decisions by the look-ahead,
    /// so what it finds is known before the characters there are framed).
    ///
    /// Carrier: every character has a start bit and a stop bit, so a
    /// transmission shows each of its tones at full level at least once a
    /// character, whatever it is sending and whichever tone a fade has
    /// taken. When neither channel has reached the transmission's gate for
    /// a character and a half, its carrier has fallen (`endTransmission`):
    /// a fade that takes one character is ridden through in step, a longer
    /// one is an end until the station's clock says otherwise. (The
    /// framing waits as long, `frameWait`, so no character is framed
    /// before a fall in it is known.)
    ///
    /// Tones: when only one of them has been heard over the last character
    /// — the other under `oneToneLevel` of it — a one-tone stretch begins,
    /// from where that character began: a typist's pause, a carrier, CW. It
    /// lasts until both are heard again with the carrier there (the gaps in
    /// CW are not a second tone). Every block of it is marked, and no
    /// character that starts in it prints. The squelch's hold
    /// (`oneToneHoldSeconds`) is counted from the first stretch since a
    /// character last printed — CW's stretches, one after another, are one
    /// hold — and let go once both tones have been heard for a whole
    /// character after it.
    private func watch(at b: Int64) {
        guard b >= Int64(characterBlocks) else { return }
        if let level {
            let r = Int(b & Int64(mask))
            if max(magMark[r], magSpace[r]) >= carrierGate(level) {
                lastCarrier = b
            } else if b - lastCarrier >= Int64(characterBlocks + halfCharacterBlocks) {
                endTransmission(at: b)
            }
        } else {
            lastCarrier = b
        }

        let mark = recent.markOn.mean, space = recent.spaceOn.mean
        let both = min(mark, space) >= Self.oneToneLevel * max(mark, space)
        if oneToneSince == nil {
            if both {
                // Both tones for a whole character since: nothing is held.
                if heldSince != nil, max(mark, space) > 0, b - bothSince >= Int64(characterBlocks) { heldSince = nil }
                return
            }
            let since = b - Int64(characterBlocks)
            oneToneSince = since
            if heldSince == nil { heldSince = since }
            for i in since..<b { flags[Int(i & Int64(mask))] |= Self.oneTone }
        } else if both, b - lastCarrier < Int64(characterBlocks) {
            oneToneSince = nil
            bothSince = b
            return
        }
        flags[Int(b & Int64(mask))] |= Self.oneTone
    }

    /// The carrier fell. Where: a tone that stops leaves the filter over
    /// one bit, so the last block at the gate — `carrierLevel` of the way
    /// up — is that share of a bit short of the tone's last sample, and
    /// (edges being counted where they are half way) `0.5 − carrierLevel`
    /// bits past its edge.
    ///
    /// From there the receiver starts again. The envelope window forgets
    /// everything up to a bit and a half past the end (the filter's own
    /// length, and half a bit), so the next station's threshold is not set
    /// by this one's level — a weak station answering a strong one is
    /// decided on its own tones. The squelch is shut from the end: a
    /// character whose stop bit had not come by then does not print, nor
    /// anything framed in the noise after it. The shift and the stop length
    /// are kept until the next character shows whether it is the same
    /// station (`onClock`).
    private func endTransmission(at b: Int64) {
        let end = Double(lastCarrier) - (0.5 - carrierLevel) * bit
        // The decisions up to the end are still the old transmission's, and
        // made on its window: the window is cut, and the squelch shut, when
        // they reach the end. Those already past it are taken back.
        let at = Int64(end.rounded(.up))
        cut = (at: at, to: min(b, Int64((end + 1.5 * bit).rounded(.up))))
        let decided = b - Int64(lookAhead)
        if at < decided {
            for i in at..<decided { flags[Int(i & Int64(mask))] &= ~Self.wasOpen }
        }
        level = nil
        heldSince = oneToneSince
        fellAt = end
    }

    /// Drops everything before block `first` from the envelope window.
    private func forget(before first: Int64) {
        guard first > windowStart else { return }
        for i in windowStart..<first {
            let r = Int(i & Int64(mask))
            sums.remove(magMark[r], magSpace[r])
        }
        windowStart = first
    }

    // MARK: 2–3, 6–7. Envelopes, threshold correction, squelch

    private func decide(at t: Int64) {
        let r = Int(t & Int64(mask))
        if let ended = cut, t >= ended.at {
            forget(before: ended.to)
            cut = nil
            squelchOpen = false
        }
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
        let loudest = max(me, se)
        let inBand = inputPower > 0 && loudest * loudest >= Self.inBandFloor * inputPower
        if squelchOpen {
            // Once open it holds through one steady tone — a typist's pause
            // is mark — but only for `oneToneHoldSeconds`: a carrier or CW
            // left on the frequency shuts it, and ends the transmission.
            let held = heldSince.map { Double(t + Int64(lookAhead) - $0) < holdBlocks } ?? true
            squelchOpen = inBand && contrast >= settings.squelchClose && held
            if !held {
                level = nil
                fellAt = heldSince.map(Double.init)
                heldSince = oneToneSince
            }
        } else {
            // To open, both tones must be in the window.
            squelchOpen = inBand && contrast >= settings.squelchOpen
                && sums.hasBothTones(Self.toneBalance)
        }
        if squelchOpen { flags[r] |= Self.wasOpen }

        frame(through: t)
    }

    // MARK: 4–6, 8. Characters, tuning, confidence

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
                guard Double(t) >= crossing + frameWait else { return }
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
        // So is one that missed that slot — a character lost to noise, or to
        // a fade that took the carrier — but sits on the station's clock
        // (`onClock`). Otherwise it is timed from its crossing and its own
        // transitions.
        let afterFall = fellAt.map { crossing > $0 } ?? false
        var start = crossing + bit / 2
        var inStep = false
        let own = ownTiming(crossing)
        var predicted: Double?
        var next = false
        if let last = lastStart {
            if !afterFall, abs(start - (last + period)) <= bit / 2 {
                predicted = last + period
                next = true
            } else {
                predicted = onClock(own, from: last, period: period)
            }
        }
        if let predicted {
            let error = max(-bit / 4, min(bit / 4, refined(predicted, reach: bit / 3) - predicted))
            start = predicted + timingGain * error
            // (Only the next slot says anything about the period.)
            if next { period = max(7 * bit, min(9 * bit, period + 0.2 * timingGain * error)) }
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

        // What prints. A character framed on a start and a stop bit, with
        // the squelch open by its stop bit, both tones being heard where it
        // began (`watch`), and both tones in its own bits.
        let flag = flags[Int(Int64(start.rounded()) & Int64(mask))] & Self.oneTone
            | flags[Int(Int64((start + 6 * bit).rounded()) & Int64(mask))] & Self.wasOpen
        let tones = toneLevels(from: start, bits: bits)
        let carrier = max(tones.mark, tones.space)
        var accepted = !bits[0] && bits[6] && flag == Self.wasOpen
            && min(tones.mark, tones.space) >= Self.oneToneLevel * carrier
        // The carrier is in it: its stronger tone stands at the gate of the
        // level the transmission was last copied at — or, no level being
        // known, as far clear of the noise floor as that gate is of a
        // carrier's (the floor under `carrierLevel` of it).
        if accepted {
            if !afterFall, let level {
                accepted = carrier >= carrierGate(level)
            } else {
                accepted = carrierLevel * carrier >= floorLevel
            }
        }
        // The carrier fell in it: what there is of it after the fall is
        // that clear of the noise too, or it was cut short.
        if accepted, !afterFall, let fell = fellAt, start + 6 * bit > fell {
            let left = toneLevels(from: start, bits: bits, after: fell)
            accepted = carrierLevel * max(left.mark, left.space) >= floorLevel
        }
        // It is not in step with the station being copied: it stands on a
        // start bit's edge — space either side of the start bit's centre,
        // and the mark in the bit before it and the space in it each at the
        // gate of that tone's level (the character's own, or the window's
        // envelope if that is higher). The tone levels are not asked of a
        // station already heard typing by hand (`typistVotes`): every one
        // of its characters comes here, and its tones fade one at a time —
        // the mark before a start bit deep in a selective fade is still a
        // typist's pause.
        if accepted, !inStep || afterFall {
            accepted = soft(start - bit / 4) <= -Self.startBitSpace && soft(start + bit / 4) <= -Self.startBitSpace
            if accepted, afterFall || level == nil || outOfStep < Self.typistVotes {
                accepted = Self.interpolate(magMark, mask, at: start - bit) >= carrierGate(max(tones.mark, sums.markOn.mean))
                    && Self.interpolate(magSpace, mask, at: start) >= carrierGate(max(tones.space, sums.spaceOn.mean))
            }
        }
        // It is the first of a transmission: its start bit is not a data
        // bit of the character the carrier came up on.
        if accepted, afterFall || level == nil {
            accepted = !isInsideFirstCharacter(start, carrier: carrier, space: tones.space)
        }
        guard accepted else {
            lastAccepted = false
            if inStep, !afterFall, fallen == nil {
                // A character where one was due, lost: print nothing, but
                // keep step rather than hunt inside it. (Not in step with a
                // lone character off the clock of the station before it: one
                // character is not yet a clock.)
                huntCursor = Int64((start + 6 * bit).rounded(.down))
                lastStart = start
            } else {
                // Not a character: hunt again just past this crossing. It
                // sets no clock — a misframe just ahead of a station's first
                // start bit would otherwise put the lattice inside its
                // characters.
                huntCursor = Int64(crossing.rounded(.down)) + 1
            }
            return
        }
        outOfStep = afterFall || level == nil || inStep ? 0 : outOfStep + 1
        huntCursor = Int64((start + 6 * bit).rounded(.down))
        if afterFall {
            // The first character since the carrier fell. Off the old clock
            // it is another station: letters, and 1.5 stop bits — unless the
            // next one is back on that clock (below).
            if !inStep {
                let shifts = code == Baudot.letters || code == Baudot.figures
                fallen = lastStart.map { (baudot, period, $0, shifts) }
                baudot.reset()
                resetPeriod()
            }
            fellAt = nil
        } else if let was = fallen {
            // The second. On the fallen station's clock, the first was
            // framed in what a fade left of one of its characters, and this
            // is that station still: its stop length again, and its shift —
            // unless the first was itself LTRS or FIGS: a shift code heard
            // since the fall stands.
            fallen = nil
            if onClock(own, from: was.last, period: was.period) != nil {
                if !was.shifted { baudot = was.shift }
                period = was.period
                votes = 0
            }
        } else if lastAccepted, let last = lastOwn {
            learnStop((own - last) / bit)
        }
        if fellAt == nil {
            // (A character of a transmission already found ended sets
            // nothing for the next one.)
            level = carrier
        }
        heldSince = oneToneSince
        lastStart = start
        lastOwn = own
        lastAccepted = true
        track(start: start, bits: bits)
        if let printed = baudot.decode(code) {
            let edge = start * Double(Self.blockLength) - edgeLag
            let time = max(0, edge / Self.internalRate - inputDelay)
            output.append(RTTYCharacter(character: printed, confidence: Float(confidence), time: time))
        }
    }

    /// Where the station's clock puts a start bit timed at `own` — if it is
    /// on that clock: a whole number of character periods from the
    /// station's last start bit at `last`, to `clockTolerance`, and within
    /// `oneToneHoldSeconds` of it. A station back from a fade is; another
    /// station is by chance one time in thirty (twice the tolerance in a
    /// period of 7.5 bits).
    private func onClock(_ own: Double, from last: Double, period: Double) -> Double? {
        guard own - last < holdBlocks else { return nil }
        let slot = last + ((own - last) / period).rounded() * period
        return slot > last && abs(own - slot) <= Self.clockTolerance * bit ? slot : nil
    }

    /// Whether the start bit at `start` is a data bit of a character that
    /// began where the carrier came up. A character's last fall from mark
    /// to space is five bits in and the next start bit at least seven, so
    /// a start bit less than six bits after the carrier came up, with
    /// space sent in between, is inside the character the carrier came up
    /// on: a station that starts without a lead, or comes back from a fade
    /// in mid-character. (A lead of mark alone is not.)
    private func isInsideFirstCharacter(_ start: Double, carrier: Double, space: Double) -> Bool {
        let edge = Int64((start - bit / 2).rounded())
        let there = gate(Self.oneToneLevel, of: carrier), spaceThere = carrierGate(space)
        var sawSpace = false
        var i = edge - Int64(bit)
        while i >= 0, i > edge - Int64(6 * bit) {
            let r = Int(i & Int64(mask))
            if max(magMark[r], magSpace[r]) < there { return sawSpace }
            if magSpace[r] >= spaceThere, magSpace[r] > magMark[r] { sawSpace = true }
            i -= 1
        }
        return false
    }

    /// Each tone's level in a character: its channel's mean over the bits
    /// that were decided as that tone (the start bit is always space, the
    /// stop bit always mark).
    private func toneLevels(from start: Double, bits: Bits, after: Double = -.infinity) -> (mark: Double, space: Double) {
        var mark = 0.0, space = 0.0, marks = 0.0, spaces = 0.0
        for j in 0...6 {
            let x = start + Double(j) * bit
            guard x > after else { continue }
            if bits[j] {
                mark += Self.interpolate(magMark, mask, at: x); marks += 1
            } else {
                space += Self.interpolate(magSpace, mask, at: x); spaces += 1
            }
        }
        return (marks > 0 ? mark / marks : 0, spaces > 0 ? space / spaces : 0)
    }

    /// The stop length, learnt per station: a spacing of 7, 7.5 or 8 bits
    /// between the start bits of two characters accepted one after the
    /// other, each timed on its own (1, 1.5 or 2 stop bits), seen
    /// `stopVotes` times running and not the period's, becomes the period.
    private func learnStop(_ spacing: Double) {
        guard let c = [7.0, 7.5, 8.0].first(where: { abs(spacing - $0) <= Self.clockTolerance }) else { return }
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

    /// Whether each tone holds at least `share` of the level that is one
    /// tone over the other. (Silence, where there is none, has no tone
    /// missing.)
    func hasBothTones(_ share: Double) -> Bool {
        let tonal = markExcess + spaceExcess
        // (The running sums' rounding is not a tone.)
        return tonal < 1e-9 || min(markExcess, spaceExcess) >= share * tonal
    }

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
