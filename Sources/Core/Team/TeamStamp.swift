import Foundation

/// When a change was made, comparable between Macs whose clocks disagree: a
/// hybrid logical clock. The wall clock leads; the counter orders changes made
/// in one millisecond, or while this Mac's clock is behind a stamp it has
/// already seen; the station id settles an exact tie the same way everywhere.
///
/// Written as one short string, `ms.counter.station`, because a log carries
/// one per contact.
struct TeamStamp: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    var ms: Int64
    var counter: Int
    var station: String

    init(ms: Int64, counter: Int = 0, station: String) {
        self.ms = ms
        self.counter = counter
        self.station = station
    }

    init?(_ text: String) {
        let parts = text.split(separator: ".", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, let ms = Int64(parts[0]), let counter = Int(parts[1]), !parts[2].isEmpty else { return nil }
        self.init(ms: ms, counter: counter, station: String(parts[2]))
    }

    var description: String { "\(ms).\(counter).\(station)" }

    static func < (a: TeamStamp, b: TeamStamp) -> Bool {
        (a.ms, a.counter, a.station) < (b.ms, b.counter, b.station)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let text = try c.decode(String.self)
        guard let stamp = TeamStamp(text) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "not a team stamp: \(text)")
        }
        self = stamp
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(description)
    }

    static func milliseconds(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded(.down))
    }
}
