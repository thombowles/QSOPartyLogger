import XCTest
@testable import QSOPartyLogger

/// RFC 6455 client framing, against the RFC's own examples: the handshake of
/// §1.3 and the frames of §5.7, quoted byte for byte (Article 12).
final class TCIWebSocketTests: XCTestCase {

    /// "81 05 48" → bytes.
    private func bytes(_ hex: String) -> Data {
        var data = Data()
        for token in hex.split(separator: " ") { data.append(UInt8(token, radix: 16)!) }
        return data
    }

    /// §5.7's masking key.
    private let mask: [UInt8] = [0x37, 0xfa, 0x21, 0x3d]
    /// §1.3's `Sec-WebSocket-Key`.
    private let sampleKey = "dGhlIHNhbXBsZSBub25jZQ=="
    private let sampleAccept = "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="

    private func response(status: String = "HTTP/1.1 101 Switching Protocols", accept: String) -> Data {
        Data("\(status)\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nsec-websocket-accept: \(accept)\r\n\r\n".utf8)
    }

    // MARK: Handshake (§1.3, §4.1)

    func testAcceptValueMatchesRFC6455Section1_3() {
        XCTAssertEqual(TCIWebSocket.acceptValue(forKey: sampleKey), sampleAccept)
    }

    func testUpgradeRequestBytes() {
        let request = TCIWebSocket.upgradeRequest(host: "10.0.0.5", port: 50001, key: sampleKey)
        XCTAssertEqual(
            String(decoding: request, as: UTF8.self),
            "GET / HTTP/1.1\r\n"
                + "Host: 10.0.0.5:50001\r\n"
                + "Upgrade: websocket\r\n"
                + "Connection: Upgrade\r\n"
                + "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n"
                + "Sec-WebSocket-Version: 13\r\n"
                + "\r\n"
        )
    }

    /// RFC 3986 §3.2.2: an IPv6 literal in a host is written in brackets, or
    /// its colons cannot be told from the port's.
    func testUpgradeRequestBracketsAnIPv6Literal() {
        let request = String(decoding: TCIWebSocket.upgradeRequest(host: "::1", port: 50001, key: sampleKey), as: UTF8.self)
        XCTAssertTrue(request.contains("\r\nHost: [::1]:50001\r\n"), request)
        let bracketed = String(decoding: TCIWebSocket.upgradeRequest(host: "[fe80::1]", port: 50001, key: sampleKey), as: UTF8.self)
        XCTAssertTrue(bracketed.contains("\r\nHost: [fe80::1]:50001\r\n"), bracketed)
    }

    func testResponseAcceptedWithCaseInsensitiveHeaderName() {
        XCTAssertEqual(
            TCIWebSocket.parseUpgradeResponse(response(accept: sampleAccept), key: sampleKey),
            .accepted(remainder: Data())
        )
    }

    func testResponseRejectedForWrongAccept() {
        guard case .rejected = TCIWebSocket.parseUpgradeResponse(response(accept: "AAAA"), key: sampleKey) else {
            return XCTFail("a wrong Sec-WebSocket-Accept must be rejected")
        }
    }

    func testResponseRejectedForNon101() {
        let refused = response(status: "HTTP/1.1 400 Bad Request", accept: sampleAccept)
        guard case .rejected = TCIWebSocket.parseUpgradeResponse(refused, key: sampleKey) else {
            return XCTFail("only 101 is an upgrade")
        }
    }

    func testResponseRejectedWhenItIsNotHTTPAtAll() {
        let junk = Data("SSH-2.0-OpenSSH_9.6\r\n\r\n".utf8)
        guard case .rejected = TCIWebSocket.parseUpgradeResponse(junk, key: sampleKey) else {
            return XCTFail("a server that is not speaking HTTP is not a WebSocket server")
        }
    }

    func testResponseIncompleteReturnsNil() {
        let whole = response(accept: sampleAccept)
        XCTAssertNil(TCIWebSocket.parseUpgradeResponse(whole.prefix(whole.count - 1), key: sampleKey))
        XCTAssertNil(TCIWebSocket.parseUpgradeResponse(Data(), key: sampleKey))
    }

    /// The server speaks first: its state can share a read with the `101`.
    func testResponseHandsBackWhatFollowsTheHeader() {
        let frame = bytes("81 05 48 65 6c 6c 6f")
        XCTAssertEqual(
            TCIWebSocket.parseUpgradeResponse(response(accept: sampleAccept) + frame, key: sampleKey),
            .accepted(remainder: frame)
        )
    }

    // MARK: Client frames (§5.2, §5.3, §5.7)

    func testMaskedTextFrameMatchesRFC6455Section5_7() {
        XCTAssertEqual(
            TCIWebSocket.frame(.text, payload: Data("Hello".utf8), maskKey: mask),
            bytes("81 85 37 fa 21 3d 7f 9f 4d 51 58")
        )
    }

    func testMaskedPongMatchesRFC6455Section5_7() {
        XCTAssertEqual(
            TCIWebSocket.frame(.pong, payload: Data("Hello".utf8), maskKey: mask),
            bytes("8a 85 37 fa 21 3d 7f 9f 4d 51 58")
        )
    }

    func testLengthEncodings() {
        let short = TCIWebSocket.frame(.binary, payload: Data(count: 125), maskKey: mask)
        XCTAssertEqual(short.prefix(2), bytes("82 fd"))
        XCTAssertEqual(short.count, 2 + 4 + 125)

        let medium = TCIWebSocket.frame(.binary, payload: Data(count: 126), maskKey: mask)
        XCTAssertEqual(medium.prefix(4), bytes("82 fe 00 7e"))
        XCTAssertEqual(medium.count, 4 + 4 + 126)

        let long = TCIWebSocket.frame(.binary, payload: Data(count: 65536), maskKey: mask)
        XCTAssertEqual(long.prefix(10), bytes("82 ff 00 00 00 00 00 01 00 00"))
        XCTAssertEqual(long.count, 10 + 4 + 65536)
    }

    /// What we write, a decoder reads back — masking included.
    func testAMaskedFrameDecodesToItsPayload() {
        var decoder = TCIWebSocket.Decoder()
        let frame = TCIWebSocket.frame(.text, payload: Data("vfo:0,0,7030000;".utf8), maskKey: [1, 2, 3, 4])
        XCTAssertEqual(decoder.feed(frame), [.text("vfo:0,0,7030000;")])
    }

    // MARK: Decoding server frames (§5.2, §5.4, §5.5, §5.7)

    func testDecodesUnmaskedText() {
        var decoder = TCIWebSocket.Decoder()
        XCTAssertEqual(decoder.feed(bytes("81 05 48 65 6c 6c 6f")), [.text("Hello")])
    }

    func testDecodesFragmentedText() {
        var decoder = TCIWebSocket.Decoder()
        XCTAssertEqual(decoder.feed(bytes("01 03 48 65 6c")), [])
        XCTAssertEqual(decoder.feed(bytes("80 02 6c 6f")), [.text("Hello")])
    }

    /// §5.4: control frames may be injected in the middle of a fragmented message.
    func testDecodesPingBetweenFragments() {
        var decoder = TCIWebSocket.Decoder()
        XCTAssertEqual(
            decoder.feed(bytes("01 03 48 65 6c 89 00 80 02 6c 6f")),
            [.ping(Data()), .text("Hello")]
        )
    }

    func testDecodesPingPongAndClose() {
        var decoder = TCIWebSocket.Decoder()
        XCTAssertEqual(decoder.feed(bytes("89 05 48 65 6c 6c 6f")), [.ping(Data("Hello".utf8))])
        XCTAssertEqual(decoder.feed(bytes("8a 00")), [.pong(Data())])
        XCTAssertEqual(decoder.feed(bytes("88 02 03 e8")), [.close])
    }

    func testDecodes256ByteBinary() {
        var decoder = TCIWebSocket.Decoder()
        let payload = Data((0..<256).map { UInt8($0 & 0xff) })
        XCTAssertEqual(decoder.feed(bytes("82 7e 01 00") + payload), [.binary(payload)])
    }

    func testFrameSplitAtEveryByteBoundaryDecodesTheSame() {
        var decoder = TCIWebSocket.Decoder()
        var messages: [TCIWebSocket.Message] = []
        for byte in bytes("81 05 48 65 6c 6c 6f") {
            messages += decoder.feed(Data([byte]))
        }
        XCTAssertEqual(messages, [.text("Hello")])
    }

    func testThreeFramesInOneReadDecodeInOrder() {
        var decoder = TCIWebSocket.Decoder()
        let read = bytes("81 02 41 3b") + bytes("82 01 ff") + bytes("81 02 42 3b")
        XCTAssertEqual(decoder.feed(read), [.text("A;"), .binary(Data([0xff])), .text("B;")])
    }

    /// A 2 GiB length must not be believed: fail, buffer nothing, stay failed.
    func testOversizeLengthFailsWithoutBuffering() {
        var decoder = TCIWebSocket.Decoder()
        XCTAssertEqual(decoder.feed(bytes("82 7f 00 00 00 00 80 00 00 00")), [])
        XCTAssertTrue(decoder.failed)
        XCTAssertEqual(decoder.feed(bytes("81 05 48 65 6c 6c 6f")), [], "a failed decoder stays failed")
    }

    func testReservedOpcodeFails() {
        var decoder = TCIWebSocket.Decoder()
        XCTAssertEqual(decoder.feed(bytes("83 00")), [])
        XCTAssertTrue(decoder.failed)
    }

    func testInvalidUTF8TextIsDropped() {
        var decoder = TCIWebSocket.Decoder()
        XCTAssertEqual(decoder.feed(bytes("81 02 c3 28")), [])
        XCTAssertFalse(decoder.failed, "one bad string is not a broken connection")
        XCTAssertEqual(decoder.feed(bytes("81 05 48 65 6c 6c 6f")), [.text("Hello")])
    }
}
