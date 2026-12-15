import Foundation

/// The block header TCI puts in front of audio in a binary WebSocket frame,
/// the one block the app builds — transmit audio, answering a server's
/// request for it — and the one it reads: receive audio, for the built-in
/// RTTY modem.
///
/// *TCI Protocol 2.1*, Expert Electronics, September 2026, section 3.4 — the
/// `Stream` struct: sixteen `uint32_t` fields (64 bytes), then the samples.
/// The document does not state a byte order. It is the server's native order,
/// which is little-endian on every machine AetherSDR and ExpertSDR3 run on
/// (AetherSDR's `src/core/TciAudioHeader.h` at commit 0bd3a8f373 says
/// "native-endian"), and little-endian is what this reads and writes.
///
/// 3.4: a server that wants transmit audio sends `TX_CHRONO` — a header whose
/// `length` is the number of samples it wants — and the client answers with
/// one `TX_AUDIO_STREAM` block of that many. `length` counts samples across
/// all channels, so a frame is `length / channels` of them.
enum TCIAudioFrame {

    static let headerSize = 64

    /// 3.4, `enum StreamType`.
    enum StreamType: UInt32 {
        case iq = 0
        case rxAudio = 1
        case txAudio = 2
        case txChrono = 3
        case lineOut = 4
    }

    /// 3.4, `enum SampleType`: `FLOAT32`.
    static let float32: UInt32 = 3

    /// More samples than any server asks for in one block (the document's
    /// own range tops out at 2048 a channel). A request beyond it is not
    /// answered, so a header's `length` never sizes an allocation unchecked.
    static let maxLength: UInt32 = 1 << 16

    /// The first nine fields; the seven after them are reserved.
    struct Header: Equatable {
        var receiver: UInt32
        var sampleRate: UInt32
        var format: UInt32
        var codec: UInt32
        var crc: UInt32
        var length: UInt32
        var type: UInt32
        var channels: UInt32
        var count: UInt32
    }

    /// `nil` when `data` is shorter than a header.
    static func parseHeader(_ data: Data) -> Header? {
        guard data.count >= headerSize else { return nil }
        let bytes = [UInt8](data.prefix(headerSize))
        func field(_ index: Int) -> UInt32 {
            let offset = index * 4
            return UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8
                | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
        }
        return Header(receiver: field(0), sampleRate: field(1), format: field(2), codec: field(3), crc: field(4),
                      length: field(5), type: field(6), channels: field(7), count: field(8))
    }

    /// Whether the app can fill this request: 48 kHz float32, one or two
    /// channels, a whole number of frames. Anything else would go on the air
    /// at the wrong pitch or as noise, so the play is refused instead.
    static func canAnswer(_ chrono: Header) -> Bool {
        chrono.sampleRate == 48_000 && chrono.format == float32
            && (chrono.channels == 1 || chrono.channels == 2)
            && chrono.length > 0 && chrono.length <= maxLength
            && chrono.length % chrono.channels == 0
    }

    /// The samples of an `RX_AUDIO_STREAM` block, one per frame: nil unless
    /// the block is 48 kHz float32 in one or two channels, its `length` is a
    /// whole number of frames no larger than `maxLength`, and the bytes after
    /// the header hold that many samples. Anything else would reach the
    /// decoder as noise.
    ///
    /// 3.4: `length` counts samples across all channels. Bytes after the
    /// `length` samples are ignored — the document's C struct ends in a fixed
    /// `data[16384]`, so a server sending the whole struct pads.
    ///
    /// For two channels the first of each pair is taken. **`verified:
    /// partial`:** 3.4 says that in DIGL/DIGU a two-channel stream is "a
    /// complex signal" and a one-channel stream a real one, and does not say
    /// whether the first channel of that complex signal is the audio itself
    /// (`docs/research/tci_sources.md`, "Receive audio").
    static func rxMono(_ data: Data, header: Header) -> [Float]? {
        guard header.sampleRate == 48_000, header.format == float32,
              header.channels == 1 || header.channels == 2,
              header.length > 0, header.length <= maxLength, header.length % header.channels == 0
        else { return nil }
        let count = Int(header.length)
        let channels = Int(header.channels)
        guard data.count >= headerSize + count * 4 else { return nil }
        return data.withUnsafeBytes { raw -> [Float] in
            stride(from: 0, to: count, by: channels).map { index in
                let bits = raw.loadUnaligned(fromByteOffset: headerSize + index * 4, as: UInt32.self)
                return Float(bitPattern: UInt32(littleEndian: bits))
            }
        }
    }

    /// One `TX_AUDIO_STREAM` block answering `chrono`, in the layout that
    /// header states. `mono` is taken one sample per frame and copied to
    /// every channel, clipped to ±1, with silence once it runs out. `count`
    /// is the block's place in the stream. Only for a header `canAnswer`
    /// accepts; any other gets a header with no samples.
    static func txAudio(answering chrono: Header, mono: ArraySlice<Float>, count: UInt32) -> Data {
        let answerable = canAnswer(chrono)
        let channels = answerable ? Int(chrono.channels) : 1
        let frames = answerable ? Int(chrono.length) / channels : 0

        var data = Data(capacity: headerSize + frames * channels * 4)
        func append(_ value: UInt32) {
            data.append(contentsOf: [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF),
                                     UInt8((value >> 16) & 0xFF), UInt8((value >> 24) & 0xFF)])
        }
        let fields: [UInt32] = [chrono.receiver, chrono.sampleRate, float32, 0, 0,
                                UInt32(frames * channels), StreamType.txAudio.rawValue, chrono.channels, count]
        for field in fields { append(field) }
        for _ in fields.count..<16 { append(0) }

        var index = mono.startIndex
        for _ in 0..<frames {
            var sample: Float = 0
            if index < mono.endIndex {
                let raw = mono[index]
                sample = raw.isNaN ? 0 : min(1, max(-1, raw))
                index += 1
            }
            let bits = sample.bitPattern
            for _ in 0..<channels { append(bits) }
        }
        return data
    }
}
