import Foundation

/// Who a station is and which log it brings — the first thing each side says,
/// and again whenever any of it changes.
struct TeamHello: Codable, Equatable, Sendable {
    /// Raised only when an older build could no longer keep a log in step.
    static let currentVersion = 1

    var version = TeamHello.currentVersion
    var appVersion: String
    /// Made up once per Mac; never shown.
    var stationID: String
    var stationName: String
    var contestID: String
    var contestName: String
    var callsign: String
    /// The contacts this log holds run from here to here; nil while it is empty.
    var firstContact: Date?
    var lastContact: Date?
    /// For a Mac with an empty log to take over.
    var setup: TeamSetup?
    /// Where this station listens, for its teammates to pass on.
    var addresses: [String]?
    /// The file the log is in, when another Mac could have it open too.
    var file: TeamFile?
}

/// What a station is doing now, every few seconds. Also its heartbeat.
struct TeamStatus: Codable, Equatable, Sendable {
    var stationName: String
    /// Empty while nobody has signed on there.
    var operatorCall: String
    var band: String
    var mode: String
    var frequencyKHz: Int?
    var isRunning: Bool
    var contactCount: Int
    var fingerprint: String
    /// The serial number this station has taken for its next contact.
    var heldSerial: Int?
    /// It is working somebody now, so the number is spoken for.
    var isSerialInUse: Bool
    /// The sender's clock as it sent this, milliseconds since 1970.
    var clock: Int64
    /// The stations the sender is joined to and where they may be reached, by
    /// station id: how two that cannot discover each other are introduced.
    var known: [String: [String]]?
}

enum TeamMessage: Codable, Equatable, Sendable {
    case hello(TeamHello)
    case status(TeamStatus)
    /// Every stamp the sender holds: "send me what I lack".
    case digest([String: TeamStamp])
    case operations([TeamOperation])
    /// Leaving on purpose, so the others need not wait to notice.
    case goodbye

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    static func decoded(_ data: Data) throws -> TeamMessage {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(TeamMessage.self, from: data)
    }
}

/// Messages on a byte stream: a four-byte big-endian length, then the message.
struct TeamFramer {
    /// Far above any real message; a length past it is not this protocol.
    static let limit = 32 * 1024 * 1024

    struct Oversized: Error {}

    private var buffer = Data()

    static func frame(_ body: Data) -> Data {
        var length = UInt32(body.count).bigEndian
        var out = Data(bytes: &length, count: 4)
        out.append(body)
        return out
    }

    /// Take what arrived and return every message now complete.
    mutating func receive(_ data: Data) throws -> [Data] {
        buffer.append(data)
        var out: [Data] = []
        while buffer.count >= 4 {
            let length = buffer.prefix(4).reduce(0) { $0 << 8 | Int($1) }
            guard length <= Self.limit else { throw Oversized() }
            guard buffer.count >= 4 + length else { break }
            out.append(Data(buffer.dropFirst(4).prefix(length)))
            buffer = Data(buffer.dropFirst(4 + length))
        }
        return out
    }
}
