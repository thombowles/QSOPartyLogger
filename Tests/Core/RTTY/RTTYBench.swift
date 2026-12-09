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
    static let text: String = [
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
    ].joined(separator: " ")

    // MARK: Channel

    /// `a` plus white Gaussian noise at `snrDB` in 3 kHz. A silent clip is
    /// taken to carry the sender's unit sine (power ½), so noise added to
    /// silence is what a unit signal would get.
    static func noise(_ a: VoiceAudio, snrDB: Double, seed: UInt64) -> VoiceAudio {
        let power = a.samples.isEmpty ? 0 : a.samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(a.samples.count)
        let signal = power > 0 ? power : 0.5
        // White noise of variance σ² has σ²/(fs/2) per Hz; 3 kHz of it is
        // the SNR's denominator.
        let variance = signal / pow(10, snrDB / 10) * (a.sampleRate / 2) / 3000
        let sigma = Float(variance.squareRoot())
        var g = Gaussian(seed: seed)
        var out = a.samples
        for i in out.indices { out[i] += sigma * g.next() }
        return VoiceAudio(sampleRate: a.sampleRate, samples: out)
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
