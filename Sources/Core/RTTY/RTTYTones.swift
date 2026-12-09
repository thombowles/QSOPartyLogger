import Foundation

/// The two audio tones of an RTTY signal, in Hz as heard in the receiver.
///
/// Mark is the idle and stop tone and a data bit of 1; space is the start bit
/// and a data bit of 0. The default is the amateur pair on lower sideband
/// (2125 Hz mark, 170 Hz shift).
struct RTTYTones: Equatable, Sendable {
    var mark: Double
    var space: Double

    static let lowerSideband = RTTYTones(mark: 2125, space: 2295)
}

/// Timing of amateur 45.45 baud RTTY: one character is a start bit, five data
/// bits and 1.5 stop bits.
enum RTTYTiming {
    static let baud = 45.45
    static let stopBits = 1.5
    static let dataBits = 5
    /// Start + data + stop, in bit times.
    static var bitsPerCharacter: Double { 1 + Double(dataBits) + stopBits }
}
