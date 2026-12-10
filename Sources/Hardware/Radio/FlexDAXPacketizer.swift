import Foundation

/// The VITA-49 IF-data packet a DAX transmit client sends the radio, exactly
/// as FlexLib 3.2.37's `DAXTXAudioStream` builds it — see
/// `docs/research/flexlib_3_2_37_dax_tx_excerpts.txt` for every constant:
/// 128 frames of stereo float32, big-endian, information class 0x534C /
/// packet class 0x03E3 under FlexRadio's OUI, sequence count mod 16, class ID
/// present, no trailer, TSI "other" and TSF "sample count" with both
/// timestamps zero. The sample rate is FlexRadio's own answer, 24 ksps
/// (`flex_dax_audio_format_staff_answer.txt`).
///
/// Pure: the driver paces and sends what this returns, and the tests pin the
/// bytes.
enum FlexDAXPacketizer {
    static let sampleRate = 24_000.0
    static let framesPerPacket = 128
    static var packetInterval: TimeInterval { Double(framesPerPacket) / sampleRate }

    static let oui: UInt32 = 0x001C2D
    static let informationClass: UInt16 = 0x534C
    static let packetClass: UInt16 = 0x03E3
    /// 7 header words + 256 payload words: "7*4=28 bytes of Vita overhead".
    static let packetWords: UInt16 = 7 + UInt16(framesPerPacket * 2)

    /// One packet per 128 frames; the last one zero-padded; an empty clip is
    /// one silent packet. `startingSequence` is the 4-bit count of the first
    /// packet, so a stream that spans several clips keeps counting.
    static func packets(for audio: VoiceAudio, streamID: UInt32, startingSequence: Int) -> [Data] {
        let frames = audio.samples
        let count = max(1, Int((Double(frames.count) / Double(framesPerPacket)).rounded(.up)))
        var sequence = startingSequence & 0x0F
        var out: [Data] = []
        out.reserveCapacity(count)
        for p in 0..<count {
            var d = Data(capacity: Int(packetWords) * 4)
            d.append(0x10 | 0x08)                                     // IF data with stream | class id
            d.append(UInt8(0xC0 | 0x10 | UInt8(sequence)))            // TSI other | TSF sample count | count
            appendBE16(&d, packetWords)
            appendBE32(&d, streamID)
            appendBE32(&d, oui)
            appendBE16(&d, informationClass)
            appendBE16(&d, packetClass)
            appendBE32(&d, 0)                                          // integer timestamp
            appendBE32(&d, 0)                                          // fractional timestamp, high
            appendBE32(&d, 0)                                          // fractional timestamp, low
            for i in 0..<framesPerPacket {
                let index = p * framesPerPacket + i
                let sample = index < frames.count ? max(-1, min(1, frames[index])) : 0
                let bits = sample.bitPattern
                appendBE32(&d, bits)                                   // left
                appendBE32(&d, bits)                                   // right
            }
            out.append(d)
            sequence = (sequence + 1) & 0x0F
        }
        return out
    }

    // MARK: Receive

    /// VITA packet type "extension data with stream" — what DAX receive audio
    /// arrives as (FlexLib `ProcessVitaPacket`; VitaCommon.cs 34). Transmit
    /// audio goes the other way as type 1.
    static let receivePacketType: UInt8 = 3

    /// The stream id word of a datagram — the second big-endian word, where
    /// the parser below reads it — or nil when the datagram is too short to
    /// hold one. Says only whose a datagram claims to be, not that it parses.
    static func claimedStreamID(of data: Data) -> UInt32? {
        guard data.count >= 8 else { return nil }
        let start = data.startIndex
        return (4..<8).reduce(UInt32(0)) { ($0 << 8) | UInt32(data[start + $1]) }
    }

    /// The mono samples in one DAX receive packet for `streamID`, or nil when
    /// the datagram is not one — too short, another stream's, another class,
    /// malformed, or carrying a value that is not a number. Never traps.
    ///
    /// The layout is FlexLib 3.2.37's `VitaIFDataPacket` parser — see
    /// `docs/research/flexlib_dax_rx_excerpts.txt`: a big-endian header word;
    /// the stream id; the class id (required here: OUI 0x1C2D, packet class
    /// 0x03E3, the float class); the timestamps each present by their flag;
    /// the payload, `(size − 1) × 4` bytes less those fields and a trailer,
    /// of big-endian float32 in pairs. Each pair becomes one sample, the mean
    /// of the two: FlexLib calls the stream mono and writes one mono sample to
    /// both members in its own reduced-bandwidth path. That reduced class
    /// (0x0123) is dropped — no source names its rate.
    static func receivedSamples(from data: Data, streamID: UInt32) -> [Float]? {
        let bytes = [UInt8](data)
        // FlexLib skips anything under 16 bytes before reading a field.
        guard bytes.count >= 16 else { return nil }
        func be32(_ at: Int) -> UInt32 {
            (UInt32(bytes[at]) << 24) | (UInt32(bytes[at + 1]) << 16) | (UInt32(bytes[at + 2]) << 8) | UInt32(bytes[at + 3])
        }
        let header = be32(0)
        let type = UInt8(header >> 28)
        let hasClassID = header & 0x0800_0000 != 0
        let hasTrailer = header & 0x0400_0000 != 0
        let tsi = (header >> 22) & 0x03
        let tsf = (header >> 20) & 0x03
        let sizeBytes = Int(header & 0xFFFF) * 4
        guard type == receivePacketType, hasClassID, sizeBytes <= bytes.count else { return nil }

        // Stream id and class id: 12 bytes, all within the first 16.
        guard be32(4) == streamID,
              be32(8) & 0x00FF_FFFF == oui,
              UInt16(be32(12) & 0xFFFF) == packetClass else { return nil }
        var start = 16
        if tsi != 0 { start += 4 }
        if tsf != 0 { start += 8 }
        let end = sizeBytes - (hasTrailer ? 4 : 0)
        guard end >= start, (end - start) % 8 == 0 else { return nil }

        var samples: [Float] = []
        samples.reserveCapacity((end - start) / 8)
        var at = start
        while at < end {
            let left = Float(bitPattern: be32(at))
            let right = Float(bitPattern: be32(at + 4))
            guard left.isFinite, right.isFinite else { return nil }
            samples.append((left + right) / 2)
            at += 8
        }
        return samples
    }

    /// The count the packet after `packetCount` packets would carry.
    static func nextSequence(after start: Int, packetCount: Int) -> Int {
        (start + packetCount) & 0x0F
    }

    private static func appendBE16(_ d: inout Data, _ v: UInt16) {
        d.append(UInt8(v >> 8))
        d.append(UInt8(v & 0xFF))
    }

    private static func appendBE32(_ d: inout Data, _ v: UInt32) {
        d.append(UInt8(v >> 24))
        d.append(UInt8((v >> 16) & 0xFF))
        d.append(UInt8((v >> 8) & 0xFF))
        d.append(UInt8(v & 0xFF))
    }
}
