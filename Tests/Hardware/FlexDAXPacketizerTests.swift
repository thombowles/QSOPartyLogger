import XCTest
@testable import QSOPartyLogger

/// The packet FlexLib 3.2.37's DAXTXAudioStream sends, byte for byte — see
/// docs/research/flexlib_3_2_37_dax_tx_excerpts.txt for every constant.
final class FlexDAXPacketizerTests: XCTestCase {
    private func be32(_ d: Data, _ at: Int) -> UInt32 {
        (UInt32(d[at]) << 24) | (UInt32(d[at + 1]) << 16) | (UInt32(d[at + 2]) << 8) | UInt32(d[at + 3])
    }

    func testOnePacketHeaderAndIDs() {
        let audio = VoiceAudio(sampleRate: 24_000, samples: [Float](repeating: 0.25, count: 128))
        let packets = FlexDAXPacketizer.packets(for: audio, streamID: 0x8400_0001, startingSequence: 5)
        XCTAssertEqual(packets.count, 1)
        let p = packets[0]
        XCTAssertEqual(p.count, 1052, "263 words")
        XCTAssertEqual(p[0], 0x18, "IF data with stream (1<<4) | class id (1<<3), no trailer")
        XCTAssertEqual(p[1], 0xD5, "TSI other (3<<6) | TSF sample count (1<<4) | count 5")
        XCTAssertEqual(be32(p, 0) & 0xFFFF, 263)
        XCTAssertEqual(be32(p, 4), 0x8400_0001, "stream id")
        XCTAssertEqual(be32(p, 8), 0x001C_2D, "OUI")
        XCTAssertEqual(be32(p, 12), 0x534C_03E3, "information class | packet class")
        XCTAssertEqual(be32(p, 16), 0, "integer timestamp")
        XCTAssertEqual(be32(p, 20), 0, "fractional timestamp, high")
        XCTAssertEqual(be32(p, 24), 0, "fractional timestamp, low")
        // First stereo pair: 0.25 as big-endian float32 = 0x3E800000, in L and R.
        XCTAssertEqual(be32(p, 28), 0x3E80_0000)
        XCTAssertEqual(be32(p, 32), 0x3E80_0000)
    }

    func testSequenceWrapsAt16AndCountsPerPacket() {
        let audio = VoiceAudio(sampleRate: 24_000, samples: [Float](repeating: 0, count: 128 * 20))
        let packets = FlexDAXPacketizer.packets(for: audio, streamID: 1, startingSequence: 14)
        XCTAssertEqual(packets.count, 20)
        XCTAssertEqual(packets.map { $0[1] & 0x0F },
                       [14, 15, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 0, 1])
        XCTAssertEqual(FlexDAXPacketizer.nextSequence(after: 14, packetCount: 20), (14 + 20) % 16)
    }

    func testLastPacketIsZeroPaddedAndAShortClipYieldsOnePacket() {
        let audio = VoiceAudio(sampleRate: 24_000, samples: [1.0, -1.0, 0.5])
        let packets = FlexDAXPacketizer.packets(for: audio, streamID: 1, startingSequence: 0)
        XCTAssertEqual(packets.count, 1)
        XCTAssertEqual(be32(packets[0], 28), 0x3F80_0000)               // 1.0 L
        XCTAssertEqual(be32(packets[0], 32), 0x3F80_0000)               // 1.0 R
        XCTAssertEqual(be32(packets[0], 36), 0xBF80_0000)               // -1.0
        XCTAssertEqual(be32(packets[0], 44), 0x3F00_0000)               // 0.5
        XCTAssertEqual(be32(packets[0], 28 + 3 * 8), 0, "frame 3 onward is silence")
        XCTAssertEqual(be32(packets[0], 1052 - 4), 0)
    }

    func testAnEmptyClipYieldsOneSilentPacket() {
        let packets = FlexDAXPacketizer.packets(for: VoiceAudio(sampleRate: 24_000, samples: []),
                                                streamID: 1, startingSequence: 3)
        XCTAssertEqual(packets.count, 1)
        XCTAssertEqual(packets[0][1] & 0x0F, 3)
        XCTAssertTrue(packets[0].dropFirst(28).allSatisfy { $0 == 0 })
    }

    func testSamplesAreClippedToFullScale() {
        let audio = VoiceAudio(sampleRate: 24_000, samples: [2.0, -3.0])
        let p = FlexDAXPacketizer.packets(for: audio, streamID: 1, startingSequence: 0)[0]
        XCTAssertEqual(be32(p, 28), 0x3F80_0000)
        XCTAssertEqual(be32(p, 36), 0xBF80_0000)
    }

    func testPacketIntervalIs128FramesAt24k() {
        XCTAssertEqual(FlexDAXPacketizer.framesPerPacket, 128)
        XCTAssertEqual(FlexDAXPacketizer.sampleRate, 24_000)
        XCTAssertEqual(FlexDAXPacketizer.packetInterval, 128.0 / 24_000, accuracy: 1e-12)
        XCTAssertEqual(FlexDAXPacketizer.packetWords, 263)
    }

    // MARK: Receive — the packet FlexLib 3.2.37's VitaIFDataPacket parses
    //
    // docs/research/flexlib_dax_rx_excerpts.txt: DAX receive audio arrives as
    // ExtDataWithStream (3) with packet class SL_VITA_IF_NARROW_CLASS 0x03E3
    // under OUI 0x1C2D (Radio.cs ProcessVitaPacket; VitaFlex.cs 28, 35);
    // header word big-endian, pkt_type bits 31–28, c bit 27, t bit 26, tsi
    // 23–22, tsf 21–20, count 19–16, size in words 15–0 (VitaIFDataPacket.cs
    // 61–71); stream id, class id, timestamps each present by their flag
    // (74–103); payload = (size − 1) × 4 less those (105–117), big-endian
    // float32 pairs taken as is (121–141).

    private struct RXPacket {
        var type: UInt32 = 3
        var classID = true
        var trailer = false
        var tsi: UInt32 = 3
        var tsf: UInt32 = 1
        var count: UInt32 = 7
        var streamID: UInt32 = 0x0400_0009
        var oui: UInt32 = 0x001C2D
        var informationClass: UInt32 = 0x534C
        var packetClass: UInt32 = 0x03E3
        var payload: [Float] = []
        /// Overrides the size field; nil = the true word count.
        var sizeWords: UInt32?

        var bytes: Data {
            var words: [UInt32] = [streamID]
            if classID { words += [oui, (informationClass << 16) | packetClass] }
            if tsi != 0 { words.append(0x1234_5678) }
            if tsf != 0 { words += [0x9ABC_DEF0, 0x0FED_CBA9] }
            words += payload.map(\.bitPattern)
            if trailer { words.append(0xC000_0000) }
            let size = sizeWords ?? UInt32(words.count + 1)
            let header = (type << 28) | ((classID ? 1 : 0) << 27) | ((trailer ? 1 : 0) << 26)
                | (tsi << 22) | (tsf << 20) | (count << 16) | (size & 0xFFFF)
            var d = Data()
            for w in [header] + words {
                d.append(contentsOf: [UInt8(w >> 24), UInt8((w >> 16) & 0xFF), UInt8((w >> 8) & 0xFF), UInt8(w & 0xFF)])
            }
            return d
        }
    }

    func testAReceivedPacketParsesToOneMonoSamplePerPair() {
        let packet = RXPacket(payload: [0.5, 0.5, -0.25, -0.25, 0.2, 0.4]).bytes
        let samples = FlexDAXPacketizer.receivedSamples(from: packet, streamID: 0x0400_0009)
        XCTAssertEqual(samples?.count, 3)
        XCTAssertEqual(samples?[0] ?? .nan, 0.5, accuracy: 1e-7)
        XCTAssertEqual(samples?[1] ?? .nan, -0.25, accuracy: 1e-7)
        XCTAssertEqual(samples?[2] ?? .nan, 0.3, accuracy: 1e-7, "the mean of the pair")
    }

    func testAFullSizedPacketOf128FramesParses() {
        let payload = (0..<256).map { Float($0 / 2) / 256 }
        let samples = FlexDAXPacketizer.receivedSamples(from: RXPacket(payload: payload).bytes, streamID: 0x0400_0009)
        XCTAssertEqual(samples?.count, 128)
        XCTAssertEqual(samples?.last ?? .nan, 127.0 / 256, accuracy: 1e-7)
    }

    func testOptionalFieldsAreSkippedByTheirFlags() {
        // No timestamps; a trailer after the payload.
        let packet = RXPacket(trailer: true, tsi: 0, tsf: 0, payload: [0.1, 0.1, 0.2, 0.2]).bytes
        let samples = FlexDAXPacketizer.receivedSamples(from: packet, streamID: 0x0400_0009)
        XCTAssertEqual(samples?.count, 2, "the trailer is not a sample")
        XCTAssertEqual(samples?[1] ?? .nan, 0.2, accuracy: 1e-7)
    }

    func testAnEmptyPayloadIsNoSamplesNotAFailure() {
        XCTAssertEqual(FlexDAXPacketizer.receivedSamples(from: RXPacket(payload: []).bytes, streamID: 0x0400_0009), [Float]())
    }

    func testPacketsThatAreNotOurDAXReceiveAudioAreDropped() {
        let good = RXPacket(payload: [0.1, 0.1])
        XCTAssertNotNil(FlexDAXPacketizer.receivedSamples(from: good.bytes, streamID: 0x0400_0009))
        XCTAssertNil(FlexDAXPacketizer.receivedSamples(from: good.bytes, streamID: 0x0400_000A), "another stream's id")
        var p = good; p.oui = 0x00_1234
        XCTAssertNil(FlexDAXPacketizer.receivedSamples(from: p.bytes, streamID: 0x0400_0009), "wrong OUI")
        p = good; p.packetClass = 0x0123
        XCTAssertNil(FlexDAXPacketizer.receivedSamples(from: p.bytes, streamID: 0x0400_0009),
                     "reduced-bandwidth class: its rate is not banked")
        p = good; p.packetClass = 0x02E3
        XCTAssertNil(FlexDAXPacketizer.receivedSamples(from: p.bytes, streamID: 0x0400_0009), "DAX IQ class")
        p = good; p.type = 1
        XCTAssertNil(FlexDAXPacketizer.receivedSamples(from: p.bytes, streamID: 0x0400_0009),
                     "IFDataWithStream carries DAX IQ, not receive audio")
        p = good; p.classID = false
        XCTAssertNil(FlexDAXPacketizer.receivedSamples(from: p.bytes, streamID: 0x0400_0009), "no class id")
    }

    func testMalformedPacketsAreDroppedWithoutATrap() {
        let good = RXPacket(payload: [0.1, 0.1, 0.2, 0.2]).bytes
        XCTAssertNil(FlexDAXPacketizer.receivedSamples(from: Data(), streamID: 0x0400_0009))
        XCTAssertNil(FlexDAXPacketizer.receivedSamples(from: good.prefix(15), streamID: 0x0400_0009), "under 16 bytes")
        XCTAssertNil(FlexDAXPacketizer.receivedSamples(from: good.dropLast(4), streamID: 0x0400_0009),
                     "shorter than its size field says")
        var p = RXPacket(payload: [0.1, 0.1]); p.sizeWords = 3
        XCTAssertNil(FlexDAXPacketizer.receivedSamples(from: p.bytes, streamID: 0x0400_0009),
                     "a size smaller than the header it declares")
        XCTAssertNil(FlexDAXPacketizer.receivedSamples(from: RXPacket(payload: [0.1, 0.1, 0.2]).bytes,
                                                       streamID: 0x0400_0009), "half a pair")
        XCTAssertNil(FlexDAXPacketizer.receivedSamples(from: RXPacket(payload: [0.1, .nan]).bytes,
                                                       streamID: 0x0400_0009), "NaN payload")
        XCTAssertNil(FlexDAXPacketizer.receivedSamples(from: RXPacket(payload: [.infinity, 0]).bytes,
                                                       streamID: 0x0400_0009), "infinite payload")
        // Every truncation of a good packet, and a sliced Data whose indices
        // do not start at zero: no trap, whatever the answer.
        for n in 0...good.count { _ = FlexDAXPacketizer.receivedSamples(from: good.prefix(n), streamID: 0x0400_0009) }
        let sliced = (Data([0xFF, 0xFF]) + good).dropFirst(2)
        XCTAssertEqual(FlexDAXPacketizer.receivedSamples(from: sliced, streamID: 0x0400_0009)?.count, 2)
    }

    func testALongerDatagramThanTheSizeFieldReadsOnlyThePacket() {
        let packet = RXPacket(payload: [0.1, 0.1]).bytes + Data([0, 0, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(FlexDAXPacketizer.receivedSamples(from: packet, streamID: 0x0400_0009)?.count, 1)
    }
}
