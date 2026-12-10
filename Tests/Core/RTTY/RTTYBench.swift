import Accelerate
import Foundation
@testable import QSOPartyLogger

/// The noise bench: a known text, a channel, a score. Test support only.
///
/// SNR is signal power over noise power in a 3 kHz bandwidth. Noise is white
/// Gaussian from a seeded generator (SplitMix64 + Box–Muller), so every run
/// of the bench sees the same noise.
enum RTTYBench {
    /// Contest traffic: CQs, calls, 599s, states and serial numbers. Only
    /// characters the code can carry; no leading or trailing space.
    static let text: String = lines.joined(separator: " ")

    /// The bench text's lines, each one over as an operator would send it.
    static let lines: [String] = [
        "CQ RU KE5CW KE5CW TEST",
        "W1AW W1AW",
        "W1AW 599 CT KE5CW",
        "TU 599 TX TX",
        "TU KE5CW RU",
        "K0RF K0RF",
        "K0RF 599 0012 KE5CW",
        "599 0042 0042 TU",
        "CQ TEST KE5CW",
        "VE3EJ VE3EJ",
        "VE3EJ 599 ON ON",
        "TU 599 0103 GL",
        "N6TV/7 599 AZ AZ",
        "QRZ? KE5CW",
        "AA5AU 599 LA LA",
        "TNX 599 TX DE KE5CW",
        "K5ZD 599 MA MA",
        "PSE AGN NR?",
        "NR 0207 0207",
        "R TU 599 TX",
        "CQ RU KE5CW",
        "WB9Z 599 IL IL",
        "N1MM 599 0350 0350",
        "KE5CW TU QRZ",
        "W0YK 599 CA CA",
        "AGN? 599 CA",
        "W7AY 599 WA WA",
        "TU KE5CW TEST",
        "K3LR K3LR 599 PA",
        "DL1ABC 599 0088 0088",
        "TU 73 GL",
        "CQ CQ RU DE KE5CW KE5CW K",
        "VA7ST 599 BC BC",
        "KH6LC 599 PAC PAC",
        "KL7RA 599 AK",
        "TU DE KE5CW QRZ RU",
        "N4AF 599 NC NC",
        "599 TX TX KE5CW",
        "JA1ZLO 599 0015",
        "QSL TU",
        "K9CT 599 IL",
        "NR 0412 TX",
        "W5WMU 599 LA",
        "KE5CW 599 TX TU",
        "CQ TEST KE5CW KE5CW",
        "NO9E 599 KS KS",
        "KE5CW 599 0517 0517 TU",
        "W9RE 599 IN IN",
        "R TU QRZ? KE5CW",
        "OH2BH 599 0021 0021",
        "KC1XX 599 NH NH",
        "PSE NR AGN",
        "NR 0603 0603",
        "TU GL KE5CW RU",
        "W5KFT 599 TX TX",
        "K4BAI 599 GA",
        "AGN CALL?",
        "K4BAI K4BAI TU",
        "CQ RU KE5CW TEST",
        "VE7CC 599 BC",
        "N0AX 599 WA WA",
        "TNX FER QSO 73",
    ]

    // MARK: Other senders

    /// What another station's software, or a hand on a keyboard, sends:
    /// `text` framed as `RTTYSender` frames it (four idles, a line break
    /// first, a space after), but with `stopBits` stop bits, and — when
    /// `gapSeed` is given — a random extra stretch of mark, uniform in
    /// 0…`maxGap` seconds, after every character but the last (typing
    /// speed, seeded). Continuous phase, unit peak, like `RTTYSender`.
    /// `leadIdles` idles go first (the sender's four by default); with
    /// `framed` false the text goes as given — no line break before it, no
    /// space after — so with no idles it starts cold. `leadMark` seconds of
    /// steady mark go before everything (a transmitter keyed up before its
    /// first character), and `pauses` adds mark, in seconds, after the
    /// characters at those indexes (idles counted).
    static func clip(for text: String, sampleRate: Double, stopBits: Double,
                     gapSeed: UInt64? = nil, maxGap: Double = 0.3,
                     leadIdles: Int = RTTYSender.leadIdles, framed: Bool = true,
                     tones: RTTYTones = .lowerSideband,
                     leadMark: Double = 0, pauses: [Int: Double] = [:]) -> VoiceAudio {
        let codes = [UInt8](repeating: Baudot.letters, count: leadIdles)
            + Baudot.encode(framed ? RTTYSender.framed(text) : text)
        let bit = 1 / RTTYTiming.baud
        var state = gapSeed ?? 0
        func uniform() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / 9_007_199_254_740_992
        }
        // Every tone change, as (mark?, ends at, in seconds).
        var segments: [(mark: Bool, end: Double)] = []
        var t = leadMark
        if leadMark > 0 { segments.append((true, t)) }
        for (i, code) in codes.enumerated() {
            t += bit
            segments.append((false, t))
            for b in 0..<RTTYTiming.dataBits {
                t += bit
                segments.append(((code >> UInt8(b)) & 1 == 1, t))
            }
            t += stopBits * bit
            if gapSeed != nil && i < codes.count - 1 { t += uniform() * maxGap }
            t += pauses[i] ?? 0
            segments.append((true, t))
        }
        let count = Int((t * sampleRate).rounded())
        let markStep = 2 * Double.pi * tones.mark / sampleRate
        let spaceStep = 2 * Double.pi * tones.space / sampleRate
        var samples = [Float](repeating: 0, count: count)
        var phase = 0.0
        var k = 0
        for n in 0..<count {
            let time = Double(n) / sampleRate
            while k < segments.count - 1 && time >= segments[k].end { k += 1 }
            samples[n] = Float(sin(phase))
            phase += segments[k].mark ? markStep : spaceStep
            if phase >= 2 * Double.pi { phase -= 2 * Double.pi }
        }
        return VoiceAudio(sampleRate: sampleRate, samples: samples)
    }

    /// `s` with every run of whitespace (the line breaks and spaces the
    /// sender frames each over with) taken as one space, trimmed.
    static func words(_ s: String) -> String {
        s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    // MARK: Channel

    /// `a` plus white Gaussian noise at `snrDB` in 3 kHz. A silent clip is
    /// taken to carry the sender's unit sine (power ½), so noise added to
    /// silence is what a unit signal would get.
    /// `signalPower`, when given, is the power the SNR is stated against
    /// (a faded clip's mean power is its unfaded clip's).
    static func noise(_ a: VoiceAudio, snrDB: Double, seed: UInt64, signalPower: Double? = nil) -> VoiceAudio {
        let measured = power(of: a)
        let signal = signalPower ?? (measured > 0 ? measured : 0.5)
        // White noise of variance σ² has σ²/(fs/2) per Hz; 3 kHz of it is
        // the SNR's denominator.
        let variance = signal / pow(10, snrDB / 10) * (a.sampleRate / 2) / 3000
        let sigma = Float(variance.squareRoot())
        var g = Gaussian(seed: seed)
        var out = a.samples
        for i in out.indices { out[i] += sigma * g.next() }
        return VoiceAudio(sampleRate: a.sampleRate, samples: out)
    }

    static func power(of a: VoiceAudio) -> Double {
        a.samples.isEmpty ? 0 : a.samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(a.samples.count)
    }

    /// `seconds` of white Gaussian noise band-limited to 300–2700 Hz (a
    /// brick wall in the frequency domain): what a receiver's SSB filter
    /// passes with no signal in it. RMS 0.3.
    static func passbandNoise(seconds: Double, sampleRate: Double, seed: UInt64) -> VoiceAudio {
        let n = Int(seconds * sampleRate)
        var g = Gaussian(seed: seed)
        let white = (0..<n).map { _ in Double(g.next()) }
        var spectrum = Spectrum(white)
        let size = spectrum.size
        for k in 0..<size {
            let bin = k <= size / 2 ? k : size - k
            let f = Double(bin) * sampleRate / Double(size)
            if f < 300 || f > 2700 { spectrum.re[k] = 0; spectrum.im[k] = 0 }
        }
        let shaped = spectrum.inverse(count: n).re
        let rms = (shaped.reduce(0) { $0 + $1 * $1 } / Double(max(1, n))).squareRoot()
        let gain = rms > 0 ? 0.3 / rms : 0
        return VoiceAudio(sampleRate: sampleRate, samples: shaped.map { Float($0 * gain) })
    }

    // MARK: Fading (ITU-R F.520-2, docs/research/itu_r_f520_2.md)

    /// F.520-2 Annex 1 §2.2: two independently fading paths, equal mean
    /// attenuation, equal frequency spreads, no frequency shift.
    enum Path: CaseIterable, Sendable {
        case good, moderate, poor

        /// Differential time delay, seconds (F.520-2 §2.2.1–2.2.3).
        var delay: Double {
            switch self {
            case .good: 0.5e-3
            case .moderate: 1e-3
            case .poor: 2e-3
            }
        }

        /// Frequency spread, Hz (F.520-2 §2.2.1–2.2.3), taken as 2σ of the
        /// tap-gain's Gaussian Doppler spectrum (F.1487-0 §2).
        var spread: Double {
            switch self {
            case .good: 0.1
            case .moderate: 0.5
            case .poor: 1
            }
        }
    }

    /// `a` through a two-path Watterson channel: the analytic signal and a
    /// copy delayed by `path.delay`, each multiplied by its own complex
    /// Gaussian tap gain with a Gaussian Doppler spectrum of `path.spread`,
    /// summed, real part. Mean power is the input's. Seeded, deterministic.
    static func fade(_ a: VoiceAudio, path: Path, seed: UInt64) -> VoiceAudio {
        let n = a.samples.count
        guard n > 0 else { return a }
        let rate = a.sampleRate
        let delaySamples = path.delay * rate
        var spectrum = Spectrum(a.samples.map(Double.init), padding: Int(delaySamples.rounded(.up)) + 1)
        let size = spectrum.size
        // The analytic signal: positive frequencies doubled, negative ones gone.
        for k in 1..<size {
            if k < size / 2 { spectrum.re[k] *= 2; spectrum.im[k] *= 2 } else if k > size / 2 { spectrum.re[k] = 0; spectrum.im[k] = 0 }
        }
        let direct = spectrum.inverse(count: n)
        // The same, delayed: a phase ramp of −2πfτ on each positive frequency.
        for k in 1..<(size / 2) {
            let angle = -2 * Double.pi * Double(k) / Double(size) * delaySamples
            let c = cos(angle), s = sin(angle)
            let re = spectrum.re[k], im = spectrum.im[k]
            spectrum.re[k] = re * c - im * s
            spectrum.im[k] = re * s + im * c
        }
        let delayed = spectrum.inverse(count: n)

        let first = tapGain(count: n, rate: rate, sigma: path.spread / 2, seed: seed)
        let second = tapGain(count: n, rate: rate, sigma: path.spread / 2, seed: seed &+ 0x5EED_F520)
        let half = 0.5.squareRoot()
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let one = direct.re[i] * first.re[i] - direct.im[i] * first.im[i]
            let two = delayed.re[i] * second.re[i] - delayed.im[i] * second.im[i]
            out[i] = Float(half * (one + two))
        }
        return VoiceAudio(sampleRate: rate, samples: out)
    }

    /// `count` samples at `rate` of a zero-mean complex Gaussian process of
    /// unit mean power whose power spectrum is exp(−f²/2σ²): white noise at
    /// 50 Hz through a Gaussian FIR, then linear interpolation.
    static func tapGain(count: Int, rate: Double, sigma: Double, seed: UInt64) -> (re: [Double], im: [Double]) {
        let low = 50.0
        // h(t) = exp(−t²/2s²) has power response exp(−4π²s²f²) = exp(−f²/2σ²).
        let s = 1 / (2 * 2.0.squareRoot() * Double.pi * sigma)
        let half = Int((4 * s * low).rounded(.up))
        var h = (-half...half).map { k -> Double in
            let t = Double(k) / low
            return exp(-t * t / (2 * s * s))
        }
        let energy = h.reduce(0) { $0 + $1 * $1 }.squareRoot()
        h = h.map { $0 / energy }
        let lowCount = Int((Double(count) / rate * low).rounded(.up)) + 2
        var g = Gaussian(seed: seed)
        let unit = 0.5.squareRoot()   // re and im each carry half the power
        let wRe = (0..<(lowCount + 2 * half)).map { _ in Double(g.next()) * unit }
        let wIm = (0..<(lowCount + 2 * half)).map { _ in Double(g.next()) * unit }
        var lowRe = [Double](repeating: 0, count: lowCount), lowIm = lowRe
        vDSP_convD(wRe, 1, h, 1, &lowRe, 1, vDSP_Length(lowCount), vDSP_Length(h.count))
        vDSP_convD(wIm, 1, h, 1, &lowIm, 1, vDSP_Length(lowCount), vDSP_Length(h.count))
        var re = [Double](repeating: 0, count: count), im = re
        for i in 0..<count {
            let x = Double(i) / rate * low
            let j = Int(x), f = x - Double(j)
            re[i] = lowRe[j] * (1 - f) + lowRe[j + 1] * f
            im[i] = lowIm[j] * (1 - f) + lowIm[j + 1] * f
        }
        return (re, im)
    }

    /// `a` with the band within 70 Hz of `tone` turned down by `byDB` (a
    /// cosine taper out to 100 Hz), done in the frequency domain over the
    /// whole clip: one tone of a 170 Hz pair, steadily weaker.
    static func attenuate(_ a: VoiceAudio, tone: Double, byDB: Double) -> VoiceAudio {
        let n = a.samples.count
        guard n > 0 else { return a }
        var size = 16
        while size < n { size <<= 1 }
        guard let forward = vDSP_DFT_zop_CreateSetupD(nil, vDSP_Length(size), .FORWARD),
              let inverse = vDSP_DFT_zop_CreateSetupD(forward, vDSP_Length(size), .INVERSE) else { return a }
        defer { vDSP_DFT_DestroySetupD(forward); vDSP_DFT_DestroySetupD(inverse) }
        var re = [Double](repeating: 0, count: size)
        let im = [Double](repeating: 0, count: size)
        for i in 0..<n { re[i] = Double(a.samples[i]) }
        var fr = [Double](repeating: 0, count: size), fi = fr
        vDSP_DFT_ExecuteD(forward, re, im, &fr, &fi)
        let gain = pow(10, -byDB / 20)
        for k in 0..<size {
            let bin = k <= size / 2 ? k : size - k
            let d = abs(Double(bin) * a.sampleRate / Double(size) - tone)
            let weight: Double
            if d <= 70 { weight = 1 } else if d >= 100 { weight = 0 } else { weight = 0.5 * (1 + cos(Double.pi * (d - 70) / 30)) }
            let g = 1 + (gain - 1) * weight
            fr[k] *= g
            fi[k] *= g
        }
        var tr = re, ti = re
        vDSP_DFT_ExecuteD(inverse, fr, fi, &tr, &ti)
        let scale = 1 / Double(size)
        return VoiceAudio(sampleRate: a.sampleRate, samples: (0..<n).map { Float(tr[$0] * scale) })
    }

    // MARK: Score

    /// Edit distance (insertions, deletions, substitutions) from `sent` to
    /// `received`, over the number of characters sent. A slipped character
    /// costs one, not the rest of the line.
    static func errorRate(sent: String, received: String) -> Double {
        let a = Array(sent), b = Array(received)
        guard !a.isEmpty else { return b.isEmpty ? 0 : 1 }
        var previous = Array(0...b.count)
        var current = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            current[0] = i
            if !b.isEmpty {
                for j in 1...b.count {
                    let substitution = previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)
                    current[j] = min(substitution, previous[j] + 1, current[j - 1] + 1)
                }
            }
            swap(&previous, &current)
        }
        return Double(previous[b.count]) / Double(a.count)
    }

    /// The receiver's text for `a`, fed in 4096-sample chunks and followed by
    /// a second of silence to carry the last characters through; the line
    /// break and space the sender frames every message with are trimmed.
    static func decode(_ a: VoiceAudio, settings: RTTYReceiverSettings) -> String {
        let receiver = RTTYReceiver(sampleRate: a.sampleRate, settings: settings)
        return text(of: feed(receiver, a.samples, chunk: 4096)
                    + receiver.process([Float](repeating: 0, count: Int(a.sampleRate))))
    }

    /// The multi-receiver's merged text for `a`, fed the way `decode` feeds:
    /// every burst's final text, in order, joined.
    static func decodeMerged(_ a: VoiceAudio) -> String {
        let receiver = RTTYMultiReceiver(sampleRate: a.sampleRate)
        var bursts: [UUID: RTTYBurst] = [:]
        var order: [UUID] = []
        func take(_ changed: [RTTYBurst]) {
            for burst in changed {
                if bursts[burst.id] == nil { order.append(burst.id) }
                bursts[burst.id] = burst
            }
        }
        var start = 0
        while start < a.samples.count {
            let end = min(a.samples.count, start + 4096)
            take(receiver.process(Array(a.samples[start..<end])))
            start = end
        }
        take(receiver.process([Float](repeating: 0, count: Int(a.sampleRate))))
        return text(of: order.flatMap { bursts[$0]!.characters })
    }

    static func feed(_ receiver: RTTYReceiver, _ samples: [Float], chunk: Int) -> [RTTYCharacter] {
        var out: [RTTYCharacter] = []
        var start = 0
        while start < samples.count {
            let end = min(samples.count, start + chunk)
            out += receiver.process(Array(samples[start..<end]))
            start = end
        }
        return out
    }

    static func text(of characters: [RTTYCharacter]) -> String {
        String(characters.map(\.character)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Theory

    /// Character error rate of ideal non-coherent orthogonal FSK at `snrDB`
    /// in 3 kHz: Eb/N0 = SNR·3000/45.45, Pb = ½·exp(−Eb/2N0), and a character
    /// is wrong if any of its 7 bits (start, 5 data, stop) is.
    static func theoreticalCharacterErrorRate(snrDB: Double) -> Double {
        let ebN0 = pow(10, snrDB / 10) * 3000 / RTTYTiming.baud
        let pb = 0.5 * exp(-ebN0 / 2)
        return 1 - pow(1 - pb, 7)
    }
}

/// A whole clip's DFT, zero-padded to a power of two at least `padding`
/// samples longer than the clip.
struct Spectrum {
    var re: [Double]
    var im: [Double]
    let size: Int

    init(_ samples: [Double], padding: Int = 0) {
        var size = 16
        while size < samples.count + padding { size <<= 1 }
        self.size = size
        var input = [Double](repeating: 0, count: size)
        for i in samples.indices { input[i] = samples[i] }
        let zero = [Double](repeating: 0, count: size)
        re = zero; im = zero
        if let setup = vDSP_DFT_zop_CreateSetupD(nil, vDSP_Length(size), .FORWARD) {
            vDSP_DFT_ExecuteD(setup, input, zero, &re, &im)
            vDSP_DFT_DestroySetupD(setup)
        }
    }

    /// The inverse transform's first `count` samples, scaled.
    func inverse(count: Int) -> (re: [Double], im: [Double]) {
        var outRe = [Double](repeating: 0, count: size), outIm = outRe
        if let setup = vDSP_DFT_zop_CreateSetupD(nil, vDSP_Length(size), .INVERSE) {
            vDSP_DFT_ExecuteD(setup, re, im, &outRe, &outIm)
            vDSP_DFT_DestroySetupD(setup)
        }
        let scale = 1 / Double(size)
        return (outRe[0..<count].map { $0 * scale }, outIm[0..<count].map { $0 * scale })
    }
}

/// SplitMix64 feeding Box–Muller: deterministic unit Gaussian samples.
struct Gaussian {
    private var state: UInt64
    private var spare: Float?

    init(seed: UInt64) { state = seed }

    private mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform in (0, 1].
    private mutating func uniform() -> Double {
        (Double(nextUInt64() >> 11) + 1) / 9_007_199_254_740_992
    }

    mutating func next() -> Float {
        if let s = spare { spare = nil; return s }
        let r = (-2 * log(uniform())).squareRoot()
        let angle = 2 * Double.pi * uniform()
        spare = Float(r * sin(angle))
        return Float(r * cos(angle))
    }
}
