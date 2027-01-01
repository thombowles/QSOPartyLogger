import Foundation

/// One message between N1MM Logger+ stations: who sent it, what it is, and its
/// fields (`docs/research/n1mm-station-network.md`).
///
/// On the wire: `DATA__00%STATION%COMMAND%field%field%~__DATA`, UTF-8.
struct N1MMFrame: Equatable, Sendable {
    var number = 0
    var station: String
    /// In capitals: N1MM compares without case and sends it in more than one.
    var command: String
    var fields: [String]

    init(number: Int = 0, station: String, command: String, fields: [String] = []) {
        self.number = number
        self.station = station
        self.command = command.uppercased()
        self.fields = fields
    }

    static let start = "DATA__"
    static let end = "%~__DATA"

    var data: Data {
        let parts = [String(format: "%02d", number), station, command] + fields
        return Data((Self.start + parts.map(Self.clean).joined(separator: "%") + Self.end).utf8)
    }

    /// `%` parts the fields and `~` ends the message, so neither can be in
    /// one. N1MM writes `!` for both and never turns it back.
    static func clean(_ field: String) -> String {
        guard field.contains(where: { $0 == "%" || $0 == "~" || $0.isNewline }) else { return field }
        return String(field.map { $0 == "%" || $0 == "~" ? "!" : $0.isNewline ? " " : $0 })
    }

    init?(body: String) {
        var parts = body.split(separator: "%", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 3, let number = Int(parts.removeFirst()) else { return nil }
        self.init(number: number, station: parts.removeFirst(), command: parts.removeFirst(), fields: parts)
    }

    /// A field by its place, empty where the message is shorter.
    subscript(_ index: Int) -> String { fields.indices.contains(index) ? fields[index] : "" }
}

/// Cuts a TCP stream into messages: one may arrive in pieces, several at once,
/// and anything between them is skipped.
struct N1MMFramer {
    /// Far above any real message. A stream that never ends one is not N1MM's.
    static let limit = 8 * 1024 * 1024

    private var buffer = Data()
    private static let start = Data(N1MMFrame.start.utf8)
    private static let end = Data(N1MMFrame.end.utf8)

    mutating func receive(_ data: Data) -> [N1MMFrame] {
        buffer.append(data)
        var out: [N1MMFrame] = []
        while let start = buffer.range(of: Self.start) {
            guard let end = buffer.range(of: Self.end, in: start.upperBound..<buffer.endIndex) else {
                buffer = buffer.count - start.lowerBound > Self.limit ? Data() : Data(buffer[start.lowerBound...])
                return out
            }
            let body = String(decoding: buffer[start.upperBound..<end.lowerBound], as: UTF8.self)
            if let frame = N1MMFrame(body: body) { out.append(frame) }
            buffer = Data(buffer[end.upperBound...])
        }
        // The start mark itself may be split between two reads.
        buffer = Data(buffer.suffix(Self.start.count - 1))
        return out
    }
}

/// What an N1MM station broadcasts so that the others find it.
/// `STATION%192.168.1.5%12070%1.0.11469.0%KE5CW%%`.
struct N1MMBeacon: Equatable, Sendable {
    static let port: UInt16 = 12070

    var station: String
    var address: String
    var port: UInt16 = N1MMBeacon.port
    /// Two stations connect only when these are the same to the last digit.
    var version: String
    var operatorCall: String
    var vpn = ""

    var data: Data {
        Data(([station, address, String(port), version, operatorCall, vpn].map(N1MMFrame.clean)
            .joined(separator: "%") + "%").utf8)
    }
}

extension N1MMBeacon {
    init?(_ data: Data) {
        let parts = String(decoding: data, as: UTF8.self).split(separator: "%", omittingEmptySubsequences: false)
        guard parts.count == 7, !parts[0].isEmpty, !parts[3].isEmpty, let port = UInt16(parts[2]) else { return nil }
        self.init(station: String(parts[0]), address: String(parts[1]), port: port, version: String(parts[3]),
                  operatorCall: String(parts[4]), vpn: String(parts[5]))
    }
}

/// The name a Mac goes by among N1MM stations. N1MM wants each different, 15
/// characters at most (its Network Status page), and reads it as ASCII.
enum N1MMStationName {
    static func make(_ name: String) -> String {
        let plain = name.applyingTransform(.toLatin, reverse: false)?
            .applyingTransform(.stripDiacritics, reverse: false) ?? name
        let kept = plain.uppercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" }
        let words = String(kept).split(separator: "-").joined(separator: "-")
        let short = String(words.prefix(15))
        return short.isEmpty ? "MAC" : short.hasSuffix("-") ? String(short.dropLast()) : short
    }
}
