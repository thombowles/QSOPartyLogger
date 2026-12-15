import XCTest
@testable import QSOPartyLogger

/// The 64-byte block header TCI puts in front of audio, and the one frame the
/// app ever builds with it: transmit audio answering a server's request.
///
/// The layout is *TCI Protocol 2.1* section 3.4's `Stream` struct. The request
/// used throughout is the one AetherSDR always makes (`TciIoWorker.cpp`
/// 938–954 at commit 0bd3a8f373): 48 kHz, float32, 2048 samples across two
/// channels. It is built here from those values, not captured.
final class TCIAudioFrameTests: XCTestCase {

    /// Sixteen little-endian uint32 fields.
    static func header(receiver: UInt32 = 1, sampleRate: UInt32 = 48_000, format: UInt32 = 3, codec: UInt32 = 0,
                       crc: UInt32 = 0, length: UInt32 = 2048, type: UInt32 = 3, channels: UInt32 = 2,
                       count: UInt32 = 0) -> Data {
        var data = Data()
        for field in [receiver, sampleRate, format, codec, crc, length, type, channels, count] + [UInt32](repeating: 0, count: 7) {
            data.append(contentsOf: [UInt8(field & 0xFF), UInt8((field >> 8) & 0xFF),
                                     UInt8((field >> 16) & 0xFF), UInt8((field >> 24) & 0xFF)])
        }
        return data
    }

    private func floats(_ data: Data) -> [Float] {
        let bytes = [UInt8](data)
        return stride(from: 0, to: bytes.count - 3, by: 4).map { offset in
            let bits = UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8
                | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
            return Float(bitPattern: bits)
        }
    }

    private func chrono(length: UInt32 = 2048, channels: UInt32 = 2) throws -> TCIAudioFrame.Header {
        try XCTUnwrap(TCIAudioFrame.parseHeader(Self.header(length: length, channels: channels)))
    }

    func testHeaderFixtureIs64Bytes() {
        XCTAssertEqual(Self.header().count, 64)
        XCTAssertEqual(TCIAudioFrame.headerSize, 64)
        // 48000 = 0x0000BB80, least significant byte first.
        XCTAssertEqual([UInt8](Self.header()[4..<8]), [0x80, 0xBB, 0x00, 0x00])
    }

    func testParsesAetherChronoHeader() throws {
        let header = try XCTUnwrap(TCIAudioFrame.parseHeader(Self.header()))
        XCTAssertEqual(header, TCIAudioFrame.Header(receiver: 1, sampleRate: 48_000, format: 3, codec: 0, crc: 0,
                                                    length: 2048, type: 3, channels: 2, count: 0))
        XCTAssertEqual(header.type, TCIAudioFrame.StreamType.txChrono.rawValue)
        XCTAssertEqual(header.format, TCIAudioFrame.float32)
    }

    /// A header followed by samples parses the same; a slice of a larger
    /// buffer (non-zero start index) does too.
    func testParsesAHeaderInsideALargerBuffer() throws {
        let padded = Data([0xAA, 0xBB]) + Self.header(count: 9) + Data(repeating: 0x11, count: 32)
        let header = try XCTUnwrap(TCIAudioFrame.parseHeader(padded.dropFirst(2)))
        XCTAssertEqual(header.count, 9)
        XCTAssertEqual(header.length, 2048)
    }

    func testShortHeaderIsNil() {
        XCTAssertNil(TCIAudioFrame.parseHeader(Self.header().prefix(63)))
        XCTAssertNil(TCIAudioFrame.parseHeader(Data()))
    }

    func testTxAudioHeaderBytes() throws {
        let frame = TCIAudioFrame.txAudio(answering: try chrono(), mono: [], count: 7)
        XCTAssertEqual(frame.count, 64 + 2048 * 4)
        XCTAssertEqual(frame.prefix(64), Self.header(type: 2, count: 7))
        let header = try XCTUnwrap(TCIAudioFrame.parseHeader(frame))
        XCTAssertEqual(header, TCIAudioFrame.Header(receiver: 1, sampleRate: 48_000, format: 3, codec: 0, crc: 0,
                                                    length: 2048, type: 2, channels: 2, count: 7))
        XCTAssertEqual(header.type, TCIAudioFrame.StreamType.txAudio.rawValue)
    }

    func testMonoIsCopiedToBothChannels() throws {
        let frame = TCIAudioFrame.txAudio(answering: try chrono(), mono: [0.5, -0.25], count: 0)
        let samples = floats(frame.dropFirst(64))
        XCTAssertEqual(samples.count, 2048)
        XCTAssertEqual(Array(samples.prefix(6)), [0.5, 0.5, -0.25, -0.25, 0, 0])
        XCTAssertTrue(samples.dropFirst(4).allSatisfy { $0 == 0 }, "past the clip the frame is silence")
    }

    func testSamplesAreClippedAtTheWire() throws {
        let frame = TCIAudioFrame.txAudio(answering: try chrono(length: 6), mono: [1.5, -3, .nan], count: 0)
        XCTAssertEqual(floats(frame.dropFirst(64)), [1, 1, -1, -1, 0, 0])
    }

    func testMonoChronoTakesOneSamplePerFrame() throws {
        let frame = TCIAudioFrame.txAudio(answering: try chrono(length: 4, channels: 1),
                                          mono: [0.1, 0.2, 0.3, 0.4, 0.5], count: 0)
        XCTAssertEqual(frame.count, 64 + 4 * 4)
        XCTAssertEqual(floats(frame.dropFirst(64)), [0.1, 0.2, 0.3, 0.4])
    }

    /// The driver hands over a slice of the clip, whose indices do not start at 0.
    func testASliceOfTheClipIsReadFromItsOwnStart() throws {
        let clip: [Float] = [0.9, 0.8, 0.7, 0.6]
        let frame = TCIAudioFrame.txAudio(answering: try chrono(length: 4), mono: clip[2...], count: 0)
        XCTAssertEqual(floats(frame.dropFirst(64)), [0.7, 0.7, 0.6, 0.6])
    }

    func testCanAnswer() throws {
        func header(_ data: Data) throws -> TCIAudioFrame.Header { try XCTUnwrap(TCIAudioFrame.parseHeader(data)) }
        XCTAssertTrue(TCIAudioFrame.canAnswer(try header(Self.header())))
        XCTAssertTrue(TCIAudioFrame.canAnswer(try header(Self.header(length: 1024, channels: 1))))
        XCTAssertFalse(TCIAudioFrame.canAnswer(try header(Self.header(sampleRate: 44_100))))
        XCTAssertFalse(TCIAudioFrame.canAnswer(try header(Self.header(format: 0))))
        XCTAssertFalse(TCIAudioFrame.canAnswer(try header(Self.header(channels: 3))))
        XCTAssertFalse(TCIAudioFrame.canAnswer(try header(Self.header(channels: 0))))
        XCTAssertFalse(TCIAudioFrame.canAnswer(try header(Self.header(length: 2047))))
        XCTAssertFalse(TCIAudioFrame.canAnswer(try header(Self.header(length: 0))))
        // A length no audio block has: refused rather than allocated.
        XCTAssertFalse(TCIAudioFrame.canAnswer(try header(Self.header(length: 0x4000_0000))))
    }

    // MARK: Receive audio (`RX_AUDIO_STREAM`)

    /// An `RX_AUDIO_STREAM` block as a server sends it: the header (type 1)
    /// and `samples` as little-endian float32, in the order given — for two
    /// channels, interleaved.
    static func rxBlock(receiver: UInt32 = 1, sampleRate: UInt32 = 48_000, format: UInt32 = 3,
                        channels: UInt32 = 2, length: UInt32? = nil, samples: [Float]) -> Data {
        var data = header(receiver: receiver, sampleRate: sampleRate, format: format,
                          length: length ?? UInt32(samples.count), type: 1, channels: channels)
        for sample in samples {
            let bits = sample.bitPattern
            data.append(contentsOf: [UInt8(bits & 0xFF), UInt8((bits >> 8) & 0xFF),
                                     UInt8((bits >> 16) & 0xFF), UInt8((bits >> 24) & 0xFF)])
        }
        return data
    }

    private func rxMono(_ data: Data) -> [Float]? {
        guard let header = TCIAudioFrame.parseHeader(data) else { return nil }
        return TCIAudioFrame.rxMono(data, header: header)
    }

    func testRxMonoOneChannelIsTheSamples() {
        XCTAssertEqual(rxMono(Self.rxBlock(channels: 1, samples: [0.1, -0.2, 0.3, -0.4])), [0.1, -0.2, 0.3, -0.4])
    }

    /// Section 3.4: `length` counts samples across the channels, so a
    /// two-channel block of six holds three frames. The first of each pair
    /// is taken (`verified: partial` — `tci_sources.md`).
    func testRxMonoTwoChannelsTakesTheFirstOfEachPair() {
        XCTAssertEqual(rxMono(Self.rxBlock(channels: 2, samples: [0.1, -0.1, 0.2, -0.2, 0.3, -0.3])),
                       [0.1, 0.2, 0.3])
    }

    /// The C struct in 3.4 ends in a fixed `data[16384]`; a server that sends
    /// the whole struct sends padding after the samples. `length` says how
    /// many there are. And a block inside a larger buffer reads from its own
    /// start.
    func testRxMonoReadsLengthSamplesAndNoMore() {
        let padded = Self.rxBlock(channels: 1, samples: [0.5, 0.25]) + Data(repeating: 0x7F, count: 40)
        XCTAssertEqual(rxMono(padded), [0.5, 0.25])
        let inside = Data([0xAA, 0xBB, 0xCC]) + Self.rxBlock(channels: 1, samples: [0.75])
        XCTAssertEqual(rxMono(inside.dropFirst(3)), [0.75])
    }

    /// Anything else would be decoded as noise: nil, so the driver says so
    /// in words instead.
    func testRxMonoRefusesWhatItCannotUse() {
        let four: [Float] = [0.1, 0.2, 0.3, 0.4]
        XCTAssertNil(rxMono(Self.rxBlock(sampleRate: 44_100, samples: four)), "not 48 kHz")
        XCTAssertNil(rxMono(Self.rxBlock(sampleRate: 12_000, samples: four)), "not 48 kHz")
        XCTAssertNil(rxMono(Self.rxBlock(format: 0, samples: four)), "int16")
        XCTAssertNil(rxMono(Self.rxBlock(format: 2, samples: four)), "int32")
        XCTAssertNil(rxMono(Self.rxBlock(channels: 0, samples: four)), "no channels")
        XCTAssertNil(rxMono(Self.rxBlock(channels: 3, samples: [0.1, 0.2, 0.3])), "three channels")
        XCTAssertNil(rxMono(Self.rxBlock(channels: 1, samples: [])), "zero length")
        XCTAssertNil(rxMono(Self.rxBlock(channels: 2, samples: [0.1, 0.2, 0.3])), "odd length in two channels")
        XCTAssertNil(rxMono(Self.rxBlock(channels: 1, length: 5, samples: four)), "payload shorter than length")
        XCTAssertNil(rxMono(Self.rxBlock(channels: 1, length: 0x4000_0000, samples: four)),
                     "a length no block has is refused, not allocated")
    }
}
