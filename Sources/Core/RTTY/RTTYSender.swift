import Foundation

/// Turns text into RTTY audio: a continuous-phase two-tone (FSK) signal at
/// unit peak. The app applies its own level later.
enum RTTYSender {
    /// Letters-shift characters sent before the text, so the receiver is in
    /// step and in letters shift when the first character arrives.
    static let leadIdles = 4

    /// What is actually sent for `text`: a carriage return and line feed first
    /// (so the text starts on a fresh line), a space after.
    static func framed(_ text: String) -> String { "\r\n" + text + " " }

    /// Whether `text` has anything to send: a character RTTY can carry other
    /// than a space or a line break. A message of nothing else keys nothing.
    static func hasSendableText(_ text: String) -> Bool {
        text.contains { $0 != " " && !$0.isNewline && Baudot.unsendable(in: String($0)).isEmpty }
    }

    /// The audio for `text`, or an empty clip if nothing in it is sendable
    /// or `sampleRate` is not a positive rate.
    ///
    /// Each bit is placed at its exact fractional sample time (a bit is not
    /// rounded to whole samples), and the tone phase runs on across bit
    /// boundaries, so the signal never steps.
    static func clip(for text: String, sampleRate: Double,
                     tones: RTTYTones = .lowerSideband) -> VoiceAudio {
        guard sampleRate > 0, sampleRate.isFinite, !Baudot.encode(text).isEmpty else {
            return VoiceAudio(sampleRate: sampleRate, samples: [])
        }
        let codes = [UInt8](repeating: Baudot.letters, count: leadIdles) + Baudot.encode(framed(text))
        let perCharacter = RTTYTiming.bitsPerCharacter
        let totalBits = Double(codes.count) * perCharacter
        let count = Int((totalBits / RTTYTiming.baud * sampleRate).rounded())
        let bitsPerSample = RTTYTiming.baud / sampleRate
        let twoPi = 2 * Double.pi
        let markStep = twoPi * tones.mark / sampleRate
        let spaceStep = twoPi * tones.space / sampleRate

        var samples = [Float](repeating: 0, count: count)
        var phase = 0.0
        for n in 0..<count {
            let position = Double(n) * bitsPerSample
            let index = min(codes.count - 1, Int(position / perCharacter))
            let offset = position - Double(index) * perCharacter
            let isMark: Bool
            if offset < 1 {
                isMark = false
            } else if offset < 1 + Double(RTTYTiming.dataBits) {
                let bit = min(RTTYTiming.dataBits - 1, Int(offset - 1))
                isMark = (codes[index] >> UInt8(bit)) & 1 == 1
            } else {
                isMark = true
            }
            samples[n] = Float(sin(phase))
            phase += isMark ? markStep : spaceStep
            if phase >= twoPi { phase -= twoPi }
        }
        return VoiceAudio(sampleRate: sampleRate, samples: samples)
    }
}
