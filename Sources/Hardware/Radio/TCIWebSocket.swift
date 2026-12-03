import CryptoKit
import Foundation

/// The client half of RFC 6455 (*The WebSocket Protocol*, IETF, December
/// 2011), as much of it as a TCI client needs: the opening handshake (§1.3,
/// §4.1), frames (§5.2), client masking (§5.3), fragmentation (§5.4) and the
/// control frames (§5.5). No extensions, no subprotocol, no TLS.
///
/// Pure: bytes in, bytes and messages out. It lives beside the one driver
/// that uses it because TCI is the only thing here that speaks WebSocket, and
/// because doing the framing over the app's ordinary TCP transport keeps that
/// radio inside `Sources/Hardware/Radio/` and every byte of it under test
/// (`TCIWebSocketTests`, against the RFC's own examples).
enum TCIWebSocket {

    // MARK: Opening handshake (§1.3, §4.1)

    /// §1.3: the GUID every server appends to the client's key.
    private static let acceptGUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
    private static let headerEnd = Data("\r\n\r\n".utf8)
    /// A server that has sent this much without finishing its header is not
    /// one we are going to upgrade with.
    private static let maxHeaderBytes = 16 * 1024

    /// §4.1: "a randomly selected 16-byte value that has been base64-encoded".
    static func randomKey() -> String {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<16).map { _ in UInt8.random(in: .min ... .max, using: &generator) }).base64EncodedString()
    }

    /// §5.3: a fresh 32-bit masking key for each frame.
    static func randomMask() -> [UInt8] {
        var generator = SystemRandomNumberGenerator()
        return (0..<4).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
    }

    static func upgradeRequest(host: String, port: UInt16, key: String) -> Data {
        // RFC 3986 §3.2.2: an IPv6 literal goes in brackets, so its colons
        // are not read as the port's.
        let authority = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        let lines: [String] = [
            "GET / HTTP/1.1",
            "Host: \(authority):\(port)",
            "Upgrade: websocket",
            "Connection: Upgrade",
            "Sec-WebSocket-Key: \(key)",
            "Sec-WebSocket-Version: 13",
            "",
            "",
        ]
        return Data(lines.joined(separator: "\r\n").utf8)
    }

    /// §1.3: base64 of the SHA-1 of the key with the GUID appended.
    static func acceptValue(forKey key: String) -> String {
        Data(Insecure.SHA1.hash(data: Data((key + acceptGUID).utf8))).base64EncodedString()
    }

    enum Upgrade: Equatable {
        /// The server switched protocols. `remainder` is whatever followed the
        /// header in the same read — a TCI server speaks first, so its state
        /// can arrive glued to the `101`.
        case accepted(remainder: Data)
        case rejected(String)
    }

    /// `nil` until `buffer` holds a complete response header. §4.1: the
    /// client accepts only status 101 with a `Sec-WebSocket-Accept` that
    /// matches its key.
    static func parseUpgradeResponse(_ buffer: Data, key: String) -> Upgrade? {
        guard let end = buffer.range(of: headerEnd) else {
            return buffer.count > maxHeaderBytes ? .rejected("The server's reply was not a WebSocket upgrade.") : nil
        }
        let head = String(decoding: buffer[buffer.startIndex..<end.lowerBound], as: UTF8.self)
        let lines = head.components(separatedBy: "\r\n")
        let status = lines.first?.split(separator: " ", omittingEmptySubsequences: true) ?? []
        guard status.count >= 2, status[0].hasPrefix("HTTP/"), status[1] == "101" else {
            return .rejected("The server did not switch to WebSocket (\(lines.first ?? "no status line")).")
        }
        var accept: String?
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            if line[..<colon].trimmingCharacters(in: .whitespaces).lowercased() == "sec-websocket-accept" {
                accept = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
        }
        guard accept == acceptValue(forKey: key) else {
            return .rejected("The server's WebSocket reply did not match this connection.")
        }
        return .accepted(remainder: Data(buffer[end.upperBound...]))
    }

    // MARK: Frames (§5.2)

    enum Opcode: UInt8 {
        case continuation = 0x0
        case text = 0x1
        case binary = 0x2
        case close = 0x8
        case ping = 0x9
        case pong = 0xA
    }

    /// One whole, final, masked frame — §5.3: "a client MUST mask all frames
    /// that it sends to the server".
    static func frame(_ opcode: Opcode, payload: Data, maskKey: [UInt8]) -> Data {
        precondition(maskKey.count == 4, "a masking key is four bytes (§5.3)")
        var frame = Data(capacity: payload.count + 14)
        frame.append(0x80 | opcode.rawValue)
        let count = payload.count
        if count <= 125 {
            frame.append(0x80 | UInt8(count))
        } else if count <= 0xFFFF {
            frame.append(0x80 | 126)
            frame.append(UInt8(count >> 8))
            frame.append(UInt8(count & 0xFF))
        } else {
            frame.append(0x80 | 127)
            for shift in stride(from: 56, through: 0, by: -8) {
                frame.append(UInt8((UInt64(count) >> UInt64(shift)) & 0xFF))
            }
        }
        frame.append(contentsOf: maskKey)
        for (offset, byte) in payload.enumerated() {
            frame.append(byte ^ maskKey[offset & 3])
        }
        return frame
    }

    enum Message: Equatable {
        case text(String)
        case binary(Data)
        case ping(Data)
        case pong(Data)
        case close
    }

    /// Turns the byte stream back into messages. TCP delivers at arbitrary
    /// boundaries — half a header, three frames at once — so this buffers
    /// what is incomplete and never assumes a read is a frame.
    struct Decoder {
        /// Larger than any frame a TCI server sends (an audio block is 64
        /// bytes of header and at most 16 384 of samples). A length beyond it
        /// is a broken or hostile peer, and is refused before anything is
        /// buffered for it.
        static let maxPayload = 1 << 20

        /// Set by a frame that cannot be valid; nothing decodes after it.
        private(set) var failed = false
        private var buffer: [UInt8] = []
        private var fragmentOpcode: Opcode?
        private var fragment: [UInt8] = []

        mutating func feed(_ data: Data) -> [Message] {
            guard !failed else { return [] }
            buffer.append(contentsOf: data)
            var messages: [Message] = []
            var cursor = 0
            while !failed, let consumed = decodeFrame(at: cursor, into: &messages) {
                cursor += consumed
            }
            if failed {
                buffer = []
                fragment = []
                fragmentOpcode = nil
            } else if cursor > 0 {
                buffer.removeFirst(cursor)
            }
            return messages
        }

        private mutating func fail() -> Int? {
            failed = true
            return nil
        }

        /// Decodes one frame starting at `start`. Returns the bytes it used,
        /// or `nil` when the frame is not all here yet (or the stream failed).
        private mutating func decodeFrame(at start: Int, into messages: inout [Message]) -> Int? {
            let available = buffer.count - start
            guard available >= 2 else { return nil }
            let first = buffer[start]
            let second = buffer[start + 1]
            let isFinal = first & 0x80 != 0
            // §5.2: RSV1-3 "MUST be 0 unless an extension is negotiated".
            guard first & 0x70 == 0, let opcode = Opcode(rawValue: first & 0x0F) else { return fail() }
            let isMasked = second & 0x80 != 0
            let shortLength = Int(second & 0x7F)

            var headerLength = 2
            var payloadLength = shortLength
            if shortLength == 126 {
                guard available >= 4 else { return nil }
                payloadLength = Int(buffer[start + 2]) << 8 | Int(buffer[start + 3])
                headerLength = 4
            } else if shortLength == 127 {
                guard available >= 10 else { return nil }
                var wide: UInt64 = 0
                for index in 2..<10 { wide = wide << 8 | UInt64(buffer[start + index]) }
                guard wide <= UInt64(Self.maxPayload) else { return fail() }
                payloadLength = Int(wide)
                headerLength = 10
            }
            guard payloadLength <= Self.maxPayload else { return fail() }
            let isControl = opcode.rawValue >= 0x8
            // §5.5: control frames carry at most 125 bytes and are never fragmented.
            if isControl, !isFinal || payloadLength > 125 { return fail() }

            let maskLength = isMasked ? 4 : 0
            let total = headerLength + maskLength + payloadLength
            guard available >= total else { return nil }

            let payloadStart = start + headerLength + maskLength
            var payload = Array(buffer[payloadStart..<payloadStart + payloadLength])
            if isMasked {
                let key = Array(buffer[start + headerLength..<start + headerLength + 4])
                for index in payload.indices { payload[index] ^= key[index & 3] }
            }

            switch opcode {
            case .ping: messages.append(.ping(Data(payload)))
            case .pong: messages.append(.pong(Data(payload)))
            case .close: messages.append(.close)
            case .text, .binary:
                // §5.4: a new data message cannot start inside a fragmented one.
                guard fragmentOpcode == nil else { return fail() }
                if isFinal {
                    deliver(opcode, payload, into: &messages)
                } else {
                    fragmentOpcode = opcode
                    fragment = payload
                }
            case .continuation:
                guard let opening = fragmentOpcode else { return fail() }
                guard fragment.count + payload.count <= Self.maxPayload else { return fail() }
                fragment.append(contentsOf: payload)
                if isFinal {
                    deliver(opening, fragment, into: &messages)
                    fragmentOpcode = nil
                    fragment = []
                }
            }
            return total
        }

        /// A text message that is not UTF-8 is dropped, not fatal: one bad
        /// string from the server is not a broken connection.
        private func deliver(_ opcode: Opcode, _ payload: [UInt8], into messages: inout [Message]) {
            if opcode == .binary {
                messages.append(.binary(Data(payload)))
            } else if let text = String(bytes: payload, encoding: .utf8) {
                messages.append(.text(text))
            }
        }
    }
}
