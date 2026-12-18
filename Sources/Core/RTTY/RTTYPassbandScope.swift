import Foundation

/// An RTTY signal found somewhere in the receive passband: two tones the
/// shift apart, each well above the passband's floor, with less between them.
struct RTTYPassbandSignal: Equatable, Sendable {
    /// Midway between its two tones, in audio Hz.
    var centreHz: Double
    /// Its weaker tone, in dB above the passband's floor.
    var strengthDB: Double

    /// How far the signal is from the receiver's tones, in audio Hz —
    /// positive when it is higher in the audio, as `RTTYReceiver.offsetHz`
    /// is, so the same retune puts it on the markers.
    func offsetHz(from tones: RTTYTones) -> Double {
        centreHz - (tones.mark + tones.space) / 2
    }
}

/// Which found signal a key asks for.
enum RTTYSignalStep: Equatable, Sendable {
    /// The one nearest the markers.
    case nearest
    /// The next one up the band from the markers, or down it.
    case up, down
}

extension RTTYPassbandSignal {
    /// A signal within this of the markers is the one already tuned: the
    /// next up or down is beyond it. Half the decoder's own reach.
    static let onMarkersHz = 30.0
    /// A click within this of a found signal means that signal: half the
    /// shift, so anywhere between its tones, or on either, takes it.
    static let clickReachHz = 85.0

    /// The signal `step` asks for, nil when there is none that way.
    /// `audioRunsUp` is whether higher in the audio is higher on the band
    /// (upper sideband) or lower (lower sideband).
    static func pick(_ step: RTTYSignalStep, from signals: [RTTYPassbandSignal], tones: RTTYTones,
                     audioRunsUp: Bool) -> RTTYPassbandSignal? {
        // Each signal's distance up the band from the markers.
        let placed = signals.map { (signal: $0, up: audioRunsUp ? $0.offsetHz(from: tones) : -$0.offsetHz(from: tones)) }
        switch step {
        case .nearest:
            return placed.min { abs($0.up) < abs($1.up) }?.signal
        case .up:
            return placed.filter { $0.up > onMarkersHz }.min { $0.up < $1.up }?.signal
        case .down:
            return placed.filter { $0.up < -onMarkersHz }.max { $0.up < $1.up }?.signal
        }
    }

    /// The found signal a click at `hz` in the audio means, nil when none is
    /// within `clickReachHz` of it.
    static func nearest(to hz: Double, in signals: [RTTYPassbandSignal]) -> RTTYPassbandSignal? {
        signals.filter { abs($0.centreHz - hz) <= clickReachHz }
            .min { abs($0.centreHz - hz) < abs($1.centreHz - hz) }
    }
}

/// The whole receive passband, for a radio that hands the app wide audio and
/// has no panadapter to tune by: an averaged spectrum of everything the radio
/// passes, and the RTTY signals in it (`signals`).
///
/// Pure: samples in, levels and signals out. Deterministic and independent of
/// how the samples are chunked. It decodes nothing and tunes nothing — the
/// receiver still listens only at its tones; this says where else to listen.
final class RTTYPassbandScope {
    /// How long the spectrum is averaged over: the mean of the frames of
    /// the last second, and of fewer until a second has been heard, so the
    /// first frame shows at once. An RTTY signal shows both tones inside a
    /// quarter of a second; the averaging is what keeps noise from looking
    /// like one. A plain mean, not a decay: a strong signal that stops is
    /// gone from the list a second later, however quiet the band under it.
    static let averagingSeconds = 1.0
    /// Both tones must stand this far above the passband's floor.
    static let minimumStrengthDB = 8.0
    /// Midway between the tones must be this far below the weaker of them —
    /// a broad hump of noise, or the passband's own shape, is not a signal.
    static let valleyDB = 6.0
    /// The two peaks may be this far from the shift apart.
    static let shiftToleranceHz = 25.0
    /// Each tone is looked for, and its level taken, within this of a bin.
    static let toneHalfWidthHz = 18.0
    /// At most this many signals, the strongest.
    static let signalLimit = 12

    let sampleRate: Double
    let passband: ClosedRange<Double>
    let shiftHz: Double

    private let size: Int
    private let hop: Int
    private let binHz: Double
    private let firstBin: Int
    private let lastBin: Int
    private let window: [Double]
    private let windowSum: Double
    private let reversed: [Int]
    private let twiddleRe: [Double]
    private let twiddleIm: [Double]

    private var buffer: [Float] = []
    /// The averaged power of bins `firstBin...lastBin` (a unit sine reads 1).
    private var power: [Double]
    /// The last `historyLimit` frames' power, oldest overwritten first.
    private var history: [[Double]] = []
    private var historyWrite = 0
    private let historyLimit: Int
    private var frames = 0
    private var re: [Double]
    private var im: [Double]

    /// `passband` is clamped to what the sample rate can carry.
    init(sampleRate: Double, passband: ClosedRange<Double>, shiftHz: Double) {
        let rate = sampleRate.isFinite && sampleRate >= 2000 ? sampleRate : 48_000
        self.sampleRate = rate
        self.shiftHz = shiftHz.isFinite && shiftHz > 0 ? shiftHz : 170
        // Bins of 8 Hz or finer: the smallest power of two that gives them.
        var n = 256
        while rate / Double(n) > 8 { n *= 2 }
        size = n
        hop = n / 2
        binHz = rate / Double(n)
        let low = max(binHz, min(passband.lowerBound, rate / 2 - 2 * binHz))
        let high = max(low + binHz, min(passband.upperBound, rate / 2 - binHz))
        self.passband = low...high
        firstBin = Int((low / binHz).rounded(.down))
        lastBin = min(n / 2 - 1, Int((high / binHz).rounded(.up)))
        var w = [Double](repeating: 0, count: n)
        var sum = 0.0
        for k in 0..<n {
            w[k] = 0.5 - 0.5 * cos(2 * Double.pi * Double(k) / Double(n))
            sum += w[k]
        }
        window = w
        windowSum = sum
        var bits = 0
        while (1 << bits) < n { bits += 1 }
        reversed = (0..<n).map { i in
            var r = 0
            for b in 0..<bits where i & (1 << b) != 0 { r |= 1 << (bits - 1 - b) }
            return r
        }
        twiddleRe = (0..<(n / 2)).map { cos(-2 * Double.pi * Double($0) / Double(n)) }
        twiddleIm = (0..<(n / 2)).map { sin(-2 * Double.pi * Double($0) / Double(n)) }
        power = [Double](repeating: 0, count: lastBin - firstBin + 1)
        historyLimit = max(1, Int((Self.averagingSeconds * rate / Double(n / 2)).rounded()))
        re = [Double](repeating: 0, count: n)
        im = [Double](repeating: 0, count: n)
        buffer.reserveCapacity(n * 2)
    }

    /// Forget everything heard: after a QSY the audio is another stretch of
    /// the band, and what was averaged is somewhere else in it.
    func reset() {
        buffer.removeAll(keepingCapacity: true)
        for i in power.indices { power[i] = 0 }
        history = []
        historyWrite = 0
        frames = 0
    }

    /// True once there is a spectrum to show.
    var hasSpectrum: Bool { frames > 0 }

    func process(_ samples: [Float]) {
        var position = 0
        while position < samples.count {
            let n = min(size - buffer.count, samples.count - position)
            for x in samples[position..<(position + n)] { buffer.append(x.isFinite ? x : 0) }
            position += n
            if buffer.count == size {
                frame()
                buffer.removeFirst(hop)
            }
        }
    }

    private func frame() {
        for k in 0..<size {
            re[reversed[k]] = Double(buffer[k]) * window[k]
            im[reversed[k]] = 0
        }
        var length = 2
        while length <= size {
            let half = length / 2
            let stride = size / length
            var start = 0
            while start < size {
                for j in 0..<half {
                    let wr = twiddleRe[j * stride], wi = twiddleIm[j * stride]
                    let a = start + j, b = a + half
                    let tr = re[b] * wr - im[b] * wi
                    let ti = re[b] * wi + im[b] * wr
                    re[b] = re[a] - tr
                    im[b] = im[a] - ti
                    re[a] += tr
                    im[a] += ti
                }
                start += length
            }
            length *= 2
        }
        frames += 1
        let scale = 2 / windowSum
        let latest = power.indices.map { i -> Double in
            let k = firstBin + i
            let amplitude = scale * (re[k] * re[k] + im[k] * im[k]).squareRoot()
            return amplitude * amplitude
        }
        if history.count < historyLimit {
            history.append(latest)
        } else {
            history[historyWrite] = latest
            historyWrite = historyWrite + 1 == historyLimit ? 0 : historyWrite + 1
        }
        // Summed afresh each frame: nothing drifts.
        for i in power.indices {
            var sum = 0.0
            for frame in history { sum += frame[i] }
            power[i] = sum / Double(history.count)
        }
    }

    // MARK: The display

    /// The width of one of `bins` columns across `passband`, in Hz.
    static func columnWidth(bins: Int, passband: ClosedRange<Double>) -> Double {
        (passband.upperBound - passband.lowerBound) / Double(max(1, bins))
    }

    /// Where `hz` falls across `passband`, 0 at its low edge and 1 at its
    /// high one, clamped.
    static func position(of hz: Double, in passband: ClosedRange<Double>) -> Double {
        let width = passband.upperBound - passband.lowerBound
        guard width > 0 else { return 0 }
        return max(0, min(1, (hz - passband.lowerBound) / width))
    }

    /// The audio frequency at `position` (0…1) across `passband`.
    static func hz(at position: Double, in passband: ClosedRange<Double>) -> Double {
        passband.lowerBound + max(0, min(1, position)) * (passband.upperBound - passband.lowerBound)
    }

    /// The passband as `bins` levels in dB, low audio first (a unit sine
    /// reads 0 dB): each column is the strongest bin inside it. Empty until
    /// there is a spectrum.
    func levels(bins: Int) -> [Float] {
        guard bins > 0, frames > 0 else { return [] }
        let width = Self.columnWidth(bins: bins, passband: passband)
        return (0..<bins).map { column in
            let low = passband.lowerBound + Double(column) * width
            let a = max(firstBin, min(lastBin, Int((low / binHz).rounded())))
            let b = max(a, min(lastBin, Int(((low + width) / binHz).rounded()) - 1))
            var peak = 0.0
            for k in a...b { peak = max(peak, power[k - firstBin]) }
            return Float(10 * log10(max(peak, 1e-16)))
        }
    }

    // MARK: The signals

    /// The RTTY signals in the passband, lowest in the audio first.
    func signals() -> [RTTYPassbandSignal] {
        let count = power.count
        let half = max(1, Int((Self.toneHalfWidthHz / binHz).rounded()))
        let apart = Int((shiftHz / binHz).rounded())
        guard frames > 0, apart > 2 * half, count > apart + 2 * half else { return [] }

        // Each bin's level is the mean over a tone's width around it.
        var prefix = [Double](repeating: 0, count: count + 1)
        for i in 0..<count { prefix[i + 1] = prefix[i] + power[i] }
        func mean(_ a: Int, _ b: Int) -> Double {
            let lo = max(0, a), hi = min(count - 1, b)
            return hi >= lo ? (prefix[hi + 1] - prefix[lo]) / Double(hi - lo + 1) : 0
        }
        let smooth = (0..<count).map { mean($0 - half, $0 + half) }
        let floor = max(smooth.sorted()[count / 2], 1e-16)
        let threshold = floor * pow(10, Self.minimumStrengthDB / 10)
        let valley = pow(10, -Self.valleyDB / 10)

        // A pair's score is its weaker tone; a signal is a pair that scores
        // above the threshold, with less between its tones, and better than
        // any pair within half the shift of it.
        var score = [Double](repeating: 0, count: count)
        for a in half..<(count - apart - half) {
            let pair = min(smooth[a], smooth[a + apart])
            guard pair >= threshold else { continue }
            let between = mean(a + apart / 2 - half, a + apart / 2 + half)
            if between <= pair * valley { score[a] = pair }
        }
        var found: [RTTYPassbandSignal] = []
        for a in 0..<count where score[a] > 0 {
            let lo = max(0, a - apart / 2), hi = min(count - 1, a + apart / 2)
            guard !(lo...hi).contains(where: { score[$0] > score[a] || (score[$0] == score[a] && $0 < a) }) else { continue }
            let lower = centroid(around: a, half: half), upper = centroid(around: a + apart, half: half)
            guard abs((upper - lower) - shiftHz) <= Self.shiftToleranceHz else { continue }
            found.append(RTTYPassbandSignal(centreHz: (lower + upper) / 2,
                                            strengthDB: 10 * log10(score[a] / floor)))
        }
        if found.count > Self.signalLimit {
            found = Array(found.sorted { $0.strengthDB > $1.strengthDB }.prefix(Self.signalLimit))
        }
        return found.sorted { $0.centreHz < $1.centreHz }
    }

    /// The power-weighted frequency of the bins within `half` of index `i`.
    private func centroid(around i: Int, half: Int) -> Double {
        var weight = 0.0, sum = 0.0
        for k in max(0, i - half)...min(power.count - 1, i + half) {
            weight += power[k]
            sum += power[k] * Double(firstBin + k) * binHz
        }
        return weight > 0 ? sum / weight : Double(firstBin + i) * binHz
    }
}
